// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th2_text_edit_controller.dart';
import 'package:mapiah/src/controllers/th_project_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/controllers/th_text_file_save_result.dart';
import 'package:path/path.dart' as p;

import 'th2_text_mode_test_aux.dart';
import 'th_test_aux.dart';

const List<int> _byteOrderMark = <int>[0xEF, 0xBB, 0xBF];

/// "é" in ISO8859-1, which is not valid UTF-8.
const int _invalidByte = 0xE9;

const String _dataText = 'survey one\r\n  # été\nendsurvey\n';

const String _configText = 'source cave.th\r\n# été\n';

const String _drawingText =
    'encoding utf-8\n'
    'scrap s1\n'
    '  point 1 1 label -text "été"\n'
    'endscrap\n';

/// Therion refuses a file whose first line has text after a byte order mark,
/// so a save writes the file without the mark, and changes nothing else.
void main() {
  THTestAux.ensureTestEnvironment();

  final MPLocator locator = MPLocator();

  setUp(TH2TextModeTestAux.setUp);

  tearDown(() {
    locator.thProjectController.closeProject();
    locator.mpGeneralController.reset();
  });

  /// The bytes of a file without its mark, by what they have.
  Map<String, List<int>> contentsOf(String text) => <String, List<int>>{
    'valid UTF-8': utf8.encode(text),
    'an invalid byte': <int>[
      ...utf8.encode('$text# '),
      _invalidByte,
      ...utf8.encode('\n'),
    ],
  };

  /// Opens the marked file at [path], types a line and saves, then deletes the
  /// line and saves again.
  Future<void> checkTextFile({
    required THProjectController project,
    required String path,
    required List<int> bytes,
    required bool isInProject,
  }) async {
    final List<int> markedBytes = <int>[..._byteOrderMark, ...bytes];
    final File file = File(path);
    final THTextEditorController editor = THTextEditorController(
      projectController: project,
    );

    addTearDown(editor.dispose);
    await editor.loadFile(path);

    final String text = editor.content;

    expect(editor.isProjectBound, isInProject);
    expect(text.codeUnitAt(0), bytes.first);
    expect(editor.isDirty, isFalse);
    expect((await editor.save()).status, THTextFileSaveStatus.alreadySaved);
    expect(file.readAsBytesSync(), markedBytes);

    editor.setContent('$text# more\n');
    expect((await editor.save()).status, THTextFileSaveStatus.saved);
    expect(file.readAsBytesSync(), <int>[...bytes, ...utf8.encode('# more\n')]);

    editor.setContent(text);
    expect((await editor.save()).status, THTextFileSaveStatus.saved);
    expect(file.readAsBytesSync(), bytes);
  }

  for (final (String name, String text) in <(String, String)>[
    ('cave.th', _dataText),
    ('thconfig', _configText),
  ]) {
    for (final MapEntry<String, List<int>> entry in contentsOf(text).entries) {
      test('$name of the project, with ${entry.key}', () async {
        final Directory directory = TH2TextModeTestAux.tempDirectory();
        final String configPath = p.join(directory.path, 'thconfig');
        final String path = p.join(directory.path, name);
        final THProjectController project = THProjectController();

        File(configPath).writeAsStringSync(_configText);
        File(p.join(directory.path, 'cave.th')).writeAsStringSync(_dataText);
        File(path).writeAsBytesSync(<int>[..._byteOrderMark, ...entry.value]);
        await project.openProject(configPath);
        addTearDown(project.closeProject);

        await checkTextFile(
          project: project,
          path: path,
          bytes: entry.value,
          isInProject: true,
        );
      });

      test('$name outside a project, with ${entry.key}', () async {
        final Directory directory = TH2TextModeTestAux.tempDirectory();
        final String path = p.join(directory.path, name);

        File(path).writeAsBytesSync(<int>[..._byteOrderMark, ...entry.value]);

        await checkTextFile(
          project: THProjectController(),
          path: path,
          bytes: entry.value,
          isInProject: false,
        );
      });
    }
  }

  group('.th2 file', () {
    /// [_drawingText] with [label] as the text of its point.
    List<int> bytesWith(String label) =>
        utf8.encode(_drawingText.replaceFirst('été', label));

    Future<TH2FileEditController> openMarked() async {
      final TH2FileEditController controller = await TH2TextModeTestAux.open(
        '${String.fromCharCode(unicodeBomCharacterRune)}$_drawingText',
      );
      final File file = File(controller.th2File.filename);

      expect(controller.isBroken, isFalse);
      expect(controller.hasUnsavedChanges, isFalse);
      expect(file.readAsBytesSync(), <int>[
        ..._byteOrderMark,
        ...utf8.encode(_drawingText),
      ]);

      return controller;
    }

    test('changed in its drawing', () async {
      final TH2FileEditController controller = await openMarked();

      TH2TextModeTestAux.setPointText(controller, 'eau vive');
      expect(await controller.saveTH2File(), TH2FileSaveStatus.saved);
      expect(
        File(controller.th2File.filename).readAsBytesSync(),
        bytesWith('eau vive'),
      );

      controller.undo();
      expect(await controller.saveTH2File(), TH2FileSaveStatus.saved);
      expect(
        File(controller.th2File.filename).readAsBytesSync(),
        bytesWith('été'),
      );
    });

    test('changed in its text', () async {
      final TH2FileEditController controller = await openMarked();
      final TH2TextEditController session = await TH2TextModeTestAux.enter(
        controller,
      );

      expect(session.content, _drawingText);
      TH2TextModeTestAux.edit(
        controller,
        _drawingText.replaceFirst('été', 'eau vive'),
      );
      expect(await controller.saveTH2File(), TH2FileSaveStatus.saved);
      expect(
        File(controller.th2File.filename).readAsBytesSync(),
        bytesWith('eau vive'),
      );
    });
  });
}
