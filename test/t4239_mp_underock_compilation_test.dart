// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/underock/mp_underock_address.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_compilation.dart';

import 'mp_underock_fake_server.dart';

void main() {
  late MPUnderockFakeServer server;

  setUp(() {
    server = MPUnderockFakeServer()..addText('thconfig', 'source a.th\n');
  });

  T dataOf<T>(MPUnderockResult<T> result) =>
      (result as MPUnderockData<T>).value;

  Future<MPUnderockCompilation> launch() async =>
      dataOf(await server.client.launchCompilation('thconfig'));

  test('the addresses encode the paths', () {
    final MPUnderockAddress address = server.address;
    const String base =
        'https://exemple.test/api/projets/demo/grotte/brouillons/d1/'
        'compilations';

    expect(address.compilationsRoute.toString(), base);
    expect(address.compilationRoute('c1').toString(), '$base/c1');
    expect(
      address.outputRoute('c1', 'réseau nord/plan #1 50%?.pdf').toString(),
      '$base/c1/fichiers/r%C3%A9seau%20nord/plan%20%231%2050%25%3F.pdf',
    );
    expect(
      address.outputRoute('c1', 'réseau nord/a%20b.pdf').pathSegments.last,
      'a%20b.pdf',
    );
  });

  group('the state', () {
    test('of a compilation that waits, runs, then ends', () async {
      server.outputs['out/plan.pdf'] = <int>[1, 2, 3];
      server.outputs['therion.log'] = <int>[1];
      server.compilationChanges = <Map<String, Object?>>[
        <String, Object?>{'rang': 2},
        <String, Object?>{'etat': 'en_cours', 'rang': null},
        server.endOf(
          'echec',
          code: 1,
          diagnostics: <Map<String, Object?>>[
            <String, Object?>{
              'gravite': 'erreur',
              'fichier': 'a.th',
              'ligne': 12,
              'message': 'syntax error',
              'conseil': 'Vérifiez la ligne',
              'nouveau': true,
            },
            <String, Object?>{
              'gravite': 'erreur',
              'fichier': null,
              'ligne': null,
              'message': 'x',
              'conseil': null,
            },
          ],
        ),
      ];

      final MPUnderockCompilation launched = await launch();

      expect(server.compilations.single.rootFile, 'thconfig');
      expect(launched.id, 'c1');
      expect(launched.state, MPUnderockCompilationState.waiting);
      expect(launched.rank, 1);
      expect(launched.state.isOver, isFalse);

      expect(dataOf(await server.client.readCompilation('c1')).rank, 2);

      final MPUnderockCompilation running = dataOf(
        await server.client.readCompilation('c1'),
      );

      expect(running.state, MPUnderockCompilationState.running);
      expect(running.rank, isNull);
      expect(running.state.isOver, isFalse);

      final MPUnderockCompilation ended = dataOf(
        await server.client.readCompilation('c1'),
      );

      expect(ended.state, MPUnderockCompilationState.failed);
      expect(ended.state.isOver, isTrue);
      expect(ended.exitCode, 1);
      expect(ended.reason, isNull);
      expect(ended.logPath, 'therion.log');
      expect(
        ended.outputs.map((MPUnderockOutput output) => output.path),
        <String>['out/plan.pdf', 'therion.log'],
      );
      expect(ended.outputs.first.size, 3);
      expect(ended.diagnostics.first.path, 'a.th');
      expect(ended.diagnostics.first.line, 12);
      expect(ended.diagnostics.first.advice, 'Vérifiez la ligne');
      expect(ended.diagnostics.last.path, isNull);
      expect(ended.diagnostics.last.advice, isNull);
      expect(server.requests, <String>[
        'POST compilations',
        'GET c1',
        'GET c1',
        'GET c1',
      ]);
    });

    test('of a compilation that is over at once, or stopped', () async {
      server
        ..isLaunchAnswerChanged = true
        ..compilationChanges = <Map<String, Object?>>[server.endOf('reussie')];
      expect((await launch()).state, MPUnderockCompilationState.succeeded);

      final MPUnderockCompilation stopped = dataOf(
        await server.client.stopCompilation('c1'),
      );

      expect(stopped.state, MPUnderockCompilationState.stopped);
      expect(stopped.state.isOver, isTrue);
      expect(server.compilations.single.isStopped, isTrue);
    });

    test('is a cut when the answer is not the one of the contract', () async {
      for (final Object? answer in <Object?>[
        'not JSON {',
        <String, Object?>{'id': 'c1', 'etat': 'en_pause'},
        <String, Object?>{'etat': 'en_cours'},
        <String, Object?>{'id': '../c1', 'etat': 'en_cours'},
        <String, Object?>{
          'id': 'c1',
          'etat': 'reussie',
          'fichiers': <Object>[
            <String, Object>{'chemin': '../x', 'taille': 1},
          ],
        },
        <String, Object?>{'id': 'c1', 'etat': 'reussie', 'journal': '/x'},
        <Object>[],
      ]) {
        server.readFaults.add(
          MPUnderockAnswer(
            200,
            (answer is String) ? answer : jsonEncode(answer),
          ),
        );
        expect(
          await server.client.readCompilation('c1'),
          isA<MPUnderockCut<MPUnderockCompilation>>(),
          reason: '$answer',
        );
      }
    });

    test('needs its identifier and its name only', () async {
      server.readFaults.add(
        MPUnderockAnswer(
          200,
          jsonEncode(<String, Object?>{'id': 'c1', 'etat': 'en_cours'}),
        ),
      );

      final MPUnderockCompilation compilation = dataOf(
        await server.client.readCompilation('c1'),
      );

      expect(compilation.outputs, isEmpty);
      expect(compilation.diagnostics, isEmpty);
      expect(compilation.logPath, isNull);
    });
  });

  test('the refusals and the cuts are told apart', () async {
    Future<void> expectRefusal(int status, String? code) async {
      final MPUnderockResult<MPUnderockCompilation> result = await server.client
          .launchCompilation('thconfig');

      expect(
        result,
        isA<MPUnderockRefusal<MPUnderockCompilation>>()
            .having(
              (MPUnderockRefusal<MPUnderockCompilation> r) => r.status,
              'status',
              status,
            )
            .having(
              (MPUnderockRefusal<MPUnderockCompilation> r) => r.code,
              'code',
              code,
            ),
      );
    }

    server.isSessionOpen = false;
    await expectRefusal(401, null);
    server.isSessionOpen = true;
    server.hasRight = false;
    await expectRefusal(403, MPUnderockRefusal.noRightCode);
    server.hasRight = true;
    server.canCompile = false;
    await expectRefusal(404, MPUnderockRefusal.noCompilationCode);
    server.canCompile = true;
    server.writeFaults.add(
      MPUnderockAnswer.code(429, MPUnderockRefusal.tooManyCompilationsCode),
    );
    await expectRefusal(429, MPUnderockRefusal.tooManyCompilationsCode);
    expect(server.compilations, isEmpty);

    server.writeFaults.add(const MPUnderockCutAfter());
    expect(
      await server.client.launchCompilation('thconfig'),
      isA<MPUnderockCut<MPUnderockCompilation>>(),
    );
    expect(server.compilations, hasLength(1));
  });

  test('an output is read whole, or from a byte on', () async {
    server.outputs['out/plan é.txt'] = utf8.encode('0123456789');

    Future<String> read({int start = 0}) async => utf8.decode(
      dataOf<Uint8List>(
        await server.client.readOutput('c1', 'out/plan é.txt', start: start),
      ),
    );

    await launch();
    expect(await read(), '0123456789');
    expect(await read(start: 7), '789');

    server.ignoresRange = true;
    expect(await read(start: 7), '789');
    expect(await read(start: 12), isEmpty);
    expect(server.outputRanges, <String?>[
      null,
      'bytes=7-',
      'bytes=7-',
      'bytes=12-',
    ]);
    expect(
      await server.client.readOutput('c1', 'absent'),
      isA<MPUnderockRefusal<Uint8List>>(),
    );
  });
}
