// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';

import 'package:billbench/data/database/tables/sync_outbox_table.dart';

/// Transport abstraction for peer-to-peer LAN counter sync (mDNS + WebSocket).
abstract interface class LanPeerTransport {
  Future<Set<String>> sendBatch(List<SyncOutboxEvent> events);
}

/// Local Wi-Fi WebSocket client transport for syncing outbox deltas with a peer counter.
class WebSocketLanTransport implements LanPeerTransport {
  const WebSocketLanTransport({required this.peerUri});

  final Uri peerUri;

  @override
  Future<Set<String>> sendBatch(List<SyncOutboxEvent> events) async {
    final socket = await WebSocket.connect(peerUri.toString())
        .timeout(const Duration(seconds: 5));
    try {
      socket.add(
        jsonEncode({
          'events': events.map((e) => e.toJson()).toList(growable: false),
        }),
      );
      final rawReply = await socket.first.timeout(const Duration(seconds: 5));
      final decoded = jsonDecode(rawReply as String) as Map<String, dynamic>;
      final acked = (decoded['ackedIds'] as List<dynamic>).cast<String>();
      return acked.toSet();
    } finally {
      await socket.close();
    }
  }
}

/// Coordinates idempotent outbox delta flushing and deduplicated remote ingestion
/// across counters on the same shop Wi-Fi LAN.
class LanSyncService {
  LanSyncService({required LanPeerTransport transport})
      : _transport = transport; // ignore: prefer_initializing_formals

  final LanPeerTransport _transport;
  final List<SyncOutboxEvent> _outbox = [];
  final Set<String> _appliedRemoteIds = {};
  final List<SyncOutboxEvent> _appliedRemoteEvents = [];

  List<SyncOutboxEvent> get outbox => List.unmodifiable(_outbox);
  List<SyncOutboxEvent> get appliedRemoteEvents =>
      List.unmodifiable(_appliedRemoteEvents);

  void enqueueDelta(SyncOutboxEvent event) {
    final exists = _outbox.any((e) => e.eventId == event.eventId);
    if (!exists) {
      _outbox.add(event);
    }
  }

  /// Sends all `pending` outbox events to the peer counter and marks acknowledged ones `acked`.
  Future<int> flushPending() async {
    final pending = _outbox
        .where((e) => e.status == SyncOutboxStatus.pending)
        .toList(growable: false);
    if (pending.isEmpty) return 0;

    final ackedIds = await _transport.sendBatch(pending);
    var ackCount = 0;
    for (var i = 0; i < _outbox.length; i++) {
      if (ackedIds.contains(_outbox[i].eventId) &&
          _outbox[i].status == SyncOutboxStatus.pending) {
        _outbox[i] = _outbox[i].copyWith(status: SyncOutboxStatus.acked);
        ackCount++;
      }
    }
    return ackCount;
  }

  /// Applies remote events idempotently, returning all acknowledged `eventId`s.
  Future<Set<String>> receiveRemoteBatch(
    List<SyncOutboxEvent> events, {
    required Future<void> Function(SyncOutboxEvent event) onApply,
  }) async {
    final acked = <String>{};
    for (final event in events) {
      if (_appliedRemoteIds.contains(event.eventId)) {
        acked.add(event.eventId);
        continue;
      }
      await onApply(event);
      _appliedRemoteIds.add(event.eventId);
      _appliedRemoteEvents.add(event);
      acked.add(event.eventId);
    }
    return acked;
  }
}
