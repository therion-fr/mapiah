// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mapiah/src/auxiliary/mp_encoding_aux.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/auxiliary/mp_memory_file_system.dart';
import 'package:mapiah/src/controllers/mp_general_controller.dart';
import 'package:mapiah/src/controllers/mp_unsaved_changes_guard.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/controllers/th_text_file_save_result.dart';
import 'package:mapiah/src/mp_file_read_write/th_project_parser.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';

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
/// queue that sends them to the server.
class MPUnderockDraftSaver {
  static final RegExp _notASCIIPattern = RegExp(r'[^\x00-\x7f]');

  final MPUnderockFileSystem _fileSystem;

  final MPUnderockTimerFactory _startTimer;

  /// Completes when the calls of [saveAll] made so far are done.
  Future<void> _lastSave = Future<void>.value();

  MPUnderockDraftSaver({
    required MPUnderockFileSystem fileSystem,
    MPUnderockTimerFactory? startTimer,
  }) : _fileSystem = fileSystem,
       _startTimer = startTimer ?? Timer.new;

  MPGeneralController get _generalController => MPLocator().mpGeneralController;

  /// The files whose text is not on the server: those with changes that are
  /// not saved, in the order of [MPGeneralController.unsavedFiles], then
  /// those of the queue, by path. Observable in a MobX reaction.
  List<MPUnderockUnsavedFile> get unsavedFiles =>
      _unsavedFiles(const <String, MPUnderockUnsavedReason>{});

  /// [failures] says why the last save of a file, by name, failed.
  List<MPUnderockUnsavedFile> _unsavedFiles(
    Map<String, MPUnderockUnsavedReason> failures,
  ) {
    /// Read so an observer follows the drawings that open and close.
    _generalController.th2ControllersRevision;

    final List<MPUnderockUnsavedFile> modified = <MPUnderockUnsavedFile>[
      for (final MPUnsavedFile file in _generalController.unsavedFiles())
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

  Future<void> _save(
    Map<String, MPUnderockUnsavedReason> failures, {
    required Completer<void> deadline,
    required Duration timeout,
  }) async {
    for (final MPUnsavedFile file in _generalController.unsavedFiles()) {
      if (deadline.isCompleted) {
        return;
      }

      if (_isUnnamed(file)) {
        continue;
      }

      try {
        final MPUnderockUnsavedReason? failure = await _saveFile(file);

        if (failure != null) {
          failures[file.filename] = failure;
        }
      } on Object catch (error, stackTrace) {
        MPLocator().mpLog.e(
          'Could not save ${file.filename} in the draft',
          error: error,
          stackTrace: stackTrace,
        );
        failures[file.filename] = MPUnderockUnsavedReason.saveFailed;
      }
    }

    /// The next call must not wait for the end of a queue that is stuck.
    await Future.any(<Future<void>>[
      _fileSystem.queue.flush(timeout: timeout),
      deadline.future,
    ]);
  }

  /// Saves [file]. Returns why it is not saved, or `null` when it is.
  Future<MPUnderockUnsavedReason?> _saveFile(MPUnsavedFile file) async {
    if (file.isTH2) {
      final TH2FileEditController? controller = _generalController
          .getTH2FileEditControllerIfExists(file.filename);

      return switch (await controller?.saveTH2File()) {
        TH2FileSaveStatus.saved || TH2FileSaveStatus.alreadySaved => null,
        TH2FileSaveStatus.textHasProblems =>
          MPUnderockUnsavedReason.invalidText,

        /// Another operation of the file is under way.
        TH2FileSaveStatus.cancelled => MPUnderockUnsavedReason.modified,
        TH2FileSaveStatus.projectChanged ||
        TH2FileSaveStatus.noOpenEditor ||
        TH2FileSaveStatus.saveFailed ||
        null => MPUnderockUnsavedReason.saveFailed,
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

    if (!controller.isProjectBound) {
      return _saveOutsideProject(controller);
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

  /// Saves the text of [controller], a file outside the project:
  /// [THTextEditorController.save] does nothing for one.
  Future<MPUnderockUnsavedReason?> _saveOutsideProject(
    THTextEditorController controller,
  ) async {
    final String path = controller.canonicalPath;
    final Uint8List? bytes = _encode(controller.content);

    if (bytes == null) {
      return MPUnderockUnsavedReason.invalidText;
    }

    _fileSystem.writeAsBytesSync(path, bytes);

    /// Reading the file just written makes it the saved text of the tab.
    await controller.revert();

    return controller.isDirty ? MPUnderockUnsavedReason.saveFailed : null;
  }

  /// [content] in the encoding it declares, `null` when that encoding lacks
  /// one of its characters.
  static Uint8List? _encode(String content) {
    final String encoding = _encodingOf(content);

    try {
      final Uint8List bytes = MPEncodingAux.encode(content, encoding);
      final String decoded = MPEncodingAux.decode(
        bytes,
        encoding,
        escapeInvalidBytes: true,
      );

      return (decoded == content) ? bytes : null;
    } on ArgumentError {
      return null;
    } on FormatException {
      return null;
    }
  }

  /// The encoding that [content] declares, as the parser finds it in a file.
  static String _encodingOf(String content) {
    const String path = '/content.th';
    final MPMemoryFileSystem memory = MPMemoryFileSystem();

    /// The declaration is in ASCII. The other characters could not be read
    /// in the encoding it names.
    memory.writeAsBytesSync(
      path,
      ascii.encode(content.replaceAll(_notASCIIPattern, '?')),
    );

    return THProjectParser.readFileContent(path, fileSystem: memory).encoding;
  }
}
