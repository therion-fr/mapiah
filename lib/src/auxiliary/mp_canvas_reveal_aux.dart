// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:math' as math;

import 'package:mapiah/src/auxiliary/mp_numeric_aux.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:material_ui/material_ui.dart';

/// The canvas center and scale that reveal a target.
class MPCanvasRevealResult {
  final Offset center;
  final double scale;

  const MPCanvasRevealResult({required this.center, required this.scale});
}

/// Moves the view to show a target: pans as little as possible, and zooms
/// out only when the target doesn't fit at the current scale. Never zooms
/// in.
class MPCanvasRevealAux {
  /// The new center and scale that show [target], or `null` when [target] is
  /// already fully inside [visible] and no obstacle covers it.
  ///
  /// [visible], [target] and [obstacles] are in canvas coordinates. A pan
  /// brings [target] inside [visible] minus [mpCanvasVisibleMargin], split
  /// between both sides, the same margin `zoomToFit` leaves.
  ///
  /// [obstacles] are the parts of the view that something covers, such as
  /// buttons, and that stay where they are on the screen. Each one may double
  /// the free areas to try, so give only a few. They never make the view zoom
  /// out by themselves: a [target] that is wholly in the view but too large
  /// for the areas they leave free stays where it is.
  static MPCanvasRevealResult? reveal({
    required Rect visible,
    required Rect target,
    required double scale,
    required Size screenSize,
    List<Rect> obstacles = const <Rect>[],
  }) {
    final bool isInside =
        (target.left >= visible.left) &&
        (target.right <= visible.right) &&
        (target.top >= visible.top) &&
        (target.bottom <= visible.bottom);

    if (isInside && !obstacles.any(target.overlaps)) {
      return null;
    }

    final double marginX = visible.width * mpCanvasVisibleMargin / 2.0;
    final double marginY = visible.height * mpCanvasVisibleMargin / 2.0;
    final Rect inner = Rect.fromLTRB(
      visible.left + marginX,
      visible.top + marginY,
      visible.right - marginX,
      visible.bottom - marginY,
    );

    final List<Rect> freeAreas = _freeAreas(
      inner: inner,
      obstacles: obstacles,
      gap: mpButtonSpace / scale,
    );
    final Offset? freePan = _smallestPan(target: target, areas: freeAreas);

    if (freePan != null) {
      return MPCanvasRevealResult(
        center: visible.center + freePan,
        scale: scale,
      );
    }

    if (isInside) {
      return null;
    }

    final Offset? pan = _smallestPan(target: target, areas: <Rect>[inner]);

    if (pan != null) {
      return MPCanvasRevealResult(center: visible.center + pan, scale: scale);
    }

    final double targetWidth = (target.width < mpMinimumSizeForDrawing)
        ? mpMinimumSizeForDrawing
        : target.width;
    final double targetHeight = (target.height < mpMinimumSizeForDrawing)
        ? mpMinimumSizeForDrawing
        : target.height;
    final double scaleWidth =
        (screenSize.width * (1.0 - mpCanvasVisibleMargin)) / targetWidth;
    final double scaleHeight =
        (screenSize.height * (1.0 - mpCanvasVisibleMargin)) / targetHeight;
    final double fitScale = MPNumericAux.roundScale(
      (scaleWidth < scaleHeight) ? scaleWidth : scaleHeight,
    );

    if (obstacles.isNotEmpty) {
      final MPCanvasRevealResult? freeFit = _fitInFreeArea(
        visible: visible,
        areas: freeAreas,
        targetCenter: target.center,
        targetSize: Size(targetWidth, targetHeight),
        scale: scale,
      );

      if ((freeFit != null) &&
          (freeFit.scale >= fitScale * mpCanvasRevealMinimumFreeScaleRatio)) {
        return freeFit;
      }
    }

    return MPCanvasRevealResult(
      center: target.center,
      scale: (fitScale < scale) ? fitScale : scale,
    );
  }

  /// The largest rectangles inside [inner] that stay [gap] away from every
  /// one of [obstacles]. They may overlap each other.
  static List<Rect> _freeAreas({
    required Rect inner,
    required List<Rect> obstacles,
    required double gap,
  }) {
    List<Rect> areas = <Rect>[inner];

    for (final Rect obstacle in obstacles) {
      final Rect covered = obstacle.inflate(gap);

      areas = <Rect>[
        for (final Rect area in areas)
          if (!area.overlaps(covered))
            area
          else ...<Rect>[
            if (covered.left > area.left)
              Rect.fromLTRB(area.left, area.top, covered.left, area.bottom),
            if (covered.right < area.right)
              Rect.fromLTRB(covered.right, area.top, area.right, area.bottom),
            if (covered.top > area.top)
              Rect.fromLTRB(area.left, area.top, area.right, covered.top),
            if (covered.bottom < area.bottom)
              Rect.fromLTRB(area.left, covered.bottom, area.right, area.bottom),
          ],
      ];
    }

    return areas;
  }

  /// The smallest move of the view that brings [target] inside one of
  /// [areas], or `null` when it fits in none.
  static Offset? _smallestPan({
    required Rect target,
    required List<Rect> areas,
  }) {
    Offset? smallest;

    for (final Rect area in areas) {
      if ((target.width > area.width) || (target.height > area.height)) {
        continue;
      }

      final Offset pan = Offset(
        _overflow(
          start: target.left,
          end: target.right,
          innerStart: area.left,
          innerEnd: area.right,
        ),
        _overflow(
          start: target.top,
          end: target.bottom,
          innerStart: area.top,
          innerEnd: area.bottom,
        ),
      );

      if ((smallest == null) ||
          (pan.distanceSquared < smallest.distanceSquared)) {
        smallest = pan;
      }
    }

    return smallest;
  }

  /// Zooms out to fit the target in the one of [areas] that shows it the
  /// largest, at its center. `null` without any area.
  static MPCanvasRevealResult? _fitInFreeArea({
    required Rect visible,
    required List<Rect> areas,
    required Offset targetCenter,
    required Size targetSize,
    required double scale,
  }) {
    Rect? bestArea;
    double bestRatio = 0;

    for (final Rect area in areas) {
      final double ratio = math.min(
        area.width / targetSize.width,
        area.height / targetSize.height,
      );

      if (ratio > bestRatio) {
        bestArea = area;
        bestRatio = ratio;
      }
    }

    if (bestArea == null) {
      return null;
    }

    final double fitScale = math.min(
      MPNumericAux.roundScale(bestRatio * scale),
      scale,
    );

    /// The area stays where it is on the screen, so its distance to the
    /// middle of the view grows on the canvas as the scale shrinks.
    final Offset areaOffset =
        (bestArea.center - visible.center) * (scale / fitScale);

    return MPCanvasRevealResult(
      center: targetCenter - areaOffset,
      scale: fitScale,
    );
  }

  /// How far to move along one axis so that `start..end` lies inside
  /// `innerStart..innerEnd`, given that it fits.
  static double _overflow({
    required double start,
    required double end,
    required double innerStart,
    required double innerEnd,
  }) {
    if (start < innerStart) {
      return start - innerStart;
    }

    if (end > innerEnd) {
      return end - innerEnd;
    }

    return 0;
  }
}
