// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';

/// Connectivity & heartbeat liveness status of a LAN mesh counter peer (`Phase 103`).
enum PeerLivenessStatus {
  discovered,
  online,
  stale,
  offline,
}

/// Lifecycle notification emitted by [PeerRegistry].
enum PeerRegistryEventType {
  discovered,
  updated,
  paired,
  stale,
  offline,
  removed,
}

class PeerRegistryEvent {
  const PeerRegistryEvent({
    required this.type,
    required this.peer,
    required this.timestampMs,
  });

  final PeerRegistryEventType type;
  final PeerRecord peer;
  final int timestampMs;
}

/// Service record advertised over mDNS/NSD (`_billbench-sync._tcp.local`).
class MdnsServiceAnnouncement {
  const MdnsServiceAnnouncement({
    required this.nodeId,
    required this.displayName,
    required this.host,
    required this.port,
    required this.certFingerprintSha256,
    this.serviceType = '_billbench-sync._tcp',
    this.protocolVersion = 1,
    this.capabilities = const <String>['tls-v1', 'crdt-v1'],
  });

  factory MdnsServiceAnnouncement.fromJson(Map<String, dynamic> json) {
    final nodeId = (json['nodeId'] as String? ?? '').trim();
    final host = (json['host'] as String? ?? '').trim();
    final port = json['port'] as int? ?? 0;
    final fp = (json['fp'] as String? ?? '').trim().toLowerCase();
    if (nodeId.isEmpty || host.isEmpty || port <= 0 || port > 65535) {
      throw const ValidationFailure('Malformed mDNS service announcement.');
    }
    return MdnsServiceAnnouncement(
      nodeId: nodeId,
      displayName: (json['displayName'] as String? ?? nodeId).trim(),
      host: host,
      port: port,
      certFingerprintSha256: fp,
      serviceType: (json['serviceType'] as String? ?? '_billbench-sync._tcp'),
      protocolVersion: json['proto'] as int? ?? 1,
      capabilities: (json['caps'] as List<dynamic>? ?? const <dynamic>[])
          .cast<String>(),
    );
  }

  final String nodeId;
  final String displayName;
  final String host;
  final int port;
  final String certFingerprintSha256;
  final String serviceType;
  final int protocolVersion;
  final List<String> capabilities;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'nodeId': nodeId,
        'displayName': displayName,
        'host': host,
        'port': port,
        'fp': certFingerprintSha256,
        'serviceType': serviceType,
        'proto': protocolVersion,
        'caps': capabilities,
      };

  Map<String, String> toTxtRecords() => <String, String>{
        'node': nodeId,
        'name': displayName,
        'fp': certFingerprintSha256.length >= 16
            ? certFingerprintSha256.substring(0, 16)
            : certFingerprintSha256,
        'proto': protocolVersion.toString(),
        'caps': capabilities.join(','),
      };
}

/// Discovered/paired counter peer tracked by [PeerRegistry] (`Phase 103`).
class PeerRecord {
  const PeerRecord({
    required this.nodeId,
    required this.displayName,
    required this.host,
    required this.port,
    required this.certFingerprintSha256,
    required this.paired,
    required this.status,
    required this.lastSeenMs,
    this.rttMs,
    this.protocolVersion = 1,
    this.capabilities = const <String>[],
  });

  final String nodeId;
  final String displayName;
  final String host;
  final int port;
  final String certFingerprintSha256;
  final bool paired;
  final PeerLivenessStatus status;
  final int lastSeenMs;
  final int? rttMs;
  final int protocolVersion;
  final List<String> capabilities;

  bool get isReachable =>
      status == PeerLivenessStatus.online ||
      status == PeerLivenessStatus.discovered;

  PeerRecord copyWith({
    String? displayName,
    String? host,
    int? port,
    String? certFingerprintSha256,
    bool? paired,
    PeerLivenessStatus? status,
    int? lastSeenMs,
    int? rttMs,
    int? protocolVersion,
    List<String>? capabilities,
  }) {
    return PeerRecord(
      nodeId: nodeId,
      displayName: displayName ?? this.displayName,
      host: host ?? this.host,
      port: port ?? this.port,
      certFingerprintSha256:
          certFingerprintSha256 ?? this.certFingerprintSha256,
      paired: paired ?? this.paired,
      status: status ?? this.status,
      lastSeenMs: lastSeenMs ?? this.lastSeenMs,
      rttMs: rttMs ?? this.rttMs,
      protocolVersion: protocolVersion ?? this.protocolVersion,
      capabilities: capabilities ?? this.capabilities,
    );
  }
}

/// Abstract mDNS / NSD discovery transport adapter supporting both real Wi-Fi
/// multicast (`224.0.0.251:5353`) and deterministic in-memory test buses (`Phase 103`).
abstract interface class MdnsDiscoveryBackend {
  Stream<MdnsServiceAnnouncement> get discoveries;
  Stream<String> get withdrawals;

  Future<void> start();
  Future<void> announce(MdnsServiceAnnouncement service);
  Future<void> withdraw(String nodeId);
  Future<void> stop();
}

/// Shared deterministic mDNS/NSD bus allowing multi-node LAN discovery tests
/// without depending on host OS multicast firewall rules.
class InMemoryMdnsBus {
  final Map<String, MdnsServiceAnnouncement> _services =
      <String, MdnsServiceAnnouncement>{};
  final StreamController<MdnsServiceAnnouncement> _announceController =
      StreamController<MdnsServiceAnnouncement>.broadcast();
  final StreamController<String> _withdrawController =
      StreamController<String>.broadcast();

  List<MdnsServiceAnnouncement> get currentServices =>
      List<MdnsServiceAnnouncement>.unmodifiable(_services.values);

  Stream<MdnsServiceAnnouncement> get onAnnounce => _announceController.stream;
  Stream<String> get onWithdraw => _withdrawController.stream;

  void publish(MdnsServiceAnnouncement service) {
    _services[service.nodeId] = service;
    if (!_announceController.isClosed) {
      _announceController.add(service);
    }
  }

  void unpublish(String nodeId) {
    if (_services.remove(nodeId) != null && !_withdrawController.isClosed) {
      _withdrawController.add(nodeId);
    }
  }

  Future<void> dispose() async {
    if (!_announceController.isClosed) {
      unawaited(_announceController.close());
    }
    if (!_withdrawController.isClosed) {
      unawaited(_withdrawController.close());
    }
  }
}

/// [MdnsDiscoveryBackend] backed by an [InMemoryMdnsBus].
class InMemoryMdnsBackend implements MdnsDiscoveryBackend {
  InMemoryMdnsBackend(this.bus);

  final InMemoryMdnsBus bus;
  final StreamController<MdnsServiceAnnouncement> _discoveries =
      StreamController<MdnsServiceAnnouncement>.broadcast();
  final StreamController<String> _withdrawals =
      StreamController<String>.broadcast();

  StreamSubscription<MdnsServiceAnnouncement>? _announceSub;
  StreamSubscription<String>? _withdrawSub;
  String? _announcedNodeId;
  bool _started = false;

  @override
  Stream<MdnsServiceAnnouncement> get discoveries => _discoveries.stream;

  @override
  Stream<String> get withdrawals => _withdrawals.stream;

  @override
  Future<void> start() async {
    if (_started) return;
    _started = true;
    _announceSub = bus.onAnnounce.listen((MdnsServiceAnnouncement svc) {
      if (!_discoveries.isClosed) _discoveries.add(svc);
    });
    _withdrawSub = bus.onWithdraw.listen((String nodeId) {
      if (!_withdrawals.isClosed) _withdrawals.add(nodeId);
    });
    for (final existing in bus.currentServices) {
      if (!_discoveries.isClosed) _discoveries.add(existing);
    }
  }

  @override
  Future<void> announce(MdnsServiceAnnouncement service) async {
    _announcedNodeId = service.nodeId;
    bus.publish(service);
  }

  @override
  Future<void> withdraw(String nodeId) async {
    bus.unpublish(nodeId);
  }

  @override
  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    final ownId = _announcedNodeId;
    if (ownId != null) {
      bus.unpublish(ownId);
      _announcedNodeId = null;
    }
    await _announceSub?.cancel();
    await _withdrawSub?.cancel();
    if (!_discoveries.isClosed) {
      unawaited(_discoveries.close());
    }
    if (!_withdrawals.isClosed) {
      unawaited(_withdrawals.close());
    }
  }
}

/// Real UDP multicast mDNS (`224.0.0.251:5353`) peer beacon backend (`Phase 103`).
///
/// Uses minimal DNS-style service packets prefixed with `"BBMDNS1"` when
/// bound on Wi-Fi LAN sockets so counters discover peers with zero manual IP entry.
class UdpMulticastMdnsBackend implements MdnsDiscoveryBackend {
  UdpMulticastMdnsBackend({
    this.multicastGroup = '224.0.0.251',
    this.port = 5353,
  });

  static const String _packetPrefix = 'BBMDNS1:';

  final String multicastGroup;
  final int port;

  final StreamController<MdnsServiceAnnouncement> _discoveries =
      StreamController<MdnsServiceAnnouncement>.broadcast();
  final StreamController<String> _withdrawals =
      StreamController<String>.broadcast();

  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _socketSub;
  MdnsServiceAnnouncement? _selfAnnouncement;
  Timer? _reannounceTimer;

  @override
  Stream<MdnsServiceAnnouncement> get discoveries => _discoveries.stream;

  @override
  Stream<String> get withdrawals => _withdrawals.stream;

  @override
  Future<void> start() async {
    if (_socket != null) return;
    final sock = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      port,
      reuseAddress: true,
    );
    sock.multicastHops = 1;
    sock.joinMulticast(InternetAddress(multicastGroup));
    _socket = sock;
    _socketSub = sock.listen((RawSocketEvent event) {
      if (event != RawSocketEvent.read) return;
      final dgram = sock.receive();
      if (dgram == null) return;
      _handleDatagram(dgram.data);
    });
  }

  @override
  Future<void> announce(MdnsServiceAnnouncement service) async {
    _selfAnnouncement = service;
    _sendPacket(<String, dynamic>{
      'op': 'announce',
      'service': service.toJson(),
    });
    _reannounceTimer?.cancel();
    _reannounceTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      final self = _selfAnnouncement;
      if (self != null) {
        _sendPacket(<String, dynamic>{
          'op': 'announce',
          'service': self.toJson(),
        });
      }
    });
  }

  @override
  Future<void> withdraw(String nodeId) async {
    if (_selfAnnouncement?.nodeId == nodeId) {
      _selfAnnouncement = null;
    }
    _sendPacket(<String, dynamic>{
      'op': 'withdraw',
      'nodeId': nodeId,
    });
  }

  @override
  Future<void> stop() async {
    _reannounceTimer?.cancel();
    final self = _selfAnnouncement;
    if (self != null) {
      await withdraw(self.nodeId);
    }
    await _socketSub?.cancel();
    _socket?.close();
    _socket = null;
    await _discoveries.close();
    await _withdrawals.close();
  }

  void _sendPacket(Map<String, dynamic> payload) {
    final sock = _socket;
    if (sock == null) return;
    final bytes = utf8.encode('$_packetPrefix${jsonEncode(payload)}');
    try {
      sock.send(bytes, InternetAddress(multicastGroup), port);
    } on SocketException {
      // Ignore transient interface down errors while Wi-Fi reconnects.
    }
  }

  void _handleDatagram(List<int> raw) {
    final text = utf8.decode(raw, allowMalformed: true);
    if (!text.startsWith(_packetPrefix)) return;
    try {
      final decoded =
          jsonDecode(text.substring(_packetPrefix.length)) as Map<String, dynamic>;
      final op = decoded['op'] as String?;
      if (op == 'announce') {
        final svc = MdnsServiceAnnouncement.fromJson(
          decoded['service'] as Map<String, dynamic>,
        );
        if (!_discoveries.isClosed) _discoveries.add(svc);
      } else if (op == 'withdraw') {
        final nodeId = decoded['nodeId'] as String?;
        if (nodeId != null && nodeId.isNotEmpty && !_withdrawals.isClosed) {
          _withdrawals.add(nodeId);
        }
      }
    } on FormatException {
      // Ignore malformed multicast packets from unrelated hosts.
    }
  }
}

/// Zero-config LAN peer discovery & heartbeat liveness registry (`Phase 103`).
class PeerRegistry {
  PeerRegistry({
    required this.localNodeId,
    required this.backend,
    this.clock = const SystemClock(),
    this.staleAfter = const Duration(seconds: 15),
    this.offlineAfter = const Duration(seconds: 45),
    this.sweepInterval = const Duration(seconds: 5),
  });

  final String localNodeId;
  final MdnsDiscoveryBackend backend;
  final AppClock clock;
  final Duration staleAfter;
  final Duration offlineAfter;
  final Duration sweepInterval;

  final Map<String, PeerRecord> _peers = <String, PeerRecord>{};
  final StreamController<List<PeerRecord>> _peersController =
      StreamController<List<PeerRecord>>.broadcast();
  final StreamController<PeerRegistryEvent> _eventsController =
      StreamController<PeerRegistryEvent>.broadcast();

  StreamSubscription<MdnsServiceAnnouncement>? _discoverySub;
  StreamSubscription<String>? _withdrawSub;
  Timer? _sweepTimer;
  bool _started = false;

  List<PeerRecord> get peers {
    final list = _peers.values.toList()
      ..sort((PeerRecord a, PeerRecord b) => a.nodeId.compareTo(b.nodeId));
    return List<PeerRecord>.unmodifiable(list);
  }

  List<PeerRecord> get onlinePeers =>
      peers.where((PeerRecord p) => p.isReachable).toList(growable: false);

  PeerRecord? peerFor(String nodeId) => _peers[nodeId];

  Stream<List<PeerRecord>> watchPeers() => _peersController.stream;
  Stream<PeerRegistryEvent> watchEvents() => _eventsController.stream;

  Future<void> start({MdnsServiceAnnouncement? selfAnnouncement}) async {
    if (_started) return;
    _started = true;
    _discoverySub = backend.discoveries.listen(_onServiceDiscovered);
    _withdrawSub = backend.withdrawals.listen(_onServiceWithdrawn);
    await backend.start();
    if (selfAnnouncement != null) {
      await backend.announce(selfAnnouncement);
    }
    _sweepTimer = Timer.periodic(sweepInterval, (_) => sweepLiveness());
  }

  Future<void> announceSelf(MdnsServiceAnnouncement announcement) =>
      backend.announce(announcement);

  void upsertDiscoveredPeer(MdnsServiceAnnouncement service) =>
      _onServiceDiscovered(service);

  /// Records a verified TLS heartbeat ping/pong from [nodeId], marking it `online`.
  void recordHeartbeat({
    required String nodeId,
    int? rttMs,
    String? host,
    int? port,
  }) {
    final cleanId = nodeId.trim();
    if (cleanId.isEmpty || cleanId == localNodeId) return;
    final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
    final existing = _peers[cleanId];
    if (existing == null) return;

    final updated = existing.copyWith(
      status: PeerLivenessStatus.online,
      lastSeenMs: nowMs,
      rttMs: rttMs ?? existing.rttMs,
      host: host ?? existing.host,
      port: port ?? existing.port,
    );
    _peers[cleanId] = updated;
    _emit(PeerRegistryEventType.updated, updated, nowMs);
  }

  /// Marks [nodeId] as mutually paired and trusted via its pinned certificate
  /// SHA-256 fingerprint.
  void markPaired({
    required String nodeId,
    required String displayName,
    required String host,
    required int port,
    required String certFingerprintSha256,
  }) {
    final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
    final existing = _peers[nodeId];
    final updated = existing == null
        ? PeerRecord(
            nodeId: nodeId,
            displayName: displayName,
            host: host,
            port: port,
            certFingerprintSha256: certFingerprintSha256.toLowerCase(),
            paired: true,
            status: PeerLivenessStatus.online,
            lastSeenMs: nowMs,
          )
        : existing.copyWith(
            displayName: displayName,
            host: host,
            port: port,
            certFingerprintSha256: certFingerprintSha256.toLowerCase(),
            paired: true,
            status: PeerLivenessStatus.online,
            lastSeenMs: nowMs,
          );
    _peers[nodeId] = updated;
    _emit(PeerRegistryEventType.paired, updated, nowMs);
  }

  /// Transitions peers whose heartbeat age exceeds [staleAfter] or [offlineAfter].
  void sweepLiveness() {
    final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
    for (final entry in _peers.entries.toList()) {
      final peer = entry.value;
      final ageMs = nowMs - peer.lastSeenMs;
      if (ageMs >= offlineAfter.inMilliseconds &&
          peer.status != PeerLivenessStatus.offline) {
        final next = peer.copyWith(status: PeerLivenessStatus.offline);
        _peers[entry.key] = next;
        _emit(PeerRegistryEventType.offline, next, nowMs);
      } else if (ageMs >= staleAfter.inMilliseconds &&
          ageMs < offlineAfter.inMilliseconds &&
          peer.status != PeerLivenessStatus.stale) {
        final next = peer.copyWith(status: PeerLivenessStatus.stale);
        _peers[entry.key] = next;
        _emit(PeerRegistryEventType.stale, next, nowMs);
      }
    }
  }

  void _onServiceDiscovered(MdnsServiceAnnouncement service) {
    if (service.nodeId == localNodeId) return;
    final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
    final existing = _peers[service.nodeId];
    if (existing == null) {
      final record = PeerRecord(
        nodeId: service.nodeId,
        displayName: service.displayName,
        host: service.host,
        port: service.port,
        certFingerprintSha256: service.certFingerprintSha256,
        paired: false,
        status: PeerLivenessStatus.discovered,
        lastSeenMs: nowMs,
        protocolVersion: service.protocolVersion,
        capabilities: service.capabilities,
      );
      _peers[service.nodeId] = record;
      _emit(PeerRegistryEventType.discovered, record, nowMs);
      return;
    }

    // Preserve existing paired trust state even across Wi-Fi IP changes, unless
    // un-paired discovery refreshes endpoint metadata.
    final nextStatus = existing.paired
        ? PeerLivenessStatus.online
        : PeerLivenessStatus.discovered;
    final updated = existing.copyWith(
      displayName: service.displayName,
      host: service.host,
      port: service.port,
      certFingerprintSha256: existing.paired
          ? existing.certFingerprintSha256
          : service.certFingerprintSha256,
      status: nextStatus,
      lastSeenMs: nowMs,
      protocolVersion: service.protocolVersion,
      capabilities: service.capabilities,
    );
    _peers[service.nodeId] = updated;
    _emit(PeerRegistryEventType.updated, updated, nowMs);
  }

  void _onServiceWithdrawn(String nodeId) {
    final existing = _peers[nodeId];
    if (existing == null) return;
    final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
    final updated = existing.copyWith(status: PeerLivenessStatus.offline);
    _peers[nodeId] = updated;
    _emit(PeerRegistryEventType.offline, updated, nowMs);
  }

  void _emit(PeerRegistryEventType type, PeerRecord peer, int timestampMs) {
    if (!_peersController.isClosed) {
      _peersController.add(peers);
    }
    if (!_eventsController.isClosed) {
      _eventsController.add(
        PeerRegistryEvent(type: type, peer: peer, timestampMs: timestampMs),
      );
    }
  }

  Future<void> dispose() async {
    _sweepTimer?.cancel();
    await _discoverySub?.cancel();
    await _withdrawSub?.cancel();
    await backend.stop();
    if (!_peersController.isClosed) {
      unawaited(_peersController.close());
    }
    if (!_eventsController.isClosed) {
      unawaited(_eventsController.close());
    }
  }
}
