// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/settings/widgets/settings_ui.dart';
import 'package:billbench/services/hardware/cash_drawer_service.dart';
import 'package:billbench/services/hardware/pole_display_service.dart';
import 'package:billbench/services/hardware/scale_manager.dart';
import 'package:billbench/services/hardware/scale_protocol.dart';
import 'package:billbench/services/hardware/virtual_peripherals.dart';
import 'package:billbench/services/printer/print_queue_service.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/printing/bluetooth_printer_manager.dart';
import 'package:billbench/services/printing/label_printer_service.dart';
import 'package:billbench/services/printing/thermal_printer_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Built-in hardware peripheral diagnostics & virtual simulator workbench
/// covering BLE/USB scale monitoring, thermal test-print, PIN-gated cash
/// drawer kick, and 2×20 customer pole display testing (`Phase 112`).
class HardwareDiagnosticsScreen extends ConsumerStatefulWidget {
  const HardwareDiagnosticsScreen({super.key});

  @override
  ConsumerState<HardwareDiagnosticsScreen> createState() =>
      _HardwareDiagnosticsScreenState();
}

class _HardwareDiagnosticsScreenState
    extends ConsumerState<HardwareDiagnosticsScreen> {
  static const int _maxRecentFrames = 5;

  final List<ScaleReading> _recentScaleFrames = <ScaleReading>[];
  bool _isRunningPrint = false;
  String? _statusMessage;
  String? _errorMessage;

  @override
  Widget build(BuildContext context) {
    final simState = ref.watch(simulatorModeProvider);
    final scaleState = ref.watch(scaleManagerProvider);
    final drawerState = ref.watch(cashDrawerProvider);
    final poleState = ref.watch(poleDisplayProvider);
    final printerState = ref.watch(printerSettingsProvider);
    final printQueueJobs = ref.watch(printQueueNotifierProvider);
    final shopName =
        ref.watch(shopProfileProvider).asData?.value?.name ?? 'BillBench Shop';

    ref.listen<ScaleState>(scaleManagerProvider, (ScaleState? prev, ScaleState next) {
      final reading = next.latestReading;
      if (reading != null && !identical(reading, prev?.latestReading)) {
        setState(() {
          _recentScaleFrames.insert(0, reading);
          if (_recentScaleFrames.length > _maxRecentFrames) {
            _recentScaleFrames.removeLast();
          }
        });
      }
    });

    return SettingsWaveScaffold(
      title: 'Hardware Diagnostics',
      subtitle: 'Scale, thermal print, cash drawer & pole display tools.',
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.screenMargin,
          AppTokens.spaceXs,
          AppTokens.screenMargin,
          AppTokens.spaceXl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SettingsHeroBanner(
              icon: Icons.build_circle_rounded,
              title: 'Peripheral Workbench',
              subtitle: 'Test connected devices or run the built-in simulator.',
            ),
            const SizedBox(height: AppTokens.cardGap),
            _SimulatorControlCard(
              simState: simState,
              onToggleSimulator: (bool enabled) => unawaited(
                _toggleSimulator(enabled),
              ),
              onPushWeight: (int grams) => unawaited(
                ref.read(simulatorModeProvider.notifier).pushSimulatedWeight(
                      grams,
                      clock: ref.read(scaleClockProvider),
                    ),
              ),
              onPushOverload: () => ref
                  .read(simulatorModeProvider.notifier)
                  .pushSimulatedOverload(),
              onToggleFaultInjection: (bool enabled) => ref
                  .read(simulatorModeProvider.notifier)
                  .setFaultInjection(enabled),
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: AppTokens.cardGap),
              _DiagNoticeBanner(
                key: const Key('diag_status_banner'),
                message: _statusMessage!,
                isError: false,
              ),
            ],
            if (_errorMessage != null) ...[
              const SizedBox(height: AppTokens.cardGap),
              _DiagNoticeBanner(
                key: const Key('diag_error_banner'),
                message: _errorMessage!,
                isError: true,
              ),
            ],
            const SizedBox(height: AppTokens.cardGap),
            _ScaleMonitorCard(
              scaleState: scaleState,
              recentFrames: _recentScaleFrames,
              onScanAndConnect: () => unawaited(_scanAndConnectScale(context)),
              onTare: () => unawaited(
                ref.read(scaleManagerProvider.notifier).tare(),
              ),
              onDisconnect: () => unawaited(
                ref.read(scaleManagerProvider.notifier).disconnect(),
              ),
            ),
            const SizedBox(height: AppTokens.cardGap),
            _PrinterDiagCard(
              simEnabled: simState.enabled,
              printerState: printerState,
              queuedJobsCount: printQueueJobs.length,
              isPrinting: _isRunningPrint,
              onRunTestPrint: () => unawaited(
                _runTestPrint(
                  shopName: shopName,
                  simEnabled: simState.enabled,
                  protocol: printerState.config.protocol,
                ),
              ),
            ),
            const SizedBox(height: AppTokens.cardGap),
            _CashDrawerDiagCard(
              drawerState: drawerState,
              onTestKickPin: () => unawaited(_promptPinAndKickDrawer(context)),
            ),
            const SizedBox(height: AppTokens.cardGap),
            _PoleDisplayDiagCard(
              poleState: poleState,
              onSendWelcome: () => unawaited(
                ref.read(poleDisplayProvider.notifier).showWelcome(shopName),
              ),
              onSendSampleItem: () => unawaited(
                ref.read(poleDisplayProvider.notifier).showCartLine(
                      itemName: 'Sugar',
                      qtyLabel: '750 g',
                      lineTotalPaise: 3300,
                      billTotalPaise: 11300,
                    ),
              ),
              onClearDisplay: () => unawaited(
                ref.read(poleDisplayProvider.notifier).clear(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleSimulator(bool enabled) async {
    setState(() {
      _recentScaleFrames.clear();
      _errorMessage = null;
      _statusMessage = null;
    });
    ref.read(simulatorModeProvider.notifier).setEnabled(enabled);
    if (enabled) {
      await ref
          .read(scaleManagerProvider.notifier)
          .connect(VirtualBleScaleAdapter.defaultDevice, persistConfig: false);
      await ref.read(poleDisplayProvider.notifier).connect('SIM:POLE:001');
    } else {
      await ref.read(scaleManagerProvider.notifier).disconnect();
      await ref.read(poleDisplayProvider.notifier).disconnect();
    }
    if (!mounted) return;
    setState(() {
      _statusMessage = enabled
          ? 'Virtual Simulator Mode enabled (demo hardware active).'
          : 'Virtual Simulator Mode disabled (physical hardware restored).';
    });
  }

  Future<void> _scanAndConnectScale(BuildContext context) async {
    final notifier = ref.read(scaleManagerProvider.notifier);
    final devices = await notifier.scanDevices();
    if (!context.mounted) return;
    if (devices.isEmpty) {
      setState(() {
        _errorMessage = 'No BLE or USB-Serial weighing scales found.';
        _statusMessage = null;
      });
      return;
    }
    if (devices.length == 1) {
      await notifier.connect(devices.single, persistConfig: false);
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Connected to ${devices.single.name}.';
        _errorMessage = null;
      });
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.screenMargin),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Select Scale',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: AppTokens.spaceSm),
                for (final device in devices)
                  ListTile(
                    minTileHeight: AppTokens.minTouchTarget,
                    title: Text(device.name),
                    subtitle: Text(device.id),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      unawaited(notifier.connect(device, persistConfig: false));
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _runTestPrint({
    required String shopName,
    required bool simEnabled,
    required ThermalProtocol protocol,
  }) async {
    setState(() {
      _isRunningPrint = true;
      _errorMessage = null;
      _statusMessage = null;
    });

    final now = ref.read(appClockProvider).now();
    final testItem = A4LabelPdfItem(
      shopName: shopName,
      productName: 'Diag Test Label',
      unit: ProductUnit.kg,
      unitPricePaise: 4400,
      qty: 500,
      pricePaise: 2200,
      packedAt: now,
      code: 'SLTEST01',
    );

    try {
      final LabelPrinterService service = simEnabled
          ? ThermalPrinterService(
              transport: ref.read(virtualPeripheralsProvider).thermalPrinter,
              protocol: protocol,
              a4PdfService: ref.read(a4LabelPdfServiceProvider),
              pdfPrintCallback: ref.read(a4PdfPrintProvider),
            )
          : ref.read(labelPrinterServiceProvider);

      final result = await service.printLabels(<A4LabelPdfItem>[testItem]);
      if (!mounted) return;
      setState(() {
        _isRunningPrint = false;
        _statusMessage = result.usedPdfFallback
            ? (result.fallbackReason ?? 'Printer offline; opened A4 PDF fallback.')
            : 'Test label SLTEST01 sent via ${simEnabled ? 'Virtual Printer' : protocol.name.toUpperCase()}.';
      });
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isRunningPrint = false;
        _errorMessage = failure.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isRunningPrint = false;
        _errorMessage = 'Test print failed.';
      });
    }
  }

  Future<void> _promptPinAndKickDrawer(BuildContext context) async {
    final pin = await showDialog<String>(
      context: context,
      builder: (BuildContext _) => const _PinInputDialog(
        key: Key('diag_drawer_pin_dialog'),
        title: 'PIN-Gated Drawer Kick',
        confirmLabel: 'Kick Drawer',
        fieldKey: Key('diag_drawer_pin_field'),
        confirmKey: Key('diag_drawer_pin_confirm_btn'),
      ),
    );
    if (!mounted || pin == null || pin.isEmpty) return;

    try {
      final result =
          await ref.read(cashDrawerProvider.notifier).openManuallyWithPin(pin);
      if (!mounted) return;
      setState(() {
        _statusMessage = result.didKick ? result.message : null;
        _errorMessage = result.didKick ? null : result.message;
      });
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _statusMessage = null;
        _errorMessage = failure.message;
      });
    }
  }
}

class _PinInputDialog extends StatefulWidget {
  const _PinInputDialog({
    required this.title,
    required this.confirmLabel,
    required this.fieldKey,
    required this.confirmKey,
    super.key,
  });

  final String title;
  final String confirmLabel;
  final Key fieldKey;
  final Key confirmKey;

  @override
  State<_PinInputDialog> createState() => _PinInputDialogState();
}

class _PinInputDialogState extends State<_PinInputDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        widget.title,
        style: const TextStyle(
          fontWeight: FontWeight.w800,
          color: AppColors.primary,
        ),
      ),
      content: TextField(
        key: widget.fieldKey,
        controller: _controller,
        obscureText: true,
        keyboardType: TextInputType.number,
        maxLength: 6,
        decoration: const InputDecoration(
          labelText: 'Shopkeeper PIN',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: widget.confirmKey,
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _SimulatorControlCard extends StatelessWidget {
  const _SimulatorControlCard({
    required this.simState,
    required this.onToggleSimulator,
    required this.onPushWeight,
    required this.onPushOverload,
    required this.onToggleFaultInjection,
  });

  final SimulatorModeState simState;
  final ValueChanged<bool> onToggleSimulator;
  final ValueChanged<int> onPushWeight;
  final VoidCallback onPushOverload;
  final ValueChanged<bool> onToggleFaultInjection;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('diag_simulator_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: simState.enabled ? AppColors.primarySoft : AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: simState.enabled ? AppColors.primaryBorder : AppColors.border,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: AppColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTokens.radiusSm),
              side: const BorderSide(color: AppColors.borderSubtle),
            ),
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile.adaptive(
              key: const Key('diag_simulator_switch'),
              title: const Text('Virtual Simulator Mode'),
              subtitle: const Text(
                'Emulates BLE scale, thermal printer, cash drawer, and 2×20 display without physical hardware.',
              ),
              value: simState.enabled,
              onChanged: onToggleSimulator,
            ),
          ),
          if (simState.enabled) ...[
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              'Simulate Scale Pan Weight',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: AppTokens.spaceXs),
            Wrap(
              spacing: AppTokens.spaceSm,
              runSpacing: AppTokens.spaceSm,
              children: [
                for (final grams in <int>[0, 500, 750, 1250])
                  CounterButton(
                    key: Key('diag_sim_weight_$grams'),
                    label: grams == 0
                        ? '0 g'
                        : QuantityFormatter.format(grams, ProductUnit.kg),
                    variant: CounterButtonVariant.secondary,
                    onPressed: () => onPushWeight(grams),
                  ),
                CounterButton(
                  key: const Key('diag_sim_overload_btn'),
                  label: 'Overload',
                  variant: CounterButtonVariant.warning,
                  onPressed: onPushOverload,
                ),
              ],
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Material(
              color: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                side: const BorderSide(color: AppColors.borderSubtle),
              ),
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile.adaptive(
                key: const Key('diag_sim_fault_switch'),
                dense: true,
                title: const Text('Inject Peripheral Faults'),
                subtitle: const Text('Tests paper-out / jam / serial failures'),
                value: simState.faultInjectionEnabled,
                onChanged: onToggleFaultInjection,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ScaleMonitorCard extends StatelessWidget {
  const _ScaleMonitorCard({
    required this.scaleState,
    required this.recentFrames,
    required this.onScanAndConnect,
    required this.onTare,
    required this.onDisconnect,
  });

  final ScaleState scaleState;
  final List<ScaleReading> recentFrames;
  final VoidCallback onScanAndConnect;
  final VoidCallback onTare;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final reading = scaleState.latestReading;
    final weightText = !scaleState.isConnected
        ? 'Scale Offline'
        : (reading == null
            ? '0 g'
            : (reading.isError
                ? reading.stability.name.toUpperCase()
                : reading.formattedWeight));
    final badgeText = !scaleState.isConnected
        ? scaleState.connectionState.name.toUpperCase()
        : (reading == null
            ? 'WAITING'
            : (reading.isError
                ? reading.stability.name.toUpperCase()
                : (reading.isLockedStable ? 'STABLE' : 'SETTLING')));

    return Container(
      key: const Key('diag_scale_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.border,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.scale_outlined, color: AppColors.primary),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Text(
                  'Weighing Scale Monitor',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(
                badgeText,
                key: const Key('diag_scale_badge'),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Text(
            weightText,
            key: const Key('diag_scale_weight'),
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          if (scaleState.softwareTareGrams != 0)
            Text(
              'Software Tare: ${QuantityFormatter.format(scaleState.softwareTareGrams, ProductUnit.kg)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          const SizedBox(height: AppTokens.spaceSm),
          Wrap(
            spacing: AppTokens.spaceSm,
            runSpacing: AppTokens.spaceSm,
            children: [
              CounterButton(
                key: const Key('diag_scale_connect_btn'),
                label: scaleState.isConnected ? 'Switch' : 'Scan & Connect',
                variant: CounterButtonVariant.secondary,
                isLoading: scaleState.isScanning,
                onPressed: onScanAndConnect,
              ),
              CounterButton(
                key: const Key('diag_scale_tare_btn'),
                label: 'Tare',
                variant: CounterButtonVariant.secondary,
                onPressed: scaleState.isConnected ? onTare : null,
              ),
              CounterButton(
                key: const Key('diag_scale_disconnect_btn'),
                label: 'Disconnect',
                variant: CounterButtonVariant.secondary,
                onPressed: scaleState.isConnected ? onDisconnect : null,
              ),
            ],
          ),
          if (recentFrames.isNotEmpty) ...[
            const SizedBox(height: AppTokens.spaceSm),
            const Divider(height: 1, color: AppColors.borderSubtle),
            const SizedBox(height: AppTokens.spaceXs),
            for (final frame in recentFrames)
              Text(
                '${frame.rawSummary.isEmpty ? frame.formattedWeight : frame.rawSummary} • ${frame.stability.name}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      color: AppColors.textSecondary,
                    ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ],
      ),
    );
  }
}

class _PrinterDiagCard extends StatelessWidget {
  const _PrinterDiagCard({
    required this.simEnabled,
    required this.printerState,
    required this.queuedJobsCount,
    required this.isPrinting,
    required this.onRunTestPrint,
  });

  final bool simEnabled;
  final PrinterSettingsState printerState;
  final int queuedJobsCount;
  final bool isPrinting;
  final VoidCallback onRunTestPrint;

  @override
  Widget build(BuildContext context) {
    final modeLabel = simEnabled
        ? 'Virtual Thermal Printer (${printerState.config.protocol.name.toUpperCase()})'
        : (printerState.config.usesThermalPrinter
            ? 'Bluetooth: ${printerState.config.displayDeviceName}'
            : 'A4 PDF Only Fallback');

    return Container(
      key: const Key('diag_printer_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.border,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.print_outlined, color: AppColors.textPrimary),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Text(
                  'Thermal Printer Diagnostics',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            '$modeLabel • Queued jobs: $queuedJobsCount',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          CounterButton(
            key: const Key('diag_test_print_btn'),
            label: 'Run Test Print (SLTEST01)',
            icon: Icons.print_outlined,
            variant: CounterButtonVariant.secondary,
            expand: true,
            isLoading: isPrinting,
            onPressed: onRunTestPrint,
          ),
        ],
      ),
    );
  }
}

class _CashDrawerDiagCard extends StatelessWidget {
  const _CashDrawerDiagCard({
    required this.drawerState,
    required this.onTestKickPin,
  });

  final CashDrawerState drawerState;
  final VoidCallback onTestKickPin;

  @override
  Widget build(BuildContext context) {
    final cfg = drawerState.config;
    return Container(
      key: const Key('diag_drawer_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.border,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.point_of_sale_outlined,
                color: AppColors.textPrimary,
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Text(
                  'RJ11 Cash Drawer Kick',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(
                'Kicks: ${drawerState.totalKicksThisSession}',
                key: const Key('diag_drawer_kick_count'),
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            '${cfg.drawerPin.label} • ${cfg.pulseOnMs}ms/${cfg.pulseOffMs}ms',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          CounterButton(
            key: const Key('diag_drawer_test_btn'),
            label: 'Test Drawer Kick (PIN)',
            icon: Icons.lock_open_outlined,
            variant: CounterButtonVariant.secondary,
            expand: true,
            isLoading: drawerState.isBusy,
            onPressed: onTestKickPin,
          ),
        ],
      ),
    );
  }
}

class _PoleDisplayDiagCard extends StatelessWidget {
  const _PoleDisplayDiagCard({
    required this.poleState,
    required this.onSendWelcome,
    required this.onSendSampleItem,
    required this.onClearDisplay,
  });

  final PoleDisplayState poleState;
  final VoidCallback onSendWelcome;
  final VoidCallback onSendSampleItem;
  final VoidCallback onClearDisplay;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('diag_pole_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.border,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.tv_outlined, color: AppColors.textPrimary),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Text(
                  '2×20 Customer Pole Display',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(
                poleState.config.poleProtocol.label,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Container(
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(AppTokens.radiusSm),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  poleState.line1,
                  key: const Key('diag_pole_line1'),
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 15,
                    letterSpacing: 1.1,
                    color: Color(0xFF6EE7B7),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  poleState.line2,
                  key: const Key('diag_pole_line2'),
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 15,
                    letterSpacing: 1.1,
                    color: Color(0xFF6EE7B7),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Wrap(
            spacing: AppTokens.spaceSm,
            runSpacing: AppTokens.spaceSm,
            children: [
              CounterButton(
                key: const Key('diag_pole_welcome_btn'),
                label: 'Send Welcome',
                variant: CounterButtonVariant.secondary,
                onPressed: onSendWelcome,
              ),
              CounterButton(
                key: const Key('diag_pole_sample_btn'),
                label: 'Sample Item',
                variant: CounterButtonVariant.secondary,
                onPressed: onSendSampleItem,
              ),
              CounterButton(
                key: const Key('diag_pole_clear_btn'),
                label: 'Clear',
                variant: CounterButtonVariant.secondary,
                onPressed: onClearDisplay,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DiagNoticeBanner extends StatelessWidget {
  const _DiagNoticeBanner({
    required this.message,
    required this.isError,
    super.key,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: isError ? AppColors.dangerSoft : AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: isError ? AppColors.dangerBorder : AppColors.primaryBorder,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Text(
        message,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: isError ? AppColors.danger : AppColors.textPrimary,
            ),
      ),
    );
  }
}
