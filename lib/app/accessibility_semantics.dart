// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Strict WCAG 2.1 Level AAA (`>= 7:1` normal text contrast) solid daylight palette
/// calibrated for shopkeepers with low vision, bright sunlight, or high-glare counters (`Phase 145`).
abstract final class WcagAaaColors {
  static const double minAaaNormalContrast = 7.0;
  static const double minAaaLargeContrast = 4.5;

  static const Color surface = Color(0xFFFFFFFF);
  static const Color background = Color(0xFFF8FAFC);
  static const Color surfaceMuted = Color(0xFFE2E8F0);

  /// Pure black primary ink (`21.0:1` on [surface], `> 19:1` on [background]).
  static const Color textPrimary = Color(0xFF000000);

  /// Slate-900 ink (`14.6:1` on [surface], `> 13:1` on [background]).
  static const Color textSecondary = Color(0xFF0F172A);
  static const Color textOnAccent = Color(0xFFFFFFFF);

  /// High-contrast solid outline border (`> 10:1` luminance edge).
  static const Color border = Color(0xFF0F172A);
  static const Color borderSubtle = Color(0xFF334155);

  /// Emerald-950/900 primary accent (`>= 9.8:1` white-on-primary & primary-on-white).
  static const Color primary = Color(0xFF064E3B);
  static const Color primarySoft = Color(0xFFD1FAE5);
  static const Color primaryInkOnSoft = Color(0xFF022C22);

  /// Deep amber-brown warning accent (`>= 9.2:1` with white or on white).
  static const Color warning = Color(0xFF78350F);
  static const Color warningSoft = Color(0xFFFEF3C7);

  /// Deep crimson error accent (`>= 9.9:1` white-on-danger & danger-on-white).
  static const Color danger = Color(0xFF7F1D1D);
  static const Color dangerSoft = Color(0xFFFEE2E2);

  /// Deep indigo/navy secondary informational accent (`>= 10.3:1`).
  static const Color info = Color(0xFF1E3A8A);
  static const Color infoSoft = Color(0xFFDBEAFE);

  /// Solid `2.5 dp` keyboard / switch-control focus ring ink.
  static const Color focusRing = Color(0xFF000000);
}

/// Pair of foreground and background colors audited against WCAG AAA thresholds (`Phase 145`).
class ContrastColorPair {
  const ContrastColorPair({
    required this.name,
    required this.foreground,
    required this.background,
    required this.ratio,
    required this.passesAaaNormal,
    required this.passesAaaLarge,
  });

  final String name;
  final Color foreground;
  final Color background;
  final double ratio;
  final bool passesAaaNormal;
  final bool passesAaaLarge;
}

/// Summary of checking all token pairs in a palette or `ColorScheme` (`Phase 145`).
class ContrastAuditReport {
  const ContrastAuditReport({
    required this.pairs,
    required this.minimumObservedRatio,
    required this.allPassAaaNormal,
  });

  final List<ContrastColorPair> pairs;
  final double minimumObservedRatio;
  final bool allPassAaaNormal;
}

/// Pure WCAG 2.1 sRGB relative luminance & contrast ratio calculator (`Phase 145`).
abstract final class WcagContrastMath {
  static double _linearizeChannel(double c) {
    return c <= 0.03928
        ? c / 12.92
        : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  /// Relative luminance in `[0.0, 1.0]` following WCAG 2.1 formula.
  static double relativeLuminance(Color color) {
    final r = _linearizeChannel(color.r);
    final g = _linearizeChannel(color.g);
    final b = _linearizeChannel(color.b);
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
  }

  /// Contrast ratio in `[1.0, 21.0]` between [foreground] and [background].
  static double contrastRatio(Color foreground, Color background) {
    final l1 = relativeLuminance(foreground);
    final l2 = relativeLuminance(background);
    final lighter = math.max(l1, l2);
    final darker = math.min(l1, l2);
    return (lighter + 0.05) / (darker + 0.05);
  }

  static bool meetsAaaNormalText(Color foreground, Color background) =>
      contrastRatio(foreground, background) >= WcagAaaColors.minAaaNormalContrast;

  static bool meetsAaaLargeText(Color foreground, Color background) =>
      contrastRatio(foreground, background) >= WcagAaaColors.minAaaLargeContrast;

  /// Audits the complete [WcagAaaColors] palette and active [ColorScheme] pairs.
  static ContrastAuditReport auditAaaPalette() {
    final rawPairs = <({String name, Color fg, Color bg})>[
      (
        name: 'Primary text on surface',
        fg: WcagAaaColors.textPrimary,
        bg: WcagAaaColors.surface,
      ),
      (
        name: 'Secondary text on surface',
        fg: WcagAaaColors.textSecondary,
        bg: WcagAaaColors.surface,
      ),
      (
        name: 'Primary text on background',
        fg: WcagAaaColors.textPrimary,
        bg: WcagAaaColors.background,
      ),
      (
        name: 'Primary text on muted surface',
        fg: WcagAaaColors.textPrimary,
        bg: WcagAaaColors.surfaceMuted,
      ),
      (
        name: 'White on primary accent',
        fg: WcagAaaColors.textOnAccent,
        bg: WcagAaaColors.primary,
      ),
      (
        name: 'Primary accent on surface',
        fg: WcagAaaColors.primary,
        bg: WcagAaaColors.surface,
      ),
      (
        name: 'Primary ink on soft container',
        fg: WcagAaaColors.primaryInkOnSoft,
        bg: WcagAaaColors.primarySoft,
      ),
      (
        name: 'White on warning accent',
        fg: WcagAaaColors.textOnAccent,
        bg: WcagAaaColors.warning,
      ),
      (
        name: 'Warning accent on soft container',
        fg: WcagAaaColors.warning,
        bg: WcagAaaColors.warningSoft,
      ),
      (
        name: 'White on danger accent',
        fg: WcagAaaColors.textOnAccent,
        bg: WcagAaaColors.danger,
      ),
      (
        name: 'Danger accent on soft container',
        fg: WcagAaaColors.danger,
        bg: WcagAaaColors.dangerSoft,
      ),
      (
        name: 'White on info accent',
        fg: WcagAaaColors.textOnAccent,
        bg: WcagAaaColors.info,
      ),
    ];

    final evaluated = <ContrastColorPair>[];
    var minRatio = 21.0;
    var allPass = true;

    for (final entry in rawPairs) {
      final ratio = contrastRatio(entry.fg, entry.bg);
      final passNormal = ratio >= WcagAaaColors.minAaaNormalContrast;
      final passLarge = ratio >= WcagAaaColors.minAaaLargeContrast;
      if (ratio < minRatio) minRatio = ratio;
      if (!passNormal) allPass = false;
      evaluated.add(
        ContrastColorPair(
          name: entry.name,
          foreground: entry.fg,
          background: entry.bg,
          ratio: ratio,
          passesAaaNormal: passNormal,
          passesAaaLarge: passLarge,
        ),
      );
    }

    return ContrastAuditReport(
      pairs: List<ContrastColorPair>.unmodifiable(evaluated),
      minimumObservedRatio: minRatio,
      allPassAaaNormal: allPass,
    );
  }
}

/// Complete Material 3 WCAG AAA (`7:1+`) high-contrast theme for BillBench (`Phase 145`).
abstract final class AppAaaTheme {
  static const String primaryFontFamily = 'NotoSans';
  static const List<String> fontFallbacks = <String>['NotoSansDevanagari'];

  static ThemeData build() {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: WcagAaaColors.primary,
      onPrimary: WcagAaaColors.textOnAccent,
      primaryContainer: WcagAaaColors.primarySoft,
      onPrimaryContainer: WcagAaaColors.primaryInkOnSoft,
      secondary: WcagAaaColors.info,
      onSecondary: WcagAaaColors.textOnAccent,
      secondaryContainer: WcagAaaColors.infoSoft,
      onSecondaryContainer: WcagAaaColors.textPrimary,
      tertiary: WcagAaaColors.warning,
      onTertiary: WcagAaaColors.textOnAccent,
      tertiaryContainer: WcagAaaColors.warningSoft,
      onTertiaryContainer: WcagAaaColors.textPrimary,
      error: WcagAaaColors.danger,
      onError: WcagAaaColors.textOnAccent,
      errorContainer: WcagAaaColors.dangerSoft,
      onErrorContainer: WcagAaaColors.danger,
      surface: WcagAaaColors.surface,
      onSurface: WcagAaaColors.textPrimary,
      onSurfaceVariant: WcagAaaColors.textSecondary,
      outline: WcagAaaColors.border,
      outlineVariant: WcagAaaColors.borderSubtle,
      surfaceContainerLowest: WcagAaaColors.surface,
      surfaceContainerLow: WcagAaaColors.background,
      surfaceContainer: WcagAaaColors.surfaceMuted,
    );

    const minSize = Size(AppTokens.minTouchTarget, AppTokens.minTouchTarget);
    const thickBorder = BorderSide(color: WcagAaaColors.border, width: 2.0);
    const focusBorder = BorderSide(color: WcagAaaColors.focusRing, width: 2.5);

    final baseTextTheme = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
    ).textTheme;

    final textTheme = baseTextTheme.apply(
      fontFamily: primaryFontFamily,
      fontFamilyFallback: fontFallbacks,
      bodyColor: WcagAaaColors.textPrimary,
      displayColor: WcagAaaColors.textPrimary,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: primaryFontFamily,
      fontFamilyFallback: fontFallbacks,
      textTheme: textTheme,
      scaffoldBackgroundColor: WcagAaaColors.surface,
      focusColor: WcagAaaColors.primarySoft,
      appBarTheme: const AppBarTheme(
        backgroundColor: WcagAaaColors.surface,
        foregroundColor: WcagAaaColors.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleSpacing: 12,
        actionsPadding: EdgeInsets.zero,
        titleTextStyle: TextStyle(
          fontFamily: primaryFontFamily,
          fontFamilyFallback: fontFallbacks,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: WcagAaaColors.textPrimary,
        ),
        shape: Border(
          bottom: thickBorder,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: minSize,
          backgroundColor: WcagAaaColors.primary,
          foregroundColor: WcagAaaColors.textOnAccent,
          side: thickBorder,
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.spaceMd,
            vertical: AppTokens.spaceSm,
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: minSize,
          backgroundColor: WcagAaaColors.primary,
          foregroundColor: WcagAaaColors.textOnAccent,
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.spaceMd,
            vertical: AppTokens.spaceSm,
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: minSize,
          foregroundColor: WcagAaaColors.textPrimary,
          side: thickBorder,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: minSize,
          foregroundColor: WcagAaaColors.primary,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: minSize,
          foregroundColor: WcagAaaColors.textPrimary,
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: WcagAaaColors.surface,
        border: OutlineInputBorder(borderSide: thickBorder),
        enabledBorder: OutlineInputBorder(borderSide: thickBorder),
        focusedBorder: OutlineInputBorder(borderSide: focusBorder),
        labelStyle: TextStyle(
          color: WcagAaaColors.textPrimary,
          fontWeight: FontWeight.w600,
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: WcagAaaColors.border,
        thickness: 1.5,
      ),
      cardTheme: CardThemeData(
        color: WcagAaaColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          side: thickBorder,
        ),
      ),
    );
  }
}

/// Persisted shopkeeper accessibility preferences (`Phase 145`).
class AccessibilityModeConfig {
  const AccessibilityModeConfig({
    this.highContrastAaaEnabled = false,
    this.screenReaderModeEnabled = true,
    this.orderedFocusTraversalEnabled = true,
  });

  final bool highContrastAaaEnabled;
  final bool screenReaderModeEnabled;
  final bool orderedFocusTraversalEnabled;

  AccessibilityModeConfig copyWith({
    bool? highContrastAaaEnabled,
    bool? screenReaderModeEnabled,
    bool? orderedFocusTraversalEnabled,
  }) {
    return AccessibilityModeConfig(
      highContrastAaaEnabled:
          highContrastAaaEnabled ?? this.highContrastAaaEnabled,
      screenReaderModeEnabled:
          screenReaderModeEnabled ?? this.screenReaderModeEnabled,
      orderedFocusTraversalEnabled:
          orderedFocusTraversalEnabled ?? this.orderedFocusTraversalEnabled,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'highContrastAaaEnabled': highContrastAaaEnabled,
        'screenReaderModeEnabled': screenReaderModeEnabled,
        'orderedFocusTraversalEnabled': orderedFocusTraversalEnabled,
      };

  static AccessibilityModeConfig fromJson(Map<String, Object?> map) {
    final hc = map['highContrastAaaEnabled'];
    final sr = map['screenReaderModeEnabled'];
    final focus = map['orderedFocusTraversalEnabled'];
    return AccessibilityModeConfig(
      highContrastAaaEnabled: hc is bool ? hc : false,
      screenReaderModeEnabled: sr is bool ? sr : true,
      orderedFocusTraversalEnabled: focus is bool ? focus : true,
    );
  }
}

typedef AccessibilityDirectoryProvider = Future<Directory> Function();

/// Storage seam for offline accessibility preferences (`Phase 145`).
abstract interface class AccessibilityConfigStore {
  Future<AccessibilityModeConfig> load();
  Future<void> save(AccessibilityModeConfig config);
}

/// JSON file-backed persistence for [AccessibilityModeConfig].
class FileAccessibilityConfigStore implements AccessibilityConfigStore {
  FileAccessibilityConfigStore({
    AccessibilityDirectoryProvider? directoryProvider,
  }) : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  static const String fileName = 'accessibility_config.json';

  final AccessibilityDirectoryProvider _directoryProvider;

  @override
  Future<AccessibilityModeConfig> load() async {
    final dir = await _directoryProvider();
    final file = File(p.join(dir.path, fileName));
    if (!file.existsSync()) return const AccessibilityModeConfig();
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<String, Object?>) {
      throw const StorageFailure('Invalid accessibility config payload.');
    }
    return AccessibilityModeConfig.fromJson(decoded);
  }

  @override
  Future<void> save(AccessibilityModeConfig config) async {
    try {
      final dir = await _directoryProvider();
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      final file = File(p.join(dir.path, fileName));
      await file.writeAsString(jsonEncode(config.toJson()), flush: true);
    } on MissingPluginException {
      // Safe no-op in headless tests without path_provider.
    } on UnimplementedError {
      // Safe no-op when directory provider is unsupported.
    } on FileSystemException catch (err) {
      throw StorageFailure('Could not save accessibility settings.', cause: err);
    }
  }
}

/// In-memory accessibility configuration store for deterministic tests.
class InMemoryAccessibilityConfigStore implements AccessibilityConfigStore {
  AccessibilityModeConfig _config = const AccessibilityModeConfig();

  @override
  Future<AccessibilityModeConfig> load() async => _config;

  @override
  Future<void> save(AccessibilityModeConfig config) async {
    _config = config;
  }
}

final accessibilityConfigStoreProvider = Provider<AccessibilityConfigStore>(
  (Ref ref) => FileAccessibilityConfigStore(),
);

/// Global reactive accessibility mode state (`Phase 145`).
final accessibilityModeProvider =
    NotifierProvider<AccessibilityModeNotifier, AccessibilityModeConfig>(
  AccessibilityModeNotifier.new,
);

/// Riverpod notifier toggling WCAG AAA high-contrast & TalkBack focus order.
class AccessibilityModeNotifier extends Notifier<AccessibilityModeConfig> {
  bool _mutatedLocally = false;

  @override
  AccessibilityModeConfig build() {
    _mutatedLocally = false;
    unawaited(_restore());
    return const AccessibilityModeConfig();
  }

  Future<void> _restore() async {
    try {
      final loaded = await ref.read(accessibilityConfigStoreProvider).load();
      if (!ref.mounted || _mutatedLocally) return;
      state = loaded;
    } on Object {
      // Keep safe defaults on corrupt config.
    }
  }

  Future<void> setHighContrastAaa(bool enabled) async {
    _mutatedLocally = true;
    state = state.copyWith(highContrastAaaEnabled: enabled);
    await _persistQuietly(state);
  }

  Future<void> setScreenReaderMode(bool enabled) async {
    _mutatedLocally = true;
    state = state.copyWith(screenReaderModeEnabled: enabled);
    await _persistQuietly(state);
  }

  Future<void> setOrderedFocusTraversal(bool enabled) async {
    _mutatedLocally = true;
    state = state.copyWith(orderedFocusTraversalEnabled: enabled);
    await _persistQuietly(state);
  }

  Future<void> _persistQuietly(AccessibilityModeConfig next) async {
    try {
      await ref.read(accessibilityConfigStoreProvider).save(next);
    } on MissingPluginException {
      // Ignore in widget tests.
    } on UnimplementedError {
      // Ignore when path_provider is absent.
    } on StorageFailure {
      // Retain in-memory toggle if disk write fails.
    }
  }
}

/// TalkBack-friendly Indian spoken formatters and screen announcement helpers (`Phase 145`).
abstract final class TalkBackFormatters {
  /// Converts integer [paise] into screen-reader natural speech (`"482 rupees 50 paise"`).
  static String spokenAmount(int paise, {String? prefix}) {
    final isNegative = paise < 0;
    final abs = paise.abs();
    final rupees = abs ~/ 100;
    final rem = abs % 100;
    final amountPhrase = rem == 0
        ? '$rupees rupees'
        : '$rupees rupees $rem paise';
    final signed = isNegative ? 'minus $amountPhrase' : amountPhrase;
    if (prefix == null || prefix.trim().isEmpty) return signed;
    return '${prefix.trim()} $signed';
  }

  /// Announces polite live status updates to active TalkBack / VoiceOver services.
  static Future<void> announce(BuildContext context, String message) async {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return;
    final view = View.maybeOf(context);
    if (view == null) return;
    await SemanticsService.sendAnnouncement(
      view,
      trimmed,
      Directionality.of(context),
    );
  }
}

/// Wraps a screen region in an explicit TalkBack semantics container and
/// deterministic [OrderedTraversalPolicy] focus traversal group (`Phase 145`).
class SemanticFocusSection extends StatelessWidget {
  const SemanticFocusSection({
    required this.label,
    required this.child,
    this.order,
    this.isHeader = false,
    super.key,
  });

  final String label;
  final Widget child;
  final double? order;
  final bool isHeader;

  @override
  Widget build(BuildContext context) {
    Widget current = FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Semantics(
        container: true,
        label: label,
        header: isHeader ? true : null,
        child: child,
      ),
    );

    if (order != null) {
      current = FocusTraversalOrder(
        order: NumericFocusOrder(order!),
        child: current,
      );
    }
    return current;
  }
}

/// Attaches explicit focus traversal rank and TalkBack semantics to an interactive control (`Phase 145`).
class SemanticFocusOrderNode extends StatelessWidget {
  const SemanticFocusOrderNode({
    required this.order,
    required this.label,
    required this.child,
    this.hint,
    this.isButton = false,
    this.enabled = true,
    super.key,
  });

  final double order;
  final String label;
  final String? hint;
  final bool isButton;
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return FocusTraversalOrder(
      order: NumericFocusOrder(order),
      child: Semantics(
        label: label,
        hint: hint,
        button: isButton ? true : null,
        enabled: enabled,
        child: child,
      ),
    );
  }
}

/// Accessible numeric money summary card speaking exact rupee/paise phrasing to TalkBack (`Phase 145`).
class AccessibleAmountCard extends StatelessWidget {
  const AccessibleAmountCard({
    required this.title,
    required this.paise,
    this.order,
    this.highContrast = false,
    super.key,
  });

  final String title;
  final int paise;
  final double? order;
  final bool highContrast;

  @override
  Widget build(BuildContext context) {
    final spoken = TalkBackFormatters.spokenAmount(paise, prefix: title);
    final formatted = PaiseFormatter.format(paise);

    final card = MergeSemantics(
      child: Semantics(
        container: true,
        label: spoken,
        readOnly: true,
        child: Card(
          elevation: 0,
          color: highContrast ? WcagAaaColors.surface : AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            side: BorderSide(
              color: highContrast ? WcagAaaColors.border : AppColors.border,
              width: highContrast ? 2.0 : 1.0,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.spaceLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ExcludeSemantics(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: highContrast
                          ? WcagAaaColors.textSecondary
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceXs),
                ExcludeSemantics(
                  child: Text(
                    formatted,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: highContrast
                          ? WcagAaaColors.textPrimary
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (order == null) return card;
    return FocusTraversalOrder(
      order: NumericFocusOrder(order!),
      child: card,
    );
  }
}

/// Interactive finding surfaced by [SemanticsTreeAudit] (`Phase 145`).
class SemanticsAuditFinding {
  const SemanticsAuditFinding({
    required this.nodeId,
    required this.actionsSummary,
    required this.label,
    required this.value,
    required this.hint,
  });

  final int nodeId;
  final String actionsSummary;
  final String label;
  final String value;
  final String hint;
}

/// Live Semantics & Focus-Traversal tree auditor for screen widgets (`Phase 145`).
abstract final class SemanticsTreeAudit {
  /// Walks [rootNode] and returns interactive nodes missing any spoken label/value/tooltip.
  ///
  /// Stops descending at `mergeAllDescendantsIntoThisNode` boundaries because
  /// TalkBack / VoiceOver announces the merged parent node (`SwitchListTile`,
  /// `SegmentedButton`, cards with `MergeSemantics`) as a single control.
  static List<SemanticsAuditFinding> findUnlabeledInteractiveNodes(
    SemanticsNode rootNode,
  ) {
    final unlabeled = <SemanticsAuditFinding>[];

    bool visit(SemanticsNode node) {
      final data = node.getSemanticsData();
      if (data.flagsCollection.isHidden) return true;

      final isInteractive = _isInteractiveData(data);
      final hasAccessibleText = data.label.trim().isNotEmpty ||
          data.value.trim().isNotEmpty ||
          data.tooltip.trim().isNotEmpty ||
          data.hint.trim().isNotEmpty ||
          data.attributedLabel.string.trim().isNotEmpty;

      if (isInteractive && !hasAccessibleText) {
        unlabeled.add(
          SemanticsAuditFinding(
            nodeId: node.id,
            actionsSummary: _describeInteractiveActions(data),
            label: data.label,
            value: data.value,
            hint: data.hint,
          ),
        );
      }

      if (!node.mergeAllDescendantsIntoThisNode) {
        node.visitChildren(visit);
      }
      return true;
    }

    visit(rootNode);
    return List<SemanticsAuditFinding>.unmodifiable(unlabeled);
  }

  /// Counts all interactive semantic controls that carry a valid non-empty spoken label.
  static int countLabeledInteractiveNodes(SemanticsNode rootNode) {
    var count = 0;

    bool visit(SemanticsNode node) {
      final data = node.getSemanticsData();
      if (data.flagsCollection.isHidden) return true;

      final isInteractive = _isInteractiveData(data);
      final hasAccessibleText = data.label.trim().isNotEmpty ||
          data.value.trim().isNotEmpty ||
          data.tooltip.trim().isNotEmpty ||
          data.hint.trim().isNotEmpty ||
          data.attributedLabel.string.trim().isNotEmpty;

      if (isInteractive && hasAccessibleText) {
        count += 1;
      }

      if (!node.mergeAllDescendantsIntoThisNode) {
        node.visitChildren(visit);
      }
      return true;
    }

    visit(rootNode);
    return count;
  }

  static bool _isInteractiveData(SemanticsData data) {
    if (data.flagsCollection.isHidden) return false;
    final hasTapOrToggle = data.hasAction(SemanticsAction.tap) ||
        data.hasAction(SemanticsAction.longPress) ||
        data.hasAction(SemanticsAction.increase) ||
        data.hasAction(SemanticsAction.decrease) ||
        data.flagsCollection.isButton ||
        data.flagsCollection.isTextField;
    return hasTapOrToggle;
  }

  static String _describeInteractiveActions(SemanticsData data) {
    final parts = <String>[
      if (data.flagsCollection.isButton) 'button',
      if (data.flagsCollection.isTextField) 'textField',
      if (data.hasAction(SemanticsAction.tap)) 'tap',
      if (data.hasAction(SemanticsAction.longPress)) 'longPress',
    ];
    return parts.join('+');
  }
}
