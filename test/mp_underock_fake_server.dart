// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mapiah/src/underock/mp_underock_address.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';

/// A file of the draft of an [MPUnderockFakeServer].
class MPUnderockFakeFile {
  Uint8List bytes;

  final bool isEditable;

  /// Whether the list gives its fingerprint, as for a text of a project.
  final bool isListedWithFingerprint;

  /// Whether the list gives its bytes too.
  final bool isListedWithBytes;

  MPUnderockFakeFile(
    this.bytes, {
    this.isEditable = true,
    this.isListedWithFingerprint = true,
    this.isListedWithBytes = true,
  });
}

/// What an [MPUnderockFakeServer] does with a request instead of answering
/// it as usual.
sealed class MPUnderockFakeFault {
  const MPUnderockFakeFault();
}

/// The network is cut before the server gets the request.
class MPUnderockCutBefore extends MPUnderockFakeFault {
  const MPUnderockCutBefore();
}

/// The server does what it is asked, and the network is cut before the
/// answer.
class MPUnderockCutAfter extends MPUnderockFakeFault {
  const MPUnderockCutAfter();
}

/// The server answers [status] with [body] and does nothing.
class MPUnderockAnswer extends MPUnderockFakeFault {
  final int status;

  final String body;

  const MPUnderockAnswer(this.status, [this.body = '']);

  MPUnderockAnswer.code(this.status, String code)
    : body = jsonEncode(<String, String>{'code': code});
}

/// An Underock server that holds one draft in memory and follows the
/// contract of its file and image routes, for the tests.
class MPUnderockFakeServer {
  static final Uri page = Uri.parse(
    'https://exemple.test/mapiah/'
    '?depot=demo/grotte&brouillon=d1&topo=thconfig',
  );

  static const Set<String> _imageExtensions = <String>{
    'png',
    'jpg',
    'jpeg',
    'gif',
    'pnm',
    'ppm',
    'pgm',
    'pbm',
  };

  static const String modifiedAt = '2026-12-01T10:00:00Z';

  final Map<String, MPUnderockFakeFile> files = <String, MPUnderockFakeFile>{};

  /// The requests received, as `PUT cave.th`, in order. A request cut before
  /// the server gets it is not one of them.
  final List<String> requests = <String>[];

  /// What happens to the next requests that change the draft, in order.
  final List<MPUnderockFakeFault> writeFaults = <MPUnderockFakeFault>[];

  /// What happens to the next requests that read the draft, in order.
  final List<MPUnderockFakeFault> readFaults = <MPUnderockFakeFault>[];

  /// While set, no request is answered before it completes.
  Completer<void>? gate;

  bool isSessionOpen = true;

  bool hasRight = true;

  bool isUpdating = false;

  /// How many requests wait for their answer, and the most that ever did.
  int runningRequests = 0;
  int maxRunningRequests = 0;

  final Map<String, String> _fingerprints = <String, String>{};

  late final http.Client httpClient = MockClient(_handle);

  late final MPUnderockAddress address = MPUnderockAddress.tryParse(page)!;

  late final MPUnderockClient client = MPUnderockClient(
    address: address,
    client: httpClient,
  );

  void addText(String path, String contents) {
    files[path] = MPUnderockFakeFile(utf8.encode(contents));
  }

  String textOf(String path) => utf8.decode(files[path]!.bytes);

  /// The fingerprint of [bytes]: 64 hexadecimal digits, the same for the
  /// same bytes only.
  String fingerprintOf(List<int> bytes) => _fingerprints.putIfAbsent(
    base64Encode(bytes),
    () => (_fingerprints.length + 1).toRadixString(16).padLeft(64, '0'),
  );

  Future<http.Response> _handle(http.Request request) async {
    final List<MPUnderockFakeFault> faults = (request.method == 'GET')
        ? readFaults
        : writeFaults;
    final MPUnderockFakeFault? fault = faults.isEmpty
        ? null
        : faults.removeAt(0);

    if (fault is MPUnderockCutBefore) {
      throw http.ClientException('cut before', request.url);
    }

    final String route = request.url.pathSegments.last;
    final String path = request.url.queryParameters['chemin'] ?? '';

    requests.add('${request.method} ${path.isEmpty ? route : path}');
    runningRequests++;

    if (runningRequests > maxRunningRequests) {
      maxRunningRequests = runningRequests;
    }

    await gate?.future;
    runningRequests--;

    if (fault is MPUnderockAnswer) {
      return http.Response(fault.body, fault.status);
    }

    final http.Response response = _answer(request, route: route, path: path);

    if (fault is MPUnderockCutAfter) {
      throw http.ClientException('cut after', request.url);
    }

    return response;
  }

  static http.Response _refusal(int status, String code) => http.Response(
    jsonEncode(<String, String>{'code': code}),
    status,
    headers: const <String, String>{'content-type': 'application/json'},
  );

  static bool _isImage(String path) =>
      _imageExtensions.contains(path.split('.').last.toLowerCase());

  http.Response _answer(
    http.Request request, {
    required String route,
    required String path,
  }) {
    if (!isSessionOpen) {
      return http.Response('', 401);
    }

    if (!hasRight) {
      return _refusal(403, 'sans_droit');
    }

    return switch ((request.method, route)) {
      ('GET', 'fichiers') => _list(),
      ('GET', 'octets') => _read(path),
      ('GET', 'image') => _readImage(path),
      ('PUT', 'octets') => _write(path, request),
      ('DELETE', 'octets') => _delete(path, request),
      _ => http.Response('', 404),
    };
  }

  http.Response _list() {
    final List<String> paths = files.keys.toList()..sort();
    final int modified =
        DateTime.parse(modifiedAt).millisecondsSinceEpoch ~/ 1000;

    return http.Response(
      jsonEncode(<String, Object?>{
        'commit': 'c0',
        'fichiers': <Map<String, Object?>>[
          for (final String path in paths)
            <String, Object?>{
              'chemin': path,
              'taille': files[path]!.bytes.length,
              'modifie_le': modified,
              'modifiable': files[path]!.isEditable && !_isImage(path),
              'empreinte':
                  (files[path]!.isListedWithFingerprint && !_isImage(path))
                  ? fingerprintOf(files[path]!.bytes)
                  : null,
              'octets': (files[path]!.isListedWithBytes && !_isImage(path))
                  ? base64Encode(files[path]!.bytes)
                  : null,
            },
        ],
      }),
      200,
      headers: const <String, String>{
        'content-type': 'application/json; charset=utf-8',
      },
    );
  }

  http.Response _read(String path) {
    final MPUnderockFakeFile? file = files[path];

    if (_isImage(path)) {
      return _refusal(415, 'pas_un_texte');
    }

    if (file == null) {
      return _refusal(404, 'introuvable');
    }

    return http.Response.bytes(
      file.bytes,
      200,
      headers: <String, String>{
        'content-type': 'application/octet-stream',
        'etag': 'W/"${fingerprintOf(file.bytes)}"',
      },
    );
  }

  http.Response _readImage(String path) {
    final MPUnderockFakeFile? file = files[path];

    if (file == null) {
      return _refusal(404, 'introuvable');
    }

    return http.Response.bytes(
      file.bytes,
      200,
      headers: const <String, String>{'content-type': 'image/png'},
    );
  }

  http.Response _write(String path, http.Request request) {
    final String? base = request.headers['If-Match'];
    final bool creates = (request.headers['If-None-Match'] == '*');
    final MPUnderockFakeFile? file = files[path];
    final Uint8List bytes = request.bodyBytes;

    if (isUpdating) {
      return _refusal(409, 'mise_a_jour_en_cours');
    }

    if (_isImage(path) || !(file?.isEditable ?? true)) {
      return _refusal(403, 'fichier_protege');
    }

    if (bytes.contains(0)) {
      return _refusal(400, 'texte_binaire');
    }

    if (creates) {
      if (file != null) {
        return _refusal(409, 'fichier_existe');
      }

      files[path] = MPUnderockFakeFile(bytes);

      return _written(bytes, status: 201, isChanged: true);
    }

    if (base == null) {
      return _refusal(428, 'base_manquante');
    }

    if (file == null) {
      return _refusal(404, 'introuvable');
    }

    final String fingerprint = fingerprintOf(file.bytes);

    if (fingerprint == fingerprintOf(bytes)) {
      return _written(bytes, status: 200, isChanged: false);
    }

    if (base != '"$fingerprint"') {
      return _refusal(409, 'fichier_change');
    }

    file.bytes = bytes;

    return _written(bytes, status: 200, isChanged: true);
  }

  http.Response _written(
    Uint8List bytes, {
    required int status,
    required bool isChanged,
  }) => http.Response(
    jsonEncode(<String, Object>{
      'modifie': isChanged,
      'empreinte': fingerprintOf(bytes),
    }),
    status,
  );

  http.Response _delete(String path, http.Request request) {
    final MPUnderockFakeFile? file = files[path];

    if (isUpdating) {
      return _refusal(409, 'mise_a_jour_en_cours');
    }

    if (file == null) {
      return _refusal(404, 'introuvable');
    }

    if (request.headers['If-Match'] != '"${fingerprintOf(file.bytes)}"') {
      return _refusal(409, 'fichier_change');
    }

    files.remove(path);

    return http.Response('', 204);
  }
}
