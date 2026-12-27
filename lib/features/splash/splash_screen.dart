// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:math' as math;

import 'package:billbench/app/tokens.dart';
import 'package:flutter/material.dart';

/// Animated brand launch screen matching the Forest Green + Sage + Cream
/// design system. Runs [onInitialize] in parallel with smooth entrance and
/// ambient animations, invoking [onReady] only after initialization completes.
class SplashScreen extends StatefulWidget {
  const SplashScreen({
    this.onInitialize,
    this.onReady,
    this.tagline = 'Shop  ·  Bill  ·  Manage',
    this.minLogoEntrance = const Duration(milliseconds: 1600),
    super.key,
  });

  /// Asynchronous app startup task (database open, config check, etc.).
  final Future<void> Function()? onInitialize;

  /// Called once [onInitialize] completes and [minLogoEntrance] has elapsed.
  final VoidCallback? onReady;

  final String tagline;
  final Duration minLogoEntrance;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  static const String _logoAsset = 'assets/icons/billbench_logo.png';

  late final AnimationController _entranceController;
  late final AnimationController _progressController;
  late final AnimationController _waveController;

  late final Animation<double> _logoOpacity;
  late final Animation<double> _logoScale;
  late final Animation<Offset> _logoSlide;

  late final Animation<double> _wordmarkOpacity;
  late final Animation<Offset> _wordmarkSlide;

  late final Animation<double> _taglineOpacity;
  late final Animation<Offset> _taglineSlide;

  late final Animation<double> _loaderOpacity;

  bool _didFinish = false;

  @override
  void initState() {
    super.initState();

    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1150),
    );

    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1650),
    )..repeat();

    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5200),
    )..repeat(reverse: true);

    // Keep logo visible immediately on handoff from native splash; settle smoothly.
    final logoCurve = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
    );
    _logoOpacity = Tween<double>(begin: 1.0, end: 1.0).animate(logoCurve);
    _logoScale = Tween<double>(begin: 0.94, end: 1.0).animate(logoCurve);
    _logoSlide = Tween<Offset>(
      begin: const Offset(0, 0.04),
      end: Offset.zero,
    ).animate(logoCurve);

    // Wordmark fades & slides slightly after the logo begins entering.
    final wordmarkCurve = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.32, 0.78, curve: Curves.easeOutCubic),
    );
    _wordmarkOpacity =
        Tween<double>(begin: 0.0, end: 1.0).animate(wordmarkCurve);
    _wordmarkSlide = Tween<Offset>(
      begin: const Offset(0, 0.22),
      end: Offset.zero,
    ).animate(wordmarkCurve);

    // Tagline follows shortly after the wordmark.
    final taglineCurve = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.54, 0.96, curve: Curves.easeOutCubic),
    );
    _taglineOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(taglineCurve);
    _taglineSlide = Tween<Offset>(
      begin: const Offset(0, 0.25),
      end: Offset.zero,
    ).animate(taglineCurve);

    _loaderOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.45, 0.90, curve: Curves.easeOut),
      ),
    );

    unawaited(_entranceController.forward());
    unawaited(_runStartupSequence());
  }

  Future<void> _runStartupSequence() async {
    final initFuture = widget.onInitialize?.call() ?? Future<void>.value();
    final minDelay = widget.minLogoEntrance == Duration.zero
        ? Future<void>.value()
        : Future<void>.delayed(widget.minLogoEntrance);

    await Future.wait<void>(<Future<void>>[initFuture, minDelay]);
    if (!mounted || _didFinish) return;
    _didFinish = true;
    widget.onReady?.call();
  }

  @override
  void dispose() {
    _entranceController.dispose();
    _progressController.dispose();
    _waveController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final shortest = math.min(
            constraints.maxWidth,
            constraints.maxHeight,
          );
          final logoSize = (shortest * 0.40).clamp(112.0, 196.0);
          final wordmarkSize = (shortest * 0.115).clamp(32.0, 48.0);
          final taglineSize = (shortest * 0.044).clamp(13.0, 18.0);
          final loaderWidth = (constraints.maxWidth * 0.56).clamp(180.0, 260.0);

          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              // Soft pale-cream radial glow + animated botanical corner waves.
              RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _waveController,
                  builder: (BuildContext context, Widget? _) {
                    return CustomPaint(
                      painter: _SplashWavesPainter(
                        progress: _waveController.value,
                      ),
                    );
                  },
                ),
              ),
              SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.spaceXl,
                      vertical: AppTokens.spaceLg,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        FadeTransition(
                          opacity: _logoOpacity,
                          child: SlideTransition(
                            position: _logoSlide,
                            child: ScaleTransition(
                              scale: _logoScale,
                              child: SizedBox(
                                width: logoSize,
                                height: logoSize * 0.89,
                                child: Image.asset(
                                  _logoAsset,
                                  key: const ValueKey<String>('splash_logo_img'),
                                  fit: BoxFit.contain,
                                  filterQuality: FilterQuality.medium,
                                  semanticLabel: 'BillBench Logo',
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: (shortest * 0.045).clamp(12.0, 22.0)),
                        FadeTransition(
                          opacity: _wordmarkOpacity,
                          child: SlideTransition(
                            position: _wordmarkSlide,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: RichText(
                                key: const ValueKey<String>(
                                  'splash_wordmark_text',
                                ),
                                text: TextSpan(
                                  style: TextStyle(
                                    fontFamily: 'NotoSans',
                                    fontFamilyFallback: const <String>[
                                      'NotoSansDevanagari',
                                    ],
                                    fontSize: wordmarkSize,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.8,
                                    height: 1.05,
                                  ),
                                  children: const <TextSpan>[
                                    TextSpan(
                                      text: 'Bill',
                                      style: TextStyle(
                                        color: AppColors.primary,
                                      ),
                                    ),
                                    TextSpan(
                                      text: 'Bench',
                                      style: TextStyle(
                                        color: AppColors.secondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: (shortest * 0.025).clamp(8.0, 14.0)),
                        FadeTransition(
                          opacity: _taglineOpacity,
                          child: SlideTransition(
                            position: _taglineSlide,
                            child: Text(
                              widget.tagline,
                              key: const ValueKey<String>('splash_tagline_text'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'NotoSans',
                                fontFamilyFallback: const <String>[
                                  'NotoSansDevanagari',
                                ],
                                fontSize: taglineSize,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 1.2,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: (shortest * 0.11).clamp(28.0, 52.0)),
                        FadeTransition(
                          opacity: _loaderOpacity,
                          child: _GlowingProgressBar(
                            key: const ValueKey<String>('splash_loading_bar'),
                            animation: _progressController,
                            width: loaderWidth,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _GlowingProgressBar extends StatelessWidget {
  const _GlowingProgressBar({
    required this.animation,
    required this.width,
    super.key,
  });

  final Animation<double> animation;
  final double width;

  @override
  Widget build(BuildContext context) {
    const height = 10.0;
    return Semantics(
      label: 'Initializing BillBench',
      child: SizedBox(
        width: width,
        height: 28,
        child: Center(
          child: AnimatedBuilder(
            animation: animation,
            builder: (BuildContext context, Widget? _) {
              final t = Curves.easeInOutCubic.transform(animation.value);
              return CustomPaint(
                size: Size(width, height),
                painter: _GlowingProgressPainter(progress: t),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _GlowingProgressPainter extends CustomPainter {
  const _GlowingProgressPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    final trackRect = Offset.zero & size;
    final trackRRect = RRect.fromRectAndRadius(trackRect, radius);

    // Pale cream rounded track.
    canvas.drawRRect(
      trackRRect,
      Paint()..color = AppColors.cream.withValues(alpha: 0.72),
    );

    // Smooth left-to-right active sweep segment without fake percentage.
    final segmentWidth = size.width * 0.56;
    final travel = size.width + segmentWidth * 0.35;
    final rawRight = progress * travel;
    final fillRight = rawRight.clamp(size.height, size.width);
    final fillLeft = (rawRight - segmentWidth).clamp(0.0, size.width);

    if (fillRight <= fillLeft) return;

    canvas.save();
    canvas.clipRRect(trackRRect);

    final fillRect = Rect.fromLTRB(fillLeft, 0, fillRight, size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(fillRect, radius),
      Paint()
        ..shader = const LinearGradient(
          colors: <Color>[
            AppColors.primary,
            AppColors.secondary,
            AppColors.accent,
          ],
          stops: <double>[0.0, 0.72, 1.0],
        ).createShader(fillRect),
    );
    canvas.restore();

    // Subtle glowing orb at the leading edge of progress.
    final orbX = fillRight.clamp(size.height / 2, size.width - size.height / 2);
    final orbCenter = Offset(orbX, size.height / 2);

    canvas.drawCircle(
      orbCenter,
      11.5,
      Paint()
        ..color = AppColors.accent.withValues(alpha: 0.42)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawCircle(
      orbCenter,
      5.2,
      Paint()..color = AppColors.surface,
    );
    canvas.drawCircle(
      orbCenter,
      5.2,
      Paint()
        ..color = AppColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant _GlowingProgressPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _SplashWavesPainter extends CustomPainter {
  const _SplashWavesPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final drift = (progress - 0.5) * 14.0;
    final pulse = 0.92 + (math.sin(progress * math.pi) * 0.08);

    // Subtle warm radial glow behind centered logo.
    final bgRect = Offset.zero & size;
    canvas.drawRect(
      bgRect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -0.05),
          radius: 0.78,
          colors: <Color>[
            AppColors.surface,
            AppColors.background,
          ],
        ).createShader(bgRect),
    );

    // Top-left soft layered sage waves.
    final tlOuter = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.52, 0)
      ..cubicTo(
        w * 0.40 + drift * 0.5,
        h * 0.08,
        w * 0.16,
        h * 0.14 + drift * 0.4,
        0,
        h * 0.24,
      )
      ..close();
    canvas.drawPath(
      tlOuter,
      Paint()..color = AppColors.cream.withValues(alpha: 0.48 * pulse),
    );

    final tlInner = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.30, 0)
      ..cubicTo(
        w * 0.22 - drift * 0.4,
        h * 0.06,
        w * 0.10,
        h * 0.09 + drift * 0.3,
        0,
        h * 0.14,
      )
      ..close();
    canvas.drawPath(
      tlInner,
      Paint()..color = AppColors.accent.withValues(alpha: 0.30 * pulse),
    );

    // Bottom-right pale cream outer wave.
    final brPale = Path()
      ..moveTo(w, h)
      ..lineTo(w * 0.10, h)
      ..cubicTo(
        w * 0.28 + drift,
        h * 0.89,
        w * 0.58,
        h * 0.90 - drift * 0.5,
        w * 0.82,
        h * 0.75 + drift * 0.3,
      )
      ..quadraticBezierTo(w * 0.92, h * 0.69, w, h * 0.68)
      ..close();
    canvas.drawPath(
      brPale,
      Paint()..color = AppColors.cream.withValues(alpha: 0.65 * pulse),
    );

    // Bottom-right sage mid wave.
    final brSage = Path()
      ..moveTo(w, h)
      ..lineTo(w * 0.36, h)
      ..cubicTo(
        w * 0.52 - drift * 0.6,
        h * 0.91,
        w * 0.72,
        h * 0.88 + drift * 0.4,
        w * 0.90,
        h * 0.79,
      )
      ..quadraticBezierTo(w * 0.96, h * 0.76, w, h * 0.75)
      ..close();
    canvas.drawPath(
      brSage,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            AppColors.accent.withValues(alpha: 0.62 * pulse),
            AppColors.secondary.withValues(alpha: 0.48 * pulse),
          ],
        ).createShader(Rect.fromLTWH(w * 0.35, h * 0.75, w * 0.65, h * 0.25)),
    );

    // Bottom-right deep muted forest foreground wave.
    final brDeep = Path()
      ..moveTo(w, h)
      ..lineTo(w * 0.54, h)
      ..cubicTo(
        w * 0.68 + drift * 0.5,
        h * 0.93,
        w * 0.82,
        h * 0.91 - drift * 0.3,
        w,
        h * 0.84,
      )
      ..close();
    canvas.drawPath(
      brDeep,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            AppColors.secondary.withValues(alpha: 0.82),
            AppColors.primary.withValues(alpha: 0.76),
          ],
        ).createShader(Rect.fromLTWH(w * 0.54, h * 0.84, w * 0.46, h * 0.16)),
    );
  }

  @override
  bool shouldRepaint(covariant _SplashWavesPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
