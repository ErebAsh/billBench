// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:drift/drift.dart';

enum SyncOutboxStatus {
  pending('pending'),
  acked('acked');

  const SyncOutboxStatus(this.dbValue);
  final String dbValue;
}

/// Immutable outbox delta event with a client-generated `UUIDv7` idempotency key.
class SyncOutboxEvent {
  const SyncOutboxEvent({
    required this.eventId,
    required this.eventType,
    required this.payloadJson,
    required this.createdAtIso,
    this.status = SyncOutboxStatus.pending,
  });

  final String eventId;
  final String eventType;
  final String payloadJson;
  final String createdAtIso;
  final SyncOutboxStatus status;

  SyncOutboxEvent copyWith({SyncOutboxStatus? status}) => SyncOutboxEvent(
        eventId: eventId,
        eventType: eventType,
        payloadJson: payloadJson,
        createdAtIso: createdAtIso,
        status: status ?? this.status,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'eventId': eventId,
        'eventType': eventType,
        'payloadJson': payloadJson,
        'createdAtIso': createdAtIso,
      };

  static SyncOutboxEvent fromJson(Map<String, dynamic> json) => SyncOutboxEvent(
        eventId: json['eventId'] as String,
        eventType: json['eventType'] as String,
        payloadJson: json['payloadJson'] as String,
        createdAtIso: json['createdAtIso'] as String,
      );
}

/// Drift table backing the transactional LAN sync outbox.
@DataClassName('SyncOutboxRow')
class SyncOutboxEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get eventId => text().unique()();
  TextColumn get eventType => text()();
  TextColumn get payloadJson => text()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  TextColumn get createdAt => text()();
}
