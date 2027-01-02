// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:material_ui/material_ui.dart';

import 'mp_shortcut_test_aux.dart';
import 'th2_file_tabs_page_test_aux.dart';
import 'th2_text_mode_test_aux.dart';
import 'th_test_aux.dart';

const String _drawing =
    'encoding utf-8\n'
    'scrap s1\n'
    '  point 1 1 station -id p1\n'
    '  point 50 50 station -id p2\n'
    'endscrap\n';

/// Where the focus goes after a click on Undo or Redo, and after the keys that
/// press them. The web build does the same: see
/// `packaging/web/check-shell.mjs`.
void main() {
  THTestAux.ensureTestEnvironment();

  final MPLocator locator = MPLocator();

  setUp(TH2TextModeTestAux.setUp);

  tearDown(() {
    locator.thProjectController.closeProject();
    locator.mpGeneralController.reset();
  });

  Finder button(String heroTagEnd) => find.byWidgetPredicate(
    (Widget widget) =>
        (widget is FloatingActionButton) &&
        (widget.heroTag is String) &&
        (widget.heroTag as String).endsWith(heroTagEnd),
  );

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    bool withControl = false,
  }) async {
    if (withControl) {
      await tester.sendKeyDownEvent(MPShortcutTestAux.mainModifier);
    }
    await tester.sendKeyEvent(key);
    if (withControl) {
      await tester.sendKeyUpEvent(MPShortcutTestAux.mainModifier);
    }
    await tester.pumpAndSettle();
  }

  int pointCount(TH2FileEditController controller) =>
      controller.th2File.getPoints().length;

  /// Shows a drawing whose 2 points were duplicated, then deleted: Undo stays
  /// enabled after a click.
  Future<TH2FileEditController> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final TH2FileEditController controller = (await tester.runAsync(
      () => TH2TextModeTestAux.open(_drawing),
    ))!;

    await tester.pumpWidget(
      buildTH2FileTabsPageTestApp(th2FileEditController: controller),
    );
    await tester.pumpAndSettle();
    controller.th2FileFocusNode.requestFocus();
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.keyA, withControl: true);
    await press(tester, LogicalKeyboardKey.keyD, withControl: true);
    expect(pointCount(controller), 4);
    await press(tester, LogicalKeyboardKey.delete);
    expect(pointCount(controller), lessThan(4));

    return controller;
  }

  testWidgets('a click on undo or redo leaves the focus in the drawing', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController controller = await open(tester);
    final int deletedCount = pointCount(controller);

    await tester.tap(button('_undo'));
    await tester.pumpAndSettle();
    expect(pointCount(controller), 4);
    expect(controller.th2FileFocusNode.hasPrimaryFocus, isTrue);

    await press(tester, LogicalKeyboardKey.keyY, withControl: true);
    expect(pointCount(controller), deletedCount);

    await press(tester, LogicalKeyboardKey.keyZ, withControl: true);
    await press(tester, LogicalKeyboardKey.keyZ, withControl: true);
    expect(pointCount(controller), 2);

    await tester.tap(button('_redo'));
    await tester.pumpAndSettle();
    expect(pointCount(controller), 4);
    expect(controller.th2FileFocusNode.hasPrimaryFocus, isTrue);

    await press(tester, LogicalKeyboardKey.keyZ, withControl: true);
    expect(pointCount(controller), 2);
  });

  testWidgets('the keys leave the focus on the button they press', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController controller = await open(tester);

    bool isUndoFocused() =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<FloatingActionButton>()
            ?.heroTag
            .toString()
            .endsWith('_undo') ??
        false;

    const int maxTabs = 60;

    for (int i = 0; (i < maxTabs) && !isUndoFocused(); i++) {
      await press(tester, LogicalKeyboardKey.tab);
    }
    expect(isUndoFocused(), isTrue);

    await press(tester, LogicalKeyboardKey.enter);
    expect(pointCount(controller), 4);
    expect(isUndoFocused(), isTrue);
  });
}
