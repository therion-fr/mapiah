// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/mp_general_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/controllers/th_text_save_failure.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_fr.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_pt.dart';
import 'package:mapiah/src/mp_file_read_write/th_project_path_resolver.dart';
import 'package:mapiah/src/pages/th2_file_tabs_page.dart';
import 'package:mapiah/src/widgets/th_text_editor_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'mp_shortcut_test_aux.dart';
import 'th2_text_mode_test_aux.dart';
import 'th_project_controller_test_aux.dart';
import 'th_test_aux.dart';

const String _original = 'encoding ISO8859-1\nsurvey a\nendsurvey\n';
const String _euro = 'encoding ISO8859-1\nsurvey a # 3 €\nendsurvey\n';

/// The banner that says, above the text of a tab, why its file is not saved.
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
  final Finder textField = find.byKey(
    const ValueKey<String>('THTextEditorWidget|TextField'),
  );

  late Directory tempDir;

  setUp(() async {
    await TH2TextModeTestAux.setUp();
    tempDir = TH2TextModeTestAux.tempDirectory();
  });

  tearDown(() {
    locator.thProjectController.closeProject();
    general.reset();
  });

  /// Opens the window with one tab, for a new file [name].
  Future<THTextEditorController> open(
    WidgetTester tester, {
    String name = 'grotte.th',
    Size size = const Size(1280, 720),
    double textScale = 1,
  }) async {
    final String path = p.join(tempDir.path, name);

    File(path).writeAsStringSync(_original, encoding: latin1);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    final THTextEditorController controller = general.getTextEditorController(
      path,
    );

    general.addFileTab(path);
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('en'),
        home: TH2FileTabsPage(),
      ),
    );
    await tester.pumpAndSettle();

    return controller;
  }

  /// Types [text] in the place of the whole text, with the cursor at its end.
  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(textField, text);
    await tester.pumpAndSettle();
  }

  TextEditingValue fieldValue(WidgetTester tester) => tester
      .widget<EditableText>(
        find.descendant(of: textField, matching: find.byType(EditableText)),
      )
      .controller
      .value;

  String messageOf(String character, int line) =>
      '"grotte.th" is not saved. The character "$character", on line $line, '
      'doesn\'t exist in the encoding ISO8859-1. Replace it, or change the '
      'line "encoding ISO8859-1" to "encoding UTF-8", then save.';

  final Map<String, Future<void> Function(WidgetTester tester)> ways =
      <String, Future<void> Function(WidgetTester tester)>{
        'the button of the editor': (WidgetTester tester) => tester.tap(
          find.descendant(
            of: find.byType(THTextEditorWidget),
            matching: find.byIcon(Icons.save),
          ),
        ),
        'the button of the toolbar': (WidgetTester tester) =>
            tester.tap(find.byIcon(Icons.save_outlined)),
        'Ctrl+S': (WidgetTester tester) async {
          await tester.sendKeyDownEvent(MPShortcutTestAux.mainModifier);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
          await tester.sendKeyUpEvent(MPShortcutTestAux.mainModifier);
        },
      };

  for (final MapEntry<String, Future<void> Function(WidgetTester tester)> way
      in ways.entries) {
    testWidgets('${way.key} says why, and moves nothing', (
      WidgetTester tester,
    ) async {
      final THTextEditorController controller = await open(tester);

      await type(tester, _euro);
      expect(banner, findsNothing);

      final TextEditingValue before = fieldValue(tester);

      expect(controller.textFieldFocusNode.hasFocus, isTrue);
      await way.value(tester);
      await tester.pumpAndSettle();

      expect(banner, findsOneWidget);
      expect(find.text(messageOf('€', 2)), findsOneWidget);
      expect(
        tester.getBottomLeft(banner).dy,
        lessThanOrEqualTo(
          tester.getTopLeft(find.byType(THTextEditorWidget)).dy,
        ),
      );
      expect(fieldValue(tester), before);
      expect(controller.textFieldFocusNode.hasFocus, isTrue);
      expect(
        File(controller.canonicalPath).readAsBytesSync(),
        latin1.encode(_original),
      );
    });
  }

  testWidgets('the button selects the character', (WidgetTester tester) async {
    final THTextEditorController controller = await open(tester);

    await type(tester, _euro);
    await controller.save();
    await tester.pumpAndSettle();

    expect(find.text('Go to the line'), findsOneWidget);

    /// In a browser, only a new focus gives the keys back to the text after
    /// the click.
    final List<bool> focuses = <bool>[];

    void noteFocus() => focuses.add(controller.textFieldFocusNode.hasFocus);

    controller.textFieldFocusNode.addListener(noteFocus);
    await tester.tap(button);
    await tester.pumpAndSettle();
    controller.textFieldFocusNode.removeListener(noteFocus);
    expect(focuses, <bool>[false, true]);

    final TextSelection selection = fieldValue(tester).selection;

    expect(selection.textInside(_euro), '€');
    expect(controller.textFieldFocusNode.hasFocus, isTrue);
    expect(banner, findsOneWidget);
  });

  testWidgets('it goes once the file is saved', (WidgetTester tester) async {
    final THTextEditorController controller = await open(tester);

    await type(tester, _euro);
    await controller.save();
    await tester.pumpAndSettle();

    final String corrected = _euro.replaceFirst('ISO8859-1', 'UTF-8');

    await type(tester, corrected);
    expect(banner, findsOneWidget);
    await tester.runAsync(controller.save);
    await tester.pumpAndSettle();
    expect(banner, findsNothing);
    expect(
      File(controller.canonicalPath).readAsBytesSync(),
      utf8.encode(corrected),
    );
  });

  testWidgets('it goes with the changes', (WidgetTester tester) async {
    final THTextEditorController controller = await open(
      tester,
      name: 'thconfig',
    );

    await type(tester, _euro);
    await controller.save();
    await tester.pumpAndSettle();
    expect(banner, findsOneWidget);
    await tester.runAsync(controller.revert);
    await tester.pumpAndSettle();
    expect(banner, findsNothing);
  });

  testWidgets('a write that fails gives its detail second', (
    WidgetTester tester,
  ) async {
    final THTextEditorController controller = await open(tester);

    await type(tester, _original.replaceFirst('survey a', 'survey b'));
    tempDir.deleteSync(recursive: true);
    await tester.runAsync(controller.save);
    await tester.pumpAndSettle();
    tempDir.createSync();

    final Finder message = find.textContaining('could not write the file');
    final Finder detail = find.textContaining('Detail: ');

    expect(message, findsOneWidget);
    expect(detail, findsOneWidget);
    expect(
      tester.getTopLeft(detail).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(message).dy),
    );

    /// Nothing to select, and saving again hides it.
    expect(button, findsNothing);
  });

  for (final bool isEncoding in <bool>[true, false]) {
    testWidgets('_Save all_ explains a file without a tab '
        '(${isEncoding ? 'encoding' : 'write'})', (WidgetTester tester) async {
      final Directory folder = Directory(p.join(tempDir.path, 'cave'))
        ..createSync();
      final String config = p.join(folder.path, 'thconfig');
      final String file = THProjectPathResolver.canonicalize(
        p.join(folder.path, 'grotte.th'),
      );
      final String text = isEncoding
          ? _euro
          : _original.replaceFirst('survey a', 'survey b');

      File(config).writeAsStringSync('encoding UTF-8\nsource grotte.th\n');
      File(file).writeAsStringSync(_original, encoding: latin1);
      await tester.runAsync(() async {
        await locator.thProjectController.openProject(config);
        await THProjectControllerTestAux.editAndFlush(
          locator.thProjectController,
          filePath: file,
          content: text,
        );
      });
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: TH2FileTabsPage(),
        ),
      );
      await tester.pumpAndSettle();
      if (!isEncoding) {
        folder.deleteSync(recursive: true);
      }

      bool? isSaved;

      unawaited(
        locator.mpUnsavedChangesGuard.saveAll().then(
          (bool value) => isSaved = value,
        ),
      );
      for (int i = 0; (i < 50) && (isSaved == null); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(isSaved, isFalse);
      expect(banner, findsOneWidget);
      expect(
        isEncoding
            ? find.text(messageOf('€', 2))
            : find.textContaining('could not write the file'),
        findsOneWidget,
      );
      expect(fieldValue(tester).text, text);
    });
  }

  testWidgets('a failed Save as of a saved text can be closed', (
    WidgetTester tester,
  ) async {
    final THTextEditorController controller = await open(tester);

    controller.saveFailure = THTextSaveFailure(
      cause: THTextSaveFailureCause.destinationCollision,
      path: p.join(tempDir.path, 'other.th'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('"other.th" is not saved'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(banner, findsNothing);
  });

  testWidgets('a screen reader says it, and its button is apart', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    final THTextEditorController controller = await open(tester);

    await type(tester, _euro);
    await controller.save();
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.text(messageOf('€', 2))),
      isSemantics(label: messageOf('€', 2), isLiveRegion: true),
    );
    expect(
      tester.getSemantics(button),
      isSemantics(label: 'Go to the line', isButton: true, isFocusable: true),
    );
    handle.dispose();
  });

  testWidgets('sizes, and a narrow window with a text at 200 %', (
    WidgetTester tester,
  ) async {
    final THTextEditorController controller = await open(
      tester,
      size: mpMinWindowSize,
      textScale: 2,
    );

    /// The project tree would take most of the window.
    general.mainWindow.setSidebarCollapsed(true);
    controller.setContent(_euro);
    await controller.save();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      tester.widget<Text>(find.text(messageOf('€', 2))).style!.fontSize,
      greaterThanOrEqualTo(16),
    );
    expect(tester.getSize(button).height, greaterThanOrEqualTo(44));

    /// The button is in view, and some of the text of the file too.
    final Rect bannerRect = tester.getRect(banner);

    expect(bannerRect.contains(tester.getCenter(button)), isTrue);
    expect(bannerRect.bottom, lessThan(mpMinWindowSize.height));
    expect(button.hitTestable(), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(fieldValue(tester).selection.textInside(_euro), '€');
  });

  test('French and Portuguese', () {
    expect(
      AppLocalizationsFr().textSaveFailedEncoding(
        'grotte.th',
        '€',
        12,
        'ISO8859-1',
      ),
      '«\u00A0grotte.th\u00A0» n\'est pas enregistré. Le caractère '
      '«\u00A0€\u00A0», ligne 12, n\'existe pas dans l\'encodage ISO8859-1. '
      'Remplacez-le, ou changez la ligne «\u00A0encoding ISO8859-1\u00A0» en '
      '«\u00A0encoding UTF-8\u00A0», puis enregistrez.',
    );
    expect(
      AppLocalizationsPt().textSaveFailedEncoding(
        'gruta.th',
        '€',
        12,
        'ISO8859-1',
      ),
      contains('na linha 12'),
    );
  });
}
