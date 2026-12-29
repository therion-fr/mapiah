// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mapiah/src/underock/mp_underock_address.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';

import 'mp_underock_fake_server.dart';

void main() {
  group('the address', () {
    MPUnderockAddress? parse(String page) =>
        MPUnderockAddress.tryParse(Uri.parse(page));

    test('gives the draft and the root file', () {
      final MPUnderockAddress address = parse(
        'https://exemple.test:8443/mapiah/?depot=demo/ma-grotte'
        '&brouillon=a1b2&topo=r%C3%A9seau%20nord/a%2Bb.thconfig#x',
      )!;

      expect(address.origin.toString(), 'https://exemple.test:8443');
      expect(address.owner, 'demo');
      expect(address.repository, 'ma-grotte');
      expect(address.draft, 'a1b2');
      expect(address.rootFile, 'réseau nord/a+b.thconfig');
    });

    test('is refused when a parameter is missing or not valid', () {
      const String base = 'https://exemple.test/';

      for (final String page in <String>[
        base,
        '$base?depot=demo/x&brouillon=1',
        '$base?depot=demo/x&topo=thconfig',
        '$base?brouillon=1&topo=thconfig',
        '$base?depot=demo&brouillon=1&topo=thconfig',
        '$base?depot=demo/x/y&brouillon=1&topo=thconfig',
        '$base?depot=../x&brouillon=1&topo=thconfig',
        '$base?depot=demo/x&brouillon=..&topo=thconfig',
        '$base?depot=demo/x&brouillon=1%2F2&topo=thconfig',
        '$base?depot=demo/x&brouillon=1&topo=../thconfig',
        '$base?depot=demo/x&brouillon=1&topo=/thconfig',
        '$base?depot=demo/x&brouillon=1&topo=a//thconfig',
        '$base?depot=demo/x&brouillon=1&topo=a%5Cthconfig',
        '$base?depot=demo/x&brouillon=1&topo=a%0Athconfig',
        '$base?depot=demo/x&brouillon=1&topo=%FF',
        '$base?depot=demo/x&brouillon=1&topo=${'a' * 4001}',
        'file:///x?depot=demo/x&brouillon=1&topo=thconfig',
      ]) {
        expect(parse(page), isNull, reason: page);
      }
    });

    test('encodes the paths of the routes', () {
      final MPUnderockAddress address = MPUnderockFakeServer().address;
      const String path = 'réseau nord/a+b#1%20?&=.th';
      final Uri route = address.bytesRoute(path);

      expect(
        route.toString(),
        startsWith(
          'https://exemple.test/api/projets/demo/grotte/brouillons/d1/octets'
          '?chemin=r%C3%A9seau',
        ),
      );
      expect(route.toString(), contains('a%2Bb%231%2520%3F%26%3D.th'));
      expect(route.queryParameters, <String, String>{'chemin': path});
      expect(address.imageRoute('a.png').pathSegments.last, 'image');
      expect(address.filesRoute.hasQuery, isFalse);
    });
  });

  group('the client', () {
    late MPUnderockFakeServer server;

    setUp(() => server = MPUnderockFakeServer());

    T dataOf<T>(MPUnderockResult<T> result) =>
        (result as MPUnderockData<T>).value;

    test('lists the files', () async {
      server.addText('thconfig', 'source é.th\n');
      server.files['fond.xvi'] = MPUnderockFakeFile(
        utf8.encode('set XVIgrids {}'),
        isListedWithFingerprint: false,
        isListedWithBytes: false,
      );

      final List<MPUnderockListedFile> files = dataOf(
        await server.client.listFiles(),
      );

      expect(files.map((MPUnderockListedFile file) => file.path), <String>[
        'fond.xvi',
        'thconfig',
      ]);
      expect(files.first.bytes, isNull);
      expect(files.first.fingerprint, isNull);
      expect(files.first.isEditable, isTrue);
      expect(files.last.bytes, server.files['thconfig']!.bytes);
      expect(files.last.size, 13);
      expect(
        files.last.modified,
        DateTime.parse(MPUnderockFakeServer.modifiedAt),
      );
    });

    test('creates, replaces, reads and deletes a file', () async {
      final Uint8List first = Uint8List.fromList(<int>[0xe9, 13, 10]);
      final Uint8List second = Uint8List.fromList(<int>[0xe8, 13, 10]);
      final String created = dataOf(await server.client.create('a.th', first));
      final String replaced = dataOf(
        await server.client.replace('a.th', second, fingerprint: created),
      );
      final MPUnderockContent content = dataOf(
        await server.client.readBytes('a.th'),
      );

      expect(content.bytes, second);
      expect(content.fingerprint, replaced);
      expect(replaced, isNot(created));
      expect(
        await server.client.delete('a.th', fingerprint: replaced),
        isA<MPUnderockData<void>>(),
      );
      expect(server.files, isEmpty);
    });

    test('gives the code of a refusal, if any', () async {
      final MPUnderockRefusal<MPUnderockContent> missing =
          await server.client.readBytes('a.th')
              as MPUnderockRefusal<MPUnderockContent>;

      expect((missing.status, missing.code), (404, 'introuvable'));
      expect(missing.isTemporary, isFalse);

      server.readFaults.addAll(const <MPUnderockFakeFault>[
        MPUnderockAnswer(502, '<html>Bad gateway</html>'),
        MPUnderockAnswer(429, '[]'),
      ]);

      for (final int status in <int>[502, 429]) {
        final MPUnderockRefusal<MPUnderockContent> refusal =
            await server.client.readBytes('a.th')
                as MPUnderockRefusal<MPUnderockContent>;

        expect((refusal.status, refusal.code), (status, null));
        expect(refusal.isTemporary, isTrue);
      }
    });

    test('takes an answer that is not one of Underock for a cut', () async {
      server.addText('a.th', 'a');
      server.readFaults.addAll(const <MPUnderockFakeFault>[
        MPUnderockCutBefore(),
        MPUnderockAnswer(200, '<html>Log in</html>'),
        MPUnderockAnswer(200, '{"fichiers": [{"chemin": 1}]}'),
        MPUnderockAnswer(
          200,
          '{"fichiers": [{"chemin": "../a", "taille": 1, "modifie_le": 1, '
          '"modifiable": true, "empreinte": null, "octets": null}]}',
        ),
      ]);

      for (int i = 0; i < 4; i++) {
        expect(
          await server.client.listFiles(),
          isA<MPUnderockCut<List<MPUnderockListedFile>>>(),
        );
      }

      server.readFaults.add(const MPUnderockAnswer(200, 'no tag'));
      expect(
        await server.client.readBytes('a.th'),
        isA<MPUnderockCut<MPUnderockContent>>(),
      );

      server.writeFaults.add(const MPUnderockAnswer(200, '{}'));
      expect(
        await server.client.create('b.th', Uint8List(0)),
        isA<MPUnderockCut<String>>(),
      );
    });

    testWidgets('gives up a request without an answer after its delay', (
      WidgetTester tester,
    ) async {
      final MPUnderockClient client = MPUnderockClient(
        address: server.address,
        client: MockClient.streaming((
          http.BaseRequest request,
          http.ByteStream body,
        ) async {
          await (request as http.AbortableRequest).abortTrigger;

          throw http.RequestAbortedException(request.url);
        }),
      );
      MPUnderockResult<MPUnderockContent>? result;

      unawaited(
        client.readBytes('a.th').then((
          MPUnderockResult<MPUnderockContent> value,
        ) {
          result = value;
        }),
      );
      await tester.pump(
        mpUnderockRequestTimeout - const Duration(milliseconds: 1),
      );
      expect(result, isNull);
      await tester.pump(const Duration(milliseconds: 1));
      expect(result, isA<MPUnderockCut<MPUnderockContent>>());
    });
  });
}
