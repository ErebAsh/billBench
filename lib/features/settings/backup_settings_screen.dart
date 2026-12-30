// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:io';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/backup/encrypted_backup_service.dart';
import 'package:billbench/services/platform/native_file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

typedef BackupFileSharer = Future<void> Function(File file);
typedef BackupFilePicker = Future<File?> Function();

/// Injectable OS share-sheet seam for `.bbbak` files (`F17`).
final backupFileShareProvider = Provider<BackupFileSharer>((Ref ref) {
  return (File file) => SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path)],
          subject: 'BillBench Encrypted Backup',
          text: 'BillBench password-encrypted SQLite backup (.bbbak)',
        ),
      );
});

/// Optional external `.bbbak` picker seam overridden in tests or platform adapters.
final backupFilePickerProvider = Provider<BackupFilePicker?>((Ref ref) => null);

/// PIN-locked Encrypted Backup & Restore screen (`F17`, `T13`, Screen 12B).
class BackupSettingsScreen extends ConsumerStatefulWidget {
  const BackupSettingsScreen({super.key});

  @override
  ConsumerState<BackupSettingsScreen> createState() =>
      _BackupSettingsScreenState();
}

class _BackupSettingsScreenState extends ConsumerState<BackupSettingsScreen> {
  final TextEditingController _exportPassCtrl = TextEditingController();
  final TextEditingController _confirmPassCtrl = TextEditingController();

  bool _exporting = false;
  bool _restoring = false;
  bool _loadingBackups = false;
  String? _statusMessage;
  bool _statusIsError = false;
  List<BackupFileSummary> _savedBackups = const <BackupFileSummary>[];

  @override
  void initState() {
    super.initState();
    unawaited(_refreshBackupsList());
  }

  @override
  void dispose() {
    _exportPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshBackupsList() async {
    setState(() {
      _loadingBackups = true;
    });
    try {
      final list =
          await ref.read(encryptedBackupServiceProvider).listSavedBackups();
      if (!mounted) return;
      setState(() {
        _savedBackups = list;
        _loadingBackups = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _loadingBackups = false;
      });
    }
  }

  Future<void> _handleExport() async {
    final password = _exportPassCtrl.text;
    final confirm = _confirmPassCtrl.text;
    if (password.trim().length < EncryptedBackupService.minPasswordLength) {
      setState(() {
        _statusMessage = 'Backup password must be at least 4 characters.';
        _statusIsError = true;
      });
      return;
    }
    if (password != confirm) {
      setState(() {
        _statusMessage = 'Passwords do not match.';
        _statusIsError = true;
      });
      return;
    }

    setState(() {
      _exporting = true;
      _statusMessage = null;
      _statusIsError = false;
    });

    try {
      final result = await ref
          .read(encryptedBackupServiceProvider)
          .exportBackup(password: password);

      try {
        await ref.read(backupFileShareProvider)(result.file);
      } on Object {
        // File already persisted locally even if user dismisses OS share sheet.
      }

      if (!mounted) return;
      _exportPassCtrl.clear();
      _confirmPassCtrl.clear();
      setState(() {
        _exporting = false;
        _statusMessage =
            'Encrypted backup saved (${result.file.uri.pathSegments.last}).';
        _statusIsError = false;
      });
      await _refreshBackupsList();
    } on AppFailure catch (err) {
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _statusMessage = err.message;
        _statusIsError = true;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _statusMessage = 'Backup export failed: $err';
        _statusIsError = true;
      });
    }
  }

  Future<void> _selectAndRestore({File? preselectedFile}) async {
    File? target = preselectedFile;
    if (target == null) {
      final picker = ref.read(backupFilePickerProvider);
      if (picker != null) {
        target = await picker();
      } else {
        try {
          final picked = await NativeFilePicker.pickFile();
          target = picked?.file;
        } on MissingPluginException {
          if (!mounted) return;
          target = await _promptFilePathDialog();
        } on AppFailure catch (err) {
          if (!mounted) return;
          setState(() {
            _statusMessage = err.message;
            _statusIsError = true;
          });
          return;
        }
      }
    }
    if (target == null || !mounted) return;

    final password = await _promptRestorePasswordDialog(target);
    if (password == null || !mounted) return;

    setState(() {
      _restoring = true;
      _statusMessage = null;
      _statusIsError = false;
    });

    try {
      final restored = await ref
          .read(encryptedBackupServiceProvider)
          .restoreBackup(backupFile: target, password: password);
      if (!mounted) return;
      setState(() {
        _restoring = false;
        _statusMessage =
            'Restored ${restored.manifest.shopName} backup cleanly.';
        _statusIsError = false;
      });
      await _refreshBackupsList();
    } on AppFailure catch (err) {
      if (!mounted) return;
      setState(() {
        _restoring = false;
        _statusMessage = err.message;
        _statusIsError = true;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _restoring = false;
        _statusMessage = 'Restore failed: $err';
        _statusIsError = true;
      });
    }
  }

  Future<File?> _promptFilePathDialog() async {
    final chosenPath = await showDialog<String>(
      context: context,
      builder: (BuildContext _) => const _BackupPathDialog(),
    );
    if (chosenPath == null || chosenPath.isEmpty) return null;
    return File(chosenPath);
  }

  Future<String?> _promptRestorePasswordDialog(File targetFile) {
    return showDialog<String>(
      context: context,
      builder: (BuildContext _) => _RestorePasswordDialog(
        fileName: targetFile.uri.pathSegments.last,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final lastBackupAt = ref.watch(lastBackupAtProvider);
    final lastBackupText = lastBackupAt == null
        ? 'No encrypted backup recorded yet'
        : 'Last backup: ${AppDates.formatDisplayDate(lastBackupAt.toLocal())}';

    return AppShell(
      title: l10n.backupTitle,
      useScreenPadding: false,
      body: Column(
        children: <Widget>[
          if (_statusMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.screenMargin,
                AppTokens.spaceSm,
                AppTokens.screenMargin,
                0,
              ),
              child: Container(
                key: const ValueKey<String>('backup_status_banner'),
                width: double.infinity,
                padding: const EdgeInsets.all(AppTokens.spaceMd),
                decoration: BoxDecoration(
                  color: _statusIsError
                      ? AppColors.dangerSoft
                      : AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  border: Border.all(
                    color: _statusIsError
                        ? AppColors.dangerBorder
                        : AppColors.primaryBorder,
                  ),
                ),
                child: Text(
                  _statusMessage!,
                  style: TextStyle(
                    color: _statusIsError ? AppColors.danger : AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppTokens.screenMargin),
              children: <Widget>[
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            decoration: BoxDecoration(
              color: lastBackupAt == null
                  ? AppColors.warningSoft
                  : AppColors.primarySoft,
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              border: Border.all(
                color: lastBackupAt == null
                    ? AppColors.warningBorder
                    : AppColors.primaryBorder,
              ),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  lastBackupAt == null
                      ? Icons.warning_amber_rounded
                      : Icons.verified_user_outlined,
                  color: lastBackupAt == null
                      ? AppColors.warning
                      : AppColors.primary,
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Text(
                    lastBackupText,
                    key: const ValueKey<String>('backup_last_timestamp_text'),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.cardGap),
          _BackupSectionCard(
            title: l10n.backupExportHeader,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TextField(
                  key: const ValueKey<String>('backup_export_password_input'),
                  controller: _exportPassCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Backup Password (min 4 chars)',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                TextField(
                  key: const ValueKey<String>('backup_confirm_password_input'),
                  controller: _confirmPassCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Confirm Password',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                Container(
                  padding: const EdgeInsets.all(AppTokens.spaceSm),
                  decoration: BoxDecoration(
                    color: AppColors.warningSoft,
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                    border: Border.all(color: AppColors.warningBorder),
                  ),
                  child: Text(
                    'Forgotten passwords CANNOT recover backups. Store this password safely off this phone.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.warning,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                CounterButton.primaryCta(
                  key: const ValueKey<String>('backup_export_btn'),
                  label: l10n.backupExportBtn,
                  icon: Icons.lock_outline,
                  isLoading: _exporting,
                  onPressed: (_exporting || _restoring) ? null : _handleExport,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.cardGap),
          _BackupSectionCard(
            title: l10n.backupRestoreHeader,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                CounterButton(
                  key: const ValueKey<String>('backup_select_file_btn'),
                  label: l10n.backupSelectFileBtn,
                  icon: Icons.upload_file_outlined,
                  variant: CounterButtonVariant.secondary,
                  expand: true,
                  isLoading: _restoring,
                  onPressed: (_exporting || _restoring)
                      ? null
                      : () => _selectAndRestore(),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                if (_loadingBackups)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppTokens.spaceSm,
                    ),
                    child: Text(
                      'Checking local backups...',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                    ),
                  )
                else if (_savedBackups.isEmpty)
                  Text(
                    'No local backups saved on this device yet.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Saved Local Backups',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColors.textSecondary,
                            ),
                      ),
                      const SizedBox(height: AppTokens.spaceXs),
                      ..._savedBackups.map((BackupFileSummary b) {
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          leading: const Icon(Icons.archive_outlined),
                          title: Text(
                            b.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${(b.sizeBytes / 1024).toStringAsFixed(1)} KB',
                          ),
                          trailing: TextButton(
                            onPressed: (_exporting || _restoring)
                                ? null
                                : () => _selectAndRestore(
                                      preselectedFile: b.file,
                                    ),
                            child: Text(l10n.backupActionRestore),
                          ),
                        );
                      }),
                    ],
                  ),
              ],
            ),
          ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BackupPathDialog extends StatefulWidget {
  const _BackupPathDialog();

  @override
  State<_BackupPathDialog> createState() => _BackupPathDialogState();
}

class _BackupPathDialogState extends State<_BackupPathDialog> {
  final TextEditingController _pathCtrl = TextEditingController();

  @override
  void dispose() {
    _pathCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Select .bbbak Backup File'),
      content: TextField(
        key: const ValueKey<String>('restore_file_path_input'),
        controller: _pathCtrl,
        decoration: const InputDecoration(
          labelText: 'Backup File Path (.bbbak)',
          hintText: '/storage/.../billbench_backup.bbbak',
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_pathCtrl.text.trim()),
          child: const Text('Continue'),
        ),
      ],
    );
  }
}

class _RestorePasswordDialog extends StatefulWidget {
  const _RestorePasswordDialog({required this.fileName});

  final String fileName;

  @override
  State<_RestorePasswordDialog> createState() => _RestorePasswordDialogState();
}

class _RestorePasswordDialogState extends State<_RestorePasswordDialog> {
  final TextEditingController _passCtrl = TextEditingController();

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Restore Encrypted Backup'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Restoring "${widget.fileName}" will replace all active shop records on this phone.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          TextField(
            key: const ValueKey<String>('restore_password_input'),
            controller: _passCtrl,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Backup Password',
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('restore_cancel_btn'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('restore_confirm_btn'),
          onPressed: () => Navigator.of(context).pop(_passCtrl.text),
          child: const Text('Restore Now'),
        ),
      ],
    );
  }
}

class _BackupSectionCard extends StatelessWidget {
  const _BackupSectionCard({
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              title,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: AppColors.textSecondary,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            child,
          ],
        ),
      ),
    );
  }
}
