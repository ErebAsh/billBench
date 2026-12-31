// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/database/tables/branch_tables.dart';
import 'package:billbench/domain/sync/branch_namespace.dart';
import 'package:billbench/services/sync/delta_packet_codec.dart';
import 'package:billbench/services/sync/mesh_tls_transport.dart';
import 'package:billbench/services/sync/pairing_handshake.dart';
import 'package:billbench/services/sync/peer_registry.dart';
import 'package:drift/drift.dart';

/// Live telemetry snapshot for the Owner Hub branch delta aggregator (`Phase 173`).
class BranchHubSyncStatus {
  const BranchHubSyncStatus({
    required this.isRunning,
    required this.port,
    required this.storeUid,
    required this.hubNodeId,
    required this.branchCursors,
    required this.totalPacketsAccepted,
    required this.totalEventsIngested,
    required this.totalDuplicatesSkipped,
    this.lastSyncAt,
  });

  final bool isRunning;
  final int port;
  final String storeUid;
  final String hubNodeId;
  final Map<int, HlcTimestamp> branchCursors;
  final int totalPacketsAccepted;
  final int totalEventsIngested;
  final int totalDuplicatesSkipped;
  final DateTime? lastSyncAt;
}

/// Owner Hub service receiving GZip + AES-256-GCM encrypted branch delta
/// packets over mutual-TLS Wi-Fi and atomically applying them with per-branch
/// monotonic HLC cursors and strict `event_id` idempotency (`Phase 173`).
class BranchHubAggregator {
  BranchHubAggregator({
    required this.db,
    required String storeUid,
    required this.hubIdentity,
    PairingHandshakeCoordinator? pairingCoordinator,
    DeltaPacketCodec? codec,
    this.peerRegistry,
    this.clock = const SystemClock(),
  })  : storeUid = BranchNamespace.validateStoreUid(storeUid),
        pairingCoordinator = pairingCoordinator ??
            PairingHandshakeCoordinator(
              identity: hubIdentity,
              clock: clock,
            ),
        _codec = codec ?? DeltaPacketCodec();

  final AppDatabase db;
  final String storeUid;
  final MeshNodeIdentity hubIdentity;
  final PairingHandshakeCoordinator pairingCoordinator;
  final DeltaPacketCodec _codec;
  final PeerRegistry? peerRegistry;
  final AppClock clock;

  MeshTlsServer? _server;
  int _boundPort = 0;
  Future<void> _writeChain = Future<void>.value();

  int _totalPacketsAccepted = 0;
  int _totalEventsIngested = 0;
  int _totalDuplicatesSkipped = 0;
  DateTime? _lastSyncAt;
  final Map<int, HlcTimestamp> _branchCursors = <int, HlcTimestamp>{};
  final List<BranchDeltaIngestReceipt> _recentReceipts =
      <BranchDeltaIngestReceipt>[];

  bool get isRunning => _server != null;
  int get boundPort => _boundPort;
  List<BranchDeltaIngestReceipt> get recentReceipts =>
      List<BranchDeltaIngestReceipt>.unmodifiable(_recentReceipts);

  /// Starts the mutual-TLS server bound to [address] (all IPv4 by default) and [port].
  Future<int> start({dynamic address, int port = 0}) async {
    if (_server != null) {
      return _boundPort;
    }
    final server = MeshTlsServer(
      identity: hubIdentity,
      pairingCoordinator: pairingCoordinator,
      onDeltaReceived: _onMeshDeltaReceived,
      peerRegistry: peerRegistry,
      clock: clock,
    );
    final actualPort = await server.start(address: address, port: port);
    _server = server;
    _boundPort = actualPort;
    return actualPort;
  }

  /// Stops the Hub mTLS listener cleanly.
  Future<void> stop() async {
    final server = _server;
    _server = null;
    _boundPort = 0;
    if (server != null) {
      await server.stop();
    }
  }

  /// Issues a short-lived PIN pairing offer so a branch counter can pair with
  /// this Hub before streaming encrypted delta packets.
  PairingInviteQrPayload createBranchPairingOffer({
    required String host,
    required String pinCode,
    int? port,
  }) {
    final effectivePort = port ?? _boundPort;
    return pairingCoordinator.createPairingOffer(
      host: host,
      port: effectivePort,
      overridePinCode: pinCode,
    );
  }

  /// Current telemetry snapshot reflecting ingested packets and cursors.
  BranchHubSyncStatus get status => BranchHubSyncStatus(
        isRunning: isRunning,
        port: _boundPort,
        storeUid: storeUid,
        hubNodeId: hubIdentity.nodeId,
        branchCursors: Map<int, HlcTimestamp>.unmodifiable(_branchCursors),
        totalPacketsAccepted: _totalPacketsAccepted,
        totalEventsIngested: _totalEventsIngested,
        totalDuplicatesSkipped: _totalDuplicatesSkipped,
        lastSyncAt: _lastSyncAt,
      );

  /// Authenticates, decrypts, and atomically applies an encrypted branch packet
  /// from [peerNodeId] under a serialized Hub database transaction.
  Future<BranchDeltaIngestReceipt> ingestEncryptedEnvelope({
    required String peerNodeId,
    required EncryptedBranchDeltaEnvelope envelope,
    PairedPeerRecord? peerOverride,
  }) async {
    final peer = peerOverride ?? pairingCoordinator.peerByNodeId(peerNodeId);
    if (peer == null) {
      throw AuthFailure(
        'Rejected delta packet from unpaired peer "$peerNodeId".',
      );
    }
    if (envelope.senderNodeId != peerNodeId) {
      throw AuthFailure(
        'Sender node "${envelope.senderNodeId}" does not match authenticated TLS peer "$peerNodeId".',
      );
    }

    final packet = await _codec.decodePacket(
      envelope: envelope,
      sharedKeyBytes: peer.sharedKeyBytes,
      expectedStoreUid: storeUid,
    );

    return _enqueueWrite(() => _applyPacketAtomically(packet));
  }

  /// Reads the current persisted stock balance for [productId] at [branchId].
  Future<int> branchStockQty({
    required int branchId,
    required int productId,
  }) async {
    final row = await (db.select(db.branchStockBalances)
          ..where(
            ($BranchStockBalancesTable t) =>
                t.branchId.equals(branchId) & t.productId.equals(productId),
          ))
        .getSingleOrNull();
    return row?.stockQty ?? 0;
  }

  /// Reads the persisted monotonic HLC watermark for a branch counter node.
  Future<HlcTimestamp?> branchNodeCursor({
    required int branchId,
    required String rawNodeId,
  }) async {
    final row = await (db.select(db.branchNodeBindings)
          ..where(
            ($BranchNodeBindingsTable t) =>
                t.branchId.equals(branchId) & t.rawNodeId.equals(rawNodeId),
          ))
        .getSingleOrNull();
    if (row == null ||
        (row.lastHlcPhysicalMs == 0 && row.lastHlcLogical == 0)) {
      return null;
    }
    return HlcTimestamp(
      physicalMs: row.lastHlcPhysicalMs,
      logicalCounter: row.lastHlcLogical,
      nodeId: row.namespacedNodeId,
    );
  }

  Future<List<String>> _onMeshDeltaReceived(
    String peerNodeId,
    Map<String, dynamic> deltaPayload,
  ) async {
    final envelope = EncryptedBranchDeltaEnvelope.fromJson(deltaPayload);
    final receipt = await ingestEncryptedEnvelope(
      peerNodeId: peerNodeId,
      envelope: envelope,
    );
    return receipt.ackedEventIds.toList(growable: false);
  }

  Future<T> _enqueueWrite<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _writeChain = _writeChain.then((_) async {
      try {
        completer.complete(await action());
      } on Object catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<BranchDeltaIngestReceipt> _applyPacketAtomically(
    BranchDeltaPacket packet,
  ) async {
    final parsedSender = BranchNamespace.parseNodeId(packet.senderNodeId);
    final nowIso = clock.nowIsoTimestamp();

    final receipt = await db.transaction<BranchDeltaIngestReceipt>(() async {
      await _ensureActiveBranchRegistered(packet: packet, nowIso: nowIso);

      final existingBinding = await (db.select(db.branchNodeBindings)
            ..where(
              ($BranchNodeBindingsTable t) =>
                  t.branchId.equals(packet.branchId) &
                  t.rawNodeId.equals(parsedSender.rawNodeId),
            ))
          .getSingleOrNull();

      HlcTimestamp? highWater = (existingBinding != null &&
              (existingBinding.lastHlcPhysicalMs > 0 ||
                  existingBinding.lastHlcLogical > 0))
          ? HlcTimestamp(
              physicalMs: existingBinding.lastHlcPhysicalMs,
              logicalCounter: existingBinding.lastHlcLogical,
              nodeId: existingBinding.namespacedNodeId,
            )
          : null;

      var acceptedCount = 0;
      var duplicateCount = 0;
      final ackedIds = <String>{};
      final newlyInsertedEventIds = <String>{};

      for (final ev in packet.events) {
        final existingEvent = await (db.select(db.eventLog)
              ..where(($EventLogTable e) => e.eventId.equals(ev.eventId)))
            .getSingleOrNull();
        if (existingEvent != null) {
          duplicateCount++;
          ackedIds.add(ev.eventId);
          continue;
        }

        await db.into(db.eventLog).insert(
              EventLogCompanion.insert(
                branchId: Value<int>(packet.branchId),
                eventId: ev.eventId,
                entityType: ev.entityType,
                entityId: ev.entityId,
                eventType: ev.eventType,
                hlcPhysicalMs: ev.hlc.physicalMs,
                hlcLogical: ev.hlc.logicalCounter,
                nodeId: ev.hlc.nodeId,
                payloadJson: jsonEncode(ev.payload),
                createdAt: ev.createdAtIso,
              ),
            );
        newlyInsertedEventIds.add(ev.eventId);
        ackedIds.add(ev.eventId);
        acceptedCount++;
        highWater = _maxHlc(highWater, ev.hlc);
      }

      for (final mutation in packet.mutations) {
        if (!BranchNamespace.belongsToBranch(
          mutation.hlc.nodeId,
          branchId: packet.branchId,
          storeUid: packet.storeUid,
        )) {
          throw AuthFailure(
            'Mutation ${mutation.eventId} HLC node "${mutation.hlc.nodeId}" '
            'does not belong to branch #${packet.branchId}.',
          );
        }

        if (!newlyInsertedEventIds.contains(mutation.eventId)) {
          final existingMutationEvent = await (db.select(db.eventLog)
                ..where(
                  ($EventLogTable e) => e.eventId.equals(mutation.eventId),
                ))
              .getSingleOrNull();
          if (existingMutationEvent != null) {
            duplicateCount++;
            ackedIds.add(mutation.eventId);
            continue;
          }

          await db.into(db.eventLog).insert(
                EventLogCompanion.insert(
                  branchId: Value<int>(packet.branchId),
                  eventId: mutation.eventId,
                  entityType: mutation.kind.wireValue,
                  entityId: mutation.customerId ?? mutation.productId ?? 0,
                  eventType: 'branch_delta.${mutation.kind.wireValue}',
                  hlcPhysicalMs: mutation.hlc.physicalMs,
                  hlcLogical: mutation.hlc.logicalCounter,
                  nodeId: mutation.hlc.nodeId,
                  payloadJson: jsonEncode(mutation.toJson()),
                  createdAt: mutation.createdAtIso,
                ),
              );
          newlyInsertedEventIds.add(mutation.eventId);
          acceptedCount++;
        }

        await _applyLedgerMutation(
          packet: packet,
          mutation: mutation,
          nowIso: nowIso,
        );
        ackedIds.add(mutation.eventId);
        highWater = _maxHlc(highWater, mutation.hlc);
      }

      if (packet.toCursorHlc != null) {
        highWater = _maxHlc(highWater, packet.toCursorHlc!);
      }

      if (highWater != null) {
        await _upsertNodeCursor(
          branchId: packet.branchId,
          rawNodeId: parsedSender.rawNodeId,
          namespacedNodeId: packet.senderNodeId,
          cursor: highWater,
          existing: existingBinding,
          nowIso: nowIso,
        );
      }

      return BranchDeltaIngestReceipt(
        packetId: packet.packetId,
        branchId: packet.branchId,
        senderNodeId: packet.senderNodeId,
        acceptedCount: acceptedCount,
        duplicateCount: duplicateCount,
        ackedEventIds: Set<String>.unmodifiable(ackedIds),
        hubHighWaterHlc: highWater,
      );
    });

    _totalPacketsAccepted++;
    _totalEventsIngested += receipt.acceptedCount;
    _totalDuplicatesSkipped += receipt.duplicateCount;
    _lastSyncAt = clock.now();
    if (receipt.hubHighWaterHlc != null) {
      _branchCursors[packet.branchId] = _maxHlc(
        _branchCursors[packet.branchId],
        receipt.hubHighWaterHlc!,
      );
    }
    _recentReceipts.add(receipt);
    if (_recentReceipts.length > 50) {
      _recentReceipts.removeAt(0);
    }

    return receipt;
  }

  Future<void> _ensureActiveBranchRegistered({
    required BranchDeltaPacket packet,
    required String nowIso,
  }) async {
    final existingById = await (db.select(db.branches)
          ..where(($BranchesTable b) => b.id.equals(packet.branchId)))
        .getSingleOrNull();
    if (existingById != null) {
      if (existingById.storeUid != packet.storeUid) {
        throw AuthFailure(
          'Branch #${packet.branchId} belongs to store "${existingById.storeUid}", '
          'not "${packet.storeUid}".',
        );
      }
      if (existingById.status != BranchStatus.active.dbValue) {
        throw AuthFailure(
          'Branch #${packet.branchId} (${existingById.branchCode}) is inactive.',
        );
      }
      return;
    }

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: Value<int>(packet.branchId),
            storeUid: packet.storeUid,
            branchCode: packet.branchCode,
            name: 'Branch ${packet.branchCode}',
            role: Value<String>(
              packet.branchId == 1
                  ? BranchRole.headOffice.dbValue
                  : BranchRole.outlet.dbValue,
            ),
            isPrimary: Value<bool>(packet.branchId == 1),
            status: Value<String>(BranchStatus.active.dbValue),
            createdAt: nowIso,
            updatedAt: nowIso,
          ),
        );
  }

  Future<void> _applyLedgerMutation({
    required BranchDeltaPacket packet,
    required BranchLedgerMutation mutation,
    required String nowIso,
  }) async {
    switch (mutation.kind) {
      case BranchMutationKind.saleBill:
        final prefix = '${packet.branchCode}-';
        final rawBillNo =
            (mutation.billNo == null || mutation.billNo!.trim().isEmpty)
                ? mutation.eventId
                : mutation.billNo!.trim();
        final hubBillNo =
            rawBillNo.startsWith(prefix) ? rawBillNo : '$prefix$rawBillNo';

        final billId = await db.into(db.bills).insert(
              BillsCompanion.insert(
                billNo: hubBillNo,
                createdAt: mutation.createdAtIso,
                branchId: Value<int>(packet.branchId),
                customerId: Value<int?>(mutation.customerId),
                subtotalPaise: mutation.subtotalPaise,
                discountPaise: Value<int>(mutation.discountPaise),
                totalPaise: mutation.totalPaise,
                status: const Value<String>('final'),
              ),
            );

        for (final line in mutation.saleLines) {
          await db.into(db.billItems).insert(
                BillItemsCompanion.insert(
                  billId: billId,
                  productId: line.productId,
                  nameSnapshot: line.nameSnapshot,
                  qty: line.qty,
                  unitPricePaise: line.unitPricePaise,
                  lineTotalPaise: line.lineTotalPaise,
                ),
              );
          if (line.qty > 0) {
            await db.into(db.stockMovements).insert(
                  StockMovementsCompanion.insert(
                    branchId: Value<int>(packet.branchId),
                    productId: line.productId,
                    qtyChange: -line.qty,
                    reason: 'sale',
                    billId: Value<int?>(billId),
                    createdAt: mutation.createdAtIso,
                  ),
                );
            await _adjustBranchStock(
              branchId: packet.branchId,
              productId: line.productId,
              qtyDelta: -line.qty,
              nowIso: nowIso,
            );
          }
        }

        if (mutation.cashPaise > 0) {
          await db.into(db.payments).insert(
                PaymentsCompanion.insert(
                  branchId: Value<int>(packet.branchId),
                  billId: Value<int?>(billId),
                  customerId: Value<int?>(mutation.customerId),
                  method: 'cash',
                  amountPaise: mutation.cashPaise,
                  paidAt: mutation.createdAtIso,
                ),
              );
        }
        if (mutation.upiPaise > 0) {
          await db.into(db.payments).insert(
                PaymentsCompanion.insert(
                  branchId: Value<int>(packet.branchId),
                  billId: Value<int?>(billId),
                  customerId: Value<int?>(mutation.customerId),
                  method: 'upi',
                  amountPaise: mutation.upiPaise,
                  paidAt: mutation.createdAtIso,
                ),
              );
        }
        if (mutation.khataPaise > 0 && mutation.customerId != null) {
          await db.into(db.khataEntries).insert(
                KhataEntriesCompanion.insert(
                  branchId: Value<int>(packet.branchId),
                  customerId: mutation.customerId!,
                  billId: Value<int?>(billId),
                  amountPaise: mutation.khataPaise,
                  createdAt: mutation.createdAtIso,
                  note: Value<String?>(
                    mutation.note ??
                        'Branch ${packet.branchCode} credit $hubBillNo',
                  ),
                ),
              );
        }
      case BranchMutationKind.khataRepayment:
        if (mutation.customerId == null || mutation.repaymentAmountPaise <= 0) {
          throw ValidationFailure(
            'Branch khata_repayment ${mutation.eventId} requires customerId and positive repaymentAmountPaise.',
          );
        }
        final method =
            mutation.paymentMethod == 'upi' ? 'upi' : 'cash';
        final paymentId = await db.into(db.payments).insert(
              PaymentsCompanion.insert(
                branchId: Value<int>(packet.branchId),
                customerId: Value<int?>(mutation.customerId),
                method: method,
                amountPaise: mutation.repaymentAmountPaise,
                paidAt: mutation.createdAtIso,
              ),
            );
        await db.into(db.khataEntries).insert(
              KhataEntriesCompanion.insert(
                branchId: Value<int>(packet.branchId),
                customerId: mutation.customerId!,
                paymentId: Value<int?>(paymentId),
                amountPaise: -mutation.repaymentAmountPaise,
                createdAt: mutation.createdAtIso,
                note: Value<String?>(
                  mutation.note ??
                      'Branch ${packet.branchCode} repayment (${method.toUpperCase()})',
                ),
              ),
            );
      case BranchMutationKind.stockAdjustment:
        if (mutation.productId == null || mutation.qtyDelta == 0) {
          throw ValidationFailure(
            'Branch stock_adjustment ${mutation.eventId} requires productId and non-zero qtyDelta.',
          );
        }
        await db.into(db.stockMovements).insert(
              StockMovementsCompanion.insert(
                branchId: Value<int>(packet.branchId),
                productId: mutation.productId!,
                qtyChange: mutation.qtyDelta,
                reason: 'adjustment',
                createdAt: mutation.createdAtIso,
              ),
            );
        await _adjustBranchStock(
          branchId: packet.branchId,
          productId: mutation.productId!,
          qtyDelta: mutation.qtyDelta,
          nowIso: nowIso,
        );
    }
  }

  Future<void> _adjustBranchStock({
    required int branchId,
    required int productId,
    required int qtyDelta,
    required String nowIso,
  }) async {
    final existing = await (db.select(db.branchStockBalances)
          ..where(
            ($BranchStockBalancesTable t) =>
                t.branchId.equals(branchId) & t.productId.equals(productId),
          ))
        .getSingleOrNull();
    if (existing != null) {
      await (db.update(db.branchStockBalances)
            ..where(
              ($BranchStockBalancesTable t) => t.id.equals(existing.id),
            ))
          .write(
        BranchStockBalancesCompanion(
          stockQty: Value<int>(existing.stockQty + qtyDelta),
          updatedAt: Value<String>(nowIso),
        ),
      );
      return;
    }

    await db.into(db.branchStockBalances).insert(
          BranchStockBalancesCompanion.insert(
            branchId: branchId,
            productId: productId,
            stockQty: Value<int>(qtyDelta),
            updatedAt: nowIso,
          ),
        );
  }

  Future<void> _upsertNodeCursor({
    required int branchId,
    required String rawNodeId,
    required String namespacedNodeId,
    required HlcTimestamp cursor,
    required BranchNodeBindingRow? existing,
    required String nowIso,
  }) async {
    if (existing != null) {
      final isNewer = cursor.physicalMs > existing.lastHlcPhysicalMs ||
          (cursor.physicalMs == existing.lastHlcPhysicalMs &&
              cursor.logicalCounter > existing.lastHlcLogical);
      if (!isNewer) return;
      await (db.update(db.branchNodeBindings)
            ..where(($BranchNodeBindingsTable t) => t.id.equals(existing.id)))
          .write(
        BranchNodeBindingsCompanion(
          lastHlcPhysicalMs: Value<int>(cursor.physicalMs),
          lastHlcLogical: Value<int>(cursor.logicalCounter),
          updatedAt: Value<String>(nowIso),
        ),
      );
      return;
    }

    await db.into(db.branchNodeBindings).insert(
          BranchNodeBindingsCompanion.insert(
            branchId: branchId,
            rawNodeId: rawNodeId,
            namespacedNodeId: namespacedNodeId,
            lastHlcPhysicalMs: Value<int>(cursor.physicalMs),
            lastHlcLogical: Value<int>(cursor.logicalCounter),
            isLocalDevice: const Value<bool>(false),
            updatedAt: nowIso,
          ),
        );
  }

  static HlcTimestamp _maxHlc(HlcTimestamp? current, HlcTimestamp candidate) {
    if (current == null) return candidate;
    if (candidate.physicalMs > current.physicalMs) return candidate;
    if (candidate.physicalMs == current.physicalMs &&
        candidate.logicalCounter > current.logicalCounter) {
      return candidate;
    }
    return current;
  }
}

/// Branch outlet client that packages unsent branch delta batches, encrypts
/// them with the Hub's paired key, streams them over mTLS, and advances the
/// local Hub-ACK watermark monotonically (`Phase 173`).
class BranchSpokeSyncClient {
  BranchSpokeSyncClient({
    required this.db,
    required this.branch,
    required this.rawNodeId,
    required this.localIdentity,
    PairingHandshakeCoordinator? pairingCoordinator,
    DeltaPacketCodec? codec,
    this.wallClock = const SystemClock(),
  })  : namespacedNodeId = BranchNamespace.formatNodeId(
          storeUid: branch.storeUid,
          branchId: branch.branchId,
          branchCode: branch.branchCode,
          rawNodeId: rawNodeId,
        ),
        pairingCoordinator = pairingCoordinator ??
            PairingHandshakeCoordinator(
              identity: localIdentity,
              clock: wallClock,
            ),
        _codec = codec ?? DeltaPacketCodec();

  final AppDatabase db;
  final BranchIdentity branch;
  final String rawNodeId;
  final String namespacedNodeId;
  final MeshNodeIdentity localIdentity;
  final PairingHandshakeCoordinator pairingCoordinator;
  final DeltaPacketCodec _codec;
  final AppClock wallClock;

  String get _ackCursorRawNodeId => 'hub-ack-$rawNodeId';
  String get _ackCursorNamespacedNodeId => BranchNamespace.formatNodeId(
        storeUid: branch.storeUid,
        branchId: branch.branchId,
        branchCode: branch.branchCode,
        rawNodeId: _ackCursorRawNodeId,
      );

  /// Performs X25519 + 6-digit PIN pairing with the Owner Hub mTLS server.
  Future<PairedPeerRecord> pairWithHub({
    required PairingInviteQrPayload offer,
    required String pinCode,
  }) async {
    final client = MeshTlsClient(
      identity: localIdentity,
      pairingCoordinator: pairingCoordinator,
      targetHost: offer.host,
      targetPort: offer.port,
      expectedPeerFingerprintSha256: offer.certFingerprintSha256,
      targetNodeId: offer.nodeId,
      clock: wallClock,
    );
    try {
      return await client.pairWithOffer(
        offer: offer,
        enteredPinCode: pinCode,
      );
    } finally {
      await client.close();
    }
  }

  /// Reads the last Hub-acknowledged HLC watermark stored locally on this spoke.
  Future<HlcTimestamp?> readAckedWatermark() async {
    final row = await (db.select(db.branchNodeBindings)
          ..where(
            ($BranchNodeBindingsTable t) =>
                t.branchId.equals(branch.branchId) &
                t.rawNodeId.equals(_ackCursorRawNodeId),
          ))
        .getSingleOrNull();
    if (row == null ||
        (row.lastHlcPhysicalMs == 0 && row.lastHlcLogical == 0)) {
      return null;
    }
    return HlcTimestamp(
      physicalMs: row.lastHlcPhysicalMs,
      logicalCounter: row.lastHlcLogical,
      nodeId: namespacedNodeId,
    );
  }

  /// Builds the next un-acknowledged [BranchDeltaPacket] from local `event_log`.
  Future<BranchDeltaPacket> buildPendingPacket({
    required String packetId,
    int limit = 100,
  }) async {
    final cursor = await readAckedWatermark();
    final query = db.select(db.eventLog);
    if (cursor == null) {
      query.where(($EventLogTable t) => t.branchId.equals(branch.branchId));
    } else {
      query.where(
        ($EventLogTable t) =>
            t.branchId.equals(branch.branchId) &
            (t.hlcPhysicalMs.isBiggerThanValue(cursor.physicalMs) |
                (t.hlcPhysicalMs.equals(cursor.physicalMs) &
                    t.hlcLogical.isBiggerThanValue(cursor.logicalCounter))),
      );
    }
    query
      ..orderBy(<OrderingTerm Function($EventLogTable)>[
        ($EventLogTable t) => OrderingTerm.asc(t.hlcPhysicalMs),
        ($EventLogTable t) => OrderingTerm.asc(t.hlcLogical),
        ($EventLogTable t) => OrderingTerm.asc(t.id),
      ])
      ..limit(limit);

    final rows = await query.get();
    final events = <BranchDeltaEvent>[];
    final mutations = <BranchLedgerMutation>[];
    HlcTimestamp? highWater = cursor;

    for (final row in rows) {
      final eventHlc = HlcTimestamp(
        physicalMs: row.hlcPhysicalMs,
        logicalCounter: row.hlcLogical,
        nodeId: row.nodeId,
      );
      final decodedPayload = Map<String, Object?>.from(
        jsonDecode(row.payloadJson) as Map,
      );
      events.add(
        BranchDeltaEvent(
          eventId: row.eventId,
          branchId: branch.branchId,
          branchCode: branch.branchCode,
          storeUid: branch.storeUid,
          entityType: row.entityType,
          entityId: row.entityId,
          eventType: row.eventType,
          hlc: eventHlc,
          payload: decodedPayload,
          createdAtIso: row.createdAt,
        ),
      );
      final rawMutation = decodedPayload['branchMutation'];
      if (rawMutation is Map) {
        mutations.add(
          BranchLedgerMutation.fromJson(
            Map<String, dynamic>.from(rawMutation),
          ),
        );
      }
      if (highWater == null ||
          eventHlc.physicalMs > highWater.physicalMs ||
          (eventHlc.physicalMs == highWater.physicalMs &&
              eventHlc.logicalCounter > highWater.logicalCounter)) {
        highWater = eventHlc;
      }
    }

    return BranchDeltaPacket(
      packetId: packetId,
      storeUid: branch.storeUid,
      branchId: branch.branchId,
      branchCode: branch.branchCode,
      senderNodeId: namespacedNodeId,
      fromCursorHlc: cursor,
      toCursorHlc: highWater,
      events: List<BranchDeltaEvent>.unmodifiable(events),
      mutations: List<BranchLedgerMutation>.unmodifiable(mutations),
    );
  }

  /// Pushes all locally queued unsent deltas to the Hub over mutual-TLS and
  /// advances the spoke's acknowledged watermark upon Hub ACK.
  Future<BranchDeltaIngestReceipt?> pushPendingDeltasToHub({
    required PairedPeerRecord hubPeer,
    required String host,
    required int port,
    required String packetId,
    int batchLimit = 100,
  }) async {
    final packet = await buildPendingPacket(
      packetId: packetId,
      limit: batchLimit,
    );
    if (packet.events.isEmpty && packet.mutations.isEmpty) {
      return null;
    }
    return pushPacketToHub(
      packet: packet,
      hubPeer: hubPeer,
      host: host,
      port: port,
    );
  }

  /// Encrypts [packet] with [hubPeer.sharedKeyBytes], transmits it over mTLS,
  /// verifies Hub ACKs, and persists the spoke's monotonic ACK watermark.
  Future<BranchDeltaIngestReceipt> pushPacketToHub({
    required BranchDeltaPacket packet,
    required PairedPeerRecord hubPeer,
    required String host,
    required int port,
  }) async {
    final envelope = await _codec.encodePacket(
      packet: packet,
      sharedKeyBytes: hubPeer.sharedKeyBytes,
    );
    final client = MeshTlsClient(
      identity: localIdentity,
      pairingCoordinator: pairingCoordinator,
      targetHost: host,
      targetPort: port,
      expectedPeerFingerprintSha256: hubPeer.certFingerprintSha256,
      targetNodeId: hubPeer.nodeId,
      clock: wallClock,
    );

    try {
      final ack = await client.sendChunkedDelta(envelope.toJson());
      if (!ack.accepted) {
        throw const StorageFailure('Hub rejected encrypted branch delta batch.');
      }

      final sentIds = <String>{
        ...packet.events.map((BranchDeltaEvent e) => e.eventId),
        ...packet.mutations.map((BranchLedgerMutation m) => m.eventId),
      };
      final ackSet = ack.ackedIds.toSet();
      if (!ackSet.containsAll(sentIds)) {
        throw const StorageFailure(
          'Hub ACK omitted one or more events in the transmitted branch delta batch.',
        );
      }

      final nextCursor = packet.toCursorHlc ?? _highestHlcInPacket(packet);
      if (nextCursor != null) {
        await _saveAckedWatermark(nextCursor);
      }

      return BranchDeltaIngestReceipt(
        packetId: packet.packetId,
        branchId: packet.branchId,
        senderNodeId: packet.senderNodeId,
        acceptedCount: ackSet.length,
        duplicateCount: 0,
        ackedEventIds: Set<String>.unmodifiable(ackSet),
        hubHighWaterHlc: nextCursor,
      );
    } finally {
      await client.close();
    }
  }

  HlcTimestamp? _highestHlcInPacket(BranchDeltaPacket packet) {
    HlcTimestamp? best;
    for (final ev in packet.events) {
      if (best == null ||
          ev.hlc.physicalMs > best.physicalMs ||
          (ev.hlc.physicalMs == best.physicalMs &&
              ev.hlc.logicalCounter > best.logicalCounter)) {
        best = ev.hlc;
      }
    }
    for (final m in packet.mutations) {
      if (best == null ||
          m.hlc.physicalMs > best.physicalMs ||
          (m.hlc.physicalMs == best.physicalMs &&
              m.hlc.logicalCounter > best.logicalCounter)) {
        best = m.hlc;
      }
    }
    return best;
  }

  Future<void> _saveAckedWatermark(HlcTimestamp cursor) async {
    final nowIso = wallClock.nowIsoTimestamp();
    await db.transaction(() async {
      final existingBranch = await (db.select(db.branches)
            ..where(($BranchesTable b) => b.id.equals(branch.branchId)))
          .getSingleOrNull();
      if (existingBranch == null) {
        await db.into(db.branches).insert(
              BranchesCompanion.insert(
                id: Value<int>(branch.branchId),
                storeUid: branch.storeUid,
                branchCode: branch.branchCode,
                name: branch.name,
                role: Value<String>(
                  branch.isPrimary
                      ? BranchRole.headOffice.dbValue
                      : BranchRole.outlet.dbValue,
                ),
                isPrimary: Value<bool>(branch.isPrimary),
                status: Value<String>(BranchStatus.active.dbValue),
                createdAt: nowIso,
                updatedAt: nowIso,
              ),
            );
      }

      final existing = await (db.select(db.branchNodeBindings)
            ..where(
              ($BranchNodeBindingsTable t) =>
                  t.branchId.equals(branch.branchId) &
                  t.rawNodeId.equals(_ackCursorRawNodeId),
            ))
          .getSingleOrNull();
      if (existing != null) {
        final isNewer = cursor.physicalMs > existing.lastHlcPhysicalMs ||
            (cursor.physicalMs == existing.lastHlcPhysicalMs &&
                cursor.logicalCounter > existing.lastHlcLogical);
        if (!isNewer) return;
        await (db.update(db.branchNodeBindings)
              ..where(($BranchNodeBindingsTable t) => t.id.equals(existing.id)))
            .write(
          BranchNodeBindingsCompanion(
            lastHlcPhysicalMs: Value<int>(cursor.physicalMs),
            lastHlcLogical: Value<int>(cursor.logicalCounter),
            updatedAt: Value<String>(nowIso),
          ),
        );
        return;
      }

      await db.into(db.branchNodeBindings).insert(
            BranchNodeBindingsCompanion.insert(
              branchId: branch.branchId,
              rawNodeId: _ackCursorRawNodeId,
              namespacedNodeId: _ackCursorNamespacedNodeId,
              lastHlcPhysicalMs: Value<int>(cursor.physicalMs),
              lastHlcLogical: Value<int>(cursor.logicalCounter),
              isLocalDevice: const Value<bool>(false),
              updatedAt: nowIso,
            ),
          );
    });
  }
}
