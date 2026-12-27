// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:flutter/material.dart';

/// Opens a create-or-edit Khata customer bottom sheet (`F12`).
Future<CustomerRow?> showCustomerFormDialog(
  BuildContext context, {
  required CustomerRepository repository,
  CustomerRow? existing,
}) {
  return showModalBottomSheet<CustomerRow>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (BuildContext _) => _CustomerFormDialog(
      repository: repository,
      existing: existing,
    ),
  );
}

class _CustomerFormDialog extends StatefulWidget {
  const _CustomerFormDialog({
    required this.repository,
    this.existing,
  });

  final CustomerRepository repository;
  final CustomerRow? existing;

  @override
  State<_CustomerFormDialog> createState() => _CustomerFormDialogState();
}

class _CustomerFormDialogState extends State<_CustomerFormDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _limitController;

  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _phoneController = TextEditingController(text: existing?.phone ?? '');
    _limitController = TextEditingController(
      text: existing?.creditLimitPaise == null
          ? ''
          : PaiseFormatter.formatPlain(existing!.creditLimitPaise!),
    );
  }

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
      final existing = widget.existing;
      final row = existing == null
          ? await widget.repository.createCustomer(
              name: _nameController.text,
              phone: _phoneController.text,
              creditLimitPaise: limitPaise,
            )
          : await widget.repository.updateCustomer(
              customerId: existing.id,
              name: _nameController.text,
              phone: _phoneController.text,
              creditLimitPaise: limitPaise,
            );
      if (!mounted) return;
      Navigator.of(context).pop(row);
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
    final isEdit = widget.existing != null;
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      key: const ValueKey<String>('customer_form_dialog'),
      padding: EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceSm,
        AppTokens.screenMargin,
        AppTokens.spaceLg + bottomInset,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                icon: const Icon(
                  Icons.close_rounded,
                  color: AppColors.primary,
                ),
                tooltip: 'Close',
              ),
            ),
            Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: const Color(0xFFE6EFD9),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(
                  isEdit
                      ? Icons.manage_accounts_outlined
                      : Icons.person_add_alt_1_outlined,
                  size: 32,
                  color: AppColors.primary,
                ),
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Text(
              isEdit ? 'Edit Customer' : 'New Khata Customer',
              textAlign: TextAlign.center,
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                fontSize: 21,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: AppTokens.spaceLg),
            _LabeledFieldRow(
              icon: Icons.person_outline_rounded,
              label: 'Customer Name *',
              child: TextField(
                key: const ValueKey<String>('customer_form_name_input'),
                controller: _nameController,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: _fieldDecoration('Enter customer name'),
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            _LabeledFieldRow(
              icon: Icons.phone_outlined,
              label: 'Phone (optional)',
              child: TextField(
                key: const ValueKey<String>('customer_form_phone_input'),
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: _fieldDecoration('Enter phone number'),
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            _LabeledFieldRow(
              icon: Icons.toll_outlined,
              label: 'Credit Limit (optional)',
              child: TextField(
                key: const ValueKey<String>('customer_form_limit_input'),
                controller: _limitController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: _fieldDecoration(
                  'Enter credit limit',
                  prefixText: '₹ ',
                ),
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceMd),
              Container(
                padding: const EdgeInsets.all(AppTokens.spaceSm + 2),
                decoration: BoxDecoration(
                  color: AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  border: Border.all(color: AppColors.dangerBorder),
                ),
                child: Text(
                  _error!,
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppTokens.spaceLg + 4),
            Row(
              children: <Widget>[
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: AppColors.surface,
                        foregroundColor: AppColors.primary,
                        side: const BorderSide(color: AppColors.border),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusMd),
                        ),
                      ),
                      onPressed:
                          _busy ? null : () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.cardGap),
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      key: const ValueKey<String>('customer_form_save_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.textOnAccent,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusMd),
                        ),
                      ),
                      onPressed: _busy ? null : () => unawaited(_submit()),
                      icon: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.textOnAccent,
                              ),
                            )
                          : const Icon(Icons.check_rounded, size: 20),
                      label: Text(
                        isEdit ? 'Save Changes' : 'Save Customer',
                        style: textTheme.labelLarge?.copyWith(
                          color: AppColors.textOnAccent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _fieldDecoration(String hint, {String? prefixText}) {
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: AppColors.surface,
      hintText: hint,
      prefixText: prefixText,
      hintStyle: const TextStyle(
        color: AppColors.textSecondary,
        fontSize: 13.5,
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceMd,
        vertical: 13,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        borderSide: const BorderSide(color: AppColors.secondary, width: 1.8),
      ),
    );
  }
}

class _LabeledFieldRow extends StatelessWidget {
  const _LabeledFieldRow({
    required this.icon,
    required this.label,
    required this.child,
  });

  final IconData icon;
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 26),
          child: Icon(icon, size: 20, color: AppColors.primary),
        ),
        const SizedBox(width: AppTokens.spaceMd),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
              ),
              const SizedBox(height: 6),
              child,
            ],
          ),
        ),
      ],
    );
  }
}
