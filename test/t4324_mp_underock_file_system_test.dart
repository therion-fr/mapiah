// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:io'
    show FileSystemException, PathExistsException, PathNotFoundException;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/main.dart';
import 'package:mapiah/src/auxiliary/mp_file_system.dart';
import 'package:mapiah/src/elements/th_project/th2_file_node.dart';
import 'package:mapiah/src/elements/th_project/th_data_file_node.dart';
import 'package:mapiah/src/elements/th_project/th_survey_node.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/mp_file_read_write/th_project_parser.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';
import 'package:path/path.dart' as p;

import 'mp_underock_fake_server.dart';

final Matcher _throwsFileSystemException = throwsA(isA<FileSystemException>());

/// The same tests with the paths of Linux and with those of a page of the
/// web.
void _defineTests({
  required String name,
  required p.Context context,
  required String root,
}) {
  group('$name:', () {
    late MPUnderockFakeServer server;
    late MPUnderockFileSystem fileSystem;

    String inRoot(String path) =>
        root.endsWith('/') ? '$root$path' : '$root/$path';

    setUp(() {
      server = MPUnderockFakeServer();
      fileSystem = MPUnderockFileSystem(
        client: server.client,
        context: context,
      );
    });

    tearDown(() => fileSystem.queue.dispose());

    Future<void> load() async {
      expect(await fileSystem.load(), isNull);
      server.requests.clear();
    }

    void addSketch(String path, String contents) {
      server.files[path] = MPUnderockFakeFile(
        utf8.encode(contents),
        isListedWithFingerprint: false,
        isListedWithBytes: false,
      );
    }

    test('answers from the list without a request', () async {
      server.addText('thconfig', 'source a/b.th\n');
      server.addText('a/b.th', 'survey b\n');
      addSketch('a/fond.xvi', 'sketch');
      await load();

      expect(fileSystem.canAlwaysReadSync, isFalse);
      expect(fileSystem.readAsStringSync(inRoot('a/b.th')), 'survey b\n');
      expect(fileSystem.fileExistsSync(inRoot('a/fond.xvi')), isTrue);
      expect(await fileSystem.fileExists(inRoot('a/x.th')), isFalse);
      expect(fileSystem.directoryExistsSync(inRoot('a')), isTrue);
      expect(await fileSystem.directoryExists(root), isTrue);
      expect(
        fileSystem.typeSync(inRoot('a'), followLinks: false),
        MPFileSystemEntityType.directory,
      );

      final MPFileStat stat = await fileSystem.stat(inRoot('a/fond.xvi'));

      expect(stat.type, MPFileSystemEntityType.file);
      expect(stat.size, 6);
      expect(stat.modified, DateTime.parse(MPUnderockFakeServer.modifiedAt));
      expect(
        fileSystem.statSync(inRoot('a')).type,
        MPFileSystemEntityType.directory,
      );
      expect(
        fileSystem.listDirectorySync(inRoot('a')),
        unorderedEquals(<MPFileSystemEntry>[
          MPFileSystemEntry(
            path: inRoot('a/b.th'),
            type: MPFileSystemEntityType.file,
          ),
          MPFileSystemEntry(
            path: inRoot('a/fond.xvi'),
            type: MPFileSystemEntityType.file,
          ),
        ]),
      );
      expect(server.requests, isEmpty);
    });

    test('takes a path from the root for an absolute one', () async {
      server.addText('a/b.th', 'one');
      await load();
      expect(fileSystem.readAsStringSync('/a/b.th'), 'one');
      expect(fileSystem.readAsStringSync(inRoot('a/x/../b.th')), 'one');
      fileSystem.writeAsStringSync('/a/b.th', 'two');
      expect(await fileSystem.queue.flush(), isEmpty);
      expect(server.textOf('a/b.th'), 'two');
      expect(fileSystem.readAsStringSync(inRoot('a/b.th')), 'two');
    });

    test('keeps the characters of the names', () async {
      const List<String> paths = <String>[
        'réseau nord/salle à manger.th',
        'a#1/50%.th',
        'a?b=c&d+e.th',
        '100%25.th',
        'a:b.th',
        "l'été/x.th2",
      ];

      for (final String path in paths) {
        server.addText(path, 'one');
      }

      await load();

      for (final String path in paths) {
        expect(fileSystem.pathOf(path), inRoot(path));
        expect(fileSystem.serverPathOf(inRoot(path)), path);
        fileSystem.writeAsStringSync(inRoot(path), 'two');
      }

      expect(await fileSystem.queue.flush(), isEmpty);
      expect(server.files.keys, unorderedEquals(paths));

      for (final String path in paths) {
        expect(server.textOf(path), 'two', reason: path);
      }
    });

    test('reads at the start the texts the list leaves out', () async {
      const int fileCount = 3 * mpUnderockMaxParallelRequests;

      for (int i = 0; i < fileCount; i++) {
        server.files['$i.th'] = MPUnderockFakeFile(
          utf8.encode('text $i'),
          isListedWithBytes: false,
        );
      }

      expect(await fileSystem.load(), isNull);
      expect(server.maxRunningRequests, mpUnderockMaxParallelRequests);

      for (int i = 0; i < fileCount; i++) {
        expect(fileSystem.readAsStringSync(inRoot('$i.th')), 'text $i');
      }
    });

    test('starts without a text the server refuses or has lost', () async {
      for (final String path in <String>['a.th', 'b.th', 'c.th']) {
        server.files[path] = MPUnderockFakeFile(
          utf8.encode(path),
          isListedWithBytes: false,
        );
      }

      server.readFaults.addAll(<MPUnderockFakeFault>[
        /// The list itself.
        MPUnderockAnswer(200, jsonEncode(await _listOf(server))),
        MPUnderockAnswer.code(404, 'introuvable'),
        MPUnderockAnswer.code(413, 'trop_gros'),
      ]);

      expect(await fileSystem.load(), isNull);
      expect(fileSystem.fileExistsSync(inRoot('a.th')), isFalse);
      expect(fileSystem.fileExistsSync(inRoot('b.th')), isTrue);
      expect(
        () => fileSystem.readAsStringSync(inRoot('b.th')),
        _throwsFileSystemException,
      );
      expect(fileSystem.readAsStringSync(inRoot('c.th')), 'c.th');
    });

    test('says what stops the start', () async {
      server.files['a.th'] = MPUnderockFakeFile(
        utf8.encode('a'),
        isListedWithBytes: false,
      );
      server.readFaults.add(const MPUnderockCutBefore());
      expect(await fileSystem.load(), isA<MPUnderockCut<void>>());

      server.isSessionOpen = false;
      expect(
        await fileSystem.load(),
        isA<MPUnderockRefusal<void>>().having(
          (MPUnderockRefusal<void> refusal) => refusal.status,
          'status',
          401,
        ),
      );
      server.isSessionOpen = true;
      server.readFaults.addAll(<MPUnderockFakeFault>[
        MPUnderockAnswer(200, jsonEncode(await _listOf(server))),
        const MPUnderockAnswer(503),
      ]);
      expect(await fileSystem.load(), isA<MPUnderockRefusal<void>>());
    });

    test('reads a sketch once, when it is asked for', () async {
      addSketch('fond.xvi', 'sketch');
      await load();
      expect(
        () => fileSystem.readAsBytesSync(inRoot('fond.xvi')),
        _throwsFileSystemException,
      );
      expect(server.requests, isEmpty);

      final List<Uint8List> reads = await Future.wait(<Future<Uint8List>>[
        fileSystem.readAsBytes(inRoot('fond.xvi')),
        fileSystem.readAsBytes('/fond.xvi'),
      ]);

      expect(reads.map(utf8.decode), <String>['sketch', 'sketch']);
      expect(await fileSystem.readAsString(inRoot('fond.xvi')), 'sketch');
      expect(fileSystem.readAsStringSync(inRoot('fond.xvi')), 'sketch');
      expect(server.requests, <String>['GET fond.xvi']);

      fileSystem.writeAsStringSync(inRoot('fond.xvi'), 'new');
      expect(await fileSystem.queue.flush(), isEmpty);
      expect(server.requests, <String>['GET fond.xvi', 'PUT fond.xvi']);
    });

    test('replaces a file with one write, without a temporary file', () async {
      server.addText('a/b.th', 'one');
      await load();

      fileSystem.replaceFileSync(inRoot('a/b.th'), utf8.encode('two'));
      expect(fileSystem.queue.statuses.keys, <String>['a/b.th']);
      expect(fileSystem.listDirectorySync(inRoot('a')), hasLength(1));
      expect(await fileSystem.queue.flush(), isEmpty);
      expect(server.requests, <String>['PUT a/b.th']);
      expect(server.textOf('a/b.th'), 'two');

      server.requests.clear();
      await fileSystem.replaceFile(inRoot('a/b.th'), utf8.encode('three'));
      expect(await fileSystem.queue.flush(), isEmpty);
      expect(server.requests, <String>['PUT a/b.th']);
      expect(server.textOf('a/b.th'), 'three');
      expect(server.files.keys, <String>['a/b.th']);
    });

    test('a sketch written while it is read keeps the new text', () async {
      addSketch('fond.xvi', 'sketch');
      await load();

      final Future<Uint8List> read = fileSystem.readAsBytes(inRoot('fond.xvi'));

      fileSystem.writeAsStringSync(inRoot('fond.xvi'), 'new');
      expect(utf8.decode(await read), 'new');
      expect(await fileSystem.queue.flush(), isEmpty);
      expect(server.textOf('fond.xvi'), 'new');
    });

    test('a read that fails can be tried again', () async {
      addSketch('fond.xvi', 'sketch');
      await load();
      server.readFaults.addAll(<MPUnderockFakeFault>[
        const MPUnderockCutBefore(),
        MPUnderockAnswer.code(415, 'pas_un_texte'),
        MPUnderockAnswer.code(404, 'introuvable'),
      ]);

      await expectLater(
        fileSystem.readAsBytes(inRoot('fond.xvi')),
        _throwsFileSystemException,
      );
      await expectLater(
        fileSystem.readAsBytes(inRoot('fond.xvi')),
        _throwsFileSystemException,
      );
      await expectLater(
        fileSystem.readAsBytes(inRoot('fond.xvi')),
        throwsA(isA<PathNotFoundException>()),
      );
      expect(await fileSystem.readAsString(inRoot('fond.xvi')), 'sketch');
    });

    test('reads an image by its route, and never changes it', () async {
      server.addText('img/plan.PNG', 'image');
      server.addText('a.th', 'a');
      await load();

      final String image = inRoot('img/plan.PNG');

      expect(fileSystem.statSync(image).size, 5);
      expect(
        () => fileSystem.readAsBytesSync(image),
        _throwsFileSystemException,
      );
      expect(utf8.decode(await fileSystem.readAsBytes(image)), 'image');
      expect(utf8.decode(await fileSystem.readAsBytes(image)), 'image');
      expect(server.requests, <String>['GET img/plan.PNG', 'GET img/plan.PNG']);

      server.readFaults.add(const MPUnderockAnswer(404));
      await expectLater(
        fileSystem.readAsBytes(image),
        throwsA(isA<PathNotFoundException>()),
      );
      await expectLater(
        fileSystem.readAsBytes(inRoot('missing.png')),
        throwsA(isA<PathNotFoundException>()),
      );

      for (final void Function() change in <void Function()>[
        () => fileSystem.writeAsBytesSync(image, <int>[1]),
        () => fileSystem.deleteFileSync(image),
        () => fileSystem.createFileSync(inRoot('new.jpg')),
        () => fileSystem.renameFileSync(
          source: image,
          destination: inRoot('b.th'),
        ),
        () => fileSystem.renameFileSync(
          source: inRoot('a.th'),
          destination: inRoot('b.gif'),
        ),
        () => fileSystem.deleteDirectorySync(inRoot('img'), recursive: true),
      ]) {
        expect(change, _throwsFileSystemException);
      }

      expect(fileSystem.fileExistsSync(image), isTrue);
      expect(fileSystem.fileExistsSync(inRoot('a.th')), isTrue);
      expect(fileSystem.fileExistsSync(inRoot('new.jpg')), isFalse);
      expect(fileSystem.queue.statuses, isEmpty);
    });

    test('refuses to change a file the server protects', () async {
      server.files['README.md'] = MPUnderockFakeFile(
        utf8.encode('read me'),
        isEditable: false,
        isListedWithFingerprint: false,
        isListedWithBytes: false,
      );
      await load();
      expect(await fileSystem.readAsString(inRoot('README.md')), 'read me');
      expect(
        () => fileSystem.writeAsStringSync(inRoot('README.md'), 'x'),
        _throwsFileSystemException,
      );
      await expectLater(
        fileSystem.renameFile(
          source: inRoot('README.md'),
          destination: inRoot('a.th'),
        ),
        _throwsFileSystemException,
      );
      expect(fileSystem.readAsStringSync(inRoot('README.md')), 'read me');
    });

    test('creates, writes and deletes', () async {
      server.addText('a.th', 'one');
      await load();

      fileSystem.createDirectorySync(inRoot('new/deep'), recursive: true);
      fileSystem.createFileSync(inRoot('new/deep/b.th'));
      fileSystem.writeAsStringSync(
        inRoot('new/deep/b.th'),
        'é\r\n',
        encoding: latin1,
        flush: true,
      );
      await fileSystem.writeAsString(inRoot('c.th'), 'c');
      await fileSystem.copyFile(
        source: inRoot('c.th'),
        destination: inRoot('d.th'),
      );
      fileSystem.deleteFileSync(inRoot('a.th'));
      expect(fileSystem.fileExistsSync(inRoot('a.th')), isFalse);
      expect(await fileSystem.queue.flush(), isEmpty);
      expect(
        server.files.keys,
        unorderedEquals(<String>['new/deep/b.th', 'c.th', 'd.th']),
      );
      expect(server.files['new/deep/b.th']!.bytes, <int>[0xe9, 13, 10]);

      /// The file created then written is sent once.
      expect(server.requests, hasLength(4));

      fileSystem.deleteDirectorySync(inRoot('new'), recursive: true);
      expect(await fileSystem.queue.flush(), isEmpty);
      expect(server.files.keys, unorderedEquals(<String>['c.th', 'd.th']));
      expect(
        () => fileSystem.deleteDirectorySync(root, recursive: true),
        _throwsFileSystemException,
      );
      expect(fileSystem.fileExistsSync(inRoot('c.th')), isTrue);
    });

    test('fails as the disk does', () async {
      server.addText('a/b.th', 'one');
      await load();
      expect(
        () => fileSystem.createFileSync(inRoot('a/b.th')),
        throwsA(isA<PathExistsException>()),
      );
      expect(
        () => fileSystem.createFileSync(inRoot('a')),
        throwsA(isA<PathExistsException>()),
      );
      expect(
        () => fileSystem.writeAsStringSync(inRoot('x/b.th'), ''),
        throwsA(isA<PathNotFoundException>()),
      );
      expect(
        () => fileSystem.writeAsStringSync(inRoot('a'), ''),
        _throwsFileSystemException,
      );
      expect(
        () => fileSystem.deleteFileSync(inRoot('a')),
        _throwsFileSystemException,
      );
      expect(
        () => fileSystem.deleteFileSync(inRoot('x.th')),
        throwsA(isA<PathNotFoundException>()),
      );
      expect(
        () => fileSystem.renameFileSync(
          source: inRoot('x.th'),
          destination: inRoot('y.th'),
        ),
        throwsA(isA<PathNotFoundException>()),
      );
      expect(
        () => fileSystem.readAsBytesSync(inRoot('x.th')),
        throwsA(isA<PathNotFoundException>()),
      );
      expect(await fileSystem.queue.flush(), isEmpty);
      expect(server.requests, isEmpty);
      expect(fileSystem.queue.statuses, isEmpty);
    });

    test('renames a file, a sketch that is not read included', () async {
      server.addText('a.th', 'one');
      addSketch('fond.xvi', 'sketch');
      await load();
      fileSystem.renameFileSync(
        source: inRoot('a.th'),
        destination: inRoot('b.th'),
      );
      expect(
        () => fileSystem.renameFileSync(
          source: inRoot('fond.xvi'),
          destination: inRoot('plan.xvi'),
        ),
        _throwsFileSystemException,
      );
      await fileSystem.renameFile(
        source: inRoot('fond.xvi'),
        destination: inRoot('plan.xvi'),
      );
      expect(await fileSystem.queue.flush(), isEmpty);
      expect(server.files.keys, unorderedEquals(<String>['b.th', 'plan.xvi']));
      expect(server.textOf('plan.xvi'), 'sketch');
    });

    test('a refused rename gives the source back', () async {
      server.addText('a/a.th', 'one');
      await load();
      server.addText('b.th', 'theirs');
      fileSystem.renameFileSync(
        source: inRoot('a/a.th'),
        destination: inRoot('b.th'),
      );
      fileSystem.deleteDirectorySync(inRoot('a'));
      expect(await fileSystem.queue.flush(), <String>['b.th']);
      expect(fileSystem.readAsStringSync(inRoot('a/a.th')), 'one');
      expect(server.textOf('a/a.th'), 'one');
      expect(server.textOf('b.th'), 'theirs');

      expect(await fileSystem.queue.discardRefused('b.th'), isTrue);
      expect(fileSystem.readAsStringSync(inRoot('b.th')), 'theirs');
    });

    test('a refused text stays readable until it is discarded', () async {
      server.addText('a.th', 'one');
      await load();
      server.addText('a.th', 'theirs');
      fileSystem.writeAsStringSync(inRoot('a.th'), 'mine');
      expect(await fileSystem.queue.flush(), <String>['a.th']);
      expect(
        fileSystem.queue.statuses['a.th']!.state,
        MPUnderockFileState.refused,
      );
      expect(fileSystem.readAsStringSync(inRoot('a.th')), 'mine');
      expect(await fileSystem.queue.discardRefused('a.th'), isTrue);
      expect(fileSystem.readAsStringSync(inRoot('a.th')), 'theirs');
    });
  });
}

/// The JSON of the list of the files of [server].
Future<Object?> _listOf(MPUnderockFakeServer server) async =>
    jsonDecode(await server.httpClient.read(server.address.filesRoute));

void main() {
  _defineTests(
    name: 'POSIX paths',
    context: p.Context(style: p.Style.posix, current: '/work'),
    root: '/',
  );
  _defineTests(
    name: 'web paths',
    context: p.Context(
      style: p.Style.url,
      current: 'https://exemple.test/mapiah/',
    ),
    root: 'https://exemple.test',
  );

  test('a project of the draft opens', () async {
    mpLocator.appLocalizations = AppLocalizationsEn();

    final MPUnderockFakeServer server = MPUnderockFakeServer()
      ..addText('topos/thconfig', 'source "salle à manger.th"\n')
      ..addText(
        'topos/salle à manger.th',
        'survey salle\n  input plan.th2\nendsurvey\n',
      )
      ..addText('topos/plan.th2', 'encoding utf-8\n');

    /// The paths of the platform, as the parser uses them.
    final MPUnderockFileSystem fileSystem = MPUnderockFileSystem(
      client: server.client,
    );

    expect(await fileSystem.load(), isNull);

    final THProjectLoadResult result = THProjectParser.loadProject(
      fileSystem.pathOf(p.join('topos', 'thconfig')),
      defaultSearchFolders: const <String>[],
      fileSystem: fileSystem,
    );
    final THDataFileNode dataNode = result.rootNode.children
        .whereType<THDataFileNode>()
        .single;

    expect(
      dataNode.children
          .whereType<THSurveyNode>()
          .single
          .children
          .whereType<TH2FileNode>()
          .single
          .isLoaded,
      isTrue,
    );
    fileSystem.queue.dispose();
  });
}
