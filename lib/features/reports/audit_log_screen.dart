// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';

import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/audit_log_table.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Security anomaly categories highlighted inside [AuditLogScreen] (`Phase 126`).
enum AuditAnomalyKind {
  repeatedVoids('Repeated Voids'),
  offHoursExport('Off-Hours Export'),
  failedPinBurst('Failed PIN Burst');

  const AuditAnomalyKind(this.label);

  final String label;
}

/// Filter presets selectable on [AuditLogScreen].
enum AuditLogFilter {
  all('All'),
  flaggedAnomalies('Anomalies'),
  repeatedVoids('Repeated Voids'),
  offHoursExports('Off-Hours Exports'),
  failedPinBursts('PIN Bursts'),
  highSeverity('High Risk');

  const AuditLogFilter(this.label);

  final String label;
}

/// Specific anomaly match attached to an audit row.
class AuditAnomalyMatch {
  const AuditAnomalyMatch({
    required this.kind,
    required this.detail,
  });

  final AuditAnomalyKind kind;
  final String detail;
}

/// Audit log row annotated with anomaly matches and any SHA-256 tamper violations.
class AnnotatedAuditEntry {
  const AnnotatedAuditEntry({
    required this.row,
    required this.eventType,
    required this.severity,
    this.anomalies = const <AuditAnomalyMatch>[],
    this.violations = const <AuditTamperViolation>[],
  });

  final SecurityAuditLogRow row;
  final SecurityAuditEventType eventType;
  final AuditSeverity severity;
  final List<AuditAnomalyMatch> anomalies;
  final List<AuditTamperViolation> violations;

  bool get hasAnomaly => anomalies.isNotEmpty;
  bool get hasTamper => violations.isNotEmpty;
  bool get isHighRisk =>
      severity == AuditSeverity.high || hasAnomaly || hasTamper;

  bool hasAnomalyKind(AuditAnomalyKind kind) =>
      anomalies.any((AuditAnomalyMatch m) => m.kind == kind);
}

/// Full analyzed timeline summary produced by [AuditAnomalyAnalyzer].
class AuditAnomalyAnalysis {
  const AuditAnomalyAnalysis({
    required this.entries,
    required this.anomalyCount,
    required this.repeatedVoidCount,
    required this.offHoursExportCount,
    required this.failedPinBurstCount,
  });

  final List<AnnotatedAuditEntry> entries;
  final int anomalyCount;
  final int repeatedVoidCount;
  final int offHoursExportCount;
  final int failedPinBurstCount;
}

/// Pure deterministic analyzer flagging repeated bill voids, off-hours exports,
/// and failed PIN bursts across immutable `security_audit_log` rows (`Phase 126`).
abstract final class AuditAnomalyAnalyzer {
  static const int defaultVoidBurstThreshold = 2;
  static const int defaultVoidWindowMinutes = 120;
  static const int defaultPinBurstThreshold = 3;
  static const int defaultPinWindowMinutes = 15;
  static const int defaultShopOpenHour = 8;
  static const int defaultShopCloseHour = 22;

  /// Analyzes [rows] (any order) and returns annotated rows sorted newest-first
  /// (`seqNo DESC`).
  static AuditAnomalyAnalysis analyze(
    List<SecurityAuditLogRow> rows, {
    List<AuditTamperViolation> violations = const <AuditTamperViolation>[],
    int voidBurstThreshold = defaultVoidBurstThreshold,
    int voidWindowMinutes = defaultVoidWindowMinutes,
    int pinBurstThreshold = defaultPinBurstThreshold,
    int pinWindowMinutes = defaultPinWindowMinutes,
    int shopOpenHour = defaultShopOpenHour,
    int shopCloseHour = defaultShopCloseHour,
  }) {
    if (rows.isEmpty) {
      return const AuditAnomalyAnalysis(
        entries: <AnnotatedAuditEntry>[],
        anomalyCount: 0,
        repeatedVoidCount: 0,
        offHoursExportCount: 0,
        failedPinBurstCount: 0,
      );
    }

    final ascRows = List<SecurityAuditLogRow>.from(rows)
      ..sort((a, b) => a.seqNo.compareTo(b.seqNo));

    final parsedTimes = <int, DateTime>{};
    for (final r in ascRows) {
      final dt = DateTime.tryParse(r.occurredAt);
      if (dt != null) {
        parsedTimes[r.seqNo] = dt.toLocal();
      }
    }

    final matchesBySeq = <int, List<AuditAnomalyMatch>>{};
    void addMatch(int seqNo, AuditAnomalyMatch match) {
      matchesBySeq.putIfAbsent(seqNo, () => <AuditAnomalyMatch>[]).add(match);
    }

    // 1. Sliding-window burst detector for repeated bill voids.
    final voidRows = ascRows
        .where(
          (r) =>
              SecurityAuditEventType.fromDbValue(r.eventType) ==
              SecurityAuditEventType.billVoid,
        )
        .toList(growable: false);
    _flagWindowBurst(
      rows: voidRows,
      parsedTimes: parsedTimes,
      threshold: voidBurstThreshold,
      window: Duration(minutes: voidWindowMinutes),
      onFlagged: (SecurityAuditLogRow r, int burstSize) {
        addMatch(
          r.seqNo,
          AuditAnomalyMatch(
            kind: AuditAnomalyKind.repeatedVoids,
            detail: '$burstSize voids within ${voidWindowMinutes}m window',
          ),
        );
      },
    );

    // 2. Sliding-window burst detector for failed PIN attempts.
    final pinFailureRows = ascRows
        .where(
          (r) =>
              SecurityAuditEventType.fromDbValue(r.eventType) ==
              SecurityAuditEventType.pinFailure,
        )
        .toList(growable: false);
    _flagWindowBurst(
      rows: pinFailureRows,
      parsedTimes: parsedTimes,
      threshold: pinBurstThreshold,
      window: Duration(minutes: pinWindowMinutes),
      onFlagged: (SecurityAuditLogRow r, int burstSize) {
        addMatch(
          r.seqNo,
          AuditAnomalyMatch(
            kind: AuditAnomalyKind.failedPinBurst,
            detail: '$burstSize failed PINs within ${pinWindowMinutes}m window',
          ),
        );
      },
    );

    // 3. Off-hours data export detector (`hour < open || hour >= close` local).
    for (final row in ascRows) {
      if (SecurityAuditEventType.fromDbValue(row.eventType) !=
          SecurityAuditEventType.dataExport) {
        continue;
      }
      final localTime = parsedTimes[row.seqNo];
      if (localTime == null) continue;
      if (localTime.hour < shopOpenHour || localTime.hour >= shopCloseHour) {
        final hh = localTime.hour.toString().padLeft(2, '0');
        final mm = localTime.minute.toString().padLeft(2, '0');
        addMatch(
          row.seqNo,
          AuditAnomalyMatch(
            kind: AuditAnomalyKind.offHoursExport,
            detail:
                'Exported off-hours at $hh:$mm (outside $shopOpenHour:00–$shopCloseHour:00)',
          ),
        );
      }
    }

    final violationsBySeq = <int, List<AuditTamperViolation>>{};
    for (final v in violations) {
      violationsBySeq
          .putIfAbsent(v.seqNo, () => <AuditTamperViolation>[])
          .add(v);
    }

    var anomalyRows = 0;
    var voidCount = 0;
    var exportCount = 0;
    var pinCount = 0;

    final newestFirst = ascRows.reversed
        .map((SecurityAuditLogRow r) {
          final matches = List<AuditAnomalyMatch>.unmodifiable(
            matchesBySeq[r.seqNo] ?? const <AuditAnomalyMatch>[],
          );
          final rowViolations = List<AuditTamperViolation>.unmodifiable(
            violationsBySeq[r.seqNo] ?? const <AuditTamperViolation>[],
          );
          final entry = AnnotatedAuditEntry(
            row: r,
            eventType: SecurityAuditEventType.fromDbValue(r.eventType),
            severity: AuditSeverity.fromDbValue(r.severity),
            anomalies: matches,
            violations: rowViolations,
          );
          if (entry.hasAnomaly) anomalyRows += 1;
          if (entry.hasAnomalyKind(AuditAnomalyKind.repeatedVoids)) {
            voidCount += 1;
          }
          if (entry.hasAnomalyKind(AuditAnomalyKind.offHoursExport)) {
            exportCount += 1;
          }
          if (entry.hasAnomalyKind(AuditAnomalyKind.failedPinBurst)) {
            pinCount += 1;
          }
          return entry;
        })
        .toList(growable: false);

    return AuditAnomalyAnalysis(
      entries: List<AnnotatedAuditEntry>.unmodifiable(newestFirst),
      anomalyCount: anomalyRows,
      repeatedVoidCount: voidCount,
      offHoursExportCount: exportCount,
      failedPinBurstCount: pinCount,
    );
  }

  /// Filters [entries] by [filter] and free-text [searchQuery].
  static List<AnnotatedAuditEntry> filterEntries({
    required List<AnnotatedAuditEntry> entries,
    required AuditLogFilter filter,
    String searchQuery = '',
  }) {
    final trimmed = searchQuery.trim().toLowerCase();
    return entries.where((AnnotatedAuditEntry entry) {
      final matchesFilter = switch (filter) {
        AuditLogFilter.all => true,
        AuditLogFilter.flaggedAnomalies => entry.hasAnomaly || entry.hasTamper,
        AuditLogFilter.repeatedVoids =>
          entry.hasAnomalyKind(AuditAnomalyKind.repeatedVoids),
        AuditLogFilter.offHoursExports =>
          entry.hasAnomalyKind(AuditAnomalyKind.offHoursExport),
        AuditLogFilter.failedPinBursts =>
          entry.hasAnomalyKind(AuditAnomalyKind.failedPinBurst),
        AuditLogFilter.highSeverity => entry.isHighRisk,
      };
      if (!matchesFilter) return false;
      if (trimmed.isEmpty) return true;

      return entry.row.summary.toLowerCase().contains(trimmed) ||
          entry.row.actorName.toLowerCase().contains(trimmed) ||
          entry.eventType.displayLabel.toLowerCase().contains(trimmed) ||
          entry.row.payloadJson.toLowerCase().contains(trimmed) ||
          entry.anomalies.any(
            (a) => a.detail.toLowerCase().contains(trimmed),
          );
    }).toList(growable: false);
  }

  static void _flagWindowBurst({
    required List<SecurityAuditLogRow> rows,
    required Map<int, DateTime> parsedTimes,
    required int threshold,
    required Duration window,
    required void Function(SecurityAuditLogRow row, int burstSize) onFlagged,
  }) {
    if (rows.length < threshold) return;
    final burstSizeBySeq = <int, int>{};

    for (var start = 0; start < rows.length; start++) {
      final startTime = parsedTimes[rows[start].seqNo];
      if (startTime == null) continue;
      final cluster = <SecurityAuditLogRow>[rows[start]];

      for (var end = start + 1; end < rows.length; end++) {
        final endTime = parsedTimes[rows[end].seqNo];
        if (endTime == null) continue;
        if (endTime.difference(startTime) <= window) {
          cluster.add(rows[end]);
        } else {
          break;
        }
      }

      if (cluster.length >= threshold) {
        for (final member in cluster) {
          final existing = burstSizeBySeq[member.seqNo] ?? 0;
          if (cluster.length > existing) {
            burstSizeBySeq[member.seqNo] = cluster.length;
          }
        }
      }
    }

    for (final row in rows) {
      final size = burstSizeBySeq[row.seqNo];
      if (size != null) {
        onFlagged(row, size);
      }
    }
  }
}

/// Filterable, tamper-aware security audit log viewer & anomaly console (`Phase 126`).
class AuditLogScreen extends ConsumerStatefulWidget {
  const AuditLogScreen({super.key});

  @override
  ConsumerState<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends ConsumerState<AuditLogScreen> {
  final TextEditingController _searchController = TextEditingController();
  AuditLogFilter _filter = AuditLogFilter.all;
  String _searchQuery = '';
  AuditChainVerificationResult? _verification;
  bool _verifying = false;
  int _lastVerifiedRowCount = -1;

  @override
  void initState() {
    super.initState();
    unawaited(_verifyChain());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _verifyChain() async {
    if (_verifying) return;
    setState(() => _verifying = true);
    try {
      final res = await ref.read(auditChainServiceProvider).verifyChain();
      if (!mounted) return;
      setState(() {
        _verification = res;
        _verifying = false;
        _lastVerifiedRowCount = res.verifiedCount;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _verifying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final eventsAsync = ref.watch(recentAuditEventsProvider);

    return AppShell(
      title: 'Security Audit Log',
      useScreenPadding: false,
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('audit_reverify_btn'),
          tooltip: 'Re-verify SHA-256 chain',
          constraints: const BoxConstraints(
            minWidth: AppTokens.minTouchTarget,
            minHeight: AppTokens.minTouchTarget,
          ),
          icon: const Icon(Icons.verified_user_outlined),
          onPressed: _verifying ? null : () => unawaited(_verifyChain()),
        ),
      ],
      body: eventsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object err, StackTrace _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            child: Text('Unable to load security audit log: $err'),
          ),
        ),
        data: (List<SecurityAuditLogRow> rows) {
          if (rows.length != _lastVerifiedRowCount && !_verifying) {
            Future<void>.microtask(_verifyChain);
          }

          final analysis = AuditAnomalyAnalyzer.analyze(
            rows,
            violations:
                _verification?.violations ?? const <AuditTamperViolation>[],
          );
          final visible = AuditAnomalyAnalyzer.filterEntries(
            entries: analysis.entries,
            filter: _filter,
            searchQuery: _searchQuery,
          );

          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _ChainStatusBanner(
                  verification: _verification,
                  verifying: _verifying,
                ),
                const SizedBox(height: AppTokens.cardGap),
                _AnomalySummaryStrip(
                  analysis: analysis,
                  activeFilter: _filter,
                  onSelectFilter: (AuditLogFilter next) =>
                      setState(() => _filter = next),
                ),
                const SizedBox(height: AppTokens.cardGap),
                TextField(
                  key: const ValueKey<String>('audit_search_field'),
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search actor, summary, or payload…',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchQuery.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            constraints: const BoxConstraints(
                              minWidth: AppTokens.minTouchTarget,
                              minHeight: AppTokens.minTouchTarget,
                            ),
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          ),
                  ),
                  onChanged: (String v) => setState(() => _searchQuery = v),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Wrap(
                  spacing: AppTokens.spaceSm,
                  runSpacing: AppTokens.spaceXs,
                  children: <Widget>[
                    for (final filter in AuditLogFilter.values)
                      ChoiceChip(
                        key: ValueKey<String>('audit_filter_${filter.name}'),
                        label: Text(
                          filter == AuditLogFilter.flaggedAnomalies &&
                                  analysis.anomalyCount > 0
                              ? '${filter.label} (${analysis.anomalyCount})'
                              : filter.label,
                        ),
                        selected: _filter == filter,
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                        onSelected: (_) => setState(() => _filter = filter),
                      ),
                  ],
                ),
                const SizedBox(height: AppTokens.spaceMd),
                Text(
                  'Timeline (${visible.length} of ${analysis.entries.length})',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                if (visible.isEmpty)
                  Container(
                    key: const ValueKey<String>('audit_empty_state'),
                    padding: const EdgeInsets.all(AppTokens.spaceLg),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      border: Border.all(color: AppColors.borderSubtle),
                    ),
                    child: Text(
                      rows.isEmpty
                          ? 'No security audit events recorded yet.'
                          : 'No audit events match the selected filter.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                    ),
                  )
                else
                  for (final entry in visible) ...<Widget>[
                    _AuditEventCard(
                      entry: entry,
                      onTap: () => unawaited(_showDetailDialog(context, entry)),
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                  ],
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _showDetailDialog(
    BuildContext context,
    AnnotatedAuditEntry entry,
  ) {
    final row = entry.row;
    String prettyPayload = row.payloadJson;
    try {
      final decoded = jsonDecode(row.payloadJson);
      prettyPayload = const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      // Fall back to raw JSON string.
    }

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext dialogContext) {
        final textTheme = Theme.of(dialogContext).textTheme;
        return Container(
          key: const ValueKey<String>('audit_detail_dialog'),
          padding: const EdgeInsets.fromLTRB(
            AppTokens.spaceLg,
            12,
            AppTokens.spaceLg,
            AppTokens.spaceLg,
          ),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.border,
                        borderRadius:
                            BorderRadius.circular(AppTokens.radiusPill),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceMd),
                  Row(
                    children: <Widget>[
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: AppColors.cream.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.shield_outlined,
                          color: AppColors.primary,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '#${row.seqNo} • ${entry.eventType.displayLabel}',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.spaceSm + 2),
                  Text(
                    row.summary,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.bodyText,
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                  Text(
                    'Actor: ${row.actorName} (${row.actorRole})',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    'Timestamp (UTC): ${row.occurredAt}',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceMd),
                  Text(
                    'Payload',
                    style: textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceXs),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceMuted,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      prettyPayload,
                      style: textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                  Text(
                    'Prev Hash: ${row.prevHash}',
                    style: textTheme.labelSmall?.copyWith(
                      fontFamily: 'monospace',
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceXs),
                  Text(
                    'Entry Hash: ${row.entryHash}',
                    style: textTheme.labelSmall?.copyWith(
                      fontFamily: 'monospace',
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceLg),
                  SizedBox(
                    height: AppTokens.minTouchTarget,
                    child: FilledButton(
                      key: const ValueKey<String>('audit_detail_close_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text(
                        'Close',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ChainStatusBanner extends StatelessWidget {
  const _ChainStatusBanner({
    required this.verification,
    required this.verifying,
  });

  final AuditChainVerificationResult? verification;
  final bool verifying;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final res = verification;

    if (res == null) {
      return Container(
        key: const ValueKey<String>('audit_chain_status_banner'),
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          border: Border.all(color: AppColors.borderSubtle),
        ),
        child: const Text('Verifying SHA-256 hash chain…'),
      );
    }

    final valid = res.isValid;
    final bg = valid ? AppColors.primarySoft : AppColors.dangerSoft;
    final border = valid ? AppColors.primaryBorder : AppColors.dangerBorder;
    final fg = valid ? AppColors.primary : AppColors.danger;
    final shortHead =
        res.headHash.length >= 12 ? res.headHash.substring(0, 12) : res.headHash;

    return Container(
      key: const ValueKey<String>('audit_chain_status_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            valid ? Icons.verified_outlined : Icons.gpp_bad_outlined,
            color: fg,
          ),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  valid
                      ? 'SHA-256 Chain Verified'
                      : 'Chain Tamper Detected (${res.violations.length})',
                  style: textTheme.titleSmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  valid
                      ? '${res.verifiedCount} immutable entries • Head #$shortHead${verifying ? ' (refreshing…)' : ''}'
                      : res.violations.first.detail,
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AnomalySummaryStrip extends StatelessWidget {
  const _AnomalySummaryStrip({
    required this.analysis,
    required this.activeFilter,
    required this.onSelectFilter,
  });

  final AuditAnomalyAnalysis analysis;
  final AuditLogFilter activeFilter;
  final ValueChanged<AuditLogFilter> onSelectFilter;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('audit_anomaly_summary_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        children: <Widget>[
          _SummaryMetricTile(
            tileKey: const ValueKey<String>('audit_metric_voids'),
            label: 'Void Bursts',
            count: analysis.repeatedVoidCount,
            selected: activeFilter == AuditLogFilter.repeatedVoids,
            onTap: () => onSelectFilter(AuditLogFilter.repeatedVoids),
          ),
          const SizedBox(width: AppTokens.spaceSm),
          _SummaryMetricTile(
            tileKey: const ValueKey<String>('audit_metric_exports'),
            label: 'Off-Hrs Export',
            count: analysis.offHoursExportCount,
            selected: activeFilter == AuditLogFilter.offHoursExports,
            onTap: () => onSelectFilter(AuditLogFilter.offHoursExports),
          ),
          const SizedBox(width: AppTokens.spaceSm),
          _SummaryMetricTile(
            tileKey: const ValueKey<String>('audit_metric_pins'),
            label: 'PIN Bursts',
            count: analysis.failedPinBurstCount,
            selected: activeFilter == AuditLogFilter.failedPinBursts,
            onTap: () => onSelectFilter(AuditLogFilter.failedPinBursts),
          ),
        ],
      ),
    );
  }
}

class _SummaryMetricTile extends StatelessWidget {
  const _SummaryMetricTile({
    required this.tileKey,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final Key tileKey;
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final flagged = count > 0;
    final bg = selected
        ? AppColors.warningSoft
        : (flagged ? AppColors.dangerSoft : AppColors.surfaceMuted);
    final border = selected
        ? AppColors.warning
        : (flagged ? AppColors.dangerBorder : AppColors.borderSubtle);
    final fg = flagged ? AppColors.danger : AppColors.textPrimary;

    return Expanded(
      child: InkWell(
        key: tileKey,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: AppTokens.minTouchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.spaceXs,
            vertical: AppTokens.spaceSm,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppTokens.radiusSm),
            border: Border.all(color: border),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                '$count',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w800,
                    ),
              ),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AuditEventCard extends StatelessWidget {
  const _AuditEventCard({
    required this.entry,
    required this.onTap,
  });

  final AnnotatedAuditEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final row = entry.row;
    final borderColor = entry.hasTamper || entry.hasAnomaly
        ? AppColors.dangerBorder
        : AppColors.borderSubtle;
    final bgColor =
        entry.hasTamper ? AppColors.dangerSoft : AppColors.surface;

    return Material(
      color: bgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        side: BorderSide(color: borderColor),
      ),
      child: InkWell(
        key: ValueKey<String>('audit_event_card_${row.seqNo}'),
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Wrap(
                      spacing: AppTokens.spaceXs,
                      runSpacing: AppTokens.spaceXs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          '#${row.seqNo} • ${entry.eventType.displayLabel}',
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        _SeverityChip(severity: entry.severity),
                      ],
                    ),
                  ),
                  Text(
                    _formatLocalTime(row.occurredAt),
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                row.summary,
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                'By ${row.actorName} (${row.actorRole}) • '
                'Hash ${row.entryHash.substring(0, 10)}…',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              if (entry.anomalies.isNotEmpty || entry.hasTamper) ...<Widget>[
                const SizedBox(height: AppTokens.spaceSm),
                Wrap(
                  spacing: AppTokens.spaceXs,
                  runSpacing: AppTokens.spaceXs,
                  children: <Widget>[
                    for (final a in entry.anomalies)
                      _AlertPill(
                        key: ValueKey<String>(
                          'audit_anomaly_pill_${row.seqNo}_${a.kind.name}',
                        ),
                        label: '${a.kind.label}: ${a.detail}',
                      ),
                    if (entry.hasTamper)
                      _AlertPill(
                        key: ValueKey<String>(
                          'audit_tamper_pill_${row.seqNo}',
                        ),
                        label:
                            'TAMPERED (${entry.violations.first.kind.name})',
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String _formatLocalTime(String iso) {
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return iso;
    final local = parsed.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$d/$m $hh:$mm';
  }
}

class _SeverityChip extends StatelessWidget {
  const _SeverityChip({required this.severity});

  final AuditSeverity severity;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color border, Color fg) = switch (severity) {
      AuditSeverity.high => (
          AppColors.dangerSoft,
          AppColors.dangerBorder,
          AppColors.danger,
        ),
      AuditSeverity.warning => (
          AppColors.warningSoft,
          AppColors.warningBorder,
          AppColors.warning,
        ),
      AuditSeverity.info => (
          AppColors.surfaceMuted,
          AppColors.border,
          AppColors.textSecondary,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceXs,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: border),
      ),
      child: Text(
        severity.displayLabel.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _AlertPill extends StatelessWidget {
  const _AlertPill({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceSm,
        vertical: AppTokens.spaceXs,
      ),
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: AppColors.dangerBorder),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.danger,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}
