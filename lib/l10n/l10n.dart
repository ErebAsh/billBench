// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/l10n/app_localizations.dart';
import 'package:billbench/l10n/app_localizations_en.dart';
import 'package:flutter/widgets.dart';

export 'package:billbench/l10n/app_localizations.dart';

/// Non-throwing localization lookup with automatic English fallback when an
/// isolated widget test mounts a screen outside `BillBenchApp`.
extension BuildContextL10n on BuildContext {
  AppLocalizations get l10n =>
      Localizations.of<AppLocalizations>(this, AppLocalizations) ??
      AppLocalizationsEn();
}
