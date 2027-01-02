// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Displays app version, AGPL-3.0 license & source URL, DPDP privacy notice,
/// and speech/UPI disclosures (`ADR-012`, `SECURITY.md §5`, Screen 12C).
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  static const String appVersionLabel = 'BillBench v1.0.0';
  static const String sourceRepositoryUrl = 'https://github.com/ErebAsh/BillBench';
  static const String licenseLabel = 'GNU AGPL-3.0-or-later';

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  bool _privacyExpanded = true;
  bool _complianceExpanded = false;

  Future<void> _copySourceUrl(BuildContext context) async {
    await Clipboard.setData(
      const ClipboardData(text: AboutScreen.sourceRepositoryUrl),
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(content: Text('Source repository URL copied.')),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final l10n = context.l10n;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: <Widget>[
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 200,
            child: IgnorePointer(
              child: CustomPaint(painter: _AboutHeaderWavePainter()),
            ),
          ),
          SafeArea(
            child: Column(
              children: <Widget>[
                // Top bar
                SizedBox(
                  height: 60,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.spaceXs,
                    ),
                    child: Row(
                      children: <Widget>[
                        IconButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          tooltip: 'Back',
                          constraints: const BoxConstraints(
                            minWidth: AppTokens.minTouchTarget,
                            minHeight: AppTokens.minTouchTarget,
                          ),
                          icon: const Icon(
                            Icons.arrow_back_rounded,
                            color: AppColors.primary,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: AppTokens.spaceXs),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                l10n.aboutTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 21,
                                  color: AppColors.primary,
                                  height: 1.1,
                                ),
                              ),
                              Text(
                                'About BillBench, privacy, licensing and legal information.',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.bodySmall?.copyWith(
                                  color: AppColors.textSecondary,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      AppTokens.screenMargin,
                      AppTokens.spaceSm,
                      AppTokens.screenMargin,
                      AppTokens.spaceXl,
                    ),
                    children: <Widget>[
                      // Brand Hero Banner
                      const _AboutHeroBanner(),
                      const SizedBox(height: AppTokens.spaceLg),
                      Padding(
                        padding: const EdgeInsets.only(
                          left: AppTokens.spaceXs,
                          bottom: AppTokens.spaceSm,
                        ),
                        child: Text(
                          'App Information',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 16.5,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      Material(
                        color: AppColors.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusLg),
                          side: const BorderSide(color: AppColors.borderSubtle),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: <Widget>[
                            InkWell(
                              onTap: () => unawaited(_copySourceUrl(context)),
                              child: Padding(
                                padding: const EdgeInsets.all(
                                  AppTokens.spaceMd + 2,
                                ),
                                child: Row(
                                  children: <Widget>[
                                    const _AboutIconBox(
                                      icon: Icons.code_rounded,
                                    ),
                                    const SizedBox(width: AppTokens.spaceMd),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Text(
                                            l10n.aboutSourceRepoLabel,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.primary,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          const SelectableText(
                                            AboutScreen.sourceRepositoryUrl,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w500,
                                              color: AppColors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      key: const ValueKey<String>(
                                        'about_copy_source_btn',
                                      ),
                                      tooltip: 'Copy repository link',
                                      constraints: const BoxConstraints(
                                        minWidth: AppTokens.minTouchTarget,
                                        minHeight: AppTokens.minTouchTarget,
                                      ),
                                      onPressed: () =>
                                          unawaited(_copySourceUrl(context)),
                                      icon: const Icon(
                                        Icons.open_in_new_rounded,
                                        size: 20,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const Divider(height: 1),
                            InkWell(
                              key: const ValueKey<String>(
                                'about_license_tile',
                              ),
                              onTap: () => showLicensePage(
                                context: context,
                                applicationName: 'BillBench',
                                applicationVersion: 'v1.0.0',
                                applicationLegalese:
                                    '${AboutScreen.licenseLabel}\n${AboutScreen.sourceRepositoryUrl}',
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(
                                  AppTokens.spaceMd + 2,
                                ),
                                child: Row(
                                  children: <Widget>[
                                    const _AboutIconBox(
                                      icon: Icons.balance_rounded,
                                    ),
                                    const SizedBox(width: AppTokens.spaceMd),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Text(
                                            l10n.aboutLicenseLabel,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.primary,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          const Text(
                                            AboutScreen.licenseLabel,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w500,
                                              color: AppColors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.chevron_right_rounded,
                                      size: 22,
                                      color: AppColors.primary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceMd + 2),
                      // Privacy & DPDP Notice (expanded by default)
                      _ExpandableNoticeCard(
                        icon: Icons.verified_user_outlined,
                        title: l10n.aboutPrivacyTitle,
                        expanded: _privacyExpanded,
                        onToggle: () => setState(
                          () => _privacyExpanded = !_privacyExpanded,
                        ),
                        bullets: const <String>[
                          '100% local on-device SQLite storage; zero remote cloud servers, ads, or user accounts.',
                          'Zero voice audio recordings saved to disk during push-to-talk billing.',
                          SpeechRecognizerService.defaultOnlineFallbackNotice,
                          'Data minimization & erasure: Customer phone numbers remain optional and personal records can be erased permanently once Khata dues are settled to ₹0.',
                        ],
                      ),
                      const SizedBox(height: AppTokens.spaceMd + 2),
                      // Payments, Labels & Open-Source Notice (collapsible)
                      _ExpandableNoticeCard(
                        icon: Icons.gavel_rounded,
                        title: l10n.aboutComplianceTitle,
                        subtitle:
                            'UPI, printing, legal metrology / FSSAI and open-source details.',
                        expanded: _complianceExpanded,
                        onToggle: () => setState(
                          () => _complianceExpanded = !_complianceExpanded,
                        ),
                        bullets: const <String>[
                          'BillBench generates standard NPCI UPI Intent links/QRs and requires manual shopkeeper confirmation. It never holds funds, settles payments, or calculates loan interest.',
                          'Shops printing pre-packed weight labels remain responsible for verifying local Legal Metrology / FSSAI packaging rules.',
                          'Free & Open Source software released under GNU AGPL-3.0-or-later. Customer receipts display BillBench branding without license badges.',
                        ],
                      ),
                      const SizedBox(height: AppTokens.spaceMd + 2),
                      // Built with Open Source footer banner
                      _OpenSourceFooterCard(
                        onCopyLink: () => unawaited(_copySourceUrl(context)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutHeroBanner extends StatelessWidget {
  const _AboutHeroBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd + 4),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF1DF),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.primaryBorder),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  Color(0xFF4C7740),
                  Color(0xFF253E2F),
                ],
              ),
            ),
            child: const Icon(
              Icons.storefront_rounded,
              color: AppColors.textOnAccent,
              size: 28,
            ),
          ),
          const SizedBox(width: AppTokens.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  AboutScreen.appVersionLabel,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 19,
                        color: AppColors.primary,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Offline voice, barcode & khata counter app for small shops.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.bodyText,
                        fontSize: 12.5,
                        height: 1.3,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.spaceXs),
          const SizedBox(
            width: 72,
            height: 62,
            child: CustomPaint(painter: _AboutStoreShieldPainter()),
          ),
        ],
      ),
    );
  }
}

class _AboutIconBox extends StatelessWidget {
  const _AboutIconBox({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: const Color(0xFFE5EDD9),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 22, color: AppColors.primary),
    );
  }
}

class _ExpandableNoticeCard extends StatelessWidget {
  const _ExpandableNoticeCard({
    required this.icon,
    required this.title,
    required this.expanded,
    required this.onToggle,
    required this.bullets,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool expanded;
  final VoidCallback onToggle;
  final List<String> bullets;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        side: const BorderSide(color: AppColors.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.all(AppTokens.spaceMd + 2),
              child: Row(
                children: <Widget>[
                  _AboutIconBox(icon: icon),
                  const SizedBox(width: AppTokens.spaceMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          title,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 15.5,
                            color: AppColors.primary,
                          ),
                        ),
                        if (subtitle != null && !expanded) ...<Widget>[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 12.5,
                              height: 1.25,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceXs),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0.0,
                    duration: AppTokens.motionFast,
                    child: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: AppColors.primary,
                      size: 24,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            firstChild: const SizedBox.shrink(),
            secondChild: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.spaceMd + 2,
                0,
                AppTokens.spaceMd + 2,
                AppTokens.spaceMd + 2,
              ),
              child: Container(
                padding: const EdgeInsets.all(AppTokens.spaceMd + 2),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: List<Widget>.generate(bullets.length, (int idx) {
                    final isLast = idx == bullets.length - 1;
                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: isLast ? 0 : AppTokens.spaceSm + 2,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: Icon(
                              Icons.circle,
                              size: 6,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(width: AppTokens.spaceSm + 2),
                          Expanded(
                            child: Text(
                              bullets[idx],
                              style: textTheme.bodySmall?.copyWith(
                                color: AppColors.bodyText,
                                fontSize: 12.5,
                                height: 1.45,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
              ),
            ),
            crossFadeState: expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: AppTokens.motionMedium,
          ),
        ],
      ),
    );
  }
}

class _OpenSourceFooterCard extends StatelessWidget {
  const _OpenSourceFooterCard({required this.onCopyLink});

  final VoidCallback onCopyLink;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd + 2),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF1DF),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.primaryBorder),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(
              Icons.code_rounded,
              color: AppColors.textOnAccent,
              size: 23,
            ),
          ),
          const SizedBox(width: AppTokens.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Built with Open Source',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Free & open source software under GNU AGPL-3.0-or-later.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.bodyText,
                        fontSize: 11.5,
                        height: 1.25,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.spaceSm),
          ElevatedButton.icon(
            onPressed: onCopyLink,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, AppTokens.minTouchTarget),
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.textOnAccent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            icon: const Icon(Icons.open_in_new_rounded, size: 15),
            label: const Text('Copy Link'),
          ),
        ],
      ),
    );
  }
}

class _AboutHeaderWavePainter extends CustomPainter {
  const _AboutHeaderWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final wave = Path()
      ..moveTo(w * 0.45, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.72)
      ..quadraticBezierTo(w * 0.72, h * 0.4, w * 0.45, 0)
      ..close();
    canvas.drawPath(
      wave,
      Paint()..color = AppColors.cream.withValues(alpha: 0.7),
    );
    final inner = Path()
      ..moveTo(w * 0.68, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.48)
      ..quadraticBezierTo(w * 0.82, h * 0.28, w * 0.68, 0)
      ..close();
    canvas.drawPath(
      inner,
      Paint()..color = AppColors.accent.withValues(alpha: 0.26),
    );
  }

  @override
  bool shouldRepaint(covariant _AboutHeaderWavePainter oldDelegate) => false;
}

class _AboutStoreShieldPainter extends CustomPainter {
  const _AboutStoreShieldPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // Storefront scaled cleanly to 72x62 box.
    final wall = RRect.fromRectAndRadius(
      const Rect.fromLTWH(7, 23, 47, 33),
      const Radius.circular(5),
    );
    canvas.drawRRect(wall, Paint()..color = const Color(0xFFDEE5C9));
    canvas.drawRRect(
      wall,
      Paint()
        ..color = const Color(0xFF3F6A3C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(15, 34, 13, 22),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFF2E5132),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(33, 34, 15, 13),
        const Radius.circular(2),
      ),
      Paint()..color = AppColors.surface,
    );

    // Striped awning.
    const left = 4.0;
    const width = 53.0;
    final sw = width / 5;
    for (var i = 0; i < 5; i++) {
      final p = Path()
        ..moveTo(left + i * sw + (i == 0 ? 4 : 0), 8)
        ..lineTo(left + (i + 1) * sw - (i == 4 ? 4 : 0), 8)
        ..lineTo(left + (i + 1) * sw, 21)
        ..arcToPoint(
          Offset(left + i * sw, 21),
          radius: const Radius.circular(6),
        )
        ..close();
      canvas.drawPath(
        p,
        Paint()
          ..color = i.isEven
              ? const Color(0xFF2E5132)
              : const Color(0xFFF3F6EC),
      );
    }

    // Shield badge.
    const cx = 56.0;
    const cy = 46.0;
    final shield = Path()
      ..moveTo(cx, cy - 13)
      ..lineTo(cx + 11, cy - 8)
      ..lineTo(cx + 10, cy + 2)
      ..quadraticBezierTo(cx + 9, cy + 9, cx, cy + 14)
      ..quadraticBezierTo(cx - 9, cy + 9, cx - 10, cy + 2)
      ..lineTo(cx - 11, cy - 8)
      ..close();
    canvas.drawPath(shield, Paint()..color = const Color(0xFF2E5132));
    canvas.drawPath(
      shield,
      Paint()
        ..color = AppColors.surface
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.1,
    );
    final check = Path()
      ..moveTo(cx - 4.5, cy + 1)
      ..lineTo(cx - 1, cy + 4.2)
      ..lineTo(cx + 5, cy - 3);
    canvas.drawPath(
      check,
      Paint()
        ..color = AppColors.surface
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _AboutStoreShieldPainter oldDelegate) => false;
}
