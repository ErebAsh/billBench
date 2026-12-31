// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/loyalty_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/accounting/khata_risk_scorer.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/khata/credit_limit_checker.dart';
import 'package:billbench/domain/payments/upi_utr_validator.dart';
import 'package:billbench/domain/pricing/loyalty_calculator.dart';
import 'package:billbench/domain/pricing/round_off_calculator.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:billbench/features/billing/widgets/manager_override_dialog.dart';
import 'package:billbench/features/billing/widgets/pinned_customers_bar.dart';
import 'package:billbench/features/billing/widgets/upi_qr_dialog.dart';
import 'package:billbench/services/display/customer_display_server.dart';
import 'package:billbench/services/hardware/cash_drawer_service.dart';
import 'package:billbench/services/hardware/pole_display_service.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Quick payment presets on [CheckoutScreen] (`F10`).
enum CheckoutPaymentMode {
  cash('Cash'),
  upi('UPI'),
  khata('Khata'),
  split('Split');

  const CheckoutPaymentMode(this.label);

  final String label;
}

/// Optional async gate invoked before persisting when `upiPaise > 0` (`F11`).
typedef UpiPaymentVerificationHook = Future<bool> Function(
  BuildContext context, {
  required int upiPaise,
});

/// Split-tender checkout screen enforcing exact integer-paise conservation (`T7`),
/// bounded discounts (`T8`), mandatory customer linkage for Khata (`T6`), and
/// atomic transaction finalization (`F10`, `T9`).
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({
    this.onVerifyUpiPayment,
    super.key,
  });

  final UpiPaymentVerificationHook? onVerifyUpiPayment;

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  final TextEditingController _discountController = TextEditingController();
  final TextEditingController _miscController = TextEditingController();
  final TextEditingController _cashController = TextEditingController();
  final TextEditingController _upiController = TextEditingController();
  final TextEditingController _upiUtrController = TextEditingController();
  final TextEditingController _khataController = TextEditingController();
  final TextEditingController _loyaltyPtsController = TextEditingController();
  final TextEditingController _storeCreditController = TextEditingController();

  CheckoutPaymentMode _mode = CheckoutPaymentMode.cash;
  RoundOffMode _roundOffMode = RoundOffMode.none;
  String? _miscChargeLabel;
  int? _selectedCustomerId;
  bool _isSaving = false;
  String? _discountError;
  String? _miscError;
  String? _errorMessage;
  ManagerOverrideApproval? _approvedDiscountOverride;
  int? _approvedOverrideSubtotal;
  int? _approvedOverrideDiscount;

  @override
  void initState() {
    super.initState();
    final cart = ref.read(cartProvider);
    _selectedCustomerId = cart.selectedCustomerId;
    if (cart.discountPaise > 0) {
      _discountController.text = PaiseFormatter.formatPlain(cart.discountPaise);
    }
    _applySingleTenderPrefill(CheckoutPaymentMode.cash, cart.totalPaise);
  }

  @override
  void dispose() {
    _discountController.dispose();
    _miscController.dispose();
    _cashController.dispose();
    _upiController.dispose();
    _upiUtrController.dispose();
    _khataController.dispose();
    _loyaltyPtsController.dispose();
    _storeCreditController.dispose();
    super.dispose();
  }

  void _applySingleTenderPrefill(
    CheckoutPaymentMode mode,
    int billTotalPaise, {
    int walletAppliedPaise = 0,
  }) {
    final targetPaise =
        (billTotalPaise - walletAppliedPaise).clamp(0, billTotalPaise);
    final formatted =
        targetPaise == 0 ? '0.00' : PaiseFormatter.formatPlain(targetPaise);
    switch (mode) {
      case CheckoutPaymentMode.cash:
        _cashController.text = formatted;
        _upiController.text = '0.00';
        _khataController.text = '0.00';
      case CheckoutPaymentMode.upi:
        _cashController.text = '0.00';
        _upiController.text = formatted;
        _khataController.text = '0.00';
      case CheckoutPaymentMode.khata:
        _cashController.text = '0.00';
        _upiController.text = '0.00';
        _khataController.text = formatted;
      case CheckoutPaymentMode.split:
        break;
    }
  }

  int? _parseOptionalAmount(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 0;
    return PaiseFormatter.parseInput(trimmed);
  }

  int? _parseOptionalPoints(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 0;
    return int.tryParse(trimmed);
  }

  int _currentWalletAppliedPaise(LoyaltyWalletSnapshot? wallet) {
    final pts = _parseOptionalPoints(_loyaltyPtsController.text) ?? 0;
    final pointVal = wallet?.policy.pointValuePaise ?? 0;
    final loyaltyPaise = (pts > 0 && pointVal > 0) ? (pts * pointVal) : 0;
    final storeCreditPaise =
        _parseOptionalAmount(_storeCreditController.text) ?? 0;
    return loyaltyPaise + (storeCreditPaise > 0 ? storeCreditPaise : 0);
  }

  void _onWalletFieldChanged(
    int billTotalPaise,
    LoyaltyWalletSnapshot? wallet,
  ) {
    setState(() {
      _errorMessage = null;
      if (_mode != CheckoutPaymentMode.split) {
        _applySingleTenderPrefill(
          _mode,
          billTotalPaise,
          walletAppliedPaise: _currentWalletAppliedPaise(wallet),
        );
      }
    });
    _publishCheckoutPreview(ref.read(cartProvider));
  }

  bool _hasMatchingOverride(int subtotalPaise, int discountPaise) {
    final approval = _approvedDiscountOverride;
    if (approval == null) return false;
    return _approvedOverrideSubtotal == subtotalPaise &&
        _approvedOverrideDiscount == discountPaise;
  }

  ({int discountPaise, String? error, bool requiresOverride}) _evaluateDiscount(
    int subtotalPaise,
  ) {
    final parsed = _parseOptionalAmount(_discountController.text);
    if (parsed == null || parsed < 0) {
      return (
        discountPaise: 0,
        error: 'Enter a valid discount amount.',
        requiresOverride: false,
      );
    }
    if (parsed > subtotalPaise) {
      return (
        discountPaise: parsed,
        error:
            'Discount cannot exceed subtotal (${PaiseFormatter.format(subtotalPaise)}).',
        requiresOverride: false,
      );
    }
    final actor = ref.read(effectiveStaffActorProvider);
    final rbac = RbacPolicy.evaluateDiscount(
      actor: actor,
      subtotalPaise: subtotalPaise,
      discountPaise: parsed,
    );
    if (!rbac.allowed) {
      if (rbac.requiresManagerOverride &&
          _hasMatchingOverride(subtotalPaise, parsed)) {
        return (
          discountPaise: parsed,
          error: null,
          requiresOverride: false,
        );
      }
      return (
        discountPaise: parsed,
        error: rbac.denialReason,
        requiresOverride: rbac.requiresManagerOverride,
      );
    }
    return (
      discountPaise: parsed,
      error: null,
      requiresOverride: false,
    );
  }

  Future<bool> _requestDiscountOverride(
    int subtotalPaise,
    int discountPaise,
  ) async {
    final actor = ref.read(effectiveStaffActorProvider);
    final approval = await showManagerOverrideDialog(
      context,
      request: ManagerOverrideRequest(
        action: ManagerOverrideAction.highDiscount,
        requestedBy: actor,
        subtotalPaise: subtotalPaise,
        discountPaise: discountPaise,
      ),
    );
    if (!mounted || approval == null) return false;

    final miscEval = _evaluateMiscCharge();
    setState(() {
      _approvedDiscountOverride = approval;
      _approvedOverrideSubtotal = subtotalPaise;
      _approvedOverrideDiscount = discountPaise;
      _discountError = null;
      _errorMessage = null;
      ref.read(cartProvider.notifier).setDiscountPaise(discountPaise);
      final quote = _computeSummaryQuote(
        subtotalPaise,
        discountPaise,
        miscEval.error == null ? miscEval.miscPaise : 0,
      );
      if (_mode != CheckoutPaymentMode.split) {
        _applySingleTenderPrefill(_mode, quote.totalPaise);
      }
    });
    return true;
  }

  ({int miscPaise, String? error}) _evaluateMiscCharge() {
    final parsed = _parseOptionalAmount(_miscController.text);
    if (parsed == null || parsed < 0) {
      return (miscPaise: 0, error: 'Enter a valid carry-bag / misc amount.');
    }
    return (miscPaise: parsed, error: null);
  }

  RoundOffQuote _computeSummaryQuote(
    int subtotalPaise,
    int discountPaise,
    int miscPaise,
  ) {
    return RoundOffCalculator.compute(
      subtotalPaise: subtotalPaise,
      discountPaise: discountPaise,
      miscChargesPaise: miscPaise,
      miscChargeLabel: _miscChargeLabel,
      mode: _roundOffMode,
    );
  }

  void _onDiscountChanged(int subtotalPaise) {
    final parsedRaw = _parseOptionalAmount(_discountController.text);
    if (_approvedDiscountOverride != null &&
        (parsedRaw != _approvedOverrideDiscount ||
            subtotalPaise != _approvedOverrideSubtotal)) {
      _approvedDiscountOverride = null;
      _approvedOverrideSubtotal = null;
      _approvedOverrideDiscount = null;
    }
    final eval = _evaluateDiscount(subtotalPaise);
    final miscEval = _evaluateMiscCharge();
    setState(() {
      _discountError = eval.error;
      _errorMessage = null;
      if (eval.error == null) {
        ref.read(cartProvider.notifier).setDiscountPaise(eval.discountPaise);
        final quote = _computeSummaryQuote(
          subtotalPaise,
          eval.discountPaise,
          miscEval.error == null ? miscEval.miscPaise : 0,
        );
        if (_mode != CheckoutPaymentMode.split) {
          _applySingleTenderPrefill(_mode, quote.totalPaise);
        }
      }
    });
  }

  void _onMiscChargeChanged(int subtotalPaise, {String? customLabel}) {
    final discountEval = _evaluateDiscount(subtotalPaise);
    final miscEval = _evaluateMiscCharge();
    setState(() {
      _miscError = miscEval.error;
      _miscChargeLabel = customLabel ??
          (miscEval.miscPaise > 0 ? 'Carry Bag / Misc' : null);
      _errorMessage = null;
      if (discountEval.error == null && miscEval.error == null) {
        final quote = _computeSummaryQuote(
          subtotalPaise,
          discountEval.discountPaise,
          miscEval.miscPaise,
        );
        if (_mode != CheckoutPaymentMode.split) {
          _applySingleTenderPrefill(_mode, quote.totalPaise);
        }
      }
    });
  }

  void _selectCarryBagPreset(CarryBagPreset preset, int subtotalPaise) {
    _miscController.text =
        preset.chargePaise == 0 ? '' : PaiseFormatter.formatPlain(preset.chargePaise);
    _onMiscChargeChanged(
      subtotalPaise,
      customLabel: preset.chargePaise == 0 ? null : preset.label,
    );
  }

  void _toggleRoundOff(bool enabled, int subtotalPaise) {
    final discountEval = _evaluateDiscount(subtotalPaise);
    final miscEval = _evaluateMiscCharge();
    setState(() {
      _roundOffMode = enabled ? RoundOffMode.nearestRupee : RoundOffMode.none;
      _errorMessage = null;
      if (discountEval.error == null && miscEval.error == null) {
        final quote = _computeSummaryQuote(
          subtotalPaise,
          discountEval.discountPaise,
          miscEval.miscPaise,
        );
        if (_mode != CheckoutPaymentMode.split) {
          _applySingleTenderPrefill(_mode, quote.totalPaise);
        }
      }
    });
  }

  void _publishCheckoutPreview(CartState cart) {
    final shop = ref.read(shopProfileProvider).asData?.value;
    final upiPaise = _parseOptionalAmount(_upiController.text) ?? 0;
    ref.read(customerDisplayServerProvider.notifier).publishCheckout(
          shopName: shop?.name ?? 'BillBench',
          cart: cart,
          upiDuePaise: upiPaise,
          upiId: shop?.upiId,
          isPaid: false,
        );
  }

  void _selectMode(CheckoutPaymentMode mode, int billTotalPaise) {
    setState(() {
      _mode = mode;
      _errorMessage = null;
      if (mode != CheckoutPaymentMode.split) {
        _applySingleTenderPrefill(mode, billTotalPaise);
      }
    });
    _publishCheckoutPreview(ref.read(cartProvider));
  }

  void _onTenderFieldChanged() {
    setState(() {
      _mode = CheckoutPaymentMode.split;
      _errorMessage = null;
    });
    _publishCheckoutPreview(ref.read(cartProvider));
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final customersAsync = ref.watch(customersWithBalanceProvider);
    final customers =
        customersAsync.asData?.value ?? const <CustomerSummary>[];
    final topRegularCustomers =
        ref.watch(topRegularCustomersProvider).asData?.value ??
            const <CustomerSummary>[];
    final textTheme = Theme.of(context).textTheme;

    if (cart.isEmpty) {
      return AppShell(
        title: 'Checkout',
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'No items in cart to check out.',
                style: textTheme.titleMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              CounterButton(
                key: const ValueKey<String>('checkout_back_to_billing_btn'),
                label: 'Back to Billing',
                variant: CounterButtonVariant.primary,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      );
    }

    final discountEval = _evaluateDiscount(cart.subtotalPaise);
    final miscEval = _evaluateMiscCharge();
    final activeDiscountPaise =
        discountEval.error == null ? discountEval.discountPaise : cart.discountPaise;
    final activeMiscPaise = miscEval.error == null ? miscEval.miscPaise : 0;
    final summaryQuote = _computeSummaryQuote(
      cart.subtotalPaise,
      activeDiscountPaise,
      activeMiscPaise,
    );
    final billTotalPaise = summaryQuote.totalPaise;

    final cashPaise = _parseOptionalAmount(_cashController.text) ?? 0;
    final upiPaise = _parseOptionalAmount(_upiController.text) ?? 0;
    final khataPaise = _parseOptionalAmount(_khataController.text) ?? 0;
    final walletAsync = _selectedCustomerId == null
        ? null
        : ref.watch(customerLoyaltyWalletProvider(_selectedCustomerId!));
    final loyaltyWallet = walletAsync?.asData?.value;
    final loyaltyPtsRequested =
        _parseOptionalPoints(_loyaltyPtsController.text) ?? 0;
    final loyaltyPaise = loyaltyWallet != null && loyaltyPtsRequested > 0
        ? loyaltyPtsRequested * loyaltyWallet.policy.pointValuePaise
        : 0;
    final storeCreditPaise =
        _parseOptionalAmount(_storeCreditController.text) ?? 0;
    final splitSumPaise = cashPaise +
        upiPaise +
        khataPaise +
        loyaltyPaise +
        storeCreditPaise;
    final remainingPaise = billTotalPaise - splitSumPaise;

    CustomerSummary? selectedCustomer;
    for (final c in customers) {
      if (c.id == _selectedCustomerId) {
        selectedCustomer = c;
        break;
      }
    }

    final creditLimitExceeded = selectedCustomer != null &&
        selectedCustomer.wouldExceedCreditLimit(khataPaise);
    final riskProfile = _selectedCustomerId == null
        ? null
        : ref
            .watch(customerRiskProfileProvider(_selectedCustomerId!))
            .asData
            ?.value;
    final khataGate = (riskProfile != null && khataPaise > 0)
        ? KhataRiskScorer.evaluateCreditGate(
            profile: riskProfile,
            additionalKhataPaise: khataPaise,
            actor: ref.watch(effectiveStaffActorProvider),
          )
        : null;

    return AppShell(
      title: 'Checkout',
      useScreenPadding: false,
      bottomCta: CounterButton.primaryCta(
        key: const ValueKey<String>('checkout_complete_btn'),
        label: upiPaise > 0
            ? 'Show UPI QR & Complete • ${PaiseFormatter.format(billTotalPaise)}'
            : 'Complete Bill • ${PaiseFormatter.format(billTotalPaise)}',
        icon: upiPaise > 0 ? Icons.qr_code_2 : Icons.check_circle_outline,
        isLoading: _isSaving,
        onPressed: _isSaving
            ? null
            : () => unawaited(_completeBill(cart, customers)),
      ),
      body: Column(
        children: [
          if (_errorMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.screenMargin,
                AppTokens.spaceSm,
                AppTokens.screenMargin,
                0,
              ),
              child: Container(
                key: const ValueKey<String>('checkout_error_banner'),
                width: double.infinity,
                padding: const EdgeInsets.all(AppTokens.spaceMd),
                decoration: BoxDecoration(
                  color: AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  border: Border.all(color: AppColors.dangerBorder),
                ),
                child: Text(
                  _errorMessage!,
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppTokens.screenMargin),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SummaryCard(
                  lineCount: cart.lineCount,
                  subtotalPaise: cart.subtotalPaise,
                  discountController: _discountController,
                  discountError: _discountError ?? discountEval.error,
                  billTotalPaise: billTotalPaise,
                  miscChargesPaise: activeMiscPaise,
                  miscChargeLabel: _miscChargeLabel,
                  roundOffPaise: summaryQuote.roundOffPaise,
                  showOverrideButton: discountEval.requiresOverride,
                  approvedOverrideBy: _hasMatchingOverride(
                    cart.subtotalPaise,
                    activeDiscountPaise,
                  )
                      ? _approvedDiscountOverride?.approver.name
                      : null,
                  onRequestOverride: () => unawaited(
                    _requestDiscountOverride(
                      cart.subtotalPaise,
                      discountEval.discountPaise,
                    ),
                  ),
                  onDiscountChanged: (_) =>
                      _onDiscountChanged(cart.subtotalPaise),
                ),
                const SizedBox(height: AppTokens.cardGap),
                Text(
                  'Payment Mode',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Wrap(
                  spacing: AppTokens.spaceSm,
                  runSpacing: AppTokens.spaceSm,
                  children: [
                    for (final mode in CheckoutPaymentMode.values)
                      CounterButton(
                        key: ValueKey<String>('checkout_mode_${mode.name}'),
                        label: mode.label,
                        variant: _mode == mode
                            ? CounterButtonVariant.primary
                            : CounterButtonVariant.secondary,
                        onPressed: () => _selectMode(mode, billTotalPaise),
                      ),
                  ],
                ),
                const SizedBox(height: AppTokens.cardGap),
                _TenderFieldsCard(
                  cashController: _cashController,
                  upiController: _upiController,
                  upiUtrController: _upiUtrController,
                  showUpiUtrField:
                      upiPaise > 0 || _mode == CheckoutPaymentMode.upi,
                  khataController: _khataController,
                  splitSumPaise: splitSumPaise,
                  remainingPaise: remainingPaise,
                  onChanged: _onTenderFieldChanged,
                ),
                if (loyaltyWallet != null &&
                    (loyaltyWallet.policy.enabled ||
                        loyaltyWallet.redeemablePoints > 0 ||
                        loyaltyWallet.storeCreditPaise > 0)) ...[
                  const SizedBox(height: AppTokens.cardGap),
                  _LoyaltyRedemptionCard(
                    wallet: loyaltyWallet,
                    billTotalPaise: billTotalPaise,
                    cashPaise: cashPaise,
                    upiPaise: upiPaise,
                    khataPaise: khataPaise,
                    pointsController: _loyaltyPtsController,
                    storeCreditController: _storeCreditController,
                    onChanged: () =>
                        _onWalletFieldChanged(billTotalPaise, loyaltyWallet),
                  ),
                ],
                const SizedBox(height: AppTokens.cardGap),
                _AdjustmentsCard(
                  miscController: _miscController,
                  miscError: _miscError ?? miscEval.error,
                  activeMiscPaise: activeMiscPaise,
                  roundOffMode: _roundOffMode,
                  roundOffPaise: summaryQuote.roundOffPaise,
                  onMiscChanged: (_) => _onMiscChargeChanged(cart.subtotalPaise),
                  onPresetSelected: (CarryBagPreset p) =>
                      _selectCarryBagPreset(p, cart.subtotalPaise),
                  onRoundOffToggled: (bool enabled) =>
                      _toggleRoundOff(enabled, cart.subtotalPaise),
                ),
                const SizedBox(height: AppTokens.cardGap),
                _CustomerSection(
                  customers: customers,
                  topRegularCustomers: topRegularCustomers,
                  selectedCustomerId: _selectedCustomerId,
                  selectedCustomer: selectedCustomer,
                  khataPaise: khataPaise,
                  creditLimitExceeded: creditLimitExceeded,
                  khataGate: khataGate,
                  onSelectCustomer: (int? customerId) {
                    CustomerSummary? match;
                    for (final c in customers) {
                      if (c.id == customerId) {
                        match = c;
                        break;
                      }
                    }
                    setState(() {
                      _selectedCustomerId = customerId;
                      _loyaltyPtsController.clear();
                      _storeCreditController.clear();
                      _errorMessage = null;
                      if (_mode != CheckoutPaymentMode.split) {
                        _applySingleTenderPrefill(_mode, billTotalPaise);
                      }
                    });
                    ref.read(cartProvider.notifier).selectCustomer(
                          customerId,
                          customerName: match?.name,
                        );
                  },
                  onCreateCustomer: () =>
                      unawaited(_showCreateCustomerDialog()),
                ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmCreditLimitOverride({
    required CustomerSummary customer,
    required CreditLimitEvaluation eval,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          key: const ValueKey<String>('checkout_credit_override_dialog'),
          title: const Text('Credit Limit Exceeded'),
          content: Text(
            '${customer.name} will reach ${PaiseFormatter.format(eval.projectedBalancePaise)} '
            '(limit ${PaiseFormatter.format(eval.creditLimitPaise!)}, '
            'over by ${PaiseFormatter.format(eval.excessPaise)}).\n\n'
            'Allow owner override and complete this Khata bill?',
          ),
          actions: <Widget>[
            TextButton(
              key: const ValueKey<String>('checkout_credit_override_cancel_btn'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              key: const ValueKey<String>('checkout_credit_override_confirm_btn'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Allow & Save'),
            ),
          ],
        );
      },
    );
    return confirmed == true;
  }

  Future<void> _showCreateCustomerDialog() async {
    final repo = ref.read(customerRepositoryProvider);
    final created = await showDialog<({int id, String name})>(
      context: context,
      builder: (BuildContext _) => _CreateCustomerDialog(repository: repo),
    );

    if (!mounted || created == null) return;
    setState(() {
      _selectedCustomerId = created.id;
      _errorMessage = null;
    });
    ref.read(cartProvider.notifier).selectCustomer(
          created.id,
          customerName: created.name,
        );
  }

  Future<void> _completeBill(
    CartState cart,
    List<CustomerSummary> customers,
  ) async {
    var discountEval = _evaluateDiscount(cart.subtotalPaise);
    if (discountEval.requiresOverride) {
      final approved = await _requestDiscountOverride(
        cart.subtotalPaise,
        discountEval.discountPaise,
      );
      if (!mounted || !approved) return;
      discountEval = _evaluateDiscount(cart.subtotalPaise);
    }
    if (discountEval.error != null) {
      setState(() {
        _discountError = discountEval.error;
        _errorMessage = discountEval.error;
      });
      return;
    }

    final miscEval = _evaluateMiscCharge();
    if (miscEval.error != null) {
      setState(() {
        _miscError = miscEval.error;
        _errorMessage = miscEval.error;
      });
      return;
    }

    final cashPaise = _parseOptionalAmount(_cashController.text);
    final upiPaise = _parseOptionalAmount(_upiController.text);
    final khataPaise = _parseOptionalAmount(_khataController.text);
    final loyaltyPts = _parseOptionalPoints(_loyaltyPtsController.text);
    final storeCreditPaise =
        _parseOptionalAmount(_storeCreditController.text);
    if (cashPaise == null ||
        upiPaise == null ||
        khataPaise == null ||
        loyaltyPts == null ||
        storeCreditPaise == null ||
        loyaltyPts < 0 ||
        storeCreditPaise < 0) {
      setState(() {
        _errorMessage =
            'Enter valid non-negative amounts for all payment and wallet fields.';
      });
      return;
    }

    final wallet = _selectedCustomerId == null
        ? null
        : ref
            .read(customerLoyaltyWalletProvider(_selectedCustomerId!))
            .asData
            ?.value;
    var loyaltyPaise = 0;
    if (loyaltyPts > 0 || storeCreditPaise > 0) {
      if (_selectedCustomerId == null) {
        setState(() {
          _errorMessage =
              'Select a customer before redeeming loyalty points or store credit.';
        });
        return;
      }
      if (wallet == null) {
        setState(() {
          _errorMessage = 'Customer wallet is still loading; try again.';
        });
        return;
      }
      try {
        final billTotalPreview = _computeSummaryQuote(
          cart.subtotalPaise,
          discountEval.discountPaise,
          miscEval.miscPaise,
        ).totalPaise;
        final quote = LoyaltyCalculator.validateAndQuoteRedemption(
          policy: wallet.policy,
          pointsToRedeem: loyaltyPts,
          availablePoints: wallet.redeemablePoints,
          billTotalPaise: billTotalPreview,
          hasCustomer: true,
        );
        loyaltyPaise = quote.redeemedPaise;
        LoyaltyCalculator.validateStoreCreditRedemption(
          requestedPaise: storeCreditPaise,
          availableStoreCreditPaise: wallet.storeCreditPaise,
          remainingBillPaise: billTotalPreview - loyaltyPaise,
          hasCustomer: true,
        );
      } on AppFailure catch (err) {
        setState(() {
          _errorMessage = err.message;
        });
        return;
      }
    }

    final quote = _computeSummaryQuote(
      cart.subtotalPaise,
      discountEval.discountPaise,
      miscEval.miscPaise,
    );
    final billTotalPaise = quote.totalPaise;
    if (cashPaise + upiPaise + khataPaise + loyaltyPaise + storeCreditPaise !=
        billTotalPaise) {
      setState(() {
        _errorMessage =
            'Cash, UPI, Khata, and wallet amounts must add up to ${PaiseFormatter.format(billTotalPaise)}.';
      });
      return;
    }

    if (khataPaise > 0 && _selectedCustomerId == null) {
      setState(() {
        _errorMessage = 'Select a customer before adding credit to Khata.';
      });
      return;
    }

    final activeStaff = ref.read(effectiveStaffActorProvider);
    ManagerOverrideApproval? khataOverrideApproval;
    if (khataPaise > 0 && _selectedCustomerId != null) {
      CustomerSummary? customer;
      for (final c in customers) {
        if (c.id == _selectedCustomerId) {
          customer = c;
          break;
        }
      }
      final riskProfile = ref
              .read(customerRiskProfileProvider(_selectedCustomerId!))
              .asData
              ?.value ??
          await ref
              .read(khataRepositoryProvider)
              .getCustomerRiskProfile(_selectedCustomerId!);
      if (!mounted) return;
      if (riskProfile != null) {
        final gate = KhataRiskScorer.evaluateCreditGate(
          profile: riskProfile,
          additionalKhataPaise: khataPaise,
          actor: activeStaff,
        );
        if (gate.requiresManagerPin) {
          final approval = await showManagerOverrideDialog(
            context,
            request: ManagerOverrideRequest(
              action: ManagerOverrideAction.khataLimitOverride,
              requestedBy: activeStaff,
              customerName: riskProfile.customerName,
              projectedBalancePaise: gate.projectedBalancePaise,
              creditLimitPaise: gate.creditLimitPaise,
              maxDaysPastDue: gate.maxDaysPastDue,
              riskTierLabel: gate.riskTier.displayLabel,
            ),
          );
          if (!mounted || approval == null) return;
          khataOverrideApproval = approval;
        } else if (gate.requiresSoftConfirm && customer != null) {
          final limitEval = CreditLimitChecker.evaluate(
            currentBalancePaise: customer.balancePaise,
            additionalKhataPaise: khataPaise,
            creditLimitPaise: customer.creditLimitPaise,
          );
          if (limitEval.isExceeded) {
            final allowed = await _confirmCreditLimitOverride(
              customer: customer,
              eval: limitEval,
            );
            if (!mounted || !allowed) return;
          }
        }
      } else if (customer != null) {
        final limitEval = CreditLimitChecker.evaluate(
          currentBalancePaise: customer.balancePaise,
          additionalKhataPaise: khataPaise,
          creditLimitPaise: customer.creditLimitPaise,
        );
        if (limitEval.isExceeded) {
          final allowed = await _confirmCreditLimitOverride(
            customer: customer,
            eval: limitEval,
          );
          if (!mounted || !allowed) return;
        }
      }
    }

    String? capturedUtr;
    if (upiPaise > 0) {
      try {
        capturedUtr = UpiUtrValidator.validateOptional(_upiUtrController.text);
      } on ValidationFailure catch (err) {
        setState(() => _errorMessage = err.message);
        return;
      }

      if (widget.onVerifyUpiPayment != null) {
        final verified = await widget.onVerifyUpiPayment!(
          context,
          upiPaise: upiPaise,
        );
        if (!mounted || !verified) return;
      } else {
        final shop = ref.read(shopProfileProvider).asData?.value ??
            await ref.read(shopRepositoryProvider).getShop();
        if (!mounted) return;
        final upiId = shop?.upiId?.trim() ?? '';
        if (upiId.isEmpty) {
          setState(() {
            _errorMessage =
                'Add your shop UPI ID in Settings before accepting UPI payments.';
          });
          return;
        }
        final result = await showUpiQrCaptureDialog(
          context,
          upiId: upiId,
          shopName: shop!.name,
          upiPaise: upiPaise,
          transactionNote: 'Bill Payment',
          initialUtr: _upiUtrController.text,
        );
        if (!mounted || result == null || !result.confirmed) return;
        capturedUtr = result.utrCode;
        if (capturedUtr != null) {
          _upiUtrController.text = capturedUtr;
        }
      }
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final hasDiscountOverride = _hasMatchingOverride(
        cart.subtotalPaise,
        discountEval.discountPaise,
      );
      final Map<String, Object?>? mergedOverridePayload;
      if (khataOverrideApproval != null) {
        mergedOverridePayload = khataOverrideApproval.toAuditPayload();
      } else if (hasDiscountOverride) {
        mergedOverridePayload = _approvedDiscountOverride?.toAuditPayload();
      } else {
        mergedOverridePayload = null;
      }
      final draft = CheckoutDraft(
        lines: cart.lines.map((CartLineEntry e) => e.toCartLine()).toList(),
        discountPaise: discountEval.discountPaise,
        miscChargesPaise: quote.miscChargesPaise,
        miscChargeLabel: quote.miscChargeLabel,
        roundOffPaise: quote.roundOffPaise,
        cashPaise: cashPaise,
        upiPaise: upiPaise,
        khataPaise: khataPaise,
        loyaltyPointsToRedeem: loyaltyPts,
        storeCreditPaise: storeCreditPaise,
        customerId: _selectedCustomerId,
        staffId: activeStaff.id > 0 ? activeStaff.id : null,
        preorderId: cart.sourcePreorderId,
        upiUtr: capturedUtr,
        overrideAuditPayload: mergedOverridePayload,
      );
      final saved = await ref.read(billRepositoryProvider).saveBill(draft);

      final shop = ref.read(shopProfileProvider).asData?.value;
      ref.read(customerDisplayServerProvider.notifier).publishCheckout(
            shopName: shop?.name ?? 'BillBench',
            cart: cart,
            upiDuePaise: 0,
            upiId: shop?.upiId,
            isPaid: true,
          );
      ref.read(cartProvider.notifier).clearCart();
      unawaited(
        ref.read(cashDrawerProvider.notifier).kickOnCashCheckout(
              cashPaise: cashPaise,
            ),
      );
      unawaited(
        ref.read(poleDisplayProvider.notifier).showCheckoutTotal(
              totalPaise: saved.bill.totalPaise,
              cashTenderedPaise: cashPaise,
            ),
      );
      unawaited(
        ref.read(counterTtsServiceProvider).speakBillTotal(
              lineCount: saved.items.length,
              totalPaise: saved.bill.totalPaise,
            ),
      );

      if (!mounted) return;
      await Navigator.of(context).pushReplacementNamed(
        AppRoutes.billDetail,
        arguments: BillDetailArgs(billId: saved.bill.id),
      );
    } on AppFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = error.message;
      });
    }
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.lineCount,
    required this.subtotalPaise,
    required this.discountController,
    required this.discountError,
    required this.billTotalPaise,
    required this.miscChargesPaise,
    required this.miscChargeLabel,
    required this.roundOffPaise,
    required this.onDiscountChanged,
    this.showOverrideButton = false,
    this.approvedOverrideBy,
    this.onRequestOverride,
  });

  final int lineCount;
  final int subtotalPaise;
  final TextEditingController discountController;
  final String? discountError;
  final int billTotalPaise;
  final int miscChargesPaise;
  final String? miscChargeLabel;
  final int roundOffPaise;
  final ValueChanged<String> onDiscountChanged;
  final bool showOverrideButton;
  final String? approvedOverrideBy;
  final VoidCallback? onRequestOverride;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Subtotal ($lineCount item${lineCount == 1 ? '' : 's'})',
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              Text(
                PaiseFormatter.format(subtotalPaise),
                key: const ValueKey<String>('checkout_subtotal_text'),
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          TextField(
            key: const ValueKey<String>('checkout_discount_input'),
            controller: discountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Discount (₹)',
              hintText: '0.00',
              errorText: discountError,
            ),
            onChanged: onDiscountChanged,
          ),
          if (showOverrideButton && onRequestOverride != null) ...[
            const SizedBox(height: AppTokens.spaceSm),
            CounterButton(
              key: const ValueKey<String>('checkout_override_btn'),
              label: 'Request Manager Override (PIN)',
              icon: Icons.verified_user_outlined,
              variant: CounterButtonVariant.secondary,
              expand: true,
              onPressed: onRequestOverride,
            ),
          ] else if (approvedOverrideBy != null) ...[
            const SizedBox(height: AppTokens.spaceSm),
            Container(
              key: const ValueKey<String>('checkout_override_approved_badge'),
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.spaceSm,
                vertical: AppTokens.spaceXs,
              ),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                border: Border.all(color: AppColors.primaryBorder),
              ),
              child: Text(
                'Override approved by $approvedOverrideBy',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
          if (miscChargesPaise > 0) ...[
            const SizedBox(height: AppTokens.spaceXs),
            Row(
              children: [
                Expanded(
                  child: Text(
                    miscChargeLabel ?? 'Carry Bag / Misc',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                Text(
                  PaiseFormatter.format(miscChargesPaise),
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
          if (roundOffPaise != 0) ...[
            const SizedBox(height: AppTokens.spaceXs),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Round-Off',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                Text(
                  RoundOffCalculator.formatSignedPaise(roundOffPaise),
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppTokens.spaceMd),
          const Divider(height: 1, color: AppColors.borderSubtle),
          const SizedBox(height: AppTokens.spaceSm),
          Row(
            children: [
              Expanded(
                child: Text(
                  'BILL TOTAL',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                PaiseFormatter.format(billTotalPaise),
                key: const ValueKey<String>('checkout_total_text'),
                style: textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AdjustmentsCard extends StatelessWidget {
  const _AdjustmentsCard({
    required this.miscController,
    required this.miscError,
    required this.activeMiscPaise,
    required this.roundOffMode,
    required this.roundOffPaise,
    required this.onMiscChanged,
    required this.onPresetSelected,
    required this.onRoundOffToggled,
  });

  final TextEditingController miscController;
  final String? miscError;
  final int activeMiscPaise;
  final RoundOffMode roundOffMode;
  final int roundOffPaise;
  final ValueChanged<String> onMiscChanged;
  final ValueChanged<CarryBagPreset> onPresetSelected;
  final ValueChanged<bool> onRoundOffToggled;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Carry-Bag & Round-Off',
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Wrap(
            spacing: AppTokens.spaceXs,
            runSpacing: AppTokens.spaceXs,
            children: [
              for (final preset in RoundOffCalculator.defaultCarryBagPresets)
                ChoiceChip(
                  key: ValueKey<String>('checkout_bag_preset_${preset.id}'),
                  label: Text(preset.label),
                  selected: activeMiscPaise == preset.chargePaise,
                  onSelected: (_) => onPresetSelected(preset),
                ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          TextField(
            key: const ValueKey<String>('checkout_misc_charge_field'),
            controller: miscController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Carry-Bag / Misc Charge (₹)',
              hintText: '0.00',
              errorText: miscError,
            ),
            onChanged: onMiscChanged,
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Nearest-₹ Round-Off',
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      roundOffMode == RoundOffMode.none
                          ? 'Off (exact paise billing)'
                          : 'Delta: ${RoundOffCalculator.formatSignedPaise(roundOffPaise)}',
                      key: const ValueKey<String>('checkout_round_off_text'),
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                key: const ValueKey<String>('checkout_round_off_switch'),
                value: roundOffMode == RoundOffMode.nearestRupee,
                onChanged: onRoundOffToggled,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TenderFieldsCard extends StatelessWidget {
  const _TenderFieldsCard({
    required this.cashController,
    required this.upiController,
    required this.upiUtrController,
    required this.showUpiUtrField,
    required this.khataController,
    required this.splitSumPaise,
    required this.remainingPaise,
    required this.onChanged,
  });

  final TextEditingController cashController;
  final TextEditingController upiController;
  final TextEditingController upiUtrController;
  final bool showUpiUtrField;
  final TextEditingController khataController;
  final int splitSumPaise;
  final int remainingPaise;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isBalanced = remainingPaise == 0;

    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const ValueKey<String>('checkout_cash_input'),
            controller: cashController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Cash Received (₹)'),
            onChanged: (_) => onChanged(),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          TextField(
            key: const ValueKey<String>('checkout_upi_input'),
            controller: upiController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'UPI Amount (₹)'),
            onChanged: (_) => onChanged(),
          ),
          if (showUpiUtrField) ...[
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('checkout_upi_utr_input'),
              controller: upiUtrController,
              maxLength: 22,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'UPI 12-digit UTR / Ref No. (Optional)',
                hintText: 'e.g. 432198765432',
                counterText: '',
              ),
            ),
          ],
          const SizedBox(height: AppTokens.spaceSm),
          TextField(
            key: const ValueKey<String>('checkout_khata_input'),
            controller: khataController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Khata Credit (₹)'),
            onChanged: (_) => onChanged(),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceSm),
            decoration: BoxDecoration(
              color: isBalanced ? AppColors.primarySoft : AppColors.warningSoft,
              borderRadius: BorderRadius.circular(AppTokens.radiusSm),
              border: Border.all(
                color:
                    isBalanced ? AppColors.primaryBorder : AppColors.warningBorder,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Split Sum: ${PaiseFormatter.format(splitSumPaise)}',
                    key: const ValueKey<String>('checkout_split_sum_text'),
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                Text(
                  isBalanced
                      ? 'Balanced'
                      : 'Diff: ${PaiseFormatter.format(remainingPaise)}',
                  key: const ValueKey<String>('checkout_split_balance_text'),
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: isBalanced ? AppColors.primary : AppColors.danger,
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

class _CustomerSection extends StatelessWidget {
  const _CustomerSection({
    required this.customers,
    required this.topRegularCustomers,
    required this.selectedCustomerId,
    required this.selectedCustomer,
    required this.khataPaise,
    required this.creditLimitExceeded,
    this.khataGate,
    required this.onSelectCustomer,
    required this.onCreateCustomer,
  });

  final List<CustomerSummary> customers;
  final List<CustomerSummary> topRegularCustomers;
  final int? selectedCustomerId;
  final CustomerSummary? selectedCustomer;
  final int khataPaise;
  final bool creditLimitExceeded;
  final KhataCreditGateResult? khataGate;
  final ValueChanged<int?> onSelectCustomer;
  final VoidCallback onCreateCustomer;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final needsCustomer = khataPaise > 0 && selectedCustomerId == null;

    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: needsCustomer ? AppColors.dangerBorder : AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  khataPaise > 0
                      ? 'Customer (Required for Khata)'
                      : 'Customer (Optional)',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              CounterButton(
                key: const ValueKey<String>('checkout_new_customer_btn'),
                label: '+ New',
                variant: CounterButtonVariant.tonal,
                onPressed: onCreateCustomer,
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          if (topRegularCustomers.isNotEmpty) ...<Widget>[
            PinnedCustomersBar(
              customers: topRegularCustomers,
              selectedCustomerId: selectedCustomerId,
              onSelectCustomer: onSelectCustomer,
            ),
            const SizedBox(height: AppTokens.spaceSm),
          ],
          DropdownButtonFormField<int?>(
            key: const ValueKey<String>('checkout_customer_dropdown'),
            isExpanded: true,
            initialValue: customers.any((CustomerSummary c) => c.id == selectedCustomerId)
                ? selectedCustomerId
                : null,
            decoration: const InputDecoration(
              labelText: 'Select Customer',
            ),
            items: <DropdownMenuItem<int?>>[
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('Walk-in / No Customer'),
              ),
              for (final summary in customers)
                DropdownMenuItem<int?>(
                  value: summary.id,
                  child: Text(
                    '${summary.name} (Due: ${PaiseFormatter.format(summary.balancePaise)})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: onSelectCustomer,
          ),
          if (needsCustomer) ...[
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'Select or add a customer before adding credit to Khata.',
              key: const ValueKey<String>('checkout_customer_required_hint'),
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (creditLimitExceeded || (khataGate != null && !khataGate!.isClear)) ...[
            const SizedBox(height: AppTokens.spaceSm),
            Container(
              key: const ValueKey<String>('checkout_credit_limit_warning'),
              padding: const EdgeInsets.all(AppTokens.spaceSm),
              decoration: BoxDecoration(
                color: (khataGate?.requiresManagerPin ?? false)
                    ? AppColors.dangerSoft
                    : AppColors.warningSoft,
                borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                border: Border.all(
                  color: (khataGate?.requiresManagerPin ?? false)
                      ? AppColors.dangerBorder
                      : AppColors.warningBorder,
                ),
              ),
              child: Text(
                (khataGate != null && khataGate!.reasons.isNotEmpty)
                    ? '${khataGate!.reasons.join(' ')}'
                        '${khataGate!.requiresManagerPin ? ' (Manager/Owner PIN required)' : ''}'
                    : 'Credit limit warning: Projected due '
                        '${PaiseFormatter.format(selectedCustomer!.balancePaise + khataPaise)} '
                        'exceeds limit ${PaiseFormatter.format(selectedCustomer!.creditLimitPaise!)}.',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}


class _CreateCustomerDialog extends StatefulWidget {
  const _CreateCustomerDialog({required this.repository});

  final CustomerRepository repository;

  @override
  State<_CreateCustomerDialog> createState() => _CreateCustomerDialogState();
}

class _CreateCustomerDialogState extends State<_CreateCustomerDialog> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _limitController = TextEditingController();

  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _limitController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    int? limitPaise;
    final rawLimit = _limitController.text.trim();
    if (rawLimit.isNotEmpty) {
      limitPaise = PaiseFormatter.parseInput(rawLimit);
      if (limitPaise == null || limitPaise < 0) {
        setState(() {
          _error = 'Enter a valid non-negative credit limit.';
        });
        return;
      }
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final row = await widget.repository.createCustomer(
        name: _nameController.text,
        phone: _phoneController.text,
        creditLimitPaise: limitPaise,
      );
      if (!mounted) return;
      Navigator.of(context).pop((id: row.id, name: row.name));
    } on AppFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New Khata Customer'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey<String>('new_customer_name_input'),
              controller: _nameController,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Customer Name *',
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('new_customer_phone_input'),
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone (optional)',
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('new_customer_limit_input'),
              controller: _limitController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Credit Limit ₹ (optional)',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppTokens.spaceSm),
              Text(
                _error!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.danger,
                    ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const ValueKey<String>('new_customer_save_btn'),
          onPressed: _busy ? null : () => unawaited(_submit()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _LoyaltyRedemptionCard extends StatelessWidget {
  const _LoyaltyRedemptionCard({
    required this.wallet,
    required this.billTotalPaise,
    required this.cashPaise,
    required this.upiPaise,
    required this.khataPaise,
    required this.pointsController,
    required this.storeCreditController,
    required this.onChanged,
  });

  final LoyaltyWalletSnapshot wallet;
  final int billTotalPaise;
  final int cashPaise;
  final int upiPaise;
  final int khataPaise;
  final TextEditingController pointsController;
  final TextEditingController storeCreditController;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final maxPoints = LoyaltyCalculator.maxRedeemablePoints(
      policy: wallet.policy,
      availablePoints: wallet.redeemablePoints,
      billTotalPaise: billTotalPaise,
    );
    final earnPreview = LoyaltyCalculator.computeEarnQuote(
      policy: wallet.policy,
      cashPaise: cashPaise,
      upiPaise: upiPaise,
      khataPaise: khataPaise,
      billTimestamp: DateTime.now(),
      hasCustomer: true,
    );

    return Container(
      key: const ValueKey<String>('checkout_loyalty_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Loyalty & Store Credit',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (earnPreview.earnedPoints > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.spaceSm,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.successSoft,
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  ),
                  child: Text(
                    '+${earnPreview.earnedPoints} pts on bill',
                    key: const ValueKey<String>('checkout_loyalty_earn_preview'),
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.success,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            'Available: ${wallet.redeemablePoints} pts '
            '(${PaiseFormatter.format(wallet.pointsValuePaise)}) • '
            'Store Credit: ${PaiseFormatter.format(wallet.storeCreditPaise)}',
            style: textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          if (wallet.policy.enabled && maxPoints > 0) ...[
            const SizedBox(height: AppTokens.spaceSm),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('checkout_loyalty_pts_input'),
                    controller: pointsController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Redeem Points (max $maxPoints)',
                      hintText: '0',
                    ),
                    onChanged: (_) => onChanged(),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                SizedBox(
                  height: AppTokens.minTouchTarget,
                  child: OutlinedButton(
                    key: const ValueKey<String>('checkout_loyalty_max_btn'),
                    onPressed: () {
                      pointsController.text = '$maxPoints';
                      onChanged();
                    },
                    child: const Text('Max Pts'),
                  ),
                ),
              ],
            ),
          ],
          if (wallet.storeCreditPaise > 0) ...[
            const SizedBox(height: AppTokens.spaceSm),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('checkout_store_credit_input'),
                    controller: storeCreditController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Use Store Credit (₹)',
                      hintText: '0.00',
                    ),
                    onChanged: (_) => onChanged(),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                SizedBox(
                  height: AppTokens.minTouchTarget,
                  child: OutlinedButton(
                    key: const ValueKey<String>('checkout_store_credit_max_btn'),
                    onPressed: () {
                      final pts = int.tryParse(pointsController.text.trim()) ?? 0;
                      final loyaltyPaise =
                          pts > 0 ? pts * wallet.policy.pointValuePaise : 0;
                      final remaining = (billTotalPaise - loyaltyPaise)
                          .clamp(0, billTotalPaise);
                      final usable = wallet.storeCreditPaise < remaining
                          ? wallet.storeCreditPaise
                          : remaining;
                      storeCreditController.text =
                          usable == 0 ? '0.00' : PaiseFormatter.formatPlain(usable);
                      onChanged();
                    },
                    child: const Text('Use Credit'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
