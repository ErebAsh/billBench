// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/parked_cart_store.dart';
import 'package:billbench/data/repositories/product_repository.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/voice/multilingual_nlu.dart';
import 'package:billbench/domain/voice/noise_floor_calibrator.dart';
import 'package:billbench/domain/voice/price_query_parser.dart';
import 'package:billbench/domain/voice/voice_cart_macro_engine.dart';
import 'package:billbench/domain/voice/voice_command_parser.dart';
import 'package:billbench/domain/voice/voice_phrase_parser.dart';
import 'package:billbench/features/billing/billing_screen.dart';
import 'package:billbench/features/billing/continuous_voice_bar.dart';
import 'package:billbench/features/billing/state/cart_notifier.dart';
import 'package:billbench/features/billing/state/cart_state.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:billbench/services/voice/audio_denoiser.dart';
import 'package:billbench/services/voice/barge_in_voice_coordinator.dart';
import 'package:billbench/services/voice/counter_tts_service.dart';
import 'package:billbench/services/voice/native_audio_probe.dart';
import 'package:billbench/services/voice/on_device_stt_engine.dart';
import 'package:billbench/services/voice/sherpa_model_manager.dart';
import 'package:billbench/services/voice/speech_recognizer_service.dart';
import 'package:billbench/services/voice/vad_stream_controller.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// -----------------------------------------------------------------------------
// Synthetic Audio, Channel & Packet-Loss Harnesses
// -----------------------------------------------------------------------------

enum _NoiseProfile {
  quiet,
  fan,
  market;

  static _NoiseProfile parse(String? raw) => switch (raw) {
        'fan' => _NoiseProfile.fan,
        'market' => _NoiseProfile.market,
        _ => _NoiseProfile.quiet,
      };
}

/// Generates deterministic 16 kHz mono PCM frames (ambient floor + speech burst + hangover).
abstract final class _SyntheticAudioGenerator {
  static const int sampleRate = 16000;
  static const int frameSamples = 320; // 20 ms @ 16 kHz

  static Float32List generateNoiseBurst({
    required int frameCount,
    required double amplitude,
    double frequencyHz = 60.0,
  }) {
    final total = frameCount * frameSamples;
    final pcm = Float32List(total);
    for (var i = 0; i < total; i++) {
      final t = i / sampleRate;
      final hum = amplitude * math.sin(2.0 * math.pi * frequencyHz * t);
      final flutter =
          (amplitude * 0.35) * math.sin(2.0 * math.pi * 173.0 * t + 0.4);
      pcm[i] = (hum + flutter).clamp(-0.95, 0.95);
    }
    return pcm;
  }

  static List<Float32List> generateUtteranceFrames({
    _NoiseProfile noiseProfile = _NoiseProfile.quiet,
    bool simulatePacketLoss = false,
    bool injectCorruptSamples = false,
    int speechFrames = 14,
    int hangoverFrames = 38,
  }) {
    final floorAmp = switch (noiseProfile) {
      _NoiseProfile.quiet => 0.004,
      _NoiseProfile.fan => 0.018,
      _NoiseProfile.market => 0.035,
    };

    final frames = <Float32List>[];

    // 4 frames of pre-roll ambient floor.
    for (var f = 0; f < 4; f++) {
      frames.add(
        generateNoiseBurst(
          frameCount: 1,
          amplitude: floorAmp,
          frequencyHz: 55.0,
        ),
      );
    }

    // Active speech frames (voiced 240 Hz + 720 Hz + 1480 Hz harmonics).
    for (var f = 0; f < speechFrames; f++) {
      // Simulate packet loss by dropping interior frames deterministically
      // without destroying speech onset/minSpeechFrames detection.
      if (simulatePacketLoss && (f == 6 || f == 10)) {
        continue;
      }
      final frame = Float32List(frameSamples);
      for (var i = 0; i < frameSamples; i++) {
        final globalSample = ((f * frameSamples) + i) / sampleRate;
        final voiced = 0.24 * math.sin(2.0 * math.pi * 240.0 * globalSample) +
            0.14 * math.sin(2.0 * math.pi * 720.0 * globalSample) +
            0.08 * math.sin(2.0 * math.pi * 1480.0 * globalSample);
        final noise =
            floorAmp * math.sin(2.0 * math.pi * 55.0 * globalSample);
        frame[i] = voiced + noise;
      }
      if (injectCorruptSamples && f == 0) {
        frame[0] = double.nan;
        frame[1] = double.infinity;
        frame[2] = 1.65;
        frame[3] = -1.75;
      }
      frames.add(frame);
    }

    // Trailing silence hangover frames so VAD closes the segment cleanly.
    for (var f = 0; f < hangoverFrames; f++) {
      if (simulatePacketLoss && f == 12) {
        continue;
      }
      frames.add(
        generateNoiseBurst(
          frameCount: 1,
          amplitude: floorAmp,
          frequencyHz: 55.0,
        ),
      );
    }

    return frames;
  }

  /// Repackages frames into irregular transport chunk lengths (simulating USB/HAL jitter).
  static List<Float32List> chunkIrregularly(
    List<Float32List> frames, {
    int chunkSize = 211,
  }) {
    final flat = <double>[];
    for (final f in frames) {
      flat.addAll(f);
    }
    final out = <Float32List>[];
    for (var i = 0; i < flat.length; i += chunkSize) {
      final end = math.min(i + chunkSize, flat.length);
      out.add(Float32List.fromList(flat.sublist(i, end)));
    }
    return out;
  }
}

/// Captures `MethodChannel('billbench/audio_pcm')` & `EventChannel('billbench/audio_pcm_stream')`
/// calls and injects serialized PCM frames over Flutter's binary messenger.
class _AudioChannelHarness {
  static const MethodChannel methodChannel = MethodChannel('billbench/audio_pcm');
  static const String eventChannelName = 'billbench/audio_pcm_stream';
  static const StandardMethodCodec _codec = StandardMethodCodec();

  final List<MethodCall> calls = <MethodCall>[];
  String permissionState = 'granted';
  bool capturing = false;
  int framesEmitted = 0;
  int samplesEmitted = 0;
  int overrunCount = 0;
  String? startErrorCode;

  void install() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      calls.add(call);
      switch (call.method) {
        case 'checkPermission':
          return permissionState;
        case 'requestPermission':
          return permissionState;
        case 'openAppSettings':
          return true;
        case 'startCapture':
          if (startErrorCode != null) {
            throw PlatformException(
              code: startErrorCode!,
              message: 'Simulated capture error: $startErrorCode',
            );
          }
          if (permissionState == 'denied') {
            return false;
          }
          if (permissionState == 'permanentlyDenied') {
            throw PlatformException(
              code: 'permanently_denied',
              message: 'Microphone permanently denied',
            );
          }
          capturing = true;
          return true;
        case 'stopCapture':
          capturing = false;
          return null;
        case 'getAudioStatus':
          return <String, Object?>{
            'capturing': capturing,
            'sampleRate': 16000,
            'frameSamples': 320,
            'minBufferBytes': 5120,
            'audioSource': 'voice_recognition',
            'framesEmitted': framesEmitted,
            'samplesEmitted': samplesEmitted,
            'overrunCount': overrunCount,
            'lastError': null,
          };
        default:
          return null;
      }
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel(eventChannelName),
      (MethodCall call) async => null,
    );
  }

  Future<void> emitPcmFrame(Float32List frame) async {
    framesEmitted += 1;
    samplesEmitted += frame.length;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final payload = _codec.encodeSuccessEnvelope(frame);
    await messenger.handlePlatformMessage(eventChannelName, payload, (_) {});
  }

  void uninstall() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(methodChannel, null);
    messenger.setMockMethodCallHandler(
      const MethodChannel(eventChannelName),
      null,
    );
  }
}

/// Deterministic [VadSegmentDecoder] tracking received PCM references & locale-aware transcripts.
class _ScriptedVadDecoder implements VadSegmentDecoder {
  _ScriptedVadDecoder({
    required this.scriptedTranscripts,
  });

  final List<String> scriptedTranscripts;
  final List<Float32List> receivedFrameBuffers = <Float32List>[];
  int _cursor = 0;
  int startCount = 0;
  int finishCount = 0;
  bool disposed = false;
  String activePartial = '';

  @override
  Future<bool> prepare() async => true;

  @override
  void startSegment() {
    startCount += 1;
    final next = _cursor < scriptedTranscripts.length
        ? scriptedTranscripts[_cursor]
        : '';
    activePartial = next.split(' ').first;
  }

  @override
  String acceptFrames(Float32List samples, {required int sampleRate}) {
    expect(sampleRate, 16000);
    for (var i = 0; i < samples.length; i++) {
      expect(samples[i].isFinite, isTrue);
      expect(samples[i], inInclusiveRange(-1.0, 1.0));
    }
    receivedFrameBuffers.add(samples);
    return activePartial;
  }

  @override
  Future<String> finishSegment() async {
    finishCount += 1;
    final text = _cursor < scriptedTranscripts.length
        ? scriptedTranscripts[_cursor]
        : '';
    _cursor += 1;
    return text;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

/// Deterministic [SherpaRecognizerBackend] verifying all input PCM frames are finite & sanitized.
class _ScriptedSherpaBackend implements SherpaRecognizerBackend {
  _ScriptedSherpaBackend({
    required this.transcriptQueue,
  });

  final List<String> transcriptQueue;
  final List<Float32List> acceptedChunks = <Float32List>[];
  int _cursor = 0;
  int initCalls = 0;
  bool disposed = false;
  String _currentUtterance = '';

  @override
  Future<bool> initialize(SherpaModelPaths paths) async {
    initCalls += 1;
    return paths.allFilesExist;
  }

  @override
  void beginUtterance() {
    _currentUtterance = _cursor < transcriptQueue.length
        ? transcriptQueue[_cursor]
        : '';
  }

  @override
  String acceptAndDecode(Float32List samples, {required int sampleRate}) {
    expect(sampleRate, 16000);
    for (var i = 0; i < samples.length; i++) {
      expect(samples[i].isFinite, isTrue);
      expect(samples[i], inInclusiveRange(-1.0, 1.0));
    }
    acceptedChunks.add(samples);
    final words = _currentUtterance.split(' ');
    return words.take(math.max(1, words.length ~/ 2)).join(' ');
  }

  @override
  String finishUtterance() {
    final result = _currentUtterance;
    _cursor += 1;
    _currentUtterance = '';
    return result;
  }

  @override
  void dispose() {
    disposed = true;
  }
}

/// Controllable [InMemoryAudioCapture] tracking emitted buffers for RAM-zeroing checks.
class _TrackedInMemoryCapture implements InMemoryAudioCapture {
  StreamController<Float32List>? _controller;
  final List<Float32List> emittedBuffers = <Float32List>[];
  Object? nextStartError;
  int startCalls = 0;
  int stopCalls = 0;

  void emit(Float32List chunk) {
    emittedBuffers.add(chunk);
    _controller?.add(chunk);
  }

  @override
  Stream<Float32List> startPcmStream({required int sampleRate}) {
    startCalls += 1;
    _controller?.close();
    final ctrl = StreamController<Float32List>();
    _controller = ctrl;
    final err = nextStartError;
    if (err != null) {
      nextStartError = null;
      Future<void>.microtask(() {
        if (!ctrl.isClosed) {
          ctrl.addError(err);
        }
      });
    }
    return ctrl.stream;
  }

  @override
  Future<void> stopPcmStream() async {
    stopCalls += 1;
    await _controller?.close();
    _controller = null;
  }
}

/// Controllable TTS driver for verifying [BargeInVoiceCoordinator] half-duplex lock.
class _RecordingTtsDriver implements CounterTtsDriver {
  final List<String> spokenPhrases = <String>[];
  final List<String> locales = <String>[];
  int stopCalls = 0;

  @override
  Future<void> setLanguage(String localeTag) async {
    locales.add(localeTag);
  }

  @override
  Future<void> setSpeechRate(double rate) async {}

  @override
  Future<void> speak(String text) async {
    spokenPhrases.add(text);
  }

  @override
  Future<void> stop() async {
    stopCalls += 1;
  }
}

class _UnavailableOsDriver implements SpeechEngineDriver {
  @override
  String get engineLabel => 'Unavailable OS';

  @override
  bool get isOnlineFallback => true;

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<void> startListening({
    required String localeId,
    required SpeechPartialCallback onPartialResult,
  }) async {}

  @override
  Future<String> stopListening() async => '';

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

class _ScriptedOsDriver implements SpeechEngineDriver {
  _ScriptedOsDriver(this.response);

  final String response;
  final List<String> recordedLocales = <String>[];

  @override
  String get engineLabel => 'OS Fallback';

  @override
  bool get isOnlineFallback => true;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> startListening({
    required String localeId,
    required SpeechPartialCallback onPartialResult,
  }) async {
    recordedLocales.add(localeId);
    onPartialResult(response);
  }

  @override
  Future<String> stopListening() async => response;

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

/// Creates temporary dummy Sherpa files so [SherpaModelPaths.allFilesExist] passes in tests.
Future<Directory> _createDummySherpaModelDir(Directory root, String name) async {
  final dir = Directory('${root.path}/$name');
  await dir.create(recursive: true);
  for (final file in const <String>[
    'encoder.onnx',
    'decoder.onnx',
    'joiner.onnx',
    'tokens.txt',
  ]) {
    await File('${dir.path}/$file').writeAsString('stub');
  }
  return dir;
}

// -----------------------------------------------------------------------------
// V4 Corpus Model & Catalog Builder
// -----------------------------------------------------------------------------

class _V4ExpectedSlot {
  const _V4ExpectedSlot({
    required this.productName,
    this.qty,
    this.budgetPaise,
  });

  final String productName;
  final int? qty;
  final int? budgetPaise;

  factory _V4ExpectedSlot.fromJson(Map<String, dynamic> map) {
    return _V4ExpectedSlot(
      productName: map['productName'] as String,
      qty: map['qty'] as int?,
      budgetPaise: map['budgetPaise'] as int?,
    );
  }
}

class _V4UtteranceCase {
  const _V4UtteranceCase({
    required this.id,
    required this.language,
    required this.localeId,
    required this.category,
    required this.utterance,
    required this.expectedIntent,
    this.expectedSlots = const <_V4ExpectedSlot>[],
    this.expectedProduct,
    this.expectedCustomer,
    this.expectedCommandType,
    this.expectedMacroType,
    this.wakePhrase,
    this.simulatedNoiseProfile = 'quiet',
    this.simulatePacketLoss = false,
  });

  final String id;
  final String language;
  final String localeId;
  final String category;
  final String utterance;
  final String expectedIntent;
  final List<_V4ExpectedSlot> expectedSlots;
  final String? expectedProduct;
  final String? expectedCustomer;
  final String? expectedCommandType;
  final String? expectedMacroType;
  final String? wakePhrase;
  final String simulatedNoiseProfile;
  final bool simulatePacketLoss;

  factory _V4UtteranceCase.fromJson(Map<String, dynamic> map) {
    final rawSlots = map['expectedSlots'];
    final slots = rawSlots is List
        ? rawSlots
            .cast<Map<String, dynamic>>()
            .map(_V4ExpectedSlot.fromJson)
            .toList(growable: false)
        : const <_V4ExpectedSlot>[];
    return _V4UtteranceCase(
      id: map['id'] as String,
      language: map['language'] as String,
      localeId: (map['localeId'] as String?) ?? 'hi_IN',
      category: map['category'] as String,
      utterance: map['utterance'] as String,
      expectedIntent: map['expectedIntent'] as String,
      expectedSlots: slots,
      expectedProduct: map['expectedProduct'] as String?,
      expectedCustomer: map['expectedCustomer'] as String?,
      expectedCommandType: map['expectedCommandType'] as String?,
      expectedMacroType: map['expectedMacroType'] as String?,
      wakePhrase: map['wakePhrase'] as String?,
      simulatedNoiseProfile:
          (map['simulatedNoiseProfile'] as String?) ?? 'quiet',
      simulatePacketLoss: (map['simulatePacketLoss'] as bool?) ?? false,
    );
  }
}

List<VoiceProductCandidate> _buildV4Catalog() {
  return const <VoiceProductCandidate>[
    VoiceProductCandidate(
      product: ProductRow(
        id: 1,
        name: 'Sugar',
        localName: 'चीनी',
        unit: 'kg',
        pricePaise: 4400,
        stockQty: 50000,
        lowStockQty: 5000,
        active: true,
      ),
      aliases: <String>[
        'cheeni',
        'chini',
        'shakkar',
        'sakhar',
        'saakhar',
        'साखर',
        'sakkarai',
        'சர்க்கரை',
        'chakkara',
        'చక్కెర',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 2,
        name: 'Basmati Rice',
        localName: 'चावल',
        unit: 'kg',
        pricePaise: 8000,
        stockQty: 40000,
        lowStockQty: 5000,
        active: true,
      ),
      aliases: <String>[
        'chawal',
        'chaval',
        'rice',
        'tandul',
        'तांदूळ',
        'arisi',
        'அரிசி',
        'biyyam',
        'బియ్యం',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 3,
        name: 'Mustard Oil',
        localName: 'सरसों तेल',
        unit: 'litre',
        pricePaise: 18000,
        stockQty: 25000,
        lowStockQty: 3000,
        active: true,
      ),
      aliases: <String>[
        'tel',
        'तेल',
        'oil',
        'sarso tel',
        'nallennai',
        'நல்லெண்ணெய்',
        'nune',
        'నూనె',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 4,
        name: 'Tata Salt',
        localName: 'नमक',
        unit: 'piece',
        pricePaise: 2800,
        stockQty: 120,
        lowStockQty: 10,
        active: true,
      ),
      aliases: <String>[
        'namak',
        'salt',
        'meeth',
        'मीठ',
        'uppu',
        'உப்பு',
        'ఉప్పు',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 5,
        name: 'Banana',
        localName: 'केला',
        unit: 'piece',
        pricePaise: 500,
        stockQty: 240,
        lowStockQty: 24,
        active: true,
      ),
      aliases: <String>[
        'kela',
        'keli',
        'केळी',
        'vazhaipazham',
        'வாழைப்பழம்',
        'arati',
        'అరటి',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 6,
        name: 'Toor Dal',
        localName: 'तूर दाल',
        unit: 'kg',
        pricePaise: 14000,
        stockQty: 30000,
        lowStockQty: 2000,
        active: true,
      ),
      aliases: <String>[
        'tur dal',
        'tur daal',
        'toor daal',
        'dal',
        'daal',
        'तूर डाळ',
        'paruppu',
        'பருப்பு',
        'pappu',
        'పప్పు',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 7,
        name: 'Whole Wheat Flour',
        localName: 'आटा',
        unit: 'kg',
        pricePaise: 4200,
        stockQty: 35000,
        lowStockQty: 3000,
        active: true,
      ),
      aliases: <String>[
        'atta',
        'aata',
        'गेहूं आटा',
        'गव्हाचे पीठ',
        'कோதுமை மாவு',
        'கோதுமை மாவு',
        'గోధుమ పిండి',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 8,
        name: 'Moong Dal',
        localName: 'मूंग दाल',
        unit: 'kg',
        pricePaise: 13000,
        stockQty: 20000,
        lowStockQty: 2000,
        active: true,
      ),
      aliases: <String>[
        'moong',
        'mung dal',
        'मूग डाळ',
        'பாசிப்பருப்பு',
        'పెసరపప్పు',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 9,
        name: 'Tea Patti',
        localName: 'चाय पत्ती',
        unit: 'piece',
        pricePaise: 12000,
        stockQty: 80,
        lowStockQty: 10,
        active: true,
      ),
      aliases: <String>[
        'chai patti',
        'tea',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 10,
        name: 'Dettol Soap',
        localName: 'साबुन',
        unit: 'piece',
        pricePaise: 3800,
        stockQty: 150,
        lowStockQty: 15,
        active: true,
      ),
      aliases: <String>[
        'sabun',
        'soap',
        'detol sabun',
        'detol soap',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 11,
        name: 'Haldi Powder',
        localName: 'हल्दी',
        unit: 'piece',
        pricePaise: 3500,
        stockQty: 90,
        lowStockQty: 10,
        active: true,
      ),
      aliases: <String>[
        'haldi',
        'turmeric',
      ],
    ),
    VoiceProductCandidate(
      product: ProductRow(
        id: 12,
        name: 'Parle-G',
        localName: 'बिस्कुट',
        unit: 'piece',
        pricePaise: 1000,
        stockQty: 300,
        lowStockQty: 30,
        active: true,
      ),
      aliases: <String>[
        'parle g',
        'parle biscuit',
        'biscuit',
        'बिस्कीट',
      ],
    ),
  ];
}

String? _evaluateV4Transcript(
  _V4UtteranceCase item,
  String decodedTranscript,
  List<VoiceProductCandidate> catalog,
  CartState macroCartState,
  List<ParkedCart> macroParkedCarts,
) {
  var effectiveUtterance = decodedTranscript;

  if (item.wakePhrase != null) {
    final wake = WakeWordDetector().detectPhrase(decodedTranscript);
    if (!wake.detected || wake.remainderUtterance.isEmpty) {
      return 'wakePhrase="${item.wakePhrase}" not stripped from "$decodedTranscript"';
    }
    effectiveUtterance = wake.remainderUtterance;
  }

  if (item.expectedIntent == 'cartMacro') {
    final macro = VoiceCommandParser.parseCartMacro(effectiveUtterance);
    if (macro == null) {
      return 'parseCartMacro returned null for "$effectiveUtterance"';
    }
    final ok = switch (item.expectedMacroType) {
      'holdCart' => macro.command is VoiceHoldCartCommand,
      'recallParkedCart' => macro.command is VoiceRecallParkedCartCommand,
      'removeCartLine' => macro.command is VoiceRemoveCartLineCommand,
      'openCreditReturn' => macro.command is VoiceOpenCreditReturnCommand,
      'ambiguousMacro' => macro.command is VoiceAmbiguousMacroCommand,
      _ => false,
    };
    if (!ok) {
      return 'macro=${macro.command.runtimeType}, expected=${item.expectedMacroType}';
    }
    final plan = VoiceCartMacroEngine.evaluate(
      rawUtterance: effectiveUtterance,
      cartState: macroCartState,
      parkedCarts: macroParkedCarts,
    );
    if (item.expectedMacroType == 'ambiguousMacro' &&
        plan.decisionKind != MacroDecisionKind.blockedAmbiguous) {
      return 'ambiguous macro decision=${plan.decisionKind}, expected blockedAmbiguous';
    }
    if (!plan.requiresExplicitConfirm &&
        plan.decisionKind == MacroDecisionKind.readyForConfirmation) {
      return 'macro plan bypassed explicit visual confirmation';
    }
    return null;
  }

  final nlu = MultilingualNlu.parse(effectiveUtterance, candidates: catalog);
  if (nlu.intentKind.name != item.expectedIntent) {
    return 'intent=${nlu.intentKind.name}, expected=${item.expectedIntent}';
  }

  switch (item.expectedIntent) {
    case 'addItems':
      if (nlu.slots.length != item.expectedSlots.length) {
        return 'slots=${nlu.slots.length}, expected=${item.expectedSlots.length}';
      }
      for (var i = 0; i < item.expectedSlots.length; i++) {
        final exp = item.expectedSlots[i];
        final draft = nlu.slots[i].draftResolution;
        if (draft is! VoiceParsedSegment) {
          return 'slot[$i] resolved to ${draft.runtimeType}';
        }
        if (draft.candidate.product.name != exp.productName) {
          return 'slot[$i] product=${draft.candidate.product.name}, expected=${exp.productName}';
        }
        if (exp.qty != null && draft.qty != exp.qty) {
          return 'slot[$i] qty=${draft.qty}, expected=${exp.qty}';
        }
        if (exp.budgetPaise != null &&
            (!draft.isBudgetLocked ||
                draft.lockedBudgetPaise != exp.budgetPaise ||
                draft.qty <= 0)) {
          return 'slot[$i] budget=${draft.lockedBudgetPaise}, expected=${exp.budgetPaise}';
        }
      }
      return null;

    case 'priceQuery':
      final pq = nlu.priceQuery;
      if (pq is! PriceQueryMatch) {
        return 'priceQuery=${pq.runtimeType}, expected=PriceQueryMatch';
      }
      if (pq.candidate.product.name != item.expectedProduct) {
        return 'product=${pq.candidate.product.name}, expected=${item.expectedProduct}';
      }
      return null;

    case 'khataLookup':
      if ((nlu.khataCustomerTerm ?? '').trim().toLowerCase() !=
          (item.expectedCustomer ?? '').trim().toLowerCase()) {
        return 'customer=${nlu.khataCustomerTerm}, expected=${item.expectedCustomer}';
      }
      return null;

    case 'draftCommand':
      final cmd = nlu.command;
      final ok = switch (item.expectedCommandType) {
        'remove' => cmd is VoiceRemoveItemCommand,
        'clear' => cmd is VoiceClearDraftCommand,
        'replace' => cmd is VoiceReplaceQuantityCommand,
        'adjust' => cmd is VoiceAdjustQuantityCommand,
        _ => false,
      };
      if (!ok) {
        return 'cmd=${cmd.runtimeType}, expected=${item.expectedCommandType}';
      }
      return null;

    case 'ambiguous':
      return null;

    default:
      return 'Unsupported expectedIntent=${item.expectedIntent}';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 157 Group 1: Native PCM -> Denoiser -> Calibrator -> VAD -> Decoder & RAM Zeroing',
      () {
    late _AudioChannelHarness channelHarness;
    late Directory tempRoot;

    setUp(() async {
      channelHarness = _AudioChannelHarness()..install();
      tempRoot = await Directory.systemTemp.createTemp('billbench_p157_g1_');
    });

    tearDown(() async {
      channelHarness.uninstall();
      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test(
      'end-to-end MethodChannel PCM stream -> denoiser -> calibrated VAD -> decoder zeroes all RAM buffers and writes 0 audio files',
      () async {
        // Step 1: 3-second synthetic ceiling-fan ambient calibration (`Phase 155`).
        final calibrator = NoiseFloorCalibrator();
        final fanNoise = _SyntheticAudioGenerator.generateNoiseBurst(
          frameCount: 150, // 150 * 20ms = 3,000ms
          amplitude: 0.045,
          frequencyHz: 52.0,
        );
        calibrator.ingestPcmChunk(fanNoise);
        final calibrated = calibrator.finalize();
        expect(
          calibrated.profile,
          AmbientEnvironmentProfile.moderateFanTraffic,
        );

        final vadConfig = calibrated.applyTo(
          const VadConfig(
            silenceHangoverMs: 600,
            minSpeechFrames: 4,
            preRollMs: 120,
          ),
        );
        final decoder = _ScriptedVadDecoder(
          scriptedTranscripts: const <String>[
            'aadha kilo cheeni aur ek packet namak',
          ],
        );
        final denoiser = AudioDenoiser(
          config: const AudioDenoiserConfig(enableSpectralGate: true),
        );
        final probe = NativeAudioProbe(
          channel: _AudioChannelHarness.methodChannel,
        );
        final capture = MethodChannelAudioCapture(
          _AudioChannelHarness.methodChannel,
          const EventChannel(_AudioChannelHarness.eventChannelName),
          vadConfig.samplesPerFrame,
        );

        final controller = VadStreamController(
          config: vadConfig,
          audioCapture: capture,
          decoder: decoder,
          audioProbe: probe,
          denoiser: denoiser,
        );

        final segments = <VadSpeechSegment>[];
        final sub = controller.segmentStream.listen(segments.add);

        expect(await controller.startSession(), isTrue);
        expect(controller.phase, VadSessionPhase.listening);

        final telemetry = await controller.refreshAudioTelemetry();
        expect(telemetry, isNotNull);
        expect(telemetry!.capturing, isTrue);
        expect(telemetry.sampleRate, 16000);

        // Step 2: Emit fan-noisy speech frames with NaN/Inf/clipped samples & packet drops.
        final frames = _SyntheticAudioGenerator.generateUtteranceFrames(
          noiseProfile: _NoiseProfile.fan,
          simulatePacketLoss: true,
          injectCorruptSamples: true,
          speechFrames: 18,
          hangoverFrames: 36,
        );
        for (final frame in frames) {
          await channelHarness.emitPcmFrame(frame);
          await Future<void>.delayed(Duration.zero);
        }

        expect(segments.length, 1);
        expect(
          segments.single.transcript,
          'aadha kilo cheeni aur ek packet namak',
        );
        expect(segments.single.zeroedInRam, isTrue);
        expect(controller.peakBufferedSamples, greaterThan(0));

        // Every frame slice delivered to decoder must be scrubbed to 0.0 in RAM!
        for (final buf in decoder.receivedFrameBuffers) {
          expect(buf.every((double s) => s == 0.0), isTrue);
        }

        // Pause, resume, lifecycle background stop -> zero leaked PCM samples.
        await controller.pauseSession();
        expect(controller.phase, VadSessionPhase.paused);
        expect(controller.currentBufferedSamples, 0);

        controller.resumeSession();
        expect(controller.phase, VadSessionPhase.listening);

        await controller.handleLifecycleState(AppLifecycleState.paused);
        expect(controller.phase, VadSessionPhase.idle);
        expect(controller.currentBufferedSamples, 0);

        // Confirm 0 audio files written on disk.
        final audioFiles = tempRoot
            .listSync(recursive: true)
            .whereType<File>()
            .where((File f) =>
                f.path.endsWith('.wav') ||
                f.path.endsWith('.pcm') ||
                f.path.endsWith('.raw') ||
                f.path.endsWith('.aac'))
            .toList(growable: false);
        expect(audioFiles, isEmpty);

        await sub.cancel();
        await controller.disposeController();
      },
    );

    test(
      'OnDeviceSttEngine + SpeechRecognizerService sanitizes irregular chunks, scrubs RAM on cancel/error, and maps permission states',
      () async {
        final modelDir = await _createDummySherpaModelDir(tempRoot, 'hi_pack');
        final modelPaths = SherpaModelPaths.fromDirectory(modelDir.path);
        final backend = _ScriptedSherpaBackend(
          transcriptQueue: const <String>[
            '20 rupaye ki cheeni',
            'hold bill',
          ],
        );
        final capture = _TrackedInMemoryCapture();
        final sttEngine = OnDeviceSttEngine(
          modelPaths: modelPaths,
          backend: backend,
          audioCapture: capture,
          denoiser: AudioDenoiser(),
        );
        final service = SpeechRecognizerService(
          primaryEngine: sttEngine,
          fallbackEngine: _UnavailableOsDriver(),
          allowOsFallback: false,
        );

        expect(await service.startListening(localeId: 'hi_IN'), isTrue);
        expect(service.isListening, isTrue);
        expect(service.isOnlineFallbackActive, isFalse);
        expect(service.activePrivacyNotice, isNull);

        // Stream irregularly chunked speech + corrupted NaN/clipped values.
        final rawFrames = _SyntheticAudioGenerator.generateUtteranceFrames(
          noiseProfile: _NoiseProfile.market,
          simulatePacketLoss: true,
          injectCorruptSamples: true,
          speechFrames: 12,
          hangoverFrames: 4,
        );
        final irregularChunks =
            _SyntheticAudioGenerator.chunkIrregularly(rawFrames, chunkSize: 193);
        for (final chunk in irregularChunks) {
          capture.emit(chunk);
          await Future<void>.delayed(Duration.zero);
        }

        expect(sttEngine.activeBufferedSampleCount, greaterThan(0));
        final outcome = await service.stopListening();
        expect(outcome, isNotNull);
        expect(outcome!.transcript, '20 rupaye ki cheeni');
        expect(outcome.usedOnlineFallback, isFalse);
        expect(sttEngine.activeBufferedSampleCount, 0);

        // Cancel mid-stream zeroes all buffered samples immediately.
        expect(await service.startListening(localeId: 'mr_IN'), isTrue);
        capture.emit(rawFrames[5]);
        await Future<void>.delayed(Duration.zero);
        expect(sttEngine.activeBufferedSampleCount, greaterThan(0));

        await service.cancelListening();
        expect(service.status, SpeechEngineState.idle);
        expect(sttEngine.activeBufferedSampleCount, 0);

        // Stream capture error transitions cleanly and leaves 0 RAM samples.
        capture.nextStartError = const SpeechCaptureException(
          reason: SpeechCaptureFailureReason.audioBusy,
          message: 'Mic busy',
          code: 'audio_busy',
        );
        expect(await service.startListening(localeId: 'ta_IN'), isFalse);
        expect(service.status, SpeechEngineState.error);
        expect(sttEngine.activeBufferedSampleCount, 0);

        await service.disposeService();
      },
    );
  });

  group('Phase 157 Group 2: Locale Switches, Zero-Downtime Swaps & Barge-In Exclusion',
      () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('billbench_p157_g2_');
    });

    tearDown(() async {
      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test(
      'handles mid-session backend reconfiguration deferral, locale switching across 5 locales, and strict BargeInVoiceCoordinator mutual exclusion',
      () async {
        final dirA = await _createDummySherpaModelDir(tempRoot, 'pack_a');
        final dirB = await _createDummySherpaModelDir(tempRoot, 'pack_b');
        final pathsA = SherpaModelPaths.fromDirectory(dirA.path);
        final pathsB = SherpaModelPaths.fromDirectory(dirB.path);

        final capture = _TrackedInMemoryCapture();
        final vadDecoder = _ScriptedVadDecoder(
          scriptedTranscripts: const <String>[
            'aadha kilo cheeni',
            'पाव किलो साखर द्या',
            'அரை கிலோ சர்க்கரை கொடுங்க',
            'అర కిలో చక్కెర ఇవ్వండి',
            '2 kilo sugar',
          ],
        );
        final vadController = VadStreamController(
          config: const VadConfig(
            silenceHangoverMs: 400,
            minSpeechFrames: 3,
            preRollMs: 80,
          ),
          audioCapture: capture,
          decoder: vadDecoder,
          denoiser: AudioDenoiser(),
        );

        final osDriver = _ScriptedOsDriver('2 kilo chawal');
        final speechService = SpeechRecognizerService(
          primaryEngine: _UnavailableOsDriver(),
          fallbackEngine: osDriver,
          allowOsFallback: true,
        );

        final ttsDriver = _RecordingTtsDriver();
        final ttsService = CounterTtsService(
          driver: ttsDriver,
          isEnabled: () => true,
          resolveSpeechRate: () => 1.0,
          resolveLanguage: () => 'hi',
        );
        final coordinator = BargeInVoiceCoordinator(
          ttsService: ttsService,
          echoTailDelay: Duration.zero,
          suppressionPolicy: BargeInSuppressionPolicy.speechOnsetAndPushToTalk,
        );
        coordinator.attachVadController(vadController);
        coordinator.attachSpeechService(speechService);

        // Start VAD session and request deferred decoder swap while active.
        expect(await vadController.startSession(), isTrue);
        await vadController.updateDecoderPaths(pathsB);
        expect(vadController.phase, VadSessionPhase.listening);

        // Trigger speech onset & enqueue TTS confirmation while mic hears speech.
        final frames = _SyntheticAudioGenerator.generateUtteranceFrames(
          noiseProfile: _NoiseProfile.fan,
          simulatePacketLoss: true,
          speechFrames: 10,
          hangoverFrames: 24,
        );
        // Feed speech onset frames first.
        for (var i = 0; i < 8; i++) {
          capture.emit(frames[i]);
          await Future<void>.delayed(Duration.zero);
        }
        expect(vadController.phase, VadSessionPhase.speech);
        expect(coordinator.phase, VoiceChannelPhase.suppressedBySpeech);

        await coordinator.enqueueConfirmedLines(
          lines: const <CounterTtsLineItem>[
            CounterTtsLineItem(
              name: 'Sugar',
              qty: 500,
              unit: ProductUnit.kg,
              totalPaise: 2200,
            ),
          ],
          cartTotalPaise: 2200,
          language: 'hi',
        );
        // TTS must remain suppressed during active speech onset!
        expect(ttsDriver.spokenPhrases, isEmpty);

        // Finish trailing hangover -> VAD returns to listening -> TTS flushes.
        for (var i = 8; i < frames.length; i++) {
          capture.emit(frames[i]);
          await Future<void>.delayed(Duration.zero);
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(ttsDriver.spokenPhrases, isNotEmpty);
        expect(coordinator.telemetry.maxConcurrentViolations, 0);

        await vadController.stopSession();
        expect(vadController.currentBufferedSamples, 0);

        // Rapidly switch across 5 regional locales via SpeechRecognizerService.
        const locales = <String>[
          'hi_IN',
          'mr_IN',
          'ta_IN',
          'te_IN',
          'en_IN',
        ];
        for (final locale in locales) {
          expect(await speechService.startListening(localeId: locale), isTrue);
          // Request backend update mid-listening -> must defer until stop.
          speechService.updateBackendConfiguration(
            modelPaths: pathsA,
            preference: VoiceEnginePreference.forceOsFallback,
          );
          expect(speechService.isListening, isTrue);
          final outcome = await speechService.stopListening();
          expect(outcome?.usedOnlineFallback, isTrue);
          expect(outcome?.privacyNotice, isNotNull);
        }
        expect(osDriver.recordedLocales, locales);
        expect(coordinator.telemetry.maxConcurrentViolations, 0);

        await coordinator.disposeCoordinator();
        await vadController.disposeController();
        await speechService.disposeService();
      },
    );
  });

  group('Phase 157 Group 3: 600+ Utterance End-to-End Audio Pipeline Regression',
      () {
    test(
      '100% pass across 640 scripted utterances through PCM -> Denoiser -> VAD -> Decoder -> NLU/Macro with 0 leaked PCM buffers',
      () async {
        final fixtureFile = File('test/fixtures/voice_phrases_v4.json');
        expect(
          fixtureFile.existsSync(),
          isTrue,
          reason: 'Missing corpus fixture at test/fixtures/voice_phrases_v4.json',
        );

        final decoded =
            jsonDecode(fixtureFile.readAsStringSync()) as Map<String, dynamic>;
        final rawCases =
            (decoded['cases'] as List<dynamic>).cast<Map<String, dynamic>>();
        final cases =
            rawCases.map(_V4UtteranceCase.fromJson).toList(growable: false);
        expect(
          cases.length,
          greaterThanOrEqualTo(600),
          reason: 'Phase 157 requires >= 600 scripted utterances',
        );

        final catalog = _buildV4Catalog();
        final macroCartState = CartState(
          lines: <CartLineEntry>[
            CartLineEntry(
              lineId: 'l1',
              productId: 1,
              nameSnapshot: 'Sugar',
              unit: ProductUnit.kg,
              unitPricePaise: 4400,
              qty: 1000,
            ),
            CartLineEntry(
              lineId: 'l2',
              productId: 6,
              nameSnapshot: 'Toor Dal',
              unit: ProductUnit.kg,
              unitPricePaise: 14000,
              qty: 500,
            ),
            CartLineEntry(
              lineId: 'l3',
              productId: 8,
              nameSnapshot: 'Moong Dal',
              unit: ProductUnit.kg,
              unitPricePaise: 13000,
              qty: 500,
            ),
            CartLineEntry(
              lineId: 'l4',
              productId: 10,
              nameSnapshot: 'Dettol Soap',
              unit: ProductUnit.piece,
              unitPricePaise: 3800,
              qty: 2,
            ),
          ],
        );
        final macroParkedCarts = <ParkedCart>[
          ParkedCart(
            id: 'park_1',
            createdAt: '2026-12-30T10:00:00.000Z',
            customerNameSnapshot: 'Ramesh Verma',
            items: const <ParkedCartItem>[
              ParkedCartItem(
                productId: 1,
                nameSnapshot: 'Sugar',
                unit: ProductUnit.kg,
                unitPricePaise: 4400,
                qty: 1000,
              ),
            ],
          ),
          ParkedCart(
            id: 'park_2',
            createdAt: '2026-12-30T10:15:00.000Z',
            customerNameSnapshot: 'Amit Sharma',
            items: const <ParkedCartItem>[
              ParkedCartItem(
                productId: 2,
                nameSnapshot: 'Basmati Rice',
                unit: ProductUnit.kg,
                unitPricePaise: 8000,
                qty: 2000,
              ),
            ],
          ),
        ];

        final capture = _TrackedInMemoryCapture();
        final decoder = _ScriptedVadDecoder(
          scriptedTranscripts: cases.map((c) => c.utterance).toList(),
        );
        final vadController = VadStreamController(
          config: const VadConfig(
            speechRmsThreshold: 0.025,
            snrTriggerMultiplier: 2.0,
            minSpeechFrames: 3,
            silenceHangoverMs: 360,
            preRollMs: 60,
          ),
          audioCapture: capture,
          decoder: decoder,
          denoiser: AudioDenoiser(
            config: const AudioDenoiserConfig(enableSpectralGate: true),
          ),
        );

        final emittedSegments = <VadSpeechSegment>[];
        final segSub = vadController.segmentStream.listen(emittedSegments.add);
        expect(await vadController.startSession(), isTrue);

        // Precompute representative synthetic audio frame templates by noise + packet-loss
        // profile so streaming 640 utterances through Denoiser + VAD runs fast and deterministically.
        final templateCache = <String, List<Float32List>>{};
        List<Float32List> framesFor(_V4UtteranceCase item) {
          final key = '${item.simulatedNoiseProfile}_${item.simulatePacketLoss}';
          return templateCache.putIfAbsent(
            key,
            () => _SyntheticAudioGenerator.generateUtteranceFrames(
              noiseProfile: _NoiseProfile.parse(item.simulatedNoiseProfile),
              simulatePacketLoss: item.simulatePacketLoss,
              speechFrames: 12,
              hangoverFrames: 22,
            ),
          );
        }

        final failures = <String>[];
        final sw = Stopwatch()..start();

        for (var i = 0; i < cases.length; i++) {
          final item = cases[i];
          final beforeCount = emittedSegments.length;
          final template = framesFor(item);
          for (final frame in template) {
            await vadController.ingestPcmChunk(Float32List.fromList(frame));
          }

          if (emittedSegments.length != beforeCount + 1) {
            failures.add(
              '${item.id} [${item.language}/${item.category}] VAD failed to segment utterance (segments=${emittedSegments.length - beforeCount})',
            );
            continue;
          }

          final seg = emittedSegments.last;
          if (!seg.zeroedInRam) {
            failures.add('${item.id} segment not marked zeroedInRam');
            continue;
          }

          final evalError = _evaluateV4Transcript(
            item,
            seg.transcript,
            catalog,
            macroCartState,
            macroParkedCarts,
          );
          if (evalError != null) {
            failures.add(
              '${item.id} [${item.language}/${item.category}] "${item.utterance}" -> $evalError',
            );
          }
        }

        await vadController.stopSession();
        sw.stop();

        expect(
          failures,
          isEmpty,
          reason:
              '${failures.length}/${cases.length} failed:\n${failures.take(20).join("\n")}',
        );
        expect(emittedSegments.length, cases.length);
        expect(vadController.currentBufferedSamples, 0);
        for (final buf in decoder.receivedFrameBuffers) {
          expect(buf.every((double s) => s == 0.0), isTrue);
        }
        expect(
          sw.elapsedMilliseconds,
          lessThan(30000),
          reason: '640-utterance audio pipeline exceeded 30s budget',
        );

        await segSub.cancel();
        await vadController.disposeController();
      },
    );
  });

  group('Phase 157 Group 4: End-to-End VoiceDraftSheet & ContinuousVoiceBar Staging',
      () {
    late AppDatabase db;
    late ProductRepository productRepo;
    late Directory tempRoot;
    late Directory sherpaModelDir;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('billbench_p157_g4_');
      sherpaModelDir = await _createDummySherpaModelDir(tempRoot, 'sherpa');
      db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      await ShopRepository(
        db: db,
        pinHasher: PinHasher(iterations: 1000),
      ).saveInitialSetup(
        name: 'Sharma Kirana',
        language: 'hi',
        pin: '1234',
      );
      productRepo = ProductRepository(db: db);

      final sugar = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Sugar',
          localName: 'चीनी',
          unit: ProductUnit.kg,
          pricePaise: 4400,
        ),
      );
      await productRepo.addAlias(
        productId: sugar.id,
        alias: 'cheeni',
        language: 'hi',
      );

      final toor = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Toor Dal',
          localName: 'तूर दाल',
          unit: ProductUnit.kg,
          pricePaise: 14000,
        ),
      );
      await productRepo.addAlias(
        productId: toor.id,
        alias: 'toor dal',
        language: 'hi',
      );

      final salt = await productRepo.upsertProduct(
        const ProductUpsertInput(
          name: 'Tata Salt',
          localName: 'नमक',
          unit: ProductUnit.piece,
          pricePaise: 2800,
        ),
      );
      await productRepo.addAlias(
        productId: salt.id,
        alias: 'namak',
        language: 'hi',
      );
    });

    tearDown(() async {
      await db.close();
      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
    });

    testWidgets(
      'audio frames -> OnDeviceSttEngine -> SpeechRecognizerService -> VoiceDraftSheet stages drafts without mutating cart until Confirm and scrubs RAM on close',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final capture = _TrackedInMemoryCapture();
        final backend = _ScriptedSherpaBackend(
          transcriptQueue: const <String>[
            'aadha kilo cheeni aur 20 rupaye ki toor dal',
          ],
        );
        final sttEngine = OnDeviceSttEngine(
          modelPaths: SherpaModelPaths.fromDirectory(sherpaModelDir.path),
          backend: backend,
          audioCapture: capture,
          denoiser: AudioDenoiser(),
        );
        final speechService = SpeechRecognizerService(
          primaryEngine: sttEngine,
          fallbackEngine: _UnavailableOsDriver(),
          allowOsFallback: false,
        );
        final ttsDriver = _RecordingTtsDriver();
        final coordinator = BargeInVoiceCoordinator(
          ttsService: CounterTtsService(
            driver: ttsDriver,
            isEnabled: () => true,
            resolveSpeechRate: () => 1.0,
            resolveLanguage: () => 'hi',
          ),
          echoTailDelay: Duration.zero,
        );

        addTearDown(coordinator.disposeCoordinator);
        addTearDown(speechService.disposeService);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              shopConfiguredProvider.overrideWithValue(true),
              speechRecognizerServiceProvider.overrideWithValue(speechService),
              bargeInVoiceCoordinatorProvider.overrideWithValue(coordinator),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              onGenerateRoute: AppRouter.onGenerateRoute,
              home: const BillingScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(BillingScreen)),
        );

        // Open VoiceDraftSheet & begin push-to-talk capture.
        await tester.tap(find.byKey(const ValueKey<String>('billing_mic_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('voice_draft_sheet')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey<String>('voice_mic_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(speechService.isListening, isTrue);

        // Stream PCM frames with packet loss & NaN corruption through the pipeline.
        final frames = _SyntheticAudioGenerator.generateUtteranceFrames(
          noiseProfile: _NoiseProfile.fan,
          simulatePacketLoss: true,
          injectCorruptSamples: true,
          speechFrames: 10,
          hangoverFrames: 2,
        );
        for (final f in frames) {
          capture.emit(f);
          await tester.pump();
        }
        expect(sttEngine.activeBufferedSampleCount, greaterThan(0));

        // Stop mic -> parses 2 draft cards into VoiceDraftSheet, cart stays empty!
        await tester.tap(find.byKey(const ValueKey<String>('voice_mic_btn')));
        await tester.pump();
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pumpAndSettle();
        expect(speechService.status, SpeechEngineState.idle);

        expect(
          find.byKey(const ValueKey<String>('voice_draft_card_0')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('voice_draft_card_1')),
          findsOneWidget,
        );
        expect(container.read(cartProvider).isEmpty, isTrue);
        expect(sttEngine.activeBufferedSampleCount, 0);

        // Explicit Confirm commits exact integer paise / grams into CartNotifier.
        await tester.tap(
          find.byKey(const ValueKey<String>('voice_draft_confirm_btn')),
        );
        await tester.pumpAndSettle();

        final cart = container.read(cartProvider);
        expect(cart.lines.length, 2);
        expect(cart.lines[0].nameSnapshot, 'Sugar');
        expect(cart.lines[0].qty, 500);
        expect(cart.lines[0].lineTotalPaise, 2200);
        expect(cart.lines[1].nameSnapshot, 'Toor Dal');
        expect(cart.lines[1].isBudgetLocked, isTrue);
        expect(cart.lines[1].lineTotalPaise, 2000);
        expect(coordinator.telemetry.maxConcurrentViolations, 0);
        expect(sttEngine.activeBufferedSampleCount, 0);
      },
    );

    testWidgets(
      'audio frames -> AudioDenoiser -> VadStreamController -> ContinuousVoiceBar stages drafts & zeroes RAM on stop',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final capture = _TrackedInMemoryCapture();
        final decoder = _ScriptedVadDecoder(
          scriptedTranscripts: const <String>[
            'aadha kilo cheeni aur 2 packet namak',
          ],
        );
        final vadController = VadStreamController(
          config: const VadConfig(
            speechRmsThreshold: 0.025,
            snrTriggerMultiplier: 2.0,
            minSpeechFrames: 3,
            silenceHangoverMs: 360,
            preRollMs: 60,
          ),
          audioCapture: capture,
          decoder: decoder,
          denoiser: AudioDenoiser(
            config: const AudioDenoiserConfig(enableSpectralGate: true),
          ),
        );
        final ttsDriver = _RecordingTtsDriver();
        final coordinator = BargeInVoiceCoordinator(
          ttsService: CounterTtsService(
            driver: ttsDriver,
            isEnabled: () => true,
            resolveSpeechRate: () => 1.0,
            resolveLanguage: () => 'hi',
          ),
          echoTailDelay: Duration.zero,
        );

        addTearDown(coordinator.disposeCoordinator);
        addTearDown(vadController.disposeController);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              shopConfiguredProvider.overrideWithValue(true),
              vadStreamControllerProvider.overrideWithValue(vadController),
              bargeInVoiceCoordinatorProvider.overrideWithValue(coordinator),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: ContinuousVoiceBar(
                  controller: vadController,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(ContinuousVoiceBar)),
        );

        // Start hands-free VAD session via UI button.
        await tester.tap(
          find.byKey(const ValueKey<String>('continuous_voice_toggle_btn')),
        );
        await tester.pumpAndSettle();
        expect(vadController.phase, VadSessionPhase.listening);

        // Stream PCM frames with market noise & packet loss.
        final frames = _SyntheticAudioGenerator.generateUtteranceFrames(
          noiseProfile: _NoiseProfile.market,
          simulatePacketLoss: true,
          speechFrames: 12,
          hangoverFrames: 22,
        );
        for (final f in frames) {
          capture.emit(f);
          await tester.pump();
        }
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pumpAndSettle();

        expect(vadController.segments.length, 1);
        // Both items must be staged for explicit confirmation; cart remains empty.
        expect(
          find.byKey(const ValueKey<String>('vad_confirm_all_btn')),
          findsOneWidget,
        );
        expect(find.text('Confirm All (2)'), findsOneWidget);
        expect(container.read(cartProvider).isEmpty, isTrue);

        // Tap Confirm All -> commits lines to CartNotifier and enqueues TTS confirmation.
        await tester.tap(
          find.byKey(const ValueKey<String>('vad_confirm_all_btn')),
        );
        await tester.pumpAndSettle();

        final cart = container.read(cartProvider);
        expect(cart.lines.length, 2);
        expect(cart.lines[0].nameSnapshot, 'Sugar');
        expect(cart.lines[0].qty, 500);
        expect(cart.lines[1].nameSnapshot, 'Tata Salt');
        expect(cart.lines[1].qty, 2);
        expect(ttsDriver.spokenPhrases, isNotEmpty);
        expect(coordinator.telemetry.maxConcurrentViolations, 0);

        // Stop hands-free session via UI toggle and verify 0 leaked PCM samples.
        await tester.tap(
          find.byKey(const ValueKey<String>('continuous_voice_toggle_btn')),
        );
        await tester.pumpAndSettle();
        expect(vadController.phase, VadSessionPhase.idle);
        expect(vadController.currentBufferedSamples, 0);
        for (final buf in decoder.receivedFrameBuffers) {
          expect(buf.every((double s) => s == 0.0), isTrue);
        }
      },
    );
  });
}
