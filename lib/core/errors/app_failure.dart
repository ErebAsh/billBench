// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

/// Base sealed failure hierarchy for domain, repository, and device errors.
sealed class AppFailure implements Exception {
  const AppFailure(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => '$runtimeType: $message';
}

/// Input validation or domain invariant violation (e.g. split sum mismatch).
final class ValidationFailure extends AppFailure {
  const ValidationFailure(super.message, {super.cause});
}

/// Attempted to scan or bill an `SL` weighed label already in cart or sold.
final class DuplicateLabelFailure extends AppFailure {
  const DuplicateLabelFailure(
    super.message, {
    required this.labelCode,
    this.soldBillId,
    super.cause,
  });

  final String labelCode;
  final int? soldBillId;
}

/// Attempted to save a product with a barcode already assigned to another item.
final class DuplicateBarcodeFailure extends AppFailure {
  const DuplicateBarcodeFailure(
    super.message, {
    required this.barcode,
    this.existingProductId,
    super.cause,
  });

  final String barcode;
  final int? existingProductId;
}

/// PIN check failed, PIN locked out, or backup password decryption failed.
final class AuthFailure extends AppFailure {
  const AuthFailure(super.message, {super.cause});
}

/// Local SQLite, file export, or encrypted backup I/O failure.
final class StorageFailure extends AppFailure {
  const StorageFailure(super.message, {super.cause});
}

/// Camera scanner, speech recognizer, TTS, or Bluetooth printer error.
final class PeripheralFailure extends AppFailure {
  const PeripheralFailure(super.message, {super.cause});
}
