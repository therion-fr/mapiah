// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';
import 'dart:io' show FileSystemException;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/main.dart';
import 'package:mapiah/src/auxiliary/mp_therion_backend.dart';
import 'package:mapiah/src/auxiliary/mp_therion_runner.dart';
import 'package:mapiah/src/auxiliary/mp_windows_therion_runner.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/widgets/mp_therion_run_dialog_widget.dart';
import 'package:material_ui/material_ui.dart';

import 'th_test_aux.dart';

const String _thConfigFilePath = '/project/thconfig';

/// A backend that runs no process: each run writes what the test gave it.
class _FakeTherionBackend implements MPTherionBackend {
  @override
  bool usesLocalExecutable = false;

  MPTherionAvailability availability = const MPTherionAvailability.available();

  /// What each run writes.
  String output = '';

  /// How each run ends.
  bool success = true;
  String? localizedErrorMessage;

  /// Thrown by each run instead of ending.
  Object? executionError;

  /// Whether a run waits for its [MPTherionRun.stop] to end, as a failure.
  bool waitsForStop = false;

  List<int>? log;
  FileSystemException? logError;
  List<String> generatedFiles = <String>[];
  bool opensGeneratedFiles = true;

  final List<_FakeTherionRun> runs = <_FakeTherionRun>[];
  final List<String> openedFiles = <String>[];

  @override
  Future<MPTherionAvailability> checkAvailability() async => availability;

  @override
  MPTherionRun createRun({
    required String thConfigFilePath,
    required MPTherionOutputCallback onOutput,
    MPTherionRunnerErrorCallback? onError,
  }) {
    final _FakeTherionRun run = _FakeTherionRun(
      backend: this,
      thConfigFilePath: thConfigFilePath,
      onOutput: onOutput,
    );

    runs.add(run);

    return run;
  }
}

class _FakeTherionRun implements MPTherionRun {
  final _FakeTherionBackend backend;
  final String thConfigFilePath;
  final MPTherionOutputCallback onOutput;
  final Completer<void> _stopped = Completer<void>();

  int executeCount = 0;
  int stopCount = 0;
  DateTime? logSince;
  DateTime? generatedFilesSince;

  _FakeTherionRun({
    required this.backend,
    required this.thConfigFilePath,
    required this.onOutput,
  });

  @override
  Future<MPTherionExecutionResult> execute() async {
    executeCount++;
    onOutput(backend.output);

    final Object? executionError = backend.executionError;

    if (executionError != null) {
      throw executionError;
    }

    if (backend.waitsForStop) {
      await _stopped.future;
    }

    return MPTherionExecutionResult(
      success: backend.success && !backend.waitsForStop,
      commandLine: '',
      standardOutput: backend.output,
      standardError: '',
      localizedErrorMessage: backend.localizedErrorMessage,
    );
  }

  @override
  void stop() {
    stopCount++;

    if (!_stopped.isCompleted) {
      _stopped.complete();
    }
  }

  @override
  Future<Uint8List?> readLog({required DateTime since}) async {
    logSince = since;

    final FileSystemException? logError = backend.logError;

    if (logError != null) {
      throw logError;
    }

    final List<int>? log = backend.log;

    return (log == null) ? null : Uint8List.fromList(log);
  }

  @override
  Future<List<String>> generatedFiles({required DateTime since}) async {
    generatedFilesSince = since;

    return backend.generatedFiles;
  }

  @override
  Future<bool> openGeneratedFile(String path) async {
    backend.openedFiles.add(path);

    return backend.opensGeneratedFiles;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  late MPTherionBackend originalBackend;
  late _FakeTherionBackend backend;

  setUpAll(() async {
    await mpLocator.mpSettingsController.initialized;
  });

  setUp(() {
    mpLocator.appLocalizations = AppLocalizationsEn();
    originalBackend = mpLocator.mpTherionBackend;
    backend = _FakeTherionBackend();
    mpLocator.mpTherionBackend = backend;
  });

  tearDown(() {
    mpLocator.mpTherionBackend = originalBackend;
  });

  group('MPTherionRunner with another backend', () {
    MPTherionRunner createRunner({MPTherionRunnerErrorCallback? onError}) {
      final MPTherionRunner runner = MPTherionRunner(
        thConfigFilePath: _thConfigFilePath,
        onError: onError,
      );

      addTearDown(runner.dispose);

      return runner;
    }

    test('the local backend is the default one', () {
      expect(originalBackend.usesLocalExecutable, isTrue);
    });

    test('the backend says whether Therion is available', () async {
      expect(await MPTherionRunner.isTherionAvailable(), isTrue);

      const MPTherionRunFailure failure = MPTherionRunFailure(
        executable: 'therion',
        exitCode: 127,
        output: 'no such library',
      );

      backend.availability = const MPTherionAvailability.unavailable(
        failure: failure,
      );

      final MPTherionAvailability availability =
          await MPTherionRunner.checkTherionAvailability();

      expect(availability.isAvailable, isFalse);
      expect(availability.failure, failure);
    });

    test('a successful run ends as ok, with its output in lines', () async {
      final MPTherionRunner runner = createRunner();

      backend.output = 'first\r\nsecond\nlast';
      await runner.start();

      expect(backend.runs.single.thConfigFilePath, _thConfigFilePath);
      expect(runner.outputLinesNotifier.value, <String>[
        'first',
        'second',
        'last',
      ]);
      expect(runner.statusNotifier.value, MPTherionRunStatus.ok);
      expect(runner.isRunningNotifier.value, isFalse);
    });

    test('a warning in the output ends the run as a warning', () async {
      final MPTherionRunner runner = createRunner();

      backend.output = 'therion: warning -- something odd\n';
      await runner.start();

      expect(runner.statusNotifier.value, MPTherionRunStatus.warning);
      expect(
        runner.issuesNotifier.value.single.kind,
        MPTherionIssueKind.warning,
      );
    });

    test('a failed run ends as an error, with its message', () async {
      final MPTherionRunner runner = createRunner();

      backend
        ..output = 'started\n'
        ..success = false
        ..localizedErrorMessage = 'The queue is full';
      await runner.start();

      expect(runner.statusNotifier.value, MPTherionRunStatus.error);
      expect(runner.outputLinesNotifier.value, <String>[
        'started',
        'The queue is full',
      ]);
    });

    test('an exception of the run is reported and ends it', () async {
      final List<Object> errors = <Object>[];
      final MPTherionRunner runner = createRunner(
        onError: (Object error, StackTrace stackTrace) => errors.add(error),
      );
      final StateError executionError = StateError('no connection');

      backend.executionError = executionError;
      await runner.start();

      expect(errors, <Object>[executionError]);
      expect(runner.statusNotifier.value, MPTherionRunStatus.error);
      expect(runner.isRunningNotifier.value, isFalse);
    });

    test('stop stops the current run, and only while it runs', () async {
      final MPTherionRunner runner = createRunner();

      backend.waitsForStop = true;

      final Future<void> finished = runner.start();

      expect(runner.isRunningNotifier.value, isTrue);
      runner.stop();
      await finished;
      expect(runner.statusNotifier.value, MPTherionRunStatus.error);

      runner.stop();
      expect(backend.runs.single.stopCount, 1);
    });

    test('each start creates a run, and the last one is read', () async {
      final MPTherionRunner runner = createRunner();
      final DateTime since = DateTime(2026);

      await runner.start();
      await runner.start();

      expect(backend.runs, hasLength(2));
      expect(
        backend.runs.map((_FakeTherionRun run) => run.executeCount),
        everyElement(1),
      );

      backend
        ..log = <int>[1, 2, 3]
        ..generatedFiles = <String>['/project/cave.pdf'];

      expect(await runner.readLog(since: since), <int>[1, 2, 3]);
      expect(await runner.generatedFiles(since: since), <String>[
        '/project/cave.pdf',
      ]);
      expect(await runner.openGeneratedFile('/project/cave.pdf'), isTrue);
      expect(backend.openedFiles, <String>['/project/cave.pdf']);
      expect(backend.runs.first.logSince, isNull);
      expect(backend.runs.last.logSince, since);
      expect(backend.runs.last.generatedFilesSince, since);
    });
  });

  group('UI: the run dialog with another backend', () {
    Future<void> pumpDialog(WidgetTester tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MPRunTherionDialogWidget(
              therionExecutablePath: 'therion',
              thConfigFilePath: _thConfigFilePath,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// Removes the dialog, whose dispose stops its timer.
    Future<void> removeDialog(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
    }

    Finder outputWith(String text) {
      return find.byWidgetPredicate(
        (Widget widget) =>
            (widget is Text) &&
            (widget.textSpan?.toPlainText().contains(text) ?? false),
      );
    }

    testWidgets("shows the run's output and log", (WidgetTester tester) async {
      backend
        ..output = 'reading cave.th\n'
        ..log = utf8.encode('log of the cavé\n');

      await pumpDialog(tester);

      expect(outputWith('reading cave.th'), findsOneWidget);
      expect(outputWith('log of the cavé'), findsOneWidget);
      expect(find.text('ok'), findsOneWidget);

      await removeDialog(tester);
    });

    testWidgets('says so when there is no log, or it can not be read', (
      WidgetTester tester,
    ) async {
      final String noLog =
          mpLocator.appLocalizations.mapiahTherionRunNoTherionOutputFound;

      await pumpDialog(tester);
      expect(outputWith(noLog), findsOneWidget);
      await removeDialog(tester);

      backend.logError = const FileSystemException('unreachable');
      await pumpDialog(tester);
      expect(
        outputWith('Mapiah: failed to read Therion log file'),
        findsOneWidget,
      );
      expect(outputWith(noLog), findsOneWidget);
      await removeDialog(tester);
    });

    testWidgets('opens the generated files through the backend', (
      WidgetTester tester,
    ) async {
      backend.generatedFiles = <String>['/project/cave.pdf'];

      await pumpDialog(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
      await tester.pumpAndSettle();

      expect(backend.openedFiles, <String>['/project/cave.pdf']);

      backend.opensGeneratedFiles = false;
      await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
      await tester.pumpAndSettle();

      expect(
        find.text(
          mpLocator.appLocalizations.mapiahTherionRunOpenGeneratedFilesFailed(
            'cave.pdf',
          ),
        ),
        findsOneWidget,
      );

      await removeDialog(tester);
    });

    testWidgets('runs again, and stops the run when it goes', (
      WidgetTester tester,
    ) async {
      await pumpDialog(tester);
      expect(backend.runs, hasLength(1));

      backend.waitsForStop = true;
      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      await tester.pump();

      expect(backend.runs, hasLength(2));
      expect(backend.runs.last.stopCount, 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(backend.runs.first.stopCount, 0);
      expect(backend.runs.last.stopCount, greaterThan(0));

      await removeDialog(tester);
    });

    testWidgets('has the run parameters only for a local executable', (
      WidgetTester tester,
    ) async {
      final String label =
          mpLocator.appLocalizations.mapiahTherionRunParametersLabel;

      await pumpDialog(tester);
      expect(find.text(label), findsNothing);
      expect(find.byType(TextField), findsNothing);
      await removeDialog(tester);

      backend.usesLocalExecutable = true;
      await pumpDialog(tester);
      expect(find.text(label), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      await removeDialog(tester);
    });
  });
}
