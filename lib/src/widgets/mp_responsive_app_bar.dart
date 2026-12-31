// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/widgets/mp_bar_icons_widget.dart';
import 'package:mapiah/src/widgets/mp_bar_metrics.dart';
import 'package:material_ui/material_ui.dart';

class MPResponsiveAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  final Widget? title;
  final List<Widget> expandedActions;
  final Widget compactAction;
  final PreferredSizeWidget? bottom;
  final bool automaticallyImplyLeading;
  final double elevation;

  /// A parameter, as [preferredSize] has no context to read them from.
  final MPBarMetrics metrics;

  const MPResponsiveAppBar({
    required this.expandedActions,
    required this.compactAction,
    required this.metrics,
    this.title,
    this.bottom,
    this.automaticallyImplyLeading = true,
    this.elevation = 0,
    super.key,
  });

  @override
  Size get preferredSize => Size.fromHeight(
    metrics.toolbarHeight + (bottom?.preferredSize.height ?? 0),
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double appBarWidth = constraints.maxWidth;
        final List<Widget> actions;

        if (appBarWidth < metrics.overflowMenuMinWidth) {
          actions = <Widget>[];
        } else if (appBarWidth < metrics.expandedActionsMinWidth) {
          actions = <Widget>[compactAction];
        } else {
          actions = expandedActions;
        }

        return AppBar(
          automaticallyImplyLeading: automaticallyImplyLeading,
          elevation: elevation,
          toolbarHeight: metrics.toolbarHeight,
          title: title,
          actions: <Widget>[
            for (final Widget action in actions)
              MPBarIconsWidget(child: action),
          ],
          bottom: bottom,
        );
      },
    );
  }
}
