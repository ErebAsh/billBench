// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Displays app version, AGPL-3.0 license & source URL, DPDP privacy notice,
/// and speech/UPI disclosures (`ADR-012`, `SECURITY.md §5`, Screen 12C).
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  static const String appVersionLabel = 'BillBench v1.0.0';
  static const String sourceRepositoryUrl = 'https://github.com/ErebAsh/BillBench';
  static const String licenseLabel = 'GNU AGPL-3.0-or-later';

  Future<void> _copySourceUrl(BuildContext context) async {
    await Clipboard.setData(const ClipboardData(text: sourceRepositoryUrl));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Source repository URL copied.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final l10n = context.l10n;

    return AppShell(
      title: l10n.aboutTitle,
      useScreenPadding: false,
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.screenMargin),
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    appVersionLabel,
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceXs),
                  Text(
                    'Offline voice, barcode & khata counter app for small shops.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const Divider(height: AppTokens.spaceLg),
                  _InfoRow(label: l10n.aboutLicenseLabel, value: licenseLabel),
                  const SizedBox(height: AppTokens.spaceSm),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              l10n.aboutSourceRepoLabel,
                              style: textTheme.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            const SelectableText(
                              sourceRepositoryUrl,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: const ValueKey<String>('about_copy_source_btn'),
                        tooltip: 'Copy repository link',
                        onPressed: () => unawaited(_copySourceUrl(context)),
                        icon: const Icon(Icons.copy_outlined),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppTokens.cardGap),
          _AboutNoticeCard(
            title: l10n.aboutPrivacyTitle,
            bullets: const <String>[
              '100% local on-device SQLite storage; zero remote cloud servers, ads, or user accounts.',
              'Zero voice audio recordings saved to disk during push-to-talk billing.',
              SpeechRecognizerService.defaultOnlineFallbackNotice,
              'Data minimization & erasure: Customer phone numbers remain optional and personal records can be erased permanently once Khata dues are settled to ₹0.',
            ],
          ),
          const SizedBox(height: AppTokens.cardGap),
          _AboutNoticeCard(
            title: l10n.aboutComplianceTitle,
            bullets: <String>[
              'BillBench generates standard NPCI UPI Intent links/QRs and requires manual shopkeeper confirmation. It never holds funds, settles payments, or calculates loan interest.',
              'Shops printing pre-packed weight labels remain responsible for verifying local Legal Metrology / FSSAI packaging rules.',
              'Free & Open Source software released under GNU AGPL-3.0-or-later. Customer receipts display BillBench branding without license badges.',
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: textTheme.bodyMedium?.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(width: AppTokens.spaceMd),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _AboutNoticeCard extends StatelessWidget {
  const _AboutNoticeCard({
    required this.title,
    required this.bullets,
  });

  final String title;
  final List<String> bullets;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              title,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            ...bullets.map(
              (String item) => Padding(
                padding: const EdgeInsets.only(bottom: AppTokens.spaceSm),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Icon(
                        Icons.circle,
                        size: 6,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: AppTokens.spaceSm),
                    Expanded(
                      child: Text(
                        item,
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textPrimary,
                          height: 1.45,
                        ),
                      ),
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
