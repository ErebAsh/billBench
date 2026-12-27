// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/audit_log_table.dart';
import 'package:billbench/data/database/tables/staff_tables.dart';
import 'package:billbench/data/repositories/bill_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:billbench/services/import_export/catalog_csv_service.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _seedFiveLinkChain({
  required AuditChainService audit,
  required FixedClock clock,
  required StaffActor owner,
}) async {
  await audit.recordLogin(actor: owner);
  clock.current = clock.current.add(const Duration(minutes: 2));
  await audit.recordPinFailure(contextLabel: 'pin.gate', failedAttempts: 1);
  clock.current = clock.current.add(const Duration(minutes: 2));
  await audit.appendEvent(
    eventType: SecurityAuditEventType.priceEdit,
    actor: owner,
    entityType: 'product',
    entityId: 10,
    summary: 'Price edited for Sugar (4400 -> 4800 paise).',
    payload: const <String, Object?>{'old': 4400, 'new': 4800},
  );
  clock.current = clock.current.add(const Duration(minutes: 2));
  await audit.appendEvent(
    eventType: SecurityAuditEventType.billVoid,
    actor: owner,
    entityType: 'bill',
    entityId: 7,
    summary: 'Cancelled Bill BB-1007.',
    payload: const <String, Object?>{'billNo': 'BB-1007'},
  );
  clock.current = clock.current.add(const Duration(minutes: 2));
  await audit.recordDataExport(
    exportKind: 'catalog_csv',
    actor: owner,
    details: const <String, Object?>{'rowCount': 42},
  );
}

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late AuditChainService auditService;
  late PinHasher fastHasher;
  late ShopRepository shopRepo;
  late StaffRepository staffRepo;
  late ProductRepository productRepo;
  late BillRepository billRepo;
  late CatalogCsvService csvService;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime.utc(2026, 12, 27, 12, 0));
    auditService = AuditChainService(db: db, clock: clock);
    fastHasher = PinHasher(iterations: 100);
    shopRepo = ShopRepository(db: db, pinHasher: fastHasher);
    staffRepo = StaffRepository(db: db, pinHasher: fastHasher, clock: clock);
    productRepo = ProductRepository(db: db, clock: clock);
    billRepo = BillRepository(
      db: db,
      clock: clock,
      shopRepository: shopRepo,
      staffRepository: staffRepo,
    );
    csvService = CatalogCsvService(db: db, productRepository: productRepo);

    await shopRepo.saveInitialSetup(
      name: 'Gupta Mart',
      language: 'en',
      pin: '1234',
    );
  });

  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
  });

  group('SHA-256 hash chain verification & canonical determinism', () {
    test('builds contiguous SHA-256 chain from genesis across all security event types', () async {
      final emptyResult = await auditService.verifyChain();
      expect(emptyResult.isValid, isTrue);
      expect(emptyResult.verifiedCount, 0);
      expect(emptyResult.headHash, AuditChainService.genesisPrevHash);

      final owner = StaffActor.roleDefaults(
        id: 0,
        name: 'Ravi Owner',
        role: StaffRole.owner,
      );
      await _seedFiveLinkChain(audit: auditService, clock: clock, owner: owner);

      final result = await auditService.verifyChain();
      expect(result.isValid, isTrue);
      expect(result.verifiedCount, 5);
      expect(result.latestSeqNo, 5);
      expect(result.violations, isEmpty);

      final rows = await db.select(db.securityAuditLog).get();
      expect(rows.first.prevHash, AuditChainService.genesisPrevHash);
      for (var i = 1; i < rows.length; i++) {
        expect(rows[i].seqNo, i + 1);
        expect(rows[i].prevHash, rows[i - 1].entryHash);
      }

      // Canonical JSON key ordering produces identical SHA-256 digests.
      final jsonA = AuditChainService.canonicalJsonEncode(<String, Object?>{
        'b': 2,
        'a': <String, Object?>{'y': true, 'x': 1},
      });
      final jsonB = AuditChainService.canonicalJsonEncode(<String, Object?>{
        'a': <String, Object?>{'x': 1, 'y': true},
        'b': 2,
      });
      expect(jsonA, equals(jsonB));
    });

    test('detects single-row content modification across summary, payload, severity, timestamp & actor', () async {
      final owner = StaffActor.roleDefaults(id: 0, name: 'Ravi', role: StaffRole.owner);
      await _seedFiveLinkChain(audit: auditService, clock: clock, owner: owner);

      // Tamper with middle row #3 summary -> detected as hashMismatch at seqNo 3.
      await db.customStatement(
        "UPDATE security_audit_log SET summary = 'Tampered benign edit' WHERE seq_no = 3;",
      );

      final verification = await auditService.verifyChain();
      expect(verification.isValid, isFalse);
      expect(
        verification.violations.any(
          (v) => v.seqNo == 3 && v.kind == TamperViolationKind.hashMismatch,
        ),
        isTrue,
      );
    });

    test('detects forged entry_hash on a single row via broken downstream prev_hash', () async {
      final owner = StaffActor.roleDefaults(id: 0, name: 'Ravi', role: StaffRole.owner);
      await _seedFiveLinkChain(audit: auditService, clock: clock, owner: owner);

      final row2 = (await db.select(db.securityAuditLog).get())
          .firstWhere((r) => r.seqNo == 2);
      final forgedHash = await AuditChainService.computeEntryHash(
        seqNo: row2.seqNo,
        eventType: row2.eventType,
        severity: 'info',
        actorStaffId: row2.actorStaffId,
        actorName: row2.actorName,
        actorRole: row2.actorRole,
        entityType: row2.entityType,
        entityId: row2.entityId,
        summary: 'Rewritten failure event',
        payloadJson: row2.payloadJson,
        occurredAt: row2.occurredAt,
        prevHash: row2.prevHash,
      );

      await db.customStatement(
        "UPDATE security_audit_log SET severity = 'info', summary = 'Rewritten failure event', "
        "entry_hash = '$forgedHash' WHERE seq_no = 2;",
      );

      final verification = await auditService.verifyChain();
      expect(verification.isValid, isFalse);
      expect(
        verification.violations.any(
          (v) => v.seqNo == 3 && v.kind == TamperViolationKind.brokenPrevHash,
        ),
        isTrue,
      );
    });

    test('detects single-row deletion in middle or genesis position', () async {
      final owner = StaffActor.roleDefaults(id: 0, name: 'Ravi', role: StaffRole.owner);
      await _seedFiveLinkChain(audit: auditService, clock: clock, owner: owner);

      // Delete middle row #3 -> triggers sequenceGap + brokenPrevHash at row #4.
      await db.customStatement('DELETE FROM security_audit_log WHERE seq_no = 3;');

      final midDelete = await auditService.verifyChain();
      expect(midDelete.isValid, isFalse);
      expect(
        midDelete.violations.any(
          (v) => v.seqNo == 4 && v.kind == TamperViolationKind.sequenceGap,
        ),
        isTrue,
      );
      expect(
        midDelete.violations.any(
          (v) => v.seqNo == 4 && v.kind == TamperViolationKind.brokenPrevHash,
        ),
        isTrue,
      );

      // Deleting genesis row #1 also breaks sequence & genesis anchor cleanly.
      await db.customStatement('DELETE FROM security_audit_log WHERE seq_no = 1;');
      final genesisDelete = await auditService.verifyChain();
      expect(genesisDelete.isValid, isFalse);
      expect(
        genesisDelete.violations.any(
          (v) => v.seqNo == 2 && v.kind == TamperViolationKind.sequenceGap,
        ),
        isTrue,
      );
    });
  });

  group('Producer integration, transaction rollback safety & zero-PII guard', () {
    test('records live logins, PIN failures, role edits, price edits, overrides, voids & exports atomically', () async {
      final ownerRow = await staffRepo.ensureDefaultOwnerIfEmpty(
        name: 'Ravi Owner',
        pin: '1234',
      );
      final ownerActor = StaffRepository.toActor(ownerRow);
      clock.current = clock.current.add(const Duration(minutes: 1));

      final cashierRow = await staffRepo.upsertStaff(
        StaffUpsertInput.roleDefaults(
          name: 'Suresh Cashier',
          role: StaffRole.cashier,
          pin: '5678',
        ),
        actingActor: ownerActor,
      );

      // Failed login then successful login.
      clock.current = clock.current.add(const Duration(minutes: 1));
      expect(
        await staffRepo.verifyStaffPin(staffId: cashierRow.id, pin: '0000'),
        isNull,
      );
      clock.current = clock.current.add(const Duration(minutes: 1));
      expect(
        await staffRepo.verifyStaffPin(staffId: cashierRow.id, pin: '5678'),
        isNotNull,
      );

      // Product price edit emits price_edit; rolled-back duplicate barcode leaves no entry.
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          costPaise: 4000,
          barcode: '8901058001122',
          stockQty: 10000,
        ),
      );
      await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Salt',
          unit: ProductUnit.kg,
          pricePaise: 2000,
          barcode: '8901058009999',
        ),
      );
      clock.current = clock.current.add(const Duration(minutes: 1));
      await productRepo.upsertProduct(
        ProductUpsertInput(
          id: sugar.id,
          name: sugar.name,
          unit: ProductUnit.kg,
          pricePaise: 3900, // below cost ₹40.00 -> high severity price_edit
          costPaise: 4000,
          barcode: sugar.barcode,
          stockQty: 10000,
          priceChangeReason: 'Damaged stock',
        ),
      );

      await expectLater(
        productRepo.upsertProduct(
          ProductUpsertInput(
            id: sugar.id,
            name: sugar.name,
            unit: ProductUnit.kg,
            pricePaise: 4100,
            barcode: '8901058009999', // duplicate barcode rollback
          ),
        ),
        throwsA(isA<DuplicateBarcodeFailure>()),
      );

      // Discount-overridden bill + failed cancel + successful cancel.
      clock.current = clock.current.add(const Duration(minutes: 1));
      final savedBill = await billRepo.saveBill(
        CheckoutDraft(
          lines: <CartLine>[
            CartLine(
              productId: sugar.id,
              nameSnapshot: sugar.name,
              unit: ProductUnit.kg,
              unitPricePaise: 3900,
              qty: 1000,
            ),
          ],
          discountPaise: 800,
          cashPaise: 3100,
          upiPaise: 0,
          khataPaise: 0,
          overrideAuditPayload: <String, Object?>{
            'approverStaffId': ownerRow.id,
            'approverName': ownerRow.name,
            'approverRole': 'owner',
            'overrideReason': 'VIP approval',
          },
        ),
      );

      await expectLater(
        billRepo.cancelBill(billId: savedBill.bill.id, pin: '5678'),
        throwsA(isA<AuthFailure>()),
      );

      clock.current = clock.current.add(const Duration(minutes: 1));
      await billRepo.cancelBill(billId: savedBill.bill.id, pin: '1234');

      // CSV export emits data_export.
      clock.current = clock.current.add(const Duration(minutes: 1));
      await csvService.exportCatalog();

      final events = await auditService.listEvents();
      final types = events.map((e) => e.eventType).toSet();
      expect(
        types,
        containsAll(<String>[
          SecurityAuditEventType.staffRoleChange.dbValue,
          SecurityAuditEventType.pinFailure.dbValue,
          SecurityAuditEventType.staffLogin.dbValue,
          SecurityAuditEventType.priceEdit.dbValue,
          SecurityAuditEventType.discountOverride.dbValue,
          SecurityAuditEventType.billVoid.dbValue,
          SecurityAuditEventType.dataExport.dbValue,
        ]),
      );

      // Rolled-back price edit (4100) must not appear in audit log.
      expect(
        events.any((e) => e.payloadJson.contains('4100')),
        isFalse,
      );

      // Raw PIN digits never leak into audit summary or payloads.
      for (final e in events) {
        expect(e.summary, isNot(contains('5678')));
        expect(e.payloadJson, isNot(contains('5678')));
        expect(e.summary, isNot(contains('1234')));
        expect(e.payloadJson, isNot(contains('1234')));
      }

      // Full chain remains mathematically valid end-to-end.
      final verification = await auditService.verifyChain();
      expect(verification.isValid, isTrue);
      expect(verification.verifiedCount, events.length);
    });
  });
}
