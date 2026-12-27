// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

/// Represents an installed Android TTS voice.
class TtsVoiceOption {
  const TtsVoiceOption({
    required this.name,
    required this.locale,
    required this.isNetworkRequired,
  });

  final String name;
  final String locale;
  final bool isNetworkRequired;
}

/// Filters installed TTS voices to offline-capable voices matching the active locale.
class TtsVoiceSelector {
  const TtsVoiceSelector._();

  static List<TtsVoiceOption> filterOfflineVoices(
    List<TtsVoiceOption> available, {
    required String languageCode,
  }) {
    final prefix = languageCode.toLowerCase();
    return available
        .where(
          (v) =>
              !v.isNetworkRequired &&
              v.locale.toLowerCase().startsWith(prefix),
        )
        .toList(growable: false);
  }
}
