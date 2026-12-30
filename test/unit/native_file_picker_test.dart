// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/services/platform/native_file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('billbench/file_picker');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('pickImageBytes returns Uint8List, null on cancel, and throws StorageFailure on PlatformException', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      expect(call.method, 'pickImage');
      return Uint8List.fromList(<int>[1, 2, 3, 4]);
    });
    final bytes = await NativeFilePicker.pickImageBytes();
    expect(bytes, Uint8List.fromList(<int>[1, 2, 3, 4]));

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => null);
    expect(await NativeFilePicker.pickImageBytes(), isNull);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'file_read_failed', message: 'Image too large');
    });
    await expectLater(
      NativeFilePicker.pickImageBytes(),
      throwsA(isA<StorageFailure>()),
    );
  });

  test('pickFile passes mimeType, resolves PickedLocalFile, and rethrows MissingPluginException', () async {
    String? capturedMime;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      expect(call.method, 'pickFile');
      capturedMime = (call.arguments as Map<Object?, Object?>)['mimeType'] as String?;
      return <String, String>{
        'path': '/tmp/test_backup.bbbak',
        'name': 'billbench_backup.bbbak',
      };
    });

    final picked = await NativeFilePicker.pickFile();
    expect(capturedMime, '*/*');
    expect(picked, isNotNull);
    expect(picked!.file.path, '/tmp/test_backup.bbbak');
    expect(picked.displayName, 'billbench_backup.bbbak');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await expectLater(
      NativeFilePicker.pickFile(),
      throwsA(isA<MissingPluginException>()),
    );
  });
}
