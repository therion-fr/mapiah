// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_svg/flutter_svg.dart' as svg;
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/main.dart';
import 'package:mapiah/src/auxiliary/mp_directory_aux.dart';
import 'package:mapiah/src/auxiliary/mp_element_edit_aux.dart';
import 'package:mapiah/src/auxiliary/mp_file_system.dart';
import 'package:mapiah/src/auxiliary/mp_local_file_system.dart';
import 'package:mapiah/src/auxiliary/mp_memory_file_system.dart';
import 'package:mapiah/src/auxiliary/mp_new_project_aux.dart';
import 'package:mapiah/src/auxiliary/mp_new_project_file_aux.dart';
import 'package:mapiah/src/auxiliary/mp_svg_aux.dart';
import 'package:mapiah/src/auxiliary/mp_therion_generated_files_aux.dart';
import 'package:mapiah/src/auxiliary/th_project_unincluded_files_aux.dart';
import 'package:mapiah/src/auxiliary/th_text_completion_disk_cache.dart';
import 'package:mapiah/src/auxiliary/th_text_completion_types.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th_project_controller.dart';
import 'package:mapiah/src/controllers/th_project_new_file_aux.dart';
import 'package:mapiah/src/elements/th_project/th_missing_file_node.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:path/path.dart' as p;

import 'th_test_aux.dart';

/// A PNG image of one pixel.
const String _pngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
    'WjR9awAAAABJRU5ErkJggg==';

const String _svg =
    '<svg xmlns="http://www.w3.org/2000/svg" width="20" height="10">'
    '<rect width="20" height="10"/></svg>';

/// The project helpers read and write through the file system they are
/// given: the same tests run in memory and on the disk.
void _defineTests({
  required String name,
  required (MPFileSystem fileSystem, String root) Function() create,
  required void Function(String root) delete,
}) {
  group('$name:', () {
    late MPFileSystem fileSystem;
    late String root;

    String inRoot(String first, [String? second, String? third]) =>
        p.join(root, first, second, third);

    setUp(() {
      mpLocator.appLocalizations = AppLocalizationsEn();
      mpLocator.mpGeneralController.reset();
      (fileSystem, root) = create();
    });

    tearDown(() {
      mpLocator.mpGeneralController.reset();
      delete(root);
    });

    test('creates a project that opens without errors', () async {
      final String folder = MPNewProjectAux.createFolder(
        root,
        ' cave ',
        fileSystem: fileSystem,
      );

      expect(folder, inRoot('cave'));
      expect(
        MPNewProjectAux.folderState(folder, fileSystem: fileSystem),
        MPNewProjectFolderState.usable,
      );

      final String thconfig = await MPNewProjectAux.createProject(
        folder,
        fileSystem: fileSystem,
      );

      expect(
        fileSystem.readAsBytesSync(thconfig),
        utf8.encode(MPNewProjectAux.thconfigContent('cave')),
      );
      expect(
        fileSystem.readAsBytesSync(inRoot('cave', 'cave.th')),
        utf8.encode(MPNewProjectAux.thContent('cave')),
      );

      final THProjectController controller = THProjectController(
        fileSystem: fileSystem,
      );

      addTearDown(controller.closeProject);
      await controller.openProject(thconfig);

      expect(controller.projectErrors, isEmpty);
      expect(controller.isProjectFile(inRoot('cave', 'cave.th')), isTrue);
    });

    test('refuses a name already taken', () async {
      fileSystem.createDirectorySync(inRoot('cave'));

      expect(
        MPNewProjectAux.nameTaken(root, 'cave', fileSystem: fileSystem),
        isTrue,
      );
      expect(
        () =>
            MPNewProjectAux.createFolder(root, 'cave', fileSystem: fileSystem),
        throwsA(isA<MPNewProjectException>()),
      );

      fileSystem.writeAsStringSync(inRoot('cave', 'cave.th'), 'mine');

      expect(
        MPNewProjectAux.clashingNames(inRoot('cave'), fileSystem: fileSystem),
        <String>['cave.th'],
      );
      await expectLater(
        MPNewProjectAux.createProject(inRoot('cave'), fileSystem: fileSystem),
        throwsA(isA<MPNewProjectException>()),
      );
      expect(fileSystem.readAsStringSync(inRoot('cave', 'cave.th')), 'mine');
    });

    test('a failed project creation removes only what it wrote', () async {
      final String thPath = inRoot('cave', 'cave.th');

      fileSystem.createDirectorySync(inRoot('cave'));

      await expectLater(
        MPNewProjectAux.createProject(
          inRoot('cave'),
          fileSystem: fileSystem,
          beforeWriteForTesting: (String path) {
            if (path == thPath) {
              fileSystem.writeAsStringSync(path, 'mine');
            }
          },
        ),
        throwsA(
          isA<MPNewProjectException>().having(
            (MPNewProjectException error) => error.path,
            'path',
            thPath,
          ),
        ),
      );
      expect(fileSystem.listDirectorySync(inRoot('cave')).single.path, thPath);
      expect(fileSystem.readAsStringSync(thPath), 'mine');
    });

    test('writes a new file in new folders, never over a file', () async {
      final String path = inRoot('data', 'north', 'new.th');

      expect(
        MPNewProjectFileAux.fileProblem(
          path,
          <String>{},
          fileSystem: fileSystem,
        ),
        isNull,
      );
      await MPNewProjectFileAux.writeNewFile(
        path,
        'survey é\nendsurvey\n',
        createFolders: true,
        fileSystem: fileSystem,
      );

      expect(
        fileSystem.readAsBytesSync(path),
        utf8.encode('survey é\nendsurvey\n'),
      );
      expect(
        MPNewProjectFileAux.fileProblem(
          path,
          <String>{},
          fileSystem: fileSystem,
        ),
        MPNewProjectFileProblem.fileExists,
      );
      await expectLater(
        MPNewProjectFileAux.writeNewFile(path, 'other', fileSystem: fileSystem),
        throwsA(isA<MPNewProjectException>()),
      );
      expect(fileSystem.readAsStringSync(path), startsWith('survey'));
    });

    test('a failed new file removes the folders it created', () async {
      final String path = inRoot('data', 'north', 'new.th');

      await expectLater(
        MPNewProjectFileAux.writeNewFile(
          path,
          'content',
          createFolders: true,
          fileSystem: fileSystem,

          /// Something else takes the path meanwhile, as a folder.
          beforeWriteForTesting: (String path) =>
              fileSystem.createDirectorySync(path),
        ),
        throwsA(isA<MPNewProjectException>()),
      );

      /// The folders that hold something are kept.
      expect(fileSystem.directoryExistsSync(path), isTrue);
      fileSystem.deleteDirectorySync(inRoot('data'), recursive: true);

      await expectLater(
        MPNewProjectFileAux.writeNewFile(
          path,
          'content',
          createFolders: true,
          fileSystem: fileSystem,
          beforeWriteForTesting: (String path) =>
              throw FileSystemException('refused', path),
        ),
        throwsA(isA<MPNewProjectException>()),
      );
      expect(fileSystem.listDirectorySync(root), isEmpty);
    });

    test('the project controller creates its new files there', () async {
      final String thconfig = inRoot('thconfig');

      fileSystem.writeAsStringSync(
        thconfig,
        'source main.th\nsource sub/absent.th\n',
      );
      fileSystem.writeAsStringSync(
        inRoot('main.th'),
        'survey main\nendsurvey\n',
      );

      final THProjectController controller = THProjectController(
        fileSystem: fileSystem,
      );

      addTearDown(controller.closeProject);
      await controller.openProject(thconfig);

      final THProjectAddFileResult added = await controller.addFileToProject(
        node: controller.nodeByCanonicalPath(inRoot('main.th'))!,
        anchor: MPIncludeAnchor.inside,
        newFilePath: inRoot('added.th'),
        newFileContent: 'survey added\nendsurvey\n',
      );

      expect(added.status, THProjectAddFileStatus.added);
      expect(
        fileSystem.readAsStringSync(inRoot('added.th')),
        'survey added\nendsurvey\n',
      );

      final THMissingFileNode missing = controller.projectRootNode!.children
          .whereType<THMissingFileNode>()
          .single;
      final THProjectAddFileResult created = await controller.createMissingFile(
        missing,
      );

      expect(created.status, THProjectAddFileStatus.added);
      expect(fileSystem.fileExistsSync(inRoot('sub', 'absent.th')), isTrue);
    });

    test('finds the .th and .th2 files, in an isolate too', () async {
      fileSystem.createDirectorySync(inRoot('sub', '.git'), recursive: true);
      fileSystem.writeAsStringSync(inRoot('main.th'), '');
      fileSystem.writeAsStringSync(inRoot('notes.txt'), '');
      fileSystem.writeAsStringSync(inRoot('sub', 'a.TH2'), '');
      fileSystem.writeAsStringSync(inRoot('sub', '.git', 'b.th'), '');

      final List<String> expected = <String>[
        inRoot('main.th'),
        inRoot('sub', 'a.TH2'),
      ];

      expect(
        THProjectUnincludedFilesAux.scanSync(
          root,
          fileSystem: fileSystem,
        ).paths,
        expected,
      );
      expect(
        (await THProjectUnincludedFilesAux.scan(
          root,
          fileSystem: fileSystem,
        )).paths,
        expected,
      );
    });

    test('reads the images of a drawing', () async {
      fileSystem.writeAsStringSync(inRoot('drawing.th2'), 'encoding utf-8\n');
      fileSystem.writeAsBytesSync(
        inRoot('image.png'),
        base64Decode(_pngBase64),
      );
      fileSystem.writeAsStringSync(inRoot('image.svg'), _svg);

      final TH2FileEditController controller = TH2FileEditControllerBase.create(
        inRoot('drawing.th2'),
        fileSystem: fileSystem,
      );

      addTearDown(controller.dispose);

      final ui.Image found = await MPElementEditAux.getRasterImageFrameInfo(
        controller,
        'image.png',
        fileSystem: fileSystem,
      );

      expect((found.width, found.height), (1, 1));

      final ui.Image notFound = await MPElementEditAux.getRasterImageFrameInfo(
        controller,
        'missing.png',
        fileSystem: fileSystem,
      );

      expect(notFound.width, greaterThan(1));

      final svg.PictureInfo picture = await MPSVGAux.loadPictureInfo(
        th2FileEditController: controller,
        imageFilename: 'image.svg',
        intrinsicSizeInfo: const MPSVGIntrinsicSizeInfo(
          width: 20,
          height: 10,
          sourceViewBox: ui.Rect.fromLTWH(0, 0, 20, 10),
        ),
        fileSystem: fileSystem,
      );

      expect(picture.size, const ui.Size(20, 10));
    });

    test('completes the names of a folder and the scraps of a file', () async {
      fileSystem.createDirectorySync(inRoot('sub'));
      fileSystem.writeAsStringSync(
        inRoot('a.th2'),
        'encoding utf-8\nscrap s1\nendscrap\nscrap s2\nendscrap\n',
      );

      final THTextCompletionDiskCache<List<THTextCompletionPathEntry>> folders =
          THTextCompletionDiskCache.folders(fileSystem: fileSystem);

      folders.value(root);
      await folders.whenLoaded(root);

      final Map<String, bool> isFolderByName = <String, bool>{
        for (final THTextCompletionPathEntry entry in folders.value(root)!)
          entry.name: entry.isFolder,
      };

      expect(isFolderByName, <String, bool>{'sub': true, 'a.th2': false});

      final THTextCompletionDiskCache<List<THTextCompletionPathEntry>> limited =
          THTextCompletionDiskCache.folders(
            fileSystem: fileSystem,
            maximumEntries: 1,
          );

      limited.value(root);
      await limited.whenLoaded(root);
      expect(limited.value(root), hasLength(1));

      final THTextCompletionDiskCache<THTextCompletionTH2Ids> ids =
          THTextCompletionDiskCache.th2Ids(fileSystem: fileSystem);

      ids.value(inRoot('a.th2'));
      await ids.whenLoaded(inRoot('a.th2'));
      expect(ids.value(inRoot('a.th2'))!.scraps, <String>['s1', 's2']);
    });

    test('finds the files a Therion run wrote', () async {
      fileSystem.writeAsStringSync(
        inRoot('thconfig'),
        'export map -output map.pdf\nexport model -output missing.lox\n',
      );
      fileSystem.writeAsStringSync(inRoot('map.pdf'), 'pdf');

      final DateTime now = DateTime.now();

      Future<List<String>> detectSince(DateTime since) =>
          MPTherionGeneratedFilesAux.detect(
            thConfigFilePath: inRoot('thconfig'),
            since: since,
            fileSystem: fileSystem,
          );

      expect(
        await detectSince(now.subtract(const Duration(minutes: 1))),
        <String>[inRoot('map.pdf')],
      );
      expect(await detectSince(now.add(const Duration(minutes: 1))), isEmpty);
    });

    test('gives a file dialog only a folder that exists', () async {
      expect(
        await MPDirectoryAux.pickerInitialDirectory(
          root,
          fileSystem: fileSystem,
        ),
        root,
      );
      expect(
        await MPDirectoryAux.pickerInitialDirectory(
          inRoot('missing'),
          fileSystem: fileSystem,
        ),
        isNull,
      );
    });
  });
}

void main() {
  THTestAux.ensureTestEnvironment();

  _defineTests(
    name: 'In memory',
    create: () {
      final MPMemoryFileSystem fileSystem = MPMemoryFileSystem();
      final String root = p.absolute('t4159_project_only_in_memory');

      fileSystem.createDirectorySync(root, recursive: true);

      return (fileSystem, root);
    },
    delete: (String root) => expect(
      Directory(root).existsSync(),
      isFalse,
      reason: 'A helper wrote to the disk.',
    ),
  );

  _defineTests(
    name: 'On the disk',
    create: () => (
      const MPLocalFileSystem(),
      Directory.systemTemp
          .createTempSync('mapiah_t4159_')
          .resolveSymbolicLinksSync(),
    ),
    delete: (String root) => THTestAux.deleteTempDirectory(Directory(root)),
  );
}
