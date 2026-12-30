// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/mp_general_controller.dart';
import 'package:mapiah/src/controllers/mp_workspace_window_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/widgets/mp_option_not_applied_notice.dart';

/// What the person needs to know and to have when the drawing under an open
/// option window gives its place to a new one.
abstract final class MPReplacedDrawingAux {
  /// Calls [replace], which removes the controller of [drawing], and so its
  /// overlay windows, and registers a new one at [newFilename]. When one of
  /// them was open, the new drawing gets the keyboard focus. When what was
  /// entered in it is lost, a message says it, unless [showsNotice] is false:
  /// the caller then says it.
  static void replace(
    TH2FileEditController? drawing, {
    required String newFilename,
    required void Function() replace,
    bool showsNotice = true,
  }) {
    final bool hasOverlayWindow =
        drawing?.overlayWindowController.overlayWindows.isNotEmpty ?? false;
    final bool hasOptionWithOK =
        drawing?.overlayWindowController.isOptionWithOKShown ?? false;

    replace();

    if (hasOverlayWindow) {
      final MPGeneralController general = MPLocator().mpGeneralController;
      final MPWorkspaceWindowController? window = general.windowForFile(
        newFilename,
      );

      if (window?.activeFilename == newFilename) {
        window?.requestTabFocus();
      }
    }

    if (hasOptionWithOK && showsNotice) {
      MPOptionNotAppliedNotice.show(
        filename: newFilename,
        cause: MPOptionNotAppliedCause.drawingReadAgain,
      );
    }
  }
}
