// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:io';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/inventory/expiry_checker.dart';
import 'package:billbench/features/settings/backup_settings_screen.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/backup/encrypted_backup_service.dart';
import 'package:billbench/services/security/device_keystore_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _InMemoryKv implements SecureKeyValueStorage {
  final Map<String, String> data = <String, String>{};

  @override
  Future<bool> containsKey(String key) async => data.containsKey(key);

  @override
  Future<void> delete(String key) async => data.remove(key);

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;
}

void main() {
  late Directory tempDir;
  late File dbFile;
  late Directory backupDir;
  late AppDatabase db;
  late FixedClock clock;
  late ShopRepository shopRepo;
  late BackupMetadataStore metadataStore;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('billbench_backup_ui_');
    dbFile = File(p.join(tempDir.path, 'billbench.sqlite'));
    backupDir = Directory(p.join(tempDir.path, 'backups'));
    clock = FixedClock(DateTime(2026, 12, 12, 20, 0));
    db = AppDatabase(NativeDatabase(dbFile));
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    await shopRepo.saveInitialSetup(
      name: 'Sharma Kirana',
      language: 'en',
      pin: '1234',
      upiId: 'sharma.kirana@upi',
    );
    await ProductRepository(db: db, clock: clock).upsertProduct(
      const ProductUpsertInput(
        name: 'Sugar',
        unit: ProductUnit.kg,
        pricePaise: 4400,
        stockQty: 10000,
      ),
    );
    metadataStore = BackupMetadataStore(storage: _InMemoryKv());
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'F17 & T13: BackupSettingsScreen requires PIN, exports encrypted .bbbak, rejects bad password, and restores cleanly',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      File? sharedFile;
      var activeDb = db;
      DateTime? recordedLastBackup;

      final service = EncryptedBackupService(
        db: activeDb,
        clock: clock,
        pbkdf2Iterations: 1000,
        metadataStore: metadataStore,
        backupDirectoryProvider: () async => backupDir,
        liveDbFileOverride: dbFile,
        onCloseLiveDatabase: () => activeDb.close(),
        onRecordedBackupAt: (DateTime ts) => recordedLastBackup = ts,
        onAfterDatabaseReplaced: () async {
          activeDb = AppDatabase(NativeDatabase(dbFile));
          db = activeDb;
        },
      );

      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(activeDb),
            appClockProvider.overrideWithValue(clock),
            shopRepositoryProvider.overrideWithValue(shopRepo),
            pinVerifierProvider.overrideWithValue(
              (String pin) => shopRepo.verifyPin(pin),
            ),
            shopConfiguredProvider.overrideWithValue(true),
            shopProfileProvider.overrideWithValue(
              const AsyncData<ShopProfile?>(null),
            ),
            dashboardSummaryProvider.overrideWithValue(
              const AsyncData<DashboardSummary>(DashboardSummary()),
            ),
            expiryAlertsProvider.overrideWithValue(
              const AsyncData<ExpirySummary>(ExpirySummary()),
            ),
            encryptedBackupServiceProvider.overrideWithValue(service),
            backupFileShareProvider.overrideWithValue((File file) async {
              sharedFile = file;
            }),
            backupMetadataStoreProvider.overrideWithValue(metadataStore),
          ],
          child: BillBenchApp(navigatorKey: navKey),
        ),
      );
      await tester.pumpAndSettle();

      unawaited(AppRouter.goToBackupRestore(navKey.currentContext!));
      await tester.pumpAndSettle();

      expect(find.text('Enter Shopkeeper PIN'), findsOneWidget);
      expect(find.text('Required to open: Backup Restore'), findsOneWidget);

      Future<void> settleWithIo({bool Function()? done}) async {
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();
          if (done != null && done()) break;
        }
        await tester.pumpAndSettle();
      }

      for (final d in <String>['1', '2', '3', '4']) {
        await tester.tap(find.byKey(ValueKey<String>('pin_key_$d')));
      }
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('pin_unlock_btn')));
      await settleWithIo(
        done: () => find.text('Backup & Restore').evaluate().isNotEmpty,
      );

      expect(find.text('Backup & Restore'), findsOneWidget);

      // Export encrypted backup
      await tester.enterText(
        find.byKey(const ValueKey<String>('backup_export_password_input')),
        'pass1234',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('backup_confirm_password_input')),
        'pass1234',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('backup_export_btn')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('backup_export_btn')));
      await settleWithIo(
        done: () => find.text('Saved Local Backups').evaluate().isNotEmpty,
      );

      expect(sharedFile, isNotNull);
      expect(sharedFile!.existsSync(), isTrue);
      expect(recordedLastBackup, clock.now());
      expect(find.textContaining('Encrypted backup saved'), findsOneWidget);

      // Attempt restore using saved local backup entry + WRONG password
      await tester.scrollUntilVisible(
        find.text('Restore'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Restore').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore').first);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('restore_password_input')),
        'wrongpass',
      );
      await tester.tap(find.byKey(const ValueKey<String>('restore_confirm_btn')));
      await settleWithIo(
        done: () => find
            .text('Incorrect backup password or corrupted backup file.')
            .evaluate()
            .isNotEmpty,
      );

      expect(
        find.text('Incorrect backup password or corrupted backup file.'),
        findsOneWidget,
      );

      // Now restore with valid password
      await tester.scrollUntilVisible(
        find.text('Restore'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Restore').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore').first);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('restore_password_input')),
        'pass1234',
      );
      await tester.tap(find.byKey(const ValueKey<String>('restore_confirm_btn')));
      await settleWithIo(
        done: () => find
            .text('Restored Sharma Kirana backup cleanly.')
            .evaluate()
            .isNotEmpty,
      );

      expect(
        find.text('Restored Sharma Kirana backup cleanly.'),
        findsOneWidget,
      );
    },
  );
}
