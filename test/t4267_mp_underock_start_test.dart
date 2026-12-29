// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_therion_backend.dart';
import 'package:mapiah/src/underock/mp_underock_address.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:mapiah/src/underock/mp_underock_start.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences_platform_interface/types.dart';

import 'mp_underock_fake_server.dart';

void main() {
  late MPUnderockFakeServer server;

  setUp(() {
    server = MPUnderockFakeServer();
    server.addText('thconfig', 'source a.th\n');
  });

  Future<MPUnderockStartResult> prepare([Uri? page]) => MPUnderockStart.prepare(
    address: MPUnderockAddress.tryParse(page ?? MPUnderockFakeServer.page),
    client: server.httpClient,
    context: p.Context(
      style: p.Style.url,
      current: 'https://exemple.test/mapiah/',
    ),
  );

  test('gives the file system and the root file', () async {
    final MPUnderockStartReady ready = await prepare() as MPUnderockStartReady;

    expect(ready.rootFile, 'https://exemple.test/thconfig');
    expect(ready.fileSystem.readAsStringSync(ready.rootFile!), 'source a.th\n');
    expect(server.requests, <String>['GET fichiers']);
  });

  test('gives what compiles the root file', () async {
    final MPUnderockStartReady ready = await prepare() as MPUnderockStartReady;
    final MPTherionRun run = ready.therionBackend.createRun(
      thConfigFilePath: ready.rootFile!,
      onOutput: (String _) {},
    );

    expect(ready.therionBackend.usesLocalExecutable, isFalse);
    server
      ..outputs['therion.log'] = <int>[1]
      ..isLaunchAnswerChanged = true
      ..compilationChanges = <Map<String, Object?>>[server.endOf('reussie')];
    expect((await run.execute()).success, isTrue);
    expect(server.compilations.single.rootFile, 'thconfig');
  });

  group('the settings of the account:', () {
    const SharedPreferencesOptions options = SharedPreferencesOptions();
    const String loupe = 'TH2Edit_ShowLoupe';

    /// Lets the changes of the settings leave.
    Future<void> waitForChanges(WidgetTester tester) =>
        tester.pump(mpUnderockSettingsPause);

    testWidgets('they are read at the same time as the files', (
      WidgetTester tester,
    ) async {
      server
        ..settings[loupe] = false
        ..gate = Completer<void>();

      final Future<MPUnderockStartResult> starting = prepare();

      await tester.pump();
      expect(server.settingsReadCount, 1);
      server.gate!.complete();

      final MPUnderockStartReady ready = await starting as MPUnderockStartReady;

      expect(ready.settingsStore.isRead, isTrue);
      expect(await ready.settingsStore.getBool(loupe, options), isFalse);
      await ready.settingsStore.setBool(loupe, true, options);
      await waitForChanges(tester);
      expect(server.settings, <String, Object>{loupe: true});
    });

    testWidgets('when they can not be read, the draft opens and nothing is '
        'sent', (WidgetTester tester) async {
      server.settingsFaults.addAll(
        List<MPUnderockFakeFault>.filled(3, const MPUnderockCutBefore()),
      );

      final Future<MPUnderockStartResult> starting = prepare();

      for (final Duration delay in mpUnderockSettingsReadRetryDelays) {
        await tester.pump(delay);
      }

      final MPUnderockStartReady ready = await starting as MPUnderockStartReady;

      expect(ready.rootFile, 'https://exemple.test/thconfig');
      expect(ready.settingsStore.isRead, isFalse);
      await ready.settingsStore.setBool(loupe, false, options);
      await waitForChanges(tester);
      expect(server.settingsChanges, isEmpty);
    });

    testWidgets('a draft that can not be opened does not wait for them', (
      WidgetTester tester,
    ) async {
      server
        ..hasRight = false
        ..settingsGate = Completer<void>();
      expect(await prepare(), isA<MPUnderockStartFailure>());
      server.settingsGate!.complete();
      await tester.pump();
    });

    testWidgets('a compilation sends them after the person logged in again', (
      WidgetTester tester,
    ) async {
      final MPUnderockStartReady ready =
          await prepare() as MPUnderockStartReady;

      server.isSessionOpen = false;
      await ready.settingsStore.setBool(loupe, false, options);
      await waitForChanges(tester);
      expect(server.settings, isEmpty);

      server
        ..isSessionOpen = true
        ..canCompile = false;
      await ready.therionBackend
          .createRun(thConfigFilePath: ready.rootFile!, onOutput: (String _) {})
          .execute();
      await tester.pump();
      expect(server.settings, <String, Object>{loupe: false});
    });
  });

  group('the draft the shell names:', () {
    final Uri page = Uri.parse('https://exemple.test:8443/mapiah/?depot=x/y');

    test('its fields and the server of the page', () {
      final MPUnderockAddress address = MPUnderockAddress.fromProject(
        const <String, Object?>{
          'repository': 'club/exemple',
          'draft': 'abc',
          'topo': 'massif/thconfig',
          'later': 1,
        },
        page: page,
      )!;

      expect(address.rootFile, 'massif/thconfig');
      expect(
        '${address.filesRoute}',
        'https://exemple.test:8443/api/projets/club/exemple/brouillons/abc/'
            'fichiers',
      );
    });

    test('nothing when a field is missing or not valid', () {
      const Map<String, Object?> valid = <String, Object?>{
        'repository': 'club/exemple',
        'draft': 'abc',
        'topo': null,
      };

      expect(MPUnderockAddress.fromProject(valid, page: page), isNotNull);

      for (final Object? project in <Object?>[
        null,
        'club/exemple',
        <String, Object?>{...valid, 'repository': 'club'},
        <String, Object?>{...valid, 'repository': 'club/../x'},
        <String, Object?>{...valid, 'draft': 'a/b'},
        <String, Object?>{...valid, 'draft': 3},
        <String, Object?>{...valid, 'topo': '../thconfig'},
        <String, Object?>{...valid}..remove('topo'),
      ]) {
        expect(MPUnderockAddress.fromProject(project, page: page), isNull);
      }
    });

    test('without a root file, the draft opens without a project', () async {
      final MPUnderockStartReady ready = await MPUnderockStart.prepare(
        address: MPUnderockAddress.fromProject(const <String, Object?>{
          'repository': 'demo/grotte',
          'draft': 'd1',
          'topo': null,
        }, page: page),
        client: server.httpClient,
      ) as MPUnderockStartReady;

      expect(ready.rootFile, isNull);
      expect(server.requests, <String>['GET fichiers']);
    });
  });

  group('says why it fails:', () {
    Future<void> expectFailure(
      MPUnderockStartProblem problem, {
      String? detail,
      Uri? page,
    }) async {
      final MPUnderockStartFailure failure =
          await prepare(page) as MPUnderockStartFailure;

      expect(failure.problem, problem);
      expect(failure.detail, detail);
    }

    test('an address without the draft, or that leaves it', () async {
      for (final String query in <String>[
        'depot=demo/grotte&topo=thconfig',
        'depot=demo/grotte&brouillon=d1&topo=../thconfig',
      ]) {
        await expectFailure(
          MPUnderockStartProblem.wrongAddress,
          page: Uri.parse('https://exemple.test/mapiah/?$query'),
        );
      }

      expect(server.requests, isEmpty);
    });

    test('no root file', () async {
      server.files.clear();
      await expectFailure(
        MPUnderockStartProblem.noRootFile,
        detail: 'thconfig',
      );
    });

    test('401, 403, 404, 503 and a cut', () async {
      server.isSessionOpen = false;
      await expectFailure(MPUnderockStartProblem.sessionExpired, detail: '401');
      server.isSessionOpen = true;

      server.hasRight = false;
      await expectFailure(
        MPUnderockStartProblem.noRight,
        detail: '403 sans_droit',
      );
      server.hasRight = true;

      server.readFaults.add(MPUnderockAnswer.code(404, 'introuvable'));
      await expectFailure(
        MPUnderockStartProblem.noDraft,
        detail: '404 introuvable',
      );

      server.readFaults.add(MPUnderockAnswer.code(503, 'ngkarst_indisponible'));
      await expectFailure(
        MPUnderockStartProblem.serverTrouble,
        detail: '503 ngkarst_indisponible',
      );

      server.readFaults.add(const MPUnderockCutBefore());

      final MPUnderockStartFailure cut =
          await prepare() as MPUnderockStartFailure;

      expect(cut.problem, MPUnderockStartProblem.noAnswer);
      expect(cut.detail, contains('cut before'));
    });
  });

  test('in a frame, the page to load again is the one of Underock', () {
    for (final MPUnderockStartProblem problem
        in MPUnderockStartProblem.values) {
      expect(
        MPUnderockMessages.adviceOf(problem, isInFrame: true),
        isNot(contains('cette page')),
      );
    }
  });

  testWidgets('the failure page fits a small screen with the text at 200%', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    for (final MPUnderockStartProblem problem
        in MPUnderockStartProblem.values) {
      await tester.pumpWidget(
        MPUnderockStartFailurePage(
          failure: MPUnderockStartFailure(problem, detail: '503 essai'),
        ),
      );
      expect(tester.takeException(), isNull);

      final Finder detail = find.textContaining('503 essai');

      await tester.scrollUntilVisible(
        detail,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(detail.hitTestable(), findsOneWidget);
      expect(find.text(MPUnderockMessages.causeOf(problem)), findsOneWidget);
      expect(find.text(MPUnderockMessages.adviceOf(problem)), findsOneWidget);
      expect(tester.widget<Text>(detail).style!.fontSize, greaterThan(16));
    }
  });
}
