// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:io' show FileSystemException;

import 'package:mapiah/src/auxiliary/mp_encoding_aux.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/mp_general_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th2_text_edit_controller.dart';
import 'package:mapiah/src/controllers/th_project_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/elements/th_project/th2_file_node.dart';
import 'package:mapiah/src/elements/th_project/th_config_file_node.dart';
import 'package:mapiah/src/elements/th_project/th_data_file_node.dart';
import 'package:mapiah/src/elements/th_project/th_project_file_node.dart';
import 'package:mapiah/src/mp_file_read_write/th_project_parser.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_lines.dart';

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

  /// Shows the lines [targets] of a file and selects what is there: the
  /// characters of the first target in a text, the elements of all of them in
  /// a drawing. With [opens], the file is that of the first target. Without,
  /// it is the one on top or else the first one that has a tab: nothing
  /// happens when none has.
  ///
  /// Calls [beforeShowing] once nothing can fail any more. The control that
  /// shows the lines asks for the focus when [takesFocus].
  Future<void> reveal(
    List<MPUnderockLineTarget> targets, {
    required bool opens,
    required bool takesFocus,
    required void Function() beforeShowing,
  }) async {
    final String? path = opens ? targets.first.file : _openPathOf(targets);

    if ((path == null) ||
        (await open(path, beforeShowing: beforeShowing) != null)) {
      return;
    }

    final String filename = _fileSystem.pathOf(path);
    final List<MPUnderockLineTarget> lines = targets
        .where((MPUnderockLineTarget target) => target.file == path)
        .toList();

    if (_isDrawing(filename) ?? false) {
      await _revealInDrawing(filename, lines, takesFocus: takesFocus);
    } else {
      await _revealInText(filename, lines.first, takesFocus: takesFocus);
    }
  }

  String? _openPathOf(List<MPUnderockLineTarget> targets) {
    final Set<String> paths = targets
        .map((MPUnderockLineTarget target) => target.file)
        .toSet();
    final String? shown = shownPath;

    return paths.contains(shown)
        ? shown
        : paths
              .where(
                (String path) => _general.hasOpenTab(_fileSystem.pathOf(path)),
              )
              .firstOrNull;
  }

  Future<void> _revealInText(
    String filename,
    MPUnderockLineTarget target, {
    required bool takesFocus,
  }) async {
    final THTextEditorController text = _general.getTextEditorController(
      filename,
    );

    if (text.loadState == THTextEditorLoadState.notLoaded) {
      await text.loadFile(filename);
    }

    text.revealRange(
      MPUnderockLineAux.rangeOf(
        written: THProjectParser.readFileContent(
          filename,
          fileSystem: _fileSystem,
        ).content,
        shown: text.content,
        firstLine: target.firstLine,
        lastLine: target.lastLine,
      ),
      requestFocus: takesFocus,
    );
  }

  Future<void> _revealInDrawing(
    String filename,
    List<MPUnderockLineTarget> targets, {
    required bool takesFocus,
  }) async {
    final TH2FileEditController drawing = _general.getTH2FileEditController(
      filename: filename,
    );

    await drawing.load();

    /// Nothing of it can be drawn: its lines only show as a text.
    if (drawing.isBroken) {
      await drawing.enterTextMode();
    }

    final TH2TextEditController? session = drawing.textEditController;

    if (session?.isOpen ?? false) {
      session!.revealRange(
        MPUnderockLineAux.rangeOf(
          written: MPEncodingAux.decode(
            _fileSystem.readAsBytesSync(filename),
            drawing.th2File.encoding,
            escapeInvalidBytes: true,
          ),
          shown: session.content,
          firstLine: targets.first.firstLine,
          lastLine: targets.first.lastLine,
        ),
        requestFocus: takesFocus,
      );

      return;
    }

    final int? lineCount = drawing.diskLineMap?.lineCount;

    if (lineCount == null) {
      return;
    }

    await MPLocator().mpIDEBridgeController.reveal(<String, Object?>{
      'targets': <Map<String, Object?>>[
        for (final MPUnderockLineTarget target in targets)
          <String, Object?>{
            'file': filename,
            'firstLine': MPUnderockLineAux.clampLine(
              target.firstLine,
              lineCount,
            ),
            'lastLine': MPUnderockLineAux.clampLine(target.lastLine, lineCount),
          },
      ],
    });

    if (takesFocus) {
      drawing.activeFocusNode.requestFocus();
    }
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
