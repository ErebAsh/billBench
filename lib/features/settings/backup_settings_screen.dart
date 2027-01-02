// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:io';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/features/settings/widgets/settings_ui.dart';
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
  bool _obscureExportPass = true;
  bool _obscureConfirmPass = true;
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
    final chosenPath = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.spaceXl),
        ),
      ),
      builder: (BuildContext _) => const _BackupPathDialog(),
    );
    if (chosenPath == null || chosenPath.isEmpty) return null;
    return File(chosenPath);
  }

  Future<String?> _promptRestorePasswordDialog(File targetFile) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.spaceXl),
        ),
      ),
      builder: (BuildContext _) => _RestorePasswordDialog(
        fileName: targetFile.uri.pathSegments.last,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final lastBackupAt = ref.watch(lastBackupAtProvider);
    final lastBackupTitle = lastBackupAt == null
        ? 'No encrypted backup recorded yet.'
        : 'Last backup: ${AppDates.formatDisplayDate(lastBackupAt.toLocal())}';
    final lastBackupSub = lastBackupAt == null
        ? 'Create a backup to keep your shop data safe.'
        : 'Your shop data has a verified encrypted backup.';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: <Widget>[
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 200,
            child: IgnorePointer(
              child: CustomPaint(painter: _BackupHeaderWavePainter()),
            ),
          ),
          SafeArea(
            child: Column(
              children: <Widget>[
                SizedBox(
                  height: 62,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.spaceXs,
                    ),
                    child: Row(
                      children: <Widget>[
                        IconButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          tooltip: 'Back',
                          constraints: const BoxConstraints(
                            minWidth: AppTokens.minTouchTarget,
                            minHeight: AppTokens.minTouchTarget,
                          ),
                          icon: const Icon(
                            Icons.arrow_back_rounded,
                            color: AppColors.primary,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: AppTokens.spaceXs),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                l10n.backupTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 21,
                                  color: AppColors.primary,
                                  height: 1.1,
                                ),
                              ),
                              Text(
                                'Securely export your data or restore from a backup.',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.bodySmall?.copyWith(
                                  color: AppColors.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_statusMessage != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppTokens.screenMargin,
                      AppTokens.spaceXs,
                      AppTokens.screenMargin,
                      AppTokens.spaceSm,
                    ),
                    child: Container(
                      key: const ValueKey<String>('backup_status_banner'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppTokens.spaceMd),
                      decoration: BoxDecoration(
                        color: _statusIsError
                            ? AppColors.dangerSoft
                            : AppColors.cream,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _statusIsError
                              ? AppColors.dangerBorder
                              : AppColors.primaryBorder,
                        ),
                      ),
                      child: Text(
                        _statusMessage!,
                        style: TextStyle(
                          color: _statusIsError
                              ? AppColors.danger
                              : AppColors.primary,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      AppTokens.screenMargin,
                      AppTokens.spaceSm,
                      AppTokens.screenMargin,
                      AppTokens.spaceXl,
                    ),
                    children: <Widget>[
                      // Status banner card
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppTokens.spaceMd + 2,
                          vertical: AppTokens.spaceMd,
                        ),
                        decoration: BoxDecoration(
                          color: lastBackupAt == null
                              ? AppColors.warningSoft
                              : const Color(0xFFEAF1DF),
                          borderRadius: BorderRadius.circular(14),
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
                              size: 24,
                              color: lastBackupAt == null
                                  ? AppColors.warning
                                  : AppColors.primary,
                            ),
                            const SizedBox(width: AppTokens.spaceMd),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    lastBackupTitle,
                                    key: const ValueKey<String>(
                                      'backup_last_timestamp_text',
                                    ),
                                    style: textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                      color: lastBackupAt == null
                                          ? AppColors.warning
                                          : AppColors.primary,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    lastBackupSub,
                                    style: textTheme.bodySmall?.copyWith(
                                      fontSize: 12,
                                      color: AppColors.bodyText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceMd + 2),
                      // Export Encrypted Backup Card
                      _BackupSectionCard(
                        icon: Icons.cloud_upload_outlined,
                        title: l10n.backupExportHeader,
                        subtitle:
                            'Create a password-protected backup of your shop data.',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _BackupPasswordField(
                              fieldKey: const ValueKey<String>(
                                'backup_export_password_input',
                              ),
                              label: 'Backup Password',
                              requiredMark: true,
                              controller: _exportPassCtrl,
                              hintText: 'Enter password (min 4 chars)',
                              obscureText: _obscureExportPass,
                              onToggleObscure: () => setState(
                                () => _obscureExportPass = !_obscureExportPass,
                              ),
                            ),
                            const SizedBox(height: AppTokens.spaceMd),
                            _BackupPasswordField(
                              fieldKey: const ValueKey<String>(
                                'backup_confirm_password_input',
                              ),
                              label: 'Confirm Password',
                              requiredMark: true,
                              controller: _confirmPassCtrl,
                              hintText: 'Re-enter password',
                              obscureText: _obscureConfirmPass,
                              onToggleObscure: () => setState(
                                () =>
                                    _obscureConfirmPass = !_obscureConfirmPass,
                              ),
                            ),
                            const SizedBox(height: AppTokens.spaceMd + 2),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppTokens.spaceMd,
                                vertical: AppTokens.spaceSm + 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.warningSoft,
                                borderRadius: BorderRadius.circular(12),
                                border:
                                    Border.all(color: AppColors.warningBorder),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  const Padding(
                                    padding: EdgeInsets.only(top: 1),
                                    child: Icon(
                                      Icons.info_outline_rounded,
                                      size: 20,
                                      color: AppColors.warning,
                                    ),
                                  ),
                                  const SizedBox(width: AppTokens.spaceSm + 2),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          'Forgotten passwords CANNOT recover backups.',
                                          style: textTheme.bodySmall?.copyWith(
                                            color: AppColors.warning,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          'Store this password safely off this phone.',
                                          style: textTheme.bodySmall?.copyWith(
                                            color: AppColors.bodyText,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: AppTokens.spaceMd + 2),
                            ElevatedButton.icon(
                              key: const ValueKey<String>('backup_export_btn'),
                              onPressed: (_exporting || _restoring)
                                  ? null
                                  : _handleExport,
                              style: ElevatedButton.styleFrom(
                                minimumSize: const Size(double.infinity, 52),
                                elevation: 0,
                                backgroundColor: AppColors.primary,
                                foregroundColor: AppColors.textOnAccent,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppTokens.radiusMd,
                                  ),
                                ),
                                textStyle: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              icon: _exporting
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: AppColors.textOnAccent,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.file_upload_outlined,
                                      size: 20,
                                    ),
                              label: Text(l10n.backupExportBtn),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceMd + 2),
                      // Restore Backup Card
                      _BackupSectionCard(
                        icon: Icons.download_rounded,
                        title: l10n.backupRestoreHeader,
                        subtitle:
                            'Restore your shop data from an encrypted backup file (.bbbak).',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            OutlinedButton.icon(
                              key: const ValueKey<String>(
                                'backup_select_file_btn',
                              ),
                              onPressed: (_exporting || _restoring)
                                  ? null
                                  : () => _selectAndRestore(),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(double.infinity, 52),
                                backgroundColor: AppColors.surface,
                                foregroundColor: AppColors.primary,
                                side: const BorderSide(
                                  color: AppColors.primary,
                                  width: 1.2,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppTokens.radiusMd,
                                  ),
                                ),
                                textStyle: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              icon: _restoring
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: AppColors.primary,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.file_open_outlined,
                                      size: 20,
                                    ),
                              label: Text(l10n.backupSelectFileBtn),
                            ),
                            const SizedBox(height: AppTokens.spaceMd),
                            if (_loadingBackups)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: AppTokens.spaceSm,
                                ),
                                child: Text(
                                  'Checking local backups...',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              )
                            else if (_savedBackups.isEmpty)
                              Row(
                                children: <Widget>[
                                  const Icon(
                                    Icons.folder_outlined,
                                    size: 18,
                                    color: AppColors.textSecondary,
                                  ),
                                  const SizedBox(width: AppTokens.spaceSm),
                                  Expanded(
                                    child: Text(
                                      'No local backups saved on this device yet.',
                                      style: textTheme.bodySmall?.copyWith(
                                        color: AppColors.textSecondary,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            else
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    'Saved Local Backups',
                                    style: textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  const SizedBox(height: AppTokens.spaceXs),
                                  ..._savedBackups.map((BackupFileSummary b) {
                                    return Container(
                                      margin: const EdgeInsets.only(top: 6),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: AppTokens.spaceSm + 2,
                                        vertical: AppTokens.spaceXs + 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.background,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: AppColors.borderSubtle,
                                        ),
                                      ),
                                      child: Row(
                                        children: <Widget>[
                                          const Icon(
                                            Icons.archive_outlined,
                                            size: 20,
                                            color: AppColors.primary,
                                          ),
                                          const SizedBox(
                                            width: AppTokens.spaceSm,
                                          ),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: <Widget>[
                                                Text(
                                                  b.fileName,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w600,
                                                    color: AppColors.primary,
                                                  ),
                                                ),
                                                Text(
                                                  '${(b.sizeBytes / 1024).toStringAsFixed(1)} KB',
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
                                                    color:
                                                        AppColors.textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          TextButton(
                                            onPressed:
                                                (_exporting || _restoring)
                                                    ? null
                                                    : () => _selectAndRestore(
                                                          preselectedFile:
                                                              b.file,
                                                        ),
                                            child: Text(
                                              l10n.backupActionRestore,
                                            ),
                                          ),
                                        ],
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
    return SettingsSheetScaffold(
      icon: Icons.folder_open_rounded,
      title: 'Select .bbbak Backup File',
      subtitle: 'Enter the full path to an encrypted backup file.',
      onCancel: () => Navigator.of(context).pop(),
      confirmLabel: 'Continue',
      confirmIcon: Icons.arrow_forward_rounded,
      onConfirm: () => Navigator.of(context).pop(_pathCtrl.text.trim()),
      child: TextField(
        key: const ValueKey<String>('restore_file_path_input'),
        controller: _pathCtrl,
        decoration: const InputDecoration(
          labelText: 'Backup File Path (.bbbak)',
          hintText: '/storage/.../billbench_backup.bbbak',
          prefixIcon: Icon(Icons.description_outlined),
        ),
      ),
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
  bool _obscure = true;

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSheetScaffold(
      icon: Icons.restore_rounded,
      title: 'Restore Encrypted Backup',
      subtitle: widget.fileName,
      confirmDanger: true,
      cancelKey: const ValueKey<String>('restore_cancel_btn'),
      onCancel: () => Navigator.of(context).pop(),
      confirmKey: const ValueKey<String>('restore_confirm_btn'),
      confirmLabel: 'Restore Now',
      confirmIcon: Icons.restore_rounded,
      onConfirm: () => Navigator.of(context).pop(_passCtrl.text),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SettingsStatusBanner(
            isWarning: true,
            message:
                'Restoring "${widget.fileName}" will replace all active shop records on this phone.',
          ),
          const SizedBox(height: AppTokens.spaceMd),
          TextField(
            key: const ValueKey<String>('restore_password_input'),
            controller: _passCtrl,
            obscureText: _obscure,
            decoration: InputDecoration(
              labelText: 'Backup Password',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                tooltip: _obscure ? 'Show password' : 'Hide password',
                icon: Icon(
                  _obscure
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BackupSectionCard extends StatelessWidget {
  const _BackupSectionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd + 4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFFE5EDD9),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, size: 25, color: AppColors.primary),
              ),
              const SizedBox(width: AppTokens.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 17.5,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd + 4),
          child,
        ],
      ),
    );
  }
}

class _BackupPasswordField extends StatelessWidget {
  const _BackupPasswordField({
    required this.fieldKey,
    required this.label,
    required this.controller,
    required this.hintText,
    required this.obscureText,
    required this.onToggleObscure,
    this.requiredMark = false,
  });

  final Key fieldKey;
  final String label;
  final bool requiredMark;
  final TextEditingController controller;
  final String hintText;
  final bool obscureText;
  final VoidCallback onToggleObscure;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Padding(
          padding: EdgeInsets.only(top: 30, right: AppTokens.spaceMd),
          child: Icon(
            Icons.lock_outline_rounded,
            size: 22,
            color: AppColors.primary,
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text.rich(
                TextSpan(
                  text: label,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                  children: requiredMark
                      ? const <TextSpan>[
                          TextSpan(
                            text: ' *',
                            style: TextStyle(color: AppColors.danger),
                          ),
                        ]
                      : const <TextSpan>[],
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                key: fieldKey,
                controller: controller,
                obscureText: obscureText,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.bodyText,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: AppColors.surface,
                  hintText: hintText,
                  hintStyle: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 14,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.spaceMd + 2,
                    vertical: 13,
                  ),
                  suffixIcon: IconButton(
                    onPressed: onToggleObscure,
                    tooltip: obscureText ? 'Show password' : 'Hide password',
                    icon: Icon(
                      obscureText
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    borderSide: const BorderSide(
                      color: AppColors.secondary,
                      width: 1.7,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BackupHeaderWavePainter extends CustomPainter {
  const _BackupHeaderWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final wave = Path()
      ..moveTo(w * 0.45, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.72)
      ..quadraticBezierTo(w * 0.72, h * 0.4, w * 0.45, 0)
      ..close();
    canvas.drawPath(
      wave,
      Paint()..color = AppColors.cream.withValues(alpha: 0.7),
    );
    final inner = Path()
      ..moveTo(w * 0.68, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.48)
      ..quadraticBezierTo(w * 0.82, h * 0.28, w * 0.68, 0)
      ..close();
    canvas.drawPath(
      inner,
      Paint()..color = AppColors.accent.withValues(alpha: 0.26),
    );
  }

  @override
  bool shouldRepaint(covariant _BackupHeaderWavePainter oldDelegate) => false;
}
