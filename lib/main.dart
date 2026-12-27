// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/accessibility_semantics.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/logging/app_logger.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/db_health_service.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final logger = AppLogger();
  installGlobalErrorHandlers(logger);
  final container = ProviderContainer(
    overrides: [
      appLoggerProvider.overrideWithValue(logger),
      pinVerifierProvider.overrideWith(
        (Ref ref) => (String pin) =>
            ref.read(shopRepositoryProvider).verifyPin(pin),
      ),
      shopConfiguredProvider.overrideWith((Ref ref) {
        final sessionConfigured = ref.watch(shopConfiguredSessionProvider);
        if (sessionConfigured != null) return sessionConfigured;
        return ref.watch(shopProfileProvider).value != null;
      }),
      appLocaleProvider.overrideWith((Ref ref) {
        final override = ref.watch(appLocaleOverrideProvider);
        if (override != null) return override;
        final lang = ref.watch(shopProfileProvider).value?.language;
        return Locale(lang == 'hi' ? 'hi' : 'en');
      }),
    ],
  );
  final initialConfigured =
      await container.read(shopRepositoryProvider).isConfigured();
  container
      .read(shopConfiguredSessionProvider.notifier)
      .setConfigured(initialConfigured);
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const BillBenchApp(),
    ),
  );
}

/// Root BillBench application widget with background PIN auto-lock.
class BillBenchApp extends ConsumerStatefulWidget {
  const BillBenchApp({this.navigatorKey, super.key});

  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  ConsumerState<BillBenchApp> createState() => _BillBenchAppState();
}

class _BillBenchAppState extends ConsumerState<BillBenchApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      ref.read(pinSessionProvider.notifier).lock();
      if (hasOpenAppDatabase) {
        unawaited(
          ref.read(dbHealthServiceProvider).checkpointForBackupOrShutdown(),
        );
      }
    } else if (state == AppLifecycleState.detached) {
      if (hasOpenAppDatabase) {
        unawaited(
          ref.read(dbHealthServiceProvider).checkpointForBackupOrShutdown(),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isShopConfigured = ref.watch(shopConfiguredProvider);
    final activeLocale = ref.watch(appLocaleProvider);
    final accessibility = ref.watch(accessibilityModeProvider);

    return MaterialApp(
      title: 'BillBench',
      debugShowCheckedModeBanner: false,
      theme: accessibility.highContrastAaaEnabled
          ? AppAaaTheme.build()
          : AppTheme.light,
      locale: activeLocale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      navigatorKey: widget.navigatorKey,
      initialRoute: isShopConfigured ? AppRoutes.home : AppRoutes.setup,
      onGenerateRoute: AppRouter.onGenerateRoute,
    );
  }
}

