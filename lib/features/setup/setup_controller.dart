// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Immutable UI state for first-run shop setup (`F1`).
class SetupFormState {
  const SetupFormState({
    this.language = 'en',
    this.isSubmitting = false,
    this.errorMessage,
  });

  final String language;
  final bool isSubmitting;
  final String? errorMessage;

  SetupFormState copyWith({
    String? language,
    bool? isSubmitting,
    String? errorMessage,
    bool clearError = false,
  }) {
    return SetupFormState(
      language: language ?? this.language,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Manages language choice, validation, and atomic initial `shop` creation.
class SetupController extends Notifier<SetupFormState> {
  @override
  SetupFormState build() => const SetupFormState();

  void selectLanguage(String language) {
    final normalized = ShopRepository.validateLanguage(language);
    state = state.copyWith(language: normalized, clearError: true);
  }

  /// Persists singleton `shop` (`id = 1`) and marks the app configured on success.
  Future<bool> submit({
    required String name,
    String? phone,
    String? address,
    String? upiId,
    required String pin,
    required String confirmPin,
  }) async {
    if (pin != confirmPin) {
      state = state.copyWith(errorMessage: 'PINs do not match.');
      return false;
    }

    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      await ref.read(shopRepositoryProvider).saveInitialSetup(
            name: name,
            language: state.language,
            phone: phone,
            address: address,
            upiId: upiId,
            pin: pin,
          );
      ref.read(shopConfiguredSessionProvider.notifier).setConfigured(true);
      state = state.copyWith(isSubmitting: false, clearError: true);
      return true;
    } on AppFailure catch (failure) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: failure.message,
      );
      return false;
    } catch (_) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: 'Could not save shop details. Please try again.',
      );
      return false;
    }
  }
}

final setupControllerProvider =
    NotifierProvider<SetupController, SetupFormState>(
  SetupController.new,
);
