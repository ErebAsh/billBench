// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:math';

import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/core/sync/uuid_v7.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/domain/sync/conflict_detector.dart';
import 'package:billbench/domain/sync/crdt_lww_map.dart';
import 'package:billbench/domain/sync/crdt_merge_engine.dart';
import 'package:billbench/features/settings/conflict_resolution_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 105 ConflictDetector & Resolution UI', () {
    test('detects concurrent price & credit limit edits and commits new dominating HLC event', () async {
      var nowMs = 1798380000000;
      final localClock = HybridLogicalClock(
        nodeId: 'counter-1',
        wallClockMs: () => nowMs,
      );
      final detector = ConflictDetector(
        hlcClock: localClock,
        uuidGenerator: UuidV7Generator(random: Random(17), nowMs: () => nowMs),
        clock: FixedClock(DateTime.fromMillisecondsSinceEpoch(nowMs, isUtc: true)),
      );

      final localTs = HlcTimestamp(
        physicalMs: nowMs + 1000,
        logicalCounter: 0,
        nodeId: 'counter-1',
      );
      final remoteTs = HlcTimestamp(
        physicalMs: nowMs + 1500,
        logicalCounter: 2,
        nodeId: 'counter-2',
      );

      final localState = CounterReplicaState(
        highWaterHlc: localTs,
        products: <int, ProductCatalogCrdtRecord>{
          11: ProductCatalogCrdtRecord(productId: 11).copyWithUpdates(
            timestamp: localTs,
            name: 'Mustard Oil 1L',
            pricePaise: 17500,
          ),
        },
        customers: <int, CustomerMetadataCrdtRecord>{
          8: CustomerMetadataCrdtRecord(customerId: 8).copyWithUpdates(
            timestamp: localTs,
            name: 'Sharma Traders',
            creditLimitPaise: 500000,
          ),
        },
      );

      final remoteState = CounterReplicaState(
        highWaterHlc: remoteTs,
        products: <int, ProductCatalogCrdtRecord>{
          11: ProductCatalogCrdtRecord(productId: 11).copyWithUpdates(
            timestamp: remoteTs,
            name: 'Mustard Oil 1L',
            pricePaise: 18200,
          ),
        },
        customers: <int, CustomerMetadataCrdtRecord>{
          8: CustomerMetadataCrdtRecord(customerId: 8).copyWithUpdates(
            timestamp: remoteTs,
            name: 'Sharma Traders',
            creditLimitPaise: 750000,
          ),
        },
      );

      final store = ConflictResolutionStore(detector: detector);
      final staged = store.stageFromSyncDiff(
        local: localState,
        remote: remoteState,
        concurrencyWindowMs: 10000,
      );

      expect(staged.length, 2);
      final priceConflict = staged.firstWhere(
        (StagedSyncConflict c) => c.entityType == 'product',
      );
      final creditConflict = staged.firstWhere(
        (StagedSyncConflict c) => c.entityType == 'customer',
      );

      expect(priceConflict.localDisplayValue, '₹175.00');
      expect(priceConflict.remoteDisplayValue, '₹182.00');
      expect(creditConflict.localDisplayValue, '₹5000.00');
      expect(creditConflict.remoteDisplayValue, '₹7500.00');

      // Owner overrides remote's LWW price with local ₹175.00 -> must stamp HLC > remoteTs!
      final outcome = await store.resolveConflict(
        conflictId: priceConflict.conflictId,
        choice: ConflictResolutionChoice.keepLocal,
      );

      expect(outcome.committedEvent.hlc.compareTo(remoteTs), greaterThan(0));
      expect(outcome.committedEvent.hlc.compareTo(localTs), greaterThan(0));
      expect(outcome.updatedReplicaState.products[11]!.pricePaise, 17500);
      expect(store.pendingConflicts.length, 1);
      expect(store.resolvedConflicts.length, 1);

      await store.dispose();
    });

    testWidgets('ConflictResolutionScreen displays side-by-side diff cards and resolves cleanly via owner selection', (WidgetTester tester) async {
      final nowMs = 1798385000000;
      final detector = ConflictDetector(
        hlcClock: HybridLogicalClock(
          nodeId: 'counter-1',
          wallClockMs: () => nowMs,
        ),
        uuidGenerator: UuidV7Generator(random: Random(23), nowMs: () => nowMs),
        clock: FixedClock(DateTime.fromMillisecondsSinceEpoch(nowMs, isUtc: true)),
      );

      final localTs = HlcTimestamp(
        physicalMs: nowMs + 500,
        logicalCounter: 0,
        nodeId: 'counter-1',
      );
      final remoteTs = HlcTimestamp(
        physicalMs: nowMs + 800,
        logicalCounter: 1,
        nodeId: 'counter-2',
      );

      final localState = CounterReplicaState(
        highWaterHlc: localTs,
        products: <int, ProductCatalogCrdtRecord>{
          5: ProductCatalogCrdtRecord(productId: 5).copyWithUpdates(
            timestamp: localTs,
            name: 'Basmati Rice',
            pricePaise: 12000,
          ),
        },
        customers: <int, CustomerMetadataCrdtRecord>{
          9: CustomerMetadataCrdtRecord(customerId: 9).copyWithUpdates(
            timestamp: localTs,
            name: 'Verma Kirana',
            creditLimitPaise: 300000,
          ),
        },
      );
      final remoteState = CounterReplicaState(
        highWaterHlc: remoteTs,
        products: <int, ProductCatalogCrdtRecord>{
          5: ProductCatalogCrdtRecord(productId: 5).copyWithUpdates(
            timestamp: remoteTs,
            name: 'Basmati Rice',
            pricePaise: 13500,
          ),
        },
        customers: <int, CustomerMetadataCrdtRecord>{
          9: CustomerMetadataCrdtRecord(customerId: 9).copyWithUpdates(
            timestamp: remoteTs,
            name: 'Verma Kirana',
            creditLimitPaise: 450000,
          ),
        },
      );

      final committedEvents = <ConflictResolutionOutcome>[];
      final store = ConflictResolutionStore(
        detector: detector,
        onResolutionCommitted: (ConflictResolutionOutcome outcome) async {
          committedEvents.add(outcome);
        },
      );
      final staged = store.stageFromSyncDiff(
        local: localState,
        remote: remoteState,
        concurrencyWindowMs: 5000,
      );
      final priceConflict = staged.firstWhere(
        (StagedSyncConflict c) => c.entityType == 'product',
      );
      final creditConflict = staged.firstWhere(
        (StagedSyncConflict c) => c.entityType == 'customer',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conflictResolutionStoreProvider.overrideWithValue(store),
          ],
          child: const MaterialApp(
            home: ConflictResolutionScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Side-by-side diff cards visible for both product & customer conflicts
      expect(find.text('Pending Owner Review (2)'), findsOneWidget);
      expect(find.text('₹120.00'), findsOneWidget);
      expect(find.text('₹135.00'), findsOneWidget);
      expect(find.text('₹3000.00'), findsOneWidget);
      expect(find.text('₹4500.00'), findsOneWidget);

      // Verify >= 48dp touch targets on selection buttons
      final keepBtnFinder = find.byKey(
        ValueKey<String>('keep_local_btn_${priceConflict.conflictId}'),
      );
      final remoteBtnFinder = find.byKey(
        ValueKey<String>('accept_remote_btn_${priceConflict.conflictId}'),
      );
      expect(tester.getSize(keepBtnFinder).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(remoteBtnFinder).height, greaterThanOrEqualTo(48));

      // Owner taps Keep Local on Basmati Rice price conflict
      await tester.ensureVisible(keepBtnFinder);
      await tester.pumpAndSettle();
      await tester.tap(keepBtnFinder);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('conflict_resolution_feedback')),
          findsOneWidget);
      expect(find.text('Pending Owner Review (1)'), findsOneWidget);
      expect(find.text('Committed Resolutions (1)'), findsOneWidget);
      expect(store.replicaState.products[5]!.pricePaise, 12000);

      // Owner uses Custom Value dialog on Khata Credit Limit conflict
      final customBtnFinder = find.byKey(
        ValueKey<String>('custom_value_btn_${creditConflict.conflictId}'),
      );
      await tester.ensureVisible(customBtnFinder);
      await tester.pumpAndSettle();
      await tester.tap(customBtnFinder);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(
          ValueKey<String>('conflict_custom_input_${creditConflict.conflictId}'),
        ),
        '4000.00',
      );
      await tester.tap(
        find.byKey(
          ValueKey<String>('conflict_custom_confirm_${creditConflict.conflictId}'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('conflict_empty_card')),
          findsOneWidget);
      expect(find.text('Pending Owner Review (0)'), findsOneWidget);
      expect(store.replicaState.customers[9]!.creditLimitPaise, 400000);
      expect(committedEvents.length, 2);
      expect(
        committedEvents.every(
          (ConflictResolutionOutcome o) =>
              o.committedEvent.hlc.compareTo(remoteTs) > 0,
        ),
        isTrue,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(() => store.dispose());
    });
  });
}
