// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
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

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: const Border(),
        titleSpacing: 0,
        title: Text(
          context.l10n.navKhataTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.primary,
            fontSize: 20,
          ),
        ),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('khata_aging_btn'),
            tooltip: 'Aging & Risk',
            constraints: const BoxConstraints(
              minWidth: AppTokens.minTouchTarget,
              minHeight: AppTokens.minTouchTarget,
            ),
            icon: const Icon(
              Icons.analytics_outlined,
              color: AppColors.primary,
              size: 22,
            ),
            onPressed: () => unawaited(AppRouter.goToKhataAging(context)),
          ),
          IconButton(
            key: const ValueKey<String>('khata_voice_lookup_btn'),
            tooltip: 'Voice Khata Lookup',
            constraints: const BoxConstraints(
              minWidth: AppTokens.minTouchTarget,
              minHeight: AppTokens.minTouchTarget,
            ),
            icon: const Icon(
              Icons.mic_none_rounded,
              color: AppColors.primary,
              size: 23,
            ),
            onPressed: () => unawaited(showKhataVoiceSheet(context)),
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppTokens.spaceSm),
            child: Center(
              child: FilledButton(
                key: const ValueKey<String>('khata_add_customer_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.textOnAccent,
                  minimumSize: const Size(
                    AppTokens.minTouchTarget,
                    40,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  ),
                ),
                onPressed: () => unawaited(_openNewCustomerDialog()),
                child: Text(
                  context.l10n.navAddCustomerBtn,
                  style: textTheme.labelLarge?.copyWith(
                    color: AppColors.textOnAccent,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.screenMargin,
                AppTokens.spaceSm,
                AppTokens.screenMargin,
                AppTokens.spaceMd,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _ReceivablesHeroCard(
                    label: context.l10n.navTotalReceivables,
                    amount: PaiseFormatter.format(totalReceivablesPaise),
                    subtitle:
                        '$owingCount customer${owingCount == 1 ? '' : 's'} with balance > ₹0',
                  ),
                  const SizedBox(height: AppTokens.spaceMd),
                  TextField(
                    key: const ValueKey<String>('khata_search_input'),
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Search customer name or phone',
                      filled: true,
                      fillColor: AppColors.surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppTokens.spaceMd,
                        vertical: 13,
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        color: AppColors.primary,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                        borderSide:
                            const BorderSide(color: AppColors.borderSubtle),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                        borderSide:
                            const BorderSide(color: AppColors.borderSubtle),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                        borderSide: const BorderSide(
                          color: AppColors.secondary,
                          width: 1.6,
                        ),
                      ),
                      suffixIcon: _searchQuery.isEmpty
                          ? null
                          : IconButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _searchQuery = '';
                                });
                              },
                              icon: const Icon(
                                Icons.close_rounded,
                                color: AppColors.textSecondary,
                              ),
                            ),
                    ),
                    onChanged: (String value) {
                      setState(() {
                        _searchQuery = value.trim().toLowerCase();
                      });
                    },
                  ),
                  const SizedBox(height: AppTokens.spaceMd),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _SortPill(
                          key: const ValueKey<String>('khata_sort_due_chip'),
                          label: 'Highest Due',
                          icon: Icons.check_rounded,
                          selected: _sortByHighestDue,
                          onTap: () => setState(() => _sortByHighestDue = true),
                        ),
                      ),
                      const SizedBox(width: AppTokens.spaceSm),
                      Expanded(
                        child: _SortPill(
                          key: const ValueKey<String>('khata_sort_recent_chip'),
                          label: 'Recent',
                          icon: Icons.schedule_rounded,
                          selected: !_sortByHighestDue,
                          onTap: () =>
                              setState(() => _sortByHighestDue = false),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: customersAsync.isLoading && allCustomers.isEmpty
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary,
                      ),
                    )
                  : filtered.isEmpty
                      ? Center(
                          child: Padding(
                            padding:
                                const EdgeInsets.all(AppTokens.screenMargin),
                            child: Container(
                              padding: const EdgeInsets.all(AppTokens.spaceLg),
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius:
                                    BorderRadius.circular(AppTokens.radiusLg),
                                border:
                                    Border.all(color: AppColors.borderSubtle),
                              ),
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
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(
                            AppTokens.screenMargin,
                            0,
                            AppTokens.screenMargin,
                            AppTokens.spaceXl,
                          ),
                          itemCount: filtered.length,
                          separatorBuilder: (BuildContext _, int _) =>
                              const SizedBox(height: AppTokens.spaceSm + 2),
                          itemBuilder: (BuildContext context, int index) {
                            final summary = filtered[index];
                            return _CustomerCardTile(
                              summary: summary,
                              onTap: () => unawaited(
                                AppRouter.goToCustomerLedger(
                                  context,
                                  args: CustomerLedgerArgs(
                                    customerId: summary.id,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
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

class _ReceivablesHeroCard extends StatelessWidget {
  const _ReceivablesHeroCard({
    required this.label,
    required this.amount,
    required this.subtitle,
  });

  final String label;
  final String amount;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF1A3A24).withValues(alpha: 0.14),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: CustomPaint(
          painter: const _KhataHeroWavePainter(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
            child: Row(
              children: <Widget>[
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                  ),
                  child: const Icon(
                    Icons.toll_outlined,
                    color: AppColors.textOnAccent,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall?.copyWith(
                          color: const Color(0xFFF3F6EF),
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          amount,
                          key: const ValueKey<String>('khata_total_receivables'),
                          style: textTheme.headlineSmall?.copyWith(
                            color: AppColors.textOnAccent,
                            fontWeight: FontWeight.w700,
                            fontSize: 32,
                            letterSpacing: -0.7,
                            height: 1.12,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: const Color(0xFFD9E4D2),
                          fontWeight: FontWeight.w500,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                const SizedBox(
                  width: 72,
                  height: 76,
                  child: CustomPaint(painter: _KhataSlipIconPainter()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _KhataHeroWavePainter extends CustomPainter {
  const _KhataHeroWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;

    // Deep forest diagonal gradient matching Reports hero banner.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFF1A4326),
            Color(0xFF214E2E),
            Color(0xFF396D3E),
          ],
          stops: <double>[0.0, 0.56, 1.0],
        ).createShader(rect),
    );

    // Subtle upper-right glow behind the tilted Khata slip.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.82, -0.35),
          radius: 0.72,
          colors: <Color>[
            const Color(0xFF568B4E).withValues(alpha: 0.34),
            Colors.transparent,
          ],
        ).createShader(rect),
    );

    // Back wave: tall soft forest hill.
    final backWave = Path()
      ..moveTo(w * 0.52, h)
      ..cubicTo(w * 0.62, h * 0.52, w * 0.76, h * 0.42, w, h * 0.24)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      backWave,
      Paint()..color = const Color(0xFF3B6F3E).withValues(alpha: 0.85),
    );

    // Middle wave: bright leaf-sage ribbon sweeping upward.
    final midWave = Path()
      ..moveTo(w * 0.63, h)
      ..cubicTo(w * 0.72, h * 0.68, w * 0.86, h * 0.54, w, h * 0.48)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      midWave,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: <Color>[
            Color(0xFF6B9F4D),
            Color(0xFF83B462),
          ],
        ).createShader(Rect.fromLTWH(w * 0.63, h * 0.48, w * 0.37, h * 0.52)),
    );

    // Front corner wave: richer forest curve grounding bottom-right corner.
    final frontWave = Path()
      ..moveTo(w * 0.69, h)
      ..cubicTo(w * 0.77, h * 0.80, w * 0.89, h * 0.66, w, h * 0.62)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      frontWave,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: <Color>[
            Color(0xFF477E39),
            Color(0xFF5D9447),
          ],
        ).createShader(Rect.fromLTWH(w * 0.69, h * 0.62, w * 0.31, h * 0.38)),
    );
  }

  @override
  bool shouldRepaint(covariant _KhataHeroWavePainter oldDelegate) => false;
}

class _KhataSlipIconPainter extends CustomPainter {
  const _KhataSlipIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width * 0.52, size.height * 0.52);
    canvas.rotate(0.14);

    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: size.width * 0.68,
      height: size.height * 0.80,
    );
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(8));
    canvas.drawRRect(
      rrect.shift(const Offset(-2, 4)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.20)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawRRect(
      rrect,
      Paint()..color = const Color(0xFFF6FBE8),
    );
    final linePaint = Paint()
      ..color = const Color(0xFF2B5636)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.6;
    canvas.drawLine(
      Offset(rect.left + 8, rect.top + 14),
      Offset(rect.right - 10, rect.top + 14),
      linePaint,
    );
    canvas.drawLine(
      Offset(rect.left + 8, rect.top + 25),
      Offset(rect.right - 15, rect.top + 25),
      Paint()
        ..color = const Color(0xFF558355)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.2,
    );
    canvas.drawLine(
      Offset(rect.left + 8, rect.top + 36),
      Offset(rect.left + 26, rect.top + 36),
      Paint()
        ..color = const Color(0xFF8FB075)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.2,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _KhataSlipIconPainter oldDelegate) => false;
}

class _SortPill extends StatelessWidget {
  const _SortPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected ? AppColors.primary : AppColors.surface;
    final fg = selected ? AppColors.textOnAccent : AppColors.primary;
    final border = selected ? AppColors.primary : AppColors.borderSubtle;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        child: AnimatedContainer(
          duration: AppTokens.motionFast,
          curve: Curves.easeOut,
          constraints: const BoxConstraints(
            minHeight: AppTokens.minTouchTarget,
          ),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            border: Border.all(color: border),
          ),
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.spaceSm),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: 17, color: fg),
                const SizedBox(width: 6),
                Text(
                  label,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: fg,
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

class _CustomerCardTile extends StatelessWidget {
  const _CustomerCardTile({
    required this.summary,
    required this.onTap,
  });

  final CustomerSummary summary;
  final VoidCallback onTap;

  String _initial(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    return trimmed[0].toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final settled = summary.isSettled;
    final lastDate = summary.lastActivityAt != null &&
            summary.lastActivityAt!.length >= 10
        ? summary.lastActivityAt!.substring(0, 10)
        : null;

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
      child: InkWell(
        key: ValueKey<String>('khata_customer_tile_${summary.id}'),
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.spaceMd,
            vertical: AppTokens.spaceMd,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusLg),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: settled ? AppColors.surfaceMuted : AppColors.cream,
                ),
                child: Text(
                  _initial(summary.name),
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(width: AppTokens.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      summary.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 3),
                    if (settled)
                      Row(
                        children: <Widget>[
                          const Icon(
                            Icons.check_circle_outline_rounded,
                            size: 13,
                            color: AppColors.secondary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'Settled • Erasable',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      )
                    else
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              const Icon(
                                Icons.phone_outlined,
                                size: 12.5,
                                color: AppColors.textSecondary,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  summary.displaySubtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: AppColors.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (lastDate != null) ...<Widget>[
                            const SizedBox(height: 2),
                            Row(
                              children: <Widget>[
                                const Icon(
                                  Icons.calendar_today_outlined,
                                  size: 11.5,
                                  color: AppColors.textSecondary,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    'Last: $lastDate',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: AppColors.textSecondary,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: settled ? AppColors.successSoft : AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                ),
                child: Text(
                  PaiseFormatter.format(summary.balancePaise),
                  style: textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: settled ? AppColors.success : AppColors.danger,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 2),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
