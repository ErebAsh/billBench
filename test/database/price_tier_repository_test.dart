// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/pricing_tables.dart';
import 'package:billbench/data/repositories/cart_recovery_repository.dart';
import 'package:billbench/data/repositories/label_repository.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/price_tier_repository.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/domain/pricing/tier_resolver.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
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
  late AppDatabase db;
  late FixedClock clock;
  late ProductRepository productRepo;
  late PriceTierRepository tierRepo;
  late LabelRepository labelRepo;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    clock = FixedClock(DateTime.utc(2026, 12, 27, 10, 0));
    productRepo = ProductRepository(db: db, clock: clock);
    tierRepo = PriceTierRepository(db: db, clock: clock);
    labelRepo = LabelRepository(db: db, clock: clock);
  });

  tearDown(() async {
    await db.close();
  });

  ProviderContainer makeContainer() {
    return ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appClockProvider.overrideWithValue(clock),
        parkedCartStoreProvider.overrideWithValue(_InMemoryParkedCartStore()),
        cartRecoveryRepositoryProvider.overrideWithValue(
          CartRecoveryRepository(db: db, clock: clock),
        ),
      ],
    );
  }

  group('PriceTierRepository Drift persistence', () {
    test('seeds default Retail/Wholesale lists idempotently and rejects duplicate codes', () async {
      final first = await tierRepo.ensureDefaultPriceLists();
      final second = await tierRepo.ensureDefaultPriceLists();

      expect(first.retail.id, second.retail.id);
      expect(first.wholesale.id, second.wholesale.id);
      expect(first.retail.isDefault, isTrue);
      expect(first.wholesale.isDefault, isFalse);

      final custom = await tierRepo.createPriceList(
        code: 'HOTEL_BULK',
        name: 'Hotel Supply',
        tierType: PriceTierType.custom,
      );
      expect(custom.code, 'hotel_bulk');
      expect(custom.tierType, 'custom');

      await expectLater(
        () => tierRepo.createPriceList(
          code: 'hotel_bulk',
          name: 'Duplicate',
          tierType: PriceTierType.custom,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('saveProductSlabs replaces slabs atomically per (product, list) without touching sibling lists', () async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          stockQty: 100000,
        ),
      );
      final defaults = await tierRepo.ensureDefaultPriceLists();

      await tierRepo.saveProductSlabs(
        productId: sugar.id,
        priceListId: defaults.retail.id,
        slabs: const <PriceSlabRule>[
          PriceSlabRule(
            priceListId: 0,
            productId: 0,
            minQty: 5000,
            unitPricePaise: 4200,
          ),
        ],
      );
      await tierRepo.saveProductSlabs(
        productId: sugar.id,
        priceListId: defaults.wholesale.id,
        slabs: const <PriceSlabRule>[
          PriceSlabRule(
            priceListId: 0,
            productId: 0,
            minQty: 1000,
            unitPricePaise: 4100,
          ),
          PriceSlabRule(
            priceListId: 0,
            productId: 0,
            minQty: 10000,
            unitPricePaise: 3900,
          ),
        ],
      );

      final loaded = await tierRepo.getSlabsForProduct(sugar.id);
      expect(loaded, hasLength(3));
      expect(loaded[0].unitPricePaise, 4200);
      expect(loaded[1].unitPricePaise, 4100);
      expect(loaded[2].unitPricePaise, 3900);

      // Replace wholesale slabs only -> retail slab stays intact
      final updated = await tierRepo.saveProductSlabs(
        productId: sugar.id,
        priceListId: defaults.wholesale.id,
        slabs: const <PriceSlabRule>[
          PriceSlabRule(
            priceListId: 0,
            productId: 0,
            minQty: 5000,
            unitPricePaise: 3950,
          ),
        ],
      );
      expect(updated, hasLength(2));
      expect(updated.firstWhere((r) => r.priceListId == defaults.retail.id).unitPricePaise, 4200);
      expect(updated.firstWhere((r) => r.priceListId == defaults.wholesale.id).unitPricePaise, 3950);
    });

    test('assignCustomerPriceList binds & clears customer default tier', () async {
      final defaults = await tierRepo.ensureDefaultPriceLists();
      final rameshId = await db.into(db.customers).insert(
            CustomersCompanion.insert(name: 'Ramesh Hotel'),
          );

      expect(await tierRepo.getCustomerPriceList(rameshId), isNull);

      await tierRepo.assignCustomerPriceList(
        customerId: rameshId,
        priceListId: defaults.wholesale.id,
      );
      final assigned = await tierRepo.getCustomerPriceList(rameshId);
      expect(assigned?.id, defaults.wholesale.id);

      await tierRepo.assignCustomerPriceList(
        customerId: rameshId,
        priceListId: null,
      );
      expect(await tierRepo.getCustomerPriceList(rameshId), isNull);
    });
  });

  group('CartNotifier Phase 115 tiered repricing integration', () {
    test('reprices editable lines on slab crossover & customer wholesale switch while preserving SL locks', () async {
      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          unit: ProductUnit.kg,
          pricePaise: 4400,
          stockQty: 100000,
        ),
      );
      final slLabel = (await labelRepo.createBatchLabels(
        productId: sugar.id,
        qty: 1000,
        pricePaise: 4400,
        copyCount: 1,
      ))
          .single;
      final defaults = await tierRepo.ensureDefaultPriceLists();
      await tierRepo.saveProductSlabs(
        productId: sugar.id,
        priceListId: defaults.retail.id,
        slabs: const <PriceSlabRule>[
          PriceSlabRule(
            priceListId: 0,
            productId: 0,
            minQty: 5000,
            unitPricePaise: 4200,
          ),
        ],
      );
      await tierRepo.saveProductSlabs(
        productId: sugar.id,
        priceListId: defaults.wholesale.id,
        slabs: const <PriceSlabRule>[
          PriceSlabRule(
            priceListId: 0,
            productId: 0,
            minQty: 1000,
            unitPricePaise: 4000,
          ),
        ],
      );

      final rameshId = await db.into(db.customers).insert(
            CustomersCompanion.insert(name: 'Ramesh Traders'),
          );
      await tierRepo.assignCustomerPriceList(
        customerId: rameshId,
        priceListId: defaults.wholesale.id,
      );

      final container = makeContainer();
      addTearDown(container.dispose);

      // Keep cartProvider subscribed for the duration of this test.
      final cartSub = container.listen(cartProvider, (_, _) {});
      addTearDown(cartSub.close);
      final notifier = container.read(cartProvider.notifier);

      // 1. Add weighed SL pack (₹44.00 locked) + 2 kg manual Sugar (retail ₹44.00/kg -> ₹88.00)
      await notifier.handleScannedBarcode(slLabel.code);
      await notifier.setActivePriceList(defaults.retail.id, priceListName: 'Retail');
      notifier.addManualProduct(sugar, qty: 2000);
      expect(container.read(cartProvider).totalPaise, 4400 + 8800);

      // 2. Step manual line to 5 kg on Retail -> hits 4200 paise/kg slab (₹210.00)
      final manualLine = container.read(cartProvider).lines.last;
      notifier.updateLineQty(manualLine.lineId, 5000);
      expect(container.read(cartProvider).lines.last.unitPricePaise, 4200);
      expect(container.read(cartProvider).totalPaise, 4400 + 21000);

      // 3. Select wholesale customer Ramesh -> switches tier to Wholesale (4000 paise/kg -> ₹200.00), SL stays ₹44.00
      notifier.selectCustomer(rameshId, customerName: 'Ramesh Traders');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(container.read(cartProvider).activePriceListId, defaults.wholesale.id);
      expect(container.read(cartProvider).lines.last.unitPricePaise, 4000);
      expect(container.read(cartProvider).lines.first.lineTotalPaise, 4400);
      expect(container.read(cartProvider).totalPaise, 4400 + 20000);

      // 4. Clear customer -> restores default retail tier cleanly (2 kg line falls back to ₹44.00/kg)
      notifier.updateLineQty(manualLine.lineId, 2000);
      notifier.selectCustomer(null);
      expect(container.read(cartProvider).activePriceListId, isNull);
      expect(container.read(cartProvider).lines.last.unitPricePaise, 4400);
      expect(container.read(cartProvider).totalPaise, 4400 + 8800);

      await notifier.pendingPersistence;
    });
  });
}
