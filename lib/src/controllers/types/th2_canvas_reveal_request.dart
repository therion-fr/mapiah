// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda

/// What a canvas reveal should show. Kept instead of a rectangle while the
/// canvas isn't laid out, since bounding boxes depend on the canvas scale.
sealed class TH2CanvasRevealRequest {
  const TH2CanvasRevealRequest();
}

/// Reveal the current selection.
final class TH2CanvasRevealSelection extends TH2CanvasRevealRequest {
  const TH2CanvasRevealSelection();
}

/// Zoom to the current selection, in or out.
final class TH2CanvasRevealZoomToSelection extends TH2CanvasRevealRequest {
  const TH2CanvasRevealZoomToSelection();
}

/// Reveal the given scraps.
final class TH2CanvasRevealScraps extends TH2CanvasRevealRequest {
  final List<int> scrapMPIDs;

  const TH2CanvasRevealScraps(this.scrapMPIDs);
}
