// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/core/logging/app_logger.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/services/voice/tts_config_store.dart';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Immutable confirmed-line payload formatted for spoken counter tally (`U7`).
class CounterTtsLineItem {
  const CounterTtsLineItem({
    required this.name,
    required this.qty,
    required this.unit,
    required this.totalPaise,
  });

  final String name;
  final int qty;
  final ProductUnit unit;
  final int totalPaise;
}

/// Abstract platform TTS seam enabling deterministic tests without OS audio plugins.
abstract interface class CounterTtsDriver {
  Future<void> setLanguage(String localeTag);

  Future<void> setSpeechRate(double rate);

  Future<void> speak(String text);

  Future<void> stop();
}

  /// Production `flutter_tts` wrapper implementing [CounterTtsDriver].
class FlutterTtsDriver implements CounterTtsDriver {
  FlutterTtsDriver({
    FlutterTts? tts,
    this.awaitCompletion = true,
  }) : _ttsOverride = tts;

  final FlutterTts? _ttsOverride;
  final bool awaitCompletion;
  FlutterTts? _instance;
  bool _completionConfigured = false;

  FlutterTts get _tts {
    final instance = _instance ??= _ttsOverride ?? FlutterTts();
    if (awaitCompletion && !_completionConfigured) {
      _completionConfigured = true;
      unawaited(
        instance.awaitSpeakCompletion(true).catchError((Object _) => null),
      );
    }
    return instance;
  }

  @override
  Future<void> setLanguage(String localeTag) async {
    await _tts.setLanguage(localeTag);
  }

  @override
  Future<void> setSpeechRate(double rate) async {
    await _tts.setSpeechRate(rate);
  }

  @override
  Future<void> speak(String text) async {
    await _tts.speak(text);
  }

  @override
  Future<void> stop() async {
    await _tts.stop();
  }
}

/// Shared Riverpod provider for optional spoken counter tally readout (`U7`).
final counterTtsServiceProvider = Provider<CounterTtsService>((Ref ref) {
  final logger = ref.watch(appLoggerProvider);
  final service = CounterTtsService(
    driver: FlutterTtsDriver(),
    isEnabled: () => ref.read(ttsSettingsProvider).enabled,
    resolveSpeechRate: () => ref.read(ttsSettingsProvider).speechRate,
    resolveLanguage: () =>
        ref.read(shopProfileProvider).asData?.value?.language ?? 'en',
    logger: logger,
  );

  ref.listen<TtsConfig>(ttsSettingsProvider, (TtsConfig? prev, TtsConfig next) {
    if ((prev?.enabled ?? false) && !next.enabled) {
      unawaited(service.stop());
    }
  });

  ref.onDispose(() {
    unawaited(service.disposeService());
  });
  return service;
});

/// Pure integer-paise formatter producing concise bilingual counter tally phrases (`U7`).
abstract final class CounterTtsFormatter {
  /// Maps app shop language code (`'en'` / `'hi'`) to a BCP-47 TTS locale tag.
  static String localeTagFor(String languageCode) =>
      languageCode == 'hi' ? 'hi-IN' : 'en-IN';

  /// Formats integer [paise] into spoken rupees/paise phrases without floats.
  static String formatAmount(int paise, {String language = 'en'}) {
    final isNegative = paise < 0;
    final absPaise = paise.abs();
    final rupees = absPaise ~/ 100;
    final remPaise = absPaise % 100;

    final base = language == 'hi'
        ? (remPaise == 0
            ? '$rupees रुपये'
            : '$rupees रुपये $remPaise पैसे')
        : (remPaise == 0
            ? '$rupees rupee${rupees == 1 ? '' : 's'}'
            : '$rupees rupee${rupees == 1 ? '' : 's'} '
                '$remPaise paise');

    if (!isNegative) return base;
    return language == 'hi' ? 'माइनस $base' : 'minus $base';
  }

  /// Formats integer base [qty] (`pieces`, `g`, or `ml`) into spoken units.
  static String formatQty(
    int qty,
    ProductUnit unit, {
    String language = 'en',
  }) {
    if (unit == ProductUnit.piece) {
      return language == 'hi'
          ? '$qty पीस'
          : '$qty piece${qty == 1 ? '' : 's'}';
    }

    final absQty = qty.abs();
    if (absQty < 1000) {
      if (unit == ProductUnit.kg) {
        return language == 'hi' ? '$qty ग्राम' : '$qty gram';
      }
      return language == 'hi' ? '$qty एमएल' : '$qty ml';
    }

    final major = absQty ~/ 1000;
    final rem = absQty % 1000;
    final numeric = rem == 0
        ? '$major'
        : '$major.${rem.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '')}';
    final prefix = qty < 0 ? '-' : '';

    if (unit == ProductUnit.kg) {
      return language == 'hi' ? '$prefix$numeric किलो' : '$prefix$numeric kilo';
    }
    return language == 'hi'
        ? '$prefix$numeric लीटर'
        : '$prefix$numeric litre';
  }

  /// Formats one confirmed item line for immediate counter feedback.
  static String formatLineTally(
    CounterTtsLineItem item, {
    String language = 'en',
  }) {
    final qtyText = formatQty(item.qty, item.unit, language: language);
    final amountText = formatAmount(item.totalPaise, language: language);
    return '${item.name.trim()}, $qtyText, $amountText';
  }

  /// Formats an explicit on-device spoken quantity & price confirmation (`Phase 154`).
  static String formatQuantityConfirmation({
    required String itemName,
    required int qty,
    required ProductUnit unit,
    required int lineTotalPaise,
    String language = 'en',
  }) {
    final cleanName = itemName.trim();
    final qtyText = formatQty(qty, unit, language: language);
    final amountText = formatAmount(lineTotalPaise, language: language);
    if (language == 'hi') {
      return '$cleanName, $qtyText पक्का, $amountText';
    }
    return '$cleanName, $qtyText confirmed, $amountText';
  }

  /// Formats a batch voice confirmation summary ending with the updated bill total.
  static String formatConfirmedBatchSummary({
    required List<CounterTtsLineItem> lines,
    required int cartTotalPaise,
    String language = 'en',
  }) {
    if (lines.isEmpty) return '';
    final totalText = formatAmount(cartTotalPaise, language: language);
    if (lines.length == 1) {
      final lineText = formatLineTally(lines.first, language: language);
      return language == 'hi'
          ? '$lineText, कुल $totalText'
          : '$lineText, bill total $totalText';
    }
    return language == 'hi'
        ? '${lines.length} आइटम जोड़े गए, कुल $totalText'
        : 'Added ${lines.length} items, bill total $totalText';
  }

  /// Formats an item-selection prompt for guided Icon Mode (`F19`).
  static String formatIconItemPrompt(
    String itemName, {
    required ProductUnit unit,
    String language = 'en',
  }) {
    final clean = itemName.trim();
    if (language == 'hi') {
      return unit == ProductUnit.piece
          ? '$clean चुना गया, संख्या चुनें'
          : '$clean चुना गया, वज़न या रुपये चुनें';
    }
    return unit == ProductUnit.piece
        ? '$clean selected, choose count'
        : '$clean selected, choose weight or rupees';
  }

  /// Formats current bill line count and total for on-demand counter tally.
  static String formatBillTotal({
    required int lineCount,
    required int totalPaise,
    String language = 'en',
  }) {
    final totalText = formatAmount(totalPaise, language: language);
    if (lineCount <= 0) {
      return language == 'hi' ? 'बिल खाली है' : 'Bill is empty';
    }
    return language == 'hi'
        ? '$lineCount आइटम, कुल $totalText'
        : '$lineCount item${lineCount == 1 ? '' : 's'}, total $totalText';
  }
}

/// Gate hook allowing a barge-in coordinator to hold/queue [CounterTtsService]
/// phrases while microphone capture or VAD speech onset is active (`Phase 154`).
typedef CounterTtsBargeInGate = Future<bool> Function({
  required String phrase,
  required String language,
  required bool ignoreDisabled,
  String? coalesceKey,
  bool isConfirmation,
});

/// Non-fatal spoken counter tally coordinator (`U7`, `Phase 154`).
///
/// Speech output is strictly opt-in (`isEnabled`), tracks speaking state via
/// generation tokens for immediate barge-in preemption, and degrades silently
/// when OS TTS plugins are unavailable so manual counter billing (`V5`) never stalls.
class CounterTtsService {
  CounterTtsService({
    required this.driver,
    bool Function()? isEnabled,
    double Function()? resolveSpeechRate,
    String Function()? resolveLanguage,
    this.logger,
  })  : _isEnabled = isEnabled ?? _alwaysEnabled,
        _resolveSpeechRate = resolveSpeechRate ?? _defaultRate,
        _resolveLanguage = resolveLanguage ?? _defaultLanguage;

  static bool _alwaysEnabled() => true;
  static double _defaultRate() => TtsConfig.defaultSpeechRate;
  static String _defaultLanguage() => 'en';

  final CounterTtsDriver driver;
  final bool Function() _isEnabled;
  final double Function() _resolveSpeechRate;
  final String Function() _resolveLanguage;
  final AppLogger? logger;

  final List<VoidCallback> _stateListeners = <VoidCallback>[];
  CounterTtsBargeInGate? _bargeInGate;
  String? _lastLocaleTag;
  double? _lastSpeechRate;
  bool _isDisposed = false;
  bool _isSpeaking = false;
  bool _isPausedForBargeIn = false;
  int _utteranceGeneration = 0;

  bool get isSpeaking => _isSpeaking;
  bool get isPausedForBargeIn => _isPausedForBargeIn;
  int get utteranceGeneration => _utteranceGeneration;
  bool get isTtsEnabled => _isEnabled();

  /// Registers a listener notified when [isSpeaking] or [isPausedForBargeIn] changes.
  void addStateListener(VoidCallback listener) {
    if (!_stateListeners.contains(listener)) {
      _stateListeners.add(listener);
    }
  }

  /// Removes a previously registered speaking-state listener.
  void removeStateListener(VoidCallback listener) {
    _stateListeners.remove(listener);
  }

  /// Installs or clears the optional barge-in mutual-exclusion gate (`Phase 154`).
  void setBargeInGate(CounterTtsBargeInGate? gate) {
    _bargeInGate = gate;
  }

  void _notifyStateListeners() {
    for (final listener in List<VoidCallback>.of(_stateListeners)) {
      listener();
    }
  }

  /// Speaks a guided Icon Mode prompt when a visual product tile is tapped (`F19`).
  Future<bool> speakIconItemPrompt({
    required String itemName,
    required ProductUnit unit,
    String? language,
  }) {
    final effectiveLanguage = _normalizedLanguage(language);
    final phrase = CounterTtsFormatter.formatIconItemPrompt(
      itemName,
      unit: unit,
      language: effectiveLanguage,
    );
    return speakPhrase(
      phrase,
      language: effectiveLanguage,
      coalesceKey: 'icon_prompt',
    );
  }

  /// Speaks an explicit on-device quantity & line-total confirmation (`Phase 154`).
  Future<bool> speakConfirmedQuantity({
    required String itemName,
    required int qty,
    required ProductUnit unit,
    required int lineTotalPaise,
    String? language,
    bool ignoreDisabled = false,
  }) {
    final effectiveLanguage = _normalizedLanguage(language);
    final phrase = CounterTtsFormatter.formatQuantityConfirmation(
      itemName: itemName,
      qty: qty,
      unit: unit,
      lineTotalPaise: lineTotalPaise,
      language: effectiveLanguage,
    );
    return speakPhrase(
      phrase,
      language: effectiveLanguage,
      ignoreDisabled: ignoreDisabled,
      coalesceKey: 'qty_confirmation',
      isConfirmation: true,
    );
  }

  /// Speaks confirmed voice lines followed by the updated cart total when enabled.
  Future<bool> speakConfirmedLines({
    required List<CounterTtsLineItem> lines,
    required int cartTotalPaise,
    String? language,
  }) {
    final effectiveLanguage = _normalizedLanguage(language);
    final phrase = CounterTtsFormatter.formatConfirmedBatchSummary(
      lines: lines,
      cartTotalPaise: cartTotalPaise,
      language: effectiveLanguage,
    );
    return speakPhrase(
      phrase,
      language: effectiveLanguage,
      coalesceKey: 'cart_confirmation',
      isConfirmation: true,
    );
  }

  /// Speaks the active bill line count and total when enabled.
  Future<bool> speakBillTotal({
    required int lineCount,
    required int totalPaise,
    String? language,
  }) {
    final effectiveLanguage = _normalizedLanguage(language);
    final phrase = CounterTtsFormatter.formatBillTotal(
      lineCount: lineCount,
      totalPaise: totalPaise,
      language: effectiveLanguage,
    );
    return speakPhrase(
      phrase,
      language: effectiveLanguage,
      coalesceKey: 'bill_total',
    );
  }

  /// Speaks a concise [phrase] if counter tally is enabled (or when
  /// [ignoreDisabled] is `true` for explicit price-inquiry lookups); never throws.
  Future<bool> speakPhrase(
    String phrase, {
    String? language,
    bool ignoreDisabled = false,
    String? coalesceKey,
    bool isConfirmation = false,
    bool bypassBargeInGate = false,
  }) async {
    final clean = phrase.trim();
    if (_isDisposed || (!ignoreDisabled && !_isEnabled()) || clean.isEmpty) {
      return false;
    }

    final effectiveLanguage = _normalizedLanguage(language);
    if (!bypassBargeInGate && _bargeInGate != null) {
      return _bargeInGate!(
        phrase: clean,
        language: effectiveLanguage,
        ignoreDisabled: ignoreDisabled,
        coalesceKey: coalesceKey,
        isConfirmation: isConfirmation,
      );
    }

    final generation = ++_utteranceGeneration;
    _isPausedForBargeIn = false;
    _isSpeaking = true;
    _notifyStateListeners();

    final localeTag = CounterTtsFormatter.localeTagFor(effectiveLanguage);
    final rate = _resolveSpeechRate().clamp(
      TtsConfig.minSpeechRate,
      TtsConfig.maxSpeechRate,
    );

    try {
      await driver.stop();
      if (_isDisposed || generation != _utteranceGeneration) {
        return false;
      }
      if (_lastLocaleTag != localeTag) {
        await driver.setLanguage(localeTag);
        _lastLocaleTag = localeTag;
      }
      if (_isDisposed || generation != _utteranceGeneration) {
        return false;
      }
      if (_lastSpeechRate != rate) {
        await driver.setSpeechRate(rate);
        _lastSpeechRate = rate;
      }
      if (_isDisposed || generation != _utteranceGeneration) {
        return false;
      }
      await driver.speak(clean);
      return generation == _utteranceGeneration && !_isDisposed;
    } on MissingPluginException {
      return false;
    } on UnimplementedError {
      return false;
    } on Object catch (error) {
      unawaited(
        logger?.warning(
          'CounterTtsService',
          'TTS readout failed cleanly without interrupting billing.',
          error: error,
        ),
      );
      return false;
    } finally {
      if (generation == _utteranceGeneration && _isSpeaking) {
        _isSpeaking = false;
        _notifyStateListeners();
      }
    }
  }

  /// Immediately halts TTS output on VAD speech onset / mic start (`Phase 154`).
  Future<void> pauseForBargeIn() async {
    if (_isDisposed) return;
    _utteranceGeneration += 1;
    final changed = _isSpeaking || !_isPausedForBargeIn;
    _isSpeaking = false;
    _isPausedForBargeIn = true;
    if (changed) {
      _notifyStateListeners();
    }
    try {
      await driver.stop();
    } on MissingPluginException {
      // Ignore in headless tests.
    } on UnimplementedError {
      // Ignore on unsupported targets.
    } on Object catch (error) {
      unawaited(
        logger?.warning(
          'CounterTtsService',
          'Failed to pause TTS on barge-in.',
          error: error,
        ),
      );
    }
  }

  /// Stops any in-flight spoken tally playback safely.
  Future<void> stop() async {
    if (_isDisposed) return;
    _utteranceGeneration += 1;
    _isPausedForBargeIn = false;
    if (_isSpeaking) {
      _isSpeaking = false;
      _notifyStateListeners();
    }
    try {
      await driver.stop();
    } on MissingPluginException {
      // Ignore in headless tests.
    } on UnimplementedError {
      // Ignore on unsupported targets.
    } on Object catch (error) {
      unawaited(
        logger?.warning(
          'CounterTtsService',
          'Failed to stop TTS engine.',
          error: error,
        ),
      );
    }
  }

  /// Stops playback and marks service disposed.
  Future<void> disposeService() async {
    if (_isDisposed) return;
    await stop();
    _bargeInGate = null;
    _stateListeners.clear();
    _isDisposed = true;
  }

  String _normalizedLanguage(String? explicit) {
    final raw = (explicit ?? _resolveLanguage()).trim().toLowerCase();
    return raw == 'hi' ? 'hi' : 'en';
  }
}
