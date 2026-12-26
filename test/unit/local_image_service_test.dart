// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/services/media/local_image_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Future<Uint8List> _createSolidPngBytes({
  required int width,
  required int height,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final paint = ui.Paint()..color = const Color(0xFF047857);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    paint,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return byteData!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempRoot;
  late LocalImageService service;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('billbench_img_test_');
    service = LocalImageService(
      directoryProvider: () async => tempRoot,
      clock: FixedClock(DateTime(2026, 12, 7, 15, 0)),
    );
  });

  tearDown(() async {
    if (tempRoot.existsSync()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test(
    'saveProductThumbnailFromFile scales oversized images to <= 256 px inside app storage',
    () async {
      final rawBytes = await _createSolidPngBytes(width: 600, height: 300);
      final sourceFile = File(p.join(tempRoot.path, 'original.png'));
      await sourceFile.writeAsBytes(rawBytes, flush: true);

      final savedPath = await service.saveProductThumbnailFromFile(sourceFile);
      expect(
        p.isWithin(p.join(tempRoot.path, LocalImageService.thumbnailsSubdir), savedPath),
        isTrue,
      );

      final savedBytes = await File(savedPath).readAsBytes();
      final codec = await ui.instantiateImageCodec(savedBytes);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 256);
      expect(frame.image.height, 128);
      frame.image.dispose();
      codec.dispose();
    },
  );

  test(
    'deleteThumbnailIfOwned deletes owned files and leaves external files untouched',
    () async {
      final smallBytes = await _createSolidPngBytes(width: 120, height: 120);
      final ownedPath = await service.saveProductThumbnailBytes(smallBytes);
      expect(File(ownedPath).existsSync(), isTrue);

      final externalFile = File(p.join(tempRoot.path, 'do_not_delete.png'));
      await externalFile.writeAsBytes(smallBytes, flush: true);

      await service.deleteThumbnailIfOwned(externalFile.path);
      expect(externalFile.existsSync(), isTrue);

      await service.deleteThumbnailIfOwned(ownedPath);
      expect(File(ownedPath).existsSync(), isFalse);
    },
  );

  test(
    'saveProductThumbnailBytes throws ValidationFailure on empty bytes and StorageFailure on corrupt bytes',
    () async {
      await expectLater(
        service.saveProductThumbnailBytes(Uint8List(0)),
        throwsA(isA<ValidationFailure>()),
      );

      await expectLater(
        service.saveProductThumbnailBytes(Uint8List.fromList(<int>[1, 2, 3, 4])),
        throwsA(isA<StorageFailure>()),
      );
    },
  );
}
