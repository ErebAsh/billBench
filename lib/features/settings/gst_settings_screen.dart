// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/domain/tax/gst_calculator.dart';
import 'package:billbench/features/settings/widgets/settings_ui.dart';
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
    final updated = await showModalBottomSheet<ProductTaxRule>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.spaceXl),
        ),
      ),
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

    return SettingsWaveScaffold(
      title: l10n.gstSettingsTitle,
      subtitle: 'Optional GSTIN, tax mode & product HSN slabs.',
      bottomCta: SizedBox(
        height: 52,
        width: double.infinity,
        child: ElevatedButton.icon(
          key: const ValueKey<String>('gst_settings_save_btn'),
          onPressed: _saving ? null : () => unawaited(_saveSettings()),
          style: ElevatedButton.styleFrom(
            elevation: 0,
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.textOnAccent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            ),
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          icon: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: AppColors.textOnAccent,
                  ),
                )
              : const Icon(Icons.check_rounded, size: 20),
          label: Text(l10n.gstSaveBtn),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceXs,
          AppTokens.screenMargin,
          AppTokens.spaceXl,
        ),
        children: <Widget>[
          const SettingsHeroBanner(
            icon: Icons.receipt_long_rounded,
            title: 'GST & HSN Tax Rules',
            subtitle: 'Keep off for simple non-GST kirana billing.',
          ),
          if (_errorMessage != null) ...<Widget>[
            const SizedBox(height: AppTokens.spaceMd),
            SettingsStatusBanner(message: _errorMessage!, isError: true),
          ],
          const SizedBox(height: AppTokens.spaceLg),
          const SettingsSectionHeading('Tax Configuration'),
          SettingsSurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SwitchListTile(
                  key: const ValueKey<String>('gst_settings_enabled_switch'),
                  secondary: const SettingsIconBox(icon: Icons.percent_rounded),
                  title: Text(
                    l10n.gstEnableToggle,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  subtitle: Text(l10n.gstEnableSub),
                  value: _enabled,
                  onChanged: (bool val) => setState(() => _enabled = val),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const ValueKey<String>('gst_inclusive_switch'),
                  secondary:
                      const SettingsIconBox(icon: Icons.price_check_rounded),
                  title: Text(
                    l10n.gstInclusiveLabel,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  value: _taxInclusive,
                  onChanged: (bool val) => setState(() => _taxInclusive = val),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(AppTokens.spaceMd + 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      TextField(
                        key: const ValueKey<String>('gst_settings_gstin_input'),
                        controller: _gstinController,
                        textCapitalization: TextCapitalization.characters,
                        decoration: InputDecoration(
                          labelText: l10n.gstGstinLabel,
                          prefixIcon: const Icon(Icons.badge_outlined),
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      Text(
                        'Supply Type',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: AppTokens.spaceXs + 2),
                      Wrap(
                        spacing: AppTokens.spaceSm,
                        runSpacing: AppTokens.spaceXs,
                        children: <Widget>[
                          ChoiceChip(
                            key: const ValueKey<String>('gst_supply_intra'),
                            label: Text(l10n.gstSupplyIntra),
                            selected: _supplyType == GstSupplyType.intraState,
                            selectedColor: AppColors.primary,
                            checkmarkColor: AppColors.textOnAccent,
                            labelStyle: TextStyle(
                              color: _supplyType == GstSupplyType.intraState
                                  ? AppColors.textOnAccent
                                  : AppColors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                            onSelected: (_) => setState(
                              () => _supplyType = GstSupplyType.intraState,
                            ),
                          ),
                          ChoiceChip(
                            key: const ValueKey<String>('gst_supply_inter'),
                            label: Text(l10n.gstSupplyInter),
                            selected: _supplyType == GstSupplyType.interState,
                            selectedColor: AppColors.primary,
                            checkmarkColor: AppColors.textOnAccent,
                            labelStyle: TextStyle(
                              color: _supplyType == GstSupplyType.interState
                                  ? AppColors.textOnAccent
                                  : AppColors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                            onSelected: (_) => setState(
                              () => _supplyType = GstSupplyType.interState,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceLg),
          SettingsSectionHeading(l10n.gstProductSlabsHeader),
          productsAsync.when(
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(AppTokens.spaceLg),
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            ),
            error: (_, _) => const SizedBox.shrink(),
            data: (List<ProductRow> products) {
              final active =
                  products.where((ProductRow p) => p.active).toList();
              if (active.isEmpty) {
                return const SettingsStatusBanner(
                  message: 'No active products found to assign HSN slabs.',
                );
              }
              return SettingsSurfaceCard(
                child: Column(
                  children: List<Widget>.generate(active.length, (int idx) {
                    final item = active[idx];
                    final rule = _rules[item.id];
                    final slabLabel = rule == null ? '0%' : '${rule.slab.percent}%';
                    final hsnLabel = (rule == null || rule.hsn.isEmpty)
                        ? 'HSN: -'
                        : 'HSN: ${rule.hsn}';
                    return Column(
                      children: <Widget>[
                        ListTile(
                          key: ValueKey<String>('gst_product_tile_${item.id}'),
                          leading: const SettingsIconBox(
                            icon: Icons.inventory_2_outlined,
                            size: 40,
                          ),
                          title: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                          subtitle: Text('$hsnLabel • $slabLabel'),
                          trailing: const Icon(
                            Icons.edit_outlined,
                            color: AppColors.primary,
                            size: 20,
                          ),
                          onTap: () => unawaited(_editProductRule(item)),
                        ),
                        if (idx < active.length - 1) const Divider(height: 1),
                      ],
                    );
                  }),
                ),
              );
            },
          ),
        ],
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
    return SettingsSheetScaffold(
      icon: Icons.percent_rounded,
      title: widget.productName,
      subtitle: 'Assign HSN code and GST tax slab.',
      onCancel: () => Navigator.of(context).pop(),
      confirmKey: const ValueKey<String>('gst_rule_apply_btn'),
      confirmLabel: 'Apply',
      onConfirm: () => Navigator.of(context).pop(
        ProductTaxRule(
          hsn: _hsnController.text.trim(),
          slab: _selectedSlab,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(
            key: const ValueKey<String>('gst_rule_hsn_input'),
            controller: _hsnController,
            decoration: InputDecoration(
              labelText: context.l10n.gstHsnCodeLabel,
              prefixIcon: const Icon(Icons.tag_rounded),
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Text(
            'GST Slab',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: AppTokens.spaceXs + 2),
          Wrap(
            spacing: AppTokens.spaceSm,
            runSpacing: AppTokens.spaceXs,
            children: GstSlab.values.map((GstSlab slab) {
              final selected = _selectedSlab == slab;
              return ChoiceChip(
                key: ValueKey<String>('gst_slab_${slab.percent}'),
                label: Text('${slab.percent}%'),
                selected: selected,
                selectedColor: AppColors.primary,
                checkmarkColor: AppColors.textOnAccent,
                labelStyle: TextStyle(
                  color: selected ? AppColors.textOnAccent : AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
                onSelected: (_) => setState(() => _selectedSlab = slab),
              );
            }).toList(growable: false),
          ),
        ],
      ),
    );
  }
}
