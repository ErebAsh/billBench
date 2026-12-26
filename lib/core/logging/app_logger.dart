// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:io';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/core/logging/pii_scrubber.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef LogDirectoryProvider = Future<Directory> Function();
typedef SensitiveValuesProvider = Iterable<String> Function();

/// Severity level for diagnostic log entries.
enum LogLevel {
  info('INFO'),
  warning('WARN'),
  error('ERROR');

  const LogLevel(this.label);

  final String label;
}

/// Shared Riverpod provider for application-wide PII-scrubbed diagnostics.
final appLoggerProvider = Provider<AppLogger>((Ref ref) => AppLogger());

/// Size-capped rotating local file logger storing scrubbed diagnostics on disk.
class AppLogger {
  AppLogger({
    LogDirectoryProvider? directoryProvider,
    this.clock = const SystemClock(),
    this.maxFileBytes = defaultMaxFileBytes,
    this.sensitiveValuesProvider,
  }) : _directoryProvider =
            directoryProvider ?? getApplicationSupportDirectory;

  static const int defaultMaxFileBytes = 256 * 1024;
  static const String activeLogFileName = 'billbench.log';
  static const String rotatedLogFileName = 'billbench.log.1';

  final LogDirectoryProvider _directoryProvider;
  final AppClock clock;
  final int maxFileBytes;
  final SensitiveValuesProvider? sensitiveValuesProvider;

  Future<void> _writeQueue = Future<void>.value();

  Future<void> info(String tag, String message) =>
      log(LogLevel.info, tag, message);

  Future<void> warning(String tag, String message, {Object? error}) =>
      log(LogLevel.warning, tag, message, error: error);

  Future<void> error(
    String tag,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) =>
      log(
        LogLevel.error,
        tag,
        message,
        error: error,
        stackTrace: stackTrace,
      );

  /// Enqueues a scrubbed log line onto the rotating local log file.
  Future<void> log(
    LogLevel level,
    String tag,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    final timestamp = clock.nowIsoTimestamp();
    final sensitive =
        sensitiveValuesProvider?.call() ?? const <String>[];

    final scrubbedMsg = _singleLine(
      PiiScrubber.scrub(message, knownSensitiveValues: sensitive),
    );
    final buffer = StringBuffer()
      ..write('$timestamp [${level.label}] [$tag] $scrubbedMsg');

    if (error != null) {
      final scrubbedErr = _singleLine(
        PiiScrubber.scrub(error.toString(), knownSensitiveValues: sensitive),
      );
      buffer.write(' | err=$scrubbedErr');
    }

    if (stackTrace != null) {
      final firstLines = stackTrace
          .toString()
          .split('\n')
          .map((String l) => l.trim())
          .where((String l) => l.isNotEmpty)
          .take(4)
          .join(' <- ');
      if (firstLines.isNotEmpty) {
        final scrubbedStack = PiiScrubber.scrub(
          firstLines,
          knownSensitiveValues: sensitive,
        );
        buffer.write(' | stack=$scrubbedStack');
      }
    }

    final line = '${buffer.toString()}\n';
    _writeQueue = _writeQueue
        .then((_) => _appendLine(line))
        .catchError((Object _) {});
    return _writeQueue;
  }

  /// Reads persisted log lines (oldest rotated file first, then active file).
  Future<String> readLogs() async {
    await _writeQueue;
    final dir = await _resolveLogDirectory();
    final rotated = File(p.join(dir.path, rotatedLogFileName));
    final active = File(p.join(dir.path, activeLogFileName));

    final buffer = StringBuffer();
    if (await rotated.exists()) {
      buffer.write(await rotated.readAsString());
    }
    if (await active.exists()) {
      buffer.write(await active.readAsString());
    }
    return buffer.toString();
  }

  /// Removes persisted log files safely.
  Future<void> clearLogs() async {
    await _writeQueue;
    final dir = await _resolveLogDirectory();
    for (final name in [activeLogFileName, rotatedLogFileName]) {
      final file = File(p.join(dir.path, name));
      if (await file.exists()) {
        await file.delete();
      }
    }
  }

  Future<Directory> _resolveLogDirectory() async {
    final base = await _directoryProvider();
    final logDir = Directory(p.join(base.path, 'logs'));
    if (!await logDir.exists()) {
      await logDir.create(recursive: true);
    }
    return logDir;
  }

  Future<void> _appendLine(String line) async {
    final dir = await _resolveLogDirectory();
    final active = File(p.join(dir.path, activeLogFileName));
    final rotated = File(p.join(dir.path, rotatedLogFileName));

    if (await active.exists()) {
      final currentLen = await active.length();
      if (currentLen + line.length > maxFileBytes) {
        if (await rotated.exists()) {
          await rotated.delete();
        }
        await active.rename(rotated.path);
      }
    }

    await active.writeAsString(line, mode: FileMode.append, flush: true);
  }

  String _singleLine(String value) =>
      value.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
}

/// Registers global Flutter and Dart platform error boundaries routing scrubbed
/// errors to [logger] and rendering a safe fallback card instead of raw PII.
void installGlobalErrorHandlers(AppLogger logger) {
  FlutterError.onError = (FlutterErrorDetails details) {
    unawaited(
      logger.error(
        'FlutterError',
        details.exceptionAsString(),
        stackTrace: details.stack,
      ),
    );
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    unawaited(
      logger.error(
        'PlatformDispatcher',
        'Uncaught asynchronous error',
        error: error,
        stackTrace: stack,
      ),
    );
    return true;
  };

  ErrorWidget.builder = (FlutterErrorDetails _) => const SafeFallbackErrorCard();
}

/// Utilitarian daylight fallback widget displayed if a widget fails to build.
/// Never surfaces raw exception strings or customer data on screen.
class SafeFallbackErrorCard extends StatelessWidget {
  const SafeFallbackErrorCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.background,
      child: Center(
        child: Container(
          margin: const EdgeInsets.all(AppTokens.screenMargin),
          padding: const EdgeInsets.all(AppTokens.spaceLg),
          decoration: BoxDecoration(
            color: AppColors.dangerSoft,
            border: Border.all(color: AppColors.dangerBorder),
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          ),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                color: AppColors.danger,
                size: 32,
              ),
              SizedBox(height: AppTokens.spaceSm),
              Text(
                'Something went wrong on this screen.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.danger,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: AppTokens.spaceXs),
              Text(
                'Go back and try again. Your saved bills are safe.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
