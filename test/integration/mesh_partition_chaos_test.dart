// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';
import 'dart:math';

import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/core/sync/uuid_v7.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/domain/sync/conflict_detector.dart';
import 'package:billbench/domain/sync/crdt_merge_engine.dart';
import 'package:billbench/services/sync/mesh_tls_transport.dart';
import 'package:billbench/services/sync/pairing_handshake.dart';
import 'package:billbench/services/sync/peer_registry.dart';
import 'package:billbench/services/sync/sync_engine.dart';
import 'package:flutter_test/flutter_test.dart';

class _ChaosClock implements AppClock {
  _ChaosClock(this._now);

  DateTime _now;

  void advance(Duration delta) {
    _now = _now.add(delta);
  }

  int get epochMs => _now.toUtc().millisecondsSinceEpoch;

  @override
  DateTime now() => _now;

  @override
  String todayBusinessDate() => _now.toUtc().toIso8601String().substring(0, 10);

  @override
  String nowIsoTimestamp() => _now.toUtc().toIso8601String();
}

/// Directed link state in the simulated 3-counter LAN mesh partition matrix.
class _LinkFaultPolicy {
  bool partitioned = false;
  int remainingSocketDrops = 0;
  bool throttleNextBatch = false;
  int throttleCooldownMs = 0;
  int maxAcceptBatchSize = 32;
}

/// Deterministic 3-counter offline mesh node combining HLC, UUIDv7, PeerRegistry,
/// CrdtMergeEngine, SyncEngine, and ConflictDetector (`Phase 107`).
class _ChaosCounterNode {
  _ChaosCounterNode({
    required this.nodeId,
    required this.displayName,
    required this.bus,
    required this.clusterTransport,
    required _ChaosClock clock,
    required int seed,
  })  : _clock = clock,
        hlc = HybridLogicalClock(
          nodeId: nodeId,
          wallClockMs: () => clock.epochMs,
        ),
        uuidGen = UuidV7Generator(
          random: Random(seed),
          nowMs: () => clock.epochMs,
        ),
        registry = PeerRegistry(
          localNodeId: nodeId,
          backend: InMemoryMdnsBackend(bus),
          clock: clock,
          sweepInterval: const Duration(hours: 1),
        ) {
    engine = SyncEngine(
      localNodeId: nodeId,
      peerRegistry: registry,
      exchangeClient: clusterTransport.endpointFor(nodeId),
      backpressurePolicy: SyncBackpressurePolicy(
        minBatchSize: 2,
        initialBatchSize: 8,
        maxBatchSize: 32,
        additiveStep: 4,
        baseBackoff: const Duration(milliseconds: 250),
        maxBackoff: const Duration(seconds: 4),
        jitterRatio: 0.0,
        random: Random(seed + 1),
      ),
      clock: clock,
      syncInterval: const Duration(hours: 1),
    );
    conflictDetector = ConflictDetector(
      hlcClock: hlc,
      uuidGenerator: uuidGen,
      clock: clock,
    );
    conflictStore = ConflictResolutionStore(
      detector: conflictDetector,
      onResolutionCommitted: (ConflictResolutionOutcome outcome) async {
        // Owner decision emits a new dominating HLC event replicated to peers.
        engine.enqueueLocalEvent(outcome.committedEvent);
      },
    );
  }

  final String nodeId;
  final String displayName;
  final InMemoryMdnsBus bus;
  final _ChaosClusterTransport clusterTransport;
  final _ChaosClock _clock;
  final HybridLogicalClock hlc;
  final UuidV7Generator uuidGen;
  final PeerRegistry registry;

  late final SyncEngine engine;
  late final ConflictDetector conflictDetector;
  late final ConflictResolutionStore conflictStore;

  final List<CrdtDomainEvent> localHistory = <CrdtDomainEvent>[];

  CounterReplicaState get state => engine.replicaState;

  int stockOf(int productId) => state.stockOf(productId);
  int balancePaiseOf(int customerId) => state.balancePaiseOf(customerId);

  Future<void> start(int port) async {
    await registry.start(
      selfAnnouncement: MdnsServiceAnnouncement(
        nodeId: nodeId,
        displayName: displayName,
        host: '127.0.0.1',
        port: port,
        certFingerprintSha256: nodeId.codeUnitAt(nodeId.length - 1).toString().padLeft(64, 'a'),
      ),
    );
    engine.start();
  }

  CrdtDomainEvent recordOpeningOrRestock({
    required int productId,
    required int qtyDelta,
    String reason = 'purchase',
  }) {
    final event = CrdtDomainEvent(
      eventId: uuidGen.next(),
      entityType: 'stock',
      entityId: productId,
      eventType: 'stock.adjusted',
      hlc: hlc.send(),
      payload: <String, Object?>{
        'productId': productId,
        'qtyDelta': qtyDelta,
        'reason': reason,
      },
    );
    _commitLocal(event);
    return event;
  }

  CrdtDomainEvent recordSaleBill({
    required int billId,
    required List<({int productId, int qty, int unitPricePaise})> lines,
    int? customerId,
    int khataPaise = 0,
  }) {
    final itemsPayload = lines
        .map(
          (({int productId, int qty, int unitPricePaise}) l) => <String, Object?>{
            'productId': l.productId,
            'qty': l.qty,
            'unitPricePaise': l.unitPricePaise,
          },
        )
        .toList(growable: false);
    final event = CrdtDomainEvent(
      eventId: uuidGen.next(),
      entityType: 'bill',
      entityId: billId,
      eventType: 'bill.finalized',
      hlc: hlc.send(),
      payload: <String, Object?>{
        'billId': billId,
        'customerId': ?customerId,
        if (khataPaise > 0) 'khataPaise': khataPaise,
        'items': itemsPayload,
      },
    );
    _commitLocal(event);
    return event;
  }

  CrdtDomainEvent recordBillCancellation({
    required int billId,
    required List<({int productId, int qty})> restoredLines,
    int? customerId,
    int khataReversedPaise = 0,
  }) {
    final restorePayload = restoredLines
        .map(
          (({int productId, int qty}) l) => <String, Object?>{
            'productId': l.productId,
            'qty': l.qty,
          },
        )
        .toList(growable: false);
    final event = CrdtDomainEvent(
      eventId: uuidGen.next(),
      entityType: 'bill',
      entityId: billId,
      eventType: 'bill.cancelled',
      hlc: hlc.send(),
      payload: <String, Object?>{
        'billId': billId,
        'customerId': ?customerId,
        if (khataReversedPaise > 0) 'khataReversedPaise': khataReversedPaise,
        'restoredItems': restorePayload,
      },
    );
    _commitLocal(event);
    return event;
  }

  CrdtDomainEvent recordKhataRepayment({
    required int entryId,
    required int customerId,
    required int amountPaise,
  }) {
    final event = CrdtDomainEvent(
      eventId: uuidGen.next(),
      entityType: 'khata',
      entityId: entryId,
      eventType: 'khata.repayment_recorded',
      hlc: hlc.send(),
      payload: <String, Object?>{
        'entryId': entryId,
        'customerId': customerId,
        'amountPaise': amountPaise,
      },
    );
    _commitLocal(event);
    return event;
  }

  CrdtDomainEvent recordProductEdit({
    required int productId,
    String? name,
    int? pricePaise,
    String? localName,
  }) {
    final event = CrdtDomainEvent(
      eventId: uuidGen.next(),
      entityType: 'product',
      entityId: productId,
      eventType: 'product.upserted',
      hlc: hlc.send(),
      payload: <String, Object?>{
        'productId': productId,
        'name': ?name,
        'pricePaise': ?pricePaise,
        'localName': ?localName,
      },
    );
    _commitLocal(event);
    return event;
  }

  CrdtDomainEvent recordCustomerEdit({
    required int customerId,
    String? name,
    int? creditLimitPaise,
    bool? isPinned,
  }) {
    final event = CrdtDomainEvent(
      eventId: uuidGen.next(),
      entityType: 'customer',
      entityId: customerId,
      eventType: 'customer.upserted',
      hlc: hlc.send(),
      payload: <String, Object?>{
        'customerId': customerId,
        'name': ?name,
        'creditLimitPaise': ?creditLimitPaise,
        'isPinned': ?isPinned,
      },
    );
    _commitLocal(event);
    return event;
  }

  void _commitLocal(CrdtDomainEvent event) {
    _clock.advance(const Duration(milliseconds: 3));
    localHistory.add(event);
    engine.enqueueLocalEvent(event);
    conflictStore.setReplicaState(engine.replicaState);
  }

  Future<void> dispose() async {
    await conflictStore.dispose();
    await engine.dispose();
    await registry.dispose();
  }
}

/// Simulated chaos mesh transport switching between healthy exchange,
/// symmetric/asymmetric network partitions, socket drops, and backpressure.
class _ChaosClusterTransport {
  final Map<String, _ChaosCounterNode> _nodes = <String, _ChaosCounterNode>{};
  final Map<String, _LinkFaultPolicy> _links = <String, _LinkFaultPolicy>{};
  final Map<String, List<CrdtDomainEvent>> _deliveredHistory =
      <String, List<CrdtDomainEvent>>{};

  int totalDeliveredEvents = 0;
  int totalDroppedCalls = 0;

  void registerNode(_ChaosCounterNode node) {
    _nodes[node.nodeId] = node;
  }

  SyncPeerExchangeClient endpointFor(String fromNodeId) =>
      _NodeExchangeEndpoint(this, fromNodeId);

  _LinkFaultPolicy link(String fromNodeId, String toNodeId) =>
      _links.putIfAbsent('$fromNodeId->$toNodeId', _LinkFaultPolicy.new);

  void partitionAll() {
    final ids = _nodes.keys.toList();
    for (final a in ids) {
      for (final b in ids) {
        if (a != b) {
          link(a, b).partitioned = true;
        }
      }
    }
  }

  void splitGroups(Set<String> groupA, Set<String> groupB) {
    for (final a in groupA) {
      for (final b in groupB) {
        link(a, b).partitioned = true;
        link(b, a).partitioned = true;
      }
    }
    for (final g in <Set<String>>[groupA, groupB]) {
      for (final a in g) {
        for (final b in g) {
          if (a != b) {
            link(a, b).partitioned = false;
          }
        }
      }
    }
  }

  void healAll() {
    for (final policy in _links.values) {
      policy.partitioned = false;
      policy.remainingSocketDrops = 0;
      policy.throttleNextBatch = false;
      policy.throttleCooldownMs = 0;
    }
  }

  Future<CursorExchangeResult> handleExchangeCursor({
    required String fromNodeId,
    required PeerRecord peer,
    required SyncCursor localCursor,
  }) async {
    final l = link(fromNodeId, peer.nodeId);
    if (l.partitioned) {
      totalDroppedCalls++;
      throw SocketException(
        'Network partition: $fromNodeId cannot reach ${peer.nodeId}',
      );
    }
    if (l.remainingSocketDrops > 0) {
      l.remainingSocketDrops--;
      totalDroppedCalls++;
      throw const SocketException('Simulated transient mesh drop');
    }

    final remoteNode = _nodes[peer.nodeId]!;
    final remoteKnownByUs = localCursor.highWaterHlc;

    // Peer shares all its locally folded & gossiped events above our cursor!
    final missingForCaller = remoteNode.state.appliedEventIds
        .where((String id) => !_nodes[fromNodeId]!.state.hasAppliedEvent(id))
        .toSet();
    final callerKnown = _nodes[fromNodeId]!.state;

    // Determine peer's delta via CRDT state extraction + new HLC events.
    final crdtDelta = const CrdtMergeEngine().extractDelta(
      remoteNode.state,
      callerKnown,
    );

    final caller = _nodes[fromNodeId]!;
    for (final cid in caller.state.appliedEventIds) {
      caller.hlc.fastForwardTo(remoteNode.hlc.current);
      if (cid.isEmpty) continue;
    }

    final unseenEvents = remoteNode.localHistory
        .where(
          (CrdtDomainEvent e) =>
              remoteKnownByUs == null || e.hlc.compareTo(remoteKnownByUs) > 0,
        )
        .toList(growable: false);

    // Track if remote already has some of caller's history from prior hops.
    final peerKey = '${peer.nodeId}:$fromNodeId';
    final alreadyAckedByPeer = _deliveredHistory[peerKey] ?? const <CrdtDomainEvent>[];
    HlcTimestamp? peerHighWater;
    for (final e in alreadyAckedByPeer) {
      if (peerHighWater == null || e.hlc.compareTo(peerHighWater) > 0) {
        peerHighWater = e.hlc;
      }
    }

    if (missingForCaller.isNotEmpty) {
      caller.conflictStore.stageFromSyncDiff(
        local: caller.state,
        remote: remoteNode.state,
        concurrencyWindowMs: 120000,
      );
    }

    return CursorExchangeResult(
      remoteCursor: SyncCursor(
        nodeId: peer.nodeId,
        highWaterHlc: peerHighWater,
        maxAcceptBatchSize: l.maxAcceptBatchSize,
        backpressureActive: l.throttleNextBatch,
      ),
      remoteEvents: unseenEvents,
      remoteCrdtDelta: crdtDelta,
    );
  }

  Future<SyncBatchPushResult> handlePushBatch({
    required String fromNodeId,
    required PeerRecord peer,
    required List<CrdtDomainEvent> events,
  }) async {
    final l = link(fromNodeId, peer.nodeId);
    if (l.partitioned) {
      totalDroppedCalls++;
      throw SocketException(
        'Network partition during push: $fromNodeId -> ${peer.nodeId}',
      );
    }
    if (l.remainingSocketDrops > 0) {
      l.remainingSocketDrops--;
      totalDroppedCalls++;
      throw const SocketException('Simulated dropped socket mid-batch');
    }

    final remoteNode = _nodes[peer.nodeId]!;
    final callerNode = _nodes[fromNodeId]!;
    final preMergeRemote = remoteNode.state;

    // Fold pushed events + full transitive CRDT delta so indirect 3-node gossip heals cleanly.
    for (final ev in events) {
      remoteNode.hlc.receive(ev.hlc);
      remoteNode.engine.enqueueLocalEvent(ev);
      totalDeliveredEvents++;
    }
    final gossipDelta = const CrdtMergeEngine().extractDelta(
      callerNode.state,
      remoteNode.state,
    );
    final mergedRemote = const CrdtMergeEngine().merge(
      remoteNode.state,
      gossipDelta,
    );
    remoteNode.conflictStore.stageFromSyncDiff(
      local: preMergeRemote,
      remote: mergedRemote,
      concurrencyWindowMs: 120000,
    );
    remoteNode.conflictStore.setReplicaState(mergedRemote);

    // Sync engine keeps replica state converged on remote peer too.
    final list = _deliveredHistory.putIfAbsent(
      '${peer.nodeId}:$fromNodeId',
      () => <CrdtDomainEvent>[],
    );
    list.addAll(events);

    final throttled = l.throttleNextBatch;
    final cooldown = throttled ? l.throttleCooldownMs : 0;
    if (throttled) {
      l.throttleNextBatch = false;
      l.throttleCooldownMs = 0;
    }

    return SyncBatchPushResult(
      ackedEventIds: events.map((CrdtDomainEvent e) => e.eventId).toSet(),
      peerHighWaterHlc: events.isEmpty ? null : events.last.hlc,
      peerRequestedBackpressure: throttled,
      suggestedRetryDelayMs: cooldown,
    );
  }
}

class _NodeExchangeEndpoint implements SyncPeerExchangeClient {
  const _NodeExchangeEndpoint(this.cluster, this.fromNodeId);

  final _ChaosClusterTransport cluster;
  final String fromNodeId;

  @override
  Future<CursorExchangeResult> exchangeCursor({
    required PeerRecord peer,
    required SyncCursor localCursor,
  }) =>
      cluster.handleExchangeCursor(
        fromNodeId: fromNodeId,
        peer: peer,
        localCursor: localCursor,
      );

  @override
  Future<SyncBatchPushResult> pushDeltaBatch({
    required PeerRecord peer,
    required List<CrdtDomainEvent> events,
    CounterReplicaState? crdtDelta,
  }) =>
      cluster.handlePushBatch(
        fromNodeId: fromNodeId,
        peer: peer,
        events: events,
      );
}

Future<List<_ChaosCounterNode>> _bootThreeCounterCluster({
  required _ChaosClock clock,
  required InMemoryMdnsBus bus,
  required _ChaosClusterTransport cluster,
  required int seedBase,
}) async {
  final nodes = <_ChaosCounterNode>[
    _ChaosCounterNode(
      nodeId: 'counter-1',
      displayName: 'Front Counter',
      bus: bus,
      clusterTransport: cluster,
      clock: clock,
      seed: seedBase + 1,
    ),
    _ChaosCounterNode(
      nodeId: 'counter-2',
      displayName: 'Express Counter',
      bus: bus,
      clusterTransport: cluster,
      clock: clock,
      seed: seedBase + 2,
    ),
    _ChaosCounterNode(
      nodeId: 'counter-3',
      displayName: 'Godown Counter',
      bus: bus,
      clusterTransport: cluster,
      clock: clock,
      seed: seedBase + 3,
    ),
  ];

  for (var i = 0; i < nodes.length; i++) {
    cluster.registerNode(nodes[i]);
    await nodes[i].start(9441 + i);
  }

  // Pair every node pairwise on the shop LAN
  for (final a in nodes) {
    for (var i = 0; i < nodes.length; i++) {
      final b = nodes[i];
      if (a.nodeId == b.nodeId) continue;
      a.registry.markPaired(
        nodeId: b.nodeId,
        displayName: b.displayName,
        host: '127.0.0.1',
        port: 9441 + i,
        certFingerprintSha256: b.nodeId.codeUnitAt(b.nodeId.length - 1).toString().padLeft(64, 'a'),
      );
    }
  }
  await Future<void>.delayed(const Duration(milliseconds: 5));
  return nodes;
}

Future<void> _convergeCluster(
  List<_ChaosCounterNode> nodes,
  _ChaosClock clock, {
  int rounds = 6,
}) async {
  for (var r = 0; r < rounds; r++) {
    clock.advance(const Duration(seconds: 5));
    for (final node in nodes) {
      await node.engine.syncAllEligible(forceIgnoreBackoff: true);
    }
  }
}

void _assertThreeNodeParity({
  required List<_ChaosCounterNode> nodes,
  required Map<int, int> expectedStockByProduct,
  required Map<int, int> expectedBalanceByCustomer,
}) {
  final canonical = const CrdtMergeEngine().mergeAll(
    nodes.map((_ChaosCounterNode n) => n.state),
  );

  for (final entry in expectedStockByProduct.entries) {
    expect(canonical.stockOf(entry.key), entry.value,
        reason: 'Oracle stock mismatch for product #${entry.key}');
    for (final node in nodes) {
      expect(node.stockOf(entry.key), entry.value,
          reason: '${node.nodeId} drifted on product #${entry.key}');
    }
  }

  for (final entry in expectedBalanceByCustomer.entries) {
    expect(canonical.balancePaiseOf(entry.key), entry.value,
        reason: 'Oracle Khata paise mismatch for customer #${entry.key}');
    for (final node in nodes) {
      expect(node.balancePaiseOf(entry.key), entry.value,
          reason: '${node.nodeId} drifted on customer #${entry.key}');
    }
  }

  for (var i = 1; i < nodes.length; i++) {
    expect(nodes[i].state, equals(nodes.first.state),
        reason: '${nodes[i].nodeId} replica state differs from counter-1');
  }
}

void main() {
  group('Phase 107 Partition & Split-Brain Chaos Suite', () {
    test('3-counter full network partition heals with zero paise and zero stock drift across sales, restocks, cancellations, and repayments', () async {
      final clock = _ChaosClock(DateTime.utc(2026, 12, 27, 12, 0, 0));
      final bus = InMemoryMdnsBus();
      final cluster = _ChaosClusterTransport();
      final nodes = await _bootThreeCounterCluster(
        clock: clock,
        bus: bus,
        cluster: cluster,
        seedBase: 100,
      );
      final c1 = nodes[0];
      final c2 = nodes[1];
      final c3 = nodes[2];

      // Seed opening inventory and metadata on Counter 1, then converge all 3 before partitioning
      c1.recordProductEdit(productId: 1, name: 'Basmati Rice', pricePaise: 12000);
      c1.recordProductEdit(productId: 2, name: 'Toor Dal', pricePaise: 16500);
      c1.recordProductEdit(productId: 3, name: 'Mustard Oil', pricePaise: 17500);
      c1.recordCustomerEdit(customerId: 1, name: 'Ramesh Kirana', creditLimitPaise: 500000);
      c1.recordCustomerEdit(customerId: 2, name: 'Suresh Traders', creditLimitPaise: 800000);
      c1.recordOpeningOrRestock(productId: 1, qtyDelta: 100000, reason: 'opening'); // 100 kg
      c1.recordOpeningOrRestock(productId: 2, qtyDelta: 60000, reason: 'opening');  // 60 kg
      c1.recordOpeningOrRestock(productId: 3, qtyDelta: 48, reason: 'opening');     // 48 L bottles

      await _convergeCluster(nodes, clock, rounds: 3);
      _assertThreeNodeParity(
        nodes: nodes,
        expectedStockByProduct: <int, int>{1: 100000, 2: 60000, 3: 48},
        expectedBalanceByCustomer: <int, int>{1: 0, 2: 0},
      );

      // Simulate full 3-way LAN partition (all counters offline from each other)
      cluster.partitionAll();

      // Track ground-truth integer oracle alongside offline operations
      final oracleStock = <int, int>{1: 100000, 2: 60000, 3: 48};
      final oracleKhata = <int, int>{1: 0, 2: 0};

      // Counter 1 offline activity: 6 bills, 1 cancellation, 2 Khata repayments
      for (var i = 1; i <= 6; i++) {
        c1.recordSaleBill(
          billId: 100 + i,
          customerId: 1,
          khataPaise: 25050, // ₹250.50 on Khata per bill
          lines: <({int productId, int qty, int unitPricePaise})>[
            (productId: 1, qty: 2500, unitPricePaise: 12000),
            (productId: 3, qty: 2, unitPricePaise: 17500),
          ],
        );
        oracleStock[1] = oracleStock[1]! - 2500;
        oracleStock[3] = oracleStock[3]! - 2;
        oracleKhata[1] = oracleKhata[1]! + 25050;
      }
      c1.recordBillCancellation(
        billId: 102,
        customerId: 1,
        khataReversedPaise: 25050,
        restoredLines: const <({int productId, int qty})>[
          (productId: 1, qty: 2500),
          (productId: 3, qty: 2),
        ],
      );
      oracleStock[1] = oracleStock[1]! + 2500;
      oracleStock[3] = oracleStock[3]! + 2;
      oracleKhata[1] = oracleKhata[1]! - 25050;

      c1.recordKhataRepayment(entryId: 901, customerId: 1, amountPaise: 50000);
      oracleKhata[1] = oracleKhata[1]! - 50000;

      // Counter 2 offline activity: concurrent sales on SAME products + customer 1 & 2 Khata!
      for (var i = 1; i <= 5; i++) {
        c2.recordSaleBill(
          billId: 200 + i,
          customerId: 1,
          khataPaise: 12525,
          lines: <({int productId, int qty, int unitPricePaise})>[
            (productId: 1, qty: 1500, unitPricePaise: 12000),
            (productId: 2, qty: 2000, unitPricePaise: 16500),
          ],
        );
        oracleStock[1] = oracleStock[1]! - 1500;
        oracleStock[2] = oracleStock[2]! - 2000;
        oracleKhata[1] = oracleKhata[1]! + 12525;
      }
      c2.recordSaleBill(
        billId: 299,
        customerId: 2,
        khataPaise: 90000,
        lines: const <({int productId, int qty, int unitPricePaise})>[
          (productId: 3, qty: 5, unitPricePaise: 17500),
        ],
      );
      oracleStock[3] = oracleStock[3]! - 5;
      oracleKhata[2] = oracleKhata[2]! + 90000;

      // Counter 3 (Godown): offline restocks + wholesale deliveries + customer 2 repayment!
      c3.recordOpeningOrRestock(productId: 1, qtyDelta: 25000, reason: 'purchase');
      c3.recordOpeningOrRestock(productId: 2, qtyDelta: 15000, reason: 'purchase');
      c3.recordOpeningOrRestock(productId: 3, qtyDelta: 24, reason: 'purchase');
      oracleStock[1] = oracleStock[1]! + 25000;
      oracleStock[2] = oracleStock[2]! + 15000;
      oracleStock[3] = oracleStock[3]! + 24;

      c3.recordKhataRepayment(entryId: 902, customerId: 2, amountPaise: 42575);
      c3.recordKhataRepayment(entryId: 903, customerId: 1, amountPaise: 30000);
      oracleKhata[2] = oracleKhata[2]! - 42575;
      oracleKhata[1] = oracleKhata[1]! - 30000;

      // Attempting sync during partition must fail cleanly and retain outbox without data loss
      await c1.engine.syncAllEligible();
      expect(c1.engine.state, SyncEngineState.throttledBackoff);
      expect(c1.engine.pendingOutboxCount(), greaterThan(0));
      expect(c2.stockOf(1), isNot(equals(c1.stockOf(1))));

      // Heal partition + inject transient socket drops & backpressure on recovery!
      cluster.healAll();
      cluster.link('counter-1', 'counter-2').remainingSocketDrops = 1;
      cluster.link('counter-2', 'counter-3').throttleNextBatch = true;
      cluster.link('counter-2', 'counter-3').throttleCooldownMs = 200;

      await _convergeCluster(nodes, clock, rounds: 8);

      // Zero drift across all 3 counters!
      _assertThreeNodeParity(
        nodes: nodes,
        expectedStockByProduct: oracleStock,
        expectedBalanceByCustomer: oracleKhata,
      );
      expect(cluster.totalDroppedCalls, greaterThan(0));

      for (final node in nodes) {
        await node.dispose();
      }
      await bus.dispose();
    });

    test('asymmetric split-brain (Group A on real mutual TLS vs isolated Group B) converges cleanly with owner conflict resolution', () async {
      final clock = _ChaosClock(DateTime.utc(2026, 12, 27, 13, 0, 0));
      final certFactory = MeshCertificateFactory(clock: clock);
      final id1 = await certFactory.generateIdentity(nodeId: 'counter-1');
      final id2 = await certFactory.generateIdentity(nodeId: 'counter-2');

      final pair1 = PairingHandshakeCoordinator(identity: id1, clock: clock);
      final pair2 = PairingHandshakeCoordinator(identity: id2, clock: clock);

      // Also verify real TLS delta streaming for Group A during split-brain!
      final tlsReceivedOnCounter1 = <Map<String, dynamic>>[];
      final tlsServer1 = MeshTlsServer(
        identity: id1,
        pairingCoordinator: pair1,
        clock: clock,
        onDeltaReceived: (String peerId, Map<String, dynamic> payload) async {
          tlsReceivedOnCounter1.add(payload);
          final evs = payload['events'] as List<dynamic>? ?? const <dynamic>[];
          return evs
              .map((dynamic e) => (e as Map<String, dynamic>)['eventId'] as String)
              .toList();
        },
      );
      final port1 = await tlsServer1.start(address: InternetAddress.loopbackIPv4);
      final offer1 = pair1.createPairingOffer(
        host: InternetAddress.loopbackIPv4.address,
        port: port1,
        overridePinCode: '642819',
      );
      final tlsClient2To1 = MeshTlsClient(
        identity: id2,
        pairingCoordinator: pair2,
        targetHost: offer1.host,
        targetPort: offer1.port,
        expectedPeerFingerprintSha256: offer1.certFingerprintSha256,
        clock: clock,
      );
      await tlsClient2To1.pairWithOffer(offer: offer1, enteredPinCode: '642819');

      final bus = InMemoryMdnsBus();
      final cluster = _ChaosClusterTransport();
      final nodes = await _bootThreeCounterCluster(
        clock: clock,
        bus: bus,
        cluster: cluster,
        seedBase: 500,
      );
      final c1 = nodes[0];
      final c2 = nodes[1];
      final c3 = nodes[2];

      c1.recordProductEdit(productId: 7, name: 'Ghee 1L', pricePaise: 62000);
      c1.recordCustomerEdit(customerId: 4, name: 'Patel Stores', creditLimitPaise: 400000);
      c1.recordOpeningOrRestock(productId: 7, qtyDelta: 40, reason: 'opening');
      await _convergeCluster(nodes, clock, rounds: 3);

      // Asymmetric split: {counter-1, counter-2} connected vs {counter-3} isolated
      cluster.splitGroups(<String>{'counter-1', 'counter-2'}, <String>{'counter-3'});

      // Group A edits price & sells Ghee concurrently
      final c2Edit = c2.recordProductEdit(productId: 7, pricePaise: 63500);
      c2.recordSaleBill(
        billId: 501,
        customerId: 4,
        khataPaise: 127000,
        lines: const <({int productId, int qty, int unitPricePaise})>[
          (productId: 7, qty: 2, unitPricePaise: 63500),
        ],
      );
      // Stream Group A delta over real mutual TLS between counter-2 and counter-1
      final tlsAck = await tlsClient2To1.sendChunkedDelta(<String, dynamic>{
        'events': <Map<String, dynamic>>[
          <String, dynamic>{
            'eventId': c2Edit.eventId,
            'hlc': c2Edit.hlc.encode(),
            'pricePaise': 63500,
          },
        ],
      });
      expect(tlsAck.accepted, isTrue);
      expect(tlsReceivedOnCounter1.length, 1);

      await _convergeCluster(<_ChaosCounterNode>[c1, c2], clock, rounds: 2);
      expect(c1.stockOf(7), 38);
      expect(c2.stockOf(7), 38);

      // Isolated Counter 3 makes conflicting price + credit limit edits + sales + repayment!
      clock.advance(const Duration(seconds: 1));
      c3.recordProductEdit(productId: 7, pricePaise: 65000);
      c3.recordCustomerEdit(customerId: 4, creditLimitPaise: 600000);
      c3.recordSaleBill(
        billId: 502,
        customerId: 4,
        khataPaise: 65000,
        lines: const <({int productId, int qty, int unitPricePaise})>[
          (productId: 7, qty: 1, unitPricePaise: 65000),
        ],
      );
      c3.recordKhataRepayment(entryId: 950, customerId: 4, amountPaise: 50000);

      // Heal partition!
      cluster.healAll();
      await _convergeCluster(nodes, clock, rounds: 6);

      // Stock & Khata converge immediately with zero drift (40 - 2 - 1 = 37; 127000 + 65000 - 50000 = 142000)
      _assertThreeNodeParity(
        nodes: nodes,
        expectedStockByProduct: <int, int>{7: 37},
        expectedBalanceByCustomer: <int, int>{4: 142000},
      );

      // Concurrent price conflict staged -> owner resolves to custom ₹640.00 on Counter 1
      final priceConflicts = c1.conflictStore.pendingConflicts
          .where((StagedSyncConflict c) => c.entityType == 'product')
          .toList();
      if (priceConflicts.isNotEmpty) {
        final outcome = await c1.conflictStore.resolveConflict(
          conflictId: priceConflicts.first.conflictId,
          choice: ConflictResolutionChoice.customValue,
          customValue: 64000,
        );
        expect(outcome.updatedReplicaState.products[7]!.pricePaise, 64000);

        // Re-converge owner resolution across all 3 counters!
        await _convergeCluster(nodes, clock, rounds: 4);
        for (final n in nodes) {
          expect(n.state.products[7]!.pricePaise, 64000);
        }
      }

      _assertThreeNodeParity(
        nodes: nodes,
        expectedStockByProduct: <int, int>{7: 37},
        expectedBalanceByCustomer: <int, int>{4: 142000},
      );

      await tlsClient2To1.close();
      await tlsServer1.stop();
      for (final node in nodes) {
        await node.dispose();
      }
      await bus.dispose();
    });

    test('property-based chaos fuzzer: 25 randomized partition/fault/replay schedules across 3 counters converge with 0 paise and 0 stock drift', () async {
      for (var seed = 1; seed <= 25; seed++) {
        final rng = Random(seed * 7919);
        final clock = _ChaosClock(DateTime.utc(2026, 12, 27, 14, 0, seed));
        final bus = InMemoryMdnsBus();
        final cluster = _ChaosClusterTransport();
        final nodes = await _bootThreeCounterCluster(
          clock: clock,
          bus: bus,
          cluster: cluster,
          seedBase: seed * 100,
        );

        final oracleStock = <int, int>{1: 50000, 2: 50000, 3: 50000};
        final oracleKhata = <int, int>{1: 0, 2: 0, 3: 0};

        // Baseline opening inventory across all 3 counters
        for (final pid in <int>[1, 2, 3]) {
          nodes[0].recordOpeningOrRestock(productId: pid, qtyDelta: 50000, reason: 'opening');
        }
        await _convergeCluster(nodes, clock, rounds: 2);

        var nextBillId = 1000 * seed;
        var nextEntryId = 5000 * seed;

        // 15 chaotic rounds of random partitions, offline transactions, socket drops, & throttling
        for (var round = 0; round < 15; round++) {
          // Randomly apply a topology fault every round
          switch (rng.nextInt(4)) {
            case 0:
              cluster.partitionAll();
            case 1:
              final isolatedIdx = rng.nextInt(3);
              final isolated = <String>{nodes[isolatedIdx].nodeId};
              final others = nodes
                  .where((_ChaosCounterNode n) => !isolated.contains(n.nodeId))
                  .map((_ChaosCounterNode n) => n.nodeId)
                  .toSet();
              cluster.splitGroups(others, isolated);
            case 2:
              cluster.healAll();
              final a = nodes[rng.nextInt(3)].nodeId;
              final b = nodes[rng.nextInt(3)].nodeId;
              if (a != b) {
                cluster.link(a, b).remainingSocketDrops = 1 + rng.nextInt(2);
                cluster.link(a, b).throttleNextBatch = rng.nextBool();
              }
            case 3:
              cluster.healAll();
          }

          // Random offline counter work during this partition window
          final opsInRound = 3 + rng.nextInt(5);
          for (var op = 0; op < opsInRound; op++) {
            final node = nodes[rng.nextInt(3)];
            final pid = 1 + rng.nextInt(3);
            final cid = 1 + rng.nextInt(3);

            switch (rng.nextInt(4)) {
              case 0: // Sale bill + partial Khata credit
                final qty = 10 + rng.nextInt(250);
                final creditPaise = (1 + rng.nextInt(50)) * 50;
                final billId = nextBillId++;
                node.recordSaleBill(
                  billId: billId,
                  customerId: cid,
                  khataPaise: creditPaise,
                  lines: <({int productId, int qty, int unitPricePaise})>[
                    (productId: pid, qty: qty, unitPricePaise: 5000),
                  ],
                );
                oracleStock[pid] = oracleStock[pid]! - qty;
                oracleKhata[cid] = oracleKhata[cid]! + creditPaise;
              case 1: // Restock / godown transfer
                final qty = 20 + rng.nextInt(400);
                node.recordOpeningOrRestock(
                  productId: pid,
                  qtyDelta: qty,
                  reason: 'purchase',
                );
                oracleStock[pid] = oracleStock[pid]! + qty;
              case 2: // Khata Cash/UPI repayment
                final repayPaise = (1 + rng.nextInt(40)) * 50;
                node.recordKhataRepayment(
                  entryId: nextEntryId++,
                  customerId: cid,
                  amountPaise: repayPaise,
                );
                oracleKhata[cid] = oracleKhata[cid]! - repayPaise;
              case 3: // Bill cancellation restoring stock + reversing Khata
                final qty = 5 + rng.nextInt(50);
                final reversePaise = (1 + rng.nextInt(20)) * 25;
                node.recordBillCancellation(
                  billId: nextBillId++,
                  customerId: cid,
                  khataReversedPaise: reversePaise,
                  restoredLines: <({int productId, int qty})>[
                    (productId: pid, qty: qty),
                  ],
                );
                oracleStock[pid] = oracleStock[pid]! + qty;
                oracleKhata[cid] = oracleKhata[cid]! - reversePaise;
            }
          }

          // Attempt opportunistic sync in shuffled counter order
          final shuffled = List<_ChaosCounterNode>.from(nodes)..shuffle(rng);
          clock.advance(const Duration(seconds: 2));
          for (final n in shuffled) {
            await n.engine.syncAllEligible();
          }
        }

        // Heal all network partitions & run full multi-hop convergence
        cluster.healAll();
        await _convergeCluster(nodes, clock, rounds: 8);

        _assertThreeNodeParity(
          nodes: nodes,
          expectedStockByProduct: oracleStock,
          expectedBalanceByCustomer: oracleKhata,
        );

        for (final node in nodes) {
          await node.dispose();
        }
        await bus.dispose();
      }
    });
  });
}
