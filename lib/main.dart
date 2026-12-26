// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: BillBenchApp()));
}

/// Root BillBench application widget.
class BillBenchApp extends StatelessWidget {
  const BillBenchApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BillBench',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: const _BootstrapHomePage(),
    );
  }
}

class _BootstrapHomePage extends StatelessWidget {
  const _BootstrapHomePage();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Text('BillBench'),
      ),
    );
  }
}

