// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:math' as math;

import 'package:mapiah/src/auxiliary/mp_interaction_aux.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:material_ui/material_ui.dart';

/// The sizes of the bars around the drawing and the text (app bar, tabs,
/// toolbars and status bar) for the text size of the system or of the page.
///
/// Up to 100 %, they are the fixed sizes of the bars. Above it, they follow
/// the text.
@immutable
class MPBarMetrics {
  /// How many times larger than at 100 % the text is, never below 1.
  final double scale;

  const MPBarMetrics({required this.scale});

  factory MPBarMetrics.of(BuildContext context) =>
      MPBarMetrics(scale: math.max(1, MPInteractionAux.textScaleOf(context)));

  bool get isEnlarged => scale > 1;

  double get iconSize => mpBarIconSize * scale;

  /// The side of a button with an icon of [iconSize].
  double get iconButtonSize => iconSize + mpBarIconButtonPadding;

  double get toolbarHeight => math.max(kToolbarHeight, iconButtonSize);

  /// The narrowest app bar that shows its buttons instead of the
  /// _More actions_ menu. They fit in the fixed width up to 200 %.
  double get expandedActionsMinWidth =>
      mpResponsiveAppBarExpandedActionsMinWidth *
      math.max(1, scale / mpResponsiveAppBarFixedWidthMaxScale);

  double get overflowMenuMinWidth =>
      math.max(mpResponsiveAppBarOverflowMenuMinWidth, iconButtonSize);

  double get tabButtonSize => mpTabButtonSize * scale;

  /// Above 100 %, the whole height of a tab. Up to it, a tab takes a few
  /// pixels from the app bar above.
  double get tabBarHeight => isEnlarged
      ? (tabButtonSize + (2 * (mpTabVerticalMargin + mpTabVerticalPadding)))
      : mpTabBarHeight;

  /// The longest name of a tab in a window [windowWidth] pixels wide: half
  /// of the window at most, and less when the rest of a tab with
  /// [buttonCount] buttons needs it.
  double tabLabelMaxWidth({
    required double windowWidth,
    required int buttonCount,
  }) {
    if (!isEnlarged) {
      return mpTabLabelMaxWidth;
    }

    final double restWidth =
        mpTabFixedWidth +
        (mpTabFileKindIconSize * scale) +
        (buttonCount * tabButtonSize);

    return math.min(
      mpTabLabelMaxWidth * scale,
      math.max(0, math.min(windowWidth / 2, windowWidth - restWidth)),
    );
  }

  /// The height of one line of the status bar.
  double get statusBarLineHeight => mpStatusBarLineHeight * scale;

  /// Whether a status bar [width] pixels wide has two lines. It never
  /// depends on the message, so the drawing doesn't move with it.
  bool isStatusBarSplit(double width) =>
      isEnlarged && (width < (mpStatusBarOneLineMinWidth * scale));

  double statusBarHeight(double width) => math.max(
    mpStatusBarHeight,
    (statusBarLineHeight * (isStatusBarSplit(width) ? 2 : 1)) +
        (2 * mpStatusBarVerticalPadding),
  );

  double get lastUsedIconSize => mpLastUsedButtonIconSize * scale;

  double get lastUsedBarHeight => math.max(
    mpLastUsedBarHeight,
    lastUsedIconSize + mpLastUsedBarVerticalSpace,
  );
}
