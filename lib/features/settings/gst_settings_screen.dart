// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/domain/tax/gst_calculator.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Optional GST / HSN & B2B tax settings screen (`Phase 75`, off by default).
class GstSettingsScreen extends ConsumerStatefulWidget {
  const GstSettingsScreen({super.key});

  @override
  ConsumerState<GstSettingsScreen> createState() => _GstSettingsScreenState();
}

class _GstSettingsScreenState extends ConsumerState<GstSettingsScreen> {
  final TextEditingController _gstinController = TextEditingController();
  late bool _enabled;
  late GstSupplyType _supplyType;
  late bool _taxInclusive;
  late Map<int, ProductTaxRule> _rules;
  bool _initialized = false;
  bool _saving = false;
  String? _errorMessage;

  @override
  void dispose() {
    _gstinController.dispose();
    super.dispose();
  }

  void _syncFromConfig(GstConfig config) {
    if (_initialized) return;
    _enabled = config.enabled;
    _supplyType = config.supplyType;
    _taxInclusive = config.taxInclusive;
    _rules = Map<int, ProductTaxRule>.from(config.productRules);
    _gstinController.text = config.gstin ?? '';
    _initialized = true;
  }

  Future<void> _saveSettings() async {
    setState(() {
      _saving = true;
      _errorMessage = null;
    });
    try {
      await ref.read(gstConfigProvider.notifier).saveConfig(
            GstConfig(
              enabled: _enabled,
              gstin: _gstinController.text,
              supplyType: _supplyType,
              taxInclusive: _taxInclusive,
              productRules: Map<int, ProductTaxRule>.unmodifiable(_rules),
            ),
          );
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.gstSettingsSavedMsg),
          backgroundColor: AppColors.primary,
        ),
      );
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorMessage = failure.message;
      });
    }
  }

  Future<void> _editProductRule(ProductRow product) async {
    final current = _rules[product.id];
    final updated = await showDialog<ProductTaxRule>(
      context: context,
      builder: (_) => _GstProductRuleDialog(
        productName: product.name,
        initialHsn: current?.hsn ?? '',
        initialSlab: current?.slab ?? GstSlab.zero,
      ),
    );
    if (updated == null || !mounted) return;
    setState(() {
      _rules[product.id] = updated;
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(gstConfigProvider);
    _syncFromConfig(config);
    final l10n = context.l10n;
    final productsAsync = ref.watch(allProductsProvider);

    return AppShell(
      title: l10n.gstSettingsTitle,
      body: ListView(
        children: <Widget>[
          SwitchListTile(
            key: const ValueKey<String>('gst_settings_enabled_switch'),
            title: Text(l10n.gstEnableToggle),
            subtitle: Text(l10n.gstEnableSub),
            value: _enabled,
            onChanged: (bool val) => setState(() => _enabled = val),
          ),
          if (_errorMessage != null) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceSm),
              decoration: BoxDecoration(
                color: AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                border: Border.all(color: AppColors.dangerBorder),
              ),
              child: Text(
                _errorMessage!,
                style: const TextStyle(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: AppTokens.spaceMd),
          TextField(
            key: const ValueKey<String>('gst_settings_gstin_input'),
            controller: _gstinController,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(labelText: l10n.gstGstinLabel),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Wrap(
            spacing: AppTokens.spaceSm,
            children: <Widget>[
              ChoiceChip(
                key: const ValueKey<String>('gst_supply_intra'),
                label: Text(l10n.gstSupplyIntra),
                selected: _supplyType == GstSupplyType.intraState,
                onSelected: (_) =>
                    setState(() => _supplyType = GstSupplyType.intraState),
              ),
              ChoiceChip(
                key: const ValueKey<String>('gst_supply_inter'),
                label: Text(l10n.gstSupplyInter),
                selected: _supplyType == GstSupplyType.interState,
                onSelected: (_) =>
                    setState(() => _supplyType = GstSupplyType.interState),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          SwitchListTile(
            key: const ValueKey<String>('gst_inclusive_switch'),
            title: Text(l10n.gstInclusiveLabel),
            value: _taxInclusive,
            onChanged: (bool val) => setState(() => _taxInclusive = val),
          ),
          const Divider(height: AppTokens.spaceLg),
          Text(
            l10n.gstProductSlabsHeader,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          productsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => const SizedBox.shrink(),
            data: (List<ProductRow> products) {
              final active =
                  products.where((ProductRow p) => p.active).toList();
              return Column(
                children: active.map((ProductRow item) {
                  final rule = _rules[item.id];
                  return ListTile(
                    key: ValueKey<String>('gst_product_tile_${item.id}'),
                    title: Text(item.name),
                    subtitle: Text(
                      rule == null
                          ? 'HSN: - • 0%'
                          : 'HSN: ${rule.hsn.isEmpty ? '-' : rule.hsn} • ${rule.slab.percent}%',
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => unawaited(_editProductRule(item)),
                  );
                }).toList(growable: false),
              );
            },
          ),
        ],
      ),
      bottomCta: SizedBox(
        height: AppTokens.primaryCtaHeight,
        child: CounterButton(
          key: const ValueKey<String>('gst_settings_save_btn'),
          label: l10n.gstSaveBtn,
          icon: Icons.check,
          isLoading: _saving,
          onPressed: _saving ? null : () => unawaited(_saveSettings()),
        ),
      ),
    );
  }
}

class _GstProductRuleDialog extends StatefulWidget {
  const _GstProductRuleDialog({
    required this.productName,
    required this.initialHsn,
    required this.initialSlab,
  });

  final String productName;
  final String initialHsn;
  final GstSlab initialSlab;

  @override
  State<_GstProductRuleDialog> createState() => _GstProductRuleDialogState();
}

class _GstProductRuleDialogState extends State<_GstProductRuleDialog> {
  late final TextEditingController _hsnController =
      TextEditingController(text: widget.initialHsn);
  late GstSlab _selectedSlab = widget.initialSlab;

  @override
  void dispose() {
    _hsnController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.productName),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('gst_rule_hsn_input'),
              controller: _hsnController,
              decoration: InputDecoration(
                labelText: context.l10n.gstHsnCodeLabel,
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Wrap(
              spacing: AppTokens.spaceXs,
              runSpacing: AppTokens.spaceXs,
              children: GstSlab.values.map((GstSlab slab) {
                return ChoiceChip(
                  key: ValueKey<String>('gst_slab_${slab.percent}'),
                  label: Text('${slab.percent}%'),
                  selected: _selectedSlab == slab,
                  onSelected: (_) => setState(() => _selectedSlab = slab),
                );
              }).toList(growable: false),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: const ValueKey<String>('gst_rule_apply_btn'),
          onPressed: () => Navigator.of(context).pop(
            ProductTaxRule(
              hsn: _hsnController.text.trim(),
              slab: _selectedSlab,
            ),
          ),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}
