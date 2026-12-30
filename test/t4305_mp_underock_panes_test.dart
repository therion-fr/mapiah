// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/mp_workspace_window_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/mp_file_read_write/th_project_path_resolver.dart';
import 'package:mapiah/src/underock/mp_underock_focus.dart';
import 'package:mapiah/src/widgets/mp_modal_overlay_widget.dart';
import 'package:mapiah/src/widgets/mp_workspace_window_widget.dart';
import 'package:mapiah/src/widgets/th_project_tree_node_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'mp_underock_fake_browser.dart';
import 'th2_text_mode_test_aux.dart';
import 'th_test_aux.dart';

/// F6 in Underock: it goes through the panes, then leaves the frame.
void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator locator = MPLocator();
  final MPWorkspaceWindowController window =
      locator.mpGeneralController.mainWindow;
  late MPUnderockFakeBrowser browser;
  late MPUnderockFocus focus;
  late List<String> leaves;

  setUp(() async {
    await TH2TextModeTestAux.setUp();
    browser = MPUnderockFakeBrowser();
    leaves = <String>[];
    focus = MPUnderockFocus(
      browser: browser,
      leave: ({required bool isBackward, required MPUnderockFocusCause cause}) {
        leaves.add('${isBackward ? 'backward' : 'forward'} ${cause.name}');

        return true;
      },
    );
  });

  tearDown(() {
    locator.thProjectController.closeProject();
    locator.mpGeneralController.reset();
  });

  Future<void> pumpWindow(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: window.navigatorKey,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        builder: focus.wrap,
        home: MPWorkspaceWindowWidget(window: window),
      ),
    );
    browser.giveFocus();
    await tester.pumpAndSettle();
  }

  /// F6, as the page gets it before Flutter.
  Future<void> pressF6(WidgetTester tester, {bool isBackward = false}) async {
    expect(browser.pressLeavingKey(isBackward: isBackward), isTrue);
    await tester.pumpAndSettle();
  }

  bool isInTree() =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<THProjectTreeNodeWidget>() !=
      null;

  Future<THTextEditorController> pumpText(WidgetTester tester) async {
    final Directory directory = TH2TextModeTestAux.tempDirectory();
    final String configPath = p.join(directory.path, 'cave.thconfig');
    final String surveyPath = THProjectPathResolver.canonicalize(
      p.join(directory.path, 'cave.th'),
    );

    File(configPath).writeAsStringSync('source cave.th\n');
    File(surveyPath).writeAsStringSync('survey cave\nendsurvey\n');
    await tester.runAsync(
      () => locator.thProjectController.openProject(configPath),
    );

    final THTextEditorController text = locator.mpGeneralController
        .getTextEditorController(surveyPath);

    await tester.runAsync(() => text.loadFile(surveyPath));
    locator.mpGeneralController.addFileTab(surveyPath, window: window);
    await pumpWindow(tester);
    text.textFieldFocusNode.requestFocus();
    await tester.pumpAndSettle();

    return text;
  }

  testWidgets('from a text: out, or first to the tree with Shift', (
    WidgetTester tester,
  ) async {
    final THTextEditorController text = await pumpText(tester);

    await pressF6(tester);
    expect(leaves, <String>['forward key']);
    expect(text.textFieldFocusNode.hasFocus, isTrue);

    leaves.clear();
    await pressF6(tester, isBackward: true);
    expect(leaves, isEmpty);
    expect(isInTree(), isTrue);
    await pressF6(tester, isBackward: true);
    expect(leaves, <String>['backward key']);

    leaves.clear();
    await pressF6(tester);
    expect(leaves, isEmpty);
    expect(text.textFieldFocusNode.hasFocus, isTrue);
  });

  testWidgets('from a dialog and from the veil: out at once', (
    WidgetTester tester,
  ) async {
    await pumpText(tester);
    showDialog<void>(
      context: window.navigatorKey.currentContext!,
      builder: (BuildContext _) => AlertDialog(
        content: TextButton(onPressed: () {}, child: Text('ok')),
      ),
    ).ignore();
    await tester.pumpAndSettle();
    await pressF6(tester, isBackward: true);
    expect(leaves, <String>['backward key']);
    window.navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();

    /// The help is not a route.
    leaves.clear();

    late VoidCallback close;

    MPModalOverlayWidget.show(
      context: tester.element(find.byType(MPWorkspaceWindowWidget)),
      childBuilder: (VoidCallback onPressedClose) {
        close = onPressedClose;

        return TextButton(
          autofocus: true,
          onPressed: onPressedClose,
          child: const Text('help'),
        );
      },
    );
    await tester.pumpAndSettle();
    await pressF6(tester, isBackward: true);
    expect(leaves, <String>['backward key']);
    close();
    await tester.pumpAndSettle();

    leaves.clear();
    focus.cover('reason');
    await tester.pumpAndSettle();
    await pressF6(tester, isBackward: true);
    expect(leaves, <String>['backward key']);
  });

  testWidgets('from a drawing: first to its option window', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController drawing = locator.mpGeneralController
        .getTH2FileEditController(
          filename: THTestAux.testPath('2025-10-07-002-point.th2'),
        );

    await tester.runAsync(drawing.load);
    locator.mpGeneralController.addFileTab(drawing.filename, window: window);
    await pumpWindow(tester);
    drawing.th2FileFocusNode.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();

    await pressF6(tester);
    expect(leaves, isEmpty);
    expect(
      drawing.overlayWindowController.paneFocusNodes.single.hasFocus,
      isTrue,
    );
    await pressF6(tester);
    expect(leaves, <String>['forward key']);

    /// The person comes back where the focus was.
    final FocusNode? last = FocusManager.instance.primaryFocus;

    browser.loseFocus();
    await tester.pumpAndSettle();
    browser.giveFocus();
    focus.enter(MPUnderockFocusTarget.previous);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, last);
    await pressF6(tester, isBackward: true);
    expect(drawing.th2FileFocusNode.hasPrimaryFocus, isTrue);
  });
}
