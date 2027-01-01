// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/stock_audit_tables.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/data/repositories/stock_audit_repository.dart';
import 'package:billbench/services/hardware/scale_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Blind aisle/category cycle-count audit, barcode scan increment,
/// scale-read weight capture, and PIN-approved shrinkage reconciliation (`Phase 162`).
class CycleCountScreen extends ConsumerStatefulWidget {
  const CycleCountScreen({super.key});

  @override
  ConsumerState<CycleCountScreen> createState() => _CycleCountScreenState();
}

class _CycleCountScreenState extends ConsumerState<CycleCountScreen> {
  final TextEditingController _barcodeController = TextEditingController();
  final FocusNode _barcodeFocus = FocusNode();

  int? _selectedSessionId;
  bool _isPosting = false;
  String? _statusMessage;

  @override
  void dispose() {
    _barcodeController.dispose();
    _barcodeFocus.dispose();
    super.dispose();
  }

  Future<void> _openStartSessionDialog() async {
    final actor = ref.read(effectiveStaffActorProvider);
    final result = await showModalBottomSheet<_StartAuditDialogResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext dialogContext) => const _StartAuditDialog(),
    );
    if (result == null || !mounted) return;

    try {
      final created = await ref.read(stockAuditRepositoryProvider).createSession(
            CreateCycleCountInput(
              scope: result.scope,
              aisleLabel: result.aisleLabel,
              blindMode: result.blindMode,
              createdByStaffId: actor.id,
              createdByName: actor.name,
            ),
          );
      if (!mounted) return;
      setState(() {
        _selectedSessionId = created.session.id;
        _statusMessage =
            'Started ${created.session.auditNo} (${created.lines.length} SKUs).';
      });
    } on AppFailure catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      );
    }
  }

  Future<void> _handleBarcodeSubmit(int sessionId, String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

    try {
      final hit = await ref
          .read(stockAuditRepositoryProvider)
          .incrementByBarcode(sessionId: sessionId, rawBarcode: trimmed);
      if (!mounted) return;
      _barcodeController.clear();
      _barcodeFocus.requestFocus();
      final totalStr = QuantityFormatter.format(
        hit.line.countedQty ?? 0,
        hit.unit,
      );
      final stepStr = QuantityFormatter.format(hit.addedQty, hit.unit);
      setState(() {
        _statusMessage =
            'Scanned ${hit.product.name} (+$stepStr -> $totalStr)';
      });
    } on AppFailure catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      );
    }
  }

  Future<void> _openCountLineSheet(
    StockAuditSessionDetail detail,
    StockAuditLineDetail item,
  ) async {
    if (detail.status != StockAuditStatus.counting) return;
    final nextQty = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.radiusLg),
        ),
      ),
      builder: (BuildContext sheetContext) => _CountLineSheet(
        item: item,
        blindMode: detail.session.blindMode,
      ),
    );
    if (nextQty == null || !mounted) return;

    try {
      await ref.read(stockAuditRepositoryProvider).setLineCount(
            sessionId: detail.session.id,
            productId: item.line.productId,
            countedQty: nextQty,
          );
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Counted ${item.line.productNameSnapshot}: ${QuantityFormatter.format(nextQty, item.unit)}';
      });
    } on AppFailure catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      );
    }
  }

  Future<void> _promptPinAndRevealOrReconcile({
    required StockAuditSessionDetail detail,
    required bool reconcile,
  }) async {
    if (_isPosting) return;

    final verified = await _showPinApprovalDialog(
      title: reconcile
          ? 'PIN Approval Required'
          : 'PIN Required to Reveal System Stock',
      subtitle: reconcile
          ? 'Enter Shopkeeper PIN to post stock adjustments & P&L shrinkage entries for ${detail.session.auditNo}.'
          : 'Enter Shopkeeper PIN to reveal expected stock and cost variances.',
    );
    if (verified != true || !mounted) return;

    setState(() => _isPosting = true);
    try {
      final repo = ref.read(stockAuditRepositoryProvider);
      if (!reconcile) {
        await repo.revealBlindSession(detail.session.id);
        if (!mounted) return;
        setState(() {
          _statusMessage = 'Revealed expected stock for ${detail.session.auditNo}.';
        });
        return;
      }

      final actor = ref.read(effectiveStaffActorProvider);
      final res = await repo.reconcileSession(
        sessionId: detail.session.id,
        approvedByStaffId: actor.id,
        approvedByName: actor.name,
      );
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Reconciled ${res.session.auditNo}: ${res.adjustedLineCount} adjusted, '
            '${res.writeoffCount} shrinkage loss (${PaiseFormatter.format(res.totalShrinkageLossPaise)}).';
      });
    } on AppFailure catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      );
    } finally {
      if (mounted) {
        setState(() => _isPosting = false);
      }
    }
  }

  Future<bool?> _showPinApprovalDialog({
    required String title,
    required String subtitle,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext dialogContext) => _PinApprovalDialog(
        title: title,
        subtitle: subtitle,
        verifyPin: (String pin) => ref.read(pinVerifierProvider)(pin),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sessionsAsync = ref.watch(stockAuditSessionsProvider);
    final sessions = sessionsAsync.asData?.value ?? const <StockAuditSessionRow>[];
    final activeSessionId = _selectedSessionId ??
        (sessions.isNotEmpty ? sessions.first.id : null);

    final detailAsync = activeSessionId == null
        ? const AsyncData<StockAuditSessionDetail?>(null)
        : ref.watch(stockAuditSessionDetailProvider(activeSessionId));
    final currentDetail = detailAsync.asData?.value;
    final canReconcile = currentDetail != null &&
        currentDetail.status == StockAuditStatus.counting &&
        currentDetail.summary.countedLines > 0;

    return AppShell(
      title: 'Cycle Count Audit',
      useScreenPadding: false,
      actions: <Widget>[
        Padding(
          padding: const EdgeInsets.only(right: AppTokens.spaceSm),
          child: CounterButton(
            key: const ValueKey<String>('cycle_count_new_btn'),
            label: 'New Audit',
            icon: Icons.add,
            variant: CounterButtonVariant.secondary,
            onPressed: () => unawaited(_openStartSessionDialog()),
          ),
        ),
      ],
      bottomCta: canReconcile
          ? CounterButton.primaryCta(
              key: const ValueKey<String>('cycle_count_reconcile_btn'),
              label:
                  'Approve & Post (${currentDetail.summary.countedLines}/${currentDetail.summary.totalLines})',
              icon: Icons.verified_user_outlined,
              isLoading: _isPosting,
              onPressed: () => unawaited(
                _promptPinAndRevealOrReconcile(
                  detail: currentDetail,
                  reconcile: true,
                ),
              ),
            )
          : null,
      body: sessionsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object err, StackTrace _) => Center(
          child: Text('Could not load cycle-count audits: $err'),
        ),
        data: (List<StockAuditSessionRow> sessionList) {
          if (sessionList.isEmpty) {
            return _EmptyCycleCountView(
              onStartAudit: () => unawaited(_openStartSessionDialog()),
            );
          }

          return Column(
            children: <Widget>[
              _SessionSelectorBar(
                sessions: sessionList,
                selectedSessionId: activeSessionId!,
                onSelect: (int id) => setState(() {
                  _selectedSessionId = id;
                  _statusMessage = null;
                }),
              ),
              if (_statusMessage != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.screenMargin,
                    AppTokens.spaceXs,
                    AppTokens.screenMargin,
                    0,
                  ),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.spaceMd,
                      vertical: AppTokens.spaceSm,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.infoSoft,
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      border: Border.all(color: AppColors.infoBorder),
                    ),
                    child: Text(
                      _statusMessage!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.info,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ),
              Expanded(
                child: detailAsync.when(
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (Object err, StackTrace _) => Center(
                    child: Text('Could not load session details: $err'),
                  ),
                  data: (StockAuditSessionDetail? detail) {
                    if (detail == null) {
                      return const Center(child: Text('Select an audit session.'));
                    }
                    return _AuditSessionBody(
                      detail: detail,
                      barcodeController: _barcodeController,
                      barcodeFocus: _barcodeFocus,
                      onScanSubmit: (String code) =>
                          unawaited(_handleBarcodeSubmit(detail.session.id, code)),
                      onRevealBlind: detail.session.blindMode &&
                              detail.status == StockAuditStatus.counting
                          ? () => unawaited(
                                _promptPinAndRevealOrReconcile(
                                  detail: detail,
                                  reconcile: false,
                                ),
                              )
                          : null,
                      onTapLine: (StockAuditLineDetail item) =>
                          unawaited(_openCountLineSheet(detail, item)),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SessionSelectorBar extends StatelessWidget {
  const _SessionSelectorBar({
    required this.sessions,
    required this.selectedSessionId,
    required this.onSelect,
  });

  final List<StockAuditSessionRow> sessions;
  final int selectedSessionId;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceXs,
        AppTokens.screenMargin,
        AppTokens.spaceSm,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.borderSubtle)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: sessions.map((StockAuditSessionRow s) {
            final status = StockAuditStatus.fromDbValue(s.status);
            final label = s.aisleLabel != null
                ? '${s.auditNo} (${s.aisleLabel})'
                : '${s.auditNo} • ${status.displayLabel}';
            return Padding(
              padding: const EdgeInsets.only(right: AppTokens.spaceXs),
              child: ChoiceChip(
                key: ValueKey<String>('cycle_session_chip_${s.id}'),
                label: Text(label),
                selected: s.id == selectedSessionId,
                onSelected: (_) => onSelect(s.id),
              ),
            );
          }).toList(growable: false),
        ),
      ),
    );
  }
}

class _AuditSessionBody extends StatelessWidget {
  const _AuditSessionBody({
    required this.detail,
    required this.barcodeController,
    required this.barcodeFocus,
    required this.onScanSubmit,
    required this.onTapLine,
    this.onRevealBlind,
  });

  final StockAuditSessionDetail detail;
  final TextEditingController barcodeController;
  final FocusNode barcodeFocus;
  final ValueChanged<String> onScanSubmit;
  final ValueChanged<StockAuditLineDetail> onTapLine;
  final VoidCallback? onRevealBlind;

  @override
  Widget build(BuildContext context) {
    final isCounting = detail.status == StockAuditStatus.counting;
    final blind = detail.session.blindMode;

    return ListView(
      key: const ValueKey<String>('cycle_count_lines_list'),
      padding: const EdgeInsets.all(AppTokens.screenMargin),
      children: <Widget>[
        _SessionHeaderCard(
          detail: detail,
          onRevealBlind: onRevealBlind,
        ),
        if (isCounting) ...<Widget>[
          const SizedBox(height: AppTokens.spaceMd),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('cycle_count_barcode_field'),
                  controller: barcodeController,
                  focusNode: barcodeFocus,
                  textInputAction: TextInputAction.done,
                  onSubmitted: onScanSubmit,
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: 'Scan Barcode / SP Code (+1)',
                    hintText: 'Scan item to increment count',
                    prefixIcon: const Icon(Icons.qr_code_scanner),
                    filled: true,
                    fillColor: AppColors.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              CounterButton(
                key: const ValueKey<String>('cycle_count_scan_add_btn'),
                label: 'Scan',
                icon: Icons.add,
                onPressed: () => onScanSubmit(barcodeController.text),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppTokens.spaceMd),
        ...detail.lines.map(
          (StockAuditLineDetail item) => Padding(
            padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
            child: _AuditLineCard(
              item: item,
              blindMode: blind,
              interactive: isCounting,
              onTap: () => onTapLine(item),
            ),
          ),
        ),
      ],
    );
  }
}

class _SessionHeaderCard extends StatelessWidget {
  const _SessionHeaderCard({
    required this.detail,
    this.onRevealBlind,
  });

  final StockAuditSessionDetail detail;
  final VoidCallback? onRevealBlind;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final s = detail.summary;
    final blind = detail.session.blindMode;

    return Container(
      key: const ValueKey<String>('cycle_count_summary_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  detail.session.aisleLabel != null
                      ? '${detail.session.auditNo} — ${detail.session.aisleLabel}'
                      : '${detail.session.auditNo} (${detail.scope.displayLabel})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    color: AppColors.textOnAccent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.spaceSm,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: AppColors.secondary,
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                ),
                child: Text(
                  blind ? 'Blind Count' : detail.status.displayLabel,
                  style: textTheme.labelSmall?.copyWith(
                    color: AppColors.textOnAccent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Text(
            'Counted ${s.countedLines} of ${s.totalLines} SKUs',
            style: textTheme.titleMedium?.copyWith(
              color: AppColors.cream,
              fontWeight: FontWeight.w800,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppTokens.radiusPill),
            child: SizedBox(
              height: 6,
              child: LinearProgressIndicator(
                value: s.totalLines > 0
                    ? (s.countedLines / s.totalLines).clamp(0.0, 1.0)
                    : 0.0,
                backgroundColor: Colors.white.withValues(alpha: 0.16),
                valueColor:
                    const AlwaysStoppedAnimation<Color>(AppColors.accent),
              ),
            ),
          ),
          if (!blind) ...<Widget>[
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Shrinkage: ${PaiseFormatter.format(s.totalShrinkageLossPaise)} (${s.shrinkageCount}) • '
              'Surplus: ${PaiseFormatter.format(s.totalSurplusPaise)} (${s.surplusCount})',
              key: const ValueKey<String>('cycle_count_variance_totals'),
              style: textTheme.bodySmall?.copyWith(color: AppColors.cream),
            ),
          ] else if (onRevealBlind != null) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            Align(
              alignment: Alignment.centerLeft,
              child: CounterButton(
                key: const ValueKey<String>('cycle_count_reveal_btn'),
                label: 'Reveal Variances (PIN)',
                icon: Icons.visibility_outlined,
                variant: CounterButtonVariant.tonal,
                onPressed: onRevealBlind,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AuditLineCard extends StatelessWidget {
  const _AuditLineCard({
    required this.item,
    required this.blindMode,
    required this.interactive,
    required this.onTap,
  });

  final StockAuditLineDetail item;
  final bool blindMode;
  final bool interactive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final line = item.line;
    final countedText = item.isCounted
        ? QuantityFormatter.format(line.countedQty!, item.unit)
        : 'Not counted';

    final String varianceBadge;
    final Color badgeBg;
    final Color badgeFg;
    if (blindMode || !item.isCounted) {
      varianceBadge = item.isCounted ? 'Counted' : 'Pending';
      badgeBg = item.isCounted ? AppColors.infoSoft : AppColors.surfaceMuted;
      badgeFg = item.isCounted ? AppColors.info : AppColors.textSecondary;
    } else if (line.varianceQty < 0) {
      varianceBadge =
          '${QuantityFormatter.format(line.varianceQty, item.unit)} (${PaiseFormatter.format(-line.signedVarianceValuePaise)} loss)';
      badgeBg = AppColors.dangerSoft;
      badgeFg = AppColors.danger;
    } else if (line.varianceQty > 0) {
      varianceBadge =
          '+${QuantityFormatter.format(line.varianceQty, item.unit)}';
      badgeBg = AppColors.successSoft;
      badgeFg = AppColors.success;
    } else {
      varianceBadge = 'Exact Match';
      badgeBg = AppColors.successSoft;
      badgeFg = AppColors.success;
    }

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      child: InkWell(
        key: ValueKey<String>('cycle_count_line_${line.productId}'),
        onTap: interactive ? onTap : null,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        child: Container(
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      line.productNameSnapshot,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceXs),
                    Wrap(
                      spacing: AppTokens.spaceSm,
                      runSpacing: AppTokens.spaceXs,
                      children: <Widget>[
                        Text(
                          'Counted: $countedText',
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (!blindMode)
                          Text(
                            'System: ${QuantityFormatter.format(line.expectedQty, item.unit)}',
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.spaceXs),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppTokens.spaceSm,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius:
                            BorderRadius.circular(AppTokens.radiusPill),
                      ),
                      child: Text(
                        varianceBadge,
                        style: textTheme.labelSmall?.copyWith(
                          color: badgeFg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (interactive)
                const Icon(
                  Icons.edit_outlined,
                  color: AppColors.textSecondary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyCycleCountView extends StatelessWidget {
  const _EmptyCycleCountView({required this.onStartAudit});

  final VoidCallback onStartAudit;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceXl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.fact_check_outlined,
              size: 56,
              color: AppColors.secondary,
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Text(
              'No Cycle Count Audits Yet',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'Start a blind aisle count with barcode scanning and weighing-scale capture.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceLg),
            CounterButton(
              key: const ValueKey<String>('cycle_count_empty_start_btn'),
              label: 'Start Blind Cycle Count',
              icon: Icons.play_arrow_outlined,
              onPressed: onStartAudit,
            ),
          ],
        ),
      ),
    );
  }
}

class _StartAuditDialogResult {
  const _StartAuditDialogResult({
    required this.aisleLabel,
    required this.scope,
    required this.blindMode,
  });

  final String? aisleLabel;
  final StockAuditScope scope;
  final bool blindMode;
}

class _StartAuditDialog extends StatefulWidget {
  const _StartAuditDialog();

  @override
  State<_StartAuditDialog> createState() => _StartAuditDialogState();
}

class _StartAuditDialogState extends State<_StartAuditDialog> {
  final TextEditingController _aisleController = TextEditingController();
  StockAuditScope _scope = StockAuditScope.allActive;
  bool _blindMode = true;

  @override
  void dispose() {
    _aisleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Material(
      color: AppColors.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppTokens.spaceLg,
          12,
          AppTokens.spaceLg,
          AppTokens.spaceLg + bottomInset,
        ),
        child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  ),
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Text(
                'Start Cycle Count',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              TextField(
                key: const ValueKey<String>('cycle_start_aisle_field'),
                controller: _aisleController,
                decoration: const InputDecoration(
                  labelText: 'Aisle / Section (optional)',
                  hintText: 'e.g. Rack A / Dairy',
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Wrap(
                spacing: 6,
                children: <StockAuditScope>[
                  StockAuditScope.allActive,
                  StockAuditScope.lowStock,
                ]
                    .map(
                      (StockAuditScope s) => ChoiceChip(
                        key: ValueKey<String>('cycle_scope_${s.dbValue}'),
                        label: Text(s.displayLabel),
                        selected: _scope == s,
                        selectedColor: AppColors.primary,
                        checkmarkColor: Colors.white,
                        labelStyle: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: _scope == s
                              ? Colors.white
                              : AppColors.textPrimary,
                        ),
                        onSelected: (_) => setState(() => _scope = s),
                      ),
                    )
                    .toList(growable: false),
              ),
              const SizedBox(height: AppTokens.spaceSm),
              SwitchListTile(
                key: const ValueKey<String>('cycle_blind_mode_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Blind Count Mode'),
                subtitle: const Text(
                  'Hide expected system stock until PIN reveal',
                ),
                value: _blindMode,
                onChanged: (bool value) => setState(() => _blindMode = value),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Row(
                children: <Widget>[
                  Expanded(
                    child: SizedBox(
                      height: AppTokens.minTouchTarget,
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                          side: const BorderSide(color: AppColors.border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  Expanded(
                    child: SizedBox(
                      height: AppTokens.minTouchTarget,
                      child: FilledButton(
                        key: const ValueKey<String>('cycle_start_confirm_btn'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () => Navigator.of(context).pop(
                          _StartAuditDialogResult(
                            aisleLabel: _aisleController.text,
                            scope: _scope,
                            blindMode: _blindMode,
                          ),
                        ),
                        child: const Text(
                          'Start Audit',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _CountLineSheet extends ConsumerStatefulWidget {
  const _CountLineSheet({
    required this.item,
    required this.blindMode,
  });

  final StockAuditLineDetail item;
  final bool blindMode;

  @override
  ConsumerState<_CountLineSheet> createState() => _CountLineSheetState();
}

class _CountLineSheetState extends ConsumerState<_CountLineSheet> {
  late final TextEditingController _qtyController;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final existing = widget.item.line.countedQty;
    if (existing == null) {
      _qtyController = TextEditingController();
    } else if (widget.item.unit == ProductUnit.piece) {
      _qtyController = TextEditingController(text: '$existing');
    } else {
      // Display kg/L decimal cleanly cleanly for counter entry.
      final whole = existing ~/ 1000;
      final rem = existing % 1000;
      _qtyController = TextEditingController(
        text: rem == 0
            ? '$whole'
            : '$whole.${rem.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '')}',
      );
    }
  }

  @override
  void dispose() {
    _qtyController.dispose();
    super.dispose();
  }

  void _applyBaseQty(int baseQty) {
    final unit = widget.item.unit;
    if (unit == ProductUnit.piece) {
      _qtyController.text = '$baseQty';
    } else {
      final whole = baseQty ~/ 1000;
      final rem = baseQty % 1000;
      _qtyController.text = rem == 0
          ? '$whole'
          : '$whole.${rem.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '')}';
    }
    setState(() => _errorText = null);
  }

  void _save() {
    final parsed = QuantityFormatter.parseToBaseUnit(
      _qtyController.text,
      unit: widget.item.unit,
    );
    if (parsed == null || parsed < 0) {
      setState(() => _errorText = 'Enter a valid non-negative quantity.');
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.item.unit;
    final scaleState = ref.watch(scaleManagerProvider);
    final scaleGrams = scaleState.capturableGrams;
    final isWeighable = unit != ProductUnit.piece;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceLg,
        AppTokens.screenMargin,
        MediaQuery.of(context).viewInsets.bottom + AppTokens.spaceLg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            widget.item.line.productNameSnapshot,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          if (!widget.blindMode) ...<Widget>[
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Expected system stock: ${QuantityFormatter.format(widget.item.line.expectedQty, unit)}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
          ],
          const SizedBox(height: AppTokens.spaceMd),
          TextField(
            key: const ValueKey<String>('cycle_count_qty_input'),
            controller: _qtyController,
            autofocus: true,
            keyboardType: TextInputType.numberWithOptions(
              decimal: unit != ProductUnit.piece,
            ),
            decoration: InputDecoration(
              labelText: 'Physical Count (${unit.shortLabel})',
              errorText: _errorText,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              ),
            ),
          ),
          if (isWeighable) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceSm),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.scale_outlined, color: AppColors.primary),
                  const SizedBox(width: AppTokens.spaceSm),
                  Expanded(
                    child: Text(
                      scaleGrams != null
                          ? 'Stable Scale: ${QuantityFormatter.format(scaleGrams, unit)}'
                          : 'Waiting for stable digital scale reading',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  CounterButton(
                    key: const ValueKey<String>(
                      'cycle_count_capture_scale_btn',
                    ),
                    label: 'Capture Scale',
                    variant: CounterButtonVariant.secondary,
                    onPressed:
                        scaleGrams == null ? null : () => _applyBaseQty(scaleGrams),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppTokens.spaceMd),
          CounterButton.primaryCta(
            key: const ValueKey<String>('cycle_count_save_line_btn'),
            label: 'Save Count',
            icon: Icons.check,
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}

class _PinApprovalDialog extends StatefulWidget {
  const _PinApprovalDialog({
    required this.title,
    required this.subtitle,
    required this.verifyPin,
  });

  final String title;
  final String subtitle;
  final Future<bool> Function(String pin) verifyPin;

  @override
  State<_PinApprovalDialog> createState() => _PinApprovalDialogState();
}

class _PinApprovalDialogState extends State<_PinApprovalDialog> {
  final TextEditingController _pinController = TextEditingController();
  String? _error;
  bool _verifying = false;
  bool _obscure = true;

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final pin = _pinController.text.trim();
    if (pin.isEmpty) {
      setState(() => _error = 'Enter Shopkeeper PIN.');
      return;
    }
    setState(() {
      _verifying = true;
      _error = null;
    });
    final ok = await widget.verifyPin(pin);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _verifying = false;
        _error = 'Incorrect PIN.';
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Material(
      color: AppColors.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppTokens.spaceLg,
          12,
          AppTokens.spaceLg,
          AppTokens.spaceLg + bottomInset,
        ),
        child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                ),
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Row(
              children: <Widget>[
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.cream,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.lock_outline_rounded,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              widget.subtitle,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            TextField(
              key: const ValueKey<String>('cycle_count_pin_input'),
              controller: _pinController,
              obscureText: _obscure,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Shopkeeper PIN',
                prefixIcon: const Icon(Icons.pin_outlined),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
                errorText: _error,
              ),
              onSubmitted: (_) => unawaited(_submit()),
            ),
            const SizedBox(height: AppTokens.spaceLg),
            Row(
              children: <Widget>[
                Expanded(
                  child: SizedBox(
                    height: AppTokens.minTouchTarget,
                    child: OutlinedButton(
                      onPressed: _verifying
                          ? null
                          : () => Navigator.of(context).pop(false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        side: const BorderSide(color: AppColors.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: SizedBox(
                    height: AppTokens.minTouchTarget,
                    child: FilledButton(
                      key: const ValueKey<String>('cycle_count_pin_confirm_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _verifying ? null : () => unawaited(_submit()),
                      child: Text(
                        _verifying ? 'Verifying...' : 'Approve',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      ),
    );
  }
}
