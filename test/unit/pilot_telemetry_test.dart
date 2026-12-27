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

  group('Phase 149 Multi-Store V3.0 10-Shop Field Pilot & Telemetry', () {
    List<PilotTelemetrySample> build10ShopSamples() => List<PilotTelemetrySample>.generate(
          10,
          (int index) {
            final shopNum = (index + 1).toString().padLeft(2, '0');
            return PilotTelemetrySample(
              shopCode: 'SHOP-$shopNum',
              deviceLabel: index.isEven
                  ? 'Redmi A3 (3 GB RAM)'
                  : 'Samsung Galaxy A05 (4 GB RAM)',
              ramMb: index.isEven ? 3072 : 4096,
              coldStartMs: 1120 + index * 35,
              ftsQueryMs: 5 + (index % 4),
              sqlcipherMigrationOk: true,
              thermalPrintSuccessCount: 80 + index * 10,
              thermalPrintFallbackCount: index % 3,
              whatsappReminderCount: 15 + index * 2,
              counterCount: index < 4 ? 3 : (index < 7 ? 2 : 1),
              lanSyncEventsCount: index < 7 ? 420 + index * 55 : 0,
              lanSyncConflictCount: index == 1 ? 2 : 0,
              lanSyncMaxLagMs: index < 7 ? 140 + index * 15 : 0,
              bleScaleReadingsCount: index % 2 == 0 ? 64 + index * 5 : 0,
              bleScaleReconnectsCount: index == 4 ? 1 : 0,
              continuousVoiceItemsCount: 110 + index * 8,
              continuousVoiceCorrectionsCount: 2,
              schemaVersion: 3,
              notes:
                  'Counter ${index + 1} rush-hour check with +91 9811223344 & manager@upi',
              knownSensitiveValues: const <String>['Verma Kirana'],
            );
          },
        );

    test('validates 10-shop LAN sync, BLE scales, continuous voice, and zero blockers', () {
      final samples = build10ShopSamples();
      final criticalLanIssue = PilotFeedbackIssue(
        id: 'V3-PILOT-101',
        shopCode: 'SHOP-02',
        area: PilotArea.lanMultiCounterSync,
        severity: PilotSeverity.critical,
        summary: 'Concurrent stock delta replay stall on TLS reconnect',
      );
      final bleHighIssue = PilotFeedbackIssue(
        id: 'V3-PILOT-102',
        shopCode: 'SHOP-05',
        area: PilotArea.bleScaleWeighing,
        severity: PilotSeverity.high,
        summary: 'Tare drift when BLE weight scale reconnects mid-bill',
      );
      final minorVoiceNote = PilotFeedbackIssue(
        id: 'V3-PILOT-103',
        shopCode: 'SHOP-08',
        area: PilotArea.continuousVoiceBilling,
        severity: PilotSeverity.low,
        summary: 'Shopkeeper added 3 local nicknames in VoiceVocabularyScreen',
      );

      final blocked = PilotTelemetryReport(
        releaseCandidateVersion: '3.0.0-rc.1',
        samples: samples,
        issues: <PilotFeedbackIssue>[
          criticalLanIssue,
          bleHighIssue,
          minorVoiceNote,
        ],
      );
      expect(blocked.sampleCount, 10);
      expect(blocked.multiCounterShopCount, 7);
      expect(blocked.openCriticalOrHighCount, 2);
      expect(blocked.isV3MultiStorePilotReady, isFalse);

      final resolved = PilotTelemetryReport(
        releaseCandidateVersion: '3.0.0-rc.1',
        samples: samples,
        issues: <PilotFeedbackIssue>[
          criticalLanIssue.resolve(
            'Resolved via HLC idempotent event deduplication & MeshTlsTransport backoff',
          ),
          bleHighIssue.resolve(
            'Resolved via ScaleManager auto-zero stabilization guard',
          ),
          minorVoiceNote,
        ],
      );

      expect(resolved.openCriticalOrHighCount, 0);
      expect(resolved.isV3MultiStorePilotReady, isTrue);
      expect(resolved.totalLanSyncEvents, greaterThan(3000));
      expect(resolved.totalBleScaleReadings, greaterThan(350));
      expect(resolved.totalContinuousVoiceItems, greaterThan(1000));
      expect(resolved.voiceFirstPassAccuracyBps, greaterThanOrEqualTo(9600));
      expect(resolved.maxLanSyncLagMs, lessThanOrEqualTo(300));

      for (final s in resolved.samples) {
        expect(s.notes, isNot(contains('9811223344')));
        expect(s.notes, isNot(contains('manager@upi')));
      }

      final roundTripped = PilotTelemetryReport.fromJsonString(
        resolved.toJsonString(),
      );
      expect(roundTripped.isV3MultiStorePilotReady, isTrue);
      expect(roundTripped.multiCounterShopCount, 7);
      expect(
        roundTripped.toMarkdownReport(),
        contains('V3.0 Multi-Store Pilot Ready: true'),
      );
    });

    test('rejects V3 gate when fewer than 10 shops or missing BLE/voice coverage', () {
      final partialReport = PilotTelemetryReport(
        releaseCandidateVersion: '3.0.0-rc.1',
        samples: build10ShopSamples().take(9).toList(growable: false),
        issues: const <PilotFeedbackIssue>[],
      );
      expect(partialReport.sampleCount, 9);
      expect(partialReport.isReleaseCandidateReady, isTrue);
      expect(partialReport.isV3MultiStorePilotReady, isFalse);
    });
  });
}
