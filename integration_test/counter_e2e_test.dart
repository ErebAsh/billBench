// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'counter_e2e_scenario.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Full Counter E2E: Setup -> Catalog -> SL Label -> Voice/Hold/Checkout -> Cancel -> Closing -> Backup Restore',
    runCounterE2eScenario,
  );
}
