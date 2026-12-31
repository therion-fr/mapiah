// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_interaction_aux.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/auxiliary/mp_text_to_user.dart';
import 'package:mapiah/src/auxiliary/th_project_tree_visible_row.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/types/mp_global_key_widget_type.dart';
import 'package:mapiah/src/controllers/types/mp_setting_type.dart';
import 'package:mapiah/src/controllers/types/mp_zoom_to_fit_type.dart';
import 'package:mapiah/src/controllers/types/th2_edit_mode.dart';
import 'package:mapiah/src/elements/th_element.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/widgets/th2_element_tree_row_widget.dart';
import 'package:material_ui/material_ui.dart';

import 'th2_element_tree_test_aux.dart';
import 'th_test_aux.dart';

/// An element of the drawing is shown clear of the buttons over the canvas.

const String _contents =
    'encoding utf-8\n'
    'scrap s1 -projection plan\n'
    '  point 0 0 station -id p1 -name 1\n'
    '  point 5000 5000 station -id far -name far\n'
    '  line wall -id short\n'
    '    0 -300\n'
    '    60 -330\n'
    '  endline\n'
    '  line wall -id wide\n'
    '    -3000 -100\n'
    '    3000 -100\n'
    '  endline\n'
    '  line wall -id tall\n'
    '    -200 -2500\n'
    '    -200 2500\n'
    '  endline\n'
    'endscrap\n'
    'scrap s2 -projection plan\n'
    '  point -4000 4000 station -id p2 -name 2\n'
    'endscrap\n';

const List<MPGlobalKeyWidgetType> _groups = <MPGlobalKeyWidgetType>[
  MPGlobalKeyWidgetType.contextButtons,
  MPGlobalKeyWidgetType.drawingButtons,
  MPGlobalKeyWidgetType.stateButtons,
];

/// How far the frame of the selection goes out of the selected elements, on the
/// screen: without the transform handles, then with them.
const double _plainFrameOverflow = 14.5;
const double _handlesFrameOverflow = 18;

/// The space kept between the buttons and what is shown beside them.
const double _buttonsGap = 8;

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator mpLocator = MPLocator();
  final List<TH2TreeTestProject> projects = <TH2TreeTestProject>[];

  TH2FileEditController controllerOf(String path) =>
      mpLocator.mpGeneralController.getTH2FileEditControllerIfExists(path)!;

  /// Where the buttons of [type] are over the canvas, on the screen.
  Rect? groupRect(
    TH2FileEditController controller,
    MPGlobalKeyWidgetType type,
  ) => MPInteractionAux.getWidgetRectFromGlobalKey(
    widgetGlobalKey:
        controller.overlayWindowController.globalKeyWidgetKeyByType[type]!,
    ancestorGlobalKey: controller.getTH2FileWidgetGlobalKey(),
  );

  Rect boxOf(TH2FileEditController controller, String thID) {
    final THElement element = controller.th2File.elementByTHID(thID);

    return switch (element) {
      THPoint() => element.getBoundingBox(controller)!,
      THLine() => element.getBoundingBox(controller)!,
      _ => throw StateError('Unexpected element $thID'),
    };
  }

  /// [canvasRect] on the screen.
  Rect screenRect(TH2FileEditController controller, Rect canvasRect) =>
      Rect.fromPoints(
        controller.offsetCanvasToScreen(canvasRect.topLeft),
        controller.offsetCanvasToScreen(canvasRect.bottomRight),
      );

  void expectClear(TH2FileEditController controller, Rect canvasRect) {
    final Rect rect = screenRect(controller, canvasRect);
    final Rect screen = Offset.zero & controller.screenSize;

    expect(screen.inflate(1e-6).expandToInclude(rect), screen.inflate(1e-6));

    for (final MPGlobalKeyWidgetType type in _groups) {
      final Rect group = groupRect(controller, type)!;

      expect(group.overlaps(rect), isFalse, reason: '$type covers $rect');
    }
  }

  /// Checks that the frame around [canvasRect], [overflow] pixels away from it,
  /// is clear of the buttons.
  void expectFrameClear(
    TH2FileEditController controller,
    Rect canvasRect,
    double overflow,
  ) {
    final Rect frame = screenRect(controller, canvasRect).inflate(overflow);

    for (final MPGlobalKeyWidgetType type in _groups) {
      final Rect group = groupRect(controller, type)!;

      expect(
        group.inflate(_buttonsGap - 1e-6).overlaps(frame),
        isFalse,
        reason: '$type covers $frame',
      );
    }
  }

  void enableTransforms(bool isEnabled) => mpLocator.mpSettingsController
      .setBool(MPSettingID.TH2Edit_EnableElementTransforms, isEnabled);

  void select(TH2FileEditController controller, List<String> thIDs) =>
      controller.selectionController.setSelectedElements(<THElement>[
        for (final String thID in thIDs) controller.th2File.elementByTHID(thID),
      ], setState: true);

  /// Moves the view, at scale 1, so that the middle of [thID] is at [position]
  /// on the screen.
  void place(TH2FileEditController controller, String thID, Offset position) {
    final Offset fromCenter =
        position - controller.screenSize.center(Offset.zero);

    controller.setCanvasView(
      center:
          boxOf(controller, thID).center -
          Offset(fromCenter.dx, -fromCenter.dy),
      scale: 1,
    );
    expect(
      (screenRect(controller, boxOf(controller, thID)).center - position)
          .distance,
      lessThan(1e-6),
    );
  }

  /// Opens the project with `a.th2` loaded, without its tab.
  Future<String> openProject(
    WidgetTester tester, {
    Size window = const Size(1600, 1000),
  }) async {
    final TH2TreeTestProject project = TH2TreeTestProject.create(
      aContents: _contents,
    );

    projects.add(project);
    tester.view.physicalSize = window;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(buildTH2TreeTestApp());
    await tester.pump();
    await openTH2TreeProject(tester, project);

    final String path = project.pathOf('a.th2');

    await tester.runAsync(
      () => mpLocator.mpGeneralController
          .getTH2FileEditController(filename: path)
          .load(),
    );

    return path;
  }

  /// Opens the project with the tab of `a.th2`, at scale 1.
  Future<TH2FileEditController> openDrawing(
    WidgetTester tester, {
    Size window = const Size(1600, 1000),
  }) async {
    final String path = await openProject(tester, window: window);

    mpLocator.mpGeneralController.addFileTab(path);
    await tester.pump();
    await tester.pump();

    final TH2FileEditController controller = controllerOf(path);

    controller.setCanvasScale(1);
    await tester.pump();

    return controller;
  }

  /// Clicks the row of [thID] in the project tree twice, with a frame between
  /// the clicks when [pumpsBetween].
  Future<void> doubleClickRow(
    WidgetTester tester,
    String path,
    String thID, {
    bool pumpsBetween = false,
  }) async {
    final TH2FileEditController controller = controllerOf(path);

    mpLocator.thProjectTreeUIController.expandedNodeIds.add(
      th2NodeOf(projects.last, 'a.th2').id,
    );
    expandTH2TreeScraps(path);
    await tester.pump();

    final Finder row = find.byKey(
      ValueKey<String>(
        'TH2ElementTreeRowWidget|${th2ElementTreeRowId(th2FilePath: path, elementMPID: controller.th2File.mpIDByTHID(thID)!)}',
      ),
    );

    await tester.tap(row, kind: PointerDeviceKind.mouse);
    if (pumpsBetween) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.tap(row, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump();
  }

  /// The center and the scale of the view of [controller].
  (Offset, double) viewOf(TH2FileEditController controller) => (
    Offset(controller.canvasCenterX, controller.canvasCenterY),
    controller.canvasScale,
  );

  /// The view that _Zoom to selection_ gives, which ignores the buttons.
  (Offset, double) plainZoomView(TH2FileEditController controller) {
    controller.zoomToFit(zoomFitToType: MPZoomToFitType.selection);

    return viewOf(controller);
  }

  setUp(() async {
    mpLocator.appLocalizations = AppLocalizationsEn();
    await mpLocator.mpSettingsController.initialized;
    MPTextToUser.initialize();
    mpLocator.thProjectController.closeProject();
    mpLocator.mpGeneralController.reset();
    mpLocator.mpGeneralController.mainWindow.setSidebarCollapsed(false);
    mpLocator.mpGeneralController.mainWindow.showTree();
    mpLocator.thProjectTreeUIController.setFilterText('');
    mpLocator.thProjectTreeUIController.expandedNodeIds.clear();
    mpLocator.thProjectTreeUIController.expandedTH2ScrapIds.clear();
    th2ElementTreeTapTracker.reset();
    th2ElementTreeTapTracker.now = () => DateTime(2026);
  });

  tearDown(() {
    mpLocator.mpSettingsController.resetBool(
      MPSettingID.TH2Edit_EnableElementTransforms,
    );
    mpLocator.thProjectController.closeProject();
    mpLocator.mpGeneralController.reset();
    mpLocator.thProjectController.isParsing = false;
    th2ElementTreeTapTracker.now = DateTime.now;

    for (final TH2TreeTestProject project in projects) {
      project.delete();
    }

    projects.clear();
  });

  testWidgets('each group of buttons is where the view measures it', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController controller = await openDrawing(tester);

    select(controller, <String>['short']);
    await tester.pump();

    final Size screen = controller.screenSize;
    final Rect context = groupRect(controller, _groups[0])!;
    final Rect drawing = groupRect(controller, _groups[1])!;
    final Rect state = groupRect(controller, _groups[2])!;

    expect(context.topLeft, const Offset(16, 16));
    expect(drawing.bottomRight, Offset(screen.width - 16, screen.height - 16));
    expect(state.topRight, Offset(screen.width - 16, 16));
  });

  testWidgets('an element under each group of buttons moves clear of them', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController controller = await openDrawing(tester);

    for (final String thID in <String>['p1', 'short']) {
      for (final MPGlobalKeyWidgetType type in _groups) {
        select(controller, <String>[thID]);
        await tester.pump();
        place(controller, thID, groupRect(controller, type)!.center);
        await tester.pump();

        controller.revealSelection();
        await tester.pump();

        expect(controller.canvasScale, 1);
        expectClear(controller, boxOf(controller, thID));

        // Shown again, it stays where it is.
        final Offset center = Offset(
          controller.canvasCenterX,
          controller.canvasCenterY,
        );

        controller.revealSelection();
        await tester.pump();
        expect(
          Offset(controller.canvasCenterX, controller.canvasCenterY),
          center,
        );
      }
    }
  });

  for (final (String name, String thID, bool hasTransforms, double overflow)
      in const <(String, String, bool, double)>[
        ('a point', 'p1', true, _plainFrameOverflow),
        ('a line', 'short', false, _plainFrameOverflow),
        ('a line with handles', 'short', true, _handlesFrameOverflow),
      ]) {
    testWidgets('the frame of $name under or near each group of buttons moves '
        'clear of them', (WidgetTester tester) async {
      enableTransforms(hasTransforms);

      final TH2FileEditController controller = await openDrawing(tester);

      select(controller, <String>[thID]);
      await tester.pump();

      final Size half = boxOf(controller, thID).size / 2;

      for (final MPGlobalKeyWidgetType type in _groups) {
        final Rect group = groupRect(controller, type)!;
        // Beside the group, 4 px away: only the frame is under the buttons.
        final Offset near = switch (type) {
          MPGlobalKeyWidgetType.contextButtons =>
            group.centerRight + Offset(half.width + 4, 0),
          MPGlobalKeyWidgetType.drawingButtons =>
            group.centerLeft - Offset(half.width + 4, 0),
          _ => group.bottomCenter + Offset(0, half.height + 4),
        };

        for (final Offset position in <Offset>[near, group.center]) {
          place(controller, thID, position);
          controller.revealSelection();
          await tester.pump();

          expect(controller.canvasScale, 1);
          expectClear(controller, boxOf(controller, thID));
          expectFrameClear(controller, boxOf(controller, thID), overflow);

          // Shown again, it stays where it is.
          final double centerX = controller.canvasCenterX;
          final double centerY = controller.canvasCenterY;

          controller.revealSelection();
          await tester.pump();
          expect(controller.canvasCenterX, centerX);
          expect(controller.canvasCenterY, centerY);
        }
      }
    });
  }

  testWidgets('a frame clear of the buttons leaves the view alone', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController controller = await openDrawing(tester);

    select(controller, <String>['p1']);
    await tester.pump();

    final Rect group = groupRect(controller, _groups.first)!;

    // One pixel between the frame and the buttons.
    place(
      controller,
      'p1',
      group.centerRight + const Offset(_plainFrameOverflow + 1, 0),
    );

    final double centerX = controller.canvasCenterX;

    controller.revealSelection();
    await tester.pump();
    expect(controller.canvasCenterX, centerX);
  });

  testWidgets('the buttons that come with the selection are avoided', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController controller = await openDrawing(tester);

    select(controller, <String>['short']);
    await tester.pump();

    final Rect after = groupRect(controller, _groups.first)!;

    select(controller, <String>[]);
    await tester.pump();

    final Rect before = groupRect(controller, _groups.first)!;
    final Offset position = after.bottomLeft + const Offset(20, -20);

    // The buttons of the selection are taller than those without one.
    expect(before.contains(position), isFalse);
    place(controller, 'p1', position);
    await tester.pump();

    select(controller, <String>['p1']);
    controller.revealSelection();
    await tester.pump();

    expectClear(controller, boxOf(controller, 'p1'));
  });

  testWidgets('an element larger than the view is shown between the buttons', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController controller = await openDrawing(tester);

    select(controller, <String>['wide']);
    controller.revealSelection();
    await tester.pump();

    expect(controller.canvasScale, lessThan(1));
    expectClear(controller, boxOf(controller, 'wide'));
    expectFrameClear(
      controller,
      boxOf(controller, 'wide'),
      _handlesFrameOverflow,
    );

    final int scrapMPID = controller.th2File.elementByTHID('p1').parentMPID;

    controller.setCanvasScale(1);
    controller.revealScraps(<int>[scrapMPID]);
    await tester.pump();

    expect(controller.canvasScale, lessThan(1));
    expectClear(
      controller,
      controller.th2File.scrapByMPID(scrapMPID).getBoundingBox(controller)!,
    );
  });

  testWidgets('a tab opened to show an element shows it clear of the buttons', (
    WidgetTester tester,
  ) async {
    final String path = await openProject(tester);
    final TH2FileEditController controller = controllerOf(path);

    // The whole file fits: its far point goes to the top right corner.
    select(controller, <String>['far']);
    controller.revealSelection();
    mpLocator.mpGeneralController.addFileTab(path);
    await tester.pump();
    await tester.pump();

    expectClear(controller, boxOf(controller, 'far'));
  });

  testWidgets('an element shown while the tab is closed is clear of the '
      'buttons when the tab opens again', (WidgetTester tester) async {
    final TH2FileEditController controller = await openDrawing(tester);
    final String path = controller.th2File.filename;

    select(controller, <String>['p1']);
    await tester.pump();
    place(controller, 'p1', groupRect(controller, _groups.first)!.center);
    controller.close();
    await tester.pump();
    expect(groupRect(controller, _groups.first), isNull);

    controller.revealSelection();
    mpLocator.mpGeneralController.addFileTab(path);
    await tester.pump();
    await tester.pump();

    expectClear(controller, boxOf(controller, 'p1'));
  });

  testWidgets('the element of the cursor is clear of the buttons after the '
      'text mode', (WidgetTester tester) async {
    final TH2FileEditController controller = await openDrawing(tester);

    select(controller, <String>['p1']);
    await tester.pump();
    place(controller, 'p1', groupRect(controller, _groups.first)!.center);
    await tester.runAsync(controller.enterTextMode);
    await tester.pump();
    expect(groupRect(controller, _groups.first), isNull);

    controller.moveTextCursorToElement(
      controller.th2File.mpIDByTHID('p1')!,
      requestFocus: false,
    );
    await tester.runAsync(controller.leaveTextMode);
    await tester.pump();

    expect(controller.editMode, TH2EditMode.canvas);
    expectClear(controller, boxOf(controller, 'p1'));
  });

  testWidgets('a move that waits does nothing in text mode', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController controller = await openDrawing(tester);
    final double centerX = controller.canvasCenterX;

    select(controller, <String>['far']);
    controller.revealSelection();
    await tester.runAsync(controller.enterTextMode);
    await tester.pump();

    expect(controller.canvasCenterX, centerX);
  });

  testWidgets('a zoom to fit cancels the move that waits', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController controller = await openDrawing(tester);

    select(controller, <String>['far']);
    controller.revealSelection();
    controller.zoomToFit(zoomFitToType: MPZoomToFitType.file);

    final Offset center = Offset(
      controller.canvasCenterX,
      controller.canvasCenterY,
    );
    final double scale = controller.canvasScale;

    await tester.pump();
    await tester.pump();

    expect(Offset(controller.canvasCenterX, controller.canvasCenterY), center);
    expect(controller.canvasScale, scale);
  });

  /// In the narrow window, the middle of the drawing, where a plain zoom puts a
  /// vertical line, is under the buttons on the left.
  for (final (String thID, Size window) in const <(String, Size)>[
    ('wide', Size(1600, 1000)),
    ('tall', Size(1100, 1000)),
  ]) {
    for (final bool pumpsBetween in const <bool>[false, true]) {
      final String clicks = pumpsBetween ? 'slow' : 'fast';

      testWidgets('a $clicks double click on $thID zooms to it clear of the '
          'buttons', (WidgetTester tester) async {
        final TH2FileEditController controller = await openDrawing(
          tester,
          window: window,
        );

        await doubleClickRow(
          tester,
          controller.th2File.filename,
          thID,
          pumpsBetween: pumpsBetween,
        );

        final (Offset, double) view = viewOf(controller);

        expectClear(controller, boxOf(controller, thID));
        expectFrameClear(
          controller,
          boxOf(controller, thID),
          _plainFrameOverflow,
        );

        // The view of a plain zoom has a button over it.
        final (Offset, double) plainView = plainZoomView(controller);

        expect(view, isNot(plainView));
        expect(view.$2, greaterThanOrEqualTo(plainView.$2 / 2));
      });

      testWidgets('a $clicks double click on $thID opens its closed tab again '
          'clear of the buttons', (WidgetTester tester) async {
        final TH2FileEditController controller = await openDrawing(
          tester,
          window: window,
        );
        final String path = controller.th2File.filename;

        controller.close();
        await tester.pump();
        expect(groupRect(controller, _groups.first), isNull);

        await doubleClickRow(tester, path, thID, pumpsBetween: pumpsBetween);

        expectClear(controller, boxOf(controller, thID));
        expect(viewOf(controller), isNot(plainZoomView(controller)));
      });

      testWidgets('a $clicks double click on $thID opens its tab for the first '
          'time clear of the buttons', (WidgetTester tester) async {
        final String path = await openProject(tester, window: window);
        final TH2FileEditController controller = controllerOf(path);

        expect(controller.screenSize.isEmpty, isTrue);

        await doubleClickRow(tester, path, thID, pumpsBetween: pumpsBetween);

        expect(controller.screenSize.isEmpty, isFalse);
        expectClear(controller, boxOf(controller, thID));
        expect(viewOf(controller), isNot(plainZoomView(controller)));
      });
    }
  }

  testWidgets('a double click on an element far smaller than the view zooms in '
      'to it, clear of the buttons', (WidgetTester tester) async {
    final TH2FileEditController controller = await openDrawing(tester);

    await doubleClickRow(tester, controller.th2File.filename, 'short');

    expect(controller.canvasScale, greaterThan(1));
    expectClear(controller, boxOf(controller, 'short'));
  });

  testWidgets('a double click that brings nothing under the buttons gives the '
      'view of a plain zoom', (WidgetTester tester) async {
    final TH2FileEditController controller = await openDrawing(tester);
    final String path = controller.th2File.filename;

    await doubleClickRow(tester, path, 'p1');

    final (Offset, double) openView = viewOf(controller);

    expect(openView.$2, greaterThan(1));
    expect(openView, plainZoomView(controller));

    controller.setCanvasScale(1);
    controller.close();
    await tester.pump();
    th2ElementTreeTapTracker.reset();
    await doubleClickRow(tester, path, 'p1');
    expect(viewOf(controller), openView);
  });

  testWidgets('a double click that opens the tab for the first time, without '
      'buttons in the way, gives the view of a plain zoom', (
    WidgetTester tester,
  ) async {
    final String path = await openProject(tester);
    final TH2FileEditController controller = controllerOf(path);

    await doubleClickRow(tester, path, 'p1');

    expect(viewOf(controller), plainZoomView(controller));
  });

  testWidgets('a zoom to fit cancels the zoom of a double click that waits', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController controller = await openDrawing(tester);

    select(controller, <String>['wide']);
    controller.requestZoomToSelectionClearOfButtons();

    final (Offset, double) plainView = plainZoomView(controller);

    await tester.pump();
    await tester.pump();

    expect(viewOf(controller), plainView);
  });

  testWidgets('a file closed before the next frame is left alone', (
    WidgetTester tester,
  ) async {
    final TH2FileEditController controller = await openDrawing(tester);
    final double centerX = controller.canvasCenterX;

    select(controller, <String>['far']);
    controller.revealSelection();
    mpLocator.mpGeneralController.reset();
    expect(controller.isDisposed, isTrue);
    await tester.pump();

    expect(controller.canvasCenterX, centerX);
    expect(tester.takeException(), isNull);
    await settleTH2Loads(tester);
  });
}
