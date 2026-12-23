// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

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

@JS('window')
external _Window get _window;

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
  bool get isTextFocused => const <String>{
    'INPUT',
    'TEXTAREA',
  }.contains(_window.document.activeElement?.tagName.toUpperCase());

  /// Stops the press on a button before it takes the focus from a text. Not
  /// when the page does not have the focus: the press then gives it.
  @override
  void keepTextFocus() {
    void listener(_Event event) {
      final JSAny? target = event.target;

      if (hasFocus &&
          isTextFocused &&
          target.isA<JSObject>() &&
          ((target! as _Element).closest(_buttonSelector) != null)) {
        event.preventDefault();
      }
    }

    _window.addEventListener('mousedown', listener.toJS, true);
  }

  @override
  void takeFocus() => _window.focus();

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
