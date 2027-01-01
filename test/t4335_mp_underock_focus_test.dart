// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/main.dart';
import 'package:mapiah/src/pages/th2_file_tabs_page.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_focus.dart';
import 'package:material_ui/material_ui.dart';

import 'mp_underock_fake_browser.dart';
import 'th2_text_mode_test_aux.dart';

/// A page with two controls, as a route on the web: Tab leaves it at its
/// edges.
class _Page extends StatelessWidget {
  final FocusNode first;
  final FocusNode last;

  const _Page({required this.first, required this.last});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: <Widget>[
        TextButton(
          focusNode: first,
          autofocus: true,
          onPressed: () {},
          child: const Text('first'),
        ),
        TextButton(
          focusNode: last,
          onPressed: () {},
          child: const Text('last'),
        ),
      ],
    ),
  );
}

void main() {
  group('the focus in the frame:', () {
    late MPUnderockFakeBrowser browser;
    late MPUnderockFocus focus;
    late FocusNode first;
    late FocusNode last;
    late List<String> leaves;
    late bool isShellThere;

    setUp(() async {
      /// F6 asks for the window, whose first use starts what takes time.
      await TH2TextModeTestAux.setUp();
      browser = MPUnderockFakeBrowser();
      first = FocusNode(debugLabel: 'first');
      last = FocusNode(debugLabel: 'last');
      leaves = <String>[];
      isShellThere = true;
      addTearDown(() {
        first.dispose();
        last.dispose();
      });
    });

    Future<void> pump(WidgetTester tester) async {
      focus = MPUnderockFocus(
        browser: browser,
        leave:
            ({required bool isBackward, required MPUnderockFocusCause cause}) {
              if (isShellThere) {
                leaves.add(
                  '${isBackward ? 'backward' : 'forward'} ${cause.name}',
                );
              }

              return isShellThere;
            },
      );
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xff000000),
          localizationsDelegates: const <LocalizationsDelegate<Object>>[
            DefaultMaterialLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          builder: (BuildContext context, Widget? _) => focus.wrap(
            context,
            FocusScope(
              child: Navigator(
                routeTraversalEdgeBehavior:
                    TraversalEdgeBehavior.leaveFlutterView,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => _Page(first: first, last: last),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// Waits until the focus is checked for the last time.
    Future<void> waitHold(WidgetTester tester) async {
      for (int i = 0; i <= mpUnderockFocusGoodChecks; i++) {
        await tester.pump(mpUnderockFocusHoldTime);
      }
    }

    Future<void> press(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool isShifted = false,
    }) async {
      if (isShifted) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      }

      await tester.sendKeyEvent(key);

      if (isShifted) {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      }

      await tester.pump();
    }

    testWidgets('nothing takes it before the person or the shell gives it', (
      WidgetTester tester,
    ) async {
      await pump(tester);
      last.requestFocus();
      await tester.pump();
      expect(first.hasFocus || last.hasFocus, isFalse);

      browser.giveFocus();
      await waitHold(tester);
      expect(first.hasFocus, isTrue);
    });

    testWidgets('without a frame, the app has it at once', (
      WidgetTester tester,
    ) async {
      browser = MPUnderockFakeBrowser(isInFrame: false);
      await pump(tester);
      expect(first.hasFocus, isTrue);
    });

    testWidgets('the shell names the control', (WidgetTester tester) async {
      await pump(tester);

      /// The person already left: nothing moves.
      focus.enter(MPUnderockFocusTarget.first);
      await tester.pump();
      expect(first.hasFocus, isFalse);

      browser.giveFocus();
      focus.enter(MPUnderockFocusTarget.last);
      await tester.pump();
      expect(last.hasFocus, isTrue);
      await waitHold(tester);

      focus.enter(MPUnderockFocusTarget.first);
      await waitHold(tester);
      expect(first.hasFocus, isTrue);

      last.requestFocus();
      await tester.pump();

      /// The browser takes the focus away from the page, then gives it back.
      FocusManager.instance.rootScope.requestScopeFocus();
      await tester.pump();
      expect(last.hasFocus, isFalse);
      focus.enter(MPUnderockFocusTarget.previous);
      await waitHold(tester);
      expect(last.hasFocus, isTrue);
    });

    testWidgets('the control keeps it when the browser moves it at once', (
      WidgetTester tester,
    ) async {
      await pump(tester);
      browser.giveFocus();
      focus.enter(MPUnderockFocusTarget.last);
      await tester.pump();
      first.requestFocus();
      await tester.pump();
      expect(last.hasFocus, isTrue);
      await waitHold(tester);
      first.requestFocus();
      await tester.pump();
      expect(first.hasFocus, isTrue);

      /// A key of the person counts at once.
      focus.enter(MPUnderockFocusTarget.first);
      await tester.pump();
      await press(tester, LogicalKeyboardKey.tab);
      expect(last.hasFocus, isTrue);
      await waitHold(tester);
      expect(last.hasFocus, isTrue);
    });

    testWidgets('a text asks for the keys again, however slow the frames', (
      WidgetTester tester,
    ) async {
      const Duration slowFrame = Duration(milliseconds: 130);
      final FocusNode text = FocusNode(debugLabel: 'text');
      bool isFocused = false;
      int gains = 0;

      expect(slowFrame, greaterThan(mpUnderockFocusHoldTime));
      addTearDown(text.dispose);
      await pump(tester);
      browser.giveFocus();
      showDialog<void>(
        context: first.context!,
        useRootNavigator: false,
        builder: (_) => Dialog(child: TextField(focusNode: text)),
      ).ignore();
      await tester.pumpAndSettle();
      text.addListener(() {
        if (text.hasPrimaryFocus && !isFocused) {
          gains++;
        }

        isFocused = text.hasPrimaryFocus;
      });

      /// Flutter has the focus on the text, and the browser elsewhere.
      browser.isTextFocused = false;
      focus.enter(MPUnderockFocusTarget.first);

      /// One frame to check, one to ask again.
      for (int i = 0; i < 2; i++) {
        await tester.pump(slowFrame);
      }

      expect(gains, 2);

      browser.isTextFocused = true;

      for (int i = 0; i < mpUnderockFocusMaxChecks; i++) {
        await tester.pump(slowFrame);
      }

      expect(gains, 2);
      expect(text.hasPrimaryFocus, isTrue);
    });

    testWidgets('Tab leaves at each edge, and only there', (
      WidgetTester tester,
    ) async {
      await pump(tester);
      browser.giveFocus();
      focus.enter(MPUnderockFocusTarget.first);
      await waitHold(tester);
      await press(tester, LogicalKeyboardKey.tab);
      expect(last.hasFocus, isTrue);
      expect(leaves, isEmpty);
      await press(tester, LogicalKeyboardKey.tab);
      expect(leaves, <String>['forward edge']);

      focus.enter(MPUnderockFocusTarget.first);
      await waitHold(tester);
      await press(tester, LogicalKeyboardKey.tab, isShifted: true);
      expect(leaves, <String>['forward edge', 'backward edge']);
    });

    testWidgets('F6 leaves, or stays a key of the browser', (
      WidgetTester tester,
    ) async {
      await pump(tester);
      expect(browser.pressLeavingKey(isBackward: false), isTrue);
      expect(browser.pressLeavingKey(isBackward: true), isTrue);
      expect(leaves, <String>['forward key', 'backward key']);
      isShellThere = false;
      expect(browser.pressLeavingKey(isBackward: false), isFalse);
    });

    testWidgets('the last control has it again when the person comes back', (
      WidgetTester tester,
    ) async {
      await pump(tester);
      browser.giveFocus();
      focus.enter(MPUnderockFocusTarget.last);
      await waitHold(tester);
      browser.loseFocus();
      await tester.pump();
      expect(last.hasFocus, isFalse);
      browser.giveFocus();
      await waitHold(tester);
      expect(last.hasFocus, isTrue);
    });

    testWidgets('a dialog on top has the first and the last control', (
      WidgetTester tester,
    ) async {
      final FocusNode inDialog = FocusNode(debugLabel: 'in the dialog');

      addTearDown(inDialog.dispose);
      await pump(tester);
      browser.giveFocus();
      focus.enter(MPUnderockFocusTarget.last);
      await waitHold(tester);
      showDialog<void>(
        context: first.context!,
        useRootNavigator: false,
        builder: (_) => Center(
          child: TextButton(
            focusNode: inDialog,
            onPressed: () {},
            child: const Text('close'),
          ),
        ),
      ).ignore();
      await tester.pumpAndSettle();

      for (final MPUnderockFocusTarget target in MPUnderockFocusTarget.values) {
        focus.enter(target);
        await waitHold(tester);
        expect(inDialog.hasFocus, isTrue, reason: target.name);
      }

      Navigator.of(inDialog.context!).pop();
      await tester.pumpAndSettle();
      focus.enter(MPUnderockFocusTarget.last);
      await waitHold(tester);
      expect(last.hasFocus, isTrue);
    });

    testWidgets('a file the shell opens takes it only on demand', (
      WidgetTester tester,
    ) async {
      await pump(tester);
      browser.giveFocus();
      focus.enter(MPUnderockFocusTarget.first);
      await waitHold(tester);

      /// The person goes back to the shell, which opens a file.
      browser.loseFocus();
      await tester.pump();
      last.requestFocus();
      await tester.pump();
      expect(last.hasFocus, isFalse);

      focus.take();
      last.requestFocus();
      await waitHold(tester);
      expect(browser.hasFocus, isTrue);
      expect(last.hasFocus, isTrue);
    });
  });

  group('the widget of an entry point:', () {
    setUp(TH2TextModeTestAux.setUp);

    testWidgets('is around the whole app, its dialogs included', (
      WidgetTester tester,
    ) async {
      const Key key = Key('around');

      await tester.pumpWidget(
        MapiahApp(
          appBuilder: (BuildContext context, Widget? child) =>
              KeyedSubtree(key: key, child: child!),
        ),
      );
      await tester.pumpAndSettle();

      final Finder page = find.byType(TH2FileTabsPage);

      expect(
        find.descendant(of: find.byKey(key), matching: page),
        findsOneWidget,
      );
      showDialog<void>(
        context: tester.element(page),
        builder: (BuildContext context) => const Text('dialog'),
      ).ignore();
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byKey(key), matching: find.text('dialog')),
        findsOneWidget,
      );
    });

    testWidgets('is not needed', (WidgetTester tester) async {
      await tester.pumpWidget(const MapiahApp());
      await tester.pumpAndSettle();
      expect(find.byType(TH2FileTabsPage), findsOneWidget);
    });
  });
}
