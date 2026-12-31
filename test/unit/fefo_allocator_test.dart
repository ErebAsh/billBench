// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/domain/inventory/fefo_allocator.dart';
import 'package:flutter_test/flutter_test.dart';

FefoBatchCandidate _batch({
  required int id,
  int productId = 1,
  required String batchNo,
  int qtyRemaining = 1000,
  int costPaise = 4000,
  int mrpPaise = 4800,
  String? expiryDate,
  String createdAt = '2026-12-01T10:00:00Z',
  bool isOpeningDeficit = false,
}) {
  return FefoBatchCandidate(
    batchId: id,
    productId: productId,
    batchNo: batchNo,
    mrpPaise: mrpPaise,
    costPaise: costPaise,
    qtyRemaining: qtyRemaining,
    expiryDate: expiryDate,
    createdAt: createdAt,
    isOpeningDeficit: isOpeningDeficit,
  );
}

void main() {
  group('Phase 159 FefoAllocator Sorting & Allocation', () {
    test('orders earliest expiry first, FIFO within equal expiry, and null-expiry last', () {
      final unsorted = <FefoBatchCandidate>[
        _batch(id: 10, batchNo: 'OPENING-UNBATCHED', expiryDate: null, createdAt: '2026-10-01T09:00:00Z'),
        _batch(id: 11, batchNo: 'LOT-MAR-LATE', expiryDate: '2027-03-15', createdAt: '2026-11-10T09:00:00Z'),
        _batch(id: 12, batchNo: 'LOT-MAR-EARLY', expiryDate: '2027-03-15', createdAt: '2026-11-01T09:00:00Z'),
        _batch(id: 13, batchNo: 'LOT-JAN', expiryDate: '2027-01-10', createdAt: '2026-11-20T09:00:00Z'),
        _batch(id: 14, batchNo: 'LOT-MAR-TIE', expiryDate: '2027-03-15', createdAt: '2026-11-01T09:00:00Z'),
      ];

      final sorted = FefoAllocator.sortFefo(unsorted);
      expect(
        sorted.map((c) => c.batchNo).toList(),
        <String>[
          'LOT-JAN',
          'LOT-MAR-EARLY',
          'LOT-MAR-TIE',
          'LOT-MAR-LATE',
          'OPENING-UNBATCHED',
        ],
      );
    });

    test('splits requested quantity deterministically across multiple FEFO batches and computes exact integer-paise COGS', () {
      final pool = <FefoBatchCandidate>[
        _batch(id: 1, batchNo: 'OPENING-UNBATCHED', qtyRemaining: 2000, costPaise: 3800, expiryDate: null),
        _batch(id: 2, batchNo: 'LOT-FEB', qtyRemaining: 400, costPaise: 4000, expiryDate: '2027-02-01'),
        _batch(id: 3, batchNo: 'LOT-JAN', qtyRemaining: 300, costPaise: 4200, expiryDate: '2027-01-15'),
      ];

      final plan = FefoAllocator.planAllocation(
        productId: 1,
        requestedQty: 1200,
        candidates: pool,
      );

      expect(plan.isFullyCoveredByPositiveBatches, isTrue);
      expect(plan.usedOverride, isFalse);
      expect(plan.unallocatedDeficitQty, 0);
      expect(plan.slices, hasLength(3));
      expect(plan.slices[0].batchNo, 'LOT-JAN');
      expect(plan.slices[0].qtyAllocated, 300);
      expect(plan.slices[1].batchNo, 'LOT-FEB');
      expect(plan.slices[1].qtyAllocated, 400);
      expect(plan.slices[2].batchNo, 'OPENING-UNBATCHED');
      expect(plan.slices[2].qtyAllocated, 500);

      // Integer paise COGS: 300g*4200/kg + 400g*4000/kg + 500g*3800/kg = 1260 + 1600 + 1900 = 4760 paise
      expect(plan.totalSliceCostPaise(ProductUnit.kg), 4760);

      // Mutated pool tracks exact remaining quantities.
      expect(pool.firstWhere((c) => c.batchId == 3).qtyRemaining, 0);
      expect(pool.firstWhere((c) => c.batchId == 2).qtyRemaining, 0);
      expect(pool.firstWhere((c) => c.batchId == 1).qtyRemaining, 1500);
    });

    test('supports sequential multi-line allocation for the same SKU within one checkout without double-spending', () {
      final pool = <FefoBatchCandidate>[
        _batch(id: 1, batchNo: 'LOT-A', qtyRemaining: 500, expiryDate: '2027-01-01'),
        _batch(id: 2, batchNo: 'LOT-B', qtyRemaining: 700, expiryDate: '2027-02-01'),
      ];

      final line1 = FefoAllocator.planAllocation(
        productId: 1,
        requestedQty: 300,
        candidates: pool,
      );
      final line2 = FefoAllocator.planAllocation(
        productId: 1,
        requestedQty: 450,
        candidates: pool,
      );

      expect(line1.slices.single.batchId, 1);
      expect(line1.slices.single.qtyAllocated, 300);

      expect(line2.slices, hasLength(2));
      expect(line2.slices[0].batchId, 1);
      expect(line2.slices[0].qtyAllocated, 200);
      expect(line2.slices[1].batchId, 2);
      expect(line2.slices[1].qtyAllocated, 250);
    });

    test('honors explicit overrideBatchId first, spills remainder in FEFO order, and rejects invalid overrides', () {
      final pool = <FefoBatchCandidate>[
        _batch(id: 1, batchNo: 'LOT-JAN', qtyRemaining: 600, expiryDate: '2027-01-01'),
        _batch(id: 2, batchNo: 'LOT-MAY', qtyRemaining: 400, expiryDate: '2027-05-01'),
        _batch(id: 3, productId: 99, batchNo: 'OTHER-SKU', qtyRemaining: 500, expiryDate: '2027-01-01'),
      ];

      // Override LOT-MAY (400g) for a 750g request -> takes 400g from LOT-MAY + 350g from LOT-JAN.
      final plan = FefoAllocator.planAllocation(
        productId: 1,
        requestedQty: 750,
        candidates: pool,
        overrideBatchId: 2,
      );
      expect(plan.usedOverride, isTrue);
      expect(plan.slices, hasLength(2));
      expect(plan.slices[0].batchId, 2);
      expect(plan.slices[0].isOverride, isTrue);
      expect(plan.slices[0].qtyAllocated, 400);
      expect(plan.slices[1].batchId, 1);
      expect(plan.slices[1].isOverride, isFalse);
      expect(plan.slices[1].qtyAllocated, 350);

      // Strict override rejects spill when override batch lacks full qty.
      expect(
        () => FefoAllocator.planAllocation(
          productId: 1,
          requestedQty: 300,
          candidates: pool,
          overrideBatchId: 1, // only 250 left
          strictOverrideOnly: true,
        ),
        throwsA(isA<ValidationFailure>()),
      );

      // Wrong-product or missing override batch rejects cleanly.
      expect(
        () => FefoAllocator.planAllocation(
          productId: 1,
          requestedQty: 100,
          candidates: pool,
          overrideBatchId: 3,
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => FefoAllocator.planAllocation(
          productId: 1,
          requestedQty: 100,
          candidates: pool,
          overrideBatchId: 999,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('tracks oversold deficit cleanly when allowNegativeDeficit is true and rejects when false', () {
      final pool = <FefoBatchCandidate>[
        _batch(id: 1, batchNo: 'LOT-1', qtyRemaining: 250, expiryDate: '2027-01-01'),
        _batch(id: 2, batchNo: 'OPENING-DEFICIT', qtyRemaining: -100, isOpeningDeficit: true),
      ];

      final oversellPlan = FefoAllocator.planAllocation(
        productId: 1,
        requestedQty: 400,
        candidates: List<FefoBatchCandidate>.of(pool),
        allowNegativeDeficit: true,
      );
      expect(oversellPlan.totalAllocatedFromBatches, 250);
      expect(oversellPlan.unallocatedDeficitQty, 150);
      expect(oversellPlan.isFullyCoveredByPositiveBatches, isFalse);

      expect(
        () => FefoAllocator.planAllocation(
          productId: 1,
          requestedQty: 400,
          candidates: List<FefoBatchCandidate>.of(pool),
          allowNegativeDeficit: false,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });

  group('Phase 159 FefoAllocator Cancel & Sales Return Reversal', () {
    test('plans exact bill cancel reversal accounting for prior partial sales returns', () {
      const ledger = <FefoBatchLedgerRecord>[
        FefoBatchLedgerRecord(
          id: 1,
          batchId: 10,
          productId: 1,
          allocationType: 'sale',
          qtyDelta: -300,
          unitCostPaiseSnapshot: 4000,
          mrpPaiseSnapshot: 4800,
          billId: 5,
          billItemId: 50,
        ),
        FefoBatchLedgerRecord(
          id: 2,
          batchId: 11,
          productId: 1,
          allocationType: 'sale',
          qtyDelta: -700,
          unitCostPaiseSnapshot: 4200,
          mrpPaiseSnapshot: 4800,
          billId: 5,
          billItemId: 50,
        ),
        // Prior partial return restored 200g to batch 11.
        FefoBatchLedgerRecord(
          id: 3,
          batchId: 11,
          productId: 1,
          allocationType: 'return_restore',
          qtyDelta: 200,
          unitCostPaiseSnapshot: 4200,
          mrpPaiseSnapshot: 4800,
          billId: 5,
          billItemId: 50,
        ),
      ];

      final reversals = FefoAllocator.planCancelReversal(billAllocations: ledger);
      expect(reversals, hasLength(2));
      expect(reversals[0].batchId, 10);
      expect(reversals[0].qtyToRestore, 300);
      expect(reversals[1].batchId, 11);
      expect(reversals[1].qtyToRestore, 500);
    });

    test('plans partial and sequential sales return reversals in reverse deduction order and blocks over-return', () {
      const initialSales = <FefoBatchLedgerRecord>[
        FefoBatchLedgerRecord(
          id: 10,
          batchId: 1,
          productId: 1,
          allocationType: 'sale',
          qtyDelta: -300,
          unitCostPaiseSnapshot: 4000,
          mrpPaiseSnapshot: 4800,
          billId: 7,
          billItemId: 70,
        ),
        FefoBatchLedgerRecord(
          id: 11,
          batchId: 2,
          productId: 1,
          allocationType: 'sale',
          qtyDelta: -500,
          unitCostPaiseSnapshot: 4200,
          mrpPaiseSnapshot: 4800,
          billId: 7,
          billItemId: 70,
        ),
      ];

      // First return of 400g -> restores from batch 2 (later FEFO slice) first.
      final firstReturn = FefoAllocator.planReturnReversal(
        billItemId: 70,
        qtyReturned: 400,
        itemAllocations: initialSales,
      );
      expect(firstReturn, hasLength(1));
      expect(firstReturn.single.batchId, 2);
      expect(firstReturn.single.qtyToRestore, 400);

      // Second return of 250g -> restores remaining 100g to batch 2, then 150g to batch 1.
      final withFirstRestore = <FefoBatchLedgerRecord>[
        ...initialSales,
        const FefoBatchLedgerRecord(
          id: 12,
          batchId: 2,
          productId: 1,
          allocationType: 'return_restore',
          qtyDelta: 400,
          unitCostPaiseSnapshot: 4200,
          mrpPaiseSnapshot: 4800,
          billId: 7,
          billItemId: 70,
        ),
      ];
      final secondReturn = FefoAllocator.planReturnReversal(
        billItemId: 70,
        qtyReturned: 250,
        itemAllocations: withFirstRestore,
      );
      expect(secondReturn, hasLength(2));
      expect(secondReturn[0].batchId, 2);
      expect(secondReturn[0].qtyToRestore, 100);
      expect(secondReturn[1].batchId, 1);
      expect(secondReturn[1].qtyToRestore, 150);

      // Trying to return 200g more (only 150g remains unreturned) must throw.
      final withSecondRestore = <FefoBatchLedgerRecord>[
        ...withFirstRestore,
        const FefoBatchLedgerRecord(
          id: 13,
          batchId: 2,
          productId: 1,
          allocationType: 'return_restore',
          qtyDelta: 100,
          unitCostPaiseSnapshot: 4200,
          mrpPaiseSnapshot: 4800,
          billId: 7,
          billItemId: 70,
        ),
        const FefoBatchLedgerRecord(
          id: 14,
          batchId: 1,
          productId: 1,
          allocationType: 'return_restore',
          qtyDelta: 150,
          unitCostPaiseSnapshot: 4000,
          mrpPaiseSnapshot: 4800,
          billId: 7,
          billItemId: 70,
        ),
      ];
      expect(
        () => FefoAllocator.planReturnReversal(
          billItemId: 70,
          qtyReturned: 200,
          itemAllocations: withSecondRestore,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });
}
