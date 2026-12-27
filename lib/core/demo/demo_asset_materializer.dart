// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show ByteData, rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Injectable asset loader seam so unit tests can run without Flutter assets.
typedef DemoAssetBytesLoader = Future<ByteData> Function(String assetKey);

/// Injectable directory seam resolving where demo images are copied offline.
typedef DemoImageDirectoryProvider = Future<Directory> Function();

/// Copies bundled demo product images into local app storage once so
/// `products.imagePath` continues working via `File(path)` with zero UI hacks.
class DemoAssetMaterializer {
  const DemoAssetMaterializer({
    this.assetLoader,
    this.directoryProvider,
  });

  final DemoAssetBytesLoader? assetLoader;
  final DemoImageDirectoryProvider? directoryProvider;

  /// Materializes [assetPath] as [fileName] inside `demo_images/` and returns
  /// its absolute filesystem path, or `null` if the asset is not yet bundled.
  Future<String?> materialize({
    required String assetPath,
    required String fileName,
  }) async {
    try {
      final baseDir =
          await (directoryProvider ?? getApplicationSupportDirectory)();
      final targetDir = Directory(p.join(baseDir.path, 'demo_images'));
      if (!targetDir.existsSync()) {
        await targetDir.create(recursive: true);
      }

      final targetFile = File(p.join(targetDir.path, fileName));
      if (targetFile.existsSync() && targetFile.lengthSync() > 0) {
        return targetFile.path;
      }

      final loader = assetLoader ?? rootBundle.load;
      final data = await loader(assetPath);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      await targetFile.writeAsBytes(bytes, flush: true);
      return targetFile.path;
    } on Object catch (error) {
      debugPrint('[demo-seed] Skipping missing asset "$assetPath": $error');
      return null;
    }
  }
}
