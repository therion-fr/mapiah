// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/commands/mp_command.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/mp_general_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_selection_controller.dart';
import 'package:mapiah/src/controllers/types/mp_window_type.dart';
import 'package:mapiah/src/elements/command_options/th_command_option.dart';
import 'package:mapiah/src/elements/parts/th_position_part.dart';
import 'package:mapiah/src/elements/th_element.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_fr.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_pt.dart';
import 'package:mapiah/src/pages/th2_file_tabs_page.dart';
import 'package:mapiah/src/state_machine/mp_th2_file_edit_state_machine/types/mp_button_type.dart';
import 'package:mapiah/src/widgets/mp_multiple_elements_clicked_widget.dart';
import 'package:mapiah/src/widgets/mp_option_not_applied_notice.dart';
import 'package:mapiah/src/widgets/mp_options_edit_overlay_window_widget.dart';
import 'package:mapiah/src/widgets/mp_overlay_window_widget.dart';
import 'package:mapiah/src/widgets/options/mp_id_option_widget.dart';
import 'package:mapiah/src/widgets/options/mp_multiple_choices_widget.dart';
import 'package:material_ui/material_ui.dart';

import 'mp_shortcut_test_aux.dart';
import 'th2_text_mode_test_aux.dart';
import 'th_test_aux.dart';

const String _text =
    'encoding utf-8\n'
    'scrap s1\n'
    '  point 1 1 station -id p1\n'
    '  point 40 40 station -id p2\n'
    '  point 80 80 station -id p3\n'
    '  point 80 80 station -id p4\n'
    'endscrap\n';

/// An option window open on a drawing that is replaced, closed or changed by
/// an undo.
void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator locator = MPLocator();
  final MPGeneralController general = locator.mpGeneralController;

  final AppLocalizations l10n = AppLocalizationsEn();

  Finder notice(String text) =>
      find.descendant(of: find.byType(SnackBar), matching: find.text(text));

  setUp(TH2TextModeTestAux.setUp);
  tearDown(general.reset);

  Future<TH2FileEditController> openPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final TH2FileEditController drawing = (await tester.runAsync(
      () => TH2TextModeTestAux.open(_text),
    ))!;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        navigatorKey: general.mainWindow.navigatorKey,
        home: const TH2FileTabsPage(),
      ),
    );
    await tester.pumpAndSettle();

    return drawing;
  }

  /// Selects the point [thID] and opens the options of the selection.
  Future<void> openOptions(
    WidgetTester tester,
    TH2FileEditController drawing, {
    String thID = 'p1',
  }) async {
    final THElement point = drawing.th2File.elementByTHID(thID);

    drawing.setActiveScrapByChildElement(point);
    drawing.selectionController.setSelectedElements(<THElement>[
      point,
    ], setState: true);
    drawing.optionEditController.showOptionsOverlayWindow();
    await tester.pumpAndSettle();
    expect(find.byType(MPOptionsEditOverlayWindowWidget), findsOneWidget);
  }

  Future<void> openOption(
    WidgetTester tester,
    TH2FileEditController drawing,
    THCommandOptionType type,
  ) async {
    drawing.optionEditController.performToggleOptionShownStatus(
      optionType: type,
      outerAnchorPosition: const Offset(500, 300),
      openerType: MPWindowType.commandOptions,
    );
    await tester.pumpAndSettle();
  }

  Future<void> typeID(
    WidgetTester tester,
    TH2FileEditController drawing,
  ) async {
    await openOptions(tester, drawing);
    await openOption(tester, drawing, THCommandOptionType.id);
    await tester.enterText(
      find.descendant(
        of: find.byType(MPIDOptionWidget),
        matching: find.byType(EditableText),
      ),
      'typed',
    );
    await tester.pumpAndSettle();
  }

  Future<TH2FileEditController> reload(
    WidgetTester tester,
    String filename,
  ) async {
    final TH2FileEditController reloaded = (await tester.runAsync(
      () => general.reloadTH2File(filename),
    ))!;

    await tester.pumpAndSettle();

    return reloaded;
  }

  /// No option window is left on the screen, in any controller.
  void expectClosed() {
    expect(find.byType(MPOverlayWindowWidget), findsNothing);
  }

  void expectUnchanged(TH2FileEditController drawing) {
    expect(drawing.hasUnsavedChanges, isFalse);
    expect(drawing.th2File.mpIDByTHID('typed'), isNull);
    expect(File(drawing.filename).readAsStringSync(), _text);
  }

  void expectFocusOn(TH2FileEditController drawing) {
    expect(drawing.th2FileFocusNode.hasFocus, isTrue);
  }

  group('a reload', () {
    testWidgets('closes the option windows and changes nothing', (
      WidgetTester tester,
    ) async {
      final TH2FileEditController drawing = await openPage(tester);

      await typeID(tester, drawing);

      final TH2FileEditController reloaded = await reload(
        tester,
        drawing.filename,
      );

      expect(reloaded, isNot(same(drawing)));
      expectClosed();
      expectUnchanged(reloaded);
      expectFocusOn(reloaded);
      expect(notice(l10n.optionNotAppliedDrawingReadAgain), findsOneWidget);

      /// The new drawing opens its own.
      await typeID(tester, reloaded);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(reloaded.th2File.mpIDByTHID('typed'), isNotNull);
    });

    testWidgets('closes the question about the element clicked', (
      WidgetTester tester,
    ) async {
      final TH2FileEditController drawing = await openPage(tester);

      drawing.setActiveScrapByChildElement(drawing.th2File.elementByTHID('p3'));
      await tester.pumpAndSettle();

      final Future<Object> click = drawing.selectionController
          .getSelectableElementsClickedWithDialog(
            screenCoordinates: drawing.offsetCanvasToScreen(
              drawing.th2File.getPoints().last.position.coordinates,
            ),
            selectionType: THSelectionType.pla,
            canBeMultiple: true,
            presentMultipleElementsClickedWidget: true,
          );

      await tester.pumpAndSettle();
      expect(find.byType(MPMultipleElementsClickedWidget), findsOneWidget);

      final TH2FileEditController reloaded = await reload(
        tester,
        drawing.filename,
      );

      await click;
      await tester.pumpAndSettle();
      expectClosed();
      expectUnchanged(reloaded);
      expectFocusOn(reloaded);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('says nothing without an option to confirm', (
      WidgetTester tester,
    ) async {
      TH2FileEditController drawing = await openPage(tester);

      await openOptions(tester, drawing);
      drawing = await reload(tester, drawing.filename);
      expectClosed();
      expect(find.byType(SnackBar), findsNothing);

      await openOptions(tester, drawing);
      await openOption(tester, drawing, THCommandOptionType.clip);
      expect(find.byType(MPMultipleChoicesWidget), findsOneWidget);
      drawing = await reload(tester, drawing.filename);
      expectClosed();
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('leaves nothing to change in the old drawing', (
      WidgetTester tester,
    ) async {
      final TH2FileEditController drawing = await openPage(tester);

      await openOptions(tester, drawing);
      await reload(tester, drawing.filename);
      drawing.userInteractionController
        ..prepareSetOption(
          option: THIDCommandOption.fromStringWithParentMPID(
            parentMPID: mpParentMPIDPlaceholder,
            thID: 'typed',
          ),
          optionType: THCommandOptionType.id,
        )
        ..prepareSetMultipleOptionChoice(
          optionType: THCommandOptionType.clip,
          choice: 'off',
        );
      expect(drawing.hasUnsavedChanges, isFalse);
      expect(drawing.th2File.mpIDByTHID('p1'), isNotNull);
    });
  });

  testWidgets('closing the tab closes the option windows', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController drawing = await openPage(tester);

    await typeID(tester, drawing);
    general.closeProjectFileTabs(<String>[drawing.filename]);
    await tester.pumpAndSettle();
    expectClosed();
    expect(find.byType(SnackBar), findsNothing);
  });

  group('undo and redo', () {
    /// Moves the point p2, while the option of p1 is open.
    Future<TH2FileEditController> openWithUndo(WidgetTester tester) async {
      final TH2FileEditController drawing = await openPage(tester);
      final THPoint p2 = drawing.th2File.elementByTHID('p2') as THPoint;

      drawing.setActiveScrapByChildElement(p2);
      drawing.execute(
        MPMovePointCommand(
          pointMPID: p2.mpID,
          fromPosition: p2.position,
          toPosition: THPositionPart(coordinates: const Offset(50, 50)),
          fromOriginalLineInTH2File: p2.originalLineInTH2File,
          toOriginalLineInTH2File: '',
        ),
      );
      await tester.pumpAndSettle();

      return drawing;
    }

    void expectNotApplied(TH2FileEditController drawing) {
      expectClosed();
      expect(notice(l10n.optionNotAppliedUndoOrRedo), findsOneWidget);
      expect(drawing.th2File.mpIDByTHID('typed'), isNull);
      expect(drawing.th2File.mpIDByTHID('p1'), isNotNull);
      expect(drawing.selectionController.mpSelectedElementsLogical.keys, <int>[
        drawing.th2File.elementByTHID('p2').mpID,
      ]);
      expectFocusOn(drawing);
    }

    testWidgets('with their buttons say that the option is not applied', (
      WidgetTester tester,
    ) async {
      final TH2FileEditController drawing = await openWithUndo(tester);

      await typeID(tester, drawing);
      drawing.stateController.onButtonPressed(MPButtonType.undo);
      await tester.pumpAndSettle();
      expectNotApplied(drawing);
      expect(drawing.hasUnsavedChanges, isFalse);

      await tester.tap(find.text(l10n.buttonClose));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);

      await typeID(tester, drawing);
      drawing.stateController.onButtonPressed(MPButtonType.redo);
      await tester.pumpAndSettle();
      expectNotApplied(drawing);
    });

    testWidgets('with their keys, the drawing having the focus', (
      WidgetTester tester,
    ) async {
      final TH2FileEditController drawing = await openWithUndo(tester);

      await typeID(tester, drawing);
      drawing.th2FileFocusNode.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(MPShortcutTestAux.mainModifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(MPShortcutTestAux.mainModifier);
      await tester.pumpAndSettle();
      expectNotApplied(drawing);
    });

    testWidgets('of a project command too', (WidgetTester tester) async {
      final TH2FileEditController drawing = await openWithUndo(tester);

      await typeID(tester, drawing);
      expect(drawing.prepareForProjectUndo(), isTrue);
      drawing.undo();
      await tester.pumpAndSettle();
      expectNotApplied(drawing);

      /// The message comes once.
      await tester.tap(find.text(l10n.buttonClose));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('of an edit made in text mode too', (
      WidgetTester tester,
    ) async {
      final TH2FileEditController drawing = await openPage(tester);

      await tester.runAsync(() async {
        await TH2TextModeTestAux.enter(drawing);
        TH2TextModeTestAux.edit(
          drawing,
          _text.replaceFirst('point 40 40', 'point 50 50'),
        );
        await drawing.leaveTextMode();
      });
      await tester.pumpAndSettle();
      await typeID(tester, drawing);
      await tester.runAsync(() => drawing.stepTextHistoryOnCanvas(redo: false));
      await tester.pumpAndSettle();
      expectNotApplied(drawing);
    });

    testWidgets('say nothing for a choice that a click applies', (
      WidgetTester tester,
    ) async {
      final TH2FileEditController drawing = await openWithUndo(tester);

      await openOptions(tester, drawing);
      await openOption(tester, drawing, THCommandOptionType.clip);
      drawing.stateController.onButtonPressed(MPButtonType.undo);
      await tester.pumpAndSettle();
      expectClosed();
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('the message', () {
    testWidgets('leaves by itself, but not as soon as the others', (
      WidgetTester tester,
    ) async {
      final TH2FileEditController drawing = await openPage(tester);

      await typeID(tester, drawing);
      await reload(tester, drawing.filename);
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsOneWidget);
      await tester.pump(mpOptionNotAppliedNoticeDuration);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('has its button in view with a text twice as large', (
      WidgetTester tester,
    ) async {
      for (final AppLocalizations language in <AppLocalizations>[
        AppLocalizationsEn(),
        AppLocalizationsFr(),
        AppLocalizationsPt(),
      ]) {
        locator.appLocalizations = language;
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            navigatorKey: general.mainWindow.navigatorKey,
            builder: (BuildContext context, Widget? child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: const Scaffold(),
          ),
        );

        for (final MPOptionNotAppliedCause cause
            in MPOptionNotAppliedCause.values) {
          MPOptionNotAppliedNotice.show(filename: 'a.th2', cause: cause);
          await tester.pumpAndSettle();

          final Finder close = find.widgetWithText(
            OutlinedButton,
            language.buttonClose,
          );

          expect(close.hitTestable(), findsOneWidget);
          expect(tester.getSize(close).height, greaterThanOrEqualTo(44));
          await tester.tap(close);
          await tester.pumpAndSettle();
          expect(find.byType(SnackBar), findsNothing);
        }
      }
    });
  });
}
