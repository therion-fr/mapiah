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

const String _wrongLine = 'encoding  iso8859-1  # été\r\n';

const String _rightLine = 'encoding  UTF-8  # été\r\n';

/// ISO8859-1 has "é", but not "œ".
const String _dataRest = 'survey one\r\n  # été, œuf\nendsurvey\n';

const String _configRest = 'source cave.th\r\n# été, œuf\n';

const String _drawingRest =
    'scrap s1\r\n'
    '  point 1 1 label -text "été, œuf"\r\n'
    'endscrap\r\n';

/// A file that starts with a byte order mark is UTF-8, whatever encoding its
/// `encoding` line names. A save removes the mark, so it must also correct the
/// line: Therion would read the text in the encoding it names.
void main() {
  THTestAux.ensureTestEnvironment();

  final MPLocator locator = MPLocator();

  setUp(TH2TextModeTestAux.setUp);

  tearDown(() {
    locator.thProjectController.closeProject();
    locator.mpGeneralController.reset();
  });

  /// Opens the marked file at [path], types a line and saves, then deletes the
  /// line and saves again.
  Future<void> checkTextFile({
    required THProjectController project,
    required String path,
    required String rest,
    required bool isInProject,
  }) async {
    final File file = File(path);
    final THTextEditorController editor = THTextEditorController(
      projectController: project,
    );

    addTearDown(editor.dispose);
    await editor.loadFile(path);
    expect(editor.isProjectBound, isInProject);
    expect(editor.content, '$_rightLine$rest');
    expect(editor.isDirty, isFalse);
    expect((await editor.save()).status, THTextFileSaveStatus.alreadySaved);
    expect(file.readAsBytesSync(), <int>[
      ..._byteOrderMark,
      ...utf8.encode('$_wrongLine$rest'),
    ]);

    editor.setContent('$_rightLine$rest# œ\n');
    expect((await editor.save()).status, THTextFileSaveStatus.saved);
    expect(file.readAsBytesSync(), utf8.encode('$_rightLine$rest# œ\n'));

    editor.setContent('$_rightLine$rest');
    expect((await editor.save()).status, THTextFileSaveStatus.saved);
    expect(file.readAsBytesSync(), utf8.encode('$_rightLine$rest'));

    final THTextEditorController reopened = THTextEditorController(
      projectController: THProjectController(),
    );

    addTearDown(reopened.dispose);
    await reopened.loadFile(path);
    expect(reopened.content, '$_rightLine$rest');
  }

  for (final (String name, String rest) in <(String, String)>[
    ('cave.th', _dataRest),
    ('thconfig', _configRest),
  ]) {
    for (final bool isInProject in <bool>[true, false]) {
      test('$name ${isInProject ? 'of' : 'outside'} the project', () async {
        final Directory directory = TH2TextModeTestAux.tempDirectory();
        final String configPath = p.join(directory.path, 'thconfig');
        final String path = p.join(directory.path, name);
        final THProjectController project = THProjectController();

        File(configPath).writeAsStringSync(_configRest);
        File(p.join(directory.path, 'cave.th')).writeAsStringSync(_dataRest);
        File(path).writeAsBytesSync(<int>[
          ..._byteOrderMark,
          ...utf8.encode('$_wrongLine$rest'),
        ]);
        if (isInProject) {
          await project.openProject(configPath);
          addTearDown(project.closeProject);
        }

        await checkTextFile(
          project: project,
          path: path,
          rest: rest,
          isInProject: isInProject,
        );
      });
    }
  }

  group('.th2 file', () {
    /// The drawing as Mapiah reads it, with [label] as the text of its point.
    String drawingWith(String label) =>
        '$_rightLine${_drawingRest.replaceFirst('été, œuf', label)}';

    List<int> bytesOf(TH2FileEditController controller) =>
        File(controller.th2File.filename).readAsBytesSync();

    Future<TH2FileEditController> openMarked() async {
      final TH2FileEditController controller = await TH2TextModeTestAux.open(
        '${String.fromCharCode(unicodeBomCharacterRune)}'
        '$_wrongLine$_drawingRest',
      );

      expect(controller.isBroken, isFalse);
      expect(controller.hasUnsavedChanges, isFalse);
      expect(controller.propertiesController.encoding, 'UTF-8');
      expect(bytesOf(controller), <int>[
        ..._byteOrderMark,
        ...utf8.encode('$_wrongLine$_drawingRest'),
      ]);

      return controller;
    }

    test('changed in its drawing', () async {
      final TH2FileEditController controller = await openMarked();

      TH2TextModeTestAux.setPointText(controller, 'œil vif');
      expect(await controller.saveTH2File(), TH2FileSaveStatus.saved);
      expect(bytesOf(controller), utf8.encode(drawingWith('œil vif')));

      controller.undo();
      expect(await controller.saveTH2File(), TH2FileSaveStatus.saved);
      expect(bytesOf(controller), utf8.encode(drawingWith('été, œuf')));
    });

    test('changed in its text', () async {
      final TH2FileEditController controller = await openMarked();
      final TH2TextEditController session = await TH2TextModeTestAux.enter(
        controller,
      );

      expect(session.content, drawingWith('été, œuf'));
      expect(session.isDirty, isFalse);
      TH2TextModeTestAux.edit(controller, drawingWith('œil vif'));
      expect(await controller.saveTH2File(), TH2FileSaveStatus.saved);
      expect(bytesOf(controller), utf8.encode(drawingWith('œil vif')));
    });

    test('converted in the file properties', () async {
      final TH2FileEditController controller = await openMarked();

      TH2TextModeTestAux.setPointText(controller, 'été sec');
      controller.propertiesController.prepareSetEncoding('ISO8859-1');
      expect(await controller.saveTH2File(), TH2FileSaveStatus.saved);

      final String saved = latin1.decode(bytesOf(controller));

      expect(saved, startsWith('encoding ISO8859-1'));
      expect(saved, contains('-text "été sec"'));
    });
  });
}
