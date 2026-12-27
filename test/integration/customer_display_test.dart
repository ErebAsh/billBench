// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:billbench/features/display/customer_mirror_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/display/customer_display_server.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/touch_target_checker.dart';

class _DirectHttpOverrides extends HttpOverrides {}

void main() {
  group('CustomerDisplayServer HTTP/WebSocket & < 100 ms streaming', () {
    late CustomerDisplayServer server;
    late int port;
    late String token;

    setUp(() async {
      server = CustomerDisplayServer();
      final started = await server.start(
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
        tokenOverride: 'TEST1234',
        initialSnapshot: CustomerDisplaySnapshotBuilder.idle(
          sequence: 1,
          shopName: 'Sharma Kirana',
          timestamp: DateTime.utc(2026, 12, 27, 9, 0),
        ),
      );
      port = started.port;
      token = started.token;
    });

    tearDown(() async {
      await server.stop();
    });

    test('enforces pairing token on HTTP & WebSocket and serves zero-PII JSON/HTML',
        () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final client = HttpClient();
        try {
          // Unauthorized requests return 401
          final badReq =
              await client.get('127.0.0.1', port, '/state.json?token=WRONG');
          final badRes = await badReq.close();
          expect(badRes.statusCode, HttpStatus.unauthorized);
          await badRes.drain<void>();

          // Authorized HTML fallback page
          final htmlReq = await client.get('127.0.0.1', port, '/?token=$token');
          final htmlRes = await htmlReq.close();
          expect(htmlRes.statusCode, HttpStatus.ok);
          final htmlBody = await utf8.decodeStream(htmlRes);
          expect(htmlBody, contains('BillBench Customer Display'));

          // Authorized JSON excludes phone/khata PII
          final jsonReq =
              await client.get('127.0.0.1', port, '/state.json?token=$token');
          final jsonRes = await jsonReq.close();
          expect(jsonRes.statusCode, HttpStatus.ok);
          final rawJson = await utf8.decodeStream(jsonRes);
          final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
          expect(decoded['shopName'], 'Sharma Kirana');
          expect(decoded.containsKey('phone'), isFalse);
          expect(decoded.containsKey('khataBalance'), isFalse);
        } finally {
          client.close(force: true);
        }
      }, _DirectHttpOverrides());
    });

    test('streams 10 consecutive cart mutations over WebSocket in < 100 ms each',
        () async {
      final mirrorClient = CustomerMirrorClient(autoReconnect: false);
      final received = <CustomerDisplaySnapshot>[];
      final completers = List<Completer<void>>.generate(
        10,
        (_) => Completer<void>(),
      );

      final sub = mirrorClient.snapshots.listen((CustomerDisplaySnapshot s) {
        received.add(s);
        if (s.sequence >= 2 && s.sequence <= 11) {
          final idx = s.sequence - 2;
          if (!completers[idx].isCompleted) {
            completers[idx].complete();
          }
        }
      });

      await mirrorClient.connect(
        Uri.parse('http://127.0.0.1:$port/?token=$token'),
      );
      expect(mirrorClient.currentState, CustomerMirrorConnectionState.connected);

      final latenciesMs = <int>[];
      for (var i = 0; i < 10; i++) {
        final cart = CartState(
          lines: <CartLineEntry>[
            CartLineEntry(
              lineId: 'line_$i',
              productId: 1,
              nameSnapshot: 'Sugar',
              unit: ProductUnit.kg,
              unitPricePaise: 4400,
              qty: 500 + (i * 250),
            ),
          ],
        );
        final snapshot = CustomerDisplaySnapshotBuilder.fromCart(
          sequence: 2 + i,
          shopName: 'Sharma Kirana',
          cart: cart,
          timestamp: DateTime.utc(2026, 12, 27, 9, 0, i),
        );

        final sw = Stopwatch()..start();
        server.publishSnapshot(snapshot);
        await completers[i].future.timeout(const Duration(milliseconds: 100));
        sw.stop();
        latenciesMs.add(sw.elapsedMilliseconds);
      }

      expect(latenciesMs, hasLength(10));
      for (final ms in latenciesMs) {
        expect(ms, lessThan(100));
      }
      expect(received.last.items.single.name, 'Sugar');
      expect(received.last.totalPaise, greaterThan(0));

      await sub.cancel();
      await mirrorClient.dispose();
    });
  });

  group('CustomerMirrorScreen & CustomerDisplayHostSheet widget integration', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      await ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 1000),
      ).saveInitialSetup(
        name: 'Sharma Kirana Store',
        upiId: 'sharma.kirana@upi',
        language: 'en',
        pin: '1234',
      );
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
        'CustomerMirrorScreen renders live cart items & dynamic UPI QR over loopback WebSocket',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(480, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      late CustomerDisplayServer server;
      late Uri pairingUri;
      final client = CustomerMirrorClient(autoReconnect: false);

      await tester.runAsync(() async {
        server = CustomerDisplayServer();
        final started = await server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
          tokenOverride: 'WIDGET99',
          initialSnapshot: CustomerDisplaySnapshotBuilder.idle(
            sequence: 1,
            shopName: 'Sharma Kirana Store',
            timestamp: DateTime.utc(2026, 12, 27, 9, 0),
          ),
        );
        pairingUri = Uri.parse(
          'http://127.0.0.1:${started.port}/?token=${started.token}',
        );
        await client.connect(pairingUri);
      });
      addTearDown(() async {
        await tester.runAsync(() async {
          await client.dispose();
          await server.stop();
        });
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CustomerMirrorScreen(
            initialUri: pairingUri,
            client: client,
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('mirror_idle_view')), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);

      // Push cart update + UPI checkout state
      final cart = CartState(
        lines: const <CartLineEntry>[
          CartLineEntry(
            lineId: 'sugar_1',
            productId: 1,
            nameSnapshot: 'Sugar',
            unit: ProductUnit.kg,
            unitPricePaise: 4400,
            qty: 750,
          ),
        ],
      );

      await tester.runAsync(() async {
        server.publishSnapshot(
          CustomerDisplaySnapshotBuilder.fromCheckout(
            sequence: 2,
            shopName: 'Sharma Kirana Store',
            cart: cart,
            upiDuePaise: 3300,
            upiId: 'sharma.kirana@upi',
            timestamp: DateTime.utc(2026, 12, 27, 9, 1),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('mirror_items_list')), findsOneWidget);
      expect(find.text('Sugar'), findsOneWidget);
      expect(find.text('₹33.00'), findsWidgets);
      expect(find.byKey(const Key('mirror_upi_qr_card')), findsOneWidget);

      final qrWidget = tester.widget<BarcodeWidget>(
        find.descendant(
          of: find.byKey(const Key('mirror_upi_qr_card')),
          matching: find.byType(BarcodeWidget),
        ),
      );
      final qrData = utf8.decode(qrWidget.data);
      expect(qrData, startsWith('upi://pay?pa=sharma.kirana%40upi'));
      expect(qrData, contains('am=33.00'));

      // Mark paid -> QR disappears
      await tester.runAsync(() async {
        server.publishSnapshot(
          CustomerDisplaySnapshotBuilder.fromCheckout(
            sequence: 3,
            shopName: 'Sharma Kirana Store',
            cart: cart,
            upiDuePaise: 0,
            upiId: 'sharma.kirana@upi',
            isPaid: true,
            timestamp: DateTime.utc(2026, 12, 27, 9, 2),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('mirror_upi_qr_card')), findsNothing);
      expect(find.text('PAID'), findsOneWidget);
    });

    testWidgets('CustomerDisplayHostSheet starts & stops LAN server cleanly',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appClockProvider.overrideWithValue(
              FixedClock(DateTime.utc(2026, 12, 27, 9, 0)),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: CustomerDisplayHostSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expectMinimumTouchTargets(tester);
      expect(find.byKey(const Key('host_start_btn')), findsOneWidget);

      await tester.runAsync(() async {
        final container = ProviderScope.containerOf(
          tester.element(find.byType(CustomerDisplayHostSheet)),
        );
        await container.read(customerDisplayServerProvider.notifier).startServer(
              shopName: 'Sharma Kirana Store',
              bindAddress: InternetAddress.loopbackIPv4,
              tokenOverride: 'HOST1234',
            );
      });
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('host_pairing_qr')), findsOneWidget);
      expect(find.byKey(const Key('host_stop_btn')), findsOneWidget);

      await tester.runAsync(() async {
        final container = ProviderScope.containerOf(
          tester.element(find.byType(CustomerDisplayHostSheet)),
        );
        await container.read(customerDisplayServerProvider.notifier).stopServer();
      });
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('host_start_btn')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
