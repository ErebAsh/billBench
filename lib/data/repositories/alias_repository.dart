// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Persistence seam tracking repeated manual voice->product corrections (`Phase 86`).
abstract interface class AliasCorrectionStore {
  Future<Map<String, int>> loadCounts();
  Future<void> saveCounts(Map<String, int> counts);
  Future<Set<String>> loadDismissedKeys();
  Future<void> saveDismissedKeys(Set<String> keys);
}

/// Offline JSON file-backed store for alias correction counts (`Phase 86`).
class FileAliasCorrectionStore implements AliasCorrectionStore {
  FileAliasCorrectionStore({Future<Directory> Function()? directoryProvider})
      : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  static const String fileName = 'billbench_alias_corrections.json';

  final Future<Directory> Function() _directoryProvider;

  Future<File> _resolveFile() async {
    final dir = await _directoryProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, fileName));
  }

  Future<Map<String, dynamic>> _readEnvelope() async {
    try {
      final file = await _resolveFile();
      if (!file.existsSync()) return <String, dynamic>{};
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } on MissingPluginException {
      return <String, dynamic>{};
    } on UnimplementedError {
      return <String, dynamic>{};
    } on Object {
      return <String, dynamic>{};
    }
  }

  Future<void> _writeEnvelope({
    required Map<String, int> counts,
    required Set<String> dismissed,
  }) async {
    try {
      final file = await _resolveFile();
      await file.writeAsString(
        jsonEncode(<String, dynamic>{
          'counts': counts,
          'dismissed': dismissed.toList(growable: false),
        }),
        flush: true,
      );
    } on MissingPluginException {
      // Ignore in headless tests.
    } on UnimplementedError {
      // Ignore when path_provider is unavailable.
    } on FileSystemException {
      // Ignore transient disk write failures gracefully.
    }
  }

  @override
  Future<Map<String, int>> loadCounts() async {
    final env = await _readEnvelope();
    final rawCounts = env['counts'];
    if (rawCounts is! Map) return const <String, int>{};
    return <String, int>{
      for (final entry in rawCounts.entries)
        if (entry.key is String && entry.value is int)
          entry.key as String: entry.value as int,
    };
  }

  @override
  Future<void> saveCounts(Map<String, int> counts) async {
    final dismissed = await loadDismissedKeys();
    await _writeEnvelope(counts: counts, dismissed: dismissed);
  }

  @override
  Future<Set<String>> loadDismissedKeys() async {
    final env = await _readEnvelope();
    final raw = env['dismissed'];
    if (raw is! List) return const <String>{};
    return raw.whereType<String>().toSet();
  }

  @override
  Future<void> saveDismissedKeys(Set<String> keys) async {
    final counts = await loadCounts();
    await _writeEnvelope(counts: counts, dismissed: keys);
  }
}

/// Deterministic in-memory [AliasCorrectionStore] for widget/unit tests.
class InMemoryAliasCorrectionStore implements AliasCorrectionStore {
  final Map<String, int> _counts = <String, int>{};
  final Set<String> _dismissed = <String>{};

  @override
  Future<Map<String, int>> loadCounts() async =>
      Map<String, int>.from(_counts);

  @override
  Future<void> saveCounts(Map<String, int> counts) async {
    _counts
      ..clear()
      ..addAll(counts);
  }

  @override
  Future<Set<String>> loadDismissedKeys() async => Set<String>.from(_dismissed);

  @override
  Future<void> saveDismissedKeys(Set<String> keys) async {
    _dismissed
      ..clear()
      ..addAll(keys);
  }
}

/// Shared correction store provider.
final aliasCorrectionStoreProvider = Provider<AliasCorrectionStore>(
  (Ref ref) => FileAliasCorrectionStore(),
);

/// Shared Riverpod repository for 2nd-correction voice alias auto-suggest (`Phase 86`).
final aliasRepositoryProvider = Provider<AliasRepository>((Ref ref) {
  return AliasRepository(
    productRepository: ref.watch(productRepositoryProvider),
    correctionStore: ref.watch(aliasCorrectionStoreProvider),
  );
});

/// Outcome returned when recording a manual voice-to-product correction (`Phase 86`).
class AliasCorrectionOutcome {
  const AliasCorrectionOutcome({
    required this.normalizedTerm,
    required this.product,
    required this.language,
    required this.correctionCount,
    required this.shouldPromptAutoSuggest,
  });

  final String normalizedTerm;
  final ProductRow product;
  final String language;
  final int correctionCount;

  /// True strictly when this pair hits the 2nd manual correction without prior
  /// dismissal or existing persisted alias (`Phase 86`).
  final bool shouldPromptAutoSuggest;
}

/// Manages spoken alias auto-suggestion on repeated manual corrections and
/// saves confirmed nicknames into SQLite `product_aliases` (`Phase 86`, `U1`).
class AliasRepository {
  AliasRepository({
    required this.productRepository,
    AliasCorrectionStore? correctionStore,
  }) : _correctionStore = correctionStore ?? InMemoryAliasCorrectionStore();

  static const int autoSuggestThreshold = 2;

  final ProductRepository productRepository;
  final AliasCorrectionStore _correctionStore;

  static String correctionKey(String normalizedTerm, int productId) =>
      '$normalizedTerm::$productId';

  /// Records a manual correction mapping [spokenTerm] -> [product] and indicates
  /// whether an auto-suggest prompt should surface on the 2nd correction.
  Future<AliasCorrectionOutcome?> recordManualCorrection({
    required String spokenTerm,
    required ProductRow product,
    String language = 'hi',
  }) async {
    final normalized = VoiceNumberLexicon.normalizeText(spokenTerm);
    final normalizedProductName =
        VoiceNumberLexicon.normalizeText(product.name);
    if (normalized.length < 2 || normalized == normalizedProductName) {
      return null;
    }

    // Do not prompt if the spoken term already exists in product_aliases.
    final existingAliases =
        await productRepository.listAliasesForProduct(product.id);
    final alreadyExists = existingAliases.any(
      (ProductAliasRow row) =>
          VoiceNumberLexicon.normalizeText(row.alias) == normalized,
    );
    if (alreadyExists) {
      return AliasCorrectionOutcome(
        normalizedTerm: normalized,
        product: product,
        language: language,
        correctionCount: 0,
        shouldPromptAutoSuggest: false,
      );
    }

    final key = correctionKey(normalized, product.id);
    final counts = await _correctionStore.loadCounts();
    final dismissed = await _correctionStore.loadDismissedKeys();

    final nextCount = (counts[key] ?? 0) + 1;
    counts[key] = nextCount;
    await _correctionStore.saveCounts(counts);

    final shouldPrompt =
        !dismissed.contains(key) && nextCount == autoSuggestThreshold;

    return AliasCorrectionOutcome(
      normalizedTerm: normalized,
      product: product,
      language: language,
      correctionCount: nextCount,
      shouldPromptAutoSuggest: shouldPrompt,
    );
  }

  /// Saves an auto-suggested alias into `product_aliases` and marks the key resolved.
  Future<ProductAliasRow> saveAutoSuggestedAlias({
    required String spokenTerm,
    required int productId,
    String language = 'hi',
  }) async {
    final normalized = VoiceNumberLexicon.normalizeText(spokenTerm);
    final row = await productRepository.addAlias(
      productId: productId,
      alias: spokenTerm.trim(),
      language: language,
    );
    final key = correctionKey(normalized, productId);
    final dismissed = await _correctionStore.loadDismissedKeys();
    dismissed.add(key);
    await _correctionStore.saveDismissedKeys(dismissed);
    return row;
  }

  /// Dismisses auto-suggest for ([spokenTerm], [productId]) so the prompt stays once-only.
  Future<void> dismissAutoSuggest({
    required String spokenTerm,
    required int productId,
  }) async {
    final normalized = VoiceNumberLexicon.normalizeText(spokenTerm);
    final key = correctionKey(normalized, productId);
    final dismissed = await _correctionStore.loadDismissedKeys();
    dismissed.add(key);
    await _correctionStore.saveDismissedKeys(dismissed);
  }
}
