// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/domain/inventory/expiry_checker.dart';
import 'package:billbench/features/products/expiry_alerts_screen.dart';
import 'package:billbench/features/products/widgets/product_tile.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Filter tabs available on [ProductsScreen].
enum CatalogFilter {
  all,
  lowStock,
  inactive,
}

final _productSearchProvider = StreamProvider.autoDispose
    .family<List<ProductRow>, String>((Ref ref, String query) {
  return ref
      .watch(productRepositoryProvider)
      .watchSearchProducts(query, activeOnly: false, limit: 200);
});

/// Product catalog screen supporting instant multi-field search (`name`,
/// `local_name`, `barcode`, `product_aliases`), `All` / `Low Stock` / `Inactive`
/// filtering, soft-deactivation toggles, and empty-catalog onboarding (`F2`).
class ProductsScreen extends ConsumerStatefulWidget {
  const ProductsScreen({super.key});

  @override
  ConsumerState<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends ConsumerState<ProductsScreen> {
  final TextEditingController _searchController = TextEditingController();
  CatalogFilter _filter = CatalogFilter.all;
  String _searchQuery = '';
  List<ProductRow> _lastSearchResults = const <ProductRow>[];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final allProductsAsync = ref.watch(allProductsProvider);
    final trimmedQuery = _searchQuery.trim();
    final searchAsync = trimmedQuery.isEmpty
        ? null
        : ref.watch(_productSearchProvider(trimmedQuery));
    if (searchAsync?.asData?.value != null) {
      _lastSearchResults = searchAsync!.asData!.value;
    }

    final activeListAsync = searchAsync ?? allProductsAsync;
    final hasBufferedSearch =
        trimmedQuery.isNotEmpty && searchAsync!.isLoading && _lastSearchResults.isNotEmpty;

    final allProducts = allProductsAsync.asData?.value ?? const <ProductRow>[];
    final expirySummary =
        ref.watch(expiryAlertsProvider).asData?.value ?? const ExpirySummary();
    final activeCount = allProducts.where((ProductRow p) => p.active).length;
    final lowStockCount = allProducts
        .where((ProductRow p) => p.active && p.stockQty <= p.lowStockQty)
        .length;
    final inactiveCount = allProducts.where((ProductRow p) => !p.active).length;

    return AppShell(
      title: context.l10n.navProductsTitle,
      actions: [
        IconButton(
          key: const ValueKey<String>('products_writeoff_btn'),
          tooltip: 'Stock Write-Off & Returns',
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(
            Icons.delete_sweep_outlined,
            color: AppColors.textPrimary,
          ),
          onPressed: () => unawaited(AppRouter.goToWriteoff(context)),
        ),
        IconButton(
          key: const ValueKey<String>('products_schemes_btn'),
          tooltip: 'Schemes & Offers',
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(
            Icons.local_offer_outlined,
            color: AppColors.textPrimary,
          ),
          onPressed: () => unawaited(AppRouter.goToSchemes(context)),
        ),
        IconButton(
          key: const ValueKey<String>('products_suppliers_btn'),
          tooltip: context.l10n.navSuppliersTitle,
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(
            Icons.local_shipping_outlined,
            color: AppColors.textPrimary,
          ),
          onPressed: () => unawaited(AppRouter.goToSuppliers(context)),
        ),
        IconButton(
          key: const ValueKey<String>('products_stock_in_btn'),
          tooltip: context.l10n.navStockInTitle,
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(
            Icons.inventory_2_outlined,
            color: AppColors.primary,
          ),
          onPressed: () => unawaited(AppRouter.goToStockIn(context)),
        ),
        IconButton(
          key: const ValueKey<String>('products_low_stock_alerts_btn'),
          tooltip: context.l10n.navLowStockAlertsTitle,
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: Icon(
            Icons.warning_amber_rounded,
            color: lowStockCount > 0 ? AppColors.warning : AppColors.textSecondary,
          ),
          onPressed: () => unawaited(AppRouter.goToLowStock(context)),
        ),
        Padding(
          padding: const EdgeInsets.only(right: AppTokens.spaceSm),
          child: CounterButton(
            key: const ValueKey<String>('products_add_btn'),
            label: 'Add',
            icon: Icons.add,
            onPressed: () => unawaited(AppRouter.goToProductForm(context)),
          ),
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (expirySummary.totalCount > 0) ...[
            ExpiryAlertBanner(
              key: const ValueKey<String>('products_expiry_banner'),
              actionKey: const ValueKey<String>('products_expiry_review_btn'),
              summary: expirySummary,
              onReview: () => unawaited(AppRouter.goToExpiryAlerts(context)),
            ),
            const SizedBox(height: AppTokens.spaceSm),
          ],
          _buildSearchField(),
          const SizedBox(height: AppTokens.spaceMd),
          _buildFilterRow(
            activeCount: activeCount,
            lowStockCount: lowStockCount,
            inactiveCount: inactiveCount,
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Expanded(
            child: hasBufferedSearch
                ? _buildCatalogBody(
                    sourceProducts: _lastSearchResults,
                    trimmedQuery: trimmedQuery,
                  )
                : activeListAsync.when(
                    loading: () => const Center(
                      child: CircularProgressIndicator(),
                    ),
                    error: (_, _) => _CatalogErrorView(
                      message: 'Could not load product catalog.',
                      onRetry: () {
                        ref.invalidate(allProductsProvider);
                        if (trimmedQuery.isNotEmpty) {
                          ref.invalidate(_productSearchProvider(trimmedQuery));
                        }
                      },
                    ),
                    data: (List<ProductRow> sourceProducts) => _buildCatalogBody(
                      sourceProducts: sourceProducts,
                      trimmedQuery: trimmedQuery,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildCatalogBody({
    required List<ProductRow> sourceProducts,
    required String trimmedQuery,
  }) {
    if (trimmedQuery.isEmpty && sourceProducts.isEmpty) {
      return _EmptyCatalogOnboarding(
        onAddFirstProduct: () => unawaited(AppRouter.goToProductForm(context)),
      );
    }

    final filtered = _applyFilter(sourceProducts, _filter);
    if (filtered.isEmpty) {
      return _EmptyFilteredView(
        filter: _filter,
        query: trimmedQuery,
        onClearSearch: trimmedQuery.isEmpty ? null : _clearSearch,
      );
    }

    return ListView.separated(
      key: const ValueKey<String>('products_list_view'),
      itemCount: filtered.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppTokens.spaceSm),
      itemBuilder: (BuildContext context, int index) {
        final product = filtered[index];
        return ProductTile(
          product: product,
          onTap: () => unawaited(
            AppRouter.goToProductForm(
              context,
              args: ProductFormArgs(productId: product.id),
            ),
          ),
          onToggleActive: () => unawaited(_toggleActive(product)),
        );
      },
    );
  }

  Widget _buildSearchField() {
    return TextField(
      key: const ValueKey<String>('products_search_field'),
      controller: _searchController,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search name, Hindi, alias, barcode',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: _searchQuery.isEmpty
            ? null
            : IconButton(
                key: const ValueKey<String>('products_search_clear_btn'),
                tooltip: 'Clear search',
                constraints: const BoxConstraints(
                  minWidth: AppTokens.minTouchTarget,
                  minHeight: AppTokens.minTouchTarget,
                ),
                icon: const Icon(Icons.close),
                onPressed: _clearSearch,
              ),
      ),
      onChanged: (String value) {
        setState(() => _searchQuery = value);
      },
    );
  }

  Widget _buildFilterRow({
    required int activeCount,
    required int lowStockCount,
    required int inactiveCount,
  }) {
    return Row(
      children: [
        Expanded(
          child: _FilterChipButton(
            key: const ValueKey<String>('products_filter_all'),
            label: 'All ($activeCount)',
            selected: _filter == CatalogFilter.all,
            onTap: () => setState(() => _filter = CatalogFilter.all),
          ),
        ),
        const SizedBox(width: AppTokens.spaceSm),
        Expanded(
          child: _FilterChipButton(
            key: const ValueKey<String>('products_filter_low_stock'),
            label: 'Low Stock ($lowStockCount)',
            selected: _filter == CatalogFilter.lowStock,
            isWarningTone: lowStockCount > 0,
            onTap: () => setState(() => _filter = CatalogFilter.lowStock),
          ),
        ),
        const SizedBox(width: AppTokens.spaceSm),
        Expanded(
          child: _FilterChipButton(
            key: const ValueKey<String>('products_filter_inactive'),
            label: 'Inactive ($inactiveCount)',
            selected: _filter == CatalogFilter.inactive,
            onTap: () => setState(() => _filter = CatalogFilter.inactive),
          ),
        ),
      ],
    );
  }

  List<ProductRow> _applyFilter(
    List<ProductRow> items,
    CatalogFilter filter,
  ) {
    return switch (filter) {
      CatalogFilter.all =>
        items.where((ProductRow p) => p.active).toList(growable: false),
      CatalogFilter.lowStock => items
          .where((ProductRow p) => p.active && p.stockQty <= p.lowStockQty)
          .toList(growable: false),
      CatalogFilter.inactive =>
        items.where((ProductRow p) => !p.active).toList(growable: false),
    };
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _searchQuery = '');
  }

  Future<void> _toggleActive(ProductRow product) async {
    final repo = ref.read(productRepositoryProvider);
    final nextActive = !product.active;

    try {
      await repo.setProductActive(product.id, active: nextActive);
      if (!mounted) return;
      final verb = nextActive ? 'reactivated' : 'deactivated';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('${product.name} $verb.'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () {
                unawaited(
                  repo.setProductActive(product.id, active: !nextActive),
                );
              },
            ),
          ),
        );
    } on AppFailure catch (failure) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update product status.')),
      );
    }
  }
}

class _FilterChipButton extends StatelessWidget {
  const _FilterChipButton({
    required this.label,
    required this.selected,
    required this.onTap,
    this.isWarningTone = false,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool isWarningTone;

  @override
  Widget build(BuildContext context) {
    final background = selected
        ? (isWarningTone ? AppColors.warningSoft : AppColors.primarySoft)
        : AppColors.surface;
    final borderColor = selected
        ? (isWarningTone ? AppColors.warning : AppColors.primary)
        : AppColors.border;
    final foreground = selected
        ? (isWarningTone ? AppColors.warning : AppColors.primary)
        : AppColors.textPrimary;

    return Material(
      color: background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        side: BorderSide(color: borderColor, width: AppTokens.borderWidth),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.spaceSm,
              vertical: AppTokens.spaceSm,
            ),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: foreground,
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

class _EmptyCatalogOnboarding extends StatelessWidget {
  const _EmptyCatalogOnboarding({required this.onAddFirstProduct});

  final VoidCallback onAddFirstProduct;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Container(
          padding: const EdgeInsets.all(AppTokens.spaceXl),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            border: Border.all(
              color: AppColors.borderSubtle,
              width: AppTokens.borderWidth,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.inventory_2_outlined,
                size: 40,
                color: AppColors.primary,
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Text(
                'No products added yet',
                style: textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppTokens.spaceSm),
              Text(
                'Add items with piece, kg, or litre rates to start billing and label printing.',
                style: textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppTokens.spaceLg),
              CounterButton.primaryCta(
                key: const ValueKey<String>('products_empty_add_btn'),
                label: 'Add First Product',
                icon: Icons.add,
                onPressed: onAddFirstProduct,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyFilteredView extends StatelessWidget {
  const _EmptyFilteredView({
    required this.filter,
    required this.query,
    this.onClearSearch,
  });

  final CatalogFilter filter;
  final String query;
  final VoidCallback? onClearSearch;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final title = query.isNotEmpty
        ? 'No matching products'
        : switch (filter) {
            CatalogFilter.all => 'No active products',
            CatalogFilter.lowStock => 'No low-stock items',
            CatalogFilter.inactive => 'No inactive products',
          };

    final subtitle = query.isNotEmpty
        ? 'Try another product name, Hindi spelling, alias, or barcode.'
        : switch (filter) {
            CatalogFilter.all =>
              'All saved products are currently inactive. Check the Inactive tab or add a new item.',
            CatalogFilter.lowStock =>
              'All active items are above their low-stock threshold.',
            CatalogFilter.inactive =>
              'Deactivated items appear here so historical bills stay intact.',
          };

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              subtitle,
              style: textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            if (onClearSearch != null) ...[
              const SizedBox(height: AppTokens.spaceMd),
              CounterButton(
                key: const ValueKey<String>('products_clear_search_btn'),
                label: 'Clear search',
                variant: CounterButtonVariant.secondary,
                onPressed: onClearSearch,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CatalogErrorView extends StatelessWidget {
  const _CatalogErrorView({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            style: Theme.of(context).textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppTokens.spaceMd),
          CounterButton(
            label: 'Retry',
            variant: CounterButtonVariant.secondary,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}
