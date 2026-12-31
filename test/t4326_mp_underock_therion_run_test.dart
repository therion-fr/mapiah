// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';
import 'dart:io' show FileSystemException;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_file_system.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/auxiliary/mp_therion_backend.dart';
import 'package:mapiah/src/auxiliary/mp_therion_runner.dart';
import 'package:mapiah/src/auxiliary/mp_windows_therion_runner.dart';
import 'package:mapiah/src/controllers/mp_general_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/elements/th_project/th_project_parse_error.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_download.dart';
import 'package:mapiah/src/underock/mp_underock_draft_saver.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_therion_backend.dart';
import 'package:mapiah/src/widgets/mp_therion_run_dialog_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'mp_underock_fake_server.dart';
import 'mp_underock_fake_timers.dart';
import 'th2_text_mode_test_aux.dart';
import 'th_test_aux.dart';

const Map<String, Object?> _running = <String, Object?>{
  'etat': 'en_cours',
  'rang': null,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator locator = MPLocator();
  final MPGeneralController general = locator.mpGeneralController;
  final DateTime since = DateTime(2100);

  late MPFileSystem originalFileSystem;
  late MPTherionBackend originalBackend;
  late MPUnderockFakeServer server;
  late MPUnderockFakeTimers timers;
  late MPUnderockFileSystem fileSystem;
  late MPUnderockTherionBackend backend;
  late List<(Uri, String)> downloads;
  late StringBuffer output;

  Future<void> setUpDraft() async {
    await TH2TextModeTestAux.setUp();
    server = MPUnderockFakeServer()
      ..addText('thconfig', 'encoding utf-8\nsource a.th\n')
      ..addText('a.th', 'survey a\nendsurvey\n')
      ..outputs['out/plan.pdf'] = <int>[1, 2, 3]
      ..outputs['out/modèle.lox'] = <int>[4]
      ..outputs['mpost.LOG'] = <int>[5]
      ..outputs['therion.log'] = utf8.encode('therion ends\n');
    timers = MPUnderockFakeTimers();
    downloads = <(Uri, String)>[];
    output = StringBuffer();
    fileSystem = MPUnderockFileSystem(
      client: server.client,
      startTimer: timers.start,
    );
    addTearDown(fileSystem.queue.dispose);
    expect(await fileSystem.load(), isNull);
    backend = MPUnderockTherionBackend(
      client: server.client,
      fileSystem: fileSystem,
      draftSaver: MPUnderockDraftSaver(
        fileSystem: fileSystem,
        startTimer: timers.start,
      ),
      startTimer: timers.start,
      download: (Uri url, {required String fileName}) {
        downloads.add((url, fileName));

        return true;
      },
    );
    locator.mpFileSystem = fileSystem;
    locator.mpTherionBackend = backend;
    server.requests.clear();
  }

  setUp(() {
    originalFileSystem = locator.mpFileSystem;
    originalBackend = locator.mpTherionBackend;
  });

  tearDown(() {
    locator.thProjectController.closeProject();
    general.reset();
    locator.mpFileSystem = originalFileSystem;
    locator.mpTherionBackend = originalBackend;
  });

  MPTherionRun createRun() => backend.createRun(
    thConfigFilePath: fileSystem.pathOf('thconfig'),
    onOutput: output.write,
  );

  List<String> outputLines() =>
      const LineSplitter().convert(output.toString()).skip(1).toList();

  /// Fires the timer that waits before the next reading of the state.
  Future<Duration> readNext() async {
    final MPUnderockFakeTimer timer = timers.active.single;

    timer.fire();
    await pumpEventQueue();

    return timer.delay;
  }

  /// Follows [run] to its end, whose message is given.
  Future<String?> endOf(MPTherionRun run) async {
    MPTherionExecutionResult? result;

    unawaited(
      run.execute().then((MPTherionExecutionResult value) => result = value),
    );
    await pumpEventQueue();

    while (result == null) {
      await readNext();
    }

    expect(result!.success, result!.localizedErrorMessage == null);

    return result!.localizedErrorMessage;
  }

  /// Makes a text of the draft wait for its saving.
  Future<THTextEditorController> editText() async {
    await locator.thProjectController.openProject(
      fileSystem.pathOf('thconfig'),
    );

    final String filename = fileSystem.pathOf('a.th');
    final THTextEditorController controller = general.getTextEditorController(
      filename,
    );

    general.addFileTab(filename);
    await controller.loadFile(filename);
    controller.setContent('survey a2\nendsurvey\n');

    return controller;
  }

  group('the backend', () {
    setUp(setUpDraft);

    test('is always available, without a request', () async {
      server.isSessionOpen = false;
      expect(backend.usesLocalExecutable, isFalse);
      expect((await backend.checkAvailability()).isAvailable, isTrue);
      expect(await MPTherionRunner.isTherionAvailable(), isTrue);
      expect(server.requests, isEmpty);
    });

    test('downloads nothing out of a browser', () {
      expect(mpUnderockDownload(server.address.origin, fileName: 'x'), isFalse);
    });
  });

  group('a run', () {
    setUp(setUpDraft);

    test('saves, launches, follows, then gives the outputs', () async {
      server.compilationChanges = <Map<String, Object?>>[
        <String, Object?>{'rang': 2},
        <String, Object?>{'rang': 2},
        <String, Object?>{'rang': 1},
        _running,
        _running,
        server.endOf('reussie'),
      ];
      await editText();
      server.requests.clear();

      final MPTherionRun run = createRun();

      expect(await endOf(run), isNull);
      expect(server.compilations.single.rootFile, 'thconfig');
      expect(server.textOf('a.th'), contains('survey a2'));
      expect(server.requests.take(3), <String>[
        'PUT a.th',
        'POST compilations',
        'GET c1',
      ]);
      expect(outputLines(), <String>[
        'En attente : rang 1',
        'En attente : rang 2',
        'En attente : rang 1',
        'Compilation en cours',
        'Compilation réussie',
      ]);
      expect(
        timers.all
            .map((MPUnderockFakeTimer timer) => timer.delay.inSeconds)
            .where((int seconds) => seconds <= 2),
        <int>[1, 2, 2, 2, 2, 2],
      );
      expect(utf8.decode((await run.readLog(since: since))!), 'therion ends\n');
      expect(await run.generatedFiles(since: since), <String>[
        'out/plan.pdf',
        'out/modèle.lox',
      ]);
      expect(await run.openGeneratedFile('out/modèle.lox'), isTrue);
      expect(downloads, <(Uri, String)>[
        (server.address.outputRoute('c1', 'out/modèle.lox'), 'modèle.lox'),
      ]);

      /// Too late to stop anything.
      run.stop();
      await pumpEventQueue();
      expect(server.compilations.single.isStopped, isFalse);
    });

    test('that is over at once is not followed', () async {
      server
        ..isLaunchAnswerChanged = true
        ..compilationChanges = <Map<String, Object?>>[server.endOf('reussie')];
      expect(await endOf(createRun()), isNull);
      expect(server.requests, <String>['POST compilations']);
      expect(timers.active, isEmpty);
    });

    test('is not launched with a text that is not on the server', () async {
      server.addText('a.th', '# theirs\n');
      await editText();

      final MPTherionRun run = createRun();
      final String message = (await endOf(run))!;

      expect(message, contains("n'est pas lancée"));
      expect(message, contains('- a.th : modifié par'));
      expect(message, endsWith('fichier_change'));
      expect(server.compilations, isEmpty);
      expect(await run.readLog(since: since), isNull);
      expect(await run.generatedFiles(since: since), isEmpty);
      expect(await run.openGeneratedFile('x'), isFalse);
    });

    test('starts the stopped queue again', () async {
      server.compilationChanges = <Map<String, Object?>>[
        server.endOf('reussie'),
      ];
      server.isSessionOpen = false;
      await editText();

      final String message = (await endOf(createRun()))!;

      expect(message, contains('Votre connexion a expiré.'));
      expect(message, contains("- a.th : en attente d'envoi"));
      expect(message, contains('puis recommencez ici'));
      expect(server.compilations, isEmpty);

      server.isSessionOpen = true;
      expect(await endOf(createRun()), isNull);
      expect(server.textOf('a.th'), contains('survey a2'));
    });

    test('writes the advice of the server, not its errors', () async {
      server.compilationChanges = <Map<String, Object?>>[
        server.endOf(
          'echec',
          code: 1,
          diagnostics: <Map<String, Object?>>[
            <String, Object?>{
              'gravite': 'erreur',
              'fichier': 'a.th',
              'ligne': 3,
              'message': 'syntax error',
              'conseil': 'Vérifiez\n  la ligne.',
            },
            <String, Object?>{'message': 'other', 'conseil': 'Relisez.'},
            <String, Object?>{'message': 'last', 'conseil': null},
          ],
        ),
      ];

      final String message = (await endOf(createRun()))!;

      expect(outputLines().skip(2), <String>[
        'Conseil : a.th, ligne 3 : Vérifiez la ligne.',
        'Conseil : Relisez.',
      ]);
      expect(output.toString(), isNot(contains('syntax error')));
      expect(message, contains('Lisez les messages de Therion'));
    });
  });

  group('a launch that fails says why, and is not sent again:', () {
    setUp(setUpDraft);

    for (final (String name, MPUnderockFakeFault fault, String text)
        in <(String, MPUnderockFakeFault, String)>[
          ('401', const MPUnderockAnswer(401), 'Votre connexion a expiré'),
          (
            '403',
            MPUnderockAnswer.code(403, 'sans_droit'),
            'Demandez ce droit à un responsable',
          ),
          (
            '404 without compilation',
            MPUnderockAnswer.code(404, 'compilation_indisponible'),
            'Ce serveur ne compile pas',
          ),
          (
            '404',
            MPUnderockAnswer.code(404, 'introuvable'),
            "n'existe plus sur le serveur",
          ),
          (
            '429',
            MPUnderockAnswer.code(429, 'trop_de_compilations'),
            'déjà deux compilations en attente',
          ),
          ('503', const MPUnderockAnswer(503), "n'a pas confirmé"),
          ('a cut', const MPUnderockCutAfter(), "n'a pas confirmé"),
          (
            'another refusal',
            MPUnderockAnswer.code(409, 'mise_a_jour_en_cours'),
            'a refusé la demande',
          ),
        ]) {
      test(name, () async {
        server.writeFaults.add(fault);

        final String message = (await endOf(createRun()))!;

        expect(message, contains(text));
        expect(
          const LineSplitter().convert(message).last,
          startsWith('Détail pour le dépannage :'),
        );
        expect(server.requests, <String>['POST compilations']);
        expect(timers.active, isEmpty);
      });
    }
  });

  group('while it is followed,', () {
    setUp(setUpDraft);

    for (final (String name, MPUnderockFakeFault fault, String text)
        in <(String, MPUnderockFakeFault, String)>[
          ('401', const MPUnderockAnswer(401), 'Votre connexion a expiré'),
          (
            '403',
            MPUnderockAnswer.code(403, 'sans_droit'),
            'Demandez ce droit à un responsable',
          ),
          (
            '404 without compilation',
            MPUnderockAnswer.code(404, 'compilation_indisponible'),
            'Ce serveur ne compile pas',
          ),
          (
            '404',
            MPUnderockAnswer.code(404, 'introuvable'),
            'ne retrouve plus cette compilation',
          ),
        ]) {
      test('$name ends the run', () async {
        server.readFaults.add(fault);
        expect(await endOf(createRun()), contains(text));
        expect(server.requests, <String>['POST compilations', 'GET c1']);
      });
    }

    test('a cut, 429 and 503 are tried again', () async {
      server
        ..readFaults.addAll(<MPUnderockFakeFault>[
          const MPUnderockCutBefore(),
          const MPUnderockAnswer(429),
          const MPUnderockAnswer(503),
        ])
        ..compilationChanges = <Map<String, Object?>>[
          _running,
          server.endOf('reussie'),
        ];

      final MPTherionRun run = createRun();
      final List<int> delays = <int>[];

      unawaited(run.execute());
      await pumpEventQueue();

      while (timers.active.isNotEmpty) {
        delays.add((await readNext()).inSeconds);
      }

      /// One second before the first reading, three failures, then the
      /// usual wait.
      expect(delays, <int>[1, 1, 2, 4, 2]);
      expect(outputLines(), <String>[
        'En attente : rang 1',
        'Le serveur ne répond pas. Mapiah essaie de nouveau.',
        'Compilation en cours',
        'Compilation réussie',
      ]);
    });

    test('eight failures in a row end the run', () async {
      server.readFaults.addAll(
        List<MPUnderockFakeFault>.filled(9, const MPUnderockCutBefore()),
      );

      final Future<MPTherionExecutionResult> end = createRun().execute();
      final List<int> delays = <int>[];

      await pumpEventQueue();

      while (timers.active.isNotEmpty) {
        delays.add((await readNext()).inSeconds);
      }

      expect(delays, <int>[1, 1, 2, 4, 8, 16, 30, 30]);
      expect(server.readFaults, hasLength(1));
      expect(
        (await end).localizedErrorMessage,
        contains('Le serveur ne répond plus'),
      );
    });
  });

  group('the end of a compilation says why it failed:', () {
    setUp(setUpDraft);

    for (final (String? reason, int? code, String text)
        in <(String?, int?, String)>[
          ('refus', null, 'a refusé ce projet'),
          ('executeur_muet', null, 'Le service de compilation ne répond pas'),
          ('copie_impossible', null, "n'a pas pu préparer les fichiers"),
          ('image_indisponible', null, "Therion n'est pas disponible"),
          ('oubliee', null, 'a perdu cette compilation'),
          ('autre_raison', null, "La compilation n'a pas pu se faire"),
          (null, 137, 'plus de 10 minutes ou a demandé trop de mémoire'),
        ]) {
      test(reason ?? '$code', () async {
        /// Without outputs: the reason counts more.
        server.outputs.clear();
        server.compilationChanges = <Map<String, Object?>>[
          server.endOf('echec', code: code, reason: reason),
        ];

        final String message = (await endOf(createRun()))!;

        expect(message, contains(text));
        expect(message, endsWith(reason ?? '$code'));
      });
    }

    test('stopped by somebody', () async {
      server.compilationChanges = <Map<String, Object?>>[
        server.endOf('arretee', code: null),
      ];
      expect(
        await endOf(createRun()),
        contains('La compilation a été arrêtée.'),
      );
    });

    test('without outputs', () async {
      for (final String state in <String>['reussie', 'echec']) {
        server.compilationChanges = <Map<String, Object?>>[
          <String, Object?>{
            ...server.endOf(state),
            'fichiers': const <Object>[],
          },
        ];

        final MPTherionRun run = createRun();

        expect(await endOf(run), contains('a effacé les fichiers produits'));
        expect(await run.readLog(since: since), isNull);
      }
    });
  });

  group('a stop', () {
    setUp(setUpDraft);

    Future<void> expectStopped(Future<MPTherionExecutionResult> end) async {
      final MPTherionExecutionResult result = await end;

      expect(result.success, isFalse);
      expect(result.localizedErrorMessage, contains('a été arrêtée'));
    }

    test('during the saving prevents the launch', () async {
      await editText();
      server.gate = Completer<void>();

      final MPTherionRun run = createRun();
      final Future<MPTherionExecutionResult> end = run.execute();

      await pumpEventQueue();
      run.stop();
      await expectStopped(end);
      server.gate!.complete();
      await pumpEventQueue();
      expect(server.textOf('a.th'), contains('survey a2'));
      expect(server.compilations, isEmpty);
    });

    test('during the launch stops the compilation once it is known', () async {
      server.gate = Completer<void>();

      final MPTherionRun run = createRun();
      final Future<MPTherionExecutionResult> end = run.execute();

      await pumpEventQueue();
      expect(server.requests, <String>['POST compilations']);
      run
        ..stop()
        ..stop();
      await expectStopped(end);
      server.gate!.complete();
      await pumpEventQueue();
      expect(server.requests, <String>['POST compilations', 'DELETE c1']);
      expect(server.compilations.single.isStopped, isTrue);
      expect(timers.active, isEmpty);
    });

    test('while it waits or reads stops the compilation', () async {
      for (final bool isReading in <bool>[false, true]) {
        final MPTherionRun run = createRun();
        final Future<MPTherionExecutionResult> end = run.execute();

        await pumpEventQueue();

        if (isReading) {
          server.gate = Completer<void>();
          await readNext();
        }

        final String written = output.toString();

        run.stop();
        await expectStopped(end);
        server.gate?.complete();
        server.gate = null;
        await pumpEventQueue();
        expect(server.compilations.last.isStopped, isTrue);
        expect(timers.active, isEmpty);
        expect(output.toString(), written);
        expect(await run.readLog(since: since), isNull);
        expect(await run.generatedFiles(since: since), isEmpty);
      }
    });
  });

  group('the log', () {
    setUp(setUpDraft);

    Future<MPTherionRun> ended() async {
      server
        ..isLaunchAnswerChanged = true
        ..compilationChanges = <Map<String, Object?>>[server.endOf('reussie')];

      final MPTherionRun run = createRun();

      expect(await endOf(run), isNull);

      return run;
    }

    test('over 1 MiB is cut at the start of a line', () async {
      final String lines = List<String>.generate(
        60000,
        (int i) => 'ligne é $i de la galerie\n',
      ).join();
      final Uint8List bytes = utf8.encode(lines);

      server.outputs['therion.log'] = bytes;

      for (final bool ignoresRange in <bool>[false, true]) {
        server.ignoresRange = ignoresRange;

        final Uint8List log = (await (await ended()).readLog(since: since))!;
        final String text = utf8.decode(log);

        expect(log.length, lessThanOrEqualTo(mpUnderockMaxLogBytes));
        expect(log.length, greaterThan(mpUnderockMaxLogBytes - 100));
        expect(text, startsWith('ligne é '));
        expect(lines, endsWith(text));
      }

      expect(
        server.outputRanges,
        everyElement('bytes=${bytes.length - mpUnderockMaxLogBytes}-'),
      );
    });

    test('that can not be read is a FileSystemException', () async {
      final MPTherionRun run = await ended();

      server.readFaults.add(const MPUnderockCutBefore());
      await expectLater(
        run.readLog(since: since),
        throwsA(isA<FileSystemException>()),
      );
      server.isSessionOpen = false;
      await expectLater(
        run.readLog(since: since),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('names the files as the web paths do', () {
      final p.Context web = p.Context(
        style: p.Style.url,
        current: 'https://exemple.test/mapiah/',
      );
      final MPUnderockFileSystem webFileSystem = MPUnderockFileSystem(
        client: server.client,
        context: web,
      );
      final String rootFile = webFileSystem.pathOf('nord/thconfig');

      expect(webFileSystem.serverPathOf(rootFile), 'nord/thconfig');

      /// What `parseTherionRunDiagnostics` does with a file of the log.
      expect(
        web.normalize(web.join(web.dirname(web.absolute(rootFile)), '../a.th')),
        webFileSystem.pathOf('a.th'),
      );
      webFileSystem.queue.dispose();
    });
  });

  group('UI: the run dialog', () {
    Future<void> pumpDialog(WidgetTester tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await setUpDraft();
        await locator.thProjectController.openProject(
          fileSystem.pathOf('thconfig'),
        );
      });
      server.requests.clear();
    }

    /// Lets the requests be answered: what [setUpDraft] made runs in real
    /// time.
    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();
    }

    Future<void> showRun(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MPRunTherionDialogWidget(
              therionExecutablePath: 'therion',
              thConfigFilePath: fileSystem.pathOf('thconfig'),
            ),
          ),
        ),
      );
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
    }

    Finder outputWith(String text) => find.byWidgetPredicate(
      (Widget widget) =>
          (widget is Text) &&
          (widget.textSpan?.toPlainText().contains(text) ?? false),
    );

    testWidgets('puts the errors of the log on their file', (
      WidgetTester tester,
    ) async {
      await pumpDialog(tester);
      server
        ..outputs['therion.log'] = utf8.encode(
          'therion: error -- a.th [2] -- unknown command -- xx\n',
        )
        ..compilationChanges = <Map<String, Object?>>[
          server.endOf(
            'echec',
            code: 1,
            diagnostics: <Map<String, Object?>>[
              <String, Object?>{
                'gravite': 'erreur',
                'fichier': 'a.th',
                'ligne': 2,
                'message': 'unknown command -- xx',
                'conseil': 'Corrigez le nom de la commande.',
              },
            ],
          ),
        ];
      await showRun(tester);
      expect(outputWith('En attente : rang 1'), findsOneWidget);

      timers.active.single.fire();
      await settle(tester);
      expect(
        outputWith('Conseil : a.th, ligne 2 : Corrigez le nom'),
        findsOneWidget,
      );
      expect(outputWith("Therion s'est arrêté"), findsOneWidget);

      final List<THProjectParseError> errors = locator
          .thProjectController
          .compilerErrors
          .toList();

      expect(errors.single.filePath, fileSystem.pathOf('a.th'));
      expect(errors.single.lineNumber, 2);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
      await settle(tester);
      expect(downloads.map(((Uri, String) download) => download.$2), <String>[
        'plan.pdf',
        'modèle.lox',
      ]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('stops the compilation when it closes', (
      WidgetTester tester,
    ) async {
      await pumpDialog(tester);
      await showRun(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(server.requests, <String>['POST compilations', 'DELETE c1']);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
