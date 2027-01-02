// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/features/settings/widgets/settings_ui.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/services/sync/pairing_handshake.dart';
import 'package:billbench/services/sync/snapshot_bootstrap.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Guided multi-step onboarding wizard that pairs a brand-new counter phone
/// via QR + 6-digit PIN and downloads a compressed, SQLCipher-verified
/// initial database snapshot over LAN Wi-Fi (`Phase 106`).
class PairCounterWizard extends ConsumerStatefulWidget {
  const PairCounterWizard({super.key});

  @override
  ConsumerState<PairCounterWizard> createState() => _PairCounterWizardState();
}

class _PairCounterWizardState extends ConsumerState<PairCounterWizard> {
  final TextEditingController _qrUriCtrl = TextEditingController();
  final TextEditingController _pinCtrl = TextEditingController();

  SnapshotBootstrapProgress _progress = const SnapshotBootstrapProgress(
    stage: SnapshotBootstrapStage.idle,
    fraction: 0.0,
    statusMessage: 'Scan or paste the host counter QR code and 6-digit PIN.',
  );
  bool _running = false;
  PairingInviteQrPayload? _parsedOffer;
  String? _validationError;

  @override
  void dispose() {
    _qrUriCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  void _parseQrUri(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _parsedOffer = null;
        _validationError = null;
      });
      return;
    }
    try {
      final parsed = PairingInviteQrPayload.fromQrUri(trimmed);
      setState(() {
        _parsedOffer = parsed;
        _validationError = null;
        if (_pinCtrl.text.trim().isEmpty && parsed.pinCode.isNotEmpty) {
          _pinCtrl.text = parsed.pinCode;
        }
      });
    } on Object catch (e) {
      setState(() {
        _parsedOffer = null;
        _validationError = e.toString();
      });
    }
  }

  Future<void> _startBootstrap() async {
    if (_running) return;
    final qr = _qrUriCtrl.text.trim();
    final pin = _pinCtrl.text.trim();
    if (qr.isEmpty) {
      setState(() {
        _validationError = 'Paste or scan a valid billbench://pair QR URI.';
      });
      return;
    }
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      setState(() {
        _validationError = 'Enter the 6-digit pairing PIN from the main counter.';
      });
      return;
    }

    setState(() {
      _running = true;
      _validationError = null;
      _progress = const SnapshotBootstrapProgress(
        stage: SnapshotBootstrapStage.pairingTls,
        fraction: 0.1,
        statusMessage: 'Starting mutual TLS pairing handshake...',
      );
    });

    try {
      final controller = ref.read(pairCounterWizardControllerProvider);
      final report = await controller.runBootstrap(
        qrUri: qr,
        pinCode: pin,
        onProgress: (SnapshotBootstrapProgress next) {
          if (mounted) {
            setState(() {
              _progress = next;
            });
          }
        },
      );
      if (mounted) {
        setState(() {
          _progress = SnapshotBootstrapProgress(
            stage: SnapshotBootstrapStage.completed,
            fraction: 1.0,
            statusMessage:
                'Counter synchronized cleanly (${report.totalRowsRestored} rows verified).',
            bytesTransferred: report.compressedBytes,
            totalBytes: report.compressedBytes,
            tableCounts: report.tableRowCounts,
            parityReport: report,
          );
        });
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _validationError = e.toString();
          _progress = SnapshotBootstrapProgress(
            stage: SnapshotBootstrapStage.failed,
            fraction: 0.0,
            statusMessage: 'Snapshot catch-up failed.',
            errorMessage: e.toString(),
          );
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDone = _progress.stage == SnapshotBootstrapStage.completed;
    final pct = (_progress.fraction * 100).round().clamp(0, 100);

    return SettingsWaveScaffold(
      title: 'Pair & Catch-Up Counter',
      subtitle: 'QR pairing & encrypted snapshot bootstrap.',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceXs,
          AppTokens.screenMargin,
          AppTokens.spaceXl,
        ),
        children: <Widget>[
          const SettingsHeroBanner(
            icon: Icons.qr_code_2_rounded,
            title: 'Link a New Counter',
            subtitle: 'Pair with the host counter using QR and a 6-digit PIN.',
          ),
          const SizedBox(height: AppTokens.cardGap),
          Card(
            key: const ValueKey<String>('wizard_pairing_card'),
            elevation: 0,
            color: AppColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: AppColors.borderSubtle),
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Row(
                    children: <Widget>[
                      Icon(Icons.qr_code_scanner, size: 28, color: AppColors.primary),
                      SizedBox(width: AppTokens.spaceSm),
                      Expanded(
                        child: Text(
                          'Step 1: Pair with Host Counter (QR + 6-Digit PIN)',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                  TextField(
                    key: const ValueKey<String>('wizard_qr_input'),
                    controller: _qrUriCtrl,
                    enabled: !_running,
                    maxLines: 2,
                    onChanged: _parseQrUri,
                    decoration: const InputDecoration(
                      labelText: 'Host Counter QR URI (billbench://pair?...)',
                      hintText: 'billbench://pair?n=counter-1&...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                  TextField(
                    key: const ValueKey<String>('wizard_pin_input'),
                    controller: _pinCtrl,
                    enabled: !_running,
                    maxLength: 6,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '6-Digit Pairing PIN',
                      hintText: '482913',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_parsedOffer != null) ...<Widget>[
                    Container(
                      key: const ValueKey<String>('wizard_parsed_offer_box'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppTokens.spaceSm),
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                      ),
                      child: Text(
                        'Host: ${_parsedOffer!.displayName} (${_parsedOffer!.host}:${_parsedOffer!.port})\n'
                        'TLS Fingerprint: ${_parsedOffer!.certFingerprintSha256.substring(0, 16)}...',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                  ],
                  if (_validationError != null) ...<Widget>[
                    Text(
                      _validationError!,
                      key: const ValueKey<String>('wizard_error_text'),
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppTokens.spaceSm),
                  ],
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton.icon(
                      key: const ValueKey<String>('wizard_start_button'),
                      onPressed: _running ? null : () => unawaited(_startBootstrap()),
                      icon: _running
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.cloud_download_outlined),
                      label: Text(
                        _running
                            ? 'Bootstrapping Snapshot...'
                            : (isDone
                                ? 'Re-Sync Full Snapshot'
                                : 'Pair & Download Snapshot'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppTokens.cardGap),
          Card(
            key: const ValueKey<String>('wizard_progress_card'),
            elevation: 0,
            color: AppColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: AppColors.borderSubtle),
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppTokens.spaceMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'Step 2: Encrypted Snapshot Catch-Up ($pct%)',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        _progress.stage.name.toUpperCase(),
                        key: const ValueKey<String>('wizard_stage_badge'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isDone
                              ? AppColors.primary
                              : (_progress.stage == SnapshotBootstrapStage.failed
                                  ? AppColors.danger
                                  : AppColors.warning),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                  LinearProgressIndicator(
                    key: const ValueKey<String>('wizard_progress_bar'),
                    value: _progress.fraction.clamp(0.0, 1.0),
                    minHeight: 10,
                  ),
                  const SizedBox(height: AppTokens.spaceSm),
                  Text(
                    _progress.statusMessage,
                    key: const ValueKey<String>('wizard_status_text'),
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_progress.parityReport != null) ...<Widget>[
            const SizedBox(height: AppTokens.cardGap),
            _ParitySummaryCard(report: _progress.parityReport!),
          ],
        ],
      ),
    );
  }
}

class _ParitySummaryCard extends StatelessWidget {
  const _ParitySummaryCard({required this.report});

  final SnapshotParityReport report;

  @override
  Widget build(BuildContext context) {
    final pctSaved = ((1.0 - report.compressionRatio) * 100).round().clamp(0, 99);
    return Card(
      key: const ValueKey<String>('wizard_parity_card'),
      elevation: 0,
      color: AppColors.primarySoft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.primaryBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.spaceMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Row(
              children: <Widget>[
                Icon(Icons.verified, color: AppColors.primary),
                SizedBox(width: AppTokens.spaceXs),
                Text(
                  '100% SQLite Parity Verified',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'Source: ${report.sourceNodeId} • Schema v${report.schemaVersion}\n'
              'Restored: ${report.totalRowsRestored} rows across ${report.tablesRestored} tables\n'
              'Compressed transfer: ${report.compressedBytes} B (from ${report.uncompressedBytes} B, ~$pctSaved% saved)\n'
              'Integrity: ${report.integrityOk ? "OK" : "FAILED"} • '
              'Foreign Keys: ${report.foreignKeysOk ? "OK" : "FAILED"}',
              style: const TextStyle(fontSize: 13, color: AppColors.textPrimary),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Wrap(
              spacing: AppTokens.spaceXs,
              runSpacing: AppTokens.spaceXs,
              children: report.tableRowCounts.entries
                  .where((MapEntry<String, int> e) => e.value > 0)
                  .map(
                    (MapEntry<String, int> e) => Chip(
                      label: Text('${e.key}: ${e.value}'),
                    ),
                  )
                  .toList(growable: false),
            ),
          ],
        ),
      ),
    );
  }
}
