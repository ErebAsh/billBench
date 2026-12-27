// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/accessibility_semantics.dart';
import 'package:billbench/app/tokens.dart';
import 'package:flutter/material.dart';

/// Shared bright-shop scaffold wrapper enforcing consistent margins, flat
/// seamless app bars, accessibility focus order, and optional persistent CTAs.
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

    final scaffoldTheme = Theme.of(context);
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Scaffold(
        backgroundColor: scaffoldTheme.scaffoldBackgroundColor,
        appBar: AppBar(
          backgroundColor: scaffoldTheme.scaffoldBackgroundColor,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          shape: const Border(),
          title: FocusTraversalOrder(
            order: const NumericFocusOrder(1.0),
            child: Semantics(
              header: true,
              label: title,
              child: Text(title),
            ),
          ),
          actions: actions,
          leading: leading,
          automaticallyImplyLeading: automaticallyImplyLeading,
        ),
        body: SafeArea(
          bottom: bottomCta == null,
          child: SemanticFocusSection(
            label: '$title content',
            order: 2.0,
            child: content,
          ),
        ),
        bottomNavigationBar: bottomCta == null
            ? null
            : FocusTraversalOrder(
                order: const NumericFocusOrder(3.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scaffoldTheme.colorScheme.surface,
                    border: Border(
                      top: BorderSide(
                        color: scaffoldTheme.colorScheme.outlineVariant,
                        width: AppTokens.borderWidth,
                      ),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Semantics(
                      container: true,
                      label: '$title primary action',
                      child: Padding(
                        padding: const EdgeInsets.all(AppTokens.screenMargin),
                        child: bottomCta,
                      ),
                    ),
                  ),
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
