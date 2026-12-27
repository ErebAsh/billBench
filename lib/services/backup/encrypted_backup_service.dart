// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart' hide Sha256;
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/services/security/audit_chain_service.dart';
import 'package:billbench/services/security/device_keystore_service.dart';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show OpeningDetails, QueryExecutor, QueryExecutorUser;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Persists `last_backup_at` timestamp outside the SQLite file so weekly
/// backup reminders survive app restarts without polluting SQLite snapshots.
class BackupMetadataStore {
  BackupMetadataStore({SecureKeyValueStorage? storage})
      : _storage = storage ?? const FlutterSecureStorageAdapter();

  static const String lastBackupAtKey = 'billbench.last_backup_at';

  final SecureKeyValueStorage _storage;

  Future<DateTime?> readLastBackupAt() async {
    final raw = await _storage.read(lastBackupAtKey);
    if (raw == null || raw.trim().isEmpty) return null;
    return DateTime.tryParse(raw.trim());
  }

  Future<void> recordLastBackupAt(DateTime timestamp) async {
    await _storage.write(lastBackupAtKey, timestamp.toIso8601String());
  }
}

/// Shared metadata store provider tracking last encrypted backup timestamp.
final backupMetadataStoreProvider = Provider<BackupMetadataStore>(
  (Ref ref) => BackupMetadataStore(),
);

/// Mutable session timestamp updated when a new backup is exported.
class LastBackupSessionNotifier extends Notifier<DateTime?> {
  @override
  DateTime? build() {
    unawaited(_loadPersisted());
    return null;
  }

  Future<void> _loadPersisted() async {
    try {
      final persisted =
          await ref.read(backupMetadataStoreProvider).readLastBackupAt();
      if (persisted != null && state == null) {
        state = persisted;
      }
    } on Object {
      // Ignore secure-storage lookup errors during non-UI background boot.
    }
  }

  void setLastBackupAt(DateTime timestamp) {
    state = timestamp;
  }
}

final lastBackupSessionProvider =
    NotifierProvider<LastBackupSessionNotifier, DateTime?>(
  LastBackupSessionNotifier.new,
);

/// Shared encrypted backup/restore service provider (`F17`, `T13`).
final encryptedBackupServiceProvider = Provider<EncryptedBackupService>(
  (Ref ref) {
    final db = ref.watch(appDatabaseProvider);
    final clock = ref.watch(appClockProvider);
    final metadataStore = ref.watch(backupMetadataStoreProvider);

    return EncryptedBackupService(
      db: db,
      clock: clock,
      metadataStore: metadataStore,
      onRecordedBackupAt: (DateTime timestamp) {
        ref.read(lastBackupSessionProvider.notifier).setLastBackupAt(timestamp);
      },
      onAfterDatabaseReplaced: () async {
        ref.invalidate(appDatabaseProvider);
        final restoredDb = ref.read(appDatabaseProvider);
        final rows = await restoredDb
            .customSelect('SELECT COUNT(*) AS c FROM shop WHERE id = 1;')
            .get();
        final configured = rows.isNotEmpty && rows.first.read<int>('c') > 0;
        ref.read(shopConfiguredSessionProvider.notifier).setConfigured(configured);
      },
    );
  },
);

/// Metadata JSON serialized inside each `.bbbak` encrypted archive.
class EncryptedBackupManifest {
  const EncryptedBackupManifest({
    required this.formatVersion,
    required this.schemaVersion,
    required this.appVersion,
    required this.shopName,
    required this.createdAtIso,
    required this.dbBytes,
    required this.dbSha256,
  });

  factory EncryptedBackupManifest.fromJson(Map<String, dynamic> json) {
    return EncryptedBackupManifest(
      formatVersion: json['formatVersion'] as int,
      schemaVersion: json['schemaVersion'] as int,
      appVersion: json['appVersion'] as String,
      shopName: json['shopName'] as String,
      createdAtIso: json['createdAt'] as String,
      dbBytes: json['dbBytes'] as int,
      dbSha256: json['dbSha256'] as String,
    );
  }

  final int formatVersion;
  final int schemaVersion;
  final String appVersion;
  final String shopName;
  final String createdAtIso;
  final int dbBytes;
  final String dbSha256;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'formatVersion': formatVersion,
        'schemaVersion': schemaVersion,
        'appVersion': appVersion,
        'shopName': shopName,
        'createdAt': createdAtIso,
        'dbBytes': dbBytes,
        'dbSha256': dbSha256,
      };
}

/// Summary of an exported encrypted `.bbbak` file.
class BackupExportResult {
  const BackupExportResult({
    required this.file,
    required this.manifest,
    required this.cipherBytesLength,
  });

  final File file;
  final EncryptedBackupManifest manifest;
  final int cipherBytesLength;
}

/// Metadata for a saved `.bbbak` file discovered in the local backup directory.
class BackupFileSummary {
  const BackupFileSummary({
    required this.file,
    required this.fileName,
    required this.sizeBytes,
    required this.modifiedAt,
  });

  final File file;
  final String fileName;
  final int sizeBytes;
  final DateTime modifiedAt;
}

/// Result returned after verifying, decrypting, and atomically restoring SQLite.
class BackupRestoreResult {
  const BackupRestoreResult({
    required this.manifest,
    required this.restoredDbPath,
  });

  final EncryptedBackupManifest manifest;
  final String restoredDbPath;
}

/// Exports WAL-checkpointed SQLite snapshots inside PBKDF2 + AES-256-GCM `.bbbak`
/// envelopes and restores them atomically without corrupting live data (`F17`, `T13`).
class EncryptedBackupService {
  EncryptedBackupService({
    required this.db,
    this.clock = const SystemClock(),
    this.pbkdf2Iterations = defaultPbkdf2Iterations,
    this.metadataStore,
    this.backupDirectoryProvider,
    this.liveDbFileOverride,
    this.onCloseLiveDatabase,
    this.onAfterDatabaseReplaced,
    this.onRecordedBackupAt,
    Random? random,
  }) : _random = random ?? Random.secure();

  static const int currentFormatVersion = 1;
  static const int defaultPbkdf2Iterations = 120000;
  static const int minPasswordLength = 4;
  static const int _saltLengthBytes = 16;
  static const int _nonceLengthBytes = 12;
  static const int _macLengthBytes = 16;
  static const int _headerSizeBytes =
      4 + 4 + _saltLengthBytes + _nonceLengthBytes + _macLengthBytes;
  static const List<int> _magicBytes = <int>[0x42, 0x42, 0x4B, 0x31]; // "BBK1"

  static const String _manifestEntryName = 'manifest.json';
  static const String _databaseEntryName = 'billbench.sqlite';

  final AppDatabase db;
  final AppClock clock;
  final int pbkdf2Iterations;
  final BackupMetadataStore? metadataStore;
  final Future<Directory> Function()? backupDirectoryProvider;
  final File? liveDbFileOverride;
  final Future<void> Function()? onCloseLiveDatabase;
  final Future<void> Function()? onAfterDatabaseReplaced;
  final void Function(DateTime timestamp)? onRecordedBackupAt;
  final Random _random;

  final AesGcm _aesGcm = AesGcm.with256bits();
  final Sha256 _sha256 = Sha256();

  /// Resolves the directory storing exported `.bbbak` files.
  Future<Directory> resolveBackupDirectory() async {
    if (backupDirectoryProvider != null) {
      final dir = await backupDirectoryProvider!();
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      return dir;
    }
    final docsDir = await getApplicationDocumentsDirectory();
    final backupDir = Directory(p.join(docsDir.path, 'backups'));
    if (!backupDir.existsSync()) {
      await backupDir.create(recursive: true);
    }
    return backupDir;
  }

  /// Lists local `.bbbak` backup archives ordered newest first.
  Future<List<BackupFileSummary>> listSavedBackups() async {
    final dir = await resolveBackupDirectory();
    if (!dir.existsSync()) return const <BackupFileSummary>[];

    final entries = <BackupFileSummary>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File && entity.path.toLowerCase().endsWith('.bbbak')) {
        final stat = await entity.stat();
        entries.add(
          BackupFileSummary(
            file: entity,
            fileName: p.basename(entity.path),
            sizeBytes: stat.size,
            modifiedAt: stat.modified,
          ),
        );
      }
    }
    entries.sort(
      (BackupFileSummary a, BackupFileSummary b) =>
          b.modifiedAt.compareTo(a.modifiedAt),
    );
    return entries;
  }

  /// Snapshots the live database via `VACUUM INTO`, bundles manifest + SQLite
  /// inside a ZIP archive, and writes an encrypted `.bbbak` file (`F17`).
  Future<BackupExportResult> exportBackup({
    required String password,
  }) async {
    _validatePassword(password);

    final tempDir = await Directory.systemTemp.createTemp('billbench_backup_');
    try {
      await db.checkpointWal();

      final tempSqlitePath = p.join(tempDir.path, _databaseEntryName);
      final escapedSqlPath = tempSqlitePath.replaceAll("'", "''");
      await db.customStatement("VACUUM INTO '$escapedSqlPath';");

      final sqliteBytes = await File(tempSqlitePath).readAsBytes();
      final dbDigest = await _sha256.hash(sqliteBytes);
      final dbSha256Hex = _bytesToHex(dbDigest.bytes);

      final shopName = await _readShopName();
      final now = clock.now();
      final manifest = EncryptedBackupManifest(
        formatVersion: currentFormatVersion,
        schemaVersion: db.schemaVersion,
        appVersion: '1.0.0',
        shopName: shopName,
        createdAtIso: now.toIso8601String(),
        dbBytes: sqliteBytes.length,
        dbSha256: dbSha256Hex,
      );
      final manifestBytes = utf8.encode(jsonEncode(manifest.toJson()));

      final archive = Archive()
        ..addFile(
          ArchiveFile(_manifestEntryName, manifestBytes.length, manifestBytes),
        )
        ..addFile(
          ArchiveFile(_databaseEntryName, sqliteBytes.length, sqliteBytes),
        );
      final zipBytes = ZipEncoder().encode(archive);

      final envelopeBytes = await _encryptPayload(
        plainBytes: Uint8List.fromList(zipBytes),
        password: password,
      );

      final backupDir = await resolveBackupDirectory();
      final stamp = _formatFileStamp(now);
      final targetFile = File(
        p.join(backupDir.path, 'billbench_backup_$stamp.bbbak'),
      );
      await targetFile.writeAsBytes(envelopeBytes, flush: true);

      await metadataStore?.recordLastBackupAt(now);
      onRecordedBackupAt?.call(now);

      await AuditChainService(db: db, clock: clock).recordDataExport(
        exportKind: 'encrypted_backup',
        details: <String, Object?>{
          'dbBytes': sqliteBytes.length,
          'schemaVersion': db.schemaVersion,
        },
      );

      return BackupExportResult(
        file: targetFile,
        manifest: manifest,
        cipherBytesLength: envelopeBytes.length,
      );
    } finally {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  /// Decrypts [backupFile] with [password], checks integrity of both manifest
  /// and staged SQLite (`PRAGMA quick_check`), and atomically replaces the live DB (`T13`).
  ///
  /// Any wrong password, tampered MAC, or corrupt SQLite aborts before mutating
  /// the live database file.
  Future<BackupRestoreResult> restoreBackup({
    required File backupFile,
    required String password,
  }) async {
    _validatePassword(password);
    if (!backupFile.existsSync()) {
      throw const ValidationFailure('Selected backup file was not found.');
    }

    final rawEnvelope = await backupFile.readAsBytes();
    final zipBytes = await _decryptPayload(
      envelopeBytes: rawEnvelope,
      password: password,
    );

    final archive = _decodeZipArchive(zipBytes);
    final manifestFile = archive.findFile(_manifestEntryName);
    final sqliteFile = archive.findFile(_databaseEntryName);
    if (manifestFile == null || sqliteFile == null) {
      throw const ValidationFailure(
        'Backup archive is missing required database or manifest files.',
      );
    }

    final EncryptedBackupManifest manifest;
    try {
      final decoded = jsonDecode(
        utf8.decode(_extractArchiveBytes(manifestFile)),
      );
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Manifest must be a JSON object');
      }
      manifest = EncryptedBackupManifest.fromJson(decoded);
    } on Object {
      throw const ValidationFailure('Backup manifest is malformed or unreadable.');
    }

    if (manifest.formatVersion != currentFormatVersion) {
      throw ValidationFailure(
        'Unsupported backup format version (${manifest.formatVersion}).',
      );
    }
    if (manifest.schemaVersion > db.schemaVersion) {
      throw ValidationFailure(
        'Backup was created by a newer BillBench version (schema ${manifest.schemaVersion}). Please update the app before restoring.',
      );
    }

    final sqliteBytes = _extractArchiveBytes(sqliteFile);
    final actualSha = _bytesToHex((await _sha256.hash(sqliteBytes)).bytes);
    if (actualSha != manifest.dbSha256 || sqliteBytes.length != manifest.dbBytes) {
      throw const ValidationFailure(
        'Backup SQLite checksum verification failed.',
      );
    }

    final stagingDir =
        await Directory.systemTemp.createTemp('billbench_restore_');
    try {
      final stagedDbFile = File(p.join(stagingDir.path, _databaseEntryName));
      await stagedDbFile.writeAsBytes(sqliteBytes, flush: true);

      await _verifyStagedDatabaseIntegrity(stagedDbFile);

      final liveDbFile = await _resolveLiveDatabaseFile();
      final closeFn = onCloseLiveDatabase ?? db.close;
      await closeFn();
      await Future<void>.delayed(const Duration(milliseconds: 25));

      await _replaceDatabaseAtomically(
        stagedDbFile: stagedDbFile,
        targetDbFile: liveDbFile,
      );

      if (onAfterDatabaseReplaced != null) {
        await onAfterDatabaseReplaced!();
      }

      return BackupRestoreResult(
        manifest: manifest,
        restoredDbPath: liveDbFile.path,
      );
    } finally {
      if (stagingDir.existsSync()) {
        await stagingDir.delete(recursive: true);
      }
    }
  }

  void _validatePassword(String password) {
    if (password.trim().length < minPasswordLength) {
      throw const ValidationFailure(
        'Backup password must be at least 4 characters.',
      );
    }
  }

  Future<String> _readShopName() async {
    try {
      final rows = await db
          .customSelect('SELECT name FROM shop WHERE id = 1;')
          .get();
      if (rows.isNotEmpty) {
        final name = rows.first.read<String>('name').trim();
        if (name.isNotEmpty) return name;
      }
    } on Object {
      // Fallback safely if shop table is not populated yet.
    }
    return 'BillBench';
  }

  Future<Uint8List> _encryptPayload({
    required Uint8List plainBytes,
    required String password,
  }) async {
    final salt = _randomBytes(_saltLengthBytes);
    final nonce = _randomBytes(_nonceLengthBytes);
    final key = await _deriveAesKey(
      password: password,
      salt: salt,
      iterations: pbkdf2Iterations,
    );

    final secretBox = await _aesGcm.encrypt(
      plainBytes,
      secretKey: key,
      nonce: nonce,
    );
    final macBytes = secretBox.mac.bytes;
    if (macBytes.length != _macLengthBytes) {
      throw const StorageFailure('Unexpected AES-GCM authentication tag size.');
    }

    final out = BytesBuilder(copy: false)
      ..add(_magicBytes)
      ..add(_uint32BigEndian(pbkdf2Iterations))
      ..add(salt)
      ..add(nonce)
      ..add(macBytes)
      ..add(secretBox.cipherText);
    return out.toBytes();
  }

  Future<Uint8List> _decryptPayload({
    required Uint8List envelopeBytes,
    required String password,
  }) async {
    if (envelopeBytes.length <= _headerSizeBytes) {
      throw const ValidationFailure('Invalid or truncated backup file.');
    }
    for (var i = 0; i < _magicBytes.length; i++) {
      if (envelopeBytes[i] != _magicBytes[i]) {
        throw const ValidationFailure(
          'Unrecognized backup file format. Expected a BillBench .bbbak file.',
        );
      }
    }

    final iterBytes = ByteData.sublistView(envelopeBytes, 4, 8);
    final iterations = iterBytes.getUint32(0, Endian.big);
    if (iterations < 100 || iterations > 5000000) {
      throw const ValidationFailure('Corrupted backup key-derivation header.');
    }

    var cursor = 8;
    final salt = envelopeBytes.sublist(cursor, cursor + _saltLengthBytes);
    cursor += _saltLengthBytes;
    final nonce = envelopeBytes.sublist(cursor, cursor + _nonceLengthBytes);
    cursor += _nonceLengthBytes;
    final macBytes = envelopeBytes.sublist(cursor, cursor + _macLengthBytes);
    cursor += _macLengthBytes;
    final cipherText = envelopeBytes.sublist(cursor);

    final key = await _deriveAesKey(
      password: password,
      salt: salt,
      iterations: iterations,
    );

    try {
      final clear = await _aesGcm.decrypt(
        SecretBox(
          cipherText,
          nonce: nonce,
          mac: Mac(macBytes),
        ),
        secretKey: key,
      );
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const ValidationFailure(
        'Incorrect backup password or corrupted backup file.',
      );
    } on Object {
      throw const ValidationFailure(
        'Could not decrypt backup file. Check your password.',
      );
    }
  }

  Future<SecretKey> _deriveAesKey({
    required String password,
    required List<int> salt,
    required int iterations,
  }) {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    return pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
  }

  Archive _decodeZipArchive(Uint8List zipBytes) {
    try {
      return ZipDecoder().decodeBytes(zipBytes);
    } on Object {
      throw const ValidationFailure('Decrypted backup archive is corrupted.');
    }
  }

  Uint8List _extractArchiveBytes(ArchiveFile file) => file.content;

  Future<void> _verifyStagedDatabaseIntegrity(File stagedDbFile) async {
    final executor = NativeDatabase(stagedDbFile);
    await executor.ensureOpen(_StagingExecutorUser(db.schemaVersion));
    try {
      final checkRows =
          await executor.runSelect('PRAGMA quick_check;', const <Object?>[]);
      final ok = checkRows.length == 1 &&
          checkRows.first.values.first.toString().trim().toLowerCase() == 'ok';
      if (!ok) {
        throw const ValidationFailure(
          'Backup SQLite file failed integrity verification.',
        );
      }
      final tableRows = await executor.runSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'shop';",
        const <Object?>[],
      );
      if (tableRows.isEmpty) {
        throw const ValidationFailure(
          'Backup file does not contain valid BillBench tables.',
        );
      }
    } finally {
      await executor.close();
    }
  }

  Future<File> _resolveLiveDatabaseFile() async {
    if (liveDbFileOverride != null) return liveDbFileOverride!;
    final rows = await db.customSelect('PRAGMA database_list;').get();
    for (final row in rows) {
      if (row.read<String>('name') == 'main') {
        final filePath = row.read<String>('file').trim();
        if (filePath.isNotEmpty) {
          return File(filePath);
        }
      }
    }
    throw const StorageFailure(
      'Cannot replace an in-memory database during backup restore.',
    );
  }

  Future<void> _replaceDatabaseAtomically({
    required File stagedDbFile,
    required File targetDbFile,
  }) async {
    final parent = targetDbFile.parent;
    if (!parent.existsSync()) {
      await parent.create(recursive: true);
    }

    final rollbackFile = File('${targetDbFile.path}.pre_restore.bak');
    if (rollbackFile.existsSync()) {
      await rollbackFile.delete();
    }

    var movedOriginalToRollback = false;
    try {
      if (targetDbFile.existsSync()) {
        await targetDbFile.copy(rollbackFile.path);
        movedOriginalToRollback = true;
        await targetDbFile.delete();
      }
      for (final suffix in const <String>['-wal', '-shm']) {
        final sidecar = File('${targetDbFile.path}$suffix');
        if (sidecar.existsSync()) {
          await sidecar.delete();
        }
      }
      await stagedDbFile.copy(targetDbFile.path);
      if (rollbackFile.existsSync()) {
        await rollbackFile.delete();
      }
    } on Object catch (err, st) {
      if (movedOriginalToRollback && rollbackFile.existsSync()) {
        try {
          if (targetDbFile.existsSync()) {
            await targetDbFile.delete();
          }
          await rollbackFile.copy(targetDbFile.path);
        } on Object {
          // Best-effort rollback recovery.
        }
      }
      Error.throwWithStackTrace(
        StorageFailure('Failed to replace database file during restore: $err'),
        st,
      );
    }
  }

  List<int> _randomBytes(int length) {
    return List<int>.generate(length, (_) => _random.nextInt(256));
  }

  static List<int> _uint32BigEndian(int value) {
    final bd = ByteData(4)..setUint32(0, value, Endian.big);
    return bd.buffer.asUint8List();
  }

  static String _bytesToHex(List<int> bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  static String _formatFileStamp(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$y$m${d}_$hh$mm$ss';
  }
}

class _StagingExecutorUser implements QueryExecutorUser {
  _StagingExecutorUser(this.schemaVersion);

  @override
  final int schemaVersion;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}
