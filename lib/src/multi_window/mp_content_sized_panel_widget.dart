// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:material_ui/material_ui.dart';

/// Gives [child], a panel's whole app, the size of its content: in a window
/// that fits its content, an app would otherwise take all the room it can.
/// Beyond [maxSize], its content scrolls.
class MPContentSizedPanelWidget extends StatelessWidget {
  final Widget child;

  /// For a window that doesn't limit its content by itself; null otherwise.
  final Size? maxSize;

  const MPContentSizedPanelWidget({
    super.key,
    required this.child,
    this.maxSize,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: mpOverlayWindowMinWidth,
        maxWidth: maxSize?.width ?? double.infinity,
        maxHeight: maxSize?.height ?? double.infinity,
      ),
      child: IntrinsicWidth(
        stepWidth: mpContentSizedPanelStep,
        stepHeight: mpContentSizedPanelStep,
        child: child,
      ),
    );
  }
}
