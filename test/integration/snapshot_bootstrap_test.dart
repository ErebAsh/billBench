// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/features/settings/pair_counter_wizard.dart';
import 'package:billbench/services/sync/mesh_tls_transport.dart';
import 'package:billbench/services/sync/pairing_handshake.dart';
import 'package:billbench/services/sync/snapshot_bootstrap.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _seedRichCounterDatabase(AppDatabase db, AppClock clock) async {
  await db.into(db.shops).insert(
        ShopsCompanion.insert(
          id: const Value<int>(1),
          name: 'Gupta Kirana Store',
          phone: const Value<String?>('9876500011'),
          address: const Value<String?>('Main Bazaar'),
          language: const Value<String>('hi'),
          pinHash: const Value<String?>('pbkdf2:test'),
        ),
      );

  final productRepo = ProductRepository(db: db, clock: clock);
  final rice = await productRepo.upsertProduct(
    const ProductUpsertInput(
      name: 'Basmati Rice',
      localName: 'बासमती चावल',
      unit: ProductUnit.kg,
      pricePaise: 12000,
      costPaise: 9800,
      stockQty: 50000,
      lowStockQty: 5000,
    ),
  );
  final soap = await productRepo.upsertProduct(
    const ProductUpsertInput(
      name: 'Bath Soap',
      unit: ProductUnit.piece,
      pricePaise: 3500,
      costPaise: 2600,
      barcode: '8901234567890',
      stockQty: 100,
      lowStockQty: 10,
    ),
  );

  final customerId = await db.into(db.customers).insert(
        CustomersCompanion.insert(
          name: 'Ramesh Sharma',
          phone: const Value<String?>('9988776655'),
          creditLimitPaise: const Value<int?>(500000),
          isPinned: const Value<bool>(true),
        ),
      );

  final ts = clock.nowIsoTimestamp();
  final billId = await db.into(db.bills).insert(
        BillsCompanion.insert(
          billNo: 'BB-2026-0001',
          createdAt: ts,
          customerId: Value<int?>(customerId),
          subtotalPaise: 34500,
          discountPaise: const Value<int>(500),
          totalPaise: 34000,
        ),
      );

  await db.into(db.billItems).insert(
        BillItemsCompanion.insert(
          billId: billId,
          productId: rice.id,
          nameSnapshot: rice.name,
          qty: 2000,
          unitPricePaise: rice.pricePaise,
          lineTotalPaise: 24000,
        ),
      );
  await db.into(db.billItems).insert(
        BillItemsCompanion.insert(
          billId: billId,
          productId: soap.id,
          nameSnapshot: soap.name,
          qty: 3,
          unitPricePaise: soap.pricePaise,
          lineTotalPaise: 10500,
        ),
      );

  await db.into(db.payments).insert(
        PaymentsCompanion.insert(
          billId: Value<int?>(billId),
          customerId: Value<int?>(customerId),
          method: 'cash',
          amountPaise: 14000,
          paidAt: ts,
        ),
      );
  await db.into(db.khataEntries).insert(
        KhataEntriesCompanion.insert(
          customerId: customerId,
          billId: Value<int?>(billId),
          amountPaise: 20000,
          createdAt: ts,
        ),
      );
  await db.into(db.stockMovements).insert(
        StockMovementsCompanion.insert(
          productId: rice.id,
          qtyChange: -2000,
          reason: 'sale',
          billId: Value<int?>(billId),
          createdAt: ts,
        ),
      );

  final eventLogRepo = EventLogRepository(db: db, clock: clock);
  await eventLogRepo.appendEvent(
    entityType: 'bill',
    entityId: billId,
    eventType: 'bill.finalized',
    payload: <String, Object?>{
      'billId': billId,
      'customerId': customerId,
      'totalPaise': 34000,
      'khataPaise': 20000,
    },
  );
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('Phase 106 Offline Snapshot Bootstrap & PairCounterWizard', () {
    test('streams compressed encrypted snapshot over mutual TLS and bootstraps empty counter DB to 100% parity', () async {
      final clock = FixedClock(DateTime.utc(2026, 12, 27, 12, 0, 0));
      final sourceDb = AppDatabase(NativeDatabase.memory());
      final emptyTargetDb = AppDatabase(NativeDatabase.memory());

      await _seedRichCounterDatabase(sourceDb, clock);
      expect(await (sourceDb.select(sourceDb.eventLog)).get(), isNotEmpty);

      // Target counter DB starts completely empty
      expect(await (emptyTargetDb.select(emptyTargetDb.products)).get(), isEmpty);
      expect(await (emptyTargetDb.select(emptyTargetDb.bills)).get(), isEmpty);
      expect(await (emptyTargetDb.select(emptyTargetDb.eventLog)).get(), isEmpty);

      final certFactory = MeshCertificateFactory(clock: clock);
      final hostIdentity = await certFactory.generateIdentity(
        nodeId: 'counter-main',
        displayName: 'Main Counter',
      );
      final joinerIdentity = await certFactory.generateIdentity(
        nodeId: 'counter-new',
        displayName: 'Counter Two',
      );

      final hostBootstrap = SnapshotBootstrapService(
        sourceNodeId: 'counter-main',
        clock: clock,
      );
      final joinerBootstrap = SnapshotBootstrapService(
        sourceNodeId: 'counter-new',
        clock: clock,
      );

      final hostSession = SnapshotBootstrapHostSession(
        identity: hostIdentity,
        sourceDb: sourceDb,
        bootstrapService: hostBootstrap,
        clock: clock,
      );

      final hosting = await hostSession.startHosting(
        address: InternetAddress.loopbackIPv4,
        overridePinCode: '739104',
      );

      final progressStages = <SnapshotBootstrapStage>[];
      final parityReport = await joinerBootstrap.bootstrapFromHostOverTls(
        localIdentity: joinerIdentity,
        targetDb: emptyTargetDb,
        qrUri: hosting.offer.toQrUri(includePinInQr: true),
        pinCode: '739104',
        onProgress: (SnapshotBootstrapProgress p) => progressStages.add(p.stage),
        fetchEncryptedEnvelope: (
          PairedPeerRecord pairedHost,
          MeshTlsClient tlsClient,
        ) async {
          final ack = await tlsClient.sendChunkedDelta(<String, dynamic>{
            'kind': 'bootstrap.snapshot.request',
            'requesterNodeId': joinerIdentity.nodeId,
          });
          expect(ack.accepted, isTrue);
          return hostSession.lastServedEnvelope!;
        },
      );

      expect(parityReport.integrityOk, isTrue);
      expect(parityReport.foreignKeysOk, isTrue);
      expect(parityReport.tablesRestored, greaterThanOrEqualTo(10));
      expect(parityReport.totalRowsRestored, greaterThanOrEqualTo(10));
      expect(parityReport.compressedBytes, lessThan(parityReport.uncompressedBytes));
      expect(parityReport.highWaterHlc, isNotNull);
      expect(
        progressStages,
        containsAll(<SnapshotBootstrapStage>[
          SnapshotBootstrapStage.pairingTls,
          SnapshotBootstrapStage.streamingChunks,
          SnapshotBootstrapStage.decryptingVerifying,
          SnapshotBootstrapStage.applyingDatabase,
          SnapshotBootstrapStage.completed,
        ]),
      );

      // Verify 100% row-for-row parity across every core table
      final srcShop = await (sourceDb.select(sourceDb.shops)).get();
      final dstShop = await (emptyTargetDb.select(emptyTargetDb.shops)).get();
      expect(dstShop, equals(srcShop));

      final srcProducts = await (sourceDb.select(sourceDb.products)).get();
      final dstProducts = await (emptyTargetDb.select(emptyTargetDb.products)).get();
      expect(dstProducts, equals(srcProducts));

      final srcCustomers = await (sourceDb.select(sourceDb.customers)).get();
      final dstCustomers = await (emptyTargetDb.select(emptyTargetDb.customers)).get();
      expect(dstCustomers, equals(srcCustomers));

      final srcBills = await (sourceDb.select(sourceDb.bills)).get();
      final dstBills = await (emptyTargetDb.select(emptyTargetDb.bills)).get();
      expect(dstBills, equals(srcBills));

      final srcItems = await (sourceDb.select(sourceDb.billItems)).get();
      final dstItems = await (emptyTargetDb.select(emptyTargetDb.billItems)).get();
      expect(dstItems, equals(srcItems));

      final srcPayments = await (sourceDb.select(sourceDb.payments)).get();
      final dstPayments = await (emptyTargetDb.select(emptyTargetDb.payments)).get();
      expect(dstPayments, equals(srcPayments));

      final srcKhata = await (sourceDb.select(sourceDb.khataEntries)).get();
      final dstKhata = await (emptyTargetDb.select(emptyTargetDb.khataEntries)).get();
      expect(dstKhata, equals(srcKhata));

      final srcStockMov = await (sourceDb.select(sourceDb.stockMovements)).get();
      final dstStockMov =
          await (emptyTargetDb.select(emptyTargetDb.stockMovements)).get();
      expect(dstStockMov, equals(srcStockMov));

      final srcEvents = await (sourceDb.select(sourceDb.eventLog)).get();
      final dstEvents = await (emptyTargetDb.select(emptyTargetDb.eventLog)).get();
      expect(srcEvents, isNotEmpty);
      expect(dstEvents, equals(srcEvents));

      // Verify tampered key or ciphertext is strictly rejected by AES-256-GCM
      final wrongKey = Uint8List(32)..fillRange(0, 32, 9);
      await expectLater(
        () => joinerBootstrap.applyEncryptedSnapshot(
          targetDb: emptyTargetDb,
          envelope: hostSession.lastServedEnvelope!,
          pairingSharedKeyBytes: wrongKey,
        ),
        throwsA(isA<AuthFailure>()),
      );

      await hostSession.stop();
      await sourceDb.close();
      await emptyTargetDb.close();
    });

    testWidgets('PairCounterWizard parses QR invite, tracks bootstrap progress, and displays parity report', (WidgetTester tester) async {
      final offer = PairingInviteQrPayload(
        nodeId: 'counter-main',
        displayName: 'Gupta Main Counter',
        host: '192.168.1.10',
        port: 9443,
        certFingerprintSha256: 'a' * 64,
        x25519PublicKeyBase64: 'AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA=',
        pinCode: '519283',
        nonceBase64: 'AQIDBAUGBwgJCgsMDQ4PEA==',
        expiresAtMs: DateTime.utc(2026, 12, 28).millisecondsSinceEpoch,
      );

      final fakeController = _FakeWizardController(
        onRun: (String qr, String pin, void Function(SnapshotBootstrapProgress) onProgress) async {
          expect(pin, '519283');
          onProgress(
            const SnapshotBootstrapProgress(
              stage: SnapshotBootstrapStage.streamingChunks,
              fraction: 0.55,
              statusMessage: 'Streaming encrypted snapshot chunks...',
            ),
          );
          return const SnapshotParityReport(
            sourceNodeId: 'counter-main',
            schemaVersion: 7,
            tablesRestored: 12,
            totalRowsRestored: 48,
            tableRowCounts: <String, int>{
              'products': 18,
              'bills': 12,
              'event_log': 15,
            },
            uncompressedBytes: 24000,
            compressedBytes: 4200,
            integrityOk: true,
            foreignKeysOk: true,
            plaintextSha256Hex: 'deadbeef',
          );
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pairCounterWizardControllerProvider.overrideWithValue(fakeController),
          ],
          child: const MaterialApp(
            home: PairCounterWizard(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('wizard_qr_input')),
        offer.toQrUri(includePinInQr: true),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('wizard_parsed_offer_box')), findsOneWidget);
      expect(find.textContaining('Gupta Main Counter'), findsOneWidget);

      final startBtn = find.byKey(const ValueKey<String>('wizard_start_button'));
      expect(tester.getSize(startBtn).height, greaterThanOrEqualTo(48));

      await tester.ensureVisible(startBtn);
      await tester.pumpAndSettle();
      await tester.tap(startBtn);
      await tester.pumpAndSettle();

      final parityCard = find.byKey(const ValueKey<String>('wizard_parity_card'));
      await tester.scrollUntilVisible(
        parityCard,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(parityCard, findsOneWidget);
      expect(find.text('100% SQLite Parity Verified'), findsOneWidget);
      expect(find.text('products: 18'), findsOneWidget);
      expect(find.text('event_log: 15'), findsOneWidget);
    });
  });
}

class _FakeWizardController implements PairCounterWizardController {
  _FakeWizardController({required this.onRun});

  final Future<SnapshotParityReport> Function(
    String qrUri,
    String pinCode,
    void Function(SnapshotBootstrapProgress progress) onProgress,
  ) onRun;

  @override
  Future<SnapshotParityReport> runBootstrap({
    required String qrUri,
    required String pinCode,
    required void Function(SnapshotBootstrapProgress progress) onProgress,
  }) =>
      onRun(qrUri, pinCode, onProgress);
}
