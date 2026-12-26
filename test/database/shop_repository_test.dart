// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ShopRepository repository;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repository = ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    );
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'saveInitialSetup persists singleton id = 1, hashes PIN, emits watchShop, and blocks duplicate setup',
    () async {
      expect(await repository.isConfigured(), isFalse);
      expect(await repository.getShop(), isNull);

      final emissions = <ShopProfile?>[];
      final sub = repository.watchShop().listen(emissions.add);
      addTearDown(sub.cancel);

      final created = await repository.saveInitialSetup(
        name: '  Sharma Kirana Store  ',
        language: 'HI',
        phone: ' 9876543210 ',
        address: '  Main Market  ',
        upiId: '  sharma.kirana@upi ',
        pin: '2580',
      );

      await pumpEventQueue();

      expect(created.id, 1);
      expect(created.name, 'Sharma Kirana Store');
      expect(created.language, 'hi');
      expect(created.phone, '9876543210');
      expect(created.address, 'Main Market');
      expect(created.upiId, 'sharma.kirana@upi');
      expect(created.hasPin, isTrue);

      expect(await repository.isConfigured(), isTrue);
      expect(await repository.verifyPin('2580'), isTrue);
      expect(await repository.verifyPin('0000'), isFalse);

      final rawRow = await db.select(db.shops).getSingle();
      expect(rawRow.id, 1);
      expect(rawRow.pinHash, isNotNull);
      expect(rawRow.pinHash, isNot('2580'));
      expect(rawRow.pinHash, startsWith('pbkdf2-sha256\$1000\$'));

      expect(emissions.whereType<ShopProfile>().last.name, 'Sharma Kirana Store');

      await expectLater(
        repository.saveInitialSetup(
          name: 'Another Shop',
          language: 'en',
          pin: '1234',
        ),
        throwsA(isA<ValidationFailure>()),
      );
    },
  );

  test(
    'updateShop preserves existing pin_hash and changePin enforces current PIN verification',
    () async {
      await repository.saveInitialSetup(
        name: 'Gupta Traders',
        language: 'en',
        pin: '1357',
      );

      final updated = await repository.updateShop(
        name: 'Gupta Super Mart',
        language: 'hi',
        phone: null,
        address: 'Station Road',
        upiId: 'gupta@ybl',
      );

      expect(updated.name, 'Gupta Super Mart');
      expect(updated.language, 'hi');
      expect(updated.upiId, 'gupta@ybl');
      expect(await repository.verifyPin('1357'), isTrue);

      await expectLater(
        repository.changePin(currentPin: '9999', newPin: '2468'),
        throwsA(isA<AuthFailure>()),
      );
      expect(await repository.verifyPin('1357'), isTrue);

      await repository.changePin(currentPin: '1357', newPin: '2468');
      expect(await repository.verifyPin('1357'), isFalse);
      expect(await repository.verifyPin('2468'), isTrue);
    },
  );

  test('validates shop name, language, optional UPI ID, and PIN format', () async {
    expect(
      ShopRepository.validateOptionalUpiId('  '),
      isNull,
    );
    expect(
      () => ShopRepository.validateShopName('   '),
      throwsA(isA<ValidationFailure>()),
    );
    expect(
      () => ShopRepository.validateLanguage('fr'),
      throwsA(isA<ValidationFailure>()),
    );
    expect(
      () => ShopRepository.validateOptionalUpiId('invalid-upi'),
      throwsA(isA<ValidationFailure>()),
    );
    expect(
      () => ShopRepository.validateOptionalUpiId('bad@upi@extra'),
      throwsA(isA<ValidationFailure>()),
    );

    await expectLater(
      repository.saveInitialSetup(
        name: 'Valid Shop',
        language: 'en',
        pin: '12',
      ),
      throwsA(isA<ValidationFailure>()),
    );
    expect(await repository.isConfigured(), isFalse);
  });
}
