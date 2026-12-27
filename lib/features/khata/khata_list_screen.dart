// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/features/khata/khata_voice_sheet.dart';
import 'package:billbench/features/khata/widgets/customer_form_dialog.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// PIN-locked customer Khata directory displaying net shop receivables (`F12`).
class KhataListScreen extends ConsumerStatefulWidget {
  const KhataListScreen({super.key});

  @override
  ConsumerState<KhataListScreen> createState() => _KhataListScreenState();
}

class _KhataListScreenState extends ConsumerState<KhataListScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _sortByHighestDue = true;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final customersAsync = ref.watch(customersWithBalanceProvider);
    final allCustomers =
        customersAsync.asData?.value ?? const <CustomerSummary>[];
    final textTheme = Theme.of(context).textTheme;

    var totalReceivablesPaise = 0;
    var owingCount = 0;
    for (final c in allCustomers) {
      if (c.balancePaise > 0) {
        totalReceivablesPaise += c.balancePaise;
        owingCount += 1;
      }
    }

    final filtered = _filterAndSort(allCustomers);

    return AppShell(
      title: context.l10n.navKhataTitle,
      useScreenPadding: false,
      actions: [
        IconButton(
          key: const ValueKey<String>('khata_voice_lookup_btn'),
          tooltip: 'Voice Khata Lookup',
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(Icons.mic_none_outlined),
          onPressed: () => unawaited(showKhataVoiceSheet(context)),
        ),
        Padding(
          padding: const EdgeInsets.only(right: AppTokens.spaceSm),
          child: CounterButton(
            key: const ValueKey<String>('khata_add_customer_btn'),
            label: context.l10n.navAddCustomerBtn,
            variant: CounterButtonVariant.tonal,
            onPressed: () => unawaited(_openNewCustomerDialog()),
          ),
        ),
      ],
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.screenMargin,
              AppTokens.screenMargin,
              AppTokens.screenMargin,
              AppTokens.spaceSm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppTokens.spaceMd),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    border: Border.all(
                      color: AppColors.borderSubtle,
                      width: AppTokens.borderWidth,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.navTotalReceivables,
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        PaiseFormatter.format(totalReceivablesPaise),
                        key: const ValueKey<String>('khata_total_receivables'),
                        style: textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: totalReceivablesPaise > 0
                              ? AppColors.warning
                              : AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$owingCount customer${owingCount == 1 ? '' : 's'} with balance > ₹0',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                TextField(
                  key: const ValueKey<String>('khata_search_input'),
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search customer name or phone',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchQuery.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() {
                                _searchQuery = '';
                              });
                            },
                            icon: const Icon(Icons.clear),
                          ),
                  ),
                  onChanged: (String value) {
                    setState(() {
                      _searchQuery = value.trim().toLowerCase();
                    });
                  },
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Wrap(
                  spacing: AppTokens.spaceSm,
                  runSpacing: AppTokens.spaceSm,
                  children: [
                    ChoiceChip(
                      key: const ValueKey<String>('khata_sort_due_chip'),
                      label: const Text('Highest Due'),
                      selected: _sortByHighestDue,
                      onSelected: (_) {
                        setState(() {
                          _sortByHighestDue = true;
                        });
                      },
                    ),
                    ChoiceChip(
                      key: const ValueKey<String>('khata_sort_recent_chip'),
                      label: const Text('Recent'),
                      selected: !_sortByHighestDue,
                      onSelected: (_) {
                        setState(() {
                          _sortByHighestDue = false;
                        });
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.borderSubtle),
          Expanded(
            child: customersAsync.isLoading && allCustomers.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(AppTokens.screenMargin),
                          child: Text(
                            allCustomers.isEmpty
                                ? 'No credit customers yet. Tap + Customer to create one.'
                                : 'No customers match "$_searchQuery".',
                            style: textTheme.bodyMedium?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(AppTokens.screenMargin),
                        itemCount: filtered.length,
                        separatorBuilder: (BuildContext _, int _) =>
                            const SizedBox(height: AppTokens.spaceSm),
                        itemBuilder: (BuildContext context, int index) {
                          final summary = filtered[index];
                          return _CustomerCardTile(
                            summary: summary,
                            onTap: () => unawaited(
                              AppRouter.goToCustomerLedger(
                                context,
                                args: CustomerLedgerArgs(customerId: summary.id),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  List<CustomerSummary> _filterAndSort(List<CustomerSummary> all) {
    final matching = _searchQuery.isEmpty
        ? List<CustomerSummary>.from(all)
        : all.where((CustomerSummary item) {
            final nameMatch = item.name.toLowerCase().contains(_searchQuery);
            final phoneMatch =
                (item.phone ?? '').toLowerCase().contains(_searchQuery);
            return nameMatch || phoneMatch;
          }).toList();

    matching.sort((CustomerSummary a, CustomerSummary b) {
      if (_sortByHighestDue) {
        final byDue = b.balancePaise.compareTo(a.balancePaise);
        if (byDue != 0) return byDue;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
      final aTs = a.lastActivityAt ?? '';
      final bTs = b.lastActivityAt ?? '';
      final byRecent = bTs.compareTo(aTs);
      if (byRecent != 0) return byRecent;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return matching;
  }

  Future<void> _openNewCustomerDialog() async {
    await showCustomerFormDialog(
      context,
      repository: ref.read(customerRepositoryProvider),
    );
  }
}

class _CustomerCardTile extends StatelessWidget {
  const _CustomerCardTile({
    required this.summary,
    required this.onTap,
  });

  final CustomerSummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final settled = summary.isSettled;
    final lastDate = summary.lastActivityAt != null &&
            summary.lastActivityAt!.length >= 10
        ? summary.lastActivityAt!.substring(0, 10)
        : null;
    final subtitle = settled
        ? 'Settled • Erasable'
        : '${summary.displaySubtitle}${lastDate != null ? ' • Last: $lastDate' : ''}';

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      child: InkWell(
        key: ValueKey<String>('khata_customer_tile_${summary.id}'),
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            border: Border.all(
              color: AppColors.borderSubtle,
              width: AppTokens.borderWidth,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      summary.name,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Text(
                PaiseFormatter.format(summary.balancePaise),
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: settled ? AppColors.primary : AppColors.warning,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
