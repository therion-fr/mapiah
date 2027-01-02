// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:io' show FileSystemException;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_memory_file_system.dart';
import 'package:mapiah/src/auxiliary/mp_text_undo_history.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th2_text_edit_controller.dart';
import 'package:mapiah/src/controllers/th_text_file_save_result.dart';
import 'package:mapiah/src/controllers/th_text_save_failure.dart';
import 'package:mapiah/src/controllers/types/th2_edit_mode.dart';
import 'package:mapiah/src/elements/th_element.dart';
import 'package:mapiah/src/underock/mp_underock_drawing_writer.dart';

import 'mp_underock_fake_server.dart';
import 'mp_underock_host_test_aux.dart';
import 'th2_text_mode_test_aux.dart';
import 'th_test_aux.dart';

/// A drawing Mapiah does not write as it reads it: an option of its line is
/// between the points.
const String _untidy =
    'encoding  utf-8\n'
    'scrap s1\n'
    '  point 1 1   station -id p1\n'
    '  line wall\n'
    '    5 5\n'
    '    close on\n'
    '    6 6\n'
    '  endline\n'
    'endscrap\n';

/// Its encoding lacks characters.
const String _latin1 =
    'encoding iso8859-1\n'
    'scrap s1\n'
    '  point 1 1 label -text "a"\n'
    'endscrap\n';

const String _broken = 'encoding utf-8\nscrap s1\n  point\nendscrap\n';

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  late MPUnderockHostTestAux aux;
  late MPUnderockFakeServer server;
  late MPUnderockDrawingWriter writer;

  setUp(() async {
    aux = MPUnderockHostTestAux(isInFrame: false);
    server = aux.server
      ..addText('plan.th2', _untidy)
      ..addText('casse.th2', _broken)
      ..addText('latin.th2', _latin1);
    await aux.start();
    addTearDown(aux.dispose);
    writer = MPUnderockDrawingWriter(aux.fileSystem);
    server.requests.clear();
  });

  String inMemory(String path) =>
      aux.fileSystem.readAsStringSync(aux.fileSystem.pathOf(path));

  Future<TH2FileEditController> enterText(String path) async {
    final TH2FileEditController drawing = await aux.openDrawing(path);

    if (drawing.editMode != TH2EditMode.text) {
      await TH2TextModeTestAux.enter(drawing);
    }

    return drawing;
  }

  test('a file that is only open is never written', () async {
    for (final String path in <String>['plan.th2', 'casse.th2']) {
      final TH2FileEditController drawing = await aux.openDrawing(path);

      expect(writer.isUnsaved(drawing), isFalse);
      expect(await writer.write(drawing), TH2FileSaveStatus.alreadySaved);
      await drawing.enterTextMode();
      expect(await writer.write(drawing), TH2FileSaveStatus.alreadySaved);
    }

    await pumpEventQueue();
    expect(server.requests, isEmpty);
  });

  test('a written drawing keeps its history and its selection', () async {
    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    MPUnderockHostTestAux.movePoint(drawing, const Offset(7, 7));
    MPUnderockHostTestAux.movePoint(drawing, const Offset(8, 8));

    final THPoint point = drawing.th2File.getPoints().single;

    drawing.selectionController.setSelectedElements(<THElement>[point]);
    expect(writer.isUnsaved(drawing), isTrue);
    expect(await writer.write(drawing), TH2FileSaveStatus.saved);
    expect(writer.isUnsaved(drawing), isFalse);
    expect(inMemory('plan.th2'), contains('point 8 8'));
    expect(drawing.undoCount, 2);
    expect(drawing.diskTextRevision, 0);
    expect(drawing.selectionController.mpSelectedElementsLogical.keys, <int>[
      point.mpID,
    ]);

    drawing.undo();
    expect(writer.isUnsaved(drawing), isTrue);
    await writer.write(drawing);
    expect(inMemory('plan.th2'), contains('point 7 7'));

    drawing.redo();
    await writer.write(drawing);
    expect(inMemory('plan.th2'), contains('point 8 8'));
  });

  test('a drawing whose changes are all undone gets its bytes back', () async {
    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    MPUnderockHostTestAux.movePoint(drawing, const Offset(7, 7));

    /// Nothing is written yet: there is nothing to give back.
    drawing.undo();
    expect(writer.writeOriginal(drawing), isFalse);

    drawing.redo();
    await writer.write(drawing);
    expect(inMemory('plan.th2'), isNot(contains('    close on')));
    expect(writer.writeOriginal(drawing), isFalse);

    drawing.undo();
    expect(drawing.hasUnsavedChanges, isFalse);
    expect(writer.isUnsaved(drawing), isTrue);
    expect(writer.writeOriginal(drawing), isTrue);
    expect(writer.isUnsaved(drawing), isFalse);
    expect(inMemory('plan.th2'), _untidy);
    expect(drawing.hasRedo, isTrue);
  });

  test('a drawing with a byte order mark is written as UTF-8', () async {
    const String wrong =
        'encoding iso8859-1\n'
        'scrap s1\n'
        '  point 1 1 label -text "été"\n'
        'endscrap\n';
    final String right = wrong
        .replaceFirst('iso8859-1', 'UTF-8')
        .replaceFirst('été', 'œil vif');
    final Uint8List original = Uint8List.fromList(<int>[
      0xEF, 0xBB, 0xBF, // A byte order mark
      ...utf8.encode(wrong),
    ]);
    final String filename = aux.fileSystem.pathOf('latin.th2');

    aux.fileSystem.writeAsBytesSync(filename, original);

    final TH2FileEditController drawing = await aux.openDrawing('latin.th2');

    TH2TextModeTestAux.setPointText(drawing, 'œil vif');
    expect(await writer.write(drawing), TH2FileSaveStatus.saved);
    expect(aux.fileSystem.readAsBytesSync(filename), utf8.encode(right));

    drawing.undo();
    expect(writer.writeOriginal(drawing), isTrue);
    expect(aux.fileSystem.readAsBytesSync(filename), original);
  });

  test('a save of the person gives the file another original', () async {
    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    MPUnderockHostTestAux.movePoint(drawing, const Offset(7, 7));
    await writer.write(drawing);
    expect(await drawing.saveTH2File(), TH2FileSaveStatus.saved);
    expect(writer.isUnsaved(drawing), isFalse);

    final String saved = inMemory('plan.th2');

    MPUnderockHostTestAux.movePoint(drawing, const Offset(8, 8));
    await writer.write(drawing);
    drawing.undo();
    await writer.write(drawing);
    expect(inMemory('plan.th2'), saved);
    expect(saved, contains('point 7 7'));
  });

  test('the steps before a save of the person are written too', () async {
    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    MPUnderockHostTestAux.movePoint(drawing, const Offset(7, 7));
    await writer.write(drawing);
    expect(await drawing.saveTH2File(), TH2FileSaveStatus.saved);

    final String saved = inMemory('plan.th2');

    expect(writer.isUnsaved(drawing), isFalse);

    drawing.undo();
    expect(writer.isUnsaved(drawing), isTrue);
    expect(await writer.write(drawing), TH2FileSaveStatus.saved);
    expect(writer.isUnsaved(drawing), isFalse);
    expect(drawing.hasUnsavedChanges, isTrue);
    expect(inMemory('plan.th2'), contains('point 1 1   station'));

    /// Back at the save, the file is the one the person saved.
    drawing.redo();
    expect(drawing.hasUnsavedChanges, isFalse);
    expect(writer.isUnsaved(drawing), isTrue);
    expect(writer.writeOriginal(drawing), isTrue);
    expect(writer.isUnsaved(drawing), isFalse);
    expect(inMemory('plan.th2'), saved);
  });

  test('a valid text is written as typed, a refused one is not', () async {
    final TH2FileEditController drawing = await enterText('plan.th2');
    final TH2TextEditController session = drawing.textEditController!;
    final String typed = session.content.replaceFirst(
      'point 1 1',
      'point   7   7',
    );

    TH2TextModeTestAux.edit(drawing, typed);
    session.setCursorPosition(line: 2, column: 9);

    final int sessionRevision = session.sessionRevision;

    expect(await writer.write(drawing), TH2FileSaveStatus.saved);
    expect(inMemory('plan.th2'), typed);
    expect(session.content, typed);
    expect(session.sessionRevision, sessionRevision);
    expect((session.cursorLine, session.cursorColumn), (2, 9));
    expect(session.canUndo, isTrue);

    TH2TextModeTestAux.edit(drawing, typed.replaceFirst('station', ''));
    expect(await writer.write(drawing), TH2FileSaveStatus.textHasProblems);
    expect(inMemory('plan.th2'), typed);
    expect(writer.isUnsaved(drawing), isTrue);
    expect(drawing.showTextApplyRejection, isFalse);

    await drawing.discardTextEdits();
    expect(await writer.write(drawing), TH2FileSaveStatus.saved);
    expect(inMemory('plan.th2'), _untidy);
  });

  test('a text back on the canvas is written as a drawing', () async {
    final TH2FileEditController drawing = await enterText('plan.th2');

    TH2TextModeTestAux.edit(
      drawing,
      drawing.textEditController!.content.replaceFirst(
        'point 1 1',
        'point   7   7',
      ),
    );
    await writer.write(drawing);
    await drawing.leaveTextMode();
    expect(await writer.write(drawing), TH2FileSaveStatus.saved);
    expect(drawing.hasUndo, isTrue);

    drawing.undo();
    await writer.write(drawing);
    expect(inMemory('plan.th2'), _untidy);
  });

  test('a text is written in the encoding it names', () async {
    final TH2FileEditController drawing = await enterText('plan.th2');
    final String typed =
        '${drawing.textEditController!.content.replaceFirst('utf-8', 'iso8859-1')}'
        '# été\n';

    TH2TextModeTestAux.edit(drawing, typed);
    expect(await writer.write(drawing), TH2FileSaveStatus.saved);

    final Uint8List bytes = aux.fileSystem.readAsBytesSync(
      aux.fileSystem.pathOf('plan.th2'),
    );

    expect(bytes, latin1.encode(typed));
  });

  for (final bool textMode in <bool>[false, true]) {
    test('a character the encoding lacks is said, and nothing is written '
        '(${textMode ? 'text' : 'canvas'})', () async {
      final TH2FileEditController drawing = await aux.openDrawing('latin.th2');

      Future<void> change(String text) async {
        if (textMode) {
          TH2TextModeTestAux.edit(
            drawing,
            _latin1.replaceFirst('"a"', '"$text"'),
          );
        } else {
          TH2TextModeTestAux.setPointText(drawing, text);
        }
      }

      if (textMode) {
        await TH2TextModeTestAux.enter(drawing);
      }
      await change('3 €');
      expect(await writer.write(drawing), TH2FileSaveStatus.textHasProblems);
      expect(drawing.saveFailure!.cause, THTextSaveFailureCause.encoding);
      expect(drawing.saveFailure!.unencodable!.character, '€');
      expect(inMemory('latin.th2'), _latin1);
      expect(writer.isUnsaved(drawing), isTrue);
      expect(drawing.showTextApplyRejection, isFalse);

      await change('3 e');
      expect(await writer.write(drawing), TH2FileSaveStatus.saved);
      expect(drawing.saveFailure, isNull);
      expect(inMemory('latin.th2'), contains('3 e'));
    });
  }

  test('another problem of the text only has its markers', () async {
    final TH2FileEditController drawing = await enterText('latin.th2');

    TH2TextModeTestAux.edit(drawing, _latin1.replaceFirst('1 1', ''));
    expect(await writer.write(drawing), TH2FileSaveStatus.textHasProblems);
    expect(drawing.saveFailure, isNull);
  });

  test('a file that can not be written is said', () async {
    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    /// Something else has the path of the drawing.
    final MPUnderockDrawingWriter failing = MPUnderockDrawingWriter(
      MPMemoryFileSystem()
        ..createDirectorySync(drawing.filename, recursive: true),
    );

    MPUnderockHostTestAux.movePoint(drawing, const Offset(7, 7));
    await expectLater(
      failing.write(drawing),
      throwsA(isA<FileSystemException>()),
    );
    expect(drawing.saveFailure!.cause, THTextSaveFailureCause.write);

    /// Once it is written, it is no longer damaged.
    expect(await writer.write(drawing), TH2FileSaveStatus.saved);
    expect(drawing.saveFailure, isNull);
    expect(drawing.mustRewriteFile, isFalse);
    drawing.undo();
    await writer.write(drawing);
    expect(inMemory('plan.th2'), _untidy);
  });

  test('a text that changes during its reading is not written', () async {
    final TH2FileEditController drawing = await enterText('plan.th2');
    final String content = drawing.textEditController!.content;

    TH2TextModeTestAux.edit(drawing, '$content# a\n');

    final Future<TH2FileSaveStatus> write = writer.write(drawing);

    TH2TextModeTestAux.edit(drawing, '$content# b\n');
    expect(await write, TH2FileSaveStatus.cancelled);
    expect(inMemory('plan.th2'), _untidy);
  });

  test('a corrected file is saved once it is a drawing', () async {
    final TH2FileEditController drawing = await enterText('casse.th2');
    final String corrected = _broken.replaceFirst(
      'point',
      'point 1 1 station -id p1',
    );

    expect(drawing.isBroken, isTrue);
    TH2TextModeTestAux.edit(drawing, corrected);
    expect(await writer.write(drawing), TH2FileSaveStatus.saved);
    expect(inMemory('casse.th2'), corrected);
    expect(drawing.isBroken, isTrue);

    await drawing.leaveTextMode();
    expect(drawing.hasUnsavedBaseline, isTrue);
    expect(await writer.write(drawing), TH2FileSaveStatus.saved);
    expect(drawing.hasUnsavedBaseline, isFalse);
    expect(drawing.hasUnsavedChanges, isFalse);
    expect(inMemory('casse.th2'), corrected);
  });

  test('a corrected file that has a history keeps it', () async {
    final TH2FileEditController drawing = await enterText('casse.th2');

    TH2TextModeTestAux.edit(
      drawing,
      _broken.replaceFirst('point', 'point 1 1 station -id p1'),
    );
    await drawing.leaveTextMode();
    MPUnderockHostTestAux.movePoint(drawing, const Offset(7, 7));
    await writer.write(drawing);
    expect(inMemory('casse.th2'), contains('point 7 7'));
    expect(drawing.hasUndo, isTrue);

    drawing.undo();
    await writer.write(drawing);
    expect(inMemory('casse.th2'), contains('point 1 1'));
    expect(drawing.hasRedo, isTrue);
  });

  test('an undo that shows a text with errors writes nothing of it', () async {
    final TH2FileEditController drawing = await enterText('plan.th2');
    final TH2TextEditController session = drawing.textEditController!;

    void step(String from, String to) => session.setContent(
      session.content.replaceFirst(from, to),
      undoMode: MPTextUndoMode.command,
    );

    step('point 1 1', 'point 1');
    step('point 1 ', 'point 1 9 ');
    step('5 5', '5 8');
    await drawing.leaveTextMode();
    expect(await writer.write(drawing), TH2FileSaveStatus.saved);

    final Set<TH2FileSaveStatus> statuses = <TH2FileSaveStatus>{};
    final Set<String> files = <String>{};

    /// The writer comes at each moment of the undo.
    Future<void> undoAndWrite() async {
      drawing.requestUndo();

      do {
        statuses.add(await writer.write(drawing));
        files.add(inMemory('plan.th2'));
        await Future<void>.delayed(const Duration(milliseconds: 1));
      } while (drawing.isOperationBusy);

      statuses.add(await writer.write(drawing));
      files.add(inMemory('plan.th2'));
    }

    await undoAndWrite();
    expect(drawing.editMode, TH2EditMode.canvas);

    final String before = inMemory('plan.th2');

    expect(before, allOf(contains('point 1 9 '), contains('5 5')));
    statuses.clear();
    files.clear();
    await undoAndWrite();
    expect(drawing.editMode, TH2EditMode.text);
    expect(drawing.textEditController!.diagnostics, isNotEmpty);
    expect(statuses, contains(TH2FileSaveStatus.textHasProblems));
    expect(files, <String>{before});
    expect(writer.isUnsaved(drawing), isTrue);
  });
}
