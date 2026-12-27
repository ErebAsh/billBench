// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/repositories/paginated_bills_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Immutable UI feed state for virtualized 100,000+ bill archive scrolling (`Phase 143`).
class BillsArchiveFeedState {
  const BillsArchiveFeedState({
    this.items = const <BillArchiveItem>[],
    this.query = const BillArchiveQuery(),
    this.hasMore = false,
    this.nextCursorId,
    this.isLoadingInitial = false,
    this.isLoadingMore = false,
    this.lastFetchMicros = 0,
    this.pagesLoaded = 0,
    this.errorMessage,
  });

  final List<BillArchiveItem> items;
  final BillArchiveQuery query;
  final bool hasMore;
  final int? nextCursorId;
  final bool isLoadingInitial;
  final bool isLoadingMore;
  final int lastFetchMicros;
  final int pagesLoaded;
  final String? errorMessage;

  double get lastFetchMs => lastFetchMicros / 1000.0;

  BillsArchiveFeedState copyWith({
    List<BillArchiveItem>? items,
    BillArchiveQuery? query,
    bool? hasMore,
    int? nextCursorId,
    bool clearCursor = false,
    bool? isLoadingInitial,
    bool? isLoadingMore,
    int? lastFetchMicros,
    int? pagesLoaded,
    String? errorMessage,
    bool clearError = false,
  }) {
    return BillsArchiveFeedState(
      items: items ?? this.items,
      query: query ?? this.query,
      hasMore: hasMore ?? this.hasMore,
      nextCursorId: clearCursor ? null : (nextCursorId ?? this.nextCursorId),
      isLoadingInitial: isLoadingInitial ?? this.isLoadingInitial,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      lastFetchMicros: lastFetchMicros ?? this.lastFetchMicros,
      pagesLoaded: pagesLoaded ?? this.pagesLoaded,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Abstract feed controller consumed by [BillsArchiveScreen] (`Phase 143`).
class BillsArchiveFeedNotifier extends Notifier<BillsArchiveFeedState> {
  @override
  BillsArchiveFeedState build() {
    Future<void>.microtask(loadInitial);
    return const BillsArchiveFeedState(isLoadingInitial: true);
  }

  Future<void> loadInitial() async {
    state = state.copyWith(
      isLoadingInitial: true,
      clearCursor: true,
      clearError: true,
    );
    try {
      final repo = ref.read(paginatedBillsRepositoryProvider);
      final page = await repo.fetchBillsPage(query: state.query);
      if (!ref.mounted) return;
      state = state.copyWith(
        items: page.items,
        hasMore: page.hasMore,
        nextCursorId: page.nextCursorId,
        clearCursor: page.nextCursorId == null,
        isLoadingInitial: false,
        lastFetchMicros: page.queryDurationMicros,
        pagesLoaded: page.items.isEmpty ? 0 : 1,
      );
    } on Object catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoadingInitial: false,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> loadNextPage() async {
    if (!state.hasMore || state.isLoadingMore || state.isLoadingInitial) {
      return;
    }
    state = state.copyWith(isLoadingMore: true, clearError: true);
    try {
      final repo = ref.read(paginatedBillsRepositoryProvider);
      final page = await repo.fetchBillsPage(
        beforeId: state.nextCursorId,
        query: state.query,
      );
      if (!ref.mounted) return;
      final existingIds = state.items.map((BillArchiveItem i) => i.billId).toSet();
      final appended = <BillArchiveItem>[
        ...state.items,
        for (final item in page.items)
          if (!existingIds.contains(item.billId)) item,
      ];
      state = state.copyWith(
        items: List<BillArchiveItem>.unmodifiable(appended),
        hasMore: page.hasMore,
        nextCursorId: page.nextCursorId,
        clearCursor: page.nextCursorId == null,
        isLoadingMore: false,
        lastFetchMicros: page.queryDurationMicros,
        pagesLoaded: state.pagesLoaded + (page.items.isNotEmpty ? 1 : 0),
      );
    } on Object catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoadingMore: false,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> setStatusFilter(BillArchiveStatusFilter filter) async {
    if (state.query.statusFilter == filter) return;
    state = state.copyWith(
      query: BillArchiveQuery(
        statusFilter: filter,
        customerId: state.query.customerId,
        staffId: state.query.staffId,
        billNoPrefix: state.query.billNoPrefix,
        pageSize: state.query.pageSize,
      ),
    );
    await loadInitial();
  }

  Future<void> setBillNoSearch(String prefix) async {
    final clean = prefix.trim();
    if ((state.query.billNoPrefix ?? '') == clean) return;
    state = state.copyWith(
      query: BillArchiveQuery(
        statusFilter: state.query.statusFilter,
        customerId: state.query.customerId,
        staffId: state.query.staffId,
        billNoPrefix: clean.isEmpty ? null : clean,
        pageSize: state.query.pageSize,
      ),
    );
    await loadInitial();
  }
}

final billsArchiveFeedProvider =
    NotifierProvider<BillsArchiveFeedNotifier, BillsArchiveFeedState>(
  BillsArchiveFeedNotifier.new,
);

/// Virtualized 100,000-bill keyset-paginated archive screen with fixed
/// `itemExtent` list virtualization and automatic lookahead prefetch (`Phase 143`).
class BillsArchiveScreen extends ConsumerStatefulWidget {
  const BillsArchiveScreen({super.key});

  @override
  ConsumerState<BillsArchiveScreen> createState() => _BillsArchiveScreenState();
}

class _BillsArchiveScreenState extends ConsumerState<BillsArchiveScreen> {
  static const double _rowExtent = 92.0;

  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scrollController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final remaining = _scrollController.position.extentAfter;
    if (remaining < 450) {
      unawaited(ref.read(billsArchiveFeedProvider.notifier).loadNextPage());
    }
  }

  void _onSearchChanged(String raw) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted) {
        unawaited(
          ref.read(billsArchiveFeedProvider.notifier).setBillNoSearch(raw),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final feed = ref.watch(billsArchiveFeedProvider);
    final notifier = ref.read(billsArchiveFeedProvider.notifier);

    return AppShell(
      title: '100k Bills Archive',
      useScreenPadding: false,
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.spaceMd,
              AppTokens.spaceMd,
              AppTokens.spaceMd,
              AppTokens.spaceSm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                TextField(
                  key: const ValueKey<String>('archive_bill_search_input'),
                  controller: _searchCtrl,
                  onChanged: _onSearchChanged,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Filter by Bill No prefix (e.g. BB-2026-)',
                    border: const OutlineInputBorder(),
                    suffixIcon: _searchCtrl.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              unawaited(notifier.setBillNoSearch(''));
                            },
                            icon: const Icon(Icons.clear),
                          ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: <Widget>[
                            for (final filter in BillArchiveStatusFilter.values)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  key: ValueKey<String>(
                                    'archive_filter_${filter.name}',
                                  ),
                                  label: Text(filter.label),
                                  selected: feed.query.statusFilter == filter,
                                  onSelected: (_) => unawaited(
                                    notifier.setStatusFilter(filter),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      key: const ValueKey<String>('archive_latency_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                      ),
                      child: Text(
                        '${feed.items.length} loaded • ${feed.lastFetchMs.toStringAsFixed(1)} ms',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (feed.errorMessage != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.spaceMd),
              child: Card(
                color: AppColors.dangerSoft,
                child: Padding(
                  padding: const EdgeInsets.all(AppTokens.spaceSm),
                  child: Text(
                    feed.errorMessage!,
                    style: const TextStyle(color: AppColors.danger),
                  ),
                ),
              ),
            ),
          Expanded(
            child: _buildBody(feed, notifier),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BillsArchiveFeedState feed,
    BillsArchiveFeedNotifier notifier,
  ) {
    if (feed.isLoadingInitial && feed.items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (feed.items.isEmpty) {
      return const Center(
        key: ValueKey<String>('archive_empty_view'),
        child: Text(
          'No archived bills match the selected filter.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }

    final itemCount = feed.items.length + (feed.hasMore ? 1 : 0);
    return ListView.builder(
      key: const ValueKey<String>('archive_virtual_listview'),
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(
        AppTokens.spaceMd,
        0,
        AppTokens.spaceMd,
        AppTokens.spaceMd,
      ),
      itemExtent: _rowExtent,
      itemCount: itemCount,
      itemBuilder: (BuildContext context, int index) {
        if (index >= feed.items.length) {
          return Center(
            child: feed.isLoadingMore
                ? const CircularProgressIndicator()
                : SizedBox(
                    height: 48,
                    child: OutlinedButton(
                      key: const ValueKey<String>('archive_load_more_btn'),
                      onPressed: () => unawaited(notifier.loadNextPage()),
                      child: const Text('Load Older Bills'),
                    ),
                  ),
          );
        }

        final bill = feed.items[index];
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            key: ValueKey<String>('archive_bill_${bill.billId}'),
            margin: EdgeInsets.zero,
            child: ListTile(
              minVerticalPadding: 10,
              title: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      bill.billNo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    PaiseFormatter.format(bill.totalPaise),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
              subtitle: Text(
                '${bill.createdAt} • '
                '${bill.customerName ?? "Walk-in"}'
                '${bill.isCancelled ? " • CANCELLED" : ""}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: bill.isCancelled
                      ? AppColors.danger
                      : AppColors.textSecondary,
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => unawaited(
                AppRouter.goToBillDetail(
                  context,
                  args: BillDetailArgs(billId: bill.billId),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
