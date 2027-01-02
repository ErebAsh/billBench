// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/features/settings/widgets/settings_ui.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/services/sync/peer_registry.dart';
import 'package:billbench/services/sync/sync_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Multi-counter LAN mesh & outbox replication monitor displaying connected
/// counters, last-sync timestamps, incremental HLC cursors, backpressure batch
/// throttling, and pending outbox count (`Phase 104`).
class SyncStatusScreen extends ConsumerStatefulWidget {
  const SyncStatusScreen({super.key});

  @override
  ConsumerState<SyncStatusScreen> createState() => _SyncStatusScreenState();
}

class _SyncStatusScreenState extends ConsumerState<SyncStatusScreen> {
  bool _syncingAll = false;
  final Set<String> _syncingPeers = <String>{};
  String? _bannerMessage;

  Future<void> _handleSyncAll() async {
    if (_syncingAll) return;
    setState(() {
      _syncingAll = true;
      _bannerMessage = null;
    });
    try {
      await ref.read(syncStatusControllerProvider).triggerSyncAll();
      if (mounted) {
        setState(() {
          _bannerMessage = 'Sync cycle completed across eligible counters.';
        });
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _bannerMessage = 'Sync failed: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _syncingAll = false;
        });
      }
    }
  }

  Future<void> _handleSyncPeer(String peerNodeId) async {
    if (_syncingPeers.contains(peerNodeId)) return;
    setState(() {
      _syncingPeers.add(peerNodeId);
    });
    try {
      await ref.read(syncStatusControllerProvider).triggerSyncPeer(peerNodeId);
    } finally {
      if (mounted) {
        setState(() {
          _syncingPeers.remove(peerNodeId);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshotAsync = ref.watch(syncStatusSnapshotProvider);
    final controller = ref.watch(syncStatusControllerProvider);
    final snapshot = snapshotAsync.value ?? controller.currentSnapshot;

    return SettingsWaveScaffold(
      title: 'Multi-Counter Sync',
      subtitle: 'Connected counters, outbox queue & sync status.',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceXs,
          AppTokens.screenMargin,
          AppTokens.spaceXl,
        ),
        children: <Widget>[
          const SettingsHeroBanner(
            icon: Icons.sync_alt_rounded,
            title: 'Counter Mesh Sync',
            subtitle: 'Monitor LAN counters and pending delta packets.',
          ),
          const SizedBox(height: AppTokens.cardGap),
          _SummaryHeaderCard(
            snapshot: snapshot,
            syncingAll: _syncingAll,
            onSyncAll: _handleSyncAll,
            onTogglePause: () {
              controller.togglePause();
              setState(() {});
            },
          ),
          if (_bannerMessage != null) ...<Widget>[
            const SizedBox(height: AppTokens.spaceSm),
            Card(
              key: const ValueKey<String>('sync_status_banner'),
              elevation: 0,
              color: AppColors.primarySoft,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.primaryBorder),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.spaceSm),
                child: Text(
                  _bannerMessage!,
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: AppTokens.cardGap),
          _BackpressureTelemetryCard(snapshot: snapshot),
          const SizedBox(height: AppTokens.cardGap),
          Text(
            'Counter Peers (${snapshot.peers.length})',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          if (snapshot.peers.isEmpty)
            Card(
              key: const ValueKey<String>('sync_empty_peers_card'),
              elevation: 0,
              color: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: AppColors.borderSubtle),
              ),
              child: const Padding(
                padding: EdgeInsets.all(AppTokens.spaceMd),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.devices_other, size: 32, color: AppColors.textSecondary),
                    SizedBox(width: AppTokens.spaceSm),
                    Expanded(
                      child: Text(
                        'No peer counters discovered on Wi-Fi yet. Keep both counters on the same shop Wi-Fi LAN and pair with the 6-digit QR/PIN.',
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final peer in snapshot.peers) ...<Widget>[
              _PeerStatusCard(
                peer: peer,
                isSyncing: _syncingPeers.contains(peer.nodeId),
                onSyncPeer: peer.paired
                    ? () => unawaited(_handleSyncPeer(peer.nodeId))
                    : null,
              ),
              const SizedBox(height: AppTokens.spaceSm),
            ],
        ],
      ),
    );
  }
}

class _SummaryHeaderCard extends StatelessWidget {
  const _SummaryHeaderCard({
    required this.snapshot,
    required this.syncingAll,
    required this.onSyncAll,
    required this.onTogglePause,
  });

  final SyncEngineSnapshot snapshot;
  final bool syncingAll;
  final VoidCallback onSyncAll;
  final VoidCallback onTogglePause;

  @override
  Widget build(BuildContext context) {
    final isPaused = snapshot.state == SyncEngineState.paused;
    final stateVisual = _stateAppearance(snapshot.state);

    return Card(
      key: const ValueKey<String>('sync_summary_card'),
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Counter Node: ${snapshot.localNodeId}',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Last sync: ${_formatTimestamp(snapshot.lastSuccessfulSyncMs)}',
                        key: const ValueKey<String>('sync_last_timestamp_text'),
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                _StatusBadge(
                  key: const ValueKey<String>('sync_engine_state_badge'),
                  label: stateVisual.label,
                  foreground: stateVisual.foreground,
                  background: stateVisual.background,
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceSm,
              children: <Widget>[
                _MetricPill(
                  key: const ValueKey<String>('sync_connected_count_pill'),
                  icon: Icons.lan_outlined,
                  label: 'Connected Counters',
                  value: '${snapshot.connectedCounterCount}',
                ),
                _MetricPill(
                  key: const ValueKey<String>('sync_pending_outbox_pill'),
                  icon: Icons.outbox_outlined,
                  label: 'Pending Outbox',
                  value: '${snapshot.pendingOutboxCount}',
                ),
                _MetricPill(
                  key: const ValueKey<String>('sync_applied_remote_pill'),
                  icon: Icons.download_done_outlined,
                  label: 'Applied Remote',
                  value: '${snapshot.totalEventsAppliedFromPeers}',
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceMd),
            Row(
              children: <Widget>[
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: FilledButton.icon(
                      key: const ValueKey<String>('sync_now_button'),
                      onPressed: (syncingAll || isPaused) ? null : onSyncAll,
                      icon: syncingAll
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync),
                      label: Text(syncingAll ? 'Syncing...' : 'Sync Now'),
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    key: const ValueKey<String>('sync_pause_button'),
                    onPressed: onTogglePause,
                    icon: Icon(isPaused ? Icons.play_arrow : Icons.pause),
                    label: Text(isPaused ? 'Resume' : 'Pause'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BackpressureTelemetryCard extends StatelessWidget {
  const _BackpressureTelemetryCard({required this.snapshot});

  final SyncEngineSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final hlcText = snapshot.localHighWaterHlc?.encode() ?? 'none';
    return Card(
      key: const ValueKey<String>('sync_backpressure_card'),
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
                const Icon(Icons.speed_outlined, size: 20),
                const SizedBox(width: AppTokens.spaceXs),
                const Expanded(
                  child: Text(
                    'Backpressure & Cursor Telemetry',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                if (snapshot.backpressureActive)
                  const _StatusBadge(
                    key: ValueKey<String>('sync_throttle_badge'),
                    label: 'THROTTLED',
                    foreground: AppColors.warning,
                    background: AppColors.warningSoft,
                  ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'Batch Size: ${snapshot.activeBatchSize} events/frame • Retries scheduled: ${snapshot.totalRetriesScheduled}',
              key: const ValueKey<String>('sync_batch_telemetry_text'),
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              'Local HLC Cursor: $hlcText',
              style: const TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: AppColors.textSecondary,
              ),
            ),
            if (snapshot.lastErrorMessage != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                'Last error: ${snapshot.lastErrorMessage}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.danger,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PeerStatusCard extends StatelessWidget {
  const _PeerStatusCard({
    required this.peer,
    required this.isSyncing,
    required this.onSyncPeer,
  });

  final PeerSyncProgress peer;
  final bool isSyncing;
  final VoidCallback? onSyncPeer;

  @override
  Widget build(BuildContext context) {
    final liveness = _livenessAppearance(peer.livenessStatus);
    return Card(
      key: ValueKey<String>('sync_peer_card_${peer.nodeId}'),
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
                Icon(
                  peer.paired ? Icons.verified_user : Icons.link_off,
                  color: peer.paired ? AppColors.primary : AppColors.textSecondary,
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        peer.displayName,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${peer.nodeId} • ${peer.host}:${peer.port}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                _StatusBadge(
                  label: liveness.label,
                  foreground: liveness.foreground,
                  background: liveness.background,
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'Last sync: ${_formatTimestamp(peer.lastSyncAtMs)} • '
              'RTT: ${peer.rttMs != null ? "${peer.rttMs} ms" : "--"} • '
              'Batch: ${peer.currentBatchSize}',
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              'Acked HLC: ${peer.lastAckedHlc?.encode() ?? "none"} '
              '(Synced: ${peer.syncedEventCount})',
              style: const TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: AppColors.textSecondary,
              ),
            ),
            if (peer.consecutiveFailures > 0 || peer.lastError != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                'Backoff retries: ${peer.consecutiveFailures}'
                '${peer.lastError != null ? " — ${peer.lastError}" : ""}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.warning,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: AppTokens.spaceSm),
            Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  key: ValueKey<String>('sync_peer_btn_${peer.nodeId}'),
                  onPressed: isSyncing ? null : onSyncPeer,
                  icon: isSyncing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync),
                  label: Text(peer.paired ? 'Sync Counter' : 'Pair Required'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricPill extends StatelessWidget {
  const _MetricPill({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceSm,
        vertical: AppTokens.spaceXs,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 16, color: AppColors.textSecondary),
          const SizedBox(width: 6),
          Text(
            '$label: ',
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    super.key,
    required this.label,
    required this.foreground,
    required this.background,
  });

  final String label;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: foreground,
        ),
      ),
    );
  }
}

String _formatTimestamp(int? epochMs) {
  if (epochMs == null) return 'Never';
  final dt = DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true).toLocal();
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  final ss = dt.second.toString().padLeft(2, '0');
  return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} $hh:$mm:$ss';
}

({String label, Color foreground, Color background}) _stateAppearance(
  SyncEngineState state,
) {
  return switch (state) {
    SyncEngineState.idle => (
        label: 'READY',
        foreground: AppColors.primary,
        background: AppColors.primarySoft,
      ),
    SyncEngineState.discovering => (
        label: 'DISCOVERING',
        foreground: AppColors.primary,
        background: AppColors.primarySoft,
      ),
    SyncEngineState.exchangingCursors || SyncEngineState.streamingDeltas => (
        label: 'SYNCING',
        foreground: AppColors.primary,
        background: AppColors.primarySoft,
      ),
    SyncEngineState.throttledBackoff => (
        label: 'BACKOFF',
        foreground: AppColors.warning,
        background: AppColors.warningSoft,
      ),
    SyncEngineState.paused => (
        label: 'PAUSED',
        foreground: AppColors.textSecondary,
        background: AppColors.surfaceMuted,
      ),
    SyncEngineState.error || SyncEngineState.disposed => (
        label: 'ERROR',
        foreground: AppColors.danger,
        background: AppColors.dangerSoft,
      ),
  };
}

({String label, Color foreground, Color background}) _livenessAppearance(
  PeerLivenessStatus status,
) {
  return switch (status) {
    PeerLivenessStatus.online => (
        label: 'ONLINE',
        foreground: AppColors.primary,
        background: AppColors.primarySoft,
      ),
    PeerLivenessStatus.discovered => (
        label: 'DISCOVERED',
        foreground: AppColors.primary,
        background: AppColors.primarySoft,
      ),
    PeerLivenessStatus.stale => (
        label: 'STALE',
        foreground: AppColors.warning,
        background: AppColors.warningSoft,
      ),
    PeerLivenessStatus.offline => (
        label: 'OFFLINE',
        foreground: AppColors.danger,
        background: AppColors.dangerSoft,
      ),
  };
}
