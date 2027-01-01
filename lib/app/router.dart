// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_gate_view.dart';
import 'package:billbench/data/database/tables/audit_log_table.dart';
import 'package:billbench/data/repositories/staff_repository.dart';
import 'package:billbench/domain/auth/rbac_policy.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:billbench/features/billing/billing_screen.dart';
import 'package:billbench/features/billing/checkout_screen.dart';
import 'package:billbench/features/billing/preorder_queue_screen.dart';
import 'package:billbench/features/billing/sales_return_screen.dart';
import 'package:billbench/features/bills/bill_detail_screen.dart';
import 'package:billbench/features/display/customer_mirror_screen.dart';
import 'package:billbench/features/home/home_screen.dart';
import 'package:billbench/features/khata/customer_ledger_screen.dart';
import 'package:billbench/features/khata/khata_aging_screen.dart';
import 'package:billbench/features/khata/khata_list_screen.dart';
import 'package:billbench/features/labels/label_designer_screen.dart';
import 'package:billbench/features/labels/label_maker_screen.dart';
import 'package:billbench/features/labels/scale_label_screen.dart';
import 'package:billbench/features/products/cycle_count_screen.dart';
import 'package:billbench/features/products/expiry_alerts_screen.dart';
import 'package:billbench/features/products/expiry_clearance_screen.dart';
import 'package:billbench/features/products/low_stock_screen.dart';
import 'package:billbench/features/products/product_form_screen.dart';
import 'package:billbench/features/products/products_screen.dart';
import 'package:billbench/features/products/schemes_screen.dart';
import 'package:billbench/features/products/stock_in_screen.dart';
import 'package:billbench/features/products/stock_transfer_screen.dart';
import 'package:billbench/features/products/suppliers_screen.dart';
import 'package:billbench/features/products/vendor_ledger_screen.dart';
import 'package:billbench/features/products/writeoff_screen.dart';
import 'package:billbench/features/reports/audit_log_screen.dart';
import 'package:billbench/features/reports/bills_archive_screen.dart';
import 'package:billbench/features/reports/cash_bank_book_screen.dart';
import 'package:billbench/features/reports/expenses_screen.dart';
import 'package:billbench/features/reports/gstr_summary_screen.dart';
import 'package:billbench/features/reports/multi_branch_dashboard_screen.dart';
import 'package:billbench/features/reports/pnl_screen.dart';
import 'package:billbench/features/reports/reorder_planner_screen.dart';
import 'package:billbench/features/reports/reports_screen.dart';
import 'package:billbench/features/reports/shift_handover_screen.dart';
import 'package:billbench/features/reports/staff_reports_screen.dart';
import 'package:billbench/features/reports/upi_reconciliation_screen.dart';
import 'package:billbench/features/settings/about_screen.dart';
import 'package:billbench/features/settings/backup_settings_screen.dart';
import 'package:billbench/features/settings/conflict_resolution_screen.dart';
import 'package:billbench/features/settings/gst_settings_screen.dart';
import 'package:billbench/features/settings/hardware_diagnostics_screen.dart';
import 'package:billbench/features/settings/loyalty_settings_screen.dart';
import 'package:billbench/features/settings/offline_voice_models_screen.dart';
import 'package:billbench/features/settings/pair_counter_wizard.dart';
import 'package:billbench/features/settings/printer_settings_screen.dart';
import 'package:billbench/features/settings/settings_screen.dart';
import 'package:billbench/features/settings/staff_management_screen.dart';
import 'package:billbench/features/settings/sync_status_screen.dart';
import 'package:billbench/features/settings/voice_diagnostics_screen.dart';
import 'package:billbench/features/settings/voice_vocabulary_screen.dart';
import 'package:billbench/features/setup/setup_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Named route constants covering all 12 BillBench screens and sensitive sub-routes.
abstract final class AppRoutes {
  static const String setup = '/setup';
  static const String home = '/home';
  static const String products = '/products';
  static const String productForm = '/products/form';
  static const String stockIn = '/products/stock-in';
  static const String suppliers = '/products/suppliers';
  static const String vendorLedger = '/products/vendor-ledger';
  static const String expiryAlerts = '/products/expiry-alerts';
  static const String expiryClearance = '/products/expiry-clearance';
  static const String lowStock = '/products/low-stock';
  static const String schemes = '/products/schemes';
  static const String cycleCount = '/products/cycle-count';
  static const String writeoff = '/products/writeoff';
  static const String stockTransfers = '/products/stock-transfers';
  static const String labelMaker = '/labels';
  static const String labelDesigner = '/labels/designer';
  static const String scaleLabels = '/labels/scale';
  static const String billing = '/billing';
  static const String preorderQueue = '/billing/preorders';
  static const String checkout = '/checkout';
  static const String billDetail = '/bills/detail';
  static const String salesReturn = '/bills/return';
  static const String khataList = '/khata';
  static const String khataAging = '/khata/aging';
  static const String customerLedger = '/khata/customer';
  static const String reports = '/reports';
  static const String gstrSummary = '/reports/gst';
  static const String shiftHandover = '/reports/shift-handover';
  static const String auditLog = '/reports/audit-log';
  static const String staffReports = '/reports/staff-performance';
  static const String expenses = '/reports/expenses';
  static const String cashBankBook = '/reports/cash-bank-book';
  static const String upiReconciliation = '/reports/upi-reconciliation';
  static const String pnl = '/reports/pnl';
  static const String multiBranchDashboard = '/reports/multi-branch';
  static const String reorderPlanner = '/reports/reorder-planner';
  static const String billsArchive = '/reports/bills-archive';
  static const String settings = '/settings';
  static const String gstSettings = '/settings/gst';
  static const String loyaltySettings = '/settings/loyalty';
  static const String backupRestore = '/settings/backup';
  static const String printerSettings = '/settings/printer';
  static const String hardwareDiagnostics = '/settings/hardware-diagnostics';
  static const String staffManagement = '/settings/staff';
  static const String syncStatus = '/settings/sync-status';
  static const String pairCounter = '/settings/pair-counter';
  static const String conflictResolution = '/settings/sync-conflicts';
  static const String voiceVocabulary = '/settings/voice-vocabulary';
  static const String voiceDiagnostics = '/settings/voice-diagnostics';
  static const String offlineVoiceModels = '/settings/offline-voice-models';
  static const String customerMirror = '/display/mirror';
  static const String about = '/settings/about';
}

/// Typed route arguments for [AppRoutes.productForm].
class ProductFormArgs {
  const ProductFormArgs({
    this.productId,
    this.prefilledBarcode,
    this.prefilledName,
  });

  final int? productId;
  final String? prefilledBarcode;
  final String? prefilledName;
}

/// Typed route arguments for [AppRoutes.stockIn].
class StockInArgs {
  const StockInArgs({this.initialProductId});

  final int? initialProductId;
}

/// Typed route arguments for [AppRoutes.writeoff].
class WriteoffArgs {
  const WriteoffArgs({this.initialProductId});

  final int? initialProductId;
}

/// Typed route arguments for [AppRoutes.billDetail].
class BillDetailArgs {
  const BillDetailArgs({required this.billId});

  final int billId;
}

/// Typed route arguments for [AppRoutes.salesReturn].
class SalesReturnArgs {
  const SalesReturnArgs({required this.billId});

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
    AppRoutes.khataAging,
    AppRoutes.customerLedger,
    AppRoutes.reports,
    AppRoutes.gstrSummary,
    AppRoutes.auditLog,
    AppRoutes.staffReports,
    AppRoutes.expenses,
    AppRoutes.cashBankBook,
    AppRoutes.upiReconciliation,
    AppRoutes.pnl,
    AppRoutes.multiBranchDashboard,
    AppRoutes.reorderPlanner,
    AppRoutes.vendorLedger,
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
  }) {
    final settings = RouteSettings(
      name: AppRoutes.productForm,
      arguments: args,
    );
    return Navigator.of(context).push<T>(
      MaterialPageRoute<T>(
        settings: settings,
        builder: (BuildContext context) {
          return _GuardedRouteHost(settings: settings);
        },
      ),
    );
  }

  static Future<T?> goToStockIn<T>(
    BuildContext context, {
    StockInArgs? args,
  }) =>
      Navigator.of(context).pushNamed<T>(
        AppRoutes.stockIn,
        arguments: args,
      );

  static Future<T?> goToExpiryAlerts<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.expiryAlerts);

  static Future<T?> goToExpiryClearance<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.expiryClearance);

  static Future<T?> goToSuppliers<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.suppliers);

  static Future<T?> goToVendorLedger<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.vendorLedger);

  static Future<T?> goToLowStock<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.lowStock);

  static Future<T?> goToSchemes<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.schemes);

  static Future<T?> goToCycleCount<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.cycleCount);

  static Future<T?> goToStockTransfers<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.stockTransfers);

  static Future<T?> goToWriteoff<T>(
    BuildContext context, {
    WriteoffArgs? args,
  }) =>
      Navigator.of(context).pushNamed<T>(
        AppRoutes.writeoff,
        arguments: args,
      );

  static Future<T?> goToLabelMaker<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.labelMaker);

  static Future<T?> goToLabelDesigner<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.labelDesigner);

  static Future<T?> goToScaleLabels<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.scaleLabels);

  static Future<T?> goToBilling<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.billing);

  static Future<T?> goToPreorderQueue<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.preorderQueue);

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

  static Future<T?> goToSalesReturn<T>(
    BuildContext context, {
    required SalesReturnArgs args,
  }) =>
      Navigator.of(context).pushNamed<T>(
        AppRoutes.salesReturn,
        arguments: args,
      );

  static Future<T?> goToKhataList<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.khataList);

  static Future<T?> goToKhataAging<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.khataAging);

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

  static Future<T?> goToGstrSummary<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.gstrSummary);

  static Future<T?> goToShiftHandover<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.shiftHandover);

  static Future<T?> goToAuditLog<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.auditLog);

  static Future<T?> goToStaffReports<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.staffReports);

  static Future<T?> goToExpenses<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.expenses);

  static Future<T?> goToCashBankBook<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.cashBankBook);

  static Future<T?> goToUpiReconciliation<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.upiReconciliation);

  static Future<T?> goToPnl<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.pnl);

  static Future<T?> goToMultiBranchDashboard<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.multiBranchDashboard);

  static Future<T?> goToReorderPlanner<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.reorderPlanner);

  static Future<T?> goToBillsArchive<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.billsArchive);

  static Future<T?> goToSettings<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.settings);

  static Future<T?> goToGstSettings<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.gstSettings);

  static Future<T?> goToLoyaltySettings<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.loyaltySettings);

  static Future<T?> goToBackupRestore<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.backupRestore);

  static Future<T?> goToPrinterSettings<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.printerSettings);

  static Future<T?> goToHardwareDiagnostics<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.hardwareDiagnostics);

  static Future<T?> goToStaffManagement<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.staffManagement);

  static Future<T?> goToSyncStatus<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.syncStatus);

  static Future<T?> goToPairCounter<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.pairCounter);

  static Future<T?> goToCustomerMirror<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.customerMirror);

  static Future<T?> goToAbout<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.about);

  static Future<T?> goToConflictResolution<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.conflictResolution);

  static Future<T?> goToVoiceVocabulary<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.voiceVocabulary);

  static Future<T?> goToVoiceDiagnostics<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.voiceDiagnostics);

  static Future<T?> goToOfflineVoiceModels<T>(BuildContext context) =>
      Navigator.of(context).pushNamed<T>(AppRoutes.offlineVoiceModels);
}

class _GuardedRouteHost extends ConsumerStatefulWidget {
  const _GuardedRouteHost({required this.settings});

  final RouteSettings settings;

  @override
  ConsumerState<_GuardedRouteHost> createState() => _GuardedRouteHostState();
}

class _GuardedRouteHostState extends ConsumerState<_GuardedRouteHost> {
  String? _lastLoggedDenialKey;

  @override
  Widget build(BuildContext context) {
    final isShopConfigured = ref.watch(shopConfiguredProvider);
    final requestedRoute = widget.settings.name;

    // First-run guard: force Setup until `shop` profile exists.
    if (!isShopConfigured && requestedRoute != AppRoutes.setup) {
      return _buildSetupScreen();
    }

    final resolved = _resolveScreen(requestedRoute, widget.settings.arguments);
    final actor = ref.watch(effectiveStaffActorProvider);
    final denial = _checkRouteRbac(actor, requestedRoute);
    if (denial != null) {
      final denialKey =
          '${actor.id}:$requestedRoute:${denial.action.name}';
      if (_lastLoggedDenialKey != denialKey) {
        _lastLoggedDenialKey = denialKey;
        final routeLabel = requestedRoute ?? '<unknown>';
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          unawaited(
            _recordRouteAccessDenied(
              ref: ref,
              actor: actor,
              routeName: routeLabel,
              requiredAction: denial.action,
              reason: denial.reason,
            ),
          );
        });
      }
      return _RbacDeniedRouteScreen(
        reason: denial.reason,
        onSwitchStaff: () => AppRouter.goToStaffManagement(context),
      );
    }
    if (AppRouter.requiresPin(requestedRoute)) {
      return PinGateView(
        destinationLabel: _pinDestinationLabel(requestedRoute),
        protectedChild: resolved,
      );
    }

    return resolved;
  }

  Future<void> _recordRouteAccessDenied({
    required WidgetRef ref,
    required StaffActor actor,
    required String routeName,
    required StaffAction requiredAction,
    required String reason,
  }) async {
    try {
      await ref.read(auditChainServiceProvider).appendEvent(
            eventType: SecurityAuditEventType.pinFailure,
            severity: AuditSeverity.high,
            actor: actor,
            entityType: 'route',
            summary:
                'Blocked unauthorized route $routeName for ${actor.name} (${actor.role.displayLabel}).',
            payload: <String, Object?>{
              'blocked': true,
              'route': routeName,
              'requiredAction': requiredAction.name,
              'reason': reason,
            },
          );
    } catch (_) {
      // Safe no-op when router tests intentionally omit SQLite DB wiring.
    }
  }

  ({StaffAction action, String reason})? _checkRouteRbac(
    StaffActor actor,
    String? routeName,
  ) {
    final StaffAction? requiredAction = switch (routeName) {
      AppRoutes.khataList ||
      AppRoutes.khataAging ||
      AppRoutes.customerLedger =>
        StaffAction.viewKhata,
      AppRoutes.gstSettings => StaffAction.editPrices,
      AppRoutes.reports ||
      AppRoutes.gstrSummary ||
      AppRoutes.auditLog ||
      AppRoutes.staffReports ||
      AppRoutes.expenses ||
      AppRoutes.cashBankBook ||
      AppRoutes.upiReconciliation ||
      AppRoutes.pnl ||
      AppRoutes.multiBranchDashboard ||
      AppRoutes.reorderPlanner ||
      AppRoutes.vendorLedger ||
      AppRoutes.backupRestore =>
        StaffAction.exportReports,
      _ => null,
    };
    if (requiredAction == null) return null;
    final decision = RbacPolicy.canPerform(actor, requiredAction);
    if (decision.allowed) return null;
    return (
      action: requiredAction,
      reason: decision.denialReason ?? 'Access denied for $routeName.',
    );
  }

  String _pinDestinationLabel(String? routeName) => switch (routeName) {
        AppRoutes.khataList => 'Khata',
        AppRoutes.khataAging => 'Khata Aging & Risk',
        AppRoutes.customerLedger => 'Customer Ledger',
        AppRoutes.reports => 'Reports',
        AppRoutes.gstrSummary => 'GST Summary',
        AppRoutes.auditLog => 'Security Audit Log',
        AppRoutes.staffReports => 'Staff Performance Reports',
        AppRoutes.expenses => 'Shop Expenses',
        AppRoutes.cashBankBook => 'Cash & Bank Book',
        AppRoutes.upiReconciliation => 'UPI & Bank Matching',
        AppRoutes.pnl => 'Profit & Loss',
        AppRoutes.multiBranchDashboard => 'Multi-Branch Overview',
        AppRoutes.reorderPlanner => 'Smart Reorder Planner',
        AppRoutes.vendorLedger => 'Vendor Payables',
        AppRoutes.backupRestore => 'Backup Restore',
        _ => 'Protected Section',
      };

  Widget _resolveScreen(String? routeName, Object? args) {
    return switch (routeName) {
      AppRoutes.setup => _buildSetupScreen(),
      AppRoutes.home => const HomeScreen(),
      AppRoutes.products => const ProductsScreen(),
      AppRoutes.productForm => () {
          final formArgs = args is ProductFormArgs ? args : null;
          return ProductFormScreen(
            productId: formArgs?.productId,
            prefilledBarcode: formArgs?.prefilledBarcode,
            prefilledName: formArgs?.prefilledName,
          );
        }(),
      AppRoutes.stockIn => () {
          final stockArgs = args is StockInArgs ? args : null;
          return StockInScreen(initialProductId: stockArgs?.initialProductId);
        }(),
      AppRoutes.expiryAlerts => const ExpiryAlertsScreen(),
      AppRoutes.expiryClearance => const ExpiryClearanceScreen(),
      AppRoutes.suppliers => const SuppliersScreen(),
      AppRoutes.vendorLedger => const VendorLedgerScreen(),
      AppRoutes.lowStock => const LowStockScreen(),
      AppRoutes.schemes => const SchemesScreen(),
      AppRoutes.cycleCount => const CycleCountScreen(),
      AppRoutes.stockTransfers => const StockTransferScreen(),
      AppRoutes.writeoff => () {
          final woArgs = args is WriteoffArgs ? args : null;
          return WriteoffScreen(initialProductId: woArgs?.initialProductId);
        }(),
      AppRoutes.labelMaker => const LabelMakerScreen(),
      AppRoutes.labelDesigner => const LabelDesignerScreen(),
      AppRoutes.scaleLabels => const ScaleLabelScreen(),
      AppRoutes.billing => const BillingScreen(),
      AppRoutes.preorderQueue => const PreorderQueueScreen(),
      AppRoutes.checkout => const CheckoutScreen(),
      AppRoutes.billDetail => () {
          final billArgs = args is BillDetailArgs ? args : null;
          return BillDetailScreen(billId: billArgs?.billId);
        }(),
      AppRoutes.salesReturn => () {
          final returnArgs = args is SalesReturnArgs ? args : null;
          return SalesReturnScreen(billId: returnArgs?.billId);
        }(),
      AppRoutes.khataList => const KhataListScreen(),
      AppRoutes.khataAging => const KhataAgingScreen(),
      AppRoutes.customerLedger => () {
          final ledgerArgs = args is CustomerLedgerArgs ? args : null;
          return CustomerLedgerScreen(customerId: ledgerArgs?.customerId);
        }(),
      AppRoutes.reports => const ReportsScreen(),
      AppRoutes.gstrSummary => const GstrSummaryScreen(),
      AppRoutes.shiftHandover => const ShiftHandoverScreen(),
      AppRoutes.auditLog => const AuditLogScreen(),
      AppRoutes.staffReports => const StaffReportsScreen(),
      AppRoutes.expenses => const ExpensesScreen(),
      AppRoutes.cashBankBook => const CashBankBookScreen(),
      AppRoutes.upiReconciliation => const UpiReconciliationScreen(),
      AppRoutes.pnl => const PnlScreen(),
      AppRoutes.multiBranchDashboard => const MultiBranchDashboardScreen(),
      AppRoutes.reorderPlanner => const ReorderPlannerScreen(),
      AppRoutes.billsArchive => const BillsArchiveScreen(),
      AppRoutes.settings => const SettingsScreen(),
      AppRoutes.gstSettings => const GstSettingsScreen(),
      AppRoutes.loyaltySettings => const LoyaltySettingsScreen(),
      AppRoutes.backupRestore => const BackupSettingsScreen(),
      AppRoutes.printerSettings => const PrinterSettingsScreen(),
      AppRoutes.hardwareDiagnostics => const HardwareDiagnosticsScreen(),
      AppRoutes.staffManagement => const StaffManagementScreen(),
      AppRoutes.syncStatus => const SyncStatusScreen(),
      AppRoutes.pairCounter => const PairCounterWizard(),
      AppRoutes.conflictResolution => const ConflictResolutionScreen(),
      AppRoutes.voiceVocabulary => const VoiceVocabularyScreen(),
      AppRoutes.voiceDiagnostics => const VoiceDiagnosticsScreen(),
      AppRoutes.offlineVoiceModels => const OfflineVoiceModelsScreen(),
      AppRoutes.customerMirror => const CustomerMirrorScreen(),
      AppRoutes.about => const AboutScreen(),
      _ => const HomeScreen(),
    };
  }

  Widget _buildSetupScreen() => const SetupScreen();
}

class _RbacDeniedRouteScreen extends StatelessWidget {
  const _RbacDeniedRouteScreen({
    required this.reason,
    required this.onSwitchStaff,
  });

  final String reason;
  final VoidCallback onSwitchStaff;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey<String>('rbac_route_denied_view'),
      appBar: AppBar(title: const Text('Access Restricted')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.lock_person_outlined, size: 48),
              const SizedBox(height: 16),
              Text(
                reason,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const ValueKey<String>('rbac_denied_switch_staff_btn'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                onPressed: onSwitchStaff,
                icon: const Icon(Icons.swap_horiz),
                label: const Text('Switch Staff Profile'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
