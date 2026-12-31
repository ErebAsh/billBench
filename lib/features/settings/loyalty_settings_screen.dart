// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/repositories/loyalty_repository.dart';
import 'package:billbench/domain/pricing/loyalty_calculator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Offline integer-points loyalty & store-credit configuration screen (`Phase 165`).
class LoyaltySettingsScreen extends ConsumerStatefulWidget {
  const LoyaltySettingsScreen({super.key});

  @override
  ConsumerState<LoyaltySettingsScreen> createState() =>
      _LoyaltySettingsScreenState();
}

class _LoyaltySettingsScreenState extends ConsumerState<LoyaltySettingsScreen> {
  final TextEditingController _stepRupeesCtrl = TextEditingController();
  final TextEditingController _pointsPerStepCtrl = TextEditingController();
  final TextEditingController _minBillRupeesCtrl = TextEditingController();
  final TextEditingController _pointValueRupeesCtrl = TextEditingController();
  final TextEditingController _maxRedeemPctCtrl = TextEditingController();
  final TextEditingController _minRedeemPtsCtrl = TextEditingController();
  final TextEditingController _expiryDaysCtrl = TextEditingController();

  bool _hydrated = false;
  bool _enabled = false;
  bool _allowEarnOnKhata = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _stepRupeesCtrl.dispose();
    _pointsPerStepCtrl.dispose();
    _minBillRupeesCtrl.dispose();
    _pointValueRupeesCtrl.dispose();
    _maxRedeemPctCtrl.dispose();
    _minRedeemPtsCtrl.dispose();
    _expiryDaysCtrl.dispose();
    super.dispose();
  }

  void _hydrate(LoyaltyPolicy policy) {
    if (_hydrated) return;
    _hydrated = true;
    _enabled = policy.enabled;
    _allowEarnOnKhata = policy.allowEarnOnKhata;
    _stepRupeesCtrl.text =
        PaiseFormatter.formatPlain(policy.earnSpendStepPaise);
    _pointsPerStepCtrl.text = '${policy.earnPointsPerStep}';
    _minBillRupeesCtrl.text =
        PaiseFormatter.formatPlain(policy.minBillPaiseForEarn);
    _pointValueRupeesCtrl.text =
        PaiseFormatter.formatPlain(policy.pointValuePaise);
    _maxRedeemPctCtrl.text = '${policy.maxRedeemBps ~/ 100}';
    _minRedeemPtsCtrl.text = '${policy.minRedeemPoints}';
    _expiryDaysCtrl.text =
        policy.expiryDays == null ? '' : '${policy.expiryDays}';
  }

  Future<void> _save() async {
    final stepPaise = PaiseFormatter.parseInput(_stepRupeesCtrl.text.trim());
    final ptsPerStep = int.tryParse(_pointsPerStepCtrl.text.trim());
    final minBillPaise =
        PaiseFormatter.parseInput(_minBillRupeesCtrl.text.trim());
    final pointValPaise =
        PaiseFormatter.parseInput(_pointValueRupeesCtrl.text.trim());
    final maxPct = int.tryParse(_maxRedeemPctCtrl.text.trim());
    final minPts = int.tryParse(_minRedeemPtsCtrl.text.trim());
    final expiryRaw = _expiryDaysCtrl.text.trim();
    final expiryDays = expiryRaw.isEmpty ? null : int.tryParse(expiryRaw);

    if (stepPaise == null ||
        ptsPerStep == null ||
        minBillPaise == null ||
        pointValPaise == null ||
        maxPct == null ||
        minPts == null ||
        (expiryRaw.isNotEmpty && expiryDays == null)) {
      setState(() {
        _error = 'Enter valid numeric values for all loyalty settings.';
      });
      return;
    }

    final policy = LoyaltyPolicy(
      enabled: _enabled,
      earnSpendStepPaise: stepPaise,
      earnPointsPerStep: ptsPerStep,
      minBillPaiseForEarn: minBillPaise,
      pointValuePaise: pointValPaise,
      maxRedeemBps: maxPct * 100,
      minRedeemPoints: minPts,
      expiryDays: expiryDays,
      allowEarnOnKhata: _allowEarnOnKhata,
    );

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await ref.read(loyaltyRepositoryProvider).saveConfig(policy);
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(content: Text('Loyalty settings saved.')),
        );
    } on AppFailure catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = err.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final configAsync = ref.watch(loyaltyConfigProvider);
    final policy = configAsync.asData?.value;
    if (policy != null) {
      _hydrate(policy);
    }

    return AppShell(
      title: 'Loyalty & Store Credit',
      bottomCta: CounterButton.primaryCta(
        key: const ValueKey<String>('loyalty_settings_save_btn'),
        label: 'Save Loyalty Settings',
        icon: Icons.save_outlined,
        isLoading: _saving,
        onPressed: _saving ? null : () => unawaited(_save()),
      ),
      body: configAsync.isLoading && !_hydrated
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: <Widget>[
                if (_error != null) ...<Widget>[
                  Container(
                    padding: const EdgeInsets.all(AppTokens.spaceMd),
                    decoration: BoxDecoration(
                      color: AppColors.dangerSoft,
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      border: Border.all(color: AppColors.dangerBorder),
                    ),
                    child: Text(
                      _error!,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: AppColors.danger,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceMd),
                ],
                SwitchListTile(
                  key: const ValueKey<String>('loyalty_enabled_switch'),
                  title: const Text('Enable Loyalty Points Program'),
                  subtitle: const Text(
                    'Award & redeem integer loyalty points at checkout',
                  ),
                  value: _enabled,
                  onChanged: (bool value) => setState(() => _enabled = value),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const ValueKey<String>('loyalty_khata_earn_switch'),
                  title: const Text('Earn Points on Khata Credit'),
                  subtitle: const Text(
                    'When off, only Cash & UPI tender earn loyalty points',
                  ),
                  value: _allowEarnOnKhata,
                  onChanged: (bool value) =>
                      setState(() => _allowEarnOnKhata = value),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                TextField(
                  key: const ValueKey<String>('loyalty_step_rupees_input'),
                  controller: _stepRupeesCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Spend Step (₹)',
                    helperText: 'Example: 100.00 = earn points per ₹100 spent',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                TextField(
                  key: const ValueKey<String>('loyalty_points_per_step_input'),
                  controller: _pointsPerStepCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Points Earned per Step',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                TextField(
                  key: const ValueKey<String>('loyalty_min_bill_input'),
                  controller: _minBillRupeesCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Minimum Eligible Spend to Earn (₹)',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                TextField(
                  key: const ValueKey<String>('loyalty_point_value_input'),
                  controller: _pointValueRupeesCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: '1 Point Value (₹)',
                    helperText: 'Example: 1.00 = ₹1 per point, 0.50 = 50 paise',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                TextField(
                  key: const ValueKey<String>('loyalty_max_redeem_pct_input'),
                  controller: _maxRedeemPctCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Max Bill Payable via Points (%)',
                    helperText: '0 to 100',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                TextField(
                  key: const ValueKey<String>('loyalty_min_redeem_pts_input'),
                  controller: _minRedeemPtsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Minimum Points per Redemption',
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                TextField(
                  key: const ValueKey<String>('loyalty_expiry_days_input'),
                  controller: _expiryDaysCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Points Expiry (Days, optional)',
                    helperText: 'Leave blank for points that never expire',
                  ),
                ),
              ],
            ),
    );
  }
}
