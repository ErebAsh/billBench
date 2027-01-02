// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/repositories/loyalty_repository.dart';
import 'package:billbench/domain/pricing/loyalty_calculator.dart';
import 'package:billbench/features/settings/widgets/settings_ui.dart';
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

    return SettingsWaveScaffold(
      title: 'Loyalty & Store Credit',
      subtitle: 'Configure points earn rate, redemption caps & expiry.',
      bottomCta: SizedBox(
        height: 52,
        width: double.infinity,
        child: ElevatedButton.icon(
          key: const ValueKey<String>('loyalty_settings_save_btn'),
          onPressed: _saving ? null : () => unawaited(_save()),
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
              : const Icon(Icons.save_outlined, size: 20),
          label: const Text('Save Loyalty Settings'),
        ),
      ),
      body: configAsync.isLoading && !_hydrated
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.screenMargin,
                AppTokens.spaceXs,
                AppTokens.screenMargin,
                AppTokens.spaceXl,
              ),
              children: <Widget>[
                const SettingsHeroBanner(
                  icon: Icons.card_giftcard_rounded,
                  title: 'Loyalty Wallet',
                  subtitle: 'Reward repeat shoppers with integer points.',
                ),
                if (_error != null) ...<Widget>[
                  const SizedBox(height: AppTokens.spaceMd),
                  SettingsStatusBanner(message: _error!, isError: true),
                ],
                const SizedBox(height: AppTokens.spaceLg),
                const SettingsSectionHeading('Program Controls'),
                SettingsSurfaceCard(
                  child: Column(
                    children: <Widget>[
                      SwitchListTile(
                        key: const ValueKey<String>('loyalty_enabled_switch'),
                        secondary: const SettingsIconBox(
                          icon: Icons.stars_rounded,
                        ),
                        title: const Text(
                          'Enable Loyalty Points Program',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                        subtitle: const Text(
                          'Award & redeem integer loyalty points at checkout',
                        ),
                        value: _enabled,
                        onChanged: (bool value) =>
                            setState(() => _enabled = value),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        key:
                            const ValueKey<String>('loyalty_khata_earn_switch'),
                        secondary: const SettingsIconBox(
                          icon: Icons.menu_book_outlined,
                        ),
                        title: const Text(
                          'Earn Points on Khata Credit',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                        subtitle: const Text(
                          'When off, only Cash & UPI tender earn loyalty points',
                        ),
                        value: _allowEarnOnKhata,
                        onChanged: (bool value) =>
                            setState(() => _allowEarnOnKhata = value),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppTokens.spaceLg),
                const SettingsSectionHeading('Earning Rules'),
                SettingsSurfaceCard(
                  padding: const EdgeInsets.all(AppTokens.spaceMd + 2),
                  child: Column(
                    children: <Widget>[
                      TextField(
                        key:
                            const ValueKey<String>('loyalty_step_rupees_input'),
                        controller: _stepRupeesCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Spend Step (₹)',
                          helperText:
                              'Example: 100.00 = earn points per ₹100 spent',
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      TextField(
                        key: const ValueKey<String>(
                          'loyalty_points_per_step_input',
                        ),
                        controller: _pointsPerStepCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Points Earned per Step',
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      TextField(
                        key: const ValueKey<String>('loyalty_min_bill_input'),
                        controller: _minBillRupeesCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Minimum Eligible Spend to Earn (₹)',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppTokens.spaceLg),
                const SettingsSectionHeading('Redemption & Expiry'),
                SettingsSurfaceCard(
                  padding: const EdgeInsets.all(AppTokens.spaceMd + 2),
                  child: Column(
                    children: <Widget>[
                      TextField(
                        key:
                            const ValueKey<String>('loyalty_point_value_input'),
                        controller: _pointValueRupeesCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: '1 Point Value (₹)',
                          helperText:
                              'Example: 1.00 = ₹1 per point, 0.50 = 50 paise',
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      TextField(
                        key: const ValueKey<String>(
                          'loyalty_max_redeem_pct_input',
                        ),
                        controller: _maxRedeemPctCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Max Bill Payable via Points (%)',
                          helperText: '0 to 100',
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      TextField(
                        key: const ValueKey<String>(
                          'loyalty_min_redeem_pts_input',
                        ),
                        controller: _minRedeemPtsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Minimum Points per Redemption',
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      TextField(
                        key:
                            const ValueKey<String>('loyalty_expiry_days_input'),
                        controller: _expiryDaysCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Points Expiry (Days, optional)',
                          helperText: 'Leave blank for points that never expire',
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
