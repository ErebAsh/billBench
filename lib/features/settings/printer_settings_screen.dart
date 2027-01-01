// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/features/settings/widgets/settings_ui.dart';
import 'package:billbench/services/printer/print_queue_service.dart';
import 'package:billbench/services/printer/raw_socket_printer.dart';
import 'package:billbench/services/printing/bluetooth_printer_manager.dart';
import 'package:billbench/services/printing/label_printer_service.dart';
import 'package:billbench/services/printing/printer_config_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Printer output mode, Android Bluetooth pairing, and `50 × 25 mm` test print
/// configuration screen (`F5`, `F6`).
class PrinterSettingsScreen extends ConsumerWidget {
  const PrinterSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(printerSettingsProvider);
    final notifier = ref.read(printerSettingsProvider.notifier);
    final shopName =
        ref.watch(shopProfileProvider).asData?.value?.name ?? 'BillBench Shop';

    return SettingsWaveScaffold(
      title: 'Printer Settings',
      subtitle: 'Bluetooth thermal, LAN sockets & A4 label PDF output.',
      bottomCta: CounterButton.primaryCta(
        key: const ValueKey<String>('printer_test_label_btn'),
        label: 'Print Test 50×25 mm Label',
        icon: Icons.print_outlined,
        isLoading: state.isPrintingTest,
        onPressed: state.isLoading
            ? null
            : () => unawaited(notifier.printTestLabel(shopName: shopName)),
      ),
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
            icon: Icons.print_rounded,
            title: 'Thermal & Label Printing',
            subtitle: 'Connect Bluetooth/LAN printers or use A4 PDF stickers.',
          ),
          const SizedBox(height: AppTokens.cardGap),
          _ActivePrinterCard(
            config: state.config,
            onUseA4PdfOnly: () => unawaited(notifier.useA4PdfOnly()),
          ),
          const SizedBox(height: AppTokens.cardGap),
          if (state.statusMessage != null) ...[
            _StatusBanner(
              key: const ValueKey<String>('printer_status_banner'),
              message: state.statusMessage!,
              isError: false,
            ),
            const SizedBox(height: AppTokens.cardGap),
          ],
          if (state.errorMessage != null) ...[
            _StatusBanner(
              key: const ValueKey<String>('printer_error_banner'),
              message: state.errorMessage!,
              isError: true,
            ),
            const SizedBox(height: AppTokens.cardGap),
          ],
          _ProtocolSelectorCard(
            selectedProtocol: state.config.protocol,
            onChanged: (ThermalProtocol protocol) =>
                unawaited(notifier.setProtocol(protocol)),
          ),
          const SizedBox(height: AppTokens.cardGap),
          if (state.permissionState != BluetoothPermissionState.granted) ...[
            _BluetoothPermissionCard(
              permissionState: state.permissionState,
              onRequestPermission: () =>
                  unawaited(notifier.requestPermissions()),
            ),
            const SizedBox(height: AppTokens.cardGap),
          ],
          _BluetoothDiscoverySection(
            state: state,
            onScanPressed: () => unawaited(notifier.scanDevices()),
            onSelectDevice: (BluetoothPrinterDevice device) =>
                unawaited(notifier.selectPrinter(device)),
          ),
          const SizedBox(height: AppTokens.cardGap),
          const _LanThermalPrinterCard(),
          const SizedBox(height: AppTokens.cardGap),
          const _OfflinePrintQueueCard(),
          ],
        ),
      ),
    );
  }
}

class _ActivePrinterCard extends StatelessWidget {
  const _ActivePrinterCard({
    required this.config,
    required this.onUseA4PdfOnly,
  });

  final PrinterConfig config;
  final VoidCallback onUseA4PdfOnly;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final usesThermal = config.usesThermalPrinter;

    return Container(
      key: const ValueKey<String>('printer_mode_status_card'),
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: usesThermal ? AppColors.primaryBorder : AppColors.border,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                usesThermal
                    ? Icons.bluetooth_connected_outlined
                    : Icons.picture_as_pdf_outlined,
                color:
                    usesThermal ? AppColors.primary : AppColors.textSecondary,
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Text(
                  usesThermal
                      ? 'Thermal 50×25 mm Active'
                      : 'A4 PDF Only Mode Active',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Text(
            usesThermal
                ? 'Paired printer: ${config.displayDeviceName} (${config.deviceAddress}). Automatic A4 PDF fallback remains active if offline.'
                : 'Labels & receipts open cleanly as 100%-scale A4/roll PDFs without waiting on Bluetooth hardware.',
            style: textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          CounterButton(
            key: const ValueKey<String>('printer_use_a4_pdf_btn'),
            label: usesThermal ? 'Use A4 PDF Only' : 'Using A4 PDF Only',
            icon: Icons.picture_as_pdf_outlined,
            variant: usesThermal
                ? CounterButtonVariant.secondary
                : CounterButtonVariant.tonal,
            expand: true,
            onPressed: usesThermal ? onUseA4PdfOnly : null,
          ),
        ],
      ),
    );
  }
}

class _ProtocolSelectorCard extends StatelessWidget {
  const _ProtocolSelectorCard({
    required this.selectedProtocol,
    required this.onChanged,
  });

  final ThermalProtocol selectedProtocol;
  final ValueChanged<ThermalProtocol> onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '50×25 mm Command Protocol',
            style: textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            'Use TSPL for most 2-inch sticker label rolls, or ESC/POS for raster thermal printers.',
            style: textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Row(
            children: [
              Expanded(
                child: CounterButton(
                  key: const ValueKey<String>('printer_protocol_tspl_btn'),
                  label: 'TSPL',
                  variant: selectedProtocol == ThermalProtocol.tspl
                      ? CounterButtonVariant.primary
                      : CounterButtonVariant.secondary,
                  onPressed: () => onChanged(ThermalProtocol.tspl),
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: CounterButton(
                  key: const ValueKey<String>('printer_protocol_escpos_btn'),
                  label: 'ESC/POS',
                  variant: selectedProtocol == ThermalProtocol.escPos
                      ? CounterButtonVariant.primary
                      : CounterButtonVariant.secondary,
                  onPressed: () => onChanged(ThermalProtocol.escPos),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BluetoothPermissionCard extends StatelessWidget {
  const _BluetoothPermissionCard({
    required this.permissionState,
    required this.onRequestPermission,
  });

  final BluetoothPermissionState permissionState;
  final VoidCallback onRequestPermission;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isPermanent =
        permissionState == BluetoothPermissionState.permanentlyDenied;
    final isBtOff = permissionState == BluetoothPermissionState.bluetoothOff;

    final title = isBtOff
        ? 'Bluetooth is turned off'
        : isPermanent
            ? 'Bluetooth access blocked in Android Settings'
            : 'Nearby Bluetooth permission required';

    final body = isBtOff
        ? 'Turn on phone Bluetooth to discover nearby 50×25 mm printers, or continue with A4 PDF Only.'
        : 'BillBench only requests Nearby Devices (BLUETOOTH_SCAN / BLUETOOTH_CONNECT) to print labels — never location.';

    return Container(
      key: const ValueKey<String>('printer_permission_banner'),
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: AppColors.warningSoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.warningBorder,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bluetooth_disabled_outlined,
                  color: AppColors.warning),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: Text(
                  title,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Text(
            body,
            style: textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          CounterButton(
            key: const ValueKey<String>('printer_grant_permission_btn'),
            label: isBtOff ? 'Check Bluetooth Again' : 'Allow Bluetooth Printers',
            icon: Icons.security_outlined,
            variant: CounterButtonVariant.warning,
            expand: true,
            onPressed: onRequestPermission,
          ),
        ],
      ),
    );
  }
}

class _BluetoothDiscoverySection extends StatelessWidget {
  const _BluetoothDiscoverySection({
    required this.state,
    required this.onScanPressed,
    required this.onSelectDevice,
  });

  final PrinterSettingsState state;
  final VoidCallback onScanPressed;
  final ValueChanged<BluetoothPrinterDevice> onSelectDevice;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Bluetooth Thermal Printers',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceMd),
          CounterButton(
            key: const ValueKey<String>('printer_scan_btn'),
            label: 'Scan Nearby Printers',
            icon: Icons.bluetooth_searching_outlined,
            variant: CounterButtonVariant.secondary,
            expand: true,
            isLoading: state.isScanning,
            onPressed: onScanPressed,
          ),
          if (state.devices.isNotEmpty) ...[
            const SizedBox(height: AppTokens.spaceMd),
            for (final device in state.devices) ...[
              _DeviceRow(
                device: device,
                isSelected: state.config.usesThermalPrinter &&
                    state.config.deviceAddress == device.address,
                onSelect: () => onSelectDevice(device),
              ),
              if (device != state.devices.last)
                const SizedBox(height: AppTokens.spaceSm),
            ],
          ] else if (state.permissionState == BluetoothPermissionState.granted &&
              !state.isScanning) ...[
            const SizedBox(height: AppTokens.spaceMd),
            Text(
              'Tap "Scan Nearby Printers" while your 50×25 mm Bluetooth thermal printer is turned on.',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    required this.device,
    required this.isSelected,
    required this.onSelect,
  });

  final BluetoothPrinterDevice device;
  final bool isSelected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: ValueKey<String>('printer_device_tile_${device.address}'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceMd,
        vertical: AppTokens.spaceSm,
      ),
      decoration: BoxDecoration(
        color: isSelected ? AppColors.primarySoft : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(
          color: isSelected ? AppColors.primaryBorder : AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.print_outlined,
            color: isSelected ? AppColors.primary : AppColors.textSecondary,
          ),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  device.name,
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                Text(
                  device.isBonded
                      ? '${device.address} • Paired'
                      : device.address,
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.spaceSm),
          CounterButton(
            label: isSelected ? 'Selected' : 'Use',
            variant: isSelected
                ? CounterButtonVariant.tonal
                : CounterButtonVariant.primary,
            onPressed: onSelect,
          ),
        ],
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.message,
    required this.isError,
    super.key,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: isError ? AppColors.dangerSoft : AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(
          color: isError ? AppColors.dangerBorder : AppColors.primaryBorder,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.check_circle_outline,
            color: isError ? AppColors.danger : AppColors.primary,
            size: 20,
          ),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodyMedium?.copyWith(
                color: isError ? AppColors.danger : AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LanThermalPrinterCard extends ConsumerStatefulWidget {
  const _LanThermalPrinterCard();

  @override
  ConsumerState<_LanThermalPrinterCard> createState() =>
      _LanThermalPrinterCardState();
}

class _LanThermalPrinterCardState
    extends ConsumerState<_LanThermalPrinterCard> {
  final TextEditingController _hostController = TextEditingController();
  final TextEditingController _portController = TextEditingController(
    text: '${LanPrinterConfig.defaultPort}',
  );
  String? _feedback;
  bool _isError = false;

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    super.dispose();
  }

  Future<void> _saveEndpoint() async {
    final port = int.tryParse(_portController.text.trim()) ?? -1;
    try {
      await ref.read(lanPrinterConfigProvider.notifier).saveEndpoint(
            host: _hostController.text,
            port: port,
          );
      if (!mounted) return;
      setState(() {
        _feedback =
            'Saved LAN TCP ${_hostController.text.trim()}:$port printer.';
        _isError = false;
      });
    } on AppFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _feedback = error.message;
        _isError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final lan = ref.watch(lanPrinterConfigProvider);
    if (_hostController.text.isEmpty && lan.host.isNotEmpty) {
      _hostController.text = lan.host;
      _portController.text = '${lan.port}';
    }

    return Container(
      key: const ValueKey<String>('printer_lan_card'),
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Wi-Fi / LAN Raw Socket Printer (Port 9100)',
            style: textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceXs),
          Text(
            'Send ESC/POS receipts directly to LAN thermal printers over raw TCP socket.',
            style: textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppTokens.spaceMd),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  key: const ValueKey<String>('printer_lan_host_input'),
                  controller: _hostController,
                  decoration: const InputDecoration(
                    labelText: 'Printer IP / Host',
                    hintText: '192.168.1.200',
                  ),
                ),
              ),
              const SizedBox(width: AppTokens.spaceSm),
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('printer_lan_port_input'),
                  controller: _portController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Port'),
                ),
              ),
            ],
          ),
          if (_feedback != null) ...[
            const SizedBox(height: AppTokens.spaceSm),
            Text(
              _feedback!,
              style: textTheme.bodySmall?.copyWith(
                color: _isError ? AppColors.danger : AppColors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: AppTokens.spaceMd),
          CounterButton(
            key: const ValueKey<String>('printer_lan_save_btn'),
            label: 'Save LAN Printer',
            icon: Icons.lan_outlined,
            variant: CounterButtonVariant.secondary,
            expand: true,
            onPressed: () => unawaited(_saveEndpoint()),
          ),
        ],
      ),
    );
  }
}

class _OfflinePrintQueueCard extends ConsumerWidget {
  const _OfflinePrintQueueCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final jobs = ref.watch(printQueueNotifierProvider);
    final notifier = ref.read(printQueueNotifierProvider.notifier);
    final failedJobs =
        jobs.where((PrintJob j) => j.status == PrintJobStatus.failed).toList();

    return Container(
      key: const ValueKey<String>('printer_queue_card'),
      padding: const EdgeInsets.all(AppTokens.spaceLg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppTokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Offline Print Queue (${jobs.length})',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (failedJobs.isNotEmpty)
                CounterButton(
                  key: const ValueKey<String>('printer_queue_retry_all_btn'),
                  label: 'Retry All',
                  variant: CounterButtonVariant.primary,
                  onPressed: () => unawaited(notifier.retryAllFailed()),
                ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          if (jobs.isEmpty)
            Text(
              'No queued or failed thermal print jobs.',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            )
          else
            for (final job in jobs)
              Padding(
                padding: const EdgeInsets.only(top: AppTokens.spaceSm),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Bill #${job.billNo} • ${job.status.name.toUpperCase()}',
                            style: textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          if (job.lastError != null &&
                              job.status == PrintJobStatus.failed)
                            Text(
                              job.lastError!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                color: AppColors.danger,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (job.status == PrintJobStatus.failed ||
                        job.status == PrintJobStatus.queued)
                      CounterButton(
                        key: ValueKey<String>('printer_queue_retry_${job.id}'),
                        label: 'Retry',
                        variant: CounterButtonVariant.tonal,
                        onPressed: () => unawaited(notifier.retryJob(job.id)),
                      ),
                  ],
                ),
              ),
          if (jobs.any((PrintJob j) => j.status == PrintJobStatus.printed)) ...[
            const SizedBox(height: AppTokens.spaceSm),
            TextButton(
              key: const ValueKey<String>('printer_queue_clear_btn'),
              onPressed: () => unawaited(notifier.clearCompleted()),
              child: const Text('Clear Printed Jobs'),
            ),
          ],
        ],
      ),
    );
  }
}
