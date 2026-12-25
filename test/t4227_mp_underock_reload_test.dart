// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/mp_autosave_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/controllers/types/th2_edit_mode.dart';
import 'package:mapiah/src/underock/mp_underock_autosave.dart';
import 'package:mapiah/src/underock/mp_underock_closed_tabs_dialog.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:material_ui/material_ui.dart';

import 'mp_underock_fake_browser.dart';
import 'mp_underock_fake_server.dart';
import 'mp_underock_fake_timers.dart';
import 'mp_underock_host_test_aux.dart';
import 'th2_text_mode_test_aux.dart';
import 'th_test_aux.dart';

class _NoPointer implements MPPointerActivity {
  @override
  bool get isPointerDown => false;

  @override
  void Function()? onPointersReleased;

  @override
  void dispose() {}
}

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  const String oldText = 'survey a # old\n  input plan.th2\nendsurvey\n';
  const String newText = 'survey a # new\n  input plan.th2\nendsurvey\n';

  late MPUnderockHostTestAux aux;
  late MPUnderockFakePort port;
  late MPUnderockFakeServer server;
  late MPUnderockFakeTimers timers;
  int lastId = 100;

  Future<void> start([void Function(MPUnderockFakeServer)? prepare]) async {
    aux = MPUnderockHostTestAux();
    port = aux.port;
    server = aux.server;
    prepare?.call(server);
    await aux.start();
    aux.host.followProject();
    timers = MPUnderockFakeTimers();
    MPUnderockAutosave(
      saver: aux.draft.draftSaver,
      startTimer: timers.start,
      pointerActivity: _NoPointer(),
    );
    addTearDown(aux.dispose);
    server.requests.clear();
  }

  Future<void> settle() async {
    for (int i = 0; i < 5; i++) {
      await pumpEventQueue();
    }
  }

  /// Fires the timer of the automatic saving, which must wait.
  Future<void> pause() async {
    timers.active
        .firstWhere(
          (MPUnderockFakeTimer timer) => timer.delay == mpUnderockAutosavePause,
        )
        .fire();
    await settle();
  }

  Future<Object?> reload({Object? files, Object? discard}) async {
    final int id = lastId++;

    port.request(id, 'document/reload', <String, Object?>{
      'files': ?files,
      'discard': ?discard,
    });

    for (int i = 0; (i < 200) && (port.answerTo(id) == null); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    return port.answerTo(id);
  }

  Iterable<String> writes() =>
      server.requests.where((String request) => !request.startsWith('GET'));

  TH2FileEditController drawingAt(String path) => aux.general
      .getTH2FileEditControllerIfExists(aux.fileSystem.pathOf(path))!;

  Offset pointOf(TH2FileEditController drawing) =>
      drawing.th2File.getPoints().first.position.coordinates;

  List<String> tabs() => aux.general.mainWindow.openFileOrder
      .map(aux.fileSystem.serverPathOf)
      .toList();

  const Map<String, Object?> done = <String, Object?>{};

  test('going back to a version, then changing the files again', () async {
    await start();

    final String firstText = server.textOf('a.th');
    final THTextEditorController text = await aux.openText('a.th');
    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    await aux.openText('b.th');
    text.setContent(oldText);
    MPUnderockHostTestAux.movePoint(drawing, const Offset(7, 7));
    await pause();
    expect(writes(), unorderedEquals(<String>['PUT a.th', 'PUT plan.th2']));

    /// The shell gives the files of a version back to the server.
    server
      ..addText('a.th', firstText)
      ..addText('plan.th2', mpUnderockTestDrawing);
    expect(await reload(discard: true), done);
    expect(tabs(), <String>['a.th', 'plan.th2', 'b.th']);
    expect(aux.general.mainWindow.activeFilename, endsWith('b.th'));
    expect(text.content, firstText);
    expect(text.isDirty, isFalse);
    expect(pointOf(drawingAt('plan.th2')), const Offset(1, 1));
    expect(timers.active, isEmpty);

    server.requests.clear();
    text.setContent(newText);
    MPUnderockHostTestAux.movePoint(drawingAt('plan.th2'), const Offset(9, 9));
    await pause();
    expect(writes(), unorderedEquals(<String>['PUT a.th', 'PUT plan.th2']));
    expect(server.textOf('a.th'), newText);
    expect(server.textOf('plan.th2'), contains('point 9 9'));
    expect(aux.saveStates.values, everyElement('saved'));
  });

  test('the texts given up are saved for the shell, never written', () async {
    await start();

    final THTextEditorController waiting = await aux.openText('a.th');
    final THTextEditorController refused = await aux.openText('b.th');
    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    /// Somebody else changed it: the text of Mapiah is refused.
    server.addText('b.th', '# somebody else\n');
    refused.setContent('# mine\n');
    await pause();
    expect(aux.saveStates['b.th'], 'stopped fichier_change');

    /// The queue is stopped with a text.
    server.isUpdating = true;
    waiting.setContent(oldText);
    await pause();
    expect(aux.saveStates['a.th'], 'refused mise_a_jour_en_cours');

    /// Mapiah has not written it.
    MPUnderockHostTestAux.movePoint(drawing, const Offset(7, 7));
    expect(aux.saveStates['plan.th2'], 'pending');

    server
      ..isUpdating = false
      ..requests.clear();
    expect(await reload(discard: true), done);
    expect(aux.saveStates, <String, String>{
      'a.th': 'saved',
      'b.th': 'saved',
      'plan.th2': 'saved',
    });
    expect(aux.draft.draftSaver.unsavedFiles, isEmpty);
    expect(timers.active, isEmpty);
    expect(waiting.content, isNot(oldText));
    expect(refused.content, '# somebody else\n');
    expect(pointOf(drawingAt('plan.th2')), const Offset(1, 1));

    port.request(7, 'document/flush');
    await settle();
    expect(port.answerTo(7), <String, Object?>{'unsaved': <String>[]});
    expect(writes(), isEmpty);
  });

  test('without discard, a text that waits is kept and protected', () async {
    await start();

    final THTextEditorController mine = await aux.openText('a.th');
    final THTextEditorController other = await aux.openText('b.th');

    mine.setContent(oldText);
    server
      ..addText('a.th', newText)
      ..addText('b.th', 'survey b # new\nendsurvey\n');
    expect(await reload(), done);
    expect(mine.content, oldText);
    expect(mine.isDirty, isTrue);
    expect(other.content, 'survey b # new\nendsurvey\n');

    /// The conflict is not hidden: nobody's text is replaced.
    await pause();
    expect(server.textOf('a.th'), newText);
    expect(aux.saveStates['a.th'], 'stopped fichier_change');
    expect(mine.content, oldText);
  });

  /// Starts a reading of every file, and types [typed] at the end of the text
  /// of [text] as soon as Mapiah has the file at [path] as the server has it
  /// now, as a key the person strikes then.
  Future<void> typeDuringReload(
    THTextEditorController text,
    String path, {
    required String typed,
  }) async {
    final String filename = aux.fileSystem.pathOf(path);
    final String wanted = server.textOf(path);
    final Future<Object?> answer = reload();

    while (aux.fileSystem.readAsStringSync(filename) != wanted) {
      await Future<void>.delayed(Duration.zero);
    }

    text.setContent('${text.content}$typed');
    expect(await answer, done);
  }

  test('what is typed while the project is parsed again is kept', () async {
    await start();

    final THTextEditorController text = await aux.openText('a.th');

    server.addText('a.th', newText);
    await typeDuringReload(text, 'a.th', typed: '# typed\n');
    expect(text.content, '$newText# typed\n');
    expect(text.isDirty, isTrue);
    expect(text.savedContent, newText);
    await pause();
    expect(server.textOf('a.th'), '$newText# typed\n');
    expect(aux.saveStates['a.th'], 'saved');

    /// The text of before the reading does not come back.
    text.undo();
    expect(text.content, newText);
    expect(text.canUndo, isFalse);
  });

  test('what is typed in a file out of the project is kept', () async {
    await start();

    final THTextEditorController text = await aux.openText('loose.th');

    expect(text.isProjectBound, isFalse);
    server
      ..addText('a.th', newText)
      ..addText('loose.th', '# new\n');
    await typeDuringReload(text, 'loose.th', typed: '# typed\n');
    expect(text.content, '# new\n# typed\n');
    await pause();
    expect(server.textOf('loose.th'), '# new\n# typed\n');
    text.undo();
    expect(text.content, '# new\n');
    expect(text.canUndo, isFalse);
  });

  test('what is typed in a file that joins the project is kept', () async {
    await start();

    final THTextEditorController text = await aux.openText('loose.th');

    server
      ..addText('thconfig', 'source a.th\nsource b.th\nsource loose.th\n')
      ..addText('loose.th', '# new\n');
    await typeDuringReload(text, 'loose.th', typed: '# typed\n');
    expect(text.isProjectBound, isTrue);
    expect(text.content, '# new\n# typed\n');
    await pause();
    expect(server.textOf('loose.th'), '# new\n# typed\n');
    expect(aux.saveStates['loose.th'], 'saved');
  });

  test('what is typed in a file that leaves the project is kept', () async {
    await start();

    final THTextEditorController text = await aux.openText('b.th');

    server
      ..addText('thconfig', 'source a.th\n')
      ..addText('b.th', '# new\n');
    await typeDuringReload(text, 'b.th', typed: '# typed\n');

    final THTextEditorController out = aux.general.getTextEditorController(
      aux.fileSystem.pathOf('b.th'),
    );

    expect(out.isProjectBound, isFalse);
    expect(out.content, '# new\n# typed\n');
    await pause();
    expect(server.textOf('b.th'), '# new\n# typed\n');
    expect(aux.saveStates['b.th'], 'saved');
    expect(aux.draft.draftSaver.unsavedFiles, isEmpty);
  });

  test('a file that is not there any more takes no text', () async {
    await start();
    await aux.openText('a.th');
    server
      ..addText('a.th', newText)
      ..files.remove('b.th');

    final THTextEditorController text = await aux.openText('b.th');
    final Future<Object?> answer = reload();

    while (aux.fileSystem.fileExistsSync(aux.fileSystem.pathOf('b.th'))) {
      await Future<void>.delayed(Duration.zero);
    }

    expect(tabs(), <String>['a.th']);
    expect(
      aux.general.getTextEditorControllerIfExists(text.canonicalPath),
      isNull,
    );
    expect(await answer, done);
  });

  test('what is typed before the server answers stays a conflict', () async {
    await start();

    final THTextEditorController text = await aux.openText('a.th');
    final THTextEditorController loose = await aux.openText('loose.th');
    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');
    final Completer<void> gate = Completer<void>();

    server
      ..addText('a.th', newText)
      ..addText('loose.th', '# new\n')
      ..addText('plan.th2', mpUnderockTestEditedDrawing)
      ..gate = gate;

    final Future<Object?> answer = reload();

    await settle();
    text.setContent(oldText);
    loose.setContent('# mine\n');
    MPUnderockHostTestAux.movePoint(drawing, const Offset(5, 5));
    server.gate = null;
    gate.complete();
    expect(await answer, done);
    expect(drawingAt('plan.th2'), same(drawing));
    await pause();
    expect(text.content, oldText);
    expect(loose.content, '# mine\n');
    expect(pointOf(drawing), const Offset(5, 5));
    expect(server.textOf('a.th'), newText);
    expect(server.textOf('loose.th'), '# new\n');
    expect(server.textOf('plan.th2'), mpUnderockTestEditedDrawing);
    expect(aux.saveStates, <String, String>{
      for (final String path in <String>['a.th', 'loose.th', 'plan.th2'])
        path: 'stopped fichier_change',
    });
  });

  test('the change of a gesture under way stays a conflict', () async {
    await start();

    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    server.addText('plan.th2', mpUnderockTestEditedDrawing);
    GestureBinding.instance.pointerRouter.route(
      const PointerDownEvent(pointer: 1),
    );

    final Future<Object?> answer = reload();

    await settle();
    expect(server.requests, <String>['GET fichiers']);
    MPUnderockHostTestAux.movePoint(drawing, const Offset(5, 5));
    GestureBinding.instance.pointerRouter.route(
      const PointerUpEvent(pointer: 1),
    );
    expect(await answer, done);
    expect(drawingAt('plan.th2'), same(drawing));
    await pause();
    expect(pointOf(drawing), const Offset(5, 5));
    expect(server.textOf('plan.th2'), mpUnderockTestEditedDrawing);
    expect(aux.saveStates['plan.th2'], 'stopped fichier_change');
  });

  test('a drawing takes changes before the project is parsed again', () async {
    await start();
    await aux.openDrawing('plan.th2');
    server
      ..addText('a.th', newText)
      ..addText('plan.th2', mpUnderockTestEditedDrawing);

    final Future<Object?> answer = reload();

    while (drawingAt('plan.th2').th2File.getPoints().isEmpty ||
        pointOf(drawingAt('plan.th2')) != const Offset(7, 7)) {
      await Future<void>.delayed(Duration.zero);
    }

    MPUnderockHostTestAux.movePoint(drawingAt('plan.th2'), const Offset(9, 9));
    expect(await answer, done);
    await pause();
    expect(pointOf(drawingAt('plan.th2')), const Offset(9, 9));
    expect(server.textOf('plan.th2'), contains('point 9 9'));
  });

  test(
    'a reading after the writing of another tab makes no conflict',
    () async {
      await start();

      final THTextEditorController text = await aux.openText('a.th');

      server.addText('a.th', newText);
      expect(await reload(files: <String>['a.th']), done);
      text.setContent(oldText);
      await pause();
      expect(server.textOf('a.th'), oldText);
      expect(aux.saveStates['a.th'], 'saved');
    },
  );

  test('an update that ends sends the texts that wait', () async {
    await start();

    final THTextEditorController text = await aux.openText('a.th');

    server.isUpdating = true;
    text.setContent(oldText);
    await pause();
    server.isUpdating = false;
    expect(await reload(), done);
    await settle();
    expect(server.textOf('a.th'), oldText);
    expect(aux.saveStates['a.th'], 'saved');
  });

  test('a conflict ends when the server is back to the known text', () async {
    await start();

    final String known = server.textOf('a.th');
    final THTextEditorController text = await aux.openText('a.th');

    server.addText('a.th', newText);
    text.setContent(oldText);
    await pause();
    expect(aux.saveStates['a.th'], 'stopped fichier_change');
    server.addText('a.th', known);
    expect(await reload(), done);
    await settle();
    expect(server.textOf('a.th'), oldText);
    expect(aux.saveStates['a.th'], 'saved');
  });

  test('only the files that are named are given up', () async {
    await start();

    final THTextEditorController a = await aux.openText('a.th');
    final THTextEditorController b = await aux.openText('b.th');

    a.setContent(oldText);
    b.setContent('survey b # mine\nendsurvey\n');
    expect(await reload(files: <String>['a.th'], discard: true), done);
    expect(a.content, isNot(oldText));
    expect(b.content, 'survey b # mine\nendsurvey\n');
    expect(aux.saveStates['b.th'], 'pending');
    await pause();
    expect(writes(), <String>['PUT b.th']);
  });

  test('a file that is not there any more closes its tab', () async {
    await start();
    await aux.openText('a.th');
    await aux.openDrawing('plan.th2');
    server.files.remove('plan.th2');
    expect(await reload(discard: true), done);
    expect(tabs(), <String>['a.th']);
    expect(
      aux.fileSystem.fileExistsSync(aux.fileSystem.pathOf('plan.th2')),
      isFalse,
    );
    expect(
      (port.paramsOf('document/shown').last! as Map<String, Object?>)['file'],
      'a.th',
    );
    expect(writes(), isEmpty);
  });

  test('a file that comes back can be opened, and changed', () async {
    await start();
    aux.fileSystem.deleteFileSync(aux.fileSystem.pathOf('loose.th'));
    await settle();
    expect(writes(), <String>['DELETE loose.th']);
    server.addText('loose.th', '# back\n');
    expect(await reload(discard: true), done);

    final THTextEditorController text = await aux.openText('loose.th');

    expect(text.content, '# back\n');
    text.setContent('# again\n');
    await pause();
    expect(server.textOf('loose.th'), '# again\n');
  });

  test('a rename given up gives the first file back', () async {
    await start();
    server.isUpdating = true;
    aux.fileSystem.renameFileSync(
      source: aux.fileSystem.pathOf('loose.th'),
      destination: aux.fileSystem.pathOf('autre.th'),
    );
    await settle();
    server
      ..isUpdating = false
      ..requests.clear();
    expect(await reload(files: <String>['autre.th'], discard: true), done);
    await settle();
    expect(writes(), isEmpty);
    expect(
      aux.fileSystem.fileExistsSync(aux.fileSystem.pathOf('loose.th')),
      isTrue,
    );
    expect(
      aux.fileSystem.fileExistsSync(aux.fileSystem.pathOf('autre.th')),
      isFalse,
    );
    expect(server.files, contains('loose.th'));
  });

  test('without an answer, the texts are given up all the same', () async {
    await start();

    final String known = server.textOf('a.th');
    final THTextEditorController text = await aux.openText('a.th');
    final THTextEditorController other = await aux.openText('b.th');

    server.isUpdating = true;
    text.setContent(oldText);
    await pause();
    other.setContent('survey b # mine\nendsurvey\n');
    server
      ..isUpdating = false
      ..requests.clear()
      ..readFaults.add(const MPUnderockCutBefore());
    expect(await reload(discard: true), containsPair('code', -32603));
    expect(text.content, known);
    expect(other.content, 'survey b\nendsurvey\n');
    expect(aux.saveStates['a.th'], 'saved');
    expect(aux.saveStates['b.th'], 'saved');
    port.request(7, 'document/flush');
    await settle();
    expect(writes(), isEmpty);
  });

  test('without an answer nor discard, nothing is lost', () async {
    await start();

    final THTextEditorController text = await aux.openText('a.th');

    text.setContent(oldText);
    server.readFaults.add(const MPUnderockCutBefore());
    expect(await reload(), containsPair('code', -32603));
    expect(text.content, oldText);
    await pause();
    expect(server.textOf('a.th'), oldText);
  });

  test('waits for the writing under way', () async {
    await start();

    final THTextEditorController text = await aux.openText('a.th');
    final Completer<void> gate = Completer<void>();

    text.setContent(oldText);
    server.gate = gate;
    await pause();

    final Future<Object?> answer = reload();

    await settle();
    expect(server.requests, <String>['PUT a.th']);
    server.gate = null;
    gate.complete();
    expect(await answer, done);
    expect(text.content, oldText);
    text.setContent(newText);
    await pause();
    expect(server.textOf('a.th'), newText);
  });

  test('the project follows the files that come and leave', () async {
    await start();

    final THTextEditorController b = await aux.openText('b.th');

    expect(b.isProjectBound, isTrue);
    server
      ..addText('thconfig', 'encoding utf-8\nsource a.th\nsource c.th\n')
      ..addText('b.th', '# out of the project\n')
      ..addText('c.th', 'survey c\nendsurvey\n');
    expect(await reload(discard: true), done);
    expect(
      MPLocator().thProjectController.projectOwnedCanonicalPaths,
      contains(aux.fileSystem.pathOf('c.th')),
    );

    final THTextEditorController out = aux.general.getTextEditorController(
      aux.fileSystem.pathOf('b.th'),
    );

    await out.loadFile(aux.fileSystem.pathOf('b.th'));
    expect(out.content, '# out of the project\n');
    expect(tabs(), <String>['b.th']);
  });

  test('a drawing keeps its view, and its text mode', () async {
    await start();

    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    await TH2TextModeTestAux.enter(drawing);
    server.addText('plan.th2', mpUnderockTestEditedDrawing);
    expect(await reload(discard: true), done);

    final TH2FileEditController reloaded = drawingAt('plan.th2');

    expect(reloaded, isNot(same(drawing)));
    expect(reloaded.editMode, TH2EditMode.text);
    expect(reloaded.textEditController!.content, mpUnderockTestEditedDrawing);
  });

  test('a sketch that changed is read again by its drawing', () async {
    const String sketch = 'set XVIgrids {1 m}\nset XVIshots {}\n';

    await start(
      (MPUnderockFakeServer server) => server
        ..addText(
          'plan.th2',
          'encoding utf-8\n'
              '##XTHERION## xth_me_image_insert {0 1 1.0} {0 {}} '
              'croquis.xvi 0 {}\n'
              'scrap s1\nendscrap\n',
        )
        ..files['croquis.xvi'] = MPUnderockFakeFile(
          Uint8List.fromList(sketch.codeUnits),
          isListedWithFingerprint: false,
          isListedWithBytes: false,
        ),
    );

    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    expect(drawing.th2File.getImages().single.filename, 'croquis.xvi');
    expect(await reload(), done);
    expect(drawingAt('plan.th2'), same(drawing));
    server.files['croquis.xvi'] = MPUnderockFakeFile(
      Uint8List.fromList('$sketch#\n'.codeUnits),
      isListedWithFingerprint: false,
      isListedWithBytes: false,
    );
    server.requests.clear();
    expect(await reload(), done);
    expect(drawingAt('plan.th2'), isNot(same(drawing)));
    expect(server.requests, contains('GET croquis.xvi'));
  });

  test('parameters that are not valid are an error', () async {
    await start();

    for (final Object? files in <Object?>[
      'a.th',
      <Object?>[3],
      <String>['../a.th'],
    ]) {
      expect(await reload(files: files), containsPair('code', -32602));
    }

    expect(await reload(discard: 1), containsPair('code', -32602));
    expect(server.requests, isEmpty);
  });

  testWidgets('the button of the dialog is large on a desktop too', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(visualDensity: VisualDensity.compact),
        home: const MPUnderockClosedTabsDialog(paths: <String>['plan.th2']),
      ),
    );

    /// What the button draws, without the room around it.
    expect(
      tester
          .getSize(
            find.descendant(
              of: find.widgetWithText(FilledButton, 'Fermer'),
              matching: find.byType(Material),
            ),
          )
          .height,
      greaterThanOrEqualTo(44),
    );
  });

  testWidgets('the dialog names the files, in a text twice as big', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          child: MPUnderockClosedTabsDialog(
            paths: <String>['massif/galerie.th', 'plan.th2'],
          ),
        ),
      ),
    );
    expect(find.textContaining('- massif/galerie.th\n- plan.th2'), findsOne);
    expect(
      tester.getSize(find.widgetWithText(FilledButton, 'Fermer')).height,
      greaterThanOrEqualTo(44),
    );
    expect(tester.takeException(), isNull);
  });
}
