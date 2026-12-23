// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/auxiliary/mp_directory_aux.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/mp_general_controller.dart';
import 'package:mapiah/src/controllers/mp_workspace_window_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th2_text_edit_controller.dart';
import 'package:mapiah/src/controllers/th_project_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/elements/th_element.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_draft_saver.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';

/// The server did not give the files again.
class MPUnderockReloadException implements Exception {
  final MPUnderockResult<void> failure;

  const MPUnderockReloadException(this.failure);

  @override
  String toString() => 'MPUnderockReloadException: $failure';
}

/// Reads the files of the draft again after they changed on the server
/// (T-PMW-18), then shows them in the tabs that are open.
///
/// Only the files that changed are read again, not the whole project as
/// `THProjectController.reloadProject` does: that one drops every change that
/// is not saved, in every file, and closes the tabs.
class MPUnderockReload {
  final MPUnderockFileSystem _fileSystem;

  final MPUnderockDraftSaver _saver;

  /// Called with the paths of the files whose tab is closed, as they are not
  /// in the draft any more.
  final void Function(List<String> paths) _onTabsClosed;

  /// Completes when no gesture of the person is under way.
  final Future<void> Function() _waitForGesture;

  MPUnderockReload({
    required MPUnderockFileSystem fileSystem,
    required MPUnderockDraftSaver saver,
    required void Function(List<String> paths) onTabsClosed,
    required Future<void> Function() waitForGesture,
  }) : _fileSystem = fileSystem,
       _saver = saver,
       _onTabsClosed = onTabsClosed,
       _waitForGesture = waitForGesture;

  MPGeneralController get _general => MPLocator().mpGeneralController;

  THProjectController get _project => MPLocator().thProjectController;

  /// Reads the files at the paths [files] again, or all of them when it is
  /// `null`.
  ///
  /// A text that is not on the server is kept, and still says which text of
  /// the server it replaces: a conflict stays one. With [discards], it is
  /// given up, even when the server does not answer.
  ///
  /// The editors take the new texts in the same step as the files: a change is
  /// either made before, and kept as above, or made in the new text.
  ///
  /// It throws an [MPUnderockReloadException] when the server does not give
  /// the files.
  Future<void> run({Set<String>? files, required bool discards}) =>
      _saver.runAlone(() async {
        final MPUnderockFileChanges changes;

        try {
          await _fileSystem.queue.hold();
          changes = await _fileSystem.refresh(
            files: files,
            discards: discards,
            waitForGesture: _waitForGesture,
            modifiedPaths: () =>
                _saver.modifiedFilenames.map(_fileSystem.serverPathOf).toSet(),
          );
          await _show(changes);
        } finally {
          _fileSystem.endRefresh();
          _fileSystem.queue.release();
        }

        final MPUnderockResult<void>? failure = changes.failure;

        if (failure != null) {
          throw MPUnderockReloadException(failure);
        }

        /// The update of the draft is over, or the person logged in again.
        _fileSystem.queue.resume();
      });

  /// Nothing may wait before every editor has its new text or is closed.
  Future<void> _show(MPUnderockFileChanges changes) async {
    final Set<String> changed = changes.changed.map(_fileSystem.pathOf).toSet();
    final Set<String> removed = changes.removed.map(_fileSystem.pathOf).toSet();

    if (changed.isEmpty && removed.isEmpty) {
      return;
    }

    final List<Future<void>> drawings = _reloadDrawings(
      changed: changed,
      removed: removed,
    );

    final Future<void> parsing = _project.rereadFiles(<String>{
      ...changed,
      ...removed,
    });

    for (final THTextEditorController text in _textsOf(changed)) {
      text.takeTextOnDisk();
    }

    _closeTabs(removed);

    /// Here the person can write again.
    await parsing;
    await Future.wait(drawings);

    for (final THTextEditorController text in _textsOf(changed)) {
      await _followProject(text);
    }

    await MPLocator().thProjectUnincludedFilesController.refresh();
  }

  /// Replaces at once the drawings that changed, and those that show a file
  /// that did: no old drawing can be written after this call.
  List<Future<void>> _reloadDrawings({
    required Set<String> changed,
    required Set<String> removed,
  }) {
    final Set<String> all = <String>{...changed, ...removed};
    final Set<String> modified = _saver.modifiedFilenames;

    return <Future<void>>[
      for (final TH2FileEditController drawing
          in _general.th2FileEditControllers)
        if (!removed.contains(drawing.filename) &&
            (changed.contains(drawing.filename) ||
                (!modified.contains(drawing.filename) &&
                    _imagesOf(drawing).any(all.contains))))
          _reloadDrawing(drawing),
    ];
  }

  static Iterable<String> _imagesOf(TH2FileEditController drawing) =>
      drawing.th2File.getImages().map(
        (MPRuntimeImageInsertConfigMixin image) =>
            MPDirectoryAux.getResolvedPath(drawing.filename, image.filename),
      );

  Future<void> _reloadDrawing(TH2FileEditController drawing) async {
    final String filename = drawing.filename;
    final TH2TextEditController? text = drawing.textEditController;
    final int? cursorLine = (text?.isOpen ?? false) ? text!.cursorLine : null;

    await MPLocator().mpIDEBridgeController.reloadKeepingView(filename);

    if (cursorLine == null) {
      return;
    }

    final TH2FileEditController? reloaded = _general
        .getTH2FileEditControllerIfExists(filename);

    await reloaded?.enterTextMode();
    reloaded?.textEditController?.scrollToLine(cursorLine);
  }

  /// The open texts of the files [filenames].
  List<THTextEditorController> _textsOf(Set<String> filenames) =>
      <THTextEditorController>[
        for (final String filename in _general.allOpenFiles)
          if (filenames.contains(filename))
            ?_general.getTextEditorControllerIfExists(filename),
      ];

  /// Makes [text] an editor of the project, or not any more, as the project
  /// reads its file or not now. It keeps what is typed since it was read.
  Future<void> _followProject(THTextEditorController text) async {
    final String filename = text.canonicalPath;
    final bool isInProject = _project
        .textContentSnapshot(filename)
        .isProjectTracked;

    if (text.isProjectBound == isInProject) {
      return;
    }

    final String? typed = text.isDirty ? text.content : null;

    if (isInProject) {
      text.takeTextOnDisk();

      if (typed != null) {
        text.setContent(typed);
      }

      return;
    }

    /// An editor of the project can't show a file that left it.
    _replaceText(filename);

    if (typed == null) {
      return;
    }

    final THTextEditorController newText = _general.getTextEditorController(
      filename,
    );

    /// It has nothing to wait for: the file is in memory.
    await newText.loadFile(filename);
    newText.setContent(typed);
    _project.dropEdits(<String>{filename});
  }

  /// Gives a new editor to the tab of [filename], which stays at its place.
  void _replaceText(String filename) {
    final MPWorkspaceWindowController? window = _general.windowForFile(
      filename,
    );

    _general
      ..removeFileController(filename: filename)
      ..getTextEditorController(filename);

    /// The tabs observe their order, not their editors.
    if (window != null) {
      _general.reorderFileTabs(window.openFileOrder.toList(), window: window);
    }
  }

  void _closeTabs(Set<String> removed) {
    final List<String> closed = <String>[
      for (final String filename in _general.allOpenFiles)
        if (removed.contains(filename)) filename,
    ];

    for (final String filename in closed) {
      _general.removeFileTab(filename: filename);
    }

    /// A drawing can be loaded without a tab.
    for (final String filename in removed) {
      _general.removeFileController(filename: filename);
    }

    if (closed.isNotEmpty) {
      _onTabsClosed(closed.map(_fileSystem.serverPathOf).toList());
    }
  }
}
