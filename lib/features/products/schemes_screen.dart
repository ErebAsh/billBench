// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/pricing_tables.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/scheme_repository.dart';
import 'package:billbench/domain/pricing/scheme_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Filter pills displayed on [SchemesScreen].
enum SchemeFilter {
  all('All'),
  active('Active'),
  inactive('Inactive / Expired');

  const SchemeFilter(this.label);
  final String label;
}

/// Offline-first promotional scheme manager (`BOGO`, `Combo Packs`, `Festival %`,
/// `Festival Flat ₹`) enforcing integer-paise inputs and >= 48 dp counter targets
/// (`Phase 116`).
class SchemesScreen extends ConsumerStatefulWidget {
  const SchemesScreen({super.key});

  @override
  ConsumerState<SchemesScreen> createState() => _SchemesScreenState();
}

class _SchemesScreenState extends ConsumerState<SchemesScreen> {
  SchemeFilter _filter = SchemeFilter.all;
  String? _statusMessage;

  @override
  Widget build(BuildContext context) {
    final schemesAsync = ref.watch(allSchemesProvider);
    final products =
        ref.watch(activeProductsProvider).asData?.value ?? const <ProductRow>[];
    final productsById = <int, ProductRow>{
      for (final p in products) p.id: p,
    };
    final now = ref.read(appClockProvider).now();
    final textTheme = Theme.of(context).textTheme;

    return AppShell(
      title: 'Schemes & Offers',
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: AppTokens.spaceSm),
          child: CounterButton(
            key: const ValueKey<String>('schemes_add_btn'),
            label: 'New Offer',
            icon: Icons.add,
            onPressed: () => unawaited(_openCreateSheet(context, products)),
          ),
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: Row(
              children: [
                for (final f in SchemeFilter.values)
                  Expanded(
                    child: Material(
                      color: _filter == f
                          ? AppColors.primary
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        key: ValueKey<String>('schemes_filter_${f.name}'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(() => _filter = f),
                        child: Container(
                          height: 40,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              f.label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: _filter == f
                                    ? Colors.white
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (_statusMessage != null) ...[
            const SizedBox(height: AppTokens.spaceSm),
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceSm),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                border: Border.all(color: AppColors.primaryBorder),
              ),
              child: Text(_statusMessage!, style: textTheme.bodySmall),
            ),
          ],
          const SizedBox(height: AppTokens.spaceMd),
          Expanded(
            child: schemesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (Object error, _) => Center(
                child: Text('Could not load schemes: $error'),
              ),
              data: (List<PromoSchemeDefinition> schemes) {
                final filtered = _filterSchemes(schemes, _filter, now);
                if (filtered.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.local_offer_outlined,
                          size: 40,
                          color: AppColors.textSecondary,
                        ),
                        const SizedBox(height: AppTokens.spaceSm),
                        Text(
                          'No matching offers configured yet.',
                          style: textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppTokens.spaceMd),
                        CounterButton(
                          key: const ValueKey<String>('schemes_empty_add_btn'),
                          label: 'Create Scheme',
                          icon: Icons.add,
                          onPressed: () =>
                              unawaited(_openCreateSheet(context, products)),
                        ),
                      ],
                    ),
                  );
                }

                return ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppTokens.spaceSm),
                  itemBuilder: (BuildContext itemCtx, int index) {
                    final scheme = filtered[index];
                    return _SchemeCard(
                      scheme: scheme,
                      isEffectiveNow: scheme.isEffectiveAt(now),
                      productsById: productsById,
                      onToggleActive: (bool next) =>
                          unawaited(_toggleScheme(scheme.id, next)),
                      onDelete: () => unawaited(_deleteScheme(scheme)),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<PromoSchemeDefinition> _filterSchemes(
    List<PromoSchemeDefinition> source,
    SchemeFilter filter,
    DateTime now,
  ) {
    return switch (filter) {
      SchemeFilter.all => source,
      SchemeFilter.active =>
        source.where((PromoSchemeDefinition s) => s.isEffectiveAt(now)).toList(),
      SchemeFilter.inactive => source
          .where((PromoSchemeDefinition s) => !s.isEffectiveAt(now))
          .toList(),
    };
  }

  Future<void> _toggleScheme(int schemeId, bool next) async {
    await ref
        .read(schemeRepositoryProvider)
        .setActive(schemeId, active: next);
    if (!mounted) return;
    setState(() {
      _statusMessage = next ? 'Scheme enabled.' : 'Scheme paused.';
    });
  }

  Future<void> _deleteScheme(PromoSchemeDefinition scheme) async {
    await ref.read(schemeRepositoryProvider).deleteScheme(scheme.id);
    if (!mounted) return;
    setState(() {
      _statusMessage = 'Deleted "${scheme.name}".';
    });
  }

  Future<void> _openCreateSheet(
    BuildContext context,
    List<ProductRow> products,
  ) async {
    final created = await showModalBottomSheet<PromoSchemeDefinition>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CreateSchemeSheet(products: products),
    );
    if (!mounted || created == null) return;
    setState(() {
      _statusMessage = 'Saved scheme "${created.name}" (${created.code}).';
    });
  }
}

class _SchemeCard extends StatelessWidget {
  const _SchemeCard({
    required this.scheme,
    required this.isEffectiveNow,
    required this.productsById,
    required this.onToggleActive,
    required this.onDelete,
  });

  final PromoSchemeDefinition scheme;
  final bool isEffectiveNow;
  final Map<int, ProductRow> productsById;
  final ValueChanged<bool> onToggleActive;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: ValueKey<String>('scheme_card_${scheme.code}'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color:
              isEffectiveNow ? AppColors.primaryBorder : AppColors.borderSubtle,
        ),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Container(
              width: 4.5,
              color: isEffectiveNow ? AppColors.success : AppColors.border,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.spaceMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: isEffectiveNow
                                ? AppColors.cream.withValues(alpha: 0.75)
                                : AppColors.surfaceMuted,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.local_offer_outlined,
                            size: 19,
                            color: isEffectiveNow
                                ? AppColors.primary
                                : AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                scheme.name,
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primary,
                                ),
                              ),
                              Text(
                                '${scheme.schemeType.displayLabel} • Code ${scheme.code} • Prio ${scheme.priority}',
                                style: textTheme.bodySmall?.copyWith(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          key: ValueKey<String>('scheme_switch_${scheme.code}'),
                          value: scheme.active,
                          onChanged: onToggleActive,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _describeScheme(),
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              _TagChip(
                                label: isEffectiveNow
                                    ? 'LIVE'
                                    : (scheme.active
                                        ? 'SCHEDULED / EXPIRED'
                                        : 'PAUSED'),
                                highlighted: isEffectiveNow,
                              ),
                              _TagChip(
                                label: scheme.isStackable
                                    ? 'STACKABLE'
                                    : 'EXCLUSIVE',
                                highlighted: false,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          key: ValueKey<String>('scheme_delete_${scheme.code}'),
                          constraints: const BoxConstraints(
                            minWidth: AppTokens.minTouchTarget,
                            minHeight: AppTokens.minTouchTarget,
                          ),
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: AppColors.danger,
                          ),
                          tooltip: 'Delete Scheme',
                          onPressed: onDelete,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _describeScheme() {
    switch (scheme.schemeType) {
      case PromoSchemeType.bogo:
        final trigger = scheme.components
            .where((PromoComponentRule c) => c.role == PromoComponentRole.trigger)
            .firstOrNull;
        final reward = scheme.components
            .where((PromoComponentRule c) => c.role == PromoComponentRole.reward)
            .firstOrNull;
        if (trigger == null || reward == null) return 'BOGO Rule';
        final tProd = productsById[trigger.productId];
        final rProd = productsById[reward.productId];
        final tQty = tProd == null
            ? '${trigger.requiredQty}'
            : QuantityFormatter.format(
                trigger.requiredQty,
                ProductUnit.fromDbValue(tProd.unit),
              );
        final rQty = rProd == null
            ? '${reward.requiredQty}'
            : QuantityFormatter.format(
                reward.requiredQty,
                ProductUnit.fromDbValue(rProd.unit),
              );
        return 'Buy $tQty ${tProd?.name ?? 'Item #${trigger.productId}'} → '
            'Get $rQty ${rProd?.name ?? 'Item #${reward.productId}'} Free';
      case PromoSchemeType.combo:
        final parts = <String>[
          for (final c in scheme.components)
            '${c.requiredQty}× ${productsById[c.productId]?.name ?? '#${c.productId}'}',
        ];
        return 'Bundle (${parts.join(' + ')}) @ '
            '${PaiseFormatter.format(scheme.bundlePricePaise)}';
      case PromoSchemeType.festivalPercent:
        final wholePct = scheme.discountBps ~/ 100;
        final remBps = scheme.discountBps % 100;
        final pctLabel = remBps == 0
            ? '$wholePct%'
            : '$wholePct.${remBps.toString().padLeft(2, '0')}%';
        return '$pctLabel off on bills ≥ ${PaiseFormatter.format(scheme.minBillPaise)}';
      case PromoSchemeType.festivalFlat:
        return '${PaiseFormatter.format(scheme.flatDiscountPaise)} off on '
            'bills ≥ ${PaiseFormatter.format(scheme.minBillPaise)}';
    }
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({
    required this.label,
    required this.highlighted,
  });

  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceSm,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: highlighted ? AppColors.primarySoft : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(
          color: highlighted ? AppColors.primaryBorder : AppColors.border,
        ),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: highlighted ? AppColors.primary : AppColors.textSecondary,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _CreateSchemeSheet extends ConsumerStatefulWidget {
  const _CreateSchemeSheet({required this.products});

  final List<ProductRow> products;

  @override
  ConsumerState<_CreateSchemeSheet> createState() => _CreateSchemeSheetState();
}

class _CreateSchemeSheetState extends ConsumerState<_CreateSchemeSheet> {
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _valueController = TextEditingController();
  final TextEditingController _minBillController = TextEditingController(text: '0');
  final TextEditingController _priorityController = TextEditingController(text: '10');
  final TextEditingController _buyQtyController = TextEditingController(text: '2');
  final TextEditingController _freeQtyController = TextEditingController(text: '1');

  PromoSchemeType _type = PromoSchemeType.festivalPercent;
  int? _primaryProductId;
  int? _secondaryProductId;
  bool _stackable = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.products.isNotEmpty) {
      _primaryProductId = widget.products.first.id;
      _secondaryProductId =
          widget.products.length > 1 ? widget.products[1].id : widget.products.first.id;
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    _nameController.dispose();
    _valueController.dispose();
    _minBillController.dispose();
    _priorityController.dispose();
    _buyQtyController.dispose();
    _freeQtyController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final priority = int.tryParse(_priorityController.text.trim()) ?? 0;
      final minBillPaise =
          PaiseFormatter.parseInput(_minBillController.text.trim()) ?? 0;

      var discountBps = 0;
      var flatDiscountPaise = 0;
      var bundlePricePaise = 0;
      var components = const <PromoComponentRule>[];

      switch (_type) {
        case PromoSchemeType.festivalPercent:
          final pct = int.tryParse(_valueController.text.trim());
          if (pct == null || pct <= 0 || pct > 100) {
            throw const FormatException('Enter whole percent between 1 and 100.');
          }
          discountBps = pct * 100;
        case PromoSchemeType.festivalFlat:
          final flat = PaiseFormatter.parseInput(_valueController.text.trim());
          if (flat == null || flat <= 0) {
            throw const FormatException('Enter valid flat discount in rupees.');
          }
          flatDiscountPaise = flat;
        case PromoSchemeType.bogo:
          final pId = _primaryProductId;
          final rId = _secondaryProductId ?? _primaryProductId;
          if (pId == null || rId == null) {
            throw const FormatException('Select product for BOGO offer.');
          }
          final buyQty = int.tryParse(_buyQtyController.text.trim()) ?? 0;
          final freeQty = int.tryParse(_freeQtyController.text.trim()) ?? 0;
          if (buyQty < 1 || freeQty < 1) {
            throw const FormatException('Buy & Free base quantities must be >= 1.');
          }
          components = <PromoComponentRule>[
            PromoComponentRule(
              productId: pId,
              role: PromoComponentRole.trigger,
              requiredQty: buyQty,
            ),
            PromoComponentRule(
              productId: rId,
              role: PromoComponentRole.reward,
              requiredQty: freeQty,
            ),
          ];
        case PromoSchemeType.combo:
          final p1 = _primaryProductId;
          final p2 = _secondaryProductId;
          if (p1 == null || p2 == null || p1 == p2) {
            throw const FormatException('Select two distinct products for combo pack.');
          }
          final bundle = PaiseFormatter.parseInput(_valueController.text.trim());
          if (bundle == null || bundle < 0) {
            throw const FormatException('Enter valid combo bundle price in rupees.');
          }
          bundlePricePaise = bundle;
          final qty1 = int.tryParse(_buyQtyController.text.trim()) ?? 1;
          final qty2 = int.tryParse(_freeQtyController.text.trim()) ?? 1;
          components = <PromoComponentRule>[
            PromoComponentRule(
              productId: p1,
              role: PromoComponentRole.comboItem,
              requiredQty: qty1,
            ),
            PromoComponentRule(
              productId: p2,
              role: PromoComponentRole.comboItem,
              requiredQty: qty2,
            ),
          ];
      }

      final saved = await ref.read(schemeRepositoryProvider).saveScheme(
            PromoSchemeUpsertInput(
              code: _codeController.text.trim(),
              name: _nameController.text.trim(),
              schemeType: _type,
              discountBps: discountBps,
              flatDiscountPaise: flatDiscountPaise,
              bundlePricePaise: bundlePricePaise,
              minBillPaise: minBillPaise,
              priority: priority,
              isStackable: _stackable,
              components: components,
            ),
          );
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceMd,
        AppTokens.screenMargin,
        MediaQuery.viewInsetsOf(context).bottom + AppTokens.screenMargin,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Create Scheme', style: textTheme.titleMedium),
                ),
                IconButton(
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceXs,
              children: [
                for (final t in PromoSchemeType.values)
                  ChoiceChip(
                    key: ValueKey<String>('scheme_type_chip_${t.dbValue}'),
                    label: Text(t.displayLabel),
                    selected: _type == t,
                    onSelected: (_) => setState(() => _type = t),
                  ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: AppTokens.spaceSm),
              Text(
                _error!,
                style: textTheme.bodySmall?.copyWith(color: AppColors.danger),
              ),
            ],
            const SizedBox(height: AppTokens.spaceMd),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('scheme_code_field'),
                    controller: _codeController,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Code *',
                      hintText: 'DIWALI10',
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  flex: 2,
                  child: TextField(
                    key: const ValueKey<String>('scheme_name_field'),
                    controller: _nameController,
                    decoration: const InputDecoration(
                      labelText: 'Offer Name *',
                      hintText: 'Diwali 10% Off',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceMd),
            if (_type == PromoSchemeType.festivalPercent ||
                _type == PromoSchemeType.festivalFlat ||
                _type == PromoSchemeType.combo)
              TextField(
                key: const ValueKey<String>('scheme_value_field'),
                controller: _valueController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: switch (_type) {
                    PromoSchemeType.festivalPercent => 'Discount Percent (%) *',
                    PromoSchemeType.festivalFlat => 'Flat Discount (₹) *',
                    PromoSchemeType.combo => 'Bundle Price (₹) *',
                    PromoSchemeType.bogo => '',
                  },
                ),
              ),
            if (_type == PromoSchemeType.bogo ||
                _type == PromoSchemeType.combo) ...[
              if (widget.products.isEmpty)
                const Text('Add active products first to link BOGO/Combo items.')
              else ...[
                const SizedBox(height: AppTokens.spaceSm),
                DropdownButtonFormField<int>(
                  key: const ValueKey<String>('scheme_primary_product_dd'),
                  initialValue: _primaryProductId,
                  decoration: InputDecoration(
                    labelText: _type == PromoSchemeType.bogo
                        ? 'Trigger Item'
                        : 'Combo Item 1',
                  ),
                  items: [
                    for (final p in widget.products)
                      DropdownMenuItem<int>(value: p.id, child: Text(p.name)),
                  ],
                  onChanged: (int? id) => setState(() => _primaryProductId = id),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                DropdownButtonFormField<int>(
                  key: const ValueKey<String>('scheme_secondary_product_dd'),
                  initialValue: _secondaryProductId,
                  decoration: InputDecoration(
                    labelText: _type == PromoSchemeType.bogo
                        ? 'Free Reward Item'
                        : 'Combo Item 2',
                  ),
                  items: [
                    for (final p in widget.products)
                      DropdownMenuItem<int>(value: p.id, child: Text(p.name)),
                  ],
                  onChanged: (int? id) =>
                      setState(() => _secondaryProductId = id),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('scheme_buy_qty_field'),
                        controller: _buyQtyController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: _type == PromoSchemeType.bogo
                              ? 'Buy Base Qty'
                              : 'Item 1 Base Qty',
                        ),
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceSm),
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('scheme_free_qty_field'),
                        controller: _freeQtyController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: _type == PromoSchemeType.bogo
                              ? 'Free Base Qty'
                              : 'Item 2 Base Qty',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
            const SizedBox(height: AppTokens.spaceMd),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('scheme_min_bill_field'),
                    controller: _minBillController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Min Bill (₹)',
                      prefixText: '₹ ',
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('scheme_priority_field'),
                    controller: _priorityController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Priority',
                    ),
                  ),
                ),
              ],
            ),
            SwitchListTile(
              key: const ValueKey<String>('scheme_stackable_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Allow stacking with other offers'),
              value: _stackable,
              onChanged: (bool val) => setState(() => _stackable = val),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            CounterButton.primaryCta(
              key: const ValueKey<String>('scheme_save_btn'),
              label: 'Save Scheme',
              icon: Icons.check,
              isLoading: _saving,
              onPressed: _saving ? null : () => unawaited(_submit()),
            ),
          ],
        ),
      ),
    );
  }
}
