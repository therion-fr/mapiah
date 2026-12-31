// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/widgets/mp_bar_metrics.dart';
import 'package:material_ui/material_ui.dart';

/// The message of the status bar, on one line. When it doesn't fit, it is
/// abridged, and the pointer over it or a click on it shows it whole.
///
/// A screen reader always reads the whole message. With a text larger than
/// 100 %, an abridged message also takes the focus of the keyboard, which
/// shows it whole too.
class MPStatusBarMessageWidget extends StatelessWidget {
  final String message;

  final TextStyle textStyle;

  const MPStatusBarMessageWidget({
    super.key,
    required this.message,
    required this.textStyle,
  });

  @override
  Widget build(BuildContext context) {
    final bool isEnlarged = MPBarMetrics.of(context).isEnlarged;
    final Widget text = Text(
      message,
      style: textStyle,
      textAlign: TextAlign.left,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        if (!_isAbridged(context, constraints.maxWidth)) {
          return text;
        }

        return Tooltip(
          message: message,
          // The text already has the whole message for a screen reader.
          excludeFromSemantics: true,
          preferBelow: false,
          triggerMode: TooltipTriggerMode.tap,
          showDuration: mpStatusBarWholeMessageDuration,
          showOnFocus: isEnlarged,
          child: isEnlarged ? _focusable(text) : text,
        );
      },
    );
  }

  Widget _focusable(Widget text) => Focus(
    child: Builder(
      builder: (BuildContext context) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Focus.of(context).hasFocus
              ? Border.all(
                  color: textStyle.color!,
                  width: mpStatusBarFocusBorderWidth,
                )
              : null,
        ),
        child: text,
      ),
    ),
  );

  bool _isAbridged(BuildContext context, double width) {
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: message,
        style: DefaultTextStyle.of(context).style.merge(textStyle),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout(maxWidth: width);
    final bool isAbridged = painter.didExceedMaxLines;

    painter.dispose();

    return isAbridged;
  }
}
