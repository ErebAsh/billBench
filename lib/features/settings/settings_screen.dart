// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/accessibility_semantics.dart';
import 'package:billbench/app/app_shell.dart';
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

/// Unified Settings hub covering shop profile, PIN, language, accessibility,
/// printer setup, encrypted backups, and privacy/About (`ADR-012`, Screen 12).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _openEditShopDialog(
    BuildContext context,
    WidgetRef ref,
    ShopProfile shop,
  ) async {
    final saved = await showDialog<bool>(
      context: context,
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
    final changed = await showDialog<bool>(
      context: context,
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(shopProfileProvider).asData?.value;
    final ttsConfig = ref.watch(ttsSettingsProvider);
    final iconModeEnabled = ref.watch(iconModeEnabledProvider);
    final accessibilityConfig = ref.watch(accessibilityModeProvider);
    final lastBackupAt = ref.watch(lastBackupAtProvider);
    final speechService = ref.watch(speechRecognizerServiceProvider);
    final modelManagerState = ref.watch(sherpaModelStateProvider);
    final calibratedNoise = ref.watch(calibratedVadThresholdsProvider);

    final activeLang = shop?.language ?? 'en';
    final l10n = context.l10n;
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
    final localizedBackupSubtitle = lastBackupAt == null
        ? l10n.settingsLastBackupNever
        : 'Last backup: ${AppDates.formatDisplayDate(lastBackupAt.toLocal())}';

    return AppShell(
      title: l10n.settingsTitle,
      useScreenPadding: false,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceSm,
          AppTokens.screenMargin,
          AppTokens.spaceXl,
        ),
        children: <Widget>[
          // Compact shop identity card at top of Settings.
          if (shop != null) ...<Widget>[
            Container(
              padding: const EdgeInsets.all(AppTokens.spaceMd + 2),
              decoration: BoxDecoration(
                color: AppColors.cream,
                borderRadius: BorderRadius.circular(AppTokens.radiusLg),
                border: Border.all(color: AppColors.primaryBorder),
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    ),
                    child: const Icon(
                      Icons.storefront_rounded,
                      color: AppColors.textOnAccent,
                      size: 22,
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
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                        ),
                        if ((shop.address ?? '').trim().isNotEmpty ||
                            (shop.upiId ?? '').trim().isNotEmpty)
                          Text(
                            (shop.upiId ?? '').trim().isNotEmpty
                                ? shop.upiId!
                                : shop.address!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: AppColors.secondary,
                                      fontWeight: FontWeight.w500,
                                    ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.spaceLg),
          ],
          _SettingsGroupCard(
            title: l10n.settingsSectionShopSecurity,
            children: <Widget>[
              ListTile(
                key: const ValueKey<String>('settings_edit_shop_tile'),
                leading: const Icon(Icons.storefront_outlined),
                title: Text(l10n.settingsEditShopProfile),
                subtitle: Text(
                  shop == null
                      ? 'Configure shop details'
                      : '${shop.name}${shop.upiId != null ? ' • ${shop.upiId}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: shop == null
                    ? null
                    : () => unawaited(_openEditShopDialog(context, ref, shop)),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('settings_change_pin_tile'),
                leading: const Icon(Icons.pin_outlined),
                title: Text(l10n.settingsChangePin),
                trailing: const Icon(Icons.chevron_right),
                onTap: shop == null
                    ? null
                    : () => unawaited(_openChangePinDialog(context, ref)),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.spaceLg,
                  vertical: AppTokens.spaceMd,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(Icons.translate_outlined),
                        const SizedBox(width: AppTokens.spaceMd),
                        Expanded(
                          child: Text(
                            l10n.settingsLanguage,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<String>(
                        key: const ValueKey<String>('settings_language_toggle'),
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
            ],
          ),
          const SizedBox(height: AppTokens.cardGap),
          _SettingsGroupCard(
            title: l10n.settingsSectionCounterAccess,
            children: <Widget>[
              SwitchListTile(
                key: const ValueKey<String>('settings_icon_mode_switch'),
                secondary: const Icon(Icons.grid_view_rounded),
                title: Text(l10n.settingsIconMode),
                subtitle: Text(l10n.settingsIconModeSub),
                value: iconModeEnabled,
                onChanged: (bool value) => unawaited(
                  ref.read(iconModeEnabledProvider.notifier).setEnabled(value),
                ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                key: const ValueKey<String>('settings_tts_switch'),
                secondary: const Icon(Icons.volume_up_outlined),
                title: Text(l10n.settingsTts),
                subtitle: Text(l10n.settingsTtsSub),
                value: ttsConfig.enabled,
                onChanged: (bool value) => unawaited(
                  ref.read(ttsSettingsProvider.notifier).setEnabled(value),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('settings_voice_status_tile'),
                leading: const Icon(Icons.mic_none_outlined),
                title: Text(l10n.settingsVoiceStatus),
                trailing: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.spaceSm,
                    vertical: AppTokens.spaceXs,
                  ),
                  decoration: BoxDecoration(
                    color: speechService.isOnlineFallbackActive
                        ? AppColors.warningSoft
                        : AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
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
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('settings_offline_voice_models_tile'),
                leading: const Icon(Icons.downloading_outlined),
                title: const Text('Offline Voice Models (Sherpa-ONNX)'),
                subtitle: Text(offlineModelsSubtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(AppRouter.goToOfflineVoiceModels(context)),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('settings_voice_diagnostics_tile'),
                leading: const Icon(Icons.graphic_eq_outlined),
                title: const Text('Mic & Noise Floor Calibration'),
                subtitle: Text(micDiagnosticsSubtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(AppRouter.goToVoiceDiagnostics(context)),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('settings_voice_vocabulary_tile'),
                leading: const Icon(Icons.record_voice_over_outlined),
                title: const Text('Voice Training & Store Vocabulary'),
                subtitle: const Text(
                  'Test top 20 product nicknames & live recognition confidence',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(AppRouter.goToVoiceVocabulary(context)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                key: const ValueKey<String>('settings_high_contrast_aaa_switch'),
                secondary: const Icon(Icons.contrast_outlined),
                title: const Text('High-Contrast AAA Mode (7:1)'),
                subtitle: const Text(
                  '7:1 daylight text contrast, crisp borders & clear focus rings',
                ),
                value: accessibilityConfig.highContrastAaaEnabled,
                onChanged: (bool value) => unawaited(
                  ref
                      .read(accessibilityModeProvider.notifier)
                      .setHighContrastAaa(value),
                ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                key: const ValueKey<String>('settings_screen_reader_switch'),
                secondary: const Icon(Icons.accessibility_new_outlined),
                title: const Text('TalkBack Focus & Screen-Reader Mode'),
                subtitle: const Text(
                  'Ordered focus traversal & spoken currency readouts',
                ),
                value: accessibilityConfig.screenReaderModeEnabled,
                onChanged: (bool value) => unawaited(
                  ref
                      .read(accessibilityModeProvider.notifier)
                      .setScreenReaderMode(value),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.cardGap),
          _SettingsGroupCard(
            title: l10n.settingsSectionHardwareData,
            children: <Widget>[
              ListTile(
                key: const ValueKey<String>('settings_printer_tile'),
                leading: const Icon(Icons.print_outlined),
                title: Text(l10n.settingsPrinterSetup),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(AppRouter.goToPrinterSettings(context)),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('settings_hardware_diagnostics_tile'),
                leading: const Icon(Icons.build_circle_outlined),
                title: const Text('Hardware Diagnostics & Simulator'),
                subtitle: const Text('Scale, thermal print, cash drawer & pole display'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    unawaited(AppRouter.goToHardwareDiagnostics(context)),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('settings_customer_mirror_tile'),
                leading: const Icon(Icons.cast_connected_outlined),
                title: const Text('Customer Mirror Display (LAN)'),
                subtitle: const Text('Host QR pairing or open secondary display'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(
                  showCustomerDisplayHostSheet(context),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('settings_gst_tile'),
                leading: const Icon(Icons.receipt_long_outlined),
                title: Text(l10n.gstSettingsTitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(AppRouter.goToGstSettings(context)),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('settings_loyalty_tile'),
                leading: const Icon(Icons.card_giftcard_outlined),
                title: const Text('Loyalty Points & Store Credit'),
                subtitle: const Text('Points rate, redemption cap & expiry rules'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(AppRouter.goToLoyaltySettings(context)),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('settings_staff_tile'),
                leading: const Icon(Icons.badge_outlined),
                title: const Text('Staff & Roles (RBAC)'),
                subtitle: const Text('Cashier PINs, discount caps & permissions'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(AppRouter.goToStaffManagement(context)),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('settings_sync_status_tile'),
                leading: const Icon(Icons.sync_alt_outlined),
                title: const Text('Multi-Counter Sync & Mesh'),
                subtitle: const Text('Connected counters, outbox queue & backpressure'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(AppRouter.goToSyncStatus(context)),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('settings_pair_counter_tile'),
                leading: const Icon(Icons.qr_code_2_outlined),
                title: const Text('Pair New Counter (Snapshot)'),
                subtitle: const Text('QR pairing & full SQLCipher DB catch-up'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(AppRouter.goToPairCounter(context)),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('settings_conflict_resolution_tile'),
                leading: const Icon(Icons.compare_arrows_outlined),
                title: const Text('Sync Conflict Resolution'),
                subtitle: const Text('Review concurrent price & credit limit edits'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    unawaited(AppRouter.goToConflictResolution(context)),
              ),
              const Divider(height: 1),
              ListTile(
                key: const ValueKey<String>('settings_backup_tile'),
                leading: const Icon(Icons.lock_outline),
                title: Text(l10n.settingsEncryptedBackup),
                subtitle: Text(localizedBackupSubtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(AppRouter.goToBackupRestore(context)),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.cardGap),
          _SettingsGroupCard(
            title: l10n.settingsSectionLegalPrivacy,
            children: <Widget>[
              ListTile(
                key: const ValueKey<String>('settings_about_tile'),
                leading: const Icon(Icons.info_outline),
                title: Text(l10n.settingsAboutBillBench),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(AppRouter.goToAbout(context)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SettingsGroupCard extends StatelessWidget {
  const _SettingsGroupCard({
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(
            left: AppTokens.spaceXs,
            bottom: AppTokens.spaceSm,
          ),
          child: Text(
            title,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: AppColors.secondary,
                ),
          ),
        ),
        Material(
          color: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.radiusLg),
            side: const BorderSide(color: AppColors.borderSubtle),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: children,
          ),
        ),
      ],
    );
  }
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
    return AlertDialog(
      title: const Text('Edit Shop Profile'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('edit_shop_name_input'),
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'Shop Name *'),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('edit_shop_phone_input'),
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Shop Phone'),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('edit_shop_address_input'),
              controller: _addressCtrl,
              decoration: const InputDecoration(labelText: 'Shop Address'),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('edit_shop_upi_input'),
              controller: _upiCtrl,
              decoration: const InputDecoration(
                labelText: 'Shop UPI ID',
                hintText: 'shopname@upi',
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              Text(
                _error!,
                style: const TextStyle(
                  color: AppColors.danger,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('edit_shop_save_btn'),
          onPressed: _saving ? null : _submit,
          child: const Text('Save'),
        ),
      ],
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
    return AlertDialog(
      title: const Text('Change Shopkeeper PIN'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('change_pin_current_input'),
              controller: _currentCtrl,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Current PIN'),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('change_pin_new_input'),
              controller: _newCtrl,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'New PIN (4–6 digits)',
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            TextField(
              key: const ValueKey<String>('change_pin_confirm_input'),
              controller: _confirmCtrl,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Confirm New PIN'),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: AppTokens.spaceSm),
              Text(
                _error!,
                style: const TextStyle(
                  color: AppColors.danger,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('change_pin_save_btn'),
          onPressed: _saving ? null : _submit,
          child: const Text('Update PIN'),
        ),
      ],
    );
  }
}
