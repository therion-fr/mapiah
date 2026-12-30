// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_file_system.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/mp_general_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/elements/command_options/th_command_option.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_draft_saver.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';
import 'package:mobx/mobx.dart';

import 'mp_underock_fake_server.dart';
import 'mp_underock_fake_timers.dart';
import 'mp_underock_host_test_aux.dart';
import 'th2_text_mode_test_aux.dart';
import 'th_project_controller_test_aux.dart';
import 'th_test_aux.dart';

const String _th2 =
    'encoding utf-8\n'
    'scrap s1\n'
    '  point 1 1 station -id p1\n'
    'endscrap\n';

final String _editedTH2 = _th2.replaceFirst('point 1 1', 'point 7 7');

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator locator = MPLocator();
  final MPGeneralController general = locator.mpGeneralController;

  late MPFileSystem originalFileSystem;
  late MPUnderockFakeServer server;
  late MPUnderockFakeTimers timers;
  late MPUnderockFileSystem fileSystem;
  late MPUnderockDraftSaver saver;

  setUp(() async {
    await TH2TextModeTestAux.setUp();
    originalFileSystem = locator.mpFileSystem;
    server = MPUnderockFakeServer()
      ..addText('thconfig', 'encoding utf-8\nsource a.th\nsource b.th\n')
      ..addText('a.th', 'survey a\n  input plan.th2\nendsurvey\n')
      ..addText('b.th', 'survey b\nendsurvey\n')
      ..addText('plan.th2', _th2)
      ..addText('loose.th', 'encoding iso8859-1\n# e\n')
      ..addText('latin.th2', _th2.replaceFirst('utf-8', 'iso8859-1'));
    timers = MPUnderockFakeTimers();
    fileSystem = MPUnderockFileSystem(
      client: server.client,
      startTimer: timers.start,
    );
    expect(await fileSystem.load(), isNull);
    locator.mpFileSystem = fileSystem;
    saver = MPUnderockDraftSaver(
      fileSystem: fileSystem,
      startTimer: timers.start,
    );
    await locator.thProjectController.openProject(
      fileSystem.pathOf('thconfig'),
    );
    server.requests.clear();
  });

  tearDown(() {
    server.gate = null;
    locator.thProjectController.closeProject();
    general.reset();
    fileSystem.queue.dispose();
    locator.mpFileSystem = originalFileSystem;
  });

  Future<THTextEditorController> openText(String path) async {
    final String filename = fileSystem.pathOf(path);
    final THTextEditorController controller = general.getTextEditorController(
      filename,
    );

    general.addFileTab(filename);
    await controller.loadFile(filename);

    return controller;
  }

  Future<TH2FileEditController> openDrawing(String path) async {
    final String filename = fileSystem.pathOf(path);
    final TH2FileEditController controller = general.getTH2FileEditController(
      filename: filename,
    );

    await controller.load();
    general.addFileTab(filename);

    return controller;
  }

  Future<TH2FileEditController> editDrawing(String path, String text) async {
    final TH2FileEditController controller = await openDrawing(path);

    await TH2TextModeTestAux.enter(controller);
    TH2TextModeTestAux.edit(controller, text);

    return controller;
  }

  List<(String?, MPUnderockUnsavedReason, String?)> summaryOf(
    List<MPUnderockUnsavedFile> files,
  ) => <(String?, MPUnderockUnsavedReason, String?)>[
    for (final MPUnderockUnsavedFile file in files)
      (file.path, file.reason, file.code),
  ];

  test('saves the texts and the drawings, with and without a tab', () async {
    final THTextEditorController text = await openText('a.th');

    text.setContent('survey a2\n  input plan.th2\nendsurvey\n');
    await THProjectControllerTestAux.editAndFlush(
      locator.thProjectController,
      filePath: fileSystem.pathOf('b.th'),
      content: 'survey b2\nendsurvey\n',
    );

    final TH2FileEditController drawing = await editDrawing(
      'plan.th2',
      _editedTH2,
    );

    expect(
      summaryOf(saver.unsavedFiles),
      unorderedEquals(<(String, MPUnderockUnsavedReason, String?)>[
        ('a.th', MPUnderockUnsavedReason.modified, null),
        ('b.th', MPUnderockUnsavedReason.modified, null),
        ('plan.th2', MPUnderockUnsavedReason.modified, null),
      ]),
    );

    final MPUnderockSaveReport report = await saver.saveAll();

    expect(report.unsaved, isEmpty);
    expect(report.stopReason, isNull);
    expect(saver.unsavedFiles, isEmpty);
    expect(server.textOf('a.th'), contains('survey a2'));
    expect(server.textOf('b.th'), contains('survey b2'));
    expect(server.textOf('plan.th2'), contains('point 7 7'));
    expect(text.isDirty, isFalse);
    expect(timers.active, isEmpty);

    /// The drawing keeps its undo history: for Mapiah, it is still modified.
    expect(drawing.textEditController!.content, _editedTH2);
    expect(drawing.textEditController!.canUndo, isTrue);
    expect(general.unsavedFiles().single.isTH2, isTrue);
    expect((await saver.saveAll()).unsaved, isEmpty);
  });

  test('a drawing saved on the canvas can still be undone', () async {
    final TH2FileEditController drawing = await openDrawing('plan.th2');

    MPUnderockHostTestAux.movePoint(drawing, const Offset(7, 7));
    expect((await saver.saveAll()).unsaved, isEmpty);
    expect(server.textOf('plan.th2'), contains('point 7 7'));
    expect(drawing.hasUndo, isTrue);

    /// The server has the change, which is undone since.
    drawing.undo();
    expect(general.unsavedFiles(), isEmpty);
    expect(
      summaryOf(saver.unsavedFiles),
      <(String, MPUnderockUnsavedReason, String?)>[
        ('plan.th2', MPUnderockUnsavedReason.modified, null),
      ],
    );
    expect((await saver.saveAll()).unsaved, isEmpty);
    expect(server.textOf('plan.th2'), _th2);
  });

  test('leaves a new drawing as it is', () async {
    final TH2FileEditController drawing = general
        .getTH2FileEditControllerForNewFile(
          scrapTHID: 'new',
          scrapOptions: const <THCommandOption>[],
          encoding: mpDefaultEncoding,
        );

    general.addFileTab(drawing.th2File.filename);
    await TH2TextModeTestAux.enter(drawing);
    TH2TextModeTestAux.edit(
      drawing,
      '${drawing.textEditController!.content}# x\n',
    );

    final TH2TextModeFakeFilePicker picker = TH2TextModeTestAux.installPicker();
    final MPUnderockSaveReport report = await saver.saveAll();
    final MPUnderockUnsavedFile unsaved = report.unsaved.single;

    expect(unsaved.path, isNull);
    expect(unsaved.name, isNotEmpty);
    expect(unsaved.reason, MPUnderockUnsavedReason.unnamed);
    expect(picker.saveFileCalls, 0);
    expect(drawing.hasUnsavedChanges, isTrue);
    expect(server.requests, isEmpty);
  });

  test('goes on after a file it can not save', () async {
    server.files['b.th'] = MPUnderockFakeFile(
      utf8.encode('survey b\nendsurvey\n'),
      isEditable: false,
    );
    fileSystem = MPUnderockFileSystem(
      client: server.client,
      startTimer: timers.start,
    );
    await fileSystem.load();
    locator.mpFileSystem = fileSystem;
    saver = MPUnderockDraftSaver(
      fileSystem: fileSystem,
      startTimer: timers.start,
    );

    (await openText('b.th')).setContent('survey b2\nendsurvey\n');
    await editDrawing('plan.th2', 'scrap s1\n  point\nendscrap\n');
    (await openText('loose.th')).setContent('encoding iso8859-1\n# é\n');

    final MPUnderockSaveReport report = await saver.saveAll();

    expect(
      summaryOf(report.unsaved),
      unorderedEquals(<(String, MPUnderockUnsavedReason, String?)>[
        ('b.th', MPUnderockUnsavedReason.saveFailed, null),
        ('plan.th2', MPUnderockUnsavedReason.invalidText, null),
      ]),
    );
    expect(server.files['loose.th']!.bytes, contains(0xe9));

    /// The getter doesn't keep the failures of the last save.
    expect(
      saver.unsavedFiles.map((MPUnderockUnsavedFile file) => file.reason),
      everyElement(MPUnderockUnsavedReason.modified),
    );
  });

  test('a drawing with a character its encoding lacks is invalid until it '
      'changes', () async {
    final TH2FileEditController drawing = await openDrawing('latin.th2');

    TH2TextModeTestAux.setPointText(drawing, '3 €');
    expect(saver.invalidPaths, isEmpty);
    expect(
      summaryOf((await saver.saveAll()).unsaved),
      <(String, MPUnderockUnsavedReason, String?)>[
        ('latin.th2', MPUnderockUnsavedReason.invalidText, null),
      ],
    );
    expect(saver.invalidPaths, <String>{'latin.th2'});
    expect(server.requests, isEmpty);

    TH2TextModeTestAux.setPointText(drawing, '3 e');
    expect(saver.invalidPaths, isEmpty);
    expect((await saver.saveAll()).unsaved, isEmpty);
    expect(server.textOf('latin.th2'), contains('3 e'));
  });

  test('saves a text outside the project in its encoding', () async {
    final THTextEditorController text = await openText('loose.th');

    expect(text.isProjectBound, isFalse);
    text.setContent('encoding iso8859-1\n# été\n');
    expect((await saver.saveAll()).unsaved, isEmpty);
    expect(
      server.files['loose.th']!.bytes,
      latin1.encode('encoding iso8859-1\n# été\n'),
    );
    expect(text.isDirty, isFalse);
    expect(text.content, 'encoding iso8859-1\n# été\n');

    /// Going back to the text of before the save is a change.
    text.setContent('encoding iso8859-1\n# e\n');
    expect(text.isDirty, isTrue);

    text.setContent('encoding iso8859-1\n# €\n');
    expect(
      summaryOf((await saver.saveAll()).unsaved),
      <(String, MPUnderockUnsavedReason, String?)>[
        ('loose.th', MPUnderockUnsavedReason.invalidText, null),
      ],
    );
    expect(text.content, 'encoding iso8859-1\n# €\n');
  });

  test('says which text the server refuses, and its code', () async {
    server.addText('a.th', '# theirs\n');
    (await openText('a.th')).setContent('survey a2\nendsurvey\n');
    (await openText('b.th')).setContent('survey b2\nendsurvey\n');
    expect(
      summaryOf((await saver.saveAll()).unsaved),
      <(String, MPUnderockUnsavedReason, String?)>[
        ('a.th', MPUnderockUnsavedReason.refused, 'fichier_change'),
      ],
    );
    expect(server.textOf('b.th'), contains('survey b2'));

    server.writeFaults.add(const MPUnderockAnswer(413));
    (await openText('b.th')).setContent('survey b3\nendsurvey\n');
    expect(
      summaryOf((await saver.saveAll()).unsaved),
      contains(('b.th', MPUnderockUnsavedReason.refused, '413')),
    );
  });

  test('says that the session expired', () async {
    server.isSessionOpen = false;
    (await openText('a.th')).setContent('survey a2\nendsurvey\n');

    final MPUnderockSaveReport report = await saver.saveAll();

    expect(report.stopReason, MPUnderockStopReason.sessionExpired);
    expect(
      summaryOf(report.unsaved),
      <(String, MPUnderockUnsavedReason, String?)>[
        ('a.th', MPUnderockUnsavedReason.stopped, null),
      ],
    );

    server.isSessionOpen = true;
    fileSystem.queue.resume();
    expect((await saver.saveAll()).unsaved, isEmpty);
    expect(server.textOf('a.th'), contains('survey a2'));
  });

  test('ends after its delay', () async {
    server.gate = Completer<void>();
    (await openText('a.th')).setContent('survey a2\nendsurvey\n');

    final Future<MPUnderockSaveReport> save = saver.saveAll();

    await pumpEventQueue();
    timers.active
        .firstWhere(
          (MPUnderockFakeTimer timer) => timer.delay == mpUnderockSaveTimeout,
        )
        .fire();

    expect(
      summaryOf((await save).unsaved),
      <(String, MPUnderockUnsavedReason, String?)>[
        ('a.th', MPUnderockUnsavedReason.queued, null),
      ],
    );

    server.gate!.complete();
    expect((await saver.saveAll()).unsaved, isEmpty);
  });

  test('two calls run one after the other', () async {
    server.gate = Completer<void>();

    final THTextEditorController text = await openText('a.th');
    final List<String> ends = <String>[];

    text.setContent('survey a2\nendsurvey\n');

    final Future<void> first = saver.saveAll().then((_) => ends.add('first'));

    await pumpEventQueue();
    text.setContent('survey a3\nendsurvey\n');

    final Future<MPUnderockSaveReport> second = saver.saveAll();

    unawaited(second.then((_) => ends.add('second')));
    await pumpEventQueue();
    expect(text.isDirty, isTrue, reason: 'the second call waits');

    server.gate!.complete();
    await first;
    expect((await second).unsaved, isEmpty);
    expect(ends, <String>['first', 'second']);
    expect(server.textOf('a.th'), contains('survey a3'));
  });

  test('a reaction follows the unsaved files', () async {
    final List<List<String?>> seen = <List<String?>>[];
    final ReactionDisposer dispose = autorun((_) {
      seen.add(
        saver.unsavedFiles
            .map((MPUnderockUnsavedFile file) => file.path)
            .toList(),
      );
    });

    addTearDown(dispose.call);
    expect(seen.last, isEmpty);

    /// A text outside the project, a text of the project, a drawing.
    (await openText('loose.th')).setContent('# x\n');
    expect(seen.last, <String>['loose.th']);
    (await openText('a.th')).setContent('survey a2\nendsurvey\n');
    expect(seen.last, <String>['a.th', 'loose.th']);
    await editDrawing('plan.th2', _editedTH2);
    expect(seen.last, contains('plan.th2'));

    await saver.saveAll();
    expect(seen.last, isEmpty);

    fileSystem.writeAsStringSync(fileSystem.pathOf('new.th'), '# x\n');
    expect(seen.last, <String>['new.th']);
    await fileSystem.queue.flush();
    expect(seen.last, isEmpty);
  });
}
