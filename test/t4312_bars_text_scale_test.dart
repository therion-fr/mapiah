// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_help_find_aux.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/auxiliary/mp_text_to_user.dart';
import 'package:mapiah/src/controllers/mp_help_find_controller.dart';
import 'package:mapiah/src/controllers/mp_ide_bridge_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/types/mp_global_key_widget_type.dart';
import 'package:mapiah/src/controllers/types/mp_setting_type.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/widgets/mp_file_tab_widget.dart';
import 'package:mapiah/src/widgets/mp_find_bar_widget.dart';
import 'package:mapiah/src/widgets/mp_snap_targets_widget.dart';
import 'package:mapiah/src/widgets/th2_file_edit_action_buttons_widget.dart';
import 'package:mapiah/src/widgets/th2_file_edit_bottom_status_bar_widget.dart';
import 'package:mapiah/src/widgets/th2_file_edit_last_used_pla_buttons_widget.dart';
import 'package:mapiah/src/widgets/th2_file_edit_state_action_buttons_widget.dart';
import 'package:material_ui/material_ui.dart';

import 'th2_element_tree_test_aux.dart';
import 'th_test_aux.dart';

const String _tabName = 'galerie_principale_du_reseau_nord_est';
const String _longMessage =
    'Two points, one line, four line segments and an area are selected in '
    'the scrap of the main gallery, which also has many other elements that '
    'this message names one after the other, so that no window shows it whole';

/// A link with an IDE of a long name, without a connection.
class _LinkedIDEBridgeController extends MPIDEBridgeController {
  @override
  bool get isEnabled => true;

  @override
  bool get isConnected => true;

  @override
  String? get peerName => 'An editor of cave surveys with a long name';
}

/// The bars around the drawing and the text with a text of another size, as
/// a person who enlarges the text of the system or of the page sees them.
void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator mpLocator = MPLocator();
  late TH2TreeTestProject project;
  late TH2FileEditController controller;

  final Finder statusBar = find.byType(TH2FileEditBottomStatusBarWidget);
  final Finder lastUsedBar = find.byType(TH2FileEditLastUsedPLAButtonsWidget);
  final Finder moreActions = find.byKey(
    const ValueKey<String>('TH2FileTabsPageMoreActionsButton'),
  );
  final Finder findField = find.byKey(
    const ValueKey<String>('THTextEditorWidget|FindField'),
  );
  final Finder zoomField = find.byKey(
    const ValueKey<String>('mpZoomPercentageTextField'),
  );

  setUp(() async {
    mpLocator.appLocalizations = AppLocalizationsEn();
    await mpLocator.mpSettingsController.initialized;
    mpLocator.mpSettingsController.setBool(
      MPSettingID.Main_TelemetryConsent,
      false,
    );
    MPTextToUser.initialize();
    mpLocator.thProjectController.closeProject();
    mpLocator.mpGeneralController.reset();
    project = TH2TreeTestProject.create();
    project.write('$_tabName.th2', th2TreeValidContents);
  });

  tearDown(() {
    mpLocator.setIDEBridgeControllerForTesting(null);
    mpLocator.mpGeneralController.reset();
    project.delete();
  });

  Future<void> setView(
    WidgetTester tester, {
    double? scale,
    double? width,
    double height = 850,
  }) async {
    if (scale != null) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }
    if (width != null) {
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
    }
    await tester.pump();
  }

  /// The whole window with one drawing.
  Future<void> pumpWindow(
    WidgetTester tester, {
    required double scale,
    required double width,
    double height = 850,
  }) async {
    final String path = project.pathOf('$_tabName.th2');

    await setView(tester, scale: scale, width: width, height: height);
    controller = mpLocator.mpGeneralController.getTH2FileEditController(
      filename: path,
    );
    await tester.runAsync(controller.load);
    mpLocator.mpGeneralController.addFileTab(path);
    await tester.pumpWidget(buildTH2TreeTestApp());
    await tester.pump();
    controller.setCanvasScale(1);
    await tester.pump();
  }

  Future<void> openFindBar(WidgetTester tester) async {
    await tester.runAsync(controller.toggleEditMode);
    await settleTH2Tree(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('THTextEditorWidget|FindButton')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(
        const ValueKey<String>('THTextEditorWidget|FindToggleReplaceButton'),
      ),
    );
    await tester.pump();
  }

  /// What is left to the app bar above the tabs.
  double toolbarHeight(WidgetTester tester) =>
      tester.getRect(find.byType(MPFileTabWidget).first).top -
      tester.getRect(find.byType(AppBar)).top;

  RenderParagraph paragraph(WidgetTester tester, String text) =>
      tester.renderObject<RenderParagraph>(
        find
            .descendant(
              of: statusBar,
              matching: find.byWidgetPredicate(
                (Widget widget) =>
                    (widget is RichText) &&
                    widget.text.toPlainText().contains(text),
              ),
            )
            .first,
      );

  FocusNode focusNodeOf(WidgetTester tester, Finder field) =>
      tester.widget<TextField>(field).focusNode!;

  for (final double scale in <double>[0.5, 1]) {
    testWidgets('at ${(scale * 100).round()} %, the bars keep their sizes', (
      WidgetTester tester,
    ) async {
      await pumpWindow(tester, scale: scale, width: 1200);

      expect(tester.getSize(find.byType(AppBar)).height, 102);
      expect(tester.getSize(lastUsedBar).height, 48);
      expect(tester.getSize(statusBar).height, 40);
      expect(tester.getSize(find.byIcon(Icons.settings_outlined)).height, 24);
      expect(tester.getSize(find.byIcon(Icons.close)).height, 14);

      controller.setStatusBarMessage(_longMessage);
      await setView(tester, width: 600);
      // The status bar is too narrow at 100 % too, as before.
      tester.takeException();
      expect(tester.getSize(statusBar).height, 40);
      expect(moreActions, findsNothing);
    });
  }

  for (final (double scale, double toolbar, double tabs, double lastUsed)
      in <(double, double, double, double)>[
        (1.5, 56, 65, 48),
        (2, 64, 76, 56),
        (3, 88, 98, 74),
      ]) {
    testWidgets('at ${(scale * 100).round()} %, the bars grow with the text', (
      WidgetTester tester,
    ) async {
      await pumpWindow(tester, scale: scale, width: 1200);

      expect(tester.getSize(find.byType(AppBar)).height, toolbar + tabs);
      expect(tester.getSize(lastUsedBar).height, lastUsed);
      expect(
        tester.getSize(find.byIcon(Icons.settings_outlined)),
        Size.square(24 * scale),
      );
      expect(
        tester.getSize(
          find.descendant(
            of: find.byType(MPFileTabWidget),
            matching: find.byIcon(Icons.close),
          ),
        ),
        Size.square(14 * scale),
      );
    });

    for (final double width in <double>[320, 600, 1200]) {
      testWidgets('at ${(scale * 100).round()} %, a window of '
          '${width.round()} pixels has whole bars', (
        WidgetTester tester,
      ) async {
        mpLocator.setIDEBridgeControllerForTesting(
          _LinkedIDEBridgeController(),
        );
        await pumpWindow(tester, scale: scale, width: width);
        expect(tester.takeException(), isNull);

        // The tabs leave the app bar its whole height.
        expect(toolbarHeight(tester), greaterThanOrEqualTo(toolbar));

        final Rect window = Offset.zero & Size(width, 850);
        final Rect close = tester.getRect(
          find.descendant(
            of: find.byType(MPFileTabWidget),
            matching: find.byIcon(Icons.close),
          ),
        );

        expect(window.expandToInclude(close), window);
        for (final Element button
            in find
                .descendant(
                  of: find.byType(AppBar),
                  matching: find.byType(IconButton),
                )
                .evaluate()) {
          final RenderBox box = button.renderObject! as RenderBox;
          final Rect rect = box.localToGlobal(Offset.zero) & box.size;

          expect(window.expandToInclude(rect), window);
        }
        expect(
          moreActions,
          ((width < 600) || (scale > 2 && width < 900))
              ? findsOneWidget
              : findsNothing,
        );

        // The status bar keeps its height whatever it says.
        final double height = tester.getSize(statusBar).height;

        for (final (String message, Offset? position) in <(String, Offset?)>[
          ('', null),
          ('A point', null),
          (_longMessage, null),
          (_longMessage, const Offset(-123456.7, 234567.8)),
        ]) {
          controller.setStatusBarMessage(message);
          controller.setMovingMousePosition(position);
          await tester.pump();

          expect(tester.takeException(), isNull);
          expect(tester.getSize(statusBar).height, height);
        }
        expect(paragraph(tester, '234567.8').didExceedMaxLines, isFalse);
        controller.setMovingMousePosition(null);

        // The text mode, with its toolbar and its find bar.
        await openFindBar(tester);
        expect(tester.takeException(), isNull);
        expect(tester.getSize(findField).width, greaterThanOrEqualTo(100));
      });
    }
  }

  for (final (double scale, double width, double height)
      in <(double, double, double)>[
        (1.5, 1200, 80),
        (2, 1200, 104),
        (1.5, 1400, 44),
        (2, 1800, 56),
      ]) {
    testWidgets('at ${(scale * 100).round()} %, the status bar of a window of '
        '${width.round()} pixels is ${height.round()} pixels high', (
      WidgetTester tester,
    ) async {
      mpLocator.setIDEBridgeControllerForTesting(_LinkedIDEBridgeController());
      await pumpWindow(tester, scale: scale, width: width);
      controller.setStatusBarMessage(_longMessage);
      controller.setMovingMousePosition(const Offset(-123456.7, 234567.8));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(tester.getSize(statusBar).height, height);
    });
  }

  testWidgets('at 200 %, the bars leave half of a low window to the drawing', (
    WidgetTester tester,
  ) async {
    await pumpWindow(tester, scale: 2, width: 480, height: 360);
    controller.setStatusBarMessage(_longMessage);
    await tester.pump();

    expect(tester.takeException(), isNull);
    // 360 pixels less 140 for the bars at the top.
    expect(
      tester.getSize(find.byKey(controller.getTH2FileWidgetGlobalKey())).height,
      greaterThanOrEqualTo(110),
    );
    // The status bar is whole, and the last used types are above it.
    expect(tester.getRect(statusBar).bottom, 360);
    expect(tester.getSize(statusBar).height, 104);
    await tester.drag(statusBar, const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(lastUsedBar.hitTestable(at: Alignment.topCenter), findsOneWidget);
  });

  testWidgets('bars that scroll below a low drawing leave the color of the app '
      'bar', (WidgetTester tester) async {
    Color? appBarColor() => tester
        .widget<Material>(
          find
              .descendant(
                of: find.byType(AppBar),
                matching: find.byType(Material),
              )
              .first,
        )
        .color;

    await pumpWindow(tester, scale: 1, width: 600, height: 400);
    // The status bar is too narrow at 100 % too, as before.
    tester.takeException();

    final Color? color = appBarColor();

    await setView(tester, scale: 2);
    await tester.pumpAndSettle();
    expect(appBarColor(), color);
    await tester.drag(statusBar, const Offset(0, 60));
    await tester.pumpAndSettle();
    expect(appBarColor(), color);
  });

  group('the round buttons of a drawing', () {
    final Finder stateButtons = find.descendant(
      of: find.byType(TH2FileEditStateActionButtonsWidget),
      matching: find.byType(FloatingActionButton),
    );
    final Finder toolButtons = find.descendant(
      of: find.byType(TH2FileEditActionButtonsWidget),
      matching: find.byType(FloatingActionButton),
    );

    Finder buttonWithTag(String tag) => find.byWidgetPredicate(
      (Widget widget) =>
          (widget is FloatingActionButton) &&
          widget.heroTag.toString().endsWith(tag),
    );

    Rect groupRect(WidgetTester tester, MPGlobalKeyWidgetType type) =>
        tester.getRect(
          find.byKey(
            controller.overlayWindowController.globalKeyWidgetKeyByType[type]!,
          ),
        );

    Rect drawingRect(WidgetTester tester) =>
        tester.getRect(find.byKey(controller.getTH2FileWidgetGlobalKey()));

    /// How far the state buttons are from the right of the drawing.
    double stateButtonsRight(WidgetTester tester) =>
        drawingRect(tester).right -
        groupRect(tester, MPGlobalKeyWidgetType.stateButtons).right;

    for (final (double scale, double width, double height)
        in <(double, double, double)>[
          (1.5, 1200, 700),
          (2, 1200, 700),
          (3, 1600, 850),
        ]) {
      testWidgets('all take a click at ${(scale * 100).round()} % in a low '
          'window of ${width.round()} pixels', (WidgetTester tester) async {
        await pumpWindow(tester, scale: scale, width: width, height: height);

        final double right = stateButtonsRight(tester);

        void expectAllClickable(int stateButtonCount) {
          expect(stateButtons, findsNWidgets(stateButtonCount));
          expect(stateButtons.hitTestable(), findsNWidgets(stateButtonCount));
          expect(toolButtons.hitTestable(), findsNWidgets(5));
          // They don't move with the mode.
          expect(stateButtonsRight(tester), right);
        }

        expectAllClickable(9);
        // With the widest buttons at the left of the state buttons.
        await tester.tap(buttonWithTag('_ctx_select_all_elements'));
        await tester.pumpAndSettle();
        expect(
          buttonWithTag('_ctx_simplify_lines_interactive'),
          findsOneWidget,
        );
        expectAllClickable(9);
        // Without the buttons to remove and to snap.
        await tester.tap(buttonWithTag('_change_image_tool'));
        await tester.pumpAndSettle();
        expect(stateButtons, findsNWidgets(7));
        expect(stateButtonsRight(tester), right);
      });
    }

    testWidgets('never go over the project tree at 200 %', (
      WidgetTester tester,
    ) async {
      await pumpWindow(tester, scale: 2, width: 420, height: 700);

      final Rect drawing = drawingRect(tester);
      final Rect state = groupRect(tester, MPGlobalKeyWidgetType.stateButtons);

      expect(state.left, lessThan(drawing.left));
      expect(
        tester.getRect(
          find
              .ancestor(
                of: buttonWithTag('_text_mode'),
                matching: find.byWidgetPredicate(
                  (Widget widget) =>
                      (widget is ClipRect) &&
                      (widget.clipBehavior != Clip.none),
                ),
              )
              .first,
        ),
        drawing,
      );
    });

    testWidgets('keep the window of the snap targets beside its button when '
        'they move to the left', (WidgetTester tester) async {
      // Wide enough for the window not to fill the drawing.
      await pumpWindow(tester, scale: 1.5, width: 1800, height: 600);
      expect(stateButtonsRight(tester), 16 + 56 + 8);
      await tester.tap(buttonWithTag('_snap'));
      await tester.pumpAndSettle();

      expect(
        tester.getRect(find.byType(MPSnapTargetsWidget)).right,
        tester.getRect(buttonWithTag('_snap')).left - 8,
      );
    });

    for (final (double scale, double width, double height)
        in <(double, double, double)>[
          (0.5, 1200, 700),
          (1, 1200, 700),
          (1, 1200, 450),
          (1, 600, 450),
          // High enough.
          (2, 1200, 850),
          // Without the width for it, beside the project tree.
          (2, 600, 700),
          (3, 1200, 700),
        ]) {
      testWidgets('stay at the right at ${(scale * 100).round()} % in a '
          'window of ${width.round()} x ${height.round()} pixels', (
        WidgetTester tester,
      ) async {
        await pumpWindow(tester, scale: scale, width: width, height: height);
        // The status bar is too narrow at 100 % too, as before.
        tester.takeException();

        final Rect drawing = drawingRect(tester);
        final Rect state = groupRect(
          tester,
          MPGlobalKeyWidgetType.stateButtons,
        );

        expect(state.topRight, drawing.topRight + const Offset(-16, 16));
        expect(state.size, const Size(272, 104));
        expect(
          groupRect(tester, MPGlobalKeyWidgetType.drawingButtons).size,
          const Size(56, 312),
        );
      });
    }
  });

  group('an abridged message', () {
    for (final double scale in <double>[1, 2]) {
      testWidgets('is whole under the pointer, after a click and for a screen '
          'reader, at ${(scale * 100).round()} %', (WidgetTester tester) async {
        final SemanticsHandle semantics = tester.ensureSemantics();

        await pumpWindow(tester, scale: scale, width: 1200);
        controller.setStatusBarMessage(_longMessage);
        await tester.pump();

        final Finder message = find.descendant(
          of: statusBar,
          matching: find.text(_longMessage),
        );

        expect(paragraph(tester, _longMessage).didExceedMaxLines, isTrue);
        expect(find.bySemanticsLabel(RegExp(_longMessage)), findsOneWidget);
        expect(find.text(_longMessage), findsOneWidget);

        // By touch.
        await tester.tap(message);
        await tester.pumpAndSettle();
        expect(find.text(_longMessage), findsNWidgets(2));
        await tester.pump(const Duration(seconds: 11));
        await tester.pumpAndSettle();
        expect(find.text(_longMessage), findsOneWidget);

        // With the mouse.
        final TestGesture mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );

        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(message));
        await tester.pumpAndSettle();
        expect(find.text(_longMessage), findsNWidgets(2));
        await mouse.moveTo(Offset.zero);
        await tester.pumpAndSettle();
        expect(find.text(_longMessage), findsOneWidget);
        await mouse.removePointer();
        semantics.dispose();
      });

      testWidgets('${(scale > 1) ? 'takes' : 'does not take'} the focus of the '
          'keyboard at ${(scale * 100).round()} %', (
        WidgetTester tester,
      ) async {
        await pumpWindow(tester, scale: scale, width: 1200);

        bool canFocus() {
          final BuildContext context = tester.element(
            find.descendant(
              of: statusBar,
              matching: find.text(controller.statusBarMessage),
            ),
          );
          final FocusNode? node = Focus.maybeOf(context);

          // The bar is inside the nodes of the page.
          return (node != null) &&
              node.canRequestFocus &&
              !node.skipTraversal &&
              (node.context!
                      .findAncestorWidgetOfExactType<
                        TH2FileEditBottomStatusBarWidget
                      >() !=
                  null);
        }

        controller.setStatusBarMessage('A point');
        await tester.pump();
        expect(canFocus(), isFalse);
        controller.setStatusBarMessage(_longMessage);
        await tester.pump();
        expect(canFocus(), scale > 1);

        if (scale > 1) {
          FocusManager.instance.highlightStrategy =
              FocusHighlightStrategy.alwaysTraditional;
          addTearDown(
            () => FocusManager.instance.highlightStrategy =
                FocusHighlightStrategy.automatic,
          );
          Focus.of(tester.element(find.text(_longMessage))).requestFocus();
          await tester.pumpAndSettle();
          expect(find.text(_longMessage), findsNWidgets(2));

          // A click on it leaves the keys to the drawing.
          controller.th2FileFocusNode.requestFocus();
          await tester.pumpAndSettle();
          await tester.tap(find.text(_longMessage));
          await tester.pumpAndSettle();
          expect(controller.th2FileFocusNode.hasFocus, isTrue);
        }
      });
    }
  });

  testWidgets('the find field keeps its text and the focus when the size of '
      'the text changes', (WidgetTester tester) async {
    await pumpWindow(tester, scale: 1, width: 1000);
    await openFindBar(tester);
    await tester.tap(findField);
    await tester.enterText(findField, 'scrap');
    await tester.pump(const Duration(seconds: 1));

    for (final double scale in <double>[2, 1]) {
      await setView(tester, scale: scale);
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(tester.widget<TextField>(findField).controller!.text, 'scrap');
      expect(focusNodeOf(tester, findField).hasFocus, isTrue);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'scrap',
          selection: TextSelection.collapsed(offset: 5),
        ),
      );
    }
  });

  testWidgets('the zoom being typed stays when the status bar goes to two '
      'lines', (WidgetTester tester) async {
    await pumpWindow(tester, scale: 1, width: 1200);
    await tester.tap(
      find.byKey(const ValueKey<String>('mpZoomPercentageText')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(zoomField, '250');

    for (final double scale in <double>[2, 1]) {
      await setView(tester, scale: scale);
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(tester.widget<TextField>(zoomField).controller!.text, '250');
      expect(focusNodeOf(tester, zoomField).hasFocus, isTrue);
    }
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(controller.canvasScale, closeTo(2.5, 1e-12));
  });

  testWidgets('F10 opens the menu below the enlarged app bar', (
    WidgetTester tester,
  ) async {
    if (Platform.isMacOS) {
      return;
    }

    // High enough for the whole menu, which otherwise goes up.
    await pumpWindow(tester, scale: 2, width: 1200, height: 2000);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.pumpAndSettle();

    // The first item, after the padding of the menu.
    expect(
      tester
          .getRect(
            find
                .byWidgetPredicate((Widget widget) => widget is PopupMenuItem)
                .first,
          )
          .top,
      greaterThanOrEqualTo(64 + 8),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });

  testWidgets('the find bar of a help page puts its buttons below the field '
      'when a larger text leaves no room', (WidgetTester tester) async {
    final TextEditingController text = TextEditingController();
    final FocusNode focusNode = FocusNode();

    addTearDown(text.dispose);
    addTearDown(focusNode.dispose);

    final Finder field = find.byKey(const ValueKey<String>('Help|FindField'));
    final Finder close = find.byKey(
      const ValueKey<String>('Help|FindCloseButton'),
    );

    await setView(tester, scale: 1, width: 500);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MPFindBarWidget(
            keyPrefix: 'Help',
            find: MPHelpFindController(MPHelpPageText.fromMarkdown('A page')),
            textController: text,
            focusNode: focusNode,
            onTapOutside: (_) {},
            onNext: () {},
            onPrevious: () {},
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.enterText(field, 'page');
    await tester.pump();

    final double usualWidth = tester.getSize(close).width;

    expect(tester.getCenter(close).dy, tester.getCenter(field).dy);

    await setView(tester, scale: 2);
    await tester.pump();
    expect(
      tester.getTopLeft(close).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(field).dy),
    );
    expect(tester.getSize(close).width, greaterThan(usualWidth));
    expect(text.text, 'page');
    expect(focusNode.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
  });
}
