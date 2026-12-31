// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:js_interop';
import 'dart:ui';
import 'dart:ui_web' as ui_web;

import 'package:flutter/foundation.dart';
import 'package:mapiah/src/underock/mp_underock_browser.dart';
import 'package:mapiah/src/underock/mp_underock_link.dart';

extension type _Window(JSObject _) implements JSObject {
  external _Window get parent;

  external _Location get location;

  external _Document get document;

  external void focus();

  external void postMessage(JSString message, JSString targetOrigin);

  external void addEventListener(
    String type,
    JSFunction listener, [
    bool capture,
  ]);

  external void removeEventListener(String type, JSFunction listener);
}

extension type _Location(JSObject _) implements JSObject {
  external String get origin;

  external void reload();
}

extension type _Document(JSObject _) implements JSObject {
  external _Element get documentElement;

  external _Element? get activeElement;

  external bool hasFocus();
}

extension type _Element(JSObject _) implements JSObject {
  external _Style get style;

  external String get tagName;

  external bool dispatchEvent(_Event event);

  external _Element? closest(String selectors);
}

extension type _Style(JSObject _) implements JSObject {
  external void setProperty(String name, String value);
}

extension type _Event(JSObject _) implements JSObject {
  external JSAny? get target;

  external void preventDefault();

  external void stopImmediatePropagation();
}

extension type _MouseEvent(JSObject _) implements _Event {
  external num get clientX;

  external num get clientY;

  /// How many clicks in a row, 0 without a pointer.
  external int get detail;
}

extension type _PropertyDescriptor._(JSObject _) implements JSObject {
  external factory _PropertyDescriptor({num value});
}

@JS('PointerEvent')
extension type _PointerEvent._(JSObject _) implements _Event {
  external factory _PointerEvent(String type, _PointerEventInit init);

  external int get pointerId;

  external String get pointerType;

  external int get button;

  external int get buttons;

  external num get clientX;

  external num get clientY;

  external num get screenX;

  external num get screenY;

  external bool get ctrlKey;
}

extension type _PointerEventInit._(JSObject _) implements JSObject {
  external factory _PointerEventInit({
    bool bubbles,
    bool cancelable,
    bool composed,
    int pointerId,
    String pointerType,
    bool isPrimary,
    int button,
    int buttons,
    bool ctrlKey,
    num clientX,
    num clientY,
    num screenX,
    num screenY,
  });
}

extension type _BeforeUnloadEvent(JSObject _) implements _Event {
  external set returnValue(bool value);
}

extension type _KeyboardEvent(JSObject _) implements _Event {
  external String? get key;

  external bool get shiftKey;

  external bool get ctrlKey;

  external bool get altKey;

  external bool get metaKey;
}

extension type _MessageEvent(JSObject _) implements _Event {
  external JSAny? get data;

  external String get origin;

  external JSAny? get source;

  external JSArray<_MessagePort> get ports;
}

extension type _MessagePort(JSObject _) implements JSObject {
  external set onmessage(JSFunction? listener);

  external void postMessage(JSString message);

  external void close();
}

extension type _ElementPrototype(JSObject _) implements JSObject {
  external JSFunction get focus;

  external set focus(JSFunction method);
}

@JS('window')
external _Window get _window;

@JS('HTMLElement.prototype')
external _ElementPrototype get _elementPrototype;

@JS('Object.defineProperty')
external void _defineProperty(
  JSObject object,
  String name,
  _PropertyDescriptor descriptor,
);

String? _textOf(JSAny? data) =>
    data.isA<JSString>() ? (data as JSString).toDart : null;

/// The browser Mapiah runs in.
MPUnderockBrowser mpUnderockBrowser() => _MPWebBrowser();

class _MPWebPort implements MPUnderockPort {
  final _MessagePort _port;

  _MPWebPort(this._port);

  /// Setting the listener also starts the port, which keeps its messages
  /// until then.
  @override
  set onMessage(void Function(String? text) callback) {
    _port.onmessage = ((_MessageEvent event) => callback(
      _textOf(event.data),
    )).toJS;
  }

  @override
  void send(String text) => _port.postMessage(text.toJS);

  @override
  void close() {
    _port
      ..onmessage = null
      ..close();
  }
}

class _MPWebBrowser implements MPUnderockBrowser {
  /// The buttons, as Flutter describes them to the screen readers.
  static const String _buttonSelector = 'flt-semantics[role="button"]';

  /// The controls whose short clicks Flutter keeps for itself, as it marks
  /// them (`ClickDebouncer` of its web engine).
  static const String _controlSelector = '[flt-tappable]';

  static const Set<String> _textTags = <String>{'INPUT', 'TEXTAREA'};

  /// The element that a page names when none of its elements has the focus.
  static const String _bodyTag = 'BODY';

  /// A place this close to the corner of the page is the one of a screen reader
  /// for the web engine of Flutter, when both coordinates are.
  static const double _screenReaderCorner = 2;

  /// What makes a whole coordinate the one of a mouse for the web engine of
  /// Flutter: past [_screenReaderCorner], and not whole.
  static const double _mouseShift = _screenReaderCorner + 0.5;

  /// The buttons of the mouse, as in `button` of an event.
  static const int _mainButton = 0;
  static const int _rightButton = 2;

  /// The same buttons, as in `buttons` of an event.
  static const int _mainButtonPressed = 1;
  static const int _rightButtonPressed = 2;

  @override
  bool get isInFrame => !_window.parent.strictEquals(_window).toDart;

  @override
  String get origin => _window.location.origin;

  @override
  void keepAddress() => ui_web.urlStrategy = null;

  @override
  void Function() listenMessages(
    void Function(MPUnderockWindowMessage message) onMessage,
  ) {
    final JSFunction listener = ((_MessageEvent event) => onMessage(
      MPUnderockWindowMessage(
        origin: event.origin,
        isFromParent:
            isInFrame && event.source.strictEquals(_window.parent).toDart,
        text: _textOf(event.data),
        ports: event.ports.toDart.map(_MPWebPort.new).toList(),
      ),
    )).toJS;

    _window.addEventListener('message', listener);

    return () => _window.removeEventListener('message', listener);
  }

  @override
  void sendToParent(String text) =>
      _window.parent.postMessage(text.toJS, origin.toJS);

  @override
  void listenLeavingKey(bool Function({required bool isBackward}) onKey) {
    void listener(_KeyboardEvent event) {
      if ((event.key != 'F6') ||
          event.ctrlKey ||
          event.altKey ||
          event.metaKey) {
        return;
      }

      if (onKey(isBackward: event.shiftKey)) {
        event
          ..preventDefault()
          ..stopImmediatePropagation();
      }
    }

    _window.addEventListener('keydown', listener.toJS, true);
  }

  @override
  void confirmLeaving(bool Function() isNeeded) {
    void listener(_BeforeUnloadEvent event) {
      if (isNeeded()) {
        event
          ..preventDefault()
          ..returnValue = true;
      }
    }

    _window.addEventListener('beforeunload', listener.toJS);
  }

  @override
  bool get hasFocus => _window.document.hasFocus();

  @override
  bool get isTextFocused =>
      _textTags.contains(_window.document.activeElement?.tagName.toUpperCase());

  /// Whether an element of the page has the focus, and not only the page.
  bool get _isControlFocused {
    final String? tagName = _window.document.activeElement?.tagName;

    return (tagName != null) && (tagName.toUpperCase() != _bodyTag);
  }

  /// Whether the pointer of [event] is on a button while another control has the
  /// focus. Not when the page does not have the focus: the button then takes it.
  bool _isOnOtherButton(_Event event) {
    final JSAny? target = event.target;

    return hasFocus &&
        _isControlFocused &&
        target.isA<JSObject>() &&
        ((target! as _Element).closest(_buttonSelector) != null);
  }

  /// Whether the web engine of Flutter takes a click on a button for the one of a
  /// screen reader, as `_isLikelyAssistiveTechnologyActivation` of its
  /// `platform_dispatcher.dart` does: at the corner of the page, or when both
  /// coordinates are whole.
  bool _isTakenForScreenReader(_MouseEvent event) {
    final num x = event.clientX;
    final num y = event.clientY;
    final bool isAtCorner =
        (x >= 0) &&
        (y >= 0) &&
        (x <= _screenReaderCorner) &&
        (y <= _screenReaderCorner);
    final bool isWhole = (x == x.round()) && (y == y.round());

    return isAtCorner || isWhole;
  }

  /// Two of them move the focus: the browser at the press, then the web engine
  /// of Flutter at the click, when it takes the click for the one of a screen
  /// reader: see [_isTakenForScreenReader]. The browsers round the coordinates
  /// of the mouse, so it takes almost all of them for it.
  @override
  void keepFocus() {
    void onPress(_Event event) {
      if (_isOnOtherButton(event)) {
        event.preventDefault();
      }
    }

    /// A click without a press, as a screen reader may send, has no `detail`:
    /// the engine still gives the focus to its button.
    void onClick(_MouseEvent event) {
      if ((event.detail > 0) &&
          _isTakenForScreenReader(event) &&
          _isOnOtherButton(event)) {
        _defineProperty(
          event,
          'clientX',
          _PropertyDescriptor(
            value: event.clientX.floorToDouble() + _mouseShift,
          ),
        );
      }
    }

    _window
      ..addEventListener('mousedown', onPress.toJS, true)
      ..addEventListener('click', onClick.toJS, true);
  }

  /// Sends the press and its release again as those of the right button.
  @override
  void openMenuOnControlClick() {
    if (defaultTargetPlatform != TargetPlatform.macOS) {
      return;
    }

    int? pressedPointerId;
    bool isClickOver = true;

    /// The value of `buttons` in the last event of a pointer.
    int lastButtons = 0;

    void sendAgain(
      _PointerEvent event,
      String type, {
      required int button,
      required int buttons,
      bool ctrlKey = false,
    }) {
      event
        ..preventDefault()
        ..stopImmediatePropagation();
      (event.target! as _Element).dispatchEvent(
        _PointerEvent(
          type,
          _PointerEventInit(
            bubbles: true,
            cancelable: true,
            composed: true,
            pointerId: event.pointerId,
            pointerType: event.pointerType,
            isPrimary: true,
            button: button,
            buttons: buttons,
            ctrlKey: ctrlKey,
            clientX: event.clientX,
            clientY: event.clientY,
            screenX: event.screenX,
            screenY: event.screenY,
          ),
        ),
      );
    }

    void onDown(_PointerEvent event) {
      lastButtons = event.buttons;

      /// Not the right button sent again, which comes here too.
      if (event.button == _mainButton) {
        pressedPointerId = null;
        isClickOver = true;
      }

      if ((event.button == _mainButton) && event.ctrlKey) {
        pressedPointerId = event.pointerId;
        isClickOver = false;
        sendAgain(
          event,
          'pointerdown',
          button: _rightButton,
          buttons: _rightButtonPressed,
        );
      }
    }

    void onUp(_PointerEvent event) {
      lastButtons = event.buttons;

      /// Its button depends on the browser, and on the Control key still down.
      if (event.pointerId == pressedPointerId) {
        pressedPointerId = null;
        sendAgain(event, 'pointerup', button: _rightButton, buttons: 0);
      }
    }

    /// Whether [event] is the press of a click with the Control key in Firefox.
    /// Firefox tells the right button in `button`, but the main one in
    /// `buttons`: it takes it for a second button pressed over a first one, and
    /// so sends a move, never a press.
    bool isPressToldAsMove(_PointerEvent event) =>
        event.ctrlKey &&
        (event.button == _rightButton) &&
        (event.buttons == _mainButtonPressed) &&
        (lastButtons == 0);

    void onMove(_PointerEvent event) {
      final bool isPress = isPressToldAsMove(event);

      lastButtons = event.buttons;

      if (isPress) {
        /// Comes to [onDown], as the press of the other browsers.
        sendAgain(
          event,
          'pointerdown',
          button: _mainButton,
          buttons: _mainButtonPressed,
          ctrlKey: true,
        );

        /// No click follows in Firefox.
        isClickOver = true;

        return;
      }

      if (event.pointerId != pressedPointerId) {
        return;
      }

      /// A move without a button tells that the release never came. Flutter
      /// gets it, and ends the press of the right button by itself.
      if (event.buttons == 0) {
        pressedPointerId = null;
      } else {
        event.stopImmediatePropagation();
      }
    }

    void onCancel(_PointerEvent event) {
      lastButtons = 0;
      pressedPointerId = null;
    }

    /// Not all the browsers send it. Flutter would take it for the press of a
    /// screen reader.
    void onClick(_Event event) {
      if (!isClickOver) {
        isClickOver = true;
        event
          ..preventDefault()
          ..stopImmediatePropagation();
      }
    }

    _window
      ..addEventListener('click', onClick.toJS, true)
      ..addEventListener('pointerdown', onDown.toJS, true)
      ..addEventListener('pointermove', onMove.toJS, true)
      ..addEventListener('pointerup', onUp.toJS, true)
      ..addEventListener('pointercancel', onCancel.toJS, true);
  }

  @override
  void listenControlPress(void Function(Offset position) onPress) {
    void listener(_PointerEvent event) {
      final JSAny? target = event.target;

      if (target.isA<JSObject>() &&
          ((target! as _Element).closest(_controlSelector) != null)) {
        onPress(Offset(event.clientX.toDouble(), event.clientY.toDouble()));
      }
    }

    _window.addEventListener('pointerdown', listener.toJS, true);
  }

  @override
  void takeFocus() => _window.focus();

  @override
  void refuseFocus(bool Function() isRefused) {
    final JSFunction giveFocus = _elementPrototype.focus;

    void focusElement(JSObject element, [JSAny? options]) {
      if (!isRefused()) {
        giveFocus.callAsFunction(element, options);
      }
    }

    _elementPrototype.focus = focusElement.toJSCaptureThis;
  }

  @override
  void listenFocusArrival(void Function() onArrival) {
    final JSFunction listener = ((_Event _) => onArrival()).toJS;

    _window
      ..addEventListener('focus', listener)
      ..addEventListener('pointerdown', listener, true);
  }

  @override
  void listenFocusLoss(void Function() onLoss) =>
      _window.addEventListener('blur', ((_Event _) => onLoss()).toJS);

  @override
  void setTextScale(double scale) => _window.document.documentElement.style
      .setProperty('font-size', '${scale * 100}%');

  @override
  void reload() => _window.location.reload();
}
