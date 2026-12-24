// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:material_ui/material_ui.dart';

/// Keeps the clicks and the keys away from Mapiah during a short work. A
/// message only shows when the work is slow.
class MPUnderockBusyRoute extends StatefulWidget {
  static const Duration _delay = Duration(milliseconds: 600);
  static const double _textSize = 18;
  static const double _margin = 24;

  final String message;

  const MPUnderockBusyRoute({super.key, required this.message});

  /// Runs [work] under the route, in the window on top if there is one.
  static Future<T> during<T>(
    Future<T> Function() work, {
    required String message,
  }) async {
    final NavigatorState? navigator =
        MPLocator().mpGeneralController.activeWindow.navigatorKey.currentState;

    if ((navigator == null) || !navigator.mounted) {
      return work();
    }

    final RawDialogRoute<void> route = RawDialogRoute<void>(
      barrierDismissible: false,
      barrierColor: null,
      transitionDuration: Duration.zero,
      pageBuilder: (BuildContext _, _, _) =>
          PopScope(canPop: false, child: MPUnderockBusyRoute(message: message)),
    );

    unawaited(navigator.push(route));

    try {
      return await work();
    } finally {
      if (navigator.mounted && route.isActive) {
        navigator.removeRoute(route);
      }
    }
  }

  @override
  State<MPUnderockBusyRoute> createState() => _MPUnderockBusyRouteState();
}

class _MPUnderockBusyRouteState extends State<MPUnderockBusyRoute> {
  late final Timer _timer;

  bool _isSlow = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(
      MPUnderockBusyRoute._delay,
      () => setState(() => _isSlow = true),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: _isSlow
        ? Card(
            child: Padding(
              padding: const EdgeInsets.all(MPUnderockBusyRoute._margin),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const CircularProgressIndicator(),
                  const SizedBox(height: MPUnderockBusyRoute._margin),
                  Semantics(
                    container: true,
                    liveRegion: true,
                    child: Text(
                      widget.message,
                      style: const TextStyle(
                        fontSize: MPUnderockBusyRoute._textSize,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        : null,
  );
}
