// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/features/settings/widgets/settings_ui.dart';
import 'package:billbench/services/platform/native_file_picker.dart';
import 'package:billbench/services/voice/sherpa_model_manager.dart';
import 'package:billbench/services/voice/sherpa_model_manifest.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Offline Sherpa-ONNX streaming model manager & OS fallback switch (`Phase 152`).
class OfflineVoiceModelsScreen extends ConsumerStatefulWidget {
  const OfflineVoiceModelsScreen({super.key});

  @override
  ConsumerState<OfflineVoiceModelsScreen> createState() =>
      _OfflineVoiceModelsScreenState();
}

class _OfflineVoiceModelsScreenState
    extends ConsumerState<OfflineVoiceModelsScreen> {
  String? _busyPackId;
  bool _reverifyAllBusy = false;
  String? _statusMessage;
  bool _statusIsError = false;

  void _showStatus(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _statusMessage = message;
      _statusIsError = isError;
    });
  }

  Future<void> _importPackArchive(SherpaModelPackSpec spec) async {
    setState(() {
      _busyPackId = spec.packId;
      _statusMessage = null;
    });
    try {
      final picked = await NativeFilePicker.pickFile(mimeType: '*/*');
      if (!mounted) return;
      if (picked == null) {
        setState(() => _busyPackId = null);
        return;
      }
      final manager = ref.read(sherpaModelManagerProvider);
      final installed = await manager.installFromArchiveFile(
        packId: spec.packId,
        archiveFile: picked.file,
      );
      _showStatus(
        'Verified & activated ${installed.spec.displayName} (${formatModelBytes(installed.actualBytes)}).',
      );
    } on MissingPluginException {
      _showStatus(
        'Device file picker is unavailable in this environment.',
        isError: true,
      );
    } on Object catch (error) {
      _showStatus(error.toString(), isError: true);
    } finally {
      if (mounted) {
        setState(() => _busyPackId = null);
      }
    }
  }

  Future<void> _reverifySingle(String packId) async {
    setState(() {
      _busyPackId = packId;
      _statusMessage = null;
    });
    try {
      final ok = await ref.read(sherpaModelManagerProvider).reverifyPack(packId);
      _showStatus(
        ok
            ? 'SHA-256 checksums verified for $packId.'
            : 'Checksum mismatch detected for $packId; reverted safely to fallback.',
        isError: !ok,
      );
    } finally {
      if (mounted) {
        setState(() => _busyPackId = null);
      }
    }
  }

  Future<void> _reverifyAll() async {
    setState(() {
      _reverifyAllBusy = true;
      _statusMessage = null;
    });
    try {
      final results =
          await ref.read(sherpaModelManagerProvider).reverifyAll();
      final total = results.length;
      final failed = results.values.where((bool valid) => !valid).length;
      _showStatus(
        total == 0
            ? 'No installed offline packs to verify.'
            : failed == 0
                ? 'All $total installed voice packs passed SHA-256 verification.'
                : '$failed of $total packs failed SHA-256 check and were deactivated.',
        isError: failed > 0,
      );
    } finally {
      if (mounted) {
        setState(() => _reverifyAllBusy = false);
      }
    }
  }

  Future<void> _activatePack(String packId) async {
    setState(() {
      _busyPackId = packId;
      _statusMessage = null;
    });
    try {
      await ref.read(sherpaModelManagerProvider).setActivePack(packId);
      _showStatus('Switched active voice model to $packId without downtime.');
    } on Object catch (error) {
      _showStatus(error.toString(), isError: true);
    } finally {
      if (mounted) {
        setState(() => _busyPackId = null);
      }
    }
  }

  Future<void> _confirmAndDelete(InstalledSherpaPack pack) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            'Delete ${pack.spec.displayName}?',
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
            ),
          ),
          content: Text(
            'Reclaims ${formatModelBytes(pack.actualBytes)} of local storage. Active billing voice automatically falls back to Android OS RecognitionService if needed.',
          ),
          actions: <Widget>[
            TextButton(
              key: const ValueKey<String>('delete_pack_cancel_btn'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey<String>('delete_pack_confirm_btn'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 48),
                backgroundColor: AppColors.danger,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Delete Pack'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busyPackId = pack.spec.packId;
      _statusMessage = null;
    });
    try {
      final reclaimed =
          await ref.read(sherpaModelManagerProvider).deletePack(pack.spec.packId);
      _showStatus(
        'Deleted ${pack.spec.displayName} (reclaimed ${formatModelBytes(reclaimed)}).',
      );
    } finally {
      if (mounted) {
        setState(() => _busyPackId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(sherpaModelStateProvider);
    final manager = ref.read(sherpaModelManagerProvider);

    return SettingsWaveScaffold(
      title: 'Offline Voice Models',
      subtitle: 'Install verified Sherpa-ONNX packs or choose OS fallback.',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceXs,
          AppTokens.screenMargin,
          AppTokens.spaceXl,
        ),
        children: <Widget>[
          const SettingsHeroBanner(
            icon: Icons.download_rounded,
            title: 'On-Device Voice Packs',
            subtitle: 'Run 100% offline Hindi/English recognition without cloud.',
          ),
          const SizedBox(height: AppTokens.cardGap),
          _VoiceModeSwitcherCard(
            state: state,
            onPreferenceSelected: (VoiceEnginePreference pref) => unawaited(
              manager.setEnginePreference(pref),
            ),
          ),
          const SizedBox(height: AppTokens.cardGap),
          _StorageFootprintSummaryCard(
            installedCount: state.installedPacks.length,
            totalBytes: state.totalStorageBytes,
            busy: _reverifyAllBusy,
            onReverifyAll:
                state.installedPacks.isEmpty || _reverifyAllBusy
                    ? null
                    : () => unawaited(_reverifyAll()),
          ),
          if (state.progress.isBusy) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            _InstallProgressBanner(progress: state.progress),
          ],
          if (_statusMessage != null || state.lastError != null) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            _StatusFeedbackBanner(
              message: _statusMessage ?? state.lastError!,
              isError: _statusMessage != null ? _statusIsError : true,
            ),
          ],
          const SizedBox(height: AppTokens.cardGap),
          Padding(
            padding: const EdgeInsets.only(
              left: AppTokens.spaceXs,
              bottom: AppTokens.spaceSm,
            ),
            child: Text(
              'HINDI & ENGLISH STREAMING PACKS',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.6,
                  ),
            ),
          ),
          for (final spec in state.catalog) ...<Widget>[
            _ModelPackCard(
              spec: spec,
              installed: state.installedPacks[spec.packId],
              isActive: state.activePackId == spec.packId &&
                  state.isUsingOfflineSherpa,
              isBusy: _busyPackId == spec.packId || _reverifyAllBusy,
              onImport: () => unawaited(_importPackArchive(spec)),
              onActivate: () => unawaited(_activatePack(spec.packId)),
              onReverify: () => unawaited(_reverifySingle(spec.packId)),
              onDelete: (InstalledSherpaPack pack) =>
                  unawaited(_confirmAndDelete(pack)),
            ),
            const SizedBox(height: AppTokens.spaceSm),
          ],
        ],
      ),
    );
  }
}

/// Formats byte sizes cleanly into B / KB / MB for counter operators.
String formatModelBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class _VoiceModeSwitcherCard extends StatelessWidget {
  const _VoiceModeSwitcherCard({
    required this.state,
    required this.onPreferenceSelected,
  });

  final SherpaModelManagerState state;
  final ValueChanged<VoiceEnginePreference> onPreferenceSelected;

  @override
  Widget build(BuildContext context) {
    final usingOffline = state.isUsingOfflineSherpa;
    return Card(
      key: const ValueKey<String>('voice_models_mode_card'),
      elevation: 0,
      color: usingOffline ? AppColors.primarySoft : AppColors.cream,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        side: BorderSide(
          color: usingOffline ? AppColors.primaryBorder : AppColors.warningBorder,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  usingOffline
                      ? Icons.verified_user_outlined
                      : Icons.settings_voice_outlined,
                  color: usingOffline ? AppColors.primary : AppColors.warning,
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Active Voice Engine',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        state.statusBadgeLabel,
                        key: const ValueKey<String>('voice_models_active_badge'),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: usingOffline
                                  ? AppColors.primary
                                  : AppColors.warning,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              state.preference.description,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Wrap(
              spacing: AppTokens.spaceXs,
              runSpacing: AppTokens.spaceXs,
              children: <Widget>[
                for (final pref in VoiceEnginePreference.values)
                  ChoiceChip(
                    key: ValueKey<String>('voice_pref_chip_${pref.name}'),
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    label: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(pref.label),
                    ),
                    selected: state.preference == pref,
                    onSelected: (bool selected) {
                      if (selected) onPreferenceSelected(pref);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StorageFootprintSummaryCard extends StatelessWidget {
  const _StorageFootprintSummaryCard({
    required this.installedCount,
    required this.totalBytes,
    required this.busy,
    required this.onReverifyAll,
  });

  final int installedCount;
  final int totalBytes;
  final bool busy;
  final VoidCallback? onReverifyAll;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const ValueKey<String>('voice_models_storage_card'),
      elevation: 0,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        child: Row(
          children: <Widget>[
            const Icon(Icons.storage_outlined, color: AppColors.secondary),
            const SizedBox(width: AppTokens.spaceSm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Storage Footprint',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  Text(
                    '$installedCount packs installed • ${formatModelBytes(totalBytes)} on disk',
                    key: const ValueKey<String>(
                      'voice_models_storage_footprint_text',
                    ),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppTokens.spaceSm),
            OutlinedButton.icon(
              key: const ValueKey<String>('voice_models_reverify_all_btn'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 48),
              ),
              onPressed: onReverifyAll,
              icon: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.verified_outlined, size: 18),
              label: const Text('Re-verify All'),
            ),
          ],
        ),
      ),
    );
  }
}

class _InstallProgressBanner extends StatelessWidget {
  const _InstallProgressBanner({required this.progress});

  final SherpaInstallProgress progress;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('voice_models_progress_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.primaryBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            progress.message ?? 'Processing model pack...',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          LinearProgressIndicator(value: progress.fraction),
        ],
      ),
    );
  }
}

class _StatusFeedbackBanner extends StatelessWidget {
  const _StatusFeedbackBanner({
    required this.message,
    required this.isError,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('voice_models_feedback_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: isError ? AppColors.dangerSoft : AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: isError ? AppColors.dangerBorder : AppColors.primaryBorder,
        ),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            isError ? Icons.error_outline : Icons.check_circle_outline,
            color: isError ? AppColors.danger : AppColors.primary,
          ),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: isError ? AppColors.danger : AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModelPackCard extends StatelessWidget {
  const _ModelPackCard({
    required this.spec,
    required this.installed,
    required this.isActive,
    required this.isBusy,
    required this.onImport,
    required this.onActivate,
    required this.onReverify,
    required this.onDelete,
  });

  final SherpaModelPackSpec spec;
  final InstalledSherpaPack? installed;
  final bool isActive;
  final bool isBusy;
  final VoidCallback onImport;
  final VoidCallback onActivate;
  final VoidCallback onReverify;
  final ValueChanged<InstalledSherpaPack> onDelete;

  @override
  Widget build(BuildContext context) {
    final isInstalled = installed != null;
    final isVerified = installed?.integrityOk ?? false;

    final String statusText;
    final Color statusColor;
    if (!isInstalled) {
      statusText = 'Not Installed';
      statusColor = AppColors.textSecondary;
    } else if (!isVerified) {
      statusText = 'Checksum Failed';
      statusColor = AppColors.danger;
    } else if (isActive) {
      statusText = 'Active Offline';
      statusColor = AppColors.primary;
    } else {
      statusText = 'SHA-256 Verified';
      statusColor = AppColors.secondary;
    }

    return Card(
      key: ValueKey<String>('voice_pack_card_${spec.packId}'),
      elevation: 0,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        side: BorderSide(
          color: isActive ? AppColors.primary : AppColors.border,
          width: isActive ? 1.5 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        spec.displayName,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${spec.locale.languageLabel} • v${spec.version} • ${spec.modelType}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.spaceSm,
                    vertical: AppTokens.spaceXs,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  ),
                  child: Text(
                    statusText,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            if (spec.description.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                spec.description,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
            ],
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              isInstalled
                  ? 'On disk: ${formatModelBytes(installed!.actualBytes)} (${installed!.source.label})'
                  : 'Expected archive size: ~${formatModelBytes(spec.totalExpectedBytes)}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceSm,
              children: <Widget>[
                FilledButton.icon(
                  key: ValueKey<String>('voice_pack_import_btn_${spec.packId}'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: isBusy ? null : onImport,
                  icon: const Icon(Icons.folder_zip_outlined, size: 18),
                  label: Text(isInstalled ? 'Re-import Pack' : 'Import Archive'),
                ),
                if (isInstalled && isVerified && !isActive)
                  OutlinedButton.icon(
                    key: ValueKey<String>(
                      'voice_pack_activate_btn_${spec.packId}',
                    ),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: isBusy ? null : onActivate,
                    icon: const Icon(Icons.bolt_outlined, size: 18),
                    label: const Text('Activate'),
                  ),
                if (isInstalled) ...<Widget>[
                  OutlinedButton.icon(
                    key: ValueKey<String>(
                      'voice_pack_reverify_btn_${spec.packId}',
                    ),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: isBusy ? null : onReverify,
                    icon: const Icon(Icons.security_outlined, size: 18),
                    label: const Text('Re-verify'),
                  ),
                  TextButton.icon(
                    key: ValueKey<String>(
                      'voice_pack_delete_btn_${spec.packId}',
                    ),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: AppColors.danger,
                    ),
                    onPressed: isBusy ? null : () => onDelete(installed!),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('Delete'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
