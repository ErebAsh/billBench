// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/features/settings/widgets/settings_ui.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/domain/voice/multilingual_nlu.dart';
import 'package:billbench/domain/voice/phonetic_matcher.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Confidence tier derived from integer percentage `0..100` (`Phase 141`).
enum VocabularyConfidenceTier {
  strong('Strong Match', 90),
  fuzzy('Phonetic / Fuzzy', 76),
  weak('Needs Nickname', 0);

  const VocabularyConfidenceTier(this.label, this.minimumPercent);

  final String label;
  final int minimumPercent;

  static VocabularyConfidenceTier fromPercent(int percent) {
    if (percent >= VocabularyConfidenceTier.strong.minimumPercent) {
      return VocabularyConfidenceTier.strong;
    }
    if (percent >= VocabularyConfidenceTier.fuzzy.minimumPercent) {
      return VocabularyConfidenceTier.fuzzy;
    }
    return VocabularyConfidenceTier.weak;
  }
}

/// Top catalog product enriched with stored spoken aliases and phonetic keys (`Phase 141`).
class StoreVocabularyEntry {
  const StoreVocabularyEntry({
    required this.rank,
    required this.product,
    required this.aliases,
    required this.candidate,
    required this.indicFoldedName,
    required this.soundexCode,
    required this.metaphoneCode,
    required this.selfCheckScore,
    required this.selfCheckMatchedTerm,
  });

  final int rank;
  final ProductRow product;
  final List<ProductAliasRow> aliases;
  final VoiceProductCandidate candidate;
  final String indicFoldedName;
  final String soundexCode;
  final String metaphoneCode;
  final int selfCheckScore;
  final String? selfCheckMatchedTerm;

  bool get hasSpokenHints =>
      aliases.isNotEmpty ||
      (product.localName != null && product.localName!.trim().isNotEmpty);

  int get selfCheckPercent => ((selfCheckScore * 100) ~/ 105).clamp(0, 100);
}

/// Live recognition & phonetic confidence preview for a spoken or typed test phrase (`Phase 141`).
class VocabularyConfidencePreview {
  const VocabularyConfidencePreview({
    required this.rawPhrase,
    required this.canonicalPhrase,
    required this.detectedLanguage,
    required this.nluResult,
    required this.extractedProductQuery,
    required this.indicFoldedQuery,
    required this.soundexQuery,
    required this.metaphoneQuery,
    required this.rankedMatches,
    required this.parsedSegment,
    required this.confidencePercent,
    required this.tier,
  });

  final String rawPhrase;
  final String canonicalPhrase;
  final VoiceLanguageTag detectedLanguage;
  final VoiceNluResult nluResult;
  final String extractedProductQuery;
  final String indicFoldedQuery;
  final String soundexQuery;
  final String metaphoneQuery;
  final List<PhoneticMatchResult> rankedMatches;
  final VoiceSegmentResult? parsedSegment;

  /// Overall normalized confidence percentage in `0 .. 100`.
  final int confidencePercent;
  final VocabularyConfidenceTier tier;

  PhoneticMatchResult? get topMatch =>
      rankedMatches.isEmpty ? null : rankedMatches.first;
}

/// Summary of running a live recognition sweep across the shop's Top-20 products (`Phase 141`).
class Top20BatchVerificationReport {
  const Top20BatchVerificationReport({
    required this.totalTested,
    required this.matchedCount,
    required this.strongCount,
    required this.averageConfidencePercent,
    required this.results,
  });

  final int totalTested;
  final int matchedCount;
  final int strongCount;
  final int averageConfidencePercent;
  final List<({StoreVocabularyEntry entry, String probePhrase, int confidencePercent})>
      results;
}

/// Filter modes for inspecting the shop's Top-20 vocabulary list (`Phase 141`).
enum VocabularyFilterMode {
  allTop20('Top 20 All'),
  needsAliases('Needs Nickname'),
  hasAliases('Trained');

  const VocabularyFilterMode(this.label);

  final String label;
}

/// Pure-Dart voice training, alias coverage, and live confidence evaluator (`Phase 141`).
abstract final class VoiceVocabularyAnalyzer {
  static const int topCatalogLimit = 20;

  static const List<String> quickSamplePhrases = <String>[
    '2 kilo cheeni',
    'ek pao toor daal',
    '50 rupaye sarso tel',
    'aadha litre doodh',
    '1 pack parle g',
  ];

  /// Builds the shop's active catalog candidate list paired with persisted `product_aliases`.
  static List<VoiceProductCandidate> buildCandidates({
    required List<ProductRow> products,
    required List<ProductAliasRow> aliases,
  }) {
    final aliasesByProduct = <int, List<String>>{};
    for (final alias in aliases) {
      aliasesByProduct
          .putIfAbsent(alias.productId, () => <String>[])
          .add(alias.alias);
    }

    return products
        .where((ProductRow p) => p.active)
        .map(
          (ProductRow product) => VoiceProductCandidate(
            product: product,
            aliases: List<String>.unmodifiable(
              aliasesByProduct[product.id] ?? const <String>[],
            ),
          ),
        )
        .toList(growable: false);
  }

  /// Selects the Top [limit] active catalog items ordered by sales readiness /
  /// richness and alphabetical tie-breaker, attaching alias rows & self-test score.
  static List<StoreVocabularyEntry> buildTopVocabularyEntries({
    required List<ProductRow> products,
    required List<ProductAliasRow> aliases,
    int limit = topCatalogLimit,
  }) {
    final activeProducts = products
        .where((ProductRow p) => p.active)
        .toList(growable: true)
      ..sort((ProductRow a, ProductRow b) {
        // Prioritize stocked everyday kirana movers, then deterministic alphabetical order.
        final aHasLocal =
            a.localName != null && a.localName!.trim().isNotEmpty ? 1 : 0;
        final bHasLocal =
            b.localName != null && b.localName!.trim().isNotEmpty ? 1 : 0;
        if (bHasLocal != aHasLocal) return bHasLocal.compareTo(aHasLocal);
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    final aliasRowsByProduct = <int, List<ProductAliasRow>>{};
    for (final row in aliases) {
      aliasRowsByProduct
          .putIfAbsent(row.productId, () => <ProductAliasRow>[])
          .add(row);
    }
    for (final list in aliasRowsByProduct.values) {
      list.sort(
        (ProductAliasRow a, ProductAliasRow b) =>
            a.alias.toLowerCase().compareTo(b.alias.toLowerCase()),
      );
    }

    final topProducts = activeProducts.take(limit).toList(growable: false);
    final allCandidates = buildCandidates(products: products, aliases: aliases);

    final entries = <StoreVocabularyEntry>[];
    for (var i = 0; i < topProducts.length; i++) {
      final product = topProducts[i];
      final productAliases = List<ProductAliasRow>.unmodifiable(
        aliasRowsByProduct[product.id] ?? const <ProductAliasRow>[],
      );
      final candidate = VoiceProductCandidate(
        product: product,
        aliases: productAliases
            .map((ProductAliasRow r) => r.alias)
            .toList(growable: false),
      );

      final probeTerm = productAliases.isNotEmpty
          ? productAliases.first.alias
          : (product.localName != null && product.localName!.trim().isNotEmpty
              ? product.localName!.trim()
              : product.name);
      final ranked = PhoneticMatcher.rankCatalog(
        query: probeTerm,
        candidates: allCandidates,
        minimumThreshold: 60,
      );
      final selfHit = ranked.where(
        (PhoneticMatchResult m) => m.candidate.product.id == product.id,
      );
      final topSelf = selfHit.isEmpty ? null : selfHit.first;

      final firstWord = VoiceNumberLexicon.normalizeText(product.name)
          .split(' ')
          .firstWhere((String w) => w.isNotEmpty, orElse: () => '');

      entries.add(
        StoreVocabularyEntry(
          rank: i + 1,
          product: product,
          aliases: productAliases,
          candidate: candidate,
          indicFoldedName: PhoneticMatcher.indicFold(product.name),
          soundexCode: PhoneticMatcher.soundex(firstWord),
          metaphoneCode: PhoneticMatcher.metaphone(firstWord),
          selfCheckScore: topSelf?.score ?? 0,
          selfCheckMatchedTerm: topSelf?.matchedTerm,
        ),
      );
    }
    return List<StoreVocabularyEntry>.unmodifiable(entries);
  }

  /// Evaluates [rawPhrase] through [MultilingualNlu], [VoicePhraseParser], and
  /// [PhoneticMatcher] returning an exact confidence preview (`Phase 141`).
  static VocabularyConfidencePreview evaluatePhrase({
    required String rawPhrase,
    required List<VoiceProductCandidate> candidates,
  }) {
    final trimmed = rawPhrase.trim();
    if (trimmed.isEmpty) {
      final emptyNlu = MultilingualNlu.parse('', candidates: candidates);
      return VocabularyConfidencePreview(
        rawPhrase: rawPhrase,
        canonicalPhrase: '',
        detectedLanguage: VoiceLanguageTag.english,
        nluResult: emptyNlu,
        extractedProductQuery: '',
        indicFoldedQuery: '',
        soundexQuery: '',
        metaphoneQuery: '',
        rankedMatches: const <PhoneticMatchResult>[],
        parsedSegment: null,
        confidencePercent: 0,
        tier: VocabularyConfidenceTier.weak,
      );
    }

    final nlu = MultilingualNlu.parse(trimmed, candidates: candidates);
    final canonical =
        nlu.canonicalTranscript.isEmpty ? trimmed : nlu.canonicalTranscript;

    String? slotTerm;
    for (final slot in nlu.slots) {
      if ((slot.itemQueryTerm ?? '').trim().isNotEmpty) {
        slotTerm = slot.itemQueryTerm!.trim();
        break;
      }
    }

    final parsedSeg = candidates.isEmpty
        ? null
        : VoicePhraseParser.parseSingle(canonical, candidates: candidates);

    String queryForPhonetics = slotTerm ?? '';
    if (queryForPhonetics.isEmpty && parsedSeg is VoiceParsedSegment) {
      queryForPhonetics = parsedSeg.spokenProductTerm;
    } else if (queryForPhonetics.isEmpty &&
        parsedSeg is VoiceChoiceSegment) {
      queryForPhonetics = parsedSeg.spokenProductTerm;
    } else if (queryForPhonetics.isEmpty &&
        parsedSeg is AmbiguousVoiceSegment &&
        (parsedSeg.spokenProductTerm ?? '').trim().isNotEmpty) {
      queryForPhonetics = parsedSeg.spokenProductTerm!.trim();
    }
    if (queryForPhonetics.isEmpty) {
      queryForPhonetics = _stripQuantityWordsFallback(canonical);
    }

    final ranked = PhoneticMatcher.rankCatalog(
      query: queryForPhonetics,
      candidates: candidates,
      minimumThreshold: 60,
    );

    final folded = PhoneticMatcher.indicFold(queryForPhonetics);
    final firstToken = VoiceNumberLexicon.normalizeText(queryForPhonetics)
        .split(' ')
        .firstWhere((String w) => w.isNotEmpty, orElse: () => '');

    var percent = 0;
    if (ranked.isNotEmpty) {
      final topScorePercent =
          ((ranked.first.score * 100) ~/ 105).clamp(0, 100);
      final nluPercent = (nlu.confidenceBps ~/ 100).clamp(0, 100);
      if (parsedSeg is VoiceParsedSegment) {
        percent = ((topScorePercent * 7 + nluPercent * 3) ~/ 10).clamp(0, 100);
      } else {
        percent = topScorePercent;
      }
    } else if (nlu.intentKind == VoiceNluIntentKind.draftCommand ||
        nlu.intentKind == VoiceNluIntentKind.khataLookup) {
      percent = (nlu.confidenceBps ~/ 100).clamp(0, 100);
    } else {
      percent = (nlu.confidenceBps ~/ 250).clamp(0, 45);
    }

    return VocabularyConfidencePreview(
      rawPhrase: trimmed,
      canonicalPhrase: canonical,
      detectedLanguage: nlu.language,
      nluResult: nlu,
      extractedProductQuery: queryForPhonetics,
      indicFoldedQuery: folded,
      soundexQuery: PhoneticMatcher.soundex(firstToken),
      metaphoneQuery: PhoneticMatcher.metaphone(firstToken),
      rankedMatches: ranked.take(5).toList(growable: false),
      parsedSegment: parsedSeg,
      confidencePercent: percent,
      tier: VocabularyConfidenceTier.fromPercent(percent),
    );
  }

  /// Runs automated Top-20 self-verification using each product's primary nickname
  /// or local name wrapped in a realistic spoken quantity phrase (`Phase 141`).
  static Top20BatchVerificationReport runTop20SelfCheck({
    required List<StoreVocabularyEntry> entries,
    required List<VoiceProductCandidate> allCandidates,
  }) {
    if (entries.isEmpty) {
      return const Top20BatchVerificationReport(
        totalTested: 0,
        matchedCount: 0,
        strongCount: 0,
        averageConfidencePercent: 0,
        results: <({
          StoreVocabularyEntry entry,
          String probePhrase,
          int confidencePercent,
        })>[],
      );
    }

    var matched = 0;
    var strong = 0;
    var totalConfidence = 0;
    final perItem = <({
      StoreVocabularyEntry entry,
      String probePhrase,
      int confidencePercent,
    })>[];

    for (final entry in entries) {
      final spokenLabel = entry.aliases.isNotEmpty
          ? entry.aliases.first.alias
          : (entry.product.localName != null &&
                  entry.product.localName!.trim().isNotEmpty
              ? entry.product.localName!.trim()
              : entry.product.name);
      final probePhrase = switch (ProductUnit.fromDbValue(entry.product.unit)) {
        ProductUnit.kg => '1 kilo $spokenLabel',
        ProductUnit.litre => '1 litre $spokenLabel',
        ProductUnit.piece => '2 $spokenLabel',
      };
      final preview = evaluatePhrase(
        rawPhrase: probePhrase,
        candidates: allCandidates,
      );
      final hitTop = preview.topMatch?.candidate.product.id == entry.product.id;
      final scorePercent = hitTop ? preview.confidencePercent : 0;
      if (hitTop && scorePercent >= 76) matched += 1;
      if (hitTop && scorePercent >= 90) strong += 1;
      totalConfidence += scorePercent;
      perItem.add(
        (
          entry: entry,
          probePhrase: probePhrase,
          confidencePercent: scorePercent,
        ),
      );
    }

    return Top20BatchVerificationReport(
      totalTested: entries.length,
      matchedCount: matched,
      strongCount: strong,
      averageConfidencePercent: totalConfidence ~/ entries.length,
      results: List.unmodifiable(perItem),
    );
  }

  /// Parses comma/newline-separated nickname batches into trimmed unique strings.
  static List<String> parseNicknameBatch(String rawInput) {
    final seen = <String>{};
    final out = <String>[];
    for (final part in rawInput.split(RegExp(r'[,\n;]+'))) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final lower = trimmed.toLowerCase();
      if (seen.add(lower)) {
        out.add(trimmed);
      }
    }
    return List<String>.unmodifiable(out);
  }

  static String _stripQuantityWordsFallback(String canonical) {
    final tokens = VoiceNumberLexicon.tokenize(canonical);
    final qty = VoiceNumberLexicon.extractQuantity(tokens);
    final budget = VoiceNumberLexicon.extractBudget(tokens);
    final skip = qty?.consumedTokenIndices ??
        budget?.consumedTokenIndices ??
        const <int>{};
    final kept = <String>[];
    for (var i = 0; i < tokens.length; i++) {
      if (skip.contains(i)) continue;
      kept.add(tokens[i]);
    }
    return kept.join(' ').trim();
  }
}

/// Shopkeeper-facing Voice Training & Store-Vocabulary Booster workspace (`Phase 141`).
///
/// Lets shopkeepers inspect their Top-20 active catalog items, attach regional
/// spoken nicknames (`product_aliases`), test live voice/text phrases, and audit
/// phonetic recognition confidence scores before busy counter hours.
class VoiceVocabularyScreen extends ConsumerStatefulWidget {
  const VoiceVocabularyScreen({super.key});

  @override
  ConsumerState<VoiceVocabularyScreen> createState() =>
      _VoiceVocabularyScreenState();
}

class _VoiceVocabularyScreenState extends ConsumerState<VoiceVocabularyScreen> {
  final TextEditingController _livePhraseController = TextEditingController();
  final TextEditingController _catalogFilterController = TextEditingController();

  VocabularyFilterMode _filterMode = VocabularyFilterMode.allTop20;
  String _liveTestPhrase = VoiceVocabularyAnalyzer.quickSamplePhrases.first;
  String _catalogFilter = '';
  bool _isListeningMic = false;
  Top20BatchVerificationReport? _batchReport;
  String? _micFeedback;

  @override
  void initState() {
    super.initState();
    _livePhraseController.text = _liveTestPhrase;
  }

  @override
  void dispose() {
    _livePhraseController.dispose();
    _catalogFilterController.dispose();
    super.dispose();
  }

  Future<void> _toggleMicTest() async {
    final speech = ref.read(speechRecognizerServiceProvider);
    if (_isListeningMic) {
      try {
        final outcome = await speech.stopListening();
        if (!mounted) return;
        final finalText = outcome?.transcript.trim() ?? '';
        setState(() {
          _isListeningMic = false;
          if (finalText.isNotEmpty) {
            _liveTestPhrase = finalText;
            _livePhraseController.text = _liveTestPhrase;
          } else if (speech.errorMessage != null) {
            _micFeedback = speech.errorMessage;
          }
        });
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _isListeningMic = false;
          _micFeedback = error.toString();
        });
      }
      return;
    }

    setState(() {
      _micFeedback = null;
      _isListeningMic = true;
    });
    try {
      final started = await speech.startListening(localeId: 'hi_IN');
      if (!mounted) return;
      if (!started) {
        setState(() {
          _isListeningMic = false;
          _micFeedback = speech.errorMessage ??
              'Microphone unavailable on this device. Type any phrase below to test offline confidence.';
        });
        return;
      }
      final partial = speech.partialTranscript.trim();
      if (partial.isNotEmpty) {
        setState(() {
          _liveTestPhrase = partial;
          _livePhraseController.text = _liveTestPhrase;
        });
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _isListeningMic = false;
        _micFeedback =
            'Microphone unavailable ($error). Type any phrase below to test offline confidence.';
      });
    }
  }

  Future<void> _openAddNicknameDialog(
    BuildContext context,
    ProductRow product, {
    String? prefilledNickname,
  }) async {
    final added = await showDialog<List<String>>(
      context: context,
      builder: (BuildContext _) => _AddNicknameDialog(
        product: product,
        prefilledNickname: prefilledNickname,
        onSaveBatch: ({
          required List<String> aliases,
          required String language,
        }) async {
          final repo = ref.read(productRepositoryProvider);
          for (final alias in aliases) {
            await repo.addAlias(
              productId: product.id,
              alias: alias,
              language: language,
            );
          }
        },
      ),
    );
    if (added != null && added.isNotEmpty && context.mounted) {
      ref.invalidate(_allAliasesProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Saved ${added.length} nickname${added.length == 1 ? '' : 's'} for ${product.name}.',
          ),
        ),
      );
    }
  }

  Future<void> _deleteAlias(
    BuildContext context,
    ProductAliasRow aliasRow,
  ) async {
    await ref.read(productRepositoryProvider).deleteAlias(aliasRow.id);
    ref.invalidate(_allAliasesProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Removed alias "${aliasRow.alias}".')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final productsAsync = ref.watch(allProductsProvider);
    final aliasesAsync = ref.watch(_allAliasesProvider);

    return SettingsWaveScaffold(
      title: 'Voice Training & Vocabulary',
      subtitle: 'Test top 20 nicknames & live recognition confidence.',
      body: productsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            child: Text('Could not load catalog: $error'),
          ),
        ),
        data: (List<ProductRow> products) {
          final aliases = aliasesAsync.asData?.value ?? const <ProductAliasRow>[];
          final candidates = VoiceVocabularyAnalyzer.buildCandidates(
            products: products,
            aliases: aliases,
          );
          final topEntries = VoiceVocabularyAnalyzer.buildTopVocabularyEntries(
            products: products,
            aliases: aliases,
          );
          final livePreview = VoiceVocabularyAnalyzer.evaluatePhrase(
            rawPhrase: _liveTestPhrase,
            candidates: candidates,
          );

          final trainedTopCount = topEntries
              .where((StoreVocabularyEntry e) => e.hasSpokenHints)
              .length;
          final coveragePercent = topEntries.isEmpty
              ? 0
              : (trainedTopCount * 100) ~/ topEntries.length;

          final queryLower = _catalogFilter.trim().toLowerCase();
          final visibleEntries = topEntries.where((StoreVocabularyEntry entry) {
            final passesMode = switch (_filterMode) {
              VocabularyFilterMode.allTop20 => true,
              VocabularyFilterMode.needsAliases => entry.aliases.isEmpty,
              VocabularyFilterMode.hasAliases => entry.aliases.isNotEmpty,
            };
            if (!passesMode) return false;
            if (queryLower.isEmpty) return true;
            return entry.product.name.toLowerCase().contains(queryLower) ||
                (entry.product.localName?.toLowerCase().contains(queryLower) ??
                    false) ||
                entry.aliases.any(
                  (ProductAliasRow a) =>
                      a.alias.toLowerCase().contains(queryLower),
                );
          }).toList(growable: false);

          return ListView(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            children: <Widget>[
              _VocabularySummaryBanner(
                topCount: topEntries.length,
                trainedTopCount: trainedTopCount,
                totalAliases: aliases.length,
                coveragePercent: coveragePercent,
                onRunSelfCheck: topEntries.isEmpty
                    ? null
                    : () {
                        setState(() {
                          _batchReport = VoiceVocabularyAnalyzer.runTop20SelfCheck(
                            entries: topEntries,
                            allCandidates: candidates,
                          );
                        });
                      },
              ),
              if (_batchReport != null) ...<Widget>[
                const SizedBox(height: AppTokens.cardGap),
                _BatchReportCard(
                  report: _batchReport!,
                  onTapProbe: (String phrase) {
                    setState(() {
                      _liveTestPhrase = phrase;
                      _livePhraseController.text = phrase;
                    });
                  },
                ),
              ],
              const SizedBox(height: AppTokens.cardGap),
              _LiveTesterCard(
                controller: _livePhraseController,
                preview: livePreview,
                isListeningMic: _isListeningMic,
                micFeedback: _micFeedback,
                onChanged: (String value) {
                  setState(() {
                    _liveTestPhrase = value;
                  });
                },
                onPickSample: (String sample) {
                  setState(() {
                    _liveTestPhrase = sample;
                    _livePhraseController.text = sample;
                  });
                },
                onToggleMic: _toggleMicTest,
                onAssignSpokenQuery: (ProductRow target) => unawaited(
                  _openAddNicknameDialog(
                    context,
                    target,
                    prefilledNickname:
                        livePreview.extractedProductQuery.isNotEmpty
                            ? livePreview.extractedProductQuery
                            : livePreview.rawPhrase,
                  ),
                ),
                allActiveProducts: products
                    .where((ProductRow p) => p.active)
                    .toList(growable: false),
              ),
              const SizedBox(height: AppTokens.cardGap),
              _Top20CatalogHeader(
                filterController: _catalogFilterController,
                filterMode: _filterMode,
                visibleCount: visibleEntries.length,
                totalTopCount: topEntries.length,
                onModeChanged: (VocabularyFilterMode mode) {
                  setState(() => _filterMode = mode);
                },
                onSearchChanged: (String text) {
                  setState(() => _catalogFilter = text);
                },
              ),
              const SizedBox(height: AppTokens.spaceSm),
              if (visibleEntries.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(AppTokens.spaceLg),
                    child: Text(
                      'No top-20 items match the active filter. Add catalog products or clear search.',
                    ),
                  ),
                )
              else
                ...visibleEntries.map(
                  (StoreVocabularyEntry entry) => Padding(
                    padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                    child: _TopProductVocabularyCard(
                      entry: entry,
                      onAddNickname: () => unawaited(
                        _openAddNicknameDialog(context, entry.product),
                      ),
                      onTestInLivePreview: () {
                        final spoken = entry.aliases.isNotEmpty
                            ? entry.aliases.first.alias
                            : (entry.product.localName?.trim().isNotEmpty == true
                                ? entry.product.localName!.trim()
                                : entry.product.name);
                        final unitPhrase = switch (
                            ProductUnit.fromDbValue(entry.product.unit)) {
                          ProductUnit.kg => '1 kilo $spoken',
                          ProductUnit.litre => '1 litre $spoken',
                          ProductUnit.piece => '2 $spoken',
                        };
                        setState(() {
                          _liveTestPhrase = unitPhrase;
                          _livePhraseController.text = unitPhrase;
                        });
                      },
                      onDeleteAlias: (ProductAliasRow row) =>
                          unawaited(_deleteAlias(context, row)),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

final _allAliasesProvider = FutureProvider.autoDispose<List<ProductAliasRow>>(
  (Ref ref) => ref.watch(productRepositoryProvider).listAllAliases(),
);

class _VocabularySummaryBanner extends StatelessWidget {
  const _VocabularySummaryBanner({
    required this.topCount,
    required this.trainedTopCount,
    required this.totalAliases,
    required this.coveragePercent,
    required this.onRunSelfCheck,
  });

  final int topCount;
  final int trainedTopCount;
  final int totalAliases;
  final int coveragePercent;
  final VoidCallback? onRunSelfCheck;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const ValueKey<String>('vocab_summary_card'),
      elevation: 0,
      color: AppColors.primarySoft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        side: const BorderSide(color: AppColors.primaryBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(
                  Icons.graphic_eq_rounded,
                  color: AppColors.primary,
                ),
                const SizedBox(width: AppTokens.spaceSm),
                const Expanded(
                  child: Text(
                    'Store-Vocabulary Booster (Top 20)',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.spaceSm,
                    vertical: AppTokens.spaceXs,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                    border: Border.all(color: AppColors.primaryBorder),
                  ),
                  child: Text(
                    '$coveragePercent% Trained',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              '$trainedTopCount of $topCount top products have local spoken names '
              '• $totalAliases saved nicknames',
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey<String>('vocab_batch_selfcheck_btn'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(double.infinity, AppTokens.minTouchTarget),
                ),
                onPressed: onRunSelfCheck,
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Run Top-20 Recognition Self-Check'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BatchReportCard extends StatelessWidget {
  const _BatchReportCard({
    required this.report,
    required this.onTapProbe,
  });

  final Top20BatchVerificationReport report;
  final ValueChanged<String> onTapProbe;

  @override
  Widget build(BuildContext context) {
    final weakOnes = report.results
        .where((r) => r.confidencePercent < 90)
        .take(5)
        .toList(growable: false);

    return Card(
      key: const ValueKey<String>('vocab_batch_report_card'),
      elevation: 0,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceXs,
              children: <Widget>[
                const Text(
                  'Top-20 Self-Check Scorecard',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
                Text(
                  '${report.matchedCount}/${report.totalTested} matched • Avg ${report.averageConfidencePercent}%',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              'Strong (>=90%): ${report.strongCount}/${report.totalTested}',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            if (weakOnes.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              const Text(
                'Tap any low-confidence item to inspect in Live Tester:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: AppTokens.spaceXs),
              Wrap(
                spacing: AppTokens.spaceXs,
                runSpacing: AppTokens.spaceXs,
                children: weakOnes
                    .map(
                      (r) => ActionChip(
                        label: Text(
                          '${r.entry.product.name} (${r.confidencePercent}%)',
                        ),
                        onPressed: () => onTapProbe(r.probePhrase),
                      ),
                    )
                    .toList(growable: false),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LiveTesterCard extends StatelessWidget {
  const _LiveTesterCard({
    required this.controller,
    required this.preview,
    required this.isListeningMic,
    required this.micFeedback,
    required this.onChanged,
    required this.onPickSample,
    required this.onToggleMic,
    required this.onAssignSpokenQuery,
    required this.allActiveProducts,
  });

  final TextEditingController controller;
  final VocabularyConfidencePreview preview;
  final bool isListeningMic;
  final String? micFeedback;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onPickSample;
  final VoidCallback onToggleMic;
  final ValueChanged<ProductRow> onAssignSpokenQuery;
  final List<ProductRow> allActiveProducts;

  @override
  Widget build(BuildContext context) {
    final tierColor = switch (preview.tier) {
      VocabularyConfidenceTier.strong => AppColors.primary,
      VocabularyConfidenceTier.fuzzy => AppColors.warning,
      VocabularyConfidenceTier.weak => AppColors.danger,
    };
    final tierBg = switch (preview.tier) {
      VocabularyConfidenceTier.strong => AppColors.primarySoft,
      VocabularyConfidenceTier.fuzzy => AppColors.warningSoft,
      VocabularyConfidenceTier.weak => AppColors.dangerSoft,
    };

    return Card(
      key: const ValueKey<String>('vocab_confidence_preview'),
      elevation: 0,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Expanded(
                  child: Text(
                    'Live Recognition & Confidence Preview',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('vocab_mic_test_btn'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, AppTokens.minTouchTarget),
                  ),
                  onPressed: onToggleMic,
                  icon: Icon(
                    isListeningMic ? Icons.stop_circle_outlined : Icons.mic_none,
                    color: isListeningMic ? AppColors.danger : AppColors.primary,
                  ),
                  label: Text(isListeningMic ? 'Stop Mic' : 'Mic Test'),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('vocab_live_phrase_input'),
              controller: controller,
              onChanged: onChanged,
              decoration: InputDecoration(
                labelText: 'Type or speak shop phrase',
                hintText: 'e.g. 2 kilo cheeni, ek pao toor daal',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: controller.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear phrase',
                        onPressed: () {
                          controller.clear();
                          onChanged('');
                        },
                        icon: const Icon(Icons.clear),
                      ),
                border: const OutlineInputBorder(),
              ),
            ),
            if (micFeedback != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                micFeedback!,
                style: const TextStyle(fontSize: 12, color: AppColors.warning),
              ),
            ],
            const SizedBox(height: AppTokens.spaceSm),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: VoiceVocabularyAnalyzer.quickSamplePhrases
                    .map(
                      (String sample) => Padding(
                        padding: const EdgeInsets.only(right: AppTokens.spaceXs),
                        child: ActionChip(
                          label: Text(sample),
                          onPressed: () => onPickSample(sample),
                        ),
                      ),
                    )
                    .toList(growable: false),
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              decoration: BoxDecoration(
                color: tierBg,
                borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                border: Border.all(color: tierColor.withAlpha(90)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '${preview.tier.label} • ${preview.confidencePercent}%',
                          key: const ValueKey<String>(
                            'vocab_confidence_score_label',
                          ),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: tierColor,
                          ),
                        ),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(preview.detectedLanguage.displayName),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.spaceXs),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: preview.confidencePercent / 100.0,
                      minHeight: 8,
                      color: tierColor,
                      backgroundColor: AppColors.surface,
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                  Text(
                    'Intent: ${preview.nluResult.intentKind.name}'
                    '${preview.extractedProductQuery.isEmpty ? '' : ' • Query: "${preview.extractedProductQuery}"'}'
                    '${preview.indicFoldedQuery.isEmpty ? '' : ' • Fold: ${preview.indicFoldedQuery}'}'
                    '${preview.soundexQuery.isEmpty ? '' : ' • Soundex: ${preview.soundexQuery}'}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (preview.rankedMatches.isNotEmpty) ...<Widget>[
                    const SizedBox(height: AppTokens.spaceSm),
                    ...preview.rankedMatches.take(3).map(
                      (PhoneticMatchResult m) {
                        final pct = ((m.score * 100) ~/ 105).clamp(0, 100);
                        return Padding(
                          padding: const EdgeInsets.only(top: AppTokens.spaceXs),
                          child: Row(
                            children: <Widget>[
                              const Icon(
                                Icons.check_circle_outline,
                                size: 16,
                                color: AppColors.primary,
                              ),
                              const SizedBox(width: AppTokens.spaceXs),
                              Expanded(
                                child: Text(
                                  '${m.candidate.product.name} via "${m.matchedTerm}" (${m.kind.name})',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                '$pct%',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ] else if (preview.extractedProductQuery.isNotEmpty &&
                      allActiveProducts.isNotEmpty) ...<Widget>[
                    const SizedBox(height: AppTokens.spaceSm),
                    const Text(
                      'No catalog product matched above 60% phonetic confidence.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.danger,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceXs),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        key: const ValueKey<String>(
                          'vocab_teach_unmatched_btn',
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, AppTokens.minTouchTarget),
                        ),
                        onPressed: () async {
                          final picked = await _pickProductForTeaching(
                            context,
                            allActiveProducts,
                          );
                          if (picked != null) {
                            onAssignSpokenQuery(picked);
                          }
                        },
                        icon: const Icon(Icons.add_circle_outline),
                        label: Text(
                          'Teach "${preview.extractedProductQuery}" to a Product',
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<ProductRow?> _pickProductForTeaching(
    BuildContext context,
    List<ProductRow> products,
  ) {
    return showDialog<ProductRow>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text(
            'Assign Nickname to Product',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
            ),
          ),
          content: SizedBox(
            width: double.maxFinite,
            height: 300,
            child: ListView.builder(
              itemCount: products.length,
              itemBuilder: (BuildContext _, int index) {
                final item = products[index];
                return ListTile(
                  title: Text(item.name),
                  subtitle: Text(PaiseFormatter.format(item.pricePaise)),
                  onTap: () => Navigator.of(dialogContext).pop(item),
                );
              },
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );
  }
}

class _Top20CatalogHeader extends StatelessWidget {
  const _Top20CatalogHeader({
    required this.filterController,
    required this.filterMode,
    required this.visibleCount,
    required this.totalTopCount,
    required this.onModeChanged,
    required this.onSearchChanged,
  });

  final TextEditingController filterController;
  final VocabularyFilterMode filterMode;
  final int visibleCount;
  final int totalTopCount;
  final ValueChanged<VocabularyFilterMode> onModeChanged;
  final ValueChanged<String> onSearchChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Expanded(
              child: Text(
                'Top 20 Store Products & Nicknames',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              'Showing $visibleCount / $totalTopCount',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTokens.spaceSm),
        TextField(
          key: const ValueKey<String>('vocab_catalog_filter_input'),
          controller: filterController,
          onChanged: onSearchChanged,
          decoration: const InputDecoration(
            hintText: 'Filter top 20 items or aliases...',
            prefixIcon: Icon(Icons.filter_list),
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: AppTokens.spaceSm),
        Wrap(
          spacing: AppTokens.spaceSm,
          children: VocabularyFilterMode.values
              .map(
                (VocabularyFilterMode mode) => ChoiceChip(
                  key: ValueKey<String>('vocab_filter_${mode.name}'),
                  label: Text(mode.label),
                  selected: filterMode == mode,
                  onSelected: (_) => onModeChanged(mode),
                ),
              )
              .toList(growable: false),
        ),
      ],
    );
  }
}

class _TopProductVocabularyCard extends StatelessWidget {
  const _TopProductVocabularyCard({
    required this.entry,
    required this.onAddNickname,
    required this.onTestInLivePreview,
    required this.onDeleteAlias,
  });

  final StoreVocabularyEntry entry;
  final VoidCallback onAddNickname;
  final VoidCallback onTestInLivePreview;
  final ValueChanged<ProductAliasRow> onDeleteAlias;

  @override
  Widget build(BuildContext context) {
    final unit = ProductUnit.fromDbValue(entry.product.unit);
    final scoreColor = entry.selfCheckPercent >= 90
        ? AppColors.primary
        : (entry.selfCheckPercent >= 76
            ? AppColors.warning
            : AppColors.danger);

    return Card(
      key: ValueKey<String>('vocab_product_card_${entry.product.id}'),
      elevation: 0,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        side: const BorderSide(color: AppColors.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                CircleAvatar(
                  radius: 16,
                  backgroundColor: AppColors.surfaceMuted,
                  child: Text(
                    '#${entry.rank}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        entry.product.name,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${PaiseFormatter.format(entry.product.pricePaise)}${unit.rateSuffix}'
                        '${entry.product.localName != null && entry.product.localName!.trim().isNotEmpty ? ' • ${entry.product.localName}' : ''}'
                        '${entry.soundexCode.isEmpty ? '' : ' • Soundex ${entry.soundexCode}'}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.spaceSm,
                    vertical: AppTokens.spaceXs,
                  ),
                  decoration: BoxDecoration(
                    color: scoreColor.withAlpha(24),
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  ),
                  child: Text(
                    '${entry.selfCheckPercent}%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: scoreColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            if (entry.aliases.isEmpty)
              const Text(
                'No custom spoken nicknames yet. Add regional names like Hinglish or local terms.',
                style: TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: AppColors.textSecondary,
                ),
              )
            else
              Wrap(
                spacing: AppTokens.spaceXs,
                runSpacing: AppTokens.spaceXs,
                children: entry.aliases
                    .map(
                      (ProductAliasRow aliasRow) => InputChip(
                        key: ValueKey<String>(
                          'vocab_alias_chip_${aliasRow.id}',
                        ),
                        label: Text('${aliasRow.alias} (${aliasRow.language})'),
                        deleteIcon: Icon(
                          Icons.close,
                          key: ValueKey<String>(
                            'vocab_alias_delete_${aliasRow.id}',
                          ),
                          size: 18,
                        ),
                        onDeleted: () => onDeleteAlias(aliasRow),
                      ),
                    )
                    .toList(growable: false),
              ),
            const SizedBox(height: AppTokens.spaceSm),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    key: ValueKey<String>('vocab_test_btn_${entry.product.id}'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, AppTokens.minTouchTarget),
                    ),
                    onPressed: onTestInLivePreview,
                    icon: const Icon(Icons.play_arrow_outlined),
                    label: const Text('Test'),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: FilledButton.tonalIcon(
                    key: ValueKey<String>(
                      'vocab_add_alias_btn_${entry.product.id}',
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, AppTokens.minTouchTarget),
                    ),
                    onPressed: onAddNickname,
                    icon: const Icon(Icons.add),
                    label: const Text('Add Nickname'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AddNicknameDialog extends StatefulWidget {
  const _AddNicknameDialog({
    required this.product,
    required this.onSaveBatch,
    this.prefilledNickname,
  });

  final ProductRow product;
  final String? prefilledNickname;
  final Future<void> Function({
    required List<String> aliases,
    required String language,
  }) onSaveBatch;

  @override
  State<_AddNicknameDialog> createState() => _AddNicknameDialogState();
}

class _AddNicknameDialogState extends State<_AddNicknameDialog> {
  final TextEditingController _inputController = TextEditingController();
  String _language = 'hi';
  bool _saving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    if (widget.prefilledNickname != null &&
        widget.prefilledNickname!.trim().isNotEmpty) {
      _inputController.text = widget.prefilledNickname!.trim();
    }
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final batch = VoiceVocabularyAnalyzer.parseNicknameBatch(_inputController.text);
    if (batch.isEmpty) {
      setState(() {
        _errorText = 'Enter at least one spoken nickname.';
      });
      return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      await widget.onSaveBatch(aliases: batch, language: _language);
      if (mounted) {
        Navigator.of(context).pop(batch);
      }
    } on AppFailure catch (err) {
      if (mounted) {
        setState(() {
          _saving = false;
          _errorText = err.message;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _errorText = 'Could not save alias: $error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final parsedPreview =
        VoiceVocabularyAnalyzer.parseNicknameBatch(_inputController.text);
    final foldedPreview = parsedPreview
        .map(PhoneticMatcher.indicFold)
        .where((String s) => s.isNotEmpty)
        .join(', ');

    return AlertDialog(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'Add Nickname • ${widget.product.name}',
        style: const TextStyle(
          fontWeight: FontWeight.w800,
          color: AppColors.primary,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('vocab_alias_input'),
              controller: _inputController,
              autofocus: true,
              onChanged: (_) => setState(() => _errorText = null),
              decoration: InputDecoration(
                labelText: 'Spoken nickname(s)',
                hintText: 'e.g. chini, sakkar, mithas',
                helperText: 'Separate multiple nicknames with commas',
                errorText: _errorText,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: AppTokens.spaceMd),
            SegmentedButton<String>(
              key: const ValueKey<String>('vocab_alias_lang_toggle'),
              segments: const <ButtonSegment<String>>[
                ButtonSegment<String>(value: 'hi', label: Text('Hindi / Local')),
                ButtonSegment<String>(value: 'en', label: Text('English')),
              ],
              selected: <String>{_language},
              onSelectionChanged: _saving
                  ? null
                  : (Set<String> next) {
                      if (next.isNotEmpty) {
                        setState(() => _language = next.first);
                      }
                    },
            ),
            if (foldedPreview.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              Text(
                'Phonetic key: $foldedPreview',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('vocab_alias_save_btn'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(88, AppTokens.minTouchTarget),
          ),
          onPressed: _saving ? null : () => unawaited(_submit()),
          child: Text(_saving ? 'Saving...' : 'Save Nickname'),
        ),
      ],
    );
  }
}
