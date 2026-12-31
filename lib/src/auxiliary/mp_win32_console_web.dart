// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda

/// Stands for `mp_win32_console.dart` on the web, which has no `dart:ffi`.
class MPWin32Console {
  MPWin32Console._();

  /// Never called: a browser has no console.
  static void write(String text) =>
      throw UnsupportedError('There is no Windows console on the web.');
}
