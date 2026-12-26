// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Unsaved voice alias staged while creating a new product before DB insert.
class PendingProductAlias {
  const PendingProductAlias({
    required this.alias,
    required this.language,
  });

  final String alias;
  final String language;
}

/// Modal bottom sheet for adding and removing spoken product nicknames (`U1`).
class AliasEditorSheet extends ConsumerStatefulWidget {
  const AliasEditorSheet({
    this.productId,
    this.pendingAliases,
    this.onPendingChanged,
    super.key,
  });

  /// Non-null when editing aliases of a persisted product.
  final int? productId;

  /// Initial staged aliases when creating a product prior to first save.
  final List<PendingProductAlias>? pendingAliases;
  final ValueChanged<List<PendingProductAlias>>? onPendingChanged;

  @override
  ConsumerState<AliasEditorSheet> createState() => _AliasEditorSheetState();
}

class _AliasEditorSheetState extends ConsumerState<AliasEditorSheet> {
  final TextEditingController _aliasController = TextEditingController();
  late List<PendingProductAlias> _stagedAliases;
  String _selectedLanguage = 'hi';
  String? _errorMessage;
  bool _isSaving = false;

  bool get _isPersisted => widget.productId != null;

  @override
  void initState() {
    super.initState();
    _stagedAliases = List<PendingProductAlias>.from(
      widget.pendingAliases ?? const <PendingProductAlias>[],
    );
  }

  @override
  void dispose() {
    _aliasController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final viewInsets = MediaQuery.of(context).viewInsets;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceMd,
          AppTokens.screenMargin,
          AppTokens.screenMargin + viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Voice Aliases',
                      style: textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('alias_sheet_close_btn'),
                    tooltip: 'Close',
                    constraints: const BoxConstraints(
                      minWidth: AppTokens.minTouchTarget,
                      minHeight: AppTokens.minTouchTarget,
                    ),
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Text(
                'Add spoken nicknames (e.g. cheeni, shakkar) so voice search matches reliably.',
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Row(
                children: [
                  _LanguageToggleChip(
                    key: const ValueKey<String>('alias_lang_hi'),
                    label: 'Hindi / Hinglish (hi)',
                    selected: _selectedLanguage == 'hi',
                    onTap: () => setState(() => _selectedLanguage = 'hi'),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  _LanguageToggleChip(
                    key: const ValueKey<String>('alias_lang_en'),
                    label: 'English (en)',
                    selected: _selectedLanguage == 'en',
                    onTap: () => setState(() => _selectedLanguage = 'en'),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('alias_input_field'),
                      controller: _aliasController,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        labelText: 'Nickname',
                        hintText: 'e.g. cheeni',
                      ),
                      onSubmitted: (_) => unawaited(_handleAddAlias()),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  CounterButton(
                    key: const ValueKey<String>('alias_add_btn'),
                    label: 'Add',
                    icon: Icons.add,
                    minHeight: 54,
                    isLoading: _isSaving,
                    onPressed: () => unawaited(_handleAddAlias()),
                  ),
                ],
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  _errorMessage!,
                  style: textTheme.bodyMedium?.copyWith(color: AppColors.danger),
                ),
              ],
              const SizedBox(height: AppTokens.spaceMd),
              if (_isPersisted)
                _buildPersistedAliasList(widget.productId!)
              else
                _buildStagedAliasList(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPersistedAliasList(int productId) {
    final aliasesAsync = ref.watch(
      _persistedAliasesStreamProvider(productId),
    );
    return aliasesAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: AppTokens.spaceMd),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => Text(
        'Could not load aliases.',
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: AppColors.danger,
            ),
      ),
      data: (List<ProductAliasRow> rows) {
        if (rows.isEmpty) {
          return _emptyAliasesMessage();
        }
        return Column(
          children: rows
              .map(
                (ProductAliasRow row) => Padding(
                  padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                  child: _AliasItemRow(
                    alias: row.alias,
                    language: row.language,
                    deleteKey: ValueKey<String>('alias_delete_${row.alias}'),
                    onDelete: () => unawaited(_deletePersistedAlias(row.id)),
                  ),
                ),
              )
              .toList(growable: false),
        );
      },
    );
  }

  Widget _buildStagedAliasList() {
    if (_stagedAliases.isEmpty) {
      return _emptyAliasesMessage();
    }
    return Column(
      children: _stagedAliases
          .map(
            (PendingProductAlias item) => Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
              child: _AliasItemRow(
                alias: item.alias,
                language: item.language,
                deleteKey: ValueKey<String>('alias_delete_${item.alias}'),
                onDelete: () => _deleteStagedAlias(item.alias),
              ),
            ),
          )
          .toList(growable: false),
    );
  }

  Widget _emptyAliasesMessage() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.spaceSm),
      child: Text(
        'No voice nicknames added yet.',
        style: Theme.of(context).textTheme.bodyMedium,
      ),
    );
  }

  Future<void> _handleAddAlias() async {
    final trimmed = _aliasController.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorMessage = 'Alias text cannot be empty.');
      return;
    }

    setState(() {
      _errorMessage = null;
      _isSaving = true;
    });

    try {
      if (_isPersisted) {
        await ref.read(productRepositoryProvider).addAlias(
              productId: widget.productId!,
              alias: trimmed,
              language: _selectedLanguage,
            );
      } else {
        final alreadyExists = _stagedAliases.any(
          (PendingProductAlias e) =>
              e.alias.toLowerCase() == trimmed.toLowerCase(),
        );
        if (!alreadyExists) {
          _stagedAliases = <PendingProductAlias>[
            ..._stagedAliases,
            PendingProductAlias(alias: trimmed, language: _selectedLanguage),
          ];
          widget.onPendingChanged?.call(_stagedAliases);
        }
      }

      if (!mounted) return;
      _aliasController.clear();
      setState(() => _isSaving = false);
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _errorMessage = failure.message;
        _isSaving = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not save alias.';
        _isSaving = false;
      });
    }
  }

  Future<void> _deletePersistedAlias(int aliasId) async {
    try {
      await ref.read(productRepositoryProvider).deleteAlias(aliasId);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Could not remove alias.');
    }
  }

  void _deleteStagedAlias(String alias) {
    setState(() {
      _stagedAliases = _stagedAliases
          .where((PendingProductAlias e) => e.alias != alias)
          .toList(growable: false);
    });
    widget.onPendingChanged?.call(_stagedAliases);
  }
}

final _persistedAliasesStreamProvider = StreamProvider.autoDispose
    .family<List<ProductAliasRow>, int>((Ref ref, int productId) {
  return ref.watch(productRepositoryProvider).watchAliasesForProduct(productId);
});

class _LanguageToggleChip extends StatelessWidget {
  const _LanguageToggleChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: selected ? AppColors.primarySoft : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
          side: BorderSide(
            color: selected ? AppColors.primary : AppColors.border,
            width: AppTokens.borderWidth,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppTokens.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.spaceSm),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: selected
                              ? AppColors.primary
                              : AppColors.textPrimary,
                        ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AliasItemRow extends StatelessWidget {
  const _AliasItemRow({
    required this.alias,
    required this.language,
    required this.deleteKey,
    required this.onDelete,
  });

  final String alias;
  final String language;
  final Key deleteKey;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      padding: const EdgeInsets.only(left: AppTokens.spaceMd),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$alias ($language)',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
          IconButton(
            key: deleteKey,
            tooltip: 'Remove alias',
            constraints: const BoxConstraints(
              minWidth: AppTokens.minTouchTarget,
              minHeight: AppTokens.minTouchTarget,
            ),
            icon: const Icon(Icons.delete_outline, color: AppColors.danger),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
