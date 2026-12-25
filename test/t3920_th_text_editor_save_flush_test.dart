// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show TextRange;

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/controllers/th_project_controller.dart';
import 'package:mapiah/src/controllers/th_project_reparse_flush_result.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/controllers/th_text_file_revert_result.dart';
import 'package:mapiah/src/auxiliary/mp_encoding_aux.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/th_text_file_save_as_result.dart';
import 'package:mapiah/src/controllers/th_text_save_failure.dart';
import 'package:mapiah/src/controllers/th_text_file_save_result.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/elements/th_project/th_config_file_node.dart';
import 'package:mapiah/src/elements/th_project/th_data_file_node.dart';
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

  Directory? tempDir;

  setUp(() {
    MPLocator().appLocalizations = AppLocalizationsEn();
  });

  String canonical(String path) =>
      THProjectPathResolver.canonicalize(p.absolute(path));

  tearDown(() {
    final Directory? dir = tempDir;
    if ((dir != null) && dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
    tempDir = null;
  });

  Future<(THProjectController, String, String)> openMultipleSources({
    FakeProjectOperations? fake,
  }) async {
    tempDir = THProjectControllerTestAux.copyFixtureToTemp('multiple-sources');
    final String thconfigPath = p.join(tempDir!.path, 'thconfig');
    final String caveOne = canonical(p.join(tempDir!.path, 'cave_one.th'));
    final THProjectController controller = THProjectController(
      operations: fake?.build(),
    );

    await controller.openProject(thconfigPath);

    return (controller, canonical(thconfigPath), caveOne);
  }

  /// An editor of a file outside any project, whose _Save as…_ picks
  /// [saveAsName].
  Future<THTextEditorController> openLoose(
    List<int> bytes, {
    String saveAsName = 'loose.th',
  }) async {
    final Directory dir = Directory.systemTemp.createTempSync(
      'mapiah_loose_file_test_',
    );
    final String path = p.join(dir.path, 'loose.th');

    tempDir = dir;
    File(path).writeAsBytesSync(bytes);

    final THTextEditorController editor = THTextEditorController(
      projectController: THProjectController(),
      saveAsFilePicker: ({
        required String dialogTitle,
        required String fileName,
        String? initialDirectory,
        required FileType type,
        List<String>? allowedExtensions,
      }) async => Uri.file(p.join(dir.path, saveAsName)),
    );

    addTearDown(editor.dispose);
    await editor.loadFile(path);

    return editor;
  }

  group('atomic revision allocation', () {
    test(
      'two controllers from the same observed baseline get distinct revisions',
      () async {
        final (THProjectController controller, _, String caveOne) =
            await openMultipleSources();

        // Both "controllers" observe baseline revision 0 for caveOne.
        final int revA = controller.registerTextContentChange(
          canonicalPath: caveOne,
          content: 'survey a\nendsurvey\n',
          expectedProjectEpoch: controller.projectEpoch,
          expectedRootPath: controller.rootConfigPath,
        );
        final int revB = controller.registerTextContentChange(
          canonicalPath: caveOne,
          content: 'survey b\nendsurvey\n',
          expectedProjectEpoch: controller.projectEpoch,
          expectedRootPath: controller.rootConfigPath,
        );

        expect(revA, 1);
        expect(revB, 2);
        expect(revA, isNot(revB));
      },
    );

    test('a revision is never reused after a successful save', () async {
      final (THProjectController controller, String root, String caveOne) =
          await openMultipleSources();

      final int firstRevision = controller.registerTextContentChange(
        canonicalPath: caveOne,
        content: 'survey first\nendsurvey\n',
        expectedProjectEpoch: controller.projectEpoch,
        expectedRootPath: root,
      );
      await controller.flushPendingReparse(
        canonicalPath: caveOne,
        expectedRevision: firstRevision,
        expectedProjectEpoch: controller.projectEpoch,
        expectedRootPath: root,
      );
      final THTextFileSaveResult saved = await controller.saveTextProjectFile(
        canonicalPath: caveOne,
        requestedRevision: firstRevision,
        expectedProjectEpoch: controller.projectEpoch,
        expectedRootPath: root,
      );
      expect(saved.status, THTextFileSaveStatus.saved);

      final int secondRevision = controller.registerTextContentChange(
        canonicalPath: caveOne,
        content: 'survey second\nendsurvey\n',
        expectedProjectEpoch: controller.projectEpoch,
        expectedRootPath: root,
      );

      expect(secondRevision, greaterThan(firstRevision));
    });
  });

  group('loadFile adoption', () {
    test(
      'adopts project-owned pending content/revision/dirty together',
      () async {
        final (THProjectController controller, _, String caveOne) =
            await openMultipleSources();

        final int revision = controller.registerTextContentChange(
          canonicalPath: caveOne,
          content: 'survey pending\nendsurvey\n',
          expectedProjectEpoch: controller.projectEpoch,
          expectedRootPath: controller.rootConfigPath,
        );

        final THTextEditorController editor = THTextEditorController(
          projectController: controller,
        );
        addTearDown(editor.dispose);

        await editor.loadFile(caveOne);

        expect(editor.content, 'survey pending\nendsurvey\n');
        expect(editor.isDirty, isTrue);
        expect(editor.observedRevision, revision);
        expect(editor.isProjectBound, isTrue);
      },
    );

    test(
      'disk fallback for an untracked path uses revision 0 and clean',
      () async {
        tempDir = THProjectControllerTestAux.copyFixtureToTemp(
          'multiple-sources',
        );
        final THProjectController controller = THProjectController();
        final THTextEditorController editor = THTextEditorController(
          projectController: controller,
        );
        addTearDown(editor.dispose);

        await editor.loadFile(p.join(tempDir!.path, 'cave_one.th'));

        expect(editor.content, 'survey one\nendsurvey\n');
        expect(editor.isDirty, isFalse);
        expect(editor.observedRevision, 0);
        expect(editor.isProjectBound, isFalse);
      },
    );
  });

  group('flush before save across both debounce layers', () {
    test('editor edit then save reparses before the write', () async {
      final (THProjectController controller, _, String caveOne) =
          await openMultipleSources();

      final THTextEditorController editor = THTextEditorController(
        projectController: controller,
      );
      addTearDown(editor.dispose);
      await editor.loadFile(caveOne);

      editor.setContent('survey renamed_immediately\nendsurvey\n');
      // Do not wait for either debounce; save() must drain both.
      final THTextFileSaveResult result = await editor.save();

      expect(result.status, THTextFileSaveStatus.saved);
      expect(editor.isDirty, isFalse);
      expect(
        utf8.decode(File(caveOne).readAsBytesSync()),
        contains('renamed_immediately'),
      );
    });

    test(
      'editing the root thconfig serializes the in-memory revision',
      () async {
        tempDir = THProjectControllerTestAux.copyFixtureToTemp(
          'multiple-sources',
        );
        final String thconfigPath = p.join(tempDir!.path, 'thconfig');
        final String thconfigCanonical = canonical(thconfigPath);
        final THProjectController controller = THProjectController();
        await controller.openProject(thconfigPath);

        final THTextEditorController rootEditor = THTextEditorController(
          projectController: controller,
        );
        final THTextEditorController otherEditor = THTextEditorController(
          projectController: controller,
        );
        addTearDown(rootEditor.dispose);
        addTearDown(otherEditor.dispose);

        await otherEditor.loadFile(
          canonical(p.join(tempDir!.path, 'cave_two.th')),
        );
        otherEditor.setContent('survey untouched_but_dirty\nendsurvey\n');

        await rootEditor.loadFile(thconfigCanonical);
        rootEditor.setContent('encoding UTF-8\nsource cave_one.th\n');

        final THTextFileSaveResult result = await rootEditor.save();

        expect(result.status, THTextFileSaveStatus.saved);
        expect(
          utf8.decode(File(thconfigCanonical).readAsBytesSync()),
          contains('source cave_one.th'),
        );
        expect(
          (controller.projectRootNode! as THConfigFileNode).children
              .whereType<THDataFileNode>(),
          hasLength(1),
        );
        // The other editor's unsaved content survived the root rebuild.
        expect(otherEditor.isDirty, isTrue);
        expect(
          controller.isFileDirty(
            canonical(p.join(tempDir!.path, 'cave_two.th')),
          ),
          isTrue,
        );
      },
    );
  });

  group('explicit save statuses', () {
    test(
      'unchanged loaded revision returns alreadySaved without I/O',
      () async {
        final fake = FakeProjectOperations();
        final (THProjectController controller, String root, String caveOne) =
            await openMultipleSources(fake: fake);

        final THTextFileSaveResult result = await controller
            .saveTextProjectFile(
              canonicalPath: caveOne,
              requestedRevision: 0,
              expectedProjectEpoch: controller.projectEpoch,
              expectedRootPath: root,
            );

        expect(result.status, THTextFileSaveStatus.alreadySaved);
        expect(result.writtenRevision, isNull);
        expect(fake.writeInvoked, isFalse);
      },
    );

    test('unknown path returns unknownPath', () async {
      final (THProjectController controller, String root, _) =
          await openMultipleSources();

      final THTextFileSaveResult result = await controller.saveTextProjectFile(
        canonicalPath: canonical(p.join(tempDir!.path, 'nope.th')),
        requestedRevision: 0,
        expectedProjectEpoch: controller.projectEpoch,
        expectedRootPath: root,
      );

      expect(result.status, THTextFileSaveStatus.unknownPath);
    });

    test('encoding failure reaches only serializationFailed', () async {
      final fake = FakeProjectOperations();
      final (THProjectController controller, String root, String caveOne) =
          await openMultipleSources(fake: fake);

      final int revision = controller.registerTextContentChange(
        canonicalPath: caveOne,
        content: 'survey x\nendsurvey\n',
        expectedProjectEpoch: controller.projectEpoch,
        expectedRootPath: root,
      );
      await controller.flushPendingReparse(
        canonicalPath: caveOne,
        expectedRevision: revision,
        expectedProjectEpoch: controller.projectEpoch,
        expectedRootPath: root,
      );

      fake.encodeError = StateError('boom');

      final THTextFileSaveResult result = await controller.saveTextProjectFile(
        canonicalPath: caveOne,
        requestedRevision: revision,
        expectedProjectEpoch: controller.projectEpoch,
        expectedRootPath: root,
      );

      expect(result.status, THTextFileSaveStatus.serializationFailed);
      expect(fake.writeInvoked, isFalse);
    });

    test('write failure reaches only writeFailed', () async {
      final fake = FakeProjectOperations();
      final (THProjectController controller, String root, String caveOne) =
          await openMultipleSources(fake: fake);

      final int revision = controller.registerTextContentChange(
        canonicalPath: caveOne,
        content: 'survey y\nendsurvey\n',
        expectedProjectEpoch: controller.projectEpoch,
        expectedRootPath: root,
      );
      await controller.flushPendingReparse(
        canonicalPath: caveOne,
        expectedRevision: revision,
        expectedProjectEpoch: controller.projectEpoch,
        expectedRootPath: root,
      );

      fake.writeError = const FileSystemException('denied');

      final THTextFileSaveResult result = await controller.saveTextProjectFile(
        canonicalPath: caveOne,
        requestedRevision: revision,
        expectedProjectEpoch: controller.projectEpoch,
        expectedRootPath: root,
      );

      expect(result.status, THTextFileSaveStatus.writeFailed);
      expect(controller.isFileDirty(caveOne), isTrue);
    });

    test(
      'a gated write is never invoked when the project changed before write',
      () async {
        final fake = FakeProjectOperations();
        final (THProjectController controller, String root, String caveOne) =
            await openMultipleSources(fake: fake);

        final int revision = controller.registerTextContentChange(
          canonicalPath: caveOne,
          content: 'survey pre\nendsurvey\n',
          expectedProjectEpoch: controller.projectEpoch,
          expectedRootPath: root,
        );
        await controller.flushPendingReparse(
          canonicalPath: caveOne,
          expectedRevision: revision,
          expectedProjectEpoch: controller.projectEpoch,
          expectedRootPath: root,
        );

        // Simulate the project moving on before the save is requested.
        final int staleEpoch = controller.projectEpoch;
        controller.closeProject();

        final THTextFileSaveResult result = await controller
            .saveTextProjectFile(
              canonicalPath: caveOne,
              requestedRevision: revision,
              expectedProjectEpoch: staleEpoch,
              expectedRootPath: root,
            );

        expect(result.status, THTextFileSaveStatus.projectChangedBeforeWrite);
        expect(fake.writeInvoked, isFalse);
      },
    );

    test('a write that started before a project change reports '
        'writtenAfterProjectChange', () async {
      final fake = FakeProjectOperations();
      final gate = MPAsyncGate();
      fake.writeGate = gate;

      final (THProjectController controller, String root, String caveOne) =
          await openMultipleSources(fake: fake);

      final int revision = controller.registerTextContentChange(
        canonicalPath: caveOne,
        content: 'survey inflight\nendsurvey\n',
        expectedProjectEpoch: controller.projectEpoch,
        expectedRootPath: root,
      );
      await controller.flushPendingReparse(
        canonicalPath: caveOne,
        expectedRevision: revision,
        expectedProjectEpoch: controller.projectEpoch,
        expectedRootPath: root,
      );

      final int epoch = controller.projectEpoch;
      final Future<THTextFileSaveResult> pending = controller
          .saveTextProjectFile(
            canonicalPath: caveOne,
            requestedRevision: revision,
            expectedProjectEpoch: epoch,
            expectedRootPath: root,
          );

      await gate.started;
      controller.closeProject();
      gate.release();

      final THTextFileSaveResult result = await pending;

      expect(result.status, THTextFileSaveStatus.writtenAfterProjectChange);
      expect(result.writtenRevision, revision);
      expect(fake.writeInvoked, isTrue);
    });
  });

  group('files saved as typed', () {
    /// Texts the parsed file can't give back.
    const Map<String, String> texts = <String, String>{
      'a survey not closed': 'survey one\n  # open\n',
      'an endsurvey too many': 'survey one\nendsurvey\nendsurvey\n',
      'mixed line endings': 'survey one\r\n  # a\n\r\nendsurvey\n# b\r\n',
      'no final line ending': 'survey one\nendsurvey',
    };

    for (final MapEntry<String, String> entry in texts.entries) {
      test('project .th file with ${entry.key}', () async {
        final (THProjectController controller, _, String caveOne) =
            await openMultipleSources();
        final THTextEditorController editor = THTextEditorController(
          projectController: controller,
        );
        addTearDown(editor.dispose);
        await editor.loadFile(caveOne);
        editor.setContent(entry.value);

        expect((await editor.save()).status, THTextFileSaveStatus.saved);
        expect(File(caveOne).readAsBytesSync(), utf8.encode(entry.value));
        expect(editor.content, entry.value);
        expect(editor.isDirty, isFalse);
      });

      test('.th file outside the project with ${entry.key}', () async {
        final THTextEditorController editor = await openLoose(
          utf8.encode('survey one\nendsurvey\n'),
        );
        editor.setContent(entry.value);

        expect((await editor.save()).status, THTextFileSaveStatus.saved);
        expect(
          File(editor.canonicalPath).readAsBytesSync(),
          utf8.encode(entry.value),
        );
        expect(editor.isDirty, isFalse);
        expect(editor.savedContent, entry.value);
      });
    }

    test('thconfig with mixed line endings and an open layout', () async {
      const String text =
          'encoding UTF-8\r\nsource cave_one.th\n\r\nlayout a\n  scale 1 500\n';
      final (THProjectController controller, String root, _) =
          await openMultipleSources();
      final THTextEditorController editor = THTextEditorController(
        projectController: controller,
      );
      addTearDown(editor.dispose);
      await editor.loadFile(root);
      editor.setContent(text);

      expect((await editor.save()).status, THTextFileSaveStatus.saved);
      expect(File(root).readAsBytesSync(), utf8.encode(text));
    });

    test('an edit undone by hand gives back the same bytes', () async {
      final (THProjectController controller, _, String caveOne) =
          await openMultipleSources();
      final List<int> original = <int>[
        ...utf8.encode('survey one\r\n# '),

        /// Not valid UTF-8.
        0xE9,
        ...utf8.encode('\n# é\r\nendsurvey\n\r\n'),
      ];

      File(caveOne).writeAsBytesSync(original);
      await controller.reloadProject();

      final THTextEditorController editor = THTextEditorController(
        projectController: controller,
      );
      addTearDown(editor.dispose);
      await editor.loadFile(caveOne);

      final String text = editor.content;

      editor.setContent('$text# more\n');
      expect((await editor.save()).status, THTextFileSaveStatus.saved);
      expect(File(caveOne).readAsBytesSync(), isNot(original));
      editor.setContent(text);
      expect((await editor.save()).status, THTextFileSaveStatus.saved);
      expect(File(caveOne).readAsBytesSync(), original);
    });

    test('project file in its encoding', () async {
      final (THProjectController controller, _, String caveOne) =
          await openMultipleSources();
      final THTextEditorController editor = THTextEditorController(
        projectController: controller,
      );
      addTearDown(editor.dispose);
      await editor.loadFile(caveOne);

      const String text = 'encoding ISO8859-1\nsurvey one\n# été\n';

      editor.setContent(text);
      expect((await editor.save()).status, THTextFileSaveStatus.saved);
      expect(File(caveOne).readAsBytesSync(), latin1.encode(text));

      editor.setContent('$text# €\n');
      expect(
        (await editor.save()).status,
        THTextFileSaveStatus.serializationFailed,
      );
      expect(File(caveOne).readAsBytesSync(), latin1.encode(text));
      expect(editor.isDirty, isTrue);
    });

    /// Mapiah reads a file in the encoding of its first command only.
    test('an encoding line further down does not change the rest', () async {
      const String text = 'survey one\n# été\nendsurvey\nencoding ISO8859-1\n';
      final (THProjectController controller, _, String caveOne) =
          await openMultipleSources();
      final THTextEditorController editor = THTextEditorController(
        projectController: controller,
      );
      addTearDown(editor.dispose);
      await editor.loadFile(caveOne);
      editor.setContent(text);

      expect((await editor.save()).status, THTextFileSaveStatus.saved);
      expect(File(caveOne).readAsBytesSync(), utf8.encode(text));
    });
  });

  group('file outside the project', () {
    const String latin1Text = 'encoding ISO8859-1\n# été\n';

    test('save keeps its encoding', () async {
      final THTextEditorController editor = await openLoose(
        latin1.encode(latin1Text),
      );

      expect(editor.isProjectBound, isFalse);
      expect((await editor.save()).status, THTextFileSaveStatus.alreadySaved);

      editor.setContent('$latin1Text# à\n');

      final THTextFileSaveResult result = await editor.save();

      expect(result.status, THTextFileSaveStatus.saved);
      expect(result.isCurrentRevisionSaved, isTrue);
      expect(
        File(editor.canonicalPath).readAsBytesSync(),
        latin1.encode('$latin1Text# à\n'),
      );
      expect(editor.isDirty, isFalse);

      /// Going back to the text of before the save is a change.
      editor.setContent(latin1Text);
      expect(editor.isDirty, isTrue);
    });

    test('a character its encoding lacks is not saved', () async {
      final THTextEditorController editor = await openLoose(
        latin1.encode(latin1Text),
      );

      editor.setContent('$latin1Text# €\n');
      expect(
        (await editor.save()).status,
        THTextFileSaveStatus.serializationFailed,
      );
      expect(
        File(editor.canonicalPath).readAsBytesSync(),
        latin1.encode(latin1Text),
      );
      expect(editor.isDirty, isTrue);
    });

    test('a write that fails keeps the changes', () async {
      final THTextEditorController editor = await openLoose(
        latin1.encode(latin1Text),
      );

      editor.setContent('# x\n');
      tempDir!.deleteSync(recursive: true);
      expect((await editor.save()).status, THTextFileSaveStatus.writeFailed);
      expect(editor.isDirty, isTrue);
    });

    test('an edit made during the write stays unsaved', () async {
      final THTextEditorController editor = await openLoose(
        latin1.encode(latin1Text),
      );

      editor.setContent('# first\n');

      final Future<THTextFileSaveResult> save = editor.save();

      editor.setContent('# second\n');
      expect((await save).status, THTextFileSaveStatus.savedButSuperseded);
      expect(File(editor.canonicalPath).readAsStringSync(), '# first\n');
      expect(editor.isDirty, isTrue);
    });

    test('an editor without a file has nothing to save', () async {
      final THTextEditorController editor = THTextEditorController(
        projectController: THProjectController(),
      );
      addTearDown(editor.dispose);

      expect((await editor.save()).status, THTextFileSaveStatus.unknownPath);
    });

    test('Save As keeps its encoding', () async {
      final THTextEditorController editor = await openLoose(
        latin1.encode(latin1Text),
        saveAsName: 'copy.th',
      );
      final String original = editor.canonicalPath;
      final String copy = canonical(p.join(tempDir!.path, 'copy.th'));

      editor.setContent('$latin1Text# €\n');
      expect(
        (await editor.saveAs()).status,
        THTextFileSaveAsStatus.serializationFailed,
      );
      expect(File(copy).existsSync(), isFalse);
      expect(editor.canonicalPath, original);

      editor.setContent('$latin1Text# à\n');
      expect((await editor.saveAs()).status, THTextFileSaveAsStatus.saved);
      expect(editor.canonicalPath, copy);
      expect(File(copy).readAsBytesSync(), latin1.encode('$latin1Text# à\n'));
    });
  });

  group('file that joins the project after its tab was opened', () {
    late THProjectController controller;
    late THTextEditorController editor;
    late String loose;
    late String caveOne;

    /// Opens `loose.th` in an editor, then adds it to the project.
    Future<void> openThenAdd({String saveAsName = 'loose.th'}) async {
      (controller, _, caveOne) = await openMultipleSources();
      loose = canonical(p.join(tempDir!.path, 'loose.th'));
      File(loose).writeAsStringSync('survey loose\nendsurvey\n');
      editor = THTextEditorController(
        projectController: controller,
        saveAsFilePicker: ({
          required String dialogTitle,
          required String fileName,
          String? initialDirectory,
          required FileType type,
          List<String>? allowedExtensions,
        }) async => Uri.file(p.join(tempDir!.path, saveAsName)),
      );
      addTearDown(editor.dispose);
      await editor.loadFile(loose);
      expect(editor.isProjectBound, isFalse);
      await THProjectControllerTestAux.editAndFlush(
        controller,
        filePath: controller.rootConfigPath,
        content: 'encoding UTF-8\nsource cave_one.th\nsource loose.th\n',
      );
      expect(controller.nodeByCanonicalPath(loose), isA<THDataFileNode>());
    }

    /// Adds a line to the project's copy, as a project command does.
    Future<void> runProjectCommand() => THProjectControllerTestAux.editAndFlush(
      controller,
      filePath: loose,
      content: '${controller.fileContentsCache[loose]}# command\n',
    );

    test('a project command keeps the text saved from the tab', () async {
      await openThenAdd();
      editor.setContent('survey typed\nendsurvey\n');

      expect((await editor.save()).status, THTextFileSaveStatus.saved);
      expect(editor.isDirty, isFalse);
      expect(controller.fileContentsCache[loose], 'survey typed\nendsurvey\n');

      await runProjectCommand();
      expect(await controller.saveProjectTextFile(loose), isTrue);

      const String expected = 'survey typed\nendsurvey\n# command\n';

      expect(File(loose).readAsStringSync(), expected);
      expect(controller.fileContentsCache[loose], expected);
    });

    for (final bool isCommandSaved in <bool>[false, true]) {
      test('neither text is lost when the project changed its copy '
          '(saved: $isCommandSaved)', () async {
        await openThenAdd();
        editor.setContent('survey typed\nendsurvey\n');
        await runProjectCommand();
        if (isCommandSaved) {
          expect(await controller.saveProjectTextFile(loose), isTrue);
        }

        final String onDisk = File(loose).readAsStringSync();
        const String projectText = 'survey loose\nendsurvey\n# command\n';

        expect(
          (await editor.save()).status,
          THTextFileSaveStatus.supersededBeforeWrite,
        );
        expect(File(loose).readAsStringSync(), onDisk);
        expect(controller.fileContentsCache[loose], projectText);
        expect(controller.isFileDirty(loose), !isCommandSaved);
        expect(editor.content, 'survey typed\nendsurvey\n');
        expect(editor.isDirty, isTrue);
        expect(
          controller.projectErrors.last.message,
          MPLocator().appLocalizations.thProjectSaveDivergedCopy(loose),
        );
        expect(
          editor.saveFailure,
          THTextSaveFailure(
            cause: THTextSaveFailureCause.divergedCopy,
            path: loose,
          ),
        );

        /// Revert takes the project's text, and Undo the typed one again.
        await editor.revert();
        expect(editor.content, projectText);
        expect(editor.isDirty, !isCommandSaved);
        expect(editor.saveFailure, isNull);
        editor.undo();
        expect(editor.content, 'survey typed\nendsurvey\n');
        expect((await editor.save()).status, THTextFileSaveStatus.saved);
        expect(File(loose).readAsStringSync(), editor.content);
        expect(controller.fileContentsCache[loose], editor.content);
      });
    }

    test('Save As does not replace a file of the project', () async {
      await openThenAdd(saveAsName: 'cave_one.th');

      final String before = File(caveOne).readAsStringSync();

      editor.setContent('survey typed\nendsurvey\n');
      expect(
        (await editor.saveAs()).status,
        THTextFileSaveAsStatus.destinationCollision,
      );
      expect(
        editor.saveFailure,
        THTextSaveFailure(
          cause: THTextSaveFailureCause.destinationCollision,
          path: caveOne,
        ),
      );
      expect(File(caveOne).readAsStringSync(), before);
      expect(editor.canonicalPath, loose);
      expect(editor.isDirty, isTrue);
    });
  });

  group('why a save failed', () {
    const String latin1Text = 'encoding ISO8859-1\n# été\n';

    /// An editor of a file of a project whose operations are [fake]'s, and
    /// whose _Save as…_ picks `copy.th`.
    Future<THTextEditorController> openInProject(
      FakeProjectOperations fake,
    ) async {
      final (THProjectController controller, _, String caveOne) =
          await openMultipleSources(fake: fake);
      final THTextEditorController editor = THTextEditorController(
        projectController: controller,
        saveAsFilePicker: ({
          required String dialogTitle,
          required String fileName,
          String? initialDirectory,
          required FileType type,
          List<String>? allowedExtensions,
        }) async => Uri.file(p.join(tempDir!.path, 'copy.th')),
      );

      addTearDown(editor.dispose);
      await editor.loadFile(caveOne);

      return editor;
    }

    void expectEuroFailure(THTextEditorController editor) {
      expect(
        editor.saveFailure,
        THTextSaveFailure(
          cause: THTextSaveFailureCause.encoding,
          path: editor.canonicalPath,
          unencodable: MPUnencodableCharacter(
            character: '€',
            line: 3,
            offset: editor.content.indexOf('€'),
          ),
          encodingName: 'ISO8859-1',
        ),
      );
    }

    for (final bool isInProject in <bool>[true, false]) {
      final String place = isInProject ? 'project' : 'loose';

      Future<THTextEditorController> open() => isInProject
          ? openInProject(FakeProjectOperations())
          : openLoose(latin1.encode(latin1Text));

      test('the character its encoding lacks ($place)', () async {
        final THTextEditorController editor = await open();
        final List<int> before = File(editor.canonicalPath).readAsBytesSync();

        editor.setContent('$latin1Text# €\n');
        expect(editor.saveFailure, isNull);
        await editor.save();
        expectEuroFailure(editor);
        expect(File(editor.canonicalPath).readAsBytesSync(), before);

        /// It stays while the user types, until the file is saved.
        editor.setContent('$latin1Text# 5 €\n');
        expect(editor.saveFailure, isNotNull);
        editor.setContent('encoding UTF-8\n# été\n# €\n');
        expect(editor.saveFailure, isNotNull);
        expect((await editor.save()).status, THTextFileSaveStatus.saved);
        expect(editor.saveFailure, isNull);
      });

      test('the failure goes with the changes ($place)', () async {
        final THTextEditorController editor = await open();
        final String original = editor.content;

        editor.setContent('$latin1Text# €\n');
        await editor.save();
        expect(editor.saveFailure, isNotNull);
        await editor.revert();
        expect(editor.content, original);
        expect(editor.saveFailure, isNull);

        editor.setContent('$latin1Text# €\n');
        await editor.save();
        expect(editor.saveFailure, isNotNull);
        await editor.loadFile(editor.canonicalPath);
        expect(editor.saveFailure, isNull);
      });
    }

    test('the text of the disk, typed or taken again', () async {
      final THTextEditorController editor = await openLoose(
        latin1.encode(latin1Text),
      );

      editor.setContent('$latin1Text# €\n');
      await editor.save();
      expectEuroFailure(editor);
      editor.setContent(latin1Text);
      expect(editor.saveFailure, isNull);

      editor.setContent('$latin1Text# €\n');
      await editor.save();
      expectEuroFailure(editor);
      editor.takeTextOnDisk();
      expect(editor.saveFailure, isNull);
    });

    test('a write that fails in the project', () async {
      final FakeProjectOperations fake = FakeProjectOperations();
      final THTextEditorController editor = await openInProject(fake);

      fake.writeError = const FileSystemException('denied');
      editor.setContent('survey y\nendsurvey\n');

      final THTextFileSaveResult result = await editor.save();

      expect(result.error, fake.writeError);
      expect(
        editor.saveFailure,
        THTextSaveFailure(
          cause: THTextSaveFailureCause.write,
          path: editor.canonicalPath,
          detail: '${fake.writeError}',
        ),
      );

      fake.writeError = null;
      await editor.save();
      expect(editor.saveFailure, isNull);
    });

    test('a write that fails outside the project', () async {
      final THTextEditorController editor = await openLoose(
        latin1.encode(latin1Text),
      );

      editor.setContent('# x\n');
      tempDir!.deleteSync(recursive: true);
      await editor.save();
      expect(editor.saveFailure!.cause, THTextSaveFailureCause.write);
      expect(editor.saveFailure!.detail, isNotEmpty);
    });

    test('an encoding that fails for no character of the text', () async {
      final FakeProjectOperations fake = FakeProjectOperations();
      final THTextEditorController editor = await openInProject(fake);

      fake.encodeError = StateError('boom');
      editor.setContent('survey x\nendsurvey\n');
      await editor.save();
      expect(
        editor.saveFailure,
        THTextSaveFailure(
          cause: THTextSaveFailureCause.other,
          path: editor.canonicalPath,
          detail: '${fake.encodeError}',
        ),
      );
    });

    test('typing during the write is no failure', () async {
      final FakeProjectOperations fake = FakeProjectOperations();
      final THTextEditorController editor = await openInProject(fake);
      final MPAsyncGate gate = fake.writeGate = MPAsyncGate();

      editor.setContent('survey one\nendsurvey\n');

      final Future<THTextFileSaveResult> save = editor.save();

      await gate.started;
      editor.setContent('survey two\nendsurvey\n');
      gate.release();
      expect((await save).status, THTextFileSaveStatus.savedButSuperseded);
      expect(editor.saveFailure, isNull);
      editor.cancelPendingReparse();
    });

    for (final (String name, String typed, int? line)
        in <(String, String, int?)>[
          ('corrected', '$latin1Text# euros\n', null),
          ('still wrong', '$latin1Text# more\n# 5 €\n', 4),
          ('unchanged', '$latin1Text# €\n', 3),
        ]) {
      test('a text typed during Save as: $name', () async {
        final FakeProjectOperations fake = FakeProjectOperations();
        final THTextEditorController editor = await openInProject(fake);

        editor.setContent('$latin1Text# €\n');

        /// Parsed before, so the gate holds the parse of _Save as…_ itself.
        await editor.flushPendingReparse();

        final MPAsyncGate gate = fake.parseGate = MPAsyncGate();
        final Future<THTextFileSaveAsResult> save = editor.saveAs();

        await gate.started;
        if (line != 3) {
          editor.setContent(typed);
        }
        gate.release();
        expect((await save).status, THTextFileSaveAsStatus.serializationFailed);
        expect(editor.content, typed);
        expect(editor.saveFailure?.unencodable?.line, line);
        expect(editor.saveFailure == null, line == null);
        editor.cancelPendingReparse();
      });
    }

    test('a text corrected while Save reads it is no failure', () async {
      final FakeProjectOperations fake = FakeProjectOperations();
      final THTextEditorController editor = await openInProject(fake);
      final MPAsyncGate gate = fake.parseGate = MPAsyncGate();

      editor.setContent('$latin1Text# €\n');

      final Future<THTextFileSaveResult> save = editor.save();

      await gate.started;
      editor.setContent('$latin1Text# euros\n');
      gate.release();
      expect((await save).status, THTextFileSaveStatus.supersededBeforeWrite);
      expect(editor.saveFailure, isNull);
      editor.cancelPendingReparse();
    });

    test('a project closed meanwhile', () async {
      final (THProjectController controller, _, String caveOne) =
          await openMultipleSources();
      final THTextEditorController editor = THTextEditorController(
        projectController: controller,
      );

      addTearDown(editor.dispose);
      await editor.loadFile(caveOne);
      editor.setContent('survey x\nendsurvey\n');
      controller.closeProject();
      await editor.save();
      expect(editor.saveFailure!.cause, THTextSaveFailureCause.other);
    });

    test('the button selects the character of the text of now', () async {
      final THTextEditorController editor = await openLoose(
        latin1.encode(latin1Text),
      );

      editor.setContent('$latin1Text# €\n');
      await editor.save();

      const String longer = '$latin1Text# one more line\n# 5 €\n';
      final int offset = longer.indexOf('€');

      editor.setContent(longer);
      editor.revealUnencodableCharacter();
      expect(
        editor.pendingSelectionRange,
        TextRange(start: offset, end: offset + 1),
      );
      expect(editor.saveFailure!.unencodable!.line, 4);

      /// Corrected, but not saved yet: nothing to select.
      editor.clearPendingSelectionRange();
      editor.setContent('$latin1Text# euros\n');
      editor.revealUnencodableCharacter();
      expect(editor.pendingSelectionRange, isNull);
      expect(editor.saveFailure, isNotNull);
    });
  });

  group('revision-aware revert', () {
    test(
      'reverting a tracked dirty file publishes a fresh clean revision',
      () async {
        final (THProjectController controller, String root, String caveOne) =
            await openMultipleSources();

        final int revision = controller.registerTextContentChange(
          canonicalPath: caveOne,
          content: 'survey dirty\nendsurvey\n',
          expectedProjectEpoch: controller.projectEpoch,
          expectedRootPath: root,
        );

        final THTextFileRevertResult result = await controller
            .revertTextProjectFile(
              canonicalPath: caveOne,
              requestedRevision: revision,
              expectedProjectEpoch: controller.projectEpoch,
              expectedRootPath: root,
            );

        expect(result.status, THTextFileRevertStatus.reverted);
        expect(result.reservedRevision, greaterThan(revision));
        expect(result.snapshot!.isDirty, isFalse);
        expect(result.snapshot!.content, 'survey one\nendsurvey\n');
        expect(controller.isFileDirty(caveOne), isFalse);
      },
    );

    test(
      'revert preserves the pending edit when the disk read fails',
      () async {
        final fake = FakeProjectOperations();
        final (THProjectController controller, String root, String caveOne) =
            await openMultipleSources(fake: fake);

        final int revision = controller.registerTextContentChange(
          canonicalPath: caveOne,
          content: 'survey keep_me\nendsurvey\n',
          expectedProjectEpoch: controller.projectEpoch,
          expectedRootPath: root,
        );

        fake.readError = const FileSystemException('unreadable');

        final THTextFileRevertResult result = await controller
            .revertTextProjectFile(
              canonicalPath: caveOne,
              requestedRevision: revision,
              expectedProjectEpoch: controller.projectEpoch,
              expectedRootPath: root,
            );

        expect(result.status, THTextFileRevertStatus.readFailed);
        expect(controller.isFileDirty(caveOne), isTrue);
        expect(
          controller.fileContentsCache[caveOne],
          'survey keep_me\nendsurvey\n',
        );
      },
    );
  });

  group('full reparse failure', () {
    test('a failed full reparse preserves the tree and dirty state', () async {
      final fake = FakeProjectOperations();
      tempDir = THProjectControllerTestAux.copyFixtureToTemp(
        'multiple-sources',
      );
      final String thconfigPath = p.join(tempDir!.path, 'thconfig');
      final String thconfigCanonical = canonical(thconfigPath);
      final THProjectController controller = THProjectController(
        operations: fake.build(),
      );
      await controller.openProject(thconfigPath);

      final int childCountBefore =
          (controller.projectRootNode! as THConfigFileNode).children.length;

      final int revision = controller.registerTextContentChange(
        canonicalPath: thconfigCanonical,
        content: 'encoding UTF-8\nsource cave_one.th\n',
        expectedProjectEpoch: controller.projectEpoch,
        expectedRootPath: controller.rootConfigPath,
      );

      fake.loadError = StateError('parser exploded');

      final THProjectReparseFlushResult flush = await controller
          .flushPendingReparse(
            canonicalPath: thconfigCanonical,
            expectedRevision: revision,
            expectedProjectEpoch: controller.projectEpoch,
            expectedRootPath: controller.rootConfigPath,
          );

      expect(flush.status, THProjectReparseFlushStatus.failed);
      expect(
        (controller.projectRootNode! as THConfigFileNode).children.length,
        childCountBefore,
      );
      expect(controller.isFileDirty(thconfigCanonical), isTrue);

      final THTextFileSaveResult save = await controller.saveTextProjectFile(
        canonicalPath: thconfigCanonical,
        requestedRevision: revision,
        expectedProjectEpoch: controller.projectEpoch,
        expectedRootPath: controller.rootConfigPath,
      );
      expect(save.status, THTextFileSaveStatus.reparseFailed);
    });
  });
}
