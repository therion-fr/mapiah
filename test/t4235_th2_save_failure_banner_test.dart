// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/mp_general_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_option_edit_controller.dart';
import 'package:mapiah/src/controllers/th_text_save_failure.dart';
import 'package:mapiah/src/controllers/types/mp_window_type.dart';
import 'package:mapiah/src/controllers/types/th2_edit_mode.dart';
import 'package:mapiah/src/elements/command_options/th_command_option.dart';
import 'package:mapiah/src/elements/th_element.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_fr.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_pt.dart';
import 'package:mapiah/src/widgets/mp_overlay_window_widget.dart';
import 'package:mapiah/src/widgets/th2_file_widget.dart';
import 'package:mapiah/src/widgets/th_text_editor_widget.dart';
import 'package:mapiah/src/widgets/types/mp_option_state_type.dart';
import 'package:material_ui/material_ui.dart';

import 'mp_shortcut_test_aux.dart';
import 'th2_file_tabs_page_test_aux.dart';
import 'th2_text_mode_test_aux.dart';
import 'th_test_aux.dart';

const String _text =
    'encoding ISO8859-1\n'
    'scrap s1\n'
    '  point 1 1 label -text "a"\n'
    'endscrap\n';

/// The banner that says, above a drawing or its text, why it is not saved.
void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator locator = MPLocator();
  final MPGeneralController general = locator.mpGeneralController;
  final Finder banner = find.byKey(
    const ValueKey<String>('THTextSaveFailureBannerWidget|Banner'),
  );
  final Finder button = find.byKey(
    const ValueKey<String>('THTextSaveFailureBannerWidget|Button'),
  );
  final Finder canvas = find.byType(TH2FileWidget);
  const String message =
      '"file.th2" is not saved. The character "€", on line 3, doesn\'t exist '
      'in the encoding ISO8859-1. Replace it, or change the line '
      '"encoding ISO8859-1" to "encoding UTF-8", then save.';

  setUp(TH2TextModeTestAux.setUp);

  tearDown(() {
    TH2FileEditControllerBase.beforeWriteFileForTesting = null;
    locator.thProjectController.closeProject();
    general.reset();
  });

  /// Lets the real file operations and the frames they ask for end.
  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<TH2FileEditController> open(
    WidgetTester tester, {
    Size size = const Size(1400, 900),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    final TH2FileEditController controller = (await tester.runAsync(
      () => TH2TextModeTestAux.open(_text),
    ))!;

    await tester.pumpWidget(
      buildTH2FileTabsPageTestApp(th2FileEditController: controller),
    );
    await settle(tester);

    return controller;
  }

  Future<void> pressSave(WidgetTester tester) async {
    await tester.sendKeyDownEvent(MPShortcutTestAux.mainModifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(MPShortcutTestAux.mainModifier);
    await settle(tester);
  }

  final Map<String, Future<void> Function(WidgetTester tester)> ways =
      <String, Future<void> Function(WidgetTester tester)>{
        'the button of the toolbar': (WidgetTester tester) async {
          await tester.tap(find.byIcon(Icons.save_outlined));
          await settle(tester);
        },
        'Ctrl+S': pressSave,
      };

  for (final MapEntry<String, Future<void> Function(WidgetTester tester)> way
      in ways.entries) {
    testWidgets('${way.key} says why above the canvas, which stays as it is', (
      WidgetTester tester,
    ) async {
      final TH2FileEditController controller = await open(tester);
      final THPoint point = controller.th2File.getPoints().single;

      TH2TextModeTestAux.setPointText(controller, '3 €');
      controller.selectionController.setSelectedElements(<THElement>[
        controller.th2File.elementByMPID(point.mpID),
      ], setState: true);
      controller.th2FileFocusNode.requestFocus();
      await settle(tester);

      final Element canvasBefore = tester.element(canvas);
      final double scale = controller.canvasScale;

      expect(banner, findsNothing);
      await way.value(tester);

      expect(find.text(message), findsOneWidget);
      expect(
        tester.getBottomLeft(banner).dy,
        lessThanOrEqualTo(tester.getTopLeft(canvas).dy),
      );
      expect(tester.element(canvas), same(canvasBefore));
      expect(controller.canvasScale, scale);
      expect(
        controller.selectionController.mpSelectedElementsLogical.keys,
        <int>[point.mpID],
      );
      expect(controller.th2FileFocusNode.hasFocus, isTrue);
      expect(controller.hasUnsavedChanges, isTrue);
      expect(TH2TextModeTestAux.readFile(controller), _text);
    });
  }

  testWidgets('the window of the options closes, as after a save', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController controller = await open(tester);

    TH2TextModeTestAux.setPointText(controller, '3 €');
    controller.selectionController.setSelectedElements(<THElement>[
      controller.th2File.getPoints().single,
    ], setState: true);
    controller.overlayWindowController.setShowOverlayWindow(
      MPWindowType.commandOptions,
      true,
    );
    await settle(tester);
    expect(
      controller.overlayWindowController.isOptionWindowOpenInDrawingArea,
      isTrue,
    );
    await tester.runAsync(controller.save);
    await settle(tester);
    expect(
      controller.overlayWindowController.isOptionWindowOpenInDrawingArea,
      isFalse,
    );
    expect(find.text(message), findsOneWidget);
  });

  for (final double textScale in <double>[1, 2]) {
    final String textSize = '${(textScale * 100).round()} %';

    testWidgets('after an automatic write that fails, the window of an option '
        'stays open below the banner, with what was typed ($textSize)', (
      WidgetTester tester,
    ) async {
      const String typed = 'A title not applied yet';
      final TH2FileEditController controller = await open(
        tester,
        textScale: textScale,
      );
      final Finder window = find.descendant(
        of: find.byType(MPOverlayWindowWidget),
        matching: find.byType(Material),
      );
      final Finder field = find.descendant(
        of: find.byType(MPOverlayWindowWidget),
        matching: find.byType(TextField),
      );

      TH2TextModeTestAux.setPointText(controller, '3 €');
      controller.optionEditController.setOptionsScrapMPID(
        controller.th2File.scrapMPIDs.first,
      );

      /// At the top of the drawing area, where the banner appears.
      controller.overlayWindowController.showOptionChoicesOverlayWindow(
        outerAnchorPosition: Offset.zero,
        optionInfo: MPOptionInfo(
          type: THCommandOptionType.title,
          state: MPOptionStateType.unset,
        ),
        openerType: MPWindowType.scrapOptions,
      );
      await settle(tester);
      await tester.tap(find.text('Set'));
      await settle(tester);
      await tester.enterText(field, typed);
      await settle(tester);

      final Rect before = tester.getRect(window.first);

      expect(before.top, tester.getRect(canvas).top);
      expect(banner, findsNothing);

      /// What an automatic write does when it fails: unlike a save that the
      /// user asks for, it leaves the option windows open.
      controller.noteSaveFailure(null);
      await settle(tester);

      final Rect bannerRect = tester.getRect(banner);

      expect(find.text(message).hitTestable(), findsOneWidget);
      expect(button.hitTestable(), findsOneWidget);
      expect(bannerRect.bottom, greaterThan(before.top));
      expect(
        tester.getRect(window.first).top,
        greaterThanOrEqualTo(bannerRect.bottom),
      );
      expect(tester.widget<TextField>(field).controller!.text, typed);
      expect(
        tester
            .state<EditableTextState>(
              find.descendant(of: field, matching: find.byType(EditableText)),
            )
            .widget
            .focusNode
            .hasFocus,
        isTrue,
      );
    });
  }

  testWidgets('the button opens the text at the character, and the banner '
      'goes once it is saved', (WidgetTester tester) async {
    final TH2FileEditController controller = await open(tester);

    TH2TextModeTestAux.setPointText(controller, '3 €');
    await pressSave(tester);
    expect(find.text('Go to the line'), findsOneWidget);
    await tester.tap(button);
    await settle(tester);

    expect(controller.editMode, TH2EditMode.text);
    expect(find.text(message), findsOneWidget);
    expect(
      tester.getBottomLeft(banner).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.byType(THTextEditorWidget)).dy),
    );

    final Finder textField = find.byKey(
      const ValueKey<String>('THTextEditorWidget|TextField'),
    );
    final TextEditingValue value = tester
        .widget<EditableText>(
          find.descendant(of: textField, matching: find.byType(EditableText)),
        )
        .controller
        .value;

    expect(value.selection.textInside(value.text), '€');
    expect(controller.textEditController!.textFieldFocusNode.hasFocus, isTrue);

    await tester.enterText(textField, value.text.replaceFirst('€', 'e'));
    await tester.pumpAndSettle();
    expect(banner, findsOneWidget);
    await pressSave(tester);
    expect(banner, findsNothing);
    expect(TH2TextModeTestAux.readFile(controller), contains('"3 e"'));
  });

  testWidgets('a write that fails gives its detail second, in both modes', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController controller = await open(tester);

    TH2TextModeTestAux.setPointText(controller, 'b');
    TH2FileEditControllerBase.beforeWriteFileForTesting = () =>
        throw const FileSystemException('forced');
    await pressSave(tester);

    final Finder text = find.textContaining('could not write the file');
    final Finder detail = find.textContaining('Detail: ');

    expect(
      tester.getTopLeft(detail).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(text).dy),
    );
    expect(button, findsNothing);

    await tester.runAsync(controller.enterTextMode);
    await settle(tester);
    expect(text, findsOneWidget);

    TH2FileEditControllerBase.beforeWriteFileForTesting = null;
    await pressSave(tester);
    expect(banner, findsNothing);
  });

  testWidgets('another cause keeps the tab open', (WidgetTester tester) async {
    final TH2FileEditController controller = await open(tester);

    TH2TextModeTestAux.setPointText(controller, 'b');
    TH2FileEditControllerBase.beforeWriteFileForTesting = () =>
        throw StateError('forced');
    await pressSave(tester);
    expect(
      find.text(
        '"file.th2" is not saved. Keep its tab open, undo your last change, '
        'then save again.',
      ),
      findsOneWidget,
    );

    controller.undo();
    await settle(tester);
    expect(banner, findsNothing);
  });

  testWidgets('a failed Save As of a drawing without changes can be closed', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController controller = await open(tester);

    controller.noteSaveFailure(
      const FileSystemException('forced'),
      path: 'other.th2',
    );
    await settle(tester);
    expect(find.textContaining('"other.th2" is not saved'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    await tester.tap(button);
    await settle(tester);
    expect(banner, findsNothing);
    expect(controller.th2FileFocusNode.hasFocus, isTrue);
  });

  for (final bool textMode in <bool>[false, true]) {
    testWidgets('sizes, and a narrow window with a text at 200 % '
        '(${textMode ? 'text' : 'canvas'})', (WidgetTester tester) async {
      final TH2FileEditController controller = await open(
        tester,
        size: mpMinWindowSize,
        textScale: 2,
      );

      /// The project tree would take most of the window.
      general.mainWindow.setSidebarCollapsed(true);
      TH2TextModeTestAux.setPointText(controller, '3 €');
      if (textMode) {
        await tester.runAsync(controller.enterTextMode);
      }
      await settle(tester);

      /// The status bar of the canvas is too wide for such a window, with or
      /// without the banner.
      tester.takeException();
      controller.noteSaveFailure(null);
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(controller.saveFailure!.cause, THTextSaveFailureCause.encoding);
      expect(
        tester.widget<Text>(find.text(message)).style!.fontSize,
        greaterThanOrEqualTo(16),
      );
      expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
      expect(button.hitTestable(), findsOneWidget);
      expect(tester.getRect(banner).bottom, lessThan(mpMinWindowSize.height));
    });
  }

  testWidgets('a screen reader says it', (WidgetTester tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    final TH2FileEditController controller = await open(tester);

    TH2TextModeTestAux.setPointText(controller, '3 €');
    await pressSave(tester);
    expect(
      tester.getSemantics(find.text(message)),
      isSemantics(label: message, isLiveRegion: true),
    );
    handle.dispose();
  });

  test('the text of another cause, in the three languages', () {
    expect(
      AppLocalizationsEn().th2SaveFailedOther('x.th2'),
      '"x.th2" is not saved. Keep its tab open, undo your last change, then '
      'save again.',
    );
    expect(
      AppLocalizationsFr().th2SaveFailedOther('x.th2'),
      '«\u00A0x.th2\u00A0» n\'est pas enregistré. Gardez son onglet ouvert, '
      'annulez votre dernière modification, puis enregistrez de nouveau.',
    );
    expect(
      AppLocalizationsPt().th2SaveFailedOther('x.th2'),
      contains('Mantenha a aba aberta'),
    );
  });
}
