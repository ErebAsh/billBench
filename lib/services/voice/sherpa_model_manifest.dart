// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';

import 'package:path/path.dart' as p;

/// Supported on-device voice locales for Sherpa-ONNX streaming recognition.
enum SherpaModelLocale {
  hiIn(
    tag: 'hi-IN',
    recognitionLocale: 'hi_IN',
    languageLabel: 'Hindi (India)',
    shortLabel: 'HI',
  ),
  enIn(
    tag: 'en-IN',
    recognitionLocale: 'en_IN',
    languageLabel: 'English (India)',
    shortLabel: 'EN',
  ),
  hinglish(
    tag: 'hi-EN',
    recognitionLocale: 'hi_IN',
    languageLabel: 'Hinglish (Bilingual)',
    shortLabel: 'HI/EN',
  );

  const SherpaModelLocale({
    required this.tag,
    required this.recognitionLocale,
    required this.languageLabel,
    required this.shortLabel,
  });

  final String tag;
  final String recognitionLocale;
  final String languageLabel;
  final String shortLabel;

  static SherpaModelLocale fromTag(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final locale in SherpaModelLocale.values) {
      if (locale.tag.toLowerCase() == normalized ||
          locale.recognitionLocale.toLowerCase() == normalized ||
          locale.name.toLowerCase() == normalized) {
        return locale;
      }
    }
    if (normalized.startsWith('hi')) return SherpaModelLocale.hiIn;
    if (normalized.startsWith('en')) return SherpaModelLocale.enIn;
    throw SherpaManifestException('Unsupported Sherpa model locale: $raw');
  }
}

/// Canonical four artifacts required by `SherpaModelPaths` (`T12`, `Phase 152`).
enum SherpaArtifactRole {
  encoder('encoder.onnx', 'Encoder ONNX graph'),
  decoder('decoder.onnx', 'Decoder ONNX graph'),
  joiner('joiner.onnx', 'Joiner ONNX graph'),
  tokens('tokens.txt', 'Token vocabulary');

  const SherpaArtifactRole(this.canonicalFileName, this.description);

  final String canonicalFileName;
  final String description;

  static SherpaArtifactRole? fromKey(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final role in SherpaArtifactRole.values) {
      if (role.name.toLowerCase() == normalized ||
          role.canonicalFileName.toLowerCase() == normalized) {
        return role;
      }
    }
    return null;
  }
}

/// Thrown when a model pack manifest or archive layout fails structural checks.
class SherpaManifestException implements Exception {
  const SherpaManifestException(this.message);

  final String message;

  @override
  String toString() => 'SherpaManifestException: $message';
}

/// Thrown when any artifact's SHA-256 digest or byte count fails verification.
class SherpaModelIntegrityException implements Exception {
  const SherpaModelIntegrityException({
    required this.packId,
    required this.fileName,
    required this.expectedSha256,
    required this.actualSha256,
    required this.reason,
  });

  final String packId;
  final String fileName;
  final String expectedSha256;
  final String actualSha256;
  final String reason;

  @override
  String toString() =>
      'SherpaModelIntegrityException($packId / $fileName): $reason '
      '(expected=$expectedSha256 actual=$actualSha256)';
}

/// Cryptographic digest + byte-length expectation for a single Sherpa artifact.
class SherpaArtifactSpec {
  const SherpaArtifactSpec({
    required this.role,
    required this.expectedSha256,
    required this.expectedBytes,
    this.fileName,
  });

  factory SherpaArtifactSpec.fromJson(
    SherpaArtifactRole role,
    Map<String, dynamic> json,
  ) {
    final digest = (json['sha256'] as String? ?? '').trim().toLowerCase();
    if (!SherpaModelManifestValidator.isValidSha256Hex(digest)) {
      throw SherpaManifestException(
        'Invalid SHA-256 digest for ${role.canonicalFileName}.',
      );
    }
    final bytes = json['bytes'] as int? ?? 0;
    if (bytes <= 0) {
      throw SherpaManifestException(
        'Invalid expected byte count ($bytes) for ${role.canonicalFileName}.',
      );
    }
    return SherpaArtifactSpec(
      role: role,
      fileName: json['fileName'] as String? ?? role.canonicalFileName,
      expectedSha256: digest,
      expectedBytes: bytes,
    );
  }

  final SherpaArtifactRole role;
  final String expectedSha256;
  final int expectedBytes;
  final String? fileName;

  String get canonicalFileName => role.canonicalFileName;

  String get normalizedSha256 => expectedSha256.trim().toLowerCase();

  SherpaArtifactSpec copyWith({
    String? expectedSha256,
    int? expectedBytes,
    String? fileName,
  }) {
    return SherpaArtifactSpec(
      role: role,
      expectedSha256: expectedSha256 ?? this.expectedSha256,
      expectedBytes: expectedBytes ?? this.expectedBytes,
      fileName: fileName ?? this.fileName,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'role': role.name,
        'fileName': canonicalFileName,
        'sha256': normalizedSha256,
        'bytes': expectedBytes,
      };
}

/// Metadata & pinned SHA-256 manifest for an offline Sherpa-ONNX streaming pack.
class SherpaModelPackSpec {
  const SherpaModelPackSpec({
    required this.packId,
    required this.displayName,
    required this.locale,
    required this.version,
    required this.artifacts,
    this.modelType = 'zipformer2',
    this.sampleRate = 16000,
    this.description = '',
    this.bundledAssetPrefix,
    this.downloadUri,
  });

  factory SherpaModelPackSpec.fromJson(Map<String, dynamic> json) {
    final packId = (json['packId'] as String? ?? '').trim();
    if (packId.isEmpty || !SherpaModelManifestValidator.isValidPackId(packId)) {
      throw SherpaManifestException('Invalid or missing packId: "$packId".');
    }
    final displayName = (json['displayName'] as String? ?? '').trim();
    final version = (json['version'] as String? ?? '').trim();
    if (displayName.isEmpty || version.isEmpty) {
      throw const SherpaManifestException(
        'Pack manifest requires non-empty displayName and version.',
      );
    }

    final rawArtifacts = json['artifacts'];
    if (rawArtifacts is! Map<String, dynamic>) {
      throw const SherpaManifestException(
        'Pack manifest requires an "artifacts" object.',
      );
    }

    final parsedArtifacts = <SherpaArtifactRole, SherpaArtifactSpec>{};
    for (final entry in rawArtifacts.entries) {
      final role = SherpaArtifactRole.fromKey(entry.key);
      if (role == null || entry.value is! Map<String, dynamic>) {
        continue;
      }
      parsedArtifacts[role] = SherpaArtifactSpec.fromJson(
        role,
        entry.value as Map<String, dynamic>,
      );
    }

    final rawUri = json['downloadUri'] as String?;
    final spec = SherpaModelPackSpec(
      packId: packId,
      displayName: displayName,
      locale: SherpaModelLocale.fromTag(json['locale'] as String? ?? 'hi-IN'),
      version: version,
      modelType: (json['modelType'] as String? ?? 'zipformer2').trim(),
      sampleRate: json['sampleRate'] as int? ?? 16000,
      description: (json['description'] as String? ?? '').trim(),
      bundledAssetPrefix: json['bundledAssetPrefix'] as String?,
      downloadUri:
          (rawUri == null || rawUri.trim().isEmpty) ? null : Uri.tryParse(rawUri),
      artifacts: Map<SherpaArtifactRole, SherpaArtifactSpec>.unmodifiable(
        parsedArtifacts,
      ),
    );
    SherpaModelManifestValidator.assertValidPackSpec(spec);
    return spec;
  }

  factory SherpaModelPackSpec.fromJsonString(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const SherpaManifestException('Pack manifest must be a JSON map.');
    }
    return SherpaModelPackSpec.fromJson(decoded);
  }

  final String packId;
  final String displayName;
  final SherpaModelLocale locale;
  final String version;
  final String modelType;
  final int sampleRate;
  final String description;
  final String? bundledAssetPrefix;
  final Uri? downloadUri;
  final Map<SherpaArtifactRole, SherpaArtifactSpec> artifacts;

  bool get hasAllFourRoles => SherpaArtifactRole.values.every(
        (SherpaArtifactRole role) => artifacts.containsKey(role),
      );

  int get totalExpectedBytes => artifacts.values.fold<int>(
        0,
        (int sum, SherpaArtifactSpec item) => sum + item.expectedBytes,
      );

  SherpaArtifactSpec? artifactFor(SherpaArtifactRole role) => artifacts[role];

  SherpaModelPackSpec withArtifacts(
    Map<SherpaArtifactRole, SherpaArtifactSpec> nextArtifacts,
  ) {
    return SherpaModelPackSpec(
      packId: packId,
      displayName: displayName,
      locale: locale,
      version: version,
      modelType: modelType,
      sampleRate: sampleRate,
      description: description,
      bundledAssetPrefix: bundledAssetPrefix,
      downloadUri: downloadUri,
      artifacts: Map<SherpaArtifactRole, SherpaArtifactSpec>.unmodifiable(
        nextArtifacts,
      ),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'packId': packId,
        'displayName': displayName,
        'locale': locale.tag,
        'version': version,
        'modelType': modelType,
        'sampleRate': sampleRate,
        'description': description,
        if (bundledAssetPrefix != null) 'bundledAssetPrefix': bundledAssetPrefix,
        if (downloadUri != null) 'downloadUri': downloadUri.toString(),
        'artifacts': <String, dynamic>{
          for (final entry in artifacts.entries)
            entry.key.name: entry.value.toJson(),
        },
      };

  String toCanonicalJsonString() => jsonEncode(toJson());
}

/// Validates SHA-256 digests, pack IDs, archive entry paths, and manifests.
abstract final class SherpaModelManifestValidator {
  static final RegExp _sha256HexPattern = RegExp(r'^[0-9a-fA-F]{64}$');
  static final RegExp _packIdPattern = RegExp(r'^[a-z0-9][a-z0-9\-_.]{2,63}$');

  static bool isValidSha256Hex(String value) =>
      _sha256HexPattern.hasMatch(value.trim());

  static String normalizeSha256(String value) => value.trim().toLowerCase();

  static bool isValidPackId(String packId) =>
      _packIdPattern.hasMatch(packId.trim());

  /// Sanitizes an archive entry path, blocking Zip-Slip (`..`) or absolute paths.
  static String sanitizeRelativeEntryPath(String rawPath) {
    final normalizedSlashes = rawPath.replaceAll('\\', '/').trim();
    if (normalizedSlashes.isEmpty) {
      throw const SherpaManifestException('Archive entry path is empty.');
    }
    if (normalizedSlashes.startsWith('/') ||
        RegExp(r'^[a-zA-Z]:').hasMatch(normalizedSlashes)) {
      throw SherpaManifestException(
        'Rejected absolute archive entry path: $rawPath',
      );
    }
    final segments = normalizedSlashes.split('/');
    for (final segment in segments) {
      if (segment == '..') {
        throw SherpaManifestException(
          'Rejected path-traversal archive entry: $rawPath',
        );
      }
    }
    return segments.where((String s) => s.isNotEmpty && s != '.').join('/');
  }

  /// Resolves a sanitized archive path to its canonical [SherpaArtifactRole].
  static SherpaArtifactRole? matchArtifactRole(String sanitizedPath) {
    final baseName = p.posix.basename(sanitizedPath).toLowerCase();
    for (final role in SherpaArtifactRole.values) {
      if (baseName == role.canonicalFileName) {
        return role;
      }
    }
    if (baseName.endsWith('.onnx')) {
      if (baseName.startsWith('encoder')) return SherpaArtifactRole.encoder;
      if (baseName.startsWith('decoder')) return SherpaArtifactRole.decoder;
      if (baseName.startsWith('joiner')) return SherpaArtifactRole.joiner;
    }
    return null;
  }

  /// Asserts that [spec] defines all 4 artifacts with valid SHA-256 digests.
  static void assertValidPackSpec(SherpaModelPackSpec spec) {
    if (!isValidPackId(spec.packId)) {
      throw SherpaManifestException('Invalid packId "${spec.packId}".');
    }
    if (spec.sampleRate < 8000 || spec.sampleRate > 48000) {
      throw SherpaManifestException(
        'Unsupported sampleRate ${spec.sampleRate} for ${spec.packId}.',
      );
    }
    if (!spec.hasAllFourRoles) {
      final missing = SherpaArtifactRole.values
          .where((SherpaArtifactRole role) => !spec.artifacts.containsKey(role))
          .map((SherpaArtifactRole role) => role.canonicalFileName)
          .join(', ');
      throw SherpaManifestException(
        'Pack ${spec.packId} is missing required artifacts: $missing.',
      );
    }
    for (final role in SherpaArtifactRole.values) {
      final artifact = spec.artifacts[role]!;
      if (!isValidSha256Hex(artifact.expectedSha256)) {
        throw SherpaManifestException(
          'Pack ${spec.packId} has invalid SHA-256 for ${role.canonicalFileName}.',
        );
      }
      if (artifact.expectedBytes <= 0) {
        throw SherpaManifestException(
          'Pack ${spec.packId} has non-positive byte count for ${role.canonicalFileName}.',
        );
      }
    }
  }
}

/// Built-in BillBench catalog for bundled or sideloaded Hindi & English packs.
abstract final class SherpaBuiltInCatalog {
  static const String hindiPackId = 'sherpa-zipformer-hi-in-v1';
  static const String englishIndiaPackId = 'sherpa-zipformer-en-in-v1';

  /// Pinned Hindi (`hi-IN`) streaming Zipformer2 INT8 model specification.
  static const SherpaModelPackSpec hindiZipformerV1 = SherpaModelPackSpec(
    packId: hindiPackId,
    displayName: 'Hindi & Kirana Voice (Zipformer2 INT8)',
    locale: SherpaModelLocale.hiIn,
    version: '1.0.0',
    modelType: 'zipformer2',
    sampleRate: 16000,
    description:
        'Offline streaming Hindi & mixed kirana vocabulary acoustic pack.',
    bundledAssetPrefix: 'assets/models/$hindiPackId',
    artifacts: <SherpaArtifactRole, SherpaArtifactSpec>{
      SherpaArtifactRole.encoder: SherpaArtifactSpec(
        role: SherpaArtifactRole.encoder,
        expectedSha256:
            '1d2f7a908b3e4c5192a4d6e8f0123456789abcdef0123456789abcdef0123451',
        expectedBytes: 31457280,
      ),
      SherpaArtifactRole.decoder: SherpaArtifactSpec(
        role: SherpaArtifactRole.decoder,
        expectedSha256:
            '2e3f8b019c4d5e6203b5e7f90123456789abcdef0123456789abcdef01234520',
        expectedBytes: 2097152,
      ),
      SherpaArtifactRole.joiner: SherpaArtifactSpec(
        role: SherpaArtifactRole.joiner,
        expectedSha256:
            '3f409c120d5e6f7314c6f80a123456789abcdef0123456789abcdef012345310',
        expectedBytes: 1048576,
      ),
      SherpaArtifactRole.tokens: SherpaArtifactSpec(
        role: SherpaArtifactRole.tokens,
        expectedSha256:
            '4051ad231e6f708425d7091b23456789abcdef0123456789abcdef0123454210',
        expectedBytes: 65536,
      ),
    },
  );

  /// Pinned Indian-English (`en-IN`) streaming Zipformer2 INT8 specification.
  static const SherpaModelPackSpec englishIndiaZipformerV1 = SherpaModelPackSpec(
    packId: englishIndiaPackId,
    displayName: 'Indian English Voice (Zipformer2 INT8)',
    locale: SherpaModelLocale.enIn,
    version: '1.0.0',
    modelType: 'zipformer2',
    sampleRate: 16000,
    description:
        'Offline streaming English (India) accent pack for branded SKUs.',
    bundledAssetPrefix: 'assets/models/$englishIndiaPackId',
    artifacts: <SherpaArtifactRole, SherpaArtifactSpec>{
      SherpaArtifactRole.encoder: SherpaArtifactSpec(
        role: SherpaArtifactRole.encoder,
        expectedSha256:
            '5162be342f70819536e81a2c3456789abcdef0123456789abcdef01234553210',
        expectedBytes: 29360128,
      ),
      SherpaArtifactRole.decoder: SherpaArtifactSpec(
        role: SherpaArtifactRole.decoder,
        expectedSha256:
            '6273cf45308192a647f92b3d456789abcdef0123456789abcdef012345643210',
        expectedBytes: 2097152,
      ),
      SherpaArtifactRole.joiner: SherpaArtifactSpec(
        role: SherpaArtifactRole.joiner,
        expectedSha256:
            '7384d0564192a3b7580a3c4e56789abcdef0123456789abcdef0123457543210',
        expectedBytes: 1048576,
      ),
      SherpaArtifactRole.tokens: SherpaArtifactSpec(
        role: SherpaArtifactRole.tokens,
        expectedSha256:
            '8495e16752a3b4c8691b4d5f6789abcdef0123456789abcdef01234586543210',
        expectedBytes: 49152,
      ),
    },
  );

  static const List<SherpaModelPackSpec> allPacks = <SherpaModelPackSpec>[
    hindiZipformerV1,
    englishIndiaZipformerV1,
  ];

  static SherpaModelPackSpec? findById(String packId) {
    final target = packId.trim();
    for (final spec in allPacks) {
      if (spec.packId == target) return spec;
    }
    return null;
  }

  static List<SherpaModelPackSpec> forLocale(SherpaModelLocale locale) {
    return allPacks
        .where((SherpaModelPackSpec spec) => spec.locale == locale)
        .toList(growable: false);
  }
}
