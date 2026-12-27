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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: AppTokens.spaceMd),
                  child: Image.asset(
                    'assets/icons/billbench_header_logo.png',
                    height: 38,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                    semanticLabel: 'BillBench',
                  ),
                ),
              ),
              Text(
                l10n.setupHeading,
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                l10n.setupSubheading,
                style: theme.textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppTokens.spaceLg),
              if (formState.errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(AppTokens.spaceMd),
                  decoration: BoxDecoration(
                    color: AppColors.dangerSoft,
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    border: Border.all(color: AppColors.dangerBorder),
                  ),
                  child: Text(
                    formState.errorMessage!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
              ],
              Text('Language', style: theme.textTheme.titleMedium),
              const SizedBox(height: AppTokens.spaceSm),
              Row(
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
                  const SizedBox(width: AppTokens.spaceSm),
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
              const SizedBox(height: AppTokens.spaceLg),
              TextFormField(
                key: const ValueKey<String>('setup_name_field'),
                controller: _nameController,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Shop Name *',
                  hintText: 'Sharma Kirana Store',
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
              const SizedBox(height: AppTokens.spaceLg),
              TextFormField(
                key: const ValueKey<String>('setup_pin_field'),
                controller: _pinController,
                obscureText: true,
                textInputAction: TextInputAction.next,
                keyboardType: TextInputType.number,
                maxLength: 6,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                decoration: const InputDecoration(
                  labelText: 'Shopkeeper PIN * (4-6 digits)',
                  counterText: '',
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
                obscureText: true,
                textInputAction: TextInputAction.done,
                keyboardType: TextInputType.number,
                maxLength: 6,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                decoration: const InputDecoration(
                  labelText: 'Confirm PIN *',
                  helperText: 'Locks Khata, Reports, Cancel, Restore',
                  counterText: '',
                ),
                validator: (String? value) {
                  if (value != _pinController.text) {
                    return 'PINs do not match.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppTokens.spaceLg),
            ],
          ),
        ),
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
    final background = selected ? AppColors.primary : AppColors.surface;
    final border = selected ? AppColors.primary : AppColors.borderSubtle;
    final textColor = selected ? AppColors.textOnAccent : AppColors.primary;

    return AnimatedContainer(
      duration: AppTokens.motionFast,
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        border: Border.all(color: border),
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
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.spaceMd),
            child: Text(
              label,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: textColor,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}
