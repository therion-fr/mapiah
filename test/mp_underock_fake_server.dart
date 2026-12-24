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

/// The compilation of an [MPUnderockFakeServer]: the answers it gives to the
/// readings of its state, and its files.
class MPUnderockFakeCompilation {
  final String id;

  /// The path the test asked to compile.
  final String rootFile;

  /// The fields of the state, by their names in the answers.
  Map<String, Object?> state;

  /// The changes of [state], one for each time it is read, in order.
  final List<Map<String, Object?>> nextChanges;

  bool isStopped = false;

  MPUnderockFakeCompilation({
    required this.id,
    required this.rootFile,
    required List<Map<String, Object?>> changes,
  }) : state = <String, Object?>{
         'id': id,
         'topo': rootFile,
         'etat': 'en_attente',
         'rang': 1,
         'duree_ms': null,
         'lanceur': 'alice',
         'code': null,
         'raison': null,
         'fichiers': const <Object>[],
         'journal': null,
         'diagnostics': const <Object>[],
       },
       nextChanges = List<Map<String, Object?>>.of(changes);

  void change(Map<String, Object?> fields) =>
      state = <String, Object?>{...state, ...fields};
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

/// An Underock server that holds one draft and the settings of one account in
/// memory and follows the contract of their routes, for the tests.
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

  /// Whether the server compiles.
  bool canCompile = true;

  /// The changes of the state of the next compilation: the first one is in
  /// the answer to its launch when [isLaunchAnswerChanged], and each other
  /// one is made when its state is read.
  List<Map<String, Object?>> compilationChanges = <Map<String, Object?>>[];

  bool isLaunchAnswerChanged = false;

  /// The bytes of the outputs of every compilation, by path.
  final Map<String, List<int>> outputs = <String, List<int>>{};

  /// Whether the server gives the whole output whatever the range is.
  bool ignoresRange = false;

  final List<MPUnderockFakeCompilation> compilations =
      <MPUnderockFakeCompilation>[];

  /// The `Range` header of each request of an output.
  final List<String?> outputRanges = <String?>[];

  /// The fields of a compilation that ended in [state] and wrote [outputs].
  Map<String, Object?> endOf(
    String state, {
    int? code = 0,
    String? reason,
    List<Map<String, Object?>> diagnostics = const <Map<String, Object?>>[],
  }) => <String, Object?>{
    'etat': state,
    'rang': null,
    'code': code,
    'raison': reason,
    'fichiers': <Map<String, Object>>[
      for (final MapEntry<String, List<int>> output in outputs.entries)
        <String, Object>{'chemin': output.key, 'taille': output.value.length},
    ],
    'journal': outputs.keys
        .where((String path) => path.endsWith('therion.log'))
        .firstOrNull,
    'diagnostics': diagnostics,
  };

  /// The settings of the account.
  final Map<String, Object?> settings = <String, Object?>{};

  /// How many times the settings were read. The requests of the settings are
  /// not in [requests].
  int settingsReadCount = 0;

  /// The changes of the settings received, in order, even the refused ones.
  final List<Map<String, Object?>> settingsChanges = <Map<String, Object?>>[];

  /// The keys of the settings the server refuses.
  final Set<String> refusedSettings = <String>{};

  /// What happens to the next requests of the settings, in order.
  final List<MPUnderockFakeFault> settingsFaults = <MPUnderockFakeFault>[];

  /// While set, no request of the settings is answered before it completes.
  Completer<void>? settingsGate;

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
    if (request.url.path == '/api/mapiah/reglages') {
      return _handleSettings(request);
    }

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

  Future<http.Response> _handleSettings(http.Request request) async {
    final MPUnderockFakeFault? fault = settingsFaults.isEmpty
        ? null
        : settingsFaults.removeAt(0);

    if (fault is MPUnderockCutBefore) {
      throw http.ClientException('cut before', request.url);
    }

    final bool isRead = request.method == 'GET';
    final Map<String, Object?> changes = isRead
        ? const <String, Object?>{}
        : (jsonDecode(request.body) as Map<String, dynamic>)['reglages']
              as Map<String, Object?>;

    if (isRead) {
      settingsReadCount++;
    } else {
      settingsChanges.add(changes);
    }

    await settingsGate?.future;

    if (fault is MPUnderockAnswer) {
      return http.Response(fault.body, fault.status);
    }

    final http.Response response = _answerSettings(request, changes);

    if (fault is MPUnderockCutAfter) {
      throw http.ClientException('cut after', request.url);
    }

    return response;
  }

  http.Response _answerSettings(
    http.Request request,
    Map<String, Object?> changes,
  ) {
    if (!isSessionOpen) {
      return http.Response('', 401);
    }

    if (request.method == 'GET') {
      return http.Response.bytes(
        utf8.encode(jsonEncode(<String, Object?>{'reglages': settings})),
        200,
        headers: const <String, String>{'content-type': 'application/json'},
      );
    }

    if (request.headers['Content-Type'] != 'application/json') {
      return _refusal(400, 'demande_invalide');
    }

    if (changes.keys.any(refusedSettings.contains)) {
      return _refusal(400, 'reglage_invalide');
    }

    settings
      ..addAll(changes)
      ..removeWhere((String _, Object? value) => value == null);

    return http.Response('', 204);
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

    final List<String> segments = request.url.pathSegments;
    final int compilationsIndex = segments.indexOf('compilations');

    if (compilationsIndex >= 0) {
      return _answerCompilation(
        request,
        segments: segments.sublist(compilationsIndex + 1),
      );
    }

    return switch ((request.method, route)) {
      ('GET', 'fichiers') => _list(),
      ('GET', 'octets') => _read(path),
      ('GET', 'image') => _readImage(path),
      ('PUT', 'octets') => _write(path, request),
      ('PUT', 'image') => _addImage(path, request),
      ('DELETE', 'octets') => _delete(path, request),
      ('POST', 'deplacement') => _move(request),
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

  http.Response _addImage(String path, http.Request request) {
    final Uint8List bytes = request.bodyBytes;
    final MPUnderockFakeFile? file = files[path];

    if (isUpdating) {
      return _refusal(409, 'mise_a_jour_en_cours');
    }

    if (!_isImage(path)) {
      return _refusal(415, 'format_image_refuse');
    }

    if (!RegExp(r'^[A-Za-z0-9._-]{1,100}$').hasMatch(path.split('/').last)) {
      return _refusal(400, 'nom_image_invalide');
    }

    if ((file != null) && (fingerprintOf(file.bytes) != fingerprintOf(bytes))) {
      return _refusal(409, 'image_existe');
    }

    files[path] = MPUnderockFakeFile(bytes);

    return http.Response(
      jsonEncode(<String, Object>{
        'chemin': path,
        'largeur': 1,
        'hauteur': 1,
        'lfs': false,
      }),
      (file == null) ? 201 : 200,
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

  /// Moves a file, and corrects the words that are its path.
  http.Response _move(http.Request request) {
    final Map<String, dynamic> body =
        jsonDecode(request.body) as Map<String, dynamic>;
    final String from = body['de'] as String;
    final String to = body['vers'] as String;
    final MPUnderockFakeFile? file = files[from];

    if (isUpdating) {
      return _refusal(409, 'mise_a_jour_en_cours');
    }

    if (file == null) {
      return _refusal(404, 'introuvable');
    }

    if (body['base'] != fingerprintOf(file.bytes)) {
      return _refusal(409, 'fichier_change');
    }

    if (files.containsKey(to)) {
      return _refusal(409, 'fichier_existe');
    }

    files.remove(from);
    files[to] = file;

    int fixed = 0;

    if (body['corriger'] == true) {
      for (final String path in files.keys.toList()) {
        final List<String> lines = <String>[];

        for (final String line in textOf(path).split('\n')) {
          final List<String> words = line.split(' ');

          if (words.contains(from)) {
            fixed++;
          }

          lines.add(
            words.map((String word) => (word == from) ? to : word).join(' '),
          );
        }

        files[path]!.bytes = utf8.encode(lines.join('\n'));
      }
    }

    return http.Response(
      jsonEncode(<String, Object>{
        'empreinte': fingerprintOf(file.bytes),
        'corriges': fixed,
      }),
      200,
    );
  }

  http.Response _answerCompilation(
    http.Request request, {
    required List<String> segments,
  }) {
    if (!canCompile) {
      return _refusal(404, 'compilation_indisponible');
    }

    if (segments.isEmpty) {
      return (request.method == 'POST')
          ? _launch(request)
          : http.Response('', 405);
    }

    final MPUnderockFakeCompilation? compilation = compilations
        .where(
          (MPUnderockFakeCompilation compilation) =>
              compilation.id == segments.first,
        )
        .firstOrNull;

    if (compilation == null) {
      return _refusal(404, 'introuvable');
    }

    if (segments.length > 2) {
      return _readOutput(request, segments.skip(2).join('/'));
    }

    if (request.method == 'DELETE') {
      compilation
        ..isStopped = true
        ..nextChanges.clear()
        ..change(<String, Object?>{'etat': 'arretee', 'rang': null});
    } else if (compilation.nextChanges.isNotEmpty) {
      compilation.change(compilation.nextChanges.removeAt(0));
    }

    return _state(compilation, status: 200);
  }

  http.Response _launch(http.Request request) {
    final String rootFile =
        (jsonDecode(request.body) as Map<String, dynamic>)['topo'] as String;

    if (request.headers['Content-Type'] != 'application/json') {
      return http.Response('', 415);
    }

    if (!files.containsKey(rootFile)) {
      return _refusal(404, 'introuvable');
    }

    final MPUnderockFakeCompilation compilation = MPUnderockFakeCompilation(
      id: 'c${compilations.length + 1}',
      rootFile: rootFile,
      changes: compilationChanges,
    );

    compilations.add(compilation);

    if (isLaunchAnswerChanged) {
      compilation.change(compilation.nextChanges.removeAt(0));
    }

    return _state(compilation, status: 202);
  }

  static http.Response _state(
    MPUnderockFakeCompilation compilation, {
    required int status,
  }) => http.Response.bytes(
    utf8.encode(jsonEncode(compilation.state)),
    status,
    headers: const <String, String>{'content-type': 'application/json'},
  );

  http.Response _readOutput(http.Request request, String path) {
    final List<int>? bytes = outputs[path];
    final String? range = request.headers['Range'];

    outputRanges.add(range);

    if (bytes == null) {
      return _refusal(404, 'introuvable');
    }

    if ((range == null) || ignoresRange) {
      return http.Response.bytes(bytes, 200);
    }

    final int start = int.parse(
      RegExp(r'^bytes=(\d+)-$').firstMatch(range)!.group(1)!,
    );

    return http.Response.bytes(
      bytes.sublist(start),
      206,
      headers: <String, String>{
        'content-range': 'bytes $start-${bytes.length - 1}/${bytes.length}',
      },
    );
  }
}
