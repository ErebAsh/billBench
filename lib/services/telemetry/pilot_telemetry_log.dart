// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/logging/pii_scrubber.dart';

/// Product areas tracked during the extended V2.0 shop pilot (`Phase 99`).
enum PilotArea {
  sqlcipherMigration,
  thermalPrintQueue,
  khataReminders,
  voiceBilling,
  lowRamPerformance,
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
    String? notes,
    Iterable<String> knownSensitiveValues = const <String>[],
  })  : assert(ramMb >= 256),
        assert(coldStartMs >= 0),
        assert(ftsQueryMs >= 0),
        assert(thermalPrintSuccessCount >= 0),
        assert(thermalPrintFallbackCount >= 0),
        assert(whatsappReminderCount >= 0),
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

  /// Release gate: requires at least one verified pilot sample, 100% SQLCipher
  /// migration integrity across samples, and zero open Critical/High issues.
  bool get isReleaseCandidateReady =>
      sampleCount > 0 && allMigrationsPassed && openCriticalOrHighCount == 0;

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
      ..writeln('- Open Critical/High Blockers: $openCriticalOrHighCount')
      ..writeln('- GA Release Gate Ready: $isReleaseCandidateReady');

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
