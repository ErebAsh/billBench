// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' hide Sha256;
import 'package:billbench/app/theme.dart';
import 'package:billbench/features/settings/offline_voice_models_screen.dart';
import 'package:billbench/services/voice/sherpa_model_manager.dart';
import 'package:billbench/services/voice/sherpa_model_manifest.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Future<String> _sha256Hex(List<int> bytes) async {
  final digest = await Sha256().hash(bytes);
  return digest.bytes
      .map((int b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
}

Future<({SherpaModelPackSpec spec, Map<String, List<int>> payloads})>
    _buildSamplePackSpec({
  String packId = SherpaBuiltInCatalog.hindiPackId,
  String displayName = 'Hindi & Kirana Voice (Zipformer2 INT8)',
  SherpaModelLocale locale = SherpaModelLocale.hiIn,
  String seed = 'v1',
}) async {
  final encoderBytes = utf8.encode('FAKE-ENCODER-ONNX-$packId-$seed');
  final decoderBytes = utf8.encode('FAKE-DECODER-ONNX-$packId-$seed');
  final joinerBytes = utf8.encode('FAKE-JOINER-ONNX-$packId-$seed');
  final tokensBytes = utf8.encode('<blk> 0\nआटा 1\nचीनी 2\n$seed\n');

  final artifacts = <SherpaArtifactRole, SherpaArtifactSpec>{
    SherpaArtifactRole.encoder: SherpaArtifactSpec(
      role: SherpaArtifactRole.encoder,
      expectedSha256: await _sha256Hex(encoderBytes),
      expectedBytes: encoderBytes.length,
    ),
    SherpaArtifactRole.decoder: SherpaArtifactSpec(
      role: SherpaArtifactRole.decoder,
      expectedSha256: await _sha256Hex(decoderBytes),
      expectedBytes: decoderBytes.length,
    ),
    SherpaArtifactRole.joiner: SherpaArtifactSpec(
      role: SherpaArtifactRole.joiner,
      expectedSha256: await _sha256Hex(joinerBytes),
      expectedBytes: joinerBytes.length,
    ),
    SherpaArtifactRole.tokens: SherpaArtifactSpec(
      role: SherpaArtifactRole.tokens,
      expectedSha256: await _sha256Hex(tokensBytes),
      expectedBytes: tokensBytes.length,
    ),
  };

  final spec = SherpaModelPackSpec(
    packId: packId,
    displayName: displayName,
    locale: locale,
    version: '1.0.0',
    description: 'Unit test streaming pack ($seed)',
    artifacts: artifacts,
  );

  return (
    spec: spec,
    payloads: <String, List<int>>{
      'encoder.onnx': encoderBytes,
      'decoder.onnx': decoderBytes,
      'joiner.onnx': joinerBytes,
      'tokens.txt': tokensBytes,
    },
  );
}

Uint8List _encodeZip(Map<String, List<int>> entries, {String prefix = ''}) {
  final archive = Archive();
  for (final entry in entries.entries) {
    final name = prefix.isEmpty ? entry.key : '$prefix/${entry.key}';
    archive.addFile(ArchiveFile(name, entry.value.length, entry.value));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Uint8List _encodeTarBz2(Map<String, List<int>> entries, {String prefix = ''}) {
  final archive = Archive();
  for (final entry in entries.entries) {
    final name = prefix.isEmpty ? entry.key : '$prefix/${entry.key}';
    archive.addFile(ArchiveFile(name, entry.value.length, entry.value));
  }
  final tarBytes = TarEncoder().encode(archive);
  return Uint8List.fromList(BZip2Encoder().encode(tarBytes));
}

class _FakeDownloader implements SherpaPackDownloader {
  _FakeDownloader(this._bytes);

  final Uint8List _bytes;

  @override
  bool get isConfigured => true;

  @override
  Future<Uint8List> downloadPackArchive({
    required SherpaModelPackSpec spec,
    void Function(int receivedBytes, int totalBytes)? onProgress,
  }) async {
    onProgress?.call(_bytes.length ~/ 2, _bytes.length);
    onProgress?.call(_bytes.length, _bytes.length);
    return _bytes;
  }
}

class _ToggleFakeSpeechDriver implements SpeechEngineDriver {
  _ToggleFakeSpeechDriver({
    required this.engineLabel,
    required this.isOnlineFallback,
    required this.available,
  });

  @override
  final String engineLabel;

  @override
  final bool isOnlineFallback;

  bool available;
  String nextResult = '2 kilo chini';

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<void> startListening({
    required String localeId,
    required SpeechPartialCallback onPartialResult,
  }) async {
    onPartialResult(nextResult);
  }

  @override
  Future<String> stopListening() async => nextResult;

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

Future<void> _pumpUntilSettledWithRealIo(
  WidgetTester tester, {
  required bool Function() done,
}) async {
  for (var i = 0; i < 150; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    if (done()) {
      await tester.pump(const Duration(milliseconds: 16));
      return;
    }
    await tester.runAsync<void>(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  await tester.pump();
}

Future<void> _scrollIntoFullView(
  WidgetTester tester,
  Finder target, {
  double delta = 180,
}) async {
  final listView = find.byType(ListView).first;
  for (var i = 0; i < 12; i++) {
    if (target.evaluate().isNotEmpty) {
      final center = tester.getCenter(target);
      if (center.dy >= 80 && center.dy <= 740) {
        return;
      }
      await tester.drag(
        listView,
        Offset(0, center.dy > 740 ? -delta : delta),
      );
      await tester.pump();
      continue;
    }
    await tester.drag(listView, Offset(0, -delta));
    await tester.pump();
  }
}

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('sherpa_model_mgr_test_');
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      for (var attempt = 0; attempt < 5; attempt++) {
        try {
          await tempRoot.delete(recursive: true);
          break;
        } on FileSystemException {
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }
      }
    }
  });

  group('SherpaModelManager atomic installer & SHA-256 verification', () {
    test('installs verified zip pack, activates OnDeviceSttEngine paths, and cleans staging',
        () async {
      final sample = await _buildSamplePackSpec();
      final zipBytes = _encodeZip(<String, List<int>>{
        'encoder-epoch-99.onnx': sample.payloads['encoder.onnx']!,
        'decoder-epoch-99.onnx': sample.payloads['decoder.onnx']!,
        'joiner-epoch-99.onnx': sample.payloads['joiner.onnx']!,
        'tokens.txt': sample.payloads['tokens.txt']!,
      }, prefix: 'nested/pack');

      final manager = SherpaModelManager(
        rootDirectoryResolver: () async => tempRoot,
        initialCatalog: <SherpaModelPackSpec>[sample.spec],
      );
      await manager.initialize();

      final installed = await manager.installFromArchiveBytes(
        packId: sample.spec.packId,
        archiveBytes: zipBytes,
        fileNameHint: 'hindi_pack.zip',
      );

      expect(installed.integrityOk, isTrue);
      expect(installed.toModelPaths().allFilesExist, isTrue);
      expect(manager.state.activePackId, sample.spec.packId);
      expect(manager.state.activeModelPaths, isNotNull);
      expect(manager.state.isUsingOfflineSherpa, isTrue);

      final stagingDir = Directory(p.join(tempRoot.path, '.staging'));
      if (await stagingDir.exists()) {
        expect(await stagingDir.list().toList(), isEmpty);
      }
    });

    test('installs upstream .tar.bz2 pack via opt-in downloader with full verification',
        () async {
      final sample = await _buildSamplePackSpec(
        packId: SherpaBuiltInCatalog.englishIndiaPackId,
        displayName: 'Indian English Voice',
        locale: SherpaModelLocale.enIn,
      );
      final tbz2Bytes = _encodeTarBz2(sample.payloads);

      final manager = SherpaModelManager(
        rootDirectoryResolver: () async => tempRoot,
        initialCatalog: <SherpaModelPackSpec>[sample.spec],
        downloader: _FakeDownloader(tbz2Bytes),
      );
      await manager.initialize();

      final installed = await manager.downloadAndInstallPack(sample.spec.packId);
      expect(installed.source, SherpaPackSource.remoteDownload);
      expect(installed.integrityOk, isTrue);
      expect(installed.toModelPaths().allFilesExist, isTrue);
    });

    test('rejects corrupted encoder.onnx SHA-256 without leaving partial directories',
        () async {
      final sample = await _buildSamplePackSpec();
      final badPayloads = Map<String, List<int>>.from(sample.payloads);
      badPayloads['encoder.onnx'] = utf8.encode(
        'FAKE-ENCODER-ONNX-${sample.spec.packId}-X1',
      );
      final badZip = _encodeZip(badPayloads);

      final manager = SherpaModelManager(
        rootDirectoryResolver: () async => tempRoot,
        initialCatalog: <SherpaModelPackSpec>[sample.spec],
      );
      await manager.initialize();

      await expectLater(
        () => manager.installFromArchiveBytes(
          packId: sample.spec.packId,
          archiveBytes: badZip,
          fileNameHint: 'corrupted.zip',
        ),
        throwsA(isA<SherpaModelIntegrityException>()),
      );

      final targetDir = Directory(p.join(tempRoot.path, sample.spec.packId));
      expect(await targetDir.exists(), isFalse);
      final stagingDir = Directory(p.join(tempRoot.path, '.staging'));
      if (await stagingDir.exists()) {
        expect(await stagingDir.list().toList(), isEmpty);
      }
      expect(manager.state.installedPacks, isEmpty);
      expect(manager.state.activeModelPaths, isNull);
    });

    test('blocks zip-slip path traversal and missing required artifacts cleanly',
        () async {
      final sample = await _buildSamplePackSpec();
      final traversalZip = _encodeZip(<String, List<int>>{
        '../../outside_encoder.onnx': sample.payloads['encoder.onnx']!,
        'decoder.onnx': sample.payloads['decoder.onnx']!,
        'joiner.onnx': sample.payloads['joiner.onnx']!,
        'tokens.txt': sample.payloads['tokens.txt']!,
      });

      final manager = SherpaModelManager(
        rootDirectoryResolver: () async => tempRoot,
        initialCatalog: <SherpaModelPackSpec>[sample.spec],
      );
      await manager.initialize();

      await expectLater(
        () => manager.installFromArchiveBytes(
          packId: sample.spec.packId,
          archiveBytes: traversalZip,
          fileNameHint: 'zip_slip.zip',
        ),
        throwsA(isA<SherpaManifestException>()),
      );

      final incompleteZip = _encodeZip(<String, List<int>>{
        'encoder.onnx': sample.payloads['encoder.onnx']!,
        'decoder.onnx': sample.payloads['decoder.onnx']!,
      });
      await expectLater(
        () => manager.installFromArchiveBytes(
          packId: sample.spec.packId,
          archiveBytes: incompleteZip,
          fileNameHint: 'incomplete.zip',
        ),
        throwsA(isA<SherpaModelIntegrityException>()),
      );

      expect(
        await Directory(p.join(tempRoot.path, sample.spec.packId)).exists(),
        isFalse,
      );
    });

    test('preserves previously installed valid pack when replacement archive fails checksum',
        () async {
      final validSample = await _buildSamplePackSpec(seed: 'good');
      final badPayloads = Map<String, List<int>>.from(validSample.payloads);
      badPayloads['tokens.txt'] = utf8.encode('<corrupted-tokens>');

      final manager = SherpaModelManager(
        rootDirectoryResolver: () async => tempRoot,
        initialCatalog: <SherpaModelPackSpec>[validSample.spec],
      );
      await manager.initialize();
      await manager.installFromArchiveBytes(
        packId: validSample.spec.packId,
        archiveBytes: _encodeZip(validSample.payloads),
        fileNameHint: 'good.zip',
      );

      await expectLater(
        () => manager.installFromArchiveBytes(
          packId: validSample.spec.packId,
          archiveBytes: _encodeZip(badPayloads),
          fileNameHint: 'bad_upgrade.zip',
        ),
        throwsA(isA<SherpaModelIntegrityException>()),
      );

      expect(await manager.reverifyPack(validSample.spec.packId), isTrue);
      expect(manager.state.activeModelPaths?.allFilesExist, isTrue);
    });

    test('detects on-disk tampering during reverifyPack and drops back to OS fallback',
        () async {
      final sample = await _buildSamplePackSpec();
      final manager = SherpaModelManager(
        rootDirectoryResolver: () async => tempRoot,
        initialCatalog: <SherpaModelPackSpec>[sample.spec],
      );
      await manager.initialize();
      final installed = await manager.installFromArchiveBytes(
        packId: sample.spec.packId,
        archiveBytes: _encodeZip(sample.payloads),
        fileNameHint: 'valid.zip',
      );
      expect(manager.state.isUsingOfflineSherpa, isTrue);

      await File(installed.toModelPaths().joinerPath)
          .writeAsBytes(utf8.encode('TAMPERED-JOINER'), flush: true);

      final stillValid = await manager.reverifyPack(sample.spec.packId);
      expect(stillValid, isFalse);
      expect(manager.state.installedPacks[sample.spec.packId]?.integrityOk, isFalse);
      expect(manager.state.activeModelPaths, isNull);
      expect(manager.state.isUsingOfflineSherpa, isFalse);
    });

    test('zero-downtime mode switching defers mid-utterance and commits on stopListening',
        () async {
      final primary = _ToggleFakeSpeechDriver(
        engineLabel: 'Sherpa-ONNX Offline',
        isOnlineFallback: false,
        available: true,
      );
      final fallback = _ToggleFakeSpeechDriver(
        engineLabel: 'OS Speech Recognition',
        isOnlineFallback: true,
        available: true,
      );

      final speechService = SpeechRecognizerService(
        primaryEngine: primary,
        fallbackEngine: fallback,
      );

      final started = await speechService.startListening(localeId: 'hi_IN');
      expect(started, isTrue);
      expect(speechService.isOnlineFallbackActive, isFalse);

      // Request OS fallback switch mid-utterance; active session keeps running safely.
      speechService.updateBackendConfiguration(
        modelPaths: null,
        preference: VoiceEnginePreference.forceOsFallback,
      );
      expect(speechService.isListening, isTrue);

      final outcome = await speechService.stopListening();
      expect(outcome?.transcript, '2 kilo chini');
      expect(speechService.preferOsFallback, isTrue);
      expect(speechService.isOnlineFallbackActive, isTrue);

      // Subsequent session uses OS RecognitionService cleanly.
      await speechService.startListening(localeId: 'hi_IN');
      final second = await speechService.stopListening();
      expect(second?.usedOnlineFallback, isTrue);
      expect(second?.engineLabel, 'OS Speech Recognition');

      // Force offline only when primary unavailable fails with explicit message.
      speechService.updateBackendConfiguration(
        modelPaths: null,
        preference: VoiceEnginePreference.forceOfflineOnly,
      );
      primary.available = false;
      final blocked = await speechService.startListening(localeId: 'hi_IN');
      expect(blocked, isFalse);
      expect(speechService.status, SpeechEngineState.unavailable);
    });
  });

  group('OfflineVoiceModelsScreen widget tests (360x800)', () {
    testWidgets(
      'displays Hindi/English packs, storage footprint, switches engine modes, and deletes pack',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        late final ({SherpaModelPackSpec spec, Map<String, List<int>> payloads})
            hindiSample;
        late final ({SherpaModelPackSpec spec, Map<String, List<int>> payloads})
            englishSample;
        late final SherpaModelManager manager;

        await tester.runAsync<void>(() async {
          hindiSample = await _buildSamplePackSpec(
            packId: SherpaBuiltInCatalog.hindiPackId,
            displayName: 'Hindi & Kirana Voice (Zipformer2 INT8)',
            locale: SherpaModelLocale.hiIn,
          );
          englishSample = await _buildSamplePackSpec(
            packId: SherpaBuiltInCatalog.englishIndiaPackId,
            displayName: 'Indian English Voice (Zipformer2 INT8)',
            locale: SherpaModelLocale.enIn,
          );

          manager = SherpaModelManager(
            rootDirectoryResolver: () async => tempRoot,
            initialCatalog: <SherpaModelPackSpec>[
              hindiSample.spec,
              englishSample.spec,
            ],
          );
          await manager.initialize();
          await manager.installFromArchiveBytes(
            packId: hindiSample.spec.packId,
            archiveBytes: _encodeZip(hindiSample.payloads),
            fileNameHint: 'hindi.zip',
          );
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sherpaModelManagerProvider.overrideWith((Ref ref) => manager),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const OfflineVoiceModelsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Offline Voice Models'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('voice_models_storage_footprint_text')),
          findsOneWidget,
        );
        expect(find.textContaining('1 packs installed'), findsOneWidget);

        // Zero-downtime toggle to Android OS RecognitionService.
        await tester.tap(
          find.byKey(
            const ValueKey<String>('voice_pref_chip_forceOsFallback'),
          ),
        );
        await _pumpUntilSettledWithRealIo(
          tester,
          done: () =>
              manager.state.preference == VoiceEnginePreference.forceOsFallback,
        );
        expect(manager.state.preference, VoiceEnginePreference.forceOsFallback);
        expect(manager.state.activeModelPaths, isNull);
        expect(find.text('OS RecognitionService (Fallback Mode)'), findsOneWidget);

        // Toggle back to Auto (Prefer Offline Sherpa) seamlessly.
        await tester.tap(
          find.byKey(
            const ValueKey<String>('voice_pref_chip_autoPreferOffline'),
          ),
        );
        await _pumpUntilSettledWithRealIo(
          tester,
          done: () =>
              manager.state.preference == VoiceEnginePreference.autoPreferOffline,
        );
        expect(manager.state.activeModelPaths, isNotNull);

        // Re-verify all installed packs (scroll into full view on 360x800).
        final reverifyAllBtn =
            find.byKey(const ValueKey<String>('voice_models_reverify_all_btn'));
        await _scrollIntoFullView(tester, reverifyAllBtn);
        await tester.tap(reverifyAllBtn);
        await _pumpUntilSettledWithRealIo(
          tester,
          done: () =>
              find
                  .byKey(const ValueKey<String>('voice_models_feedback_banner'))
                  .evaluate()
                  .isNotEmpty ||
              manager.state.lastError != null,
        );
        final bannerFinder =
            find.byKey(const ValueKey<String>('voice_models_feedback_banner'));
        await _scrollIntoFullView(tester, bannerFinder, delta: 120);
        expect(bannerFinder, findsOneWidget);
        expect(
          find.textContaining('passed SHA-256 verification'),
          findsOneWidget,
        );

        // Scroll to Hindi pack card in ListView and assert >= 48 dp touch target.
        await _scrollIntoFullView(
          tester,
          find.text('Hindi & Kirana Voice (Zipformer2 INT8)'),
        );
        expect(find.text('Hindi & Kirana Voice (Zipformer2 INT8)'), findsOneWidget);
        expect(find.text('Active Offline'), findsOneWidget);

        final importBtn = find.byKey(
          ValueKey<String>('voice_pack_import_btn_${hindiSample.spec.packId}'),
        );
        await _scrollIntoFullView(tester, importBtn, delta: 120);
        expect(tester.getSize(importBtn).height, greaterThanOrEqualTo(48));

        // Scroll to Delete button and confirm removal of Hindi pack.
        final deleteBtn = find.byKey(
          ValueKey<String>('voice_pack_delete_btn_${hindiSample.spec.packId}'),
        );
        await _scrollIntoFullView(tester, deleteBtn, delta: 120);
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('delete_pack_confirm_btn')),
        );
        await _pumpUntilSettledWithRealIo(
          tester,
          done: () => manager.state.installedPacks.isEmpty,
        );

        // Scroll to check second catalog card & updated footprint.
        await _scrollIntoFullView(
          tester,
          find.text('Indian English Voice (Zipformer2 INT8)'),
        );
        expect(find.text('Indian English Voice (Zipformer2 INT8)'), findsOneWidget);

        await _scrollIntoFullView(
          tester,
          find.textContaining('0 packs installed'),
          delta: 200,
        );
        expect(manager.state.installedPacks, isEmpty);
        expect(find.textContaining('0 packs installed'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
