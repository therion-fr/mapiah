// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:io' show FileSystemException;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/auxiliary/mp_therion_backend.dart';
import 'package:mapiah/src/auxiliary/mp_windows_therion_runner.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_compilation.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_draft_saver.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';

/// Gives the file at an address to the person, telling whether it could:
/// `mpUnderockDownload`, except in the tests.
typedef MPUnderockDownloader = bool Function(
  Uri url, {
  required String fileName,
});

/// A compilation of the draft on the server: it saves the draft, launches the
/// compilation and follows it to its end.
class MPUnderockTherionRun implements MPTherionRun {
  static const int _lineFeed = 0x0a;

  final MPUnderockClient _client;

  final MPUnderockWriteQueue _queue;

  final MPUnderockDraftSaver _draftSaver;

  /// The path of the configuration file, relative to the repository.
  final String rootFile;

  final MPTherionOutputCallback _onOutput;

  final void Function()? _onLaunch;

  final void Function(String id)? _onStarted;

  final MPUnderockTimerFactory _startTimer;

  final MPUnderockDownloader _download;

  /// The end of [execute]. It is completed as soon as the person stops the
  /// run, before the server knows it.
  final Completer<MPTherionExecutionResult> _result =
      Completer<MPTherionExecutionResult>();

  bool _isStopped = false;

  /// What the server last said of the compilation, `null` until it accepts
  /// it.
  MPUnderockCompilation? _compilation;

  Timer? _readTimer;

  /// The last line written about the state of the compilation.
  String? _lastStateLine;

  MPUnderockTherionRun({
    required MPUnderockClient client,
    required MPUnderockWriteQueue queue,
    required MPUnderockDraftSaver draftSaver,
    required this.rootFile,
    required MPTherionOutputCallback onOutput,
    void Function()? onLaunch,
    void Function(String id)? onStarted,
    required MPUnderockTimerFactory startTimer,
    required MPUnderockDownloader download,
  }) : _client = client,
       _queue = queue,
       _draftSaver = draftSaver,
       _onOutput = onOutput,
       _onLaunch = onLaunch,
       _onStarted = onStarted,
       _startTimer = startTimer,
       _download = download;

  @override
  Future<MPTherionExecutionResult> execute() {
    unawaited(_run().then<void>(_end, onError: _result.completeErrorIfPending));

    return _result.future;
  }

  /// Ends the run with [message] as its failure, or as a success when it is
  /// `null`. Does nothing after a [stop].
  void _end(String? message) {
    if (_result.isCompleted) {
      return;
    }

    _result.complete(
      MPTherionExecutionResult(
        success: message == null,
        commandLine: '',
        standardOutput: '',
        standardError: '',
        localizedErrorMessage: message,
      ),
    );
  }

  /// The whole run. Returns what to tell the person when it fails, `null`
  /// when Therion ended without an error. What it returns after a [stop]
  /// does not count.
  Future<String?> _run() async {
    _write(MPUnderockMessages.saving);

    /// The person asks for a new try, maybe after logging in again.
    _queue.resume();
    _onLaunch?.call();

    final MPUnderockSaveReport report = await _draftSaver.saveAll();

    if (_isStopped) {
      return null;
    }

    /// A drawing without a name is not in the project yet.
    final List<MPUnderockUnsavedFile> unsaved = report.unsaved
        .where(
          (MPUnderockUnsavedFile file) =>
              file.reason != MPUnderockUnsavedReason.unnamed,
        )
        .toList();

    if (unsaved.isNotEmpty) {
      return MPUnderockMessages.unsavedDraft(
        unsaved,
        stopReason: report.stopReason,
      );
    }

    final MPUnderockResult<MPUnderockCompilation> launched = await _client
        .launchCompilation(rootFile);

    if (launched is! MPUnderockData<MPUnderockCompilation>) {
      return _messageOf(_launchProblemOf(launched), launched);
    }

    final MPUnderockCompilation compilation = launched.value;

    _compilation = compilation;
    _onStarted?.call(compilation.id);

    if (_isStopped) {
      await _stopCompilation(compilation);

      return null;
    }

    _writeState(compilation);

    return _follow(compilation);
  }

  /// Reads the state of [compilation] until it is over. Returns as [_run].
  Future<String?> _follow(MPUnderockCompilation compilation) async {
    MPUnderockCompilation current = compilation;
    Duration delay = mpUnderockFirstCompilationReadDelay;
    int failureCount = 0;

    while (!current.state.isOver) {
      await _wait(delay);

      final MPUnderockResult<MPUnderockCompilation> result = await _client
          .readCompilation(current.id);

      if (_isStopped) {
        return null;
      }

      switch (result) {
        case MPUnderockData<MPUnderockCompilation>(
          value: final MPUnderockCompilation read,
        ):
          current = read;
          _compilation = read;
          _writeState(read);
          failureCount = 0;
          delay = mpUnderockCompilationReadDelay;
        case MPUnderockRefusal<MPUnderockCompilation>(isTemporary: false):
          return _messageOf(_followProblemOf(result), result);
        case MPUnderockRefusal<MPUnderockCompilation>() ||
            MPUnderockCut<MPUnderockCompilation>():
          failureCount++;

          if (failureCount >= mpUnderockMaxCompilationReadFailures) {
            return _messageOf(MPUnderockCompilationProblem.followLost, result);
          }

          if (failureCount == 1) {
            _write(MPUnderockMessages.followRetried);
          }

          delay =
              mpUnderockRetryDelays[math.min(
                failureCount - 1,
                mpUnderockRetryDelays.length - 1,
              )];
      }
    }

    current.diagnostics
        .map(MPUnderockMessages.adviceLineOf)
        .nonNulls
        .forEach(_write);

    return _failureOf(current);
  }

  /// Waits for [delay]. It never completes after a [stop].
  Future<void> _wait(Duration delay) {
    final Completer<void> isOver = Completer<void>();

    _readTimer = _startTimer(delay, isOver.complete);

    return isOver.future;
  }

  /// Why [compilation], which is over, failed, `null` when it did not.
  static String? _failureOf(MPUnderockCompilation compilation) {
    final String? reason = compilation.reason;
    final int? exitCode = compilation.exitCode;

    if (compilation.state == MPUnderockCompilationState.stopped) {
      return MPUnderockMessages.compilationProblem(
        MPUnderockCompilationProblem.stopped,
      );
    }

    if (compilation.state == MPUnderockCompilationState.failed) {
      if (reason != null) {
        return MPUnderockMessages.compilationProblem(
          MPUnderockCompilationProblem.ofReason(reason),
          detail: reason,
        );
      }

      if (exitCode == mpUnderockKilledExitCode) {
        return MPUnderockMessages.compilationProblem(
          MPUnderockCompilationProblem.killed,
          detail: 'code $exitCode',
        );
      }
    }

    if (compilation.outputs.isEmpty) {
      return MPUnderockMessages.compilationProblem(
        MPUnderockCompilationProblem.outputsDeleted,
      );
    }

    return (compilation.state == MPUnderockCompilationState.failed)
        ? MPUnderockMessages.compilationProblem(
            MPUnderockCompilationProblem.therionFailed,
            detail: (exitCode == null) ? null : 'code $exitCode',
          )
        : null;
  }

  static MPUnderockCompilationProblem _launchProblemOf(
    MPUnderockResult<MPUnderockCompilation> result,
  ) => switch (result) {
    MPUnderockRefusal<MPUnderockCompilation>(
      code: MPUnderockRefusal.noCompilationCode,
    ) =>
      MPUnderockCompilationProblem.unavailable,
    MPUnderockRefusal<MPUnderockCompilation>(
      status: MPUnderockRefusal.notFound,
    ) =>
      MPUnderockCompilationProblem.noRootFile,
    MPUnderockRefusal<MPUnderockCompilation>(
      code: MPUnderockRefusal.tooManyCompilationsCode,
    ) =>
      MPUnderockCompilationProblem.tooMany,

    /// The request may have reached the server: another one would count
    /// twice.
    MPUnderockRefusal<MPUnderockCompilation>(
      status: >= MPUnderockRefusal.firstServerError,
    ) ||
    MPUnderockCut<MPUnderockCompilation>() =>
      MPUnderockCompilationProblem.launchCut,
    _ => _refusalProblemOf(result),
  };

  static MPUnderockCompilationProblem _followProblemOf(
    MPUnderockResult<MPUnderockCompilation> result,
  ) => switch (result) {
    MPUnderockRefusal<MPUnderockCompilation>(
      code: MPUnderockRefusal.noCompilationCode,
    ) =>
      MPUnderockCompilationProblem.unavailable,
    MPUnderockRefusal<MPUnderockCompilation>(
      status: MPUnderockRefusal.notFound,
    ) =>
      MPUnderockCompilationProblem.forgotten,
    _ => _refusalProblemOf(result),
  };

  static MPUnderockCompilationProblem _refusalProblemOf(
    MPUnderockResult<MPUnderockCompilation> result,
  ) => switch (result) {
    MPUnderockRefusal<MPUnderockCompilation>(
      status: MPUnderockRefusal.unauthorized,
    ) =>
      MPUnderockCompilationProblem.sessionExpired,
    MPUnderockRefusal<MPUnderockCompilation>(
      code: MPUnderockRefusal.noRightCode,
    ) =>
      MPUnderockCompilationProblem.noRight,
    _ => MPUnderockCompilationProblem.requestRefused,
  };

  static String _messageOf(
    MPUnderockCompilationProblem problem,
    MPUnderockResult<MPUnderockCompilation> result,
  ) => MPUnderockMessages.compilationProblem(
    problem,
    detail: MPUnderockMessages.detailOf(result),
  );

  void _write(String line) {
    if (!_isStopped) {
      _onOutput('$line\n');
    }
  }

  /// Writes the state of [compilation] when it changed.
  void _writeState(MPUnderockCompilation compilation) {
    final String line = MPUnderockMessages.stateOf(compilation);

    if (line != _lastStateLine) {
      _lastStateLine = line;
      _write(line);
    }
  }

  @override
  void stop() {
    if (_isStopped || _result.isCompleted) {
      return;
    }

    _isStopped = true;
    _readTimer?.cancel();

    final MPUnderockCompilation? compilation = _compilation;

    /// Without one, [_run] stops before the launch, or stops the compilation
    /// once the server gives its identifier.
    if (compilation != null) {
      unawaited(_stopCompilation(compilation));
    }

    _end(
      MPUnderockMessages.compilationProblem(
        MPUnderockCompilationProblem.stopped,
      ),
    );
  }

  /// Tells the server to stop [compilation]. Nobody waits for the answer: a
  /// failure is only logged.
  Future<void> _stopCompilation(MPUnderockCompilation compilation) async {
    if (compilation.state.isOver) {
      return;
    }

    final MPUnderockResult<MPUnderockCompilation> result = await _client
        .stopCompilation(compilation.id);

    if (result is! MPUnderockData<MPUnderockCompilation>) {
      MPLocator().mpLog.w(
        'Could not stop the compilation ${compilation.id}: '
        '${MPUnderockMessages.detailOf(result)}',
      );
    }
  }

  /// The compilation when it is over and was not stopped here.
  MPUnderockCompilation? get _endedCompilation {
    final MPUnderockCompilation? compilation = _compilation;

    return (!_isStopped && (compilation != null) && compilation.state.isOver)
        ? compilation
        : null;
  }

  /// [since] does not count: the server can answer with a compilation of the
  /// same files made before.
  @override
  Future<Uint8List?> readLog({required DateTime since}) async {
    final MPUnderockCompilation? compilation = _endedCompilation;
    final String? path = compilation?.logPath;

    if ((compilation == null) ||
        (path == null) ||
        compilation.outputs.isEmpty) {
      return null;
    }

    final int size = compilation.outputs
        .where((MPUnderockOutput output) => output.path == path)
        .fold(0, (int _, MPUnderockOutput output) => output.size);
    final int start = math.max(0, size - mpUnderockMaxLogBytes);
    final MPUnderockResult<Uint8List> result = await _client.readOutput(
      compilation.id,
      path,
      start: start,
    );

    if (result is! MPUnderockData<Uint8List>) {
      throw FileSystemException(
        'The server does not give the log: '
        '${MPUnderockMessages.detailOf(result)}',
        path,
      );
    }

    return (start == 0) ? result.value : _fromFirstLine(result.value);
  }

  /// [bytes] without the end of the line they start in the middle of.
  static Uint8List _fromFirstLine(Uint8List bytes) =>
      bytes.sublist(bytes.indexOf(_lineFeed) + 1);

  /// The paths of the outputs, relative to the repository. [since] does not
  /// count, as for [readLog].
  @override
  Future<List<String>> generatedFiles({required DateTime since}) async =>
      <String>[
        for (final MPUnderockOutput output
            in _endedCompilation?.outputs ?? const <MPUnderockOutput>[])
          if ((output.path != _endedCompilation?.logPath) &&
              !output.path.toLowerCase().endsWith(mpUnderockLogExtension))
            output.path,
      ];

  /// Downloads the output at [path]: a browser has no application to open it
  /// with.
  @override
  Future<bool> openGeneratedFile(String path) async {
    final MPUnderockCompilation? compilation = _endedCompilation;

    return (compilation != null) &&
        _download(
          _client.address.outputRoute(compilation.id, path),
          fileName: path.split('/').last,
        );
  }
}

extension on Completer<MPTherionExecutionResult> {
  void completeErrorIfPending(Object error, StackTrace stackTrace) {
    if (!isCompleted) {
      completeError(error, stackTrace);
    }
  }
}
