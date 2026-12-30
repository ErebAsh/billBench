// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart' hide Sha256;
import 'package:billbench/services/voice/on_device_stt_engine.dart';
import 'package:billbench/services/voice/sherpa_model_manifest.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// User-controlled engine preference enabling zero-downtime switching (`Phase 152`).
enum VoiceEnginePreference {
  autoPreferOffline(
    label: 'Auto (Prefer Offline Sherpa)',
    description:
        'Uses verified on-device Sherpa-ONNX model when ready; falls back to Android OS speech if unavailable.',
  ),
  forceOfflineOnly(
    label: 'Offline Only (Strict Privacy)',
    description:
        'Never routes voice audio through OS speech services. Requires a verified local Sherpa model pack.',
  ),
  forceOsFallback(
    label: 'Android OS RecognitionService',
    description:
        'Uses Android system speech service while keeping downloaded offline model packs dormant on disk.',
  );

  const VoiceEnginePreference({
    required this.label,
    required this.description,
  });

  final String label;
  final String description;

  static VoiceEnginePreference fromName(String? raw) {
    for (final value in VoiceEnginePreference.values) {
      if (value.name == raw) return value;
    }
    return VoiceEnginePreference.autoPreferOffline;
  }
}

/// Provenance of an installed local Sherpa model pack.
enum SherpaPackSource {
  bundled('Bundled Asset'),
  localArchive('Imported Archive'),
  remoteDownload('Downloaded Pack'),
  preinstalled('On-Disk Verified');

  const SherpaPackSource(this.label);

  final String label;

  static SherpaPackSource fromName(String? raw) {
    for (final value in SherpaPackSource.values) {
      if (value.name == raw) return value;
    }
    return SherpaPackSource.localArchive;
  }
}

/// Pipeline stages during staging, verification, and atomic swap.
enum SherpaInstallStage {
  idle,
  downloading,
  extracting,
  verifying,
  committing,
  failed,
}

/// Progress snapshot emitted during pack extraction and SHA-256 verification.
class SherpaInstallProgress {
  const SherpaInstallProgress({
    this.packId,
    this.stage = SherpaInstallStage.idle,
    this.bytesProcessed = 0,
    this.totalBytes = 0,
    this.message,
  });

  final String? packId;
  final SherpaInstallStage stage;
  final int bytesProcessed;
  final int totalBytes;
  final String? message;

  bool get isBusy =>
      stage == SherpaInstallStage.downloading ||
      stage == SherpaInstallStage.extracting ||
      stage == SherpaInstallStage.verifying ||
      stage == SherpaInstallStage.committing;

  double? get fraction =>
      totalBytes > 0 ? (bytesProcessed / totalBytes).clamp(0.0, 1.0) : null;
}

/// Per-artifact SHA-256 verification outcome for a model directory.
class SherpaFileVerificationResult {
  const SherpaFileVerificationResult({
    required this.role,
    required this.fileName,
    required this.exists,
    required this.actualBytes,
    required this.expectedBytes,
    required this.actualSha256,
    required this.expectedSha256,
    required this.digestMatches,
    required this.byteCountMatches,
  });

  final SherpaArtifactRole role;
  final String fileName;
  final bool exists;
  final int actualBytes;
  final int expectedBytes;
  final String actualSha256;
  final String expectedSha256;
  final bool digestMatches;
  final bool byteCountMatches;

  bool get isValid =>
      exists && actualBytes > 0 && digestMatches && byteCountMatches;
}

/// Verified or flagged-corrupt model pack persisted in `<modelsRoot>/<packId>`.
class InstalledSherpaPack {
  const InstalledSherpaPack({
    required this.spec,
    required this.directoryPath,
    required this.actualBytes,
    required this.lastVerifiedAt,
    required this.integrityOk,
    required this.source,
    this.verificationDetails = const <SherpaFileVerificationResult>[],
  });

  final SherpaModelPackSpec spec;
  final String directoryPath;
  final int actualBytes;
  final DateTime lastVerifiedAt;
  final bool integrityOk;
  final SherpaPackSource source;
  final List<SherpaFileVerificationResult> verificationDetails;

  SherpaModelPaths toModelPaths() {
    return SherpaModelPaths(
      encoderPath: p.join(
        directoryPath,
        SherpaArtifactRole.encoder.canonicalFileName,
      ),
      decoderPath: p.join(
        directoryPath,
        SherpaArtifactRole.decoder.canonicalFileName,
      ),
      joinerPath: p.join(
        directoryPath,
        SherpaArtifactRole.joiner.canonicalFileName,
      ),
      tokensPath: p.join(
        directoryPath,
        SherpaArtifactRole.tokens.canonicalFileName,
      ),
      sampleRate: spec.sampleRate,
      modelType: spec.modelType,
    );
  }

  InstalledSherpaPack copyWith({
    SherpaModelPackSpec? spec,
    String? directoryPath,
    int? actualBytes,
    DateTime? lastVerifiedAt,
    bool? integrityOk,
    SherpaPackSource? source,
    List<SherpaFileVerificationResult>? verificationDetails,
  }) {
    return InstalledSherpaPack(
      spec: spec ?? this.spec,
      directoryPath: directoryPath ?? this.directoryPath,
      actualBytes: actualBytes ?? this.actualBytes,
      lastVerifiedAt: lastVerifiedAt ?? this.lastVerifiedAt,
      integrityOk: integrityOk ?? this.integrityOk,
      source: source ?? this.source,
      verificationDetails: verificationDetails ?? this.verificationDetails,
    );
  }
}

/// Thrown when remote pack downloading is not configured or unavailable offline.
class SherpaDownloadUnavailableException implements Exception {
  const SherpaDownloadUnavailableException(this.message);

  final String message;

  @override
  String toString() => 'SherpaDownloadUnavailableException: $message';
}

/// Pluggable opt-in downloader seam; disabled by default to protect zero-cloud posture.
abstract interface class SherpaPackDownloader {
  bool get isConfigured;

  Future<Uint8List> downloadPackArchive({
    required SherpaModelPackSpec spec,
    void Function(int receivedBytes, int totalBytes)? onProgress,
  });
}

/// Default offline-first downloader refusing silent background network downloads.
class UnsupportedSherpaPackDownloader implements SherpaPackDownloader {
  const UnsupportedSherpaPackDownloader();

  @override
  bool get isConfigured => false;

  @override
  Future<Uint8List> downloadPackArchive({
    required SherpaModelPackSpec spec,
    void Function(int receivedBytes, int totalBytes)? onProgress,
  }) {
    throw const SherpaDownloadUnavailableException(
      'BillBench runs offline-first without background downloads. Import a verified local model pack archive (.zip / .tar.bz2).',
    );
  }
}

/// Immutable state snapshot exposed by [SherpaModelManager].
class SherpaModelManagerState {
  const SherpaModelManagerState({
    this.initialized = false,
    this.catalog = SherpaBuiltInCatalog.allPacks,
    this.installedPacks = const <String, InstalledSherpaPack>{},
    this.activePackId,
    this.preference = VoiceEnginePreference.autoPreferOffline,
    this.progress = const SherpaInstallProgress(),
    this.lastError,
  });

  final bool initialized;
  final List<SherpaModelPackSpec> catalog;
  final Map<String, InstalledSherpaPack> installedPacks;
  final String? activePackId;
  final VoiceEnginePreference preference;
  final SherpaInstallProgress progress;
  final String? lastError;

  InstalledSherpaPack? get activePack =>
      activePackId == null ? null : installedPacks[activePackId];

  /// Resolved paths for [OnDeviceSttEngine] only when verified and preferred.
  SherpaModelPaths? get activeModelPaths {
    if (preference == VoiceEnginePreference.forceOsFallback) {
      return null;
    }
    final pack = activePack;
    if (pack == null || !pack.integrityOk) {
      return null;
    }
    final paths = pack.toModelPaths();
    return paths.allFilesExist ? paths : null;
  }

  bool get isUsingOfflineSherpa => activeModelPaths != null;

  int get totalStorageBytes => installedPacks.values.fold<int>(
        0,
        (int sum, InstalledSherpaPack pack) => sum + pack.actualBytes,
      );

  String get statusBadgeLabel {
    if (preference == VoiceEnginePreference.forceOsFallback) {
      return 'OS RecognitionService (Fallback Mode)';
    }
    final pack = activePack;
    if (isUsingOfflineSherpa && pack != null) {
      return 'Sherpa-ONNX (${pack.spec.locale.tag})';
    }
    if (preference == VoiceEnginePreference.forceOfflineOnly) {
      return 'Offline Model Required';
    }
    return 'OS RecognitionService (No Verified Pack)';
  }

  SherpaModelManagerState copyWith({
    bool? initialized,
    List<SherpaModelPackSpec>? catalog,
    Map<String, InstalledSherpaPack>? installedPacks,
    String? activePackId,
    bool clearActivePackId = false,
    VoiceEnginePreference? preference,
    SherpaInstallProgress? progress,
    String? lastError,
    bool clearLastError = false,
  }) {
    return SherpaModelManagerState(
      initialized: initialized ?? this.initialized,
      catalog: catalog ?? this.catalog,
      installedPacks: installedPacks ?? this.installedPacks,
      activePackId:
          clearActivePackId ? null : (activePackId ?? this.activePackId),
      preference: preference ?? this.preference,
      progress: progress ?? this.progress,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
    );
  }
}

typedef SherpaRootDirectoryResolver = Future<Directory> Function();

/// Overridable root storage directory provider (`<appSupport>/sherpa_models`).
final sherpaModelRootDirResolverProvider =
    Provider<SherpaRootDirectoryResolver>((Ref ref) {
  return () async {
    final supportDir = await getApplicationSupportDirectory();
    return Directory(p.join(supportDir.path, 'sherpa_models'));
  };
});

/// Overridable downloader provider for optional opt-in remote model packs.
final sherpaModelDownloaderProvider = Provider<SherpaPackDownloader>(
  (Ref ref) => const UnsupportedSherpaPackDownloader(),
);

/// Shared Riverpod service instance managing atomic model installs & disk verification.
final sherpaModelManagerProvider = Provider<SherpaModelManager>((Ref ref) {
  final manager = SherpaModelManager(
    rootDirectoryResolver: ref.watch(sherpaModelRootDirResolverProvider),
    downloader: ref.watch(sherpaModelDownloaderProvider),
  );
  unawaited(manager.initialize());
  ref.onDispose(manager.dispose);
  return manager;
});

/// Reactive [SherpaModelManagerState] notifier driven by [sherpaModelManagerProvider].
class SherpaModelStateNotifier extends Notifier<SherpaModelManagerState> {
  @override
  SherpaModelManagerState build() {
    final manager = ref.watch(sherpaModelManagerProvider);
    void onManagerChanged() {
      state = manager.state;
    }

    manager.addListener(onManagerChanged);
    ref.onDispose(() => manager.removeListener(onManagerChanged));
    return manager.state;
  }
}

/// Shared reactive state provider for UI & STT/VAD backend coordination.
final sherpaModelStateProvider =
    NotifierProvider<SherpaModelStateNotifier, SherpaModelManagerState>(
  SherpaModelStateNotifier.new,
);

/// Reactive verified [SherpaModelPaths] consumed by [speechRecognizerServiceProvider]
/// and [vadStreamControllerProvider]. Returns `null` when OS fallback should be used.
final activeSherpaModelPathsProvider = Provider<SherpaModelPaths?>((Ref ref) {
  return ref.watch(sherpaModelStateProvider).activeModelPaths;
});

/// Reactive [VoiceEnginePreference] consumed by voice UI and STT services.
final voiceEnginePreferenceProvider = Provider<VoiceEnginePreference>((Ref ref) {
  return ref.watch(sherpaModelStateProvider).preference;
});

/// Atomic SHA-256 verified Sherpa-ONNX model pack manager (`Phase 152`).
///
/// Guarantees:
/// - Every archive or bundled model is extracted inside `.staging/<packId>_<nonce>`
///   and hashed artifact-by-artifact against expected SHA-256 digests before commit.
/// - Corrupted checksums, zip-slip paths, or partial extractions delete their
///   staging tree completely without touching live or partial directories.
/// - Corrupting an installed file is detected by [reverifyPack] and immediately
///   reverts [SherpaModelManagerState.activeModelPaths] to `null` (OS fallback).
class SherpaModelManager extends ChangeNotifier {
  SherpaModelManager({
    this.rootDirectoryResolver,
    List<SherpaModelPackSpec>? initialCatalog,
    SherpaPackDownloader? downloader,
    AssetBundle? assetBundle,
    DateTime Function()? clock,
    Sha256? sha256,
  })  : _downloader = downloader ?? const UnsupportedSherpaPackDownloader(),
        _assetBundle = assetBundle ?? rootBundle,
        _clock = clock ?? DateTime.now,
        _sha256 = sha256 ?? Sha256(),
        _state = SherpaModelManagerState(
          catalog: List<SherpaModelPackSpec>.unmodifiable(
            initialCatalog ?? SherpaBuiltInCatalog.allPacks,
          ),
        );

  static const String _stagingFolderName = '.staging';
  static const String _stateFileName = 'manager_state.json';
  static const String _installedMetaFileName = 'pack_manifest.json';

  final SherpaRootDirectoryResolver? rootDirectoryResolver;
  final SherpaPackDownloader _downloader;
  final AssetBundle _assetBundle;
  final DateTime Function() _clock;
  final Sha256 _sha256;

  SherpaModelManagerState _state;
  Directory? _resolvedRootDir;
  Future<void>? _initFuture;
  Future<void> _persistChain = Future<void>.value();
  bool _disposed = false;
  int _stagingCounter = 0;

  SherpaModelManagerState get state => _state;
  bool get downloaderConfigured => _downloader.isConfigured;

  /// Scans local model directory, cleans interrupted staging folders, and verifies packs.
  Future<void> initialize() {
    return _initFuture ??= _runInitialize();
  }

  Future<void> _runInitialize() async {
    final rootDir = await _ensureRootDirectory();
    if (rootDir == null) {
      _updateState(_state.copyWith(initialized: true));
      return;
    }

    await _cleanupStagingDirectory(rootDir);
    final persisted = await _readPersistedState(rootDir);
    final installed = <String, InstalledSherpaPack>{};

    await for (final entity in rootDir.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final folderName = p.basename(entity.path);
      if (folderName.startsWith('.')) continue;

      final spec = await _resolveInstalledSpec(
        packDir: entity,
        packId: folderName,
        persistedSpecs: persisted.specs,
      );
      if (spec == null) continue;

      final verification = await _verifyDirectoryArtifacts(entity, spec);
      final bytes = await _computeDirectoryBytes(entity);
      installed[spec.packId] = InstalledSherpaPack(
        spec: spec,
        directoryPath: entity.path,
        actualBytes: bytes,
        lastVerifiedAt: _clock(),
        integrityOk: verification.every((SherpaFileVerificationResult r) => r.isValid),
        source: persisted.sources[spec.packId] ?? SherpaPackSource.preinstalled,
        verificationDetails: verification,
      );
    }

    var nextActive = persisted.activePackId;
    if (nextActive != null && !(installed[nextActive]?.integrityOk ?? false)) {
      nextActive = null;
    }
    if (nextActive == null &&
        persisted.preference != VoiceEnginePreference.forceOsFallback) {
      for (final pack in installed.values) {
        if (pack.integrityOk) {
          nextActive = pack.spec.packId;
          break;
        }
      }
    }

    _updateState(
      _state.copyWith(
        initialized: true,
        installedPacks: Map<String, InstalledSherpaPack>.unmodifiable(installed),
        activePackId: nextActive,
        clearActivePackId: nextActive == null,
        preference: persisted.preference,
        progress: const SherpaInstallProgress(),
        clearLastError: true,
      ),
    );
  }

  /// Installs a curated bundled Flutter asset pack atomically with SHA-256 checks.
  Future<InstalledSherpaPack> installBundledPack(
    String packId, {
    SherpaModelPackSpec? overrideSpec,
    bool activateOnSuccess = true,
  }) async {
    await initialize();
    final spec = overrideSpec ?? _findCatalogSpec(packId);
    if (spec == null) {
      throw SherpaManifestException('Unknown model pack "$packId".');
    }
    SherpaModelManifestValidator.assertValidPackSpec(spec);

    final prefix = spec.bundledAssetPrefix;
    if (prefix == null || prefix.trim().isEmpty) {
      throw SherpaManifestException(
        'Pack ${spec.packId} does not define bundled Flutter assets.',
      );
    }

    final fileBytesByRole = <SherpaArtifactRole, Uint8List>{};
    try {
      for (final role in SherpaArtifactRole.values) {
        _setProgress(
          SherpaInstallProgress(
            packId: spec.packId,
            stage: SherpaInstallStage.extracting,
            message: 'Loading bundled ${role.canonicalFileName}...',
          ),
        );
        final assetPath = '$prefix/${role.canonicalFileName}';
        final data = await _assetBundle.load(assetPath);
        fileBytesByRole[role] = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
      }
    } catch (error) {
      final msg =
          'Bundled voice model "${spec.displayName}" is not embedded in this build. Import a local pack archive instead.';
      _recordFailure(msg);
      throw SherpaManifestException('$msg ($error)');
    }

    return _stageVerifyAndCommit(
      spec: spec,
      source: SherpaPackSource.bundled,
      activateOnSuccess: activateOnSuccess,
      writeStagedArtifacts: (Directory stagingDir) async {
        for (final entry in fileBytesByRole.entries) {
          final targetFile = File(
            p.join(stagingDir.path, entry.key.canonicalFileName),
          );
          await targetFile.writeAsBytes(entry.value, flush: true);
        }
      },
    );
  }

  /// Imports and verifies a local `.zip`, `.tar`, `.tar.gz`, or `.tar.bz2` archive file.
  Future<InstalledSherpaPack> installFromArchiveFile({
    required String packId,
    required File archiveFile,
    SherpaModelPackSpec? overrideSpec,
    bool activateOnSuccess = true,
  }) async {
    if (!await archiveFile.exists()) {
      throw SherpaManifestException(
        'Selected model archive does not exist: ${archiveFile.path}',
      );
    }
    final bytes = await archiveFile.readAsBytes();
    return installFromArchiveBytes(
      packId: packId,
      archiveBytes: bytes,
      fileNameHint: p.basename(archiveFile.path),
      overrideSpec: overrideSpec,
      source: SherpaPackSource.localArchive,
      activateOnSuccess: activateOnSuccess,
    );
  }

  /// Downloads via the configured [SherpaPackDownloader] and runs atomic verification.
  Future<InstalledSherpaPack> downloadAndInstallPack(
    String packId, {
    SherpaModelPackSpec? overrideSpec,
    bool activateOnSuccess = true,
  }) async {
    await initialize();
    final spec = overrideSpec ?? _findCatalogSpec(packId);
    if (spec == null) {
      throw SherpaManifestException('Unknown model pack "$packId".');
    }
    SherpaModelManifestValidator.assertValidPackSpec(spec);

    _setProgress(
      SherpaInstallProgress(
        packId: spec.packId,
        stage: SherpaInstallStage.downloading,
        totalBytes: spec.totalExpectedBytes,
        message: 'Downloading ${spec.displayName}...',
      ),
    );

    try {
      final bytes = await _downloader.downloadPackArchive(
        spec: spec,
        onProgress: (int received, int total) {
          _setProgress(
            SherpaInstallProgress(
              packId: spec.packId,
              stage: SherpaInstallStage.downloading,
              bytesProcessed: received,
              totalBytes: total > 0 ? total : spec.totalExpectedBytes,
              message: 'Downloading ${spec.displayName}...',
            ),
          );
        },
      );
      return await installFromArchiveBytes(
        packId: spec.packId,
        archiveBytes: bytes,
        fileNameHint: spec.downloadUri?.pathSegments.isNotEmpty == true
            ? spec.downloadUri!.pathSegments.last
            : '${spec.packId}.archive',
        overrideSpec: spec,
        source: SherpaPackSource.remoteDownload,
        activateOnSuccess: activateOnSuccess,
      );
    } catch (error) {
      _recordFailure(error.toString());
      rethrow;
    }
  }

  /// Decodes archive bytes inside an isolated staging directory and verifies SHA-256.
  Future<InstalledSherpaPack> installFromArchiveBytes({
    required String packId,
    required Uint8List archiveBytes,
    required String fileNameHint,
    SherpaModelPackSpec? overrideSpec,
    SherpaPackSource source = SherpaPackSource.localArchive,
    bool activateOnSuccess = true,
  }) async {
    await initialize();
    final baseSpec = overrideSpec ?? _findCatalogSpec(packId);
    if (baseSpec == null) {
      throw SherpaManifestException('Unknown model pack "$packId".');
    }
    SherpaModelManifestValidator.assertValidPackSpec(baseSpec);

    _setProgress(
      SherpaInstallProgress(
        packId: baseSpec.packId,
        stage: SherpaInstallStage.extracting,
        totalBytes: archiveBytes.length,
        message: 'Extracting $fileNameHint to staging...',
      ),
    );

    late final Archive archive;
    try {
      archive = _decodeArchive(archiveBytes, fileNameHint);
    } catch (error) {
      final msg = 'Corrupted or unsupported archive format ($fileNameHint).';
      _recordFailure(msg);
      throw SherpaManifestException('$msg ($error)');
    }

    return _stageVerifyAndCommit(
      spec: baseSpec,
      source: source,
      activateOnSuccess: activateOnSuccess,
      writeStagedArtifacts: (Directory stagingDir) async {
        final extractedByRole = <SherpaArtifactRole, File>{};
        for (final entry in archive) {
          if (!entry.isFile) continue;
          final safeRelPath =
              SherpaModelManifestValidator.sanitizeRelativeEntryPath(entry.name);
          final role =
              SherpaModelManifestValidator.matchArtifactRole(safeRelPath);
          if (role == null) continue;

          final Uint8List content = entry.content;
          final stagedFile = File(
            p.join(stagingDir.path, role.canonicalFileName),
          );
          await stagedFile.writeAsBytes(content, flush: true);
          extractedByRole[role] = stagedFile;
        }

        if (extractedByRole.length < SherpaArtifactRole.values.length) {
          final missing = SherpaArtifactRole.values
              .where((SherpaArtifactRole role) => !extractedByRole.containsKey(role))
              .map((SherpaArtifactRole role) => role.canonicalFileName)
              .join(', ');
          throw SherpaModelIntegrityException(
            packId: baseSpec.packId,
            fileName: missing,
            expectedSha256: '',
            actualSha256: '',
            reason: 'Archive is missing required Sherpa artifacts: $missing',
          );
        }
      },
    );
  }

  /// Re-computes SHA-256 checksums for an installed pack and revokes active status if corrupt.
  Future<bool> reverifyPack(String packId) async {
    await initialize();
    final existing = _state.installedPacks[packId];
    if (existing == null) return false;

    final dir = Directory(existing.directoryPath);
    if (!await dir.exists()) {
      final updated = Map<String, InstalledSherpaPack>.from(_state.installedPacks)
        ..remove(packId);
      final nextActive =
          _state.activePackId == packId ? null : _state.activePackId;
      _updateState(
        _state.copyWith(
          installedPacks: Map<String, InstalledSherpaPack>.unmodifiable(updated),
          activePackId: nextActive,
          clearActivePackId: nextActive == null,
        ),
      );
      await _persistCurrentState();
      return false;
    }

    final details = await _verifyDirectoryArtifacts(dir, existing.spec);
    final valid = details.every((SherpaFileVerificationResult r) => r.isValid);
    final bytes = await _computeDirectoryBytes(dir);

    final updatedMap = Map<String, InstalledSherpaPack>.from(_state.installedPacks)
      ..[packId] = existing.copyWith(
        actualBytes: bytes,
        lastVerifiedAt: _clock(),
        integrityOk: valid,
        verificationDetails: details,
      );

    var nextActive = _state.activePackId;
    String? errorMsg;
    if (!valid) {
      final bad = details.firstWhere(
        (SherpaFileVerificationResult r) => !r.isValid,
      );
      errorMsg =
          'Checksum mismatch on ${bad.fileName} for ${existing.spec.displayName}. Switched to fallback.';
      if (nextActive == packId) {
        nextActive = _findNextVerifiedPackId(updatedMap, excludePackId: packId);
      }
    }

    _updateState(
      _state.copyWith(
        installedPacks: Map<String, InstalledSherpaPack>.unmodifiable(updatedMap),
        activePackId: nextActive,
        clearActivePackId: nextActive == null,
        lastError: errorMsg,
        clearLastError: errorMsg == null,
      ),
    );
    await _persistCurrentState();
    return valid;
  }

  /// Re-verifies every installed pack on disk and returns `{packId: isValid}`.
  Future<Map<String, bool>> reverifyAll() async {
    await initialize();
    final ids = _state.installedPacks.keys.toList(growable: false);
    final results = <String, bool>{};
    for (final id in ids) {
      results[id] = await reverifyPack(id);
    }
    return results;
  }

  /// Activates an installed verified pack without dropping live voice UI state.
  Future<void> setActivePack(String? packId) async {
    await initialize();
    if (packId == null) {
      _updateState(_state.copyWith(clearActivePackId: true, clearLastError: true));
      await _persistCurrentState();
      return;
    }

    final installed = _state.installedPacks[packId];
    if (installed == null) {
      throw SherpaManifestException('Pack $packId is not installed.');
    }
    final ok = await reverifyPack(packId);
    if (!ok) {
      throw SherpaModelIntegrityException(
        packId: packId,
        fileName: 'encoder.onnx',
        expectedSha256: '',
        actualSha256: '',
        reason: 'Refusing to activate corrupted pack $packId.',
      );
    }

    final nextPref = _state.preference == VoiceEnginePreference.forceOsFallback
        ? VoiceEnginePreference.autoPreferOffline
        : _state.preference;
    _updateState(
      _state.copyWith(
        activePackId: packId,
        preference: nextPref,
        clearLastError: true,
      ),
    );
    await _persistCurrentState();
  }

  /// Switches zero-downtime between bundled/offline Sherpa and OS RecognitionService.
  Future<void> setEnginePreference(VoiceEnginePreference preference) async {
    await initialize();
    var nextActive = _state.activePackId;
    if (preference != VoiceEnginePreference.forceOsFallback &&
        nextActive == null) {
      nextActive = _findNextVerifiedPackId(_state.installedPacks);
    }
    _updateState(
      _state.copyWith(
        preference: preference,
        activePackId: nextActive,
        clearActivePackId: nextActive == null,
        clearLastError: true,
      ),
    );
    await _persistCurrentState();
  }

  /// Deletes an installed pack directory and returns total reclaimed bytes.
  Future<int> deletePack(String packId) async {
    await initialize();
    final existing = _state.installedPacks[packId];
    if (existing == null) return 0;

    final dir = Directory(existing.directoryPath);
    var reclaimed = existing.actualBytes;
    if (await dir.exists()) {
      reclaimed = await _computeDirectoryBytes(dir);
      await dir.delete(recursive: true);
    }

    final updated = Map<String, InstalledSherpaPack>.from(_state.installedPacks)
      ..remove(packId);
    var nextActive = _state.activePackId;
    if (nextActive == packId) {
      nextActive = _findNextVerifiedPackId(updated);
    }

    _updateState(
      _state.copyWith(
        installedPacks: Map<String, InstalledSherpaPack>.unmodifiable(updated),
        activePackId: nextActive,
        clearActivePackId: nextActive == null,
        clearLastError: true,
      ),
    );
    await _persistCurrentState();
    return reclaimed;
  }

  Future<InstalledSherpaPack> _stageVerifyAndCommit({
    required SherpaModelPackSpec spec,
    required SherpaPackSource source,
    required bool activateOnSuccess,
    required Future<void> Function(Directory stagingDir) writeStagedArtifacts,
  }) async {
    final rootDir = await _ensureRootDirectory();
    if (rootDir == null) {
      throw const SherpaManifestException(
        'Application support storage directory unavailable for model install.',
      );
    }

    final stagingRoot = Directory(p.join(rootDir.path, _stagingFolderName));
    if (!await stagingRoot.exists()) {
      await stagingRoot.create(recursive: true);
    }

    final nonce = '${_clock().microsecondsSinceEpoch}_${++_stagingCounter}';
    final stagingDir = Directory(
      p.join(stagingRoot.path, '${spec.packId}_$nonce'),
    );
    await stagingDir.create(recursive: true);

    Directory? backupDir;
    final targetDir = Directory(p.join(rootDir.path, spec.packId));

    try {
      await writeStagedArtifacts(stagingDir);

      _setProgress(
        SherpaInstallProgress(
          packId: spec.packId,
          stage: SherpaInstallStage.verifying,
          totalBytes: spec.totalExpectedBytes,
          message: 'Verifying SHA-256 checksums...',
        ),
      );

      final verification = await _verifyDirectoryArtifacts(stagingDir, spec);
      for (final item in verification) {
        if (!item.exists) {
          throw SherpaModelIntegrityException(
            packId: spec.packId,
            fileName: item.fileName,
            expectedSha256: item.expectedSha256,
            actualSha256: '',
            reason: 'Missing staged artifact ${item.fileName}.',
          );
        }
        if (!item.byteCountMatches) {
          throw SherpaModelIntegrityException(
            packId: spec.packId,
            fileName: item.fileName,
            expectedSha256: item.expectedSha256,
            actualSha256: item.actualSha256,
            reason:
                'Byte size mismatch for ${item.fileName}: expected ${item.expectedBytes}, got ${item.actualBytes}.',
          );
        }
        if (!item.digestMatches) {
          throw SherpaModelIntegrityException(
            packId: spec.packId,
            fileName: item.fileName,
            expectedSha256: item.expectedSha256,
            actualSha256: item.actualSha256,
            reason: 'SHA-256 checksum mismatch on ${item.fileName}.',
          );
        }
      }

      // Persist manifest alongside verified binaries before atomic folder swap.
      final manifestFile = File(p.join(stagingDir.path, _installedMetaFileName));
      await manifestFile.writeAsString(
        spec.toCanonicalJsonString(),
        flush: true,
      );

      _setProgress(
        SherpaInstallProgress(
          packId: spec.packId,
          stage: SherpaInstallStage.committing,
          bytesProcessed: spec.totalExpectedBytes,
          totalBytes: spec.totalExpectedBytes,
          message: 'Activating verified ${spec.displayName}...',
        ),
      );

      if (await targetDir.exists()) {
        backupDir = Directory(
          p.join(stagingRoot.path, '${spec.packId}_backup_$nonce'),
        );
        await targetDir.rename(backupDir.path);
      }

      try {
        await stagingDir.rename(targetDir.path);
      } catch (renameErr) {
        if (backupDir != null && await backupDir.exists() && !await targetDir.exists()) {
          await backupDir.rename(targetDir.path);
        }
        rethrow;
      }

      if (backupDir != null && await backupDir.exists()) {
        await backupDir.delete(recursive: true);
      }

      final actualBytes = await _computeDirectoryBytes(targetDir);
      final installedPack = InstalledSherpaPack(
        spec: spec,
        directoryPath: targetDir.path,
        actualBytes: actualBytes,
        lastVerifiedAt: _clock(),
        integrityOk: true,
        source: source,
        verificationDetails: verification,
      );

      final updatedPacks = Map<String, InstalledSherpaPack>.from(
        _state.installedPacks,
      )..[spec.packId] = installedPack;

      final shouldActivate = activateOnSuccess || _state.activePackId == null;
      _updateState(
        _state.copyWith(
          installedPacks: Map<String, InstalledSherpaPack>.unmodifiable(
            updatedPacks,
          ),
          activePackId: shouldActivate ? spec.packId : _state.activePackId,
          progress: const SherpaInstallProgress(),
          clearLastError: true,
        ),
      );
      await _persistCurrentState();
      return installedPack;
    } catch (error) {
      _recordFailure(error.toString());
      rethrow;
    } finally {
      if (await stagingDir.exists()) {
        try {
          await stagingDir.delete(recursive: true);
        } catch (_) {}
      }
      if (backupDir != null && await backupDir.exists() && await targetDir.exists()) {
        try {
          await backupDir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  Archive _decodeArchive(Uint8List bytes, String fileNameHint) {
    // Detect container format by magic header first so SAF caches or remote
    // URLs without file extensions still decode reliably.
    if (bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        (bytes[2] == 0x03 || bytes[2] == 0x05 || bytes[2] == 0x07)) {
      return ZipDecoder().decodeBytes(bytes);
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0x42 &&
        bytes[1] == 0x5A &&
        bytes[2] == 0x68) {
      final decompressed = BZip2Decoder().decodeBytes(bytes);
      return TarDecoder().decodeBytes(decompressed);
    }
    if (bytes.length >= 2 && bytes[0] == 0x1F && bytes[1] == 0x8B) {
      final decompressed = GZipDecoder().decodeBytes(bytes);
      return TarDecoder().decodeBytes(decompressed);
    }

    final lower = fileNameHint.toLowerCase();
    if (lower.endsWith('.tar.bz2') ||
        lower.endsWith('.tbz2') ||
        lower.endsWith('.bz2')) {
      final decompressed = BZip2Decoder().decodeBytes(bytes);
      return TarDecoder().decodeBytes(decompressed);
    }
    if (lower.endsWith('.tar.gz') ||
        lower.endsWith('.tgz') ||
        lower.endsWith('.gz')) {
      final decompressed = GZipDecoder().decodeBytes(bytes);
      return TarDecoder().decodeBytes(decompressed);
    }
    if (lower.endsWith('.tar')) {
      return TarDecoder().decodeBytes(bytes);
    }
    return ZipDecoder().decodeBytes(bytes);
  }

  Future<List<SherpaFileVerificationResult>> _verifyDirectoryArtifacts(
    Directory dir,
    SherpaModelPackSpec spec,
  ) async {
    final results = <SherpaFileVerificationResult>[];
    for (final role in SherpaArtifactRole.values) {
      final artifactSpec = spec.artifactFor(role)!;
      final file = File(p.join(dir.path, role.canonicalFileName));
      final stat = await file.stat();
      if (stat.type == FileSystemEntityType.notFound) {
        results.add(
          SherpaFileVerificationResult(
            role: role,
            fileName: role.canonicalFileName,
            exists: false,
            actualBytes: 0,
            expectedBytes: artifactSpec.expectedBytes,
            actualSha256: '',
            expectedSha256: artifactSpec.normalizedSha256,
            digestMatches: false,
            byteCountMatches: false,
          ),
        );
        continue;
      }

      final actualDigest = await _sha256FileHex(file, knownLength: stat.size);
      final expectedDigest = artifactSpec.normalizedSha256;
      results.add(
        SherpaFileVerificationResult(
          role: role,
          fileName: role.canonicalFileName,
          exists: true,
          actualBytes: stat.size,
          expectedBytes: artifactSpec.expectedBytes,
          actualSha256: actualDigest,
          expectedSha256: expectedDigest,
          digestMatches: actualDigest == expectedDigest,
          byteCountMatches: stat.size == artifactSpec.expectedBytes,
        ),
      );
    }
    return results;
  }

  Future<String> _sha256FileHex(File file, {int? knownLength}) async {
    final length = knownLength ?? await file.length();
    if (length <= 16 * 1024 * 1024) {
      final bytes = await file.readAsBytes();
      final digest = await _sha256.hash(bytes);
      return _bytesToHex(digest.bytes);
    }
    final sink = _sha256.newHashSink();
    await for (final chunk in file.openRead()) {
      sink.add(chunk);
    }
    sink.close();
    final digest = await sink.hash();
    return _bytesToHex(digest.bytes);
  }

  static String _bytesToHex(List<int> bytes) {
    final buffer = StringBuffer();
    for (final byte in bytes) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  Future<Directory?> _ensureRootDirectory() async {
    if (_resolvedRootDir != null) {
      if (!await _resolvedRootDir!.exists()) {
        await _resolvedRootDir!.create(recursive: true);
      }
      return _resolvedRootDir;
    }

    try {
      final resolver = rootDirectoryResolver;
      final dir = resolver != null
          ? await resolver()
          : Directory(
              p.join(
                (await getApplicationSupportDirectory()).path,
                'sherpa_models',
              ),
            );
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _resolvedRootDir = dir;
      return dir;
    } on MissingPluginException {
      // Widget tests without path_provider mocks stay safely in fallback mode.
      return null;
    }
  }

  Future<void> _cleanupStagingDirectory(Directory rootDir) async {
    final stagingDir = Directory(p.join(rootDir.path, _stagingFolderName));
    if (await stagingDir.exists()) {
      try {
        await stagingDir.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<int> _computeDirectoryBytes(Directory dir) async {
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        final stat = await entity.stat();
        total += stat.size;
      }
    }
    return total;
  }

  SherpaModelPackSpec? _findCatalogSpec(String packId) {
    for (final spec in _state.catalog) {
      if (spec.packId == packId) return spec;
    }
    return _state.installedPacks[packId]?.spec;
  }

  String? _findNextVerifiedPackId(
    Map<String, InstalledSherpaPack> packs, {
    String? excludePackId,
  }) {
    for (final entry in packs.entries) {
      if (entry.key != excludePackId && entry.value.integrityOk) {
        return entry.key;
      }
    }
    return null;
  }

  Future<SherpaModelPackSpec?> _resolveInstalledSpec({
    required Directory packDir,
    required String packId,
    required Map<String, SherpaModelPackSpec> persistedSpecs,
  }) async {
    final catalogSpec = _findCatalogSpec(packId);
    if (catalogSpec != null) return catalogSpec;
    final persistedSpec = persistedSpecs[packId];
    if (persistedSpec != null) return persistedSpec;

    final metaFile = File(p.join(packDir.path, _installedMetaFileName));
    if (await metaFile.exists()) {
      try {
        return SherpaModelPackSpec.fromJsonString(await metaFile.readAsString());
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  Future<_PersistedManagerState> _readPersistedState(Directory rootDir) async {
    final stateFile = File(p.join(rootDir.path, _stateFileName));
    if (!await stateFile.exists()) {
      return const _PersistedManagerState();
    }
    try {
      final decoded = jsonDecode(await stateFile.readAsString());
      if (decoded is! Map<String, dynamic>) {
        return const _PersistedManagerState();
      }
      final specs = <String, SherpaModelPackSpec>{};
      final rawSpecs = decoded['specs'];
      if (rawSpecs is Map<String, dynamic>) {
        for (final entry in rawSpecs.entries) {
          if (entry.value is Map<String, dynamic>) {
            try {
              specs[entry.key] = SherpaModelPackSpec.fromJson(
                entry.value as Map<String, dynamic>,
              );
            } catch (_) {}
          }
        }
      }
      final sources = <String, SherpaPackSource>{};
      final rawSources = decoded['sources'];
      if (rawSources is Map<String, dynamic>) {
        for (final entry in rawSources.entries) {
          sources[entry.key] = SherpaPackSource.fromName(entry.value as String?);
        }
      }
      return _PersistedManagerState(
        activePackId: decoded['activePackId'] as String?,
        preference: VoiceEnginePreference.fromName(
          decoded['preference'] as String?,
        ),
        specs: specs,
        sources: sources,
      );
    } catch (_) {
      return const _PersistedManagerState();
    }
  }

  Future<void> _persistCurrentState() {
    _persistChain = _persistChain.then((_) async {
      final rootDir = await _ensureRootDirectory();
      if (rootDir == null) return;

      final stateFile = File(p.join(rootDir.path, _stateFileName));
      final payload = <String, dynamic>{
        'activePackId': _state.activePackId,
        'preference': _state.preference.name,
        'sources': <String, String>{
          for (final entry in _state.installedPacks.entries)
            entry.key: entry.value.source.name,
        },
        'specs': <String, dynamic>{
          for (final entry in _state.installedPacks.entries)
            entry.key: entry.value.spec.toJson(),
        },
      };
      await stateFile.writeAsString(jsonEncode(payload), flush: true);
    });
    return _persistChain;
  }

  void _setProgress(SherpaInstallProgress progress) {
    _updateState(_state.copyWith(progress: progress, clearLastError: true));
  }

  void _recordFailure(String message) {
    _updateState(
      _state.copyWith(
        progress: SherpaInstallProgress(
          packId: _state.progress.packId,
          stage: SherpaInstallStage.failed,
          message: message,
        ),
        lastError: message,
      ),
    );
  }

  void _updateState(SherpaModelManagerState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _PersistedManagerState {
  const _PersistedManagerState({
    this.activePackId,
    this.preference = VoiceEnginePreference.autoPreferOffline,
    this.specs = const <String, SherpaModelPackSpec>{},
    this.sources = const <String, SherpaPackSource>{},
  });

  final String? activePackId;
  final VoiceEnginePreference preference;
  final Map<String, SherpaModelPackSpec> specs;
  final Map<String, SherpaPackSource> sources;
}
