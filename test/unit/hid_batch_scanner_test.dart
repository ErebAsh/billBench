// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/widgets/batch_scan_banner.dart';
import 'package:billbench/services/scanner/hid_batch_scanner.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryParkedCartStore implements ParkedCartStore {
  @override
  AppClock get clock => const SystemClock();

  @override
  String get fileName => ParkedCartStore.defaultFileName;

  @override
  Future<void> clearParkedCarts() async {}

  @override
  Future<ParkedCart?> getParkedCart(String id) async => null;

  @override
  Future<List<ParkedCart>> listParkedCarts() async => const <ParkedCart>[];

  @override
  Future<bool> removeParkedCart(String id) async => false;

  @override
  Future<void> saveParkedCart(ParkedCart cart) async {}
}

void main() {
  group('HidBatchScanner & Atomic Commit (Phase 90)', () {
    test('aggregates 50-scan HID burst without dropping characters', () {
      final scanner = HidBatchScanner();
      const barcodes = ['8901234567890', 'SP00012', 'SL00099'];

      for (var i = 0; i < 50; i++) {
        final code = barcodes[i % barcodes.length];
        for (var j = 0; j < code.length; j++) {
          expect(scanner.handleCharacter(code[j]), isNull);
        }
        expect(scanner.handleCharacter('\n'), code);
      }

      expect(scanner.totalScans, 50);
      expect(scanner.distinctBarcodes, 3);
      expect(scanner.counts['8901234567890'], 17);
      expect(scanner.counts['SP00012'], 17);
      expect(scanner.counts['SL00099'], 16);

      final drained = scanner.drainBatch();
      expect(drained['8901234567890'], 17);
      expect(scanner.totalScans, 0);
    });

    test('feedText handles rapid CRLF/Tab bursts across 60 scans cleanly', () {
      final scanner = HidBatchScanner();
      final burst = List<String>.generate(
        60,
        (int i) => i.isEven ? '8901111111111\r\n' : '8902222222222\t',
      ).join();
      final completed = scanner.feedText(burst);
      expect(completed, hasLength(60));
      expect(scanner.counts['8901111111111'], 30);
      expect(scanner.counts['8902222222222'], 30);
    });

    testWidgets(
      'BatchScanBanner commits aggregated HID burst atomically into CartNotifier',
      (WidgetTester tester) async {
        final db = AppDatabase(
          DatabaseConnection(
            NativeDatabase.memory(),
            closeStreamsSynchronously: true,
          ),
        );
        addTearDown(db.close);
        final productRepo = ProductRepository(db: db);
        final tea = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Tea Pack',
            unit: ProductUnit.piece,
            pricePaise: 5000,
            barcode: '8901234567890',
          ),
        );
        final soap = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Bath Soap',
            unit: ProductUnit.piece,
            pricePaise: 3000,
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              parkedCartStoreProvider.overrideWithValue(
                _InMemoryParkedCartStore(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: Consumer(
                  builder: (BuildContext context, WidgetRef ref, Widget? _) {
                    final hid = ref.watch(hidBatchScannerProvider);
                    final cart = ref.watch(cartProvider);
                    return Column(
                      children: [
                        BatchScanBanner(
                          totalScans: hid.totalScans,
                          distinctBarcodes: hid.distinctBarcodes,
                          onCommit: () async {
                            final batch = ref
                                .read(hidBatchScannerProvider.notifier)
                                .drainBatch();
                            await ref
                                .read(cartProvider.notifier)
                                .commitHidBatch(batch);
                          },
                          onClear: () =>
                              ref.read(hidBatchScannerProvider.notifier).clear(),
                        ),
                        Text('CART_LINES:${cart.lines.length}:TOTAL:${cart.totalPaise}'),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(Scaffold)),
        );
        final burst = List<String>.generate(
          25,
          (int i) => i < 15 ? '8901234567890\n' : 'SP${soap.id}\n',
        ).join();
        container.read(hidBatchScannerProvider.notifier).feedBurst(burst);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('batch_scan_banner')), findsOneWidget);
        expect(find.text('25 scans (2 items)'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('batch_scan_commit_btn')),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();

        final cart = container.read(cartProvider);
        expect(cart.lines, hasLength(2));
        expect(cart.lines[0].productId, tea.id);
        expect(cart.lines[0].qty, 15);
        expect(cart.lines[1].productId, soap.id);
        expect(cart.lines[1].qty, 10);
        // 15 * 5000 + 10 * 3000 = 75000 + 30000 = 105000 paise.
        expect(cart.totalPaise, 105000);
        expect(container.read(hidBatchScannerProvider).isEmpty, isTrue);
      },
    );
  });
}
