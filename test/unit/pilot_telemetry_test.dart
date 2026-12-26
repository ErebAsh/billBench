// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/services/telemetry/pilot_telemetry_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 99 PilotTelemetryReport & PII Safety', () {
    test('scrubs customer names, phone numbers, and UPI IDs from pilot logs',
        () {
      final sample = PilotTelemetrySample(
        shopCode: 'SHOP-01',
        deviceLabel: 'Redmi A2 (2 GB RAM)',
        ramMb: 2048,
        coldStartMs: 1420,
        ftsQueryMs: 7,
        sqlcipherMigrationOk: true,
        thermalPrintSuccessCount: 38,
        thermalPrintFallbackCount: 2,
        whatsappReminderCount: 9,
        notes:
            'Customer Ramesh Verma (+91 9876543210) checked bill via shop@upi',
        knownSensitiveValues: const <String>['Ramesh Verma'],
      );

      expect(sample.notes, isNot(contains('Ramesh Verma')));
      expect(sample.notes, isNot(contains('9876543210')));
      expect(sample.notes, isNot(contains('shop@upi')));
      expect(sample.notes, contains('[REDACTED]'));
      expect(sample.notes, contains('[PHONE]'));
      expect(sample.notes, contains('[VPA]'));

      final issue = PilotFeedbackIssue(
        id: 'PILOT-01',
        shopCode: 'SHOP-01',
        area: PilotArea.khataReminders,
        severity: PilotSeverity.medium,
        summary: 'Slow WhatsApp share for 9988776655',
      );
      expect(issue.summary, isNot(contains('9988776655')));
      expect(issue.summary, contains('[PHONE]'));
    });

    test(
      'enforces zero open Critical/High blocker gate and supports JSON/Markdown round-trip',
      () {
        final openBlocker = PilotFeedbackIssue(
          id: 'PILOT-02',
          shopCode: 'SHOP-02',
          area: PilotArea.thermalPrintQueue,
          severity: PilotSeverity.high,
          summary: 'Bluetooth socket stalled on reconnect after paper jam',
        );
        final minorIssue = PilotFeedbackIssue(
          id: 'PILOT-03',
          shopCode: 'SHOP-01',
          area: PilotArea.lowRamPerformance,
          severity: PilotSeverity.low,
          summary: 'Minor keyboard delay on first boot',
        );

        final samples = <PilotTelemetrySample>[
          PilotTelemetrySample(
            shopCode: 'SHOP-01',
            deviceLabel: 'Redmi A2 (2 GB RAM)',
            ramMb: 2048,
            coldStartMs: 1380,
            ftsQueryMs: 6,
            sqlcipherMigrationOk: true,
            thermalPrintSuccessCount: 40,
            thermalPrintFallbackCount: 1,
            whatsappReminderCount: 12,
          ),
          PilotTelemetrySample(
            shopCode: 'SHOP-02',
            deviceLabel: 'Moto E13 (2 GB RAM)',
            ramMb: 2048,
            coldStartMs: 1640,
            ftsQueryMs: 8,
            sqlcipherMigrationOk: true,
            thermalPrintSuccessCount: 25,
            thermalPrintFallbackCount: 3,
            whatsappReminderCount: 7,
          ),
        ];

        final blockedReport = PilotTelemetryReport(
          releaseCandidateVersion: '2.0.0-rc.1',
          samples: samples,
          issues: <PilotFeedbackIssue>[openBlocker, minorIssue],
        );
        expect(blockedReport.openCriticalOrHighCount, 1);
        expect(blockedReport.isReleaseCandidateReady, isFalse);

        final resolvedReport = PilotTelemetryReport(
          releaseCandidateVersion: '2.0.0-rc.1',
          samples: samples,
          issues: <PilotFeedbackIssue>[
            openBlocker.resolve('Queued retry + auto A4 fallback verified'),
            minorIssue,
          ],
        );
        expect(resolvedReport.openCriticalOrHighCount, 0);
        expect(resolvedReport.isReleaseCandidateReady, isTrue);
        expect(resolvedReport.maxColdStartMs, 1640);
        expect(resolvedReport.totalPrintSuccesses, 65);
        expect(resolvedReport.totalPrintFallbacks, 4);
        expect(resolvedReport.totalWhatsappReminders, 19);

        final roundTripped =
            PilotTelemetryReport.fromJsonString(resolvedReport.toJsonString());
        expect(roundTripped.isReleaseCandidateReady, isTrue);
        expect(roundTripped.sampleCount, 2);
        expect(roundTripped.issues.first.status, PilotIssueStatus.resolved);

        final markdown = roundTripped.toMarkdownReport();
        expect(markdown, contains('2.0.0-rc.1'));
        expect(markdown, contains('Open Critical/High Blockers: 0'));
        expect(markdown, contains('GA Release Gate Ready: true'));
      },
    );
  });
}
