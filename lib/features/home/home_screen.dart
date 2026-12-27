// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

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

/// Main counter launchpad displaying live KPIs, optional backup/expiry cues,
/// hero billing card, quick actions, and docked counter navigation.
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

    final shop = shopAsync.asData?.value;
    final l10n = context.l10n;
    final shopName = shop?.name ?? l10n.appTitle;
    final shopAddress = shop?.address?.trim();
    final summary = summaryAsync.asData?.value ?? const DashboardSummary();

    final overdueDays =
        lastBackupAt == null ? null : now.difference(lastBackupAt).inDays;
    final showBackupBanner = overdueDays != null &&
        overdueDays > DashboardRepository.backupOverdueDaysThreshold;

    final salesSubtitle =
        '${summary.todaySales.billCount} '
        '${summary.todaySales.billCount == 1 ? 'bill' : 'bills'}';
    final dueSubtitle =
        '${summary.netKhataDue.customerCount} '
        '${summary.netKhataDue.customerCount == 1 ? 'cust' : 'custs'}';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: const Border(),
        titleSpacing: AppTokens.screenMargin,
        title: const _BillBenchBrandMark(),
        actions: [
          IconButton(
            key: const ValueKey<String>('home_reports_btn'),
            tooltip: l10n.homeReportsTooltip,
            constraints: const BoxConstraints(
              minWidth: AppTokens.minTouchTarget,
              minHeight: AppTokens.minTouchTarget,
            ),
            icon: const Icon(
              Icons.bar_chart_rounded,
              color: AppColors.primary,
            ),
            onPressed: () => unawaited(AppRouter.goToReports(context)),
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppTokens.spaceXs),
            child: IconButton(
              key: const ValueKey<String>('home_settings_btn'),
              tooltip: l10n.homeSettingsTooltip,
              constraints: const BoxConstraints(
                minWidth: AppTokens.minTouchTarget,
                minHeight: AppTokens.minTouchTarget,
              ),
              icon: const Icon(
                Icons.settings_outlined,
                color: AppColors.primary,
              ),
              onPressed: () => unawaited(AppRouter.goToSettings(context)),
            ),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenMargin,
            AppTokens.spaceSm,
            AppTokens.screenMargin,
            AppTokens.screenMargin,
          ),
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: 1),
            duration: AppTokens.motionMedium,
            curve: Curves.easeOutCubic,
            builder: (BuildContext context, double value, Widget? child) {
              return Opacity(
                opacity: value,
                child: Transform.translate(
                  offset: Offset(0, (1 - value) * 10),
                  child: child,
                ),
              );
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ShopHeaderRow(
                  shopName: shopName,
                  address: shopAddress,
                  onTap: () => unawaited(AppRouter.goToSettings(context)),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                _HeroNewBillCard(
                  key: const ValueKey<String>('home_new_bill_btn'),
                  title: l10n.homeNewBill,
                  subtitle: l10n.homeNewBillSub,
                  onTap: () => unawaited(AppRouter.goToBilling(context)),
                ),
                if (showBackupBanner) ...[
                  const SizedBox(height: AppTokens.spaceMd),
                  _BackupOverdueBanner(
                    daysOverdue: overdueDays,
                    onBackupNow: () =>
                        unawaited(AppRouter.goToBackupRestore(context)),
                  ),
                ],
                if (expirySummary.totalCount > 0) ...[
                  const SizedBox(height: AppTokens.spaceMd),
                  ExpiryAlertBanner(
                    key: const ValueKey<String>('home_expiry_banner'),
                    actionKey: const ValueKey<String>('home_expiry_review_btn'),
                    summary: expirySummary,
                    onReview: () =>
                        unawaited(AppRouter.goToExpiryAlerts(context)),
                  ),
                ],
                const SizedBox(height: AppTokens.spaceLg),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Business Overview',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                      ),
                    ),
                    Text(
                      'Today',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Row(
                  children: [
                    Expanded(
                      child: KpiCard(
                        key: const ValueKey<String>('home_kpi_today_sale'),
                        icon: Icons.shopping_cart_outlined,
                        label: l10n.homeTodaySale,
                        value:
                            PaiseFormatter.format(summary.todaySales.totalPaise),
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
                        icon: Icons.account_balance_wallet_outlined,
                        label: l10n.homeTotalDue,
                        value: PaiseFormatter.format(
                          summary.netKhataDue.totalDuePaise,
                        ),
                        subtitle: dueSubtitle,
                        tone: summary.netKhataDue.totalDuePaise > 0
                            ? KpiCardTone.warning
                            : KpiCardTone.neutral,
                        onTap: () =>
                            unawaited(AppRouter.goToKhataList(context)),
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceSm),
                    Expanded(
                      child: KpiCard(
                        key: const ValueKey<String>('home_kpi_low_stock'),
                        icon: Icons.inventory_2_outlined,
                        label: l10n.homeLowStock,
                        value: '${summary.lowStockCount}',
                        subtitle:
                            summary.lowStockCount == 1 ? 'item' : 'items',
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
                  'Quick Actions',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Row(
                  children: [
                    Expanded(
                      child: _QuickActionTile(
                        key: const ValueKey<String>('home_khata_btn'),
                        icon: Icons.menu_book_outlined,
                        label: l10n.homeKhata,
                        onTap: () =>
                            unawaited(AppRouter.goToKhataList(context)),
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceSm),
                    Expanded(
                      child: _QuickActionTile(
                        key: const ValueKey<String>('home_products_btn'),
                        icon: Icons.inventory_2_outlined,
                        label: l10n.homeProducts,
                        onTap: () => unawaited(AppRouter.goToProducts(context)),
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceSm),
                    Expanded(
                      child: _QuickActionTile(
                        key: const ValueKey<String>('home_labels_btn'),
                        icon: Icons.qr_code_2_outlined,
                        label: l10n.homeLabels,
                        onTap: () =>
                            unawaited(AppRouter.goToLabelMaker(context)),
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceSm),
                    Expanded(
                      child: _QuickActionTile(
                        key: const ValueKey<String>('home_quick_reports_btn'),
                        icon: Icons.bar_chart_rounded,
                        label: 'Reports',
                        onTap: () => unawaited(AppRouter.goToReports(context)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.spaceLg),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: _HomeBottomNav(
        onBilling: () => unawaited(AppRouter.goToBilling(context)),
        onProducts: () => unawaited(AppRouter.goToProducts(context)),
        onKhata: () => unawaited(AppRouter.goToKhataList(context)),
        onMore: () => unawaited(AppRouter.goToSettings(context)),
      ),
    );
  }
}

class _BillBenchBrandMark extends StatelessWidget {
  const _BillBenchBrandMark();

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/icons/billbench_header_logo.png',
      height: 34,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'BillBench',
    );
  }
}

class _ShopHeaderRow extends StatelessWidget {
  const _ShopHeaderRow({
    required this.shopName,
    required this.address,
    required this.onTap,
  });

  final String shopName;
  final String? address;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppTokens.spaceXs),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.cream,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              ),
              child: const Icon(
                Icons.storefront_outlined,
                size: 22,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: AppTokens.spaceMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          shopName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 20,
                        color: AppColors.primary,
                      ),
                    ],
                  ),
                  if (address != null && address!.isNotEmpty)
                    Text(
                      address!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroNewBillCard extends StatefulWidget {
  const _HeroNewBillCard({
    required this.title,
    required this.subtitle,
    required this.onTap,
    super.key,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  State<_HeroNewBillCard> createState() => _HeroNewBillCardState();
}

class _HeroNewBillCardState extends State<_HeroNewBillCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return AnimatedScale(
      scale: _pressed ? 0.98 : 1.0,
      duration: AppTokens.motionFast,
      curve: Curves.easeOut,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: 138,
          minWidth: AppTokens.minTouchTarget,
        ),
        child: Material(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            onHighlightChanged: (bool highlighted) {
              if (_pressed != highlighted) {
                setState(() => _pressed = highlighted);
              }
            },
            child: Stack(
              children: [
                const Positioned.fill(
                  child: CustomPaint(painter: _HeroWavePainter()),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                widget.title,
                                maxLines: 1,
                                style: textTheme.headlineSmall?.copyWith(
                                  color: AppColors.textOnAccent,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 23,
                                  letterSpacing: -0.4,
                                  height: 1.15,
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              widget.subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodyMedium?.copyWith(
                                color: const Color(0xFFE4ECDC),
                                fontWeight: FontWeight.w400,
                                fontSize: 13,
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Container(
                              width: 52,
                              height: 30,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: <Color>[
                                    Color(0xFFEEF5E4),
                                    AppColors.cream,
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(
                                  AppTokens.radiusPill,
                                ),
                                boxShadow: <BoxShadow>[
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.16),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.chevron_right_rounded,
                                color: AppColors.primary,
                                size: 22,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppTokens.spaceSm),
                      const SizedBox(
                        width: 104,
                        height: 112,
                        child: CustomPaint(
                          painter: _ReceiptIllustrationPainter(),
                        ),
                      ),
                    ],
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

class _HeroWavePainter extends CustomPainter {
  const _HeroWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bgRect = Offset.zero & size;
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          Color(0xFF285035),
          Color(0xFF396543),
          Color(0xFF24452E),
        ],
        stops: <double>[0.0, 0.45, 1.0],
      ).createShader(bgRect);
    canvas.drawRect(bgRect, bgPaint);

    // Subtle soft glow behind the headline for depth.
    final glow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.75, -0.3),
        radius: 0.9,
        colors: <Color>[
          const Color(0xFF5D8A5E).withValues(alpha: 0.30),
          Colors.transparent,
        ],
      ).createShader(bgRect);
    canvas.drawRect(bgRect, glow);

    // Upper diagonal botanical sweep on right half.
    final sweepPath = Path()
      ..moveTo(size.width * 0.40, size.height)
      ..cubicTo(
        size.width * 0.56,
        size.height * 0.42,
        size.width * 0.72,
        size.height * 0.08,
        size.width * 1.02,
        0,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
      sweepPath,
      Paint()..color = const Color(0xFF2C5537).withValues(alpha: 0.55),
    );

    // Soft sage mound sweeping from bottom-center.
    final mound1 = Path()
      ..moveTo(size.width * 0.48, size.height)
      ..cubicTo(
        size.width * 0.56,
        size.height * 0.62,
        size.width * 0.74,
        size.height * 0.58,
        size.width,
        size.height * 0.78,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
      mound1,
      Paint()..color = const Color(0xFF6B8E59).withValues(alpha: 0.58),
    );

    // Brighter layered leaf wave from far bottom-right.
    final mound2 = Path()
      ..moveTo(size.width * 0.68, size.height)
      ..cubicTo(
        size.width * 0.78,
        size.height * 0.72,
        size.width * 0.88,
        size.height * 0.46,
        size.width * 1.04,
        size.height * 0.44,
      )
      ..lineTo(size.width * 1.04, size.height)
      ..close();
    canvas.drawPath(
      mound2,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomRight,
          colors: <Color>[
            const Color(0xFF83A466).withValues(alpha: 0.72),
            const Color(0xFF567D4F).withValues(alpha: 0.72),
          ],
        ).createShader(bgRect),
    );

    // Delicate overlapping ridge curve.
    final ridge = Path()
      ..moveTo(size.width * 0.54, size.height)
      ..quadraticBezierTo(
        size.width * 0.78,
        size.height * 0.74,
        size.width,
        size.height * 0.70,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
      ridge,
      Paint()..color = const Color(0xFF7A9C61).withValues(alpha: 0.36),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ReceiptIllustrationPainter extends CustomPainter {
  const _ReceiptIllustrationPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    Offset p(double x, double y) => Offset(w * x, h * y);

    // 1. Curled underside fold on the top-right (drawn behind front ribbon).
    final foldPath = Path()
      ..moveTo(w * 0.66, h * 0.14)
      ..cubicTo(w * 0.80, h * 0.08, w * 0.92, h * 0.13, w * 0.96, h * 0.29)
      ..lineTo(w * 0.72, h * 0.26)
      ..cubicTo(w * 0.70, h * 0.20, w * 0.68, h * 0.17, w * 0.66, h * 0.14)
      ..close();

    canvas.drawPath(
      foldPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFF284D30),
            Color(0xFF4D774A),
            Color(0xFF8BB272),
          ],
          stops: <double>[0.0, 0.55, 1.0],
        ).createShader(Rect.fromLTWH(w * 0.64, h * 0.08, w * 0.34, h * 0.24)),
    );

    // 2. Smooth S-curved front receipt ribbon matching curled roll perspective.
    final sheetPath = Path()
      ..moveTo(w * 0.33, h * 0.05)
      ..quadraticBezierTo(w * 0.60, h * 0.06, w * 0.82, h * 0.13)
      ..cubicTo(w * 0.71, h * 0.24, w * 0.64, h * 0.52, w * 0.58, h * 0.96)
      ..quadraticBezierTo(w * 0.29, h * 0.92, w * 0.02, h * 0.84)
      ..cubicTo(w * 0.08, h * 0.50, w * 0.17, h * 0.18, w * 0.33, h * 0.05)
      ..close();

    // Soft diffused drop shadow behind the curved sheet.
    canvas.drawPath(
      sheetPath.shift(Offset(w * 0.03, h * 0.05)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );

    canvas.drawPath(
      sheetPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(0xFFFBFEF6),
            Color(0xFFF3F7EA),
            Color(0xFFE7EED8),
          ],
          stops: <double>[0.0, 0.45, 1.0],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );

    // 3. Four perspective-tilted sage-grey rounded receipt bars.
    final barPaint = Paint()
      ..color = const Color(0xFF83A479)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = h * 0.031;

    final barLightPaint = Paint()
      ..color = const Color(0xFFB5CCA4)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = h * 0.030;

    canvas.drawLine(p(0.32, 0.17), p(0.66, 0.22), barPaint);
    canvas.drawLine(p(0.28, 0.26), p(0.62, 0.31), barPaint);
    canvas.drawLine(p(0.25, 0.35), p(0.59, 0.40), barPaint);
    canvas.drawLine(p(0.21, 0.44), p(0.45, 0.47), barPaint);
    canvas.drawLine(p(0.50, 0.48), p(0.57, 0.49), barLightPaint);

    // 4. Perspective-tilted crisp dark-forest QR code centered near the bottom.
    canvas.save();
    canvas.translate(w * 0.34, h * 0.69);
    canvas.rotate(0.14);
    final qrSize = w * 0.31;
    final cell = qrSize / 9;
    final origin = Offset(-qrSize / 2, -qrSize / 2);
    final qrDark = Paint()..color = const Color(0xFF1F472B);

    void drawFinder(double col, double row) {
      final ox = origin.dx + col * cell;
      final oy = origin.dy + row * cell;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(ox, oy, cell * 2.8, cell * 2.8),
          Radius.circular(cell * 0.22),
        ),
        Paint()
          ..color = const Color(0xFF1F472B)
          ..style = PaintingStyle.stroke
          ..strokeWidth = cell * 0.56,
      );
      canvas.drawRect(
        Rect.fromLTWH(
          ox + cell * 0.85,
          oy + cell * 0.85,
          cell * 1.10,
          cell * 1.10,
        ),
        qrDark,
      );
    }

    drawFinder(0, 0);
    drawFinder(6.2, 0);
    drawFinder(0, 6.2);

    // Realistic crisp QR center matrix modules.
    const modules = <(int, int)>[
      (4, 0), (4, 2), (5, 1), (5, 2),
      (0, 4), (1, 4), (3, 4), (4, 4), (5, 4), (7, 4), (8, 4),
      (2, 5), (3, 5), (5, 5), (6, 5), (8, 5),
      (4, 6), (5, 6), (7, 6),
      (4, 7), (6, 7), (7, 7), (8, 7),
      (4, 8), (5, 8), (8, 8),
    ];
    for (final (c, r) in modules) {
      canvas.drawRect(
        Rect.fromLTWH(
          origin.dx + c * cell,
          origin.dy + r * cell,
          cell * 0.86,
          cell * 0.86,
        ),
        qrDark,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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
              foregroundColor: AppColors.primary,
              backgroundColor: AppColors.cream,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTokens.radiusPill),
              ),
            ),
            onPressed: onBackupNow,
            child: Text(context.l10n.homeBackupNow),
          ),
        ],
      ),
    );
  }
}

class _QuickActionTile extends StatefulWidget {
  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  State<_QuickActionTile> createState() => _QuickActionTileState();
}

class _QuickActionTileState extends State<_QuickActionTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _pressed ? 0.94 : 1.0,
      duration: AppTokens.motionFast,
      curve: Curves.easeOut,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: AppTokens.minTouchTarget,
          minHeight: 82,
        ),
        child: Material(
          color: AppColors.surfaceMuted,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.radiusLg),
            side: const BorderSide(
              color: AppColors.borderSubtle,
              width: AppTokens.borderWidth,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            onHighlightChanged: (bool highlighted) {
              if (_pressed != highlighted) {
                setState(() => _pressed = highlighted);
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.spaceXs,
                vertical: AppTokens.spaceMd,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(widget.icon, size: 24, color: AppColors.primary),
                  const SizedBox(height: AppTokens.spaceSm),
                  Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: AppColors.primary,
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

class _HomeBottomNav extends StatelessWidget {
  const _HomeBottomNav({
    required this.onBilling,
    required this.onProducts,
    required this.onKhata,
    required this.onMore,
  });

  final VoidCallback onBilling;
  final VoidCallback onProducts;
  final VoidCallback onKhata;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          top: BorderSide(
            color: AppColors.borderSubtle,
            width: AppTokens.borderWidth,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              _BottomNavItem(
                icon: Icons.home_rounded,
                label: 'Home',
                active: true,
                onTap: () {},
              ),
              _BottomNavItem(
                icon: Icons.receipt_long_outlined,
                label: 'Billing',
                onTap: onBilling,
              ),
              _BottomNavItem(
                icon: Icons.inventory_2_outlined,
                label: 'Products',
                onTap: onProducts,
              ),
              _BottomNavItem(
                icon: Icons.groups_outlined,
                label: 'Khata',
                onTap: onKhata,
              ),
              _BottomNavItem(
                icon: Icons.grid_view_outlined,
                label: 'More',
                onTap: onMore,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomNavItem extends StatelessWidget {
  const _BottomNavItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final iconColor = active ? AppColors.primary : AppColors.inactiveNavIcon;
    final labelColor = active ? AppColors.primary : AppColors.textSecondary;

    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppTokens.minTouchTarget,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 22, color: iconColor),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: labelColor,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
