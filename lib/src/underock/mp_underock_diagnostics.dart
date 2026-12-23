// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:io' show FileSystemException;

import 'package:mapiah/src/auxiliary/mp_ide_bridge_overlay.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/th_project_controller.dart';
import 'package:mapiah/src/elements/th_project/th2_file_node.dart';
import 'package:mapiah/src/elements/th_project/th_project_file_node.dart';
import 'package:mapiah/src/elements/th_project/th_project_parse_error.dart';
import 'package:mapiah/src/underock/mp_underock_address.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_lines.dart';
import 'package:mapiah/src/underock/mp_underock_link.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:mobx/mobx.dart';

/// A problem the last compilation found, as the shell gives it (T-PMW-20).
class MPUnderockShellDiagnostic {
  final THProjectParseErrorSeverity severity;

  /// The path, relative to the repository, `null` for no file.
  final String? file;

  /// The line, from 1, in the text on the server, `null` for no line.
  final int? line;

  final String message;

  final String? advice;

  const MPUnderockShellDiagnostic({
    required this.severity,
    required this.file,
    required this.line,
    required this.message,
    required this.advice,
  });

  /// The items of `diagnostics/set`. Throws an [MPUnderockInvalidParams] when
  /// one of them can't be used.
  static List<MPUnderockShellDiagnostic> listFrom(Object? json) {
    if (json is! List<Object?>) {
      throw const MPUnderockInvalidParams('items');
    }

    return json.take(mpUnderockMaxItemsPerMessage).map(_from).toList();
  }

  static MPUnderockShellDiagnostic _from(Object? json) {
    if (json is Map<String, Object?>) {
      final THProjectParseErrorSeverity? severity = THProjectParseErrorSeverity
          .values
          .asNameMap()[json['severity']];
      final Object? file = json['file'];
      final Object? line = json['line'];
      final Object? message = json['message'];
      final Object? advice = json['advice'];

      if ((severity != null) &&
          ((file == null) ||
              ((file is String) && MPUnderockAddress.isValidPath(file))) &&
          ((line == null) || ((line is int) && (line >= 1))) &&
          (message is String) &&
          (advice is String?)) {
        return MPUnderockShellDiagnostic(
          severity: severity,
          file: file as String?,
          line: line as int?,
          message: message,
          advice: advice,
        );
      }
    }

    throw const MPUnderockInvalidParams('items');
  }
}

/// Shows what the last compilation found in the tree, in the texts and in the
/// drawings, whether the shell or Mapiah launched it.
class MPUnderockDiagnostics {
  /// The name of the layer over the drawings.
  static const String _layer = 'compilation';

  final MPUnderockFileSystem _fileSystem;

  /// The path of the root file of the project, `null` without a project.
  final String? _rootFile;

  late final ReactionDisposer _stop;

  /// It follows the problems of the project until [dispose].
  MPUnderockDiagnostics({
    required MPUnderockFileSystem fileSystem,
    required String? rootFile,
  }) : _fileSystem = fileSystem,
       _rootFile = rootFile {
    _stop = reaction(
      (_) => _project.compilerErrors.toList(),
      _showInDrawings,
      fireImmediately: true,
    );
  }

  THProjectController get _project => MPLocator().thProjectController;

  /// Replaces every problem of the last compilation.
  void set(List<MPUnderockShellDiagnostic> diagnostics) {
    final String? rootFile = _rootFile;

    if (rootFile == null) {
      return;
    }

    /// The number of lines of each file, read once.
    final Map<String, int?> lineCounts = <String, int?>{};

    _project.applyTherionRunDiagnostics(<THProjectParseError>[
      for (final MPUnderockShellDiagnostic diagnostic in diagnostics)
        _errorOf(diagnostic, rootFile: rootFile, lineCounts: lineCounts),
    ]);
  }

  /// A problem of no file, or of a file the project doesn't read, goes to the
  /// root file, without a line.
  THProjectParseError _errorOf(
    MPUnderockShellDiagnostic diagnostic, {
    required String rootFile,
    required Map<String, int?> lineCounts,
  }) {
    final String? file = diagnostic.file;
    final int? line = diagnostic.line;
    final THProjectFileNode? node = (file == null)
        ? null
        : _project.nodeByCanonicalPath(_fileSystem.pathOf(file));

    return THProjectParseError(
      message: MPUnderockMessages.diagnostic(
        severity: diagnostic.severity,
        message: diagnostic.message,
        advice: diagnostic.advice,
        place: ((node == null) && (file != null))
            ? MPUnderockMessages.place(file, line)
            : null,
      ),
      severity: diagnostic.severity,
      filePath: node?.absolutePath ?? rootFile,
      lineNumber: ((node == null) || (line == null))
          ? 0
          : _clampLine(
              line,
              lineCounts.putIfAbsent(
                node.absolutePath,
                () => _lineCountOf(node.absolutePath),
              ),
            ),
    );
  }

  static int _clampLine(int line, int? lineCount) =>
      (lineCount == null) ? line : MPUnderockLineAux.clampLine(line, lineCount);

  /// The number of lines of the file, `null` when it can't be read.
  int? _lineCountOf(String filename) {
    try {
      /// Whatever the encoding is, the line endings are the same.
      return MPUnderockLineAux.linesOf(
        latin1.decode(_fileSystem.readAsBytesSync(filename)),
      ).length;
    } on FileSystemException {
      return null;
    }
  }

  void _showInDrawings(List<THProjectParseError> errors) {
    final Map<String, List<Map<String, Object?>>> itemsByFile =
        <String, List<Map<String, Object?>>>{};

    for (final THProjectParseError error in errors) {
      if ((error.lineNumber < 1) ||
          (_project.nodeByCanonicalPath(error.filePath) is! TH2FileNode)) {
        continue;
      }

      itemsByFile
          .putIfAbsent(error.filePath, () => <Map<String, Object?>>[])
          .add(<String, Object?>{
            'firstLine': error.lineNumber,
            'style': switch (error.severity) {
              THProjectParseErrorSeverity.error =>
                MPIDEBridgeOverlayStyle.error,
              THProjectParseErrorSeverity.warning =>
                MPIDEBridgeOverlayStyle.warning,
            }.name,
            'tooltip': MPUnderockMessages.withSeverity(
              error.severity,
              error.message,
            ),
          });
    }

    runInAction(() {
      MPLocator().mpIDEBridgeController.clearOverlay(const <String, Object?>{
        'layer': _layer,
      });
      itemsByFile.forEach(
        (String file, List<Map<String, Object?>> items) =>
            MPLocator().mpIDEBridgeController.setOverlay(<String, Object?>{
              'file': file,
              'layer': _layer,
              'items': items,
            }),
      );
    });
  }

  void dispose() => _stop();
}
