// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'BillBench';

  @override
  String get homeSectionTitle => 'Home';

  @override
  String get homeTodaySale => 'Today Sale';

  @override
  String get homeTotalDue => 'Total Due';

  @override
  String get homeLowStock => 'Low Stock';

  @override
  String get homeNewBill => 'Start a New Bill';

  @override
  String get homeNewBillSub => 'Quick billing with scan or voice';

  @override
  String get homeLabels => 'Labels';

  @override
  String get homeLabelsSub => 'Weigh & Print';

  @override
  String get homeKhata => 'Khata';

  @override
  String get homeKhataSub => 'PIN Locked';

  @override
  String get homeProducts => 'Products';

  @override
  String get homeProductsSub => 'Catalog / Stock';

  @override
  String get homeReportsTooltip => 'Reports';

  @override
  String get homeSettingsTooltip => 'Settings';

  @override
  String homeBackupOverdue(int days) {
    return 'Backup overdue ($days days)';
  }

  @override
  String get homeBackupNow => 'Backup Now';

  @override
  String get pinEnterTitle => 'Enter Shopkeeper PIN';

  @override
  String pinRequiredToOpen(String destination) {
    return 'Required to open: $destination';
  }

  @override
  String get pinWrong => 'Incorrect PIN. Please try again.';

  @override
  String pinWaitSeconds(int seconds) {
    return 'Incorrect PIN. Wait ${seconds}s before retrying.';
  }

  @override
  String pinLockedOutSeconds(int seconds) {
    return 'Too many wrong attempts. Try again in ${seconds}s.';
  }

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionUnlock => 'Unlock';

  @override
  String get actionSave => 'Save';

  @override
  String get actionRetry => 'Retry';

  @override
  String get actionClose => 'Close';

  @override
  String get actionShare => 'Share';

  @override
  String get setupAppBarTitle => 'BillBench Setup';

  @override
  String get setupHeading => 'Shop Setup';

  @override
  String get setupSubheading =>
      'Configure your shop identity, UPI QR handle, and owner PIN.';

  @override
  String get setupSaveButton => 'Save & Open Shop';

  @override
  String get navProductsTitle => 'Products';

  @override
  String get navLowStockAlertsTitle => 'Low Stock Alerts';

  @override
  String get navLabelMakerTitle => 'Label Maker';

  @override
  String get navNewBillTitle => 'New Bill';

  @override
  String get navCheckoutTitle => 'Checkout';

  @override
  String get navKhataTitle => 'Khata (Credit Book)';

  @override
  String get navAddCustomerBtn => '+ Customer';

  @override
  String get navTotalReceivables => 'Total Shop Receivables';

  @override
  String get reportsTitle => 'Sales Reports';

  @override
  String get reportsDailyClosingBtn => 'Daily Closing';

  @override
  String get reportsPresetToday => 'Today';

  @override
  String get reportsPresetYesterday => 'Yesterday';

  @override
  String get reportsPreset7D => '7D';

  @override
  String get reportsPresetCustom => 'Custom';

  @override
  String get reportsNetFinalizedSales => 'Net Finalized Sales';

  @override
  String get reportsByTenderMethod => 'By Tender Method';

  @override
  String get reportsTenderCash => 'Cash';

  @override
  String get reportsTenderUpi => 'UPI';

  @override
  String get reportsTenderKhata => 'Khata (Credit)';

  @override
  String get reportsTopItemsSold => 'Top Items Sold';

  @override
  String get reportsNoFinalizedSales => 'No finalized sales in this period.';

  @override
  String get reportsBillsInPeriod => 'Bills in Period';

  @override
  String get reportsNoBillsRecorded => 'No bills recorded in this period.';

  @override
  String get reportsStatusCancelled => 'CANCELLED';

  @override
  String get closingOpeningCash => 'Opening Cash (₹)';

  @override
  String get closingCashSalesReceived => '+ Cash Sales Received';

  @override
  String get closingCashKhataRepayments => '+ Cash Khata Repayments';

  @override
  String get closingCashPaidOut => 'Cash Paid Out (₹)';

  @override
  String get closingExpectedCash => 'Expected Cash in Drawer';

  @override
  String get closingCountedCash => 'Counted Cash (₹)';

  @override
  String get closingVariance => 'Variance';

  @override
  String get closingSaveButton => 'SAVE DAY CLOSING';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsSectionShopSecurity => 'SHOP & SECURITY';

  @override
  String get settingsEditShopProfile => 'Edit Shop Profile & UPI ID';

  @override
  String get settingsChangePin => 'Change Shopkeeper PIN';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsLangEn => 'English';

  @override
  String get settingsLangHi => 'हिन्दी';

  @override
  String get settingsSectionCounterAccess => 'COUNTER & ACCESSIBILITY';

  @override
  String get settingsIconMode => 'Icon Mode (Picture Billing)';

  @override
  String get settingsIconModeSub => 'Oversized visual category & staple tiles';

  @override
  String get settingsTts => 'Spoken Counter Tally (TTS)';

  @override
  String get settingsTtsSub => 'Read added items and bill totals aloud';

  @override
  String get settingsVoiceStatus => 'Offline Voice Engine Status';

  @override
  String get settingsVoiceReady => 'Ready';

  @override
  String get settingsVoiceOsFallback => 'OS Fallback';

  @override
  String get settingsSectionHardwareData => 'HARDWARE & DATA';

  @override
  String get settingsPrinterSetup => 'Printer Setup (A4 / BT 50x25)';

  @override
  String get settingsEncryptedBackup => 'Encrypted Backup & Restore (PIN)';

  @override
  String get settingsLastBackupNever => 'Last backup: Never';

  @override
  String get settingsSectionLegalPrivacy => 'LEGAL & PRIVACY';

  @override
  String get settingsAboutBillBench => 'About BillBench & Privacy';

  @override
  String get backupTitle => 'Backup & Restore';

  @override
  String get backupExportHeader => 'EXPORT ENCRYPTED BACKUP';

  @override
  String get backupExportBtn => 'Export & Share Encrypted Backup';

  @override
  String get backupRestoreHeader => 'RESTORE BACKUP (PIN LOCKED)';

  @override
  String get backupSelectFileBtn => 'Select .bbbak File & Restore';

  @override
  String get backupActionRestore => 'Restore';

  @override
  String get aboutTitle => 'About BillBench';

  @override
  String get aboutLicenseLabel => 'License';

  @override
  String get aboutSourceRepoLabel => 'Source Repository';

  @override
  String get aboutPrivacyTitle => 'Privacy & DPDP Notice';

  @override
  String get aboutComplianceTitle => 'Payments, Labels & Open-Source Notice';

  @override
  String get navStockInTitle => 'Stock In';

  @override
  String get stockInScanBarcodeBtn => 'Scan Barcode';

  @override
  String get stockInSearchHint => 'Search item name or scan barcode...';

  @override
  String stockInQtyLabel(String unit) {
    return 'Add Quantity ($unit)';
  }

  @override
  String get stockInCostLabel => 'Purchase Cost (₹)';

  @override
  String get stockInSupplierLabel => 'Supplier (Optional)';

  @override
  String get stockInNoSupplier => 'No Supplier / Walk-in Purchase';

  @override
  String get stockInSelectSupplier => 'Choose Supplier';

  @override
  String get stockInExpiryLabel => 'Expiry Date (Optional, YYYY-MM-DD)';

  @override
  String get stockInPickDate => 'Pick Date';

  @override
  String get stockInSaveBtn => 'SAVE STOCK-IN';

  @override
  String stockInUnknownBarcode(String barcode) {
    return 'No product found for barcode \"$barcode\".';
  }

  @override
  String get stockInCreateProductBtn => 'Create Product';

  @override
  String stockInSuccessMsg(String qty, String product, String newStock) {
    return 'Added $qty to $product. New stock: $newStock';
  }

  @override
  String get stockInRecentHeader => 'Recent Stock-In Entries';

  @override
  String get stockInNoRecent => 'No stock-in purchases recorded yet.';

  @override
  String get supplierSearchHint => 'Search suppliers by name or phone...';

  @override
  String get supplierAddNewBtn => 'New Supplier';

  @override
  String get supplierNameLabel => 'Supplier Name';

  @override
  String get supplierPhoneLabel => 'Phone (Optional)';

  @override
  String get supplierNotesLabel => 'Notes (Optional)';

  @override
  String get supplierSaveBtn => 'Save Supplier';

  @override
  String get navExpiryAlertsTitle => 'Expiry Alerts';

  @override
  String expiryBannerCount(int count) {
    return '$count batch(es) expired or expiring within 14 days';
  }

  @override
  String get expiryReviewAction => 'Review';

  @override
  String expiryStatusExpired(int days) {
    return 'EXPIRED (${days}d ago)';
  }

  @override
  String get expiryStatusToday => 'EXPIRES TODAY';

  @override
  String expiryStatusSoon(int days) {
    return 'IN ${days}D';
  }

  @override
  String get expiryWriteOffBtn => 'Write Off Batch';

  @override
  String expiryWriteOffSuccess(String qty, String product) {
    return 'Wrote off $qty of $product.';
  }

  @override
  String get expiryNoAlerts =>
      'No expired or near-expiry batches within 14 days.';

  @override
  String get reportsMarginTitle => 'Estimated Gross Margin';

  @override
  String get reportsMarginCoveredRevenue => 'Costed Sales Revenue';

  @override
  String get reportsMarginCostTotal => 'Estimated Cost';

  @override
  String reportsMarginMissingCostNotice(int count) {
    return '$count sold item(s) missing cost price — set cost in Stock-In.';
  }

  @override
  String get navSuppliersTitle => 'Suppliers & CSV';

  @override
  String get suppliersCsvBtn => 'CSV Import / Export';

  @override
  String get suppliersRestockListBtn => 'Low-Stock List';

  @override
  String get suppliersEmptyMsg => 'No suppliers saved yet.';

  @override
  String get csvExportBtn => 'Export CSV';

  @override
  String get csvImportBtn => 'Import CSV';

  @override
  String get csvExportCopiedMsg =>
      'Catalog CSV exported and copied to clipboard.';

  @override
  String csvImportSuccessMsg(int count) {
    return 'Imported $count product(s) cleanly.';
  }

  @override
  String get gstSettingsTitle => 'GST / HSN Settings';

  @override
  String get gstEnableToggle => 'Enable GST & B2B Tax Mode';

  @override
  String get gstEnableSub => 'Off by default for regular Kirana counters';

  @override
  String get gstGstinLabel => 'Shop GSTIN (Optional, 15 chars)';

  @override
  String get gstSupplyIntra => 'Intra-State (CGST + SGST)';

  @override
  String get gstSupplyInter => 'Inter-State (IGST)';

  @override
  String get gstInclusiveLabel => 'MRP Tax-Inclusive Prices';

  @override
  String get gstProductSlabsHeader => 'Product HSN & GST Slabs';

  @override
  String get gstHsnCodeLabel => 'HSN Code';

  @override
  String get gstSaveBtn => 'SAVE GST SETTINGS';

  @override
  String get gstSettingsSavedMsg => 'GST settings saved.';

  @override
  String get gstrSummaryTitle => 'HSN GST Summary';

  @override
  String get gstrDisabledMsg =>
      'GST mode is off. Enable it in GST Settings to generate HSN outward tax summaries.';

  @override
  String get reminderTitle => 'Payment Reminder';

  @override
  String get reminderSendBtn => 'Send Reminder';

  @override
  String get reminderWhatsAppBtn => 'WhatsApp';

  @override
  String get reminderSmsBtn => 'SMS';
}
