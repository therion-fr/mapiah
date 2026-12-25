// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:collection';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/commands/mp_command.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/mp_general_controller.dart';
import 'package:mapiah/src/controllers/mp_unsaved_changes_guard.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th_project_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/controllers/th_text_save_failure.dart';
import 'package:mapiah/src/elements/command_options/th_command_option.dart';
import 'package:mapiah/src/elements/parts/th_position_part.dart';
import 'package:mapiah/src/elements/th_element.dart';
import 'package:mapiah/src/mp_file_read_write/th_project_path_resolver.dart';
import 'package:path/path.dart' as p;

import 'th2_text_mode_test_aux.dart';
import 'th_project_controller_test_aux.dart';
import 'th_test_aux.dart';

const String _th2 =
    'encoding utf-8\n'
    'scrap s1\n'
    '  point 1 1 station -id p1\n'
    'endscrap\n';

/// One question the fake prompt was asked.
class _Question {
  final String filename;
  final bool offerSaveAll;
  final String? activeFilename;

  const _Question(this.filename, this.offerSaveAll, this.activeFilename);
}

/// Unsaved-changes guard plan, phase 1 (§3.2, §4.2): the files are asked
/// about one at a time, in project tree order with files outside the
/// project last, each with its tab active, and each answer does what the
/// plan says.
void main() {
  final bool isEnvironmentReady = THTestAux.ensureTestEnvironment();

  if (!isEnvironmentReady) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator locator = MPLocator();
  final MPGeneralController general = locator.mpGeneralController;

  late Directory tempDir;
  late List<_Question> questions;
  late List<String> messages;
  late Queue<MPUnsavedChangesDecision> answers;
  late MPUnsavedChangesGuard guard;

  /// Runs before each answer, to act while the dialog would be open.
  Future<void> Function(MPUnsavedFile file)? duringPrompt;

  String canonical(String path) =>
      THProjectPathResolver.canonicalize(p.absolute(path));

  String? activeFilename() {
    final List<String> tabs = general.mainWindow.openFileOrder;
    final int index = general.mainWindow.activeTabIndex;

    return (index < tabs.length) ? tabs[index] : null;
  }

  setUp(() async {
    await TH2TextModeTestAux.setUp();
    tempDir = TH2TextModeTestAux.tempDirectory();
    questions = <_Question>[];
    messages = <String>[];
    answers = Queue<MPUnsavedChangesDecision>();
    duringPrompt = null;
    guard = MPUnsavedChangesGuard(
      prompt: (MPUnsavedFile file, {required bool offerSaveAll}) async {
        questions.add(_Question(file.filename, offerSaveAll, activeFilename()));
        await duringPrompt?.call(file);

        return answers.removeFirst();
      },
      waitForFrame: () async {},
      showMessage: messages.add,
    );
  });

  tearDown(() {
    locator.thProjectController.closeProject();
    general.reset();
  });

  String write(String name, String contents) {
    final String path = p.join(tempDir.path, name);

    File(path).writeAsStringSync(contents);

    return canonical(path);
  }

  void addPoint(TH2FileEditController controller) {
    final int scrapMPID = controller.th2File.getScraps().first.mpID;

    controller.setActiveScrap(scrapMPID);
    controller.execute(
      MPAddPointCommand(
        newPoint: THPoint.pointTypeFromString(
          parentMPID: scrapMPID,
          pointTypeString: 'station',
          position: THPositionPart(coordinates: const Offset(5, 5)),
        ),
        posCommand: null,
      ),
    );
  }

  /// A loaded, edited `.th2` controller for [path], with or without a tab.
  Future<TH2FileEditController> editedTH2(
    String path, {
    bool openTab = true,
  }) async {
    final TH2FileEditController controller = general.getTH2FileEditController(
      filename: path,
    );

    await controller.load();
    if (openTab) {
      general.addFileTab(path);
    }
    addPoint(controller);

    return controller;
  }

  TH2FileEditController editedNewFile() {
    final TH2FileEditController controller = general
        .getTH2FileEditControllerForNewFile(
          scrapTHID: 'fresh',
          scrapOptions: const <THCommandOption>[],
          encoding: mpDefaultEncoding,
        );

    general.addFileTab(controller.th2File.filename);
    addPoint(controller);

    return controller;
  }

  String fileText(String path) => File(path).readAsStringSync();

  group('which files and in which order', () {
    test('nothing unsaved: no question, and the action may go on', () async {
      await TH2TextModeTestAux.open(_th2);

      expect(general.unsavedFiles(), isEmpty);
      expect(await guard.confirmDiscardAll(), isTrue);
      expect(questions, isEmpty);
    });

    test(
      'project tree order, then files outside the project in tab order',
      () async {
        final String config = write(
          'thconfig',
          'encoding UTF-8\nsource cave.th\n',
        );
        final String cave = write(
          'cave.th',
          'survey cave\n  input zeta.th2\n  input alpha.th2\nendsurvey\n',
        );
        final String zeta = write('zeta.th2', _th2);
        final String alpha = write('alpha.th2', _th2);
        final String outside = write('outside.th2', _th2);

        await locator.thProjectController.openProject(config);

        expect(locator.thProjectController.projectFileOrder, <String>[
          config,
          cave,
          zeta,
          alpha,
        ]);

        final TH2FileEditController newFile = editedNewFile();

        await editedTH2(outside);
        await editedTH2(alpha, openTab: false);
        await editedTH2(zeta);

        final THTextEditorController caveEditor = general
            .getTextEditorController(cave);

        caveEditor.isDirty = true;

        final List<MPUnsavedFile> files = general.unsavedFiles();

        expect(files.map((MPUnsavedFile file) => file.filename), <String>[
          cave,
          zeta,
          alpha,
          newFile.th2File.filename,
          outside,
        ]);
        expect(files.first.isTH2, isFalse);
        expect(files[1].isTH2, isTrue);
        expect(files[1].displayName, 'zeta');
        expect(
          general
              .unsavedFiles(among: <String>[outside, zeta, config])
              .map((MPUnsavedFile file) => file.filename),
          <String>[zeta, outside],
        );
      },
    );

    test(
      'a file the project includes twice is listed once, at its first place',
      () async {
        final String config = write(
          'thconfig',
          'encoding UTF-8\nsource a.th\nsource b.th\n',
        );
        final String a = write(
          'a.th',
          'survey a\n  input shared.th2\nendsurvey\n',
        );
        final String b = write(
          'b.th',
          'survey b\n  input shared.th2\n  input own.th2\nendsurvey\n',
        );
        final String shared = write('shared.th2', _th2);
        final String own = write('own.th2', _th2);

        await locator.thProjectController.openProject(config);

        expect(locator.thProjectController.projectFileOrder, <String>[
          config,
          a,
          shared,
          b,
          own,
        ]);
      },
    );
  });

  group('the answers', () {
    late String one;
    late String two;
    late String three;

    setUp(() async {
      one = write('one.th2', _th2);
      two = write('two.th2', _th2);
      three = write('three.th2', _th2);
      await editedTH2(one);
      await editedTH2(two);
      await editedTH2(three);
    });

    test('Save for every file saves them all, one question each', () async {
      answers.addAll(<MPUnsavedChangesDecision>[
        MPUnsavedChangesDecision.save,
        MPUnsavedChangesDecision.save,
        MPUnsavedChangesDecision.save,
      ]);

      expect(await guard.confirmDiscardAll(), isTrue);

      expect(questions.map((_Question question) => question.filename), <String>[
        one,
        two,
        three,
      ]);
      expect(
        questions.map((_Question question) => question.offerSaveAll),
        <bool>[true, true, false],
      );
      for (final String path in <String>[one, two, three]) {
        expect(fileText(path), isNot(_th2));
        expect(
          general.getTH2FileEditControllerIfExists(path)!.hasUnsavedChanges,
          isFalse,
        );
      }
    });

    test('each question shows its file in the active tab', () async {
      answers.addAll(<MPUnsavedChangesDecision>[
        MPUnsavedChangesDecision.discard,
        MPUnsavedChangesDecision.discard,
        MPUnsavedChangesDecision.discard,
      ]);

      expect(await guard.confirmDiscardAll(), isTrue);

      for (final _Question question in questions) {
        expect(question.activeFilename, question.filename);
      }
    });

    test("Save then Don't save saves only the first", () async {
      answers.addAll(<MPUnsavedChangesDecision>[
        MPUnsavedChangesDecision.save,
        MPUnsavedChangesDecision.discard,
        MPUnsavedChangesDecision.discard,
      ]);

      expect(await guard.confirmDiscardAll(), isTrue);

      expect(fileText(one), isNot(_th2));
      expect(fileText(two), _th2);
      expect(fileText(three), _th2);
      expect(
        general.getTH2FileEditControllerIfExists(two)!.hasUnsavedChanges,
        isTrue,
      );
    });

    test('Save all saves this file and the rest without asking', () async {
      answers.addAll(<MPUnsavedChangesDecision>[
        MPUnsavedChangesDecision.discard,
        MPUnsavedChangesDecision.saveAll,
      ]);

      expect(await guard.confirmDiscardAll(), isTrue);

      expect(questions.map((_Question question) => question.filename), <String>[
        one,
        two,
      ]);
      expect(fileText(one), _th2);
      expect(fileText(two), isNot(_th2));
      expect(fileText(three), isNot(_th2));
    });

    test('Cancel stops at once, keeping what was already answered', () async {
      answers.addAll(<MPUnsavedChangesDecision>[
        MPUnsavedChangesDecision.save,
        MPUnsavedChangesDecision.cancel,
      ]);

      expect(await guard.confirmDiscardAll(), isFalse);

      expect(questions.map((_Question question) => question.filename), <String>[
        one,
        two,
      ]);
      expect(fileText(one), isNot(_th2));
      expect(fileText(two), _th2);
      expect(fileText(three), _th2);
      expect(activeFilename(), two);
    });

    test('a file saved while a question is open is skipped', () async {
      duringPrompt = (MPUnsavedFile file) async {
        if (file.filename == one) {
          await general.getTH2FileEditControllerIfExists(two)!.saveTH2File();
        }
      };
      answers.addAll(<MPUnsavedChangesDecision>[
        MPUnsavedChangesDecision.discard,
        MPUnsavedChangesDecision.discard,
      ]);

      expect(await guard.confirmDiscardAll(), isTrue);

      expect(questions.map((_Question question) => question.filename), <String>[
        one,
        three,
      ]);
    });

    test('a second guarded action while one runs is refused', () async {
      bool? nested;

      duringPrompt = (MPUnsavedFile file) async {
        nested ??= await guard.confirmDiscardAll();
      };
      answers.addAll(<MPUnsavedChangesDecision>[
        MPUnsavedChangesDecision.cancel,
      ]);

      expect(await guard.confirmDiscardAll(), isFalse);
      expect(nested, isFalse);
      expect(questions, hasLength(1));
      expect(guard.isRunning, isFalse);
    });

    test('confirmDiscard asks only about the files given', () async {
      answers.add(MPUnsavedChangesDecision.discard);

      expect(await guard.confirmDiscard(<String>[two]), isTrue);

      expect(questions.map((_Question question) => question.filename), <String>[
        two,
      ]);
      expect(questions.single.offerSaveAll, isFalse);
    });
  });

  group('tabs and new files', () {
    test('a tab-less file gets a tab, which stays open after Cancel', () async {
      final String tabless = write('tabless.th2', _th2);
      final TH2FileEditController controller = await editedTH2(
        tabless,
        openTab: false,
      );

      expect(general.hasOpenTab(tabless), isFalse);
      answers.add(MPUnsavedChangesDecision.cancel);

      expect(await guard.confirmDiscardAll(), isFalse);

      expect(questions.single.activeFilename, tabless);
      expect(general.hasOpenTab(tabless), isTrue);
      expect(
        general.getTH2FileEditControllerIfExists(tabless),
        same(controller),
      );
      expect(controller.hasUnsavedChanges, isTrue);
    });

    test('a new file whose Save As is cancelled stops the action', () async {
      final TH2TextModeFakeFilePicker picker =
          TH2TextModeTestAux.installPicker();
      final String later = write('later.th2', _th2);
      final TH2FileEditController newFile = editedNewFile();

      await editedTH2(later);
      picker.result = null;
      answers.add(MPUnsavedChangesDecision.save);

      expect(await guard.confirmDiscardAll(), isFalse);

      expect(questions.map((_Question question) => question.filename), <String>[
        newFile.th2File.filename,
      ]);
      expect(picker.saveFileCalls, 1);
      expect(fileText(later), _th2);
      expect(messages, isEmpty);
    });

    test('Save all with a failure stops at the failing file', () async {
      final TH2TextModeFakeFilePicker picker =
          TH2TextModeTestAux.installPicker();
      final String first = write('first.th2', _th2);
      final TH2FileEditController newFile = editedNewFile();

      await editedTH2(first);
      picker.result = null;
      answers.add(MPUnsavedChangesDecision.saveAll);

      expect(await guard.confirmDiscardAll(), isFalse);

      expect(questions.map((_Question question) => question.filename), <String>[
        newFile.th2File.filename,
      ]);
      expect(fileText(first), _th2);
      expect(activeFilename(), newFile.th2File.filename);
    });
  });

  group('save failures', () {
    /// An edited file whose folder is deleted afterwards, so writing it
    /// throws on every platform.
    Future<String> unwritable(String name, {bool openTab = true}) async {
      final Directory folder = Directory(p.join(tempDir.path, 'gone_$name'))
        ..createSync();
      final String path = canonical(p.join(folder.path, '$name.th2'));

      File(path).writeAsStringSync(_th2);
      await editedTH2(path, openTab: openTab);
      folder.deleteSync(recursive: true);

      return path;
    }

    test('a save that throws stops the action and names the file', () async {
      final String broken = await unwritable('cave');
      final String later = write('later.th2', _th2);

      await editedTH2(later);
      answers.add(MPUnsavedChangesDecision.save);

      expect(await guard.confirmDiscardAll(), isFalse);

      expect(guard.isRunning, isFalse);
      expect(questions.map((_Question question) => question.filename), <String>[
        broken,
      ]);
      expect(messages, hasLength(1));
      expect(messages.single, contains('cave'));
      expect(fileText(later), _th2);
      expect(
        general.getTH2FileEditControllerIfExists(broken)!.hasUnsavedChanges,
        isTrue,
      );
    });

    test(
      'Save all with a throwing save stops there and names that file',
      () async {
        final String first = write('first.th2', _th2);

        await editedTH2(first);

        final String broken = await unwritable('passage');

        answers.add(MPUnsavedChangesDecision.saveAll);

        expect(await guard.confirmDiscardAll(), isFalse);

        expect(
          questions.map((_Question question) => question.filename),
          <String>[first],
        );
        expect(fileText(first), isNot(_th2));
        expect(messages, hasLength(1));
        expect(messages.single, contains('passage'));
        expect(activeFilename(), broken);
      },
    );

    for (final bool openTab in <bool>[true, false]) {
      test('_Save all_ shows the drawing that is not saved '
          '(open tab: $openTab)', () async {
        final String drawing = await unwritable('cave', openTab: openTab);
        final String later = write('later.th2', _th2);

        await editedTH2(later);
        expect(activeFilename(), later);

        expect(await guard.saveAll(), isFalse);

        final TH2FileEditController controller = general
            .getTH2FileEditControllerIfExists(drawing)!;

        expect(messages.single, contains('cave'));
        expect(activeFilename(), drawing);
        expect(controller.saveFailure!.cause, THTextSaveFailureCause.write);
        expect(controller.hasUnsavedChanges, isTrue);

        /// The files without a tab come last.
        expect(fileText(later), openTab ? _th2 : isNot(_th2));
      });
    }

    test('_Save all_ shows the drawing whose text has problems', () async {
      final String invalid = write('invalid.th2', _th2);
      final String later = write('later.th2', _th2);
      final TH2FileEditController controller = await editedTH2(invalid);

      await TH2TextModeTestAux.enter(controller);
      TH2TextModeTestAux.edit(
        controller,
        _th2.replaceFirst('point 1 1', 'point'),
      );
      await editedTH2(later);
      expect(activeFilename(), later);

      expect(await guard.saveAll(), isFalse);

      expect(messages, isEmpty);
      expect(activeFilename(), invalid);
      expect(controller.showTextApplyRejection, isTrue);
      expect(fileText(invalid), _th2);
    });

    test('_Save all_ shows the text file that is not saved', () async {
      final String broken = write('broken.th', 'survey a\nendsurvey\n');
      final String later = write('later.th2', _th2);
      final THTextEditorController text = general.getTextEditorController(
        broken,
      );

      general.addFileTab(broken);
      await text.loadFile(broken);
      text.setContent('encoding ISO8859-1\n# €\n');
      await editedTH2(later);
      expect(activeFilename(), later);

      expect(await guard.saveAll(), isFalse);

      expect(messages.single, contains('broken'));
      expect(activeFilename(), broken);
      expect(text.saveFailure!.cause, THTextSaveFailureCause.encoding);
      expect(fileText(later), _th2);
      expect(guard.isRunning, isFalse);
    });

    /// Opens a project of two `.th` files, both changed without a tab, as a
    /// project command does. Their encoding lacks a character of [text].
    Future<(String, String)> changeWithoutTab(String text) async {
      final Directory folder = Directory(p.join(tempDir.path, 'cave'))
        ..createSync();
      final String config = write(
        p.join('cave', 'thconfig'),
        'encoding UTF-8\nsource a.th\nsource b.th\n',
      );
      final String first = write(
        p.join('cave', 'a.th'),
        'survey a\nendsurvey\n',
      );
      final String second = write(
        p.join('cave', 'b.th'),
        'survey b\nendsurvey\n',
      );
      final THProjectController project = locator.thProjectController;

      expect(folder.existsSync(), isTrue);
      await project.openProject(config);
      for (final String path in <String>[first, second]) {
        await THProjectControllerTestAux.editAndFlush(
          project,
          filePath: path,
          content: text,
        );
      }

      return (first, second);
    }

    for (final THTextSaveFailureCause cause in <THTextSaveFailureCause>[
      THTextSaveFailureCause.encoding,
      THTextSaveFailureCause.write,
    ]) {
      for (final bool hasController in <bool>[false, true]) {
        test('_Save all_ says why a file without a tab is not saved '
            '(${cause.name}, controller: $hasController)', () async {
          final bool isEncoding = cause == THTextSaveFailureCause.encoding;
          final String text = isEncoding
              ? 'encoding ISO8859-1\n# €\n'
              : 'survey typed\nendsurvey\n';
          final (String first, String second) = await changeWithoutTab(text);

          if (hasController) {
            await general.getTextEditorController(first).loadFile(first);
          }
          if (!isEncoding) {
            Directory(p.dirname(first)).deleteSync(recursive: true);
          }

          /// The tab reads its text when it comes on screen.
          guard.waitForFrame = () async {
            await general
                .getTextEditorControllerIfExists(activeFilename()!)
                ?.loadFile(activeFilename()!);
          };

          expect(await guard.saveAll(), isFalse);

          final THTextEditorController shown = general
              .getTextEditorControllerIfExists(first)!;

          expect(activeFilename(), first);
          expect(shown.content, text);
          expect(shown.isDirty, isTrue);
          expect(shown.saveFailure!.cause, cause);
          expect(shown.saveFailure!.path, first);

          /// It stops there: the other file is neither saved nor shown.
          expect(messages, hasLength(1));
          expect(general.hasOpenTab(second), isFalse);
          expect(
            locator.thProjectController.dirtyFilePaths,
            containsAll(<String>[first, second]),
          );
        });
      }
    }

    test('a file without a tab is asked about with its text', () async {
      const String text = 'survey typed\nendsurvey\n';
      final (String first, String second) = await changeWithoutTab(text);

      duringPrompt = (MPUnsavedFile file) async => expect(
        general.getTextEditorControllerIfExists(file.filename)!.content,
        text,
      );
      answers.add(MPUnsavedChangesDecision.saveAll);

      expect(await guard.confirmDiscardAll(), isTrue);
      expect(questions, hasLength(1));
      expect(fileText(first), text);
      expect(fileText(second), text);
    });

    test('Cancel and Don\'t save show no message', () async {
      final String one = write('one.th2', _th2);
      final String two = write('two.th2', _th2);

      await editedTH2(one);
      await editedTH2(two);
      answers.addAll(<MPUnsavedChangesDecision>[
        MPUnsavedChangesDecision.discard,
        MPUnsavedChangesDecision.cancel,
      ]);

      expect(await guard.confirmDiscardAll(), isFalse);
      expect(messages, isEmpty);
    });
  });
}
