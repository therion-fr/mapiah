// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_local_file_system.dart';
import 'package:mapiah/src/auxiliary/mp_safe_write_aux.dart';
import 'package:path/path.dart' as p;

import 'th_test_aux.dart';

const String _old = 'encoding utf-8\r\nthe old contents, longer than the new\n';
const List<int> _new = <int>[0, 13, 10, 195, 169, 255];

/// The permissions of a file only its owner reads, in `FileStat.mode`.
const int _ownerOnly = 0x180;
const int _permissionsMask = 0xFFF;

/// ERROR_DISK_FULL on Windows, ENOSPC elsewhere.
final int _diskFullCode = Platform.isWindows ? 112 : 28;

/// Another failure: access denied.
final int _refusedCode = Platform.isWindows ? 5 : 13;

/// How the local file system replaces a file of the user.
void main() {
  late Directory directory;
  late File file;

  /// How many times a temporary file was about to be written.
  late int temporaryWrites;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('mapiah_t4310_');
    file = File(p.join(directory.path, 'grotte é.th2'))
      ..writeAsStringSync(_old);
    temporaryWrites = 0;
  });

  tearDown(() => THTestAux.deleteTempDirectory(directory));

  File temporaryFileOf(File target) => File(
    p.join(
      target.parent.path,
      '${MPLocalFileReplacement.temporaryFilePrefix}${p.basename(target.path)}'
      '${MPLocalFileReplacement.temporaryFileSuffix}',
    ),
  );

  void replace(
    String path, {
    void Function(String temporaryPath)? beforeWrite,
    void Function(String temporaryPath)? beforeRename,
  }) {
    MPLocalFileSystem(
      beforeReplaceWriteForTesting: (String temporaryPath) {
        temporaryWrites++;
        beforeWrite?.call(temporaryPath);
      },
      beforeReplaceRenameForTesting: beforeRename,
    ).replaceFileSync(path, _new);
  }

  List<String> namesIn(Directory folder) => <String>[
    for (final FileSystemEntity entity in folder.listSync(followLinks: false))
      p.basename(entity.path),
  ]..sort();

  void run(String command, List<String> arguments) {
    final ProcessResult result = Process.runSync(command, arguments);

    expect(result.exitCode, 0, reason: '${result.stderr}');
  }

  Matcher throwsNaming(String path, int code) => throwsA(
    isA<FileSystemException>()
        .having((FileSystemException e) => e.path, 'path', path)
        .having(
          (FileSystemException e) => e.osError?.errorCode,
          'errorCode',
          code,
        ),
  );

  FileSystemException failure(String path, int code) =>
      FileSystemException('forced', path, OSError('forced', code));

  test('the file is whole at every moment', () {
    replace(
      file.path,
      beforeWrite: (String temporaryPath) {
        expect(temporaryPath, endsWith('.~grotte é.th2.mapiah.tmp'));
        expect(p.dirname(temporaryPath), endsWith(p.basename(directory.path)));
        expect(File(temporaryPath).lengthSync(), 0);
        expect(file.readAsStringSync(), _old);
      },
      beforeRename: (String temporaryPath) {
        expect(File(temporaryPath).readAsBytesSync(), _new);
        expect(file.readAsStringSync(), _old);
      },
    );

    expect(temporaryWrites, 1);
    expect(file.readAsBytesSync(), _new);
    expect(namesIn(directory), <String>['grotte é.th2']);
  });

  test('the asynchronous version does the same', () async {
    final List<String> temporaryPaths = <String>[];
    final MPLocalFileSystem fileSystem = MPLocalFileSystem(
      beforeReplaceRenameForTesting: temporaryPaths.add,
    );

    await Future.wait(<Future<void>>[
      fileSystem.replaceFile(file.path, utf8.encode('first')),
      fileSystem.replaceFile(file.path, _new),
    ]);

    expect(temporaryPaths, hasLength(2));
    expect(file.readAsBytesSync(), _new);
    expect(namesIn(directory), <String>['grotte é.th2']);
  });

  test('an empty content is written too', () {
    const MPLocalFileSystem().replaceFileSync(file.path, <int>[]);

    expect(file.readAsBytesSync(), isEmpty);
    expect(namesIn(directory), <String>['grotte é.th2']);
  });

  test('a missing file is created directly', () {
    final File missing = File(p.join(directory.path, 'new.th'));

    replace(missing.path);

    expect(temporaryWrites, 0);
    expect(missing.readAsBytesSync(), _new);
  });

  test('a file in a missing folder gives the error of a direct write', () {
    final String path = p.join(directory.path, 'missing', 'a.th');

    expect(
      () => replace(path),
      throwsA(
        isA<PathNotFoundException>().having(
          (PathNotFoundException e) => e.path,
          'path',
          path,
        ),
      ),
    );
  });

  group('a full disk', () {
    test('while writing leaves the old contents, without a direct write', () {
      expect(
        () => replace(
          file.path,
          beforeWrite: (String temporaryPath) =>
              throw failure(temporaryPath, _diskFullCode),
        ),
        throwsNaming(file.path, _diskFullCode),
      );
      expect(file.readAsStringSync(), _old);
      expect(namesIn(directory), <String>['grotte é.th2']);
    });

    test('while renaming leaves the old contents, without a direct write', () {
      expect(
        () => replace(
          file.path,
          beforeRename: (String temporaryPath) =>
              throw failure(temporaryPath, _diskFullCode),
        ),
        throwsNaming(file.path, _diskFullCode),
      );
      expect(file.readAsStringSync(), _old);
      expect(namesIn(directory), <String>['grotte é.th2']);
    });
  });

  test('any other failed write leaves the old contents too', () {
    expect(
      () => replace(
        file.path,
        beforeWrite: (String temporaryPath) =>
            throw failure(temporaryPath, _refusedCode),
      ),
      throwsNaming(file.path, _refusedCode),
    );
    expect(file.readAsStringSync(), _old);
    expect(namesIn(directory), <String>['grotte é.th2']);
  });

  test('a refused rename writes in the file itself', () {
    replace(
      file.path,
      beforeRename: (String temporaryPath) =>
          throw failure(temporaryPath, _refusedCode),
    );

    expect(file.readAsBytesSync(), _new);
    expect(namesIn(directory), <String>['grotte é.th2']);
  });

  test('a refused rename of a file that changed writes nothing', () {
    expect(
      () => replace(
        file.path,
        beforeRename: (String temporaryPath) {
          file.writeAsStringSync('from another program');

          throw failure(temporaryPath, _refusedCode);
        },
      ),
      throwsNaming(file.path, _refusedCode),
    );
    expect(file.readAsStringSync(), 'from another program');

    /// Perhaps the only whole copy of the new contents.
    expect(temporaryFileOf(file).readAsBytesSync(), _new);
  });

  test('the next save deletes what an interruption left', () {
    temporaryFileOf(file).writeAsStringSync('left by an interruption');
    replace(file.path);

    expect(temporaryWrites, 1);
    expect(file.readAsBytesSync(), _new);
    expect(namesIn(directory), <String>['grotte é.th2']);
  });

  test('a temporary name that is not free writes in the file itself', () {
    final Directory taken = Directory(temporaryFileOf(file).path)..createSync();

    File(p.join(taken.path, 'kept')).writeAsStringSync('kept');
    replace(file.path);

    expect(temporaryWrites, 0);
    expect(file.readAsBytesSync(), _new);
    expect(namesIn(taken), <String>['kept']);
  });

  group('on Linux and macOS,', skip: Platform.isWindows, () {
    test('a link stays, and what it points to is replaced', () {
      final Directory folder = Directory(p.join(directory.path, 'links'))
        ..createSync();
      final Link link = Link(p.join(folder.path, 'link.th2'))
        ..createSync(p.join('..', p.basename(file.path)));

      replace(link.path);

      expect(temporaryWrites, 1);
      expect(link.targetSync(), p.join('..', p.basename(file.path)));
      expect(file.readAsBytesSync(), _new);
      expect(namesIn(folder), <String>['link.th2']);
      expect(namesIn(directory), <String>['grotte é.th2', 'links']);
    });

    test('a broken link stays, and its file is created directly', () {
      final File missing = File(p.join(directory.path, 'missing.th2'));
      final Link link = Link(p.join(directory.path, 'link.th2'))
        ..createSync(missing.path);

      replace(link.path);

      expect(temporaryWrites, 0);
      expect(link.targetSync(), missing.path);
      expect(missing.readAsBytesSync(), _new);
    });

    test('a file with another hard link keeps it', () {
      final File other = File(p.join(directory.path, 'other.th2'));

      run('ln', <String>[file.path, other.path]);
      replace(file.path);

      expect(temporaryWrites, 0);
      expect(file.readAsBytesSync(), _new);
      expect(other.readAsBytesSync(), _new);
      expect(namesIn(directory), <String>['grotte é.th2', 'other.th2']);
    });

    test('the permissions stay, and protect the temporary file', () {
      run('chmod', <String>['600', file.path]);
      replace(
        file.path,
        beforeWrite: (String temporaryPath) => expect(
          File(temporaryPath).statSync().mode & _permissionsMask,
          _ownerOnly,
        ),
      );

      expect(temporaryWrites, 1);
      expect(file.statSync().mode & _permissionsMask, _ownerOnly);
      expect(file.readAsBytesSync(), _new);
    });

    test('a read-only file gives the error of a direct write', () {
      run('chmod', <String>['444', file.path]);

      expect(
        () => replace(file.path),
        throwsA(
          isA<PathAccessException>().having(
            (PathAccessException e) => e.path,
            'path',
            file.path,
          ),
        ),
      );
      expect(temporaryWrites, 0);
      expect(file.readAsStringSync(), _old);
      expect(namesIn(directory), <String>['grotte é.th2']);
    });

    test('a file in a read-only folder is written directly', () {
      run('chmod', <String>['555', directory.path]);
      addTearDown(() => run('chmod', <String>['755', directory.path]));
      replace(file.path);

      expect(temporaryWrites, 0);
      expect(file.readAsBytesSync(), _new);
      expect(namesIn(directory), <String>['grotte é.th2']);

      /// Before the folder is deleted.
      run('chmod', <String>['755', directory.path]);
    });

    test('a file whose temporary name is too long is written directly', () {
      final File long = File(p.join(directory.path, '${'a' * 250}.th2'))
        ..writeAsStringSync(_old);

      replace(long.path);

      expect(temporaryWrites, 0);
      expect(long.readAsBytesSync(), _new);
    });
  });
}
