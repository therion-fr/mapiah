// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:mapiah/src/auxiliary/mp_therion_backend.dart';
import 'package:mapiah/src/auxiliary/mp_therion_runner.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_download.dart';
import 'package:mapiah/src/underock/mp_underock_draft_saver.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_therion_run.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';

/// Runs Therion on the server of Underock, through its queue of
/// compilations.
class MPUnderockTherionBackend implements MPTherionBackend {
  final MPUnderockClient _client;

  final MPUnderockFileSystem _fileSystem;

  /// What saves the draft before each compilation.
  final MPUnderockDraftSaver draftSaver;

  /// Called when the person launches a compilation, maybe after logging in
  /// again.
  final void Function()? _onLaunch;

  /// Called with the identifier of each compilation the server accepts.
  final void Function(String id)? _onStarted;

  final MPUnderockTimerFactory _startTimer;

  final MPUnderockDownloader _download;

  /// [startTimer] and [download] are replaced in the tests.
  MPUnderockTherionBackend({
    required MPUnderockClient client,
    required MPUnderockFileSystem fileSystem,
    required this.draftSaver,
    void Function()? onLaunch,
    void Function(String id)? onStarted,
    MPUnderockTimerFactory? startTimer,
    MPUnderockDownloader? download,
  }) : _client = client,
       _fileSystem = fileSystem,
       _onLaunch = onLaunch,
       _onStarted = onStarted,
       _startTimer = startTimer ?? Timer.new,
       _download = download ?? mpUnderockDownload;

  @override
  bool get usesLocalExecutable => false;

  /// Always available: otherwise Mapiah asks the person to install Therion.
  /// A server that does not compile says it when a compilation is launched.
  @override
  Future<MPTherionAvailability> checkAvailability() async =>
      const MPTherionAvailability.available();

  @override
  MPTherionRun createRun({
    required String thConfigFilePath,
    required MPTherionOutputCallback onOutput,
    MPTherionRunnerErrorCallback? onError,
  }) => MPUnderockTherionRun(
    client: _client,
    queue: _fileSystem.queue,
    draftSaver: draftSaver,
    rootFile: _fileSystem.serverPathOf(thConfigFilePath),
    onOutput: onOutput,
    onLaunch: _onLaunch,
    onStarted: _onStarted,
    startTimer: _startTimer,
    download: _download,
  );
}
