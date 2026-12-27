// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:billbench/domain/sync/crdt_merge_engine.dart';
import 'package:billbench/services/sync/mesh_tls_transport.dart';
import 'package:billbench/services/sync/peer_registry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Operational lifecycle states of the multi-counter [SyncEngine] (`Phase 104`).
enum SyncEngineState {
  idle,
  discovering,
  exchangingCursors,
  streamingDeltas,
  throttledBackoff,
  paused,
  error,
  disposed,
}

/// Incremental replication cursor exchanged between counter peers (`Phase 104`).
class SyncCursor {
  const SyncCursor({
    required this.nodeId,
    this.highWaterHlc,
    this.acknowledgedEventCount = 0,
    this.maxAcceptBatchSize = 64,
    this.backpressureActive = false,
  });

  factory SyncCursor.fromJson(Map<String, dynamic> json) {
    final rawHlc = json['highWaterHlc'] as String?;
    return SyncCursor(
      nodeId: (json['nodeId'] as String? ?? '').trim(),
      highWaterHlc: rawHlc == null || rawHlc.isEmpty
          ? null
          : HlcTimestamp.parse(rawHlc),
      acknowledgedEventCount: json['acknowledgedEventCount'] as int? ?? 0,
      maxAcceptBatchSize: json['maxAcceptBatchSize'] as int? ?? 64,
      backpressureActive: json['backpressureActive'] as bool? ?? false,
    );
  }

  final String nodeId;
  final HlcTimestamp? highWaterHlc;
  final int acknowledgedEventCount;
  final int maxAcceptBatchSize;
  final bool backpressureActive;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'nodeId': nodeId,
        'highWaterHlc': highWaterHlc?.encode(),
        'acknowledgedEventCount': acknowledgedEventCount,
        'maxAcceptBatchSize': maxAcceptBatchSize,
        'backpressureActive': backpressureActive,
      };
}

/// Result of exchanging incremental cursors and fetching remote deltas.
class CursorExchangeResult {
  const CursorExchangeResult({
    required this.remoteCursor,
    this.remoteEvents = const <CrdtDomainEvent>[],
    this.remoteCrdtDelta,
  });

  final SyncCursor remoteCursor;
  final List<CrdtDomainEvent> remoteEvents;
  final CounterReplicaState? remoteCrdtDelta;
}

/// Result returned after pushing one throttled delta batch to a peer counter.
class SyncBatchPushResult {
  const SyncBatchPushResult({
    required this.ackedEventIds,
    this.peerHighWaterHlc,
    this.peerRequestedBackpressure = false,
    this.suggestedRetryDelayMs = 0,
  });

  final Set<String> ackedEventIds;
  final HlcTimestamp? peerHighWaterHlc;
  final bool peerRequestedBackpressure;
  final int suggestedRetryDelayMs;
}

/// Abstract sync transport consumed by [SyncEngine] for cursor exchange and
/// throttled delta streaming (`Phase 104`).
abstract interface class SyncPeerExchangeClient {
  Future<CursorExchangeResult> exchangeCursor({
    required PeerRecord peer,
    required SyncCursor localCursor,
  });

  Future<SyncBatchPushResult> pushDeltaBatch({
    required PeerRecord peer,
    required List<CrdtDomainEvent> events,
    CounterReplicaState? crdtDelta,
  });
}

/// [SyncPeerExchangeClient] adapter delegating encrypted batches over Phase 103
/// [MeshTlsClient] connections.
class MeshTlsSyncExchangeAdapter implements SyncPeerExchangeClient {
  MeshTlsSyncExchangeAdapter({
    required this.clientFactory,
  });

  final MeshTlsClient Function(PeerRecord peer) clientFactory;
  final Map<String, MeshTlsClient> _clients = <String, MeshTlsClient>{};

  MeshTlsClient _clientFor(PeerRecord peer) =>
      _clients.putIfAbsent(peer.nodeId, () => clientFactory(peer));

  @override
  Future<CursorExchangeResult> exchangeCursor({
    required PeerRecord peer,
    required SyncCursor localCursor,
  }) async {
    final client = _clientFor(peer);
    await client.connect();
    final rttMs = await client.sendHeartbeatPing();
    return CursorExchangeResult(
      remoteCursor: SyncCursor(
        nodeId: peer.nodeId,
        maxAcceptBatchSize: rttMs > 250 ? 16 : 64,
        backpressureActive: rttMs > 500,
      ),
    );
  }

  @override
  Future<SyncBatchPushResult> pushDeltaBatch({
    required PeerRecord peer,
    required List<CrdtDomainEvent> events,
    CounterReplicaState? crdtDelta,
  }) async {
    final client = _clientFor(peer);
    final payload = <String, dynamic>{
      'kind': 'sync.delta.batch',
      'fromNodeId': peer.nodeId,
      'events': events
          .map(
            (CrdtDomainEvent e) => <String, dynamic>{
              'eventId': e.eventId,
              'entityType': e.entityType,
              'entityId': e.entityId,
              'eventType': e.eventType,
              'hlc': e.hlc.encode(),
              'payload': e.payload,
            },
          )
          .toList(growable: false),
      if (crdtDelta != null) 'crdtDelta': crdtDelta.toJson(),
    };

    final ack = await client.sendChunkedDelta(payload);
    return SyncBatchPushResult(
      ackedEventIds: ack.ackedIds.toSet(),
    );
  }

  Future<void> dispose() async {
    for (final client in _clients.values) {
      await client.close();
    }
    _clients.clear();
  }
}

/// Adaptive AIMD batch-size throttling and exponential-backoff policy with
/// bounded random jitter (`Phase 104`).
class SyncBackpressurePolicy {
  SyncBackpressurePolicy({
    this.minBatchSize = 4,
    this.initialBatchSize = 32,
    this.maxBatchSize = 128,
    this.additiveStep = 8,
    this.maxConsecutiveBackpressureRounds = 12,
    this.baseBackoff = const Duration(milliseconds: 500),
    this.maxBackoff = const Duration(seconds: 30),
    this.jitterRatio = 0.25,
    Random? random,
  }) : _random = random ?? Random() {
    if (minBatchSize <= 0 ||
        initialBatchSize < minBatchSize ||
        maxBatchSize < initialBatchSize) {
      throw const ValidationFailure(
        'Invalid SyncBackpressurePolicy batch bounds.',
      );
    }
    if (jitterRatio < 0 || jitterRatio > 1) {
      throw const ValidationFailure(
        'SyncBackpressurePolicy jitterRatio must be in [0, 1].',
      );
    }
  }

  final int minBatchSize;
  final int initialBatchSize;
  final int maxBatchSize;
  final int additiveStep;
  final int maxConsecutiveBackpressureRounds;
  final Duration baseBackoff;
  final Duration maxBackoff;
  final double jitterRatio;
  final Random _random;

  /// Additive increase upon clean ACK, capped by peer advertised capacity.
  int nextBatchSizeOnSuccess(
    int currentBatchSize, {
    int? peerMaxBatchSize,
  }) {
    final grown = (currentBatchSize + additiveStep).clamp(
      minBatchSize,
      maxBatchSize,
    );
    if (peerMaxBatchSize == null || peerMaxBatchSize <= 0) {
      return grown;
    }
    return grown.clamp(minBatchSize, peerMaxBatchSize.clamp(minBatchSize, maxBatchSize));
  }

  /// Multiplicative decrease on peer backpressure hint or socket drop.
  int nextBatchSizeOnBackpressure(int currentBatchSize) {
    final halved = currentBatchSize ~/ 2;
    return halved < minBatchSize ? minBatchSize : halved;
  }

  /// Computes bounded exponential backoff delay `min(max, base * 2^failures) + jitter`.
  Duration computeBackoffDelay({
    required int failureCount,
    int? peerSuggestedDelayMs,
  }) {
    final exp = failureCount <= 0 ? 0 : (failureCount > 10 ? 10 : failureCount - 1);
    final rawMs = baseBackoff.inMilliseconds * (1 << exp);
    final cappedMs = rawMs > maxBackoff.inMilliseconds
        ? maxBackoff.inMilliseconds
        : rawMs;
    final jitterSpan = (cappedMs * jitterRatio).round();
    final jitterMs = jitterSpan > 0 ? _random.nextInt(jitterSpan + 1) : 0;
    var totalMs = cappedMs + jitterMs;
    if (peerSuggestedDelayMs != null && peerSuggestedDelayMs > totalMs) {
      totalMs = peerSuggestedDelayMs > maxBackoff.inMilliseconds
          ? maxBackoff.inMilliseconds
          : peerSuggestedDelayMs;
    }
    return Duration(milliseconds: totalMs);
  }
}

/// Per-counter replication progress snapshot exposed to `SyncStatusScreen`.
class PeerSyncProgress {
  const PeerSyncProgress({
    required this.nodeId,
    required this.displayName,
    required this.host,
    required this.port,
    required this.paired,
    required this.livenessStatus,
    this.rttMs,
    this.lastSentHlc,
    this.lastAckedHlc,
    this.lastRemoteHlc,
    this.lastSyncAtMs,
    this.consecutiveFailures = 0,
    this.nextRetryAtMs,
    this.currentBatchSize = 32,
    this.throttledByBackpressure = false,
    this.syncedEventCount = 0,
    this.lastError,
  });

  final String nodeId;
  final String displayName;
  final String host;
  final int port;
  final bool paired;
  final PeerLivenessStatus livenessStatus;
  final int? rttMs;
  final HlcTimestamp? lastSentHlc;
  final HlcTimestamp? lastAckedHlc;
  final HlcTimestamp? lastRemoteHlc;
  final int? lastSyncAtMs;
  final int consecutiveFailures;
  final int? nextRetryAtMs;
  final int currentBatchSize;
  final bool throttledByBackpressure;
  final int syncedEventCount;
  final String? lastError;

  bool isInBackoffAt(int nowMs) =>
      nextRetryAtMs != null && nowMs < nextRetryAtMs!;

  PeerSyncProgress copyWith({
    String? displayName,
    String? host,
    int? port,
    bool? paired,
    PeerLivenessStatus? livenessStatus,
    int? rttMs,
    HlcTimestamp? lastSentHlc,
    HlcTimestamp? lastAckedHlc,
    HlcTimestamp? lastRemoteHlc,
    int? lastSyncAtMs,
    int? consecutiveFailures,
    int? nextRetryAtMs,
    bool clearNextRetry = false,
    int? currentBatchSize,
    bool? throttledByBackpressure,
    int? syncedEventCount,
    String? lastError,
    bool clearLastError = false,
  }) {
    return PeerSyncProgress(
      nodeId: nodeId,
      displayName: displayName ?? this.displayName,
      host: host ?? this.host,
      port: port ?? this.port,
      paired: paired ?? this.paired,
      livenessStatus: livenessStatus ?? this.livenessStatus,
      rttMs: rttMs ?? this.rttMs,
      lastSentHlc: lastSentHlc ?? this.lastSentHlc,
      lastAckedHlc: lastAckedHlc ?? this.lastAckedHlc,
      lastRemoteHlc: lastRemoteHlc ?? this.lastRemoteHlc,
      lastSyncAtMs: lastSyncAtMs ?? this.lastSyncAtMs,
      consecutiveFailures: consecutiveFailures ?? this.consecutiveFailures,
      nextRetryAtMs:
          clearNextRetry ? null : (nextRetryAtMs ?? this.nextRetryAtMs),
      currentBatchSize: currentBatchSize ?? this.currentBatchSize,
      throttledByBackpressure:
          throttledByBackpressure ?? this.throttledByBackpressure,
      syncedEventCount: syncedEventCount ?? this.syncedEventCount,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
    );
  }
}

/// Immutable UI & diagnostic snapshot emitted by [SyncEngine] (`Phase 104`).
class SyncEngineSnapshot {
  const SyncEngineSnapshot({
    required this.state,
    required this.localNodeId,
    required this.pendingOutboxCount,
    required this.activeBatchSize,
    required this.backpressureActive,
    required this.peers,
    this.localHighWaterHlc,
    this.lastSuccessfulSyncMs,
    this.lastErrorMessage,
    this.totalEventsAppliedFromPeers = 0,
    this.totalRetriesScheduled = 0,
  });

  final SyncEngineState state;
  final String localNodeId;
  final int pendingOutboxCount;
  final int activeBatchSize;
  final bool backpressureActive;
  final List<PeerSyncProgress> peers;
  final HlcTimestamp? localHighWaterHlc;
  final int? lastSuccessfulSyncMs;
  final String? lastErrorMessage;
  final int totalEventsAppliedFromPeers;
  final int totalRetriesScheduled;

  int get connectedCounterCount => peers
      .where(
        (PeerSyncProgress p) =>
            p.paired &&
            (p.livenessStatus == PeerLivenessStatus.online ||
                p.livenessStatus == PeerLivenessStatus.discovered),
      )
      .length;

  int get backoffCounterCount =>
      peers.where((PeerSyncProgress p) => p.consecutiveFailures > 0).length;
}

/// Multi-counter replication state machine handling incremental HLC cursor
/// exchange, adaptive AIMD batch throttling, and exponential-backoff socket
/// recovery (`Phase 104`).
class SyncEngine {
  SyncEngine({
    required this.localNodeId,
    required this.peerRegistry,
    required this.exchangeClient,
    this.backpressurePolicy,
    this.mergeEngine = const CrdtMergeEngine(),
    this.clock = const SystemClock(),
    this.syncInterval = const Duration(seconds: 5),
    CounterReplicaState? initialReplicaState,
    this.onRemoteEventsApplied,
  })  : _policy = backpressurePolicy ?? SyncBackpressurePolicy(),
        _replicaState = initialReplicaState ?? CounterReplicaState.empty();

  final String localNodeId;
  final PeerRegistry peerRegistry;
  final SyncPeerExchangeClient exchangeClient;
  final SyncBackpressurePolicy? backpressurePolicy;
  final CrdtMergeEngine mergeEngine;
  final AppClock clock;
  final Duration syncInterval;
  final Future<void> Function(
    List<CrdtDomainEvent> remoteEvents,
    CounterReplicaState mergedState,
  )? onRemoteEventsApplied;

  final SyncBackpressurePolicy _policy;
  final List<CrdtDomainEvent> _outbox = <CrdtDomainEvent>[];
  final Map<String, PeerSyncProgress> _peerProgress =
      <String, PeerSyncProgress>{};
  final StreamController<SyncEngineSnapshot> _snapshotController =
      StreamController<SyncEngineSnapshot>.broadcast();

  CounterReplicaState _replicaState;
  SyncEngineState _state = SyncEngineState.idle;
  int? _lastSuccessfulSyncMs;
  String? _lastErrorMessage;
  int _totalEventsAppliedFromPeers = 0;
  int _totalRetriesScheduled = 0;
  bool _syncInFlight = false;
  Timer? _periodicTimer;
  StreamSubscription<List<PeerRecord>>? _peersSub;

  SyncEngineState get state => _state;
  CounterReplicaState get replicaState => _replicaState;
  List<CrdtDomainEvent> get outbox => List<CrdtDomainEvent>.unmodifiable(_outbox);

  SyncEngineSnapshot get snapshot => _buildSnapshot();
  Stream<SyncEngineSnapshot> watchSnapshot() => _snapshotController.stream;

  void start() {
    if (_state == SyncEngineState.disposed) return;
    _syncPeersFromRegistry(peerRegistry.peers);
    _peersSub ??= peerRegistry.watchPeers().listen(_syncPeersFromRegistry);
    _periodicTimer ??= Timer.periodic(
      syncInterval,
      (_) => unawaited(syncAllEligible()),
    );
    _emit();
  }

  void pause() {
    if (_state == SyncEngineState.disposed) return;
    _state = SyncEngineState.paused;
    _emit();
  }

  void resume() {
    if (_state != SyncEngineState.paused) return;
    _state = SyncEngineState.idle;
    _emit();
  }

  /// Appends a local Phase 101 event to the sync outbox and folds it into CRDT state.
  void enqueueLocalEvent(CrdtDomainEvent event) {
    if (_state == SyncEngineState.disposed) return;
    final alreadyQueued = _outbox.any(
      (CrdtDomainEvent e) => e.eventId == event.eventId,
    );
    if (!alreadyQueued) {
      _outbox.add(event);
      _outbox.sort((CrdtDomainEvent a, CrdtDomainEvent b) => a.hlc.compareTo(b.hlc));
    }
    _replicaState = mergeEngine.foldEvent(_replicaState, event);
    _emit();
  }

  /// Imports pending events from Phase 101 [EventLogRepository] beyond our watermark.
  Future<int> ingestFromEventLog(EventLogRepository eventLogRepo) async {
    final records = await eventLogRepo.listCausalEvents(
      afterHlc: _replicaState.highWaterHlc,
      limit: 500,
    );
    var added = 0;
    for (final rec in records) {
      final event = CrdtDomainEvent(
        eventId: rec.row.eventId,
        entityType: rec.row.entityType,
        entityId: rec.row.entityId,
        eventType: rec.row.eventType,
        hlc: rec.hlc,
        payload: rec.payload.cast<String, Object?>(),
      );
      final before = _outbox.length;
      enqueueLocalEvent(event);
      if (_outbox.length > before) added++;
    }
    return added;
  }

  /// Computes pending outbox count taking the minimum peer ack cursor into account.
  int pendingOutboxCount() {
    if (_outbox.isEmpty) return 0;
    final pairedPeers = _peerProgress.values.where((PeerSyncProgress p) => p.paired);
    if (pairedPeers.isEmpty) return _outbox.length;

    var maxPending = 0;
    for (final peer in pairedPeers) {
      final count = _eventsAfterCursor(peer.lastAckedHlc).length;
      if (count > maxPending) maxPending = count;
    }
    return maxPending;
  }

  /// Prunes outbox entries acknowledged by all currently paired counters.
  int compactAcknowledgedOutbox() {
    final paired = _peerProgress.values
        .where((PeerSyncProgress p) => p.paired)
        .toList(growable: false);
    if (paired.isEmpty) return 0;
    HlcTimestamp? minAcked;
    for (final peer in paired) {
      final acked = peer.lastAckedHlc;
      if (acked == null) return 0;
      if (minAcked == null || acked.compareTo(minAcked) < 0) {
        minAcked = acked;
      }
    }
    if (minAcked == null) return 0;
    final before = _outbox.length;
    _outbox.removeWhere(
      (CrdtDomainEvent e) => e.hlc.compareTo(minAcked!) <= 0,
    );
    final removed = before - _outbox.length;
    if (removed > 0) _emit();
    return removed;
  }

  /// Triggers an immediate sync pass across all paired counters whose backoff
  /// timer has elapsed (or all paired counters when [forceIgnoreBackoff] is true).
  Future<void> syncAllEligible({bool forceIgnoreBackoff = false}) async {
    if (_state == SyncEngineState.paused ||
        _state == SyncEngineState.disposed ||
        _syncInFlight) {
      return;
    }
    _syncInFlight = true;
    try {
      _state = SyncEngineState.discovering;
      _syncPeersFromRegistry(peerRegistry.peers);
      _emit();

      final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
      final eligible = peerRegistry.peers
          .where((PeerRecord peer) => peer.paired && peer.isReachable)
          .where((PeerRecord peer) {
            if (forceIgnoreBackoff) return true;
            final progress = _peerProgress[peer.nodeId];
            return progress == null || !progress.isInBackoffAt(nowMs);
          })
          .toList(growable: false);

      for (final peer in eligible) {
        if (_state == SyncEngineState.paused ||
            _state == SyncEngineState.disposed) {
          break;
        }
        await syncPeer(peer.nodeId, forceIgnoreBackoff: forceIgnoreBackoff);
      }

      compactAcknowledgedOutbox();

      if (_state != SyncEngineState.paused &&
          _state != SyncEngineState.disposed) {
        final hasAnyBackoff = _peerProgress.values.any(
          (PeerSyncProgress p) => p.consecutiveFailures > 0 || p.throttledByBackpressure,
        );
        _state = hasAnyBackoff
            ? SyncEngineState.throttledBackoff
            : SyncEngineState.idle;
      }
      _emit();
    } finally {
      _syncInFlight = false;
    }
  }

  /// Runs cursor exchange + throttled batch push against a single peer counter.
  Future<bool> syncPeer(
    String peerNodeId, {
    bool forceIgnoreBackoff = false,
  }) async {
    final peerRecord = peerRegistry.peerFor(peerNodeId);
    if (peerRecord == null || !peerRecord.paired) return false;

    final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
    var progress = _ensureProgress(peerRecord);
    if (!forceIgnoreBackoff && progress.isInBackoffAt(nowMs)) {
      return false;
    }

    try {
      _state = SyncEngineState.exchangingCursors;
      _emit();

      final localCursor = SyncCursor(
        nodeId: localNodeId,
        highWaterHlc: progress.lastRemoteHlc ?? _replicaState.highWaterHlc,
        acknowledgedEventCount: _totalEventsAppliedFromPeers,
        maxAcceptBatchSize: progress.currentBatchSize,
      );

      final exchange = await exchangeClient.exchangeCursor(
        peer: peerRecord,
        localCursor: localCursor,
      );

      var remoteCursorHlc = progress.lastAckedHlc;
      if (exchange.remoteCursor.highWaterHlc != null) {
        final advertised = exchange.remoteCursor.highWaterHlc!;
        if (remoteCursorHlc == null || advertised.compareTo(remoteCursorHlc) > 0) {
          remoteCursorHlc = advertised;
        }
      }

      // Apply any remote events & CRDT deltas returned during cursor exchange.
      await _applyRemoteExchange(peerNodeId, exchange);
      progress = _peerProgress[peerNodeId] ?? progress;

      // Only stream events strictly newer than the peer's acknowledged HLC.
      final pendingForPeer = _eventsAfterCursor(remoteCursorHlc);
      if (pendingForPeer.isEmpty) {
        final doneAt = clock.now().toUtc().millisecondsSinceEpoch;
        _peerProgress[peerNodeId] = progress.copyWith(
          lastAckedHlc: remoteCursorHlc,
          lastSyncAtMs: doneAt,
          consecutiveFailures: 0,
          clearNextRetry: true,
          throttledByBackpressure: exchange.remoteCursor.backpressureActive,
          currentBatchSize: exchange.remoteCursor.backpressureActive
              ? _policy.nextBatchSizeOnBackpressure(progress.currentBatchSize)
              : progress.currentBatchSize,
          clearLastError: true,
        );
        _lastSuccessfulSyncMs = doneAt;
        _lastErrorMessage = null;
        _emit();
        return true;
      }

      _state = SyncEngineState.streamingDeltas;
      _emit();

      var cursorIndex = 0;
      var backpressureRounds = 0;
      while (cursorIndex < pendingForPeer.length) {
        if (_state == SyncEngineState.paused ||
            _state == SyncEngineState.disposed) {
          break;
        }

        final batchCap = progress.currentBatchSize.clamp(
          _policy.minBatchSize,
          exchange.remoteCursor.maxAcceptBatchSize > 0
              ? exchange.remoteCursor.maxAcceptBatchSize
              : _policy.maxBatchSize,
        );
        final end = (cursorIndex + batchCap < pendingForPeer.length)
            ? cursorIndex + batchCap
            : pendingForPeer.length;
        final batch = pendingForPeer.sublist(cursorIndex, end);

        final pushResult = await exchangeClient.pushDeltaBatch(
          peer: peerRecord,
          events: batch,
        );

        final ackedInBatch = batch
            .where((CrdtDomainEvent e) => pushResult.ackedEventIds.contains(e.eventId))
            .toList(growable: false);

        if (ackedInBatch.isNotEmpty) {
          final highestAck = ackedInBatch.last.hlc;
          remoteCursorHlc = (remoteCursorHlc == null ||
                  highestAck.compareTo(remoteCursorHlc) > 0)
              ? highestAck
              : remoteCursorHlc;
        }

        cursorIndex = end;

        if (pushResult.peerRequestedBackpressure) {
          backpressureRounds++;
          final throttledBatch = _policy.nextBatchSizeOnBackpressure(
            progress.currentBatchSize,
          );
          final waitDelay = _policy.computeBackoffDelay(
            failureCount: backpressureRounds,
            peerSuggestedDelayMs: pushResult.suggestedRetryDelayMs,
          );
          final retryAt = clock.now().toUtc().millisecondsSinceEpoch +
              waitDelay.inMilliseconds;
          _totalRetriesScheduled++;
          progress = progress.copyWith(
            lastSentHlc: batch.last.hlc,
            lastAckedHlc: remoteCursorHlc,
            syncedEventCount: progress.syncedEventCount + ackedInBatch.length,
            currentBatchSize: throttledBatch,
            throttledByBackpressure: true,
            nextRetryAtMs: retryAt,
          );
          _peerProgress[peerNodeId] = progress;
          _state = SyncEngineState.throttledBackoff;
          _emit();
          // Pause remaining batches until backoff window elapses when peer is congested.
          if (backpressureRounds >= _policy.maxConsecutiveBackpressureRounds ||
              pushResult.suggestedRetryDelayMs > 0) {
            return true;
          }
        } else {
          final nextBatch = _policy.nextBatchSizeOnSuccess(
            progress.currentBatchSize,
            peerMaxBatchSize: exchange.remoteCursor.maxAcceptBatchSize,
          );
          final ackAt = clock.now().toUtc().millisecondsSinceEpoch;
          progress = progress.copyWith(
            lastSentHlc: batch.last.hlc,
            lastAckedHlc: remoteCursorHlc,
            syncedEventCount: progress.syncedEventCount + ackedInBatch.length,
            lastSyncAtMs: ackAt,
            consecutiveFailures: 0,
            clearNextRetry: true,
            currentBatchSize: nextBatch,
            throttledByBackpressure: false,
            clearLastError: true,
          );
          _peerProgress[peerNodeId] = progress;
          _lastSuccessfulSyncMs = ackAt;
          _lastErrorMessage = null;
          _emit();
        }
      }

      return true;
    } on SocketException catch (e) {
      _recordPeerFailure(peerNodeId, progress, e.message);
      return false;
    } on TimeoutException catch (e) {
      _recordPeerFailure(peerNodeId, progress, e.message ?? 'Sync timeout');
      return false;
    } on AppFailure catch (e) {
      _recordPeerFailure(peerNodeId, progress, e.message);
      return false;
    } on Object catch (e) {
      _recordPeerFailure(peerNodeId, progress, e.toString());
      return false;
    }
  }

  Future<void> _applyRemoteExchange(
    String peerNodeId,
    CursorExchangeResult exchange,
  ) async {
    if (exchange.remoteEvents.isEmpty && exchange.remoteCrdtDelta == null) {
      return;
    }
    var nextState = _replicaState;
    HlcTimestamp? latestRemote = _peerProgress[peerNodeId]?.lastRemoteHlc;
    final newlyApplied = <CrdtDomainEvent>[];

    for (final ev in exchange.remoteEvents) {
      final had = nextState.hasAppliedEvent(ev.eventId);
      nextState = mergeEngine.foldEvent(nextState, ev);
      if (!had) {
        newlyApplied.add(ev);
      }
      if (latestRemote == null || ev.hlc.compareTo(latestRemote) > 0) {
        latestRemote = ev.hlc;
      }
    }

    if (exchange.remoteCrdtDelta != null) {
      nextState = mergeEngine.merge(nextState, exchange.remoteCrdtDelta!);
      final deltaHlc = exchange.remoteCrdtDelta!.highWaterHlc;
      if (deltaHlc != null &&
          (latestRemote == null || deltaHlc.compareTo(latestRemote) > 0)) {
        latestRemote = deltaHlc;
      }
    }

    _replicaState = nextState;
    _totalEventsAppliedFromPeers += newlyApplied.length;
    if (latestRemote != null) {
      final existing = _peerProgress[peerNodeId];
      if (existing != null) {
        _peerProgress[peerNodeId] = existing.copyWith(lastRemoteHlc: latestRemote);
      }
    }

    if (newlyApplied.isNotEmpty && onRemoteEventsApplied != null) {
      await onRemoteEventsApplied!(newlyApplied, _replicaState);
    }
  }

  void _recordPeerFailure(
    String peerNodeId,
    PeerSyncProgress progress,
    String errorMessage,
  ) {
    final nextFailures = progress.consecutiveFailures + 1;
    final delay = _policy.computeBackoffDelay(failureCount: nextFailures);
    final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
    final throttledBatch =
        _policy.nextBatchSizeOnBackpressure(progress.currentBatchSize);
    _totalRetriesScheduled++;
    _lastErrorMessage = errorMessage;
    _state = SyncEngineState.throttledBackoff;

    _peerProgress[peerNodeId] = progress.copyWith(
      consecutiveFailures: nextFailures,
      nextRetryAtMs: nowMs + delay.inMilliseconds,
      currentBatchSize: throttledBatch,
      throttledByBackpressure: true,
      lastError: errorMessage,
    );
    _emit();
  }

  List<CrdtDomainEvent> _eventsAfterCursor(HlcTimestamp? cursorHlc) {
    if (cursorHlc == null) {
      return List<CrdtDomainEvent>.from(_outbox);
    }
    return _outbox
        .where((CrdtDomainEvent e) => e.hlc.compareTo(cursorHlc) > 0)
        .toList(growable: false);
  }

  void _syncPeersFromRegistry(List<PeerRecord> registryPeers) {
    for (final peer in registryPeers) {
      if (peer.nodeId == localNodeId) continue;
      final existing = _peerProgress[peer.nodeId];
      if (existing == null) {
        _peerProgress[peer.nodeId] = PeerSyncProgress(
          nodeId: peer.nodeId,
          displayName: peer.displayName,
          host: peer.host,
          port: peer.port,
          paired: peer.paired,
          livenessStatus: peer.status,
          rttMs: peer.rttMs,
          currentBatchSize: _policy.initialBatchSize,
        );
      } else {
        _peerProgress[peer.nodeId] = existing.copyWith(
          displayName: peer.displayName,
          host: peer.host,
          port: peer.port,
          paired: peer.paired,
          livenessStatus: peer.status,
          rttMs: peer.rttMs,
        );
      }
    }
    _emit();
  }

  PeerSyncProgress _ensureProgress(PeerRecord peer) {
    final existing = _peerProgress[peer.nodeId];
    if (existing != null) return existing;
    final created = PeerSyncProgress(
      nodeId: peer.nodeId,
      displayName: peer.displayName,
      host: peer.host,
      port: peer.port,
      paired: peer.paired,
      livenessStatus: peer.status,
      rttMs: peer.rttMs,
      currentBatchSize: _policy.initialBatchSize,
    );
    _peerProgress[peer.nodeId] = created;
    return created;
  }

  SyncEngineSnapshot _buildSnapshot() {
    final sortedPeers = _peerProgress.values.toList()
      ..sort((PeerSyncProgress a, PeerSyncProgress b) =>
          a.nodeId.compareTo(b.nodeId));
    var minBatch = _policy.initialBatchSize;
    var anyThrottled = false;
    if (sortedPeers.isNotEmpty) {
      minBatch = sortedPeers.first.currentBatchSize;
      for (final p in sortedPeers) {
        if (p.currentBatchSize < minBatch) minBatch = p.currentBatchSize;
        if (p.throttledByBackpressure) anyThrottled = true;
      }
    }
    return SyncEngineSnapshot(
      state: _state,
      localNodeId: localNodeId,
      localHighWaterHlc: _replicaState.highWaterHlc,
      pendingOutboxCount: pendingOutboxCount(),
      activeBatchSize: minBatch,
      backpressureActive:
          anyThrottled || _state == SyncEngineState.throttledBackoff,
      lastSuccessfulSyncMs: _lastSuccessfulSyncMs,
      lastErrorMessage: _lastErrorMessage,
      totalEventsAppliedFromPeers: _totalEventsAppliedFromPeers,
      totalRetriesScheduled: _totalRetriesScheduled,
      peers: List<PeerSyncProgress>.unmodifiable(sortedPeers),
    );
  }

  void _emit() {
    if (!_snapshotController.isClosed) {
      _snapshotController.add(_buildSnapshot());
    }
  }

  Future<void> dispose() async {
    _state = SyncEngineState.disposed;
    _periodicTimer?.cancel();
    _periodicTimer = null;
    await _peersSub?.cancel();
    _peersSub = null;
    if (!_snapshotController.isClosed) {
      unawaited(_snapshotController.close());
    }
  }
}

/// Abstract read/control controller consumed by [SyncStatusScreen] (`Phase 104`).
abstract interface class SyncStatusController {
  SyncEngineSnapshot get currentSnapshot;
  Stream<SyncEngineSnapshot> watchSnapshot();
  Future<void> triggerSyncAll();
  Future<void> triggerSyncPeer(String peerNodeId);
  void togglePause();
}

/// Live adapter wrapping a [SyncEngine] for [SyncStatusScreen].
class LiveSyncStatusController implements SyncStatusController {
  const LiveSyncStatusController(this.engine);

  final SyncEngine engine;

  @override
  SyncEngineSnapshot get currentSnapshot => engine.snapshot;

  @override
  Stream<SyncEngineSnapshot> watchSnapshot() => engine.watchSnapshot();

  @override
  Future<void> triggerSyncAll() =>
      engine.syncAllEligible(forceIgnoreBackoff: true);

  @override
  Future<void> triggerSyncPeer(String peerNodeId) =>
      engine.syncPeer(peerNodeId, forceIgnoreBackoff: true);

  @override
  void togglePause() {
    if (engine.state == SyncEngineState.paused) {
      engine.resume();
    } else {
      engine.pause();
    }
  }
}

class _OfflineStandaloneExchangeClient implements SyncPeerExchangeClient {
  @override
  Future<CursorExchangeResult> exchangeCursor({
    required PeerRecord peer,
    required SyncCursor localCursor,
  }) async {
    return CursorExchangeResult(remoteCursor: SyncCursor(nodeId: peer.nodeId));
  }

  @override
  Future<SyncBatchPushResult> pushDeltaBatch({
    required PeerRecord peer,
    required List<CrdtDomainEvent> events,
    CounterReplicaState? crdtDelta,
  }) async {
    return const SyncBatchPushResult(ackedEventIds: <String>{});
  }
}

/// Default local [PeerRegistry] provider using mDNS/NSD discovery (`Phase 104`).
final meshPeerRegistryProvider = Provider<PeerRegistry>((Ref ref) {
  final registry = PeerRegistry(
    localNodeId: ref.watch(nodeIdentityProvider),
    backend: InMemoryMdnsBackend(InMemoryMdnsBus()),
    clock: ref.watch(appClockProvider),
  );
  ref.onDispose(() => unawaited(registry.dispose()));
  return registry;
});

/// Default multi-counter [SyncEngine] provider scoped to the active node (`Phase 104`).
final syncEngineProvider = Provider<SyncEngine>((Ref ref) {
  final engine = SyncEngine(
    localNodeId: ref.watch(nodeIdentityProvider),
    peerRegistry: ref.watch(meshPeerRegistryProvider),
    exchangeClient: _OfflineStandaloneExchangeClient(),
    clock: ref.watch(appClockProvider),
  )..start();
  ref.onDispose(() => unawaited(engine.dispose()));
  return engine;
});

/// UI controller consumed by [SyncStatusScreen]; easily overridable in tests.
final syncStatusControllerProvider = Provider<SyncStatusController>((Ref ref) {
  return LiveSyncStatusController(ref.watch(syncEngineProvider));
});

/// Reactive snapshot stream powering [SyncStatusScreen].
final syncStatusSnapshotProvider = StreamProvider<SyncEngineSnapshot>((Ref ref) {
  final controller = ref.watch(syncStatusControllerProvider);
  final out = StreamController<SyncEngineSnapshot>();
  out.add(controller.currentSnapshot);
  final sub = controller.watchSnapshot().listen(
    out.add,
    onError: out.addError,
    onDone: () => unawaited(out.close()),
  );
  ref.onDispose(() {
    unawaited(sub.cancel());
    unawaited(out.close());
  });
  return out.stream;
});
