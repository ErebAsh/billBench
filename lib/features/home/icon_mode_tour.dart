// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/tokens.dart';
import 'package:flutter/material.dart';

class _TourStep {
  const _TourStep({
    required this.icon,
    required this.title,
    required this.voicePrompt,
  });

  final IconData icon;
  final String title;
  final String voicePrompt;
}

/// 3-step visual + TTS audio walkthrough for helpers using Icon Mode.
class IconModeTour extends StatefulWidget {
  const IconModeTour({
    super.key,
    required this.onSpeak,
    required this.onComplete,
  });

  final ValueChanged<String> onSpeak;
  final VoidCallback onComplete;

  @override
  State<IconModeTour> createState() => _IconModeTourState();
}

class _IconModeTourState extends State<IconModeTour> {
  static const List<_TourStep> _steps = [
    _TourStep(
      icon: Icons.grid_view_rounded,
      title: '1. Tap product pictures',
      voicePrompt: 'Tap product pictures to add items to the bill.',
    ),
    _TourStep(
      icon: Icons.scale_outlined,
      title: '2. Choose weight or ₹',
      voicePrompt: 'Choose the weight or rupee amount.',
    ),
    _TourStep(
      icon: Icons.payments_outlined,
      title: '3. Tap Pay to finish',
      voicePrompt: 'Tap Pay to finish with Cash, UPI, or Khata.',
    ),
  ];

  int _index = 0;

  @override
  void initState() {
    super.initState();
    widget.onSpeak(_steps[0].voicePrompt);
  }

  void _next() {
    if (_index < _steps.length - 1) {
      setState(() => _index++);
      widget.onSpeak(_steps[_index].voicePrompt);
    } else {
      widget.onComplete();
    }
  }

  @override
  Widget build(BuildContext context) {
    final step = _steps[_index];
    final isLast = _index == _steps.length - 1;

    return Card(
      key: const Key('icon_mode_tour_card'),
      elevation: 0,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.borderSubtle),
      ),
      margin: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(step.icon, size: 56),
            const SizedBox(height: 12),
            Text(
              step.title,
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(step.voicePrompt, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: widget.onComplete,
                  child: const Text('Skip'),
                ),
                FilledButton(
                  onPressed: _next,
                  child: Text(isLast ? 'Done' : 'Next'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
