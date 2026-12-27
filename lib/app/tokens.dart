// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:flutter/material.dart';

/// Ergonomic layout, spacing, and touch-target constants for shop-counter UI.
abstract final class AppTokens {
  /// Minimum interactive hit box across all controls (48 dp).
  static const double minTouchTarget = 48.0;

  /// Height for bottom checkout / save call-to-action bars.
  static const double primaryCtaHeight = 56.0;

  /// Height for oversized launchpad tiles on Home and Icon Mode.
  static const double largeTileHeight = 64.0;

  /// Standard outer margin on 360 x 800 dp phone viewports.
  static const double screenMargin = 16.0;

  /// Standard spacing between sibling cards.
  static const double cardGap = 12.0;

  static const double spaceXs = 4.0;
  static const double spaceSm = 8.0;
  static const double spaceMd = 12.0;
  static const double spaceLg = 16.0;
  static const double spaceXl = 24.0;

  static const double radiusSm = 8.0;
  static const double radiusMd = 12.0;
  static const double radiusLg = 16.0;
  static const double radiusPill = 999.0;

  static const double borderWidth = 1.0;

  static const Duration motionFast = Duration(milliseconds: 120);
  static const Duration motionMedium = Duration(milliseconds: 220);
}

/// Locked Forest Green + Sage + Cream daylight design system for BillBench.
/// Preserves existing token names so every screen inherits the palette cleanly.
abstract final class AppColors {
  static const Color surface = Color(0xFFFFFFFF);
  static const Color background = Color(0xFFF7F9F4);
  static const Color surfaceMuted = Color(0xFFEDF1E7);

  static const Color textPrimary = Color(0xFF253E2F);
  static const Color bodyText = Color(0xFF26332B);
  static const Color textSecondary = Color(0xFF647067);
  static const Color textOnAccent = Color(0xFFFFFFFF);
  static const Color inactiveNavIcon = Color(0xFF7C877F);

  static const Color border = Color(0xFFB8C4B2);
  static const Color inputBorder = Color(0xFFB8C4B2);
  static const Color borderSubtle = Color(0xFFE5EAE2);

  // Core brand tokens
  static const Color primary = Color(0xFF253E2F);
  static const Color secondary = Color(0xFF527354);
  static const Color accent = Color(0xFF9EB47F);
  static const Color cream = Color(0xFFDEE5C9);
  static const Color primarySoft = Color(0xFFDEE5C9);
  static const Color primaryBorder = Color(0xFFB8C9A3);

  // Semantic feedback tokens
  static const Color success = Color(0xFF166534);
  static const Color successSoft = Color(0xFFDCFCE7);
  static const Color successBorder = Color(0xFFA7F3C0);

  static const Color warning = Color(0xFF92400E);
  static const Color warningSoft = Color(0xFFFEF3C7);
  static const Color warningBorder = Color(0xFFFCD34D);

  static const Color danger = Color(0xFF991B1B);
  static const Color dangerSoft = Color(0xFFFEE2E2);
  static const Color dangerBorder = Color(0xFFFCA5A5);

  static const Color info = Color(0xFF1E40AF);
  static const Color infoSoft = Color(0xFFDBEAFE);
  static const Color infoBorder = Color(0xFF93C5FD);
}
