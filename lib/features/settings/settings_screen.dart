// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/accessibility_semantics.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/dashboard_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/display/customer_mirror_screen.dart';
import 'package:billbench/features/settings/counter_mode_store.dart';
import 'package:billbench/features/settings/offline_voice_models_screen.dart';
import 'package:billbench/domain/voice/noise_floor_calibrator.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/voice/sherpa_model_manager.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:billbench/services/voice/tts_config_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Settings categories mirroring the Forest Green + Sage hub design.
enum _SettingsCategory {
  shopSecurity,
  billingAccessibility,
  voiceRecognition,
  hardwareDevices,
  syncCounters,
}

/// Unified Settings hub covering shop profile, PIN, language, accessibility,
/// voice models, printer setup, sync, encrypted backups, and legal notices
/// (`ADR-012`, Screen 12).
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openCategory(_SettingsCategory category) {
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext _) =>
              _SettingsCategoryScreen(category: category),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final shop = ref.watch(shopProfileProvider).asData?.value;
    final lastBackupAt = ref.watch(lastBackupAtProvider);
    final backupSubtitle = lastBackupAt == null
        ? l10n.settingsLastBackupNever
        : 'Last backup: ${AppDates.formatDisplayDate(lastBackupAt.toLocal())}';
    final trimmedQuery = _query.trim().toLowerCase();

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: <Widget>[
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 220,
            child: IgnorePointer(
              child: CustomPaint(painter: _SettingsHeaderWavePainter()),
            ),
          ),
          SafeArea(
            child: Column(
              children: <Widget>[
                _SettingsTopBar(title: l10n.settingsTitle),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      AppTokens.screenMargin,
                      AppTokens.spaceSm,
                      AppTokens.screenMargin,
                      AppTokens.spaceXl,
                    ),
                    children: <Widget>[
                      // Store Identity Card
                      if (shop != null && trimmedQuery.isEmpty) ...<Widget>[
                        _ShopIdentityCard(
                          shop: shop,
                          onTap: () =>
                              _openCategory(_SettingsCategory.shopSecurity),
                        ),
                        const SizedBox(height: AppTokens.spaceMd),
                      ],
                      // Live Settings Search Bar
                      _SettingsSearchField(
                        controller: _searchCtrl,
                        query: _query,
                        onChanged: (String value) =>
                            setState(() => _query = value),
                        onClear: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      ),
                      const SizedBox(height: AppTokens.spaceMd + 2),
                      if (trimmedQuery.isNotEmpty)
                        _SettingsSearchResults(query: trimmedQuery)
                      else ...<Widget>[
                        _CategoryHubCard(
                          key: const ValueKey<String>(
                            'settings_cat_shop_security',
                          ),
                          icon: Icons.storefront_outlined,
                          title: l10n.settingsSectionShopSecurity ==
                                  'SHOP & SECURITY'
                              ? 'Shop & Security'
                              : l10n.settingsSectionShopSecurity,
                          subtitle: 'Profile, UPI, PIN, language & staff',
                          onTap: () =>
                              _openCategory(_SettingsCategory.shopSecurity),
                        ),
                        const SizedBox(height: AppTokens.spaceSm + 2),
                        _CategoryHubCard(
                          key: const ValueKey<String>(
                            'settings_cat_billing_access',
                          ),
                          icon: Icons.sensors_rounded,
                          title: 'Billing & Accessibility',
                          subtitle:
                              'Billing view, TTS, high-contrast, GST & loyalty',
                          onTap: () => _openCategory(
                            _SettingsCategory.billingAccessibility,
                          ),
                        ),
                        const SizedBox(height: AppTokens.spaceSm + 2),
                        _CategoryHubCard(
                          key: const ValueKey<String>('settings_cat_voice'),
                          icon: Icons.mic_none_rounded,
                          title: 'Voice & Recognition',
                          subtitle: 'Offline model, calibration, vocabulary',
                          onTap: () =>
                              _openCategory(_SettingsCategory.voiceRecognition),
                        ),
                        const SizedBox(height: AppTokens.spaceSm + 2),
                        _CategoryHubCard(
                          key: const ValueKey<String>('settings_cat_hardware'),
                          icon: Icons.print_outlined,
                          title: 'Hardware & Devices',
                          subtitle: 'Printer, diagnostics, display',
                          onTap: () =>
                              _openCategory(_SettingsCategory.hardwareDevices),
                        ),
                        const SizedBox(height: AppTokens.spaceSm + 2),
                        _CategoryHubCard(
                          key: const ValueKey<String>('settings_cat_sync'),
                          icon: Icons.sync_alt_rounded,
                          title: 'Sync & Counters',
                          subtitle: 'Multi-counter, pairing, conflicts',
                          onTap: () =>
                              _openCategory(_SettingsCategory.syncCounters),
                        ),
                        const SizedBox(height: AppTokens.spaceSm + 2),
                        _CategoryHubCard(
                          key: const ValueKey<String>('settings_backup_tile'),
                          icon: Icons.storage_outlined,
                          title: 'Data & Backup',
                          subtitle: backupSubtitle,
                          onTap: () =>
                              unawaited(AppRouter.goToBackupRestore(context)),
                        ),
                        const SizedBox(height: AppTokens.spaceSm + 2),
                        _CategoryHubCard(
                          key: const ValueKey<String>('settings_about_tile'),
                          icon: Icons.verified_user_outlined,
                          title: 'Legal & Privacy',
                          subtitle: 'About, privacy & terms',
                          onTap: () => unawaited(AppRouter.goToAbout(context)),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared actions backing both category sub-pages and live search results.
Future<void> _openEditShopDialog(
  BuildContext context,
  WidgetRef ref,
  ShopProfile shop,
) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTokens.spaceXl),
      ),
    ),
    builder: (BuildContext _) => _EditShopProfileDialog(
      shop: shop,
      onSave: ({
        required String name,
        String? phone,
        String? address,
        String? upiId,
      }) async {
        await ref.read(shopRepositoryProvider).updateShop(
              name: name,
              language: shop.language,
              phone: phone,
              address: address,
              upiId: upiId,
            );
      },
    ),
  );
  if (saved == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Shop profile updated.')),
    );
  }
}

Future<void> _openChangePinDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final changed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTokens.spaceXl),
      ),
    ),
    builder: (BuildContext _) => _ChangePinDialog(
      onSubmit: ({
        required String currentPin,
        required String newPin,
      }) {
        return ref.read(shopRepositoryProvider).changePin(
              currentPin: currentPin,
              newPin: newPin,
            );
      },
    ),
  );
  if (changed == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Shopkeeper PIN changed cleanly.')),
    );
  }
}

Future<void> _changeLanguage(
  BuildContext context,
  WidgetRef ref,
  ShopProfile? shop,
  String language,
) async {
  if (shop == null || shop.language == language) return;
  try {
    await ref.read(shopRepositoryProvider).updateShop(
          name: shop.name,
          language: language,
          phone: shop.phone,
          address: shop.address,
          upiId: shop.upiId,
        );
    ref.read(appLocaleOverrideProvider.notifier).setLanguageCode(language);
    if (context.mounted) {
      final label = language == 'hi' ? 'हिन्दी (Hindi)' : 'English';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Language switched to $label.')),
      );
    }
  } on AppFailure catch (err) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      );
    }
  }
}

class _SettingsCategoryScreen extends ConsumerWidget {
  const _SettingsCategoryScreen({required this.category});

  final _SettingsCategory category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final shop = ref.watch(shopProfileProvider).asData?.value;
    final ttsConfig = ref.watch(ttsSettingsProvider);
    final iconModeEnabled = ref.watch(iconModeEnabledProvider);
    final accessibilityConfig = ref.watch(accessibilityModeProvider);
    final speechService = ref.watch(speechRecognizerServiceProvider);
    final modelManagerState = ref.watch(sherpaModelStateProvider);
    final calibratedNoise = ref.watch(calibratedVadThresholdsProvider);

    final activeLang = shop?.language ?? 'en';
    final localizedVoiceStatus = modelManagerState.isUsingOfflineSherpa
        ? modelManagerState.statusBadgeLabel
        : (speechService.isOnlineFallbackActive
            ? l10n.settingsVoiceOsFallback
            : l10n.settingsVoiceReady);
    final offlineModelsSubtitle =
        '${modelManagerState.statusBadgeLabel} • ${formatModelBytes(modelManagerState.totalStorageBytes)}';
    final micDiagnosticsSubtitle = calibratedNoise == null
        ? 'Measure 3s shop fan/traffic noise & live SNR meter'
        : '${calibratedNoise.profile.label} • ${calibratedNoise.recommendedSpeechRmsThreshold.toStringAsFixed(3)} RMS';

    final (String title, Widget hero, List<Widget> rows) = switch (category) {
      _SettingsCategory.shopSecurity => (
          l10n.settingsSectionShopSecurity == 'SHOP & SECURITY'
              ? 'Shop & Security'
              : l10n.settingsSectionShopSecurity,
          const _ShopSecurityHeroBanner(),
          <Widget>[
            _StandaloneSettingCard(
              child: _SettingsIconTile(
                tileKey: const ValueKey<String>('settings_edit_shop_tile'),
                icon: Icons.storefront_outlined,
                title: l10n.settingsEditShopProfile,
                subtitle: shop == null
                    ? 'Configure shop details'
                    : '${shop.name}${shop.upiId != null ? ' • ${shop.upiId}' : ''}',
                onTap: shop == null
                    ? null
                    : () => unawaited(_openEditShopDialog(context, ref, shop)),
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm + 2),
            _StandaloneSettingCard(
              child: _SettingsCustomIconTile(
                tileKey: const ValueKey<String>('settings_change_pin_tile'),
                iconWidget: const _Badge123Icon(),
                title: l10n.settingsChangePin,
                subtitle: 'Change 4–6 digit shopkeeper PIN',
                onTap: shop == null
                    ? null
                    : () => unawaited(_openChangePinDialog(context, ref)),
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm + 2),
            _StandaloneSettingCard(
              child: _SettingsIconTile(
                tileKey: const ValueKey<String>('settings_staff_tile'),
                icon: Icons.badge_outlined,
                title: 'Staff & Roles (RBAC)',
                subtitle: 'Cashier PINs, discount caps & permissions',
                onTap: () => unawaited(AppRouter.goToStaffManagement(context)),
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm + 2),
            _StandaloneSettingCard(
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.spaceMd + 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          width: 44,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE5EDD9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            'अA',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppTokens.spaceMd),
                        Expanded(
                          child: Text(
                            l10n.settingsLanguage,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.spaceMd),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<String>(
                        key: const ValueKey<String>('settings_language_toggle'),
                        style: SegmentedButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          selectedBackgroundColor: AppColors.primary,
                          selectedForegroundColor: AppColors.textOnAccent,
                          backgroundColor: AppColors.surface,
                          foregroundColor: AppColors.primary,
                          side: const BorderSide(color: AppColors.border),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppTokens.radiusMd),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        segments: <ButtonSegment<String>>[
                          ButtonSegment<String>(
                            value: 'en',
                            label: Text(l10n.settingsLangEn),
                          ),
                          ButtonSegment<String>(
                            value: 'hi',
                            label: Text(l10n.settingsLangHi),
                          ),
                        ],
                        selected: <String>{activeLang},
                        onSelectionChanged: shop == null
                            ? null
                            : (Set<String> selection) {
                                if (selection.isEmpty) return;
                                unawaited(
                                  _changeLanguage(
                                    context,
                                    ref,
                                    shop,
                                    selection.first,
                                  ),
                                );
                              },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      _SettingsCategory.billingAccessibility => (
          'Billing & Accessibility',
          const _BillingHeroIllustration(),
          <Widget>[
            _SettingsSwitchTile(
              tileKey: const ValueKey<String>('settings_icon_mode_switch'),
              icon: Icons.grid_view_rounded,
              title: l10n.settingsIconMode,
              subtitle: l10n.settingsIconModeSub,
              value: iconModeEnabled,
              onChanged: (bool value) => unawaited(
                ref.read(iconModeEnabledProvider.notifier).setEnabled(value),
              ),
            ),
            const Divider(height: 1),
            _SettingsSwitchTile(
              tileKey: const ValueKey<String>('settings_tts_switch'),
              icon: Icons.volume_up_outlined,
              title: l10n.settingsTts,
              subtitle: l10n.settingsTtsSub,
              value: ttsConfig.enabled,
              onChanged: (bool value) => unawaited(
                ref.read(ttsSettingsProvider.notifier).setEnabled(value),
              ),
            ),
            const Divider(height: 1),
            _SettingsSwitchTile(
              tileKey: const ValueKey<String>(
                'settings_high_contrast_aaa_switch',
              ),
              icon: Icons.contrast_outlined,
              title: 'High-Contrast AAA Mode (7:1)',
              subtitle:
                  '7:1 daylight text contrast, crisp borders & clear focus rings',
              value: accessibilityConfig.highContrastAaaEnabled,
              onChanged: (bool value) => unawaited(
                ref
                    .read(accessibilityModeProvider.notifier)
                    .setHighContrastAaa(value),
              ),
            ),
            const Divider(height: 1),
            _SettingsSwitchTile(
              tileKey: const ValueKey<String>('settings_screen_reader_switch'),
              icon: Icons.accessibility_new_outlined,
              title: 'TalkBack Focus & Screen-Reader Mode',
              subtitle: 'Ordered focus traversal & spoken currency readouts',
              value: accessibilityConfig.screenReaderModeEnabled,
              onChanged: (bool value) => unawaited(
                ref
                    .read(accessibilityModeProvider.notifier)
                    .setScreenReaderMode(value),
              ),
            ),
            const Divider(height: 1),
            _SettingsIconTile(
              tileKey: const ValueKey<String>('settings_gst_tile'),
              icon: Icons.receipt_long_outlined,
              title: l10n.gstSettingsTitle,
              subtitle: 'Optional tax slabs & HSN codes',
              onTap: () => unawaited(AppRouter.goToGstSettings(context)),
            ),
            const Divider(height: 1),
            _SettingsIconTile(
              tileKey: const ValueKey<String>('settings_loyalty_tile'),
              icon: Icons.card_giftcard_outlined,
              title: 'Loyalty Points & Store Credit',
              subtitle: 'Points rate, redemption cap & expiry rules',
              onTap: () => unawaited(AppRouter.goToLoyaltySettings(context)),
            ),
          ],
        ),
      _SettingsCategory.voiceRecognition => (
          'Voice & Recognition',
          const _VoiceHeroBanner(),
          <Widget>[
            _SettingsIconTile(
              tileKey: const ValueKey<String>('settings_offline_voice_models_tile'),
              icon: Icons.download_rounded,
              title: 'Offline Voice Models (Sherpa-ONNX)',
              subtitle: offlineModelsSubtitle,
              onTap: () => unawaited(AppRouter.goToOfflineVoiceModels(context)),
            ),
            const Divider(height: 1),
            _SettingsIconTile(
              tileKey: const ValueKey<String>('settings_voice_diagnostics_tile'),
              icon: Icons.graphic_eq_rounded,
              title: 'Mic & Noise Floor Calibration',
              subtitle: micDiagnosticsSubtitle,
              onTap: () => unawaited(AppRouter.goToVoiceDiagnostics(context)),
            ),
            const Divider(height: 1),
            _SettingsIconTile(
              tileKey: const ValueKey<String>('settings_voice_vocabulary_tile'),
              icon: Icons.record_voice_over_outlined,
              title: 'Voice Training & Store Vocabulary',
              subtitle:
                  'Test top 20 product nicknames & live recognition confidence',
              onTap: () => unawaited(AppRouter.goToVoiceVocabulary(context)),
            ),
            const Divider(height: 1),
            Padding(
              key: const ValueKey<String>('settings_voice_status_tile'),
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.spaceMd + 2,
                vertical: AppTokens.spaceMd,
              ),
              child: Row(
                children: <Widget>[
                  const _SettingsIconBox(icon: Icons.mic_none_rounded),
                  const SizedBox(width: AppTokens.spaceMd),
                  Expanded(
                    child: Text(
                      l10n.settingsVoiceStatus,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppTokens.spaceSm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.spaceSm + 2,
                      vertical: AppTokens.spaceXs + 1,
                    ),
                    decoration: BoxDecoration(
                      color: speechService.isOnlineFallbackActive
                          ? AppColors.warningSoft
                          : AppColors.cream,
                      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                      border: Border.all(
                        color: speechService.isOnlineFallbackActive
                            ? AppColors.warningBorder
                            : AppColors.primaryBorder,
                      ),
                    ),
                    child: Text(
                      localizedVoiceStatus,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: speechService.isOnlineFallbackActive
                            ? AppColors.warning
                            : AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      _SettingsCategory.hardwareDevices => (
          'Hardware & Devices',
          const _CategoryBannerCard(
            title: 'Hardware & Devices',
            subtitle: 'Configure printers, weighing scales & secondary screens.',
            icon: Icons.print_rounded,
          ),
          <Widget>[
            _SettingsIconTile(
              tileKey: const ValueKey<String>('settings_printer_tile'),
              icon: Icons.print_outlined,
              title: l10n.settingsPrinterSetup,
              subtitle: 'Bluetooth thermal & A4 sticker printing',
              onTap: () => unawaited(AppRouter.goToPrinterSettings(context)),
            ),
            const Divider(height: 1),
            _SettingsIconTile(
              tileKey: const ValueKey<String>(
                'settings_hardware_diagnostics_tile',
              ),
              icon: Icons.build_circle_outlined,
              title: 'Hardware Diagnostics & Simulator',
              subtitle: 'Scale, thermal print, cash drawer & pole display',
              onTap: () =>
                  unawaited(AppRouter.goToHardwareDiagnostics(context)),
            ),
            const Divider(height: 1),
            _SettingsIconTile(
              tileKey: const ValueKey<String>('settings_customer_mirror_tile'),
              icon: Icons.cast_connected_outlined,
              title: 'Customer Mirror Display (LAN)',
              subtitle: 'Host QR pairing or open secondary display',
              onTap: () => unawaited(showCustomerDisplayHostSheet(context)),
            ),
          ],
        ),
      _SettingsCategory.syncCounters => (
          'Sync & Counters',
          const _CategoryBannerCard(
            title: 'Sync & Counters',
            subtitle: 'Connect multiple shop counters and resolve conflicts.',
            icon: Icons.sync_alt_rounded,
          ),
          <Widget>[
            _SettingsIconTile(
              tileKey: const ValueKey<String>('settings_sync_status_tile'),
              icon: Icons.sync_alt_outlined,
              title: 'Multi-Counter Sync & Mesh',
              subtitle: 'Connected counters, outbox queue & backpressure',
              onTap: () => unawaited(AppRouter.goToSyncStatus(context)),
            ),
            const Divider(height: 1),
            _SettingsIconTile(
              tileKey: const ValueKey<String>('settings_pair_counter_tile'),
              icon: Icons.qr_code_2_outlined,
              title: 'Pair New Counter (Snapshot)',
              subtitle: 'QR pairing & full SQLCipher DB catch-up',
              onTap: () => unawaited(AppRouter.goToPairCounter(context)),
            ),
            const Divider(height: 1),
            _SettingsIconTile(
              tileKey: const ValueKey<String>(
                'settings_conflict_resolution_tile',
              ),
              icon: Icons.compare_arrows_outlined,
              title: 'Sync Conflict Resolution',
              subtitle: 'Review concurrent price & credit limit edits',
              onTap: () => unawaited(AppRouter.goToConflictResolution(context)),
            ),
          ],
        ),
    };

    final isSeparateCards = category == _SettingsCategory.shopSecurity;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: <Widget>[
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 200,
            child: IgnorePointer(
              child: CustomPaint(painter: _SettingsHeaderWavePainter()),
            ),
          ),
          if (isSeparateCards)
            const Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              height: 110,
              child: IgnorePointer(
                child: CustomPaint(painter: _SettingsBottomWavePainter()),
              ),
            ),
          SafeArea(
            child: Column(
              children: <Widget>[
                _SettingsTopBar(title: title),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      AppTokens.screenMargin,
                      AppTokens.spaceXs,
                      AppTokens.screenMargin,
                      AppTokens.spaceXl,
                    ),
                    children: <Widget>[
                      hero,
                      const SizedBox(height: AppTokens.spaceMd + 2),
                      if (isSeparateCards)
                        ...rows
                      else
                        Material(
                          color: AppColors.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppTokens.radiusLg),
                            side:
                                const BorderSide(color: AppColors.borderSubtle),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(children: rows),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSearchResults extends ConsumerWidget {
  const _SettingsSearchResults({required this.query});

  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final shop = ref.watch(shopProfileProvider).asData?.value;
    final iconModeEnabled = ref.watch(iconModeEnabledProvider);
    final ttsConfig = ref.watch(ttsSettingsProvider);
    final a11y = ref.watch(accessibilityModeProvider);
    final lastBackupAt = ref.watch(lastBackupAtProvider);
    final modelState = ref.watch(sherpaModelStateProvider);

    final items = <({String searchText, Widget widget})>[
      (
        searchText: 'shop profile name upi address edit phone store',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_edit_shop_tile'),
          icon: Icons.storefront_outlined,
          title: l10n.settingsEditShopProfile,
          subtitle: shop?.name ?? 'Configure shop details',
          onTap: shop == null
              ? null
              : () => unawaited(_openEditShopDialog(context, ref, shop)),
        ),
      ),
      (
        searchText: 'pin security change password lock',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_change_pin_tile'),
          icon: Icons.pin_outlined,
          title: l10n.settingsChangePin,
          subtitle: 'Change 4–6 digit shopkeeper PIN',
          onTap: shop == null
              ? null
              : () => unawaited(_openChangePinDialog(context, ref)),
        ),
      ),
      (
        searchText: 'staff roles rbac cashier manager permissions',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_staff_tile'),
          icon: Icons.badge_outlined,
          title: 'Staff & Roles (RBAC)',
          subtitle: 'Cashier PINs, discount caps & permissions',
          onTap: () => unawaited(AppRouter.goToStaffManagement(context)),
        ),
      ),
      (
        searchText: 'icon mode picture billing visual tiles accessibility',
        widget: _SettingsSwitchTile(
          tileKey: const ValueKey<String>('settings_icon_mode_switch'),
          icon: Icons.grid_view_rounded,
          title: l10n.settingsIconMode,
          subtitle: l10n.settingsIconModeSub,
          value: iconModeEnabled,
          onChanged: (bool v) => unawaited(
            ref.read(iconModeEnabledProvider.notifier).setEnabled(v),
          ),
        ),
      ),
      (
        searchText: 'tts voice spoken tally audio read aloud',
        widget: _SettingsSwitchTile(
          tileKey: const ValueKey<String>('settings_tts_switch'),
          icon: Icons.volume_up_outlined,
          title: l10n.settingsTts,
          subtitle: l10n.settingsTtsSub,
          value: ttsConfig.enabled,
          onChanged: (bool v) => unawaited(
            ref.read(ttsSettingsProvider.notifier).setEnabled(v),
          ),
        ),
      ),
      (
        searchText: 'high contrast aaa mode daylight accessibility',
        widget: _SettingsSwitchTile(
          tileKey: const ValueKey<String>('settings_high_contrast_aaa_switch'),
          icon: Icons.contrast_outlined,
          title: 'High-Contrast AAA Mode (7:1)',
          subtitle: '7:1 daylight text contrast & crisp borders',
          value: a11y.highContrastAaaEnabled,
          onChanged: (bool v) => unawaited(
            ref.read(accessibilityModeProvider.notifier).setHighContrastAaa(v),
          ),
        ),
      ),
      (
        searchText: 'talkback screen reader focus accessibility',
        widget: _SettingsSwitchTile(
          tileKey: const ValueKey<String>('settings_screen_reader_switch'),
          icon: Icons.accessibility_new_outlined,
          title: 'TalkBack Focus & Screen-Reader Mode',
          subtitle: 'Ordered focus traversal & spoken readouts',
          value: a11y.screenReaderModeEnabled,
          onChanged: (bool v) => unawaited(
            ref
                .read(accessibilityModeProvider.notifier)
                .setScreenReaderMode(v),
          ),
        ),
      ),
      (
        searchText: 'gst hsn tax slab billing',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_gst_tile'),
          icon: Icons.receipt_long_outlined,
          title: l10n.gstSettingsTitle,
          subtitle: 'Optional tax slabs & HSN codes',
          onTap: () => unawaited(AppRouter.goToGstSettings(context)),
        ),
      ),
      (
        searchText: 'loyalty points store credit rewards',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_loyalty_tile'),
          icon: Icons.card_giftcard_outlined,
          title: 'Loyalty Points & Store Credit',
          subtitle: 'Points rate, redemption cap & expiry rules',
          onTap: () => unawaited(AppRouter.goToLoyaltySettings(context)),
        ),
      ),
      (
        searchText: 'offline voice models sherpa onnx download',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_offline_voice_models_tile'),
          icon: Icons.download_rounded,
          title: 'Offline Voice Models (Sherpa-ONNX)',
          subtitle:
              '${modelState.statusBadgeLabel} • ${formatModelBytes(modelState.totalStorageBytes)}',
          onTap: () => unawaited(AppRouter.goToOfflineVoiceModels(context)),
        ),
      ),
      (
        searchText: 'mic noise floor calibration snr diagnostics voice',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_voice_diagnostics_tile'),
          icon: Icons.graphic_eq_rounded,
          title: 'Mic & Noise Floor Calibration',
          subtitle: 'Measure 3s shop fan/traffic noise & live SNR meter',
          onTap: () => unawaited(AppRouter.goToVoiceDiagnostics(context)),
        ),
      ),
      (
        searchText: 'voice training store vocabulary nicknames',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_voice_vocabulary_tile'),
          icon: Icons.record_voice_over_outlined,
          title: 'Voice Training & Store Vocabulary',
          subtitle: 'Test top 20 product nicknames & confidence',
          onTap: () => unawaited(AppRouter.goToVoiceVocabulary(context)),
        ),
      ),
      (
        searchText: 'printer thermal bluetooth a4 hardware',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_printer_tile'),
          icon: Icons.print_outlined,
          title: l10n.settingsPrinterSetup,
          subtitle: 'Bluetooth thermal & A4 sticker printing',
          onTap: () => unawaited(AppRouter.goToPrinterSettings(context)),
        ),
      ),
      (
        searchText: 'hardware diagnostics simulator scale drawer',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_hardware_diagnostics_tile'),
          icon: Icons.build_circle_outlined,
          title: 'Hardware Diagnostics & Simulator',
          subtitle: 'Scale, thermal print, cash drawer & display',
          onTap: () => unawaited(AppRouter.goToHardwareDiagnostics(context)),
        ),
      ),
      (
        searchText: 'customer mirror display lan secondary screen',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_customer_mirror_tile'),
          icon: Icons.cast_connected_outlined,
          title: 'Customer Mirror Display (LAN)',
          subtitle: 'Host QR pairing or open secondary display',
          onTap: () => unawaited(showCustomerDisplayHostSheet(context)),
        ),
      ),
      (
        searchText: 'sync multi counter mesh outbox',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_sync_status_tile'),
          icon: Icons.sync_alt_outlined,
          title: 'Multi-Counter Sync & Mesh',
          subtitle: 'Connected counters, outbox queue & backpressure',
          onTap: () => unawaited(AppRouter.goToSyncStatus(context)),
        ),
      ),
      (
        searchText: 'pair counter qr snapshot sync',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_pair_counter_tile'),
          icon: Icons.qr_code_2_outlined,
          title: 'Pair New Counter (Snapshot)',
          subtitle: 'QR pairing & full SQLCipher DB catch-up',
          onTap: () => unawaited(AppRouter.goToPairCounter(context)),
        ),
      ),
      (
        searchText: 'conflict resolution sync merge',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_conflict_resolution_tile'),
          icon: Icons.compare_arrows_outlined,
          title: 'Sync Conflict Resolution',
          subtitle: 'Review concurrent price & credit limit edits',
          onTap: () => unawaited(AppRouter.goToConflictResolution(context)),
        ),
      ),
      (
        searchText: 'backup restore encrypted data export',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_backup_tile'),
          icon: Icons.storage_outlined,
          title: l10n.settingsEncryptedBackup,
          subtitle: lastBackupAt == null
              ? l10n.settingsLastBackupNever
              : 'Last backup: ${AppDates.formatDisplayDate(lastBackupAt.toLocal())}',
          onTap: () => unawaited(AppRouter.goToBackupRestore(context)),
        ),
      ),
      (
        searchText: 'about legal privacy terms agpl license',
        widget: _SettingsIconTile(
          tileKey: const ValueKey<String>('settings_about_tile'),
          icon: Icons.verified_user_outlined,
          title: l10n.settingsAboutBillBench,
          subtitle: 'Version, privacy & AGPL-3.0 notices',
          onTap: () => unawaited(AppRouter.goToAbout(context)),
        ),
      ),
    ];

    final matched = items
        .where((item) => item.searchText.contains(query))
        .map((item) => item.widget)
        .toList(growable: false);

    if (matched.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppTokens.spaceXl),
        child: Column(
          children: <Widget>[
            const Icon(
              Icons.search_off_rounded,
              size: 40,
              color: AppColors.textSecondary,
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'No settings match "$query"',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ],
        ),
      );
    }

    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        side: const BorderSide(color: AppColors.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: List<Widget>.generate(
          matched.length,
          (int idx) => Column(
            children: <Widget>[
              matched[idx],
              if (idx < matched.length - 1) const Divider(height: 1),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsTopBar extends StatelessWidget {
  const _SettingsTopBar({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 58,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppTokens.spaceXs),
        child: Row(
          children: <Widget>[
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              tooltip: 'Back',
              constraints: const BoxConstraints(
                minWidth: AppTokens.minTouchTarget,
                minHeight: AppTokens.minTouchTarget,
              ),
              icon: const Icon(
                Icons.arrow_back_rounded,
                color: AppColors.primary,
                size: 24,
              ),
            ),
            const SizedBox(width: AppTokens.spaceXs),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 21,
                      color: AppColors.primary,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShopIdentityCard extends StatelessWidget {
  const _ShopIdentityCard({
    required this.shop,
    required this.onTap,
  });

  final ShopProfile shop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final subtitle = (shop.upiId ?? '').trim().isNotEmpty
        ? shop.upiId!
        : (shop.address ?? '').trim().isNotEmpty
            ? shop.address!
            : 'Manage shop profile & PIN';

    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        side: const BorderSide(color: AppColors.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceMd + 2),
          child: Row(
            children: <Widget>[
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                ),
                child: const Icon(
                  Icons.storefront_rounded,
                  color: AppColors.textOnAccent,
                  size: 24,
                ),
              ),
              const SizedBox(width: AppTokens.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      shop.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 16.5,
                            color: AppColors.primary,
                          ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                          ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.primary,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsSearchField extends StatelessWidget {
  const _SettingsSearchField({
    required this.controller,
    required this.query,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final String query;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const ValueKey<String>('settings_search_input'),
      controller: controller,
      onChanged: onChanged,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFF0F4EC),
        hintText: 'Search settings...',
        hintStyle: const TextStyle(
          color: AppColors.textSecondary,
          fontSize: 14.5,
        ),
        prefixIcon: const Icon(
          Icons.search_rounded,
          color: AppColors.primary,
          size: 22,
        ),
        suffixIcon: query.isEmpty
            ? null
            : IconButton(
                onPressed: onClear,
                tooltip: 'Clear search',
                icon: const Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
              ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppTokens.spaceMd,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.secondary, width: 1.5),
        ),
      ),
    );
  }
}

class _CategoryHubCard extends StatelessWidget {
  const _CategoryHubCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        side: const BorderSide(color: AppColors.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.spaceMd + 2,
            vertical: AppTokens.spaceMd + 2,
          ),
          child: Row(
            children: <Widget>[
              _SettingsIconBox(icon: icon, size: 46),
              const SizedBox(width: AppTokens.spaceMd + 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 15.5,
                            color: AppColors.primary,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                            fontSize: 12.5,
                            height: 1.25,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.spaceXs),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.primary,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsIconBox extends StatelessWidget {
  const _SettingsIconBox({
    required this.icon,
    this.size = 42,
  });

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFFE5EDD9),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        icon,
        size: size * 0.52,
        color: AppColors.primary,
      ),
    );
  }
}

class _SettingsIconTile extends StatelessWidget {
  const _SettingsIconTile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.tileKey,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Key? tileKey;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: tileKey,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 68),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.spaceMd + 2,
            vertical: AppTokens.spaceMd,
          ),
          child: Row(
            children: <Widget>[
              _SettingsIconBox(icon: icon),
              const SizedBox(width: AppTokens.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                        height: 1.2,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.spaceXs),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.primary,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsSwitchTile extends StatelessWidget {
  const _SettingsSwitchTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.tileKey,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Key? tileKey;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: tileKey,
      onTap: () => onChanged(!value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.spaceMd + 2,
            vertical: AppTokens.spaceMd,
          ),
          child: Row(
            children: <Widget>[
              _SettingsIconBox(icon: icon),
              const SizedBox(width: AppTokens.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Switch.adaptive(
                value: value,
                activeThumbColor: AppColors.surface,
                activeTrackColor: AppColors.primary,
                inactiveThumbColor: AppColors.surface,
                inactiveTrackColor: const Color(0xFFC2C9BE),
                onChanged: onChanged,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BillingHeroIllustration extends StatelessWidget {
  const _BillingHeroIllustration();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.spaceSm),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Billing &\nAccessibility',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 22,
                        height: 1.15,
                        color: AppColors.primary,
                      ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Text(
                  'Customize your billing experience and make it easier to use.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        height: 1.35,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.spaceMd),
          SizedBox(
            width: 112,
            height: 98,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                Container(
                  width: 98,
                  height: 98,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFFE7F0DC),
                  ),
                ),
                Transform.rotate(
                  angle: -0.09,
                  child: Container(
                    width: 64,
                    height: 82,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFF4C7740),
                        width: 2.2,
                      ),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.1),
                          blurRadius: 12,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Container(
                          height: 5,
                          width: 34,
                          decoration: BoxDecoration(
                            color: const Color(0xFF7B9E6B),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          height: 5,
                          width: 40,
                          decoration: BoxDecoration(
                            color: const Color(0xFFB7C9A8),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          height: 5,
                          width: 28,
                          decoration: BoxDecoration(
                            color: const Color(0xFFB7C9A8),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  right: 6,
                  bottom: 10,
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: const Color(0xFF3F6A3C),
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.surface, width: 2.5),
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      color: AppColors.textOnAccent,
                      size: 19,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VoiceHeroBanner extends StatelessWidget {
  const _VoiceHeroBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: const Color(0xFFE5EDD9),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.primaryBorder),
      ),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 82,
            height: 76,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const <Widget>[
                    _WaveBar(height: 16),
                    SizedBox(width: 4),
                    _WaveBar(height: 28),
                    SizedBox(width: 42),
                    _WaveBar(height: 28),
                    SizedBox(width: 4),
                    _WaveBar(height: 16),
                  ],
                ),
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        Color(0xFF568B47),
                        Color(0xFF2E5132),
                      ],
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.2),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.mic_rounded,
                    color: AppColors.textOnAccent,
                    size: 28,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Voice & Recognition',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                        color: AppColors.primary,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Set up and improve voice billing for your store.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.bodyText,
                        fontSize: 13,
                        height: 1.3,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WaveBar extends StatelessWidget {
  const _WaveBar({required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 4,
      height: height,
      decoration: BoxDecoration(
        color: const Color(0xFF9EB47F),
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}

class _CategoryBannerCard extends StatelessWidget {
  const _CategoryBannerCard({
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: const Color(0xFFE5EDD9),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.primaryBorder),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: AppColors.textOnAccent, size: 28),
          ),
          const SizedBox(width: AppTokens.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                        color: AppColors.primary,
                      ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.bodyText,
                        fontSize: 12.5,
                        height: 1.3,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsHeaderWavePainter extends CustomPainter {
  const _SettingsHeaderWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final back = Path()
      ..moveTo(w * 0.25, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.68)
      ..quadraticBezierTo(w * 0.72, h * 0.42, w * 0.44, h * 0.52)
      ..quadraticBezierTo(w * 0.22, h * 0.58, w * 0.25, 0)
      ..close();
    canvas.drawPath(
      back,
      Paint()..color = AppColors.cream.withValues(alpha: 0.65),
    );

    final front = Path()
      ..moveTo(w * 0.52, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.48)
      ..quadraticBezierTo(w * 0.78, h * 0.28, w * 0.58, h * 0.36)
      ..quadraticBezierTo(w * 0.42, h * 0.42, w * 0.52, 0)
      ..close();
    canvas.drawPath(
      front,
      Paint()..color = AppColors.accent.withValues(alpha: 0.26),
    );
  }

  @override
  bool shouldRepaint(covariant _SettingsHeaderWavePainter oldDelegate) => false;
}

class _EditShopProfileDialog extends StatefulWidget {
  const _EditShopProfileDialog({
    required this.shop,
    required this.onSave,
  });

  final ShopProfile shop;
  final Future<void> Function({
    required String name,
    String? phone,
    String? address,
    String? upiId,
  }) onSave;

  @override
  State<_EditShopProfileDialog> createState() => _EditShopProfileDialogState();
}

class _EditShopProfileDialogState extends State<_EditShopProfileDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _upiCtrl;

  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.shop.name);
    _phoneCtrl = TextEditingController(text: widget.shop.phone ?? '');
    _addressCtrl = TextEditingController(text: widget.shop.address ?? '');
    _upiCtrl = TextEditingController(text: widget.shop.upiId ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _upiCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        name: _nameCtrl.text,
        phone: _phoneCtrl.text,
        address: _addressCtrl.text,
        upiId: _upiCtrl.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on AppFailure catch (err) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = err.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return _SettingsBottomSheetScaffold(
      bottomInset: bottomInset,
      icon: Icons.storefront_outlined,
      title: 'Edit Shop Profile',
      subtitle: 'Update your shop details and UPI ID.',
      fields: <Widget>[
        _IconLabeledField(
          icon: Icons.storefront_outlined,
          label: 'Shop Name *',
          fieldKey: const ValueKey<String>('edit_shop_name_input'),
          controller: _nameCtrl,
          hintText: 'Enter shop name',
        ),
        const SizedBox(height: AppTokens.spaceMd),
        _IconLabeledField(
          icon: Icons.phone_outlined,
          label: 'Shop Phone',
          fieldKey: const ValueKey<String>('edit_shop_phone_input'),
          controller: _phoneCtrl,
          keyboardType: TextInputType.phone,
          hintText: 'Enter phone number',
        ),
        const SizedBox(height: AppTokens.spaceMd),
        _IconLabeledField(
          icon: Icons.location_on_outlined,
          label: 'Shop Address',
          fieldKey: const ValueKey<String>('edit_shop_address_input'),
          controller: _addressCtrl,
          hintText: 'Enter shop address',
        ),
        const SizedBox(height: AppTokens.spaceMd),
        _IconLabeledField(
          icon: Icons.near_me_outlined,
          label: 'Shop UPI ID',
          fieldKey: const ValueKey<String>('edit_shop_upi_input'),
          controller: _upiCtrl,
          hintText: 'shopname@upi',
        ),
      ],
      error: _error,
      saving: _saving,
      confirmKey: const ValueKey<String>('edit_shop_save_btn'),
      confirmLabel: 'Save',
      onCancel: () => Navigator.of(context).pop(false),
      onConfirm: _submit,
    );
  }
}

class _ChangePinDialog extends StatefulWidget {
  const _ChangePinDialog({required this.onSubmit});

  final Future<void> Function({
    required String currentPin,
    required String newPin,
  }) onSubmit;

  @override
  State<_ChangePinDialog> createState() => _ChangePinDialogState();
}

class _ChangePinDialogState extends State<_ChangePinDialog> {
  final TextEditingController _currentCtrl = TextEditingController();
  final TextEditingController _newCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();

  bool _saving = false;
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  String? _error;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_newCtrl.text != _confirmCtrl.text) {
      setState(() => _error = 'New PIN and confirmation do not match.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSubmit(
        currentPin: _currentCtrl.text,
        newPin: _newCtrl.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on AppFailure catch (err) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = err.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return _SettingsBottomSheetScaffold(
      bottomInset: bottomInset,
      icon: Icons.lock_outline_rounded,
      title: 'Change Shopkeeper PIN',
      subtitle: 'Update your login PIN for the app.',
      fields: <Widget>[
        _IconLabeledField(
          icon: Icons.lock_outline_rounded,
          label: 'Current PIN',
          fieldKey: const ValueKey<String>('change_pin_current_input'),
          controller: _currentCtrl,
          obscureText: _obscureCurrent,
          keyboardType: TextInputType.number,
          hintText: 'Enter current PIN',
          onToggleObscure: () =>
              setState(() => _obscureCurrent = !_obscureCurrent),
        ),
        const SizedBox(height: AppTokens.spaceMd),
        _IconLabeledField(
          icon: Icons.lock_outline_rounded,
          label: 'New PIN (4–6 digits)',
          fieldKey: const ValueKey<String>('change_pin_new_input'),
          controller: _newCtrl,
          obscureText: _obscureNew,
          keyboardType: TextInputType.number,
          hintText: 'Enter new PIN',
          onToggleObscure: () => setState(() => _obscureNew = !_obscureNew),
        ),
        const SizedBox(height: AppTokens.spaceMd),
        _IconLabeledField(
          icon: Icons.verified_user_outlined,
          label: 'Confirm New PIN',
          fieldKey: const ValueKey<String>('change_pin_confirm_input'),
          controller: _confirmCtrl,
          obscureText: _obscureConfirm,
          keyboardType: TextInputType.number,
          hintText: 'Re-enter new PIN',
          onToggleObscure: () =>
              setState(() => _obscureConfirm = !_obscureConfirm),
        ),
      ],
      error: _error,
      saving: _saving,
      confirmKey: const ValueKey<String>('change_pin_save_btn'),
      confirmLabel: 'Update PIN',
      onCancel: () => Navigator.of(context).pop(false),
      onConfirm: _submit,
    );
  }
}

class _StandaloneSettingCard extends StatelessWidget {
  const _StandaloneSettingCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        side: const BorderSide(color: AppColors.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _SettingsCustomIconTile extends StatelessWidget {
  const _SettingsCustomIconTile({
    required this.iconWidget,
    required this.title,
    this.subtitle,
    this.onTap,
    this.tileKey,
  });

  final Widget iconWidget;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Key? tileKey;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: tileKey,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.spaceMd + 2,
            vertical: AppTokens.spaceMd,
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFE5EDD9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: iconWidget,
              ),
              const SizedBox(width: AppTokens.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                        height: 1.2,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.spaceXs),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.primary,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge123Icon extends StatelessWidget {
  const _Badge123Icon();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: AppColors.primary, width: 1.6),
      ),
      child: const Text(
        '123',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.2,
          color: AppColors.primary,
        ),
      ),
    );
  }
}

class _ShopSecurityHeroBanner extends StatelessWidget {
  const _ShopSecurityHeroBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFEAF1DF),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.primaryBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: <Widget>[
          const Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _HeroBannerWavePainter()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.spaceLg,
              AppTokens.spaceLg,
              AppTokens.spaceMd,
              AppTokens.spaceLg,
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Shop & Security',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontSize: 20,
                              color: AppColors.primary,
                            ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'Manage store identity, PIN protection and language.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.bodyText,
                              fontSize: 13,
                              height: 1.32,
                            ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                SizedBox(
                  width: 96,
                  height: 82,
                  child: CustomPaint(
                    painter: const _StorefrontShieldPainter(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsBottomSheetScaffold extends StatelessWidget {
  const _SettingsBottomSheetScaffold({
    required this.bottomInset,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.fields,
    required this.error,
    required this.saving,
    required this.confirmKey,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
  });

  final double bottomInset;
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> fields;
  final String? error;
  final bool saving;
  final Key confirmKey;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppTokens.spaceXl),
        ),
        child: Stack(
          children: <Widget>[
            const Positioned(
              top: 0,
              right: 0,
              width: 180,
              height: 110,
              child: IgnorePointer(
                child: CustomPaint(painter: _SheetCornerWavePainter()),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppTokens.screenMargin + 2,
                AppTokens.spaceSm + 2,
                AppTokens.screenMargin + 2,
                AppTokens.screenMargin + bottomInset,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppColors.border,
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusPill),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceLg),
                    Row(
                      children: <Widget>[
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE5EDD9),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(icon, color: AppColors.primary, size: 25),
                        ),
                        const SizedBox(width: AppTokens.spaceMd + 2),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                title,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 20,
                                      color: AppColors.primary,
                                    ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                subtitle,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: AppColors.textSecondary,
                                      fontSize: 13,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.spaceLg + 2),
                    ...fields,
                    if (error != null) ...<Widget>[
                      const SizedBox(height: AppTokens.spaceMd),
                      Container(
                        padding: const EdgeInsets.all(AppTokens.spaceSm + 2),
                        decoration: BoxDecoration(
                          color: AppColors.dangerSoft,
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusSm),
                          border: Border.all(color: AppColors.dangerBorder),
                        ),
                        child: Text(
                          error!,
                          style: const TextStyle(
                            color: AppColors.danger,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppTokens.spaceLg + 4),
                    Row(
                      children: <Widget>[
                        Expanded(
                          flex: 4,
                          child: OutlinedButton(
                            onPressed: saving ? null : onCancel,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 50),
                              backgroundColor: AppColors.surface,
                              foregroundColor: AppColors.primary,
                              side: const BorderSide(color: AppColors.border),
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(AppTokens.radiusMd),
                              ),
                              textStyle: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
                              ),
                            ),
                            child: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: AppTokens.spaceMd),
                        Expanded(
                          flex: 5,
                          child: ElevatedButton.icon(
                            key: confirmKey,
                            onPressed: saving ? null : onConfirm,
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size(0, 50),
                              elevation: 0,
                              backgroundColor: AppColors.primary,
                              foregroundColor: AppColors.textOnAccent,
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(AppTokens.radiusMd),
                              ),
                              textStyle: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
                              ),
                            ),
                            icon: saving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: AppColors.textOnAccent,
                                    ),
                                  )
                                : const Icon(Icons.check_rounded, size: 19),
                            label: Text(confirmLabel),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconLabeledField extends StatelessWidget {
  const _IconLabeledField({
    required this.icon,
    required this.label,
    required this.fieldKey,
    required this.controller,
    this.hintText,
    this.keyboardType,
    this.obscureText = false,
    this.onToggleObscure,
  });

  final IconData icon;
  final String label;
  final Key fieldKey;
  final TextEditingController controller;
  final String? hintText;
  final TextInputType? keyboardType;
  final bool obscureText;
  final VoidCallback? onToggleObscure;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 30, right: AppTokens.spaceMd),
          child: Icon(icon, size: 22, color: AppColors.primary),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                label,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                key: fieldKey,
                controller: controller,
                obscureText: obscureText,
                keyboardType: keyboardType,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: AppColors.bodyText,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: AppColors.surface,
                  hintText: hintText,
                  hintStyle: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 14,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.spaceMd + 2,
                    vertical: 13,
                  ),
                  suffixIcon: onToggleObscure == null
                      ? null
                      : IconButton(
                          onPressed: onToggleObscure,
                          tooltip: obscureText ? 'Show PIN' : 'Hide PIN',
                          icon: Icon(
                            obscureText
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 20,
                            color: AppColors.textSecondary,
                          ),
                        ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    borderSide: const BorderSide(
                      color: AppColors.secondary,
                      width: 1.7,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HeroBannerWavePainter extends CustomPainter {
  const _HeroBannerWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final wave = Path()
      ..moveTo(w * 0.42, h)
      ..quadraticBezierTo(w * 0.62, h * 0.35, w * 0.85, h * 0.18)
      ..quadraticBezierTo(w * 0.94, h * 0.1, w, h * 0.12)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      wave,
      Paint()..color = AppColors.accent.withValues(alpha: 0.25),
    );
  }

  @override
  bool shouldRepaint(covariant _HeroBannerWavePainter oldDelegate) => false;
}

class _SettingsBottomWavePainter extends CustomPainter {
  const _SettingsBottomWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final wave = Path()
      ..moveTo(0, h * 0.28)
      ..quadraticBezierTo(w * 0.24, h * 0.72, w * 0.56, h * 0.82)
      ..quadraticBezierTo(w * 0.78, h * 0.9, w, h * 0.76)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      wave,
      Paint()..color = AppColors.accent.withValues(alpha: 0.28),
    );
  }

  @override
  bool shouldRepaint(covariant _SettingsBottomWavePainter oldDelegate) => false;
}

class _SheetCornerWavePainter extends CustomPainter {
  const _SheetCornerWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(w * 0.2, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.9)
      ..quadraticBezierTo(w * 0.55, h * 0.45, w * 0.2, 0)
      ..close();
    canvas.drawPath(
      path,
      Paint()..color = AppColors.cream.withValues(alpha: 0.72),
    );
  }

  @override
  bool shouldRepaint(covariant _SheetCornerWavePainter oldDelegate) => false;
}

class _StorefrontShieldPainter extends CustomPainter {
  const _StorefrontShieldPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // Storefront base.
    final wallRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(10, 30, 62, 44),
      const Radius.circular(6),
    );
    canvas.drawRRect(wallRect, Paint()..color = const Color(0xFFDEE5C9));
    canvas.drawRRect(
      wallRect,
      Paint()
        ..color = const Color(0xFF3F6A3C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );

    // Door & window.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(20, 44, 18, 30),
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0xFF2E5132),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(44, 44, 20, 18),
        const Radius.circular(3),
      ),
      Paint()..color = AppColors.surface,
    );

    // Striped awning.
    const awningLeft = 6.0;
    const awningWidth = 70.0;
    final stripeW = awningWidth / 5;
    for (var i = 0; i < 5; i++) {
      final path = Path()
        ..moveTo(awningLeft + i * stripeW + (i == 0 ? 5 : 0), 10)
        ..lineTo(awningLeft + (i + 1) * stripeW - (i == 4 ? 5 : 0), 10)
        ..lineTo(awningLeft + (i + 1) * stripeW, 28)
        ..arcToPoint(
          Offset(awningLeft + i * stripeW, 28),
          radius: const Radius.circular(7),
        )
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..color = i.isEven
              ? const Color(0xFF2E5132)
              : const Color(0xFFF3F6EC),
      );
    }

    // Security shield badge (bottom-right).
    const cx = 74.0;
    const cy = 62.0;
    final shield = Path()
      ..moveTo(cx, cy - 17)
      ..lineTo(cx + 14, cy - 11)
      ..lineTo(cx + 13, cy + 2)
      ..quadraticBezierTo(cx + 12, cy + 12, cx, cy + 18)
      ..quadraticBezierTo(cx - 12, cy + 12, cx - 13, cy + 2)
      ..lineTo(cx - 14, cy - 11)
      ..close();
    canvas.drawPath(shield, Paint()..color = const Color(0xFF2E5132));
    canvas.drawPath(
      shield,
      Paint()
        ..color = AppColors.surface
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );

    // White checkmark inside shield.
    final check = Path()
      ..moveTo(cx - 6, cy + 1)
      ..lineTo(cx - 1.5, cy + 5.5)
      ..lineTo(cx + 6.5, cy - 4);
    canvas.drawPath(
      check,
      Paint()
        ..color = AppColors.surface
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _StorefrontShieldPainter oldDelegate) => false;
}
