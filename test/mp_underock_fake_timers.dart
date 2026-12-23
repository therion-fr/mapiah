// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

/// A timer the test fires itself.
class MPUnderockFakeTimer implements Timer {
  final Duration delay;

  final void Function() _callback;

  bool _isActive = true;

  MPUnderockFakeTimer(this.delay, this._callback);

  @override
  bool get isActive => _isActive;

  @override
  int get tick => 0;

  @override
  void cancel() => _isActive = false;

  void fire() {
    _isActive = false;
    _callback();
  }
}

/// Starts timers that only the test fires.
class MPUnderockFakeTimers {
  /// Every timer started, in order.
  final List<MPUnderockFakeTimer> all = <MPUnderockFakeTimer>[];

  Timer start(Duration delay, void Function() callback) {
    final MPUnderockFakeTimer timer = MPUnderockFakeTimer(delay, callback);

    all.add(timer);

    return timer;
  }

  List<MPUnderockFakeTimer> get active =>
      all.where((MPUnderockFakeTimer timer) => timer.isActive).toList();
}
