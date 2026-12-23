// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:io' show FileSystemException;

import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/mp_general_controller.dart';
import 'package:mapiah/src/controllers/th_project_controller.dart';
import 'package:mapiah/src/elements/th_project/th2_file_node.dart';
import 'package:mapiah/src/elements/th_project/th_config_file_node.dart';
import 'package:mapiah/src/elements/th_project/th_data_file_node.dart';
import 'package:mapiah/src/elements/th_project/th_project_file_node.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';

/// Why a file the shell asks for does not open, as the protocol says it
/// (T-PMW-16).
enum MPUnderockOpenProblem {
  notFound('not_found'),
  unsupported('unsupported'),
  unreadable('unreadable');

  final String code;

  const MPUnderockOpenProblem(this.code);
}

/// The files of the draft in the tabs of Mapiah, by their path in the
/// repository.
class MPUnderockDocuments {
  static const String _drawingExtension = '.th2';
  static const String _dataExtension = '.th';

  final MPUnderockFileSystem _fileSystem;

  MPUnderockDocuments(this._fileSystem);

  MPGeneralController get _general => MPLocator().mpGeneralController;

  THProjectController get _project => MPLocator().thProjectController;

  /// Whether the project is read. Observable in a MobX reaction.
  bool get isProjectRead =>
      _project.rootConfigPath.isNotEmpty && !_project.isParsing;

  /// The path of the file on top, `null` without a tab or for a drawing that
  /// has no name yet. Observable in a MobX reaction.
  String? get shownPath {
    final String? filename = _general.mainWindow.activeFilename;

    return ((filename == null) || filename.startsWith(mpNewFilePrefix))
        ? null
        : _fileSystem.serverPathOf(filename);
  }

  /// Opens the file at [path] in a tab, or shows its tab. Calls
  /// [beforeShowing] once nothing can fail any more. Returns why it can't be
  /// opened, `null` when it is.
  Future<MPUnderockOpenProblem?> open(
    String path, {
    required void Function() beforeShowing,
  }) async {
    final String filename = _fileSystem.pathOf(path);

    if (!_fileSystem.fileExistsSync(filename)) {
      return MPUnderockOpenProblem.notFound;
    }

    final bool? isDrawing = _isDrawing(filename);

    if (isDrawing == null) {
      return MPUnderockOpenProblem.unsupported;
    }

    try {
      await _fileSystem.readAsBytes(filename);
    } on FileSystemException {
      return MPUnderockOpenProblem.unreadable;
    }

    beforeShowing();

    if (isDrawing) {
      _general.getTH2FileEditController(filename: filename);
    } else {
      _general.getTextEditorController(filename);
    }

    _general.addFileTab(filename);

    return null;
  }

  /// Whether the file opens as a drawing or as a text, `null` for neither.
  /// The project knows better than the name: a `.txt` may be one of its
  /// sources.
  bool? _isDrawing(String filename) {
    final THProjectFileNode? node = _project.nodeByCanonicalPath(filename);

    if (node is TH2FileNode) {
      return true;
    }

    if ((node is THDataFileNode) || (node is THConfigFileNode)) {
      return false;
    }

    final String name = _fileSystem.context.basename(filename).toLowerCase();

    if (name.endsWith(_drawingExtension)) {
      return true;
    }

    return (name.endsWith(_dataExtension) ||
            name.startsWith(mpTherionConfigFileName) ||
            name.endsWith(mpTherionConfigFileExtension))
        ? false
        : null;
  }
}
