// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_option_edit_controller.dart';
import 'package:mapiah/src/controllers/types/mp_window_type.dart';
import 'package:mapiah/src/elements/command_options/th_command_option.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/widgets/mp_overlay_window_widget.dart';
import 'package:mapiah/src/widgets/types/mp_option_state_type.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'mp_fake_platform_file.dart';
import 'mp_long_options_test_aux.dart';
import 'mp_underock_image_picker_test_aux.dart';
import 'th_test_aux.dart';

/// An option window stays whole in the drawing area while it grows, while the
/// drawing area shrinks and while the text grows.
void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  const Size screenSize = Size(1600, 1000);

  /// Not at the corner of the screen, as with the project tree and the tabs.
  const Offset areaTopLeft = Offset(200, 60);

  final MPLocator locator = MPLocator();

  late MPFakeFilePicker picker;
  late FilePickerPlatform originalPicker;
  late Directory folder;
  late TH2FileEditController drawing;
  late ValueNotifier<Size> areaSize;

  setUp(() {
    originalPicker = FilePickerPlatform.instance;
    picker = MPFakeFilePicker();
    FilePickerPlatform.instance = picker;
    locator.appLocalizations = AppLocalizationsEn();
    locator.mpGeneralController.reset();
    folder = Directory.systemTemp.createTempSync('mapiah_t4238_');
    areaSize = ValueNotifier<Size>(const Size(1200, 800));
  });

  tearDown(() {
    FilePickerPlatform.instance = originalPicker;
    locator.mpGeneralController.reset();
    areaSize.dispose();
    THTestAux.deleteTempDirectory(folder);
  });

  /// The drawing area, with nothing drawn: it only tells its size, as
  /// `TH2FileWidget` does.
  Future<void> pumpDrawingArea(WidgetTester tester) async {
    final String filename = p.join(folder.path, 'plan.th2');

    File(filename).writeAsStringSync('encoding UTF-8\nscrap s1\nendscrap\n');
    await tester.runAsync(() async {
      drawing = locator.mpGeneralController.getTH2FileEditController(
        filename: filename,
      );
      await drawing.load();
    });
    tester.view.physicalSize = screenSize;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: locator.mpGeneralController.activeWindow.navigatorKey,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.only(left: areaTopLeft.dx, top: areaTopLeft.dy),
            child: Align(
              alignment: Alignment.topLeft,
              child: ValueListenableBuilder<Size>(
                valueListenable: areaSize,
                builder: (BuildContext context, Size size, Widget? _) =>
                    SizedBox.fromSize(
                      size: size,
                      child: LayoutBuilder(
                        key: drawing.getTH2FileWidgetGlobalKey(),
                        builder:
                            (BuildContext context, BoxConstraints constraints) {
                              drawing.updateScreenSize(constraints.biggest);

                              return const SizedBox.expand();
                            },
                      ),
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Opens the choices of the option [type] of the scrap, with their top left
  /// corner at [position] in the drawing area, or as near as they fit.
  Future<void> openOption(
    WidgetTester tester,
    THCommandOptionType type, {
    required Offset position,
    THCommandOption? option,
  }) async {
    drawing.optionEditController.setOptionsScrapMPID(
      drawing.th2File.scrapMPIDs.first,
    );
    drawing.overlayWindowController.showOptionChoicesOverlayWindow(
      outerAnchorPosition: position,
      optionInfo: MPOptionInfo(
        type: type,
        state: (option == null)
            ? MPOptionStateType.unset
            : MPOptionStateType.set,
        option: option,
      ),
      openerType: MPWindowType.scrapOptions,
    );
    await tester.pumpAndSettle();
  }

  Rect areaRect() => areaTopLeft & areaSize.value;

  Rect windowRect(WidgetTester tester) => tester.getRect(
    find
        .descendant(
          of: find.byType(MPOverlayWindowWidget),
          matching: find.byType(Material),
        )
        .first,
  );

  void expectWholeInArea(WidgetTester tester) {
    final Rect window = windowRect(tester);
    final Rect area = areaRect();

    expect(tester.takeException(), isNull);
    expect(
      area.expandToInclude(window),
      area,
      reason: '$window is out of $area',
    );
  }

  Future<void> chooseSet(WidgetTester tester) async {
    await tester.tap(find.text('Set'));
    await tester.pumpAndSettle();
  }

  Future<void> addSketch(WidgetTester tester, String name) async {
    final Finder button = find.byKey(
      const ValueKey<String>('MPSketchOptionWidget|AddFromFile'),
    );

    picker.file = MPFakePlatformFile(p.join(folder.path, name));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pumpAndSettle();
  }

  group('a window that grows', () {
    testWidgets('sketches added at the bottom of the drawing area', (
      WidgetTester tester,
    ) async {
      await pumpDrawingArea(tester);
      await openOption(
        tester,
        THCommandOptionType.sketch,
        position: const Offset(300, 780),
      );
      expectWholeInArea(tester);

      final Rect first = windowRect(tester);

      expect(first.bottom, areaRect().bottom);
      await chooseSet(tester);
      expectWholeInArea(tester);
      await addSketch(tester, 'one.png');
      expectWholeInArea(tester);
      await addSketch(tester, 'two.png');
      expectWholeInArea(tester);
      expect(windowRect(tester).left, first.left);
      expect(windowRect(tester).height, greaterThan(first.height));
    });

    testWidgets('the fields of a date', (WidgetTester tester) async {
      await pumpDrawingArea(tester);
      await openOption(
        tester,
        THCommandOptionType.dateValue,
        position: const Offset(1190, 780),
      );

      final Rect first = windowRect(tester);

      await tester.tap(find.byType(RadioListTile<String>).last);
      await tester.pumpAndSettle();
      expect(windowRect(tester).height, greaterThan(first.height));
      expectWholeInArea(tester);
    });

    testWidgets('a text that grows', (WidgetTester tester) async {
      await pumpDrawingArea(tester);
      await openOption(
        tester,
        THCommandOptionType.sketch,
        position: const Offset(1190, 780),
      );

      final Rect first = windowRect(tester);

      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pumpAndSettle();
      expect(windowRect(tester).height, greaterThan(first.height));
      expectWholeInArea(tester);
    });
  });

  testWidgets('a drawing area that shrinks takes the window with it', (
    WidgetTester tester,
  ) async {
    await pumpDrawingArea(tester);
    await openOption(
      tester,
      THCommandOptionType.sketch,
      position: const Offset(600, 780),
    );
    await chooseSet(tester);
    await addSketch(tester, 'one.png');

    /// The window still fits, elsewhere.
    areaSize.value = const Size(1000, 600);
    await tester.pumpAndSettle();
    expectWholeInArea(tester);

    /// It no longer fits whole: it becomes lower.
    areaSize.value = const Size(1000, 300);
    await tester.pumpAndSettle();
    expectWholeInArea(tester);
    expect(windowRect(tester).height, 300);

    /// It takes back the room it needs.
    areaSize.value = const Size(1200, 800);
    await tester.pumpAndSettle();
    expectWholeInArea(tester);
    expect(windowRect(tester).height, greaterThan(300));
  });

  testWidgets('a window that fits stays where it was moved', (
    WidgetTester tester,
  ) async {
    await pumpDrawingArea(tester);
    await openOption(
      tester,
      THCommandOptionType.sketch,
      position: const Offset(300, 400),
    );

    final Offset first = windowRect(tester).topLeft;

    await tester.dragFrom(
      first + const Offset(30, 30),
      const Offset(-60, -350),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();

    final Offset moved = windowRect(tester).topLeft;

    expect(moved, isNot(first));
    await chooseSet(tester);
    await addSketch(tester, 'one.png');
    expect(windowRect(tester).topLeft, moved);
    areaSize.value = const Size(1100, 700);
    await tester.pumpAndSettle();
    expect(windowRect(tester).topLeft, moved);
    expectWholeInArea(tester);
  });

  ScrollableState scrollableOf(WidgetTester tester, Axis axis) =>
      tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(MPOverlayWindowWidget),
              matching: find.byWidgetPredicate(
                (Widget widget) =>
                    (widget is Scrollable) && (widget.axis == axis),
              ),
            )
            .first,
      );

  for (final double textScale in <double>[1, 2]) {
    final String textSize = '${(textScale * 100).round()} %';

    group('a drawing area of 480 × 400 with a text at $textSize', () {
      Future<void> pumpSmallArea(WidgetTester tester) async {
        areaSize.value = const Size(480, 400);
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        await pumpDrawingArea(tester);
      }

      testWidgets('scrolls sideways to the button that removes a sketch', (
        WidgetTester tester,
      ) async {
        final Finder remove = find.byKey(
          const ValueKey<String>('MPSketchOptionWidget|Remove|0'),
        );

        await pumpSmallArea(tester);
        await openOption(
          tester,
          THCommandOptionType.sketch,
          position: const Offset(300, 300),
        );
        await chooseSet(tester);
        await addSketch(tester, 'one.png');
        expectWholeInArea(tester);

        /// The bar at the bottom of the window shows, and it moves the content.
        final ScrollableState sideways = scrollableOf(tester, Axis.horizontal);
        final Rect window = windowRect(tester);

        expect(sideways.position.maxScrollExtent, greaterThan(0));
        sideways.position.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.dragFrom(
          tester.getBottomLeft(find.byWidget(sideways.widget)) +
              const Offset(30, -4),
          Offset(window.width, 0),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(sideways.position.pixels, sideways.position.maxScrollExtent);

        await tester.ensureVisible(remove);
        await tester.pumpAndSettle();
        expect(window.contains(tester.getCenter(remove)), isTrue);
        await tester.tap(remove);
        await tester.pumpAndSettle();
        expect(remove, findsNothing);
        expectWholeInArea(tester);
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

      for (final THCommandOptionType type in THCommandOptionType.values) {
        testWidgets('has room for the choices of ${type.name}', (
          WidgetTester tester,
        ) async {
          await pumpSmallArea(tester);
          await openOption(tester, type, position: const Offset(300, 300));
          expectWholeInArea(tester);

          final Finder choices = find.byType(RadioListTile<String>);

          /// A choice without fields closes the window.
          for (int i = 0; i < choices.evaluate().length; i++) {
            await tester.ensureVisible(choices.at(i));
            await tester.pumpAndSettle();
            await tester.tap(choices.at(i));
            await tester.pumpAndSettle();

            if (choices.evaluate().isNotEmpty) {
              expectWholeInArea(tester);
            }
          }
        });
      }
    });
  }

  group('OK and Cancel stay in view', () {
    for (final double textScale in <double>[1, 2]) {
      final String textSize = '${(textScale * 100).round()} %';

      for (final THCommandOption option in mpTestLongOptions()) {
        testWidgets('with ten ${option.type.name} and a text at $textSize', (
          WidgetTester tester,
        ) async {
          final Finder ok = find.widgetWithText(ElevatedButton, 'OK');
          final Finder cancel = find.widgetWithText(ElevatedButton, 'Cancel');

          areaSize.value = const Size(800, 600);
          tester.platformDispatcher.textScaleFactorTestValue = textScale;
          await pumpDrawingArea(tester);
          await openOption(
            tester,
            option.type,
            position: const Offset(100, 500),
            option: option,
          );
          expectWholeInArea(tester);
          expect(cancel.hitTestable(), findsOne);

          /// Removing one makes a change that OK can keep.
          await tester.tap(mpTestRemoveButton(option.type));
          await tester.pumpAndSettle();
          expect(scrollableOf(tester, Axis.vertical).position.pixels, 0);
          expect(
            scrollableOf(tester, Axis.vertical).position.maxScrollExtent,
            greaterThan(0),
          );
          expect(ok.hitTestable(), findsOne);
          await tester.tap(ok);
          await tester.pumpAndSettle();
          expect(find.byType(MPOverlayWindowWidget), findsNothing);
        });
      }
    }
  });

  testWidgets('a coordinate is as many times wider as its text', (
    WidgetTester tester,
  ) async {
    final Finder field = find.byKey(
      const ValueKey<String>('MPSketchOptionWidget|X|0'),
    );

    await pumpDrawingArea(tester);
    await openOption(
      tester,
      THCommandOptionType.sketch,
      position: const Offset(300, 300),
    );
    await chooseSet(tester);
    await addSketch(tester, 'one.png');

    final double width = tester.getSize(field).width;

    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pumpAndSettle();
    expect(tester.getSize(field).width, 2 * width);
    expectWholeInArea(tester);
  });

  testWidgets('a window closed while it grows is left alone', (
    WidgetTester tester,
  ) async {
    await pumpDrawingArea(tester);
    await openOption(
      tester,
      THCommandOptionType.sketch,
      position: const Offset(300, 780),
    );
    await tester.tap(find.text('Set'));
    drawing.overlayWindowController.clearOverlayWindows();
    areaSize.value = const Size(1000, 600);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(MPOverlayWindowWidget), findsNothing);
  });
}
