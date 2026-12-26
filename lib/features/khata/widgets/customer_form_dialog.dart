// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:flutter/material.dart';

/// Opens a create-or-edit Khata customer modal dialog (`F12`).
Future<CustomerRow?> showCustomerFormDialog(
  BuildContext context, {
  required CustomerRepository repository,
  CustomerRow? existing,
}) {
  return showDialog<CustomerRow>(
    context: context,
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
    return AlertDialog(
      key: const ValueKey<String>('customer_form_dialog'),
      title: Text(isEdit ? 'Edit Customer' : 'New Khata Customer'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey<String>('customer_form_name_input'),
              controller: _nameController,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Customer Name *'),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('customer_form_phone_input'),
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone (optional)'),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('customer_form_limit_input'),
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
          key: const ValueKey<String>('customer_form_save_btn'),
          onPressed: _busy ? null : () => unawaited(_submit()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
