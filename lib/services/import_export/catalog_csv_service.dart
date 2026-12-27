// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/price_history_table.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Riverpod provider for UTF-8 CSV catalog import/export (`Phase 74`).
final catalogCsvServiceProvider = Provider<CatalogCsvService>((Ref ref) {
  return CatalogCsvService(
    db: ref.watch(appDatabaseProvider),
    productRepository: ref.watch(productRepositoryProvider),
  );
});

/// Line-level validation failure reported during CSV catalog parsing.
class CsvRowError {
  const CsvRowError({
    required this.lineNumber,
    required this.message,
  });

  final int lineNumber;
  final String message;

  @override
  String toString() => 'Line $lineNumber: $message';
}

/// Validated catalog row ready for transactional SQLite upsert.
class ParsedCsvCatalogRow {
  const ParsedCsvCatalogRow({
    required this.lineNumber,
    required this.input,
  });

  final int lineNumber;
  final ProductUpsertInput input;
}

/// Pure parsing outcome containing valid rows or 1-based line errors.
class CsvParseResult {
  const CsvParseResult({
    this.rows = const <ParsedCsvCatalogRow>[],
    this.errors = const <CsvRowError>[],
  });

  final List<ParsedCsvCatalogRow> rows;
  final List<CsvRowError> errors;

  bool get isValid => errors.isEmpty;
}

/// Transactional import summary returned by [CatalogCsvService.importCatalog].
class CsvImportResult {
  const CsvImportResult({
    required this.importedCount,
    this.errors = const <CsvRowError>[],
  });

  final int importedCount;
  final List<CsvRowError> errors;

  bool get isSuccess => errors.isEmpty;
}

/// UTF-8 RFC-4180 catalog CSV exporter and strict integer-paise importer (`Phase 74`).
class CatalogCsvService {
  CatalogCsvService({
    required this.db,
    required this.productRepository,
  });

  final AppDatabase db;
  final ProductRepository productRepository;

  static const List<String> expectedHeader = <String>[
    'name',
    'local_name',
    'unit',
    'price_rupees',
    'cost_rupees',
    'barcode',
    'stock_qty',
    'low_stock_qty',
    'active',
  ];

  /// Exports all catalog rows cleanly into UTF-8 RFC-4180 CSV text and
  /// appends an audit log entry (`Phase 125`).
  Future<String> exportCatalog({bool activeOnly = false}) async {
    final rows = activeOnly
        ? await productRepository.searchProducts('', activeOnly: true, limit: 10000)
        : await productRepository.searchProducts('', activeOnly: false, limit: 10000);
    await AuditChainService(db: db).recordDataExport(
      exportKind: 'catalog_csv',
      details: <String, Object?>{
        'rowCount': rows.length,
        'activeOnly': activeOnly,
      },
    );
    return encodeProducts(rows);
  }

  /// Serializes [products] into deterministic UTF-8 CSV without float drift.
  static String encodeProducts(List<ProductRow> products) {
    final buffer = StringBuffer()..writeln(expectedHeader.join(','));
    for (final p in products) {
      final unit = ProductUnit.fromDbValue(p.unit);
      final fields = <String>[
        p.name,
        p.localName ?? '',
        unit.dbValue,
        PaiseFormatter.formatPlain(p.pricePaise),
        p.costPaise == null ? '' : PaiseFormatter.formatPlain(p.costPaise!),
        p.barcode ?? '',
        _formatQuantityForCsv(p.stockQty, unit),
        _formatQuantityForCsv(p.lowStockQty, unit),
        p.active ? '1' : '0',
      ];
      buffer.writeln(fields.map(_escapeCsvField).join(','));
    }
    return buffer.toString();
  }

  /// Parses & validates UTF-8 CSV strictly, reporting exact 1-based line numbers.
  static CsvParseResult parseCsv(String rawCsv) {
    final cleaned = rawCsv.startsWith('\uFEFF') ? rawCsv.substring(1) : rawCsv;
    final parsedRecords = _parseRfc4180Records(cleaned);
    if (parsedRecords.isEmpty) {
      return const CsvParseResult(
        errors: <CsvRowError>[
          CsvRowError(lineNumber: 1, message: 'CSV file is empty.'),
        ],
      );
    }

    final header = parsedRecords.first.fields
        .map((String f) => f.trim().toLowerCase())
        .toList(growable: false);
    if (!_listEquals(header, expectedHeader)) {
      return CsvParseResult(
        errors: <CsvRowError>[
          CsvRowError(
            lineNumber: parsedRecords.first.lineNumber,
            message: 'Invalid header. Expected: ${expectedHeader.join(',')}',
          ),
        ],
      );
    }

    final validRows = <ParsedCsvCatalogRow>[];
    final errors = <CsvRowError>[];
    final seenBarcodes = <String, int>{};

    for (var i = 1; i < parsedRecords.length; i++) {
      final rec = parsedRecords[i];
      if (rec.fields.length == 1 && rec.fields.single.trim().isEmpty) {
        continue;
      }
      if (rec.fields.length != expectedHeader.length) {
        errors.add(
          CsvRowError(
            lineNumber: rec.lineNumber,
            message:
                'Expected ${expectedHeader.length} columns, found ${rec.fields.length}.',
          ),
        );
        continue;
      }

      final name = rec.fields[0].trim();
      final localName = rec.fields[1].trim();
      final unitRaw = rec.fields[2].trim().toLowerCase();
      final priceRaw = rec.fields[3].trim();
      final costRaw = rec.fields[4].trim();
      final barcode = rec.fields[5].trim();
      final stockRaw = rec.fields[6].trim();
      final lowStockRaw = rec.fields[7].trim();
      final activeRaw = rec.fields[8].trim().toLowerCase();

      if (name.isEmpty) {
        errors.add(
          CsvRowError(
            lineNumber: rec.lineNumber,
            message: 'Product name is required.',
          ),
        );
        continue;
      }

      ProductUnit unit;
      try {
        unit = ProductUnit.fromDbValue(unitRaw);
      } on ArgumentError {
        errors.add(
          CsvRowError(
            lineNumber: rec.lineNumber,
            message: 'Invalid unit "$unitRaw" (allowed: piece, kg, litre).',
          ),
        );
        continue;
      }

      final pricePaise = PaiseFormatter.parseInput(priceRaw);
      if (pricePaise == null || pricePaise < 0) {
        errors.add(
          CsvRowError(
            lineNumber: rec.lineNumber,
            message: 'Invalid selling price "$priceRaw".',
          ),
        );
        continue;
      }

      int? costPaise;
      if (costRaw.isNotEmpty) {
        costPaise = PaiseFormatter.parseInput(costRaw);
        if (costPaise == null || costPaise < 0) {
          errors.add(
            CsvRowError(
              lineNumber: rec.lineNumber,
              message: 'Invalid cost price "$costRaw".',
            ),
          );
          continue;
        }
      }

      final stockQty = stockRaw.isEmpty
          ? 0
          : QuantityFormatter.parseToBaseUnit(stockRaw, unit: unit);
      if (stockQty == null || stockQty < 0) {
        errors.add(
          CsvRowError(
            lineNumber: rec.lineNumber,
            message: 'Invalid stock quantity "$stockRaw" for ${unit.dbValue}.',
          ),
        );
        continue;
      }

      final lowStockQty = lowStockRaw.isEmpty
          ? 0
          : QuantityFormatter.parseToBaseUnit(lowStockRaw, unit: unit);
      if (lowStockQty == null || lowStockQty < 0) {
        errors.add(
          CsvRowError(
            lineNumber: rec.lineNumber,
            message:
                'Invalid low-stock threshold "$lowStockRaw" for ${unit.dbValue}.',
          ),
        );
        continue;
      }

      final bool active;
      if (activeRaw.isEmpty || activeRaw == '1' || activeRaw == 'true') {
        active = true;
      } else if (activeRaw == '0' || activeRaw == 'false') {
        active = false;
      } else {
        errors.add(
          CsvRowError(
            lineNumber: rec.lineNumber,
            message: 'Invalid active flag "$activeRaw" (use 1/0 or true/false).',
          ),
        );
        continue;
      }

      if (barcode.isNotEmpty) {
        final priorLine = seenBarcodes[barcode];
        if (priorLine != null) {
          errors.add(
            CsvRowError(
              lineNumber: rec.lineNumber,
              message: 'Duplicate barcode "$barcode" already listed on line $priorLine.',
            ),
          );
          continue;
        }
        seenBarcodes[barcode] = rec.lineNumber;
      }

      validRows.add(
        ParsedCsvCatalogRow(
          lineNumber: rec.lineNumber,
          input: ProductUpsertInput(
            name: name,
            localName: localName.isEmpty ? null : localName,
            unit: unit,
            pricePaise: pricePaise,
            costPaise: costPaise,
            clearCostPaise: costPaise == null,
            barcode: barcode.isEmpty ? null : barcode,
            stockQty: stockQty,
            lowStockQty: lowStockQty,
            active: active,
          ),
        ),
      );
    }

    return CsvParseResult(
      rows: List<ParsedCsvCatalogRow>.unmodifiable(validRows),
      errors: List<CsvRowError>.unmodifiable(errors),
    );
  }

  /// Validates [rawCsv] and applies all rows atomically inside one SQLite
  /// transaction. Any validation error rejects the entire import cleanly.
  Future<CsvImportResult> importCatalog(String rawCsv) async {
    final parsed = parseCsv(rawCsv);
    if (!parsed.isValid) {
      return CsvImportResult(importedCount: 0, errors: parsed.errors);
    }

    try {
      return await db.transaction<CsvImportResult>(() async {
        for (final row in parsed.rows) {
          final barcode = row.input.barcode;
          ProductRow? existing;
          if (barcode != null && barcode.isNotEmpty) {
            existing = await productRepository.findByBarcode(barcode);
          }
          await productRepository.upsertProduct(
            ProductUpsertInput(
              id: existing?.id,
              name: row.input.name,
              localName: row.input.localName,
              unit: row.input.unit,
              pricePaise: row.input.pricePaise,
              costPaise: row.input.costPaise,
              clearCostPaise: row.input.clearCostPaise,
              barcode: row.input.barcode,
              stockQty: row.input.stockQty,
              lowStockQty: row.input.lowStockQty,
              active: row.input.active,
              priceChangeSource: PriceChangeSource.csvImport,
            ),
          );
        }
        return CsvImportResult(importedCount: parsed.rows.length);
      });
    } on DuplicateBarcodeFailure catch (failure) {
      return CsvImportResult(
        importedCount: 0,
        errors: <CsvRowError>[
          CsvRowError(lineNumber: 1, message: failure.message),
        ],
      );
    }
  }

  static String _formatQuantityForCsv(int qty, ProductUnit unit) {
    if (unit == ProductUnit.piece) {
      return '$qty';
    }
    final major = qty ~/ 1000;
    final rem = qty % 1000;
    if (rem == 0) return '$major';
    final frac = rem.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '');
    return '$major.$frac';
  }

  static String _escapeCsvField(String field) {
    final needsQuotes =
        field.contains(',') || field.contains('"') || field.contains('\n') || field.contains('\r');
    if (!needsQuotes) return field;
    return '"${field.replaceAll('"', '""')}"';
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static List<({int lineNumber, List<String> fields})> _parseRfc4180Records(
    String input,
  ) {
    final records = <({int lineNumber, List<String> fields})>[];
    final currentFields = <String>[];
    final fieldBuf = StringBuffer();
    var inQuotes = false;
    var recordStartLine = 1;
    var currentLine = 1;

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            fieldBuf.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          if (ch == '\n') currentLine++;
          fieldBuf.write(ch);
        }
        continue;
      }

      if (ch == '"') {
        inQuotes = true;
      } else if (ch == ',') {
        currentFields.add(fieldBuf.toString());
        fieldBuf.clear();
      } else if (ch == '\r' || ch == '\n') {
        if (ch == '\r' && i + 1 < input.length && input[i + 1] == '\n') {
          i++;
        }
        currentFields.add(fieldBuf.toString());
        fieldBuf.clear();
        records.add((
          lineNumber: recordStartLine,
          fields: List<String>.from(currentFields),
        ));
        currentFields.clear();
        currentLine++;
        recordStartLine = currentLine;
      } else {
        fieldBuf.write(ch);
      }
    }

    if (fieldBuf.isNotEmpty || currentFields.isNotEmpty) {
      currentFields.add(fieldBuf.toString());
      records.add((
        lineNumber: recordStartLine,
        fields: List<String>.from(currentFields),
      ));
    }

    return records;
  }
}
