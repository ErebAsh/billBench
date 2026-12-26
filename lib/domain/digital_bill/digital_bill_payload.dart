// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';

/// Compact line-item entry encoded inside the `#`-fragment Digital Bill payload (`B1`).
class DigitalBillItemPayload {
  const DigitalBillItemPayload({
    required this.name,
    required this.qtyLabel,
    required this.totalPaise,
  });

  factory DigitalBillItemPayload.fromJson(Map<String, Object?> json) {
    final name = _requireString(json, 'n');
    final qtyLabel = _requireString(json, 'q');
    final totalPaise = _requireNonNegativeInt(json, 't');
    return DigitalBillItemPayload(
      name: name,
      qtyLabel: qtyLabel,
      totalPaise: totalPaise,
    );
  }

  final String name;
  final String qtyLabel;
  final int totalPaise;

  Map<String, Object?> toJson() => <String, Object?>{
        'n': name,
        'q': qtyLabel,
        't': totalPaise,
      };
}

/// Privacy-minimized client-side bill payload encoded into the URL `#` fragment
/// for zero-server Digital Bill viewing (`B1–B6`, `SECURITY.md §3.3`, `ADR-011`).
///
/// Strictly excludes customer phone numbers and total outstanding Khata dues.
class DigitalBillPayload {
  const DigitalBillPayload({
    required this.shopName,
    required this.billNo,
    required this.createdAt,
    required this.status,
    required this.items,
    required this.subtotalPaise,
    required this.discountPaise,
    required this.totalPaise,
    required this.cashPaise,
    required this.upiPaise,
    required this.khataPaise,
    this.version = currentVersion,
    this.shopPhone,
    this.shopAddress,
    this.shopUpiId,
    this.customerName,
  });

  factory DigitalBillPayload.fromJson(Map<String, Object?> json) {
    final version = json['v'];
    if (version is! int || version != currentVersion) {
      throw const ValidationFailure('Unsupported Digital Bill format version.');
    }

    final itemsRaw = json['i'];
    if (itemsRaw is! List<Object?>) {
      throw const ValidationFailure('Missing bill items in Digital Bill data.');
    }
    final items = <DigitalBillItemPayload>[
      for (final raw in itemsRaw)
        if (raw is Map<String, Object?>)
          DigitalBillItemPayload.fromJson(raw)
        else
          throw const ValidationFailure('Malformed bill item in Digital Bill data.'),
    ];

    final status = _requireString(json, 'st');
    if (status != 'final' && status != 'cancelled') {
      throw const ValidationFailure('Invalid bill status in Digital Bill data.');
    }

    return DigitalBillPayload(
      version: version,
      shopName: _requireString(json, 's'),
      shopPhone: _optionalString(json, 'sp'),
      shopAddress: _optionalString(json, 'sa'),
      shopUpiId: _optionalString(json, 'su'),
      billNo: _requireString(json, 'b'),
      createdAt: _requireString(json, 'd'),
      status: status,
      customerName: _optionalString(json, 'cn'),
      items: items,
      subtotalPaise: _requireNonNegativeInt(json, 'sub'),
      discountPaise: _requireNonNegativeInt(json, 'disc'),
      totalPaise: _requireNonNegativeInt(json, 'tot'),
      cashPaise: _requireNonNegativeInt(json, 'cash'),
      upiPaise: _requireNonNegativeInt(json, 'upi'),
      khataPaise: _requireNonNegativeInt(json, 'khata'),
    );
  }

  static const int currentVersion = 1;

  final int version;
  final String shopName;
  final String? shopPhone;
  final String? shopAddress;
  final String? shopUpiId;
  final String billNo;
  final String createdAt;
  final String status;
  final String? customerName;
  final List<DigitalBillItemPayload> items;
  final int subtotalPaise;
  final int discountPaise;
  final int totalPaise;
  final int cashPaise;
  final int upiPaise;
  final int khataPaise;

  bool get isCancelled => status == 'cancelled';

  Map<String, Object?> toJson() => <String, Object?>{
        'v': version,
        's': shopName.trim(),
        if (_clean(shopPhone) != null) 'sp': _clean(shopPhone),
        if (_clean(shopAddress) != null) 'sa': _clean(shopAddress),
        if (_clean(shopUpiId) != null) 'su': _clean(shopUpiId),
        'b': billNo.trim(),
        'd': createdAt,
        'st': status,
        if (_clean(customerName) != null) 'cn': _clean(customerName),
        'i': items.map((DigitalBillItemPayload item) => item.toJson()).toList(),
        'sub': subtotalPaise,
        'disc': discountPaise,
        'tot': totalPaise,
        'cash': cashPaise,
        'upi': upiPaise,
        'khata': khataPaise,
      };

  static String? _clean(String? raw) {
    final trimmed = raw?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }
}

String _requireString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is String && value.trim().isNotEmpty) {
    return value.trim();
  }
  throw ValidationFailure('Missing or invalid "$key" in Digital Bill data.');
}

String? _optionalString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is String) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
  throw ValidationFailure('Invalid optional field "$key" in Digital Bill data.');
}

int _requireNonNegativeInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is int && value >= 0) return value;
  throw ValidationFailure('Missing or negative integer "$key" in Digital Bill.');
}
