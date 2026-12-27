// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../tool/reproducible_build_check.dart' as repro_cli;
import '../../tool/reproducible_build_check.dart';

Uint8List _buildTestApkZip({
  required List<int> dexBytes,
  required List<int> soBytes,
  required int zipTimestampSec,
  int metaInfStamp = 1,
}) {
  final archive = Archive();

  ArchiveFile makeFile(String name, List<int> data, int mtime) {
    return ArchiveFile(name, data.length, Uint8List.fromList(data))
      ..lastModTime = mtime;
  }

  archive.addFile(makeFile('classes.dex', dexBytes, zipTimestampSec));
  archive.addFile(
    makeFile('lib/arm64-v8a/libflutter.so', soBytes, zipTimestampSec),
  );
  archive.addFile(
    makeFile(
      'META-INF/MANIFEST.MF',
      utf8.encode('Manifest-Version: 1.0\nBuilt-At: $metaInfStamp\n'),
      zipTimestampSec,
    ),
  );
  archive.addFile(
    makeFile(
      'META-INF/CERT.SF',
      utf8.encode('Signature-Version: 1.0\nStamp: $metaInfStamp\n'),
      zipTimestampSec,
    ),
  );

  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('Phase 147: Workspace reproducible build configuration & Gradle audit', () {
    test(
      'passes audit on real repository workspace and flags missing Gradle flags or mutable constraints',
      () async {
        final realAudit = await ReproducibleBuildVerifier.auditWorkspaceConfig(
          rootPath: Directory.current.path,
        );
        expect(
          realAudit.violations,
          isEmpty,
          reason: 'Workspace violations: ${realAudit.violations}',
        );
        expect(realAudit.isCompliant, isTrue);
        expect(
          realAudit.checksPassed,
          containsAll(<String>[
            'R8 minify enabled',
            'Resource shrinking enabled',
            'Gradle deterministic archive flags configured',
            'pubspec.yaml constraints deterministic',
            'Root LICENSE present',
          ]),
        );

        // Create temporary non-compliant project root and confirm violations are reported.
        final badDir = await Directory.systemTemp.createTemp('bad_repro_cfg_');
        addTearDown(() => badDir.delete(recursive: true));
        await Directory(p.join(badDir.path, 'android/app')).create(
          recursive: true,
        );
        await File(p.join(badDir.path, 'android/app/build.gradle.kts'))
            .writeAsString('android { buildTypes { release { isMinifyEnabled = false } } }');
        await File(p.join(badDir.path, 'pubspec.yaml')).writeAsString('''
name: demo
version: 1.0.0+1
dependencies:
  foo: any
  bar:
    git: https://example.com/bar.git
''');
        await File(p.join(badDir.path, 'pubspec.lock')).writeAsString('packages:\n');

        final badAudit = await ReproducibleBuildVerifier.auditWorkspaceConfig(
          rootPath: badDir.path,
        );
        expect(badAudit.isCompliant, isFalse);
        expect(badAudit.violations.length, greaterThanOrEqualTo(5));
      },
    );
  });

  group('Phase 147: Artifact SHA-256 manifests & tamper verification', () {
    test(
      'emits byte-identical manifests across runs and catches tampered, missing, or unexpected APKs',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('repro_manifest_');
        addTearDown(() => tempDir.delete(recursive: true));

        final dex = List<int>.generate(256, (i) => (i * 7 + 3) & 0xFF);
        final so = List<int>.generate(512, (i) => (i * 13 + 11) & 0xFF);
        final apkBytes = _buildTestApkZip(
          dexBytes: dex,
          soBytes: so,
          zipTimestampSec: 1766812800,
        );

        await File(p.join(tempDir.path, 'app-armeabi-v7a-release.apk'))
            .writeAsBytes(apkBytes);
        await File(p.join(tempDir.path, 'app-arm64-v8a-release.apk'))
            .writeAsBytes(<int>[...apkBytes, 1, 2, 3]);
        await File(p.join(tempDir.path, 'app-x86_64-release.apk'))
            .writeAsBytes(<int>[...apkBytes, 4, 5, 6]);

        final m1 = await ReproducibleBuildVerifier.buildManifest(
          dir: tempDir,
          appName: 'billbench',
          appVersion: '3.0.0+3',
          sourceDateEpoch: 1766812800,
        );
        final m2 = await ReproducibleBuildVerifier.buildManifest(
          dir: tempDir,
          appName: 'billbench',
          appVersion: '3.0.0+3',
          sourceDateEpoch: 1766812800,
        );

        expect(m1.artifacts, hasLength(3));
        expect(m1.toCanonicalJson(), equals(m2.toCanonicalJson()));
        expect(m1.toSha256SumsText(), equals(m2.toSha256SumsText()));
        expect(m1.artifacts.map((a) => a.abi).toSet(), <String>{
          'armeabi-v7a',
          'arm64-v8a',
          'x86_64',
        });

        final valid = await ReproducibleBuildVerifier.verifyManifest(
          dir: tempDir,
          manifest: m1,
        );
        expect(valid.isValid, isTrue);

        // Tamper 1 byte in arm64 APK -> verifyManifest MUST fail.
        final arm64File = File(p.join(tempDir.path, 'app-arm64-v8a-release.apk'));
        final origArm64 = await arm64File.readAsBytes();
        origArm64[10] ^= 0x01;
        await arm64File.writeAsBytes(origArm64);

        final tampered = await ReproducibleBuildVerifier.verifyManifest(
          dir: tempDir,
          manifest: m1,
        );
        expect(tampered.isValid, isFalse);
        expect(tampered.mismatches, hasLength(1));

        // Restore arm64, delete x86_64, add unexpected apk -> missing & unexpected reported.
        origArm64[10] ^= 0x01;
        await arm64File.writeAsBytes(origArm64);
        await File(p.join(tempDir.path, 'app-x86_64-release.apk')).delete();
        await File(p.join(tempDir.path, 'app-rogue-release.apk'))
            .writeAsBytes(apkBytes);

        final structuralFail = await ReproducibleBuildVerifier.verifyManifest(
          dir: tempDir,
          manifest: m1,
        );
        expect(structuralFail.isValid, isFalse);
        expect(structuralFail.missingFiles, <String>['app-x86_64-release.apk']);
        expect(
          structuralFail.unexpectedFiles,
          <String>['app-rogue-release.apk'],
        );
      },
    );
  });

  group('Phase 147: Dual-pass build comparison & CycloneDX 1.5 SBOM verification',
      () {
    test(
      'verifies exact build parity, normalized ZIP entry comparison, and rejects 1-byte DEX drift',
      () async {
        final root = await Directory.systemTemp.createTemp('repro_cmp_');
        addTearDown(() => root.delete(recursive: true));
        final dirA = Directory(p.join(root.path, 'pass_a'))..createSync();
        final dirB = Directory(p.join(root.path, 'pass_b'))..createSync();

        final dex = List<int>.generate(300, (i) => (i * 19 + 5) & 0xFF);
        final so = List<int>.generate(400, (i) => (i * 23 + 9) & 0xFF);

        // Pass A and Pass B differ ONLY in ZIP timestamp & META-INF stamp initially.
        await File(p.join(dirA.path, 'app-arm64-v8a-release.apk')).writeAsBytes(
          _buildTestApkZip(
            dexBytes: dex,
            soBytes: so,
            zipTimestampSec: 1700000000,
            metaInfStamp: 1,
          ),
        );
        await File(p.join(dirB.path, 'app-arm64-v8a-release.apk')).writeAsBytes(
          _buildTestApkZip(
            dexBytes: dex,
            soBytes: so,
            zipTimestampSec: 1700009999,
            metaInfStamp: 2,
          ),
        );

        // Strict raw SHA-256 detects different ZIP bytes when timestamps differ.
        final strictDiff =
            await ReproducibleBuildVerifier.compareBuildDirectories(
          dirA: dirA,
          dirB: dirB,
          normalizedZip: false,
        );
        expect(strictDiff.isReproducible, isFalse);

        // Normalized ZIP payload check confirms identical DEX & native libs.
        final normalizedPass =
            await ReproducibleBuildVerifier.compareBuildDirectories(
          dirA: dirA,
          dirB: dirB,
          normalizedZip: true,
        );
        expect(normalizedPass.isReproducible, isTrue);
        expect(normalizedPass.checkedFiles, 1);

        // Flip 1 byte in classes.dex inside Pass B -> normalized comparison MUST fail!
        final mutatedDex = List<int>.of(dex);
        mutatedDex[42] ^= 0x80;
        await File(p.join(dirB.path, 'app-arm64-v8a-release.apk')).writeAsBytes(
          _buildTestApkZip(
            dexBytes: mutatedDex,
            soBytes: so,
            zipTimestampSec: 1700009999,
            metaInfStamp: 2,
          ),
        );

        final dexMismatch =
            await ReproducibleBuildVerifier.compareBuildDirectories(
          dirA: dirA,
          dirB: dirB,
          normalizedZip: true,
        );
        expect(dexMismatch.isReproducible, isFalse);
        expect(
          dexMismatch.divergentEntries.single,
          contains('classes.dex payload differs'),
        );
      },
    );

    test(
      'generates deterministic valid CycloneDX 1.5 SBOM from real pubspec.yaml + pubspec.lock & CLI',
      () async {
        final pubspec = await File('pubspec.yaml').readAsString();
        final lock = await File('pubspec.lock').readAsString();

        final sbom1 = await ReproducibleBuildVerifier.generateCycloneDxSbom(
          pubspecContent: pubspec,
          pubspecLockContent: lock,
          sourceDateEpoch: 1766812800,
        );
        final sbom2 = await ReproducibleBuildVerifier.generateCycloneDxSbom(
          pubspecContent: pubspec,
          pubspecLockContent: lock,
          sourceDateEpoch: 1766812800,
        );

        // Deterministic byte-for-byte identity across repeated generations.
        expect(sbom1, equals(sbom2));

        final validationErrors =
            ReproducibleBuildVerifier.validateCycloneDxSbom(sbom1);
        expect(validationErrors, isEmpty);

        final decoded = jsonDecode(sbom1) as Map<String, Object?>;
        expect(decoded['bomFormat'], 'CycloneDX');
        expect(decoded['specVersion'], '1.5');
        final components = (decoded['components'] as List<Object?>)
            .cast<Map<String, Object?>>();
        final componentNames =
            components.map((c) => c['name'] as String).toSet();
        expect(
          componentNames,
          containsAll(<String>[
            'archive',
            'cryptography',
            'drift',
            'flutter_riverpod',
            'sherpa_onnx',
          ]),
        );

        // Reject malformed SBOM JSON.
        expect(
          ReproducibleBuildVerifier.validateCycloneDxSbom('{"bomFormat":"SPDX"}'),
          isNotEmpty,
        );

        // Execute CLI entrypoint `--verify-config --sbom --out ...` into a temp file.
        final cliTemp = await Directory.systemTemp.createTemp('repro_cli_');
        addTearDown(() => cliTemp.delete(recursive: true));
        final cliSbomPath = p.join(cliTemp.path, 'cli_sbom.cdx.json');

        await repro_cli.main(<String>[
          '--verify-config',
          '--sbom',
          '--out',
          cliSbomPath,
          '--epoch',
          '1766812800',
        ]);
        expect(File(cliSbomPath).existsSync(), isTrue);
        expect(await File(cliSbomPath).readAsString(), equals(sbom1));

        // Exercise CLI `--manifest` + `--verify-manifest` + `--compare` end-to-end.
        final dirA = Directory(p.join(cliTemp.path, 'a'))..createSync();
        final dirB = Directory(p.join(cliTemp.path, 'b'))..createSync();
        final sampleApk = _buildTestApkZip(
          dexBytes: const <int>[1, 2, 3, 4],
          soBytes: const <int>[5, 6, 7, 8],
          zipTimestampSec: 1766812800,
        );
        await File(p.join(dirA.path, 'app-arm64-v8a-release.apk'))
            .writeAsBytes(sampleApk);
        await File(p.join(dirB.path, 'app-arm64-v8a-release.apk'))
            .writeAsBytes(sampleApk);

        final cliManifestPath = p.join(cliTemp.path, 'manifest.json');
        final cliSumsPath = p.join(cliTemp.path, 'SHA256SUMS.txt');
        await repro_cli.main(<String>[
          '--manifest',
          '--dir',
          dirB.path,
          '--out',
          cliManifestPath,
          '--sums-out',
          cliSumsPath,
          '--epoch',
          '1766812800',
        ]);
        await repro_cli.main(<String>[
          '--verify-manifest',
          cliManifestPath,
          '--dir',
          dirB.path,
        ]);
        await repro_cli.main(<String>[
          '--compare',
          '--dir-a',
          dirA.path,
          '--dir-b',
          dirB.path,
        ]);
        expect(File(cliSumsPath).existsSync(), isTrue);
      },
    );
  });
}
