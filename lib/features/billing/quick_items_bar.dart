// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Maximum number of customizable pinned fast-moving items on Billing (`Phase 85`).
const int kMaxPinnedQuickItems = 12;

/// Persistence seam for pinned quick-item IDs (`Phase 85`).
abstract interface class QuickItemsStore {
  Future<List<int>> loadPinnedIds();
  Future<void> savePinnedIds(List<int> ids);
}

/// Offline JSON file-backed [QuickItemsStore] storing `billbench_pinned_quick_items.json`.
class FileQuickItemsStore implements QuickItemsStore {
  FileQuickItemsStore({Future<Directory> Function()? directoryProvider})
      : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  static const String fileName = 'billbench_pinned_quick_items.json';

  final Future<Directory> Function() _directoryProvider;

  Future<File> _resolveFile() async {
    final dir = await _directoryProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, fileName));
  }

  @override
  Future<List<int>> loadPinnedIds() async {
    final file = await _resolveFile();
    if (!file.existsSync()) return const <int>[];
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! List<dynamic>) return const <int>[];
    return decoded
        .whereType<int>()
        .toSet()
        .take(kMaxPinnedQuickItems)
        .toList(growable: false);
  }

  @override
  Future<void> savePinnedIds(List<int> ids) async {
    final file = await _resolveFile();
    await file.writeAsString(jsonEncode(ids), flush: true);
  }
}

/// In-memory [QuickItemsStore] for deterministic widget and unit tests.
class InMemoryQuickItemsStore implements QuickItemsStore {
  InMemoryQuickItemsStore([List<int> initial = const <int>[]])
      : _ids = List<int>.from(initial);

  List<int> _ids;

  @override
  Future<List<int>> loadPinnedIds() async => List<int>.unmodifiable(_ids);

  @override
  Future<void> savePinnedIds(List<int> ids) async {
    _ids = List<int>.from(ids);
  }
}

/// Shared Riverpod store provider for pinned quick-item IDs.
final quickItemsStoreProvider = Provider<QuickItemsStore>(
  (Ref ref) => FileQuickItemsStore(),
);

/// Local-only preference storage for pinned quick-item product IDs (`Phase 85`).
final pinnedQuickItemsProvider =
    NotifierProvider<PinnedQuickItemsNotifier, List<int>>(
  PinnedQuickItemsNotifier.new,
);

/// Manages up to [kMaxPinnedQuickItems] pinned product IDs cleanly offline.
class PinnedQuickItemsNotifier extends Notifier<List<int>> {
  bool _mutatedLocally = false;

  @override
  List<int> build() {
    _mutatedLocally = false;
    unawaited(_loadFromStore());
    return const <int>[];
  }

  Future<void> _loadFromStore() async {
    try {
      final loaded = await ref.read(quickItemsStoreProvider).loadPinnedIds();
      if (_mutatedLocally || !ref.mounted) return;
      state = loaded;
    } on MissingPluginException {
      // Headless widget/unit tests without channel support fall back safely.
    } on Object {
      // Ignore corrupt preference file cleanly.
    }
  }

  Future<void> _saveToStore(List<int> ids) async {
    try {
      await ref.read(quickItemsStoreProvider).savePinnedIds(ids);
    } on MissingPluginException {
      // Ignore in headless tests.
    } on UnimplementedError {
      // Ignore when path_provider is unavailable.
    } on FileSystemException {
      // Ignore transient FS errors cleanly without blocking counter UI.
    }
  }

  /// Replaces pinned order with deduplicated IDs capped at [kMaxPinnedQuickItems].
  Future<void> setPinnedIds(List<int> ids) async {
    _mutatedLocally = true;
    final normalized = <int>[];
    final seen = <int>{};
    for (final id in ids) {
      if (id > 0 && seen.add(id)) {
        normalized.add(id);
        if (normalized.length >= kMaxPinnedQuickItems) break;
      }
    }
    state = List<int>.unmodifiable(normalized);
    await _saveToStore(state);
  }

  /// Toggles pinning for [productId]; returns `false` if already at max 12 items.
  Future<bool> togglePin(int productId) async {
    if (state.contains(productId)) {
      await setPinnedIds(
        state.where((int id) => id != productId).toList(growable: false),
      );
      return true;
    }
    if (state.length >= kMaxPinnedQuickItems) {
      return false;
    }
    await setPinnedIds(<int>[...state, productId]);
    return true;
  }

  /// Moves pinned [productId] one slot earlier so top sellers appear first.
  Future<void> moveUp(int productId) async {
    final idx = state.indexOf(productId);
    if (idx <= 0) return;
    final next = List<int>.from(state);
    final swapped = next[idx - 1];
    next[idx - 1] = productId;
    next[idx] = swapped;
    await setPinnedIds(next);
  }
}

/// Resolves up to [maxItems] items placing [pinnedIds] first in exact order,
/// followed by remaining active catalog items (`Phase 85`).
List<ProductRow> resolveOrderedQuickItems({
  required List<ProductRow> products,
  required List<int> pinnedIds,
  int maxItems = kMaxPinnedQuickItems,
}) {
  final active = products.where((ProductRow p) => p.active).toList(growable: false);
  final byId = <int, ProductRow>{for (final p in active) p.id: p};

  final ordered = <ProductRow>[];
  final included = <int>{};

  for (final id in pinnedIds) {
    final found = byId[id];
    if (found != null && included.add(id)) {
      ordered.add(found);
      if (ordered.length >= maxItems) return ordered;
    }
  }

  for (final p in active) {
    if (included.add(p.id)) {
      ordered.add(p);
      if (ordered.length >= maxItems) break;
    }
  }

  return List<ProductRow>.unmodifiable(ordered);
}

/// Customizable up-to-12 item Billing Quick Grid supporting one-tap unlabelled
/// entry and owner pin ordering (`Phase 85`).
class QuickItemsBar extends ConsumerWidget {
  const QuickItemsBar({
    required this.products,
    required this.onProductTap,
    required this.onAddProduct,
    super.key,
  });

  final List<ProductRow> products;
  final ValueChanged<ProductRow> onProductTap;
  final VoidCallback onAddProduct;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    if (products.isEmpty) {
      return Container(
        width: double.infinity,
        color: AppColors.surface,
        padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.screenMargin,
          vertical: AppTokens.spaceSm,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Add items to catalog for 1-tap quick billing.',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: AppTokens.spaceSm),
            CounterButton(
              key: const ValueKey<String>('billing_empty_add_product_btn'),
              label: 'Add Item',
              variant: CounterButtonVariant.tonal,
              onPressed: onAddProduct,
            ),
          ],
        ),
      );
    }

    final pinnedIds = ref.watch(pinnedQuickItemsProvider);
    final pinnedSet = pinnedIds.toSet();
    final displayed = resolveOrderedQuickItems(
      products: products,
      pinnedIds: pinnedIds,
    );

    return Container(
      key: const ValueKey<String>('quick_items_bar'),
      color: AppColors.surface,
      padding: const EdgeInsets.symmetric(vertical: AppTokens.spaceSm),
      child: SizedBox(
        height: AppTokens.minTouchTarget,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.screenMargin,
          ),
          scrollDirection: Axis.horizontal,
          itemCount: displayed.length + 1,
          separatorBuilder: (BuildContext _, int _) =>
              const SizedBox(width: AppTokens.spaceSm),
          itemBuilder: (BuildContext context, int index) {
            if (index == displayed.length) {
              return CounterButton(
                key: const ValueKey<String>('quick_items_customize_btn'),
                label: 'Pin (${pinnedIds.length}/$kMaxPinnedQuickItems)',
                icon: Icons.tune,
                variant: CounterButtonVariant.secondary,
                onPressed: () => unawaited(
                  showDialog<void>(
                    context: context,
                    builder: (BuildContext _) =>
                        _CustomizeQuickGridDialog(products: products),
                  ),
                ),
              );
            }

            final product = displayed[index];
            final unit = ProductUnit.fromDbValue(product.unit);
            final isPinned = pinnedSet.contains(product.id);
            return CounterButton(
              key: ValueKey<String>('quick_item_chip_${product.id}'),
              icon: isPinned ? Icons.push_pin_outlined : null,
              label:
                  '${product.name} • ${PaiseFormatter.format(product.pricePaise)}${unit.rateSuffix}',
              variant: CounterButtonVariant.tonal,
              onPressed: () => onProductTap(product),
            );
          },
        ),
      ),
    );
  }
}

class _CustomizeQuickGridDialog extends ConsumerWidget {
  const _CustomizeQuickGridDialog({required this.products});

  final List<ProductRow> products;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pinnedIds = ref.watch(pinnedQuickItemsProvider);
    final notifier = ref.read(pinnedQuickItemsProvider.notifier);
    final ordered = resolveOrderedQuickItems(
      products: products,
      pinnedIds: pinnedIds,
      maxItems: products.length,
    );

    return AlertDialog(
      key: const ValueKey<String>('quick_items_customize_dialog'),
      title: Text(
        'Pin Quick Grid (${pinnedIds.length}/$kMaxPinnedQuickItems)',
      ),
      content: SizedBox(
        width: 360,
        height: 360,
        child: ListView.builder(
          itemCount: ordered.length,
          itemBuilder: (BuildContext context, int index) {
            final product = ordered[index];
            final pinIdx = pinnedIds.indexOf(product.id);
            final isPinned = pinIdx >= 0;
            final unit = ProductUnit.fromDbValue(product.unit);

            return ListTile(
              key: ValueKey<String>('quick_pin_tile_${product.id}'),
              minVerticalPadding: 8,
              title: Text(product.name),
              subtitle: Text(
                '${PaiseFormatter.format(product.pricePaise)}${unit.rateSuffix}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isPinned && pinIdx > 0)
                    IconButton(
                      key: ValueKey<String>('quick_pin_up_${product.id}'),
                      constraints: const BoxConstraints(
                        minWidth: AppTokens.minTouchTarget,
                        minHeight: AppTokens.minTouchTarget,
                      ),
                      icon: const Icon(Icons.arrow_upward),
                      tooltip: 'Move first',
                      onPressed: () => unawaited(notifier.moveUp(product.id)),
                    ),
                  IconButton(
                    key: ValueKey<String>('quick_pin_toggle_${product.id}'),
                    constraints: const BoxConstraints(
                      minWidth: AppTokens.minTouchTarget,
                      minHeight: AppTokens.minTouchTarget,
                    ),
                    icon: Icon(
                      isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                      color: isPinned
                          ? AppColors.primary
                          : AppColors.textSecondary,
                    ),
                    tooltip: isPinned ? 'Unpin' : 'Pin item',
                    onPressed: () async {
                      final ok = await notifier.togglePin(product.id);
                      if (!ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'You can pin at most 12 quick items.',
                            ),
                          ),
                        );
                      }
                    },
                  ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey<String>('quick_items_customize_done_btn'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
