// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Tells the open menus and the text fields of a press that Flutter keeps for
/// itself.
///
/// For screen readers, Flutter web turns a short click on a control into the
/// action of this control, without its press. A menu closes on a press
/// elsewhere, so it stayed open.
abstract final class MPUnderockPress {
  /// Tells the [TapRegion]s of a press at [position], in the window. The
  /// widgets there get nothing: their own click comes from Flutter. A second
  /// call for the same press changes nothing.
  static void tellTapRegions(Offset position) {
    final WidgetsBinding binding = WidgetsBinding.instance;
    final int viewId = binding.platformDispatcher.views.first.viewId;
    final HitTestResult result = HitTestResult();
    final PointerDownEvent press = PointerDownEvent(
      viewId: viewId,
      position: position,
      kind: PointerDeviceKind.mouse,
    );

    binding.hitTestInView(result, position, viewId);

    for (final HitTestEntry entry in result.path) {
      final HitTestTarget target = entry.target;

      if (target is RenderTapRegionSurface) {
        target.handleEvent(press, entry);
      }
    }
  }
}
