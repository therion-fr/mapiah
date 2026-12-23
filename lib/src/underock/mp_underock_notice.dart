// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:material_ui/material_ui.dart';

/// A message at the bottom of the window. The snack bars of Mapiah have a
/// small text and leave after 4 seconds: too fast for several sentences.
class MPUnderockNotice {
  static const double _textSize = 18;
  static const double _lineHeight = 1.4;
  static const Size _buttonSize = Size(96, 48);
  static const double _gap = 12;

  /// The most of the height of the window the text takes: it scrolls on a
  /// small screen with a large text, and the button stays there.
  static const double _maxHeightShare = 0.4;

  /// It leaves by itself: the messages of Mapiah wait behind it.
  static const Duration _duration = Duration(seconds: 30);

  MPUnderockNotice._();

  /// Shows [message] in the window on top, if there is one.
  static void show(String message) {
    final BuildContext? context = MPLocator()
        .mpGeneralController
        .activeWindow
        .navigatorKey
        .currentContext;

    if ((context == null) || !context.mounted) {
      return;
    }

    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
      context,
    );
    final double maxHeight =
        MediaQuery.sizeOf(context).height * _maxHeightShare;
    final Color textColor = Theme.of(context).colorScheme.onInverseSurface;
    final TextStyle textStyle = TextStyle(
      fontSize: _textSize,
      height: _lineHeight,
      color: textColor,
    );

    messenger?.showSnackBar(
      SnackBar(
        duration: _duration,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: SingleChildScrollView(
                child: Text(message, style: textStyle),
              ),
            ),
            const SizedBox(height: _gap),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                /// The density of a desktop takes 8 px from the height.
                visualDensity: VisualDensity.standard,
                minimumSize: _buttonSize,
                foregroundColor: textColor,
                side: BorderSide(color: textColor),
                textStyle: textStyle,
              ),
              onPressed: messenger.hideCurrentSnackBar,
              child: const Text(MPUnderockMessages.close),
            ),
          ],
        ),
      ),
    );
  }
}
