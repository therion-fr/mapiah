// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/underock/mp_underock_host.dart';
import 'package:mapiah/src/underock/mp_underock_link.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:mapiah/src/underock/mp_underock_start.dart';

import 'mp_underock_fake_browser.dart';
import 'mp_underock_fake_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MPUnderockFakeServer server;
  late MPUnderockFakeBrowser browser;
  late MPUnderockFakePort port;

  setUp(() {
    server = MPUnderockFakeServer()
      ..addText('thconfig', 'source a.th\n')
      ..addText('a.th', 'survey a\nendsurvey\n')
      ..addText('autre/thconfig', 'source ../a.th\n');
    browser = MPUnderockFakeBrowser();
    port = browser.port;
  });

  /// The address of the page names another root file than the shell does.
  Future<MPUnderockHost> start() => MPUnderockHost.open(
    browser: browser,
    page: Uri.parse(
      'https://exemple.test/mapiah/'
      '?depot=demo/grotte&brouillon=d1&topo=autre/thconfig',
    ),
    clientVersion: Future<String>.value('1.7.0'),
  );

  Future<(MPUnderockHost, MPUnderockStartResult)> startInFrame([
    Map<String, Object?>? welcome,
  ]) async {
    final Future<MPUnderockHost> opening = start();

    await browser.openLink(welcome);

    final MPUnderockHost host = await opening;

    return (host, await host.readDraft(client: server.httpClient));
  }

  test('says hello, then takes the draft from the shell', () async {
    final (MPUnderockHost host, MPUnderockStartResult result) =
        await startInFrame();

    expect(browser.sentToParent, <String>['mapiah/hello']);
    expect(
      port.paramsOf('initialize').single,
      containsPair('client', {'name': 'Mapiah', 'version': '1.7.0'}),
    );
    expect(host.isInFrame, isTrue);
    expect((result as MPUnderockStartReady).rootFile, endsWith('/thconfig'));
    expect(result.rootFile, isNot(contains('autre')));
  });

  test('reads nothing before the link is open', () async {
    final Future<MPUnderockHost> opening = start();

    await pumpEventQueue();
    expect(server.requests, isEmpty);
    await browser.openLink();
    await opening;
  });

  test('takes one port, from the parent window and its origin', () async {
    final Future<MPUnderockHost> opening = start();
    final MPUnderockFakePort forged = MPUnderockFakePort();
    final List<MPUnderockPort> ports = <MPUnderockPort>[forged];

    browser
      ..deliver(origin: 'https://autre.test', ports: ports)
      ..deliver(isFromParent: false, ports: ports)
      ..deliver(text: 'mapiah/port ', ports: ports)
      ..deliver(text: null, ports: ports)
      ..deliver(ports: const <MPUnderockPort>[])
      ..deliver(ports: <MPUnderockPort>[forged, forged]);
    await pumpEventQueue();
    expect(forged.sent, isEmpty);

    await browser.openLink();
    await opening;
    browser.deliver(ports: ports);
    await pumpEventQueue();
    expect(browser.listeners, isEmpty);
    expect(forged.sent, isEmpty);
  });

  test('without a frame, the address of the page names the draft', () async {
    browser = MPUnderockFakeBrowser(isInFrame: false);

    final MPUnderockHost host = await start();
    final MPUnderockStartResult result = await host.readDraft(
      client: server.httpClient,
    );

    expect(browser.sentToParent, isEmpty);
    expect(browser.listeners, isEmpty);
    expect(
      (result as MPUnderockStartReady).rootFile,
      endsWith('autre/thconfig'),
    );
  });

  test('a shell Mapiah does not understand gives a failure', () async {
    for (final Map<String, Object?> welcome in <Map<String, Object?>>[
      mpUnderockWelcome(version: 3),
      mpUnderockWelcome(repository: 'demo'),
      mpUnderockWelcome(topo: '/thconfig'),
    ]) {
      browser = MPUnderockFakeBrowser();

      final (_, MPUnderockStartResult result) = await startInFrame(welcome);

      expect(
        (result as MPUnderockStartFailure).problem,
        MPUnderockStartProblem.noLink,
      );
    }

    expect(server.requests, isEmpty);
  });

  test('a session that expired before the reading starts it again', () async {
    server.isSessionOpen = false;

    final (_, MPUnderockStartResult result) = await startInFrame();

    expect(
      (result as MPUnderockStartFailure).problem,
      MPUnderockStartProblem.sessionExpired,
    );
    expect(port.paramsOf('session/expired'), hasLength(1));
    expect(browser.reloadCount, 0);
    port.notify('session/renewed');
    expect(browser.reloadCount, 1);
  });

  test('a session that expires later is said once, and sends again', () async {
    final (_, MPUnderockStartResult result) = await startInFrame();
    final MPUnderockStartReady ready = result as MPUnderockStartReady;
    final String path = ready.fileSystem.pathOf('a.th');

    server
      ..addText('photo.png', 'x')
      ..isSessionOpen = false;
    ready.fileSystem.writeAsStringSync(path, 'survey b\nendsurvey\n');
    await pumpEventQueue();
    ready.fileSystem.writeAsStringSync(path, 'survey c\nendsurvey\n');
    await pumpEventQueue();
    expect(port.paramsOf('session/expired'), hasLength(1));

    server.isSessionOpen = true;
    port.notify('session/renewed');
    await pumpEventQueue();
    expect(server.textOf('a.th'), 'survey c\nendsurvey\n');
    expect(browser.reloadCount, 0);

    server.isSessionOpen = false;
    ready.fileSystem.writeAsStringSync(path, 'survey d\nendsurvey\n');
    await pumpEventQueue();
    expect(port.paramsOf('session/expired'), hasLength(2));
  });

  test('F6 leaves the frame once the link is open', () async {
    final Future<MPUnderockHost> opening = start();

    expect(browser.pressLeavingKey(isBackward: false), isFalse);
    await browser.openLink();
    await opening;
    expect(browser.pressLeavingKey(isBackward: true), isTrue);
    expect(port.paramsOf('focus/leave'), <Object?>[
      <String, Object?>{'direction': 'backward', 'cause': 'key'},
    ]);
  });

  test('after shutdown, nothing is written', () async {
    final (_, MPUnderockStartResult result) = await startInFrame();
    final MPUnderockStartReady ready = result as MPUnderockStartReady;

    port.notify('shutdown');
    server.requests.clear();
    ready.fileSystem.writeAsBytesSync(
      ready.fileSystem.pathOf('a.th'),
      utf8.encode('# x\n'),
    );
    await pumpEventQueue();
    expect(server.requests, isEmpty);
    expect(port.isClosed, isTrue);
  });
}
