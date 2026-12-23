// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:typed_data';

import 'package:mapiah/src/auxiliary/mp_therion_runner.dart';
import 'package:mapiah/src/auxiliary/mp_windows_therion_runner.dart';

/// Receives what Therion writes, in chunks that don't have to end at a line
/// break.
typedef MPTherionOutputCallback = void Function(String outputText);

/// What runs Therion for Mapiah. `MPLocator.mpTherionBackend` holds the one
/// in use.
abstract interface class MPTherionBackend {
  /// Whether Therion is an executable on this computer, so the settings of
  /// its path and its run parameters apply.
  bool get usesLocalExecutable;

  /// Whether Therion can run now and, when it is there but fails to run, how
  /// it failed.
  Future<MPTherionAvailability> checkAvailability();

  /// A new run of the configuration file at [thConfigFilePath], not started
  /// yet. [onOutput] gets Therion's output as it comes, and [onError] the
  /// errors of running it.
  MPTherionRun createRun({
    required String thConfigFilePath,
    required MPTherionOutputCallback onOutput,
    MPTherionRunnerErrorCallback? onError,
  });
}

/// One run of Therion over a configuration file.
abstract interface class MPTherionRun {
  /// Runs Therion and completes when it ends. Called at most once.
  Future<MPTherionExecutionResult> execute();

  /// Asks Therion to stop: [execute] then completes. Does nothing when
  /// Therion isn't running.
  void stop();

  /// The bytes of the log Therion wrote, or `null` when there is none newer
  /// than [since]. Throws a `FileSystemException` when it can't be read.
  Future<Uint8List?> readLog({required DateTime since});

  /// The paths of the files Therion wrote after [since], log files left out.
  Future<List<String>> generatedFiles({required DateTime since});

  /// Opens one of [generatedFiles] for the user, telling whether it could.
  Future<bool> openGeneratedFile(String path);
}
