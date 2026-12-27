// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart' hide Sha256;
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;

/// Individual artifact checksum record inside an [ArtifactManifest] (`Phase 147`).
class ArtifactChecksumEntry {
  const ArtifactChecksumEntry({
    required this.filename,
    required this.abi,
    required this.byteLength,
    required this.sha256,
  });

  factory ArtifactChecksumEntry.fromJson(Map<String, Object?> json) {
    return ArtifactChecksumEntry(
      filename: json['filename'] as String,
      abi: json['abi'] as String,
      byteLength: (json['byteLength'] as num).toInt(),
      sha256: json['sha256'] as String,
    );
  }

  final String filename;
  final String abi;
  final int byteLength;
  final String sha256;

  Map<String, Object?> toJson() => <String, Object?>{
        'filename': filename,
        'abi': abi,
        'byteLength': byteLength,
        'sha256': sha256,
      };
}

/// Canonical deterministic release artifact manifest (`artifact_manifest.json`).
class ArtifactManifest {
  ArtifactManifest({
    required this.appName,
    required this.appVersion,
    required this.sourceDateEpoch,
    required List<ArtifactChecksumEntry> artifacts,
  }) : artifacts = List<ArtifactChecksumEntry>.unmodifiable(
          List<ArtifactChecksumEntry>.of(artifacts)
            ..sort((a, b) => a.filename.compareTo(b.filename)),
        );

  factory ArtifactManifest.fromJson(Map<String, Object?> json) {
    final rawList = (json['artifacts'] as List<Object?>? ?? const <Object?>[])
        .cast<Map<String, Object?>>();
    return ArtifactManifest(
      appName: json['appName'] as String,
      appVersion: json['appVersion'] as String,
      sourceDateEpoch: (json['sourceDateEpoch'] as num).toInt(),
      artifacts: rawList.map(ArtifactChecksumEntry.fromJson).toList(),
    );
  }

  final String appName;
  final String appVersion;
  final int sourceDateEpoch;
  final List<ArtifactChecksumEntry> artifacts;

  Map<String, Object?> toJson() => <String, Object?>{
        'schemaVersion': 1,
        'appName': appName,
        'appVersion': appVersion,
        'sourceDateEpoch': sourceDateEpoch,
        'artifactCount': artifacts.length,
        'artifacts': artifacts.map((a) => a.toJson()).toList(growable: false),
      };

  String toCanonicalJson() =>
      const JsonEncoder.withIndent('  ').convert(toJson());

  /// Formats standard POSIX `sha256sum`-compatible lines sorted by filename.
  String toSha256SumsText() {
    final buf = StringBuffer();
    for (final a in artifacts) {
      buf.writeln('${a.sha256}  ${a.filename}');
    }
    return buf.toString();
  }
}

/// Result of verifying a build directory against an expected [ArtifactManifest].
class ManifestVerificationResult {
  const ManifestVerificationResult({
    required this.isValid,
    this.mismatches = const <String>[],
    this.missingFiles = const <String>[],
    this.unexpectedFiles = const <String>[],
  });

  final bool isValid;
  final List<String> mismatches;
  final List<String> missingFiles;
  final List<String> unexpectedFiles;
}

/// Detailed comparison between two independent builds (`buildA` vs `buildB`) (`Phase 147`).
class BuildComparisonReport {
  const BuildComparisonReport({
    required this.isReproducible,
    required this.checkedFiles,
    this.divergentEntries = const <String>[],
    this.missingInB = const <String>[],
    this.extraInB = const <String>[],
  });

  final bool isReproducible;
  final int checkedFiles;
  final List<String> divergentEntries;
  final List<String> missingInB;
  final List<String> extraInB;
}

/// Locked dependency metadata parsed deterministically from `pubspec.lock`.
class LockedPackageInfo {
  const LockedPackageInfo({
    required this.name,
    required this.version,
    required this.source,
    required this.dependencyKind,
    this.sha256,
  });

  final String name;
  final String version;
  final String source;
  final String dependencyKind;
  final String? sha256;

  String get purl => 'pkg:pub/$name@$version';
}

/// Repository & build-system configuration audit summary (`Phase 147`).
class ReproducibleConfigAuditReport {
  const ReproducibleConfigAuditReport({
    required this.isCompliant,
    required this.checksPassed,
    this.violations = const <String>[],
  });

  final bool isCompliant;
  final List<String> checksPassed;
  final List<String> violations;
}

/// Core verification engine for reproducible split-ABI builds, SHA-256
/// manifests, and CycloneDX 1.5 SBOM generation (`Phase 147`).
abstract final class ReproducibleBuildVerifier {
  static final Sha256 _sha256 = Sha256();

  /// Computes lowercase hex SHA-256 digest of [bytes].
  static Future<String> sha256Hex(List<int> bytes) async {
    final digest = await _sha256.hash(bytes);
    final buf = StringBuffer();
    for (final b in digest.bytes) {
      buf.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }

  /// Resolves ABI identifier from a Flutter split-ABI filename.
  static String resolveAbiFromFilename(String filename) {
    final lower = filename.toLowerCase();
    for (final abi in const <String>[
      'armeabi-v7a',
      'arm64-v8a',
      'x86_64',
      'x86',
    ]) {
      if (lower.contains(abi)) return abi;
    }
    return 'universal';
  }

  /// Parses `name` and `version` from `pubspec.yaml`.
  static ({String name, String version}) parsePubspecMetadata(
    String pubspecContent,
  ) {
    String? name;
    String? version;
    for (final rawLine in pubspecContent.split('\n')) {
      final line = rawLine.trimRight();
      if (line.startsWith(' ') || line.startsWith('\t') || line.startsWith('#')) {
        continue;
      }
      if (line.startsWith('name:')) {
        name = line.substring(5).trim().replaceAll('"', '').replaceAll("'", '');
      } else if (line.startsWith('version:')) {
        version =
            line.substring(8).trim().replaceAll('"', '').replaceAll("'", '');
      }
    }
    return (
      name: (name == null || name.isEmpty) ? 'billbench' : name,
      version: (version == null || version.isEmpty) ? '0.0.0' : version,
    );
  }

  /// Audits repository configuration for deterministic release builds.
  static Future<ReproducibleConfigAuditReport> auditWorkspaceConfig({
    String rootPath = '.',
  }) async {
    final passed = <String>[];
    final violations = <String>[];

    final gradleFile = File(p.join(rootPath, 'android/app/build.gradle.kts'));
    if (!gradleFile.existsSync()) {
      violations.add('Missing android/app/build.gradle.kts.');
    } else {
      final gradle = await gradleFile.readAsString();
      if (!gradle.contains('isMinifyEnabled = true')) {
        violations.add('android/app/build.gradle.kts missing isMinifyEnabled = true.');
      } else {
        passed.add('R8 minify enabled');
      }
      if (!gradle.contains('isShrinkResources = true')) {
        violations.add(
          'android/app/build.gradle.kts missing isShrinkResources = true.',
        );
      } else {
        passed.add('Resource shrinking enabled');
      }
      if (!gradle.contains('isPreserveFileTimestamps = false') ||
          !gradle.contains('isReproducibleFileOrder = true')) {
        violations.add(
          'android/app/build.gradle.kts missing AbstractArchiveTask deterministic timestamp/order settings.',
        );
      } else {
        passed.add('Gradle deterministic archive flags configured');
      }
    }

    final pubspecFile = File(p.join(rootPath, 'pubspec.yaml'));
    final lockFile = File(p.join(rootPath, 'pubspec.lock'));
    if (!pubspecFile.existsSync()) {
      violations.add('Missing pubspec.yaml.');
    } else {
      final pubspecText = await pubspecFile.readAsString();
      final lines = pubspecText.split('\n');
      for (var idx = 0; idx < lines.length; idx++) {
        final line = lines[idx].trim();
        if (line.isEmpty || line.startsWith('#')) continue;
        if (RegExp(r':\s*any\b').hasMatch(line)) {
          violations.add(
            'pubspec.yaml line ${idx + 1} uses unpinned `any` version constraint.',
          );
        }
        if (RegExp(r'^\s*git\s*:').hasMatch(line)) {
          violations.add(
            'pubspec.yaml line ${idx + 1} uses mutable git dependency.',
          );
        }
      }
      passed.add('pubspec.yaml constraints deterministic');
    }

    if (!lockFile.existsSync()) {
      violations.add('Missing pubspec.lock.');
    } else {
      final locked = parsePubspecLock(await lockFile.readAsString());
      if (locked.isEmpty) {
        violations.add('pubspec.lock parsed 0 packages.');
      } else {
        passed.add('pubspec.lock pins ${locked.length} packages');
      }
    }

    final licenseFile = File(p.join(rootPath, 'LICENSE'));
    if (!licenseFile.existsSync()) {
      violations.add('Missing root LICENSE file.');
    } else {
      passed.add('Root LICENSE present');
    }

    return ReproducibleConfigAuditReport(
      isCompliant: violations.isEmpty,
      checksPassed: List<String>.unmodifiable(passed),
      violations: List<String>.unmodifiable(violations),
    );
  }

  /// Generates an [ArtifactManifest] for all matching binary artifacts inside [dir].
  static Future<ArtifactManifest> buildManifest({
    required Directory dir,
    required String appName,
    required String appVersion,
    required int sourceDateEpoch,
    List<String> extensions = const <String>['.apk', '.aab'],
  }) async {
    if (!dir.existsSync()) {
      throw FileSystemException('Artifact directory does not exist.', dir.path);
    }

    final files = dir
        .listSync(recursive: false)
        .whereType<File>()
        .where((File f) {
          final lower = f.path.toLowerCase();
          return extensions.any(lower.endsWith);
        })
        .toList()
      ..sort((File a, File b) => p.basename(a.path).compareTo(p.basename(b.path)));

    if (files.isEmpty) {
      throw StateError('No artifacts matching $extensions found in ${dir.path}');
    }

    final entries = <ArtifactChecksumEntry>[];
    for (final file in files) {
      final bytes = await file.readAsBytes();
      final digest = await sha256Hex(bytes);
      final name = p.basename(file.path);
      entries.add(
        ArtifactChecksumEntry(
          filename: name,
          abi: resolveAbiFromFilename(name),
          byteLength: bytes.length,
          sha256: digest,
        ),
      );
    }

    return ArtifactManifest(
      appName: appName,
      appVersion: appVersion,
      sourceDateEpoch: sourceDateEpoch,
      artifacts: entries,
    );
  }

  /// Re-hashes files inside [dir] and compares against [manifest].
  static Future<ManifestVerificationResult> verifyManifest({
    required Directory dir,
    required ArtifactManifest manifest,
    List<String> extensions = const <String>['.apk', '.aab'],
  }) async {
    if (!dir.existsSync()) {
      return ManifestVerificationResult(
        isValid: false,
        missingFiles: manifest.artifacts.map((a) => a.filename).toList(),
      );
    }

    final actualFiles = <String, File>{};
    for (final entity in dir.listSync(recursive: false).whereType<File>()) {
      final lower = entity.path.toLowerCase();
      if (extensions.any(lower.endsWith)) {
        actualFiles[p.basename(entity.path)] = entity;
      }
    }

    final mismatches = <String>[];
    final missing = <String>[];
    final expectedNames = <String>{};

    for (final expected in manifest.artifacts) {
      expectedNames.add(expected.filename);
      final file = actualFiles[expected.filename];
      if (file == null) {
        missing.add(expected.filename);
        continue;
      }
      final bytes = await file.readAsBytes();
      final actualSha = await sha256Hex(bytes);
      if (bytes.length != expected.byteLength || actualSha != expected.sha256) {
        mismatches.add(
          '${expected.filename}: expected ${expected.sha256} (${expected.byteLength}B), '
          'got $actualSha (${bytes.length}B)',
        );
      }
    }

    final unexpected = actualFiles.keys
        .where((name) => !expectedNames.contains(name))
        .toList()
      ..sort();

    return ManifestVerificationResult(
      isValid: mismatches.isEmpty && missing.isEmpty && unexpected.isEmpty,
      mismatches: List<String>.unmodifiable(mismatches),
      missingFiles: List<String>.unmodifiable(missing),
      unexpectedFiles: List<String>.unmodifiable(unexpected),
    );
  }

  /// Compares two independent build directories (`dirA` vs `dirB`).
  ///
  /// When [normalizedZip] is `false`, requires exact byte-for-byte SHA-256 parity.
  /// When [normalizedZip] is `true`, decompresses each `.apk`/`.zip` archive and
  /// checks SHA-256 equality of every packaged entry payload (ignoring ZIP
  /// timestamps and optional APK v1 `META-INF/*.SF`/`RSA`/`DSA` signing blocks).
  static Future<BuildComparisonReport> compareBuildDirectories({
    required Directory dirA,
    required Directory dirB,
    bool normalizedZip = false,
    bool ignoreApkSignatureMetaInf = true,
  }) async {
    Map<String, File> listApks(Directory d) {
      final out = <String, File>{};
      if (!d.existsSync()) return out;
      for (final f in d.listSync().whereType<File>()) {
        final lower = f.path.toLowerCase();
        if (lower.endsWith('.apk') || lower.endsWith('.aab')) {
          out[p.basename(f.path)] = f;
        }
      }
      return out;
    }

    final mapA = listApks(dirA);
    final mapB = listApks(dirB);
    final sortedNames = mapA.keys.toList()..sort();

    final missingInB = sortedNames.where((k) => !mapB.containsKey(k)).toList();
    final extraInB = (mapB.keys.where((k) => !mapA.containsKey(k)).toList())
      ..sort();
    final divergent = <String>[];
    var checked = 0;

    for (final name in sortedNames) {
      final fileB = mapB[name];
      if (fileB == null) continue;
      checked += 1;

      final bytesA = await mapA[name]!.readAsBytes();
      final bytesB = await fileB.readAsBytes();
      final shaA = await sha256Hex(bytesA);
      final shaB = await sha256Hex(bytesB);

      if (shaA == shaB) continue;

      if (!normalizedZip) {
        divergent.add('$name: SHA-256 mismatch ($shaA != $shaB)');
        continue;
      }

      // Perform normalized entry-by-entry archive comparison.
      final zipDiffs = await _compareZipPayloads(
        filename: name,
        bytesA: bytesA,
        bytesB: bytesB,
        ignoreSignatureMetaInf: ignoreApkSignatureMetaInf,
      );
      divergent.addAll(zipDiffs);
    }

    return BuildComparisonReport(
      isReproducible:
          checked > 0 &&
          missingInB.isEmpty &&
          extraInB.isEmpty &&
          divergent.isEmpty,
      checkedFiles: checked,
      divergentEntries: List<String>.unmodifiable(divergent),
      missingInB: List<String>.unmodifiable(missingInB),
      extraInB: List<String>.unmodifiable(extraInB),
    );
  }

  static Future<List<String>> _compareZipPayloads({
    required String filename,
    required List<int> bytesA,
    required List<int> bytesB,
    required bool ignoreSignatureMetaInf,
  }) async {
    final archA = ZipDecoder().decodeBytes(bytesA);
    final archB = ZipDecoder().decodeBytes(bytesB);

    bool isIgnored(String entryName) {
      if (!ignoreSignatureMetaInf) return false;
      final upper = entryName.toUpperCase();
      return upper.startsWith('META-INF/') &&
          (upper.endsWith('.SF') ||
              upper.endsWith('.RSA') ||
              upper.endsWith('.DSA') ||
              upper.endsWith('.EC') ||
              upper == 'META-INF/MANIFEST.MF');
    }

    final mapA = <String, ArchiveFile>{
      for (final f in archA.files)
        if (f.isFile && !isIgnored(f.name)) f.name: f,
    };
    final mapB = <String, ArchiveFile>{
      for (final f in archB.files)
        if (f.isFile && !isIgnored(f.name)) f.name: f,
    };

    final diffs = <String>[];
    final allNames = <String>{...mapA.keys, ...mapB.keys}.toList()..sort();
    for (final entry in allNames) {
      final fA = mapA[entry];
      final fB = mapB[entry];
      if (fA == null) {
        diffs.add('$filename::$entry missing in build A');
        continue;
      }
      if (fB == null) {
        diffs.add('$filename::$entry missing in build B');
        continue;
      }
      final hA = await sha256Hex(fA.content as List<int>);
      final hB = await sha256Hex(fB.content as List<int>);
      if (hA != hB) {
        diffs.add('$filename::$entry payload differs ($hA != $hB)');
      }
    }
    return diffs;
  }

  /// Parses `pubspec.lock` deterministically, sorted ascending by package name.
  static List<LockedPackageInfo> parsePubspecLock(String lockContent) {
    final lines = lockContent.split('\n');
    final packages = <LockedPackageInfo>[];
    var inPackages = false;

    String? currentName;
    String? currentDepKind;
    String? currentSource;
    String? currentVersion;
    String? currentSha;

    void flushCurrent() {
      if (currentName != null &&
          currentVersion != null &&
          currentSource != null) {
        packages.add(
          LockedPackageInfo(
            name: currentName!,
            version: currentVersion!,
            source: currentSource!,
            dependencyKind: currentDepKind ?? 'transitive',
            sha256: currentSha,
          ),
        );
      }
      currentName = null;
      currentDepKind = null;
      currentSource = null;
      currentVersion = null;
      currentSha = null;
    }

    String unquote(String raw) {
      final t = raw.trim();
      if (t.length >= 2 &&
          ((t.startsWith('"') && t.endsWith('"')) ||
              (t.startsWith("'") && t.endsWith("'")))) {
        return t.substring(1, t.length - 1);
      }
      return t;
    }

    for (final rawLine in lines) {
      final line = rawLine.replaceAll('\r', '');
      if (!inPackages) {
        if (line.trim() == 'packages:') {
          inPackages = true;
        }
        continue;
      }
      if (line.isNotEmpty && !line.startsWith(' ')) {
        break;
      }
      // 2-space indent denotes a package key (`  drift:`).
      final pkgHeader = RegExp(r'^  ([a-zA-Z0-9_]+):\s*$').firstMatch(line);
      if (pkgHeader != null) {
        flushCurrent();
        currentName = pkgHeader.group(1);
        continue;
      }
      if (currentName == null) continue;
      final trimmed = line.trim();
      if (trimmed.startsWith('dependency:')) {
        currentDepKind = unquote(trimmed.substring('dependency:'.length));
      } else if (trimmed.startsWith('source:')) {
        currentSource = unquote(trimmed.substring('source:'.length));
      } else if (trimmed.startsWith('version:')) {
        currentVersion = unquote(trimmed.substring('version:'.length));
      } else if (trimmed.startsWith('sha256:')) {
        currentSha = unquote(trimmed.substring('sha256:'.length));
      }
    }
    flushCurrent();

    packages.sort((a, b) => a.name.compareTo(b.name));
    return List<LockedPackageInfo>.unmodifiable(packages);
  }

  /// Emits a deterministic CycloneDX 1.5 JSON SBOM string from `pubspec.yaml`
  /// and `pubspec.lock` contents (zero wall-clock nondeterminism).
  static Future<String> generateCycloneDxSbom({
    required String pubspecContent,
    required String pubspecLockContent,
    int sourceDateEpoch = 0,
  }) async {
    final meta = parsePubspecMetadata(pubspecContent);
    final packages = parsePubspecLock(pubspecLockContent);
    final lockSha = await sha256Hex(utf8.encode(pubspecLockContent));

    final timestampIso = DateTime.fromMillisecondsSinceEpoch(
      sourceDateEpoch * 1000,
      isUtc: true,
    ).toIso8601String();

    final serialUuid =
        'urn:uuid:${lockSha.substring(0, 8)}-${lockSha.substring(8, 12)}-'
        '4${lockSha.substring(13, 16)}-8${lockSha.substring(17, 20)}-'
        '${lockSha.substring(20, 32)}';

    final bom = <String, Object?>{
      r'$schema': 'http://cyclonedx.org/schema/bom-1.5.schema.json',
      'bomFormat': 'CycloneDX',
      'specVersion': '1.5',
      'serialNumber': serialUuid,
      'version': 1,
      'metadata': <String, Object?>{
        'timestamp': timestampIso,
        'tools': <Map<String, Object?>>[
          <String, Object?>{
            'vendor': 'BillBench',
            'name': 'reproducible_build_check',
            'version': '1.0.0',
          },
        ],
        'component': <String, Object?>{
          'type': 'application',
          'name': meta.name,
          'version': meta.version,
          'purl': 'pkg:pub/${meta.name}@${meta.version}',
          'licenses': <Map<String, Object?>>[
            <String, Object?>{
              'license': <String, Object?>{'id': 'AGPL-3.0-or-later'},
            },
          ],
          'hashes': <Map<String, Object?>>[
            <String, Object?>{'alg': 'SHA-256', 'content': lockSha},
          ],
        },
      },
      'components': packages.map((LockedPackageInfo pkg) {
        return <String, Object?>{
          'type': 'library',
          'name': pkg.name,
          'version': pkg.version,
          'scope': pkg.dependencyKind.contains('dev') ? 'optional' : 'required',
          'purl': pkg.purl,
          if (pkg.sha256 != null && pkg.sha256!.length == 64)
            'hashes': <Map<String, Object?>>[
              <String, Object?>{'alg': 'SHA-256', 'content': pkg.sha256},
            ],
          'properties': <Map<String, Object?>>[
            <String, Object?>{'name': 'pub:source', 'value': pkg.source},
            <String, Object?>{
              'name': 'pub:dependencyKind',
              'value': pkg.dependencyKind,
            },
          ],
        };
      }).toList(growable: false),
    };

    return const JsonEncoder.withIndent('  ').convert(bom);
  }

  /// Validates required CycloneDX 1.5 SBOM structure and PURL invariants.
  static List<String> validateCycloneDxSbom(String rawJson) {
    final errors = <String>[];
    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on FormatException catch (e) {
      return <String>['Invalid JSON: ${e.message}'];
    }
    if (decoded is! Map<String, Object?>) {
      return <String>['Top-level SBOM must be a JSON object.'];
    }
    if (decoded['bomFormat'] != 'CycloneDX') {
      errors.add('bomFormat must equal CycloneDX.');
    }
    if (decoded['specVersion'] != '1.5') {
      errors.add('specVersion must equal 1.5.');
    }
    final serial = decoded['serialNumber'] as String?;
    if (serial == null || !serial.startsWith('urn:uuid:')) {
      errors.add('Missing valid urn:uuid serialNumber.');
    }
    final meta = decoded['metadata'];
    if (meta is! Map<String, Object?> || meta['component'] == null) {
      errors.add('metadata.component is required.');
    }
    final comps = decoded['components'];
    if (comps is! List<Object?> || comps.isEmpty) {
      errors.add('components array must be non-empty.');
    } else {
      for (var i = 0; i < comps.length; i++) {
        final item = comps[i];
        if (item is! Map<String, Object?>) {
          errors.add('Component #$i is not an object.');
          continue;
        }
        final name = item['name'] as String?;
        final ver = item['version'] as String?;
        final purl = item['purl'] as String?;
        if (name == null || name.isEmpty || ver == null || ver.isEmpty) {
          errors.add('Component #$i missing name or version.');
        }
        if (purl == null || !purl.startsWith('pkg:pub/')) {
          errors.add('Component #$i ($name) missing pkg:pub PURL.');
        }
      }
    }
    return List<String>.unmodifiable(errors);
  }
}

/// CLI entrypoint (`dart run tool/reproducible_build_check.dart --help`).
Future<void> main(List<String> args) async {
  var verifyConfig = false;
  var generateManifest = false;
  var verifyManifest = false;
  var compareBuilds = false;
  var generateSbom = false;
  var normalizedZip = false;

  var dirPath = 'build/app/outputs/flutter-apk';
  var dirAPath = '';
  var dirBPath = '';
  var manifestOutPath = 'build/app/outputs/flutter-apk/artifact_manifest.json';
  var shaSumsOutPath = 'build/app/outputs/flutter-apk/SHA256SUMS.txt';
  var manifestInPath = '';
  var sbomOutPath = 'build/sbom.cdx.json';
  var sourceDateEpoch =
      int.tryParse(Platform.environment['SOURCE_DATE_EPOCH'] ?? '') ?? 0;

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--verify-config') {
      verifyConfig = true;
    } else if (arg == '--manifest') {
      generateManifest = true;
    } else if (arg == '--verify-manifest' && i + 1 < args.length) {
      verifyManifest = true;
      manifestInPath = args[++i];
    } else if (arg == '--compare') {
      compareBuilds = true;
    } else if (arg == '--normalized-zip') {
      normalizedZip = true;
    } else if (arg == '--sbom') {
      generateSbom = true;
    } else if (arg == '--dir' && i + 1 < args.length) {
      dirPath = args[++i];
    } else if (arg == '--dir-a' && i + 1 < args.length) {
      dirAPath = args[++i];
    } else if (arg == '--dir-b' && i + 1 < args.length) {
      dirBPath = args[++i];
    } else if (arg == '--sbom-out' && i + 1 < args.length) {
      sbomOutPath = args[++i];
    } else if (arg == '--out' && i + 1 < args.length) {
      final outVal = args[++i];
      if (generateSbom || outVal.toLowerCase().contains('sbom')) {
        sbomOutPath = outVal;
      } else {
        manifestOutPath = outVal;
      }
    } else if (arg == '--sums-out' && i + 1 < args.length) {
      shaSumsOutPath = args[++i];
    } else if (arg == '--epoch' && i + 1 < args.length) {
      sourceDateEpoch = int.tryParse(args[++i]) ?? sourceDateEpoch;
    } else if (arg == '--help' || arg == '-h') {
      stdout.writeln(
        'Usage: dart run tool/reproducible_build_check.dart '
        '[--verify-config] [--manifest --dir <d> --out <manifest.json> --sums-out <SHA256SUMS.txt>] '
        '[--verify-manifest <manifest.json> --dir <d>] '
        '[--compare --dir-a <d1> --dir-b <d2> [--normalized-zip]] '
        '[--sbom --out <sbom.cdx.json>] [--epoch <unix_sec>]',
      );
      return;
    }
  }

  if (!verifyConfig &&
      !generateManifest &&
      !verifyManifest &&
      !compareBuilds &&
      !generateSbom) {
    verifyConfig = true;
  }

  if (verifyConfig) {
    final audit = await ReproducibleBuildVerifier.auditWorkspaceConfig();
    for (final c in audit.checksPassed) {
      stdout.writeln('[OK] $c');
    }
    if (!audit.isCompliant) {
      for (final v in audit.violations) {
        stderr.writeln('[FAIL] $v');
      }
      exit(1);
    }
  }

  if (generateSbom) {
    final pubspec = await File('pubspec.yaml').readAsString();
    final lock = await File('pubspec.lock').readAsString();
    final sbomJson = await ReproducibleBuildVerifier.generateCycloneDxSbom(
      pubspecContent: pubspec,
      pubspecLockContent: lock,
      sourceDateEpoch: sourceDateEpoch,
    );
    final validationErrors =
        ReproducibleBuildVerifier.validateCycloneDxSbom(sbomJson);
    if (validationErrors.isNotEmpty) {
      stderr.writeln('SBOM validation failed: ${validationErrors.join('; ')}');
      exit(1);
    }
    final outFile = File(sbomOutPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsString(sbomJson);
    stdout.writeln('[OK] Wrote valid CycloneDX 1.5 SBOM to $sbomOutPath');
  }

  if (generateManifest) {
    final meta = ReproducibleBuildVerifier.parsePubspecMetadata(
      await File('pubspec.yaml').readAsString(),
    );
    final manifest = await ReproducibleBuildVerifier.buildManifest(
      dir: Directory(dirPath),
      appName: meta.name,
      appVersion: meta.version,
      sourceDateEpoch: sourceDateEpoch,
    );
    final outFile = File(manifestOutPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsString(manifest.toCanonicalJson());
    final sumsFile = File(shaSumsOutPath);
    await sumsFile.parent.create(recursive: true);
    await sumsFile.writeAsString(manifest.toSha256SumsText());
    stdout.writeln(
      '[OK] Manifest (${manifest.artifacts.length} artifacts) written to $manifestOutPath & $shaSumsOutPath',
    );
  }

  if (verifyManifest) {
    final decoded = jsonDecode(await File(manifestInPath).readAsString())
        as Map<String, Object?>;
    final manifest = ArtifactManifest.fromJson(decoded);
    final res = await ReproducibleBuildVerifier.verifyManifest(
      dir: Directory(dirPath),
      manifest: manifest,
    );
    if (!res.isValid) {
      for (final m in res.mismatches) {
        stderr.writeln('[MISMATCH] $m');
      }
      for (final m in res.missingFiles) {
        stderr.writeln('[MISSING] $m');
      }
      for (final u in res.unexpectedFiles) {
        stderr.writeln('[EXTRA] $u');
      }
      exit(1);
    }
    stdout.writeln('[OK] Verified all ${manifest.artifacts.length} artifacts.');
  }

  if (compareBuilds) {
    final cmp = await ReproducibleBuildVerifier.compareBuildDirectories(
      dirA: Directory(dirAPath),
      dirB: Directory(dirBPath),
      normalizedZip: normalizedZip,
    );
    if (!cmp.isReproducible) {
      for (final d in cmp.divergentEntries) {
        stderr.writeln('[DIVERGENT] $d');
      }
      for (final m in cmp.missingInB) {
        stderr.writeln('[MISSING_IN_B] $m');
      }
      for (final e in cmp.extraInB) {
        stderr.writeln('[EXTRA_IN_B] $e');
      }
      exit(1);
    }
    stdout.writeln(
      '[OK] Builds are reproducible across ${cmp.checkedFiles} artifacts.',
    );
  }
}
