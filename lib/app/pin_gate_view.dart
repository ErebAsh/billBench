// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

export 'package:billbench/app/pin_session_provider.dart';

/// Numeric PIN entry gate protecting sensitive routes (`Khata`, `Reports`,
/// `Backup Restore`, `Security Audit Log`) per SECURITY.md §4.1.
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

  IconData _destinationIcon(String label) {
    final lower = label.toLowerCase();
    if (lower.contains('report')) return Icons.bar_chart_rounded;
    if (lower.contains('khata')) return Icons.menu_book_outlined;
    if (lower.contains('backup')) return Icons.backup_outlined;
    if (lower.contains('audit')) return Icons.policy_outlined;
    return Icons.verified_user_outlined;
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
    final canUnlock = _enteredPin.length >= _minPinLength && !_isVerifying;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const RepaintBoundary(
            child: CustomPaint(
              painter: _PinWavesPainter(),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.screenMargin,
                    AppTokens.spaceSm,
                    AppTokens.screenMargin,
                    AppTokens.spaceLg,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: (constraints.maxHeight -
                              AppTokens.spaceSm -
                              AppTokens.spaceLg)
                          .clamp(0.0, double.infinity),
                    ),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: 1),
                      duration: AppTokens.motionMedium,
                      curve: Curves.easeOutCubic,
                      builder:
                          (BuildContext context, double value, Widget? child) {
                        return Opacity(
                          opacity: value,
                          child: Transform.translate(
                            offset: Offset(0, (1 - value) * 10),
                            child: child,
                          ),
                        );
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          // Top back control.
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Material(
                              color: AppColors.surface,
                              shape: const CircleBorder(
                                side: BorderSide(
                                  color: Color(0xFFE4EBDC),
                                ),
                              ),
                              elevation: 2,
                              shadowColor:
                                  AppColors.primary.withValues(alpha: 0.14),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: _isVerifying
                                    ? null
                                    : () => Navigator.of(context).maybePop(),
                                child: const SizedBox(
                                  width: AppTokens.minTouchTarget,
                                  height: AppTokens.minTouchTarget,
                                  child: Icon(
                                    Icons.arrow_back_rounded,
                                    color: AppColors.primary,
                                    size: 22,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppTokens.spaceSm),
                          // Glowing circular security lock badge.
                          Center(
                            child: Container(
                              width: 96,
                              height: 96,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFFEBF2E1),
                                boxShadow: <BoxShadow>[
                                  BoxShadow(
                                    color:
                                        AppColors.accent.withValues(alpha: 0.28),
                                    blurRadius: 24,
                                    spreadRadius: 4,
                                  ),
                                ],
                              ),
                              child: Container(
                                width: 68,
                                height: 68,
                                alignment: Alignment.center,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Color(0xFFDEEAC8),
                                ),
                                child: const Icon(
                                  Icons.lock_rounded,
                                  size: 36,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppTokens.spaceMd),
                          Text(
                            l10n.pinEnterTitle,
                            textAlign: TextAlign.center,
                            style: textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                              fontSize: 25,
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Enter your 4–6 digit PIN to continue',
                            textAlign: TextAlign.center,
                            style: textTheme.bodyMedium?.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: AppTokens.spaceMd),
                          // Protected feature context pill.
                          Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppTokens.spaceMd + 4,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE6EFD9),
                                borderRadius: BorderRadius.circular(
                                  AppTokens.radiusPill,
                                ),
                                border: Border.all(
                                  color: const Color(0xFFCFDDBB),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    _destinationIcon(widget.destinationLabel),
                                    size: 16,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      l10n.pinRequiredToOpen(
                                        widget.destinationLabel,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.bodySmall?.copyWith(
                                        color: AppColors.primary,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),
                          _PinDotsRow(
                            filledCount: _enteredPin.length,
                            maxLength: _maxPinLength,
                            hasError: _errorMessage != null,
                          ),
                          if (_errorMessage != null) ...<Widget>[
                            const SizedBox(height: AppTokens.spaceMd),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppTokens.spaceMd,
                                vertical: AppTokens.spaceSm + 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.dangerSoft,
                                border: Border.all(
                                  color: AppColors.dangerBorder,
                                ),
                                borderRadius: BorderRadius.circular(
                                  AppTokens.radiusMd,
                                ),
                              ),
                              child: Text(
                                _errorMessage!,
                                style: textTheme.bodySmall?.copyWith(
                                  color: AppColors.danger,
                                  fontWeight: FontWeight.w600,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                          const SizedBox(height: 28),
                          // Numeric keypad.
                          _PinKeypad(
                            onDigit: _appendDigit,
                            onClear: _clear,
                            onBackspace: _backspace,
                          ),
                          const SizedBox(height: 28),
                          // Bottom action buttons floating over wave.
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: _BottomActionButton(
                                  key: const ValueKey<String>('pin_cancel_btn'),
                                  label: l10n.actionCancel,
                                  isPrimary: false,
                                  onPressed: _isVerifying
                                      ? null
                                      : () => Navigator.of(context).maybePop(),
                                ),
                              ),
                              const SizedBox(width: AppTokens.cardGap),
                              Expanded(
                                child: _BottomActionButton(
                                  key: const ValueKey<String>('pin_unlock_btn'),
                                  label: l10n.actionUnlock,
                                  icon: canUnlock
                                      ? Icons.lock_open_rounded
                                      : Icons.lock_outline_rounded,
                                  isPrimary: true,
                                  isLoading: _isVerifying,
                                  onPressed: canUnlock
                                      ? () => unawaited(_submit())
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PinDotsRow extends StatelessWidget {
  const _PinDotsRow({
    required this.filledCount,
    required this.maxLength,
    required this.hasError,
  });

  final int filledCount;
  final int maxLength;
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List<Widget>.generate(maxLength, (int index) {
        final isFilled = index < filledCount;
        final isActive = index == filledCount && !hasError;

        final borderColor = hasError
            ? AppColors.dangerBorder
            : isActive
                ? const Color(0xFF7CA961)
                : isFilled
                    ? AppColors.secondary
                    : const Color(0xFFE1E8DA);

        return Expanded(
          child: AnimatedContainer(
            duration: AppTokens.motionFast,
            curve: Curves.easeOut,
            height: 50,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: borderColor,
                width: (isActive || isFilled) ? 1.8 : 1.0,
              ),
              boxShadow: isActive
                  ? <BoxShadow>[
                      BoxShadow(
                        color: AppColors.accent.withValues(alpha: 0.28),
                        blurRadius: 8,
                        spreadRadius: 1,
                      ),
                    ]
                  : <BoxShadow>[
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.04),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
            ),
            child: AnimatedScale(
              scale: isFilled ? 1.0 : 0.0,
              duration: AppTokens.motionFast,
              curve: Curves.easeOutBack,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.primary,
                ),
                child: SizedBox(width: 11, height: 11),
              ),
            ),
          ),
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
        child: _KeypadTile(
          key: ValueKey<String>('pin_key_$digit'),
          onTap: () => onDigit(digit),
          child: Text(
            digit,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
          ),
        ),
      );
    }

    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            digitButton('1'),
            const SizedBox(width: 10),
            digitButton('2'),
            const SizedBox(width: 10),
            digitButton('3'),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            digitButton('4'),
            const SizedBox(width: 10),
            digitButton('5'),
            const SizedBox(width: 10),
            digitButton('6'),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            digitButton('7'),
            const SizedBox(width: 10),
            digitButton('8'),
            const SizedBox(width: 10),
            digitButton('9'),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: _KeypadTile(
                key: const ValueKey<String>('pin_key_clear'),
                backgroundColor: const Color(0xFFE9F0DD),
                borderColor: const Color(0xFFDCE6CE),
                onTap: onClear,
                child: Text(
                  'Clear',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            digitButton('0'),
            const SizedBox(width: 10),
            Expanded(
              child: _KeypadTile(
                key: const ValueKey<String>('pin_key_backspace'),
                backgroundColor: const Color(0xFFE9F0DD),
                borderColor: const Color(0xFFDCE6CE),
                onTap: onBackspace,
                child: const Icon(
                  Icons.backspace_outlined,
                  size: 22,
                  color: AppColors.primary,
                  semanticLabel: 'Back',
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _KeypadTile extends StatefulWidget {
  const _KeypadTile({
    required this.onTap,
    required this.child,
    this.backgroundColor = AppColors.surface,
    this.borderColor = const Color(0xFFE5EAE2),
    super.key,
  });

  final VoidCallback onTap;
  final Widget child;
  final Color backgroundColor;
  final Color borderColor;

  @override
  State<_KeypadTile> createState() => _KeypadTileState();
}

class _KeypadTileState extends State<_KeypadTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _pressed ? 0.95 : 1.0,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOut,
      child: Material(
        color: widget.backgroundColor,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: widget.onTap,
          onHighlightChanged: (bool value) {
            if (_pressed != value) setState(() => _pressed = value);
          },
          child: Container(
            height: 60,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: widget.borderColor),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _BottomActionButton extends StatelessWidget {
  const _BottomActionButton({
    required this.label,
    required this.isPrimary,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
    super.key,
  });

  final String label;
  final bool isPrimary;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final bgColor = isPrimary
        ? (enabled ? AppColors.primary : const Color(0xFF9FB0A4))
        : AppColors.surface;
    final fgColor = isPrimary ? AppColors.textOnAccent : AppColors.primary;

    return SizedBox(
      height: 54,
      child: Material(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onPressed,
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: isPrimary
                  ? null
                  : Border.all(color: const Color(0xFFE1E8DA)),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: AppColors.primary.withValues(
                    alpha: isPrimary && enabled ? 0.16 : 0.04,
                  ),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: isLoading
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: fgColor,
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          if (icon != null) ...<Widget>[
                            Icon(icon, size: 18, color: fgColor),
                            const SizedBox(width: 7),
                          ],
                          Text(
                            label,
                            maxLines: 1,
                            style: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: fgColor,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _PinWavesPainter extends CustomPainter {
  const _PinWavesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Bright soft cream base matching Forest + Sage + Cream theme.
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -0.32),
          radius: 0.92,
          colors: <Color>[AppColors.surface, AppColors.background],
        ).createShader(rect),
    );

    // Top-left sweeping soft sage wave behind back button.
    final tlOuter = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.68, 0)
      ..cubicTo(w * 0.44, h * 0.08, w * 0.24, h * 0.16, 0, h * 0.27)
      ..close();
    canvas.drawPath(
      tlOuter,
      Paint()..color = const Color(0xFFDBE8C8).withValues(alpha: 0.72),
    );

    final tlInner = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.36, 0)
      ..cubicTo(w * 0.22, h * 0.06, w * 0.11, h * 0.11, 0, h * 0.17)
      ..close();
    canvas.drawPath(
      tlInner,
      Paint()..color = AppColors.accent.withValues(alpha: 0.46),
    );

    // Bottom 3-layer lush sage wave sweeping behind Cancel & Unlock.
    final bOuter = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * 0.77)
      ..cubicTo(w * 0.28, h * 0.72, w * 0.56, h * 0.85, w, h * 0.74)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      bOuter,
      Paint()..color = const Color(0xFFE0ECD0).withValues(alpha: 0.88),
    );

    final bMid = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * 0.84)
      ..cubicTo(w * 0.32, h * 0.89, w * 0.64, h * 0.77, w, h * 0.82)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      bMid,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: <Color>[
            const Color(0xFFA9CA8B).withValues(alpha: 0.72),
            const Color(0xFFC5DCAC).withValues(alpha: 0.78),
          ],
        ).createShader(Rect.fromLTWH(0, h * 0.77, w, h * 0.23)),
    );

    final bFront = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * 0.91)
      ..cubicTo(w * 0.36, h * 0.95, w * 0.68, h * 0.84, w, h * 0.89)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      bFront,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: <Color>[
            const Color(0xFF7CA566).withValues(alpha: 0.62),
            const Color(0xFF9EB47F).withValues(alpha: 0.66),
          ],
        ).createShader(Rect.fromLTWH(0, h * 0.84, w, h * 0.16)),
    );
  }

  @override
  bool shouldRepaint(covariant _PinWavesPainter oldDelegate) => false;
}
