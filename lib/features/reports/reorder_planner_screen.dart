// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/reports_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/inventory/reorder_forecaster.dart';
import 'package:billbench/features/products/low_stock_screen.dart';
import 'package:billbench/features/products/po_preview_sheet.dart';
import 'package:billbench/services/printer/purchase_order_pdf_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// View tab mode inside [ReorderPlannerScreen].
enum _PlannerViewMode {
  bySupplier('By Supplier'),
  allSkus('All SKUs');

  const _PlannerViewMode(this.label);

  final String label;
}

/// PIN & RBAC protected Weighted Moving-Average velocity and smart supplier
/// reorder forecasting screen (`Phase 161`).
class ReorderPlannerScreen extends ConsumerStatefulWidget {
  const ReorderPlannerScreen({super.key});

  @override
  ConsumerState<ReorderPlannerScreen> createState() =>
      _ReorderPlannerScreenState();
}

class _ReorderPlannerScreenState extends ConsumerState<ReorderPlannerScreen> {
  final TextEditingController _budgetController = TextEditingController();

  int _lookbackDays = 28;
  int _targetCoverDays = 7;
  bool _excludeStockoutDays = true;
  int? _budgetCeilingPaise;
  _PlannerViewMode _viewMode = _PlannerViewMode.bySupplier;

  @override
  void dispose() {
    _budgetController.dispose();
    super.dispose();
  }

  ReorderPlanQuery get _query => ReorderPlanQuery(
        lookbackDays: _lookbackDays,
        targetCoverDays: _targetCoverDays,
        excludeStockoutDays: _excludeStockoutDays,
        budgetCeilingPaise: _budgetCeilingPaise,
      );

  void _onBudgetChanged(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      if (_budgetCeilingPaise != null) {
        setState(() => _budgetCeilingPaise = null);
      }
      return;
    }
    final parsed = PaiseFormatter.parseInput(trimmed);
    if (parsed != null && parsed >= 0 && parsed != _budgetCeilingPaise) {
      setState(() => _budgetCeilingPaise = parsed);
    }
  }

  void _applyBudgetPreset(int paise) {
    _budgetController.text = '${paise ~/ 100}';
    setState(() => _budgetCeilingPaise = paise);
  }

  void _clearBudget() {
    _budgetController.clear();
    if (_budgetCeilingPaise != null) {
      setState(() => _budgetCeilingPaise = null);
    }
  }

  Future<void> _shareSupplierGroup(SupplierReorderGroup group) async {
    final shopName = ref.read(shopProfileProvider).asData?.value?.name;
    final text = ReorderForecaster.formatSupplierShareText(
      group,
      shopName: shopName,
    );
    try {
      await ref.read(lowStockShareProvider)(text);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open share sheet.')),
      );
    }
  }

  Future<void> _openSupplierPoSheet(SupplierReorderGroup group) async {
    final shop = ref.read(shopProfileProvider).asData?.value;
    final now = ref.read(appClockProvider).now();
    final dateSlug = AppDates.formatBusinessDate(now).replaceAll('-', '');
    final poNumber = 'PO-$dateSlug-${group.supplierId ?? 0}';
    final draft = PurchaseOrderDraft.fromSupplierGroup(
      group: group,
      poNumber: poNumber,
      issuedAt: now,
      shopName: shop?.name ?? 'BillBench Shop',
      shopPhone: shop?.phone,
      shopAddress: shop?.address,
    );
    await PoPreviewSheet.show(context, draft: draft);
  }

  @override
  Widget build(BuildContext context) {
    final planAsync = ref.watch(reorderPlanProvider(_query));

    return AppShell(
      title: 'Smart Reorder Planner',
      useScreenPadding: false,
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('reorder_planner_low_stock_btn'),
          tooltip: 'Low Stock Alerts',
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(
            Icons.warning_amber_rounded,
            color: AppColors.primary,
          ),
          onPressed: () => unawaited(AppRouter.goToLowStock(context)),
        ),
      ],
      body: Column(
        children: <Widget>[
          _ControlsHeader(
            lookbackDays: _lookbackDays,
            targetCoverDays: _targetCoverDays,
            excludeStockoutDays: _excludeStockoutDays,
            viewMode: _viewMode,
            budgetController: _budgetController,
            budgetCeilingPaise: _budgetCeilingPaise,
            onLookbackChanged: (int days) =>
                setState(() => _lookbackDays = days),
            onCoverChanged: (int days) =>
                setState(() => _targetCoverDays = days),
            onExcludeStockoutsChanged: (bool value) =>
                setState(() => _excludeStockoutDays = value),
            onViewModeChanged: (_PlannerViewMode mode) =>
                setState(() => _viewMode = mode),
            onBudgetChanged: _onBudgetChanged,
            onApplyBudgetPreset: _applyBudgetPreset,
            onClearBudget: _clearBudget,
          ),
          Expanded(
            child: planAsync.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
              error: (Object error, StackTrace _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppTokens.screenMargin),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        'Could not calculate reorder forecast: $error',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.danger,
                            ),
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      CounterButton(
                        label: 'Retry',
                        variant: CounterButtonVariant.secondary,
                        onPressed: () =>
                            ref.invalidate(reorderPlanProvider(_query)),
                      ),
                    ],
                  ),
                ),
              ),
              data: (ReorderPlanSummary plan) => _PlannerBody(
                plan: plan,
                viewMode: _viewMode,
                onShareGroup: (SupplierReorderGroup group) =>
                    unawaited(_shareSupplierGroup(group)),
                onOpenPoSheet: (SupplierReorderGroup group) =>
                    unawaited(_openSupplierPoSheet(group)),
                onRestockProduct: (int productId) => unawaited(
                  AppRouter.goToStockIn(
                    context,
                    args: StockInArgs(initialProductId: productId),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ControlsHeader extends StatelessWidget {
  const _ControlsHeader({
    required this.lookbackDays,
    required this.targetCoverDays,
    required this.excludeStockoutDays,
    required this.viewMode,
    required this.budgetController,
    required this.budgetCeilingPaise,
    required this.onLookbackChanged,
    required this.onCoverChanged,
    required this.onExcludeStockoutsChanged,
    required this.onViewModeChanged,
    required this.onBudgetChanged,
    required this.onApplyBudgetPreset,
    required this.onClearBudget,
  });

  final int lookbackDays;
  final int targetCoverDays;
  final bool excludeStockoutDays;
  final _PlannerViewMode viewMode;
  final TextEditingController budgetController;
  final int? budgetCeilingPaise;
  final ValueChanged<int> onLookbackChanged;
  final ValueChanged<int> onCoverChanged;
  final ValueChanged<bool> onExcludeStockoutsChanged;
  final ValueChanged<_PlannerViewMode> onViewModeChanged;
  final ValueChanged<String> onBudgetChanged;
  final ValueChanged<int> onApplyBudgetPreset;
  final VoidCallback onClearBudget;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceXs,
        AppTokens.screenMargin,
        AppTokens.spaceMd,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          bottom: BorderSide(color: AppColors.borderSubtle),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                Text(
                  'Window:',
                  style: textTheme.labelMedium?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                ...ReorderForecastPolicy.lookbackPresets.map(
                  (int days) => Padding(
                    padding: const EdgeInsets.only(right: AppTokens.spaceXs),
                    child: ChoiceChip(
                      key: ValueKey<String>('reorder_lookback_${days}d'),
                      label: Text('${days}D'),
                      selected: lookbackDays == days,
                      onSelected: (_) => onLookbackChanged(days),
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Text(
                  'Cover:',
                  style: textTheme.labelMedium?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                ...ReorderForecastPolicy.targetCoverPresets.map(
                  (int days) => Padding(
                    padding: const EdgeInsets.only(right: AppTokens.spaceXs),
                    child: ChoiceChip(
                      key: ValueKey<String>('reorder_cover_${days}d'),
                      label: Text('${days}D'),
                      selected: targetCoverDays == days,
                      onSelected: (_) => onCoverChanged(days),
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('reorder_budget_field'),
                  controller: budgetController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: onBudgetChanged,
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: 'Budget Ceiling (₹, optional)',
                    hintText: 'e.g. 5000',
                    prefixText: '₹ ',
                    filled: true,
                    fillColor: AppColors.background,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    ),
                    suffixIcon: budgetCeilingPaise == null
                        ? null
                        : IconButton(
                            key: const ValueKey<String>(
                              'reorder_budget_clear_btn',
                            ),
                            tooltip: 'Clear budget cap',
                            constraints: const BoxConstraints(
                              minWidth: AppTokens.minTouchTarget,
                              minHeight: AppTokens.minTouchTarget,
                            ),
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: onClearBudget,
                          ),
                  ),
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              FilterChip(
                key: const ValueKey<String>('reorder_exclude_stockouts_chip'),
                label: const Text('Skip Stockouts'),
                selected: excludeStockoutDays,
                onSelected: onExcludeStockoutsChanged,
                materialTapTargetSize: MaterialTapTargetSize.padded,
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                ..._PlannerViewMode.values.map(
                  (_PlannerViewMode mode) => Padding(
                    padding: const EdgeInsets.only(right: AppTokens.spaceXs),
                    child: ChoiceChip(
                      key: ValueKey<String>('reorder_view_${mode.name}'),
                      label: Text(mode.label),
                      selected: viewMode == mode,
                      onSelected: (_) => onViewModeChanged(mode),
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                ActionChip(
                  key: const ValueKey<String>('reorder_budget_preset_2000'),
                  label: const Text('₹2,000'),
                  onPressed: () => onApplyBudgetPreset(200000),
                ),
                const SizedBox(width: AppTokens.spaceXs),
                ActionChip(
                  key: const ValueKey<String>('reorder_budget_preset_5000'),
                  label: const Text('₹5,000'),
                  onPressed: () => onApplyBudgetPreset(500000),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlannerBody extends StatelessWidget {
  const _PlannerBody({
    required this.plan,
    required this.viewMode,
    required this.onShareGroup,
    required this.onOpenPoSheet,
    required this.onRestockProduct,
  });

  final ReorderPlanSummary plan;
  final _PlannerViewMode viewMode;
  final ValueChanged<SupplierReorderGroup> onShareGroup;
  final ValueChanged<SupplierReorderGroup> onOpenPoSheet;
  final ValueChanged<int> onRestockProduct;

  @override
  Widget build(BuildContext context) {
    if (plan.totalSkusEvaluated == 0) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(AppTokens.spaceXl),
          child: Text('No active products available for demand forecasting.'),
        ),
      );
    }

    final showSuppliers = viewMode == _PlannerViewMode.bySupplier;
    final hasActionable = plan.actionableSkuCount > 0;

    return ListView(
      key: const ValueKey<String>('reorder_planner_list'),
      padding: const EdgeInsets.all(AppTokens.screenMargin),
      children: <Widget>[
        _SummaryMetricsCard(plan: plan),
        const SizedBox(height: AppTokens.spaceMd),
        if (showSuppliers && !hasActionable)
          const _NoReordersNeededCard()
        else if (showSuppliers)
          ...plan.supplierGroups.map(
            (SupplierReorderGroup group) => Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.spaceMd),
              child: _SupplierGroupCard(
                group: group,
                onShare: () => onShareGroup(group),
                onOpenPo: () => onOpenPoSheet(group),
                onRestockProduct: onRestockProduct,
              ),
            ),
          )
        else
          ...plan.allRecommendations.map(
            (SkuReorderRecommendation rec) => Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
              child: _SkuForecastCard(
                recommendation: rec,
                onRestock: () => onRestockProduct(rec.input.productId),
              ),
            ),
          ),
      ],
    );
  }
}

class _SummaryMetricsCard extends StatelessWidget {
  const _SummaryMetricsCard({required this.plan});

  final ReorderPlanSummary plan;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const ValueKey<String>('reorder_summary_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Expanded(
                child: Text(
                  plan.hasBudgetCeiling
                      ? 'Budget-Fitted Order'
                      : 'Suggested Restock Plan',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelLarge?.copyWith(
                    color: AppColors.cream,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Text(
                '${plan.actionableSkuCount} SKUs',
                style: textTheme.labelLarge?.copyWith(
                  color: AppColors.textOnAccent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            PaiseFormatter.format(plan.totalAllocatedCostPaise),
            key: const ValueKey<String>('reorder_total_allocated_text'),
            style: textTheme.headlineMedium?.copyWith(
              color: AppColors.textOnAccent,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (plan.hasBudgetCeiling) ...<Widget>[
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Cap ${PaiseFormatter.format(plan.budgetCeilingPaise!)} • '
              'Remaining ${PaiseFormatter.format(plan.remainingBudgetPaise ?? 0)}'
              '${plan.totalDeferredCostPaise > 0 ? ' • Deferred ${PaiseFormatter.format(plan.totalDeferredCostPaise)}' : ''}',
              key: const ValueKey<String>('reorder_budget_breakdown_text'),
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.cream,
              ),
            ),
          ],
          const SizedBox(height: AppTokens.spaceSm),
          Wrap(
            spacing: AppTokens.spaceSm,
            runSpacing: AppTokens.spaceXs,
            children: <Widget>[
              _HeaderStatBadge(
                label: 'Critical: ${plan.criticalSkuCount}',
                highlight: plan.criticalSkuCount > 0,
              ),
              _HeaderStatBadge(
                label: 'Soon: ${plan.reorderSoonSkuCount}',
              ),
              _HeaderStatBadge(
                label: 'Suppliers: ${plan.supplierGroups.length}',
              ),
              if (plan.totalExcludedStockoutDays > 0)
                _HeaderStatBadge(
                  label:
                      'Stockout days skipped: ${plan.totalExcludedStockoutDays}',
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeaderStatBadge extends StatelessWidget {
  const _HeaderStatBadge({
    required this.label,
    this.highlight = false,
  });

  final String label;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceSm,
        vertical: AppTokens.spaceXs,
      ),
      decoration: BoxDecoration(
        color: highlight
            ? AppColors.dangerSoft
            : AppColors.secondary.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: highlight ? AppColors.danger : AppColors.textOnAccent,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

class _NoReordersNeededCard extends StatelessWidget {
  const _NoReordersNeededCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: AppColors.successSoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: AppColors.successBorder),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.check_circle_outline, color: AppColors.success),
          const SizedBox(width: AppTokens.spaceMd),
          Expanded(
            child: Text(
              'All active SKUs have healthy days-of-cover for the selected horizon.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.success,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SupplierGroupCard extends StatelessWidget {
  const _SupplierGroupCard({
    required this.group,
    required this.onShare,
    required this.onOpenPo,
    required this.onRestockProduct,
  });

  final SupplierReorderGroup group;
  final VoidCallback onShare;
  final VoidCallback onOpenPo;
  final ValueChanged<int> onRestockProduct;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: ValueKey<String>(
        'reorder_supplier_group_${group.supplierId ?? 'unassigned'}',
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.spaceMd,
              AppTokens.spaceMd,
              AppTokens.spaceSm,
              AppTokens.spaceSm,
            ),
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.local_shipping_outlined,
                  color: AppColors.primary,
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        group.supplierName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleMedium?.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${group.items.length} items • '
                        '${PaiseFormatter.format(group.totalAllocatedCostPaise)}'
                        '${group.deferredCount > 0 ? ' (${group.deferredCount} deferred)' : ''}',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: ValueKey<String>(
                    'reorder_po_supplier_${group.supplierId ?? 'unassigned'}',
                  ),
                  tooltip: 'PO PDF / Print for ${group.supplierName}',
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: const Icon(
                    Icons.picture_as_pdf_outlined,
                    color: AppColors.primary,
                  ),
                  onPressed: onOpenPo,
                ),
                IconButton(
                  key: ValueKey<String>(
                    'reorder_share_supplier_${group.supplierId ?? 'unassigned'}',
                  ),
                  tooltip: 'Share order for ${group.supplierName}',
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: const Icon(
                    Icons.share_outlined,
                    color: AppColors.primary,
                  ),
                  onPressed: onShare,
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.borderSubtle),
          Padding(
            padding: const EdgeInsets.all(AppTokens.spaceSm),
            child: Column(
              children: group.items
                  .map(
                    (SkuReorderRecommendation rec) => Padding(
                      padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                      child: _SkuForecastCard(
                        recommendation: rec,
                        onRestock: () => onRestockProduct(rec.input.productId),
                      ),
                    ),
                  )
                  .toList(growable: false),
            ),
          ),
        ],
      ),
    );
  }
}

class _SkuForecastCard extends StatelessWidget {
  const _SkuForecastCard({
    required this.recommendation,
    required this.onRestock,
  });

  final SkuReorderRecommendation recommendation;
  final VoidCallback onRestock;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final rec = recommendation;
    final input = rec.input;
    final urgencyColors = switch (rec.urgency) {
      ReorderUrgency.critical => (
          bg: AppColors.dangerSoft,
          fg: AppColors.danger,
          border: AppColors.dangerBorder,
        ),
      ReorderUrgency.reorderSoon => (
          bg: AppColors.warningSoft,
          fg: AppColors.warning,
          border: AppColors.warningBorder,
        ),
      ReorderUrgency.healthy => (
          bg: AppColors.successSoft,
          fg: AppColors.success,
          border: AppColors.successBorder,
        ),
      ReorderUrgency.stagnant => (
          bg: AppColors.surfaceMuted,
          fg: AppColors.textSecondary,
          border: AppColors.borderSubtle,
        ),
    };

    final stockStr = QuantityFormatter.format(input.currentStockQty, input.unit);
    final velocityStr = ReorderForecaster.formatVelocity(
      rec.velocityMilliPerDay,
      input.unit,
    );
    final coverStr = ReorderForecaster.formatDaysOfCover(rec.daysOfCoverTenths);

    return Container(
      key: ValueKey<String>('reorder_sku_card_${input.productId}'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  input.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    color: AppColors.textPrimary,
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
                  color: urgencyColors.bg,
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  border: Border.all(color: urgencyColors.border),
                ),
                child: Text(
                  '${rec.urgency.label} • $coverStr',
                  style: textTheme.labelSmall?.copyWith(
                    color: urgencyColors.fg,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Wrap(
            spacing: AppTokens.spaceMd,
            runSpacing: AppTokens.spaceXs,
            children: <Widget>[
              Text(
                'Stock: $stockStr',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              Text(
                'Velocity: $velocityStr',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (rec.excludedStockoutDays > 0)
                Text(
                  '${rec.excludedStockoutDays}d stockout skipped',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.info,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          if (rec.needsReorder) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (rec.budgetStatus ==
                          ReorderBudgetStatus.deferredByBudget)
                        Text(
                          'Budget Deferred (${QuantityFormatter.format(rec.suggestedOrderQty, input.unit)} • ${PaiseFormatter.format(rec.estimatedCostPaise)})',
                          style: textTheme.labelMedium?.copyWith(
                            color: AppColors.warning,
                            fontWeight: FontWeight.w700,
                          ),
                        )
                      else
                        Text(
                          'Order: ${QuantityFormatter.format(rec.allocatedQty, input.unit)} • '
                          '${PaiseFormatter.format(rec.allocatedCostPaise)}'
                          '${rec.budgetStatus == ReorderBudgetStatus.includedPartial ? ' (trimmed from ${QuantityFormatter.format(rec.suggestedOrderQty, input.unit)})' : ''}',
                          style: textTheme.labelLarge?.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                CounterButton(
                  key: ValueKey<String>('reorder_stock_in_${input.productId}'),
                  label: 'Stock In',
                  icon: Icons.add_box_outlined,
                  variant: CounterButtonVariant.secondary,
                  onPressed: onRestock,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
