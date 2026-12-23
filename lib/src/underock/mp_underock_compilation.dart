// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/underock/mp_underock_address.dart';

/// Where a compilation is.
enum MPUnderockCompilationState {
  /// It waits for its turn.
  waiting('en_attente'),

  /// Therion runs.
  running('en_cours'),

  /// Therion ended without an error.
  succeeded('reussie'),

  /// Therion ended with an error, or could not run.
  failed('echec'),

  /// Somebody stopped it.
  stopped('arretee');

  /// Its name in the answers of the server.
  final String wireName;

  const MPUnderockCompilationState(this.wireName);

  /// Whether the compilation does not change any more.
  bool get isOver => switch (this) {
    MPUnderockCompilationState.waiting ||
    MPUnderockCompilationState.running => false,
    MPUnderockCompilationState.succeeded ||
    MPUnderockCompilationState.failed ||
    MPUnderockCompilationState.stopped => true,
  };
}

/// A file a compilation wrote, its logs included.
class MPUnderockOutput {
  /// The path, relative to the repository.
  final String path;

  /// The size in bytes.
  final int size;

  const MPUnderockOutput({required this.path, required this.size});
}

/// What the server says of a problem Therion met.
class MPUnderockDiagnostic {
  /// The file, relative to the repository, and the line of the problem,
  /// `null` when Therion doesn't give them.
  final String? path;
  final int? line;

  /// What the server advises to do, `null` when it advises nothing.
  final String? advice;

  const MPUnderockDiagnostic({this.path, this.line, this.advice});
}

/// A compilation of a draft, as the server describes it. Mapiah keeps the
/// fields it uses only, and ignores the others.
class MPUnderockCompilation {
  final String id;

  final MPUnderockCompilationState state;

  /// The place in the queue, from 1 on, while it waits.
  final int? rank;

  /// The exit code of Therion, once it ran.
  final int? exitCode;

  /// Why Therion did not run to its end, as a code of the server.
  final String? reason;

  /// The files it wrote. None once it is over means that the server deleted
  /// them.
  final List<MPUnderockOutput> outputs;

  /// The path of the log of Therion among [outputs].
  final String? logPath;

  final List<MPUnderockDiagnostic> diagnostics;

  const MPUnderockCompilation({
    required this.id,
    required this.state,
    this.rank,
    this.exitCode,
    this.reason,
    this.outputs = const <MPUnderockOutput>[],
    this.logPath,
    this.diagnostics = const <MPUnderockDiagnostic>[],
  });

  /// Reads an answer of the server. Throws a [FormatException] or a
  /// [TypeError] when it does not have the expected fields.
  factory MPUnderockCompilation.fromJson(Map<String, dynamic> json) {
    final String id = json['id'] as String;

    /// It becomes a segment of the next addresses.
    if (!MPUnderockAddress.isName(id)) {
      throw FormatException('Not the identifier of a compilation', id);
    }

    return MPUnderockCompilation(
      id: id,
      state: _stateOf(json['etat'] as String),
      rank: json['rang'] as int?,
      exitCode: json['code'] as int?,
      reason: json['raison'] as String?,
      outputs: _objectsOf(json['fichiers'])
          .map(
            (Map<String, dynamic> output) => MPUnderockOutput(
              path: _checkedPath(output['chemin'] as String),
              size: output['taille'] as int,
            ),
          )
          .toList(),
      logPath: switch (json['journal'] as String?) {
        null => null,
        final String path => _checkedPath(path),
      },
      diagnostics: _objectsOf(json['diagnostics'])
          .map(
            (Map<String, dynamic> diagnostic) => MPUnderockDiagnostic(
              path: diagnostic['fichier'] as String?,
              line: diagnostic['ligne'] as int?,
              advice: diagnostic['conseil'] as String?,
            ),
          )
          .toList(),
    );
  }

  static MPUnderockCompilationState _stateOf(String wireName) =>
      MPUnderockCompilationState.values.firstWhere(
        (MPUnderockCompilationState state) => state.wireName == wireName,
        orElse: () => throw FormatException('Not a known state', wireName),
      );

  static Iterable<Map<String, dynamic>> _objectsOf(Object? list) =>
      ((list as List<dynamic>?) ?? const <dynamic>[])
          .cast<Map<String, dynamic>>();

  static String _checkedPath(String path) {
    if (!MPUnderockAddress.isValidPath(path)) {
      throw FormatException('Not a path of an output', path);
    }

    return path;
  }
}
