// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/foundation.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_draft_saver.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';
import 'package:mobx/mobx.dart';

/// Where the text of a file is, as the protocol says it (T-PMW-26), from the
/// best to the worst. [refused] is not the state of the same name of
/// [MPUnderockFileState], which is [stopped] here.
enum MPUnderockSaveStep {
  /// The server has the last text.
  saved,

  /// The text is being sent.
  writing,

  /// A change waits to be sent.
  pending,

  /// The server refused, or did not answer. Mapiah tries again.
  refused,

  /// Nothing will send this text.
  stopped,
}

/// The state of a file, and why its text is not on the server.
@immutable
class MPUnderockSaveState {
  /// The codes of Mapiah. The others come from the server.
  static const String noAnswerCode = 'sans_reponse';
  static const String sessionExpiredCode = 'session_expiree';
  static const String invalidTextCode = 'texte_invalide';

  static const MPUnderockSaveState saved = MPUnderockSaveState(
    MPUnderockSaveStep.saved,
  );
  static const MPUnderockSaveState writing = MPUnderockSaveState(
    MPUnderockSaveStep.writing,
  );
  static const MPUnderockSaveState pending = MPUnderockSaveState(
    MPUnderockSaveStep.pending,
  );
  static const MPUnderockSaveState noAnswer = MPUnderockSaveState(
    MPUnderockSaveStep.refused,
    code: noAnswerCode,
  );
  static const MPUnderockSaveState sessionExpired = MPUnderockSaveState(
    MPUnderockSaveStep.refused,
    code: sessionExpiredCode,
  );
  static const MPUnderockSaveState updating = MPUnderockSaveState(
    MPUnderockSaveStep.refused,
    code: MPUnderockRefusal.updatingCode,
  );
  static const MPUnderockSaveState noRight = MPUnderockSaveState(
    MPUnderockSaveStep.stopped,
    code: MPUnderockRefusal.noRightCode,
  );
  static const MPUnderockSaveState invalidText = MPUnderockSaveState(
    MPUnderockSaveStep.stopped,
    code: invalidTextCode,
  );

  final MPUnderockSaveStep step;

  /// `null` when there is nothing to explain, or when the server says
  /// nothing.
  final String? code;

  const MPUnderockSaveState(this.step, {this.code});

  /// The state of a file of the queue.
  factory MPUnderockSaveState.of(MPUnderockFileStatus status) =>
      switch (status.state) {
        MPUnderockFileState.saved => saved,
        MPUnderockFileState.sending => writing,
        MPUnderockFileState.pending => status.isAfterCut ? noAnswer : pending,
        MPUnderockFileState.refused => MPUnderockSaveState(
          MPUnderockSaveStep.stopped,
          code: status.code,
        ),
        MPUnderockFileState.stopped => switch (status.stopReason!) {
          MPUnderockStopReason.sessionExpired => sessionExpired,
          MPUnderockStopReason.updating => updating,
          MPUnderockStopReason.noRight => noRight,
        },
      };

  @override
  bool operator ==(Object other) =>
      (other is MPUnderockSaveState) &&
      (other.step == step) &&
      (other.code == code);

  @override
  int get hashCode => Object.hash(step, code);

  @override
  String toString() => 'MPUnderockSaveState(${step.name}, $code)';
}

/// Follows the state of each file of a draft: its changes that are not
/// saved, and what the queue does with its last saved text.
class MPUnderockSaveStates {
  final MPUnderockFileSystem _fileSystem;

  final MPUnderockDraftSaver _saver;

  /// Called with each change. A file is saved before its first change.
  final void Function(String path, MPUnderockSaveState state) _onChange;

  /// The files that are not saved, as last told.
  Map<String, MPUnderockSaveState> _told =
      const <String, MPUnderockSaveState>{};

  late final ReactionDisposer _stop;

  /// It follows the files until [dispose].
  MPUnderockSaveStates({
    required MPUnderockFileSystem fileSystem,
    required MPUnderockDraftSaver saver,
    required void Function(String path, MPUnderockSaveState state) onChange,
  }) : _fileSystem = fileSystem,
       _saver = saver,
       _onChange = onChange {
    _stop = autorun((_) => _tell(_unsaved()));
  }

  /// The files that are not saved, by path. The worst state of a file
  /// counts: a conflict stays one when the person writes on.
  Map<String, MPUnderockSaveState> _unsaved() {
    final Map<String, MPUnderockSaveState> states =
        <String, MPUnderockSaveState>{
          for (final MapEntry<String, MPUnderockFileStatus> entry
              in _fileSystem.queue.statuses.entries)
            if (entry.value.state != MPUnderockFileState.saved)
              entry.key: MPUnderockSaveState.of(entry.value),
        };
    final Set<String> invalidPaths = _saver.invalidPaths;

    for (final MPUnderockUnsavedFile file in _saver.unsavedFiles) {
      final String? path = file.path;

      if ((path == null) || (file.reason != MPUnderockUnsavedReason.modified)) {
        continue;
      }

      final MPUnderockSaveState state = invalidPaths.contains(path)
          ? MPUnderockSaveState.invalidText
          : MPUnderockSaveState.pending;

      if (state.step.index > (states[path]?.step.index ?? 0)) {
        states[path] = state;
      }
    }

    return states;
  }

  void _tell(Map<String, MPUnderockSaveState> unsaved) {
    final Map<String, MPUnderockSaveState> told = _told;

    _told = unsaved;

    for (final String path in told.keys) {
      if (!unsaved.containsKey(path)) {
        _onChange(path, MPUnderockSaveState.saved);
      }
    }

    unsaved.forEach((String path, MPUnderockSaveState state) {
      if (told[path] != state) {
        _onChange(path, state);
      }
    });
  }

  void dispose() => _stop();
}
