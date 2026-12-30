// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

import 'package:billbench/core/errors/app_failure.dart';
import 'package:flutter/services.dart';

/// Selected local file returned by [NativeFilePicker.pickFile].
class PickedLocalFile {
  const PickedLocalFile({
    required this.file,
    required this.displayName,
  });

  final File file;
  final String displayName;
}

/// Native Android Storage Access Framework (`ACTION_OPEN_DOCUMENT`) wrapper
/// over `billbench/file_picker`, avoiding manual path entry dialogs and extra
/// storage permissions (`SECURITY.md §3.1`).
class NativeFilePicker {
  NativeFilePicker._();

  static const MethodChannel _channel = MethodChannel('billbench/file_picker');

  /// Opens the native Android image/gallery picker and returns selected bytes,
  /// or `null` when the user cancels. Throws [MissingPluginException] when no
  /// native handler is registered (e.g. unit/widget tests or desktop).
  static Future<Uint8List?> pickImageBytes() async {
    try {
      final result = await _channel.invokeMethod<dynamic>('pickImage');
      if (result == null) return null;
      if (result is Uint8List) return result;
      if (result is List<int>) return Uint8List.fromList(result);
      throw const StorageFailure('Unsupported image data from device picker.');
    } on MissingPluginException {
      rethrow;
    } on PlatformException catch (err) {
      throw StorageFailure(
        err.message ?? 'Could not read image from Android picker.',
      );
    }
  }

  /// Opens the native Android document picker (`*/*` by default) and returns a
  /// readable cached copy of the chosen file, or `null` if cancelled.
  /// Throws [MissingPluginException] when unavailable on the current platform.
  static Future<PickedLocalFile?> pickFile({
    String mimeType = '*/*',
  }) async {
    try {
      final raw = await _channel.invokeMethod<dynamic>(
        'pickFile',
        <String, Object?>{'mimeType': mimeType},
      );
      if (raw == null) return null;
      if (raw is Map) {
        final path = raw['path'] as String?;
        final name = raw['name'] as String?;
        if (path == null || path.isEmpty) {
          throw const StorageFailure('Picked file path was empty.');
        }
        return PickedLocalFile(
          file: File(path),
          displayName: (name == null || name.isEmpty)
              ? File(path).uri.pathSegments.last
              : name,
        );
      }
      throw const StorageFailure('Unsupported response from device file picker.');
    } on MissingPluginException {
      rethrow;
    } on PlatformException catch (err) {
      throw StorageFailure(
        err.message ?? 'Could not read selected file from Android picker.',
      );
    }
  }
}
