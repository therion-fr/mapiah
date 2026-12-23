// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:mapiah/src/underock/mp_underock_address.dart';
import 'package:mapiah/src/underock/mp_underock_compilation.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';

/// What came out of a request to Underock.
sealed class MPUnderockResult<T> {
  const MPUnderockResult();
}

/// The server did what it was asked: [value] is its answer.
class MPUnderockData<T> extends MPUnderockResult<T> {
  final T value;

  const MPUnderockData(this.value);
}

/// The server answered that it does not do it.
class MPUnderockRefusal<T> extends MPUnderockResult<T> {
  /// The statuses Mapiah tells apart.
  static const int unauthorized = 401;
  static const int notFound = 404;
  static const int tooManyRequests = 429;
  static const int firstServerError = 500;

  /// The codes Mapiah tells apart.
  static const String noRightCode = 'sans_droit';
  static const String fileChangedCode = 'fichier_change';
  static const String fileExistsCode = 'fichier_existe';
  static const String updatingCode = 'mise_a_jour_en_cours';
  static const String noCompilationCode = 'compilation_indisponible';
  static const String tooManyCompilationsCode = 'trop_de_compilations';

  final int status;

  /// The code of the refusal, `null` when the server gives none.
  final String? code;

  const MPUnderockRefusal({required this.status, this.code});

  /// Whether the same request can succeed later. The change may have been
  /// made all the same.
  bool get isTemporary =>
      (status == tooManyRequests) || (status >= firstServerError);

  /// The same refusal, for a request that gives something else.
  MPUnderockRefusal<R> cast<R>() =>
      MPUnderockRefusal<R>(status: status, code: code);
}

/// No answer that can be used: the network was cut, the server took too
/// long, or something between them answered in its place. The change may have
/// been made all the same.
class MPUnderockCut<T> extends MPUnderockResult<T> {
  final Object reason;

  const MPUnderockCut(this.reason);

  /// The same cut, for a request that gives something else.
  MPUnderockCut<R> cast<R>() => MPUnderockCut<R>(reason);
}

/// A file in the list of the files of a draft.
class MPUnderockListedFile {
  /// The path, relative to the repository.
  final String path;

  /// The size in bytes.
  final int size;

  final DateTime modified;

  /// Whether the server accepts to change it.
  final bool isEditable;

  /// The fingerprint of its bytes, given for the texts of a project.
  final String? fingerprint;

  /// Its bytes, given for the texts of a project, up to a total size.
  final Uint8List? bytes;

  const MPUnderockListedFile({
    required this.path,
    required this.size,
    required this.modified,
    required this.isEditable,
    this.fingerprint,
    this.bytes,
  });

  /// Reads an entry of the list. Throws a [FormatException] or a [TypeError]
  /// when it does not have the expected fields.
  factory MPUnderockListedFile.fromJson(Map<String, dynamic> json) {
    final String path = json['chemin'] as String;
    final String? bytes = json['octets'] as String?;

    if (!MPUnderockAddress.isValidPath(path)) {
      throw FormatException('Not a path of a draft', path);
    }

    return MPUnderockListedFile(
      path: path,
      size: json['taille'] as int,
      modified: DateTime.fromMillisecondsSinceEpoch(
        (json['modifie_le'] as int) * Duration.millisecondsPerSecond,
        isUtc: true,
      ),
      isEditable: json['modifiable'] as bool,
      fingerprint: json['empreinte'] as String?,
      bytes: (bytes == null) ? null : base64.decode(bytes),
    );
  }
}

/// The bytes of a file of a draft and their fingerprint.
class MPUnderockContent {
  final Uint8List bytes;

  final String fingerprint;

  const MPUnderockContent({required this.bytes, required this.fingerprint});
}

/// Sends requests to the file and compilation routes of a draft, and to those
/// of the settings of the account. It keeps nothing and never throws for what
/// the network or the server does: it returns an [MPUnderockResult].
///
/// On the web, the browser adds the session cookie and the `Origin` header
/// to the requests, as they go to the origin of the page.
class MPUnderockClient {
  static const int _noContentStatus = 204;
  static const int _partialContentStatus = 206;

  static const String _jsonContentType = 'application/json';

  final MPUnderockAddress address;

  final http.Client _client;

  /// Called each time the server answers that the person must log in.
  final void Function()? _onSessionExpired;

  MPUnderockClient({
    required this.address,
    required http.Client client,
    void Function()? onSessionExpired,
  }) : _client = client,
       _onSessionExpired = onSessionExpired;

  /// The files of the draft.
  Future<MPUnderockResult<List<MPUnderockListedFile>>> listFiles() => _send(
    'GET',
    address.filesRoute,
    timeout: mpUnderockLargeAnswerTimeout,
    read: (http.Response response) {
      final Map<String, dynamic> json = _jsonOf(response);

      return (json['fichiers'] as List<dynamic>)
          .map(
            (dynamic file) =>
                MPUnderockListedFile.fromJson(file as Map<String, dynamic>),
          )
          .toList();
    },
  );

  /// The exact bytes of the file at [path], which is not an image.
  Future<MPUnderockResult<MPUnderockContent>> readBytes(String path) => _send(
    'GET',
    address.bytesRoute(path),
    read: (http.Response response) => MPUnderockContent(
      bytes: response.bodyBytes,
      fingerprint: _fingerprintOfTag(response.headers['etag']),
    ),
  );

  /// The image at [path], in a format browsers show.
  Future<MPUnderockResult<Uint8List>> readImage(String path) => _send(
    'GET',
    address.imageRoute(path),
    timeout: mpUnderockLargeAnswerTimeout,
    read: (http.Response response) {
      final String contentType = response.headers['content-type'] ?? '';

      if (!contentType.startsWith('image/')) {
        throw FormatException('Not an image', contentType);
      }

      return response.bodyBytes;
    },
  );

  /// Creates the file at [path] with [bytes]. Gives its fingerprint.
  Future<MPUnderockResult<String>> create(String path, Uint8List bytes) =>
      _send(
        'PUT',
        address.bytesRoute(path),
        headers: const <String, String>{'If-None-Match': '*'},
        body: bytes,
        read: _writtenFingerprint,
      );

  /// Replaces the bytes of the file at [path], which has [fingerprint], with
  /// [bytes]. Gives its new fingerprint.
  Future<MPUnderockResult<String>> replace(
    String path,
    Uint8List bytes, {
    required String fingerprint,
  }) => _send(
    'PUT',
    address.bytesRoute(path),
    headers: <String, String>{'If-Match': '"$fingerprint"'},
    body: bytes,
    read: _writtenFingerprint,
  );

  /// Deletes the file at [path], which has [fingerprint].
  Future<MPUnderockResult<void>> delete(
    String path, {
    required String fingerprint,
  }) => _send(
    'DELETE',
    address.bytesRoute(path),
    headers: <String, String>{'If-Match': '"$fingerprint"'},
    read: (http.Response response) {},
  );

  /// Asks the server to compile the current files of the draft from
  /// [rootFile], a path relative to the repository. The server may answer
  /// with a compilation of the same files that is already over.
  Future<MPUnderockResult<MPUnderockCompilation>> launchCompilation(
    String rootFile,
  ) => _send(
    'POST',
    address.compilationsRoute,
    body: utf8.encode(jsonEncode(<String, String>{'topo': rootFile})),
    contentType: _jsonContentType,
    read: _compilationOf,
  );

  /// Where the compilation [id] is.
  Future<MPUnderockResult<MPUnderockCompilation>> readCompilation(String id) =>
      _send('GET', address.compilationRoute(id), read: _compilationOf);

  /// Gives up the compilation [id], asked by the person.
  Future<MPUnderockResult<MPUnderockCompilation>> stopCompilation(String id) =>
      _send('DELETE', address.compilationRoute(id), read: _compilationOf);

  /// The bytes from [start] on of the file at [path] the compilation [id]
  /// wrote.
  Future<MPUnderockResult<Uint8List>> readOutput(
    String id,
    String path, {
    int start = 0,
  }) => _send(
    'GET',
    address.outputRoute(id, path),
    headers: (start > 0)
        ? <String, String>{'Range': 'bytes=$start-'}
        : const <String, String>{},
    timeout: mpUnderockLargeAnswerTimeout,
    read: (http.Response response) {
      final Uint8List bytes = response.bodyBytes;

      /// A server or a proxy may ignore the range and give the whole file.
      return ((start > 0) && (response.statusCode != _partialContentStatus))
          ? bytes.sublist(math.min(start, bytes.length))
          : bytes;
    },
  );

  /// The settings of Mapiah in the account of the person, by key.
  Future<MPUnderockResult<Map<String, Object?>>> readSettings() => _send(
    'GET',
    address.settingsRoute,
    read: (http.Response response) =>
        _jsonOf(response)['reglages'] as Map<String, dynamic>,
  );

  /// Makes [changes] in the settings of the account, all of them or none. A
  /// `null` removes a setting, and the ones that are not named stay.
  Future<MPUnderockResult<void>> changeSettings(Map<String, Object?> changes) =>
      _send(
        'PATCH',
        address.settingsRoute,
        body: utf8.encode(jsonEncode(<String, Object?>{'reglages': changes})),
        contentType: _jsonContentType,
        read: (http.Response response) {
          if (response.statusCode != _noContentStatus) {
            throw FormatException('Not a change', response.statusCode);
          }
        },
      );

  /// Sends a request and reads the answer with [read] when its status is one
  /// of success. An answer [read] can't use is a cut: it does not come from
  /// Underock.
  Future<MPUnderockResult<T>> _send<T>(
    String method,
    Uri url, {
    required T Function(http.Response response) read,
    Map<String, String> headers = const <String, String>{},
    Uint8List? body,
    String contentType = 'application/octet-stream',
    Duration timeout = mpUnderockRequestTimeout,
  }) async {
    final Completer<void> abort = Completer<void>();
    final Timer timer = Timer(timeout, abort.complete);
    final http.AbortableRequest request = http.AbortableRequest(
      method,
      url,
      abortTrigger: abort.future,
    );

    request.headers.addAll(headers);

    if (body != null) {
      request.headers['Content-Type'] = contentType;
      request.bodyBytes = body;
    }

    try {
      final http.Response response = await http.Response.fromStream(
        await _client.send(request),
      );

      if (response.statusCode == MPUnderockRefusal.unauthorized) {
        _onSessionExpired?.call();
      }

      if (!_isSuccess(response.statusCode)) {
        return MPUnderockRefusal<T>(
          status: response.statusCode,
          code: _codeOf(response),
        );
      }

      return MPUnderockData<T>(read(response));
    } on Exception catch (error) {
      return MPUnderockCut<T>(error);
    } on TypeError catch (error) {
      /// JSON that does not have the fields of the contract.
      return MPUnderockCut<T>(error);
    } finally {
      timer.cancel();
    }
  }

  static bool _isSuccess(int status) => (status >= 200) && (status < 300);

  /// The JSON object in the body, in UTF-8 whatever the headers say.
  static Map<String, dynamic> _jsonOf(http.Response response) =>
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;

  /// The code of a refusal, `null` when its body is not the JSON of one.
  static String? _codeOf(http.Response response) {
    try {
      final Object? json = jsonDecode(utf8.decode(response.bodyBytes));

      return switch (json) {
        {'code': final String code} => code,
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  static MPUnderockCompilation _compilationOf(http.Response response) =>
      MPUnderockCompilation.fromJson(_jsonOf(response));

  static String _writtenFingerprint(http.Response response) =>
      _jsonOf(response)['empreinte'] as String;

  /// The fingerprint in the entity tag [tag], without its quotes and the
  /// `W/` a proxy may add.
  static String _fingerprintOfTag(String? tag) {
    final RegExpMatch? match = RegExp(r'^(?:W/)?"([^"]+)"$')
        .firstMatch(tag ?? '');

    if (match == null) {
      throw FormatException('Not the tag of a file', tag);
    }

    return match.group(1)!;
  }
}
