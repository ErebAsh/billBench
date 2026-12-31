// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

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
    final hasBufferedSearch = trimmedQuery.isNotEmpty &&
        searchAsync!.isLoading &&
        _lastSearchResults.isNotEmpty;

    final allProducts = allProductsAsync.asData?.value ?? const <ProductRow>[];
    final expirySummary =
        ref.watch(expiryAlertsProvider).asData?.value ?? const ExpirySummary();
    final activeCount = allProducts.where((ProductRow p) => p.active).length;
    final lowStockCount = allProducts
        .where((ProductRow p) => p.active && p.stockQty <= p.lowStockQty)
        .length;
    final inactiveCount = allProducts.where((ProductRow p) => !p.active).length;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 68,
        shape: const Border(
          bottom: BorderSide(
            color: AppColors.borderSubtle,
            width: AppTokens.borderWidth,
          ),
        ),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.navProductsTitle,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            Text(
              'Manage your inventory',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey<String>('products_stock_transfers_btn'),
            tooltip: 'Inter-Branch Stock Transfers',
            style: IconButton.styleFrom(
              minimumSize: const Size(
                AppTokens.minTouchTarget,
                AppTokens.minTouchTarget,
              ),
            ),
            icon: const Icon(
              Icons.swap_horiz_rounded,
              semanticLabel: 'Inter-Branch Stock Transfers',
            ),
            onPressed: () => unawaited(AppRouter.goToStockTransfers(context)),
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppTokens.spaceMd),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: AppTokens.minTouchTarget,
                  minHeight: AppTokens.minTouchTarget,
                ),
                child: FilledButton.icon(
                  key: const ValueKey<String>('products_add_btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.textOnAccent,
                    minimumSize: const Size(
                      AppTokens.minTouchTarget,
                      AppTokens.minTouchTarget,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.spaceLg,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                    ),
                  ),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add'),
                  onPressed: () =>
                      unawaited(AppRouter.goToProductForm(context)),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenMargin,
            AppTokens.spaceMd,
            AppTokens.screenMargin,
            AppTokens.screenMargin,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (expirySummary.totalCount > 0) ...[
                ExpiryAlertBanner(
                  key: const ValueKey<String>('products_expiry_banner'),
                  actionKey:
                      const ValueKey<String>('products_expiry_review_btn'),
                  summary: expirySummary,
                  onReview: () =>
                      unawaited(AppRouter.goToExpiryAlerts(context)),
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
              const SizedBox(height: AppTokens.spaceSm),
              _buildQuickToolsRow(lowStockCount: lowStockCount),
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
                              ref.invalidate(
                                _productSearchProvider(trimmedQuery),
                              );
                            }
                          },
                        ),
                        data: (List<ProductRow> sourceProducts) =>
                            _buildCatalogBody(
                          sourceProducts: sourceProducts,
                          trimmedQuery: trimmedQuery,
                        ),
                      ),
              ),
            ],
          ),
        ),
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
        final tile = ProductTile(
          product: product,
          onTap: () => unawaited(
            AppRouter.goToProductForm(
              context,
              args: ProductFormArgs(productId: product.id),
            ),
          ),
          onToggleActive: () => unawaited(_toggleActive(product)),
        );
        if (index >= 6) return tile;
        return TweenAnimationBuilder<double>(
          key: ValueKey<String>('product_anim_${product.id}'),
          tween: Tween<double>(begin: 0, end: 1),
          duration: Duration(milliseconds: 180 + (index * 30)),
          curve: Curves.easeOutCubic,
          builder: (BuildContext context, double value, Widget? child) {
            return Opacity(
              opacity: value,
              child: Transform.translate(
                offset: Offset(0, (1 - value) * 8),
                child: child,
              ),
            );
          },
          child: tile,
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
        filled: true,
        fillColor: AppColors.surfaceMuted,
        prefixIcon: const Icon(Icons.search, color: AppColors.textSecondary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: const BorderSide(
            color: AppColors.secondary,
            width: 1.5,
          ),
        ),
        suffixIcon: _searchQuery.isEmpty
            ? null
            : IconButton(
                key: const ValueKey<String>('products_search_clear_btn'),
                tooltip: 'Clear search',
                constraints: const BoxConstraints(
                  minWidth: AppTokens.minTouchTarget,
                  minHeight: AppTokens.minTouchTarget,
                ),
                icon: const Icon(Icons.close, color: AppColors.textSecondary),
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

  Widget _buildQuickToolsRow({required int lowStockCount}) {
    return Wrap(
      spacing: AppTokens.spaceSm,
      runSpacing: AppTokens.spaceSm,
      children: [
        _QuickToolPill(
          key: const ValueKey<String>('products_stock_in_btn'),
          icon: Icons.inventory_2_outlined,
          label: 'Stock In',
          tooltip: context.l10n.navStockInTitle,
          onTap: () => unawaited(AppRouter.goToStockIn(context)),
        ),
        _QuickToolPill(
          key: const ValueKey<String>('products_suppliers_btn'),
          icon: Icons.local_shipping_outlined,
          label: 'Suppliers',
          tooltip: context.l10n.navSuppliersTitle,
          onTap: () => unawaited(AppRouter.goToSuppliers(context)),
        ),
        _QuickToolPill(
          key: const ValueKey<String>('products_schemes_btn'),
          icon: Icons.local_offer_outlined,
          label: 'Schemes',
          tooltip: 'Schemes & Offers',
          onTap: () => unawaited(AppRouter.goToSchemes(context)),
        ),
        _QuickToolPill(
          key: const ValueKey<String>('products_writeoff_btn'),
          icon: Icons.delete_sweep_outlined,
          label: 'Write-Off',
          tooltip: 'Stock Write-Off & Returns',
          onTap: () => unawaited(AppRouter.goToWriteoff(context)),
        ),
        _QuickToolPill(
          key: const ValueKey<String>('products_clearance_btn'),
          icon: Icons.sell_outlined,
          label: 'Clearance',
          tooltip: 'Expiry Clearance & Labels',
          onTap: () => unawaited(AppRouter.goToExpiryClearance(context)),
        ),
        _QuickToolPill(
          key: const ValueKey<String>('products_cycle_count_btn'),
          icon: Icons.fact_check_outlined,
          label: 'Cycle Count',
          tooltip: 'Physical Stock Audit',
          onTap: () => unawaited(AppRouter.goToCycleCount(context)),
        ),
        _QuickToolPill(
          key: const ValueKey<String>('products_low_stock_alerts_btn'),
          icon: Icons.warning_amber_rounded,
          label: 'Alerts',
          tooltip: context.l10n.navLowStockAlertsTitle,
          isWarning: lowStockCount > 0,
          onTap: () => unawaited(AppRouter.goToLowStock(context)),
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
        ? (isWarningTone ? AppColors.warning : AppColors.primary)
        : AppColors.surface;
    final borderColor = selected
        ? (isWarningTone ? AppColors.warning : AppColors.primary)
        : AppColors.borderSubtle;
    final foreground =
        selected ? AppColors.textOnAccent : AppColors.textPrimary;

    return AnimatedContainer(
      duration: AppTokens.motionFast,
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        border: Border.all(color: borderColor, width: AppTokens.borderWidth),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTokens.radiusPill),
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
                          fontWeight: FontWeight.w600,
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

class _QuickToolPill extends StatelessWidget {
  const _QuickToolPill({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.isWarning = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final bg = isWarning ? AppColors.warningSoft : AppColors.surface;
    final border = isWarning ? AppColors.warningBorder : AppColors.borderSubtle;
    final fg = isWarning ? AppColors.warning : AppColors.secondary;

    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusPill),
          side: BorderSide(color: border, width: AppTokens.borderWidth),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTokens.radiusPill),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: AppTokens.minTouchTarget,
              minHeight: AppTokens.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.spaceMd,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 17, color: fg),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: isWarning
                              ? AppColors.warning
                              : AppColors.primary,
                          fontWeight: FontWeight.w600,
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

class _EmptyCatalogOnboarding extends StatelessWidget {
  const _EmptyCatalogOnboarding({required this.onAddFirstProduct});

  final VoidCallback onAddFirstProduct;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Container(
            padding: const EdgeInsets.all(AppTokens.spaceXl),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppTokens.radiusLg),
              border: Border.all(
                color: AppColors.borderSubtle,
                width: AppTokens.borderWidth,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: AppColors.cream,
                    borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                  ),
                  child: const Icon(
                    Icons.inventory_2_outlined,
                    size: 32,
                    color: AppColors.primary,
                  ),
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
