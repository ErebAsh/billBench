// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/logging/app_logger.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/db_health_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late File dbFile;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('billbench_wal_test_');
    dbFile = File(p.join(tempDir.path, 'billbench.sqlite'));
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('file-backed AppDatabase enables WAL mode, synchronous NORMAL, and busy_timeout', () async {
    final db = AppDatabase(NativeDatabase(dbFile));
    addTearDown(db.close);

    final modeRow = await db.customSelect('PRAGMA journal_mode;').getSingle();
    final syncRow = await db.customSelect('PRAGMA synchronous;').getSingle();
    final timeoutRow = await db.customSelect('PRAGMA busy_timeout;').getSingle();

    expect(modeRow.read<String>('journal_mode').toLowerCase(), equals('wal'));
    // SQLite synchronous=NORMAL corresponds to integer value 1.
    expect(syncRow.read<int>('synchronous'), equals(1));
    expect(timeoutRow.read<int>('timeout'), equals(5000));
  });

  test('DbHealthService passes quick_check & integrity_check and checkpoints WAL cleanly', () async {
    final db = AppDatabase(NativeDatabase(dbFile));
    final service = DbHealthService(db);

    await db.into(db.shops).insert(
          ShopsCompanion.insert(
            id: const Value(1),
            name: 'Sharma Kirana',
          ),
        );
    await db.into(db.products).insert(
          ProductsCompanion.insert(
            name: 'Sugar',
            unit: 'kg',
            pricePaise: 4400,
          ),
        );

    final quickReport = await service.checkHealth();
    expect(quickReport.isHealthy, isTrue);
    expect(quickReport.journalMode, equals('wal'));

    final fullReport = await service.checkHealth(fullIntegrityCheck: true);
    expect(fullReport.isHealthy, isTrue);

    await service.checkpointForBackupOrShutdown();
    await db.close();

    // Reopen fresh instance and verify all rows persisted across WAL checkpoint.
    final reopened = AppDatabase(NativeDatabase(dbFile));
    addTearDown(reopened.close);
    final products = await reopened.select(reopened.products).get();
    expect(products.length, equals(1));
    expect(products.single.name, equals('Sugar'));
  });

  test('DbHealthService reports corrupted non-destructively without deleting rows', () async {
    final db = AppDatabase(NativeDatabase(dbFile));
    addTearDown(db.close);

    await db.into(db.shops).insert(
          ShopsCompanion.insert(
            id: const Value(1),
            name: 'Sharma Kirana',
          ),
        );

    final logger = AppLogger(directoryProvider: () async => tempDir);
    final service = DbHealthService(
      db,
      logger: logger,
      integrityQueryRunner: (bool _) async => const <String>[
        '*** in database main ***',
        'Page 4: btreeInitPage() returns error code 11',
      ],
    );

    final report = await service.checkHealth();
    expect(report.status, equals(DbHealthStatus.corrupted));
    expect(report.isHealthy, isFalse);
    expect(report.messages.length, equals(2));

    // Existing rows remain untouched.
    final shops = await db.select(db.shops).get();
    expect(shops.single.name, equals('Sharma Kirana'));

    final logs = await logger.readLogs();
    expect(logs, contains('SQLite integrity check reported anomalies'));
  });

  testWidgets('DbRecoveryDialog routes to PIN-protected Backup Restore on tap', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shopConfiguredProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          onGenerateRoute: AppRouter.onGenerateRoute,
          home: Builder(
            builder: (BuildContext context) {
              return Scaffold(
                body: Center(
                  child: DbRecoveryDialog(
                    report: const DbHealthReport(
                      status: DbHealthStatus.corrupted,
                      journalMode: 'wal',
                      messages: <String>['corrupt index'],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );

    expect(find.text('Database Recovery Needed'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('db_recovery_restore')));
    await tester.pumpAndSettle();

    expect(find.text('Enter Shopkeeper PIN'), findsOneWidget);
    expect(find.text('Required to open: Backup Restore'), findsOneWidget);
  });
}
