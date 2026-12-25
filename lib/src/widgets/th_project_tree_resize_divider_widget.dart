// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/mp_workspace_window_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mapiah/src/widgets/mp_workspace_window_scope.dart';
import 'package:mapiah/src/widgets/th_project_tree_row_shell_widget.dart';

/// Draggable splitter between the project-tree sidebar and the tab workspace.
class THProjectTreeResizeDividerWidget extends StatelessWidget {
  /// The sidebar's width as shown: wider than its own with a text above
  /// 100 %, narrower in a narrow window. A drag starts from it. Null for the
  /// sidebar's own width with the scale of the text.
  final double? shownSidebarWidth;

  const THProjectTreeResizeDividerWidget({super.key, this.shownSidebarWidth});

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final double scale = THProjectTreeMetrics.of(context).scale;

    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        key: const ValueKey('THProjectTreeResizeDivider'),
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (DragUpdateDetails details) {
          final MPWorkspaceWindowController window = MPWorkspaceWindowScope.of(
            context,
            listen: false,
          );

          window.setSidebarWidth(
            ((shownSidebarWidth ?? (window.sidebarWidth * scale)) +
                    details.delta.dx) /
                scale,
          );
        },
        onDoubleTap: () {
          MPWorkspaceWindowScope.of(context, listen: false).setSidebarCollapsed(
            !MPWorkspaceWindowScope.of(
              context,
              listen: false,
            ).isSidebarCollapsed,
          );
        },
        child: SizedBox(
          width: mpProjectTreeResizeDividerWidth,
          child: Center(
            child: Container(width: 1, color: colorScheme.outlineVariant),
          ),
        ),
      ),
    );
  }
}
