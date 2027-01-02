// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:ui' show Offset;

import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/auxiliary/mp_replaced_drawing_aux.dart';
import 'package:mapiah/src/controllers/mp_general_controller.dart';
import 'package:mapiah/src/controllers/mp_workspace_window_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th2_text_edit_controller.dart';
import 'package:mapiah/src/controllers/th_project_controller.dart';
import 'package:mapiah/src/controllers/th_project_tree_ui_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/elements/th_project/th_project_file_node.dart';
import 'package:mobx/mobx.dart';

/// Follows a file that has a new name: its tab stays at its place, and shows
/// what it showed.
abstract final class MPUnderockMovedEditor {
  static MPGeneralController get _general => MPLocator().mpGeneralController;

  static THProjectController get _project => MPLocator().thProjectController;

  static THProjectTreeUIController get _tree =>
      MPLocator().thProjectTreeUIController;

  /// Gives the tab of the file [from], if it has one, to the file [to], with a
  /// new editor: the old one keeps the old name. Call it once the file is
  /// under its new name in memory. The function it returns must be called once
  /// the project is read again.
  static Future<void> Function() move({
    required String from,
    required String to,
  }) {
    final TH2FileEditController? drawing = _general
        .getTH2FileEditControllerIfExists(from);
    final TH2TextEditController? drawingText = drawing?.textEditController;
    final int? line = (drawing == null)
        ? _general.getTextEditorControllerIfExists(from)?.cursorLine
        : ((drawingText?.isOpen ?? false) ? drawingText!.cursorLine : null);
    final ({Offset center, double scale})? view =
        ((drawing == null) || drawing.canvasScaleTranslationUndefined)
        ? null
        : (
            center: Offset(drawing.canvasCenterX, drawing.canvasCenterY),
            scale: drawing.canvasScale,
          );
    final bool isSelected =
        _project.activeSelectedNodeId == _project.nodeByCanonicalPath(from)?.id;
    final MPWorkspaceWindowController? window = _general.windowForFile(from);

    void replace() => runInAction(() {
      _moveExpandedRows(from: from, to: to);

      if (window == null) {
        return;
      }

      _general
        ..renameFileController(oldFilename: from, newFilename: to)
        ..removeFileController(filename: to);

      if (drawing == null) {
        _general.getTextEditorController(to);
      } else {
        final TH2FileEditController newDrawing = _general
            .getTH2FileEditController(filename: to);

        /// Before its first layout.
        if (view != null) {
          newDrawing.setCanvasView(center: view.center, scale: view.scale);
        }
      }

      /// The tabs observe their order, not their editors.
      _general.reorderFileTabs(window.openFileOrder.toList(), window: window);
    });

    /// The message about the new name says what an option window loses.
    MPReplacedDrawingAux.replace(
      drawing,
      newFilename: to,
      replace: replace,
      showsNotice: false,
    );

    return () async {
      if (isSelected) {
        final THProjectFileNode? node = _project.nodeByCanonicalPath(to);

        _project.selectNode(
          node?.id ??
              MPLocator().thProjectUnincludedFilesController
                  .rowIdForFileOutsideTree(to),
        );
      }

      if (window != null) {
        await _load(to, isDrawing: drawing != null, line: line);
      }
    };
  }

  /// Loads the new editor of [filename], and shows [line] in its text.
  static Future<void> _load(
    String filename, {
    required bool isDrawing,
    required int? line,
  }) async {
    if (isDrawing) {
      final TH2FileEditController? drawing = _general
          .getTH2FileEditControllerIfExists(filename);

      await drawing?.load();

      if (line != null) {
        await drawing?.enterTextMode();
        drawing?.textEditController?.scrollToLine(line);
      }

      return;
    }

    final THTextEditorController? text = _general
        .getTextEditorControllerIfExists(filename);

    if (text?.loadState == THTextEditorLoadState.notLoaded) {
      await text?.loadFile(filename);
    }

    if (line != null) {
      text?.scrollToLine(line);
    }
  }

  /// The ids of the rows of a file have its path: `file:<path>`, or
  /// `survey:<path>:<line>`.
  static void _moveExpandedRows({required String from, required String to}) {
    for (final Set<String> expandedIds in <Set<String>>[
      _tree.expandedNodeIds,
      _tree.expandedNodeIdsByFolder,
    ]) {
      for (final String id in expandedIds.toList()) {
        final int start = id.indexOf(':') + 1;
        final String place = id.substring(start);

        if ((place == from) || place.startsWith('$from:')) {
          expandedIds
            ..remove(id)
            ..add(
              '${id.substring(0, start)}$to${place.substring(from.length)}',
            );
        }
      }
    }
  }
}
