// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/kpi_card.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/inventory/expiry_checker.dart';
import 'package:billbench/features/products/expiry_alerts_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Main counter launchpad displaying live KPIs, optional backup reminder,
/// and oversized primary retail navigation tiles.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shopAsync = ref.watch(shopProfileProvider);
    final summaryAsync = ref.watch(dashboardSummaryProvider);
    final expirySummary =
        ref.watch(expiryAlertsProvider).asData?.value ?? const ExpirySummary();
    final lastBackupAt = ref.watch(lastBackupAtProvider);
    final now = ref.watch(appClockProvider).now();

    final shopName = shopAsync.asData?.value?.name ?? context.l10n.appTitle;
    final l10n = context.l10n;
    final summary = summaryAsync.asData?.value ?? const DashboardSummary();

    final overdueDays = lastBackupAt == null
        ? null
        : now.difference(lastBackupAt).inDays;
    final showBackupBanner = overdueDays != null &&
        overdueDays > DashboardRepository.backupOverdueDaysThreshold;

    final salesSubtitle =
        '${summary.todaySales.billCount} '
        '${summary.todaySales.billCount == 1 ? 'bill' : 'bills'}';
    final dueSubtitle =
        '${summary.netKhataDue.customerCount} '
        '${summary.netKhataDue.customerCount == 1 ? 'cust' : 'custs'}';

    return AppShell(
      title: shopName,
      automaticallyImplyLeading: false,
      actions: [
        IconButton(
          key: const ValueKey<String>('home_reports_btn'),
          tooltip: l10n.homeReportsTooltip,
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(Icons.bar_chart_rounded),
          onPressed: () => unawaited(AppRouter.goToReports(context)),
        ),
        IconButton(
          key: const ValueKey<String>('home_settings_btn'),
          tooltip: l10n.homeSettingsTooltip,
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => unawaited(AppRouter.goToSettings(context)),
        ),
      ],
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showBackupBanner) ...[
              _BackupOverdueBanner(
                daysOverdue: overdueDays,
                onBackupNow: () =>
                    unawaited(AppRouter.goToBackupRestore(context)),
              ),
              const SizedBox(height: AppTokens.spaceMd),
            ],
            if (expirySummary.totalCount > 0) ...[
              ExpiryAlertBanner(
                key: const ValueKey<String>('home_expiry_banner'),
                actionKey: const ValueKey<String>('home_expiry_review_btn'),
                summary: expirySummary,
                onReview: () => unawaited(AppRouter.goToExpiryAlerts(context)),
              ),
              const SizedBox(height: AppTokens.spaceMd),
            ],
            Row(
              children: [
                Expanded(
                  child: KpiCard(
                    key: const ValueKey<String>('home_kpi_today_sale'),
                    label: l10n.homeTodaySale,
                    value: PaiseFormatter.format(summary.todaySales.totalPaise),
                    subtitle: salesSubtitle,
                    tone: summary.todaySales.totalPaise > 0
                        ? KpiCardTone.positive
                        : KpiCardTone.neutral,
                    onTap: () => unawaited(AppRouter.goToReports(context)),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: KpiCard(
                    key: const ValueKey<String>('home_kpi_total_due'),
                    label: l10n.homeTotalDue,
                    value: PaiseFormatter.format(
                      summary.netKhataDue.totalDuePaise,
                    ),
                    subtitle: dueSubtitle,
                    tone: summary.netKhataDue.totalDuePaise > 0
                        ? KpiCardTone.warning
                        : KpiCardTone.neutral,
                    onTap: () => unawaited(AppRouter.goToKhataList(context)),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: KpiCard(
                    key: const ValueKey<String>('home_kpi_low_stock'),
                    label: l10n.homeLowStock,
                    value: '${summary.lowStockCount}',
                    subtitle: summary.lowStockCount == 1 ? 'item' : 'items',
                    tone: summary.lowStockCount > 0
                        ? KpiCardTone.warning
                        : KpiCardTone.neutral,
                    onTap: () => unawaited(AppRouter.goToProducts(context)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceLg),
            Text(
              l10n.homeSectionTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Row(
              children: [
                Expanded(
                  child: _HomeActionTile(
                    key: const ValueKey<String>('home_new_bill_btn'),
                    icon: Icons.shopping_cart_outlined,
                    title: l10n.homeNewBill,
                    subtitle: l10n.homeNewBillSub,
                    highlighted: true,
                    onTap: () => unawaited(AppRouter.goToBilling(context)),
                  ),
                ),
                const SizedBox(width: AppTokens.cardGap),
                Expanded(
                  child: _HomeActionTile(
                    key: const ValueKey<String>('home_labels_btn'),
                    icon: Icons.qr_code_2_outlined,
                    title: l10n.homeLabels,
                    subtitle: l10n.homeLabelsSub,
                    onTap: () => unawaited(AppRouter.goToLabelMaker(context)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.cardGap),
            Row(
              children: [
                Expanded(
                  child: _HomeActionTile(
                    key: const ValueKey<String>('home_khata_btn'),
                    icon: Icons.menu_book_outlined,
                    title: l10n.homeKhata,
                    subtitle: l10n.homeKhataSub,
                    onTap: () => unawaited(AppRouter.goToKhataList(context)),
                  ),
                ),
                const SizedBox(width: AppTokens.cardGap),
                Expanded(
                  child: _HomeActionTile(
                    key: const ValueKey<String>('home_products_btn'),
                    icon: Icons.inventory_2_outlined,
                    title: l10n.homeProducts,
                    subtitle: l10n.homeProductsSub,
                    onTap: () => unawaited(AppRouter.goToProducts(context)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BackupOverdueBanner extends StatelessWidget {
  const _BackupOverdueBanner({
    required this.daysOverdue,
    required this.onBackupNow,
  });

  final int daysOverdue;
  final VoidCallback onBackupNow;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('home_backup_banner'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceMd,
        vertical: AppTokens.spaceSm,
      ),
      decoration: BoxDecoration(
        color: AppColors.warningSoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.warningBorder),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: AppColors.warning,
            size: 20,
          ),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: Text(
              context.l10n.homeBackupOverdue(daysOverdue),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.warning,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
          TextButton(
            key: const ValueKey<String>('home_backup_now_btn'),
            style: TextButton.styleFrom(
              minimumSize: const Size(
                AppTokens.minTouchTarget,
                AppTokens.minTouchTarget,
              ),
              foregroundColor: AppColors.warning,
            ),
            onPressed: onBackupNow,
            child: Text(context.l10n.homeBackupNow),
          ),
        ],
      ),
    );
  }
}

class _HomeActionTile extends StatelessWidget {
  const _HomeActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.highlighted = false,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final background = highlighted ? AppColors.primarySoft : AppColors.surface;
    final border = highlighted ? AppColors.primaryBorder : AppColors.border;
    final accent = highlighted ? AppColors.primary : AppColors.textPrimary;

    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: AppTokens.minTouchTarget,
        minHeight: AppTokens.largeTileHeight * 1.5,
      ),
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          side: BorderSide(color: border, width: AppTokens.borderWidth),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 32, color: accent),
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
