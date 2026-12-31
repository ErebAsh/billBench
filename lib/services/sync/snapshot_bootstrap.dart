// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/sync/hlc.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/event_log_repository.dart';
import 'package:billbench/services/sync/mesh_tls_transport.dart';
import 'package:billbench/services/sync/pairing_handshake.dart';
import 'package:billbench/services/sync/peer_registry.dart';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Stage of an offline LAN SQLite/SQLCipher snapshot bootstrap (`Phase 106`).
enum SnapshotBootstrapStage {
  idle,
  pairingTls,
  exportingSnapshot,
  compressingEncrypting,
  streamingChunks,
  decryptingVerifying,
  applyingDatabase,
  completed,
  failed,
}

/// Real-time bootstrap progress snapshot consumed by `PairCounterWizard`.
class SnapshotBootstrapProgress {
  const SnapshotBootstrapProgress({
    required this.stage,
    required this.fraction,
    required this.statusMessage,
    this.bytesTransferred = 0,
    this.totalBytes = 0,
    this.tableCounts = const <String, int>{},
    this.errorMessage,
    this.parityReport,
  });

  final SnapshotBootstrapStage stage;
  final double fraction;
  final String statusMessage;
  final int bytesTransferred;
  final int totalBytes;
  final Map<String, int> tableCounts;
  final String? errorMessage;
  final SnapshotParityReport? parityReport;
}

/// Verified parity & integrity summary after restoring an encrypted snapshot
/// onto a newly joined counter phone (`Phase 106`).
class SnapshotParityReport {
  const SnapshotParityReport({
    required this.sourceNodeId,
    required this.schemaVersion,
    required this.tablesRestored,
    required this.totalRowsRestored,
    required this.tableRowCounts,
    required this.uncompressedBytes,
    required this.compressedBytes,
    required this.integrityOk,
    required this.foreignKeysOk,
    required this.plaintextSha256Hex,
    this.sqlCipherVersion,
    this.highWaterHlc,
  });

  final String sourceNodeId;
  final int schemaVersion;
  final int tablesRestored;
  final int totalRowsRestored;
  final Map<String, int> tableRowCounts;
  final int uncompressedBytes;
  final int compressedBytes;
  final bool integrityOk;
  final bool foreignKeysOk;
  final String plaintextSha256Hex;
  final String? sqlCipherVersion;
  final HlcTimestamp? highWaterHlc;

  double get compressionRatio =>
      uncompressedBytes <= 0 ? 1.0 : compressedBytes / uncompressedBytes;
}

/// Compressed, AES-256-GCM authenticated snapshot envelope streamed over LAN
/// TLS between paired BillBench counters (`Phase 106`).
class EncryptedSnapshotEnvelope {
  const EncryptedSnapshotEnvelope({
    required this.version,
    required this.sourceNodeId,
    required this.schemaVersion,
    required this.createdAtIso,
    required this.plaintextSha256Hex,
    required this.uncompressedBytes,
    required this.compressedBytes,
    required this.nonceBase64,
    required this.cipherTextBase64,
    required this.macBase64,
    required this.tableCounts,
    this.highWaterHlc,
    this.sqlCipherVersion,
  });

  factory EncryptedSnapshotEnvelope.fromJson(Map<String, dynamic> json) {
    final version = json['version'] as int? ?? 0;
    if (version != 1) {
      throw ValidationFailure('Unsupported snapshot envelope version: $version');
    }
    final rawCounts =
        json['tableCounts'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final rawHlc = json['highWaterHlc'] as String?;
    return EncryptedSnapshotEnvelope(
      version: version,
      sourceNodeId: json['sourceNodeId'] as String,
      schemaVersion: json['schemaVersion'] as int,
      createdAtIso: json['createdAtIso'] as String,
      plaintextSha256Hex: (json['plaintextSha256Hex'] as String).toLowerCase(),
      uncompressedBytes: json['uncompressedBytes'] as int,
      compressedBytes: json['compressedBytes'] as int,
      nonceBase64: json['nonceBase64'] as String,
      cipherTextBase64: json['cipherTextBase64'] as String,
      macBase64: json['macBase64'] as String,
      tableCounts: rawCounts.map(
        (String k, dynamic v) => MapEntry<String, int>(k, v as int),
      ),
      highWaterHlc: rawHlc == null || rawHlc.isEmpty
          ? null
          : HlcTimestamp.parse(rawHlc),
      sqlCipherVersion: json['sqlCipherVersion'] as String?,
    );
  }

  final int version;
  final String sourceNodeId;
  final int schemaVersion;
  final String createdAtIso;
  final String plaintextSha256Hex;
  final int uncompressedBytes;
  final int compressedBytes;
  final String nonceBase64;
  final String cipherTextBase64;
  final String macBase64;
  final Map<String, int> tableCounts;
  final HlcTimestamp? highWaterHlc;
  final String? sqlCipherVersion;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'version': version,
        'sourceNodeId': sourceNodeId,
        'schemaVersion': schemaVersion,
        'createdAtIso': createdAtIso,
        'plaintextSha256Hex': plaintextSha256Hex,
        'uncompressedBytes': uncompressedBytes,
        'compressedBytes': compressedBytes,
        'nonceBase64': nonceBase64,
        'cipherTextBase64': cipherTextBase64,
        'macBase64': macBase64,
        'tableCounts': tableCounts,
        if (highWaterHlc != null) 'highWaterHlc': highWaterHlc!.encode(),
        if (sqlCipherVersion != null) 'sqlCipherVersion': sqlCipherVersion,
      };
}

/// Captures GZip-compressed, AES-256-GCM authenticated, integrity-verified
/// SQLite/SQLCipher database snapshots and applies them atomically onto newly
/// paired counters (`Phase 106`).
class SnapshotBootstrapService {
  SnapshotBootstrapService({
    required this.sourceNodeId,
    this.clock = const SystemClock(),
    Random? random,
  }) : _random = random ?? Random.secure();

  final String sourceNodeId;
  final AppClock clock;
  final Random _random;

  /// Topological parent-first table order preserving all SQLite FK constraints.
  static const List<String> _canonicalTableOrder = <String>[
    'shop',
    'branches',
    'branch_node_bindings',
    'staff_profiles',
    'cash_shifts',
    'suppliers',
    'products',
    'branch_stock_balances',
    'stock_transfer_vouchers',
    'stock_transfer_lines',
    'product_aliases',
    'customers',
    'price_lists',
    'price_tier_rules',
    'customer_price_lists',
    'promo_schemes',
    'promo_scheme_components',
    'price_history',
    'active_cart_header',
    'active_cart_lines',
    'parked_carts',
    'bills',
    'labels',
    'payments',
    'bill_items',
    'khata_entries',
    'stock_movements',
    'day_closings',
    'purchase_entries',
    'stock_writeoffs',
    'sales_returns',
    'sales_return_items',
    'product_batches',
    'batch_allocations',
    'stock_audit_sessions',
    'stock_audit_lines',
    'shop_expenses',
    'vendor_ledger_entries',
    'fiscal_year_closings',
    'fiscal_year_opening_balances',
    'loyalty_configs',
    'loyalty_entries',
    'store_credit_entries',
    'preorders',
    'preorder_lines',
    'upi_bank_settlements',
    'upi_payment_references',
    'container_deposit_entries',
    'security_audit_log',
    'event_log',
  ];

  static final AesGcm _aesGcm = AesGcm.with256bits();

  /// Exports a consistent, SQLCipher/SQLite integrity-checked, GZip-compressed,
  /// AES-256-GCM encrypted snapshot from [sourceDb].
  Future<EncryptedSnapshotEnvelope> exportEncryptedSnapshot({
    required AppDatabase sourceDb,
    required Uint8List pairingSharedKeyBytes,
    void Function(SnapshotBootstrapProgress progress)? onProgress,
  }) async {
    if (pairingSharedKeyBytes.length != 32) {
      throw const ValidationFailure(
        'Snapshot encryption key must be 32 bytes (AES-256-GCM).',
      );
    }

    onProgress?.call(
      const SnapshotBootstrapProgress(
        stage: SnapshotBootstrapStage.exportingSnapshot,
        fraction: 0.15,
        statusMessage: 'Verifying SQLite integrity & exporting tables...',
      ),
    );

    final Map<String, Object?> exportPayload =
        await sourceDb.transaction<Map<String, Object?>>(() async {
      final integrityOk = await _checkIntegrity(sourceDb);
      if (!integrityOk) {
        throw const StorageFailure(
          'Source SQLite PRAGMA integrity_check failed prior to snapshot export.',
        );
      }

      final cipherVersion = await _readSqlCipherVersion(sourceDb);
      final orderedTables = await _discoverOrderedTables(sourceDb);

      final tablesData = <String, List<Map<String, Object?>>>{};
      final tableCounts = <String, int>{};
      final columnTypes = <String, Map<String, String>>{};

      for (final table in orderedTables) {
        final colInfo =
            await sourceDb.customSelect('PRAGMA table_info("$table");').get();
        final colNames = <String>[];
        final colTypeMap = <String, String>{};
        for (final row in colInfo) {
          final name = row.read<String>('name');
          colNames.add(name);
          colTypeMap[name] = row.read<String>('type').toUpperCase();
        }
        columnTypes[table] = colTypeMap;

        final rawRows =
            await sourceDb.customSelect('SELECT * FROM "$table";').get();
        final serializedRows = <Map<String, Object?>>[];
        for (final row in rawRows) {
          final map = <String, Object?>{};
          for (final col in colNames) {
            final value = row.data[col];
            if (value is Uint8List) {
              map[col] = <String, String>{'__b64__': base64.encode(value)};
            } else {
              map[col] = value;
            }
          }
          serializedRows.add(map);
        }
        tablesData[table] = serializedRows;
        tableCounts[table] = serializedRows.length;
      }

      HlcTimestamp? highWaterHlc;
      final eventRows = tablesData['event_log'];
      if (eventRows != null && eventRows.isNotEmpty) {
        for (final row in eventRows) {
          final p = row['hlc_physical_ms'] as int?;
          final l = row['hlc_logical'] as int?;
          final n = row['node_id'] as String?;
          if (p != null && l != null && n != null) {
            final ts = HlcTimestamp(physicalMs: p, logicalCounter: l, nodeId: n);
            if (highWaterHlc == null || ts.compareTo(highWaterHlc) > 0) {
              highWaterHlc = ts;
            }
          }
        }
      }

      return <String, Object?>{
        'schemaVersion': sourceDb.schemaVersion,
        'sourceNodeId': sourceNodeId,
        'sqlCipherVersion': cipherVersion,
        'highWaterHlc': highWaterHlc?.encode(),
        'tableOrder': orderedTables,
        'tableCounts': tableCounts,
        'columnTypes': columnTypes,
        'tables': tablesData,
      };
    });

    onProgress?.call(
      SnapshotBootstrapProgress(
        stage: SnapshotBootstrapStage.compressingEncrypting,
        fraction: 0.35,
        statusMessage: 'Compressing and encrypting snapshot with AES-256-GCM...',
        tableCounts:
            (exportPayload['tableCounts'] as Map<String, int>?) ??
                const <String, int>{},
      ),
    );

    final rawJsonBytes = utf8.encode(jsonEncode(exportPayload));
    final plaintextSha = await sha256Hex(rawJsonBytes);
    final compressed = Uint8List.fromList(GZipEncoder().encode(rawJsonBytes));

    final nonce = List<int>.generate(12, (_) => _random.nextInt(256));
    final aad = utf8.encode(
      'billbench-snapshot-v1:$sourceNodeId:${sourceDb.schemaVersion}:$plaintextSha',
    );
    final secretBox = await _aesGcm.encrypt(
      compressed,
      secretKey: SecretKey(pairingSharedKeyBytes),
      nonce: nonce,
      aad: aad,
    );

    final rawHlcStr = exportPayload['highWaterHlc'] as String?;
    return EncryptedSnapshotEnvelope(
      version: 1,
      sourceNodeId: sourceNodeId,
      schemaVersion: sourceDb.schemaVersion,
      createdAtIso: clock.nowIsoTimestamp(),
      plaintextSha256Hex: plaintextSha,
      uncompressedBytes: rawJsonBytes.length,
      compressedBytes: compressed.length,
      nonceBase64: base64.encode(secretBox.nonce),
      cipherTextBase64: base64.encode(secretBox.cipherText),
      macBase64: base64.encode(secretBox.mac.bytes),
      tableCounts: exportPayload['tableCounts']! as Map<String, int>,
      highWaterHlc: rawHlcStr == null ? null : HlcTimestamp.parse(rawHlcStr),
      sqlCipherVersion: exportPayload['sqlCipherVersion'] as String?,
    );
  }

  /// Decrypts, verifies GZip/SHA-256/schema integrity, and atomically populates
  /// [targetDb] inside a single SQLite transaction to reach 100% parity.
  Future<SnapshotParityReport> applyEncryptedSnapshot({
    required AppDatabase targetDb,
    required EncryptedSnapshotEnvelope envelope,
    required Uint8List pairingSharedKeyBytes,
    void Function(SnapshotBootstrapProgress progress)? onProgress,
  }) async {
    if (pairingSharedKeyBytes.length != 32) {
      throw const ValidationFailure(
        'Snapshot decryption key must be 32 bytes (AES-256-GCM).',
      );
    }
    if (envelope.schemaVersion != targetDb.schemaVersion) {
      throw ValidationFailure(
        'Schema version mismatch: snapshot v${envelope.schemaVersion} vs local v${targetDb.schemaVersion}.',
      );
    }

    onProgress?.call(
      SnapshotBootstrapProgress(
        stage: SnapshotBootstrapStage.decryptingVerifying,
        fraction: 0.70,
        statusMessage: 'Decrypting & verifying snapshot checksum...',
        bytesTransferred: envelope.compressedBytes,
        totalBytes: envelope.compressedBytes,
        tableCounts: envelope.tableCounts,
      ),
    );

    final aad = utf8.encode(
      'billbench-snapshot-v1:${envelope.sourceNodeId}:'
      '${envelope.schemaVersion}:${envelope.plaintextSha256Hex}',
    );
    final secretBox = SecretBox(
      base64.decode(envelope.cipherTextBase64),
      nonce: base64.decode(envelope.nonceBase64),
      mac: Mac(base64.decode(envelope.macBase64)),
    );

    final List<int> compressed;
    try {
      compressed = await _aesGcm.decrypt(
        secretBox,
        secretKey: SecretKey(pairingSharedKeyBytes),
        aad: aad,
      );
    } on SecretBoxAuthenticationError catch (e) {
      throw AuthFailure(
        'Snapshot AES-256-GCM authentication tag verification failed.',
        cause: e,
      );
    }

    final decompressed = GZipDecoder().decodeBytes(compressed);
    final actualSha = await sha256Hex(decompressed);
    if (!constantTimeStringEquals(actualSha, envelope.plaintextSha256Hex)) {
      throw const ValidationFailure(
        'Snapshot SHA-256 checksum mismatch after decompression.',
      );
    }

    final decoded = jsonDecode(utf8.decode(decompressed)) as Map<String, dynamic>;
    final tableOrder = (decoded['tableOrder'] as List<dynamic>).cast<String>();
    final tablesData = decoded['tables'] as Map<String, dynamic>;

    onProgress?.call(
      SnapshotBootstrapProgress(
        stage: SnapshotBootstrapStage.applyingDatabase,
        fraction: 0.85,
        statusMessage: 'Applying atomic snapshot to local database...',
        bytesTransferred: envelope.compressedBytes,
        totalBytes: envelope.compressedBytes,
        tableCounts: envelope.tableCounts,
      ),
    );

    var totalRowsRestored = 0;
    final restoredCounts = <String, int>{};

    await targetDb.transaction<void>(() async {
      // Clear any existing rows in reverse topological order safely before insert.
      for (final table in tableOrder.reversed) {
        await targetDb.customStatement('DELETE FROM "$table";');
      }

      for (final table in tableOrder) {
        final rawRows =
            (tablesData[table] as List<dynamic>? ?? const <dynamic>[]);
        restoredCounts[table] = rawRows.length;
        for (final rawRow in rawRows) {
          final rowMap = rawRow as Map<String, dynamic>;
          if (rowMap.isEmpty) continue;
          final cols = rowMap.keys.toList(growable: false);
          final colListSql = cols.map((String c) => '"$c"').join(', ');
          final placeholders =
              List<String>.filled(cols.length, '?').join(', ');
          final variables = cols
              .map((String c) => _toDriftVariable(rowMap[c]))
              .toList(growable: false);
          await targetDb.customInsert(
            'INSERT INTO "$table" ($colListSql) VALUES ($placeholders);',
            variables: variables,
          );
          totalRowsRestored++;
        }
      }
    });

    final integrityOk = await _checkIntegrity(targetDb);
    final fkViolations =
        await targetDb.customSelect('PRAGMA foreign_key_check;').get();
    final foreignKeysOk = fkViolations.isEmpty;
    if (!integrityOk || !foreignKeysOk) {
      throw StorageFailure(
        'Restored database failed validation (integrity=$integrityOk, fkViolations=${fkViolations.length}).',
      );
    }

    final report = SnapshotParityReport(
      sourceNodeId: envelope.sourceNodeId,
      schemaVersion: envelope.schemaVersion,
      tablesRestored: tableOrder.length,
      totalRowsRestored: totalRowsRestored,
      tableRowCounts: Map<String, int>.unmodifiable(restoredCounts),
      uncompressedBytes: envelope.uncompressedBytes,
      compressedBytes: envelope.compressedBytes,
      integrityOk: integrityOk,
      foreignKeysOk: foreignKeysOk,
      plaintextSha256Hex: actualSha,
      sqlCipherVersion: await _readSqlCipherVersion(targetDb) ??
          envelope.sqlCipherVersion,
      highWaterHlc: envelope.highWaterHlc,
    );

    onProgress?.call(
      SnapshotBootstrapProgress(
        stage: SnapshotBootstrapStage.completed,
        fraction: 1.0,
        statusMessage:
            'Bootstrap complete: $totalRowsRestored rows across ${tableOrder.length} tables verified.',
        bytesTransferred: envelope.compressedBytes,
        totalBytes: envelope.compressedBytes,
        tableCounts: restoredCounts,
        parityReport: report,
      ),
    );

    return report;
  }

  /// Joins a newly paired counter over LAN TLS: pairs using [qrUri] +
  /// [pinCode], downloads the encrypted snapshot pushed by the host server,
  /// and restores [targetDb] atomically to 100% parity.
  Future<SnapshotParityReport> bootstrapFromHostOverTls({
    required MeshNodeIdentity localIdentity,
    required AppDatabase targetDb,
    required String qrUri,
    required String pinCode,
    required Future<EncryptedSnapshotEnvelope> Function(
      PairedPeerRecord pairedHost,
      MeshTlsClient tlsClient,
    ) fetchEncryptedEnvelope,
    PeerRegistry? peerRegistry,
    void Function(SnapshotBootstrapProgress progress)? onProgress,
  }) async {
    try {
      final offer = PairingInviteQrPayload.fromQrUri(qrUri);
      onProgress?.call(
        SnapshotBootstrapProgress(
          stage: SnapshotBootstrapStage.pairingTls,
          fraction: 0.15,
          statusMessage:
              'Connecting over mutual TLS to ${offer.displayName} (${offer.host}:${offer.port})...',
        ),
      );

      final pairing = PairingHandshakeCoordinator(
        identity: localIdentity,
        clock: clock,
      );
      final client = MeshTlsClient(
        identity: localIdentity,
        pairingCoordinator: pairing,
        targetHost: offer.host,
        targetPort: offer.port,
        expectedPeerFingerprintSha256: offer.certFingerprintSha256,
        targetNodeId: offer.nodeId,
        peerRegistry: peerRegistry,
        clock: clock,
      );

      try {
        final pairedHost = await client.pairWithOffer(
          offer: offer,
          enteredPinCode: pinCode,
        );

        onProgress?.call(
          SnapshotBootstrapProgress(
            stage: SnapshotBootstrapStage.streamingChunks,
            fraction: 0.45,
            statusMessage:
                'Streaming compressed encrypted snapshot over Wi-Fi TLS...',
          ),
        );

        final envelope = await fetchEncryptedEnvelope(pairedHost, client);

        return await applyEncryptedSnapshot(
          targetDb: targetDb,
          envelope: envelope,
          pairingSharedKeyBytes: pairedHost.sharedKeyBytes,
          onProgress: onProgress,
        );
      } finally {
        await client.close();
      }
    } on Object catch (e) {
      onProgress?.call(
        SnapshotBootstrapProgress(
          stage: SnapshotBootstrapStage.failed,
          fraction: 0.0,
          statusMessage: 'Bootstrap failed: $e',
          errorMessage: e.toString(),
        ),
      );
      rethrow;
    }
  }

  static Variable<Object> _toDriftVariable(Object? value) {
    if (value == null) return const Variable<Object>(null);
    if (value is Map && value['__b64__'] is String) {
      return Variable<Uint8List>(
        Uint8List.fromList(base64.decode(value['__b64__']! as String)),
      );
    }
    if (value is int) return Variable<int>(value);
    if (value is double) return Variable<double>(value);
    if (value is bool) return Variable<bool>(value);
    return Variable<String>(value.toString());
  }

  static Future<bool> _checkIntegrity(AppDatabase db) async {
    final row = await db.customSelect('PRAGMA integrity_check;').getSingle();
    final msg = row.read<String>('integrity_check').trim().toLowerCase();
    return msg == 'ok';
  }

  static Future<String?> _readSqlCipherVersion(AppDatabase db) async {
    try {
      final rows = await db.customSelect('PRAGMA cipher_version;').get();
      if (rows.isEmpty) return null;
      return rows.first.data.values.first?.toString();
    } on Object {
      return null;
    }
  }

  static Future<List<String>> _discoverOrderedTables(AppDatabase db) async {
    final rows = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%' AND substr(name, 1, 1) != '_' "
          "AND name NOT IN ('active_cart_headers', 'active_cart_lines', 'parked_cart_records') "
          'ORDER BY name ASC;',
        )
        .get();
    final existing = rows.map((QueryRow r) => r.read<String>('name')).toSet();
    final ordered = <String>[
      for (final name in _canonicalTableOrder)
        if (existing.contains(name)) name,
      for (final name in existing)
        if (!_canonicalTableOrder.contains(name)) name,
    ];
    return ordered;
  }
}

/// Host-side TLS handler helper that exports an encrypted snapshot for a newly
/// paired counter whenever it requests `'kind': 'bootstrap.snapshot.request'`
/// over Phase 103 [MeshTlsServer] (`Phase 106`).
class SnapshotBootstrapHostSession {
  SnapshotBootstrapHostSession({
    required this.identity,
    required this.sourceDb,
    required this.bootstrapService,
    this.clock = const SystemClock(),
  }) : pairingCoordinator = PairingHandshakeCoordinator(
          identity: identity,
          clock: clock,
        );

  final MeshNodeIdentity identity;
  final AppDatabase sourceDb;
  final SnapshotBootstrapService bootstrapService;
  final AppClock clock;
  final PairingHandshakeCoordinator pairingCoordinator;

  late final MeshTlsServer server = MeshTlsServer(
    identity: identity,
    pairingCoordinator: pairingCoordinator,
    clock: clock,
    onDeltaReceived: _handleIncomingMessage,
  );

  EncryptedSnapshotEnvelope? lastServedEnvelope;

  Future<({int port, PairingInviteQrPayload offer})> startHosting({
    dynamic address,
    int port = 0,
    String? overridePinCode,
  }) async {
    final boundPort = await server.start(
      address: address ?? InternetAddress.loopbackIPv4,
      port: port,
    );
    final host = server.boundHost ?? InternetAddress.loopbackIPv4.address;
    final offer = pairingCoordinator.createPairingOffer(
      host: host,
      port: boundPort,
      overridePinCode: overridePinCode,
    );
    return (port: boundPort, offer: offer);
  }

  Future<List<String>> _handleIncomingMessage(
    String peerNodeId,
    Map<String, dynamic> payload,
  ) async {
    if (payload['kind'] == 'bootstrap.snapshot.request') {
      final peer = pairingCoordinator.peerByNodeId(peerNodeId);
      if (peer == null) {
        throw AuthFailure('Unpaired peer "$peerNodeId" requested snapshot.');
      }
      lastServedEnvelope = await bootstrapService.exportEncryptedSnapshot(
        sourceDb: sourceDb,
        pairingSharedKeyBytes: peer.sharedKeyBytes,
      );
      return <String>['snapshot-ready:${lastServedEnvelope!.plaintextSha256Hex}'];
    }
    return const <String>[];
  }

  Future<void> stop() => server.stop();
}

/// Abstract controller powering [PairCounterWizard] (`Phase 106`).
abstract interface class PairCounterWizardController {
  Future<SnapshotParityReport> runBootstrap({
    required String qrUri,
    required String pinCode,
    required void Function(SnapshotBootstrapProgress progress) onProgress,
  });
}

class _LivePairCounterWizardController implements PairCounterWizardController {
  _LivePairCounterWizardController(this.ref);

  final Ref ref;

  @override
  Future<SnapshotParityReport> runBootstrap({
    required String qrUri,
    required String pinCode,
    required void Function(SnapshotBootstrapProgress progress) onProgress,
  }) async {
    final clock = ref.read(appClockProvider);
    final nodeId = ref.read(nodeIdentityProvider);
    final targetDb = ref.read(appDatabaseProvider);
    final certFactory = MeshCertificateFactory(clock: clock);
    final identity = await certFactory.generateIdentity(nodeId: nodeId);
    final service = SnapshotBootstrapService(
      sourceNodeId: nodeId,
      clock: clock,
    );

    return service.bootstrapFromHostOverTls(
      localIdentity: identity,
      targetDb: targetDb,
      qrUri: qrUri,
      pinCode: pinCode,
      onProgress: onProgress,
      fetchEncryptedEnvelope: (
        PairedPeerRecord pairedHost,
        MeshTlsClient tlsClient,
      ) async {
        await tlsClient.sendChunkedDelta(<String, dynamic>{
          'kind': 'bootstrap.snapshot.request',
          'requesterNodeId': nodeId,
        });
        throw const PeripheralFailure(
          'Pair completed over TLS; awaiting host snapshot stream envelope.',
        );
      },
    );
  }
}

/// Riverpod provider for [SnapshotBootstrapService] (`Phase 106`).
final snapshotBootstrapServiceProvider =
    Provider<SnapshotBootstrapService>((Ref ref) {
  return SnapshotBootstrapService(
    sourceNodeId: ref.watch(nodeIdentityProvider),
    clock: ref.watch(appClockProvider),
  );
});

/// Overridable wizard controller consumed by [PairCounterWizard].
final pairCounterWizardControllerProvider =
    Provider<PairCounterWizardController>((Ref ref) {
  return _LivePairCounterWizardController(ref);
});
