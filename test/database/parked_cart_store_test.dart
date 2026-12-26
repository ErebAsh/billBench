// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/domain/pricing/bill_calculator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('billbench_parked_cart_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  ParkedCartStore createStore() =>
      ParkedCartStore(directoryProvider: () async => tempDir);

  test(
    'T17 / U5: persists and reloads paise amounts, budget locks, and SL labelId locks across restart',
    () async {
      final storeBeforeRestart = createStore();
      final cartA = ParkedCart(
        id: 'cart-a',
        createdAt: '2026-12-06T10:15:00Z',
        customerId: 7,
        customerNameSnapshot: 'Ramesh Verma',
        discountPaise: 500,
        items: const <ParkedCartItem>[
          // Weighed SL label item with snapshot total ₹33.00 (750 g @ ₹44.00/kg).
          ParkedCartItem(
            productId: 1,
            nameSnapshot: 'Toor Dal',
            unit: ProductUnit.kg,
            unitPricePaise: 4400,
            qty: 750,
            labelId: 42,
            isBudgetLocked: true,
            lockedLineTotalPaise: 3300,
          ),
          // Rupee-budget loose item: "₹20 ki cheeni" -> 455 g @ ₹44.00/kg.
          ParkedCartItem(
            productId: 2,
            nameSnapshot: 'Sugar',
            unit: ProductUnit.kg,
            unitPricePaise: 4400,
            qty: 455,
            isBudgetLocked: true,
            lockedLineTotalPaise: 2000,
          ),
          // Standard packed piece item: 2 pcs @ ₹30.00.
          ParkedCartItem(
            productId: 3,
            nameSnapshot: 'Bath Soap',
            unit: ProductUnit.piece,
            unitPricePaise: 3000,
            qty: 2,
          ),
        ],
      );

      await storeBeforeRestart.saveParkedCart(cartA);

      // Fresh store instance simulates cold app restart after process termination.
      final storeAfterRestart = createStore();
      final reloadedCarts = await storeAfterRestart.listParkedCarts();
      expect(reloadedCarts, hasLength(1));

      final resumed = await storeAfterRestart.getParkedCart('cart-a');
      expect(resumed, isNotNull);
      expect(resumed!.customerId, 7);
      expect(resumed.customerNameSnapshot, 'Ramesh Verma');
      expect(resumed.discountPaise, 500);
      expect(resumed.activeLabelIds, <int>{42});
      expect(resumed.items, hasLength(3));

      expect(resumed.items[0].labelId, 42);
      expect(resumed.items[0].isBudgetLocked, isTrue);
      expect(resumed.items[0].lockedLineTotalPaise, 3300);

      expect(resumed.items[1].labelId, isNull);
      expect(resumed.items[1].isBudgetLocked, isTrue);
      expect(resumed.items[1].qty, 455);
      expect(resumed.items[1].lockedLineTotalPaise, 2000);

      expect(resumed.items[2].isBudgetLocked, isFalse);
      expect(resumed.items[2].lockedLineTotalPaise, isNull);

      final cartLines = <CartLine>[
        for (final item in resumed.items) item.toCartLine(),
      ];
      final totals = computeBillTotals(cartLines, resumed.discountPaise);
      expect(totals.subtotalPaise, 11300);
      expect(totals.totalPaise, 10800);
    },
  );

  test(
    'supports newest-first listing, idempotent upsert, and selective removal across reload',
    () async {
      final store = createStore();

      await store.saveParkedCart(
        ParkedCart(
          id: 'cart-older',
          createdAt: '2026-12-06T09:00:00Z',
          items: const <ParkedCartItem>[
            ParkedCartItem(
              productId: 10,
              nameSnapshot: 'Poha',
              unit: ProductUnit.piece,
              unitPricePaise: 2500,
              qty: 1,
            ),
          ],
        ),
      );
      await store.saveParkedCart(
        ParkedCart(
          id: 'cart-newer',
          createdAt: '2026-12-06T09:05:00Z',
          items: const <ParkedCartItem>[
            ParkedCartItem(
              productId: 11,
              nameSnapshot: 'Mustard Oil',
              unit: ProductUnit.litre,
              unitPricePaise: 16000,
              qty: 500,
            ),
          ],
        ),
      );

      final initialList = await store.listParkedCarts();
      expect(
        initialList.map((ParkedCart c) => c.id).toList(),
        <String>['cart-newer', 'cart-older'],
      );

      // Upsert existing ID with updated items & discount without creating duplicates.
      await store.saveParkedCart(
        ParkedCart(
          id: 'cart-older',
          createdAt: '2026-12-06T09:10:00Z',
          discountPaise: 200,
          items: const <ParkedCartItem>[
            ParkedCartItem(
              productId: 10,
              nameSnapshot: 'Poha',
              unit: ProductUnit.piece,
              unitPricePaise: 2500,
              qty: 2,
            ),
          ],
        ),
      );

      final afterUpsert = await store.listParkedCarts();
      expect(
        afterUpsert.map((ParkedCart c) => c.id).toList(),
        <String>['cart-older', 'cart-newer'],
      );
      expect(afterUpsert.first.discountPaise, 200);
      expect(afterUpsert.first.items.single.qty, 2);

      expect(await store.removeParkedCart('cart-newer'), isTrue);
      expect(await store.removeParkedCart('non-existent'), isFalse);

      final freshStore = createStore();
      final afterRemove = await freshStore.listParkedCarts();
      expect(afterRemove, hasLength(1));
      expect(afterRemove.single.id, 'cart-older');

      await freshStore.clearParkedCarts();
      expect(await createStore().listParkedCarts(), isEmpty);
    },
  );

  test(
    'rejects invalid cart invariants with ValidationFailure and corrupt JSON with StorageFailure',
    () async {
      final store = createStore();

      await expectLater(
        store.saveParkedCart(
          ParkedCart(
            id: 'empty',
            createdAt: '2026-12-06T10:00:00Z',
            items: const <ParkedCartItem>[],
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      await expectLater(
        store.saveParkedCart(
          ParkedCart(
            id: 'missing-locked-total',
            createdAt: '2026-12-06T10:00:00Z',
            items: const <ParkedCartItem>[
              ParkedCartItem(
                productId: 1,
                nameSnapshot: 'Sugar',
                unit: ProductUnit.kg,
                unitPricePaise: 4400,
                qty: 455,
                isBudgetLocked: true,
              ),
            ],
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      await expectLater(
        store.saveParkedCart(
          ParkedCart(
            id: 'dup-label',
            createdAt: '2026-12-06T10:00:00Z',
            items: const <ParkedCartItem>[
              ParkedCartItem(
                productId: 1,
                nameSnapshot: 'Dal A',
                unit: ProductUnit.kg,
                unitPricePaise: 10000,
                qty: 500,
                labelId: 99,
                isBudgetLocked: true,
                lockedLineTotalPaise: 5000,
              ),
              ParkedCartItem(
                productId: 1,
                nameSnapshot: 'Dal A',
                unit: ProductUnit.kg,
                unitPricePaise: 10000,
                qty: 500,
                labelId: 99,
                isBudgetLocked: true,
                lockedLineTotalPaise: 5000,
              ),
            ],
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      await expectLater(
        store.saveParkedCart(
          ParkedCart(
            id: 'excess-discount',
            createdAt: '2026-12-06T10:00:00Z',
            discountPaise: 5000,
            items: const <ParkedCartItem>[
              ParkedCartItem(
                productId: 4,
                nameSnapshot: 'Salt',
                unit: ProductUnit.piece,
                unitPricePaise: 2000,
                qty: 1,
              ),
            ],
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      final corruptFile =
          File(p.join(tempDir.path, ParkedCartStore.defaultFileName));
      await corruptFile.writeAsString('{corrupt-json');

      await expectLater(
        store.listParkedCarts(),
        throwsA(isA<StorageFailure>()),
      );
    },
  );

  test('serializes concurrent saveParkedCart calls without lost updates', () async {
    final store = createStore();
    await Future.wait<void>(
      List<Future<void>>.generate(6, (int index) {
        return store.saveParkedCart(
          ParkedCart(
            id: 'concurrent-$index',
            createdAt: '2026-12-06T10:0$index:00Z',
            items: <ParkedCartItem>[
              ParkedCartItem(
                productId: index + 1,
                nameSnapshot: 'Item $index',
                unit: ProductUnit.piece,
                unitPricePaise: 1000 * (index + 1),
                qty: 1,
              ),
            ],
          ),
        );
      }),
    );

    final carts = await createStore().listParkedCarts();
    expect(carts, hasLength(6));
    expect(carts.first.id, 'concurrent-5');
    expect(carts.last.id, 'concurrent-0');
  });
}
