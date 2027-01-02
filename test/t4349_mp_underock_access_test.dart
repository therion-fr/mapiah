// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/mp_autosave_controller.dart';
import 'package:mapiah/src/controllers/mp_unsaved_changes_guard.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/underock/mp_underock_autosave.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_focus.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:mapiah/src/underock/mp_underock_veil.dart';
import 'package:material_ui/material_ui.dart';

import 'mp_underock_fake_browser.dart';
import 'mp_underock_fake_timers.dart';
import 'mp_underock_host_test_aux.dart';
import 'th2_text_mode_test_aux.dart';
import 'th_test_aux.dart';

class _FakePointers implements MPPointerActivity {
  @override
  bool isPointerDown = false;

  @override
  void Function()? onPointersReleased;

  void release() {
    isPointerDown = false;
    onPointersReleased?.call();
  }

  @override
  void dispose() {}
}

const String _reason = 'Une mise à jour du brouillon est en cours.';
const String _newText = 'survey a # new\n  input plan.th2\nendsurvey\n';

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  group('the files in read-only:', () {
    late MPUnderockHostTestAux aux;
    late MPUnderockFakeTimers timers;

    Future<void> start({Object? isReadOnly = false}) async {
      aux = MPUnderockHostTestAux();
      await aux.start(welcome: mpUnderockWelcome(isReadOnly: isReadOnly));
      aux.host.followProject();
      timers = MPUnderockFakeTimers();
      MPUnderockAutosave(
        saver: aux.draft.draftSaver,
        startTimer: timers.start,
        pointerActivity: _FakePointers(),
      );
      addTearDown(aux.dispose);
      await pumpEventQueue();
      aux.server.requests.clear();
    }

    Future<void> setReadOnly(Object? isReadOnly, {Object? reason}) async {
      aux.port.notify('access/changed', <String, Object?>{
        'readOnly': isReadOnly,
        'reason': ?reason,
      });
      await pumpEventQueue();
    }

    Future<void> settle() async {
      for (int i = 0; i < 5; i++) {
        await pumpEventQueue();
      }
    }

    test('nothing is saved by itself, but on demand it is', () async {
      await start();

      final THTextEditorController text = await aux.openText('a.th');

      text.setContent(_newText);
      expect(timers.active, isNotEmpty);
      await setReadOnly(true, reason: _reason);
      expect(aux.draft.draftSaver.isReadOnly, isTrue);
      expect(timers.active, isEmpty);

      text.setContent('$_newText# more\n');
      TestWidgetsFlutterBinding.instance
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await settle();
      TestWidgetsFlutterBinding.instance
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(timers.active, isEmpty);
      expect(aux.server.requests, isEmpty);
      expect(
        await MPLocator().mpUnsavedChangesGuard.prompt!(
          MPUnsavedFile(filename: aux.fileSystem.pathOf('a.th'), isTH2: false),
          offerSaveAll: false,
        ),
        MPUnsavedChangesDecision.cancel,
      );
      expect(aux.server.requests, isEmpty);

      aux.port.request(7, 'document/flush');
      await settle();
      expect(aux.port.answerTo(7), <String, Object?>{'unsaved': <String>[]});
      expect(aux.server.textOf('a.th'), '$_newText# more\n');
    });

    test('what waits is saved by itself at the end', () async {
      await start();
      await setReadOnly(true);
      (await aux.openText('a.th')).setContent(_newText);
      expect(timers.active, isEmpty);
      await setReadOnly(false);
      expect(timers.active, hasLength(2));
      timers.active
          .firstWhere(
            (MPUnderockFakeTimer timer) =>
                timer.delay == mpUnderockAutosavePause,
          )
          .fire();
      await settle();
      expect(aux.server.textOf('a.th'), _newText);
    });

    test('the shell can open the link in read-only', () async {
      await start(isReadOnly: true);
      expect(aux.draft.draftSaver.isReadOnly, isTrue);
      await setReadOnly(false);
      expect(aux.draft.draftSaver.isReadOnly, isFalse);
    });

    test('a message that is not valid changes nothing', () async {
      await start();
      await setReadOnly('yes');
      await setReadOnly(null);
      await setReadOnly(true, reason: 3);
      expect(aux.draft.draftSaver.isReadOnly, isFalse);
    });

    test('the texts are asked for once a gesture is over', () async {
      await start();

      final THTextEditorController text = await aux.openText('a.th');

      GestureBinding.instance.pointerRouter.route(
        const PointerDownEvent(pointer: 1),
      );
      await setReadOnly(true);
      aux.port.request(7, 'document/flush');
      await settle();
      expect(aux.port.answerTo(7), isNull);

      /// The change the gesture makes at its end.
      text.setContent(_newText);
      GestureBinding.instance.pointerRouter.route(
        const PointerUpEvent(pointer: 1),
      );
      await settle();
      expect(aux.port.answerTo(7), <String, Object?>{'unsaved': <String>[]});
      expect(aux.server.textOf('a.th'), _newText);
    });

    test('the end of a gesture is waited for, within a limit', () async {
      final _FakePointers pointers = _FakePointers();
      final MPUnderockFakeTimers gestureTimers = MPUnderockFakeTimers();
      final MPUnderockGestureEnd end = MPUnderockGestureEnd(
        pointers: pointers,
        startTimer: gestureTimers.start,
      );
      int count = 0;

      Future<void> wait() => end.wait().then((_) => count++);

      wait().ignore();
      await pumpEventQueue();
      expect(count, 1);

      pointers.isPointerDown = true;
      wait().ignore();
      await pumpEventQueue();
      expect(count, 1);
      pointers.release();
      await pumpEventQueue();
      expect(count, 2);
      expect(gestureTimers.active, isEmpty);

      pointers.isPointerDown = true;
      wait().ignore();
      gestureTimers.active.single.fire();
      await pumpEventQueue();
      expect(count, 3);
    });
  });

  group('the veil:', () {
    late MPUnderockFakeBrowser browser;
    late MPUnderockFocus focus;
    late FocusNode button;
    late TextEditingController field;
    late List<bool> leaves;
    late int clicks;

    setUp(() async {
      await TH2TextModeTestAux.setUp();
      browser = MPUnderockFakeBrowser();
      button = FocusNode(debugLabel: 'button');
      field = TextEditingController();
      leaves = <bool>[];
      clicks = 0;
      addTearDown(() {
        button.dispose();
        field.dispose();
      });
    });

    Future<void> pump(WidgetTester tester, {double textScale = 1}) async {
      focus = MPUnderockFocus(
        browser: browser,
        leave:
            ({required bool isBackward, required MPUnderockFocusCause cause}) {
              leaves.add(isBackward);

              return true;
            },
      );
      await tester.pumpWidget(
        MaterialApp(
          builder: (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: Builder(
              builder: (BuildContext context) => focus.wrap(context, child),
            ),
          ),
          home: Scaffold(
            body: Column(
              children: <Widget>[
                TextButton(
                  focusNode: button,
                  onPressed: () => clicks++,
                  child: const Text('delete'),
                ),
                TextField(controller: field),
              ],
            ),
          ),
        ),
      );
      browser.giveFocus();
      await tester.pumpAndSettle(mpUnderockFocusHoldTime * 2);
    }

    bool isVeilFocused() =>
        FocusManager.instance.primaryFocus?.debugLabel == 'Veil of Mapiah';

    testWidgets('no click and no key reach what is below', (
      WidgetTester tester,
    ) async {
      await pump(tester);
      await tester.enterText(find.byType(TextField), 'abc');
      button.requestFocus();
      await tester.pump();
      focus.cover(_reason);
      await tester.pumpAndSettle();
      expect(find.text(_reason), findsOne);
      expect(isVeilFocused(), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.tap(find.text('delete'), warnIfMissed: false);
      await tester.tap(find.byType(TextField), warnIfMissed: false);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(clicks, 0);
      expect(isVeilFocused(), isTrue);

      focus.cover(null);
      await tester.pump();
      await tester.pumpAndSettle(mpUnderockFocusHoldTime * 2);
      expect(find.byType(MPUnderockVeil), findsOne);
      expect(find.text(_reason), findsNothing);
      expect(button.hasFocus, isTrue);
      expect(field.text, 'abc');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(clicks, 1);
    });

    /// The field of the text, with the focus, below a veil that came.
    Future<EditableTextState> coverField(WidgetTester tester) async {
      await pump(tester);
      await tester.showKeyboard(find.byType(TextField));
      await tester.pump();
      focus.cover(_reason);
      await tester.pumpAndSettle();
      expect(isVeilFocused(), isTrue);

      return tester.state<EditableTextState>(find.byType(EditableText));
    }

    /// How many times the browser was asked to give the keys to a field.
    int askCount(WidgetTester tester) => tester.testTextInput.log
        .where((MethodCall call) => call.method == 'TextInput.setClient')
        .length;

    testWidgets('a text gets the focus again after a frame that comes late', (
      WidgetTester tester,
    ) async {
      final EditableTextState text = await coverField(tester);

      focus.cover(null);

      /// The computer is slow: no frame meanwhile.
      await tester.binding.delayed(mpUnderockFocusHoldTime * 5);
      await tester.pump();

      /// The browser drops the element of the veil, and Flutter gives the focus
      /// to any control.
      button.requestFocus();
      await tester.pump();
      await tester.pumpAndSettle(mpUnderockFocusHoldTime);
      expect(text.widget.focusNode.hasFocus, isTrue);
    });

    testWidgets('a text asks for the keys again when the browser moved them', (
      WidgetTester tester,
    ) async {
      final EditableTextState text = await coverField(tester);

      focus.cover(null);
      await tester.pump();
      await tester.pump(mpUnderockFocusHoldTime);
      await tester.pump();
      expect(text.widget.focusNode.hasFocus, isTrue);

      final int count = askCount(tester);

      browser.isTextFocused = false;
      await tester.pump(mpUnderockFocusHoldTime);
      await tester.pump();
      await tester.pump();
      expect(text.widget.focusNode.hasFocus, isTrue);
      expect(askCount(tester), count + 1);

      browser.isTextFocused = true;
      await tester.pumpAndSettle(mpUnderockFocusHoldTime);
      expect(text.widget.focusNode.hasFocus, isTrue);
      expect(askCount(tester), count + 1);

      /// It keeps the focus no more.
      button.requestFocus();
      await tester.pump();
      expect(button.hasFocus, isTrue);
    });

    testWidgets('a control the person clicks takes the focus at once', (
      WidgetTester tester,
    ) async {
      final EditableTextState text = await coverField(tester);

      focus.cover(null);
      await tester.pump();
      await tester.pump(mpUnderockFocusHoldTime);
      expect(text.widget.focusNode.hasFocus, isTrue);
      await tester.tap(find.text('delete'));
      button.requestFocus();
      await tester.pumpAndSettle(mpUnderockFocusHoldTime);
      expect(button.hasFocus, isTrue);
      expect(clicks, 1);
    });

    testWidgets('Tab and F6 leave the frame, and the shell comes back', (
      WidgetTester tester,
    ) async {
      await pump(tester);
      focus.cover(_reason);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      browser.pressLeavingKey(isBackward: false);
      expect(leaves, <bool>[false, true, false]);

      browser.loseFocus();
      await tester.pump();
      expect(isVeilFocused(), isFalse);
      browser.giveFocus();

      for (final MPUnderockFocusTarget target in MPUnderockFocusTarget.values) {
        focus.enter(target);
        await tester.pump(mpUnderockFocusHoldTime * 2);
        expect(isVeilFocused(), isTrue, reason: target.name);
      }
    });

    testWidgets('it never takes the focus from the shell', (
      WidgetTester tester,
    ) async {
      await pump(tester);
      button.requestFocus();
      await tester.pump();
      browser.loseFocus();
      await tester.pump();
      focus.cover(_reason);
      await tester.pumpAndSettle();
      expect(browser.hasFocus, isFalse);
      expect(isVeilFocused(), isFalse);
      focus.cover(null);
      await tester.pump();
      await tester.pumpAndSettle(mpUnderockFocusHoldTime * 2);
      expect(button.hasFocus, isFalse);
      browser.giveFocus();
      await tester.pumpAndSettle(mpUnderockFocusHoldTime * 2);
      expect(button.hasFocus, isTrue);
    });

    testWidgets('screen readers only get the reason', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle semantics = tester.ensureSemantics();

      await pump(tester);
      expect(find.semantics.byLabel('delete'), findsOne);
      focus.cover(_reason);
      await tester.pumpAndSettle();
      expect(find.semantics.byLabel('delete'), findsNothing);

      final SemanticsNode node = tester.semantics.find(
        find.bySemanticsLabel('${MPUnderockMessages.readOnlyTitle}. $_reason'),
      );

      expect(node.flagsCollection.isLiveRegion, isTrue);
      semantics.dispose();
    });

    testWidgets('a long reason can be read in a text twice as big', (
      WidgetTester tester,
    ) async {
      tester.view
        ..physicalSize = const Size(360, 480)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(tester, textScale: 2);
      focus.cover(List<String>.filled(6, _reason).join(' '));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final ScrollableState scrollable = tester.state(
        find
            .descendant(
              of: find.byType(MPUnderockVeil),
              matching: find.byType(Scrollable),
            )
            .last,
      );

      expect(scrollable.position.maxScrollExtent, greaterThan(0));
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();
      expect(scrollable.position.pixels, greaterThan(0));
    });
  });
}
