// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/logging/pii_scrubber.dart';

/// Product areas tracked during V2.0 and V3.0 shop pilots (`Phase 99`, `Phase 149`).
enum PilotArea {
  sqlcipherMigration,
  thermalPrintQueue,
  khataReminders,
  voiceBilling,
  lowRamPerformance,
  lanMultiCounterSync,
  bleScaleWeighing,
  continuousVoiceBilling,
  rbacAndApprovals,
  accessibilityAaa,
  other,
}

/// Issue triage severity matching release-gate rules (`Critical`/`High` block GA).
enum PilotSeverity {
  critical,
  high,
  medium,
  low,
}

/// Resolution state for pilot field feedback items.
enum PilotIssueStatus {
  open,
  resolved,
}

/// Anonymized single-device field telemetry sample captured during pilot runs.
class PilotTelemetrySample {
  PilotTelemetrySample({
    required this.shopCode,
    required this.deviceLabel,
    required this.ramMb,
    required this.coldStartMs,
    required this.ftsQueryMs,
    required this.sqlcipherMigrationOk,
    this.thermalPrintSuccessCount = 0,
    this.thermalPrintFallbackCount = 0,
    this.whatsappReminderCount = 0,
    this.counterCount = 1,
    this.lanSyncEventsCount = 0,
    this.lanSyncConflictCount = 0,
    this.lanSyncMaxLagMs = 0,
    this.bleScaleReadingsCount = 0,
    this.bleScaleReconnectsCount = 0,
    this.continuousVoiceItemsCount = 0,
    this.continuousVoiceCorrectionsCount = 0,
    this.schemaVersion = 3,
    String? notes,
    Iterable<String> knownSensitiveValues = const <String>[],
  })  : assert(ramMb >= 256),
        assert(coldStartMs >= 0),
        assert(ftsQueryMs >= 0),
        assert(thermalPrintSuccessCount >= 0),
        assert(thermalPrintFallbackCount >= 0),
        assert(whatsappReminderCount >= 0),
        assert(counterCount >= 1),
        assert(lanSyncEventsCount >= 0),
        assert(lanSyncConflictCount >= 0),
        assert(lanSyncMaxLagMs >= 0),
        assert(bleScaleReadingsCount >= 0),
        assert(bleScaleReconnectsCount >= 0),
        assert(continuousVoiceItemsCount >= 0),
        assert(continuousVoiceCorrectionsCount >= 0),
        notes = notes == null || notes.trim().isEmpty
            ? null
            : PiiScrubber.scrub(
                notes.trim(),
                knownSensitiveValues: knownSensitiveValues,
              );

  factory PilotTelemetrySample.fromJson(Map<String, dynamic> json) {
    return PilotTelemetrySample(
      shopCode: json['shopCode'] as String,
      deviceLabel: json['deviceLabel'] as String,
      ramMb: json['ramMb'] as int,
      coldStartMs: json['coldStartMs'] as int,
      ftsQueryMs: json['ftsQueryMs'] as int,
      sqlcipherMigrationOk: json['sqlcipherMigrationOk'] as bool,
      thermalPrintSuccessCount:
          (json['thermalPrintSuccessCount'] as int?) ?? 0,
      thermalPrintFallbackCount:
          (json['thermalPrintFallbackCount'] as int?) ?? 0,
      whatsappReminderCount: (json['whatsappReminderCount'] as int?) ?? 0,
      counterCount: (json['counterCount'] as int?) ?? 1,
      lanSyncEventsCount: (json['lanSyncEventsCount'] as int?) ?? 0,
      lanSyncConflictCount: (json['lanSyncConflictCount'] as int?) ?? 0,
      lanSyncMaxLagMs: (json['lanSyncMaxLagMs'] as int?) ?? 0,
      bleScaleReadingsCount: (json['bleScaleReadingsCount'] as int?) ?? 0,
      bleScaleReconnectsCount: (json['bleScaleReconnectsCount'] as int?) ?? 0,
      continuousVoiceItemsCount:
          (json['continuousVoiceItemsCount'] as int?) ?? 0,
      continuousVoiceCorrectionsCount:
          (json['continuousVoiceCorrectionsCount'] as int?) ?? 0,
      schemaVersion: (json['schemaVersion'] as int?) ?? 3,
      notes: json['notes'] as String?,
    );
  }

  final String shopCode;
  final String deviceLabel;
  final int ramMb;
  final int coldStartMs;
  final int ftsQueryMs;
  final bool sqlcipherMigrationOk;
  final int thermalPrintSuccessCount;
  final int thermalPrintFallbackCount;
  final int whatsappReminderCount;
  final int counterCount;
  final int lanSyncEventsCount;
  final int lanSyncConflictCount;
  final int lanSyncMaxLagMs;
  final int bleScaleReadingsCount;
  final int bleScaleReconnectsCount;
  final int continuousVoiceItemsCount;
  final int continuousVoiceCorrectionsCount;
  final int schemaVersion;
  final String? notes;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'shopCode': shopCode,
        'deviceLabel': deviceLabel,
        'ramMb': ramMb,
        'coldStartMs': coldStartMs,
        'ftsQueryMs': ftsQueryMs,
        'sqlcipherMigrationOk': sqlcipherMigrationOk,
        'thermalPrintSuccessCount': thermalPrintSuccessCount,
        'thermalPrintFallbackCount': thermalPrintFallbackCount,
        'whatsappReminderCount': whatsappReminderCount,
        'counterCount': counterCount,
        'lanSyncEventsCount': lanSyncEventsCount,
        'lanSyncConflictCount': lanSyncConflictCount,
        'lanSyncMaxLagMs': lanSyncMaxLagMs,
        'bleScaleReadingsCount': bleScaleReadingsCount,
        'bleScaleReconnectsCount': bleScaleReconnectsCount,
        'continuousVoiceItemsCount': continuousVoiceItemsCount,
        'continuousVoiceCorrectionsCount': continuousVoiceCorrectionsCount,
        'schemaVersion': schemaVersion,
        if (notes != null) 'notes': notes,
      };
}

/// PII-scrubbed issue entry logged from pilot feedback.
class PilotFeedbackIssue {
  PilotFeedbackIssue({
    required this.id,
    required this.shopCode,
    required this.area,
    required this.severity,
    required String summary,
    this.status = PilotIssueStatus.open,
    String? resolutionNotes,
    Iterable<String> knownSensitiveValues = const <String>[],
  })  : summary = PiiScrubber.scrub(
          summary.trim(),
          knownSensitiveValues: knownSensitiveValues,
        ),
        resolutionNotes =
            resolutionNotes == null || resolutionNotes.trim().isEmpty
                ? null
                : PiiScrubber.scrub(
                    resolutionNotes.trim(),
                    knownSensitiveValues: knownSensitiveValues,
                  ) {
    if (id.trim().isEmpty || shopCode.trim().isEmpty || this.summary.isEmpty) {
      throw const ValidationFailure(
        'Pilot issue id, shopCode, and summary are required.',
      );
    }
  }

  factory PilotFeedbackIssue.fromJson(Map<String, dynamic> json) {
    return PilotFeedbackIssue(
      id: json['id'] as String,
      shopCode: json['shopCode'] as String,
      area: PilotArea.values.byName(json['area'] as String),
      severity: PilotSeverity.values.byName(json['severity'] as String),
      summary: json['summary'] as String,
      status: PilotIssueStatus.values.byName(json['status'] as String),
      resolutionNotes: json['resolutionNotes'] as String?,
    );
  }

  final String id;
  final String shopCode;
  final PilotArea area;
  final PilotSeverity severity;
  final String summary;
  final PilotIssueStatus status;
  final String? resolutionNotes;

  bool get isBlockingRelease =>
      status == PilotIssueStatus.open &&
      (severity == PilotSeverity.critical || severity == PilotSeverity.high);

  PilotFeedbackIssue resolve(
    String resolution, {
    Iterable<String> knownSensitiveValues = const <String>[],
  }) {
    if (resolution.trim().isEmpty) {
      throw const ValidationFailure('Resolution notes cannot be empty.');
    }
    return PilotFeedbackIssue(
      id: id,
      shopCode: shopCode,
      area: area,
      severity: severity,
      summary: summary,
      status: PilotIssueStatus.resolved,
      resolutionNotes: resolution,
      knownSensitiveValues: knownSensitiveValues,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'shopCode': shopCode,
        'area': area.name,
        'severity': severity.name,
        'summary': summary,
        'status': status.name,
        if (resolutionNotes != null) 'resolutionNotes': resolutionNotes,
      };
}

/// Offline pilot telemetry aggregator and V2.0 release-gate checker (`Phase 99`).
class PilotTelemetryReport {
  const PilotTelemetryReport({
    required this.releaseCandidateVersion,
    required this.samples,
    required this.issues,
  });

  factory PilotTelemetryReport.fromJsonString(String rawJson) {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final sampleList = (decoded['samples'] as List<dynamic>)
        .map(
          (dynamic item) =>
              PilotTelemetrySample.fromJson(item as Map<String, dynamic>),
        )
        .toList();
    final issueList = (decoded['issues'] as List<dynamic>)
        .map(
          (dynamic item) =>
              PilotFeedbackIssue.fromJson(item as Map<String, dynamic>),
        )
        .toList();
    return PilotTelemetryReport(
      releaseCandidateVersion: decoded['releaseCandidateVersion'] as String,
      samples: sampleList,
      issues: issueList,
    );
  }

  final String releaseCandidateVersion;
  final List<PilotTelemetrySample> samples;
  final List<PilotFeedbackIssue> issues;

  int get sampleCount => samples.length;

  int get openCriticalOrHighCount =>
      issues.where((PilotFeedbackIssue issue) => issue.isBlockingRelease).length;

  bool get allMigrationsPassed =>
      samples.isNotEmpty &&
      samples.every((PilotTelemetrySample s) => s.sqlcipherMigrationOk);

  int get maxColdStartMs => samples.fold<int>(
        0,
        (int maxVal, PilotTelemetrySample s) =>
            s.coldStartMs > maxVal ? s.coldStartMs : maxVal,
      );

  int get totalPrintSuccesses => samples.fold<int>(
        0,
        (int sum, PilotTelemetrySample s) => sum + s.thermalPrintSuccessCount,
      );

  int get totalPrintFallbacks => samples.fold<int>(
        0,
        (int sum, PilotTelemetrySample s) => sum + s.thermalPrintFallbackCount,
      );

  int get totalWhatsappReminders => samples.fold<int>(
        0,
        (int sum, PilotTelemetrySample s) => sum + s.whatsappReminderCount,
      );

  int get multiCounterShopCount =>
      samples.where((PilotTelemetrySample s) => s.counterCount >= 2).length;

  int get totalLanSyncEvents => samples.fold<int>(
        0,
        (int sum, PilotTelemetrySample s) => sum + s.lanSyncEventsCount,
      );

  int get totalLanSyncConflicts => samples.fold<int>(
        0,
        (int sum, PilotTelemetrySample s) => sum + s.lanSyncConflictCount,
      );

  int get maxLanSyncLagMs => samples.fold<int>(
        0,
        (int maxLag, PilotTelemetrySample s) =>
            s.lanSyncMaxLagMs > maxLag ? s.lanSyncMaxLagMs : maxLag,
      );

  int get totalBleScaleReadings => samples.fold<int>(
        0,
        (int sum, PilotTelemetrySample s) => sum + s.bleScaleReadingsCount,
      );

  int get totalContinuousVoiceItems => samples.fold<int>(
        0,
        (int sum, PilotTelemetrySample s) =>
            sum + s.continuousVoiceItemsCount,
      );

  int get totalContinuousVoiceCorrections => samples.fold<int>(
        0,
        (int sum, PilotTelemetrySample s) =>
            sum + s.continuousVoiceCorrectionsCount,
      );

  /// Integer first-pass voice recognition accuracy in basis points (`0..10000`).
  int get voiceFirstPassAccuracyBps {
    final total = totalContinuousVoiceItems;
    if (total <= 0) return 10000;
    final clean = (total - totalContinuousVoiceCorrections).clamp(0, total);
    return (clean * 10000) ~/ total;
  }

  /// V2.0 Release gate: requires at least one verified pilot sample, 100% SQLCipher
  /// migration integrity across samples, and zero open Critical/High issues.
  bool get isReleaseCandidateReady =>
      sampleCount > 0 && allMigrationsPassed && openCriticalOrHighCount == 0;

  /// V3.0 Multi-Store Pilot gate (`Phase 149`): requires `>= 10` pilot shops,
  /// multi-counter LAN sync coverage, BLE weighing scale activity, continuous voice
  /// billing telemetry (`>= 90%` first-pass), 100% migration integrity, and
  /// `0` open Critical/High blockers.
  bool get isV3MultiStorePilotReady =>
      sampleCount >= 10 &&
      multiCounterShopCount >= 1 &&
      totalLanSyncEvents > 0 &&
      totalBleScaleReadings > 0 &&
      totalContinuousVoiceItems > 0 &&
      voiceFirstPassAccuracyBps >= 9000 &&
      allMigrationsPassed &&
      openCriticalOrHighCount == 0;

  String toJsonString() => jsonEncode(<String, dynamic>{
        'releaseCandidateVersion': releaseCandidateVersion,
        'samples': samples.map((PilotTelemetrySample s) => s.toJson()).toList(),
        'issues': issues.map((PilotFeedbackIssue i) => i.toJson()).toList(),
      });

  String toMarkdownReport() {
    final buffer = StringBuffer()
      ..writeln('# BillBench Pilot Field Report ($releaseCandidateVersion)')
      ..writeln('- Samples Recorded: $sampleCount')
      ..writeln('- SQLCipher Migrations Passed: $allMigrationsPassed')
      ..writeln('- Max Cold-Start (ms): $maxColdStartMs')
      ..writeln(
        '- Thermal Prints / A4 Fallbacks: $totalPrintSuccesses / $totalPrintFallbacks',
      )
      ..writeln('- WhatsApp Khata Reminders Sent: $totalWhatsappReminders')
      ..writeln('- Multi-Counter Shops (>=2 counters): $multiCounterShopCount')
      ..writeln(
        '- LAN Sync Events / Conflicts / Max Lag: '
        '$totalLanSyncEvents / $totalLanSyncConflicts / ${maxLanSyncLagMs}ms',
      )
      ..writeln('- BLE Scale Weighed Items: $totalBleScaleReadings')
      ..writeln(
        '- Continuous Voice Items / First-Pass Accuracy: '
        '$totalContinuousVoiceItems / ${(voiceFirstPassAccuracyBps / 100).toStringAsFixed(2)}%',
      )
      ..writeln('- Open Critical/High Blockers: $openCriticalOrHighCount')
      ..writeln('- GA Release Gate Ready: $isReleaseCandidateReady')
      ..writeln('- V3.0 Multi-Store Pilot Ready: $isV3MultiStorePilotReady');

    if (issues.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('## Pilot Issues');
      for (final issue in issues) {
        buffer.writeln(
          '- [${issue.severity.name.toUpperCase()}][${issue.status.name}] '
          '${issue.id} (${issue.shopCode} / ${issue.area.name}): ${issue.summary}',
        );
      }
    }
    return buffer.toString().trimRight();
  }
}
