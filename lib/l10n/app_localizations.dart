import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_hi.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('hi'),
  ];

  /// Application name
  ///
  /// In en, this message translates to:
  /// **'BillBench'**
  String get appTitle;

  /// No description provided for @homeSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get homeSectionTitle;

  /// No description provided for @homeTodaySale.
  ///
  /// In en, this message translates to:
  /// **'Today Sale'**
  String get homeTodaySale;

  /// No description provided for @homeTotalDue.
  ///
  /// In en, this message translates to:
  /// **'Total Due'**
  String get homeTotalDue;

  /// No description provided for @homeLowStock.
  ///
  /// In en, this message translates to:
  /// **'Low Stock'**
  String get homeLowStock;

  /// No description provided for @homeNewBill.
  ///
  /// In en, this message translates to:
  /// **'Start a New Bill'**
  String get homeNewBill;

  /// No description provided for @homeNewBillSub.
  ///
  /// In en, this message translates to:
  /// **'Quick billing with scan or voice'**
  String get homeNewBillSub;

  /// No description provided for @homeLabels.
  ///
  /// In en, this message translates to:
  /// **'Labels'**
  String get homeLabels;

  /// No description provided for @homeLabelsSub.
  ///
  /// In en, this message translates to:
  /// **'Weigh & Print'**
  String get homeLabelsSub;

  /// No description provided for @homeKhata.
  ///
  /// In en, this message translates to:
  /// **'Khata'**
  String get homeKhata;

  /// No description provided for @homeKhataSub.
  ///
  /// In en, this message translates to:
  /// **'PIN Locked'**
  String get homeKhataSub;

  /// No description provided for @homeProducts.
  ///
  /// In en, this message translates to:
  /// **'Products'**
  String get homeProducts;

  /// No description provided for @homeProductsSub.
  ///
  /// In en, this message translates to:
  /// **'Catalog / Stock'**
  String get homeProductsSub;

  /// No description provided for @homeReportsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Reports'**
  String get homeReportsTooltip;

  /// No description provided for @homeSettingsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get homeSettingsTooltip;

  /// No description provided for @homeBackupOverdue.
  ///
  /// In en, this message translates to:
  /// **'Backup overdue ({days} days)'**
  String homeBackupOverdue(int days);

  /// No description provided for @homeBackupNow.
  ///
  /// In en, this message translates to:
  /// **'Backup Now'**
  String get homeBackupNow;

  /// No description provided for @pinEnterTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter Shopkeeper PIN'**
  String get pinEnterTitle;

  /// No description provided for @pinRequiredToOpen.
  ///
  /// In en, this message translates to:
  /// **'Required to open: {destination}'**
  String pinRequiredToOpen(String destination);

  /// No description provided for @pinWrong.
  ///
  /// In en, this message translates to:
  /// **'Incorrect PIN. Please try again.'**
  String get pinWrong;

  /// No description provided for @pinWaitSeconds.
  ///
  /// In en, this message translates to:
  /// **'Incorrect PIN. Wait {seconds}s before retrying.'**
  String pinWaitSeconds(int seconds);

  /// No description provided for @pinLockedOutSeconds.
  ///
  /// In en, this message translates to:
  /// **'Too many wrong attempts. Try again in {seconds}s.'**
  String pinLockedOutSeconds(int seconds);

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// No description provided for @actionUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get actionUnlock;

  /// No description provided for @actionSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get actionSave;

  /// No description provided for @actionRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get actionRetry;

  /// No description provided for @actionClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get actionClose;

  /// No description provided for @actionShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get actionShare;

  /// No description provided for @setupAppBarTitle.
  ///
  /// In en, this message translates to:
  /// **'BillBench Setup'**
  String get setupAppBarTitle;

  /// No description provided for @setupHeading.
  ///
  /// In en, this message translates to:
  /// **'Shop Setup'**
  String get setupHeading;

  /// No description provided for @setupSubheading.
  ///
  /// In en, this message translates to:
  /// **'Configure your shop identity, UPI QR handle, and owner PIN.'**
  String get setupSubheading;

  /// No description provided for @setupSaveButton.
  ///
  /// In en, this message translates to:
  /// **'Save & Open Shop'**
  String get setupSaveButton;

  /// No description provided for @navProductsTitle.
  ///
  /// In en, this message translates to:
  /// **'Products'**
  String get navProductsTitle;

  /// No description provided for @navLowStockAlertsTitle.
  ///
  /// In en, this message translates to:
  /// **'Low Stock Alerts'**
  String get navLowStockAlertsTitle;

  /// No description provided for @navLabelMakerTitle.
  ///
  /// In en, this message translates to:
  /// **'Label Maker'**
  String get navLabelMakerTitle;

  /// No description provided for @navNewBillTitle.
  ///
  /// In en, this message translates to:
  /// **'New Bill'**
  String get navNewBillTitle;

  /// No description provided for @navCheckoutTitle.
  ///
  /// In en, this message translates to:
  /// **'Checkout'**
  String get navCheckoutTitle;

  /// No description provided for @navKhataTitle.
  ///
  /// In en, this message translates to:
  /// **'Khata (Credit Book)'**
  String get navKhataTitle;

  /// No description provided for @navAddCustomerBtn.
  ///
  /// In en, this message translates to:
  /// **'+ Customer'**
  String get navAddCustomerBtn;

  /// No description provided for @navTotalReceivables.
  ///
  /// In en, this message translates to:
  /// **'Total Shop Receivables'**
  String get navTotalReceivables;

  /// No description provided for @reportsTitle.
  ///
  /// In en, this message translates to:
  /// **'Sales Reports'**
  String get reportsTitle;

  /// No description provided for @reportsDailyClosingBtn.
  ///
  /// In en, this message translates to:
  /// **'Daily Closing'**
  String get reportsDailyClosingBtn;

  /// No description provided for @reportsPresetToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get reportsPresetToday;

  /// No description provided for @reportsPresetYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get reportsPresetYesterday;

  /// No description provided for @reportsPreset7D.
  ///
  /// In en, this message translates to:
  /// **'7D'**
  String get reportsPreset7D;

  /// No description provided for @reportsPresetCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get reportsPresetCustom;

  /// No description provided for @reportsNetFinalizedSales.
  ///
  /// In en, this message translates to:
  /// **'Net Finalized Sales'**
  String get reportsNetFinalizedSales;

  /// No description provided for @reportsByTenderMethod.
  ///
  /// In en, this message translates to:
  /// **'By Tender Method'**
  String get reportsByTenderMethod;

  /// No description provided for @reportsTenderCash.
  ///
  /// In en, this message translates to:
  /// **'Cash'**
  String get reportsTenderCash;

  /// No description provided for @reportsTenderUpi.
  ///
  /// In en, this message translates to:
  /// **'UPI'**
  String get reportsTenderUpi;

  /// No description provided for @reportsTenderKhata.
  ///
  /// In en, this message translates to:
  /// **'Khata (Credit)'**
  String get reportsTenderKhata;

  /// No description provided for @reportsTopItemsSold.
  ///
  /// In en, this message translates to:
  /// **'Top Items Sold'**
  String get reportsTopItemsSold;

  /// No description provided for @reportsNoFinalizedSales.
  ///
  /// In en, this message translates to:
  /// **'No finalized sales in this period.'**
  String get reportsNoFinalizedSales;

  /// No description provided for @reportsBillsInPeriod.
  ///
  /// In en, this message translates to:
  /// **'Bills in Period'**
  String get reportsBillsInPeriod;

  /// No description provided for @reportsNoBillsRecorded.
  ///
  /// In en, this message translates to:
  /// **'No bills recorded in this period.'**
  String get reportsNoBillsRecorded;

  /// No description provided for @reportsStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'CANCELLED'**
  String get reportsStatusCancelled;

  /// No description provided for @closingOpeningCash.
  ///
  /// In en, this message translates to:
  /// **'Opening Cash (₹)'**
  String get closingOpeningCash;

  /// No description provided for @closingCashSalesReceived.
  ///
  /// In en, this message translates to:
  /// **'+ Cash Sales Received'**
  String get closingCashSalesReceived;

  /// No description provided for @closingCashKhataRepayments.
  ///
  /// In en, this message translates to:
  /// **'+ Cash Khata Repayments'**
  String get closingCashKhataRepayments;

  /// No description provided for @closingCashPaidOut.
  ///
  /// In en, this message translates to:
  /// **'Cash Paid Out (₹)'**
  String get closingCashPaidOut;

  /// No description provided for @closingExpectedCash.
  ///
  /// In en, this message translates to:
  /// **'Expected Cash in Drawer'**
  String get closingExpectedCash;

  /// No description provided for @closingCountedCash.
  ///
  /// In en, this message translates to:
  /// **'Counted Cash (₹)'**
  String get closingCountedCash;

  /// No description provided for @closingVariance.
  ///
  /// In en, this message translates to:
  /// **'Variance'**
  String get closingVariance;

  /// No description provided for @closingSaveButton.
  ///
  /// In en, this message translates to:
  /// **'SAVE DAY CLOSING'**
  String get closingSaveButton;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsSectionShopSecurity.
  ///
  /// In en, this message translates to:
  /// **'SHOP & SECURITY'**
  String get settingsSectionShopSecurity;

  /// No description provided for @settingsEditShopProfile.
  ///
  /// In en, this message translates to:
  /// **'Edit Shop Profile & UPI ID'**
  String get settingsEditShopProfile;

  /// No description provided for @settingsChangePin.
  ///
  /// In en, this message translates to:
  /// **'Change Shopkeeper PIN'**
  String get settingsChangePin;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// No description provided for @settingsLangEn.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get settingsLangEn;

  /// No description provided for @settingsLangHi.
  ///
  /// In en, this message translates to:
  /// **'हिन्दी'**
  String get settingsLangHi;

  /// No description provided for @settingsSectionCounterAccess.
  ///
  /// In en, this message translates to:
  /// **'COUNTER & ACCESSIBILITY'**
  String get settingsSectionCounterAccess;

  /// No description provided for @settingsIconMode.
  ///
  /// In en, this message translates to:
  /// **'Icon Mode (Picture Billing)'**
  String get settingsIconMode;

  /// No description provided for @settingsIconModeSub.
  ///
  /// In en, this message translates to:
  /// **'Oversized visual category & staple tiles'**
  String get settingsIconModeSub;

  /// No description provided for @settingsTts.
  ///
  /// In en, this message translates to:
  /// **'Spoken Counter Tally (TTS)'**
  String get settingsTts;

  /// No description provided for @settingsTtsSub.
  ///
  /// In en, this message translates to:
  /// **'Read added items and bill totals aloud'**
  String get settingsTtsSub;

  /// No description provided for @settingsVoiceStatus.
  ///
  /// In en, this message translates to:
  /// **'Offline Voice Engine Status'**
  String get settingsVoiceStatus;

  /// No description provided for @settingsVoiceReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get settingsVoiceReady;

  /// No description provided for @settingsVoiceOsFallback.
  ///
  /// In en, this message translates to:
  /// **'OS Fallback'**
  String get settingsVoiceOsFallback;

  /// No description provided for @settingsSectionHardwareData.
  ///
  /// In en, this message translates to:
  /// **'HARDWARE & DATA'**
  String get settingsSectionHardwareData;

  /// No description provided for @settingsPrinterSetup.
  ///
  /// In en, this message translates to:
  /// **'Printer Setup (A4 / BT 50x25)'**
  String get settingsPrinterSetup;

  /// No description provided for @settingsEncryptedBackup.
  ///
  /// In en, this message translates to:
  /// **'Encrypted Backup & Restore (PIN)'**
  String get settingsEncryptedBackup;

  /// No description provided for @settingsLastBackupNever.
  ///
  /// In en, this message translates to:
  /// **'Last backup: Never'**
  String get settingsLastBackupNever;

  /// No description provided for @settingsSectionLegalPrivacy.
  ///
  /// In en, this message translates to:
  /// **'LEGAL & PRIVACY'**
  String get settingsSectionLegalPrivacy;

  /// No description provided for @settingsAboutBillBench.
  ///
  /// In en, this message translates to:
  /// **'About BillBench & Privacy'**
  String get settingsAboutBillBench;

  /// No description provided for @backupTitle.
  ///
  /// In en, this message translates to:
  /// **'Backup & Restore'**
  String get backupTitle;

  /// No description provided for @backupExportHeader.
  ///
  /// In en, this message translates to:
  /// **'EXPORT ENCRYPTED BACKUP'**
  String get backupExportHeader;

  /// No description provided for @backupExportBtn.
  ///
  /// In en, this message translates to:
  /// **'Export & Share Encrypted Backup'**
  String get backupExportBtn;

  /// No description provided for @backupRestoreHeader.
  ///
  /// In en, this message translates to:
  /// **'RESTORE BACKUP (PIN LOCKED)'**
  String get backupRestoreHeader;

  /// No description provided for @backupSelectFileBtn.
  ///
  /// In en, this message translates to:
  /// **'Select .bbbak File & Restore'**
  String get backupSelectFileBtn;

  /// No description provided for @backupActionRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get backupActionRestore;

  /// No description provided for @aboutTitle.
  ///
  /// In en, this message translates to:
  /// **'About BillBench'**
  String get aboutTitle;

  /// No description provided for @aboutLicenseLabel.
  ///
  /// In en, this message translates to:
  /// **'License'**
  String get aboutLicenseLabel;

  /// No description provided for @aboutSourceRepoLabel.
  ///
  /// In en, this message translates to:
  /// **'Source Repository'**
  String get aboutSourceRepoLabel;

  /// No description provided for @aboutPrivacyTitle.
  ///
  /// In en, this message translates to:
  /// **'Privacy & DPDP Notice'**
  String get aboutPrivacyTitle;

  /// No description provided for @aboutComplianceTitle.
  ///
  /// In en, this message translates to:
  /// **'Payments, Labels & Open-Source Notice'**
  String get aboutComplianceTitle;

  /// No description provided for @navStockInTitle.
  ///
  /// In en, this message translates to:
  /// **'Stock In'**
  String get navStockInTitle;

  /// No description provided for @stockInScanBarcodeBtn.
  ///
  /// In en, this message translates to:
  /// **'Scan Barcode'**
  String get stockInScanBarcodeBtn;

  /// No description provided for @stockInSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search item name or scan barcode...'**
  String get stockInSearchHint;

  /// No description provided for @stockInQtyLabel.
  ///
  /// In en, this message translates to:
  /// **'Add Quantity ({unit})'**
  String stockInQtyLabel(String unit);

  /// No description provided for @stockInCostLabel.
  ///
  /// In en, this message translates to:
  /// **'Purchase Cost (₹)'**
  String get stockInCostLabel;

  /// No description provided for @stockInSupplierLabel.
  ///
  /// In en, this message translates to:
  /// **'Supplier (Optional)'**
  String get stockInSupplierLabel;

  /// No description provided for @stockInNoSupplier.
  ///
  /// In en, this message translates to:
  /// **'No Supplier / Walk-in Purchase'**
  String get stockInNoSupplier;

  /// No description provided for @stockInSelectSupplier.
  ///
  /// In en, this message translates to:
  /// **'Choose Supplier'**
  String get stockInSelectSupplier;

  /// No description provided for @stockInExpiryLabel.
  ///
  /// In en, this message translates to:
  /// **'Expiry Date (Optional, YYYY-MM-DD)'**
  String get stockInExpiryLabel;

  /// No description provided for @stockInPickDate.
  ///
  /// In en, this message translates to:
  /// **'Pick Date'**
  String get stockInPickDate;

  /// No description provided for @stockInSaveBtn.
  ///
  /// In en, this message translates to:
  /// **'SAVE STOCK-IN'**
  String get stockInSaveBtn;

  /// No description provided for @stockInUnknownBarcode.
  ///
  /// In en, this message translates to:
  /// **'No product found for barcode \"{barcode}\".'**
  String stockInUnknownBarcode(String barcode);

  /// No description provided for @stockInCreateProductBtn.
  ///
  /// In en, this message translates to:
  /// **'Create Product'**
  String get stockInCreateProductBtn;

  /// No description provided for @stockInSuccessMsg.
  ///
  /// In en, this message translates to:
  /// **'Added {qty} to {product}. New stock: {newStock}'**
  String stockInSuccessMsg(String qty, String product, String newStock);

  /// No description provided for @stockInRecentHeader.
  ///
  /// In en, this message translates to:
  /// **'Recent Stock-In Entries'**
  String get stockInRecentHeader;

  /// No description provided for @stockInNoRecent.
  ///
  /// In en, this message translates to:
  /// **'No stock-in purchases recorded yet.'**
  String get stockInNoRecent;

  /// No description provided for @supplierSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search suppliers by name or phone...'**
  String get supplierSearchHint;

  /// No description provided for @supplierAddNewBtn.
  ///
  /// In en, this message translates to:
  /// **'New Supplier'**
  String get supplierAddNewBtn;

  /// No description provided for @supplierNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Supplier Name'**
  String get supplierNameLabel;

  /// No description provided for @supplierPhoneLabel.
  ///
  /// In en, this message translates to:
  /// **'Phone (Optional)'**
  String get supplierPhoneLabel;

  /// No description provided for @supplierNotesLabel.
  ///
  /// In en, this message translates to:
  /// **'Notes (Optional)'**
  String get supplierNotesLabel;

  /// No description provided for @supplierSaveBtn.
  ///
  /// In en, this message translates to:
  /// **'Save Supplier'**
  String get supplierSaveBtn;

  /// No description provided for @navExpiryAlertsTitle.
  ///
  /// In en, this message translates to:
  /// **'Expiry Alerts'**
  String get navExpiryAlertsTitle;

  /// No description provided for @expiryBannerCount.
  ///
  /// In en, this message translates to:
  /// **'{count} batch(es) expired or expiring within 14 days'**
  String expiryBannerCount(int count);

  /// No description provided for @expiryReviewAction.
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get expiryReviewAction;

  /// No description provided for @expiryStatusExpired.
  ///
  /// In en, this message translates to:
  /// **'EXPIRED ({days}d ago)'**
  String expiryStatusExpired(int days);

  /// No description provided for @expiryStatusToday.
  ///
  /// In en, this message translates to:
  /// **'EXPIRES TODAY'**
  String get expiryStatusToday;

  /// No description provided for @expiryStatusSoon.
  ///
  /// In en, this message translates to:
  /// **'IN {days}D'**
  String expiryStatusSoon(int days);

  /// No description provided for @expiryWriteOffBtn.
  ///
  /// In en, this message translates to:
  /// **'Write Off Batch'**
  String get expiryWriteOffBtn;

  /// No description provided for @expiryWriteOffSuccess.
  ///
  /// In en, this message translates to:
  /// **'Wrote off {qty} of {product}.'**
  String expiryWriteOffSuccess(String qty, String product);

  /// No description provided for @expiryNoAlerts.
  ///
  /// In en, this message translates to:
  /// **'No expired or near-expiry batches within 14 days.'**
  String get expiryNoAlerts;

  /// No description provided for @reportsMarginTitle.
  ///
  /// In en, this message translates to:
  /// **'Estimated Gross Margin'**
  String get reportsMarginTitle;

  /// No description provided for @reportsMarginCoveredRevenue.
  ///
  /// In en, this message translates to:
  /// **'Costed Sales Revenue'**
  String get reportsMarginCoveredRevenue;

  /// No description provided for @reportsMarginCostTotal.
  ///
  /// In en, this message translates to:
  /// **'Estimated Cost'**
  String get reportsMarginCostTotal;

  /// No description provided for @reportsMarginMissingCostNotice.
  ///
  /// In en, this message translates to:
  /// **'{count} sold item(s) missing cost price — set cost in Stock-In.'**
  String reportsMarginMissingCostNotice(int count);

  /// No description provided for @navSuppliersTitle.
  ///
  /// In en, this message translates to:
  /// **'Suppliers & CSV'**
  String get navSuppliersTitle;

  /// No description provided for @suppliersCsvBtn.
  ///
  /// In en, this message translates to:
  /// **'CSV Import / Export'**
  String get suppliersCsvBtn;

  /// No description provided for @suppliersRestockListBtn.
  ///
  /// In en, this message translates to:
  /// **'Low-Stock List'**
  String get suppliersRestockListBtn;

  /// No description provided for @suppliersEmptyMsg.
  ///
  /// In en, this message translates to:
  /// **'No suppliers saved yet.'**
  String get suppliersEmptyMsg;

  /// No description provided for @csvExportBtn.
  ///
  /// In en, this message translates to:
  /// **'Export CSV'**
  String get csvExportBtn;

  /// No description provided for @csvImportBtn.
  ///
  /// In en, this message translates to:
  /// **'Import CSV'**
  String get csvImportBtn;

  /// No description provided for @csvExportCopiedMsg.
  ///
  /// In en, this message translates to:
  /// **'Catalog CSV exported and copied to clipboard.'**
  String get csvExportCopiedMsg;

  /// No description provided for @csvImportSuccessMsg.
  ///
  /// In en, this message translates to:
  /// **'Imported {count} product(s) cleanly.'**
  String csvImportSuccessMsg(int count);

  /// No description provided for @gstSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'GST / HSN Settings'**
  String get gstSettingsTitle;

  /// No description provided for @gstEnableToggle.
  ///
  /// In en, this message translates to:
  /// **'Enable GST & B2B Tax Mode'**
  String get gstEnableToggle;

  /// No description provided for @gstEnableSub.
  ///
  /// In en, this message translates to:
  /// **'Off by default for regular Kirana counters'**
  String get gstEnableSub;

  /// No description provided for @gstGstinLabel.
  ///
  /// In en, this message translates to:
  /// **'Shop GSTIN (Optional, 15 chars)'**
  String get gstGstinLabel;

  /// No description provided for @gstSupplyIntra.
  ///
  /// In en, this message translates to:
  /// **'Intra-State (CGST + SGST)'**
  String get gstSupplyIntra;

  /// No description provided for @gstSupplyInter.
  ///
  /// In en, this message translates to:
  /// **'Inter-State (IGST)'**
  String get gstSupplyInter;

  /// No description provided for @gstInclusiveLabel.
  ///
  /// In en, this message translates to:
  /// **'MRP Tax-Inclusive Prices'**
  String get gstInclusiveLabel;

  /// No description provided for @gstProductSlabsHeader.
  ///
  /// In en, this message translates to:
  /// **'Product HSN & GST Slabs'**
  String get gstProductSlabsHeader;

  /// No description provided for @gstHsnCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'HSN Code'**
  String get gstHsnCodeLabel;

  /// No description provided for @gstSaveBtn.
  ///
  /// In en, this message translates to:
  /// **'SAVE GST SETTINGS'**
  String get gstSaveBtn;

  /// No description provided for @gstSettingsSavedMsg.
  ///
  /// In en, this message translates to:
  /// **'GST settings saved.'**
  String get gstSettingsSavedMsg;

  /// No description provided for @gstrSummaryTitle.
  ///
  /// In en, this message translates to:
  /// **'HSN GST Summary'**
  String get gstrSummaryTitle;

  /// No description provided for @gstrDisabledMsg.
  ///
  /// In en, this message translates to:
  /// **'GST mode is off. Enable it in GST Settings to generate HSN outward tax summaries.'**
  String get gstrDisabledMsg;

  /// No description provided for @reminderTitle.
  ///
  /// In en, this message translates to:
  /// **'Payment Reminder'**
  String get reminderTitle;

  /// No description provided for @reminderSendBtn.
  ///
  /// In en, this message translates to:
  /// **'Send Reminder'**
  String get reminderSendBtn;

  /// No description provided for @reminderWhatsAppBtn.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp'**
  String get reminderWhatsAppBtn;

  /// No description provided for @reminderSmsBtn.
  ///
  /// In en, this message translates to:
  /// **'SMS'**
  String get reminderSmsBtn;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'hi'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'hi':
      return AppLocalizationsHi();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
