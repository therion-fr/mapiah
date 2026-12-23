// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/elements/command_options/th_command_option.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_save_state.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import 'mp_underock_fake_browser.dart';
import 'mp_underock_fake_server.dart';
import 'mp_underock_host_test_aux.dart';
import 'th2_text_mode_test_aux.dart';
import 'th_test_aux.dart';

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  late MPUnderockHostTestAux aux;
  late MPUnderockFakePort port;
  late MPUnderockFakeServer server;

  Future<void> start({
    bool isInFrame = true,
    Map<String, Object?>? welcome,
  }) async {
    aux = MPUnderockHostTestAux(isInFrame: isInFrame);
    port = aux.port;
    server = aux.server;
    await aux.start(welcome: welcome);
    addTearDown(aux.dispose);
  }

  /// Asks for `document/flush`. The project is read.
  Future<Object?> flush() async {
    final int id = port.sent.length + 1000;

    port.request(id, 'document/flush');

    for (int i = 0; (i < 100) && (port.answerTo(id) == null); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    return port.answerTo(id);
  }

  Map<String, Object?> unsaved(List<String> paths) => <String, Object?>{
    'unsaved': paths,
  };

  test('each state of the queue has its state in the protocol', () {
    final Map<MPUnderockFileStatus, (String, String?)>
    expected = <MPUnderockFileStatus, (String, String?)>{
      const MPUnderockFileStatus(MPUnderockFileState.saved): ('saved', null),
      const MPUnderockFileStatus(MPUnderockFileState.sending): (
        'writing',
        null,
      ),
      const MPUnderockFileStatus(MPUnderockFileState.pending): (
        'pending',
        null,
      ),
      const MPUnderockFileStatus(MPUnderockFileState.pending, isAfterCut: true):
          ('refused', 'sans_reponse'),
      const MPUnderockFileStatus(
        MPUnderockFileState.stopped,
        stopReason: MPUnderockStopReason.sessionExpired,
      ): (
        'refused',
        'session_expiree',
      ),
      const MPUnderockFileStatus(
        MPUnderockFileState.stopped,
        stopReason: MPUnderockStopReason.updating,
      ): (
        'refused',
        'mise_a_jour_en_cours',
      ),
      const MPUnderockFileStatus(
        MPUnderockFileState.stopped,
        stopReason: MPUnderockStopReason.noRight,
      ): (
        'stopped',
        'sans_droit',
      ),
      const MPUnderockFileStatus(
        MPUnderockFileState.refused,
        httpStatus: 409,
        code: 'fichier_change',
      ): (
        'stopped',
        'fichier_change',
      ),
      const MPUnderockFileStatus(MPUnderockFileState.refused, httpStatus: 413):
          ('stopped', null),
    };

    expected.forEach((MPUnderockFileStatus status, (String, String?) wire) {
      final MPUnderockSaveState state = MPUnderockSaveState.of(status);

      expect((state.step.name, state.code), wire);
    });
  });

  test(
    'a text goes from pending to saved, and only changes are told',
    () async {
      await start();

      final THTextEditorController text = await aux.openText('a.th');

      expect(aux.saveStates, isEmpty);
      text.setContent('survey a2\nendsurvey\n');
      text.setContent('survey a3\nendsurvey\n');
      expect(aux.stepsOf('a.th'), <String>['pending']);
      await text.save();
      await pumpEventQueue();
      expect(aux.stepsOf('a.th').last, 'saved');
      expect(aux.stepsOf('a.th'), contains('writing'));
      expect(aux.saveStates.keys, <String>['a.th']);
    },
  );

  test('flush saves everything and answers', () async {
    await start();
    aux.host.followProject();
    (await aux.openText('a.th')).setContent('survey a2\nendsurvey\n');
    await aux.editDrawing('plan.th2', mpUnderockTestEditedDrawing);
    expect(await flush(), unsaved(<String>[]));
    expect(server.textOf('a.th'), contains('survey a2'));
    expect(server.textOf('plan.th2'), contains('point 7 7'));
    expect(aux.saveStates.values, everyElement('saved'));
  });

  test('a conflict stays one when the person writes on', () async {
    await start();
    aux.host.followProject();

    final THTextEditorController text = await aux.openText('a.th');

    server.addText('a.th', '# theirs\n');
    text.setContent('survey a2\nendsurvey\n');
    expect(await flush(), unsaved(<String>['a.th']));
    expect(aux.saveStates['a.th'], 'stopped fichier_change');
    text.setContent('survey a3\nendsurvey\n');
    expect(aux.saveStates['a.th'], 'stopped fichier_change');
  });

  test('a text Mapiah can not read is stopped until it changes', () async {
    await start();
    aux.host.followProject();

    final TH2FileEditController drawing = await aux.editDrawing(
      'plan.th2',
      'scrap s1\n  point\nendscrap\n',
    );

    expect(aux.saveStates['plan.th2'], 'pending');
    expect(await flush(), unsaved(<String>['plan.th2']));
    expect(aux.saveStates['plan.th2'], 'stopped texte_invalide');
    TH2TextModeTestAux.edit(drawing, mpUnderockTestEditedDrawing);
    expect(aux.saveStates['plan.th2'], 'pending');
    expect(await flush(), unsaved(<String>[]));
    expect(aux.saveStates['plan.th2'], 'saved');
  });

  test('an expired session is refused, then sent again', () async {
    await start();
    aux.host.followProject();
    server.isSessionOpen = false;
    (await aux.openText('a.th')).setContent('survey a2\nendsurvey\n');
    expect(await flush(), unsaved(<String>['a.th']));
    expect(aux.saveStates['a.th'], 'refused session_expiree');
    expect(port.paramsOf('session/expired'), hasLength(1));

    server.isSessionOpen = true;
    port.notify('session/renewed');
    await pumpEventQueue();
    expect(aux.saveStates['a.th'], 'saved');
  });

  test('a flush tries again after an update of the draft', () async {
    await start();
    aux.host.followProject();
    server.isUpdating = true;
    (await aux.openText('a.th')).setContent('survey a2\nendsurvey\n');
    expect(await flush(), unsaved(<String>['a.th']));
    expect(aux.saveStates['a.th'], 'refused mise_a_jour_en_cours');
    server.isUpdating = false;
    expect(await flush(), unsaved(<String>[]));
    expect(aux.saveStates['a.th'], 'saved');
  });

  test('a flush sends the settings after the session expired', () async {
    const String loupe = 'TH2Edit_ShowLoupe';

    await start();
    aux.host.followProject();
    server.isSessionOpen = false;
    await aux.draft.settingsStore.setBool(
      loupe,
      false,
      const SharedPreferencesOptions(),
    );
    await Future<void>.delayed(mpUnderockSettingsPause * 2);
    expect(server.settings, isEmpty);
    expect(port.paramsOf('session/expired'), hasLength(1));
    server.isSessionOpen = true;
    await flush();
    await pumpEventQueue();
    expect(server.settings, <String, Object>{loupe: false});
  });

  test('a cut is refused, until the next try', () async {
    await start();
    server.writeFaults.add(const MPUnderockCutBefore());
    aux.fileSystem.writeAsStringSync(aux.fileSystem.pathOf('a.th'), '# x\n');
    await pumpEventQueue();
    expect(aux.saveStates['a.th'], 'refused sans_reponse');
    await aux.fileSystem.queue.flush();
    expect(aux.saveStates['a.th'], 'saved');
  });

  test('a deleted or renamed file ends saved', () async {
    await start();

    final String path = aux.fileSystem.pathOf('b.th');

    aux.fileSystem.deleteFileSync(path);
    expect(aux.saveStates['b.th'], 'pending');
    await pumpEventQueue();
    expect(aux.saveStates['b.th'], 'saved');
  });

  test('a text or a drawing the person gives up ends saved', () async {
    await start();

    final THTextEditorController text = await aux.openText('a.th');

    text.setContent('survey a2\nendsurvey\n');
    expect(aux.saveStates['a.th'], 'pending');
    await text.revert();
    expect(aux.saveStates['a.th'], 'saved');

    await aux.editDrawing('plan.th2', mpUnderockTestEditedDrawing);
    expect(aux.saveStates['plan.th2'], 'pending');
    aux.general.removeFileTab(filename: aux.fileSystem.pathOf('plan.th2'));
    aux.general.removeFileController(
      filename: aux.fileSystem.pathOf('plan.th2'),
    );
    expect(aux.saveStates['plan.th2'], 'saved');
    expect(server.textOf('a.th'), isNot(contains('a2')));
  });

  test('a new drawing has no path, but asks before leaving', () async {
    await start();
    aux.host.followProject();

    final TH2FileEditController drawing = aux.general
        .getTH2FileEditControllerForNewFile(
          scrapTHID: 'new',
          scrapOptions: const <THCommandOption>[],
          encoding: mpDefaultEncoding,
        );

    aux.general.addFileTab(drawing.th2File.filename);
    expect(aux.browser.asksBeforeLeaving, isFalse);
    await TH2TextModeTestAux.enter(drawing);
    TH2TextModeTestAux.edit(
      drawing,
      '${drawing.textEditController!.content}# x\n',
    );
    expect(aux.saveStates, isEmpty);
    expect(aux.browser.asksBeforeLeaving, isTrue);
    expect(await flush(), unsaved(<String>[]));
  });

  test('leaving asks while a text is not on the server', () async {
    for (final bool isInFrame in <bool>[true, false]) {
      await start(isInFrame: isInFrame);
      expect(aux.browser.asksBeforeLeaving, isFalse);

      final THTextEditorController text = await aux.openText('a.th');

      text.setContent('survey a2\nendsurvey\n');
      expect(aux.browser.asksBeforeLeaving, isTrue);
      server.gate = Completer<void>();
      await text.save();
      expect(text.isDirty, isFalse);
      expect(aux.browser.asksBeforeLeaving, isTrue);
      server.gate!.complete();
      await pumpEventQueue();
      expect(aux.browser.asksBeforeLeaving, isFalse);

      if (isInFrame) {
        text.setContent('survey a3\nendsurvey\n');
        port.notify('shutdown');
        expect(aux.browser.asksBeforeLeaving, isFalse);
      }
    }
  });

  testWidgets('a flush that takes too long names what waits', (
    WidgetTester tester,
  ) async {
    await tester.runAsync(() async {
      await start();
      (await aux.openText('a.th')).setContent('survey a2\nendsurvey\n');
    });

    /// The project is not read yet: the message waits.
    port.request(1, 'document/flush');
    await tester.pump(const Duration(seconds: 24));
    expect(port.answerTo(1), isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(port.answerTo(1), unsaved(<String>['a.th']));
  });

  test('a shell that does not read the states gets none', () async {
    await start(welcome: mpUnderockWelcome(groups: <String>['open']));
    (await aux.openText('a.th')).setContent('survey a2\nendsurvey\n');
    expect(port.paramsOf('document/saveState'), isEmpty);
  });
}
