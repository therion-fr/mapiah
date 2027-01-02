// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_focus.dart';
import 'package:material_ui/material_ui.dart';

import 'mp_underock_fake_browser.dart';
import 'th2_text_mode_test_aux.dart';

void main() {
  group('what the web engine asks for by itself:', () {
    late MPUnderockFakeBrowser browser;
    late MPUnderockFocus focus;
    late FocusNode control;

    /// The end of the veil looks for the file of the window on top.
    setUp(() {
      TH2TextModeTestAux.setUp();
      browser = MPUnderockFakeBrowser();
      control = FocusNode(debugLabel: 'control');
      addTearDown(control.dispose);
    });

    Future<void> pump(WidgetTester tester) async {
      focus = MPUnderockFocus(
        browser: browser,
        leave: ({
          required bool isBackward,
          required MPUnderockFocusCause cause,
        }) => true,
      );
      await tester.pumpWidget(
        MaterialApp(
          builder: (BuildContext context, Widget? child) =>
              focus.wrap(context, child),
          home: Scaffold(
            body: TextButton(
              focusNode: control,
              autofocus: true,
              onPressed: () {},
              child: const Text('control'),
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

    void expectRefused(String reason) {
      expect(browser.askFocusAsEngine(), isFalse, reason: reason);
      expect(browser.hasFocus, isFalse, reason: reason);
    }

    testWidgets('gets no focus at the start', (WidgetTester tester) async {
      await pump(tester);
      expectRefused('start');
      await waitHold(tester);
      expect(control.hasFocus, isFalse);
    });

    testWidgets('gets no focus once the person left', (
      WidgetTester tester,
    ) async {
      await pump(tester);
      browser.giveFocus();
      await waitHold(tester);
      expect(control.hasFocus, isTrue);
      expect(browser.askFocusAsEngine(), isTrue);

      browser.loseFocus();
      await tester.pump();
      expectRefused('left');
      await waitHold(tester);
      expect(control.hasFocus, isFalse);
    });

    testWidgets('gets no focus under the veil, nor when it leaves', (
      WidgetTester tester,
    ) async {
      await pump(tester);
      browser.giveFocus();
      await waitHold(tester);
      browser.loseFocus();
      await tester.pump();

      focus.cover('reason');
      await tester.pump();
      expectRefused('veil');

      focus.cover(null);
      await tester.pump();
      expectRefused('veil just gone');
      await waitHold(tester);
      expectRefused('after the veil');
      expect(control.hasFocus, isFalse);

      /// The person comes back: the control has the focus again.
      browser.giveFocus();
      await waitHold(tester);
      expect(control.hasFocus, isTrue);
    });

    testWidgets('gets the focus once the person presses in the page', (
      WidgetTester tester,
    ) async {
      await pump(tester);
      expectRefused('before');
      browser.pressPointer();
      expect(browser.askFocusAsEngine(), isTrue);
      expect(browser.hasFocus, isTrue);
      await waitHold(tester);
    });

    testWidgets('gets the focus once the shell asks Mapiah to take it', (
      WidgetTester tester,
    ) async {
      await pump(tester);
      expectRefused('before');
      focus.take();
      expect(browser.askFocusAsEngine(), isTrue);
      expect(browser.hasFocus, isTrue);
      await waitHold(tester);
    });

    testWidgets('gets the focus once it came to the page', (
      WidgetTester tester,
    ) async {
      await pump(tester);
      expectRefused('before');
      browser.giveFocus();
      expect(browser.askFocusAsEngine(), isTrue);
      await waitHold(tester);
      expect(control.hasFocus, isTrue);
    });

    testWidgets('always gets the focus without a frame', (
      WidgetTester tester,
    ) async {
      browser = MPUnderockFakeBrowser(isInFrame: false);
      await pump(tester);
      expect(browser.askFocusAsEngine(), isTrue);
      browser.loseFocus();
      await tester.pump();
      expect(browser.askFocusAsEngine(), isTrue);
      await waitHold(tester);
    });
  });
}
