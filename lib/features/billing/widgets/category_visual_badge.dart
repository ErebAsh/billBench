// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:flutter/material.dart';

/// Semantic retail category used for picture-driven Icon Mode tiles (`F19`).
enum ProductVisualCategory {
  grains(
    assetPath: 'assets/icons/categories/grains.svg',
    icon: Icons.rice_bowl_rounded,
    background: Color(0xFFFEF3C7),
    foreground: Color(0xFFB45309),
    filterLabelEn: 'Grains',
    filterLabelHi: 'अनाज',
  ),
  sugarSalt(
    assetPath: 'assets/icons/categories/sugar_salt.svg',
    icon: Icons.grain_rounded,
    background: Color(0xFFE0F2FE),
    foreground: Color(0xFF0369A1),
    filterLabelEn: 'Salt & Sugar',
    filterLabelHi: 'नमक/चीनी',
  ),
  oilGhee(
    assetPath: 'assets/icons/categories/oil_ghee.svg',
    icon: Icons.water_drop_rounded,
    background: Color(0xFFFEF9C3),
    foreground: Color(0xFFA16207),
    filterLabelEn: 'Oil & Ghee',
    filterLabelHi: 'तेल/घी',
  ),
  dairy(
    assetPath: 'assets/icons/categories/dairy.svg',
    icon: Icons.local_drink_rounded,
    background: AppColors.primarySoft,
    foreground: AppColors.primary,
    filterLabelEn: 'Dairy',
    filterLabelHi: 'डेयरी',
  ),
  spices(
    assetPath: 'assets/icons/categories/spices.svg',
    icon: Icons.eco_rounded,
    background: AppColors.dangerSoft,
    foreground: AppColors.danger,
    filterLabelEn: 'Spices',
    filterLabelHi: 'मसाले',
  ),
  snacks(
    assetPath: 'assets/icons/categories/snacks.svg',
    icon: Icons.cookie_rounded,
    background: Color(0xFFF3E8FF),
    foreground: Color(0xFF7E22CE),
    filterLabelEn: 'Snacks',
    filterLabelHi: 'नाश्ता',
  ),
  cleaners(
    assetPath: 'assets/icons/categories/cleaners.svg',
    icon: Icons.cleaning_services_rounded,
    background: Color(0xFFE0E7FF),
    foreground: Color(0xFF4338CA),
    filterLabelEn: 'Home Care',
    filterLabelHi: 'सफाई',
  ),
  general(
    assetPath: 'assets/icons/categories/general.svg',
    icon: Icons.shopping_basket_rounded,
    background: AppColors.surfaceMuted,
    foreground: AppColors.textPrimary,
    filterLabelEn: 'Other',
    filterLabelHi: 'अन्य',
  );

  const ProductVisualCategory({
    required this.assetPath,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.filterLabelEn,
    required this.filterLabelHi,
  });

  final String assetPath;
  final IconData icon;
  final Color background;
  final Color foreground;
  final String filterLabelEn;
  final String filterLabelHi;

  String labelForLanguage(String languageCode) =>
      languageCode == 'hi' ? filterLabelHi : filterLabelEn;
}

/// Offline keyword + unit resolver mapping products to visual category badges (`F19`).
abstract final class CategoryVisualResolver {
  static ProductVisualCategory resolve(ProductRow product) {
    final text = '${product.name} ${product.localName ?? ''}'.toLowerCase();

    if (_matchesAny(text, const <String>[
      'atta',
      'flour',
      'rice',
      'chawal',
      'dal',
      'wheat',
      'gehu',
      'besan',
      'suji',
      'maida',
      'poha',
      'दाल',
      'आटा',
      'चावल',
    ])) {
      return ProductVisualCategory.grains;
    }
    if (_matchesAny(text, const <String>[
      'sugar',
      'cheeni',
      'chini',
      'salt',
      'namak',
      'jaggery',
      'gud',
      'चीनी',
      'नमक',
    ])) {
      return ProductVisualCategory.sugarSalt;
    }
    if (_matchesAny(text, const <String>[
      'oil',
      'tel',
      'ghee',
      'mustard',
      'refined',
      'तेल',
      'घी',
    ])) {
      return ProductVisualCategory.oilGhee;
    }
    if (_matchesAny(text, const <String>[
      'milk',
      'doodh',
      'curd',
      'dahi',
      'paneer',
      'butter',
      'दूध',
      'दही',
      'पनीर',
    ])) {
      return ProductVisualCategory.dairy;
    }
    if (_matchesAny(text, const <String>[
      'masala',
      'haldi',
      'turmeric',
      'mirch',
      'chilli',
      'jeera',
      'cumin',
      'dhaniya',
      'spice',
      'हल्दी',
      'मिर्च',
      'मसाला',
    ])) {
      return ProductVisualCategory.spices;
    }
    if (_matchesAny(text, const <String>[
      'tea',
      'chai',
      'coffee',
      'biscuit',
      'snack',
      'chips',
      'namkeen',
      'maggi',
      'noodle',
      'चाय',
      'बिस्कुट',
    ])) {
      return ProductVisualCategory.snacks;
    }
    if (_matchesAny(text, const <String>[
      'soap',
      'sabun',
      'detergent',
      'surf',
      'shampoo',
      'paste',
      'cleaner',
      'साबुन',
    ])) {
      return ProductVisualCategory.cleaners;
    }

    final unit = ProductUnit.fromDbValue(product.unit);
    return switch (unit) {
      ProductUnit.litre => ProductVisualCategory.oilGhee,
      ProductUnit.kg => ProductVisualCategory.grains,
      ProductUnit.piece => ProductVisualCategory.general,
    };
  }

  static bool _matchesAny(String haystack, List<String> keywords) {
    for (final k in keywords) {
      if (haystack.contains(k)) return true;
    }
    return false;
  }
}

/// High-contrast square visual badge showing product photo thumbnail if stored
/// cleanly on disk, otherwise rendering its semantic offline category icon.
class CategoryVisualBadge extends StatelessWidget {
  const CategoryVisualBadge({
    required this.product,
    this.size = 56,
    super.key,
  });

  final ProductRow product;
  final double size;

  @override
  Widget build(BuildContext context) {
    final category = CategoryVisualResolver.resolve(product);
    final imagePath = product.imagePath;
    final hasFile = imagePath != null &&
        imagePath.trim().isNotEmpty &&
        File(imagePath).existsSync();

    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: category.background,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: hasFile
          ? Image.file(
              File(imagePath),
              fit: BoxFit.cover,
              errorBuilder: (BuildContext _, Object _, StackTrace? _) =>
                  Icon(category.icon, color: category.foreground, size: size * 0.56),
            )
          : Center(
              child: Icon(
                category.icon,
                color: category.foreground,
                size: size * 0.56,
              ),
            ),
    );
  }
}
