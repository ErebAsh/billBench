// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 Himanshu Raj and BillBench contributors

import 'dart:typed_data';

import 'package:billbench/app/pin_session_provider.dart';
import 'package:billbench/app/theme.dart';
import 'package:billbench/core/time/clock.dart';
import 'package:billbench/data/database/app_database.dart';
import 'package:billbench/data/repositories/shop_repository.dart';
import 'package:billbench/domain/labels/label_template.dart';
import 'package:billbench/features/labels/label_designer_screen.dart';
import 'package:billbench/l10n/l10n.dart';
import 'package:billbench/services/printer/label_template_renderer.dart';
import 'package:billbench/services/printer/label_template_store.dart';
import 'package:billbench/services/printing/a4_label_pdf_service.dart';
import 'package:billbench/services/security/pin_hasher.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

import '../helpers/touch_target_checker.dart';

void main() {
  late AppDatabase db;
  late InMemoryLabelTemplateStore templateStore;
  late List<Uint8List> printedPdfs;

  setUp(() async {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await ShopRepository(
      db: db,
      pinHasher: PinHasher(iterations: 1000),
    ).saveInitialSetup(
      name: 'Sharma Kirana Store',
      language: 'en',
      pin: '1234',
    );
    templateStore = InMemoryLabelTemplateStore();
    printedPdfs = <Uint8List>[];
  });

  tearDown(() async {
    await db.close();
  });

  Widget buildHarness() {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appClockProvider.overrideWithValue(
          FixedClock(DateTime(2026, 12, 27, 9, 0)),
        ),
        labelTemplateStoreProvider.overrideWithValue(templateStore),
        labelTemplateRendererProvider.overrideWithValue(
          LabelTemplateRenderer(
            fontThemeLoader: () async => pw.ThemeData.base(),
          ),
        ),
        a4PdfPrintProvider.overrideWithValue(
          (Uint8List bytes, String _) async => printedPdfs.add(bytes),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const LabelDesignerScreen(),
      ),
    );
  }

  testWidgets(
      'LabelDesignerScreen drags & nudges elements, switches presets, persists, & meets 48dp targets',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildHarness());
    await tester.pumpAndSettle();

    expectMinimumTouchTargets(tester);

    // Switch preset to 38 x 25 mm
    await tester.tap(
      find.byKey(Key('designer_preset_${LabelPresetSize.mm38x25.name}')),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(LabelDesignerScreen)),
    );
    expect(
      container.read(labelTemplatesProvider).activeTemplate.presetSize,
      LabelPresetSize.mm38x25,
    );

    // Drag Shop Name on the visual canvas
    final shopOnCanvas = find.byKey(
      Key('canvas_elem_${LabelElementType.shopName.name}'),
    );
    expect(shopOnCanvas, findsOneWidget);
    await tester.drag(shopOnCanvas, const Offset(40, 20));
    await tester.pumpAndSettle();

    // Select MRP Price element and nudge right + down via 1 mm D-pad
    await tester.ensureVisible(
      find.byKey(Key('designer_elem_${LabelElementType.mrpPrice.name}')),
    );
    await tester.tap(
      find.byKey(Key('designer_elem_${LabelElementType.mrpPrice.name}')),
    );
    await tester.pumpAndSettle();

    final beforeCoords =
        tester.widget<Text>(find.byKey(const Key('designer_coords_text'))).data!;
    await tester.ensureVisible(find.byKey(const Key('designer_nudge_down')));
    await tester.tap(find.byKey(const Key('designer_nudge_down')));
    await tester.pumpAndSettle();
    final afterCoords =
        tester.widget<Text>(find.byKey(const Key('designer_coords_text'))).data!;
    expect(afterCoords, isNot(equals(beforeCoords)));

    // Enable QR Code element
    await tester.ensureVisible(
      find.byKey(Key('designer_elem_${LabelElementType.qrCode.name}')),
    );
    await tester.tap(
      find.byKey(Key('designer_elem_${LabelElementType.qrCode.name}')),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const Key('designer_elem_visible_switch')),
    );
    await tester.tap(find.byKey(const Key('designer_elem_visible_switch')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(Key('canvas_elem_${LabelElementType.qrCode.name}')),
      findsOneWidget,
    );

    // Save template & verify persisted in store
    await tester.tap(find.byKey(const Key('designer_save_btn')));
    await tester.pumpAndSettle();

    final savedBundle = await templateStore.load();
    expect(
      savedBundle.activeTemplate.elementOf(LabelElementType.qrCode)!.visible,
      isTrue,
    );

    // Test PDF button renders valid PDF bytes
    await tester.tap(find.byKey(const Key('designer_test_pdf_btn')));
    await tester.pumpAndSettle();
    expect(printedPdfs, hasLength(1));
    expect(printedPdfs.single.length, greaterThan(100));
  });
}
