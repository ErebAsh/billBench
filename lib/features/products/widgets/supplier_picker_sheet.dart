// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/purchase_repository.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Distinguishes sheet dismissal (`null`) from explicitly clearing the supplier.
class SupplierPickerResult {
  const SupplierPickerResult(this.supplier);

  final SupplierRow? supplier;
}

/// Opens [SupplierPickerSheet] and returns a [SupplierPickerResult] when the
/// user picks a supplier, selects "No Supplier", or creates a new supplier.
Future<SupplierPickerResult?> showSupplierPickerSheet(
  BuildContext context, {
  int? selectedSupplierId,
}) {
  return showModalBottomSheet<SupplierPickerResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppTokens.radiusLg)),
    ),
    builder: (BuildContext sheetContext) {
      return SupplierPickerSheet(selectedSupplierId: selectedSupplierId);
    },
  );
}

final _supplierSearchStreamProvider = StreamProvider.autoDispose
    .family<List<SupplierRow>, String>((Ref ref, String query) {
  return ref.watch(purchaseRepositoryProvider).watchSuppliers(searchQuery: query);
});

/// Modal bottom sheet to pick or quickly add a wholesaler/supplier (`Phase 71`).
class SupplierPickerSheet extends ConsumerStatefulWidget {
  const SupplierPickerSheet({
    this.selectedSupplierId,
    super.key,
  });

  final int? selectedSupplierId;

  @override
  ConsumerState<SupplierPickerSheet> createState() =>
      _SupplierPickerSheetState();
}

class _SupplierPickerSheetState extends ConsumerState<SupplierPickerSheet> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  String _searchQuery = '';
  bool _showCreateForm = false;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void dispose() {
    _searchController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _saveNewSupplier() async {
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final created = await ref.read(purchaseRepositoryProvider).upsertSupplier(
            SupplierUpsertInput(
              name: _nameController.text,
              phone: _phoneController.text,
              notes: _notesController.text,
            ),
          );
      if (!mounted) return;
      Navigator.of(context).pop(SupplierPickerResult(created));
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = failure.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = 'Could not save supplier.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final suppliersAsync = ref.watch(_supplierSearchStreamProvider(_searchQuery));
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        AppTokens.spaceMd,
        AppTokens.screenMargin,
        AppTokens.screenMargin + bottomInset,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.82,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.stockInSelectSupplier,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                  ),
                ),
                CounterButton(
                  key: const ValueKey<String>('supplier_picker_new_btn'),
                  label: l10n.supplierAddNewBtn,
                  icon: _showCreateForm ? Icons.close : Icons.person_add_alt_1,
                  variant: CounterButtonVariant.secondary,
                  onPressed: () {
                    setState(() {
                      _showCreateForm = !_showCreateForm;
                      _errorMessage = null;
                    });
                  },
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceMd),
            if (_showCreateForm) ...[
              _buildCreateForm(context),
              const SizedBox(height: AppTokens.spaceMd),
            ],
            TextField(
              key: const ValueKey<String>('supplier_picker_search'),
              controller: _searchController,
              decoration: InputDecoration(
                hintText: l10n.supplierSearchHint,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchQuery.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                        icon: const Icon(Icons.clear),
                      ),
              ),
              onChanged: (String value) {
                setState(() => _searchQuery = value);
              },
            ),
            const SizedBox(height: AppTokens.spaceSm),
            InkWell(
              key: const ValueKey<String>('supplier_picker_none_tile'),
              onTap: () => Navigator.of(context).pop(const SupplierPickerResult(null)),
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              child: Container(
                constraints: const BoxConstraints(minHeight: AppTokens.minTouchTarget),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.spaceMd,
                  vertical: AppTokens.spaceSm,
                ),
                decoration: BoxDecoration(
                  color: widget.selectedSupplierId == null
                      ? AppColors.primarySoft
                      : AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  border: Border.all(
                    color: widget.selectedSupplierId == null
                        ? AppColors.primaryBorder
                        : AppColors.borderSubtle,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.storefront_outlined, color: AppColors.textSecondary),
                    const SizedBox(width: AppTokens.spaceMd),
                    Expanded(
                      child: Text(
                        l10n.stockInNoSupplier,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                      ),
                    ),
                    if (widget.selectedSupplierId == null)
                      const Icon(Icons.check_circle, color: AppColors.primary),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Flexible(
              child: suppliersAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => Center(
                  child: Text(
                    'Could not load suppliers.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                data: (List<SupplierRow> suppliers) {
                  if (suppliers.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: AppTokens.spaceLg),
                      child: Center(
                        child: Text(
                          'No saved suppliers yet.',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    itemCount: suppliers.length,
                    separatorBuilder: (_, _) => const SizedBox(height: AppTokens.spaceSm),
                    itemBuilder: (BuildContext context, int index) {
                      final supplier = suppliers[index];
                      final isSelected = supplier.id == widget.selectedSupplierId;
                      final phone = supplier.phone?.trim();
                      final subtitleParts = <String>[
                        if (phone != null && phone.isNotEmpty) phone,
                        if (supplier.notes != null && supplier.notes!.trim().isNotEmpty)
                          supplier.notes!.trim(),
                      ];
                      return InkWell(
                        key: ValueKey<String>('supplier_picker_item_${supplier.id}'),
                        onTap: () => Navigator.of(context).pop(SupplierPickerResult(supplier)),
                        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                        child: Container(
                          constraints: const BoxConstraints(
                            minHeight: AppTokens.minTouchTarget,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppTokens.spaceMd,
                            vertical: AppTokens.spaceSm,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected ? AppColors.primarySoft : AppColors.surface,
                            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                            border: Border.all(
                              color: isSelected
                                  ? AppColors.primaryBorder
                                  : AppColors.borderSubtle,
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.local_shipping_outlined,
                                color: AppColors.textSecondary,
                              ),
                              const SizedBox(width: AppTokens.spaceMd),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      supplier.name,
                                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.textPrimary,
                                          ),
                                    ),
                                    if (subtitleParts.isNotEmpty)
                                      Text(
                                        subtitleParts.join(' • '),
                                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                              color: AppColors.textSecondary,
                                            ),
                                      ),
                                  ],
                                ),
                              ),
                              if (isSelected)
                                const Icon(Icons.check_circle, color: AppColors.primary),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCreateForm(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_errorMessage != null) ...[
            Text(
              _errorMessage!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
          ],
          TextField(
            key: const ValueKey<String>('supplier_picker_name_input'),
            controller: _nameController,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: l10n.supplierNameLabel),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          TextField(
            key: const ValueKey<String>('supplier_picker_phone_input'),
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(labelText: l10n.supplierPhoneLabel),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          TextField(
            key: const ValueKey<String>('supplier_picker_notes_input'),
            controller: _notesController,
            decoration: InputDecoration(labelText: l10n.supplierNotesLabel),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          CounterButton(
            key: const ValueKey<String>('supplier_picker_save_btn'),
            label: l10n.supplierSaveBtn,
            icon: Icons.check,
            isLoading: _isSaving,
            onPressed: _isSaving ? null : _saveNewSupplier,
          ),
        ],
      ),
    );
  }
}
