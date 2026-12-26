// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

export 'package:billbench/app/pin_session_provider.dart';

/// Utilitarian numeric PIN entry gate protecting sensitive routes (`Khata`,
/// `Reports`, `Backup Restore`) per SECURITY.md §4.1.
class PinGateView extends ConsumerStatefulWidget {
  const PinGateView({
    required this.destinationLabel,
    required this.protectedChild,
    super.key,
  });

  final String destinationLabel;
  final Widget protectedChild;

  @override
  ConsumerState<PinGateView> createState() => _PinGateViewState();
}

class _PinGateViewState extends ConsumerState<PinGateView> {
  static const int _maxPinLength = 6;
  static const int _minPinLength = 4;

  String _enteredPin = '';
  String? _errorMessage;
  bool _isVerifying = false;

  void _appendDigit(String digit) {
    if (_isVerifying || _enteredPin.length >= _maxPinLength) return;
    setState(() {
      _enteredPin += digit;
      _errorMessage = null;
    });
  }

  void _backspace() {
    if (_isVerifying || _enteredPin.isEmpty) return;
    setState(() {
      _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
      _errorMessage = null;
    });
  }

  void _clear() {
    if (_isVerifying || _enteredPin.isEmpty) return;
    setState(() {
      _enteredPin = '';
      _errorMessage = null;
    });
  }

  Future<void> _submit() async {
    if (_isVerifying || _enteredPin.length < _minPinLength) return;
    setState(() {
      _isVerifying = true;
      _errorMessage = null;
    });

    final result = await ref
        .read(pinSessionProvider.notifier)
        .verifyAndUnlock(_enteredPin);
    if (!mounted) return;

    switch (result) {
      case PinAttemptSuccess():
        setState(() {
          _isVerifying = false;
          _enteredPin = '';
        });
      case PinAttemptWrongPin(:final cooldownSeconds):
        final l10n = context.l10n;
        setState(() {
          _isVerifying = false;
          _enteredPin = '';
          _errorMessage = cooldownSeconds > 0
              ? l10n.pinWaitSeconds(cooldownSeconds)
              : l10n.pinWrong;
        });
      case PinAttemptLockedOut(:final remainingSeconds):
        final l10n = context.l10n;
        setState(() {
          _isVerifying = false;
          _enteredPin = '';
          _errorMessage = l10n.pinLockedOutSeconds(remainingSeconds);
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isUnlocked = ref.watch(
      pinSessionProvider.select((PinSessionState s) => s.isUnlocked),
    );
    if (isUnlocked) {
      return widget.protectedChild;
    }

    final textTheme = Theme.of(context).textTheme;
    final l10n = context.l10n;

    return AppShell(
      title: l10n.pinEnterTitle,
      body: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    children: [
                      const SizedBox(height: AppTokens.spaceSm),
                      const Icon(
                        Icons.lock_outline,
                        size: 36,
                        color: AppColors.textPrimary,
                      ),
                      const SizedBox(height: AppTokens.spaceSm),
                      Text(
                        l10n.pinRequiredToOpen(widget.destinationLabel),
                        style: textTheme.bodyLarge,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppTokens.spaceLg),
                      _PinDotsRow(
                        filledCount: _enteredPin.length,
                        maxLength: _maxPinLength,
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      if (_errorMessage != null)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(AppTokens.spaceMd),
                          decoration: BoxDecoration(
                            color: AppColors.dangerSoft,
                            border: Border.all(color: AppColors.dangerBorder),
                            borderRadius: BorderRadius.circular(
                              AppTokens.radiusSm,
                            ),
                          ),
                          child: Text(
                            _errorMessage!,
                            style: textTheme.bodyMedium?.copyWith(
                              color: AppColors.danger,
                              fontWeight: FontWeight.w600,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.spaceLg),
                  _PinKeypad(
                    onDigit: _appendDigit,
                    onClear: _clear,
                    onBackspace: _backspace,
                  ),
                  const SizedBox(height: AppTokens.spaceLg),
                  Row(
                    children: [
                      Expanded(
                        child: CounterButton(
                          key: const ValueKey<String>('pin_cancel_btn'),
                          label: l10n.actionCancel,
                          variant: CounterButtonVariant.secondary,
                          expand: true,
                          onPressed: _isVerifying
                              ? null
                              : () => Navigator.of(context).maybePop(),
                        ),
                      ),
                      const SizedBox(width: AppTokens.cardGap),
                      Expanded(
                        child: CounterButton(
                          key: const ValueKey<String>('pin_unlock_btn'),
                          label: l10n.actionUnlock,
                          variant: CounterButtonVariant.primary,
                          expand: true,
                          isLoading: _isVerifying,
                          onPressed: _enteredPin.length >= _minPinLength
                              ? () => unawaited(_submit())
                              : null,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PinDotsRow extends StatelessWidget {
  const _PinDotsRow({
    required this.filledCount,
    required this.maxLength,
  });

  final int filledCount;
  final int maxLength;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List<Widget>.generate(maxLength, (int index) {
        final isFilled = index < filledCount;
        return Container(
          width: 36,
          height: 44,
          margin: const EdgeInsets.symmetric(horizontal: AppTokens.spaceXs),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppTokens.radiusSm),
            border: Border.all(
              color: isFilled ? AppColors.primary : AppColors.border,
              width: isFilled ? 2.0 : AppTokens.borderWidth,
            ),
          ),
          child: isFilled
              ? const Icon(
                  Icons.circle,
                  size: 12,
                  color: AppColors.textPrimary,
                )
              : null,
        );
      }),
    );
  }
}

class _PinKeypad extends StatelessWidget {
  const _PinKeypad({
    required this.onDigit,
    required this.onClear,
    required this.onBackspace,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onClear;
  final VoidCallback onBackspace;

  @override
  Widget build(BuildContext context) {
    Widget digitButton(String digit) {
      return Expanded(
        child: CounterButton(
          key: ValueKey<String>('pin_key_$digit'),
          label: digit,
          variant: CounterButtonVariant.secondary,
          minHeight: 52,
          expand: true,
          onPressed: () => onDigit(digit),
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            digitButton('1'),
            const SizedBox(width: AppTokens.spaceSm),
            digitButton('2'),
            const SizedBox(width: AppTokens.spaceSm),
            digitButton('3'),
          ],
        ),
        const SizedBox(height: AppTokens.spaceSm),
        Row(
          children: [
            digitButton('4'),
            const SizedBox(width: AppTokens.spaceSm),
            digitButton('5'),
            const SizedBox(width: AppTokens.spaceSm),
            digitButton('6'),
          ],
        ),
        const SizedBox(height: AppTokens.spaceSm),
        Row(
          children: [
            digitButton('7'),
            const SizedBox(width: AppTokens.spaceSm),
            digitButton('8'),
            const SizedBox(width: AppTokens.spaceSm),
            digitButton('9'),
          ],
        ),
        const SizedBox(height: AppTokens.spaceSm),
        Row(
          children: [
            Expanded(
              child: CounterButton(
                key: const ValueKey<String>('pin_key_clear'),
                label: 'Clear',
                variant: CounterButtonVariant.tonal,
                minHeight: 52,
                expand: true,
                onPressed: onClear,
              ),
            ),
            const SizedBox(width: AppTokens.spaceSm),
            digitButton('0'),
            const SizedBox(width: AppTokens.spaceSm),
            Expanded(
              child: CounterButton(
                key: const ValueKey<String>('pin_key_backspace'),
                label: 'Back',
                icon: Icons.backspace_outlined,
                variant: CounterButtonVariant.tonal,
                minHeight: 52,
                expand: true,
                onPressed: onBackspace,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
