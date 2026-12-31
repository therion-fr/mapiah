// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/widgets/mp_bar_metrics.dart';
import 'package:material_ui/material_ui.dart';

/// Places the state buttons ([child]) at the top right of the drawing, in its
/// [Stack].
///
/// With a text above 100 %, the bars take more of the window, and the column
/// of tools at the bottom right can reach these buttons. They then go to the
/// left of that column, when the drawing is wide enough.
class MPStateButtonsPositionWidget extends StatelessWidget {
  final Widget child;

  const MPStateButtonsPositionWidget({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    if (!MPBarMetrics.of(context).isEnlarged) {
      return Positioned(
        top: mpDrawingButtonsMargin,
        right: mpDrawingButtonsMargin,
        child: child,
      );
    }

    return Positioned.fill(
      // In a narrow drawing, the buttons don't go over what is beside it.
      child: ClipRect(
        child: CustomSingleChildLayout(
          delegate: const _MPStateButtonsLayoutDelegate(),
          child: child,
        ),
      ),
    );
  }
}

class _MPStateButtonsLayoutDelegate extends SingleChildLayoutDelegate {
  const _MPStateButtonsLayoutDelegate();

  /// The buttons keep their size in a narrow drawing.
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      const BoxConstraints();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final double right =
        mpDrawingButtonsMargin +
        (_isAside(size, childSize.height)
            ? (mpDrawingToolButtonSize + mpButtonSpace)
            : 0);

    return Offset(size.width - right - childSize.width, mpDrawingButtonsMargin);
  }

  /// Depends on the size of the drawing and on the largest number of buttons,
  /// not on those the mode shows, so the buttons don't move with the mode.
  bool _isAside(Size size, double height) {
    const double toolsHeight =
        (mpDrawingToolButtonCount * (mpDrawingToolButtonSize + mpButtonSpace)) -
        mpButtonSpace;
    final double stackedHeight =
        mpDrawingButtonsMargin +
        height +
        mpButtonSpace +
        toolsHeight +
        mpDrawingButtonsMargin;

    /// The state buttons are always in two rows.
    final double buttonSize = (height - mpButtonSpace) / 2;
    final double asideWidth =
        mpDrawingButtonsMargin +
        ((mpContextButtonsMaxPerRow + mpStateButtonsMaxPerRow) *
            (buttonSize + mpButtonSpace)) +
        mpDrawingToolButtonSize +
        mpButtonSpace +
        mpDrawingButtonsMargin;

    return (size.height < stackedHeight) && (size.width >= asideWidth);
  }

  @override
  bool shouldRelayout(_MPStateButtonsLayoutDelegate oldDelegate) => false;
}
