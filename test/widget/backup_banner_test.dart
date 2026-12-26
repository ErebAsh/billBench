// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:billbench/core/time/clock.dart';
import 'package:billbench/features/home/widgets/backup_reminder_banner.dart';
import 'package:billbench/services/backup/backup_crypto_v2.dart';
import 'package:billbench/services/backup/backup_scheduler.dart';
import 'package:billbench/services/security/kdf_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FixedTestClock implements AppClock {
  const _FixedTestClock(this._now);
  final DateTime _now;

  @override
  DateTime now() => _now;

  @override
  String nowIsoTimestamp() => _now.toIso8601String();

  @override
  String todayBusinessDate() => '2026-12-27';
}

void main() {
  group('BackupScheduler', () {
    test('verifyExportedFile validates BBBAK2 envelope and rejects garbage', () async {
      final dir = await Directory.systemTemp.createTemp('bb_sched_');
      addTearDown(() => dir.delete(recursive: true));

      final crypto = BackupCryptoV2(
        kdfService: KdfService(params: const Argon2idParams.test()),
      );
      final scheduler = BackupScheduler(
        clock: _FixedTestClock(DateTime.utc(2026, 12, 27)),
      );

      final validFile = File('${dir.path}/valid.bbbak');
      await validFile.writeAsBytes(
        await crypto.encrypt(
          plainBytes: Uint8List.fromList(utf8.encode('ok')),
          password: 'pass',
        ),
      );
      expect(await scheduler.verifyExportedFile(validFile), isTrue);

      final badFile = File('${dir.path}/bad.bbbak');
      await badFile.writeAsBytes([1, 2, 3, 4]);
      expect(await scheduler.verifyExportedFile(badFile), isFalse);
    });

    test('isBackupOverdue triggers at >= 7 days', () {
      final now = DateTime.utc(2026, 12, 27);
      final scheduler = BackupScheduler(clock: _FixedTestClock(now));

      expect(scheduler.isBackupOverdue(null), isTrue);
      expect(
        scheduler.isBackupOverdue(now.subtract(const Duration(days: 6))),
        isFalse,
      );
      expect(
        scheduler.isBackupOverdue(now.subtract(const Duration(days: 7))),
        isTrue,
      );
    });
  });

  testWidgets('BackupReminderBanner shows when visible and triggers callback',
      (WidgetTester tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BackupReminderBanner(
            visible: true,
            onBackupNow: () => tapped = true,
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('backup_reminder_banner')), findsOneWidget);
    await tester.tap(find.text('Backup Now'));
    expect(tapped, isTrue);
  });
}
