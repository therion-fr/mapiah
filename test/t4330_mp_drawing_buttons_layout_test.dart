// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/widgets/mp_drawing_buttons_layout.dart';
import 'package:mapiah/src/widgets/th2_file_edit_state_context_fabs/add_element_panel.dart';
import 'package:mapiah/src/widgets/th2_file_edit_state_context_fabs/empty_selection_panel.dart';
import 'package:mapiah/src/widgets/th2_file_edit_state_context_fabs/image_operation_panel.dart';
import 'package:mapiah/src/widgets/th2_file_edit_state_context_fabs/non_empty_selection_panel.dart';
import 'package:mapiah/src/widgets/th2_file_edit_state_context_fabs/single_line_panel.dart';

const double _small = 40;
const double _large = 48;

/// The buttons without a selection, and the most there are with one.
const List<int> _fewRows = TH2FileEditEmptySelectionContextFABsPanel.buttonRows;
const List<int> _manyRows =
    TH2FileEditNonEmptySelectionContextFABsPanel.buttonRows;

MPDrawingButtonsLayout _layout(
  double width,
  double height, {
  double buttonSize = _large,
}) => MPDrawingButtonsLayout(
  drawingSize: Size(width, height),
  buttonSize: buttonSize,
);

/// The places of the state buttons.
List<Rect> _stateButtons(MPDrawingButtonsLayout layout) {
  final double step = layout.buttonSize + 8;
  final Rect group = layout.stateRect;
  final bool isGrid = layout.statePlacement == MPStateButtonsPlacement.grid;

  return <Rect>[
    for (final (int row, int count)
        in (isGrid ? layout.stateGridRows : <int>[4, 5]).indexed)
      for (int column = 0; column < count; column++)
        Offset(
              isGrid
                  ? (group.left + (column * step))
                  : (group.right - layout.buttonSize - (column * step)),
              group.top + (row * step),
            ) &
            Size.square(layout.buttonSize),
  ];
}

void main() {
  for (final (double width, double height, double size, Object placement)
      in <(double, double, double, Object)>[
        // Room for all.
        (954, 510, _large, MPStateButtonsPlacement.right),
        (416, 456, _large, MPStateButtonsPlacement.right),
        (360, 440, _small, MPStateButtonsPlacement.right),
        // Too low.
        (714, 400, _large, MPStateButtonsPlacement.besideTools),
        (568, 400, _large, MPStateButtonsPlacement.besideTools),
        (480, 455, _large, MPStateButtonsPlacement.besideTools),
        (424, 439, _small, MPStateButtonsPlacement.besideTools),
        // Too low and too narrow.
        (479, 455, _large, MPStateButtonsPlacement.grid),
        (423, 439, _small, MPStateButtonsPlacement.grid),
        // Too narrow.
        (415, 900, _large, MPStateButtonsPlacement.grid),
        (240, 400, _large, MPStateButtonsPlacement.grid),
      ]) {
    test('the state buttons of $size pixels in $width x $height', () {
      expect(
        _layout(width, height, buttonSize: size).statePlacement,
        placement,
      );
    });
  }

  test('the rows of the grid go over the tools, then stop beside them', () {
    expect(_layout(240, 400).stateGridRows, <int>[3, 2, 2, 2]);
    expect(_layout(240, 451).stateGridRows, <int>[3, 2, 2, 2]);
    expect(_layout(240, 700).stateGridRows, <int>[3, 3, 3]);
    expect(_layout(240, 400, buttonSize: _small).stateGridRows, <int>[4, 3, 2]);
    expect(_layout(474, 288).stateGridRows, <int>[6, 3]);
  });

  test('the context buttons keep their usual place while it is clear', () {
    expect(_layout(954, 510).isContextAtUsualPlace(_manyRows), isTrue);
    // Over the state buttons, over the tools, then too low.
    expect(_layout(527, 456).isContextAtUsualPlace(_manyRows), isFalse);
    expect(_layout(535, 900).isContextAtUsualPlace(<int>[1, 1, 1, 8]), isTrue);
    expect(_layout(535, 500).isContextAtUsualPlace(<int>[1, 1, 1, 8]), isFalse);
    expect(_layout(954, 399).isContextAtUsualPlace(_manyRows), isFalse);
    expect(_layout(954, 400).isContextAtUsualPlace(_manyRows), isTrue);
    expect(_layout(568, 400).isContextAtUsualPlace(_fewRows), isTrue);
    expect(_layout(568, 400).isContextAtUsualPlace(_manyRows), isFalse);
  });

  test('the groups never meet in a drawing of 240 x 400 pixels or more', () {
    for (final double size in <double>[_small, _large]) {
      for (double width = 240; width <= 900; width += 7) {
        for (double height = 400; height <= 900; height += 9) {
          final MPDrawingButtonsLayout layout = _layout(
            width,
            height,
            buttonSize: size,
          );
          final String reason = '$size in $width x $height';
          final Rect drawing = Offset.zero & layout.drawingSize;
          final List<Rect> others = <Rect>[
            ..._stateButtons(layout),
            layout.toolsRect,
          ];

          expect(others, hasLength(10), reason: reason);
          for (final (int index, Rect rect) in others.indexed) {
            expect(drawing.expandToInclude(rect), drawing, reason: reason);
            for (final Rect other in others.skip(index + 1)) {
              expect(rect.overlaps(other), isFalse, reason: reason);
            }
          }
          if (layout.isContextAtUsualPlace(_manyRows)) {
            continue;
          }

          final Rect zone = layout.contextZone;

          expect(drawing.expandToInclude(zone), drawing, reason: reason);
          for (final Rect other in others) {
            expect(zone.overlaps(other), isFalse, reason: reason);
          }
          // Without a selection, nothing scrolls.
          expect(
            zone.size.width >= (2 * (size + 8)) &&
                zone.size.height >= (2 * (size + 8)),
            isTrue,
            reason: reason,
          );
        }
      }
    }
  });

  test('a tiny drawing still has a place for each group', () {
    for (final Size size in const <Size>[
      Size.zero,
      Size(60, 60),
      Size(9, 900),
    ]) {
      final MPDrawingButtonsLayout layout = _layout(size.width, size.height);

      expect(layout.stateGridRows.reduce((int a, int b) => a + b), 9);
      expect(layout.contextZone.width, greaterThanOrEqualTo(56));
      expect(layout.contextZone.height, greaterThanOrEqualTo(56));
    }
  });

  test('the rows without a selection have at most two buttons', () {
    for (final List<int> rows in <List<int>>[
      _fewRows,
      TH2FileEditAddElementContextFABsPanel.buttonRows,
      TH2FileEditImageOperationContextFABsPanel.buttonRows,
    ]) {
      expect(rows.length, lessThanOrEqualTo(2));
      expect(rows.reduce(math.max), lessThanOrEqualTo(2));
    }
    expect(
      TH2FileEditSingleLineContextFABsPanel.buttonRows.reduce(math.max),
      lessThanOrEqualTo(_manyRows.reduce(math.max)),
    );
  });
}
