// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/tokens.dart';
import 'package:flutter/material.dart';

/// Shared page scaffold with soft botanical header wave matching BillBench's
/// locked Forest Green + Sage + Cream Settings design system.
class SettingsWaveScaffold extends StatelessWidget {
  const SettingsWaveScaffold({
    required this.title,
    required this.body,
    this.subtitle,
    this.actions,
    this.bottomCta,
    this.floatingActionButton,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget body;
  final List<Widget>? actions;
  final Widget? bottomCta;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: AppColors.background,
      floatingActionButton: floatingActionButton,
      body: Stack(
        children: <Widget>[
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 200,
            child: IgnorePointer(
              child: CustomPaint(painter: SettingsHeaderWavePainter()),
            ),
          ),
          SafeArea(
            child: Column(
              children: <Widget>[
                SizedBox(
                  height: subtitle == null ? 58 : 64,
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
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 20,
                                  color: AppColors.primary,
                                  height: 1.12,
                                ),
                              ),
                              if (subtitle != null &&
                                  subtitle!.isNotEmpty) ...<Widget>[
                                const SizedBox(height: 1),
                                Text(
                                  subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: AppColors.textSecondary,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (actions != null) ...actions!,
                      ],
                    ),
                  ),
                ),
                Expanded(child: body),
                if (bottomCta != null)
                  Container(
                    padding: const EdgeInsets.fromLTRB(
                      AppTokens.screenMargin,
                      AppTokens.spaceSm,
                      AppTokens.screenMargin,
                      AppTokens.screenMargin,
                    ),
                    decoration: const BoxDecoration(
                      color: AppColors.background,
                      border: Border(
                        top: BorderSide(color: AppColors.borderSubtle),
                      ),
                    ),
                    child: bottomCta,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Clean rounded white card container used across Settings sub-pages.
class SettingsSurfaceCard extends StatelessWidget {
  const SettingsSurfaceCard({
    required this.child,
    this.padding,
    this.color = AppColors.surface,
    this.borderColor = AppColors.borderSubtle,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color color;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        side: BorderSide(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
  }
}

/// Soft cream rounded-square icon box consistent across all Settings rows.
class SettingsIconBox extends StatelessWidget {
  const SettingsIconBox({
    required this.icon,
    this.size = 42,
    this.backgroundColor = const Color(0xFFE5EDD9),
    this.iconColor = AppColors.primary,
    super.key,
  });

  final IconData icon;
  final double size;
  final Color backgroundColor;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: size * 0.52, color: iconColor),
    );
  }
}

/// Consistent section heading label above grouped Settings cards.
class SettingsSectionHeading extends StatelessWidget {
  const SettingsSectionHeading(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        left: AppTokens.spaceXs,
        bottom: AppTokens.spaceSm,
      ),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: AppColors.primary,
              letterSpacing: 0.1,
            ),
      ),
    );
  }
}

/// Soft sage rounded hero banner for Settings sub-pages.
class SettingsHeroBanner extends StatelessWidget {
  const SettingsHeroBanner({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;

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
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: AppColors.textOnAccent, size: 26),
          ),
          const SizedBox(width: AppTokens.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 17,
                        color: AppColors.primary,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.bodyText,
                        fontSize: 12.5,
                        height: 1.3,
                      ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: AppTokens.spaceSm),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Semantic alert/info banner used across Settings screens and forms.
class SettingsStatusBanner extends StatelessWidget {
  const SettingsStatusBanner({
    required this.message,
    this.icon,
    this.isError = false,
    this.isWarning = false,
    super.key,
  });

  final String message;
  final IconData? icon;
  final bool isError;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color border, Color fg, IconData defaultIcon) = isError
        ? (
            AppColors.dangerSoft,
            AppColors.dangerBorder,
            AppColors.danger,
            Icons.error_outline_rounded,
          )
        : isWarning
            ? (
                AppColors.warningSoft,
                AppColors.warningBorder,
                AppColors.warning,
                Icons.warning_amber_rounded,
              )
            : (
                const Color(0xFFEAF1DF),
                AppColors.primaryBorder,
                AppColors.primary,
                Icons.info_outline_rounded,
              );

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceMd,
        vertical: AppTokens.spaceSm + 4,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon ?? defaultIcon, size: 20, color: fg),
          const SizedBox(width: AppTokens.spaceSm + 2),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Polished rounded bottom-sheet layout for Settings modals & confirmations.
class SettingsSheetScaffold extends StatelessWidget {
  const SettingsSheetScaffold({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
    this.error,
    this.cancelLabel = 'Cancel',
    this.cancelKey,
    this.onCancel,
    this.confirmLabel,
    this.confirmKey,
    this.confirmIcon = Icons.check_rounded,
    this.onConfirm,
    this.confirmLoading = false,
    this.confirmDanger = false,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;
  final String? error;
  final String cancelLabel;
  final Key? cancelKey;
  final VoidCallback? onCancel;
  final String? confirmLabel;
  final Key? confirmKey;
  final IconData confirmIcon;
  final VoidCallback? onConfirm;
  final bool confirmLoading;
  final bool confirmDanger;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppTokens.spaceXl),
        ),
        child: Stack(
          children: <Widget>[
            const Positioned(
              top: 0,
              right: 0,
              width: 170,
              height: 100,
              child: IgnorePointer(
                child: CustomPaint(painter: SettingsCornerWavePainter()),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppTokens.screenMargin + 2,
                AppTokens.spaceSm + 2,
                AppTokens.screenMargin + 2,
                AppTokens.screenMargin + bottomInset,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppColors.border,
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusPill),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceLg),
                    Row(
                      children: <Widget>[
                        SettingsIconBox(
                          icon: icon,
                          size: 46,
                          backgroundColor: confirmDanger
                              ? AppColors.dangerSoft
                              : const Color(0xFFE5EDD9),
                          iconColor: confirmDanger
                              ? AppColors.danger
                              : AppColors.primary,
                        ),
                        const SizedBox(width: AppTokens.spaceMd + 2),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                title,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 19,
                                      color: AppColors.primary,
                                    ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                subtitle,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: AppColors.textSecondary,
                                      fontSize: 12.5,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.spaceLg),
                    child,
                    if (error != null) ...<Widget>[
                      const SizedBox(height: AppTokens.spaceMd),
                      SettingsStatusBanner(message: error!, isError: true),
                    ],
                    if (onCancel != null || onConfirm != null) ...<Widget>[
                      const SizedBox(height: AppTokens.spaceLg + 2),
                      Row(
                        children: <Widget>[
                          if (onCancel != null)
                            Expanded(
                              flex: 4,
                              child: OutlinedButton(
                                key: cancelKey,
                                onPressed: confirmLoading ? null : onCancel,
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 50),
                                  backgroundColor: AppColors.surface,
                                  foregroundColor: AppColors.primary,
                                  side:
                                      const BorderSide(color: AppColors.border),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppTokens.radiusMd,
                                    ),
                                  ),
                                  textStyle: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15,
                                  ),
                                ),
                                child: Text(cancelLabel),
                              ),
                            ),
                          if (onCancel != null && onConfirm != null)
                            const SizedBox(width: AppTokens.spaceMd),
                          if (onConfirm != null && confirmLabel != null)
                            Expanded(
                              flex: 5,
                              child: ElevatedButton.icon(
                                key: confirmKey,
                                onPressed: confirmLoading ? null : onConfirm,
                                style: ElevatedButton.styleFrom(
                                  minimumSize: const Size(0, 50),
                                  elevation: 0,
                                  backgroundColor: confirmDanger
                                      ? AppColors.danger
                                      : AppColors.primary,
                                  foregroundColor: AppColors.textOnAccent,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppTokens.radiusMd,
                                    ),
                                  ),
                                  textStyle: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15,
                                  ),
                                ),
                                icon: confirmLoading
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.2,
                                          color: AppColors.textOnAccent,
                                        ),
                                      )
                                    : Icon(confirmIcon, size: 19),
                                label: Text(confirmLabel!),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared soft sage top-right botanical wave header painter.
class SettingsHeaderWavePainter extends CustomPainter {
  const SettingsHeaderWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final wave = Path()
      ..moveTo(w * 0.44, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.72)
      ..quadraticBezierTo(w * 0.72, h * 0.42, w * 0.44, 0)
      ..close();
    canvas.drawPath(
      wave,
      Paint()..color = AppColors.cream.withValues(alpha: 0.68),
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
  bool shouldRepaint(covariant SettingsHeaderWavePainter oldDelegate) => false;
}

/// Shared soft sage corner wave painter for Settings bottom sheets.
class SettingsCornerWavePainter extends CustomPainter {
  const SettingsCornerWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(w * 0.18, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.92)
      ..quadraticBezierTo(w * 0.54, h * 0.45, w * 0.18, 0)
      ..close();
    canvas.drawPath(
      path,
      Paint()..color = AppColors.cream.withValues(alpha: 0.72),
    );
  }

  @override
  bool shouldRepaint(covariant SettingsCornerWavePainter oldDelegate) => false;
}
