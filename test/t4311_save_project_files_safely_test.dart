// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_file_system.dart';
import 'package:mapiah/src/auxiliary/mp_local_file_system.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th_project_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/controllers/th_text_file_save_result.dart';
import 'package:mapiah/src/controllers/th_text_save_failure.dart';
import 'package:mapiah/src/mp_file_read_write/th_project_path_resolver.dart';
import 'package:path/path.dart' as p;

import 'th2_text_mode_test_aux.dart';
import 'th_project_controller_test_aux.dart';
import 'th_test_aux.dart';

const String _drawing =
    'encoding utf-8\n'
    'scrap s1\n'
    '  point 1 1 label -text "a"\n'
    'endscrap\n';
const String _survey = 'encoding utf-8\nsurvey a\nendsurvey\n';
const String _config = 'encoding utf-8\nsource a.th\n';

/// ERROR_DISK_FULL on Windows, ENOSPC elsewhere.
final int _diskFullCode = Platform.isWindows ? 112 : 28;

/// A drawing, a file of the project, its configuration file and a file outside
/// of it are whole on the disk whatever stops their save.
void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator locator = MPLocator();

  late MPFileSystem initialFileSystem;
  late Directory directory;

  /// The paths of the temporary files that were complete.
  late List<String> temporaryPaths;

  setUp(() async {
    await TH2TextModeTestAux.setUp();
    directory = TH2TextModeTestAux.tempDirectory();
    initialFileSystem = locator.mpFileSystem;
    temporaryPaths = <String>[];
  });

  tearDown(() {
    locator.mpFileSystem = initialFileSystem;
    locator.thProjectController.closeProject();
    locator.mpGeneralController.reset();
  });

  /// Writes [contents] in the file [name], and returns its path.
  String create(String name, String contents) {
    final File file = File(p.join(directory.path, name))
      ..writeAsStringSync(contents);

    return THProjectPathResolver.canonicalize(file.path);
  }

  /// The disk is full once the temporary file is written.
  void fillDisk() {
    locator.mpFileSystem = MPLocalFileSystem(
      beforeReplaceRenameForTesting: (String temporaryPath) {
        temporaryPaths.add(temporaryPath);

        throw FileSystemException(
          'forced',
          temporaryPath,
          OSError('forced', _diskFullCode),
        );
      },
    );
  }

  /// Checks that the file at [path] has [contents], after one save through
  /// a temporary file, which is gone.
  void expectWhole(String path, String contents) {
    expect(File(path).readAsStringSync(), contents);
    expect(temporaryPaths, hasLength(1));
    expect(p.basename(temporaryPaths.single), contains(p.basename(path)));
    expect(File(temporaryPaths.single).existsSync(), isFalse);
  }

  test('a drawing', () async {
    final TH2FileEditController controller = await TH2TextModeTestAux.open(
      _drawing,
      directory: directory,
    );
    final String path = controller.th2File.filename;

    TH2TextModeTestAux.setPointText(controller, 'b');
    fillDisk();
    await controller.save();

    expectWhole(path, _drawing);
    expect(controller.saveFailure!.cause, THTextSaveFailureCause.write);
    expect(controller.saveFailure!.path, path);
    expect(controller.saveFailure!.detail, contains('forced'));
    expect(controller.saveFailure!.detail, isNot(contains('.mapiah.tmp')));
    expect(controller.hasUnsavedChanges, isTrue);

    locator.mpFileSystem = initialFileSystem;
    await controller.save();
    expect(controller.saveFailure, isNull);
    expect(File(path).readAsStringSync(), _drawing.replaceFirst('"a"', 'b'));
  });

  for (final (String name, String contents) in <(String, String)>[
    ('a.th', _survey),
    ('thconfig', _config),
  ]) {
    test('$name of the project', () async {
      final String survey = create('a.th', _survey);
      final String config = create('thconfig', _config);
      final String path = (name == 'thconfig') ? config : survey;
      final String edited = '$contents# changed\n';
      final THProjectController project = locator.thProjectController;

      await project.openProject(config);
      await THProjectControllerTestAux.editAndFlush(
        project,
        filePath: path,
        content: edited,
      );
      fillDisk();
      expect(await project.saveProjectTextFile(path), isFalse);

      expectWhole(path, contents);
      expect(project.projectErrors.single.message, contains('forced'));
      expect(
        project.projectErrors.single.message,
        isNot(contains('.mapiah.tmp')),
      );

      locator.mpFileSystem = initialFileSystem;
      expect(await project.saveProjectTextFile(path), isTrue);
      expect(File(path).readAsStringSync(), edited);
    });
  }

  test('a text file outside of the project', () async {
    final String path = create('alone.th', _survey);
    final THTextEditorController controller = locator.mpGeneralController
        .getTextEditorController(path);

    await controller.loadFile(path);
    controller.setContent('$_survey# changed\n');
    fillDisk();

    final THTextFileSaveResult result = await controller.save();

    expect(result.status, THTextFileSaveStatus.writeFailed);
    expectWhole(path, _survey);
    expect(controller.saveFailure!.cause, THTextSaveFailureCause.write);
    expect(controller.saveFailure!.path, path);
    expect(controller.isDirty, isTrue);

    locator.mpFileSystem = initialFileSystem;
    expect((await controller.save()).status, THTextFileSaveStatus.saved);
    expect(File(path).readAsStringSync(), '$_survey# changed\n');
  });
}
