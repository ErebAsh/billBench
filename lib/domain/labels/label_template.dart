// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'package:billbench/core/errors/app_failure.dart';

/// Supported physical sticker canvas dimensions stored in integer tenths of a
/// millimetre (`deciMm`) so layout math remains drift-free (`Phase 110`).
enum LabelPresetSize {
  mm38x25(
    widthDeciMm: 380,
    heightDeciMm: 250,
    label: '38 × 25 mm',
  ),
  mm50x25(
    widthDeciMm: 500,
    heightDeciMm: 250,
    label: '50 × 25 mm',
  ),
  a4ThreeByEight(
    widthDeciMm: 630,
    heightDeciMm: 335,
    label: 'A4 3 × 8',
  );

  const LabelPresetSize({
    required this.widthDeciMm,
    required this.heightDeciMm,
    required this.label,
  });

  final int widthDeciMm;
  final int heightDeciMm;
  final String label;

  /// Converts width to integer millimetres for TSPL `SIZE` directives.
  int get widthMmRound => (widthDeciMm + 5) ~/ 10;

  /// Converts height to integer millimetres for TSPL `SIZE` directives.
  int get heightMmRound => (heightDeciMm + 5) ~/ 10;
}

/// Customizable fields supported inside [LabelTemplate] (`Phase 110`).
enum LabelElementType {
  shopName('Shop Name'),
  productName('Item Name'),
  mrpPrice('MRP / Price'),
  weightQty('Weight / Qty'),
  unitRate('Unit Rate'),
  code128Barcode('Code 128'),
  qrCode('QR Code'),
  packedDate('Packed Date');

  const LabelElementType(this.displayName);

  final String displayName;

  bool get isBarcode =>
      this == LabelElementType.code128Barcode ||
      this == LabelElementType.qrCode;
}

/// Horizontal text/barcode alignment within an element bounding box.
enum LabelElementAlign {
  left,
  center,
  right,
}

/// Immutable positioned element inside a [LabelTemplate] (`Phase 110`).
class LabelTemplateElement {
  const LabelTemplateElement({
    required this.type,
    required this.xDeciMm,
    required this.yDeciMm,
    required this.widthDeciMm,
    required this.heightDeciMm,
    this.fontSizePt = defaultFontSizePt,
    this.visible = true,
    this.bold = false,
    this.align = LabelElementAlign.left,
  });

  factory LabelTemplateElement.fromJson(Map<String, Object?> json) {
    final typeRaw = json['type'] as String?;
    final type = LabelElementType.values
        .where((LabelElementType t) => t.name == typeRaw)
        .firstOrNull;
    if (type == null) {
      throw StorageFailure('Unknown label element type "$typeRaw".');
    }

    final alignRaw = json['align'] as String?;
    final align = LabelElementAlign.values
            .where((LabelElementAlign a) => a.name == alignRaw)
            .firstOrNull ??
        LabelElementAlign.left;

    return LabelTemplateElement(
      type: type,
      xDeciMm: _requireInt(json, 'xDeciMm'),
      yDeciMm: _requireInt(json, 'yDeciMm'),
      widthDeciMm: _requireInt(json, 'widthDeciMm'),
      heightDeciMm: _requireInt(json, 'heightDeciMm'),
      fontSizePt: ((json['fontSizePt'] as int?) ?? defaultFontSizePt)
          .clamp(minFontSizePt, maxFontSizePt),
      visible: (json['visible'] as bool?) ?? true,
      bold: (json['bold'] as bool?) ?? false,
      align: align,
    );
  }

  static const int minFontSizePt = 5;
  static const int maxFontSizePt = 16;
  static const int defaultFontSizePt = 8;

  final LabelElementType type;
  final int xDeciMm;
  final int yDeciMm;
  final int widthDeciMm;
  final int heightDeciMm;
  final int fontSizePt;
  final bool visible;
  final bool bold;
  final LabelElementAlign align;

  /// Converts a `deciMm` value to 203-dpi thermal dots (`8 dots/mm`).
  static int to203DpiDots(int deciMm) => (deciMm * 8 + 5) ~/ 10;

  LabelTemplateElement copyWith({
    int? xDeciMm,
    int? yDeciMm,
    int? widthDeciMm,
    int? heightDeciMm,
    int? fontSizePt,
    bool? visible,
    bool? bold,
    LabelElementAlign? align,
  }) {
    return LabelTemplateElement(
      type: type,
      xDeciMm: xDeciMm ?? this.xDeciMm,
      yDeciMm: yDeciMm ?? this.yDeciMm,
      widthDeciMm: widthDeciMm ?? this.widthDeciMm,
      heightDeciMm: heightDeciMm ?? this.heightDeciMm,
      fontSizePt:
          (fontSizePt ?? this.fontSizePt).clamp(minFontSizePt, maxFontSizePt),
      visible: visible ?? this.visible,
      bold: bold ?? this.bold,
      align: align ?? this.align,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'type': type.name,
        'xDeciMm': xDeciMm,
        'yDeciMm': yDeciMm,
        'widthDeciMm': widthDeciMm,
        'heightDeciMm': heightDeciMm,
        'fontSizePt': fontSizePt,
        'visible': visible,
        'bold': bold,
        'align': align.name,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LabelTemplateElement &&
          other.type == type &&
          other.xDeciMm == xDeciMm &&
          other.yDeciMm == yDeciMm &&
          other.widthDeciMm == widthDeciMm &&
          other.heightDeciMm == heightDeciMm &&
          other.fontSizePt == fontSizePt &&
          other.visible == visible &&
          other.bold == bold &&
          other.align == align;

  @override
  int get hashCode => Object.hash(
        type,
        xDeciMm,
        yDeciMm,
        widthDeciMm,
        heightDeciMm,
        fontSizePt,
        visible,
        bold,
        align,
      );
}

/// Customizable sticker layout template persisted locally (`Phase 110`).
class LabelTemplate {
  const LabelTemplate({
    required this.id,
    required this.name,
    required this.presetSize,
    required this.elements,
    required this.updatedAt,
    this.showBorder = true,
    this.snapToGrid = true,
  });

  factory LabelTemplate.default38x25({
    String id = default38x25Id,
    String name = 'Compact 38 × 25 mm',
    DateTime? updatedAt,
  }) {
    final ts = (updatedAt ?? DateTime.utc(2026, 1, 1)).toUtc();
    return LabelTemplate(
      id: id,
      name: name,
      presetSize: LabelPresetSize.mm38x25,
      updatedAt: ts,
      elements: const <LabelTemplateElement>[
        LabelTemplateElement(
          type: LabelElementType.shopName,
          xDeciMm: 15,
          yDeciMm: 10,
          widthDeciMm: 220,
          heightDeciMm: 30,
          fontSizePt: 6,
          bold: true,
        ),
        LabelTemplateElement(
          type: LabelElementType.packedDate,
          xDeciMm: 240,
          yDeciMm: 10,
          widthDeciMm: 125,
          heightDeciMm: 30,
          fontSizePt: 5,
          align: LabelElementAlign.right,
        ),
        LabelTemplateElement(
          type: LabelElementType.productName,
          xDeciMm: 15,
          yDeciMm: 45,
          widthDeciMm: 350,
          heightDeciMm: 40,
          fontSizePt: 8,
          bold: true,
        ),
        LabelTemplateElement(
          type: LabelElementType.weightQty,
          xDeciMm: 15,
          yDeciMm: 85,
          widthDeciMm: 170,
          heightDeciMm: 35,
          fontSizePt: 8,
        ),
        LabelTemplateElement(
          type: LabelElementType.mrpPrice,
          xDeciMm: 195,
          yDeciMm: 82,
          widthDeciMm: 170,
          heightDeciMm: 40,
          fontSizePt: 10,
          bold: true,
          align: LabelElementAlign.right,
        ),
        LabelTemplateElement(
          type: LabelElementType.unitRate,
          xDeciMm: 15,
          yDeciMm: 118,
          widthDeciMm: 200,
          heightDeciMm: 25,
          fontSizePt: 6,
          visible: false,
        ),
        LabelTemplateElement(
          type: LabelElementType.code128Barcode,
          xDeciMm: 30,
          yDeciMm: 130,
          widthDeciMm: 320,
          heightDeciMm: 105,
        ),
        LabelTemplateElement(
          type: LabelElementType.qrCode,
          xDeciMm: 255,
          yDeciMm: 130,
          widthDeciMm: 100,
          heightDeciMm: 100,
          visible: false,
        ),
      ],
    );
  }

  factory LabelTemplate.default50x25({
    String id = default50x25Id,
    String name = 'Thermal 50 × 25 mm',
    DateTime? updatedAt,
  }) {
    final ts = (updatedAt ?? DateTime.utc(2026, 1, 1)).toUtc();
    return LabelTemplate(
      id: id,
      name: name,
      presetSize: LabelPresetSize.mm50x25,
      updatedAt: ts,
      elements: const <LabelTemplateElement>[
        LabelTemplateElement(
          type: LabelElementType.shopName,
          xDeciMm: 20,
          yDeciMm: 10,
          widthDeciMm: 300,
          heightDeciMm: 30,
          fontSizePt: 7,
          bold: true,
        ),
        LabelTemplateElement(
          type: LabelElementType.packedDate,
          xDeciMm: 330,
          yDeciMm: 10,
          widthDeciMm: 150,
          heightDeciMm: 30,
          fontSizePt: 6,
          align: LabelElementAlign.right,
        ),
        LabelTemplateElement(
          type: LabelElementType.productName,
          xDeciMm: 20,
          yDeciMm: 45,
          widthDeciMm: 310,
          heightDeciMm: 42,
          fontSizePt: 9,
          bold: true,
        ),
        LabelTemplateElement(
          type: LabelElementType.mrpPrice,
          xDeciMm: 335,
          yDeciMm: 45,
          widthDeciMm: 145,
          heightDeciMm: 45,
          fontSizePt: 11,
          bold: true,
          align: LabelElementAlign.right,
        ),
        LabelTemplateElement(
          type: LabelElementType.weightQty,
          xDeciMm: 20,
          yDeciMm: 88,
          widthDeciMm: 220,
          heightDeciMm: 34,
          fontSizePt: 8,
          bold: true,
        ),
        LabelTemplateElement(
          type: LabelElementType.unitRate,
          xDeciMm: 250,
          yDeciMm: 90,
          widthDeciMm: 230,
          heightDeciMm: 30,
          fontSizePt: 7,
          align: LabelElementAlign.right,
        ),
        LabelTemplateElement(
          type: LabelElementType.code128Barcode,
          xDeciMm: 30,
          yDeciMm: 128,
          widthDeciMm: 440,
          heightDeciMm: 108,
        ),
        LabelTemplateElement(
          type: LabelElementType.qrCode,
          xDeciMm: 375,
          yDeciMm: 125,
          widthDeciMm: 100,
          heightDeciMm: 100,
          visible: false,
        ),
      ],
    );
  }

  factory LabelTemplate.defaultA43x8({
    String id = defaultA43x8Id,
    String name = 'A4 Sheet 3 × 8',
    DateTime? updatedAt,
  }) {
    final ts = (updatedAt ?? DateTime.utc(2026, 1, 1)).toUtc();
    return LabelTemplate(
      id: id,
      name: name,
      presetSize: LabelPresetSize.a4ThreeByEight,
      updatedAt: ts,
      elements: const <LabelTemplateElement>[
        LabelTemplateElement(
          type: LabelElementType.shopName,
          xDeciMm: 20,
          yDeciMm: 15,
          widthDeciMm: 390,
          heightDeciMm: 35,
          fontSizePt: 7,
          bold: true,
        ),
        LabelTemplateElement(
          type: LabelElementType.packedDate,
          xDeciMm: 420,
          yDeciMm: 15,
          widthDeciMm: 190,
          heightDeciMm: 35,
          fontSizePt: 6,
          align: LabelElementAlign.right,
        ),
        LabelTemplateElement(
          type: LabelElementType.productName,
          xDeciMm: 20,
          yDeciMm: 55,
          widthDeciMm: 410,
          heightDeciMm: 50,
          fontSizePt: 10,
          bold: true,
        ),
        LabelTemplateElement(
          type: LabelElementType.mrpPrice,
          xDeciMm: 435,
          yDeciMm: 55,
          widthDeciMm: 175,
          heightDeciMm: 55,
          fontSizePt: 12,
          bold: true,
          align: LabelElementAlign.right,
        ),
        LabelTemplateElement(
          type: LabelElementType.weightQty,
          xDeciMm: 20,
          yDeciMm: 110,
          widthDeciMm: 280,
          heightDeciMm: 40,
          fontSizePt: 9,
          bold: true,
        ),
        LabelTemplateElement(
          type: LabelElementType.unitRate,
          xDeciMm: 310,
          yDeciMm: 112,
          widthDeciMm: 300,
          heightDeciMm: 35,
          fontSizePt: 7,
          align: LabelElementAlign.right,
        ),
        LabelTemplateElement(
          type: LabelElementType.code128Barcode,
          xDeciMm: 40,
          yDeciMm: 160,
          widthDeciMm: 550,
          heightDeciMm: 150,
        ),
        LabelTemplateElement(
          type: LabelElementType.qrCode,
          xDeciMm: 480,
          yDeciMm: 160,
          widthDeciMm: 125,
          heightDeciMm: 125,
          visible: false,
        ),
      ],
    );
  }

  /// Resolves the canonical factory default matching [presetSize].
  factory LabelTemplate.forPreset(
    LabelPresetSize presetSize, {
    String? id,
    String? name,
    DateTime? updatedAt,
  }) {
    return switch (presetSize) {
      LabelPresetSize.mm38x25 => LabelTemplate.default38x25(
          id: id ?? default38x25Id,
          name: name ?? 'Compact 38 × 25 mm',
          updatedAt: updatedAt,
        ),
      LabelPresetSize.mm50x25 => LabelTemplate.default50x25(
          id: id ?? default50x25Id,
          name: name ?? 'Thermal 50 × 25 mm',
          updatedAt: updatedAt,
        ),
      LabelPresetSize.a4ThreeByEight => LabelTemplate.defaultA43x8(
          id: id ?? defaultA43x8Id,
          name: name ?? 'A4 Sheet 3 × 8',
          updatedAt: updatedAt,
        ),
    };
  }

  factory LabelTemplate.fromJson(Map<String, Object?> json) {
    final id = (json['id'] as String?)?.trim() ?? '';
    final name = (json['name'] as String?)?.trim() ?? '';
    if (id.isEmpty || name.isEmpty) {
      throw const StorageFailure('Label template missing id or name.');
    }

    final presetRaw = json['presetSize'] as String?;
    final presetSize = LabelPresetSize.values
        .where((LabelPresetSize p) => p.name == presetRaw)
        .firstOrNull;
    if (presetSize == null) {
      throw StorageFailure('Unknown label preset "$presetRaw".');
    }

    final updatedAtRaw = json['updatedAt'] as String?;
    final updatedAt =
        updatedAtRaw == null ? null : DateTime.tryParse(updatedAtRaw);
    if (updatedAt == null) {
      throw StorageFailure('Invalid template timestamp "$updatedAtRaw".');
    }

    final rawElements = json['elements'];
    if (rawElements is! List<dynamic>) {
      throw const StorageFailure('Invalid label template elements array.');
    }
    final parsedElements = rawElements
        .map(
          (dynamic e) => LabelTemplateElement.fromJson(
            Map<String, Object?>.from(e as Map<dynamic, dynamic>),
          ),
        )
        .toList(growable: false);

    final template = LabelTemplate(
      id: id,
      name: name,
      presetSize: presetSize,
      elements: parsedElements,
      showBorder: (json['showBorder'] as bool?) ?? true,
      snapToGrid: (json['snapToGrid'] as bool?) ?? true,
      updatedAt: updatedAt.toUtc(),
    );
    template.validate();
    return template;
  }

  static const String default38x25Id = 'preset_38x25';
  static const String default50x25Id = 'preset_50x25';
  static const String defaultA43x8Id = 'preset_a4_3x8';

  static const int gridStepDeciMm = 10; // 1.0 mm grid step
  static const int textMarginDeciMm = 10; // 1.0 mm outer text margin
  static const int barcodeQuietZoneDeciMm = 25; // 2.5 mm quiet zone

  final String id;
  final String name;
  final LabelPresetSize presetSize;
  final List<LabelTemplateElement> elements;
  final bool showBorder;
  final bool snapToGrid;
  final DateTime updatedAt;

  bool get isBuiltInPreset =>
      id == default38x25Id || id == default50x25Id || id == defaultA43x8Id;

  LabelTemplateElement? elementOf(LabelElementType type) {
    for (final e in elements) {
      if (e.type == type) return e;
    }
    return null;
  }

  /// Snaps [valueDeciMm] to nearest `1 mm` (`10 deciMm`) step when [snapToGrid] is enabled.
  int snapValue(int valueDeciMm) {
    if (!snapToGrid) return valueDeciMm;
    if (valueDeciMm >= 0) {
      return ((valueDeciMm + (gridStepDeciMm ~/ 2)) ~/ gridStepDeciMm) *
          gridStepDeciMm;
    }
    return ((valueDeciMm - (gridStepDeciMm ~/ 2)) ~/ gridStepDeciMm) *
        gridStepDeciMm;
  }

  /// Moves [type] by `(deltaXDeciMm, deltaYDeciMm)` while snapping and clamping
  /// within the sticker bounds and barcode quiet zones.
  LabelTemplate moveElement(
    LabelElementType type, {
    required int deltaXDeciMm,
    required int deltaYDeciMm,
    DateTime? updatedAt,
  }) {
    final nextElements = elements.map((LabelTemplateElement element) {
      if (element.type != type) return element;
      final candidateX = snapValue(element.xDeciMm + deltaXDeciMm);
      final candidateY = snapValue(element.yDeciMm + deltaYDeciMm);
      return _clampElement(
        element.copyWith(xDeciMm: candidateX, yDeciMm: candidateY),
      );
    }).toList(growable: false);

    return copyWith(
      elements: nextElements,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Positions [type] at absolute `(xDeciMm, yDeciMm)` clamped to bounds.
  LabelTemplate positionElement(
    LabelElementType type, {
    required int xDeciMm,
    required int yDeciMm,
    DateTime? updatedAt,
  }) {
    final nextElements = elements.map((LabelTemplateElement element) {
      if (element.type != type) return element;
      return _clampElement(
        element.copyWith(
          xDeciMm: snapValue(xDeciMm),
          yDeciMm: snapValue(yDeciMm),
        ),
      );
    }).toList(growable: false);

    return copyWith(
      elements: nextElements,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  LabelTemplate updateElement(
    LabelElementType type, {
    bool? visible,
    bool? bold,
    int? fontSizePt,
    LabelElementAlign? align,
    DateTime? updatedAt,
  }) {
    final nextElements = elements.map((LabelTemplateElement element) {
      if (element.type != type) return element;
      return _clampElement(
        element.copyWith(
          visible: visible,
          bold: bold,
          fontSizePt: fontSizePt,
          align: align,
        ),
      );
    }).toList(growable: false);

    return copyWith(
      elements: nextElements,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  LabelTemplateElement _clampElement(LabelTemplateElement element) {
    final marginX =
        element.type.isBarcode ? barcodeQuietZoneDeciMm : textMarginDeciMm;
    const marginY = textMarginDeciMm;

    final maxW = (presetSize.widthDeciMm - marginX * 2).clamp(40, presetSize.widthDeciMm);
    final maxH = (presetSize.heightDeciMm - marginY * 2).clamp(20, presetSize.heightDeciMm);

    final clampedW = element.widthDeciMm.clamp(40, maxW);
    final clampedH = element.heightDeciMm.clamp(20, maxH);

    final maxX = (presetSize.widthDeciMm - marginX - clampedW).clamp(marginX, presetSize.widthDeciMm);
    final maxY = (presetSize.heightDeciMm - marginY - clampedH).clamp(marginY, presetSize.heightDeciMm);

    return element.copyWith(
      xDeciMm: element.xDeciMm.clamp(marginX, maxX),
      yDeciMm: element.yDeciMm.clamp(marginY, maxY),
      widthDeciMm: clampedW,
      heightDeciMm: clampedH,
    );
  }

  void validate() {
    if (id.trim().isEmpty || name.trim().isEmpty) {
      throw const ValidationFailure('Template ID and name are required.');
    }
    if (elements.isEmpty) {
      throw const ValidationFailure('Template must define at least one element.');
    }
    final seen = <LabelElementType>{};
    for (final element in elements) {
      if (!seen.add(element.type)) {
        throw ValidationFailure(
          'Duplicate template element "${element.type.name}".',
        );
      }
      if (element.widthDeciMm <= 0 || element.heightDeciMm <= 0) {
        throw ValidationFailure(
          'Element "${element.type.name}" must have positive dimensions.',
        );
      }
    }
  }

  LabelTemplate copyWith({
    String? id,
    String? name,
    LabelPresetSize? presetSize,
    List<LabelTemplateElement>? elements,
    bool? showBorder,
    bool? snapToGrid,
    DateTime? updatedAt,
  }) {
    return LabelTemplate(
      id: id ?? this.id,
      name: name ?? this.name,
      presetSize: presetSize ?? this.presetSize,
      elements: elements ?? this.elements,
      showBorder: showBorder ?? this.showBorder,
      snapToGrid: snapToGrid ?? this.snapToGrid,
      updatedAt: (updatedAt ?? this.updatedAt).toUtc(),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'presetSize': presetSize.name,
        'showBorder': showBorder,
        'snapToGrid': snapToGrid,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'elements':
            elements.map((LabelTemplateElement e) => e.toJson()).toList(),
      };
}

int _requireInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! int) {
    throw StorageFailure('Missing or invalid integer "$key" in label template.');
  }
  return value;
}
