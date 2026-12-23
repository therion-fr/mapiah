// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';

import 'package:mapiah/src/underock/mp_underock_constants.dart';

/// The end of the link on the side of Mapiah: it sends and receives texts.
abstract interface class MPUnderockPort {
  /// Called with each message, `null` for one that is not a text. The
  /// messages received before it is set are kept until then.
  set onMessage(void Function(String? text) callback);

  void send(String text);

  void close();
}

/// When a message of the shell is treated.
enum MPUnderockLane {
  /// Once the project is read, after the end of the messages of this lane
  /// that came before.
  ordered,

  /// Once the project is read, whatever the other messages do.
  afterReading,

  /// At once.
  immediate,
}

/// The parameters of a message are not valid.
class MPUnderockInvalidParams implements Exception {
  final String reason;

  const MPUnderockInvalidParams(this.reason);

  @override
  String toString() => 'MPUnderockInvalidParams: $reason';
}

/// The shell did not open the link: it refused `initialize`, answered
/// something else than the protocol says or closed the port.
class MPUnderockLinkException implements Exception {
  final String reason;

  const MPUnderockLinkException(this.reason);

  @override
  String toString() => 'MPUnderockLinkException: $reason';
}

/// What Mapiah does with a message of the shell. A handler throws
/// [MPUnderockInvalidParams] for parameters it can't use.
sealed class MPUnderockMethod {
  final MPUnderockLane lane;

  const MPUnderockMethod(this.lane);
}

/// A message without an answer.
class MPUnderockNotification extends MPUnderockMethod {
  final FutureOr<void> Function(Map<String, Object?> params) handle;

  const MPUnderockNotification(super.lane, this.handle);
}

/// A message with an answer.
class MPUnderockRequest extends MPUnderockMethod {
  final Future<Map<String, Object?>> Function(Map<String, Object?> params)
  handle;

  /// How long the shell can wait for the answer since the request came, and
  /// the answer it then gets: what [handle] gives later is lost.
  final Duration? timeout;
  final Map<String, Object?> Function()? onTimeout;

  const MPUnderockRequest(
    super.lane,
    this.handle, {
    this.timeout,
    this.onTimeout,
  }) : assert((timeout == null) == (onTimeout == null));
}

/// JSON-RPC 2.0 between Mapiah and the shell of Underock, over an
/// [MPUnderockPort]. The protocol is specified by Underock, in
/// `docs/specs/spec-protocole-mapiah.md`: the comments of this folder name
/// its requirements, as T-PMW-06.
class MPUnderockLink {
  /// The version of the protocol Mapiah knows.
  static const int protocolVersion = 1;

  static const int _notJSONCode = -32700;
  static const int _unknownMethodCode = -32601;
  static const int _invalidParamsCode = -32602;
  static const int _internalErrorCode = -32603;

  static const int _initializeId = 1;

  final MPUnderockPort _port;

  final Map<String, MPUnderockMethod> _methods;

  /// Called with an error of a handler, which must not happen.
  final void Function(Object error, StackTrace stackTrace) _onError;

  /// Completes when the project is read.
  final Completer<void> _reading = Completer<void>();

  /// Completes when the messages of [MPUnderockLane.ordered] received so far
  /// are treated.
  late Future<void> _lastOrdered = _reading.future;

  Completer<Map<String, Object?>>? _initializing;

  /// The groups of messages the shell reads.
  Set<String> _groups = const <String>{};

  bool _isClosed = false;

  /// [methods] are the messages of the shell Mapiah treats, by name.
  MPUnderockLink({
    required MPUnderockPort port,
    required Map<String, MPUnderockMethod> methods,
    required void Function(Object error, StackTrace stackTrace) onError,
  }) : _port = port,
       _methods = methods,
       _onError = onError {
    port.onMessage = _receive;
  }

  /// Whether the shell reads the messages of [group].
  bool reads(String group) => !_isClosed && _groups.contains(group);

  /// Sends `initialize`, once, and gives the answer. It closes the link and
  /// throws an [MPUnderockLinkException] when it can't be used.
  Future<Map<String, Object?>> initialize({
    required String clientVersion,
    required List<String> capabilities,
  }) async {
    final Completer<Map<String, Object?>> answer =
        Completer<Map<String, Object?>>();

    _initializing = answer;
    _send(<String, Object?>{
      'id': _initializeId,
      'method': 'initialize',
      'params': <String, Object?>{
        'protocolVersion': protocolVersion,
        'client': <String, Object?>{'name': 'Mapiah', 'version': clientVersion},
        'capabilities': capabilities,
      },
    });

    return answer.future;
  }

  /// Sends a message without an answer, if the shell reads its [group].
  /// Returns whether it was sent.
  bool notify(String group, String method, Map<String, Object?> params) {
    if (!reads(group)) {
      return false;
    }

    _send(<String, Object?>{'method': method, 'params': params});

    return true;
  }

  /// The project is read, or can't be: the messages that wait are treated.
  void endReading() {
    if (!_reading.isCompleted) {
      _reading.complete();
    }
  }

  /// Ends the link: nothing is sent nor treated any more.
  void close() {
    if (!_isClosed) {
      _isClosed = true;
      _port.close();
    }
  }

  void _send(Map<String, Object?> message) {
    if (!_isClosed) {
      _port.send(jsonEncode(<String, Object?>{'jsonrpc': '2.0', ...message}));
    }
  }

  void _fail(Object? id, int code, String message) => _send(<String, Object?>{
    'id': id,
    'error': <String, Object?>{'code': code, 'message': message},
  });

  void _receive(String? text) {
    if (_isClosed ||
        (text == null) ||
        (text.length > mpUnderockMaxMessageLength)) {
      return;
    }

    final Object? message;

    try {
      message = jsonDecode(text);
    } on FormatException {
      _fail(null, _notJSONCode, 'Not a JSON text');

      return;
    }

    if (message is! Map<String, Object?>) {
      return;
    }

    final Object? id = message['id'];
    final Object? name = message['method'];

    if (name is! String) {
      _receiveAnswer(id, message);
    } else if ((id is num) || (id is String)) {
      _receiveRequest(id!, name, message['params']);
    } else if (!message.containsKey('id')) {
      _receiveNotification(name, message['params']);
    }
  }

  void _receiveAnswer(Object? id, Map<String, Object?> message) {
    final Completer<Map<String, Object?>>? initializing = _initializing;

    if ((id != _initializeId) || (initializing == null)) {
      return;
    }

    _initializing = null;

    final Object? result = message['result'];

    if (result is! Map<String, Object?>) {
      _refuse(initializing, 'no result: ${message['error']}');

      return;
    }

    final Object? version = result['protocolVersion'];

    if (version != protocolVersion) {
      _refuse(initializing, 'version $version');

      return;
    }

    final Object? capabilities = result['capabilities'];

    _groups = (capabilities is List<Object?>)
        ? capabilities.whereType<String>().toSet()
        : const <String>{};
    initializing.complete(result);
  }

  void _refuse(Completer<Map<String, Object?>> initializing, String reason) {
    close();
    initializing.completeError(MPUnderockLinkException(reason));
  }

  void _receiveRequest(Object id, String name, Object? params) {
    final MPUnderockMethod? method = _methods[name];

    if (method is! MPUnderockRequest) {
      _fail(id, _unknownMethodCode, 'Unknown method: $name');

      return;
    }

    final Duration? timeout = method.timeout;
    bool isAnswered = false;
    Timer? timer;

    void answer(void Function() send) {
      if (!isAnswered) {
        isAnswered = true;
        timer?.cancel();
        send();
      }
    }

    void succeed(Map<String, Object?> result) =>
        _send(<String, Object?>{'id': id, 'result': result});

    if (timeout != null) {
      timer = Timer(timeout, () => answer(() => succeed(method.onTimeout!())));
    }

    _schedule(method.lane, () async {
      try {
        final Map<String, Object?> result = await method.handle(
          _paramsOf(params),
        );

        answer(() => succeed(result));
      } on MPUnderockInvalidParams catch (error) {
        answer(() => _fail(id, _invalidParamsCode, error.reason));
      } on Object catch (error, stackTrace) {
        _onError(error, stackTrace);
        answer(() => _fail(id, _internalErrorCode, 'Internal error'));
      }
    });
  }

  void _receiveNotification(String name, Object? params) {
    final MPUnderockMethod? method = _methods[name];

    if (method is! MPUnderockNotification) {
      return;
    }

    _schedule(method.lane, () async {
      try {
        await method.handle(_paramsOf(params));
      } on MPUnderockInvalidParams {
        /// Nobody waits for an answer.
      } on Object catch (error, stackTrace) {
        _onError(error, stackTrace);
      }
    });
  }

  static Map<String, Object?> _paramsOf(Object? params) => switch (params) {
    null => const <String, Object?>{},
    final Map<String, Object?> fields => fields,
    _ => throw const MPUnderockInvalidParams('params is not an object'),
  };

  /// Runs [treat], which doesn't throw, at the time [lane] says.
  void _schedule(MPUnderockLane lane, Future<void> Function() treat) {
    Future<void> treatIfOpen() async {
      if (!_isClosed) {
        await treat();
      }
    }

    switch (lane) {
      case MPUnderockLane.ordered:
        _lastOrdered = _lastOrdered.then((_) => treatIfOpen());
      case MPUnderockLane.afterReading:
        unawaited(_reading.future.then((_) => treatIfOpen()));
      case MPUnderockLane.immediate:
        unawaited(treatIfOpen());
    }
  }
}
