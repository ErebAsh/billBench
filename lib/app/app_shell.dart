// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/tokens.dart';
import 'package:flutter/material.dart';

/// Shared bright-shop scaffold wrapper enforcing consistent margins, flat
/// bordered app bars, and optional persistent bottom call-to-action bars.
class AppShell extends StatelessWidget {
  const AppShell({
    required this.title,
    required this.body,
    this.actions,
    this.leading,
    this.bottomCta,
    this.useScreenPadding = true,
    this.automaticallyImplyLeading = true,
    super.key,
  });

  final String title;
  final Widget body;
  final List<Widget>? actions;
  final Widget? leading;
  final Widget? bottomCta;
  final bool useScreenPadding;
  final bool automaticallyImplyLeading;

  @override
  Widget build(BuildContext context) {
    final content = useScreenPadding
        ? Padding(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            child: body,
          )
        : body;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(title),
        actions: actions,
        leading: leading,
        automaticallyImplyLeading: automaticallyImplyLeading,
      ),
      body: SafeArea(
        bottom: bottomCta == null,
        child: content,
      ),
      bottomNavigationBar: bottomCta == null
          ? null
          : DecoratedBox(
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(
                  top: BorderSide(
                    color: AppColors.borderSubtle,
                    width: AppTokens.borderWidth,
                  ),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(AppTokens.screenMargin),
                  child: bottomCta,
                ),
              ),
            ),
    );
  }
}

/// Clean placeholder body used by route targets prior to feature screen wiring.
class RoutePlaceholderBody extends StatelessWidget {
  const RoutePlaceholderBody({
    required this.screenTitle,
    required this.subtitle,
    super.key,
  });

  final String screenTitle;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            screenTitle,
            style: textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Text(
            subtitle,
            style: textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
