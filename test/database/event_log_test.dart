// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math';

import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/core/sync/uuid_v7.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:billbench/data/repositories/khata_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/stock_repository.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late HybridLogicalClock hlc;
  late EventLogRepository eventLogRepo;
  late ShopRepository shopRepo;
  late ProductRepository productRepo;
  late CustomerRepository customerRepo;
  late StockRepository stockRepo;
  late BillRepository billRepo;
  late KhataRepository khataRepo;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime.utc(2026, 12, 27, 5, 0, 0));
    hlc = HybridLogicalClock(
      nodeId: 'counter-1',
      wallClockMs: () => clock.now().toUtc().millisecondsSinceEpoch,
    );
    eventLogRepo = EventLogRepository(
      db: db,
      hlc: hlc,
      uuidGenerator: UuidV7Generator(
        random: Random(11),
        nowMs: () => clock.now().toUtc().millisecondsSinceEpoch,
      ),
      clock: clock,
    );
    shopRepo = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
    await shopRepo.saveInitialSetup(
      name: 'Shree Ganesh Store',
      language: 'en',
      pin: '1234',
      upiId: 'ganesh@upi',
    );
    productRepo = ProductRepository(db: db);
    customerRepo = CustomerRepository(db: db);
    stockRepo = StockRepository(
      db: db,
      clock: clock,
      eventLogRepository: eventLogRepo,
    );
    billRepo = BillRepository(
      db: db,
      clock: clock,
      shopRepository: shopRepo,
      eventLogRepository: eventLogRepo,
    );
    khataRepo = KhataRepository(
      db: db,
      clock: clock,
      eventLogRepository: eventLogRepo,
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('Phase 101 EventLogRepository & Transactional Causal Ordering', () {
    test(
      'records causally ordered non-PII events across stock, billing, khata, and backward clock skew, rolling back cleanly on failure',
      () async {
        final sugar = await productRepo.upsertProduct(
          const ProductUpsertInput(
            name: 'Sugar',
            unit: ProductUnit.kg,
            pricePaise: 4400,
          ),
        );
        final customer = await customerRepo.createCustomer(
          name: 'Ramesh Verma',
          phone: '9876543210',
          creditLimitPaise: 50000,
        );

        // 1. Stock adjustment emits 'stock.adjusted'.
        await stockRepo.adjustStock(
          productId: sugar.id,
          qtyDelta: 5000,
          reason: StockAdjustmentReason.purchase,
        );

        // 2. Simulate OS wall clock jumping BACKWARD by 30 seconds before checkout!
        clock.current = DateTime.utc(2026, 12, 27, 4, 59, 30);

        // 3. Atomic failure during saveBill must roll back event_log too (`T9`).
        await expectLater(
          () => billRepo.saveBill(
            CheckoutDraft(
              lines: <CartLine>[
                CartLine(
                  productId: sugar.id,
                  nameSnapshot: sugar.name,
                  unit: ProductUnit.kg,
                  unitPricePaise: sugar.pricePaise,
                  qty: 1000,
                ),
              ],
              discountPaise: 0,
              cashPaise: 4400,
              upiPaise: 0,
              khataPaise: 0,
            ),
            onBeforeCommit: (_) async {
              throw StateError('Simulated mid-transaction crash');
            },
          ),
          throwsStateError,
        );
        expect(await eventLogRepo.countEvents(), 1);

        // 4. Successful credit bill emits 'bill.finalized'.
        final savedBill = await billRepo.saveBill(
          CheckoutDraft(
            lines: <CartLine>[
              CartLine(
                productId: sugar.id,
                nameSnapshot: sugar.name,
                unit: ProductUnit.kg,
                unitPricePaise: sugar.pricePaise,
                qty: 500,
              ),
            ],
            discountPaise: 0,
            cashPaise: 0,
            upiPaise: 0,
            khataPaise: 2200,
            customerId: customer.id,
          ),
        );

        // 5. Khata repayment + dispute-proof note update emit khata events without leaking PII.
        final repayment = await khataRepo.recordRepayment(
          customerId: customer.id,
          amountPaise: 1000,
          method: 'upi',
          note: 'Paid by Ramesh (+91 9876543210)',
        );
        await khataRepo.updateEntryNote(
          entryId: repayment.id,
          note: 'Verified by Ramesh (+91 9876543210)',
        );

        // 6. PIN-gated bill cancellation emits 'bill.cancelled'.
        await billRepo.cancelBill(billId: savedBill.bill.id, pin: '1234');

        final events = await eventLogRepo.listCausalEvents();
        expect(
          events.map((DomainEventRecord e) => e.row.eventType).toList(),
          equals(<String>[
            'stock.adjusted',
            'bill.finalized',
            'khata.repayment_recorded',
            'khata.note_updated',
            'bill.cancelled',
          ]),
        );

        // Assert strict causal HLC order, valid monotonic UUIDv7 IDs, and zero PII leakage.
        for (var i = 0; i < events.length; i++) {
          final current = events[i];
          expect(UuidV7Generator.isValid(current.row.eventId), isTrue);
          expect(current.row.payloadJson, isNot(contains('Ramesh')));
          expect(current.row.payloadJson, isNot(contains('9876543210')));
          if (i > 0) {
            expect(events[i - 1].hlc.compareTo(current.hlc), lessThan(0));
            expect(
              UuidV7Generator.compare(
                events[i - 1].row.eventId,
                current.row.eventId,
              ),
              lessThan(0),
            );
          }
        }

        // Entity filter isolates events for the cancelled bill.
        final billEvents = await eventLogRepo.listEventsForEntity(
          entityType: 'bill',
          entityId: savedBill.bill.id,
        );
        expect(
          billEvents.map((DomainEventRecord e) => e.row.eventType).toList(),
          equals(<String>['bill.finalized', 'bill.cancelled']),
        );
      },
    );

    test('receiveRemoteEvent is idempotent and preserves cross-node causal ordering', () async {
      final peerGenerator = UuidV7Generator(
        random: Random(99),
        nowMs: () => DateTime.utc(2026, 12, 27, 5, 0, 10).millisecondsSinceEpoch,
      );
      final peerEventId = peerGenerator.next();
      final remoteSkewedHlc = HlcTimestamp(
        physicalMs: DateTime.utc(2026, 12, 27, 5, 0, 10).millisecondsSinceEpoch,
        logicalCounter: 7,
        nodeId: 'counter-2',
      );

      final first = await eventLogRepo.receiveRemoteEvent(
        eventId: peerEventId,
        entityType: 'stock',
        entityId: 42,
        eventType: 'stock.adjusted',
        payload: const <String, Object?>{'productId': 42, 'qtyDelta': 10},
        remoteHlc: remoteSkewedHlc,
        createdAt: '2026-12-27T05:00:10Z',
      );

      // Re-receiving identical remote event is an idempotent no-op.
      final duplicate = await eventLogRepo.receiveRemoteEvent(
        eventId: peerEventId,
        entityType: 'stock',
        entityId: 42,
        eventType: 'stock.adjusted',
        payload: const <String, Object?>{'productId': 42, 'qtyDelta': 10},
        remoteHlc: remoteSkewedHlc,
        createdAt: '2026-12-27T05:00:10Z',
      );
      expect(duplicate.id, first.id);

      // Next local event causally succeeds the skewed peer event!
      final localAfter = await eventLogRepo.appendEvent(
        entityType: 'stock',
        entityId: 42,
        eventType: 'stock.adjusted',
        payload: const <String, Object?>{'productId': 42, 'qtyDelta': -2},
      );
      final localHlc = HlcTimestamp(
        physicalMs: localAfter.hlcPhysicalMs,
        logicalCounter: localAfter.hlcLogical,
        nodeId: localAfter.nodeId,
      );
      expect(localHlc.compareTo(remoteSkewedHlc), greaterThan(0));
      expect(await eventLogRepo.countEvents(), 2);
    });
  });
}
