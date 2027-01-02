// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/router.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/money/paise_formatter.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/services/display/customer_display_server.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Connection status for a secondary tablet/phone mirror client (`Phase 113`).
enum CustomerMirrorConnectionState {
  disconnected,
  connecting,
  connected,
  reconnecting,
  error,
}

/// WebSocket client streaming live [CustomerDisplaySnapshot] updates from a
/// counter's [CustomerDisplayServer] with automatic reconnect (`Phase 113`).
class CustomerMirrorClient {
  CustomerMirrorClient({
    this.autoReconnect = true,
    this.reconnectDelay = const Duration(seconds: 2),
  });

  final bool autoReconnect;
  final Duration reconnectDelay;

  final StreamController<CustomerDisplaySnapshot> _snapshots =
      StreamController<CustomerDisplaySnapshot>.broadcast();
  final StreamController<CustomerMirrorConnectionState> _states =
      StreamController<CustomerMirrorConnectionState>.broadcast();

  WebSocket? _socket;
  StreamSubscription<dynamic>? _sub;
  Timer? _reconnectTimer;
  Uri? _targetWsUri;
  bool _disposed = false;
  bool _manualDisconnect = false;

  CustomerDisplaySnapshot? _latestSnapshot;
  CustomerMirrorConnectionState _state =
      CustomerMirrorConnectionState.disconnected;

  Stream<CustomerDisplaySnapshot> get snapshots => _snapshots.stream;
  Stream<CustomerMirrorConnectionState> get states => _states.stream;
  CustomerDisplaySnapshot? get latestSnapshot => _latestSnapshot;
  CustomerMirrorConnectionState get currentState => _state;

  /// Normalizes either an HTTP pairing QR URI (`http://ip:port/?token=...`) or
  /// a direct WebSocket URI (`ws://ip:port/ws?token=...`) into a `/ws` URI.
  static Uri normalizeWsUri(Uri rawUri) {
    final scheme = switch (rawUri.scheme) {
      'https' || 'wss' => 'wss',
      _ => 'ws',
    };
    final path = (rawUri.path.isEmpty || rawUri.path == '/') ? '/ws' : rawUri.path;
    return rawUri.replace(scheme: scheme, path: path);
  }

  Future<void> connect(Uri rawUri) async {
    if (_disposed) return;
    _manualDisconnect = false;
    _reconnectTimer?.cancel();
    _targetWsUri = normalizeWsUri(rawUri);
    await _openSocket();
  }

  Future<void> _openSocket() async {
    final uri = _targetWsUri;
    if (uri == null || _disposed || _manualDisconnect) return;

    _emitState(
      _state == CustomerMirrorConnectionState.reconnecting
          ? CustomerMirrorConnectionState.reconnecting
          : CustomerMirrorConnectionState.connecting,
    );

    try {
      await _sub?.cancel();
      await _socket?.close();
      final socket =
          await WebSocket.connect(uri.toString()).timeout(const Duration(seconds: 5));
      if (_disposed || _manualDisconnect) {
        await socket.close();
        return;
      }
      _socket = socket;
      _emitState(CustomerMirrorConnectionState.connected);

      _sub = socket.listen(
        (dynamic data) {
          if (data is! String || _disposed) return;
          try {
            final decoded = jsonDecode(data);
            if (decoded is Map<dynamic, dynamic>) {
              final snapshot = CustomerDisplaySnapshot.fromJson(
                Map<String, Object?>.from(decoded),
              );
              _latestSnapshot = snapshot;
              if (!_snapshots.isClosed) {
                _snapshots.add(snapshot);
              }
            }
          } on Object {
            // Ignore malformed individual frame.
          }
        },
        onDone: _handleDrop,
        onError: (Object _) => _handleDrop(),
        cancelOnError: true,
      );
    } on Object {
      _handleDrop();
    }
  }

  void _handleDrop() {
    if (_disposed || _manualDisconnect) {
      _emitState(CustomerMirrorConnectionState.disconnected);
      return;
    }
    if (!autoReconnect) {
      _emitState(CustomerMirrorConnectionState.error);
      return;
    }
    _emitState(CustomerMirrorConnectionState.reconnecting);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(reconnectDelay, () {
      unawaited(_openSocket());
    });
  }

  Future<void> disconnect() async {
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    await _sub?.cancel();
    _sub = null;
    try {
      await _socket?.close().timeout(const Duration(milliseconds: 200));
    } on Object {
      // Ignore close handshake timeout on teardown.
    }
    _socket = null;
    _emitState(CustomerMirrorConnectionState.disconnected);
  }

  void _emitState(CustomerMirrorConnectionState next) {
    _state = next;
    if (!_states.isClosed) {
      _states.add(next);
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await disconnect();
    await _snapshots.close();
    await _states.close();
  }
}

/// Secondary tablet/phone customer-facing mirror displaying live cart lines,
/// running `₹` totals, and dynamic NPCI UPI QR (`Phase 113`).
class CustomerMirrorScreen extends StatefulWidget {
  const CustomerMirrorScreen({
    this.initialUri,
    this.client,
    super.key,
  });

  final Uri? initialUri;
  final CustomerMirrorClient? client;

  @override
  State<CustomerMirrorScreen> createState() => _CustomerMirrorScreenState();
}

class _CustomerMirrorScreenState extends State<CustomerMirrorScreen> {
  late final CustomerMirrorClient _client;
  late final bool _ownsClient;
  final TextEditingController _urlController = TextEditingController();

  StreamSubscription<CustomerDisplaySnapshot>? _snapshotSub;
  StreamSubscription<CustomerMirrorConnectionState>? _stateSub;

  CustomerDisplaySnapshot? _snapshot;
  CustomerMirrorConnectionState _connState =
      CustomerMirrorConnectionState.disconnected;
  String? _inputError;

  @override
  void initState() {
    super.initState();
    _ownsClient = widget.client == null;
    _client = widget.client ?? CustomerMirrorClient();
    _snapshot = _client.latestSnapshot;
    _connState = _client.currentState;

    _snapshotSub = _client.snapshots.listen((CustomerDisplaySnapshot s) {
      if (!mounted) return;
      setState(() {
        _snapshot = s;
      });
    });
    _stateSub = _client.states.listen((CustomerMirrorConnectionState st) {
      if (!mounted) return;
      setState(() {
        _connState = st;
      });
    });

    final initial = widget.initialUri;
    if (initial != null) {
      _urlController.text = initial.toString();
      if (_client.currentState == CustomerMirrorConnectionState.disconnected) {
        unawaited(_client.connect(initial));
      }
    }
  }

  @override
  void dispose() {
    _snapshotSub?.cancel();
    _stateSub?.cancel();
    _urlController.dispose();
    if (_ownsClient) {
      unawaited(_client.dispose());
    }
    super.dispose();
  }

  Future<void> _connectFromInput() async {
    final raw = _urlController.text.trim();
    final parsed = Uri.tryParse(raw);
    if (parsed == null ||
        !parsed.hasScheme ||
        parsed.host.isEmpty ||
        (parsed.queryParameters['token']?.isEmpty ?? true)) {
      setState(() {
        _inputError =
            'Enter the pairing URL from the counter phone (including ?token=...).';
      });
      return;
    }
    setState(() {
      _inputError = null;
    });
    await _client.connect(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    final shopTitle = snapshot?.shopName ?? 'Customer Display';

    return AppShell(
      title: shopTitle,
      useScreenPadding: false,
      actions: <Widget>[
        Padding(
          padding: const EdgeInsets.only(right: AppTokens.spaceSm),
          child: Center(
            child: _MirrorStatusPill(
              key: const Key('mirror_connection_pill'),
              state: _connState,
            ),
          ),
        ),
      ],
      body: snapshot == null
          ? _PairingPromptView(
              controller: _urlController,
              errorMessage: _inputError,
              isConnecting:
                  _connState == CustomerMirrorConnectionState.connecting,
              onConnect: () => unawaited(_connectFromInput()),
            )
          : _LiveCustomerBillView(snapshot: snapshot),
    );
  }
}

class _PairingPromptView extends StatelessWidget {
  const _PairingPromptView({
    required this.controller,
    required this.errorMessage,
    required this.isConnecting,
    required this.onConnect,
  });

  final TextEditingController controller;
  final String? errorMessage;
  final bool isConnecting;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppTokens.screenMargin),
        child: Container(
          padding: const EdgeInsets.all(AppTokens.spaceLg),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: AppColors.cream.withValues(alpha: 0.75),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.tv_rounded,
                    size: 34,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Text(
                'Pair Customer Display',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppTokens.spaceSm),
              Text(
                'Enter the local Wi-Fi URL shown in Settings -> Customer Mirror Display on the billing phone.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppTokens.spaceLg),
              TextField(
                key: const Key('mirror_pairing_url_field'),
                controller: controller,
                decoration: InputDecoration(
                  labelText: 'Counter Mirror URL',
                  hintText: 'http://192.168.1.10:8090/?token=ABCD1234',
                  prefixIcon: const Icon(Icons.link_rounded),
                  errorText: errorMessage,
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              CounterButton.primaryCta(
                key: const Key('mirror_connect_btn'),
                label: 'Connect to Counter',
                icon: Icons.cast_connected_rounded,
                isLoading: isConnecting,
                onPressed: onConnect,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveCustomerBillView extends StatelessWidget {
  const _LiveCustomerBillView({required this.snapshot});

  final CustomerDisplaySnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final showUpiQr =
        snapshot.upiDuePaise > 0 && snapshot.upiQrUri != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: snapshot.items.isEmpty
              ? Center(
                  key: const Key('mirror_idle_view'),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.storefront_outlined,
                        size: 56,
                        color: AppColors.primary,
                      ),
                      const SizedBox(height: AppTokens.spaceMd),
                      Text(
                        'Welcome to ${snapshot.shopName}',
                        style: textTheme.headlineSmall,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppTokens.spaceXs),
                      Text(
                        'Your bill items will appear here live.',
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  key: const Key('mirror_items_list'),
                  padding: const EdgeInsets.all(AppTokens.screenMargin),
                  itemCount: snapshot.items.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, color: AppColors.borderSubtle),
                  itemBuilder: (BuildContext ctx, int index) {
                    final item = snapshot.items[index];
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppTokens.spaceSm,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  style: textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  item.qtyLabel,
                                  style: textTheme.bodyMedium?.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            PaiseFormatter.format(item.lineTotalPaise),
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        if (showUpiQr)
          Container(
            key: const Key('mirror_upi_qr_card'),
            margin: const EdgeInsets.fromLTRB(
              AppTokens.screenMargin,
              0,
              AppTokens.screenMargin,
              AppTokens.spaceSm,
            ),
            padding: const EdgeInsets.all(AppTokens.spaceMd),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(AppTokens.radiusMd),
              border: Border.all(
                color: AppColors.primaryBorder,
                width: AppTokens.borderWidth,
              ),
            ),
            child: Row(
              children: [
                Container(
                  color: AppColors.surface,
                  padding: const EdgeInsets.all(AppTokens.spaceXs),
                  child: BarcodeWidget(
                    barcode: Barcode.qrCode(),
                    data: snapshot.upiQrUri!,
                    width: 112,
                    height: 112,
                    drawText: false,
                  ),
                ),
                const SizedBox(width: AppTokens.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Scan & Pay via UPI',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceXs),
                      Text(
                        'UPI Due: ${PaiseFormatter.format(snapshot.upiDuePaise)}',
                        style: textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: AppTokens.spaceXs),
                      Text(
                        'Verify "${snapshot.shopName}" in your UPI app before paying.',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        Container(
          key: const Key('mirror_total_footer'),
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenMargin,
            AppTokens.spaceMd,
            AppTokens.screenMargin,
            AppTokens.spaceLg,
          ),
          decoration: const BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (snapshot.discountPaise > 0) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Subtotal',
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.cream.withValues(alpha: 0.85),
                      ),
                    ),
                    Text(
                      PaiseFormatter.format(snapshot.subtotalPaise),
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.cream,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Discount',
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.cream.withValues(alpha: 0.85),
                      ),
                    ),
                    Text(
                      '-${PaiseFormatter.format(snapshot.discountPaise)}',
                      style: textTheme.bodyMedium?.copyWith(
                        color: const Color(0xFFA7F3C0),
                        fontWeight: FontWeight.w700,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Divider(
                    height: 1,
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                ),
              ],
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    snapshot.status == CustomerDisplayStatus.paid
                        ? 'PAID'
                        : 'TOTAL',
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.cream,
                      letterSpacing: 0.6,
                    ),
                  ),
                  Text(
                    PaiseFormatter.format(snapshot.totalPaise),
                    key: const Key('mirror_total_amount_text'),
                    style: textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MirrorStatusPill extends StatelessWidget {
  const _MirrorStatusPill({required this.state, super.key});

  final CustomerMirrorConnectionState state;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (state) {
      CustomerMirrorConnectionState.connected => ('LIVE', AppColors.primary),
      CustomerMirrorConnectionState.connecting ||
      CustomerMirrorConnectionState.reconnecting =>
        ('SYNCING', AppColors.warning),
      CustomerMirrorConnectionState.error => ('ERROR', AppColors.danger),
      CustomerMirrorConnectionState.disconnected =>
        ('OFFLINE', AppColors.textSecondary),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.spaceSm,
        vertical: AppTokens.spaceXs,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: color),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

/// Opens the primary counter's pairing sheet to start/stop [CustomerDisplayServer]
/// and display the pairing QR for a secondary tablet or browser (`Phase 113`).
Future<void> showCustomerDisplayHostSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext _) => const CustomerDisplayHostSheet(),
  );
}

class CustomerDisplayHostSheet extends ConsumerWidget {
  const CustomerDisplayHostSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hostState = ref.watch(customerDisplayServerProvider);
    final shopName =
        ref.watch(shopProfileProvider).asData?.value?.name ?? 'BillBench Shop';

    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.spaceLg,
        12,
        AppTokens.spaceLg,
        AppTokens.spaceLg,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  ),
                ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              Text(
                'Customer Mirror Display (LAN)',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
              ),
              const SizedBox(height: AppTokens.spaceXs),
              Text(
                'Mirror live cart items, ₹ totals, and UPI QR onto a second tablet or phone browser over local Wi-Fi.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
              const SizedBox(height: AppTokens.spaceMd),
              if (hostState.errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.dangerSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    hostState.errorMessage!,
                    style: const TextStyle(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
              ],
              if (hostState.isRunning && hostState.pairingUri != null) ...[
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceMuted,
                      border: Border.all(color: AppColors.borderSubtle),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      color: Colors.white,
                      child: BarcodeWidget(
                        key: const Key('host_pairing_qr'),
                        barcode: Barcode.qrCode(),
                        data: hostState.pairingUri.toString(),
                        width: 160,
                        height: 160,
                        drawText: false,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    hostState.pairingUri.toString(),
                    key: const Key('host_pairing_url'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceSm),
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.cream.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                    ),
                    child: Text(
                      'Connected mirrors: ${hostState.connectedClientCount}',
                      key: const Key('host_client_count'),
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ),
                ),
                const SizedBox(height: AppTokens.spaceMd),
                CounterButton(
                  key: const Key('host_stop_btn'),
                  label: 'Stop Display Server',
                  variant: CounterButtonVariant.danger,
                  expand: true,
                  onPressed: () => unawaited(
                    ref
                        .read(customerDisplayServerProvider.notifier)
                        .stopServer(),
                  ),
                ),
              ] else
                CounterButton.primaryCta(
                  key: const Key('host_start_btn'),
                  label: 'Start Customer Mirror Server',
                  icon: Icons.cast_connected_outlined,
                  onPressed: () => unawaited(
                    ref
                        .read(customerDisplayServerProvider.notifier)
                        .startServer(shopName: shopName),
                  ),
                ),
              const SizedBox(height: AppTokens.spaceSm),
              CounterButton(
                key: const Key('host_open_mirror_screen_btn'),
                label: 'Open Mirror Mode on This Device',
                icon: Icons.tv_outlined,
                variant: CounterButtonVariant.secondary,
                expand: true,
                onPressed: () {
                  Navigator.of(context).pop();
                  unawaited(AppRouter.goToCustomerMirror(context));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
