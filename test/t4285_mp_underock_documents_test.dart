// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/elements/command_options/th_command_option.dart';
import 'package:mapiah/src/underock/mp_underock_host.dart';

import 'mp_underock_fake_browser.dart';
import 'mp_underock_fake_server.dart';
import 'mp_underock_host_test_aux.dart';
import 'th_test_aux.dart';

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  late MPUnderockHostTestAux aux;
  late MPUnderockFakePort port;
  int lastId = 100;

  Future<void> start({
    Map<String, Object?>? welcome,
    bool opensProject = true,
  }) async {
    aux = MPUnderockHostTestAux();
    port = aux.port;
    await aux.start(welcome: welcome, opensProject: opensProject);
    addTearDown(aux.dispose);
  }

  Future<Object?> open(Object? file, {Object? focus}) async {
    final int id = lastId++;

    port.request(id, 'document/open', <String, Object?>{
      'file': file,
      'focus': ?focus,
    });
    await pumpEventQueue();

    return port.answerTo(id);
  }

  List<Object?> shown() => <Object?>[
    for (final Object? params in port.paramsOf('document/shown'))
      (params! as Map<String, Object?>)['file'],
  ];

  Map<String, Object?> refusal(String error) => <String, Object?>{
    'ok': false,
    'error': error,
  };

  const Map<String, Object?> opened = <String, Object?>{'ok': true};

  test('waits for the project, and tells first what is on top', () async {
    await start(opensProject: false);
    aux.host.followProject();
    await pumpEventQueue();
    expect(shown(), isEmpty);
    expect(await open('a.th'), isNull);
    await aux.openProject();
    await pumpEventQueue();
    expect(shown(), <String?>[null, 'a.th']);
    expect(aux.general.mainWindow.openFileOrder, <String>[
      aux.fileSystem.pathOf('a.th'),
    ]);
  });

  test('opens a root file, a text and a drawing', () async {
    await start();
    aux.host.followProject();

    for (final String file in <String>['thconfig', 'a.th', 'plan.th2']) {
      expect(await open(file), opened, reason: file);
      expect(shown().last, file);
    }

    expect(await open('a.th'), opened);
    expect(shown(), <String?>[null, 'thconfig', 'a.th', 'plan.th2', 'a.th']);
    expect(aux.general.mainWindow.openFileOrder, hasLength(3));
  });

  test('opens a file outside the project too', () async {
    await start();
    aux.host.followProject();
    expect(await open('loose.th'), opened);
    expect(shown().last, 'loose.th');
  });

  test('says why a file does not open, and changes nothing', () async {
    await start();
    aux.host.followProject();
    expect(await open('absent.th'), refusal('not_found'));
    expect(await open('notes.txt'), refusal('unsupported'));
    expect(await open('croquis.xvi'), refusal('unsupported'));
    expect(shown(), <String?>[null]);
    expect(aux.general.mainWindow.openFileOrder, isEmpty);
  });

  test('a path or a focus that is not valid is an error', () async {
    await start();
    aux.host.followProject();

    for (final Object? file in <Object?>[null, 3, '', '../a.th', '/a.th']) {
      expect(await open(file), containsPair('code', -32602), reason: '$file');
    }

    expect(await open('a.th', focus: 'yes'), containsPair('code', -32602));
    expect(shown(), <String?>[null]);
  });

  test('takes the focus of the browser only on demand', () async {
    await start();
    aux.host.followProject();
    await open('a.th');
    await open('plan.th2', focus: false);
    expect(aux.browser.hasFocus, isFalse);
    await open('absent.th', focus: true);
    expect(aux.browser.hasFocus, isFalse);
    await open('a.th', focus: true);
    expect(aux.browser.hasFocus, isTrue);
  });

  test('a closed tab and a new drawing have no path to show', () async {
    await start();
    aux.host.followProject();
    await open('a.th');
    aux.general.removeFileTab(filename: aux.fileSystem.pathOf('a.th'));
    expect(shown(), <String?>[null, 'a.th', null]);
    aux.general.addFileTab(
      aux.general
          .getTH2FileEditControllerForNewFile(
            scrapTHID: 'new',
            scrapOptions: const <THCommandOption>[],
            encoding: mpDefaultEncoding,
          )
          .th2File
          .filename,
    );
    expect(shown(), <String?>[null, 'a.th', null]);
  });

  test('a draft without a root file has nothing to wait for', () async {
    await start(welcome: mpUnderockWelcome(topo: null), opensProject: false);
    aux.host.followProject();
    expect(await open('a.th'), opened);
    expect(shown(), <String?>[null, 'a.th']);
  });

  test('without a draft, nothing waits', () async {
    final MPUnderockHostTestAux unread = MPUnderockHostTestAux();

    unread.server.isSessionOpen = false;

    final Future<MPUnderockHost> opening = MPUnderockHost.open(
      browser: unread.browser,
      page: MPUnderockFakeServer.page,
      clientVersion: Future<String>.value(''),
    );

    await unread.browser.openLink();
    await (await opening).readDraft(client: unread.server.httpClient);
    port = unread.port;
    expect(await open('a.th'), refusal('unreadable'));
    port.request(1000, 'document/flush');
    await pumpEventQueue();
    expect(port.answerTo(1000), <String, Object?>{'unsaved': <String>[]});
    expect(shown(), isEmpty);
  });

  test('the size of the text follows the shell, within bounds', () async {
    await start(
      welcome: mpUnderockWelcome(textScale: 1.5),
      opensProject: false,
    );
    expect(aux.browser.textScales, <double>[1.5]);

    for (final Object? scale in <Object?>[2, 0.1, 40, 'big', null]) {
      port.notify('appearance/changed', <String, Object?>{'textScale': scale});
    }

    expect(aux.browser.textScales, <double>[1.5, 2, 0.5, 4]);
  });

  test('says which compilation Mapiah launched', () async {
    await start(welcome: mpUnderockWelcome(groups: <String>['compilation']));
    aux.server
      ..isLaunchAnswerChanged = true
      ..compilationChanges.add(aux.server.endOf('reussie'));
    await aux.draft.therionBackend
        .createRun(thConfigFilePath: aux.draft.rootFile!, onOutput: (_) {})
        .execute();
    expect(port.paramsOf('compilation/started'), <Object?>[
      <String, Object?>{'id': aux.server.compilations.single.id},
    ]);
  });
}
