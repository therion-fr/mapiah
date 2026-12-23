// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mapiah/src/auxiliary/mp_flatpak_therion_runner.dart';
import 'package:mapiah/src/auxiliary/mp_linux_therion_runner.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/auxiliary/mp_macos_therion_runner.dart';
import 'package:mapiah/src/auxiliary/mp_platform.dart';
import 'package:mapiah/src/auxiliary/mp_platform_therion_runner.dart';
import 'package:mapiah/src/auxiliary/mp_therion_backend.dart';
import 'package:mapiah/src/auxiliary/mp_therion_cache.dart';
import 'package:mapiah/src/auxiliary/mp_therion_generated_files_aux.dart';
import 'package:mapiah/src/auxiliary/mp_therion_runner.dart';
import 'package:mapiah/src/auxiliary/mp_url_launcher.dart';
import 'package:mapiah/src/auxiliary/mp_windows_therion_runner.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:path/path.dart' as p;

/// Runs the Therion installed on this computer, as a process of its own.
class MPLocalTherionBackend implements MPTherionBackend {
  const MPLocalTherionBackend();

  @override
  bool get usesLocalExecutable => !MPPlatform.isWeb;

  /// The check prefers a cached path from a previous successful check (via
  /// `MPTherionCache`), then checks the user-configured setting (via
  /// `mpLocator`), and finally attempts an automatic probe (default executable
  /// name / platform probes). Results are cached for the process lifetime; call
  /// `clearSearchedTherionExecutablePathCache()` to force a re-check.
  ///
  /// An executable that can't be started counts as not found. One that starts
  /// but whose `--version` exits with an error is a [MPTherionRunFailure]; the
  /// configured executable's failure is the one reported when both fail.
  @override
  Future<MPTherionAvailability> checkAvailability() async {
    final String? cached = MPTherionCache.cachedSearchedTherionExecutablePath;

    if ((cached != null) && cached.isNotEmpty) {
      return const MPTherionAvailability.available();
    }

    // A clear while this check runs makes its result out of date: then it
    // doesn't cache it.
    final int generation = MPTherionCache.generation;
    MPTherionRunFailure? firstFailure;

    Future<bool> validateExecutable(String executable) async {
      try {
        final ProcessResult result;

        // Inside a Flatpak sandbox the host filesystem is not directly
        // accessible, so any executable on the host (including therion) must
        // be launched via `flatpak-spawn --host`.
        if (mpIsFlatpak) {
          result = await Process.run(mpFlatpakSpawnExecutableName, <String>[
            mpFlatpakSpawnHostArgument,
            executable,
            mpTherionVersionArgument,
          ]);
        } else {
          result = await Process.run(executable, <String>[
            mpTherionVersionArgument,
          ]);
        }

        final bool success = result.exitCode == mpProcessExitCodeSuccess;
        if (success) {
          MPTherionCache.cacheSearchedTherionExecutablePath(
            executable,
            generation: generation,
          );
        } else {
          firstFailure ??= MPTherionRunFailure(
            executable: executable,
            exitCode: result.exitCode,
            output: <String>[
              result.stderr.toString().trim(),
              result.stdout.toString().trim(),
            ].where((String text) => text.isNotEmpty).join('\n'),
          );
        }

        return success;
      } on Object {
        // The executable couldn't be started: not found.
        return false;
      }
    }

    final String configured =
        MPPlatformTherionRunner.getUserDefinedTherionExecutablePath();

    if (configured.isNotEmpty) {
      final bool configuredOk = await validateExecutable(configured);

      if (configuredOk) {
        return const MPTherionAvailability.available();
      }
    }

    // Automatic probe: delegate to the platform-specific runner so that the
    // full search strategy (registry lookup on Windows, filesystem scan on
    // macOS, PATH-based default on Linux/other) is encapsulated in each
    // subclass rather than hardcoded here.
    final String candidate;

    if (MPPlatform.isWindows) {
      candidate = MPWindowsTherionRunner.probeForTherionExecutablePath();
    } else if (MPPlatform.isMacOS) {
      candidate = MPMacOSTherionRunner.probeForTherionExecutablePath();
    } else if (mpIsFlatpak) {
      candidate = MPFlatpakTherionRunner.probeForTherionExecutablePath();
    } else {
      candidate = MPLinuxTherionRunner.probeForTherionExecutablePath();
    }

    if (await validateExecutable(candidate)) {
      return const MPTherionAvailability.available();
    }

    return MPTherionAvailability.unavailable(failure: firstFailure);
  }

  @override
  MPTherionRun createRun({
    required String thConfigFilePath,
    required MPTherionOutputCallback onOutput,
    MPTherionRunnerErrorCallback? onError,
  }) {
    return MPLocalTherionRun(
      thConfigFilePath: thConfigFilePath,
      onOutput: onOutput,
      onError: onError,
    );
  }
}

/// A run of the Therion installed on this computer, in the directory of the
/// configuration file.
class MPLocalTherionRun implements MPTherionRun {
  final String thConfigFilePath;
  final MPTherionOutputCallback onOutput;
  final MPTherionRunnerErrorCallback? onError;
  final MPLocator mpLocator = MPLocator();

  Process? _process;

  MPLocalTherionRun({
    required this.thConfigFilePath,
    required this.onOutput,
    this.onError,
  });

  @override
  Future<MPTherionExecutionResult> execute() {
    final MPPlatformTherionRunner platformRunner = _createPlatformRunner();

    return platformRunner.runCompile(
      therionOptions: mpEmptyString,
      therionFileName: MPTherionRunner.therionFileArgument(
        thConfigFilePath: thConfigFilePath,
      ),
      workingDirectory: p.dirname(thConfigFilePath),
    );
  }

  @override
  void stop() {
    _process?.kill();
  }

  @override
  Future<Uint8List?> readLog({required DateTime since}) async {
    final File logFile = File(
      p.join(p.dirname(thConfigFilePath), mpTherionLogFileName),
    );

    if (!await logFile.exists()) {
      return null;
    }

    final DateTime lastModified = await logFile.lastModified();

    if (!lastModified.isAfter(since)) {
      return null;
    }

    return logFile.readAsBytes();
  }

  @override
  Future<List<String>> generatedFiles({required DateTime since}) {
    return MPTherionGeneratedFilesAux.detect(
      thConfigFilePath: thConfigFilePath,
      since: since,
    );
  }

  @override
  Future<bool> openGeneratedFile(String path) => MPUrlLauncher.openFile(path);

  MPPlatformTherionRunner _createPlatformRunner() {
    final bool isWindowsPlatform = MPPlatform.isWindows;
    final bool isMacOSPlatform = MPPlatform.isMacOS;
    final String configFileExtension = p
        .extension(thConfigFilePath)
        .toLowerCase();
    final bool isTherionConfigFile =
        configFileExtension == mpTherionConfigFileExtension;

    if (isWindowsPlatform && isTherionConfigFile) {
      return MPWindowsTherionRunner(
        mpLocator: mpLocator,
        registryReader: MPDefaultWindowsRegistryReader(),
        shellProbe: _MPTherionRunnerWindowsShellProbe(),
        processRunner: _MPTherionRunnerWindowsProcessRunner(
          onProcessStarted: (Process process) {
            _process = process;
          },
          onOutput: onOutput,
          onError: onError,
        ),
      );
    }

    if (isMacOSPlatform && isTherionConfigFile) {
      return MPMacOSTherionRunner(
        mpLocator: mpLocator,
        processRunner: _MPUnixLikeTherionRunnerProcessRunner(
          onProcessStarted: (Process process) {
            _process = process;
          },
          onOutput: onOutput,
          onError: onError,
        ),
      );
    }

    // Flatpak packaging: wrap all Therion invocations with flatpak-spawn --host.
    if (mpIsFlatpak) {
      return MPFlatpakTherionRunner(
        mpLocator: mpLocator,
        processRunner: _MPUnixLikeTherionRunnerProcessRunner(
          onProcessStarted: (Process process) {
            _process = process;
          },
          onOutput: onOutput,
          onError: onError,
        ),
      );
    }

    // Default: Linux (and other Unix-like platforms).
    return MPLinuxTherionRunner(
      mpLocator: mpLocator,
      processRunner: _MPUnixLikeTherionRunnerProcessRunner(
        onProcessStarted: (Process process) {
          _process = process;
        },
        onOutput: onOutput,
        onError: onError,
      ),
    );
  }
}

class _MPTherionRunnerWindowsShellProbe implements MPWindowsShellProbe {
  @override
  bool isCmdExeAvailable() {
    final String? systemRootDirectory =
        MPPlatform.environment[mpWindowsSystemRootEnvironmentVariable];
    if (systemRootDirectory == null) {
      return false;
    }

    final String trimmedSystemRootDirectory = systemRootDirectory.trim();
    if (trimmedSystemRootDirectory.isEmpty) {
      return false;
    }

    final String cmdExecutablePath = p.join(
      trimmedSystemRootDirectory,
      mpWindowsSystem32Directory,
      mpWindowsCmdExecutable,
    );
    final File cmdExecutable = File(cmdExecutablePath);
    final bool cmdExecutableExists = cmdExecutable.existsSync();

    return cmdExecutableExists;
  }
}

// Explanation:

// Purpose: _MPTherionRunnerWindowsProcessRunner is a private implementation of
// MPTherionProcessRunner used to run Therion (or shell commands) on Windows.
// It's used by MPLocalTherionRun when Windows-specific execution is needed.

// Constructor:

// Requires three callbacks:
// onProcessStarted(Process process): notified immediately after the Process is
// created so the caller can retain/inspect it.
// onOutput(String outputText): called whenever a chunk of stdout/stderr is
// received.
// onError(MPTherionRunnerErrorCallback? onError): optional callback invoked
// when stream errors or process-start exceptions occur.
// run(...) behavior:

// Parameters: commandLine, workingDirectory, optional executablePath, optional
// arguments.
// If executablePath is provided and non-empty (trimmed), the runner starts that
// executable directly with processArguments (the arguments list).
// If no executablePath is given, it constructs shellArguments =
// [mpWindowsShellExecuteFlag, commandLine] and starts mpWindowsCmdExecutable
// (typically cmd.exe) with those shell args. This uses Windows shell execution
// (cmd /c <commandLine>).
// It sets workingDirectory and runInShell: false for Process.start.
// Output handling:

// Uses utf8.decoder.bind(process.stdout).listen(...) and similarly for
//  process.stderr.
// For each chunk received, it appends to standardOutputBuffer or
// standardErrorBuffer and invokes onOutput(outputChunk).
// Stream onError handlers record the error text, call onOutput with an
// error-looking line, and invoke the provided onError callback with the
// exception and stack trace.
// Completion and return:

// Waits for process.exitCode, then cancels both stdout/stderr subscriptions.
// Determines success by comparing processExitCode to mpProcessExitCodeSuccess.
// Returns MPTherionExecutionResult containing:
// success (bool),
// commandLine (the input commandLine),
// standardOutput and standardError (the collected buffers),
// localizedErrorMessage: null (not produced here).
// Error handling:

// A try/catch surrounds the process start and stream setup. If an exception is
// thrown, the code:
// Calls onError?.call(error, stackTrace),
// Calls onOutput with the error text,
// Returns a failure MPTherionExecutionResult with standardError set to the
// error text.
// Resource management:

// Subscriptions are awaited/cancelled after process exit to avoid leaking
// stream listeners.
// onProcessStarted gives the caller the Process reference so it can be
// killed/stopped elsewhere.
// Important notes / edge cases:

// The runner passes raw chunk strings to onOutput (not line-normalized), so
// consumers should handle partial lines.
// When using shell mode (cmd.exe), the commandLine is passed to the shell; when
// executablePath is used, commandLine is not executed by a shell—arguments are
// used instead.
// No localized error messages are produced here; any localization is handled
// upstream if needed.
// The implementation expects the constants mpWindowsCmdExecutable,
// mpWindowsShellExecuteFlag, and mpProcessExitCodeSuccess from
// mp_constants.dart.

class _MPTherionRunnerWindowsProcessRunner implements MPTherionProcessRunner {
  final void Function(Process process) onProcessStarted;
  final void Function(String outputText) onOutput;
  final MPTherionRunnerErrorCallback? onError;

  const _MPTherionRunnerWindowsProcessRunner({
    required this.onProcessStarted,
    required this.onOutput,
    required this.onError,
  });

  @override
  Future<MPTherionExecutionResult> run({
    required String commandLine,
    required String workingDirectory,
    String? executablePath,
    List<String>? arguments,
  }) async {
    final StringBuffer standardOutputBuffer = StringBuffer();
    final StringBuffer standardErrorBuffer = StringBuffer();
    final Completer<void> stdoutDoneCompleter = Completer<void>();
    final Completer<void> stderrDoneCompleter = Completer<void>();
    final String? trimmedExecutablePath = executablePath?.trim();
    final bool hasExecutablePath =
        trimmedExecutablePath != null && trimmedExecutablePath.isNotEmpty;
    final List<String> processArguments = arguments ?? const <String>[];

    try {
      final Process process;

      if (hasExecutablePath) {
        process = await Process.start(
          trimmedExecutablePath,
          processArguments,
          workingDirectory: workingDirectory,
          runInShell: false,
        );
      } else {
        final List<String> shellArguments = <String>[
          mpWindowsShellExecuteFlag,
          commandLine,
        ];

        process = await Process.start(
          mpWindowsCmdExecutable,
          shellArguments,
          workingDirectory: workingDirectory,
          runInShell: false,
        );
      }

      onProcessStarted(process);
      _closeProcessStdin(process);

      final StreamSubscription<String> stdoutSubscription = utf8.decoder
          .bind(process.stdout)
          .listen(
            (String outputChunk) {
              standardOutputBuffer.write(outputChunk);
              onOutput(outputChunk);
            },
            onError: (Object error, StackTrace stackTrace) {
              final String errorText = '$error';
              standardErrorBuffer.write('$errorText\n');
              onOutput('$errorText\n');
              onError?.call(error, stackTrace);
            },
            onDone: () {
              if (!stdoutDoneCompleter.isCompleted) {
                stdoutDoneCompleter.complete();
              }
            },
          );

      final StreamSubscription<String> stderrSubscription = utf8.decoder
          .bind(process.stderr)
          .listen(
            (String outputChunk) {
              standardErrorBuffer.write(outputChunk);
              onOutput(outputChunk);
            },
            onError: (Object error, StackTrace stackTrace) {
              final String errorText = '$error';
              standardErrorBuffer.write('$errorText\n');
              onOutput('$errorText\n');
              onError?.call(error, stackTrace);
            },
            onDone: () {
              if (!stderrDoneCompleter.isCompleted) {
                stderrDoneCompleter.complete();
              }
            },
          );

      final int processExitCode = await process.exitCode;

      await stdoutDoneCompleter.future;
      await stderrDoneCompleter.future;

      await stdoutSubscription.cancel();
      await stderrSubscription.cancel();

      final bool success = processExitCode == mpProcessExitCodeSuccess;

      return MPTherionExecutionResult(
        success: success,
        commandLine: commandLine,
        standardOutput: standardOutputBuffer.toString(),
        standardError: standardErrorBuffer.toString(),
        localizedErrorMessage: null,
      );
    } on Object catch (error, stackTrace) {
      onError?.call(error, stackTrace);

      final String errorText = '$error';
      onOutput('$errorText\n');

      return MPTherionExecutionResult(
        success: false,
        commandLine: commandLine,
        standardOutput: standardOutputBuffer.toString(),
        standardError: errorText,
        localizedErrorMessage: null,
      );
    }
  }
}

class _MPUnixLikeTherionRunnerProcessRunner implements MPTherionProcessRunner {
  final void Function(Process process) onProcessStarted;
  final void Function(String outputText) onOutput;
  final MPTherionRunnerErrorCallback? onError;

  const _MPUnixLikeTherionRunnerProcessRunner({
    required this.onProcessStarted,
    required this.onOutput,
    required this.onError,
  });

  @override
  Future<MPTherionExecutionResult> run({
    required String commandLine,
    required String workingDirectory,
    String? executablePath,
    List<String>? arguments,
  }) async {
    final StringBuffer standardOutputBuffer = StringBuffer();
    final StringBuffer standardErrorBuffer = StringBuffer();
    final Completer<void> stdoutDoneCompleter = Completer<void>();
    final Completer<void> stderrDoneCompleter = Completer<void>();
    final String? trimmedExecutablePath = executablePath?.trim();
    final bool hasExecutablePath =
        trimmedExecutablePath != null && trimmedExecutablePath.isNotEmpty;
    final String resolvedExecutablePath = hasExecutablePath
        ? trimmedExecutablePath
        : mpTherionExecutableName;
    final List<String> processArguments = arguments ?? const <String>[];

    try {
      final Process process = await Process.start(
        resolvedExecutablePath,
        processArguments,
        workingDirectory: workingDirectory,
        runInShell: false,
      );

      onProcessStarted(process);
      _closeProcessStdin(process);

      final StreamSubscription<String> stdoutSubscription = utf8.decoder
          .bind(process.stdout)
          .listen(
            (String outputChunk) {
              standardOutputBuffer.write(outputChunk);
              onOutput(outputChunk);
            },
            onError: (Object error, StackTrace stackTrace) {
              final String errorText = '$error';
              standardErrorBuffer.write('$errorText\n');
              onOutput('$errorText\n');
              onError?.call(error, stackTrace);
            },
            onDone: () {
              if (!stdoutDoneCompleter.isCompleted) {
                stdoutDoneCompleter.complete();
              }
            },
          );

      final StreamSubscription<String> stderrSubscription = utf8.decoder
          .bind(process.stderr)
          .listen(
            (String outputChunk) {
              standardErrorBuffer.write(outputChunk);
              onOutput(outputChunk);
            },
            onError: (Object error, StackTrace stackTrace) {
              final String errorText = '$error';
              standardErrorBuffer.write('$errorText\n');
              onOutput('$errorText\n');
              onError?.call(error, stackTrace);
            },
            onDone: () {
              if (!stderrDoneCompleter.isCompleted) {
                stderrDoneCompleter.complete();
              }
            },
          );

      final int processExitCode = await process.exitCode;

      await stdoutDoneCompleter.future;
      await stderrDoneCompleter.future;

      await stdoutSubscription.cancel();
      await stderrSubscription.cancel();

      final bool success = processExitCode == mpProcessExitCodeSuccess;

      return MPTherionExecutionResult(
        success: success,
        commandLine: commandLine,
        standardOutput: standardOutputBuffer.toString(),
        standardError: standardErrorBuffer.toString(),
        localizedErrorMessage: null,
      );
    } on Object catch (error, stackTrace) {
      onError?.call(error, stackTrace);

      final String errorText = '$error';
      onOutput('$errorText\n');

      return MPTherionExecutionResult(
        success: false,
        commandLine: commandLine,
        standardOutput: standardOutputBuffer.toString(),
        standardError: errorText,
        localizedErrorMessage: null,
      );
    }
  }
}

/// Closes [process]'s stdin so anything reading from it gets end of input
/// instead of blocking forever on the open pipe.
///
/// Windows Therion builds pause on fatal errors with "Press ENTER to exit!"
/// and a `getchar()` call, and MetaPost/pdfTeX (started by Therion with the
/// same stdin) wait for terminal input on errors. With stdin closed they all
/// proceed to exit with an error code, so the run finishes instead of staying
/// in the running state indefinitely.
void _closeProcessStdin(Process process) {
  // A process that already exited may fail the close with a broken pipe; that
  // is harmless here.
  process.stdin.close().ignore();
}
