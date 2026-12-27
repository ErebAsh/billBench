// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

/// Per-ABI split-APK maximum size budgets in bytes (Phase 97).
/// Calibrated for offline release builds bundling Flutter engine, SQLCipher,
/// MLKit barcode native libs, Sherpa-ONNX models/runtime, and Noto fonts
/// (measured CI baseline: armeabi-v7a 48.29 MiB, arm64-v8a 59.12 MiB, x86_64 65.07 MiB).
const Map<String, int> kAbiSizeBudgetsBytes = <String, int>{
  'armeabi-v7a': 55 * 1024 * 1024,
  'arm64-v8a': 65 * 1024 * 1024,
  'x86_64': 72 * 1024 * 1024,
};

const int kDefaultBudgetBytes = 65 * 1024 * 1024;

Future<void> main(List<String> args) async {
  var apkDirPath = 'build/app/outputs/flutter-apk';
  var verifyConfigOnly = false;
  int? customBudgetMb;

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--verify-config-only') {
      verifyConfigOnly = true;
    } else if (arg == '--dir' && i + 1 < args.length) {
      apkDirPath = args[++i];
    } else if (arg == '--max-mb' && i + 1 < args.length) {
      customBudgetMb = int.tryParse(args[++i]);
      if (customBudgetMb == null || customBudgetMb <= 0) {
        stderr.writeln('Invalid --max-mb value: ${args[i]}');
        exit(2);
      }
    }
  }

  final gradleFile = File('android/app/build.gradle.kts');
  if (!gradleFile.existsSync()) {
    stderr.writeln('Missing android/app/build.gradle.kts');
    exit(1);
  }
  final gradleSource = gradleFile.readAsStringSync();
  final hasMinify = gradleSource.contains('isMinifyEnabled = true');
  final hasShrink = gradleSource.contains('isShrinkResources = true');
  if (!hasMinify || !hasShrink) {
    stderr.writeln(
      'Release build configuration check failed: isMinifyEnabled and isShrinkResources must be true.',
    );
    exit(1);
  }
  stdout.writeln(
    'Gradle release shrink/minify verification: OK (isMinifyEnabled=true, isShrinkResources=true)',
  );

  if (verifyConfigOnly) {
    return;
  }

  final apkDir = Directory(apkDirPath);
  if (!apkDir.existsSync()) {
    stderr.writeln('APK output directory does not exist: $apkDirPath');
    exit(1);
  }

  final apkFiles = apkDir
      .listSync()
      .whereType<File>()
      .where((File f) => f.path.toLowerCase().endsWith('.apk'))
      .toList()
    ..sort((File a, File b) => a.path.compareTo(b.path));

  if (apkFiles.isEmpty) {
    stderr.writeln('No .apk artifacts found in $apkDirPath');
    exit(1);
  }

  var hasFailure = false;
  stdout.writeln('=== Split-ABI APK Size Budget Report ===');
  for (final file in apkFiles) {
    final name = file.uri.pathSegments.last;
    final bytes = file.lengthSync();
    final mib = (bytes / (1024 * 1024)).toStringAsFixed(2);
    final budgetBytes = _budgetForFile(name, customBudgetMb: customBudgetMb);
    final budgetMib = (budgetBytes / (1024 * 1024)).toStringAsFixed(2);
    final ok = bytes <= budgetBytes;
    final status = ok ? 'PASS' : 'FAIL';
    stdout.writeln('[$status] $name: $mib MiB ($bytes bytes) / budget $budgetMib MiB');
    if (!ok) {
      hasFailure = true;
    }
  }

  if (hasFailure) {
    stderr.writeln('APK size budget check failed.');
    exit(1);
  }
  stdout.writeln('All APK artifacts are within size budget.');
}

int _budgetForFile(String filename, {int? customBudgetMb}) {
  if (customBudgetMb != null) {
    return customBudgetMb * 1024 * 1024;
  }
  for (final entry in kAbiSizeBudgetsBytes.entries) {
    if (filename.contains(entry.key)) {
      return entry.value;
    }
  }
  return kDefaultBudgetBytes;
}
