// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/tokens.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:flutter/material.dart';

/// Horizontal bar of up to 10 pinned and regular Khata customers for one-tap
/// Checkout selection (`Phase 77`).
class PinnedCustomersBar extends StatelessWidget {
  const PinnedCustomersBar({
    required this.customers,
    required this.selectedCustomerId,
    required this.onSelectCustomer,
    super.key,
  });

  final List<CustomerSummary> customers;
  final int? selectedCustomerId;
  final ValueChanged<int?> onSelectCustomer;

  @override
  Widget build(BuildContext context) {
    if (customers.isEmpty) {
      return const SizedBox.shrink();
    }

    return SizedBox(
      height: AppTokens.minTouchTarget,
      child: ListView.separated(
        key: const ValueKey<String>('checkout_pinned_customers_bar'),
        scrollDirection: Axis.horizontal,
        itemCount: customers.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppTokens.spaceXs),
        itemBuilder: (BuildContext context, int index) {
          final summary = customers[index];
          final isSelected = summary.id == selectedCustomerId;
          return ChoiceChip(
            key: ValueKey<String>('pinned_customer_chip_${summary.id}'),
            avatar: summary.isPinned
                ? Icon(
                    Icons.push_pin,
                    size: 16,
                    color: isSelected ? AppColors.primary : AppColors.textSecondary,
                  )
                : null,
            label: Text(summary.name),
            selected: isSelected,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onSelected: (bool selected) {
              onSelectCustomer(selected ? summary.id : null);
            },
          );
        },
      ),
    );
  }
}
