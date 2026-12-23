// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/mp_autosave_controller.dart';
import 'package:mapiah/src/controllers/mp_unsaved_changes_guard.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_draft_saver.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';
import 'package:mapiah/src/widgets/mp_unsaved_changes_dialog.dart';
import 'package:mobx/mobx.dart';

/// Saves every change of a draft by itself, a short pause after the last one:
/// [mpUnderockAutosavePause], or [mpUnderockAutosaveLimit] when the person
/// does not stop. It also saves when the page goes to the background and when
/// a tab closes.
///
/// Only a change starts a save. A file that can't be written waits for the
/// next one, and a file that is only open is never written. It saves nothing
/// while [MPUnderockDraftSaver.isReadOnly].
///
/// It is not the backup of the desktop, [MPAutosaveController].
class MPUnderockAutosave {
  final MPUnderockDraftSaver _saver;

  final MPUnderockTimerFactory _startTimer;

  final MPPointerActivity _pointerActivity;

  /// Asks about a file that can't be written.
  final MPUnsavedChangesPrompt _ask;

  final MPUnsavedChangesGuard _guard;

  late final AppLifecycleListener _lifecycle;

  late final ReactionDisposer _stopFollowing;

  /// The state of each file that lacks changes, as last seen.
  Map<String, Object> _seen = const <String, Object>{};

  Timer? _pauseTimer;

  Timer? _limitTimer;

  /// Whether a save is due and waits until the person ends a gesture.
  bool _isDue = false;

  bool _isSaving = false;

  /// Whether a save was asked for during another one.
  bool _mustSaveAgain = false;

  bool _isDisposed = false;

  /// It follows the files until the end of [saver]. Flutter must be
  /// initialized.
  MPUnderockAutosave({
    required MPUnderockDraftSaver saver,
    MPUnderockTimerFactory? startTimer,
    MPPointerActivity? pointerActivity,
    MPUnsavedChangesPrompt? ask,
  }) : _saver = saver,
       _startTimer = startTimer ?? Timer.new,
       _pointerActivity = pointerActivity ?? MPGlobalPointerActivity(),
       _ask = ask ?? MPUnsavedChangesDialog.prompt,
       _guard = MPLocator().mpUnsavedChangesGuard {
    _pointerActivity.onPointersReleased = _saveIfDue;
    _lifecycle = AppLifecycleListener(onHide: () => unawaited(_save()));
    _guard.prompt = _saveOrAsk;
    _saver.onDispose = dispose;
    _stopFollowing = autorun((_) => _follow(_saver.modifiedStates));
  }

  /// Starts the wait after a change. [states] is what lacks changes now.
  void _follow(Map<String, Object> states) {
    /// What lacks changes at its end is saved as after a change.
    if (_saver.isReadOnly) {
      _seen = const <String, Object>{};
      _cancelTimers();

      return;
    }

    final Map<String, Object> seen = _seen;

    _seen = states;

    if (states.isEmpty) {
      _cancelTimers();

      return;
    }

    if (states.entries.every(
      (MapEntry<String, Object> entry) => seen[entry.key] == entry.value,
    )) {
      return;
    }

    /// It changes what the reaction reads, which then runs again.
    _saver.writeOriginals();
    _pauseTimer?.cancel();
    _pauseTimer = _startTimer(mpUnderockAutosavePause, _onTimer);
    _limitTimer ??= _startTimer(mpUnderockAutosaveLimit, _onTimer);
  }

  void _cancelTimers() {
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _limitTimer?.cancel();
    _limitTimer = null;
    _isDue = false;
  }

  void _onTimer() {
    _cancelTimers();
    _isDue = true;
    _saveIfDue();
  }

  /// Saves if it is time to, but not in the middle of a gesture, nor while a
  /// dialog tries a change: nothing says that such a dialog closes, so its
  /// state is read again later.
  void _saveIfDue() {
    if (!_isDue || _pointerActivity.isPointerDown) {
      return;
    }

    if (_saver.isTryingChange) {
      _pauseTimer?.cancel();
      _pauseTimer = _startTimer(mpUnderockAutosavePause, _onTimer);

      return;
    }

    unawaited(_save());
  }

  Future<void> _save() async {
    if (_isDisposed || _saver.isReadOnly) {
      return;
    }

    _cancelTimers();

    if (_isSaving) {
      _mustSaveAgain = true;

      return;
    }

    _isSaving = true;

    do {
      _mustSaveAgain = false;
      await _saver.writeAll();
    } while (_mustSaveAgain && !_isDisposed && !_saver.isReadOnly);

    _isSaving = false;

    /// A text that changes without a tab does not always tell the reaction.
    if (!_isDisposed) {
      _follow(_saver.modifiedStates);
    }
  }

  /// Answers for the person when changes are about to be dropped: once
  /// [file] is written, they can be.
  Future<MPUnsavedChangesDecision> _saveOrAsk(
    MPUnsavedFile file, {
    required bool offerSaveAll,
  }) async {
    /// Nobody can answer, and nothing must be lost.
    if (_saver.isReadOnly) {
      return MPUnsavedChangesDecision.cancel;
    }

    return await _saver.writeFile(file)
        ? MPUnsavedChangesDecision.discard
        : _ask(file, offerSaveAll: offerSaveAll);
  }

  /// Stops for good. The guard asks again before it drops changes.
  void dispose() {
    if (_isDisposed) {
      return;
    }

    _isDisposed = true;
    _stopFollowing();
    _cancelTimers();
    _lifecycle.dispose();
    _pointerActivity.dispose();
    _guard.prompt = null;
  }
}
