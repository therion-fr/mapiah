// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:mapiah/src/auxiliary/mp_interaction_aux.dart';
import 'package:material_ui/material_ui.dart';

/// Calls [onControlClick] when the person clicks [child] with the Control key
/// on macOS, where it is the right click of a mouse or a trackpad with a
/// single button. [child] doesn't get this click. Does nothing on the other
/// platforms.
class MPMacControlClickWidget extends StatelessWidget {
  /// Gets the position of the click in [child].
  final void Function(Offset localPosition) onControlClick;

  final Widget child;

  static const Object _mark = 'MPMacControlClickWidget';

  const MPMacControlClickWidget({
    super.key,
    required this.onControlClick,
    required this.child,
  });

  /// Whether such a click at [position], in the window, opens a menu: that of
  /// one of these widgets, or that of a text.
  static bool opensMenuAt(Offset position) {
    final WidgetsBinding binding = WidgetsBinding.instance;
    final HitTestResult result = HitTestResult();

    binding.hitTestInView(
      result,
      position,
      binding.platformDispatcher.views.first.viewId,
    );

    return result.path.any((HitTestEntry entry) {
      final HitTestTarget target = entry.target;

      return (target is RenderEditable) ||
          ((target is RenderMetaData) && (target.metaData == _mark));
    });
  }

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      gestures: <Type, GestureRecognizerFactory>{
        _ControlClickRecognizer:
            GestureRecognizerFactoryWithHandlers<_ControlClickRecognizer>(
              () => _ControlClickRecognizer(debugOwner: this),
              (_ControlClickRecognizer recognizer) =>
                  recognizer.onControlClick = onControlClick,
            ),
      },
      child: MetaData(metaData: _mark, child: child),
    );
  }
}

/// Takes a press with the Control key at once, before the recognizers of the
/// widgets inside.
class _ControlClickRecognizer extends OneSequenceGestureRecognizer {
  void Function(Offset localPosition)? onControlClick;

  Offset? _pressPosition;

  _ControlClickRecognizer({super.debugOwner});

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      (defaultTargetPlatform == TargetPlatform.macOS) &&
      (event.buttons == kPrimaryButton) &&
      MPInteractionAux.isCtrlPressed() &&
      super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _pressPosition = event.position;
    resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    final Offset? pressPosition = _pressPosition;

    if ((event is PointerUpEvent) &&
        (pressPosition != null) &&
        ((event.position - pressPosition).distance <= kTouchSlop)) {
      invokeCallback<void>(
        'onControlClick',
        () => onControlClick?.call(event.localPosition),
      );
    }

    stopTrackingIfPointerNoLongerDown(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) => _pressPosition = null;

  @override
  String get debugDescription => 'control click';
}
