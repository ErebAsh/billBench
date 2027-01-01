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

  String _formatShortDate(String iso) {
    final parsed = DateTime.tryParse(iso)?.toLocal();
    if (parsed == null) return iso;
    const months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final hh = parsed.hour.toString().padLeft(2, '0');
    final mm = parsed.minute.toString().padLeft(2, '0');
    return '${parsed.day} ${months[parsed.month - 1]} • $hh:$mm';
  }

  String? _tenderLabel(BillArchiveItem bill) {
    if (bill.isCancelled) return null;
    final count = (bill.cashPaise > 0 ? 1 : 0) +
        (bill.upiPaise > 0 ? 1 : 0) +
        (bill.khataPaise > 0 ? 1 : 0);
    if (count == 0) return null;
    if (count > 1) return 'Split';
    if (bill.upiPaise > 0) return 'UPI';
    if (bill.khataPaise > 0) return 'Khata';
    return 'Cash';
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
              AppTokens.screenMargin,
              AppTokens.spaceSm,
              AppTokens.screenMargin,
              AppTokens.spaceSm + 2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _searchCtrl,
                  builder: (BuildContext context, TextEditingValue value, _) {
                    return TextField(
                      key: const ValueKey<String>('archive_bill_search_input'),
                      controller: _searchCtrl,
                      onChanged: _onSearchChanged,
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: AppColors.surface,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        prefixIcon: const Icon(
                          Icons.search,
                          color: AppColors.textSecondary,
                        ),
                        hintText: 'Filter by Bill No prefix (e.g. BB-2026-)',
                        hintStyle: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: AppColors.borderSubtle,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: AppColors.primary,
                            width: 1.5,
                          ),
                        ),
                        suffixIcon: value.text.isEmpty
                            ? null
                            : IconButton(
                                onPressed: () {
                                  _searchCtrl.clear();
                                  unawaited(notifier.setBillNoSearch(''));
                                },
                                icon: const Icon(
                                  Icons.close_rounded,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: AppTokens.spaceSm + 2),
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
                                child: _ArchiveFilterPill(
                                  key: ValueKey<String>(
                                    'archive_filter_${filter.name}',
                                  ),
                                  label: filter.label,
                                  selected: feed.query.statusFilter == filter,
                                  onTap: () => unawaited(
                                    notifier.setStatusFilter(filter),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceSm),
                    Container(
                      key: const ValueKey<String>('archive_latency_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.cream.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(
                          AppTokens.radiusPill,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: AppColors.secondary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '${feed.items.length} loaded • ${feed.lastFetchMs.toStringAsFixed(1)} ms',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                              fontFeatures: <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (feed.errorMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.screenMargin,
                0,
                AppTokens.screenMargin,
                AppTokens.spaceSm,
              ),
              child: Container(
                padding: const EdgeInsets.all(AppTokens.spaceMd),
                decoration: BoxDecoration(
                  color: AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  border: Border.all(color: AppColors.dangerBorder),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.error_outline,
                      color: AppColors.danger,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        feed.errorMessage!,
                        style: const TextStyle(
                          color: AppColors.danger,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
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
      return Center(
        key: const ValueKey<String>('archive_empty_view'),
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceXl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: AppColors.cream.withValues(alpha: 0.65),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.receipt_long_outlined,
                  color: AppColors.secondary,
                  size: 28,
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              const Text(
                'No archived bills match the selected filter.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final itemCount = feed.items.length + (feed.hasMore ? 1 : 0);
    return ListView.builder(
      key: const ValueKey<String>('archive_virtual_listview'),
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(
        AppTokens.screenMargin,
        0,
        AppTokens.screenMargin,
        AppTokens.spaceLg,
      ),
      itemExtent: _rowExtent,
      itemCount: itemCount,
      itemBuilder: (BuildContext context, int index) {
        if (index >= feed.items.length) {
          return Center(
            child: feed.isLoadingMore
                ? const CircularProgressIndicator()
                : SizedBox(
                    height: AppTokens.minTouchTarget,
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>('archive_load_more_btn'),
                      onPressed: () => unawaited(notifier.loadNextPage()),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        side: const BorderSide(color: AppColors.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.history, size: 18),
                      label: const Text(
                        'Load Older Bills',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
          );
        }

        final bill = feed.items[index];
        final tender = _tenderLabel(bill);
        final cancelled = bill.isCancelled;
        final customer = bill.customerName ?? 'Walk-in';

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            key: ValueKey<String>('archive_bill_${bill.billId}'),
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => unawaited(
                AppRouter.goToBillDetail(
                  context,
                  args: BillDetailArgs(billId: bill.billId),
                ),
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: cancelled
                        ? AppColors.dangerBorder.withValues(alpha: 0.7)
                        : AppColors.borderSubtle,
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: cancelled
                            ? AppColors.dangerSoft
                            : AppColors.cream.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        cancelled
                            ? Icons.cancel_outlined
                            : Icons.receipt_long_outlined,
                        color:
                            cancelled ? AppColors.danger : AppColors.primary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            bill.billNo,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14.5,
                              color: cancelled
                                  ? AppColors.textSecondary
                                  : AppColors.primary,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '$customer • ${_formatShortDate(bill.createdAt)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Text(
                          PaiseFormatter.format(bill.totalPaise),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: cancelled
                                ? AppColors.danger
                                : AppColors.textPrimary,
                            decoration: cancelled
                                ? TextDecoration.lineThrough
                                : TextDecoration.none,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (cancelled)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.dangerSoft,
                              borderRadius: BorderRadius.circular(
                                AppTokens.radiusPill,
                              ),
                            ),
                            child: const Text(
                              'CANCELLED',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.danger,
                                letterSpacing: 0.3,
                              ),
                            ),
                          )
                        else if (tender != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceMuted,
                              borderRadius: BorderRadius.circular(
                                AppTokens.radiusPill,
                              ),
                            ),
                            child: Text(
                              tender,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: AppColors.secondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.inactiveNavIcon,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ArchiveFilterPill extends StatelessWidget {
  const _ArchiveFilterPill({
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
    return Material(
      color: selected ? AppColors.primary : AppColors.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        onTap: onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusPill),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.borderSubtle,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : AppColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
