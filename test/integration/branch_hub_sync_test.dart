// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/branch_tables.dart';
import 'package:billbench/domain/sync/branch_namespace.dart';
import 'package:billbench/services/sync/branch_hub_aggregator.dart';
import 'package:billbench/services/sync/delta_packet_codec.dart';
import 'package:billbench/services/sync/pairing_handshake.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestClock implements AppClock {
  _TestClock(this._now);

  DateTime _now;

  void advance(Duration delta) {
    _now = _now.add(delta);
  }

  @override
  DateTime now() => _now;

  @override
  String todayBusinessDate() => _now.toUtc().toIso8601String().substring(0, 10);

  @override
  String nowIsoTimestamp() => _now.toUtc().toIso8601String();
}

Future<({int productId, int customerId})> _seedHubCatalog(AppDatabase db) async {
  await db.into(db.shops).insert(
        ShopsCompanion.insert(
          id: const Value<int>(1),
          name: 'Gupta Multi-Branch Mart',
        ),
      );
  final productId = await db.into(db.products).insert(
        ProductsCompanion.insert(
          id: const Value<int>(1),
          name: 'Basmati Rice',
          unit: ProductUnit.kg.dbValue,
          pricePaise: 12000,
          stockQty: const Value<int>(100),
        ),
      );
  final customerId = await db.into(db.customers).insert(
        CustomersCompanion.insert(
          id: const Value<int>(1),
          name: 'Ramesh Sharma',
        ),
      );
  return (productId: productId, customerId: customerId);
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  group('Phase 173 Encrypted Hub-and-Spoke Branch Delta Aggregator', () {
    test('DeltaPacketCodec compresses, encrypts, and rejects wrong key or tampered envelopes', () async {
      final codec = DeltaPacketCodec();
      final key = Uint8List.fromList(List<int>.generate(32, (int i) => i + 1));
      final wrongKey =
          Uint8List.fromList(List<int>.generate(32, (int i) => 255 - i));

      const storeUid = 'gupta-mart';
      final sender = BranchNamespace.formatNodeId(
        storeUid: storeUid,
        branchId: 2,
        branchCode: 'BR02',
        rawNodeId: 'counter-1',
      );
      final hlc = HlcTimestamp(
        physicalMs: 1798700000000,
        logicalCounter: 1,
        nodeId: sender,
      );

      final packet = BranchDeltaPacket(
        packetId: 'pkt-1',
        storeUid: storeUid,
        branchId: 2,
        branchCode: 'BR02',
        senderNodeId: sender,
        toCursorHlc: hlc,
        events: <BranchDeltaEvent>[
          BranchDeltaEvent(
            eventId: '01944000-0000-7000-8000-000000000101',
            branchId: 2,
            branchCode: 'BR02',
            storeUid: storeUid,
            entityType: 'bill',
            entityId: 11,
            eventType: 'bill.created',
            hlc: hlc,
            payload: <String, Object?>{'billNo': 'B101', 'totalPaise': 24000},
            createdAtIso: '2026-12-31T09:05:00Z',
          ),
        ],
        mutations: const <BranchLedgerMutation>[],
      );

      final envelope = await codec.encodePacket(
        packet: packet,
        sharedKeyBytes: key,
      );
      expect(envelope.magic, EncryptedBranchDeltaEnvelope.wireMagic);

      final decoded = await codec.decodePacket(
        envelope: envelope,
        sharedKeyBytes: key,
        expectedStoreUid: storeUid,
      );
      expect(decoded.events.single.eventId, packet.events.single.eventId);
      expect(decoded.toCursorHlc, hlc);

      await expectLater(
        () => codec.decodePacket(
          envelope: envelope,
          sharedKeyBytes: wrongKey,
          expectedStoreUid: storeUid,
        ),
        throwsA(isA<AuthFailure>()),
      );

      final tampered = EncryptedBranchDeltaEnvelope(
        magic: envelope.magic,
        packetId: envelope.packetId,
        storeUid: envelope.storeUid,
        branchId: envelope.branchId,
        branchCode: envelope.branchCode,
        senderNodeId: envelope.senderNodeId,
        plaintextSha256Hex: envelope.plaintextSha256Hex,
        nonceBase64: envelope.nonceBase64,
        cipherTextBase64: envelope.cipherTextBase64,
        macBase64: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
      );
      await expectLater(
        () => codec.decodePacket(
          envelope: tampered,
          sharedKeyBytes: key,
          expectedStoreUid: storeUid,
        ),
        throwsA(isA<AuthFailure>()),
      );
    });

    test('concurrently syncs 2 paired branches over loopback mTLS with monotonic cursors and zero duplicates on replay', () async {
      final clock = _TestClock(DateTime.utc(2026, 12, 31, 9, 0, 0));
      final certFactory = MeshCertificateFactory(clock: clock);
      const storeUid = 'gupta-mart';

      final hubDb = AppDatabase(NativeDatabase.memory());
      final b2Db = AppDatabase(NativeDatabase.memory());
      final b3Db = AppDatabase(NativeDatabase.memory());
      addTearDown(hubDb.close);
      addTearDown(b2Db.close);
      addTearDown(b3Db.close);

      final seeded = await _seedHubCatalog(hubDb);
      expect(seeded.productId, 1);
      expect(seeded.customerId, 1);

      // Register Branch 2 and Branch 3 + isolated starting branch stocks on Hub.
      await hubDb.into(hubDb.branches).insert(
            BranchesCompanion.insert(
              id: const Value<int>(2),
              storeUid: storeUid,
              branchCode: 'BR02',
              name: 'Station Road Outlet',
              role: Value<String>(BranchRole.outlet.dbValue),
              createdAt: clock.nowIsoTimestamp(),
              updatedAt: clock.nowIsoTimestamp(),
            ),
          );
      await hubDb.into(hubDb.branches).insert(
            BranchesCompanion.insert(
              id: const Value<int>(3),
              storeUid: storeUid,
              branchCode: 'BR03',
              name: 'Market Chowk Outlet',
              role: Value<String>(BranchRole.outlet.dbValue),
              createdAt: clock.nowIsoTimestamp(),
              updatedAt: clock.nowIsoTimestamp(),
            ),
          );
      await hubDb.into(hubDb.branchStockBalances).insert(
            BranchStockBalancesCompanion.insert(
              branchId: 2,
              productId: 1,
              stockQty: const Value<int>(50),
              updatedAt: clock.nowIsoTimestamp(),
            ),
          );
      await hubDb.into(hubDb.branchStockBalances).insert(
            BranchStockBalancesCompanion.insert(
              branchId: 3,
              productId: 1,
              stockQty: const Value<int>(30),
              updatedAt: clock.nowIsoTimestamp(),
            ),
          );

      final b2NodeId = BranchNamespace.formatNodeId(
        storeUid: storeUid,
        branchId: 2,
        branchCode: 'BR02',
        rawNodeId: 'pos-1',
      );
      final b3NodeId = BranchNamespace.formatNodeId(
        storeUid: storeUid,
        branchId: 3,
        branchCode: 'BR03',
        rawNodeId: 'pos-1',
      );

      final hubIdentity = await certFactory.generateIdentity(
        nodeId: '$storeUid/b1/MAIN/hub-1',
        displayName: 'Head Office Hub',
      );
      final b2Identity = await certFactory.generateIdentity(
        nodeId: b2NodeId,
        displayName: 'BR02 POS-1',
      );
      final b3Identity = await certFactory.generateIdentity(
        nodeId: b3NodeId,
        displayName: 'BR03 POS-1',
      );

      final hub = BranchHubAggregator(
        db: hubDb,
        storeUid: storeUid,
        hubIdentity: hubIdentity,
        clock: clock,
      );
      final port = await hub.start(address: '127.0.0.1', port: 0);
      addTearDown(hub.stop);
      expect(port, greaterThan(0));
      expect(hub.isRunning, isTrue);

      final b2Client = BranchSpokeSyncClient(
        db: b2Db,
        branch: const BranchIdentity(
          storeUid: storeUid,
          branchId: 2,
          branchCode: 'BR02',
          name: 'Station Road Outlet',
        ),
        rawNodeId: 'pos-1',
        localIdentity: b2Identity,
        wallClock: clock,
      );
      final b3Client = BranchSpokeSyncClient(
        db: b3Db,
        branch: const BranchIdentity(
          storeUid: storeUid,
          branchId: 3,
          branchCode: 'BR03',
          name: 'Market Chowk Outlet',
        ),
        rawNodeId: 'pos-1',
        localIdentity: b3Identity,
        wallClock: clock,
      );

      final offerB2 = hub.createBranchPairingOffer(
        host: '127.0.0.1',
        pinCode: '246810',
      );
      final pairedHubForB2 = await b2Client.pairWithHub(
        offer: offerB2,
        pinCode: '246810',
      );

      final offerB3 = hub.createBranchPairingOffer(
        host: '127.0.0.1',
        pinCode: '135790',
      );
      final pairedHubForB3 = await b3Client.pairWithHub(
        offer: offerB3,
        pinCode: '135790',
      );

      final b2Hlc1 = HlcTimestamp(
        physicalMs: 1798707600000,
        logicalCounter: 1,
        nodeId: b2NodeId,
      );
      final b2Hlc2 = HlcTimestamp(
        physicalMs: 1798707600000,
        logicalCounter: 2,
        nodeId: b2NodeId,
      );
      final b3Hlc1 = HlcTimestamp(
        physicalMs: 1798707601000,
        logicalCounter: 1,
        nodeId: b3NodeId,
      );
      final b3Hlc2 = HlcTimestamp(
        physicalMs: 1798707602000,
        logicalCounter: 1,
        nodeId: b3NodeId,
      );

      // Seed local event_log mutations in Branch 2 DB and Branch 3 DB.
      final b2SaleMutation = BranchLedgerMutation(
        eventId: '01944000-0000-7000-8000-000000000201',
        kind: BranchMutationKind.saleBill,
        hlc: b2Hlc1,
        createdAtIso: '2026-12-31T09:05:00Z',
        billNo: 'B101',
        customerId: 1,
        subtotalPaise: 24000,
        totalPaise: 24000,
        cashPaise: 14000,
        khataPaise: 10000,
        saleLines: const <BranchSaleLineMutation>[
          BranchSaleLineMutation(
            productId: 1,
            nameSnapshot: 'Basmati Rice',
            qty: 2,
            unitPricePaise: 12000,
            lineTotalPaise: 24000,
          ),
        ],
      );
      final b2StockAdjMutation = BranchLedgerMutation(
        eventId: '01944000-0000-7000-8000-000000000202',
        kind: BranchMutationKind.stockAdjustment,
        hlc: b2Hlc2,
        createdAtIso: '2026-12-31T09:06:00Z',
        productId: 1,
        qtyDelta: 5,
      );

      await b2Db.into(b2Db.eventLog).insert(
            EventLogCompanion.insert(
              branchId: const Value<int>(2),
              eventId: b2SaleMutation.eventId,
              entityType: 'bill',
              entityId: 101,
              eventType: 'branch_delta.sale_bill',
              hlcPhysicalMs: b2Hlc1.physicalMs,
              hlcLogical: b2Hlc1.logicalCounter,
              nodeId: b2NodeId,
              payloadJson: jsonEncode(<String, dynamic>{
                'branchMutation': b2SaleMutation.toJson(),
              }),
              createdAt: b2SaleMutation.createdAtIso,
            ),
          );
      await b2Db.into(b2Db.eventLog).insert(
            EventLogCompanion.insert(
              branchId: const Value<int>(2),
              eventId: b2StockAdjMutation.eventId,
              entityType: 'stock',
              entityId: 1,
              eventType: 'branch_delta.stock_adjustment',
              hlcPhysicalMs: b2Hlc2.physicalMs,
              hlcLogical: b2Hlc2.logicalCounter,
              nodeId: b2NodeId,
              payloadJson: jsonEncode(<String, dynamic>{
                'branchMutation': b2StockAdjMutation.toJson(),
              }),
              createdAt: b2StockAdjMutation.createdAtIso,
            ),
          );

      // Notice Branch 3 reuses billNo 'B101' offline — Hub must namespace cleanly to 'BR03-B101' without collision!
      final b3SaleMutation = BranchLedgerMutation(
        eventId: '01944000-0000-7000-8000-000000000301',
        kind: BranchMutationKind.saleBill,
        hlc: b3Hlc1,
        createdAtIso: '2026-12-31T09:05:10Z',
        billNo: 'B101',
        customerId: 1,
        subtotalPaise: 36000,
        totalPaise: 36000,
        upiPaise: 36000,
        saleLines: const <BranchSaleLineMutation>[
          BranchSaleLineMutation(
            productId: 1,
            nameSnapshot: 'Basmati Rice',
            qty: 3,
            unitPricePaise: 12000,
            lineTotalPaise: 36000,
          ),
        ],
      );
      final b3RepayMutation = BranchLedgerMutation(
        eventId: '01944000-0000-7000-8000-000000000302',
        kind: BranchMutationKind.khataRepayment,
        hlc: b3Hlc2,
        createdAtIso: '2026-12-31T09:07:00Z',
        customerId: 1,
        repaymentAmountPaise: 4000,
        paymentMethod: 'upi',
      );

      final packetB3 = BranchDeltaPacket(
        packetId: 'pkt-b3-1',
        storeUid: storeUid,
        branchId: 3,
        branchCode: 'BR03',
        senderNodeId: b3NodeId,
        toCursorHlc: b3Hlc2,
        events: const <BranchDeltaEvent>[],
        mutations: <BranchLedgerMutation>[b3SaleMutation, b3RepayMutation],
      );

      // Run BOTH branches concurrently over real loopback mTLS sockets.
      final results = await Future.wait<BranchDeltaIngestReceipt?>(<Future<BranchDeltaIngestReceipt?>>[
        b2Client.pushPendingDeltasToHub(
          hubPeer: pairedHubForB2,
          host: '127.0.0.1',
          port: port,
          packetId: 'pkt-b2-1',
        ),
        b3Client.pushPacketToHub(
          packet: packetB3,
          hubPeer: pairedHubForB3,
          host: '127.0.0.1',
          port: port,
        ),
      ]);

      final b2Receipt = results[0]!;
      final b3Receipt = results[1]!;
      expect(b2Receipt.acceptedCount, 2);
      expect(b3Receipt.acceptedCount, 2);

      // Spoke watermarks advanced monotonically; no more pending events on B2.
      expect(await b2Client.readAckedWatermark(), b2Hlc2);
      expect(await b3Client.readAckedWatermark(), b3Hlc2);
      final nothingLeft = await b2Client.pushPendingDeltasToHub(
        hubPeer: pairedHubForB2,
        host: '127.0.0.1',
        port: port,
        packetId: 'pkt-b2-2',
      );
      expect(nothingLeft, isNull);

      // Verify Hub persisted isolated bills, payments, khata entries, and branch stock balances.
      final hubBills = await hubDb.select(hubDb.bills).get();
      expect(hubBills.length, 2);
      expect(
        hubBills.map((BillRow b) => b.billNo).toSet(),
        <String>{'BR02-B101', 'BR03-B101'},
      );

      // Stock: BR02 started 50 - 2 (sale) + 5 (adj) = 53; BR03 started 30 - 3 (sale) = 27.
      expect(await hub.branchStockQty(branchId: 2, productId: 1), 53);
      expect(await hub.branchStockQty(branchId: 3, productId: 1), 27);

      final hubKhata = await hubDb.select(hubDb.khataEntries).get();
      expect(hubKhata.length, 2);
      final netKhataPaise = hubKhata.fold<int>(
        0,
        (int sum, KhataEntryRow row) => sum + row.amountPaise,
      );
      expect(netKhataPaise, 6000); // +10000 credit (BR02) - 4000 repayment (BR03)

      final hubPayments = await hubDb.select(hubDb.payments).get();
      expect(hubPayments.length, 3); // cash 14000 + upi 36000 + upi repay 4000

      // Verify Hub persisted monotonic HLC cursors in branch_node_bindings.
      expect(await hub.branchNodeCursor(branchId: 2, rawNodeId: 'pos-1'), b2Hlc2);
      expect(await hub.branchNodeCursor(branchId: 3, rawNodeId: 'pos-1'), b3Hlc2);

      // Re-replay identical encrypted packets concurrently (simulating reconnect retry).
      final b2RawPacket = BranchDeltaPacket(
        packetId: 'pkt-b2-replay',
        storeUid: storeUid,
        branchId: 2,
        branchCode: 'BR02',
        senderNodeId: b2NodeId,
        toCursorHlc: b2Hlc2,
        events: const <BranchDeltaEvent>[],
        mutations: <BranchLedgerMutation>[b2SaleMutation, b2StockAdjMutation],
      );
      await Future.wait<BranchDeltaIngestReceipt>(<Future<BranchDeltaIngestReceipt>>[
        b2Client.pushPacketToHub(
          packet: b2RawPacket,
          hubPeer: pairedHubForB2,
          host: '127.0.0.1',
          port: port,
        ),
        b3Client.pushPacketToHub(
          packet: packetB3,
          hubPeer: pairedHubForB3,
          host: '127.0.0.1',
          port: port,
        ),
      ]);

      // Zero duplicate rows after replay!
      expect((await hubDb.select(hubDb.bills).get()).length, 2);
      expect((await hubDb.select(hubDb.khataEntries).get()).length, 2);
      expect((await hubDb.select(hubDb.payments).get()).length, 3);
      expect((await hubDb.select(hubDb.eventLog).get()).length, 4);
      expect(await hub.branchStockQty(branchId: 2, productId: 1), 53);
      expect(await hub.branchStockQty(branchId: 3, productId: 1), 27);
      expect(hub.status.totalDuplicatesSkipped, 4);
    });
  });
}
