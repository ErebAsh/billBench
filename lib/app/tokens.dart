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

  static const double borderWidth = 1.0;
}

/// High-contrast daylight palette tuned for bright and dim shop counters.
/// Uses strictly solid surfaces and retail semantic colors (no neon gradients).
abstract final class AppColors {
  static const Color surface = Color(0xFFFFFFFF);
  static const Color background = Color(0xFFF8FAFC);
  static const Color surfaceMuted = Color(0xFFF1F5F9);

  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF475569);
  static const Color textOnAccent = Color(0xFFFFFFFF);

  static const Color border = Color(0xFFCBD5E1);
  static const Color borderSubtle = Color(0xFFE2E8F0);

  static const Color primary = Color(0xFF047857);
  static const Color primarySoft = Color(0xFFECFDF5);
  static const Color primaryBorder = Color(0xFFA7F3D0);

  static const Color warning = Color(0xFFB45309);
  static const Color warningSoft = Color(0xFFFFFBEB);
  static const Color warningBorder = Color(0xFFFDE68A);

  static const Color danger = Color(0xFFB91C1C);
  static const Color dangerSoft = Color(0xFFFEF2F2);
  static const Color dangerBorder = Color(0xFFFECACA);
}
