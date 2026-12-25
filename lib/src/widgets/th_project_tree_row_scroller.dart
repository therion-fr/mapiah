// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:mapiah/main.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:material_ui/material_ui.dart';

/// Scrolls the list of the project tree to a row when the heights of the rows
/// are not known, as with an enlarged text, whose names take several lines.
///
/// The list only knows the heights of the rows it has built, those near the
/// viewport. So the first jump uses the minimum heights, and the next ones
/// start from the rows built since, at their exact places. A last frame checks
/// the place of the row, as the list may correct its own offsets.
class THProjectTreeRowScroller {
  final ScrollController scrollController;

  /// The key of a widget that has the list, and no other one, inside.
  final GlobalKey viewportKey;

  /// Puts a new list in place of the list, at its start, in the next frame.
  final VoidCallback renewList;

  /// Counts the calls of [scrollTo] and [stop]: only the last one goes on.
  int _run = 0;

  THProjectTreeRowScroller({
    required this.scrollController,
    required this.viewportKey,
    required this.renewList,
  });

  void stop() {
    _run++;
  }

  /// Scrolls, over some frames, to the item that [indexOf] gives, or not at
  /// all when it is negative. Call it after a frame, never during a build.
  ///
  /// [minimumExtentOf] gives the sum of the minimum heights of the items from
  /// `from` to `to`, without the latter. The scroll stops when [canContinue] is
  /// false. With [isAlignedToTop], the item goes to the top of the viewport.
  /// Without it, the list scrolls as little as needed: the item goes to the top
  /// when it was above the viewport, to the bottom when it was below.
  void scrollTo({
    required int Function() indexOf,
    required double Function(int from, int to) minimumExtentOf,
    required bool Function() canContinue,
    bool? isAlignedToTop,
  }) {
    final int run = ++_run;
    bool? alignsTop = isAlignedToTop;

    /// The first item built at the previous jump, and its offset.
    int? knownIndex;
    double knownOffset = 0;

    void step(int jumpCount) {
      if ((run != _run) || !scrollController.hasClients || !canContinue()) {
        return;
      }

      final int index = indexOf();
      final RenderSliverMultiBoxAdaptor? list = _renderList();
      final RenderBox? first = list?.firstChild;
      final RenderBox? last = list?.lastChild;

      if ((index < 0) || (list == null) || (first == null) || (last == null)) {
        return;
      }

      final ScrollPosition position = scrollController.position;
      final int firstIndex = list.indexOf(first);
      final int lastIndex = list.indexOf(last);
      final double firstOffset = _offsetToReveal(first, isTop: true);

      /// The mean height of the items the last jump went over: the row is
      /// near them, or among them when the jump went too far.
      final double meanExtent =
          ((knownIndex == null) || (knownIndex == firstIndex))
          ? 0
          : (firstOffset - knownOffset) / (firstIndex - knownIndex!);

      double extentOf(int from, int to) =>
          math.max(minimumExtentOf(from, to), meanExtent * (to - from));

      void goOn() {
        WidgetsBinding.instance.addPostFrameCallback(
          (Duration _) => step(jumpCount + 1),
        );
        WidgetsBinding.instance.scheduleFrame();
      }

      bool isLastJump() {
        if (jumpCount < mpProjectTreeMaxScrollJumps) {
          return false;
        }

        mpLocator.mpLog.w(
          'Project tree: row $index not reached after $jumpCount jumps.',
        );

        return true;
      }

      final double target;

      if (index < firstIndex) {
        alignsTop ??= true;
        target = firstOffset - extentOf(index, firstIndex);

        /// The rows above got higher since the list built them, as after a
        /// change of its width: there is not enough room for them. The list
        /// would then find its start only a row at a time.
        if ((target <= position.minScrollExtent) &&
            (firstOffset <
                (minimumExtentOf(0, firstIndex) -
                    mpProjectTreeScrollOffsetTolerance))) {
          if (!isLastJump()) {
            knownIndex = null;
            renewList();
            goOn();
          }

          return;
        }
      } else if (index > lastIndex) {
        alignsTop ??= false;
        target =
            _offsetToReveal(last, isTop: false) +
            extentOf(lastIndex + 1, index + 1);
      } else {
        final RenderBox item = _childAt(list, index);
        final double topOffset = _offsetToReveal(item, isTop: true);
        final double bottomOffset = _offsetToReveal(item, isTop: false);

        if (alignsTop == null) {
          if (topOffset < position.pixels) {
            alignsTop = true;
          } else if (bottomOffset > position.pixels) {
            alignsTop = false;
          } else {
            return;
          }
        }

        /// The start of a name matters more than its end when the viewport is
        /// too low for the whole row.
        target = alignsTop! ? topOffset : math.min(topOffset, bottomOffset);
      }

      final double clamped = target
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();

      if ((clamped - position.pixels).abs() <
          mpProjectTreeScrollOffsetTolerance) {
        return;
      }

      if (isLastJump()) {
        return;
      }

      knownIndex = firstIndex;
      knownOffset = firstOffset;
      scrollController.jumpTo(clamped);
      goOn();
    }

    step(0);
  }

  /// The index of the first item the viewport shows; null before the first
  /// layout and for an empty list.
  int? firstVisibleIndex() {
    final RenderSliverMultiBoxAdaptor? list = _renderList();

    if ((list == null) || (list.geometry == null)) {
      return null;
    }

    for (
      RenderBox? child = list.firstChild;
      child != null;
      child = list.childAfter(child)
    ) {
      final double? offset = list.childScrollOffset(child);

      if ((offset != null) &&
          (offset + child.size.height > list.constraints.scrollOffset)) {
        return list.indexOf(child);
      }
    }

    return null;
  }

  static RenderBox _childAt(RenderSliverMultiBoxAdaptor list, int index) {
    RenderBox child = list.firstChild!;

    while (list.indexOf(child) < index) {
      child = list.childAfter(child)!;
    }

    return child;
  }

  static double _offsetToReveal(RenderBox item, {required bool isTop}) =>
      RenderAbstractViewport.of(item)
          .getOffsetToReveal(item, isTop ? 0 : 1)
          .offset;

  RenderSliverMultiBoxAdaptor? _renderList() {
    RenderSliverMultiBoxAdaptor? list;

    void visit(RenderObject child) {
      if (child is RenderSliverMultiBoxAdaptor) {
        list = child;
      } else if (list == null) {
        child.visitChildren(visit);
      }
    }

    viewportKey.currentContext?.findRenderObject()?.visitChildren(visit);

    return list;
  }
}
