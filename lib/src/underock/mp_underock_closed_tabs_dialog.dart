// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:material_ui/material_ui.dart';

/// Says which files left the draft while they were open: their tabs are
/// closed.
class MPUnderockClosedTabsDialog extends StatelessWidget {
  static const double _textSize = 18;
  static const double _titleSize = 22;
  static const double _lineHeight = 1.5;
  static const double _maxWidth = 560;
  static const Size _buttonSize = Size(96, 48);

  /// The paths of the files, in the repository.
  final List<String> paths;

  const MPUnderockClosedTabsDialog({super.key, required this.paths});

  /// Shows the dialog over the window on top, if there is one.
  static void show(List<String> paths) {
    final BuildContext? context = MPLocator()
        .mpGeneralController
        .activeWindow
        .navigatorKey
        .currentContext;

    if ((context == null) || !context.mounted) {
      return;
    }

    unawaited(
      showDialog<void>(
        context: context,
        builder: (BuildContext _) => MPUnderockClosedTabsDialog(paths: paths),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const TextStyle textStyle = TextStyle(
      fontSize: _textSize,
      height: _lineHeight,
    );

    return AlertDialog(
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: _maxWidth),
      title: Text(
        MPUnderockMessages.closedTabsTitle(paths.length),
        style: const TextStyle(fontSize: _titleSize),
      ),
      content: Text(MPUnderockMessages.closedTabs(paths), style: textStyle),
      actions: <Widget>[
        FilledButton(
          autofocus: true,
          style: FilledButton.styleFrom(
            minimumSize: _buttonSize,

            /// A desktop makes it smaller otherwise.
            visualDensity: VisualDensity.standard,
            textStyle: textStyle,
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(MPUnderockMessages.close),
        ),
      ],
    );
  }
}
