// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/domain/voice/multilingual_nlu.dart';
import 'package:billbench/domain/voice/phonetic_matcher.dart';
import 'package:billbench/domain/voice/voice_number_lexicon.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';

/// Ranked Khata customer option returned by [KhataVoiceIntentParser] (`Phase 139`).
class KhataVoiceRankedCustomer {
  const KhataVoiceRankedCustomer({
    required this.customer,
    required this.score,
  });

  final CustomerSummary customer;
  final int score;
}

/// Sealed result of parsing & resolving a voice-driven Khata query (`Phase 139`).
sealed class KhataVoiceResolution {
  const KhataVoiceResolution({required this.rawUtterance});

  final String rawUtterance;
}

/// Single unambiguous customer match paired with formatted integer-paise speech.
final class KhataVoiceCustomerMatch extends KhataVoiceResolution {
  const KhataVoiceCustomerMatch({
    required super.rawUtterance,
    required this.customer,
    required this.score,
    required this.spokenResponse,
  });

  final CustomerSummary customer;
  final int score;
  final String spokenResponse;
}

/// Multiple matching customers requiring tap disambiguation before readout.
final class KhataVoiceChoiceMatch extends KhataVoiceResolution {
  KhataVoiceChoiceMatch({
    required super.rawUtterance,
    required this.customerQuery,
    required List<KhataVoiceRankedCustomer> matches,
  }) : matches = List<KhataVoiceRankedCustomer>.unmodifiable(matches);

  final String customerQuery;
  final List<KhataVoiceRankedCustomer> matches;
}

/// Store-wide total receivables summary (`"total udhaar kitna hai"`).
final class KhataVoiceStoreTotalMatch extends KhataVoiceResolution {
  const KhataVoiceStoreTotalMatch({
    required super.rawUtterance,
    required this.totalReceivablesPaise,
    required this.owingCustomerCount,
    required this.spokenResponse,
  });

  final int totalReceivablesPaise;
  final int owingCustomerCount;
  final String spokenResponse;
}

/// Ambiguous, non-Khata, or unknown customer fallback (never guesses silently).
final class KhataVoiceAmbiguous extends KhataVoiceResolution {
  const KhataVoiceAmbiguous({
    required super.rawUtterance,
    required this.promptMessage,
    this.extractedCustomerTerm,
  });

  final String promptMessage;
  final String? extractedCustomerTerm;
}

/// Pure integer-paise TTS readout formatter for Khata balances (`Phase 139`).
abstract final class KhataVoiceTtsFormatter {
  /// Generates spoken customer balance phrase strictly from integer paise.
  static String formatCustomerBalanceSpeech(
    CustomerSummary customer, {
    String language = 'hi',
  }) {
    final name = customer.name.trim();
    final balance = customer.balancePaise;
    final amountSpeech = CounterTtsFormatter.formatAmount(
      balance.abs(),
      language: language,
    );

    if (language == 'hi') {
      if (balance > 0) {
        return '$name का बकाया $amountSpeech है';
      }
      if (balance < 0) {
        return '$name का $amountSpeech एडवांस जमा है';
      }
      return '$name का हिसाब चुकता है, कोई बकाया नहीं है';
    }

    if (balance > 0) {
      return '$name has $amountSpeech due';
    }
    if (balance < 0) {
      return '$name has $amountSpeech advance credit';
    }
    return '$name has zero balance due';
  }

  /// Generates spoken store-wide receivables readout strictly from integer paise.
  static String formatStoreReceivablesSpeech({
    required int totalReceivablesPaise,
    required int owingCustomerCount,
    String language = 'hi',
  }) {
    final amountSpeech = CounterTtsFormatter.formatAmount(
      totalReceivablesPaise,
      language: language,
    );

    if (language == 'hi') {
      if (totalReceivablesPaise <= 0 || owingCustomerCount <= 0) {
        return 'दुकान में कोई उधार बकाया नहीं है';
      }
      return '$owingCustomerCount ग्राहकों पर कुल $amountSpeech उधार बकाया है';
    }

    if (totalReceivablesPaise <= 0 || owingCustomerCount <= 0) {
      return 'No customer khata dues pending';
    }
    return '$owingCustomerCount customer${owingCustomerCount == 1 ? '' : 's'} '
        'owe a total of $amountSpeech';
  }
}

/// Parses spoken & typed Khata queries across Hindi, Marathi, Tamil, Telugu,
/// Hinglish, and English into [KhataVoiceResolution] (`Phase 139`).
abstract final class KhataVoiceIntentParser {
  static const Set<String> _storeTotalMarkers = <String>{
    'sabka',
    'sab',
    'total',
    'kul',
    'all',
    'store',
    'shop',
    'dukaan',
    'dukan',
    'sagla',
    'saglya',
    'ellam',
    'andari',
    'कुल',
    'सबका',
    'सब',
    'दुकान',
    'सगळ्यांचा',
    'மொத்த',
    'எல்லாம்',
    'మొత్తం',
  };

  static const Set<String> _khataContextHints = <String>{
    'hisab',
    'hisaab',
    'khata',
    'khate',
    'udhaar',
    'udhar',
    'udhari',
    'baki',
    'baaki',
    'bakaya',
    'kanakku',
    'lekka',
    'balance',
    'due',
    'owes',
    'owe',
    'हिसाब',
    'खाता',
    'खाते',
    'उधार',
    'बाकी',
    'बकाया',
    'கணக்கு',
    'பாக்கி',
    'ఖాతా',
    'బాకీ',
  };

  static const Set<String> _extraStopWords = <String>{
    'check',
    'batao',
    'bataiye',
    'bata',
    'dikhao',
    'show',
    'tell',
    'read',
    'bol',
    'bolo',
    'kitna',
    'kitni',
    'kiti',
    'entha',
    'evvalavu',
    'hai',
    'aahe',
    'undi',
    'ka',
    'ki',
    'ke',
    'ko',
    'cha',
    'chi',
    'che',
    'tellme',
    'please',
    'ji',
    'bhai',
    'bhaiya',
    'sahab',
    'जी',
    'भाई',
    'बताओ',
    'बताइए',
    'दिखाओ',
    'कितना',
    'है',
  };

  /// Resolves [rawUtterance] against active [customers], supporting both explicit
  /// Khata intent sentences (`"Ramesh ka hisab kitna hai"`) and direct customer
  /// name queries inside [KhataVoiceSheet] (`allowDirectCustomerName: true`).
  static KhataVoiceResolution resolve(
    String rawUtterance, {
    required List<CustomerSummary> customers,
    String spokenLanguage = 'hi',
    bool allowDirectCustomerName = true,
  }) {
    final trimmed = rawUtterance.trim();
    if (trimmed.isEmpty) {
      return KhataVoiceAmbiguous(
        rawUtterance: rawUtterance,
        promptMessage: 'Say a customer name, e.g. "Ramesh ka hisab kitna hai".',
      );
    }

    final nlu = MultilingualNlu.parse(trimmed);
    String? customerTerm;

    if (nlu.intentKind == VoiceNluIntentKind.khataLookup &&
        (nlu.khataCustomerTerm ?? '').isNotEmpty) {
      customerTerm = nlu.khataCustomerTerm!.trim();
    } else if (!allowDirectCustomerName) {
      return KhataVoiceAmbiguous(
        rawUtterance: rawUtterance,
        promptMessage:
            'Ask for a customer balance, e.g. "Ramesh ka hisab kitna hai".',
      );
    } else {
      // Reject clear item-billing utterances (`"2 kilo sugar"`, `"sugar hatao"`).
      if (nlu.intentKind == VoiceNluIntentKind.addItems ||
          nlu.intentKind == VoiceNluIntentKind.draftCommand) {
        return KhataVoiceAmbiguous(
          rawUtterance: rawUtterance,
          promptMessage:
              'That sounds like a cart item. Please say a customer name or "hisab".',
        );
      }
      customerTerm = _extractCleanCustomerTerm(trimmed);
    }

    final normalizedTerm = VoiceNumberLexicon.normalizeText(customerTerm);
    final queryTokens = normalizedTerm
        .split(' ')
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    // 1. Check store-wide total receivables query (`"total udhaar kitna hai"`).
    if (_isStoreTotalQuery(trimmed, queryTokens)) {
      var totalPaise = 0;
      var owingCount = 0;
      for (final c in customers) {
        if (c.balancePaise > 0) {
          totalPaise += c.balancePaise;
          owingCount += 1;
        }
      }
      return KhataVoiceStoreTotalMatch(
        rawUtterance: rawUtterance,
        totalReceivablesPaise: totalPaise,
        owingCustomerCount: owingCount,
        spokenResponse: KhataVoiceTtsFormatter.formatStoreReceivablesSpeech(
          totalReceivablesPaise: totalPaise,
          owingCustomerCount: owingCount,
          language: spokenLanguage,
        ),
      );
    }

    if (queryTokens.isEmpty) {
      return KhataVoiceAmbiguous(
        rawUtterance: rawUtterance,
        promptMessage: 'Which customer khata should I check?',
      );
    }

    // 2. Rank customers via exact/token match + PhoneticMatcher fallback.
    final ranked = <KhataVoiceRankedCustomer>[];
    for (final c in customers) {
      final score = _scoreCustomerName(
        normalizedQuery: normalizedTerm,
        queryTokens: queryTokens,
        customerName: c.name,
      );
      if (score != null) {
        ranked.add(KhataVoiceRankedCustomer(customer: c, score: score));
      }
    }

    if (ranked.isEmpty) {
      return KhataVoiceAmbiguous(
        rawUtterance: rawUtterance,
        extractedCustomerTerm: customerTerm,
        promptMessage: 'No saved customer matches "$customerTerm".',
      );
    }

    ranked.sort((KhataVoiceRankedCustomer a, KhataVoiceRankedCustomer b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      final byDue = b.customer.balancePaise.compareTo(a.customer.balancePaise);
      if (byDue != 0) return byDue;
      return a.customer.name.toLowerCase().compareTo(
            b.customer.name.toLowerCase(),
          );
    });

    final top = ranked.first;
    final hasStrictWinner =
        ranked.length == 1 || (top.score >= 95 && ranked[1].score < 95);

    if (hasStrictWinner) {
      return KhataVoiceCustomerMatch(
        rawUtterance: rawUtterance,
        customer: top.customer,
        score: top.score,
        spokenResponse: KhataVoiceTtsFormatter.formatCustomerBalanceSpeech(
          top.customer,
          language: spokenLanguage,
        ),
      );
    }

    return KhataVoiceChoiceMatch(
      rawUtterance: rawUtterance,
      customerQuery: customerTerm,
      matches: ranked,
    );
  }

  static bool _isStoreTotalQuery(String raw, List<String> queryTokens) {
    final rawTokens = VoiceNumberLexicon.tokenize(raw);
    var hasStoreMarker = false;
    for (final t in rawTokens) {
      if (_storeTotalMarkers.contains(t)) {
        hasStoreMarker = true;
        break;
      }
    }
    if (!hasStoreMarker) return false;
    // Ensure we don't confuse `"Total Store"` with no real leftover customer name.
    final remaining = queryTokens.where((t) => !_storeTotalMarkers.contains(t));
    return remaining.isEmpty ||
        rawTokens.any((t) => _khataContextHints.contains(t));
  }

  static String _extractCleanCustomerTerm(String raw) {
    final tokens = VoiceNumberLexicon.tokenize(raw);
    final kept = <String>[];
    for (final t in tokens) {
      if (_khataContextHints.contains(t) || _extraStopWords.contains(t)) {
        continue;
      }
      kept.add(t);
    }
    return kept.join(' ').trim();
  }

  static int? _scoreCustomerName({
    required String normalizedQuery,
    required List<String> queryTokens,
    required String customerName,
  }) {
    final cleanName = VoiceNumberLexicon.normalizeText(customerName);
    if (cleanName.isEmpty) return null;

    if (cleanName == normalizedQuery) return 105;
    if (cleanName.startsWith('$normalizedQuery ')) return 92;
    if (cleanName.startsWith(normalizedQuery)) return 88;

    final nameTokens = cleanName
        .split(RegExp(r'[\s\-_]+'))
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    // Check if query token(s) exactly match first/last name tokens (`"Ramesh"` -> `"Ramesh Verma"`).
    var exactTokenHits = 0;
    for (final qt in queryTokens) {
      if (nameTokens.any((nt) => nt == qt)) {
        exactTokenHits += 1;
      }
    }
    if (exactTokenHits == queryTokens.length) {
      // Single-token query matching `"Ramesh Verma"` gives 86 (allows choice picker if `"Ramesh Gupta"` also matches!),
      // or 96 if every name token is covered.
      return nameTokens.length == queryTokens.length ? 99 : 86;
    }

    final phonetic = PhoneticMatcher.scoreTerm(
      query: normalizedQuery,
      rawTerm: cleanName,
      minimumThreshold: 76,
    );
    return phonetic?.score;
  }
}
