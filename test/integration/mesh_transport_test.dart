// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/core/sync/uuid_v7.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/tables/sync_outbox_table.dart';
import 'package:billbench/domain/sync/crdt_counter.dart';
import 'package:billbench/domain/sync/crdt_merge_engine.dart';
import 'package:billbench/services/sync/lan_sync_service.dart';
import 'package:billbench/services/sync/mesh_tls_transport.dart';
import 'package:billbench/services/sync/pairing_handshake.dart';
import 'package:billbench/services/sync/peer_registry.dart';
import 'package:flutter_test/flutter_test.dart';

class _MutableClock implements AppClock {
  _MutableClock(this._now);
  DateTime _now;

  void advance(Duration delta) {
    _now = _now.add(delta);
  }

  @override
  DateTime now() => _now;

  @override
  String todayBusinessDate() => _now.toUtc().toIso8601String().substring(0, 10);

  @override
  String nowIsoTimestamp() => _now.toUtc().toIso8601String();
}

void main() {
  group('Phase 103 Encrypted LAN Mesh Transport', () {
    test('PeerRegistry handles mDNS discovery, pairing state, and heartbeat liveness transitions', () async {
      final clock = _MutableClock(DateTime.utc(2026, 12, 27, 10, 0, 0));
      final bus = InMemoryMdnsBus();

      final regA = PeerRegistry(
        localNodeId: 'counter-a',
        backend: InMemoryMdnsBackend(bus),
        clock: clock,
        staleAfter: const Duration(seconds: 15),
        offlineAfter: const Duration(seconds: 45),
      );
      final regB = PeerRegistry(
        localNodeId: 'counter-b',
        backend: InMemoryMdnsBackend(bus),
        clock: clock,
      );

      await regA.start(
        selfAnnouncement: const MdnsServiceAnnouncement(
          nodeId: 'counter-a',
          displayName: 'Front Counter',
          host: '192.168.1.10',
          port: 9443,
          certFingerprintSha256: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        ),
      );
      await regB.start(
        selfAnnouncement: const MdnsServiceAnnouncement(
          nodeId: 'counter-b',
          displayName: 'Back Counter',
          host: '192.168.1.11',
          port: 9443,
          certFingerprintSha256: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        ),
      );

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(regA.peerFor('counter-b')?.status, PeerLivenessStatus.discovered);
      expect(regB.peerFor('counter-a')?.status, PeerLivenessStatus.discovered);

      regA.recordHeartbeat(nodeId: 'counter-b', rttMs: 4);
      expect(regA.peerFor('counter-b')?.status, PeerLivenessStatus.online);
      expect(regA.peerFor('counter-b')?.rttMs, 4);

      clock.advance(const Duration(seconds: 20));
      regA.sweepLiveness();
      expect(regA.peerFor('counter-b')?.status, PeerLivenessStatus.stale);

      clock.advance(const Duration(seconds: 30));
      regA.sweepLiveness();
      expect(regA.peerFor('counter-b')?.status, PeerLivenessStatus.offline);

      await regA.dispose();
      await regB.dispose();
      await bus.dispose();
    });

    test('MeshFrameDecoder handles split TCP chunks and coalesced multi-frame reads', () {
      final f1 = MeshWireFrame.json(MeshFrameType.heartbeatPing, <String, dynamic>{'seq': 1});
      final f2 = MeshWireFrame.json(MeshFrameType.deltaAck, <String, dynamic>{'transferId': 't-9'});
      final combined = Uint8List.fromList(<int>[
        ...MeshFrameCodec.encode(f1),
        ...MeshFrameCodec.encode(f2),
      ]);

      final decoder = MeshFrameDecoder();
      final out = <MeshWireFrame>[];
      // Feed 3 bytes at a time across frame boundaries
      for (var i = 0; i < combined.length; i += 3) {
        final end = (i + 3 < combined.length) ? i + 3 : combined.length;
        out.addAll(decoder.addChunk(combined.sublist(i, end)));
      }

      expect(out.length, 2);
      expect(out[0].type, MeshFrameType.heartbeatPing);
      expect(out[0].decodeJson()['seq'], 1);
      expect(out[1].type, MeshFrameType.deltaAck);
      expect(out[1].decodeJson()['transferId'], 't-9');
    });

    test('pairs two local TLS transport instances via 6-digit QR/PIN and streams chunked encrypted deltas', () async {
      final clock = _MutableClock(DateTime.utc(2026, 12, 27, 10, 30, 0));
      final certFactory = MeshCertificateFactory(clock: clock);
      final identityA = await certFactory.generateIdentity(
        nodeId: 'counter-a',
        displayName: 'Main Counter',
      );
      final identityB = await certFactory.generateIdentity(
        nodeId: 'counter-b',
        displayName: 'Express Counter',
      );

      expect(
        sha256HexSync(identityA.certificateDer),
        equals(identityA.fingerprintSha256),
      );
      expect(
        sha256HexSync(identityB.certificateDer),
        equals(identityB.fingerprintSha256),
      );

      final pairingA = PairingHandshakeCoordinator(
        identity: identityA,
        clock: clock,
        maxFailedPinAttempts: 3,
      );
      final pairingB = PairingHandshakeCoordinator(
        identity: identityB,
        clock: clock,
      );

      final bus = InMemoryMdnsBus();
      final regA = PeerRegistry(
        localNodeId: 'counter-a',
        backend: InMemoryMdnsBackend(bus),
        clock: clock,
      );
      final regB = PeerRegistry(
        localNodeId: 'counter-b',
        backend: InMemoryMdnsBackend(bus),
        clock: clock,
      );
      await regA.start();
      await regB.start();

      final receivedBatches = <Map<String, dynamic>>[];
      final serverA = MeshTlsServer(
        identity: identityA,
        pairingCoordinator: pairingA,
        peerRegistry: regA,
        clock: clock,
        onDeltaReceived: (String peerNodeId, Map<String, dynamic> payload) async {
          expect(peerNodeId, 'counter-b');
          receivedBatches.add(payload);
          final events = payload['events'] as List<dynamic>? ?? const <dynamic>[];
          return events
              .map((dynamic e) => (e as Map<String, dynamic>)['eventId'] as String)
              .toList();
        },
      );

      final portA = await serverA.start(address: InternetAddress.loopbackIPv4);
      final offer = pairingA.createPairingOffer(
        host: InternetAddress.loopbackIPv4.address,
        port: portA,
        overridePinCode: '482913',
      );

      // Verify QR URI serialization & parsing roundtrip
      final qrUri = offer.toQrUri(includePinInQr: true);
      final parsedOffer = PairingInviteQrPayload.fromQrUri(qrUri);
      expect(parsedOffer.pinCode, '482913');
      expect(parsedOffer.certFingerprintSha256, identityA.fingerprintSha256);

      // Wrong 6-digit PIN must be rejected cleanly
      final wrongClient = MeshTlsClient(
        identity: identityB,
        pairingCoordinator: pairingB,
        targetHost: parsedOffer.host,
        targetPort: parsedOffer.port,
        expectedPeerFingerprintSha256: parsedOffer.certFingerprintSha256,
      );
      await expectLater(
        () => wrongClient.pairWithOffer(
          offer: parsedOffer,
          enteredPinCode: '000000',
        ),
        throwsA(isA<AuthFailure>()),
      );
      await wrongClient.close();

      // MITM tampered fingerprint must fail during synchronous TLS handshake check
      final tamperedOffer = PairingInviteQrPayload(
        nodeId: parsedOffer.nodeId,
        displayName: parsedOffer.displayName,
        host: parsedOffer.host,
        port: parsedOffer.port,
        certFingerprintSha256: 'f' * 64,
        x25519PublicKeyBase64: parsedOffer.x25519PublicKeyBase64,
        pinCode: parsedOffer.pinCode,
        nonceBase64: parsedOffer.nonceBase64,
        expiresAtMs: parsedOffer.expiresAtMs,
      );
      final mitmClient = MeshTlsClient(
        identity: identityB,
        pairingCoordinator: pairingB,
        targetHost: tamperedOffer.host,
        targetPort: tamperedOffer.port,
        expectedPeerFingerprintSha256: tamperedOffer.certFingerprintSha256,
      );
      await expectLater(
        () => mitmClient.pairWithOffer(
          offer: tamperedOffer,
          enteredPinCode: '482913',
        ),
        throwsA(isA<HandshakeException>()),
      );
      await mitmClient.close();

      // Valid pairing succeeds mutually
      final clientB = MeshTlsClient(
        identity: identityB,
        pairingCoordinator: pairingB,
        targetHost: parsedOffer.host,
        targetPort: parsedOffer.port,
        expectedPeerFingerprintSha256: parsedOffer.certFingerprintSha256,
        targetNodeId: 'counter-a',
        peerRegistry: regB,
        clock: clock,
        maxChunkBytes: 4096, // Force multi-chunk streaming even on ~30KB deltas
      );

      final paired = await clientB.pairWithOffer(
        offer: parsedOffer,
        enteredPinCode: '482913',
      );
      expect(paired.nodeId, 'counter-a');
      expect(regA.peerFor('counter-b')?.paired, isTrue);
      expect(regB.peerFor('counter-a')?.paired, isTrue);

      // Heartbeat RTT measurement over encrypted TLS channel
      final rtt = await clientB.sendHeartbeatPing();
      expect(rtt, greaterThanOrEqualTo(0));
      expect(regB.peerFor('counter-a')?.status, PeerLivenessStatus.online);

      // Build CRDT + SyncOutbox delta batch large enough to span 25+ chunks (>100KB)
      final uuidGen = UuidV7Generator();
      final hlc = HybridLogicalClock(nodeId: 'counter-b');
      final lanSync = LanSyncService(transport: clientB);

      var stateB = CounterReplicaState(
        highWaterHlc: hlc.send(),
        stockLedger: StockCrdtLedger()
            .applySaleDeduction(nodeId: 'counter-b', productId: 12, qty: 3),
        khataLedger: KhataCrdtLedger()
            .recordCreditPaise(nodeId: 'counter-b', customerId: 5, amountPaise: 45000),
      );
      final crdtSnapshotJson = jsonEncode(stateB.toJson());
      final paddedBatch = <SyncOutboxEvent>[];
      for (var i = 0; i < 60; i++) {
        final ev = SyncOutboxEvent(
          eventId: uuidGen.next(),
          eventType: 'crdt.delta',
          payloadJson: jsonEncode(<String, dynamic>{
            'seq': i,
            'crdt': crdtSnapshotJson,
            'note': 'X' * 1500,
          }),
          createdAtIso: clock.nowIsoTimestamp(),
        );
        paddedBatch.add(ev);
        lanSync.enqueueDelta(ev);
      }

      final flushedCount = await lanSync.flushPending();
      expect(flushedCount, 60);
      expect(receivedBatches.length, 1);

      // Verify received CRDT snapshot deserializes and merges cleanly on Counter A
      final firstEventPayload = jsonDecode(
        ((receivedBatches.first['events'] as List<dynamic>).first
            as Map<String, dynamic>)['payloadJson'] as String,
      ) as Map<String, dynamic>;
      final receivedState = CounterReplicaState.fromJson(
        jsonDecode(firstEventPayload['crdt'] as String) as Map<String, dynamic>,
      );
      final engine = const CrdtMergeEngine();
      final merged = engine.merge(CounterReplicaState.empty(), receivedState);
      expect(merged.stockOf(12), -3);
      expect(merged.balancePaiseOf(5), 45000);

      // Drop server & restart on SAME port to verify automatic TLS reconnect & auth!
      await serverA.stop();
      final serverRestarted = MeshTlsServer(
        identity: identityA,
        pairingCoordinator: pairingA,
        peerRegistry: regA,
        clock: clock,
        onDeltaReceived: (String peerNodeId, Map<String, dynamic> payload) async {
          receivedBatches.add(payload);
          return <String>[payload['pingId'] as String];
        },
      );
      await serverRestarted.start(
        address: InternetAddress.loopbackIPv4,
        port: portA,
      );

      final postRestartAck = await clientB.sendChunkedDelta(<String, dynamic>{
        'pingId': 'post-reconnect-1',
        'blob': 'A' * 12000,
      });
      expect(postRestartAck.accepted, isTrue);
      expect(postRestartAck.ackedIds, equals(<String>['post-reconnect-1']));
      expect(receivedBatches.length, 2);

      await clientB.close();
      await serverRestarted.stop();
      await regA.dispose();
      await regB.dispose();
      await bus.dispose();
    });
  });
}
