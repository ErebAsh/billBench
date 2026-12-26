// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

/// Injectable clock abstraction enabling deterministic date and closing tests.
abstract interface class AppClock {
  DateTime now();

  /// Local calendar date formatted as `YYYY-MM-DD` for `day_closings`.
  String todayBusinessDate();

  /// ISO-8601 timestamp string for SQLite `TEXT` timestamp columns.
  String nowIsoTimestamp();
}

/// Production clock backed by [DateTime.now].
class SystemClock implements AppClock {
  const SystemClock();

  @override
  DateTime now() => DateTime.now();

  @override
  String todayBusinessDate() => AppDates.formatBusinessDate(now());

  @override
  String nowIsoTimestamp() => now().toIso8601String();
}

/// Deterministic test clock returning a fixed or manually advanced [DateTime].
class FixedClock implements AppClock {
  FixedClock(this.current);

  DateTime current;

  @override
  DateTime now() => current;

  @override
  String todayBusinessDate() => AppDates.formatBusinessDate(current);

  @override
  String nowIsoTimestamp() => current.toIso8601String();
}

/// Pure date formatting helpers matching BillBench receipt and closing conventions.
abstract final class AppDates {
  static const List<String> _months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// Formats [date] as `YYYY-MM-DD`.
  static String formatBusinessDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Formats [date] as `05 Dec 2026`.
  static String formatDisplayDate(DateTime date) {
    final d = date.day.toString().padLeft(2, '0');
    final month = _months[date.month - 1];
    return '$d $month ${date.year}';
  }
}
