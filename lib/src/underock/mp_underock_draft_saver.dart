// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/mp_general_controller.dart';
import 'package:mapiah/src/controllers/mp_unsaved_changes_guard.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/controllers/th_text_file_save_result.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_drawing_writer.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';
import 'package:mobx/mobx.dart';

/// Why a text is not on the server.
enum MPUnderockUnsavedReason {
  /// Mapiah has changes that are not saved.
  modified,

  /// Mapiah can't save the text as it is: it has a problem to correct. Only
  /// [MPUnderockDraftSaver.saveAll] says it.
  invalidText,

  /// Mapiah could not save the file. Only [MPUnderockDraftSaver.saveAll] says
  /// it.
  saveFailed,

  /// The saved text is on its way to the server.
  queued,

  /// The server refuses the saved text.
  refused,

  /// The saved text waits, as the whole queue is stopped.
  stopped,

  /// A new drawing, which has no file yet.
  unnamed,
}

/// A file whose text is not on the server.
@immutable
class MPUnderockUnsavedFile {
  /// The path, relative to the repository, or `null` for a drawing that has
  /// no name yet.
  final String? path;

  /// The name to show.
  final String name;

  /// The changes that are not saved count before the state of the last saved
  /// text.
  final MPUnderockUnsavedReason reason;

  /// The code of the refusal of the server, or its HTTP status when it gives
  /// no code. `null` when [reason] is not [MPUnderockUnsavedReason.refused].
  final String? code;

  const MPUnderockUnsavedFile({
    required this.path,
    required this.name,
    required this.reason,
    this.code,
  });

  @override
  bool operator ==(Object other) =>
      (other is MPUnderockUnsavedFile) &&
      (other.path == path) &&
      (other.name == name) &&
      (other.reason == reason) &&
      (other.code == code);

  @override
  int get hashCode => Object.hash(path, name, reason, code);

  @override
  String toString() =>
      'MPUnderockUnsavedFile($path, $name, ${reason.name}, $code)';
}

/// What [MPUnderockDraftSaver.saveAll] did.
@immutable
class MPUnderockSaveReport {
  /// The files whose text is still not on the server.
  final List<MPUnderockUnsavedFile> unsaved;

  /// Why the queue is stopped, `null` when it is not.
  final MPUnderockStopReason? stopReason;

  const MPUnderockSaveReport({required this.unsaved, this.stopReason});
}

/// Saves the draft of Underock: the changes of the open files, then the
/// queue that sends them to the server. A drawing keeps its undo history (see
/// [MPUnderockDrawingWriter]). After [dispose], nothing is sent.
class MPUnderockDraftSaver {
  final MPUnderockFileSystem _fileSystem;

  final MPUnderockTimerFactory _startTimer;

  final MPUnderockDrawingWriter _drawingWriter;

  /// The states of the files that [saveAll] could not save as they are, by
  /// name: the text the person writes, or the state of a drawing.
  final ObservableMap<String, Object?> _invalidTexts =
      ObservableMap<String, Object?>();

  final Observable<bool> _isReadOnly = Observable<bool>(false);

  /// Completes when the calls of [saveAll] made so far are done.
  Future<void> _lastSave = Future<void>.value();

  /// Completes when the files are free: their writes run one after the other.
  Future<void> _lastWrite = Future<void>.value();

  /// Called by [dispose]: what saves the draft by itself stops.
  void Function()? onDispose;

  MPUnderockDraftSaver({
    required MPUnderockFileSystem fileSystem,
    MPUnderockTimerFactory? startTimer,
  }) : _fileSystem = fileSystem,
       _startTimer = startTimer ?? Timer.new,
       _drawingWriter = MPUnderockDrawingWriter(fileSystem);

  MPGeneralController get _generalController => MPLocator().mpGeneralController;

  /// The files whose text is not on the server: those with changes that are
  /// not saved, in the order of [_modifiedFiles], then those of the queue, by
  /// path. Observable in a MobX reaction.
  List<MPUnderockUnsavedFile> get unsavedFiles =>
      _unsavedFiles(const <String, MPUnderockUnsavedReason>{});

  /// The paths of the files whose text is still the one [saveAll] could not
  /// save as it is. Observable in a MobX reaction.
  Set<String> get invalidPaths => <String>{
    for (final MapEntry<String, Object?> entry in _invalidTexts.entries)
      if (_contentOf(entry.key) == entry.value)
        _fileSystem.serverPathOf(entry.key),
  };

  /// The text of [filename] the person writes, or the state of a drawing: it
  /// differs after each change.
  Object? _contentOf(String filename) {
    final TH2FileEditController? drawing = _generalController
        .getTH2FileEditControllerIfExists(filename);

    return (drawing == null)
        ? _generalController.getTextEditorControllerIfExists(filename)?.content
        : _drawingWriter.stateOf(drawing);
  }

  TH2FileEditController? _drawingOf(MPUnsavedFile file) => file.isTH2
      ? _generalController.getTH2FileEditControllerIfExists(file.filename)
      : null;

  /// The files that lack changes, in the order of
  /// [MPGeneralController.unsavedFiles], then the drawings whose changes are
  /// all undone since they were written.
  List<MPUnsavedFile> _modifiedFiles() {
    /// Read so an observer follows the drawings that open and close.
    _generalController.th2ControllersRevision;

    return <MPUnsavedFile>[
      for (final MPUnsavedFile file in _generalController.unsavedFiles())
        if (_isUnwritten(file)) file,
      for (final TH2FileEditController drawing
          in _generalController.th2FileEditControllers)
        if (!drawing.hasUnsavedChanges && _drawingWriter.isUnsaved(drawing))
          MPUnsavedFile(filename: drawing.filename, isTH2: true),
    ];
  }

  bool _isUnwritten(MPUnsavedFile file) {
    final TH2FileEditController? drawing = _drawingOf(file);

    return (drawing == null) || _drawingWriter.isUnsaved(drawing);
  }

  /// The state of each file that lacks changes and has a name, by the name of
  /// the file: it differs after each change. Observable in a MobX reaction.
  Map<String, Object> get modifiedStates => <String, Object>{
    for (final MPUnsavedFile file in _modifiedFiles())
      if (!_isUnnamed(file)) file.filename: _stateOf(file),
  };

  /// The names of the files that lack changes, those without a name apart.
  Set<String> get modifiedFilenames => modifiedStates.keys.toSet();

  Object _stateOf(MPUnsavedFile file) {
    final TH2FileEditController? drawing = _drawingOf(file);

    return (drawing == null)
        ? (_generalController
                  .getTextEditorControllerIfExists(file.filename)
                  ?.content ??
              MPLocator().thProjectController.textRevisionOf(file.filename))
        : _drawingWriter.stateOf(drawing);
  }

  /// [failures] says why the last save of a file, by name, failed.
  List<MPUnderockUnsavedFile> _unsavedFiles(
    Map<String, MPUnderockUnsavedReason> failures,
  ) {
    final List<MPUnderockUnsavedFile> modified = <MPUnderockUnsavedFile>[
      for (final MPUnsavedFile file in _modifiedFiles())
        if (_isUnnamed(file))
          MPUnderockUnsavedFile(
            path: null,
            name: file.displayName,
            reason: MPUnderockUnsavedReason.unnamed,
          )
        else
          MPUnderockUnsavedFile(
            path: _fileSystem.serverPathOf(file.filename),
            name: _fileSystem.context.basename(file.filename),
            reason: failures[file.filename] ?? MPUnderockUnsavedReason.modified,
          ),
    ];
    final Set<String?> modifiedPaths = modified
        .map((MPUnderockUnsavedFile file) => file.path)
        .toSet();
    final List<MPUnderockUnsavedFile> queued = <MPUnderockUnsavedFile>[
      for (final MapEntry<String, MPUnderockFileStatus> entry
          in _fileSystem.queue.statuses.entries)
        if (!modifiedPaths.contains(entry.key))
          ?_queuedFile(entry.key, entry.value),
    ];

    queued.sort(
      (MPUnderockUnsavedFile a, MPUnderockUnsavedFile b) =>
          a.path!.compareTo(b.path!),
    );

    return <MPUnderockUnsavedFile>[...modified, ...queued];
  }

  /// The file of the queue at [path], `null` when the server has its text.
  static MPUnderockUnsavedFile? _queuedFile(
    String path,
    MPUnderockFileStatus status,
  ) {
    final MPUnderockUnsavedReason? reason = switch (status.state) {
      MPUnderockFileState.saved => null,
      MPUnderockFileState.pending ||
      MPUnderockFileState.sending => MPUnderockUnsavedReason.queued,
      MPUnderockFileState.refused => MPUnderockUnsavedReason.refused,
      MPUnderockFileState.stopped => MPUnderockUnsavedReason.stopped,
    };

    if (reason == null) {
      return null;
    }

    return MPUnderockUnsavedFile(
      path: path,
      name: path.split('/').last,
      reason: reason,
      code: (reason == MPUnderockUnsavedReason.refused)
          ? (status.code ?? '${status.httpStatus}')
          : null,
    );
  }

  bool _isUnnamed(MPUnsavedFile file) =>
      file.isTH2 &&
      (_generalController
              .getTH2FileEditControllerIfExists(file.filename)
              ?.th2File
              .isNewFile ??
          false);

  /// Saves each modified file, goes on after a failure, then waits until the
  /// queue has sent what it can, [timeout] at most in all. It never throws
  /// and opens no dialog: a drawing without a name stays as it is. Two calls
  /// run one after the other.
  Future<MPUnderockSaveReport> saveAll({
    Duration timeout = mpUnderockSaveTimeout,
  }) async {
    final Completer<void> deadline = Completer<void>();
    final Timer timer = _startTimer(timeout, deadline.complete);
    final Map<String, MPUnderockUnsavedReason> failures =
        <String, MPUnderockUnsavedReason>{};
    final Future<void> save = _lastSave.then(
      (_) => _save(failures, deadline: deadline, timeout: timeout),
    );

    _lastSave = save;
    await Future.any(<Future<void>>[save, deadline.future]);
    timer.cancel();

    return MPUnderockSaveReport(
      unsaved: _unsavedFiles(failures),
      stopReason: _fileSystem.queue.stopReason,
    );
  }

  /// Writes each modified file, without waiting for the server: the queue
  /// sends them. It goes on after a failure, never throws and opens no
  /// dialog.
  Future<void> writeAll() => _inTurn(() => _writeFiles());

  /// Writes [file], as [writeAll] does. Returns whether it is written.
  Future<bool> writeFile(MPUnsavedFile file) async {
    MPUnderockUnsavedReason? failure = MPUnderockUnsavedReason.unnamed;

    if (!_isUnnamed(file)) {
      await _inTurn(() async => failure = await _tryToSave(file));
    }

    return failure == null;
  }

  /// Gives their first bytes back at once to the drawings whose changes are
  /// all undone: such a drawing can close without a question, and then
  /// nobody would write it any more.
  void writeOriginals() {
    for (final TH2FileEditController drawing
        in _generalController.th2FileEditControllers) {
      try {
        _drawingWriter.writeOriginal(drawing);
      } on Object catch (error, stackTrace) {
        _logFailure(drawing.filename, error, stackTrace);
      }
    }
  }

  /// Whether a drawing shows a change the person has not accepted yet: the
  /// dialog that simplifies lines is open.
  bool get isTryingChange => _generalController.th2FileEditControllers.any(
    (TH2FileEditController drawing) =>
        drawing.isInteractiveLineSimplificationDialogOpen.value,
  );

  /// Whether the shell lets nobody change the files (T-PMW-22): then nothing
  /// is saved by itself, only on demand. Observable in a MobX reaction.
  bool get isReadOnly => _isReadOnly.value;

  set isReadOnly(bool value) => runInAction(() => _isReadOnly.value = value);

  /// Stops the queue for good.
  void dispose() {
    onDispose?.call();
    _fileSystem.queue.dispose();
  }

  /// Runs [write] once the writes asked before are done. [write] must not
  /// throw.
  Future<void> _inTurn(Future<void> Function() write) =>
      _lastWrite = _lastWrite.then((_) => write());

  /// Runs [change] while no file is written: after the writes asked before,
  /// and before the next ones. It throws what [change] throws.
  Future<void> runAlone(Future<void> Function() change) {
    final Future<void> run = _lastWrite.then((_) => change());

    _lastWrite = run.then((_) {}, onError: (Object _) {});

    return run;
  }

  Future<void> _save(
    Map<String, MPUnderockUnsavedReason> failures, {
    required Completer<void> deadline,
    required Duration timeout,
  }) async {
    await _inTurn(() => _writeFiles(failures: failures, deadline: deadline));

    if (deadline.isCompleted) {
      return;
    }

    /// The next call must not wait for the end of a queue that is stuck.
    await Future.any(<Future<void>>[
      _fileSystem.queue.flush(timeout: timeout),
      deadline.future,
    ]);
  }

  /// Writes each modified file until [deadline] completes, and says in
  /// [failures] why a file, by name, is not written.
  Future<void> _writeFiles({
    Map<String, MPUnderockUnsavedReason>? failures,
    Completer<void>? deadline,
  }) async {
    for (final MPUnsavedFile file in _modifiedFiles()) {
      if (deadline?.isCompleted ?? false) {
        return;
      }

      if (_isUnnamed(file)) {
        continue;
      }

      final MPUnderockUnsavedReason? failure = await _tryToSave(file);

      if (failure != null) {
        failures?[file.filename] = failure;
      }
    }
  }

  /// Saves [file] as [_saveFile] does, but never throws, and remembers a text
  /// that can't be saved as it is.
  Future<MPUnderockUnsavedReason?> _tryToSave(MPUnsavedFile file) async {
    try {
      final MPUnderockUnsavedReason? failure = await _saveFile(file);

      runInAction(() {
        if (failure == MPUnderockUnsavedReason.invalidText) {
          _invalidTexts[file.filename] = _contentOf(file.filename);
        } else {
          _invalidTexts.remove(file.filename);
        }
      });

      return failure;
    } on Object catch (error, stackTrace) {
      _logFailure(file.filename, error, stackTrace);

      return MPUnderockUnsavedReason.saveFailed;
    }
  }

  static void _logFailure(
    String filename,
    Object error,
    StackTrace stackTrace,
  ) => MPLocator().mpLog.e(
    'Could not save $filename in the draft',
    error: error,
    stackTrace: stackTrace,
  );

  /// Saves [file]. Returns why it is not saved, or `null` when it is.
  Future<MPUnderockUnsavedReason?> _saveFile(MPUnsavedFile file) async {
    if (file.isTH2) {
      final TH2FileEditController? drawing = _drawingOf(file);

      /// Closed since: nothing is left to write.
      if (drawing == null) {
        return null;
      }

      return switch (await _drawingWriter.write(drawing)) {
        TH2FileSaveStatus.saved || TH2FileSaveStatus.alreadySaved => null,
        TH2FileSaveStatus.textHasProblems =>
          MPUnderockUnsavedReason.invalidText,

        /// The text changed meanwhile.
        TH2FileSaveStatus.cancelled => MPUnderockUnsavedReason.modified,
        TH2FileSaveStatus.projectChanged ||
        TH2FileSaveStatus.noOpenEditor ||
        TH2FileSaveStatus.saveFailed => MPUnderockUnsavedReason.saveFailed,
      };
    }

    final THTextEditorController? controller = _generalController
        .getTextEditorControllerIfExists(file.filename);

    /// A project file changed without a tab is saved from the project's own
    /// copy of its text.
    if (controller == null) {
      return await MPLocator().thProjectController.saveProjectTextFile(
            file.filename,
          )
          ? null
          : MPUnderockUnsavedReason.saveFailed;
    }

    return switch ((await controller.save()).status) {
      THTextFileSaveStatus.saved || THTextFileSaveStatus.alreadySaved => null,
      THTextFileSaveStatus.supersededBeforeWrite ||
      THTextFileSaveStatus.savedButSuperseded =>
        MPUnderockUnsavedReason.modified,

      /// The text can't be read again, or its encoding lacks one of its
      /// characters.
      THTextFileSaveStatus.reparseFailed ||
      THTextFileSaveStatus.serializationFailed =>
        MPUnderockUnsavedReason.invalidText,
      THTextFileSaveStatus.projectChangedBeforeWrite ||
      THTextFileSaveStatus.writtenAfterProjectChange ||
      THTextFileSaveStatus.unknownPath ||
      THTextFileSaveStatus.unsupportedNode ||
      THTextFileSaveStatus.writeFailed => MPUnderockUnsavedReason.saveFailed,
    };
  }
}
