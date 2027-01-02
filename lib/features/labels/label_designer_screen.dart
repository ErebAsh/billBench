// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:async';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:billbench/app/app_shell.dart';
import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/tokens.dart';
import 'package:billbench/app/widgets/counter_button.dart';
import 'package:billbench/core/errors/app_failure.dart';
import 'package:billbench/core/quantity/quantity_formatter.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/labels/label_template.dart';
import 'package:billbench/services/printer/label_template_renderer.dart';
import 'package:billbench/services/printer/label_template_store.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Visual drag-and-drop barcode sticker designer (`38×25 mm`, `50×25 mm`,
/// `A4 3×8`) supporting pointer drag, `1 mm` D-pad nudging, and PDF export (`Phase 110`).
class LabelDesignerScreen extends ConsumerStatefulWidget {
  const LabelDesignerScreen({super.key});

  @override
  ConsumerState<LabelDesignerScreen> createState() =>
      _LabelDesignerScreenState();
}

class _LabelDesignerScreenState extends ConsumerState<LabelDesignerScreen> {
  LabelTemplate? _workingTemplate;
  String? _loadedTemplateId;
  LabelElementType _selectedElement = LabelElementType.productName;
  bool _isSaving = false;
  bool _isTestingPdf = false;
  String? _statusMessage;
  String? _errorMessage;
  double _dragAccumXDeciMm = 0;
  double _dragAccumYDeciMm = 0;

  @override
  Widget build(BuildContext context) {
    final bundle = ref.watch(labelTemplatesProvider);
    final activeFromStore = bundle.activeTemplate;
    if (_workingTemplate == null || _loadedTemplateId != activeFromStore.id) {
      _workingTemplate = activeFromStore;
      _loadedTemplateId = activeFromStore.id;
    }

    final template = _workingTemplate!;
    final selected = template.elementOf(_selectedElement) ??
        template.elements.first;
    final shopName =
        ref.watch(shopProfileProvider).asData?.value?.name ?? 'BillBench Shop';
    final now = ref.watch(appClockProvider).now();
    final sampleItem = A4LabelPdfItem(
      shopName: shopName,
      productName: 'Sugar',
      localName: 'चीनी',
      unit: ProductUnit.kg,
      unitPricePaise: 4400,
      qty: 750,
      pricePaise: 3300,
      packedAt: now,
      code: 'SL1048',
    );

    return AppShell(
      title: 'Label Designer',
      actions: <Widget>[
        Padding(
          padding: const EdgeInsets.only(right: AppTokens.spaceSm),
          child: TextButton.icon(
            key: const Key('designer_reset_btn'),
            style: TextButton.styleFrom(
              minimumSize: const Size(
                AppTokens.minTouchTarget,
                AppTokens.minTouchTarget,
              ),
            ),
            onPressed: () => unawaited(_resetActive()),
            icon: const Icon(Icons.restart_alt_outlined, size: 18),
            label: const Text('Reset'),
          ),
        ),
      ],
      bottomCta: Row(
        children: [
          Expanded(
            child: CounterButton(
              key: const Key('designer_test_pdf_btn'),
              label: 'Test PDF',
              icon: Icons.picture_as_pdf_outlined,
              variant: CounterButtonVariant.secondary,
              minHeight: AppTokens.primaryCtaHeight,
              expand: true,
              isLoading: _isTestingPdf,
              onPressed: _isSaving
                  ? null
                  : () => unawaited(_exportSamplePdf(template, sampleItem)),
            ),
          ),
          const SizedBox(width: AppTokens.spaceSm),
          Expanded(
            flex: 2,
            child: CounterButton.primaryCta(
              key: const Key('designer_save_btn'),
              label: 'Save Template',
              icon: Icons.save_outlined,
              isLoading: _isSaving,
              onPressed: _isTestingPdf ? null : () => unawaited(_save(template)),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: AppTokens.spaceLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Sticker Size & Preset',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: Row(
                children: [
                  for (final preset in LabelPresetSize.values)
                    Expanded(
                      child: Material(
                        color: template.presetSize == preset
                            ? AppColors.primary
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          key: Key('designer_preset_${preset.name}'),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => unawaited(_selectPreset(bundle, preset)),
                          child: Container(
                            constraints: const BoxConstraints(
                              minHeight: AppTokens.minTouchTarget,
                            ),
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                preset.label,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: template.presetSize == preset
                                      ? Colors.white
                                      : AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.cardGap),
            _DesignerCanvas(
              key: const Key('designer_canvas'),
              template: template,
              sampleItem: sampleItem,
              selectedElement: selected.type,
              onSelectElement: (LabelElementType type) {
                setState(() {
                  _selectedElement = type;
                  _dragAccumXDeciMm = 0;
                  _dragAccumYDeciMm = 0;
                });
              },
              onDragDeltaDeciMm: (double dxDeciMm, double dyDeciMm) {
                _dragAccumXDeciMm += dxDeciMm;
                _dragAccumYDeciMm += dyDeciMm;
                final stepThreshold = template.snapToGrid ? 10.0 : 1.0;
                final int moveX = _dragAccumXDeciMm.abs() >= stepThreshold
                    ? _dragAccumXDeciMm.truncate()
                    : 0;
                final int moveY = _dragAccumYDeciMm.abs() >= stepThreshold
                    ? _dragAccumYDeciMm.truncate()
                    : 0;
                if (moveX == 0 && moveY == 0) return;

                _dragAccumXDeciMm -= moveX;
                _dragAccumYDeciMm -= moveY;
                setState(() {
                  _workingTemplate = template.moveElement(
                    selected.type,
                    deltaXDeciMm: moveX,
                    deltaYDeciMm: moveY,
                  );
                });
              },
            ),
            const SizedBox(height: AppTokens.spaceSm + 2),
            Row(
              children: [
                Expanded(
                  child: Material(
                    color: AppColors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: AppColors.borderSubtle),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SwitchListTile.adaptive(
                      key: const Key('designer_snap_switch'),
                      dense: true,
                      title: const Text(
                        '1 mm Snap',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                      value: template.snapToGrid,
                      onChanged: (bool next) {
                        setState(() {
                          _workingTemplate =
                              template.copyWith(snapToGrid: next);
                        });
                      },
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Material(
                    color: AppColors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: AppColors.borderSubtle),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SwitchListTile.adaptive(
                      key: const Key('designer_border_switch'),
                      dense: true,
                      title: const Text(
                        'Border',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                      value: template.showBorder,
                      onChanged: (bool next) {
                        setState(() {
                          _workingTemplate =
                              template.copyWith(showBorder: next);
                        });
                      },
                    ),
                  ),
                ),
              ],
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: AppTokens.cardGap),
              _StatusNotice(
                key: const Key('designer_status_banner'),
                message: _statusMessage!,
                isError: false,
              ),
            ],
            if (_errorMessage != null) ...[
              const SizedBox(height: AppTokens.cardGap),
              _StatusNotice(
                key: const Key('designer_error_banner'),
                message: _errorMessage!,
                isError: true,
              ),
            ],
            const SizedBox(height: AppTokens.cardGap),
            Text(
              'Elements (Tap to Edit)',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
            ),
            const SizedBox(height: AppTokens.spaceSm),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final element in template.elements) ...[
                    Material(
                      color: element.type == selected.type
                          ? AppColors.primary
                          : AppColors.surface,
                      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                      child: InkWell(
                        key: Key('designer_elem_${element.type.name}'),
                        borderRadius: BorderRadius.circular(
                          AppTokens.radiusPill,
                        ),
                        onTap: () {
                          setState(() {
                            _selectedElement = element.type;
                          });
                        },
                        child: Container(
                          constraints: const BoxConstraints(
                            minHeight: AppTokens.minTouchTarget,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              AppTokens.radiusPill,
                            ),
                            border: Border.all(
                              color: element.type == selected.type
                                  ? AppColors.primary
                                  : AppColors.borderSubtle,
                            ),
                          ),
                          child: Text(
                            element.visible
                                ? element.type.displayName
                                : '${element.type.displayName} (Off)',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: element.type == selected.type
                                  ? Colors.white
                                  : (element.visible
                                      ? AppColors.textPrimary
                                      : AppColors.textSecondary),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppTokens.cardGap),
            _ElementInspectorCard(
              element: selected,
              onToggleVisible: (bool visible) {
                setState(() {
                  _workingTemplate = template.updateElement(
                    selected.type,
                    visible: visible,
                  );
                });
              },
              onToggleBold: (bool bold) {
                setState(() {
                  _workingTemplate = template.updateElement(
                    selected.type,
                    bold: bold,
                  );
                });
              },
              onFontDelta: (int delta) {
                setState(() {
                  _workingTemplate = template.updateElement(
                    selected.type,
                    fontSizePt: selected.fontSizePt + delta,
                  );
                });
              },
              onNudge: (int dxDeciMm, int dyDeciMm) {
                setState(() {
                  _workingTemplate = template.moveElement(
                    selected.type,
                    deltaXDeciMm: dxDeciMm,
                    deltaYDeciMm: dyDeciMm,
                  );
                });
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectPreset(
    LabelTemplateBundle bundle,
    LabelPresetSize preset,
  ) async {
    final matchingId = switch (preset) {
      LabelPresetSize.mm38x25 => LabelTemplate.default38x25Id,
      LabelPresetSize.mm50x25 => LabelTemplate.default50x25Id,
      LabelPresetSize.a4ThreeByEight => LabelTemplate.defaultA43x8Id,
    };
    final matching = bundle.templates
        .where((LabelTemplate t) => t.id == matchingId || t.presetSize == preset)
        .firstOrNull;
    if (matching != null) {
      await ref.read(labelTemplatesProvider.notifier).selectTemplate(matching.id);
      if (!mounted) return;
      setState(() {
        _workingTemplate = matching;
        _loadedTemplateId = matching.id;
        _statusMessage = 'Loaded ${matching.name}.';
        _errorMessage = null;
      });
    }
  }

  Future<void> _save(LabelTemplate template) async {
    setState(() {
      _isSaving = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      await ref.read(labelTemplatesProvider.notifier).saveActiveTemplate(template);
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _statusMessage = 'Saved "${template.name}".';
      });
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = failure.message;
      });
    }
  }

  Future<void> _resetActive() async {
    await ref.read(labelTemplatesProvider.notifier).resetActiveToPresetDefault();
    if (!mounted) return;
    final refreshed = ref.read(labelTemplatesProvider).activeTemplate;
    setState(() {
      _workingTemplate = refreshed;
      _loadedTemplateId = refreshed.id;
      _statusMessage = 'Reset layout to ${refreshed.presetSize.label} default.';
      _errorMessage = null;
    });
  }

  Future<void> _exportSamplePdf(
    LabelTemplate template,
    A4LabelPdfItem sampleItem,
  ) async {
    setState(() {
      _isTestingPdf = true;
      _errorMessage = null;
    });
    try {
      final bytes = await ref.read(labelTemplateRendererProvider).renderPdfBytes(
            template: template,
            items: <A4LabelPdfItem>[sampleItem],
          );
      if (!mounted) return;
      await ref.read(a4PdfPrintProvider)(bytes, 'BillBench ${template.name}');
      if (!mounted) return;
      setState(() {
        _isTestingPdf = false;
        _statusMessage = 'Generated ${template.presetSize.label} test PDF.';
      });
    } on AppFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _isTestingPdf = false;
        _errorMessage = failure.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isTestingPdf = false;
        _errorMessage = 'Unable to render test PDF.';
      });
    }
  }
}

class _DesignerCanvas extends StatelessWidget {
  const _DesignerCanvas({
    required this.template,
    required this.sampleItem,
    required this.selectedElement,
    required this.onSelectElement,
    required this.onDragDeltaDeciMm,
    super.key,
  });

  final LabelTemplate template;
  final A4LabelPdfItem sampleItem;
  final LabelElementType selectedElement;
  final ValueChanged<LabelElementType> onSelectElement;
  final void Function(double dxDeciMm, double dyDeciMm) onDragDeltaDeciMm;

  @override
  Widget build(BuildContext context) {
    final aspect =
        template.presetSize.widthDeciMm / template.presetSize.heightDeciMm;

    return Container(
      padding: const EdgeInsets.all(AppTokens.spaceSm),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: AppColors.border,
          width: AppTokens.borderWidth,
        ),
      ),
      child: AspectRatio(
        aspectRatio: aspect,
        child: LayoutBuilder(
          builder: (BuildContext ctx, BoxConstraints constraints) {
            final pxPerDeciMmX =
                constraints.maxWidth / template.presetSize.widthDeciMm;
            final pxPerDeciMmY =
                constraints.maxHeight / template.presetSize.heightDeciMm;

            return Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: template.showBorder
                    ? Border.all(
                        color: AppColors.textPrimary,
                        width: 1.5,
                      )
                    : null,
              ),
              child: Stack(
                children: [
                  if (template.snapToGrid)
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _GridPainter(
                          widthDeciMm: template.presetSize.widthDeciMm,
                          heightDeciMm: template.presetSize.heightDeciMm,
                        ),
                      ),
                    ),
                  for (final element in template.elements)
                    if (element.visible)
                      Positioned(
                        left: element.xDeciMm * pxPerDeciMmX,
                        top: element.yDeciMm * pxPerDeciMmY,
                        width: element.widthDeciMm * pxPerDeciMmX,
                        height: element.heightDeciMm * pxPerDeciMmY,
                        child: GestureDetector(
                          key: Key('canvas_elem_${element.type.name}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onSelectElement(element.type),
                          onPanStart: (_) => onSelectElement(element.type),
                          onPanUpdate: (DragUpdateDetails details) {
                            onDragDeltaDeciMm(
                              details.delta.dx / pxPerDeciMmX,
                              details.delta.dy / pxPerDeciMmY,
                            );
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: element.type == selectedElement
                                    ? AppColors.primary
                                    : AppColors.borderSubtle,
                                width: element.type == selectedElement ? 2 : 1,
                              ),
                              color: element.type == selectedElement
                                  ? AppColors.primarySoft.withValues(alpha: 0.45)
                                  : Colors.transparent,
                            ),
                            child: _buildElementPreview(
                              ctx,
                              element,
                              pxPerDeciMmY,
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildElementPreview(
    BuildContext context,
    LabelTemplateElement element,
    double pxPerDeciMmY,
  ) {
    final value = LabelTemplateRenderer.resolveElementValue(
      element.type,
      sampleItem,
    );

    if (element.type == LabelElementType.code128Barcode) {
      return BarcodeWidget(
        barcode: Barcode.code128(),
        data: value,
        drawText: true,
        style: const TextStyle(fontSize: 9, color: AppColors.textPrimary),
      );
    }
    if (element.type == LabelElementType.qrCode) {
      return BarcodeWidget(
        barcode: Barcode.qrCode(),
        data: value,
        drawText: false,
      );
    }

    final textAlign = switch (element.align) {
      LabelElementAlign.left => TextAlign.left,
      LabelElementAlign.center => TextAlign.center,
      LabelElementAlign.right => TextAlign.right,
    };

    return Align(
      alignment: switch (element.align) {
        LabelElementAlign.left => Alignment.centerLeft,
        LabelElementAlign.center => Alignment.center,
        LabelElementAlign.right => Alignment.centerRight,
      },
      child: Text(
        value,
        textAlign: textAlign,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: (element.fontSizePt * pxPerDeciMmY * 1.4).clamp(9.0, 22.0),
          fontWeight: element.bold ? FontWeight.w700 : FontWeight.w500,
          color: element.type == LabelElementType.mrpPrice
              ? AppColors.primary
              : AppColors.textPrimary,
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  const _GridPainter({
    required this.widthDeciMm,
    required this.heightDeciMm,
  });

  final int widthDeciMm;
  final int heightDeciMm;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.borderSubtle
      ..strokeWidth = 0.6;

    // Draw 5 mm lines (50 deciMm) to keep canvas crisp and readable.
    for (var x = 50; x < widthDeciMm; x += 50) {
      final px = (x / widthDeciMm) * size.width;
      canvas.drawLine(Offset(px, 0), Offset(px, size.height), paint);
    }
    for (var y = 50; y < heightDeciMm; y += 50) {
      final py = (y / heightDeciMm) * size.height;
      canvas.drawLine(Offset(0, py), Offset(size.width, py), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) =>
      oldDelegate.widthDeciMm != widthDeciMm ||
      oldDelegate.heightDeciMm != heightDeciMm;
}

class _ElementInspectorCard extends StatelessWidget {
  const _ElementInspectorCard({
    required this.element,
    required this.onToggleVisible,
    required this.onToggleBold,
    required this.onFontDelta,
    required this.onNudge,
  });

  final LabelTemplateElement element;
  final ValueChanged<bool> onToggleVisible;
  final ValueChanged<bool> onToggleBold;
  final ValueChanged<int> onFontDelta;
  final void Function(int dxDeciMm, int dyDeciMm) onNudge;

  @override
  Widget build(BuildContext context) {
    final xMm = (element.xDeciMm / 10).toStringAsFixed(1);
    final yMm = (element.yDeciMm / 10).toStringAsFixed(1);

    return Container(
      key: const Key('designer_inspector_card'),
      padding: const EdgeInsets.all(AppTokens.spaceMd),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Selected: ${element.type.displayName}',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.cream.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                ),
                child: Text(
                  'X: $xMm mm • Y: $yMm mm',
                  key: const Key('designer_coords_text'),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Row(
            children: [
              Expanded(
                child: Material(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  clipBehavior: Clip.antiAlias,
                  child: SwitchListTile.adaptive(
                    key: const Key('designer_elem_visible_switch'),
                    dense: true,
                    title: const Text('Show'),
                    value: element.visible,
                    onChanged: onToggleVisible,
                  ),
                ),
              ),
              if (!element.type.isBarcode) ...[
                const SizedBox(width: AppTokens.spaceSm),
                Expanded(
                  child: Material(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                    clipBehavior: Clip.antiAlias,
                    child: SwitchListTile.adaptive(
                      key: const Key('designer_elem_bold_switch'),
                      dense: true,
                      title: const Text('Bold'),
                      value: element.bold,
                      onChanged: onToggleBold,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppTokens.spaceSm),
          Wrap(
            spacing: AppTokens.spaceSm,
            runSpacing: AppTokens.spaceSm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              CounterButton(
                key: const Key('designer_nudge_left'),
                label: '←',
                variant: CounterButtonVariant.secondary,
                onPressed: () => onNudge(-10, 0),
              ),
              CounterButton(
                key: const Key('designer_nudge_up'),
                label: '↑',
                variant: CounterButtonVariant.secondary,
                onPressed: () => onNudge(0, -10),
              ),
              CounterButton(
                key: const Key('designer_nudge_down'),
                label: '↓',
                variant: CounterButtonVariant.secondary,
                onPressed: () => onNudge(0, 10),
              ),
              CounterButton(
                key: const Key('designer_nudge_right'),
                label: '→',
                variant: CounterButtonVariant.secondary,
                onPressed: () => onNudge(10, 0),
              ),
              if (!element.type.isBarcode) ...[
                CounterButton(
                  key: const Key('designer_font_dec'),
                  label: 'A-',
                  variant: CounterButtonVariant.secondary,
                  onPressed: element.fontSizePt > LabelTemplateElement.minFontSizePt
                      ? () => onFontDelta(-1)
                      : null,
                ),
                CounterButton(
                  key: const Key('designer_font_inc'),
                  label: 'A+',
                  variant: CounterButtonVariant.secondary,
                  onPressed: element.fontSizePt < LabelTemplateElement.maxFontSizePt
                      ? () => onFontDelta(1)
                      : null,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusNotice extends StatelessWidget {
  const _StatusNotice({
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
