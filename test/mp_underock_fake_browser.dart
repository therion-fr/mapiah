// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:ui';

import 'package:mapiah/src/underock/mp_underock_browser.dart';
import 'package:mapiah/src/underock/mp_underock_link.dart';

/// The port of Mapiah, whose other end the test holds as the shell.
class MPUnderockFakePort implements MPUnderockPort {
  void Function(String? text)? _onMessage;

  bool isClosed = false;

  /// The messages Mapiah sent, in order.
  final List<Map<String, Object?>> sent = <Map<String, Object?>>[];

  @override
  set onMessage(void Function(String? text) callback) => _onMessage = callback;

  @override
  void send(String text) => sent.add(jsonDecode(text) as Map<String, Object?>);

  @override
  void close() => isClosed = true;

  /// Gives Mapiah [text], `null` for a message that is not a text.
  void receiveText(String? text) => _onMessage!(text);

  void receive(Map<String, Object?> message) =>
      receiveText(jsonEncode(<String, Object?>{'jsonrpc': '2.0', ...message}));

  void notify(String method, [Object? params = const <String, Object?>{}]) =>
      receive(<String, Object?>{'method': method, 'params': params});

  void request(
    Object id,
    String method, [
    Object? params = const <String, Object?>{},
  ]) =>
      receive(<String, Object?>{'id': id, 'method': method, 'params': params});

  /// The answer of Mapiah to the request [id]: its result, or its error.
  Object? answerTo(Object? id) {
    final Map<String, Object?>? answer = sent
        .where(
          (Map<String, Object?> message) =>
              !message.containsKey('method') && (message['id'] == id),
        )
        .firstOrNull;

    return (answer == null) ? null : (answer['result'] ?? answer['error']);
  }

  /// The parameters of the messages [method] Mapiah sent, in order.
  List<Object?> paramsOf(String method) => <Object?>[
    for (final Map<String, Object?> message in sent)
      if (message['method'] == method) message['params'],
  ];
}

/// The groups of messages of a shell that knows them all.
const List<String> mpUnderockAllShellGroups = <String>[
  'open',
  'save',
  'focus',
  'session',
  'compilation',
];

/// The answer of the shell to `initialize`.
Map<String, Object?> mpUnderockWelcome({
  Object? version = 1,
  List<String> groups = mpUnderockAllShellGroups,
  Object? repository = 'demo/grotte',
  Object? draft = 'd1',
  Object? topo = 'thconfig',
  Object? textScale = 1,
  Object? isReadOnly = false,
}) => <String, Object?>{
  'protocolVersion': version,
  'server': <String, Object?>{'name': 'Underock', 'version': '0.1.0'},
  'capabilities': groups,
  'project': <String, Object?>{
    'repository': repository,
    'draft': draft,
    'topo': topo,
  },
  'readOnly': isReadOnly,
  'appearance': <String, Object?>{'textScale': textScale, 'theme': 'light'},
};

/// The browser around Mapiah, with a shell the test plays through [port].
class MPUnderockFakeBrowser implements MPUnderockBrowser {
  static const String ownOrigin = 'https://exemple.test';

  @override
  final bool isInFrame;

  /// The texts Mapiah sent to the parent window.
  final List<String> sentToParent = <String>[];

  final List<void Function(MPUnderockWindowMessage message)> listeners =
      <void Function(MPUnderockWindowMessage message)>[];

  final MPUnderockFakePort port = MPUnderockFakePort();

  final List<double> textScales = <double>[];

  int reloadCount = 0;

  @override
  bool hasFocus = false;

  @override
  bool isTextFocused = true;

  late bool Function({required bool isBackward}) pressLeavingKey;

  bool Function() _isConfirmationNeeded = () => false;

  bool Function() _isFocusRefused = () => false;

  void Function()? _onFocusArrival;

  void Function()? _onFocusLoss;

  MPUnderockFakeBrowser({this.isInFrame = true});

  bool get asksBeforeLeaving => _isConfirmationNeeded();

  @override
  String get origin => ownOrigin;

  @override
  void keepAddress() {}

  @override
  void keepTextFocus() {}

  @override
  void openMenuOnControlClick(bool Function(Offset position) opensMenuAt) {}

  @override
  void listenControlPress(void Function(Offset position) onPress) {}

  @override
  void Function() listenMessages(
    void Function(MPUnderockWindowMessage message) onMessage,
  ) {
    listeners.add(onMessage);

    return () => listeners.remove(onMessage);
  }

  @override
  void sendToParent(String text) => sentToParent.add(text);

  @override
  void listenLeavingKey(bool Function({required bool isBackward}) onKey) =>
      pressLeavingKey = onKey;

  @override
  void confirmLeaving(bool Function() isNeeded) =>
      _isConfirmationNeeded = isNeeded;

  @override
  void takeFocus() {
    if (!hasFocus) {
      giveFocus();
    }
  }

  @override
  void refuseFocus(bool Function() isRefused) => _isFocusRefused = isRefused;

  /// The web engine asks for the focus of an element of the page. Returns
  /// whether the browser gives it.
  bool askFocusAsEngine() {
    if (_isFocusRefused()) {
      return false;
    }

    takeFocus();

    return true;
  }

  /// The person presses a button of the pointer in the page: Mapiah knows it
  /// before the page has the focus.
  void pressPointer() => _onFocusArrival?.call();

  @override
  void listenFocusArrival(void Function() onArrival) =>
      _onFocusArrival = onArrival;

  @override
  void listenFocusLoss(void Function() onLoss) => _onFocusLoss = onLoss;

  /// The person, or the shell, takes the focus out of the page.
  void loseFocus() {
    hasFocus = false;
    _onFocusLoss?.call();
  }

  /// The person, or the shell, gives the focus to the page.
  void giveFocus() {
    hasFocus = true;
    _onFocusArrival?.call();
  }

  @override
  void setTextScale(double scale) => textScales.add(scale);

  @override
  void reload() => reloadCount++;

  /// Delivers a message to the window of Mapiah.
  void deliver({
    String origin = ownOrigin,
    bool isFromParent = true,
    String? text = 'mapiah/port',
    List<MPUnderockPort>? ports,
  }) {
    for (final void Function(MPUnderockWindowMessage message) listener
        in listeners.toList()) {
      listener(
        MPUnderockWindowMessage(
          origin: origin,
          isFromParent: isFromParent,
          text: text,
          ports: ports ?? <MPUnderockPort>[port],
        ),
      );
    }
  }

  /// Plays the shell until the link is open: gives the port, then answers
  /// [welcome] to `initialize`.
  Future<void> openLink([Map<String, Object?>? welcome]) async {
    deliver();
    await Future<void>.delayed(Duration.zero);
    port.receive(<String, Object?>{
      'id': port.sent.single['id'],
      'result': welcome ?? mpUnderockWelcome(),
    });
    await Future<void>.delayed(Duration.zero);
  }
}
