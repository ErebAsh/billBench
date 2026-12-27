// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:flutter/material.dart';

/// High-contrast daylight theme for outdoor / bright-counter visibility.
class AppHighContrastTheme {
  const AppHighContrastTheme._();

  static const double minTouchTarget = 48.0;

  static ThemeData build() {
    const scheme = ColorScheme.light(
      primary: Color(0xFF0F766E),
      onPrimary: Colors.white,
      secondary: Color(0xFFD97706),
      onSecondary: Colors.black,
      surface: Colors.white,
      onSurface: Colors.black,
      error: Color(0xFFB91C1C),
      onError: Colors.white,
    );

    const minSize = Size(minTouchTarget, minTouchTarget);
    const borderSide = BorderSide(color: Colors.black, width: 2.0);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.white,
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: minSize,
          side: borderSide,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: minSize,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: minSize,
          side: borderSide,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: minSize,
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(borderSide: borderSide),
        enabledBorder: OutlineInputBorder(borderSide: borderSide),
      ),
    );
  }
}
