// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/domain/sync/branch_namespace.dart';
import 'package:billbench/services/sync/pairing_handshake.dart';
import 'package:cryptography/cryptography.dart';

/// Immutable domain event bundled inside a [BranchDeltaPacket] (`Phase 173`).
class BranchDeltaEvent {
  const BranchDeltaEvent({
    required this.eventId,
    required this.branchId,
    required this.branchCode,
    required this.storeUid,
    required this.entityType,
    required this.entityId,
    required this.eventType,
    required this.hlc,
    required this.payload,
    required this.createdAtIso,
  });

  factory BranchDeltaEvent.fromJson(Map<String, dynamic> json) {
    final hlcRaw = (json['hlc'] as String? ?? '').trim();
    return BranchDeltaEvent(
      eventId: (json['eventId'] as String? ?? '').trim(),
      branchId: json['branchId'] as int? ?? 1,
      branchCode: (json['branchCode'] as String? ?? '').trim(),
      storeUid: (json['storeUid'] as String? ?? '').trim(),
      entityType: (json['entityType'] as String? ?? '').trim(),
      entityId: json['entityId'] as int? ?? 0,
      eventType: (json['eventType'] as String? ?? '').trim(),
      hlc: HlcTimestamp.parse(hlcRaw),
      payload: Map<String, Object?>.from(
        json['payload'] as Map? ?? const <String, Object?>{},
      ),
      createdAtIso: (json['createdAtIso'] as String? ?? '').trim(),
    );
  }

  final String eventId;
  final int branchId;
  final String branchCode;
  final String storeUid;
  final String entityType;
  final int entityId;
  final String eventType;
  final HlcTimestamp hlc;
  final Map<String, Object?> payload;
  final String createdAtIso;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'eventId': eventId,
        'branchId': branchId,
        'branchCode': branchCode,
        'storeUid': storeUid,
        'entityType': entityType,
        'entityId': entityId,
        'eventType': eventType,
        'hlc': hlc.encode(),
        'payload': payload,
        'createdAtIso': createdAtIso,
      };
}

/// Supported branch operational ledger delta types replicated to the Hub (`Phase 173`).
enum BranchMutationKind {
  saleBill('sale_bill'),
  khataRepayment('khata_repayment'),
  stockAdjustment('stock_adjustment');

  const BranchMutationKind(this.wireValue);

  final String wireValue;

  static BranchMutationKind fromWire(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final v in values) {
      if (v.wireValue == normalized) return v;
    }
    throw ValidationFailure('Unknown branch mutation kind: "$raw".');
  }
}

/// Line item snapshot inside a replicated branch sale mutation (`Phase 173`).
class BranchSaleLineMutation {
  const BranchSaleLineMutation({
    required this.productId,
    required this.nameSnapshot,
    required this.qty,
    required this.unitPricePaise,
    required this.lineTotalPaise,
  });

  factory BranchSaleLineMutation.fromJson(Map<String, dynamic> json) {
    return BranchSaleLineMutation(
      productId: json['productId'] as int,
      nameSnapshot: json['nameSnapshot'] as String,
      qty: json['qty'] as int,
      unitPricePaise: json['unitPricePaise'] as int,
      lineTotalPaise: json['lineTotalPaise'] as int,
    );
  }

  final int productId;
  final String nameSnapshot;
  final int qty;
  final int unitPricePaise;
  final int lineTotalPaise;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'productId': productId,
        'nameSnapshot': nameSnapshot,
        'qty': qty,
        'unitPricePaise': unitPricePaise,
        'lineTotalPaise': lineTotalPaise,
      };
}

/// Idempotent ledger/stock delta keyed by `eventId` (`UUIDv7`) for branch replication.
class BranchLedgerMutation {
  const BranchLedgerMutation({
    required this.eventId,
    required this.kind,
    required this.hlc,
    required this.createdAtIso,
    this.billNo,
    this.customerId,
    this.subtotalPaise = 0,
    this.discountPaise = 0,
    this.totalPaise = 0,
    this.cashPaise = 0,
    this.upiPaise = 0,
    this.khataPaise = 0,
    this.paymentMethod,
    this.repaymentAmountPaise = 0,
    this.productId,
    this.qtyDelta = 0,
    this.note,
    this.saleLines = const <BranchSaleLineMutation>[],
  });

  factory BranchLedgerMutation.fromJson(Map<String, dynamic> json) {
    final rawLines = json['saleLines'] as List<dynamic>? ?? const <dynamic>[];
    return BranchLedgerMutation(
      eventId: (json['eventId'] as String? ?? '').trim(),
      kind: BranchMutationKind.fromWire(json['kind'] as String? ?? ''),
      hlc: HlcTimestamp.parse(json['hlc'] as String? ?? ''),
      createdAtIso: (json['createdAtIso'] as String? ?? '').trim(),
      billNo: json['billNo'] as String?,
      customerId: json['customerId'] as int?,
      subtotalPaise: json['subtotalPaise'] as int? ?? 0,
      discountPaise: json['discountPaise'] as int? ?? 0,
      totalPaise: json['totalPaise'] as int? ?? 0,
      cashPaise: json['cashPaise'] as int? ?? 0,
      upiPaise: json['upiPaise'] as int? ?? 0,
      khataPaise: json['khataPaise'] as int? ?? 0,
      paymentMethod: json['paymentMethod'] as String?,
      repaymentAmountPaise: json['repaymentAmountPaise'] as int? ?? 0,
      productId: json['productId'] as int?,
      qtyDelta: json['qtyDelta'] as int? ?? 0,
      note: json['note'] as String?,
      saleLines: rawLines
          .cast<Map<String, dynamic>>()
          .map(BranchSaleLineMutation.fromJson)
          .toList(growable: false),
    );
  }

  final String eventId;
  final BranchMutationKind kind;
  final HlcTimestamp hlc;
  final String createdAtIso;
  final String? billNo;
  final int? customerId;
  final int subtotalPaise;
  final int discountPaise;
  final int totalPaise;
  final int cashPaise;
  final int upiPaise;
  final int khataPaise;
  final String? paymentMethod;
  final int repaymentAmountPaise;
  final int? productId;
  final int qtyDelta;
  final String? note;
  final List<BranchSaleLineMutation> saleLines;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'eventId': eventId,
        'kind': kind.wireValue,
        'hlc': hlc.encode(),
        'createdAtIso': createdAtIso,
        if (billNo != null) 'billNo': billNo,
        if (customerId != null) 'customerId': customerId,
        if (subtotalPaise != 0) 'subtotalPaise': subtotalPaise,
        if (discountPaise != 0) 'discountPaise': discountPaise,
        if (totalPaise != 0) 'totalPaise': totalPaise,
        if (cashPaise != 0) 'cashPaise': cashPaise,
        if (upiPaise != 0) 'upiPaise': upiPaise,
        if (khataPaise != 0) 'khataPaise': khataPaise,
        if (paymentMethod != null) 'paymentMethod': paymentMethod,
        if (repaymentAmountPaise != 0)
          'repaymentAmountPaise': repaymentAmountPaise,
        if (productId != null) 'productId': productId,
        if (qtyDelta != 0) 'qtyDelta': qtyDelta,
        if (note != null) 'note': note,
        if (saleLines.isNotEmpty)
          'saleLines': saleLines
              .map((BranchSaleLineMutation l) => l.toJson())
              .toList(growable: false),
      };
}

/// Decoded plaintext delta packet scoped to a single branch & counter node (`Phase 173`).
class BranchDeltaPacket {
  const BranchDeltaPacket({
    required this.packetId,
    required this.storeUid,
    required this.branchId,
    required this.branchCode,
    required this.senderNodeId,
    required this.events,
    required this.mutations,
    this.fromCursorHlc,
    this.toCursorHlc,
    this.plaintextSha256Hex,
    this.uncompressedBytes = 0,
    this.compressedBytes = 0,
  });

  factory BranchDeltaPacket.fromJson(
    Map<String, dynamic> json, {
    String? plaintextSha256Hex,
    int uncompressedBytes = 0,
    int compressedBytes = 0,
  }) {
    final fromRaw = json['fromCursorHlc'] as String?;
    final toRaw = json['toCursorHlc'] as String?;
    final rawEvents = json['events'] as List<dynamic>? ?? const <dynamic>[];
    final rawMutations =
        json['mutations'] as List<dynamic>? ?? const <dynamic>[];
    return BranchDeltaPacket(
      packetId: (json['packetId'] as String? ?? '').trim(),
      storeUid: (json['storeUid'] as String? ?? '').trim(),
      branchId: json['branchId'] as int? ?? 0,
      branchCode: (json['branchCode'] as String? ?? '').trim(),
      senderNodeId: (json['senderNodeId'] as String? ?? '').trim(),
      fromCursorHlc: (fromRaw == null || fromRaw.trim().isEmpty)
          ? null
          : HlcTimestamp.parse(fromRaw),
      toCursorHlc: (toRaw == null || toRaw.trim().isEmpty)
          ? null
          : HlcTimestamp.parse(toRaw),
      events: rawEvents
          .cast<Map<String, dynamic>>()
          .map(BranchDeltaEvent.fromJson)
          .toList(growable: false),
      mutations: rawMutations
          .cast<Map<String, dynamic>>()
          .map(BranchLedgerMutation.fromJson)
          .toList(growable: false),
      plaintextSha256Hex: plaintextSha256Hex,
      uncompressedBytes: uncompressedBytes,
      compressedBytes: compressedBytes,
    );
  }

  final String packetId;
  final String storeUid;
  final int branchId;
  final String branchCode;
  final String senderNodeId;
  final HlcTimestamp? fromCursorHlc;
  final HlcTimestamp? toCursorHlc;
  final List<BranchDeltaEvent> events;
  final List<BranchLedgerMutation> mutations;
  final String? plaintextSha256Hex;
  final int uncompressedBytes;
  final int compressedBytes;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'packetId': packetId,
        'storeUid': storeUid,
        'branchId': branchId,
        'branchCode': branchCode,
        'senderNodeId': senderNodeId,
        'fromCursorHlc': fromCursorHlc?.encode(),
        'toCursorHlc': toCursorHlc?.encode(),
        'events': events
            .map((BranchDeltaEvent e) => e.toJson())
            .toList(growable: false),
        'mutations': mutations
            .map((BranchLedgerMutation m) => m.toJson())
            .toList(growable: false),
      };
}

/// Encrypted AES-256-GCM wire envelope transferred over mutual-TLS or bundles (`Phase 173`).
class EncryptedBranchDeltaEnvelope {
  const EncryptedBranchDeltaEnvelope({
    required this.magic,
    required this.packetId,
    required this.storeUid,
    required this.branchId,
    required this.branchCode,
    required this.senderNodeId,
    required this.plaintextSha256Hex,
    required this.nonceBase64,
    required this.cipherTextBase64,
    required this.macBase64,
  });

  factory EncryptedBranchDeltaEnvelope.fromJson(Map<String, dynamic> json) {
    return EncryptedBranchDeltaEnvelope(
      magic: (json['magic'] as String? ?? '').trim(),
      packetId: (json['packetId'] as String? ?? '').trim(),
      storeUid: (json['storeUid'] as String? ?? '').trim(),
      branchId: json['branchId'] as int? ?? 0,
      branchCode: (json['branchCode'] as String? ?? '').trim(),
      senderNodeId: (json['senderNodeId'] as String? ?? '').trim(),
      plaintextSha256Hex:
          (json['plaintextSha256Hex'] as String? ?? '').trim().toLowerCase(),
      nonceBase64: json['nonceBase64'] as String? ?? '',
      cipherTextBase64: json['cipherTextBase64'] as String? ?? '',
      macBase64: json['macBase64'] as String? ?? '',
    );
  }

  static const String wireMagic = 'BMDP01';

  final String magic;
  final String packetId;
  final String storeUid;
  final int branchId;
  final String branchCode;
  final String senderNodeId;
  final String plaintextSha256Hex;
  final String nonceBase64;
  final String cipherTextBase64;
  final String macBase64;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'magic': magic,
        'packetId': packetId,
        'storeUid': storeUid,
        'branchId': branchId,
        'branchCode': branchCode,
        'senderNodeId': senderNodeId,
        'plaintextSha256Hex': plaintextSha256Hex,
        'nonceBase64': nonceBase64,
        'cipherTextBase64': cipherTextBase64,
        'macBase64': macBase64,
      };
}

/// Hub acknowledgement returned after atomic idempotent ingestion of a packet (`Phase 173`).
class BranchDeltaIngestReceipt {
  const BranchDeltaIngestReceipt({
    required this.packetId,
    required this.branchId,
    required this.senderNodeId,
    required this.acceptedCount,
    required this.duplicateCount,
    required this.ackedEventIds,
    this.hubHighWaterHlc,
  });

  final String packetId;
  final int branchId;
  final String senderNodeId;
  final int acceptedCount;
  final int duplicateCount;
  final Set<String> ackedEventIds;
  final HlcTimestamp? hubHighWaterHlc;
}

/// GZip + AES-256-GCM codec authenticating & encrypting branch delta packets
/// with SHA-256 integrity checks and strict [BranchNamespace] AAD binding (`Phase 173`).
class DeltaPacketCodec {
  DeltaPacketCodec({Random? random}) : _random = random ?? Random.secure();

  static const int maxDecompressedBytes = 8 * 1024 * 1024; // 8 MiB safety guard
  static final AesGcm _aesGcm = AesGcm.with256bits();
  final Random _random;

  /// Validates namespace consistency, GZip-compresses, and encrypts [packet]
  /// using 256-bit [sharedKeyBytes].
  Future<EncryptedBranchDeltaEnvelope> encodePacket({
    required BranchDeltaPacket packet,
    required Uint8List sharedKeyBytes,
  }) async {
    _validateKey(sharedKeyBytes);
    _validatePacketNamespace(packet);

    final plaintextBytes = Uint8List.fromList(
      utf8.encode(jsonEncode(packet.toJson())),
    );
    final digestHex = await sha256Hex(plaintextBytes);
    final compressed = GZipEncoder().encode(plaintextBytes);
    if (compressed.isEmpty) {
      throw const StorageFailure('Failed to GZip-compress branch delta packet.');
    }

    final nonce = Uint8List.fromList(
      List<int>.generate(12, (_) => _random.nextInt(256)),
    );
    final aad = _buildAad(
      storeUid: packet.storeUid,
      branchId: packet.branchId,
      senderNodeId: packet.senderNodeId,
      packetId: packet.packetId,
    );

    final box = await _aesGcm.encrypt(
      compressed,
      secretKey: SecretKey(sharedKeyBytes),
      nonce: nonce,
      aad: aad,
    );

    return EncryptedBranchDeltaEnvelope(
      magic: EncryptedBranchDeltaEnvelope.wireMagic,
      packetId: packet.packetId,
      storeUid: packet.storeUid,
      branchId: packet.branchId,
      branchCode: packet.branchCode,
      senderNodeId: packet.senderNodeId,
      plaintextSha256Hex: digestHex,
      nonceBase64: base64.encode(nonce),
      cipherTextBase64: base64.encode(box.cipherText),
      macBase64: base64.encode(box.mac.bytes),
    );
  }

  /// Authenticates, decrypts, decompresses, and verifies [envelope] integrity
  /// against [sharedKeyBytes] and optional expected [expectedStoreUid].
  Future<BranchDeltaPacket> decodePacket({
    required EncryptedBranchDeltaEnvelope envelope,
    required Uint8List sharedKeyBytes,
    String? expectedStoreUid,
  }) async {
    _validateKey(sharedKeyBytes);
    if (envelope.magic != EncryptedBranchDeltaEnvelope.wireMagic) {
      throw ValidationFailure(
        'Unsupported delta envelope magic "${envelope.magic}".',
      );
    }
    if (envelope.packetId.isEmpty) {
      throw const ValidationFailure('Delta envelope packetId is empty.');
    }
    if (expectedStoreUid != null &&
        envelope.storeUid != expectedStoreUid.trim()) {
      throw AuthFailure(
        'Delta packet storeUid "${envelope.storeUid}" does not match "$expectedStoreUid".',
      );
    }
    if (!BranchNamespace.belongsToBranch(
      envelope.senderNodeId,
      branchId: envelope.branchId,
      storeUid: envelope.storeUid,
    )) {
      throw AuthFailure(
        'Sender node "${envelope.senderNodeId}" is not scoped to branch #${envelope.branchId}.',
      );
    }

    final aad = _buildAad(
      storeUid: envelope.storeUid,
      branchId: envelope.branchId,
      senderNodeId: envelope.senderNodeId,
      packetId: envelope.packetId,
    );

    final Uint8List nonce;
    final Uint8List cipherText;
    final Uint8List macBytes;
    try {
      nonce = Uint8List.fromList(base64.decode(envelope.nonceBase64));
      cipherText = Uint8List.fromList(base64.decode(envelope.cipherTextBase64));
      macBytes = Uint8List.fromList(base64.decode(envelope.macBase64));
    } on FormatException catch (e) {
      throw ValidationFailure('Malformed Base64 in encrypted delta envelope: $e');
    }

    final List<int> compressedBytes;
    try {
      compressedBytes = await _aesGcm.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
        secretKey: SecretKey(sharedKeyBytes),
        aad: aad,
      );
    } on SecretBoxAuthenticationError {
      throw const AuthFailure(
        'Branch delta authentication failed: wrong pairing key or tampered packet.',
      );
    }

    final List<int> plaintextBytes;
    try {
      plaintextBytes = GZipDecoder().decodeBytes(compressedBytes);
    } on Object catch (e) {
      throw ValidationFailure('Failed to decompress branch delta packet: $e');
    }
    if (plaintextBytes.length > maxDecompressedBytes) {
      throw const ValidationFailure(
        'Decompressed branch delta packet exceeds maximum size limit.',
      );
    }

    final rawUint8 = Uint8List.fromList(plaintextBytes);
    final actualSha = await sha256Hex(rawUint8);
    if (!constantTimeStringEquals(actualSha, envelope.plaintextSha256Hex)) {
      throw const AuthFailure(
        'Branch delta plaintext SHA-256 verification failed.',
      );
    }

    final decodedMap = jsonDecode(utf8.decode(rawUint8)) as Map<String, dynamic>;
    final packet = BranchDeltaPacket.fromJson(
      decodedMap,
      plaintextSha256Hex: actualSha,
      uncompressedBytes: rawUint8.length,
      compressedBytes: compressedBytes.length,
    );

    if (packet.packetId != envelope.packetId ||
        packet.storeUid != envelope.storeUid ||
        packet.branchId != envelope.branchId ||
        packet.senderNodeId != envelope.senderNodeId) {
      throw const AuthFailure(
        'Branch delta packet headers mismatch authenticated envelope.',
      );
    }
    _validatePacketNamespace(packet);
    return packet;
  }

  static void _validateKey(Uint8List key) {
    if (key.length != 32) {
      throw const ValidationFailure(
        'Delta encryption key must be 32 bytes (AES-256-GCM).',
      );
    }
  }

  static void _validatePacketNamespace(BranchDeltaPacket packet) {
    if (packet.packetId.isEmpty) {
      throw const ValidationFailure('Delta packet packetId cannot be empty.');
    }
    if (packet.branchId < 1) {
      throw ValidationFailure(
        'Delta packet branchId must be >= 1, got ${packet.branchId}.',
      );
    }
    BranchNamespace.validateStoreUid(packet.storeUid);
    BranchNamespace.normalizeBranchCode(packet.branchCode);
    if (!BranchNamespace.belongsToBranch(
      packet.senderNodeId,
      branchId: packet.branchId,
      storeUid: packet.storeUid,
    )) {
      throw AuthFailure(
        'Sender "${packet.senderNodeId}" cannot send deltas for branch #${packet.branchId}.',
      );
    }
    for (final ev in packet.events) {
      if (ev.branchId != packet.branchId || ev.storeUid != packet.storeUid) {
        throw AuthFailure(
          'Event ${ev.eventId} belongs to store=${ev.storeUid}/branch=${ev.branchId}, '
          'expected store=${packet.storeUid}/branch=${packet.branchId}.',
        );
      }
      if (!BranchNamespace.belongsToBranch(
        ev.hlc.nodeId,
        branchId: packet.branchId,
        storeUid: packet.storeUid,
      )) {
        throw AuthFailure(
          'Event ${ev.eventId} HLC nodeId "${ev.hlc.nodeId}" is outside branch #${packet.branchId}.',
        );
      }
    }
  }

  static List<int> _buildAad({
    required String storeUid,
    required int branchId,
    required String senderNodeId,
    required String packetId,
  }) =>
      utf8.encode(
        '${EncryptedBranchDeltaEnvelope.wireMagic}|$storeUid|$branchId|$senderNodeId|$packetId',
      );
}
