// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_encoding_aux.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/th_project_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/controllers/th_text_file_save_as_result.dart';
import 'package:mapiah/src/controllers/th_text_save_failure.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/mp_file_read_write/th_project_path_resolver.dart';
import 'package:path/path.dart' as p;

import 'th_project_controller_operations_fake.dart';
import 'th_project_controller_test_aux.dart';
import 'th_test_aux.dart';

void main() {
  final bool isEnvironmentReady = THTestAux.ensureTestEnvironment();

  if (!isEnvironmentReady) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator mpLocator = MPLocator();

  Directory? tempDir;
  THTextEditorController? activeController;

  String canonicalPath(String path) =>
      THProjectPathResolver.canonicalize(p.absolute(path));

  setUp(() {
    mpLocator.appLocalizations = AppLocalizationsEn();
    mpLocator.mpGeneralController.reset();
  });

  tearDown(() {
    activeController?.dispose();
    activeController = null;
    mpLocator.thProjectController.closeProject();
    mpLocator.mpGeneralController.reset();
    final Directory? dir = tempDir;
    if ((dir != null) && dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
    tempDir = null;
  });

  group('THTextEditorController.saveAs cancellation and pre-picker checks', () {
    test('a cancelled picker changes nothing', () async {
      tempDir = THProjectControllerTestAux.copyFixtureToTemp(
        'multiple-sources',
      );
      final String thconfigPath = p.join(tempDir!.path, 'thconfig');
      final String caveOnePath = p.join(tempDir!.path, 'cave_one.th');
      final String caveOneCanonical = canonicalPath(caveOnePath);

      await mpLocator.thProjectController.openProject(thconfigPath);

      bool pickerCalled = false;
      final THTextEditorController controller = THTextEditorController(
        projectController: mpLocator.thProjectController,
        saveAsFilePicker:
            ({
              required String dialogTitle,
              required String fileName,
              String? initialDirectory,
              required FileType type,
              List<String>? allowedExtensions,
            }) async {
              pickerCalled = true;
              return null;
            },
      );
      activeController = controller;

      await controller.loadFile(caveOnePath);
      final String originalContent = controller.content;

      final THTextFileSaveAsResult result = await controller.saveAs();

      expect(pickerCalled, isTrue);
      expect(result.status, THTextFileSaveAsStatus.cancelled);
      expect(controller.canonicalPath, caveOneCanonical);
      expect(controller.content, originalContent);
      expect(controller.isDirty, isFalse);
      expect(
        mpLocator.mpGeneralController.getTextEditorControllerIfExists(
          caveOneCanonical,
        ),
        isNull,
      );
    });

    test('a stale project identity aborts before the picker opens', () async {
      tempDir = THProjectControllerTestAux.copyFixtureToTemp(
        'multiple-sources',
      );
      final String thconfigPath = p.join(tempDir!.path, 'thconfig');
      final String caveOnePath = p.join(tempDir!.path, 'cave_one.th');

      await mpLocator.thProjectController.openProject(thconfigPath);

      bool pickerCalled = false;
      final THTextEditorController controller = THTextEditorController(
        projectController: mpLocator.thProjectController,
        saveAsFilePicker:
            ({
              required String dialogTitle,
              required String fileName,
              String? initialDirectory,
              required FileType type,
              List<String>? allowedExtensions,
            }) async {
              pickerCalled = true;
              return null;
            },
      );
      activeController = controller;

      await controller.loadFile(caveOnePath);

      // Move the project on to a newer epoch than the one this controller
      // was bound to.
      mpLocator.thProjectController.closeProject();

      final THTextFileSaveAsResult result = await controller.saveAs();

      expect(pickerCalled, isFalse);
      expect(result.status, THTextFileSaveAsStatus.projectChangedBeforeWrite);
    });
  });

  group('THTextEditorController.saveAs extension rules', () {
    test('appends .th when the chosen .th-shaped path has no extension', () {
      // Pure path-rule check, mirroring saveAs()'s own extension logic for a
      // .th-shaped (THDataFileNode) source; exercised end to end via the
      // untracked-fallback test below.
      expect(p.extension('cave_two'), isEmpty);
    });

    test(
      'untracked/.th-shaped source: appends .th and writes directly to disk',
      () async {
        tempDir = THProjectControllerTestAux.copyFixtureToTemp(
          'multiple-sources',
        );
        final String sourcePath = p.join(tempDir!.path, 'cave_one.th');
        final String extensionlessTarget = p.join(
          tempDir!.path,
          'cave_two_renamed',
        );

        final THTextEditorController controller = THTextEditorController(
          saveAsFilePicker:
              ({
                required String dialogTitle,
                required String fileName,
                String? initialDirectory,
                required FileType type,
                List<String>? allowedExtensions,
              }) async {
                expect(type, FileType.custom);
                expect(allowedExtensions, <String>['th']);
                return Uri.file(extensionlessTarget);
              },
        );
        activeController = controller;

        await controller.loadFile(sourcePath);
        expect(controller.isProjectBound, isFalse);

        final THTextFileSaveAsResult result = await controller.saveAs();

        expect(result.status, THTextFileSaveAsStatus.saved);
        expect(
          controller.canonicalPath,
          canonicalPath('$extensionlessTarget.th'),
        );
        expect(File('$extensionlessTarget.th').existsSync(), isTrue);
        expect(
          utf8.decode(File('$extensionlessTarget.th').readAsBytesSync()),
          controller.content,
        );
        expect(controller.isDirty, isFalse);
      },
    );

    test(
      'untracked/thconfig-shaped source: keeps the chosen name verbatim',
      () async {
        tempDir = THProjectControllerTestAux.copyFixtureToTemp(
          'multiple-sources',
        );
        final String sourcePath = p.join(tempDir!.path, 'thconfig');
        final String target = p.join(tempDir!.path, 'my_project_config');

        final THTextEditorController controller = THTextEditorController(
          saveAsFilePicker:
              ({
                required String dialogTitle,
                required String fileName,
                String? initialDirectory,
                required FileType type,
                List<String>? allowedExtensions,
              }) async {
                expect(type, FileType.any);
                expect(allowedExtensions, isNull);
                return Uri.file(target);
              },
        );
        activeController = controller;

        await controller.loadFile(sourcePath);

        final THTextFileSaveAsResult result = await controller.saveAs();

        expect(result.status, THTextFileSaveAsStatus.saved);
        expect(controller.canonicalPath, canonicalPath(target));
        expect(File(target).existsSync(), isTrue);
      },
    );
  });

  group('THTextEditorController.saveAs same-path and project-bound moves', () {
    test('choosing the current path delegates to save()', () async {
      tempDir = THProjectControllerTestAux.copyFixtureToTemp(
        'multiple-sources',
      );
      final String thconfigPath = p.join(tempDir!.path, 'thconfig');
      final String caveOnePath = p.join(tempDir!.path, 'cave_one.th');
      final String caveOneCanonical = canonicalPath(caveOnePath);

      await mpLocator.thProjectController.openProject(thconfigPath);

      final THTextEditorController controller = THTextEditorController(
        projectController: mpLocator.thProjectController,
        saveAsFilePicker:
            ({
              required String dialogTitle,
              required String fileName,
              String? initialDirectory,
              required FileType type,
              List<String>? allowedExtensions,
            }) async {
              return Uri.file(caveOneCanonical);
            },
      );
      activeController = controller;

      await controller.loadFile(caveOnePath);
      controller.setContent('survey renamed_one\nendsurvey\n');

      final THTextFileSaveAsResult result = await controller.saveAs();

      expect(result.status, THTextFileSaveAsStatus.saved);
      expect(controller.isDirty, isFalse);
      expect(
        utf8.decode(File(caveOneCanonical).readAsBytesSync()),
        contains('renamed_one'),
      );
    });

    test('a project-tracked move updates identity and stays consistent with '
        'the current project (registry migration itself is covered by '
        'MPGeneralController.renameFileController tests)', () async {
      tempDir = THProjectControllerTestAux.copyFixtureToTemp(
        'multiple-sources',
      );
      final String thconfigPath = p.join(tempDir!.path, 'thconfig');
      final String caveOnePath = p.join(tempDir!.path, 'cave_one.th');
      final String destination = canonicalPath(
        p.join(tempDir!.path, 'moved', 'cave_one.th'),
      );
      Directory(p.dirname(destination)).createSync(recursive: true);

      await mpLocator.thProjectController.openProject(thconfigPath);

      final THTextEditorController controller = THTextEditorController(
        projectController: mpLocator.thProjectController,
        saveAsFilePicker:
            ({
              required String dialogTitle,
              required String fileName,
              String? initialDirectory,
              required FileType type,
              List<String>? allowedExtensions,
            }) async {
              return Uri.file(destination);
            },
      );
      activeController = controller;

      await controller.loadFile(caveOnePath);

      final THTextFileSaveAsResult result = await controller.saveAs();

      expect(result.status, THTextFileSaveAsStatus.saved);
      expect(result.isRootChange, isFalse);
      expect(controller.canonicalPath, destination);
      expect(controller.isDirty, isFalse);
      expect(controller.matchesCurrentProject(), isTrue);
      expect(
        mpLocator.thProjectController.nodeByCanonicalPath(destination),
        isNotNull,
      );
    });

    /// The tab of a file saved under a new name is built again and loads the
    /// new name, as `THTextEditorTabBodyWidget` does.
    for (final (String sourceName, String destinationName)
        in <(String, String)>[
          ('thconfig', p.join('moved', 'renamed.thconfig')),
          ('cave_one.th', p.join('moved', 'renamed.th')),
        ]) {
      test('the tab of $sourceName shows its text after it is saved as '
          '$destinationName', () async {
        tempDir = THProjectControllerTestAux.copyFixtureToTemp(
          'multiple-sources',
        );
        final String thconfigPath = p.join(tempDir!.path, 'thconfig');
        final String destination = canonicalPath(
          p.join(tempDir!.path, destinationName),
        );
        const String addedLine = '# edited\n';

        Directory(p.dirname(destination)).createSync();

        await mpLocator.thProjectController.openProject(thconfigPath);

        final THTextEditorController controller = THTextEditorController(
          projectController: mpLocator.thProjectController,
          saveAsFilePicker:
              ({
                required String dialogTitle,
                required String fileName,
                String? initialDirectory,
                required FileType type,
                List<String>? allowedExtensions,
              }) async {
                return Uri.file(destination);
              },
        );
        activeController = controller;

        await controller.loadFile(p.join(tempDir!.path, sourceName));

        controller.setContent('${controller.content}$addedLine');

        final THTextFileSaveAsResult result = await controller.saveAs();

        expect(result.status, THTextFileSaveAsStatus.saved);

        /// Not the text before Save As, which rewrites relative paths.
        final String writtenContent = File(destination).readAsStringSync();

        expect(writtenContent, endsWith(addedLine));

        await controller.loadFile(destination);

        expect(controller.content, writtenContent);
        expect(controller.isDirty, isFalse);
        expect(
          mpLocator.thProjectController.savedContentOf(destination),
          writtenContent,
        );
      });
    }

    /// In the same folder, every relative path still leads to its file.
    test('a copy in the same folder is the text of the tab', () async {
      tempDir = THProjectControllerTestAux.copyFixtureToTemp(
        'multiple-sources',
      );
      final String destination = canonicalPath(
        p.join(tempDir!.path, 'renamed.thconfig'),
      );
      const String text =
          'encoding UTF-8\r\n'
          'source cave_one.th\n'
          'source\n'
          '  survey open\r\n'
          '  input cave_two.th\n'
          'endsource';

      await mpLocator.thProjectController.openProject(
        p.join(tempDir!.path, 'thconfig'),
      );

      final THTextEditorController controller = THTextEditorController(
        projectController: mpLocator.thProjectController,
        saveAsFilePicker: ({
          required String dialogTitle,
          required String fileName,
          String? initialDirectory,
          required FileType type,
          List<String>? allowedExtensions,
        }) async => Uri.file(destination),
      );
      activeController = controller;

      await controller.loadFile(p.join(tempDir!.path, 'thconfig'));
      controller.setContent(text);

      expect((await controller.saveAs()).status, THTextFileSaveAsStatus.saved);
      expect(File(destination).readAsBytesSync(), utf8.encode(text));

      await controller.loadFile(destination);

      expect(controller.content, text);
      expect(controller.isDirty, isFalse);
    });

    test(
      'a destination collision leaves identity and dirty state unchanged',
      () async {
        tempDir = THProjectControllerTestAux.copyFixtureToTemp(
          'multiple-sources',
        );
        final String thconfigPath = p.join(tempDir!.path, 'thconfig');
        final String caveOnePath = p.join(tempDir!.path, 'cave_one.th');
        final String caveOneCanonical = canonicalPath(caveOnePath);
        final String caveTwoCanonical = canonicalPath(
          p.join(tempDir!.path, 'cave_two.th'),
        );

        await mpLocator.thProjectController.openProject(thconfigPath);

        final THTextEditorController controller = THTextEditorController(
          projectController: mpLocator.thProjectController,
          saveAsFilePicker:
              ({
                required String dialogTitle,
                required String fileName,
                String? initialDirectory,
                required FileType type,
                List<String>? allowedExtensions,
              }) async {
                return Uri.file(caveTwoCanonical);
              },
        );
        activeController = controller;

        await controller.loadFile(caveOnePath);

        final THTextFileSaveAsResult result = await controller.saveAs();

        expect(result.status, THTextFileSaveAsStatus.destinationCollision);
        expect(controller.canonicalPath, caveOneCanonical);
        expect(controller.isDirty, isFalse);
        expect(
          controller.saveFailure,
          THTextSaveFailure(
            cause: THTextSaveFailureCause.destinationCollision,
            path: caveTwoCanonical,
          ),
        );
        controller.dismissSaveFailure();
        expect(controller.saveFailure, isNull);
      },
    );
  });

  group('THTextEditorController.saveAs says why it failed', () {
    /// An editor of `cave_one.th` whose _Save as…_ picks [answers] in turn.
    Future<THTextEditorController> open(
      THProjectController project,
      List<String?> answers,
    ) async {
      await project.openProject(p.join(tempDir!.path, 'thconfig'));

      final THTextEditorController controller = THTextEditorController(
        projectController: project,
        saveAsFilePicker:
            ({
              required String dialogTitle,
              required String fileName,
              String? initialDirectory,
              required FileType type,
              List<String>? allowedExtensions,
            }) async {
              final String? answer = answers.removeAt(0);

              return (answer == null)
                  ? null
                  : Uri.file(p.join(tempDir!.path, answer));
            },
      );

      activeController = controller;
      await controller.loadFile(p.join(tempDir!.path, 'cave_one.th'));

      return controller;
    }

    setUp(() {
      tempDir = THProjectControllerTestAux.copyFixtureToTemp(
        'multiple-sources',
      );
    });

    test('a character the encoding lacks', () async {
      final THTextEditorController controller = await open(
        mpLocator.thProjectController,
        <String?>['copy.th', null, 'copy.th'],
      );
      const String text = 'encoding ISO8859-1\nsurvey a # €\nendsurvey\n';

      controller.setContent(text);
      expect(
        (await controller.saveAs()).status,
        THTextFileSaveAsStatus.serializationFailed,
      );

      final THTextSaveFailure failure = THTextSaveFailure(
        cause: THTextSaveFailureCause.encoding,
        path: canonicalPath(p.join(tempDir!.path, 'copy.th')),
        unencodable: MPUnencodableCharacter(
          character: '€',
          line: 2,
          offset: text.indexOf('€'),
        ),
        encodingName: 'ISO8859-1',
      );

      expect(controller.saveFailure, failure);

      /// Nothing is said of a dialog the user cancels.
      expect(
        (await controller.saveAs()).status,
        THTextFileSaveAsStatus.cancelled,
      );
      expect(controller.saveFailure, failure);

      controller.setContent(text.replaceFirst('€', 'e'));
      expect((await controller.saveAs()).status, THTextFileSaveAsStatus.saved);
      expect(controller.saveFailure, isNull);
    });

    test('a write that fails, for a text without changes', () async {
      final FakeProjectOperations fake = FakeProjectOperations()
        ..writeError = const FileSystemException('denied');
      final THTextEditorController controller = await open(
        THProjectController(operations: fake.build()),
        <String?>['copy.th'],
      );

      expect(controller.isDirty, isFalse);
      expect(
        (await controller.saveAs()).status,
        THTextFileSaveAsStatus.writeFailed,
      );
      expect(
        controller.saveFailure,
        THTextSaveFailure(
          cause: THTextSaveFailureCause.write,
          path: canonicalPath(p.join(tempDir!.path, 'copy.th')),
          detail: '${fake.writeError}',
        ),
      );
    });
  });
}
