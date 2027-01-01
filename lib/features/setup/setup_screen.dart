// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/setup/setup_controller.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// First-run shop identity, language, UPI ID, and PIN setup screen (`REQ-F1`).
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key});

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _upiController = TextEditingController();
  final TextEditingController _pinController = TextEditingController();
  final TextEditingController _confirmPinController = TextEditingController();

  static final RegExp _pinFormat = RegExp(r'^[0-9]{4,6}$');
  bool _obscurePin = true;
  bool _obscureConfirmPin = true;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _upiController.dispose();
    _pinController.dispose();
    _confirmPinController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final saved = await ref.read(setupControllerProvider.notifier).submit(
          name: _nameController.text,
          phone: _phoneController.text,
          address: _addressController.text,
          upiId: _upiController.text,
          pin: _pinController.text,
          confirmPin: _confirmPinController.text,
        );

    if (saved && mounted) {
      unawaited(AppRouter.goToHome(context));
    }
  }

  @override
  Widget build(BuildContext context) {
    final formState = ref.watch(setupControllerProvider);
    final theme = Theme.of(context);
    final l10n = context.l10n;

    return AppShell(
      title: l10n.setupAppBarTitle,
      automaticallyImplyLeading: false,
      bottomCta: CounterButton.primaryCta(
        key: const ValueKey<String>('setup_save_btn'),
        label: l10n.setupSaveButton,
        icon: Icons.storefront_outlined,
        isLoading: formState.isSubmitting,
        onPressed: _handleSubmit,
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: AppTokens.spaceLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Welcoming Brand Header Card
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.spaceLg,
                  vertical: AppTokens.spaceLg,
                ),
                decoration: BoxDecoration(
                  color: AppColors.cream.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.primaryBorder),
                ),
                child: Column(
                  children: [
                    Image.asset(
                      'assets/icons/billbench_header_logo.png',
                      height: 40,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.medium,
                      semanticLabel: 'BillBench',
                    ),
                    const SizedBox(height: AppTokens.spaceSm + 2),
                    Text(
                      l10n.setupHeading,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppTokens.spaceXs),
                    Text(
                      l10n.setupSubheading,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),

              if (formState.errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(AppTokens.spaceMd),
                  decoration: BoxDecoration(
                    color: AppColors.dangerSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.dangerBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: AppColors.danger,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          formState.errorMessage!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: AppColors.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
              ],

              // Step 1: Language Selection Card
              _SetupSectionCard(
                step: '1',
                title: 'Language',
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                    border: Border.all(color: AppColors.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _LanguageOptionTile(
                          key: const ValueKey<String>('setup_lang_en'),
                          label: 'English',
                          selected: formState.language == 'en',
                          onTap: formState.isSubmitting
                              ? null
                              : () => ref
                                  .read(setupControllerProvider.notifier)
                                  .selectLanguage('en'),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _LanguageOptionTile(
                          key: const ValueKey<String>('setup_lang_hi'),
                          label: 'हिन्दी',
                          selected: formState.language == 'hi',
                          onTap: formState.isSubmitting
                              ? null
                              : () => ref
                                  .read(setupControllerProvider.notifier)
                                  .selectLanguage('hi'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),

              // Step 2: Shop Identity Card
              _SetupSectionCard(
                step: '2',
                title: 'Shop Identity',
                child: Column(
                  children: [
                    TextFormField(
                      key: const ValueKey<String>('setup_name_field'),
                      controller: _nameController,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Shop Name *',
                        hintText: 'Sharma Kirana Store',
                        prefixIcon: Icon(Icons.storefront_outlined),
                      ),
                      validator: (String? value) {
                        try {
                          ShopRepository.validateShopName(value ?? '');
                          return null;
                        } on ValidationFailure catch (failure) {
                          return failure.message;
                        }
                      },
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    TextFormField(
                      key: const ValueKey<String>('setup_phone_field'),
                      controller: _phoneController,
                      textInputAction: TextInputAction.next,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Shop Phone (Optional)',
                        hintText: '98XXXXXXXX',
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    TextFormField(
                      key: const ValueKey<String>('setup_address_field'),
                      controller: _addressController,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Address (Optional, shown on bills)',
                        hintText: 'Main Market, Ward 4',
                        prefixIcon: Icon(Icons.location_on_outlined),
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    TextFormField(
                      key: const ValueKey<String>('setup_upi_field'),
                      controller: _upiController,
                      textInputAction: TextInputAction.next,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'UPI ID for Payment QR (Optional)',
                        hintText: 'sharma.kirana@upi',
                        helperText: 'Used for dynamic upi://pay QRs only.',
                        prefixIcon: Icon(Icons.qr_code_2_outlined),
                      ),
                      validator: (String? value) {
                        try {
                          ShopRepository.validateOptionalUpiId(value);
                          return null;
                        } on ValidationFailure catch (failure) {
                          return failure.message;
                        }
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),

              // Step 3: Security PIN Card
              _SetupSectionCard(
                step: '3',
                title: 'Owner Security PIN',
                child: Column(
                  children: [
                    TextFormField(
                      key: const ValueKey<String>('setup_pin_field'),
                      controller: _pinController,
                      obscureText: _obscurePin,
                      textInputAction: TextInputAction.next,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      decoration: InputDecoration(
                        labelText: 'Shopkeeper PIN * (4-6 digits)',
                        counterText: '',
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                          onPressed: () =>
                              setState(() => _obscurePin = !_obscurePin),
                          icon: Icon(
                            _obscurePin
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (String? value) {
                        if (!_pinFormat.hasMatch(value ?? '')) {
                          return 'PIN must be 4 to 6 numeric digits.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    TextFormField(
                      key: const ValueKey<String>('setup_confirm_pin_field'),
                      controller: _confirmPinController,
                      obscureText: _obscureConfirmPin,
                      textInputAction: TextInputAction.done,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      decoration: InputDecoration(
                        labelText: 'Confirm PIN *',
                        helperText: 'Locks Khata, Reports, Cancel, Restore',
                        counterText: '',
                        prefixIcon: const Icon(Icons.verified_user_outlined),
                        suffixIcon: IconButton(
                          onPressed: () => setState(
                            () => _obscureConfirmPin = !_obscureConfirmPin,
                          ),
                          icon: Icon(
                            _obscureConfirmPin
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (String? value) {
                        if (value != _pinController.text) {
                          return 'PINs do not match.';
                        }
                        return null;
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SetupSectionCard extends StatelessWidget {
  const _SetupSectionCard({
    required this.step,
    required this.title,
    required this.child,
  });

  final String step;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  step,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd),
          child,
        ],
      ),
    );
  }
}

class _LanguageOptionTile extends StatelessWidget {
  const _LanguageOptionTile({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final background = selected ? AppColors.primary : Colors.transparent;
    final textColor = selected ? AppColors.textOnAccent : AppColors.primary;

    return AnimatedContainer(
      duration: AppTokens.motionFast,
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTokens.radiusPill),
          child: Container(
            constraints: const BoxConstraints(
              minHeight: AppTokens.minTouchTarget,
            ),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.spaceSm),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selected) ...[
                    const Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    label,
                    maxLines: 1,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: textColor,
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
