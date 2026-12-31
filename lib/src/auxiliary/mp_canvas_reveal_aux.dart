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

/// Moves the view to show a target. [reveal] pans as little as possible, and
/// zooms out only when the target doesn't fit at the current scale: it never
/// zooms in. [fit] zooms in or out so that the target fills the view.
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
  ///
  /// [padding] is how far what is drawn around [target], such as the frame of
  /// the selection, goes out of it, in screen pixels. It is kept clear of
  /// [obstacles] too when there is room, but not of the edges of the view.
  /// Without room for it, the result is the one without [padding].
  static MPCanvasRevealResult? reveal({
    required Rect visible,
    required Rect target,
    required double scale,
    required Size screenSize,
    List<Rect> obstacles = const <Rect>[],
    double padding = 0,
  }) {
    final bool isInside =
        (target.left >= visible.left) &&
        (target.right <= visible.right) &&
        (target.top >= visible.top) &&
        (target.bottom <= visible.bottom);

    if (isInside &&
        !_isCovered(
          target: target,
          obstacles: obstacles,
          distance: padding / scale,
        )) {
      return null;
    }

    final Rect inner = _innerArea(visible);

    /// The free areas that keep the padding clear, then those that don't.
    final List<List<Rect>> freeAreasByPadding = <List<Rect>>[
      for (final double keptPadding in _paddingsToTry(padding))
        _freeAreas(
          inner: inner,
          obstacles: obstacles,
          gap: (mpButtonSpace + keptPadding) / scale,
        ),
    ];

    if (isInside && !obstacles.any(target.overlaps)) {
      /// Only the padding is covered: without room for it, nothing changes.
      final Offset? paddedPan = _smallestPan(
        target: target,
        areas: freeAreasByPadding.first,
      );

      return (paddedPan == null)
          ? null
          : MPCanvasRevealResult(
              center: visible.center + paddedPan,
              scale: scale,
            );
    }

    for (final List<Rect> freeAreas in freeAreasByPadding) {
      final Offset? freePan = _smallestPan(target: target, areas: freeAreas);

      if (freePan != null) {
        return MPCanvasRevealResult(
          center: visible.center + freePan,
          scale: scale,
        );
      }
    }

    if (isInside) {
      return null;
    }

    final Offset? pan = _smallestPan(target: target, areas: <Rect>[inner]);

    if (pan != null) {
      return MPCanvasRevealResult(center: visible.center + pan, scale: scale);
    }

    final double fitScale = _fitScale(target: target, screenSize: screenSize);

    if (obstacles.isNotEmpty) {
      for (final List<Rect> freeAreas in freeAreasByPadding) {
        final MPCanvasRevealResult? freeFit = _fitInFreeArea(
          visible: visible,
          areas: freeAreas,
          target: target,
          scale: scale,
          minimumScale: fitScale * mpCanvasRevealMinimumFreeScaleRatio,
          maximumScale: scale,
        );

        if (freeFit != null) {
          return freeFit;
        }
      }
    }

    return MPCanvasRevealResult(
      center: target.center,
      scale: (fitScale < scale) ? fitScale : scale,
    );
  }

  /// The center and scale that make [target] fill the view, as `zoomToFit`
  /// does, unless an obstacle would then cover it: [target] fills instead the
  /// free area that shows it the largest, if there is one that shows it large
  /// enough. The parameters are those of [reveal], for the current view.
  static MPCanvasRevealResult fit({
    required Rect visible,
    required Rect target,
    required double scale,
    required Size screenSize,
    List<Rect> obstacles = const <Rect>[],
    double padding = 0,
  }) {
    final double fitScale = _fitScale(target: target, screenSize: screenSize);
    final MPCanvasRevealResult wholeViewFit = MPCanvasRevealResult(
      center: target.center,
      scale: fitScale,
    );
    final double zoomRatio = scale / fitScale;

    /// The obstacles stay where they are on the screen: this is where they are
    /// on the canvas once the view changed.
    final List<Rect> movedObstacles = <Rect>[
      for (final Rect obstacle in obstacles)
        Rect.fromPoints(
          target.center + ((obstacle.topLeft - visible.center) * zoomRatio),
          target.center + ((obstacle.bottomRight - visible.center) * zoomRatio),
        ),
    ];

    for (final double keptPadding in _paddingsToTry(padding)) {
      if (!_isCovered(
        target: target,
        obstacles: movedObstacles,
        distance: keptPadding / fitScale,
      )) {
        return wholeViewFit;
      }

      final MPCanvasRevealResult? freeFit = _fitInFreeArea(
        visible: visible,
        areas: _freeAreas(
          inner: _innerArea(visible),
          obstacles: obstacles,
          gap: (mpButtonSpace + keptPadding) / scale,
        ),
        target: target,
        scale: scale,
        minimumScale: fitScale * mpCanvasRevealMinimumFreeScaleRatio,
        maximumScale: fitScale,
      );

      if (freeFit != null) {
        return freeFit;
      }
    }

    return wholeViewFit;
  }

  /// [padding], then none at all for when there is no room for it.
  static List<double> _paddingsToTry(double padding) => <double>[
    if (padding > 0) padding,
    0,
  ];

  /// [visible] without its margin.
  static Rect _innerArea(Rect visible) {
    final double marginX = visible.width * mpCanvasVisibleMargin / 2.0;
    final double marginY = visible.height * mpCanvasVisibleMargin / 2.0;

    return Rect.fromLTRB(
      visible.left + marginX,
      visible.top + marginY,
      visible.right - marginX,
      visible.bottom - marginY,
    );
  }

  /// The size to give [target] to work out a scale: that of a point is zero.
  static Size _sizeToFit(Rect target) => Size(
    math.max(target.width, mpMinimumSizeForDrawing),
    math.max(target.height, mpMinimumSizeForDrawing),
  );

  /// The scale at which [target] fills the whole view but its margin.
  static double _fitScale({required Rect target, required Size screenSize}) {
    final Size targetSize = _sizeToFit(target);
    final double scaleWidth =
        (screenSize.width * (1.0 - mpCanvasVisibleMargin)) / targetSize.width;
    final double scaleHeight =
        (screenSize.height * (1.0 - mpCanvasVisibleMargin)) / targetSize.height;

    return MPNumericAux.roundScale(math.min(scaleWidth, scaleHeight));
  }

  /// Whether one of [obstacles] is over [target] or less than [distance] away
  /// from it.
  static bool _isCovered({
    required Rect target,
    required List<Rect> obstacles,
    required double distance,
  }) => obstacles.any(
    (Rect obstacle) => obstacle.inflate(distance).overlaps(target),
  );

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

  /// Zooms to fit [target] in the one of [areas] that shows it the largest, at
  /// its center, at [maximumScale] at most. `null` without any area, or when
  /// the scale would be below [minimumScale].
  static MPCanvasRevealResult? _fitInFreeArea({
    required Rect visible,
    required List<Rect> areas,
    required Rect target,
    required double scale,
    required double minimumScale,
    required double maximumScale,
  }) {
    final Size targetSize = _sizeToFit(target);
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
      maximumScale,
    );

    if (fitScale < minimumScale) {
      return null;
    }

    /// The area stays where it is on the screen, so its distance to the
    /// middle of the view changes on the canvas with the scale.
    final Offset areaOffset =
        (bestArea.center - visible.center) * (scale / fitScale);

    return MPCanvasRevealResult(
      center: target.center - areaOffset,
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
