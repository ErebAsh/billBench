// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Hindi (`hi`).
class AppLocalizationsHi extends AppLocalizations {
  AppLocalizationsHi([String locale = 'hi']) : super(locale);

  @override
  String get appTitle => 'बिलबेंच';

  @override
  String get homeSectionTitle => 'होम';

  @override
  String get homeTodaySale => 'आज की बिक्री';

  @override
  String get homeTotalDue => 'कुल बकाया';

  @override
  String get homeLowStock => 'कम स्टॉक';

  @override
  String get homeNewBill => 'नया बिल शुरू करें';

  @override
  String get homeNewBillSub => 'स्कैन या आवाज़ से तेज़ बिलिंग';

  @override
  String get homeLabels => 'लेबल';

  @override
  String get homeLabelsSub => 'तौल और प्रिंट';

  @override
  String get homeKhata => 'खाता';

  @override
  String get homeKhataSub => 'पिन लॉक';

  @override
  String get homeProducts => 'उत्पाद';

  @override
  String get homeProductsSub => 'सूची / स्टॉक';

  @override
  String get homeReportsTooltip => 'रिपोर्ट्स';

  @override
  String get homeSettingsTooltip => 'सेटिंग्स';

  @override
  String homeBackupOverdue(int days) {
    return 'बैकअप बाकी ($days दिन)';
  }

  @override
  String get homeBackupNow => 'बैकअप लें';

  @override
  String get pinEnterTitle => 'दुकानदार पिन दर्ज करें';

  @override
  String pinRequiredToOpen(String destination) {
    return 'खोलने के लिए पिन ज़रूरी: $destination';
  }

  @override
  String get pinWrong => 'गलत पिन। कृपया फिर से प्रयास करें।';

  @override
  String pinWaitSeconds(int seconds) {
    return 'गलत पिन। $seconds सेकंड बाद प्रयास करें।';
  }

  @override
  String pinLockedOutSeconds(int seconds) {
    return 'कई गलत प्रयास। $seconds सेकंड बाद फिर प्रयास करें।';
  }

  @override
  String get actionCancel => 'रद्द करें';

  @override
  String get actionUnlock => 'अनलॉक करें';

  @override
  String get actionSave => 'सहेजें';

  @override
  String get actionRetry => 'पुनः प्रयास';

  @override
  String get actionClose => 'बंद करें';

  @override
  String get actionShare => 'शेयर करें';

  @override
  String get setupAppBarTitle => 'बिलबेंच सेटअप';

  @override
  String get setupHeading => 'दुकान सेटअप';

  @override
  String get setupSubheading =>
      'अपनी दुकान का नाम, यूपीआई आईडी और मालिक पिन सेट करें।';

  @override
  String get setupSaveButton => 'सहेजें और दुकान खोलें';

  @override
  String get navProductsTitle => 'उत्पाद';

  @override
  String get navLowStockAlertsTitle => 'कम स्टॉक अलर्ट';

  @override
  String get navLabelMakerTitle => 'वज़न लेबल मेकर';

  @override
  String get navNewBillTitle => 'नया बिल';

  @override
  String get navCheckoutTitle => 'चेकआउट';

  @override
  String get navKhataTitle => 'खाता (उधार बही)';

  @override
  String get navAddCustomerBtn => '+ ग्राहक';

  @override
  String get navTotalReceivables => 'कुल दुकान बकाया';

  @override
  String get reportsTitle => 'बिक्री रिपोर्ट्स';

  @override
  String get reportsDailyClosingBtn => 'दैनिक क्लोजिंग';

  @override
  String get reportsPresetToday => 'आज';

  @override
  String get reportsPresetYesterday => 'कल';

  @override
  String get reportsPreset7D => '7 दिन';

  @override
  String get reportsPresetCustom => 'तारीख चुनें';

  @override
  String get reportsNetFinalizedSales => 'कुल पक्की बिक्री';

  @override
  String get reportsByTenderMethod => 'भुगतान के अनुसार';

  @override
  String get reportsTenderCash => 'नकद';

  @override
  String get reportsTenderUpi => 'यूपीआई';

  @override
  String get reportsTenderKhata => 'खाता (उधार)';

  @override
  String get reportsTopItemsSold => 'सबसे ज़्यादा बिके उत्पाद';

  @override
  String get reportsNoFinalizedSales => 'इस अवधि में कोई पक्का बिल नहीं है।';

  @override
  String get reportsBillsInPeriod => 'इस अवधि के बिल';

  @override
  String get reportsNoBillsRecorded => 'इस अवधि में कोई बिल दर्ज नहीं है।';

  @override
  String get reportsStatusCancelled => 'रद्द';

  @override
  String get closingOpeningCash => 'शुरुआती नकद (₹)';

  @override
  String get closingCashSalesReceived => '+ नकद बिक्री प्राप्त';

  @override
  String get closingCashKhataRepayments => '+ नकद खाता वसूली';

  @override
  String get closingCashPaidOut => 'नकद खर्च / निकासी (₹)';

  @override
  String get closingExpectedCash => 'गल्ले में अपेक्षित नकद';

  @override
  String get closingCountedCash => 'गिनती किया गया नकद (₹)';

  @override
  String get closingVariance => 'अंतर';

  @override
  String get closingSaveButton => 'दैनिक क्लोजिंग सहेजें';

  @override
  String get settingsTitle => 'सेटिंग्स';

  @override
  String get settingsSectionShopSecurity => 'दुकान और सुरक्षा';

  @override
  String get settingsEditShopProfile => 'दुकान प्रोफ़ाइल और यूपीआई बदलें';

  @override
  String get settingsChangePin => 'दुकानदार पिन बदलें';

  @override
  String get settingsLanguage => 'भाषा';

  @override
  String get settingsLangEn => 'English';

  @override
  String get settingsLangHi => 'हिन्दी';

  @override
  String get settingsSectionCounterAccess => 'काउंटर और सुविधा';

  @override
  String get settingsIconMode => 'आइकन मोड (चित्र बिलिंग)';

  @override
  String get settingsIconModeSub => 'बड़े चित्र वाले उत्पाद बटन';

  @override
  String get settingsTts => 'बोलकर बिल गिनती (TTS)';

  @override
  String get settingsTtsSub => 'जुड़े आइटम और कुल राशि बोलकर सुनाएं';

  @override
  String get settingsVoiceStatus => 'ऑफ़लाइन आवाज़ इंजन स्थिति';

  @override
  String get settingsVoiceReady => 'तैयार';

  @override
  String get settingsVoiceOsFallback => 'फोन सेवा सक्रिय';

  @override
  String get settingsSectionHardwareData => 'हार्डवेयर और डेटा';

  @override
  String get settingsPrinterSetup => 'प्रिंटर सेटअप (A4 / BT 50x25)';

  @override
  String get settingsEncryptedBackup => 'एन्क्रिप्टेड बैकअप और रिस्टोर (पिन)';

  @override
  String get settingsLastBackupNever => 'आखिरी बैकअप: कभी नहीं';

  @override
  String get settingsSectionLegalPrivacy => 'नियम और गोपनीयता';

  @override
  String get settingsAboutBillBench => 'बिलबेंच और गोपनीयता जानकारी';

  @override
  String get backupTitle => 'बैकअप और रिस्टोर';

  @override
  String get backupExportHeader => 'एन्क्रिप्टेड बैकअप एक्सपोर्ट';

  @override
  String get backupExportBtn => 'एन्क्रिप्टेड बैकअप बनाएं और शेयर करें';

  @override
  String get backupRestoreHeader => 'बैकअप रिस्टोर (पिन लॉक)';

  @override
  String get backupSelectFileBtn => '.bbbak फ़ाइल चुनें और रिस्टोर करें';

  @override
  String get backupActionRestore => 'रिस्टोर';

  @override
  String get aboutTitle => 'बिलबेंच के बारे में';

  @override
  String get aboutLicenseLabel => 'लाइसेंस';

  @override
  String get aboutSourceRepoLabel => 'सोर्स कोड रिपॉज़िटरी';

  @override
  String get aboutPrivacyTitle => 'गोपनीयता और डीपीडीपी सूचना';

  @override
  String get aboutComplianceTitle => 'भुगतान, लेबल और ओपन-सोर्स सूचना';

  @override
  String get navStockInTitle => 'स्टॉक इन';

  @override
  String get stockInScanBarcodeBtn => 'बारकोड स्कैन करें';

  @override
  String get stockInSearchHint => 'सामान का नाम खोजें या बारकोड स्कैन करें...';

  @override
  String stockInQtyLabel(String unit) {
    return 'मात्रा जोड़ें ($unit)';
  }

  @override
  String get stockInCostLabel => 'खरीद मूल्य (₹)';

  @override
  String get stockInSupplierLabel => 'सप्लायर (वैकल्पिक)';

  @override
  String get stockInNoSupplier => 'बिना सप्लायर / सीधा खरीद';

  @override
  String get stockInSelectSupplier => 'सप्लायर चुनें';

  @override
  String get stockInExpiryLabel => 'एक्सपायरी तारीख (वैकल्पिक, YYYY-MM-DD)';

  @override
  String get stockInPickDate => 'तारीख चुनें';

  @override
  String get stockInSaveBtn => 'स्टॉक इन सहेजें';

  @override
  String stockInUnknownBarcode(String barcode) {
    return 'बारकोड \"$barcode\" का कोई उत्पाद नहीं मिला।';
  }

  @override
  String get stockInCreateProductBtn => 'नया उत्पाद बनाएं';

  @override
  String stockInSuccessMsg(String qty, String product, String newStock) {
    return '$product में $qty जोड़ा गया। नया स्टॉक: $newStock';
  }

  @override
  String get stockInRecentHeader => 'हालिया स्टॉक-इन एंट्रीज़';

  @override
  String get stockInNoRecent => 'अभी तक कोई स्टॉक-इन दर्ज नहीं है।';

  @override
  String get supplierSearchHint => 'सप्लायर का नाम या नंबर खोजें...';

  @override
  String get supplierAddNewBtn => 'नया सप्लायर';

  @override
  String get supplierNameLabel => 'सप्लायर का नाम';

  @override
  String get supplierPhoneLabel => 'फ़ोन नंबर (वैकल्पिक)';

  @override
  String get supplierNotesLabel => 'नोट्स (वैकल्पिक)';

  @override
  String get supplierSaveBtn => 'सप्लायर सहेजें';

  @override
  String get navExpiryAlertsTitle => 'एक्सपायरी अलर्ट';

  @override
  String expiryBannerCount(int count) {
    return '$count बैच एक्सपायर हो चुके हैं या 14 दिन में होंगे';
  }

  @override
  String get expiryReviewAction => 'देखें';

  @override
  String expiryStatusExpired(int days) {
    return 'एक्सपायर ($days दिन पहले)';
  }

  @override
  String get expiryStatusToday => 'आज एक्सपायर';

  @override
  String expiryStatusSoon(int days) {
    return '$days दिन शेष';
  }

  @override
  String get expiryWriteOffBtn => 'बैच राइट-ऑफ करें';

  @override
  String expiryWriteOffSuccess(String qty, String product) {
    return '$product का $qty स्टॉक राइट-ऑफ किया गया।';
  }

  @override
  String get expiryNoAlerts => 'अगले 14 दिनों में कोई एक्सपायरी बैच नहीं है।';

  @override
  String get reportsMarginTitle => 'अनुमानित सकल लाभ (मार्जिन)';

  @override
  String get reportsMarginCoveredRevenue => 'लागत वाले आइटम की बिक्री';

  @override
  String get reportsMarginCostTotal => 'अनुमानित खरीद लागत';

  @override
  String reportsMarginMissingCostNotice(int count) {
    return '$count बिके आइटम का खरीद मूल्य दर्ज नहीं है — स्टॉक-इन में जोड़ें।';
  }

  @override
  String get navSuppliersTitle => 'सप्लायर और CSV';

  @override
  String get suppliersCsvBtn => 'CSV इम्पोर्ट / एक्सपोर्ट';

  @override
  String get suppliersRestockListBtn => 'कम स्टॉक सूची';

  @override
  String get suppliersEmptyMsg => 'अभी तक कोई सप्लायर दर्ज नहीं है।';

  @override
  String get csvExportBtn => 'CSV एक्सपोर्ट';

  @override
  String get csvImportBtn => 'CSV इम्पोर्ट';

  @override
  String get csvExportCopiedMsg => 'कैटलॉग CSV कॉपी किया गया।';

  @override
  String csvImportSuccessMsg(int count) {
    return '$count उत्पाद सफलतापूर्वक इम्पोर्ट हुए।';
  }

  @override
  String get gstSettingsTitle => 'GST / HSN सेटिंग्स';

  @override
  String get gstEnableToggle => 'GST और B2B टैक्स मोड चालू करें';

  @override
  String get gstEnableSub => 'सामान्य किराना काउंटर के लिए डिफ़ॉल्ट रूप से बंद';

  @override
  String get gstGstinLabel => 'दुकान GSTIN (वैकल्पिक, 15 अक्षर)';

  @override
  String get gstSupplyIntra => 'राज्य के भीतर (CGST + SGST)';

  @override
  String get gstSupplyInter => 'अन्य राज्य (IGST)';

  @override
  String get gstInclusiveLabel => 'MRP टैक्स-सहित मूल्य';

  @override
  String get gstProductSlabsHeader => 'उत्पाद HSN और GST स्लैब';

  @override
  String get gstHsnCodeLabel => 'HSN कोड';

  @override
  String get gstSaveBtn => 'GST सेटिंग्स सहेजें';

  @override
  String get gstSettingsSavedMsg => 'GST सेटिंग्स सहेजी गईं।';

  @override
  String get gstrSummaryTitle => 'HSN GST सारांश';

  @override
  String get gstrDisabledMsg =>
      'GST मोड बंद है। HSN सारांश देखने के लिए GST सेटिंग्स में चालू करें।';

  @override
  String get reminderTitle => 'बकाया भुगतान रिमाइंडर';

  @override
  String get reminderSendBtn => 'रिमाइंडर भेजें';

  @override
  String get reminderWhatsAppBtn => 'व्हाट्सएप';

  @override
  String get reminderSmsBtn => 'SMS';
}
