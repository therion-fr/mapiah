// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mapiah/src/constants/mp_constants.dart';

/// Where the state buttons are over the drawing.
enum MPStateButtonsPlacement {
  /// In two rows at the top right, as with a text up to 100 %.
  right,

  /// In two rows, at the left of the column of tools.
  besideTools,

  /// In as many rows as needed, from the top left.
  grid,
}

/// The places of the round buttons over a drawing with a text above 100 %,
/// where the bars leave less room to the drawing.
///
/// The state buttons take the first placement that has room for them beside
/// the tools and the few context buttons without a selection. It depends on the
/// size of the drawing alone, so these buttons don't move with the mode.
///
/// The context buttons keep their usual place when they are clear of the
/// others there. Otherwise they go in [contextZone], where they scroll.
@immutable
class MPDrawingButtonsLayout {
  final Size drawingSize;

  /// The side of a state or context button.
  final double buttonSize;

  const MPDrawingButtonsLayout({
    required this.drawingSize,
    required this.buttonSize,
  }) : assert(buttonSize > 0);

  /// From the start of a button to the start of the next one.
  double get _step => buttonSize + mpButtonSpace;

  /// The column of tools, always at the bottom right.
  Rect get toolsRect {
    const double height =
        (mpDrawingToolButtonCount * (mpDrawingToolButtonSize + mpButtonSpace)) -
        mpButtonSpace;

    return Rect.fromLTWH(
      drawingSize.width - mpDrawingButtonsMargin - mpDrawingToolButtonSize,
      drawingSize.height - mpDrawingButtonsMargin - height,
      mpDrawingToolButtonSize,
      height,
    );
  }

  MPStateButtonsPlacement get statePlacement {
    final Rect right = _stateRowsRect(MPStateButtonsPlacement.right);

    if (((right.bottom + mpButtonSpace) <= toolsRect.top) &&
        _isContextClearOf(mpFewContextButtonRows, right)) {
      return MPStateButtonsPlacement.right;
    }

    final Rect besideTools = _stateRowsRect(
      MPStateButtonsPlacement.besideTools,
    );

    return _isContextClearOf(mpFewContextButtonRows, besideTools)
        ? MPStateButtonsPlacement.besideTools
        : MPStateButtonsPlacement.grid;
  }

  /// The place of the state buttons.
  Rect get stateRect {
    final MPStateButtonsPlacement placement = statePlacement;

    if (placement != MPStateButtonsPlacement.grid) {
      return _stateRowsRect(placement);
    }

    final List<int> rows = stateGridRows;

    return Rect.fromLTWH(
      _gridLeft,
      mpDrawingButtonsMargin,
      (rows.reduce(math.max) * _step) - mpButtonSpace,
      (rows.length * _step) - mpButtonSpace,
    );
  }

  /// How many state buttons are in each row of the grid. A row above the tools
  /// goes over them, and the others stop at their left.
  List<int> get stateGridRows {
    final List<int> rows = <int>[];
    int remaining = mpStateButtonCount;

    while (remaining > 0) {
      final double bottom =
          mpDrawingButtonsMargin + (rows.length * _step) + buttonSize;
      final double right = ((bottom + mpButtonSpace) <= toolsRect.top)
          ? toolsRect.right
          : (toolsRect.left - mpButtonSpace);
      final int room = (right - _gridLeft + mpButtonSpace) ~/ _step;
      final int count = room.clamp(1, remaining);

      rows.add(count);
      remaining -= count;
    }

    return rows;
  }

  /// Whether the context buttons, [rows] of so many buttons, are whole and
  /// clear of the others at their usual place, at the top left.
  bool isContextAtUsualPlace(List<int> rows) {
    final double bottom =
        mpDrawingButtonsMargin + (rows.length * _step) - mpButtonSpace;

    return (bottom <= drawingSize.height) &&
        _isContextClearOf(rows, stateRect) &&
        _isContextClearOf(rows, toolsRect);
  }

  /// The room of the context buttons that can't have their usual place: below
  /// the state buttons and at the left of the tools. In a drawing too low for
  /// all, it keeps the height of a button.
  Rect get contextZone {
    final double bottom = drawingSize.height - mpDrawingButtonsMargin;
    final double right = math.max(
      mpDrawingButtonsMargin + _step,
      toolsRect.left - mpButtonSpace,
    );

    return Rect.fromLTRB(
      mpDrawingButtonsMargin,
      math.min(stateRect.bottom + mpButtonSpace, bottom - _step),
      right,
      bottom,
    );
  }

  /// The grid is in line with the context buttons, which have a space at their
  /// left.
  double get _gridLeft => mpDrawingButtonsMargin + mpButtonSpace;

  /// The two usual rows of the state buttons, at the right or beside the tools.
  Rect _stateRowsRect(MPStateButtonsPlacement placement) {
    assert(placement != MPStateButtonsPlacement.grid);

    final double width = (mpStateButtonsMaxPerRow * _step) - mpButtonSpace;
    final double right = (placement == MPStateButtonsPlacement.right)
        ? toolsRect.right
        : (toolsRect.left - mpButtonSpace);

    return Rect.fromLTWH(
      right - width,
      mpDrawingButtonsMargin,
      width,
      (2 * _step) - mpButtonSpace,
    );
  }

  /// Whether no row of the context buttons at their usual place is over
  /// [other].
  bool _isContextClearOf(List<int> rows, Rect other) {
    for (final (int index, int buttonCount) in rows.indexed) {
      final Rect row = Rect.fromLTWH(
        mpDrawingButtonsMargin,
        mpDrawingButtonsMargin + (index * _step),
        buttonCount * _step,
        buttonSize,
      );

      if (row.overlaps(other)) {
        return false;
      }
    }

    return true;
  }
}
