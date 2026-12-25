// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/mp_autosave_controller.dart';
import 'package:mapiah/src/controllers/mp_unsaved_changes_guard.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/elements/command_options/th_command_option.dart';
import 'package:mapiah/src/underock/mp_underock_autosave.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';

import 'mp_underock_fake_server.dart';
import 'mp_underock_fake_timers.dart';
import 'mp_underock_host_test_aux.dart';
import 'th2_text_mode_test_aux.dart';
import 'th_project_controller_test_aux.dart';
import 'th_test_aux.dart';

class _FakePointerActivity implements MPPointerActivity {
  @override
  bool isPointerDown = false;

  @override
  VoidCallback? onPointersReleased;

  @override
  void dispose() {}

  void release() {
    isPointerDown = false;
    onPointersReleased?.call();
  }
}

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPUnsavedChangesGuard guard = MPLocator().mpUnsavedChangesGuard;

  late MPUnderockHostTestAux aux;
  late MPUnderockFakeServer server;
  late MPUnderockFakeTimers timers;
  late _FakePointerActivity pointers;
  late List<String> asked;
  late MPUnsavedChangesDecision answer;

  setUp(() async {
    aux = MPUnderockHostTestAux();
    server = aux.server
      ..addText(
        'latin.th2',
        'encoding iso8859-1\n${mpUnderockTestDrawing.split('\n').skip(1).join('\n')}',
      )
      ..addText('casse.th2', 'scrap s1\n  point\nendscrap\n')
      ..addText('sans-fin.th', 'survey x\n');
    await aux.start();
    aux.host.followProject();
    timers = MPUnderockFakeTimers();
    pointers = _FakePointerActivity();
    asked = <String>[];
    answer = MPUnsavedChangesDecision.cancel;
    guard.waitForFrame = () async {};
    MPUnderockAutosave(
      saver: aux.draft.draftSaver,
      startTimer: timers.start,
      pointerActivity: pointers,
      ask: (MPUnsavedFile file, {required bool offerSaveAll}) async {
        asked.add(file.displayName);

        return answer;
      },
    );
    addTearDown(() {
      aux.dispose();
      guard.waitForFrame = MPUnsavedChangesGuard.waitForNextFrame;
    });
    server.requests.clear();
  });

  List<Duration> delays() =>
      timers.active.map((MPUnderockFakeTimer timer) => timer.delay).toList();

  Future<void> settle() async {
    for (int i = 0; i < 5; i++) {
      await pumpEventQueue();
    }
  }

  Future<void> fire(Duration delay) async {
    timers.active
        .firstWhere((MPUnderockFakeTimer timer) => timer.delay == delay)
        .fire();
    await settle();
  }

  Future<void> pause() => fire(mpUnderockAutosavePause);

  Iterable<String> writes() =>
      server.requests.where((String request) => !request.startsWith('GET'));

  test('opening every file writes nothing', () async {
    for (final String path in <String>[
      'thconfig',
      'a.th',
      'b.th',
      'loose.th',
      'sans-fin.th',
    ]) {
      await aux.openText(path);
    }

    for (final String path in <String>['plan.th2', 'casse.th2']) {
      final TH2FileEditController drawing = await aux.openDrawing(path);

      await drawing.enterTextMode();
    }

    await settle();
    expect(timers.all, isEmpty);
    expect(writes(), isEmpty);
  });

  test('a change is saved after a pause, and can be undone', () async {
    final THTextEditorController text = await aux.openText('a.th');
    final THTextEditorController config = await aux.openText('thconfig');
    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    text.setContent('survey a2\n  input plan.th2\n');
    config.setContent('encoding utf-8\nsource a.th\nsource b.th\n# x\n');
    MPUnderockHostTestAux.movePoint(drawing, const Offset(7, 7));
    expect(writes(), isEmpty);
    await pause();

    /// As typed, even if it is not complete.
    expect(server.textOf('a.th'), 'survey a2\n  input plan.th2\n');
    expect(server.textOf('thconfig'), endsWith('# x\n'));
    expect(server.textOf('plan.th2'), contains('point 7 7'));
    expect(timers.active, isEmpty);
    expect(text.canUndo, isTrue);
    expect(drawing.hasUndo, isTrue);
    expect(aux.saveStates.values, everyElement('saved'));
    expect(aux.browser.asksBeforeLeaving, isFalse);

    /// The drawing gets its bytes back at once.
    drawing.undo();
    await settle();
    expect(server.textOf('plan.th2'), mpUnderockTestDrawing);
    text.undo();
    await pause();
    expect(server.textOf('a.th'), 'survey a\n  input plan.th2\nendsurvey\n');
  });

  test('each change starts the pause again, within a limit', () async {
    final THTextEditorController text = await aux.openText('b.th');

    for (int i = 0; i < 3; i++) {
      text.setContent('survey b$i\nendsurvey\n');
    }

    expect(
      delays(),
      unorderedEquals(<Duration>[
        mpUnderockAutosavePause,
        mpUnderockAutosaveLimit,
      ]),
    );
    expect(timers.all, hasLength(4));
    await fire(mpUnderockAutosaveLimit);
    expect(server.textOf('b.th'), contains('survey b2'));
    expect(timers.active, isEmpty);
    expect(writes(), <String>['PUT b.th']);
  });

  test('a change during a save gets a save of its own', () async {
    final THTextEditorController text = await aux.openText('b.th');
    final TH2FileEditController drawing = await aux.editDrawing(
      'plan.th2',
      mpUnderockTestEditedDrawing,
    );

    /// The changes come at each moment of the save.
    for (int moment = 0; moment < 30; moment++) {
      text.setContent('survey b$moment\nendsurvey\n');
      TH2TextModeTestAux.edit(
        drawing,
        '$mpUnderockTestEditedDrawing# $moment\n',
      );
      timers.active.first.fire();

      for (int i = 0; i < moment; i++) {
        await Future<void>.value();
      }

      text.setContent('survey c$moment\nendsurvey\n');
      TH2TextModeTestAux.edit(
        drawing,
        '$mpUnderockTestEditedDrawing# c$moment\n',
      );
      await settle();

      if (timers.active.isNotEmpty) {
        await pause();
      }

      expect(server.textOf('b.th'), contains('survey c$moment'));
      expect(server.textOf('plan.th2'), endsWith('# c$moment\n'));
      expect(timers.active, isEmpty);
    }
  });

  test('a file that changes without a tab is saved', () async {
    await THProjectControllerTestAux.editAndFlush(
      MPLocator().thProjectController,
      filePath: aux.fileSystem.pathOf('b.th'),
      content: 'survey b2\nendsurvey\n',
    );
    await pause();
    expect(server.textOf('b.th'), contains('survey b2'));
  });

  test('a gesture delays the save until its end', () async {
    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    pointers.isPointerDown = true;
    MPUnderockHostTestAux.movePoint(drawing, const Offset(7, 7));
    await pause();
    expect(writes(), isEmpty);

    pointers.release();
    await settle();
    expect(server.textOf('plan.th2'), contains('point 7 7'));

    /// A release with nothing due saves nothing.
    server.requests.clear();
    pointers.release();
    await settle();
    expect(writes(), isEmpty);
  });

  test('the dialog that simplifies lines delays the save', () async {
    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    drawing.isInteractiveLineSimplificationDialogOpen.value = true;
    MPUnderockHostTestAux.movePoint(drawing, const Offset(7, 7));
    await pause();
    await pause();
    expect(writes(), isEmpty);

    drawing.isInteractiveLineSimplificationDialogOpen.value = false;
    await pause();
    expect(server.textOf('plan.th2'), contains('point 7 7'));
    expect(timers.active, isEmpty);
  });

  test('a refused text waits for the next change', () async {
    final TH2FileEditController drawing = await aux.editDrawing(
      'plan.th2',
      mpUnderockTestEditedDrawing,
    );

    await pause();
    TH2TextModeTestAux.edit(drawing, 'scrap s1\n  point\nendscrap\n');
    await pause();
    expect(server.textOf('plan.th2'), mpUnderockTestEditedDrawing);
    expect(aux.saveStates['plan.th2'], 'stopped texte_invalide');
    expect(timers.active, isEmpty);

    TH2TextModeTestAux.edit(drawing, mpUnderockTestDrawing);
    await settle();
    expect(server.textOf('plan.th2'), mpUnderockTestDrawing);
  });

  test('a failure in memory is not tried in a loop', () async {
    final THTextEditorController text = await aux.openText('loose.th');

    /// The encoding of the file lacks this character.
    text.setContent('encoding iso8859-1\n# €\n');
    await pause();
    expect(timers.active, isEmpty);
    expect(writes(), isEmpty);
    expect(text.saveFailure!.unencodable!.character, '€');

    text.setContent('encoding iso8859-1\n# é\n');
    await pause();
    expect(
      server.files['loose.th']!.bytes,
      latin1.encode('encoding iso8859-1\n# é\n'),
    );
    expect(text.saveFailure, isNull);
  });

  test('a drawing with a character its encoding lacks stops, and goes on once '
      'it is corrected', () async {
    final TH2FileEditController drawing = await aux.openDrawing('latin.th2');

    TH2TextModeTestAux.setPointText(drawing, '3 €');
    await pause();
    expect(writes(), isEmpty);
    expect(timers.active, isEmpty);
    expect(aux.saveStates['latin.th2'], 'stopped texte_invalide');
    expect(drawing.saveFailure!.unencodable!.character, '€');
    expect(drawing.hasUndo, isTrue);

    /// The next change waits to be saved like any other one.
    TH2TextModeTestAux.setPointText(drawing, '3 e');
    expect(aux.saveStates['latin.th2'], 'pending');
    await pause();
    expect(server.textOf('latin.th2'), contains('3 e'));
    expect(aux.saveStates['latin.th2'], 'saved');
    expect(drawing.saveFailure, isNull);

    /// Undoing the change corrects it too.
    TH2TextModeTestAux.setPointText(drawing, '3 €');
    await pause();
    expect(aux.saveStates['latin.th2'], 'stopped texte_invalide');
    drawing.undo();
    await pause();
    expect(aux.saveStates['latin.th2'], 'saved');
    expect(drawing.saveFailure, isNull);
  });

  test('a tab closes without a question once its file is written', () async {
    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');
    final THTextEditorController text = await aux.openText('b.th');

    MPUnderockHostTestAux.movePoint(drawing, const Offset(7, 7));
    text.setContent('survey b2\nendsurvey\n');
    expect(await guard.closeFileTab(drawing.filename), isTrue);
    expect(await guard.closeFileTab(text.canonicalPath), isTrue);
    await settle();
    expect(asked, isEmpty);
    expect(server.textOf('plan.th2'), contains('point 7 7'));
    expect(server.textOf('b.th'), contains('survey b2'));
    expect(timers.active, isEmpty);

    /// It opens again as it was closed.
    expect(
      (await aux.openDrawing('plan.th2')).th2File
          .getPoints()
          .single
          .position
          .coordinates,
      const Offset(7, 7),
    );
  });

  test('a tab asks when its file can not be written', () async {
    final TH2FileEditController drawing = await aux.editDrawing(
      'plan.th2',
      'scrap s1\n  point\nendscrap\n',
    );
    final TH2FileEditController unnamed = aux.general
        .getTH2FileEditControllerForNewFile(
          scrapTHID: 'new',
          scrapOptions: const <THCommandOption>[],
          encoding: mpDefaultEncoding,
        );

    aux.general.addFileTab(unnamed.filename);
    await TH2TextModeTestAux.enter(unnamed);
    TH2TextModeTestAux.edit(
      unnamed,
      '${unnamed.textEditController!.content}# x\n',
    );
    expect(await guard.closeFileTab(drawing.filename), isFalse);
    expect(await guard.closeFileTab(unnamed.filename), isFalse);
    expect(asked, hasLength(2));

    answer = MPUnsavedChangesDecision.discard;
    expect(await guard.closeFileTab(drawing.filename), isTrue);
    await settle();
    expect(writes(), isEmpty);
    expect(server.textOf('plan.th2'), mpUnderockTestDrawing);
  });

  test('a page that goes to the background saves at once', () async {
    final WidgetsBinding binding = WidgetsBinding.instance;
    final THTextEditorController text = await aux.openText('b.th');

    addTearDown(
      () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
    );
    text.setContent('survey b2\nendsurvey\n');
    binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await settle();
    expect(server.textOf('b.th'), contains('survey b2'));
    expect(timers.active, isEmpty);
  });

  test('a cut and an expired session lose nothing', () async {
    final THTextEditorController text = await aux.openText('b.th');

    server.writeFaults.add(const MPUnderockCutBefore());
    text.setContent('survey b2\nendsurvey\n');
    await pause();
    expect(aux.saveStates['b.th'], 'refused sans_reponse');
    text.setContent('survey b3\nendsurvey\n');
    await pause();
    await aux.fileSystem.queue.flush();
    expect(server.textOf('b.th'), contains('survey b3'));

    server.isSessionOpen = false;
    text.setContent('survey b4\nendsurvey\n');
    await pause();
    text.setContent('survey b5\nendsurvey\n');
    await pause();
    expect(aux.saveStates['b.th'], 'refused session_expiree');
    server.isSessionOpen = true;
    aux.port.notify('session/renewed');
    await settle();
    expect(server.textOf('b.th'), contains('survey b5'));
    expect(aux.saveStates['b.th'], 'saved');
  });

  test('the text of somebody else is never replaced', () async {
    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    server.addText('plan.th2', '# theirs\n');
    MPUnderockHostTestAux.movePoint(drawing, const Offset(7, 7));
    await pause();
    MPUnderockHostTestAux.movePoint(drawing, const Offset(8, 8));
    await pause();
    drawing
      ..undo()
      ..undo();
    await settle();
    expect(server.textOf('plan.th2'), '# theirs\n');
    expect(aux.saveStates['plan.th2'], 'stopped fichier_change');
    expect(writes(), <String>['PUT plan.th2']);
  });

  test('nothing is saved after the end', () async {
    final THTextEditorController text = await aux.openText('b.th');

    text.setContent('survey b2\nendsurvey\n');
    aux.port.notify('shutdown');
    await settle();
    expect(timers.active, isEmpty);
    expect(guard.prompt, isNull);
    text.setContent('survey b3\nendsurvey\n');
    expect(timers.active, isEmpty);
    expect(writes(), isEmpty);
  });
}
