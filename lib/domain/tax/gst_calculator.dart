// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef GstDirectoryProvider = Future<Directory> Function();

/// Supported Indian GST tax slabs (`Phase 75`).
enum GstSlab {
  zero(0),
  five(5),
  twelve(12),
  eighteen(18),
  twentyEight(28);

  const GstSlab(this.percent);

  final int percent;

  static GstSlab fromPercent(int value) => switch (value) {
        0 => GstSlab.zero,
        5 => GstSlab.five,
        12 => GstSlab.twelve,
        18 => GstSlab.eighteen,
        28 => GstSlab.twentyEight,
        _ => throw ValidationFailure('Unsupported GST slab: $value%.'),
      };
}

/// GST supply routing determining CGST+SGST vs IGST split.
enum GstSupplyType {
  intraState('intra'),
  interState('inter');

  const GstSupplyType(this.jsonValue);

  final String jsonValue;

  static GstSupplyType fromJson(String? raw) => switch (raw) {
        'inter' => GstSupplyType.interState,
        _ => GstSupplyType.intraState,
      };
}

/// Per-product optional HSN code and GST rate assignment.
class ProductTaxRule {
  const ProductTaxRule({
    required this.hsn,
    required this.slab,
  });

  final String hsn;
  final GstSlab slab;

  Map<String, Object?> toJson() => <String, Object?>{
        'hsn': hsn,
        'slab': slab.percent,
      };

  static ProductTaxRule fromJson(Map<String, Object?> json) {
    final hsn = (json['hsn'] as String? ?? '').trim();
    final slabRaw = json['slab'];
    final percent = slabRaw is int ? slabRaw : 0;
    return ProductTaxRule(
      hsn: hsn,
      slab: GstSlab.fromPercent(percent),
    );
  }
}

/// Persisted optional GST configuration (disabled by default).
class GstConfig {
  const GstConfig({
    this.enabled = false,
    this.gstin,
    this.supplyType = GstSupplyType.intraState,
    this.taxInclusive = true,
    this.productRules = const <int, ProductTaxRule>{},
  });

  final bool enabled;
  final String? gstin;
  final GstSupplyType supplyType;
  final bool taxInclusive;
  final Map<int, ProductTaxRule> productRules;

  GstConfig copyWith({
    bool? enabled,
    String? gstin,
    bool clearGstin = false,
    GstSupplyType? supplyType,
    bool? taxInclusive,
    Map<int, ProductTaxRule>? productRules,
  }) {
    return GstConfig(
      enabled: enabled ?? this.enabled,
      gstin: clearGstin ? null : (gstin ?? this.gstin),
      supplyType: supplyType ?? this.supplyType,
      taxInclusive: taxInclusive ?? this.taxInclusive,
      productRules: productRules ?? this.productRules,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'enabled': enabled,
        'gstin': gstin,
        'supplyType': supplyType.jsonValue,
        'taxInclusive': taxInclusive,
        'productRules': productRules.map(
          (int key, ProductTaxRule val) =>
              MapEntry<String, Object?>('$key', val.toJson()),
        ),
      };

  static GstConfig fromJson(Map<String, Object?> json) {
    final rulesRaw = json['productRules'];
    final rules = <int, ProductTaxRule>{};
    if (rulesRaw is Map<Object?, Object?>) {
      for (final entry in rulesRaw.entries) {
        final productId = int.tryParse('${entry.key}');
        final val = entry.value;
        if (productId != null && val is Map<Object?, Object?>) {
          rules[productId] =
              ProductTaxRule.fromJson(val.cast<String, Object?>());
        }
      }
    }
    return GstConfig(
      enabled: json['enabled'] == true,
      gstin: json['gstin'] as String?,
      supplyType: GstSupplyType.fromJson(json['supplyType'] as String?),
      taxInclusive: json['taxInclusive'] != false,
      productRules: Map<int, ProductTaxRule>.unmodifiable(rules),
    );
  }
}

/// Shared Riverpod store and state notifier for optional GST config (`Phase 75`).
final gstConfigStoreProvider = Provider<GstConfigStore>((Ref ref) => GstConfigStore());

final gstConfigProvider =
    NotifierProvider<GstConfigNotifier, GstConfig>(GstConfigNotifier.new);

class GstConfigNotifier extends Notifier<GstConfig> {
  @override
  GstConfig build() {
    Future<void>.microtask(_hydrate);
    return const GstConfig();
  }

  Future<void> _hydrate() async {
    final loaded = await ref.read(gstConfigStoreProvider).load();
    if (ref.mounted) {
      state = loaded;
    }
  }

  Future<void> saveConfig(GstConfig next) async {
    final normalizedGstin = GstCalculator.normalizeOptionalGstin(next.gstin);
    final sanitized = next.copyWith(
      gstin: normalizedGstin,
      clearGstin: normalizedGstin == null,
    );
    await ref.read(gstConfigStoreProvider).save(sanitized);
    if (ref.mounted) {
      state = sanitized;
    }
  }
}

/// File-backed JSON store for [GstConfig].
class GstConfigStore {
  GstConfigStore({GstDirectoryProvider? directoryProvider})
      : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  final GstDirectoryProvider _directoryProvider;

  Future<File?> _resolveFile() async {
    try {
      final dir = await _directoryProvider();
      return File(p.join(dir.path, 'gst_config.json'));
    } on MissingPluginException {
      return null;
    }
  }

  Future<GstConfig> load() async {
    final file = await _resolveFile();
    if (file == null || !file.existsSync()) {
      return const GstConfig();
    }
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        return GstConfig.fromJson(decoded);
      }
      if (decoded is Map) {
        return GstConfig.fromJson(decoded.cast<String, Object?>());
      }
      return const GstConfig();
    } catch (_) {
      return const GstConfig();
    }
  }

  Future<void> save(GstConfig config) async {
    final file = await _resolveFile();
    if (file == null) return;
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(config.toJson()), flush: true);
  }
}

/// Exact integer-paise GST breakdown for a single line item.
class GstLineBreakdown {
  const GstLineBreakdown({
    required this.hsn,
    required this.slab,
    required this.taxablePaise,
    required this.cgstPaise,
    required this.sgstPaise,
    required this.igstPaise,
  });

  final String hsn;
  final GstSlab slab;
  final int taxablePaise;
  final int cgstPaise;
  final int sgstPaise;
  final int igstPaise;

  int get totalTaxPaise => cgstPaise + sgstPaise + igstPaise;
  int get grandTotalPaise => taxablePaise + totalTaxPaise;
}

/// Aggregated outward GST summary grouped by HSN code & GST slab.
class HsnOutwardSummaryRow {
  const HsnOutwardSummaryRow({
    required this.hsn,
    required this.slab,
    required this.taxablePaise,
    required this.cgstPaise,
    required this.sgstPaise,
    required this.igstPaise,
  });

  final String hsn;
  final GstSlab slab;
  final int taxablePaise;
  final int cgstPaise;
  final int sgstPaise;
  final int igstPaise;

  int get totalTaxPaise => cgstPaise + sgstPaise + igstPaise;
  int get totalPaise => taxablePaise + totalTaxPaise;
}

/// Outward line input fed into [GstCalculator.aggregateByHsn].
class GstOutwardLineInput {
  const GstOutwardLineInput({
    required this.productId,
    required this.amountPaise,
  });

  final int productId;
  final int amountPaise;
}

/// Pure zero-float integer-paise GST calculator & HSN CSV formatter (`Phase 75`).
abstract final class GstCalculator {
  static final RegExp _gstinPattern = RegExp(
    r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z]{1}[1-9A-Z]{1}Z[0-9A-Z]{1}$',
  );

  /// Validates and uppercases an optional 15-character Indian GSTIN.
  static String? normalizeOptionalGstin(String? raw) {
    final trimmed = raw?.trim().toUpperCase();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    if (!_gstinPattern.hasMatch(trimmed)) {
      throw const ValidationFailure(
        'Enter a valid 15-character GSTIN (e.g. 27ABCDE1234F1Z5).',
      );
    }
    return trimmed;
  }

  /// Computes exact integer-paise GST split. When [gstEnabled] is `false`,
  /// returns zero taxes and passes [amountPaise] through untouched.
  static GstLineBreakdown computeLine({
    required int amountPaise,
    required GstSlab slab,
    required GstSupplyType supplyType,
    required bool taxInclusive,
    required bool gstEnabled,
    String hsn = '',
  }) {
    if (amountPaise < 0) {
      throw const ValidationFailure('Taxable amount cannot be negative.');
    }

    if (!gstEnabled || slab == GstSlab.zero || amountPaise == 0) {
      return GstLineBreakdown(
        hsn: hsn.trim(),
        slab: gstEnabled ? slab : GstSlab.zero,
        taxablePaise: amountPaise,
        cgstPaise: 0,
        sgstPaise: 0,
        igstPaise: 0,
      );
    }

    final rate = slab.percent;
    final int taxablePaise;
    final int totalTaxPaise;
    if (taxInclusive) {
      final denom = 100 + rate;
      totalTaxPaise = (amountPaise * rate + (denom ~/ 2)) ~/ denom;
      taxablePaise = amountPaise - totalTaxPaise;
    } else {
      taxablePaise = amountPaise;
      totalTaxPaise = (amountPaise * rate + 50) ~/ 100;
    }

    if (supplyType == GstSupplyType.interState) {
      return GstLineBreakdown(
        hsn: hsn.trim(),
        slab: slab,
        taxablePaise: taxablePaise,
        cgstPaise: 0,
        sgstPaise: 0,
        igstPaise: totalTaxPaise,
      );
    }

    final cgst = totalTaxPaise ~/ 2;
    final sgst = totalTaxPaise - cgst;
    return GstLineBreakdown(
      hsn: hsn.trim(),
      slab: slab,
      taxablePaise: taxablePaise,
      cgstPaise: cgst,
      sgstPaise: sgst,
      igstPaise: 0,
    );
  }

  /// Groups [lines] by `(hsn, slab)` using [config].
  static List<HsnOutwardSummaryRow> aggregateByHsn(
    List<GstOutwardLineInput> lines,
    GstConfig config,
  ) {
    if (!config.enabled || lines.isEmpty) {
      return const <HsnOutwardSummaryRow>[];
    }

    final buckets = <(String, int), _HsnAcc>{};
    for (final line in lines) {
      final rule = config.productRules[line.productId];
      final hsn = rule == null || rule.hsn.trim().isEmpty ? 'UNASSIGNED' : rule.hsn.trim();
      final slab = rule?.slab ?? GstSlab.zero;
      final split = computeLine(
        amountPaise: line.amountPaise,
        slab: slab,
        supplyType: config.supplyType,
        taxInclusive: config.taxInclusive,
        gstEnabled: true,
        hsn: hsn,
      );
      final key = (hsn, slab.percent);
      final acc = buckets.putIfAbsent(key, () => _HsnAcc(hsn: hsn, slab: slab));
      acc.taxablePaise += split.taxablePaise;
      acc.cgstPaise += split.cgstPaise;
      acc.sgstPaise += split.sgstPaise;
      acc.igstPaise += split.igstPaise;
    }

    final rows = buckets.values
        .map(
          (_HsnAcc a) => HsnOutwardSummaryRow(
            hsn: a.hsn,
            slab: a.slab,
            taxablePaise: a.taxablePaise,
            cgstPaise: a.cgstPaise,
            sgstPaise: a.sgstPaise,
            igstPaise: a.igstPaise,
          ),
        )
        .toList(growable: false)
      ..sort((HsnOutwardSummaryRow a, HsnOutwardSummaryRow b) {
        final hsnCmp = a.hsn.compareTo(b.hsn);
        if (hsnCmp != 0) return hsnCmp;
        return a.slab.percent.compareTo(b.slab.percent);
      });

    return List<HsnOutwardSummaryRow>.unmodifiable(rows);
  }

  /// Formats CA-ready HSN-wise outward summary CSV using exact integer paise.
  static String exportHsnCsv(List<HsnOutwardSummaryRow> rows) {
    final buffer = StringBuffer()
      ..writeln('hsn,rate_percent,taxable_rupees,cgst_rupees,sgst_rupees,igst_rupees,total_rupees');
    for (final r in rows) {
      buffer.writeln(
        '${r.hsn},${r.slab.percent},'
        '${PaiseFormatter.formatPlain(r.taxablePaise)},'
        '${PaiseFormatter.formatPlain(r.cgstPaise)},'
        '${PaiseFormatter.formatPlain(r.sgstPaise)},'
        '${PaiseFormatter.formatPlain(r.igstPaise)},'
        '${PaiseFormatter.formatPlain(r.totalPaise)}',
      );
    }
    return buffer.toString();
  }
}

class _HsnAcc {
  _HsnAcc({required this.hsn, required this.slab});

  final String hsn;
  final GstSlab slab;
  int taxablePaise = 0;
  int cgstPaise = 0;
  int sgstPaise = 0;
  int igstPaise = 0;
}
