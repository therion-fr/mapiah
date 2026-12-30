// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/services.dart';
import 'package:mapiah/src/auxiliary/mp_shortcut.dart';

/// The keys that Mapiah shares with the browser, on the web.
abstract final class MPBrowserKeys {
  /// Whether the browser must not get [event], a key that no command used.
  ///
  /// In the drawing, with [isInDrawing], a command that has nothing to act on
  /// leaves its keys unused, and the browser would act on them: Ctrl+J opens
  /// its downloads when no line is selected. Keys without the main modifier
  /// nor Control, and those that no command has on the web, stay with it.
  static bool isStopped(
    KeyEvent event, {
    required bool isWeb,
    required bool isInDrawing,
  }) =>
      isWeb &&
      isInDrawing &&
      MPShortcut.values.any(
        (MPShortcut shortcut) => shortcut
            .keysFor(isWeb: isWeb)
            .any(
              (MPShortcutKeys keys) =>
                  (keys.main || keys.control) && keys.matches(event),
            ),
      );
}
