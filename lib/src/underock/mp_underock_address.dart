// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';

import 'package:mapiah/src/underock/mp_underock_constants.dart';

/// Where the draft of a survey repository is on Underock, and the root file
/// of the project to open in it. In the frame of the shell, the shell says it
/// when the link opens. Without the shell, the address of the page says it:
/// `?depot=<owner>/<name>&brouillon=<id>&topo=<path of the thconfig>`.
///
/// The server is always the origin of the page: no parameter changes it.
class MPUnderockAddress {
  /// The parameters of the address of the page.
  static const String depotParameter = 'depot';
  static const String draftParameter = 'brouillon';
  static const String rootFileParameter = 'topo';

  static const String _compilationsSegment = 'compilations';

  static final RegExp _namePattern = RegExp(r'^[A-Za-z0-9._-]+$');
  static final RegExp _controlCharacterPattern = RegExp(
    r'[\u0000-\u001f\u007f-\u009f]',
  );

  /// The scheme, host and port of the server, with no path.
  final Uri origin;

  final String owner;

  final String repository;

  /// The identifier of the draft.
  final String draft;

  /// The path of the root file of the project, relative to the repository,
  /// `null` when the shell gives none.
  final String? rootFile;

  const MPUnderockAddress({
    required this.origin,
    required this.owner,
    required this.repository,
    required this.draft,
    required this.rootFile,
  });

  /// Reads the address of [page]. Returns `null` when a parameter is missing
  /// or is not valid.
  static MPUnderockAddress? tryParse(Uri page) {
    if (!page.isScheme('https') && !page.isScheme('http')) {
      return null;
    }

    final Map<String, String> parameters;

    try {
      parameters = page.queryParameters;
    } on FormatException {
      return null;
    } on ArgumentError {
      /// A `%` that is not followed by two hexadecimal digits.
      return null;
    }

    return _checked(
      page: page,
      depot: parameters[depotParameter] ?? '',
      draft: parameters[draftParameter] ?? '',
      rootFile: parameters[rootFileParameter] ?? '',
    );
  }

  /// Reads [project], what the shell gives when the link opens (T-PMW-11).
  /// The server is the one of [page]. Returns `null` when a field is missing
  /// or is not valid.
  static MPUnderockAddress? fromProject(Object? project, {required Uri page}) =>
      switch (project) {
        {
          'repository': final String repository,
          'draft': final String draft,
          'topo': final String? topo,
        } =>
          _checked(page: page, depot: repository, draft: draft, rootFile: topo),
        _ => null,
      };

  static MPUnderockAddress? _checked({
    required Uri page,
    required String depot,
    required String draft,
    required String? rootFile,
  }) {
    final List<String> names = depot.split('/');

    if ((names.length != 2) ||
        !names.every(isName) ||
        !isName(draft) ||
        ((rootFile != null) && !isValidPath(rootFile))) {
      return null;
    }

    return MPUnderockAddress(
      origin: Uri(scheme: page.scheme, host: page.host, port: page.port),
      owner: names.first,
      repository: names.last,
      draft: draft,
      rootFile: rootFile,
    );
  }

  /// Whether [name] can be a segment of a route as it is, as the name of a
  /// repository or an identifier of the server.
  static bool isName(String name) =>
      (name != '.') && (name != '..') && _namePattern.hasMatch(name);

  /// Whether the server accepts [path] as the path of a file of a draft:
  /// relative to the repository, with `/` between the folders, no empty,
  /// `.` or `..` segment, no `\` and no control character.
  static bool isValidPath(String path) {
    if (path.contains(r'\') || _controlCharacterPattern.hasMatch(path)) {
      return false;
    }

    if (utf8.encode(path).length > mpUnderockMaxPathBytes) {
      return false;
    }

    return path
        .split('/')
        .every(
          (String segment) =>
              segment.isNotEmpty && (segment != '.') && (segment != '..'),
        );
  }

  Uri _route(List<String> segments, {String? path}) => origin.replace(
    pathSegments: <String>[
      'api',
      'projets',
      owner,
      repository,
      'brouillons',
      draft,
      ...segments,
    ],
    queryParameters: (path == null) ? null : <String, String>{'chemin': path},
  );

  /// The settings of Mapiah in the account of the person.
  Uri get settingsRoute =>
      origin.replace(pathSegments: const <String>['api', 'mapiah', 'reglages']);

  /// The list of the files of the draft.
  Uri get filesRoute => _route(<String>['fichiers']);

  /// The bytes of the text file at [path], to read, write or delete.
  Uri bytesRoute(String path) => _route(<String>['octets'], path: path);

  /// The image at [path].
  Uri imageRoute(String path) => _route(<String>['image'], path: path);

  /// Moves a file of the draft.
  Uri get moveRoute => _route(<String>['deplacement']);

  /// The queue of the compilations of the draft.
  Uri get compilationsRoute => _route(<String>[_compilationsSegment]);

  /// The compilation [id].
  Uri compilationRoute(String id) => _route(<String>[_compilationsSegment, id]);

  /// The file at [path], relative to the repository, that the compilation
  /// [id] wrote.
  Uri outputRoute(String id, String path) => _route(<String>[
    _compilationsSegment,
    id,
    'fichiers',
    ...path.split('/'),
  ]);
}
