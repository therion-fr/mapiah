// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:mapiah/src/controllers/mp_autosave_controller.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';
import 'package:material_ui/material_ui.dart';

/// Covers [child] while the person can't change the files (T-PMW-22), and
/// says why. What is below stays there, but gets no click and no key.
class MPUnderockVeil extends StatelessWidget {
  static const double _textSize = 18;
  static const double _titleSize = 22;
  static const double _lineHeight = 1.5;
  static const double _margin = 24;
  static const double _gap = 16;
  static const double _iconSize = 32;
  static const double _borderWidth = 3;
  static const double _maxWidth = 560;
  static const double _shade = 0.5;

  /// Why, `null` when the person can change the files.
  final String? reason;

  /// Has the focus while the veil is there.
  final FocusNode focusNode;

  /// Leaves the frame with Tab: the veil is its only control.
  final void Function({required bool isBackward}) onLeave;

  final Widget child;

  const MPUnderockVeil({
    super.key,
    required this.reason,
    required this.focusNode,
    required this.onLeave,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final String? reason = this.reason;
    final bool isShown = reason != null;

    return Stack(
      fit: StackFit.expand,
      textDirection: TextDirection.ltr,
      children: <Widget>[
        ExcludeSemantics(
          excluding: isShown,
          child: ExcludeFocus(excluding: isShown, child: child),
        ),
        if (isShown) _buildVeil(context, reason),
      ],
    );
  }

  Widget _buildVeil(BuildContext context, String reason) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Actions(
      actions: <Type, Action<Intent>>{
        NextFocusIntent: CallbackAction<NextFocusIntent>(
          onInvoke: (_) {
            onLeave(isBackward: false);

            return null;
          },
        ),
        PreviousFocusIntent: CallbackAction<PreviousFocusIntent>(
          onInvoke: (_) {
            onLeave(isBackward: true);

            return null;
          },
        ),
      },
      child: Listener(
        behavior: HitTestBehavior.opaque,
        child: ColoredBox(
          color: colors.scrim.withValues(alpha: _shade),
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(_margin),
              child: Focus(
                focusNode: focusNode,
                child: ListenableBuilder(
                  listenable: focusNode,
                  builder: (BuildContext _, Widget? card) => Container(
                    constraints: const BoxConstraints(maxWidth: _maxWidth),
                    padding: const EdgeInsets.all(_margin),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      border: Border.all(
                        width: _borderWidth,
                        color: focusNode.hasFocus
                            ? colors.primary
                            : colors.surface,
                      ),
                      borderRadius: BorderRadius.circular(_gap),
                    ),
                    child: card,
                  ),
                  child: _buildText(colors, reason),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _buildText(ColorScheme colors, String reason) => Semantics(
    container: true,
    liveRegion: true,
    label: '${MPUnderockMessages.readOnlyTitle}. $reason',
    excludeSemantics: true,
    child: DefaultTextStyle(
      style: TextStyle(
        fontSize: _textSize,
        height: _lineHeight,
        color: colors.onSurface,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.lock_outline, size: _iconSize, color: colors.onSurface),
          const SizedBox(height: _gap),
          const Text(
            MPUnderockMessages.readOnlyTitle,
            style: TextStyle(fontSize: _titleSize, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: _gap),
          Text(reason),
        ],
      ),
    ),
  );
}

/// Knows when the person ends the gesture that was under way as the veil
/// came: its change was made before, and must be written like the others.
class MPUnderockGestureEnd {
  final MPPointerActivity _pointers;

  final MPUnderockTimerFactory _startTimer;

  Completer<void>? _end;

  /// It follows the pointers from now on. Flutter must be initialized.
  MPUnderockGestureEnd({
    MPPointerActivity? pointers,
    MPUnderockTimerFactory? startTimer,
  }) : _pointers = pointers ?? MPGlobalPointerActivity(),
       _startTimer = startTimer ?? Timer.new {
    _pointers.onPointersReleased = _complete;
  }

  void _complete() {
    _end?.complete();
    _end = null;
  }

  /// Completes at once without a gesture, and after
  /// [mpUnderockGestureEndTimeout] at most.
  Future<void> wait() async {
    if (!_pointers.isPointerDown) {
      return;
    }

    final Completer<void> end = _end ??= Completer<void>();
    final Completer<void> deadline = Completer<void>();
    final Timer timer = _startTimer(
      mpUnderockGestureEndTimeout,
      deadline.complete,
    );

    await Future.any(<Future<void>>[end.future, deadline.future]);
    timer.cancel();
  }

  void dispose() => _pointers.dispose();
}
