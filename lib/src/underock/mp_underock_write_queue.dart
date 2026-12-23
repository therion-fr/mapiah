// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mobx/mobx.dart';

/// Where the last change of a file is on its way to the server.
enum MPUnderockFileState {
  /// The server has the text.
  saved,

  /// The text waits for its turn, or for a new attempt after a cut.
  pending,

  /// A request of the file is under way.
  sending,

  /// The server refuses this text. The queue keeps it.
  refused,

  /// The whole queue waits for [MPUnderockWriteQueue.resume].
  stopped,
}

/// Why the whole queue is stopped.
enum MPUnderockStopReason {
  /// The person must log in again.
  sessionExpired,

  /// The person has no right to change the repository, or not any more.
  noRight,

  /// The draft is being updated: conflicts wait for a choice.
  updating,
}

/// The state of a file in the queue.
class MPUnderockFileStatus {
  final MPUnderockFileState state;

  /// The HTTP status and the code of the refusal, when [state] is
  /// [MPUnderockFileState.refused]. The server does not always give a code.
  final int? httpStatus;
  final String? code;

  /// Why the queue is stopped, when [state] is
  /// [MPUnderockFileState.stopped].
  final MPUnderockStopReason? stopReason;

  /// Whether the last attempt had no answer that counts, when [state] is
  /// [MPUnderockFileState.pending]: the queue tries again later.
  final bool isAfterCut;

  const MPUnderockFileStatus(
    this.state, {
    this.httpStatus,
    this.code,
    this.stopReason,
    this.isAfterCut = false,
  });

  @override
  bool operator ==(Object other) =>
      (other is MPUnderockFileStatus) &&
      (other.state == state) &&
      (other.httpStatus == httpStatus) &&
      (other.code == code) &&
      (other.stopReason == stopReason) &&
      (other.isAfterCut == isAfterCut);

  @override
  int get hashCode =>
      Object.hash(state, httpStatus, code, stopReason, isAfterCut);

  @override
  String toString() =>
      'MPUnderockFileStatus(${state.name}, $httpStatus, $code, '
      '${stopReason?.name}, $isAfterCut)';
}

/// What the server has at a path, as far as Mapiah knows.
class MPUnderockServerFile {
  /// Whether there is a file.
  final bool exists;

  /// Its content, `null` when there is no file or when nobody has read it.
  final MPUnderockContent? content;

  const MPUnderockServerFile.absent() : exists = false, content = null;

  const MPUnderockServerFile.unread() : exists = true, content = null;

  const MPUnderockServerFile.read(MPUnderockContent this.content)
    : exists = true;
}

/// Starts a timer: [Timer.new], except in the tests.
typedef MPUnderockTimerFactory = Timer Function(
  Duration delay,
  void Function() callback,
);

enum _MPRequestKind { read, create, replace, delete }

/// A request, which is sent again as it is after a cut: the server may have
/// done what it asks.
class _MPRequest {
  final _MPRequestKind kind;

  /// The bytes to write, for a creation or a replacement.
  final Uint8List? bytes;

  /// The fingerprint of the file to replace or delete.
  final String? fingerprint;

  /// Whether an earlier attempt may have reached the server.
  bool mayBeDone = false;

  _MPRequest(this.kind, {this.bytes, this.fingerprint});
}

/// A file the queue looks after.
class _MPQueuedFile {
  final String path;

  /// What the server has.
  MPUnderockServerFile server;

  /// The bytes Mapiah wants the server to have, `null` for no file.
  Uint8List? wanted;

  /// The request under way, or to send again.
  _MPRequest? request;

  bool isRequestRunning = false;

  /// The wait before the next attempt.
  Timer? retryTimer;

  int cutCount = 0;

  /// The refusal of [wanted], or of an older text of the same file when
  /// [isConflict].
  MPUnderockRefusal<Object?>? refusal;

  /// Whether the file of the server is not the one Mapiah started from: then
  /// no text is sent any more, not to erase somebody else's.
  bool isConflict = false;

  /// The file this one was renamed to: it must be on the server before this
  /// one is deleted.
  _MPQueuedFile? renamedTo;

  /// What [wanted] was before the rename, to give it back if the server
  /// refuses [renamedTo].
  Uint8List? wantedBeforeRename;

  _MPQueuedFile({required this.path, required this.server})
    : wanted = server.content?.bytes;

  /// Whether the server has what Mapiah wants, with no request that can still
  /// change it.
  bool get isSettled {
    final Uint8List? wantedBytes = wanted;

    if (request != null) {
      return false;
    }

    if (wantedBytes == null) {
      return !server.exists;
    }

    final MPUnderockContent? content = server.content;

    return (content != null) &&
        const ListEquality<int>().equals(content.bytes, wantedBytes);
  }
}

/// Sends the changes of the files of a draft to the server, in the
/// background: one request at a time for each file, and only its last text
/// when it changed several times meanwhile.
///
/// Each request says which text of the server it replaces, so it never
/// erases a text Mapiah doesn't know. A text the server refuses for that
/// reason is kept and never sent again.
class MPUnderockWriteQueue {
  final MPUnderockClient _client;

  final MPUnderockTimerFactory _startTimer;

  /// Called when the queue gives a file back: the one of the server after
  /// [discardRefused], or one whose rename the server refused. It says its
  /// path and its bytes, `null` for no file.
  void Function(String path, Uint8List? bytes)? onFileRestored;

  final Map<String, _MPQueuedFile> _files = <String, _MPQueuedFile>{};

  /// The state of each file changed since the start, by path. A deleted
  /// file leaves it once the server has deleted it.
  final ObservableMap<String, MPUnderockFileStatus> statuses =
      ObservableMap<String, MPUnderockFileStatus>();

  final Observable<MPUnderockStopReason?> _stopReason =
      Observable<MPUnderockStopReason?>(null);

  /// The calls of [flush] that wait.
  final List<Completer<void>> _flushWaiters = <Completer<void>>[];

  int _runningRequests = 0;

  /// Whether no request starts, until [release].
  bool _isHeld = false;

  /// Completes when no request runs any more, for [hold].
  Completer<void>? _quiet;

  bool _isSendScheduled = false;

  bool _isDisposed = false;

  MPUnderockWriteQueue({
    required MPUnderockClient client,
    MPUnderockTimerFactory? startTimer,
    this.onFileRestored,
  }) : _client = client,
       _startTimer = startTimer ?? Timer.new;

  /// Why the queue is stopped, `null` when it is not. Observable.
  MPUnderockStopReason? get stopReason => _stopReason.value;

  /// Whether the queue already knows what the server has at [path].
  bool isTracked(String path) => _files.containsKey(path);

  /// Tells the queue what the server has at [path], before its first change.
  void track(String path, MPUnderockServerFile server) {
    assert(!isTracked(path), '$path is already tracked');

    _files[path] = _MPQueuedFile(path: path, server: server);
  }

  /// The paths of the files the queue looks after.
  Iterable<String> get trackedPaths => _files.keys;

  /// What the server has at [path], as far as the queue knows, `null` when it
  /// does not look after the file.
  MPUnderockServerFile? serverFileOf(String path) => _files[path]?.server;

  /// Whether the last change of the file at [path] is not on the server.
  bool isUnsaved(String path) {
    final _MPQueuedFile? file = _files[path];

    return (file != null) && _isUnsaved(file);
  }

  /// Sends nothing any more until [release]. Completes when no request runs.
  Future<void> hold() async {
    _isHeld = true;

    if (_runningRequests > 0) {
      await (_quiet ??= Completer<void>()).future;
    }
  }

  void release() {
    _isHeld = false;
    _scheduleSend();
  }

  /// Forgets the file at [path] with its text that is not on the server, as if
  /// it had never changed. A file that was renamed to it is given back by
  /// [onFileRestored]. The queue must be held.
  void forget(String path) {
    assert(_isHeld && (_runningRequests == 0), 'a request may still run');

    final _MPQueuedFile? file = _files.remove(path);

    if (file == null) {
      return;
    }

    _cancelRetryTimer(file);
    runInAction(() => statuses.remove(path));

    for (final _MPQueuedFile source in _files.values.toList()) {
      if (source.renamedTo == file) {
        source.renamedTo = null;
        _restoreRenamedFile(source);
        source.wantedBeforeRename = null;
      }
    }
  }

  /// Tries again a text refused as the file had changed on the server, when
  /// the server is back to the file Mapiah started from: the one of
  /// [fingerprint], or no file when it is `null`.
  void retryIfKnown(String path, String? fingerprint) {
    final _MPQueuedFile? file = _files[path];

    if ((file == null) ||
        !file.isConflict ||
        (file.server.exists != (fingerprint != null)) ||
        (file.server.content?.fingerprint != fingerprint)) {
      return;
    }

    file
      ..isConflict = false
      ..refusal = null;
    _updateStatus(file);
  }

  /// Makes [bytes] the text of the tracked file at [path].
  void write(String path, Uint8List bytes) {
    final _MPQueuedFile file = _files[path]!;

    file.renamedTo = null;
    _want(file, bytes);
  }

  /// Deletes the tracked file at [path].
  void delete(String path) {
    final _MPQueuedFile file = _files[path]!;

    file.renamedTo = null;
    _want(file, null);
  }

  /// Makes [bytes] the text of the tracked file at [destination], and deletes
  /// the tracked file at [source] once the server has it. If the server
  /// refuses [destination], [source] is given back by [onFileRestored].
  ///
  /// The caller must have renamed its own file before, as the refusal may be
  /// known already.
  void rename({
    required String source,
    required String destination,
    required Uint8List bytes,
  }) {
    if (source == destination) {
      return;
    }

    final _MPQueuedFile sourceFile = _files[source]!;
    final _MPQueuedFile destinationFile = _files[destination]!;

    write(destination, bytes);

    /// A file renamed to [source] just before is now renamed to
    /// [destination].
    for (final _MPQueuedFile file in _files.values) {
      if (file.renamedTo == sourceFile) {
        file.renamedTo = destinationFile;
      }
    }

    sourceFile.renamedTo = destinationFile;
    sourceFile.wantedBeforeRename = sourceFile.wanted;
    _want(sourceFile, null);
    _settleRenamesTo(destinationFile);
  }

  void _want(_MPQueuedFile file, Uint8List? bytes) {
    file.wanted = bytes;

    if (!file.isConflict) {
      file.refusal = null;
    }

    final _MPRequest? request = file.request;

    if ((request != null) && !file.isRequestRunning && !request.mayBeDone) {
      file.request = null;
    }

    _updateStatus(file);
    _scheduleSend();
  }

  /// Sends the requests that can be, once the code that runs now is done: a
  /// file written several times in a row is sent once.
  void _scheduleSend() {
    if (_isSendScheduled) {
      return;
    }

    _isSendScheduled = true;
    scheduleMicrotask(() {
      _isSendScheduled = false;
      _sendAll();
    });
  }

  void _sendAll() {
    for (final _MPQueuedFile file in _files.values.toList()) {
      if (_canSend(file)) {
        unawaited(_sendNext(file));
      }
    }

    _completeFlushes();
  }

  /// Whether a request of [file] can be sent now.
  bool _canSend(_MPQueuedFile file) {
    if (_isDisposed ||
        _isHeld ||
        (stopReason != null) ||
        (_runningRequests >= mpUnderockMaxParallelRequests) ||
        file.isRequestRunning ||
        (file.retryTimer != null) ||
        (file.refusal != null)) {
      return false;
    }

    if (file.request != null) {
      return true;
    }

    return !file.isSettled && !_waitsForRename(file);
  }

  /// Whether [file] waits for the file it was renamed to before it is
  /// deleted.
  bool _waitsForRename(_MPQueuedFile file) {
    final _MPQueuedFile? renamedTo = file.renamedTo;

    return (renamedTo != null) && !renamedTo.isSettled;
  }

  /// The request that takes the server from what it has to what [file]
  /// wants.
  _MPRequest _nextRequest(_MPQueuedFile file) {
    final MPUnderockServerFile server = file.server;
    final Uint8List? wanted = file.wanted;

    if (!server.exists) {
      return _MPRequest(_MPRequestKind.create, bytes: wanted);
    }

    final String? fingerprint = server.content?.fingerprint;

    if (fingerprint == null) {
      return _MPRequest(_MPRequestKind.read);
    }

    return _MPRequest(
      (wanted == null) ? _MPRequestKind.delete : _MPRequestKind.replace,
      bytes: wanted,
      fingerprint: fingerprint,
    );
  }

  Future<void> _sendNext(_MPQueuedFile file) async {
    final _MPRequest request = file.request ??= _nextRequest(file);

    file.isRequestRunning = true;
    _runningRequests++;
    _updateStatus(file);

    final MPUnderockResult<MPUnderockServerFile> result = await _send(
      file.path,
      request,
    );

    _runningRequests--;
    file.isRequestRunning = false;

    switch (result) {
      case MPUnderockData<MPUnderockServerFile>(
        value: final MPUnderockServerFile server,
      ):
        file.server = server;
        file.request = null;
        file.cutCount = 0;
      case MPUnderockCut<MPUnderockServerFile>():
        _retryLater(file, request);
      case final MPUnderockRefusal<MPUnderockServerFile> refusal:
        _handleRefusal(file, request, refusal);
    }

    _updateStatus(file);
    _settleRenamesTo(file);
    _sendAll();

    if (_runningRequests == 0) {
      _quiet?.complete();
      _quiet = null;
    }
  }

  /// Sends [request] and gives what the server then has at [path].
  Future<MPUnderockResult<MPUnderockServerFile>> _send(
    String path,
    _MPRequest request,
  ) async {
    switch (request.kind) {
      case _MPRequestKind.read:
        return _readServerFile(path);
      case _MPRequestKind.create:
        final MPUnderockResult<String> result = await _client.create(
          path,
          request.bytes!,
        );

        return _isRefusedWith(result, MPUnderockRefusal.fileExistsCode)
            ? _compareExisting(path, request.bytes!, result)
            : _written(result, request.bytes!);
      case _MPRequestKind.replace:
        return _written(
          await _client.replace(
            path,
            request.bytes!,
            fingerprint: request.fingerprint!,
          ),
          request.bytes!,
        );
      case _MPRequestKind.delete:
        return _deleted(
          await _client.delete(path, fingerprint: request.fingerprint!),
        );
    }
  }

  static bool _isRefusedWith(MPUnderockResult<Object?> result, String code) =>
      (result is MPUnderockRefusal<Object?>) && (result.code == code);

  static MPUnderockResult<MPUnderockServerFile> _written(
    MPUnderockResult<String> result,
    Uint8List bytes,
  ) => switch (result) {
    MPUnderockData<String>(value: final String fingerprint) =>
      MPUnderockData<MPUnderockServerFile>(
        MPUnderockServerFile.read(
          MPUnderockContent(bytes: bytes, fingerprint: fingerprint),
        ),
      ),
    final MPUnderockRefusal<String> refusal => refusal.cast(),
    final MPUnderockCut<String> cut => cut.cast(),
  };

  /// A file that is not there any more is deleted: the answer to an earlier
  /// attempt was lost, or somebody else deleted it.
  static MPUnderockResult<MPUnderockServerFile> _deleted(
    MPUnderockResult<void> result,
  ) => switch (result) {
    MPUnderockData<void>() => const MPUnderockData<MPUnderockServerFile>(
      MPUnderockServerFile.absent(),
    ),
    MPUnderockRefusal<void>(status: MPUnderockRefusal.notFound) =>
      const MPUnderockData<MPUnderockServerFile>(MPUnderockServerFile.absent()),
    final MPUnderockRefusal<void> refusal => refusal.cast(),
    final MPUnderockCut<void> cut => cut.cast(),
  };

  /// What the server has at [path].
  Future<MPUnderockResult<MPUnderockServerFile>> _readServerFile(
    String path,
  ) async => switch (await _client.readBytes(path)) {
    MPUnderockData<MPUnderockContent>(value: final MPUnderockContent content) =>
      MPUnderockData<MPUnderockServerFile>(MPUnderockServerFile.read(content)),
    MPUnderockRefusal<MPUnderockContent>(status: MPUnderockRefusal.notFound) =>
      const MPUnderockData<MPUnderockServerFile>(MPUnderockServerFile.absent()),
    final MPUnderockRefusal<MPUnderockContent> refusal => refusal.cast(),
    final MPUnderockCut<MPUnderockContent> cut => cut.cast(),
  };

  /// After the server refused to create [path] because it exists: the file is
  /// the one to create when it has the same [bytes], as when the answer to an
  /// earlier attempt was lost. Otherwise it is somebody else's, and the
  /// refusal [refused] stands.
  Future<MPUnderockResult<MPUnderockServerFile>> _compareExisting(
    String path,
    Uint8List bytes,
    MPUnderockResult<String> refused,
  ) async {
    final MPUnderockResult<MPUnderockServerFile> result = await _readServerFile(
      path,
    );

    switch (result) {
      case MPUnderockData<MPUnderockServerFile>(
        value: final MPUnderockServerFile server,
      ):
        if (!server.exists) {
          return MPUnderockCut<MPUnderockServerFile>(
            StateError('$path was deleted meanwhile'),
          );
        }

        return const ListEquality<int>().equals(server.content!.bytes, bytes)
            ? result
            : _written(refused, bytes);
      case MPUnderockCut<MPUnderockServerFile>():
        return result;
      case final MPUnderockRefusal<MPUnderockServerFile> refusal:
        return (refusal.isTemporary || (_stopReasonOf(refusal) != null))
            ? result
            : _written(refused, bytes);
    }
  }

  void _handleRefusal(
    _MPQueuedFile file,
    _MPRequest request,
    MPUnderockRefusal<Object?> refusal,
  ) {
    final MPUnderockStopReason? reason = _stopReasonOf(refusal);

    if (reason != null) {
      if (!request.mayBeDone) {
        file.request = null;
      }

      _stop(reason);

      return;
    }

    if (refusal.isTemporary) {
      _retryLater(file, request);

      return;
    }

    file.request = null;
    file.cutCount = 0;
    file.isConflict =
        (refusal.code == MPUnderockRefusal.fileChangedCode) ||
        (refusal.code == MPUnderockRefusal.fileExistsCode);

    /// A newer text than the refused one, or a deletion, gets its own try.
    if (file.isConflict ||
        (request.kind == _MPRequestKind.read) ||
        const ListEquality<int>().equals(request.bytes, file.wanted)) {
      file.refusal = refusal;
    }
  }

  static MPUnderockStopReason? _stopReasonOf(
    MPUnderockRefusal<Object?> refusal,
  ) {
    if (refusal.status == MPUnderockRefusal.unauthorized) {
      return MPUnderockStopReason.sessionExpired;
    }

    return switch (refusal.code) {
      MPUnderockRefusal.noRightCode => MPUnderockStopReason.noRight,
      MPUnderockRefusal.updatingCode => MPUnderockStopReason.updating,
      _ => null,
    };
  }

  void _stop(MPUnderockStopReason reason) {
    runInAction(() => _stopReason.value = reason);
    _files.values.forEach(_cancelRetryTimer);
    _files.values.forEach(_updateStatus);
  }

  static void _cancelRetryTimer(_MPQueuedFile file) {
    file.retryTimer?.cancel();
    file.retryTimer = null;
  }

  void _retryLater(_MPQueuedFile file, _MPRequest request) {
    request.mayBeDone = true;

    final int delayIndex = math.min(
      file.cutCount,
      mpUnderockRetryDelays.length - 1,
    );

    file.cutCount++;

    if (_isDisposed || (stopReason != null)) {
      return;
    }

    file.retryTimer = _startTimer(mpUnderockRetryDelays[delayIndex], () {
      file.retryTimer = null;
      _sendAll();
    });
  }

  /// Gives back the files renamed to [file] when the server refuses it, and
  /// forgets the renames that are done: the caller sends what they need.
  void _settleRenamesTo(_MPQueuedFile file) {
    if (!file.isSettled && (file.refusal == null)) {
      return;
    }

    for (final _MPQueuedFile source in _files.values.toList()) {
      if (source.renamedTo != file) {
        continue;
      }

      source.renamedTo = null;

      if (file.refusal != null) {
        _restoreRenamedFile(source);
      }

      source.wantedBeforeRename = null;
    }
  }

  void _restoreRenamedFile(_MPQueuedFile file) {
    file.wanted = file.wantedBeforeRename;
    _updateStatus(file);
    onFileRestored?.call(file.path, file.wanted);
  }

  void _updateStatus(_MPQueuedFile file) {
    final MPUnderockFileStatus? status = _statusOf(file);

    runInAction(() {
      if (status == null) {
        statuses.remove(file.path);
      } else {
        statuses[file.path] = status;
      }
    });
  }

  /// The status of [file], `null` once it is deleted, and for a file that was
  /// never changed.
  MPUnderockFileStatus? _statusOf(_MPQueuedFile file) {
    final MPUnderockRefusal<Object?>? refusal = file.refusal;

    if (refusal != null) {
      return MPUnderockFileStatus(
        MPUnderockFileState.refused,
        httpStatus: refusal.status,
        code: refusal.code,
      );
    }

    if (file.isRequestRunning) {
      return const MPUnderockFileStatus(MPUnderockFileState.sending);
    }

    if (file.isSettled) {
      return (file.wanted == null)
          ? null
          : const MPUnderockFileStatus(MPUnderockFileState.saved);
    }

    final MPUnderockStopReason? reason = stopReason;

    if (reason != null) {
      return MPUnderockFileStatus(
        MPUnderockFileState.stopped,
        stopReason: reason,
      );
    }

    return MPUnderockFileStatus(
      MPUnderockFileState.pending,
      isAfterCut: file.cutCount > 0,
    );
  }

  /// The paths of the files whose last change is not on the server, sorted.
  List<String> get unsavedPaths => _files.values
      .where(_isUnsaved)
      .map((_MPQueuedFile file) => file.path)
      .sorted();

  static bool _isUnsaved(_MPQueuedFile file) =>
      (file.refusal != null) || !file.isSettled;

  /// Tries at once what waits for a new attempt, then waits until every file
  /// is on the server, is refused or is stopped, [timeout] at most. Gives
  /// the paths of the files that are not on the server.
  Future<List<String>> flush({
    Duration timeout = mpUnderockFlushTimeout,
  }) async {
    if (stopReason == null) {
      _files.values.forEach(_cancelRetryTimer);
      _sendAll();
    }

    if (_isWorking) {
      final Completer<void> waiter = Completer<void>();
      final Timer timer = _startTimer(timeout, () => _completeFlush(waiter));

      _flushWaiters.add(waiter);
      await waiter.future;
      timer.cancel();
    }

    return unsavedPaths;
  }

  /// Whether some file can still reach the server by itself.
  bool get _isWorking =>
      (_runningRequests > 0) ||
      ((stopReason == null) &&
          _files.values.any(
            (_MPQueuedFile file) => (file.refusal == null) && _isUnsaved(file),
          ));

  void _completeFlushes() {
    if (_isWorking) {
      return;
    }

    _flushWaiters.toList().forEach(_completeFlush);
  }

  void _completeFlush(Completer<void> waiter) {
    if (_flushWaiters.remove(waiter)) {
      waiter.complete();
    }
  }

  /// Sends again after the queue stopped: the person logged in, or finished
  /// the update of the draft.
  void resume() {
    if (stopReason == null) {
      return;
    }

    runInAction(() => _stopReason.value = null);

    for (final _MPQueuedFile file in _files.values) {
      file.cutCount = 0;

      if (statuses.containsKey(file.path) || _isUnsaved(file)) {
        _updateStatus(file);
      }
    }

    _scheduleSend();
  }

  /// The text the server refuses for the file at [path], `null` when none is
  /// or when what it refuses is a deletion.
  Uint8List? refusedBytes(String path) {
    final _MPQueuedFile? file = _files[path];
    final Uint8List? wanted = file?.wanted;

    if ((file?.refusal == null) || (wanted == null)) {
      return null;
    }

    return Uint8List.fromList(wanted);
  }

  /// Forgets the refused text of the file at [path] and takes the server's
  /// file instead. Returns false, and forgets nothing, when no text is
  /// refused there, when the server's file can't be read or when the text
  /// changed meanwhile.
  Future<bool> discardRefused(String path) async {
    final _MPQueuedFile? file = _files[path];

    if (file?.refusal == null) {
      return false;
    }

    final Uint8List? discarded = file!.wanted;
    final MPUnderockResult<MPUnderockServerFile> result = await _readServerFile(
      path,
    );

    if ((result is! MPUnderockData<MPUnderockServerFile>) ||
        (file.refusal == null) ||
        !identical(file.wanted, discarded)) {
      return false;
    }

    file.server = result.value;
    file.wanted = result.value.content?.bytes;
    file.refusal = null;
    file.isConflict = false;
    _updateStatus(file);
    onFileRestored?.call(path, file.wanted);
    _scheduleSend();

    return true;
  }

  /// Stops every timer. The queue can't be used afterwards.
  void dispose() {
    _isDisposed = true;
    _files.values.forEach(_cancelRetryTimer);
  }
}
