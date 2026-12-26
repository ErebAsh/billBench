// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/main.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PinHasher', () {
    test('produces unique salted PBKDF2-SHA256 digests and verifies matching PIN', () async {
      // Lower iterations in unit tests for fast deterministic execution;
      // also verify defaultIterations constant meets OWASP baseline.
      expect(PinHasher.defaultIterations, greaterThanOrEqualTo(120000));
      final hasher = PinHasher(iterations: 2000);

      final hash1 = await hasher.hash('1234');
      final hash2 = await hasher.hash('1234');

      expect(hash1, startsWith('pbkdf2-sha256\$2000\$'));
      expect(hash1.split(r'$').length, equals(4));
      expect(hash1, isNot(equals(hash2)));

      expect(await hasher.verify('1234', hash1), isTrue);
      expect(await hasher.verify('1234', hash2), isTrue);
      expect(await hasher.verify('4321', hash1), isFalse);
      expect(await hasher.verify('123456', hash1), isFalse);
    });

    test('rejects invalid PIN formats on hash and malformed/tampered hashes on verify', () async {
      final hasher = PinHasher(iterations: 1000);
      final validHash = await hasher.hash('987654');
      expect(await hasher.verify('987654', validHash), isTrue);

      await expectLater(
        hasher.hash('123'),
        throwsA(isA<ValidationFailure>()),
      );
      await expectLater(
        hasher.hash('1234567'),
        throwsA(isA<ValidationFailure>()),
      );
      await expectLater(
        hasher.hash('12ab'),
        throwsA(isA<ValidationFailure>()),
      );

      final parts = validHash.split(r'$');
      final tamperedDigest =
          '${parts[0]}\$${parts[1]}\$${parts[2]}\$${'A' * parts[3].length}';
      expect(await hasher.verify('987654', tamperedDigest), isFalse);
      expect(await hasher.verify('987654', 'plaintext'), isFalse);
      expect(await hasher.verify('987654', 'md5\$1000\$abc\$def'), isFalse);
      expect(await hasher.verify('987654', 'pbkdf2-sha256\$0\$abc\$def'), isFalse);
      expect(await hasher.verify('12', validHash), isFalse);
    });
  });

  group('PinSessionNotifier exponential cooldown & reset', () {
    test('enforces 15s -> 30s -> 60s -> 120s cooldowns and resets on valid PIN', () async {
      final clock = FixedClock(DateTime(2026, 12, 6, 11, 0, 0));
      var verifierCalls = 0;

      final container = ProviderContainer(
        overrides: [
          appClockProvider.overrideWithValue(clock),
          pinVerifierProvider.overrideWithValue((String pin) async {
            verifierCalls++;
            return pin == '4321';
          }),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(pinSessionProvider.notifier);

      // Attempts 1–3: immediate retry, 0s cooldown.
      for (var i = 1; i <= 3; i++) {
        final res = await notifier.verifyAndUnlock('0000');
        expect(res, isA<PinAttemptWrongPin>());
        final wrong = res as PinAttemptWrongPin;
        expect(wrong.failedAttempts, equals(i));
        expect(wrong.cooldownSeconds, equals(0));
      }

      // Attempt 4: triggers 15s cooldown.
      final fourth = await notifier.verifyAndUnlock('0000') as PinAttemptWrongPin;
      expect(fourth.failedAttempts, equals(4));
      expect(fourth.cooldownSeconds, equals(15));

      // Attempt during cooldown rejects immediately without invoking verifier.
      final prevCalls = verifierCalls;
      final blocked = await notifier.verifyAndUnlock('4321');
      expect(blocked, isA<PinAttemptLockedOut>());
      expect((blocked as PinAttemptLockedOut).remainingSeconds, equals(15));
      expect(verifierCalls, equals(prevCalls));
      expect(container.read(pinSessionProvider).isUnlocked, isFalse);

      // Advance clock 15s -> attempt 5 wrong triggers 30s cooldown.
      clock.current = clock.current.add(const Duration(seconds: 15));
      final fifth = await notifier.verifyAndUnlock('0000') as PinAttemptWrongPin;
      expect(fifth.cooldownSeconds, equals(30));

      // Advance 30s -> attempt 6 wrong triggers 60s cooldown.
      clock.current = clock.current.add(const Duration(seconds: 30));
      final sixth = await notifier.verifyAndUnlock('0000') as PinAttemptWrongPin;
      expect(sixth.cooldownSeconds, equals(60));

      // Advance 60s -> attempt 7 & 8 cap at 120s cooldown.
      clock.current = clock.current.add(const Duration(seconds: 60));
      final seventh =
          await notifier.verifyAndUnlock('0000') as PinAttemptWrongPin;
      expect(seventh.cooldownSeconds, equals(120));

      clock.current = clock.current.add(const Duration(seconds: 120));
      final eighth =
          await notifier.verifyAndUnlock('0000') as PinAttemptWrongPin;
      expect(eighth.cooldownSeconds, equals(120));

      // Advance 120s -> valid PIN unlocks and resets attempt counter.
      clock.current = clock.current.add(const Duration(seconds: 120));
      final success = await notifier.verifyAndUnlock('4321');
      expect(success, isA<PinAttemptSuccess>());
      final state = container.read(pinSessionProvider);
      expect(state.isUnlocked, isTrue);
      expect(state.failedAttempts, equals(0));
      expect(state.lockedUntil, isNull);
    });
  });

  group('BillBenchApp background auto-lock', () {
    testWidgets('locks PIN session automatically when app pauses', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            shopConfiguredProvider.overrideWithValue(true),
            shopProfileProvider.overrideWithValue(
              const AsyncData<ShopProfile?>(null),
            ),
            dashboardSummaryProvider.overrideWithValue(
              const AsyncData<DashboardSummary>(DashboardSummary()),
            ),
            customersWithBalanceProvider.overrideWithValue(
              const AsyncData<List<CustomerSummary>>(<CustomerSummary>[]),
            ),
            pinVerifierProvider.overrideWithValue(
              (String pin) async => pin == '1234',
            ),
          ],
          child: BillBenchApp(navigatorKey: navKey),
        ),
      );

      unawaited(AppRouter.goToKhataList(navKey.currentContext!));
      await tester.pumpAndSettle();

      for (final d in ['1', '2', '3', '4']) {
        await tester.tap(find.byKey(ValueKey<String>('pin_key_$d')));
      }
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('pin_unlock_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Enter Shopkeeper PIN'), findsNothing);
      expect(
        find.text('Total Shop Receivables'),
        findsOneWidget,
      );

      // Simulate app moving to background (inactive -> hidden -> paused) and resuming.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(
        ProviderScope.containerOf(
          navKey.currentContext!,
        ).read(pinSessionProvider).isUnlocked,
        isFalse,
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('Enter Shopkeeper PIN'), findsOneWidget);
    });
  });
}
