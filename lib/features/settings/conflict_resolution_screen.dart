// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/features/settings/widgets/settings_ui.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/domain/sync/conflict_detector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Owner conflict-resolution console staging side-by-side diff cards for
/// concurrent multi-counter edits (product selling prices, cost prices,
/// customer credit limits) and committing chosen winners as new HLC-stamped
/// domain events (`Phase 105`).
class ConflictResolutionScreen extends ConsumerStatefulWidget {
  const ConflictResolutionScreen({super.key});

  @override
  ConsumerState<ConflictResolutionScreen> createState() =>
      _ConflictResolutionScreenState();
}

class _ConflictResolutionScreenState
    extends ConsumerState<ConflictResolutionScreen> {
  final Set<String> _resolvingIds = <String>{};
  String? _statusMessage;

  Future<void> _resolve(
    StagedSyncConflict conflict,
    ConflictResolutionChoice choice, {
    Object? customValue,
  }) async {
    if (_resolvingIds.contains(conflict.conflictId)) return;
    setState(() {
      _resolvingIds.add(conflict.conflictId);
      _statusMessage = null;
    });
    try {
      final outcome =
          await ref.read(conflictResolutionStoreProvider).resolveConflict(
                conflictId: conflict.conflictId,
                choice: choice,
                customValue: customValue,
              );
      if (mounted) {
        setState(() {
          _statusMessage =
              'Resolved ${conflict.entityLabel} (${conflict.fieldLabel}) -> '
              '${outcome.resolvedConflict.resolvedDisplayValue} '
              '[HLC ${outcome.committedEvent.hlc.encode()}]';
        });
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _statusMessage = 'Resolution failed: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _resolvingIds.remove(conflict.conflictId);
        });
      }
    }
  }

  Future<void> _promptCustomPaise(StagedSyncConflict conflict) async {
    final enteredPaise = await showDialog<int>(
      context: context,
      builder: (BuildContext _) => _CustomPaiseDialog(conflict: conflict),
    );

    if (enteredPaise != null && mounted) {
      await _resolve(
        conflict,
        ConflictResolutionChoice.customValue,
        customValue: enteredPaise,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(conflictResolutionStoreProvider);
    final conflictsAsync = ref.watch(stagedConflictsProvider);
    final allConflicts = conflictsAsync.value ?? store.conflicts;
    final pending = allConflicts
        .where((StagedSyncConflict c) => c.status == StagedConflictStatus.pending)
        .toList(growable: false);
    final resolved = allConflicts
        .where((StagedSyncConflict c) => c.status == StagedConflictStatus.resolved)
        .toList(growable: false);

    return SettingsWaveScaffold(
      title: 'Sync Conflict Resolution',
      subtitle: 'Review concurrent price & credit limit edits.',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceXs,
          AppTokens.screenMargin,
          AppTokens.spaceXl,
        ),
        children: <Widget>[
          const SettingsHeroBanner(
            icon: Icons.compare_arrows_rounded,
            title: 'Resolve Conflicts',
            subtitle: 'Choose the right value when two counters edit together.',
          ),
          const SizedBox(height: AppTokens.cardGap),
          _ConflictSummaryBanner(
            pendingCount: pending.length,
            resolvedCount: resolved.length,
          ),
          if (_statusMessage != null) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            Card(
              key: const ValueKey<String>('conflict_resolution_feedback'),
              elevation: 0,
              color: AppColors.primarySoft,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.primaryBorder),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.spaceSm),
                child: Text(
                  _statusMessage!,
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: AppTokens.cardGap),
          Text(
            'Pending Owner Review (${pending.length})',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          if (pending.isEmpty)
            Card(
              key: const ValueKey<String>('conflict_empty_card'),
              elevation: 0,
              color: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: AppColors.borderSubtle),
              ),
              child: const Padding(
                padding: EdgeInsets.all(AppTokens.spaceMd),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.check_circle_outline,
                        size: 32, color: AppColors.primary),
                    SizedBox(width: AppTokens.spaceSm),
                    Expanded(
                      child: Text(
                        'All multi-counter catalog and Khata metadata edits are converged with zero pending conflicts.',
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final conflict in pending) ...<Widget>[
              _SideBySideConflictCard(
                conflict: conflict,
                isSubmitting: _resolvingIds.contains(conflict.conflictId),
                onKeepLocal: () => unawaited(
                  _resolve(conflict, ConflictResolutionChoice.keepLocal),
                ),
                onAcceptRemote: () => unawaited(
                  _resolve(conflict, ConflictResolutionChoice.acceptRemote),
                ),
                onCustomValue: conflict.isPriceOrCreditConflict
                    ? () => unawaited(_promptCustomPaise(conflict))
                    : null,
              ),
              const SizedBox(height: AppTokens.cardGap),
            ],
          if (resolved.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'Committed Resolutions (${resolved.length})',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            for (final item in resolved) ...<Widget>[
              _ResolvedConflictTile(conflict: item),
              const SizedBox(height: AppTokens.spaceSm),
            ],
          ],
        ],
      ),
    );
  }
}

class _ConflictSummaryBanner extends StatelessWidget {
  const _ConflictSummaryBanner({
    required this.pendingCount,
    required this.resolvedCount,
  });

  final int pendingCount;
  final int resolvedCount;

  @override
  Widget build(BuildContext context) {
    final hasPending = pendingCount > 0;
    return Card(
      key: const ValueKey<String>('conflict_summary_card'),
      elevation: 0,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        child: Row(
          children: <Widget>[
            Icon(
              hasPending ? Icons.warning_amber_rounded : Icons.verified_outlined,
              color: hasPending ? AppColors.warning : AppColors.primary,
              size: 28,
            ),
            const SizedBox(width: AppTokens.spaceSm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    hasPending
                        ? '$pendingCount Concurrent Edit(s) Need Owner Decision'
                        : 'No Unresolved Multi-Counter Conflicts',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Pending: $pendingCount • HLC-committed resolutions: $resolvedCount',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SideBySideConflictCard extends StatelessWidget {
  const _SideBySideConflictCard({
    required this.conflict,
    required this.isSubmitting,
    required this.onKeepLocal,
    required this.onAcceptRemote,
    this.onCustomValue,
  });

  final StagedSyncConflict conflict;
  final bool isSubmitting;
  final VoidCallback onKeepLocal;
  final VoidCallback onAcceptRemote;
  final VoidCallback? onCustomValue;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: ValueKey<String>('conflict_card_${conflict.conflictId}'),
      elevation: 0,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${conflict.entityLabel} — ${conflict.fieldLabel}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.warningSoft,
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  ),
                  child: Text(
                    conflict.entityType.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.warning,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: _DiffPane(
                    key: ValueKey<String>('diff_local_${conflict.conflictId}'),
                    title: 'This Counter (${conflict.localHlc.nodeId})',
                    valueText: conflict.localDisplayValue,
                    hlcText: conflict.localHlc.encode(),
                    isLwwWinner: conflict.autoSelectedWinnerSide ==
                        ConflictResolutionChoice.keepLocal,
                    accentColor: AppColors.primary,
                    buttonKey: ValueKey<String>(
                      'keep_local_btn_${conflict.conflictId}',
                    ),
                    buttonLabel: 'Keep Local',
                    onSelect: isSubmitting ? null : onKeepLocal,
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: _DiffPane(
                    key: ValueKey<String>('diff_remote_${conflict.conflictId}'),
                    title: 'Peer Counter (${conflict.remoteHlc.nodeId})',
                    valueText: conflict.remoteDisplayValue,
                    hlcText: conflict.remoteHlc.encode(),
                    isLwwWinner: conflict.autoSelectedWinnerSide ==
                        ConflictResolutionChoice.acceptRemote,
                    accentColor: AppColors.warning,
                    buttonKey: ValueKey<String>(
                      'accept_remote_btn_${conflict.conflictId}',
                    ),
                    buttonLabel: 'Use Remote',
                    onSelect: isSubmitting ? null : onAcceptRemote,
                  ),
                ),
              ],
            ),
            if (onCustomValue != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  key: ValueKey<String>(
                    'custom_value_btn_${conflict.conflictId}',
                  ),
                  onPressed: isSubmitting ? null : onCustomValue,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Enter Custom Owner Value'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DiffPane extends StatelessWidget {
  const _DiffPane({
    super.key,
    required this.title,
    required this.valueText,
    required this.hlcText,
    required this.isLwwWinner,
    required this.accentColor,
    required this.buttonKey,
    required this.buttonLabel,
    required this.onSelect,
  });

  final String title;
  final String valueText;
  final String hlcText;
  final bool isLwwWinner;
  final Color accentColor;
  final Key buttonKey;
  final String buttonLabel;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceSm),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(
          color: isLwwWinner ? accentColor : AppColors.border,
          width: isLwwWinner ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            valueText,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'HLC: $hlcText${isLwwWinner ? " • LWW" : ""}',
            style: const TextStyle(
              fontSize: 11,
              fontFamily: 'monospace',
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton(
              key: buttonKey,
              onPressed: onSelect,
              child: Text(buttonLabel),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResolvedConflictTile extends StatelessWidget {
  const _ResolvedConflictTile({required this.conflict});

  final StagedSyncConflict conflict;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: ValueKey<String>('resolved_conflict_${conflict.conflictId}'),
      elevation: 0,
      color: AppColors.primarySoft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.primaryBorder),
      ),
      child: ListTile(
        leading: const Icon(Icons.check_circle, color: AppColors.primary),
        title: Text('${conflict.entityLabel} • ${conflict.fieldLabel}'),
        subtitle: Text(
          'Committed: ${conflict.resolvedDisplayValue} '
          '(${conflict.chosenResolution?.name ?? ""}) • '
          'HLC ${conflict.resolutionHlc?.encode() ?? ""}',
        ),
      ),
    );
  }
}

class _CustomPaiseDialog extends StatefulWidget {
  const _CustomPaiseDialog({required this.conflict});

  final StagedSyncConflict conflict;

  @override
  State<_CustomPaiseDialog> createState() => _CustomPaiseDialogState();
}

class _CustomPaiseDialogState extends State<_CustomPaiseDialog> {
  final TextEditingController _rupeesCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _rupeesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final conflict = widget.conflict;
    return AlertDialog(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'Set Custom ${conflict.fieldLabel}',
        style: const TextStyle(
          fontWeight: FontWeight.w800,
          color: AppColors.primary,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            conflict.entityLabel,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          TextField(
            key: ValueKey<String>(
              'conflict_custom_input_${conflict.conflictId}',
            ),
            controller: _rupeesCtrl,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Amount in ₹ (e.g. 175.00)',
              prefixText: '₹ ',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: ValueKey<String>(
            'conflict_custom_confirm_${conflict.conflictId}',
          ),
          onPressed: () {
            final parsed = double.tryParse(_rupeesCtrl.text.trim());
            if (parsed == null || parsed < 0) {
              setState(() {
                _error = 'Enter a valid non-negative rupee amount.';
              });
              return;
            }
            Navigator.of(context).pop((parsed * 100).round());
          },
          child: const Text('Commit Value'),
        ),
      ],
    );
  }
}
