// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:io';

/// Automated security & AGPL-3.0 repository gate for BillBench.
/// Run with: `dart run tool/license_audit.dart`
Future<void> main() async {
  final violations = <String>[];

  final licenseFile = File('LICENSE');
  if (!await licenseFile.exists()) {
    violations.add('Missing root LICENSE file (expected AGPL-3.0).');
  }

  final forbiddenFiles = [
    'android/key.properties',
    'android/app/upload-keystore.jks',
  ];
  for (final path in forbiddenFiles) {
    if (await File(path).exists()) {
      violations.add('Forbidden signing artifact present in repo: $path');
    }
  }

  final secretPatterns = <RegExp>[
    RegExp(r'-----BEGIN [A-Z ]*PRIVATE KEY-----'),
    RegExp(r'AIza[0-9A-Za-z\-_]{35}'),
  ];

  for (final dirPath in ['lib', 'android/app/src']) {
    final dir = Directory(dirPath);
    if (!await dir.exists()) continue;
    await for (final entity in dir.list(recursive: true)) {
      if (entity is! File) continue;
      if (!entity.path.endsWith('.dart') &&
          !entity.path.endsWith('.kt') &&
          !entity.path.endsWith('.xml')) {
        continue;
      }
      final content = await entity.readAsString();
      for (final pattern in secretPatterns) {
        if (pattern.hasMatch(content)) {
          violations.add('Potential secret match in ${entity.path}');
        }
      }
    }
  }

  if (violations.isNotEmpty) {
    stderr.writeln('Security & License Gate FAILED:');
    for (final v in violations) {
      stderr.writeln('  - $v');
    }
    exitCode = 1;
    return;
  }

  stdout.writeln('Security & License Gate PASSED (0 violations).');
}
