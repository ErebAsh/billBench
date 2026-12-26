// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_gate_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Named route constants covering all 12 BillBench screens and sensitive sub-routes.
abstract final class AppRoutes {
  static const String setup = '/setup';
  static const String home = '/home';
  static const String products = '/products';
  static const String productForm = '/products/form';
  static const String labelMaker = '/labels';
  static const String billing = '/billing';
  static const String checkout = '/checkout';
  static const String billDetail = '/bills/detail';
  static const String khataList = '/khata';
  static const String customerLedger = '/khata/customer';
  static const String reports = '/reports';
  static const String settings = '/settings';
  static const String backupRestore = '/settings/backup';
  static const String printerSettings = '/settings/printer';
  static const String about = '/settings/about';
}

/// Typed route arguments for [AppRoutes.productForm].
class ProductFormArgs {
  const ProductFormArgs({this.productId, this.prefilledBarcode});

  final int? productId;
  final String? prefilledBarcode;
}

/// Typed route arguments for [AppRoutes.billDetail].
class BillDetailArgs {
  const BillDetailArgs({required this.billId});

  final int billId;
}

/// Typed route arguments for [AppRoutes.customerLedger].
class CustomerLedgerArgs {
  const CustomerLedgerArgs({required this.customerId});

  final int customerId;
}

/// Typed route generator and navigation helpers with first-run and PIN guards.
abstract final class AppRouter {
  /// Routes requiring shopkeeper PIN unlock before rendering.
  static const Set<String> pinProtectedRoutes = <String>{
    AppRoutes.khataList,
    AppRoutes.customerLedger,
    AppRoutes.reports,
    AppRoutes.backupRestore,
  };

  /// Returns whether [routeName] is protected by the shopkeeper PIN gate.
  static bool requiresPin(String? routeName) =>
      routeName != null && pinProtectedRoutes.contains(routeName);

  /// Resolves [settings] into a guarded [MaterialPageRoute].
  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    return MaterialPageRoute<dynamic>(
      settings: settings,
      builder: (BuildContext context) {
        return _GuardedRouteHost(settings: settings);
      },
    );
  }

  static Future<T?> goToSetup<T>(BuildContext context) =>
      Navigator.of(context).pushNamedAndRemoveUntil<T>(
        AppRoutes.setup,
        (Route<dynamic> _) => false,
      );

  static Future<T?> goToHome<T>(BuildContext context) =>
      Navigator.of(context).pushNamedAndRemoveUntil<T>(
        AppRoutes.home,
        (Route<dynamic> _) => false,
      );

  static Future<T?> goToProducts<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.products);

  static Future<T?> goToProductForm<T>(
    BuildContext context, {
    ProductFormArgs? args,
  }) =>
      Navigator.of(context).pushNamed<T>(
        AppRoutes.productForm,
        arguments: args,
      );

  static Future<T?> goToLabelMaker<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.labelMaker);

  static Future<T?> goToBilling<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.billing);

  static Future<T?> goToCheckout<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.checkout);

  static Future<T?> goToBillDetail<T>(
    BuildContext context, {
    required BillDetailArgs args,
  }) =>
      Navigator.of(context).pushNamed<T>(
        AppRoutes.billDetail,
        arguments: args,
      );

  static Future<T?> goToKhataList<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.khataList);

  static Future<T?> goToCustomerLedger<T>(
    BuildContext context, {
    required CustomerLedgerArgs args,
  }) =>
      Navigator.of(context).pushNamed<T>(
        AppRoutes.customerLedger,
        arguments: args,
      );

  static Future<T?> goToReports<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.reports);

  static Future<T?> goToSettings<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.settings);

  static Future<T?> goToBackupRestore<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.backupRestore);

  static Future<T?> goToPrinterSettings<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.printerSettings);

  static Future<T?> goToAbout<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.about);
}

class _GuardedRouteHost extends ConsumerWidget {
  const _GuardedRouteHost({required this.settings});

  final RouteSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isShopConfigured = ref.watch(shopConfiguredProvider);
    final requestedRoute = settings.name;

    // First-run guard: force Setup until `shop` profile exists.
    if (!isShopConfigured && requestedRoute != AppRoutes.setup) {
      return _buildSetupScreen();
    }

    final resolved = _resolveScreen(requestedRoute, settings.arguments);
    if (AppRouter.requiresPin(requestedRoute)) {
      return PinGateView(
        destinationLabel: _pinDestinationLabel(requestedRoute),
        protectedChild: resolved,
      );
    }

    return resolved;
  }

  String _pinDestinationLabel(String? routeName) => switch (routeName) {
        AppRoutes.khataList => 'Khata',
        AppRoutes.customerLedger => 'Customer Ledger',
        AppRoutes.reports => 'Reports',
        AppRoutes.backupRestore => 'Backup Restore',
        _ => 'Protected Section',
      };

  Widget _resolveScreen(String? routeName, Object? args) {
    return switch (routeName) {
      AppRoutes.setup => _buildSetupScreen(),
      AppRoutes.home => const AppShell(
          title: 'BillBench',
          automaticallyImplyLeading: false,
          body: RoutePlaceholderBody(
            screenTitle: 'Home',
            subtitle: 'Shop launchpad and daily KPIs',
          ),
        ),
      AppRoutes.products => const AppShell(
          title: 'Products',
          body: RoutePlaceholderBody(
            screenTitle: 'Products',
            subtitle: 'Catalog search, stock counts, and aliases',
          ),
        ),
      AppRoutes.productForm => () {
          final formArgs = args is ProductFormArgs ? args : null;
          final label = formArgs?.productId == null
              ? 'Add Product'
              : 'Edit Product #${formArgs!.productId}';
          return AppShell(
            title: label,
            body: RoutePlaceholderBody(
              screenTitle: label,
              subtitle: formArgs?.prefilledBarcode != null
                  ? 'Barcode: ${formArgs!.prefilledBarcode}'
                  : 'Product details, unit rate, and aliases',
            ),
          );
        }(),
      AppRoutes.labelMaker => const AppShell(
          title: 'Label Maker',
          body: RoutePlaceholderBody(
            screenTitle: 'Label Maker',
            subtitle: 'Weight-first and rupee-budget Code 128 labels',
          ),
        ),
      AppRoutes.billing => const AppShell(
          title: 'New Bill',
          body: RoutePlaceholderBody(
            screenTitle: 'Billing',
            subtitle: 'Camera scan, voice draft, hold cart, and totals',
          ),
        ),
      AppRoutes.checkout => const AppShell(
          title: 'Checkout',
          body: RoutePlaceholderBody(
            screenTitle: 'Checkout',
            subtitle: 'Discounts and Cash / UPI / Khata split tender',
          ),
        ),
      AppRoutes.billDetail => () {
          final billArgs = args is BillDetailArgs ? args : null;
          return AppShell(
            title: billArgs != null
                ? 'Bill #${billArgs.billId}'
                : 'Bill Detail',
            body: const RoutePlaceholderBody(
              screenTitle: 'Bill Detail',
              subtitle: 'Snapshot items, QR receipt, share, and cancellation',
            ),
          );
        }(),
      AppRoutes.khataList => const AppShell(
          title: 'Khata',
          body: RoutePlaceholderBody(
            screenTitle: 'Khata',
            subtitle: 'Customer balances and credit accounts',
          ),
        ),
      AppRoutes.customerLedger => () {
          final ledgerArgs = args is CustomerLedgerArgs ? args : null;
          return AppShell(
            title: ledgerArgs != null
                ? 'Customer #${ledgerArgs.customerId}'
                : 'Customer Ledger',
            body: const RoutePlaceholderBody(
              screenTitle: 'Customer Ledger',
              subtitle: 'Append-only entries, repayments, and itemized slip',
            ),
          );
        }(),
      AppRoutes.reports => const AppShell(
          title: 'Reports',
          body: RoutePlaceholderBody(
            screenTitle: 'Reports',
            subtitle: 'Sales summary and daily cash closing',
          ),
        ),
      AppRoutes.settings => const AppShell(
          title: 'Settings',
          body: RoutePlaceholderBody(
            screenTitle: 'Settings',
            subtitle: 'Language, printer, voice tally, and backups',
          ),
        ),
      AppRoutes.backupRestore => const AppShell(
          title: 'Backup & Restore',
          body: RoutePlaceholderBody(
            screenTitle: 'Backup & Restore',
            subtitle: 'Password-encrypted export and restore',
          ),
        ),
      AppRoutes.printerSettings => const AppShell(
          title: 'Printer Settings',
          body: RoutePlaceholderBody(
            screenTitle: 'Printer Settings',
            subtitle: 'A4 PDF and Bluetooth 50x25 mm thermal setup',
          ),
        ),
      AppRoutes.about => const AppShell(
          title: 'About BillBench',
          body: RoutePlaceholderBody(
            screenTitle: 'About BillBench',
            subtitle: 'App version, privacy notice, and license info',
          ),
        ),
      _ => const AppShell(
          title: 'BillBench',
          automaticallyImplyLeading: false,
          body: RoutePlaceholderBody(
            screenTitle: 'Home',
            subtitle: 'Shop launchpad and daily KPIs',
          ),
        ),
    };
  }

  Widget _buildSetupScreen() {
    return const AppShell(
      title: 'BillBench Setup',
      automaticallyImplyLeading: false,
      body: RoutePlaceholderBody(
        screenTitle: 'Shop Setup',
        subtitle: 'Language, shop profile, UPI ID, and PIN',
      ),
    );
  }
}
