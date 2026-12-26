// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/counter_e2e_scenario.dart';

void main() {
  testWidgets(
    'Headless Counter E2E: Setup -> Catalog -> SL Label -> Voice/Hold/Checkout -> Cancel -> Closing -> Backup Restore',
    runCounterE2eScenario,
  );
}
