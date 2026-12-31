// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:ui';

import 'package:mapiah/src/underock/mp_underock_link.dart';

export 'package:mapiah/src/underock/mp_underock_browser_stub.dart'
    if (dart.library.js_interop) 'package:mapiah/src/underock/mp_underock_browser_web.dart';

/// A message the window of Mapiah received.
class MPUnderockWindowMessage {
  /// The origin of its sender.
  final String origin;

  /// Whether the parent window sent it.
  final bool isFromParent;

  /// Its content, `null` when it is not a text.
  final String? text;

  /// The ports it carries.
  final List<MPUnderockPort> ports;

  const MPUnderockWindowMessage({
    required this.origin,
    required this.isFromParent,
    required this.text,
    required this.ports,
  });
}

/// What Mapiah uses of the browser to live in the frame of the shell.
abstract interface class MPUnderockBrowser {
  /// Whether Mapiah is in a frame of another page.
  bool get isInFrame;

  /// The origin of the page of Mapiah.
  String get origin;

  /// Leaves the address and the history of the browser to the shell
  /// (T-PMW-03). To call once, before Flutter starts.
  void keepAddress();

  /// Calls [onMessage] with each message of the window, until the function
  /// it returns is called.
  void Function() listenMessages(
    void Function(MPUnderockWindowMessage message) onMessage,
  );

  /// Sends [text] to the parent window, if it is of the origin of the page.
  void sendToParent(String text);

  /// Calls [onKey] when F6 is pressed anywhere in the page, even before
  /// Flutter starts. When it returns true, the browser does nothing with it.
  /// Flutter listens first, and gets the key in any case.
  void listenLeavingKey(bool Function({required bool isBackward}) onKey);

  /// Asks the person before the page closes or loads again when
  /// [isNeeded] says so at that time.
  void confirmLeaving(bool Function() isNeeded);

  /// Whether the page has the focus of the keyboard.
  bool get hasFocus;

  /// Whether a text field of the page has it: without one, what the person
  /// types goes to no text.
  bool get isTextFocused;

  /// Leaves the focus of the keyboard in the text, the drawing or the other
  /// control that has it when the person presses a button with a pointer, as
  /// Flutter does out of a browser. The button would take it otherwise: the
  /// drawing would no longer get its keys. Firefox would not always give it
  /// back to a text: after _Paste_ in the menu of a text, the text and the keys
  /// were lost. The keys still give the focus to a button.
  void keepFocus();

  /// On a Mac, makes a click with the Control key a right click, as everywhere
  /// else on this system. `MPMacControlPress` does it too, but each browser
  /// tells such a click in its own way, and Flutter gets no press at all from
  /// Firefox.
  void openMenuOnControlClick();

  /// Calls [onPress] with the position of each press on a control, before
  /// Flutter gets it. Flutter may keep such a press for itself: see
  /// `MPUnderockPress`.
  void listenControlPress(void Function(Offset position) onPress);

  /// Gives the page the focus of the keyboard.
  void takeFocus();

  /// Ignores what asks for the focus of an element of the page from its code
  /// while [isRefused] says so at that time. The web engine of Flutter does it
  /// by itself, and in a frame this takes the focus from the page around it.
  /// The person and that page still give the focus. To call once.
  void refuseFocus(bool Function() isRefused);

  /// Calls [onArrival] when the focus comes to the page, or when the person
  /// is about to give it with a pointer.
  void listenFocusArrival(void Function() onArrival);

  /// Calls [onLoss] when the focus leaves the page.
  void listenFocusLoss(void Function() onLoss);

  /// Multiplies the text size set in the browser by [scale].
  void setTextScale(double scale);

  /// Loads the page again.
  void reload();
}

/// Opens the port with the shell (T-PMW-05).
class MPUnderockOpening {
  static const String helloText = 'mapiah/hello';
  static const String portText = 'mapiah/port';

  MPUnderockOpening._();

  /// Tells the parent window that Mapiah is there, and waits for the port it
  /// sends. Only one port is accepted.
  static Future<MPUnderockPort> open(MPUnderockBrowser browser) {
    final Completer<MPUnderockPort> port = Completer<MPUnderockPort>();
    late final void Function() stopListening;

    stopListening = browser.listenMessages((MPUnderockWindowMessage message) {
      if (port.isCompleted ||
          (message.origin != browser.origin) ||
          !message.isFromParent ||
          (message.text != portText) ||
          (message.ports.length != 1)) {
        return;
      }

      port.complete(message.ports.single);
      stopListening();
    });
    browser.sendToParent(helloText);

    return port.future;
  }
}
