// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/widgets.dart';

/// The web has no Multiwindow build: a page is its only window, and the
/// native code of `mp_multi_window_main.dart` needs `dart:ffi`, which the web
/// lacks. Never called there, as `mpMultiWindowBuild` is false.
void mpEnableWindowing() => throw UnsupportedError('No windows on the web');

/// See [mpEnableWindowing].
void mpRunMultiWindowApp({
  required Widget Function() buildMainWindowHome,
  required VoidCallback onResume,
}) => throw UnsupportedError('No windows on the web');
