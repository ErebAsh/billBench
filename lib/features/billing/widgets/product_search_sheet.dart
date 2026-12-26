// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Opens [ProductSearchSheet] and returns the selected [ProductRow], if any.
Future<ProductRow?> showProductSearchSheet(
  BuildContext context, {
  String initialQuery = '',
  String? unknownBarcode,
}) {
  return showModalBottomSheet<ProductRow>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTokens.radiusLg),
      ),
    ),
    builder: (BuildContext _) => ProductSearchSheet(
      initialQuery: initialQuery,
      unknownBarcode: unknownBarcode,
    ),
  );
}

/// Offline catalog search modal matching name, local name, barcode, and aliases.
class ProductSearchSheet extends ConsumerStatefulWidget {
  const ProductSearchSheet({
    this.initialQuery = '',
    this.unknownBarcode,
    super.key,
  });

  final String initialQuery;
  final String? unknownBarcode;

  @override
  ConsumerState<ProductSearchSheet> createState() => _ProductSearchSheetState();
}

class _ProductSearchSheetState extends ConsumerState<ProductSearchSheet> {
  late final TextEditingController _queryController;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(text: widget.initialQuery);
    _query = widget.initialQuery.trim();
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final productRepo = ref.watch(productRepositoryProvider);

    return SafeArea(
      key: const ValueKey<String>('product_search_sheet'),
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.screenMargin,
          AppTokens.screenMargin,
          AppTokens.screenMargin + bottomInset,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.72,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Find Product',
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('search_sheet_close_btn'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                  ),
                ],
              ),
              if (widget.unknownBarcode != null) ...[
                const SizedBox(height: AppTokens.spaceXs),
                Container(
                  key: const ValueKey<String>('search_unknown_barcode_banner'),
                  padding: const EdgeInsets.all(AppTokens.spaceSm),
                  decoration: BoxDecoration(
                    color: AppColors.warningSoft,
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                    border: Border.all(color: AppColors.warningBorder),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Unknown barcode "${widget.unknownBarcode}". Pick an item or create a new product.',
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppTokens.spaceSm),
                      CounterButton(
                        key: const ValueKey<String>('search_create_product_btn'),
                        label: 'Add Item',
                        variant: CounterButtonVariant.warning,
                        onPressed: () {
                          final navigator = Navigator.of(context);
                          final rootContext = navigator.context;
                          navigator.pop();
                          unawaited(
                            AppRouter.goToProductForm(
                              rootContext,
                              args: ProductFormArgs(
                                prefilledBarcode: widget.unknownBarcode,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppTokens.spaceSm),
              TextField(
                key: const ValueKey<String>('billing_search_input'),
                controller: _queryController,
                autofocus: widget.unknownBarcode == null,
                decoration: InputDecoration(
                  hintText: 'Search item, local name, alias, or barcode',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _queryController.clear();
                            setState(() {
                              _query = '';
                            });
                          },
                          icon: const Icon(Icons.clear),
                          tooltip: 'Clear search',
                        ),
                ),
                onChanged: (String value) {
                  setState(() {
                    _query = value.trim();
                  });
                },
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Expanded(
                child: StreamBuilder<List<ProductRow>>(
                  stream: productRepo.watchSearchProducts(
                    _query,
                    activeOnly: true,
                    limit: 50,
                  ),
                  builder: (
                    BuildContext context,
                    AsyncSnapshot<List<ProductRow>> snapshot,
                  ) {
                    if (snapshot.connectionState == ConnectionState.waiting &&
                        !snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final results = snapshot.data ?? const <ProductRow>[];
                    if (results.isEmpty) {
                      return Center(
                        child: Text(
                          _query.isEmpty
                              ? 'No active products found.'
                              : 'No products match "$_query".',
                          style: textTheme.bodyMedium?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      );
                    }

                    return ListView.separated(
                      itemCount: results.length,
                      separatorBuilder: (BuildContext _, int _) =>
                          const Divider(height: 1),
                      itemBuilder: (BuildContext context, int index) {
                        final product = results[index];
                        final unit = ProductUnit.fromDbValue(product.unit);
                        final subtitleParts = <String>[
                          '${PaiseFormatter.format(product.pricePaise)}${unit.rateSuffix}',
                          if (product.localName?.trim().isNotEmpty ?? false)
                            product.localName!.trim(),
                        ];

                        return ListTile(
                          key: ValueKey<String>(
                            'search_result_product_${product.id}',
                          ),
                          minTileHeight: AppTokens.minTouchTarget,
                          title: Text(
                            product.name,
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            subtitleParts.join(' • '),
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                          trailing: const Icon(Icons.add_circle_outline),
                          onTap: () => Navigator.of(context).pop(product),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
