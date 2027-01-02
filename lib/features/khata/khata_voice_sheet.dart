// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/repositories/customer_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/voice/khata_voice_intent.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Opens the PIN-gated [KhataVoiceSheet] modal for voice/text Khata lookup
/// and spoken balance readout (`Phase 139`).
Future<void> showKhataVoiceSheet(
  BuildContext context, {
  String? initialQuery,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTokens.radiusLg),
      ),
    ),
    builder: (BuildContext _) => KhataVoiceSheet(initialQuery: initialQuery),
  );
}

/// PIN-gated modal bottom sheet resolving voice/typed Khata queries
/// (*"Ramesh ka hisab kitna hai"*) and speaking exact integer-paise dues via
/// `flutter_tts` (`Phase 139`, `SECURITY.md §4.1`).
class KhataVoiceSheet extends ConsumerStatefulWidget {
  const KhataVoiceSheet({
    this.initialQuery,
    this.autoSpeakOnResolve = true,
    super.key,
  });

  final String? initialQuery;
  final bool autoSpeakOnResolve;

  @override
  ConsumerState<KhataVoiceSheet> createState() => _KhataVoiceSheetState();
}

class _KhataVoiceSheetState extends ConsumerState<KhataVoiceSheet>
    with WidgetsBindingObserver {
  final TextEditingController _pinController = TextEditingController();
  final TextEditingController _queryController = TextEditingController();

  SpeechRecognizerService? _speechService;
  bool _verifyingPin = false;
  String? _pinError;
  bool _listening = false;
  bool _wasListening = false;
  String? _micError;
  String? _lastSpokenText;
  KhataVoiceResolution? _resolution;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if ((widget.initialQuery ?? '').trim().isNotEmpty) {
      _queryController.text = widget.initialQuery!.trim();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final isUnlocked = ref.read(pinSessionProvider).isUnlocked;
      if (isUnlocked && _queryController.text.trim().isNotEmpty) {
        unawaited(_resolveCurrentQuery(speakResult: widget.autoSpeakOnResolve));
      }
    });
  }

  void _bindSpeechService(SpeechRecognizerService service) {
    if (!identical(_speechService, service)) {
      _speechService?.removeListener(_onSpeechChanged);
      _speechService = service;
      service.addListener(_onSpeechChanged);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final service = _speechService;
    if (service != null) {
      unawaited(service.handleLifecycleState(state));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final service = _speechService;
    if (service != null && service.isListening) {
      unawaited(service.cancelListening());
    }
    service?.removeListener(_onSpeechChanged);
    _pinController.dispose();
    _queryController.dispose();
    super.dispose();
  }

  void _onSpeechChanged() {
    if (!mounted) return;
    final service = _speechService;
    if (service == null) return;
    final listeningNow = service.isListening;
    if (listeningNow) {
      _wasListening = true;
      _micError = null;
      if (service.partialTranscript.trim().isNotEmpty) {
        _queryController.text = service.partialTranscript.trim();
      }
    } else if (_wasListening) {
      _wasListening = false;
      final autoOutcome = service.takeLastCompletedOutcome();
      if (autoOutcome != null && autoOutcome.transcript.trim().isNotEmpty) {
        _queryController.text = autoOutcome.transcript.trim();
        setState(() {
          _listening = false;
          _micError = null;
        });
        unawaited(_resolveCurrentQuery(speakResult: widget.autoSpeakOnResolve));
        return;
      }
      if (service.errorMessage != null) {
        _micError = service.errorMessage;
      }
    }
    setState(() {
      _listening = listeningNow;
    });
  }

  Future<void> _unlockWithPin() async {
    final rawPin = _pinController.text.trim();
    if (_verifyingPin || rawPin.length < 4) {
      setState(() {
        _pinError = 'Enter your 4–6 digit Shopkeeper PIN.';
      });
      return;
    }

    setState(() {
      _verifyingPin = true;
      _pinError = null;
    });

    final result =
        await ref.read(pinSessionProvider.notifier).verifyAndUnlock(rawPin);
    if (!mounted) return;

    switch (result) {
      case PinAttemptSuccess():
        _pinController.clear();
        setState(() {
          _verifyingPin = false;
          _pinError = null;
        });
        if (_queryController.text.trim().isNotEmpty) {
          await _resolveCurrentQuery(speakResult: widget.autoSpeakOnResolve);
        }
      case PinAttemptWrongPin(:final cooldownSeconds):
        _pinController.clear();
        setState(() {
          _verifyingPin = false;
          _pinError = cooldownSeconds > 0
              ? 'Wrong PIN. Please wait $cooldownSeconds s before retrying.'
              : 'Incorrect Shopkeeper PIN.';
        });
      case PinAttemptLockedOut(:final remainingSeconds):
        _pinController.clear();
        setState(() {
          _verifyingPin = false;
          _pinError = 'Too many wrong attempts. Wait $remainingSeconds s.';
        });
    }
  }

  Future<void> _toggleMic() async {
    if (!ref.read(pinSessionProvider).isUnlocked) return;
    final service = _speechService;
    if (service == null) return;

    if (service.isListening) {
      _wasListening = false;
      final outcome = await service.stopListening();
      if (!mounted || outcome == null) return;
      _queryController.text = outcome.transcript;
      setState(() {
        _listening = false;
        _micError = null;
      });
      if (outcome.transcript.trim().isNotEmpty) {
        await _resolveCurrentQuery(speakResult: widget.autoSpeakOnResolve);
      }
      return;
    }

    final shopLang =
        ref.read(shopProfileProvider).asData?.value?.language ?? 'hi';
    final localeId = shopLang == 'hi' ? 'hi_IN' : 'en_IN';
    final started = await service.startListening(localeId: localeId);
    if (!mounted) return;
    setState(() {
      _listening = started;
      _micError = started ? null : service.errorMessage;
    });
  }

  Future<void> _resolveCurrentQuery({required bool speakResult}) async {
    // Hard security boundary: never query customer balances unless unlocked.
    if (!ref.read(pinSessionProvider).isUnlocked) return;

    final query = _queryController.text.trim();
    final customers =
        await ref.read(customerRepositoryProvider).listCustomersWithBalance();
    if (!mounted) return;

    final shopLang =
        ref.read(shopProfileProvider).asData?.value?.language ?? 'hi';
    final resolution = KhataVoiceIntentParser.resolve(
      query,
      customers: customers,
      spokenLanguage: shopLang,
    );

    setState(() {
      _resolution = resolution;
    });

    if (!speakResult) return;
    final speechText = switch (resolution) {
      KhataVoiceCustomerMatch(:final spokenResponse) => spokenResponse,
      KhataVoiceStoreTotalMatch(:final spokenResponse) => spokenResponse,
      _ => null,
    };
    if (speechText != null && speechText.isNotEmpty) {
      await _speak(speechText, language: shopLang);
    }
  }

  Future<void> _selectCustomerChoice(CustomerSummary summary) async {
    if (!ref.read(pinSessionProvider).isUnlocked) return;
    final shopLang =
        ref.read(shopProfileProvider).asData?.value?.language ?? 'hi';
    final spoken = KhataVoiceTtsFormatter.formatCustomerBalanceSpeech(
      summary,
      language: shopLang,
    );
    setState(() {
      _resolution = KhataVoiceCustomerMatch(
        rawUtterance: _queryController.text.trim(),
        customer: summary,
        score: 100,
        spokenResponse: spoken,
      );
    });
    if (widget.autoSpeakOnResolve) {
      await _speak(spoken, language: shopLang);
    }
  }

  Future<void> _speak(String text, {required String language}) async {
    setState(() {
      _lastSpokenText = text;
    });
    await ref.read(counterTtsServiceProvider).speakPhrase(
          text,
          language: language,
          ignoreDisabled: true,
        );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pinState = ref.watch(pinSessionProvider);
    final speechService = ref.watch(speechRecognizerServiceProvider);
    _bindSpeechService(speechService);
    final shopLang =
        ref.watch(shopProfileProvider).asData?.value?.language ?? 'hi';
    final viewInsets = MediaQuery.viewInsetsOf(context);

    return ConstrainedBox(
      key: const ValueKey<String>('khata_voice_sheet'),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceLg,
          AppTokens.screenMargin,
          AppTokens.spaceLg + viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(
                  Icons.record_voice_over_outlined,
                  color: AppColors.primary,
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Text(
                    'Voice Khata Lookup',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('khata_voice_close_btn'),
                  tooltip: 'Close',
                  constraints: const BoxConstraints(
                    minWidth: AppTokens.minTouchTarget,
                    minHeight: AppTokens.minTouchTarget,
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            if (!pinState.isUnlocked)
              _buildPinGate(theme)
            else
              _buildUnlockedContent(theme, shopLang),
          ],
        ),
      ),
    );
  }

  Widget _buildPinGate(ThemeData theme) {
    return Container(
      key: const ValueKey<String>('khata_voice_pin_gate'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.lock_outline, color: AppColors.warning),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Text(
                  'PIN Required to Access Khata Balances',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            'Enter your Shopkeeper PIN before voice queries or spoken readouts '
            'can read customer accounts.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          TextField(
            key: const ValueKey<String>('khata_voice_pin_field'),
            controller: _pinController,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            onSubmitted: (_) => unawaited(_unlockWithPin()),
            decoration: const InputDecoration(
              labelText: 'Shopkeeper PIN',
              border: OutlineInputBorder(),
            ),
          ),
          if (_pinError != null) ...<Widget>[
            const SizedBox(height: AppTokens.spaceXs),
            Text(
              _pinError!,
              key: const ValueKey<String>('khata_voice_pin_error'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: AppTokens.spaceMd),
          CounterButton.primaryCta(
            key: const ValueKey<String>('khata_voice_pin_unlock_btn'),
            label: 'Unlock Voice Khata',
            icon: Icons.lock_open_outlined,
            isLoading: _verifyingPin,
            onPressed: () => unawaited(_unlockWithPin()),
          ),
        ],
      ),
    );
  }

  Widget _buildUnlockedContent(ThemeData theme, String shopLang) {
    final res = _resolution;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          'Try asking: "Ramesh ka hisab kitna hai" or "total udhaar kitna hai"',
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: AppTokens.spaceSm),
        TextField(
          key: const ValueKey<String>('khata_voice_query_field'),
          controller: _queryController,
          onSubmitted: (_) => unawaited(
            _resolveCurrentQuery(speakResult: widget.autoSpeakOnResolve),
          ),
          decoration: const InputDecoration(
            labelText: 'Spoken or typed query',
            hintText: 'Ramesh ka hisab kitna hai',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: AppTokens.spaceSm),
        Wrap(
          spacing: AppTokens.spaceSm,
          runSpacing: AppTokens.spaceSm,
          children: <Widget>[
            CounterButton(
              key: const ValueKey<String>('khata_voice_mic_btn'),
              label: _listening ? 'Stop Mic' : 'Speak Query',
              icon: _listening
                  ? Icons.stop_circle_outlined
                  : Icons.mic_none_outlined,
              variant: _listening
                  ? CounterButtonVariant.danger
                  : CounterButtonVariant.secondary,
              onPressed: () => unawaited(_toggleMic()),
            ),
            CounterButton(
              key: const ValueKey<String>('khata_voice_search_btn'),
              label: 'Check Balance',
              icon: Icons.search,
              variant: CounterButtonVariant.primary,
              onPressed: () => unawaited(
                _resolveCurrentQuery(speakResult: widget.autoSpeakOnResolve),
              ),
            ),
          ],
        ),
        if (_micError != null) ...<Widget>[
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            _micError!,
            style: theme.textTheme.bodySmall?.copyWith(color: AppColors.danger),
          ),
        ],
        if (res != null) ...<Widget>[
          const SizedBox(height: AppTokens.spaceMd),
          _buildResolutionView(theme, res, shopLang),
        ],
      ],
    );
  }

  Widget _buildResolutionView(
    ThemeData theme,
    KhataVoiceResolution res,
    String shopLang,
  ) {
    switch (res) {
      case KhataVoiceCustomerMatch(:final customer, :final spokenResponse):
        final due = customer.balancePaise;
        return Container(
          key: const ValueKey<String>('khata_voice_result_card'),
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          decoration: BoxDecoration(
            color: AppColors.surfaceMuted,
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            border: Border.all(color: AppColors.primaryBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                customer.name,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                due > 0
                    ? 'Due: ${PaiseFormatter.format(due)}'
                    : due < 0
                        ? 'Advance: ${PaiseFormatter.format(-due)}'
                        : 'Settled (₹0.00)',
                key: const ValueKey<String>('khata_voice_balance_text'),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: due > 0 ? AppColors.warning : AppColors.primary,
                ),
              ),
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                _lastSpokenText ?? spokenResponse,
                key: const ValueKey<String>('khata_voice_spoken_preview'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Wrap(
                spacing: AppTokens.spaceSm,
                runSpacing: AppTokens.spaceSm,
                children: <Widget>[
                  FilledButton.tonalIcon(
                    key: const ValueKey<String>('khata_voice_speak_btn'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, AppTokens.minTouchTarget),
                    ),
                    onPressed: () =>
                        unawaited(_speak(spokenResponse, language: shopLang)),
                    icon: const Icon(Icons.volume_up_outlined),
                    label: const Text('Speak Balance'),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey<String>('khata_voice_open_ledger_btn'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, AppTokens.minTouchTarget),
                    ),
                    onPressed: () {
                      Navigator.of(context).pop();
                      unawaited(
                        AppRouter.goToCustomerLedger(
                          context,
                          args: CustomerLedgerArgs(customerId: customer.id),
                        ),
                      );
                    },
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Open Ledger'),
                  ),
                ],
              ),
            ],
          ),
        );

      case KhataVoiceStoreTotalMatch(
          :final totalReceivablesPaise,
          :final owingCustomerCount,
          :final spokenResponse,
        ):
        return Container(
          key: const ValueKey<String>('khata_voice_store_total_card'),
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          decoration: BoxDecoration(
            color: AppColors.surfaceMuted,
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            border: Border.all(color: AppColors.primaryBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Total Store Receivables',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                PaiseFormatter.format(totalReceivablesPaise),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: totalReceivablesPaise > 0
                      ? AppColors.warning
                      : AppColors.primary,
                ),
              ),
              Text(
                '$owingCustomerCount customer(s) owing • $spokenResponse',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppTokens.spaceSm),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(
                  key: const ValueKey<String>('khata_voice_speak_btn'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, AppTokens.minTouchTarget),
                  ),
                  onPressed: () =>
                      unawaited(_speak(spokenResponse, language: shopLang)),
                  icon: const Icon(Icons.volume_up_outlined),
                  label: const Text('Speak Total'),
                ),
              ),
            ],
          ),
        );

      case KhataVoiceChoiceMatch(:final customerQuery, :final matches):
        return Container(
          key: const ValueKey<String>('khata_voice_choice_list'),
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          decoration: BoxDecoration(
            color: AppColors.surfaceMuted,
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            border: Border.all(color: AppColors.warningBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Multiple customers match "$customerQuery"',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: AppTokens.spaceXs),
              for (final m in matches)
                Padding(
                  padding: const EdgeInsets.only(top: AppTokens.spaceXs),
                  child: Card(
                    color: AppColors.surface,
                    margin: EdgeInsets.zero,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                      side: const BorderSide(color: AppColors.borderSubtle),
                    ),
                    child: ListTile(
                      key: ValueKey<String>(
                        'khata_voice_choice_${m.customer.id}',
                      ),
                      title: Text(m.customer.name),
                      trailing: Text(
                        PaiseFormatter.format(m.customer.balancePaise),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      onTap: () =>
                          unawaited(_selectCustomerChoice(m.customer)),
                    ),
                  ),
                ),
            ],
          ),
        );

      case KhataVoiceAmbiguous(:final promptMessage):
        return Container(
          key: const ValueKey<String>('khata_voice_ambiguous_card'),
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          decoration: BoxDecoration(
            color: AppColors.warningSoft,
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            border: Border.all(color: AppColors.warningBorder),
          ),
          child: Text(
            promptMessage,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
    }
  }
}
