// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/widgets/mp_bar_metrics.dart';
import 'package:mapiah/src/widgets/mp_drawing_buttons_layout.dart';
import 'package:mapiah/src/widgets/mp_drawing_buttons_layout_builder.dart';
import 'package:material_ui/material_ui.dart';

/// Places the state buttons at the top of the drawing, in its [Stack].
///
/// Up to 100 %, they are in two rows at the top right. With a larger text, the
/// drawing can be too small for that: [MPDrawingButtonsLayout] tells their
/// place.
class MPStateButtonsPositionWidget extends StatelessWidget {
  /// The buttons of the two rows, with null for each one that the mode hides.
  final List<List<Widget?>> rows;

  /// The key of the group of buttons.
  final Key? groupKey;

  const MPStateButtonsPositionWidget({
    required this.rows,
    this.groupKey,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    if (!MPBarMetrics.of(context).isEnlarged) {
      return Positioned(
        top: mpDrawingButtonsMargin,
        right: mpDrawingButtonsMargin,
        child: _buildUsualRows(),
      );
    }

    return MPDrawingButtonsLayoutBuilder(
      builder: (BuildContext context, MPDrawingButtonsLayout layout) {
        final Rect rect = layout.stateRect;

        return (layout.statePlacement == MPStateButtonsPlacement.grid)
            ? Positioned(
                top: rect.top,
                left: rect.left,
                child: _buildGrid(layout),
              )
            : Positioned(
                top: rect.top,
                right: layout.drawingSize.width - rect.right,
                child: _buildUsualRows(),
              );
      },
    );
  }

  Widget _buildUsualRows() {
    return Column(
      key: groupKey,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: mpButtonSpace,
      children: <Widget>[
        for (final List<Widget?> row in rows)
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: mpButtonSpace,
            children: row.nonNulls.toList(),
          ),
      ],
    );
  }

  /// The buttons in the same order, in more rows. A hidden button leaves its
  /// place empty, so the others don't move with the mode.
  Widget _buildGrid(MPDrawingButtonsLayout layout) {
    final List<Widget?> buttons = rows
        .expand((List<Widget?> row) => row)
        .toList();
    final List<Widget> gridRows = <Widget>[];
    int start = 0;

    assert(buttons.length == mpStateButtonCount);

    for (final int count in layout.stateGridRows) {
      gridRows.add(
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: mpButtonSpace,
          children: <Widget>[
            for (final Widget? button in buttons.sublist(start, start + count))
              button ?? SizedBox.square(dimension: layout.buttonSize),
          ],
        ),
      );
      start += count;
    }

    return Column(
      key: groupKey,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: mpButtonSpace,
      children: gridRows,
    );
  }
}
