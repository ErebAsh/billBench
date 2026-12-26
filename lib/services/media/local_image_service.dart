// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef AppSupportDirectoryProvider = Future<Directory> Function();
typedef ThumbnailEncoder = Future<Uint8List> Function(
  Uint8List rawBytes, {
  required int maxDimension,
});

/// Shared Riverpod provider for resizing and persisting local product thumbnails.
final localImageServiceProvider = Provider<LocalImageService>((Ref ref) {
  return LocalImageService(clock: ref.watch(appClockProvider));
});

/// Resizes and stores product thumbnails inside app-private storage so catalog
/// scrolling stays lightweight on 2–3 GB RAM phones (`F2`).
class LocalImageService {
  LocalImageService({
    AppSupportDirectoryProvider? directoryProvider,
    ThumbnailEncoder? encoder,
    this.clock = const SystemClock(),
    this.maxDimension = defaultMaxDimension,
    Random? random,
  })  : _directoryProvider = directoryProvider ?? getApplicationSupportDirectory,
        _encoder = encoder ?? encodeThumbnailPng,
        _random = random ?? Random.secure();

  static const String thumbnailsSubdir = 'product_images';
  static const int defaultMaxDimension = 256;

  final AppSupportDirectoryProvider _directoryProvider;
  final ThumbnailEncoder _encoder;
  final AppClock clock;
  final int maxDimension;
  final Random _random;

  /// Encodes [rawBytes] into a compact PNG resized to fit within [maxDimension].
  static Future<Uint8List> encodeThumbnailPng(
    Uint8List rawBytes, {
    required int maxDimension,
  }) async {
    if (rawBytes.isEmpty) {
      throw const ValidationFailure('Selected image file is empty.');
    }

    ui.Codec? probeCodec;
    ui.Image? probeImage;
    ui.Codec? scaledCodec;
    ui.Image? scaledImage;

    try {
      probeCodec = await ui.instantiateImageCodec(rawBytes);
      final probeFrame = await probeCodec.getNextFrame();
      probeImage = probeFrame.image;

      final width = probeImage.width;
      final height = probeImage.height;
      if (width <= 0 || height <= 0) {
        throw const StorageFailure('Invalid image dimensions.');
      }

      final ui.Image outputImage;
      if (width <= maxDimension && height <= maxDimension) {
        outputImage = probeImage;
      } else {
        final int? targetWidth = width >= height ? maxDimension : null;
        final int? targetHeight = height > width ? maxDimension : null;
        scaledCodec = await ui.instantiateImageCodec(
          rawBytes,
          targetWidth: targetWidth,
          targetHeight: targetHeight,
        );
        final scaledFrame = await scaledCodec.getNextFrame();
        scaledImage = scaledFrame.image;
        outputImage = scaledImage;
      }

      final encoded = await outputImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (encoded == null) {
        throw const StorageFailure('Failed to encode product thumbnail.');
      }
      return encoded.buffer.asUint8List();
    } on AppFailure {
      rethrow;
    } catch (error) {
      throw StorageFailure(
        'Could not process the selected product image.',
        cause: error,
      );
    } finally {
      scaledImage?.dispose();
      scaledCodec?.dispose();
      probeImage?.dispose();
      probeCodec?.dispose();
    }
  }

  /// Resizes [sourceFile] and writes the thumbnail into app-private storage.
  Future<String> saveProductThumbnailFromFile(File sourceFile) async {
    final bool exists;
    try {
      exists = sourceFile.existsSync();
    } catch (error) {
      throw StorageFailure('Could not access image file.', cause: error);
    }
    if (!exists) {
      throw const StorageFailure('Selected image file does not exist.');
    }

    final Uint8List rawBytes;
    try {
      rawBytes = await sourceFile.readAsBytes();
    } catch (error) {
      throw StorageFailure('Could not read image file.', cause: error);
    }
    return saveProductThumbnailBytes(rawBytes);
  }

  /// Resizes [rawBytes] and writes the thumbnail into app-private storage.
  Future<String> saveProductThumbnailBytes(Uint8List rawBytes) async {
    final pngBytes = await _encoder(rawBytes, maxDimension: maxDimension);
    final imagesDir = await _ensureImagesDirectory();
    final timestamp = clock.now().millisecondsSinceEpoch;
    final nonce = _random.nextInt(0x100000).toRadixString(16).padLeft(5, '0');
    final targetPath = p.join(imagesDir.path, 'prod_${timestamp}_$nonce.png');

    try {
      final outFile = File(targetPath);
      await outFile.writeAsBytes(pngBytes, flush: true);
      return outFile.path;
    } catch (error) {
      throw StorageFailure('Could not save product thumbnail.', cause: error);
    }
  }

  /// Deletes [path] only if it resides inside app-owned `product_images/`.
  Future<void> deleteThumbnailIfOwned(String? path) async {
    final trimmed = path?.trim();
    if (trimmed == null || trimmed.isEmpty) return;

    try {
      final rootDir = await _directoryProvider();
      final imagesPath = p.normalize(p.join(rootDir.path, thumbnailsSubdir));
      final candidatePath = p.normalize(trimmed);
      if (!p.isWithin(imagesPath, candidatePath)) return;

      final file = File(candidatePath);
      if (file.existsSync()) {
        await file.delete();
      }
    } catch (_) {
      // Non-fatal cleanup: keep product save/edit resilient if OS blocks delete.
    }
  }

  Future<Directory> _ensureImagesDirectory() async {
    try {
      final root = await _directoryProvider();
      final dir = Directory(p.join(root.path, thumbnailsSubdir));
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      return dir;
    } catch (error) {
      throw StorageFailure(
        'Could not prepare product image storage.',
        cause: error,
      );
    }
  }
}
