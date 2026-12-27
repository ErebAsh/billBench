// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/price_tier_repository.dart';
import 'package:billbench/domain/pricing/tier_resolver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Opens the quantity-break & wholesale price-tier bottom sheet for a saved product (`Phase 115`).
Future<void> showPriceTiersSheet(
  BuildContext context, {
  required int productId,
  required String productName,
  required ProductUnit unit,
  required int retailPricePaise,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => PriceTiersSheet(
      productId: productId,
      productName: productName,
      unit: unit,
      retailPricePaise: retailPricePaise,
    ),
  );
}

/// Modal counter sheet for managing Retail/Wholesale quantity-break slabs (`Phase 115`).
class PriceTiersSheet extends ConsumerStatefulWidget {
  const PriceTiersSheet({
    required this.productId,
    required this.productName,
    required this.unit,
    required this.retailPricePaise,
    super.key,
  });

  final int productId;
  final String productName;
  final ProductUnit unit;
  final int retailPricePaise;

  @override
  ConsumerState<PriceTiersSheet> createState() => _PriceTiersSheetState();
}

class _PriceTiersSheetState extends ConsumerState<PriceTiersSheet> {
  final TextEditingController _minQtyController = TextEditingController();
  final TextEditingController _rateController = TextEditingController();

  List<PriceListRow> _priceLists = const <PriceListRow>[];
  int? _selectedListId;
  List<PriceSlabRule> _slabs = const <PriceSlabRule>[];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _minQtyController.dispose();
    _rateController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final repo = ref.read(priceTierRepositoryProvider);
      final seeded = await repo.ensureDefaultPriceLists();
      final lists = await repo.listActivePriceLists();
      final allSlabs = await repo.getSlabsForProduct(widget.productId);
      if (!mounted) return;
      setState(() {
        _priceLists = lists;
        _selectedListId ??= seeded.wholesale.id;
        _slabs = allSlabs;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Unable to load price tiers: $error';
      });
    }
  }

  List<PriceSlabRule> get _slabsForSelectedList => _slabs
      .where((PriceSlabRule r) => r.priceListId == _selectedListId)
      .toList(growable: false)
    ..sort((PriceSlabRule a, PriceSlabRule b) => a.minQty.compareTo(b.minQty));

  Future<void> _addSlab() async {
    final listId = _selectedListId;
    if (listId == null) return;
    final minQty = QuantityFormatter.parseToBaseUnit(
      _minQtyController.text.trim(),
      unit: widget.unit,
    );
    final ratePaise = PaiseFormatter.parseInput(_rateController.text.trim());
    if (minQty == null || minQty < 1) {
      setState(() {
        _error = 'Enter a valid minimum quantity (${widget.unit.shortLabel}).';
      });
      return;
    }
    if (ratePaise == null || ratePaise < 0) {
      setState(() {
        _error = 'Enter a valid non-negative rate in rupees.';
      });
      return;
    }

    final nextForList = List<PriceSlabRule>.from(_slabsForSelectedList)
      ..removeWhere((PriceSlabRule r) => r.minQty == minQty)
      ..add(
        PriceSlabRule(
          priceListId: listId,
          productId: widget.productId,
          minQty: minQty,
          unitPricePaise: ratePaise,
        ),
      );

    await _persistListSlabs(listId, nextForList);
    if (mounted && _error == null) {
      _minQtyController.clear();
      _rateController.clear();
    }
  }

  Future<void> _removeSlab(PriceSlabRule rule) async {
    final listId = rule.priceListId;
    final nextForList = _slabs
        .where(
          (PriceSlabRule r) =>
              r.priceListId == listId && r.minQty != rule.minQty,
        )
        .toList(growable: false);
    await _persistListSlabs(listId, nextForList);
  }

  Future<void> _persistListSlabs(
    int priceListId,
    List<PriceSlabRule> nextForList,
  ) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final updated = await ref.read(priceTierRepositoryProvider).saveProductSlabs(
            productId: widget.productId,
            priceListId: priceListId,
            slabs: nextForList,
          );
      if (!mounted) return;
      setState(() {
        _slabs = updated;
        _saving = false;
      });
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
    final currentSlabs = _slabsForSelectedList;
    final inverted = TierResolver.detectInvertedRates(currentSlabs);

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
                const Icon(Icons.layers_outlined, size: 22),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Price Tiers: ${widget.productName}',
                        style: textTheme.titleMedium,
                      ),
                      Text(
                        'Base Retail: ${PaiseFormatter.format(widget.retailPricePaise)} / ${widget.unit.shortLabel}',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('price_tiers_close_btn'),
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
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppTokens.spaceLg),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              Wrap(
                spacing: AppTokens.spaceSm,
                runSpacing: AppTokens.spaceXs,
                children: [
                  for (final list in _priceLists)
                    ChoiceChip(
                      key: ValueKey<String>('price_list_chip_${list.code}'),
                      label: Text(list.name),
                      selected: list.id == _selectedListId,
                      onSelected: _saving
                          ? null
                          : (_) => setState(() => _selectedListId = list.id),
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
              if (inverted.isNotEmpty) ...[
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  'Warning: A larger quantity slab costs more per unit than a smaller slab.',
                  style:
                      textTheme.bodySmall?.copyWith(color: AppColors.warning),
                ),
              ],
              const SizedBox(height: AppTokens.spaceMd),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('price_tier_min_qty_field'),
                      controller: _minQtyController,
                      keyboardType: TextInputType.numberWithOptions(
                        decimal: widget.unit != ProductUnit.piece,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Min Qty (${widget.unit.shortLabel})',
                        hintText: widget.unit == ProductUnit.piece ? '10' : '5',
                      ),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('price_tier_rate_field'),
                      controller: _rateController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Rate (₹/${widget.unit.shortLabel})',
                        prefixText: '₹ ',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceSm),
              CounterButton(
                key: const ValueKey<String>('price_tier_add_btn'),
                label: 'Save Quantity Slab',
                icon: Icons.add,
                variant: CounterButtonVariant.secondary,
                isLoading: _saving,
                expand: true,
                onPressed: _saving ? null : () => unawaited(_addSlab()),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              if (currentSlabs.isEmpty)
                Text(
                  'No slabs configured for this price list yet.',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                )
              else
                for (final rule in currentSlabs)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: AppTokens.minTouchTarget,
                    title: Text(
                      '${QuantityFormatter.format(rule.minQty, widget.unit)}+',
                      style: textTheme.titleSmall,
                    ),
                    subtitle: Text(
                      '${PaiseFormatter.format(rule.unitPricePaise)} / ${widget.unit.shortLabel}',
                    ),
                    trailing: IconButton(
                      key: ValueKey<String>(
                        'price_tier_delete_${rule.minQty}',
                      ),
                      constraints: const BoxConstraints(
                        minWidth: AppTokens.minTouchTarget,
                        minHeight: AppTokens.minTouchTarget,
                      ),
                      icon: const Icon(Icons.delete_outline),
                      onPressed:
                          _saving ? null : () => unawaited(_removeSlab(rule)),
                    ),
                  ),
            ],
          ],
        ),
      ),
    );
  }
}
