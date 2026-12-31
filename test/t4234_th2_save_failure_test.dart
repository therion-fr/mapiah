// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show TextRange;

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_encoding_aux.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th2_text_edit_controller.dart';
import 'package:mapiah/src/controllers/th_text_file_save_result.dart';
import 'package:mapiah/src/controllers/th_text_save_failure.dart';
import 'package:mapiah/src/controllers/types/th2_edit_mode.dart';
import 'package:mapiah/src/elements/command_options/th_command_option.dart';
import 'package:path/path.dart' as p;

import 'th2_text_mode_test_aux.dart';
import 'th_test_aux.dart';

const String _text =
    'encoding ISO8859-1\n'
    'scrap s1\n'
    '  point 1 1 label -text "a"\n'
    'endscrap\n';

/// Why the last save of a drawing failed.
void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  setUp(TH2TextModeTestAux.setUp);

  tearDown(() {
    TH2FileEditControllerBase.beforeSaveAsImageRebaseForTesting = null;
    TH2FileEditControllerBase.beforeWriteFileForTesting = null;
    MPLocator().mpGeneralController.reset();
  });

  void failWrites() {
    TH2FileEditControllerBase.beforeWriteFileForTesting = () =>
        throw const FileSystemException('forced');
  }

  test('a character the encoding lacks', () async {
    final TH2FileEditController controller = await TH2TextModeTestAux.open(
      _text,
    );

    TH2TextModeTestAux.setPointText(controller, '3 €');
    expect(controller.saveFailure, isNull);
    await expectLater(controller.saveTH2File(), throwsA(anything));

    final String text = controller.serializeForTextMode().$1;

    expect(
      controller.saveFailure,
      THTextSaveFailure(
        cause: THTextSaveFailureCause.encoding,
        path: controller.th2File.filename,
        unencodable: MPUnencodableCharacter(
          character: '€',
          line: 3,
          offset: text.indexOf('€'),
        ),
        encodingName: 'ISO8859-1',
      ),
    );
    expect(controller.canDismissSaveFailure, isFalse);
    expect(controller.mustRewriteFile, isFalse);
    expect(TH2TextModeTestAux.readFile(controller), _text);

    /// The next change doesn't hide it: the file is still not saved.
    TH2TextModeTestAux.setPointText(controller, '3 e');
    expect(controller.saveFailure, isNotNull);
    expect(await controller.saveTH2File(), TH2FileSaveStatus.saved);
    expect(controller.saveFailure, isNull);
  });

  test('a character the encoding of a new drawing lacks', () async {
    final TH2TextModeFakeFilePicker picker = TH2TextModeTestAux.installPicker();
    final TH2FileEditController controller = MPLocator().mpGeneralController
        .getTH2FileEditControllerForNewFile(
          scrapTHID: '3€',
          scrapOptions: const <THCommandOption>[],
          encoding: 'ISO8859-1',
        );

    await expectLater(controller.saveAsTH2File(), throwsA(anything));

    expect(picker.saveFileCalls, 0);
    expect(controller.saveFailure!.cause, THTextSaveFailureCause.encoding);
    expect(
      controller.saveFailure!.unencodable,
      MPUnencodableCharacter(
        character: '€',
        line: 2,
        offset: controller.serializeForTextMode().$1.indexOf('€'),
      ),
    );
    expect(controller.saveFailure!.encodingName, 'ISO8859-1');
  });

  test('a file that can not be written', () async {
    final TH2FileEditController controller = await TH2TextModeTestAux.open(
      _text,
    );

    TH2TextModeTestAux.setPointText(controller, 'b');
    failWrites();
    await controller.save();

    expect(controller.saveFailure!.cause, THTextSaveFailureCause.write);
    expect(controller.saveFailure!.path, controller.th2File.filename);
    expect(controller.saveFailure!.detail, contains('forced'));

    /// The file may be cut: undoing the change is not enough.
    controller.undo();
    expect(controller.saveFailure, isNotNull);
    TH2FileEditControllerBase.beforeWriteFileForTesting = null;
    await controller.save();
    expect(controller.saveFailure, isNull);
  });

  test('something else', () async {
    final TH2FileEditController controller = await TH2TextModeTestAux.open(
      _text,
    );

    TH2TextModeTestAux.setPointText(controller, 'b');
    TH2FileEditControllerBase.beforeWriteFileForTesting = () =>
        throw StateError('forced');
    await expectLater(controller.saveTH2File(), throwsStateError);

    expect(
      controller.saveFailure!.cause,
      THTextSaveFailureCause.otherInDrawing,
    );
    expect(controller.saveFailure!.detail, contains('forced'));
    expect(controller.mustRewriteFile, isFalse);
  });

  test('it goes when the change is undone', () async {
    final TH2FileEditController controller = await TH2TextModeTestAux.open(
      _text,
    );

    TH2TextModeTestAux.setPointText(controller, '3 €');
    await controller.save();
    expect(controller.saveFailure, isNotNull);
    controller.undo();
    expect(controller.saveFailure, isNull);
  });

  test('Save As names the chosen file, and its failure can be closed when '
      'the drawing has no change', () async {
    final TH2TextModeFakeFilePicker picker = TH2TextModeTestAux.installPicker();
    final Directory directory = TH2TextModeTestAux.tempDirectory();
    final TH2FileEditController controller = await TH2TextModeTestAux.open(
      _text,
      directory: directory,
    );
    final String target = p.join(directory.path, 'copy.th2');

    picker.result = Uri.file(p.join(directory.path, 'copy'));
    failWrites();
    await expectLater(
      controller.saveAsTH2File(),
      throwsA(isA<FileSystemException>()),
    );

    expect(controller.saveFailure!.cause, THTextSaveFailureCause.write);
    expect(controller.saveFailure!.path, target);
    expect(controller.canDismissSaveFailure, isTrue);
    controller.dismissSaveFailure();
    expect(controller.saveFailure, isNull);

    await expectLater(controller.saveAsTH2File(), throwsA(anything));
    TH2FileEditControllerBase.beforeWriteFileForTesting = null;
    expect(await controller.saveAsTH2File(), TH2FileSaveStatus.saved);
    expect(controller.saveFailure, isNull);
  });

  test('a file dialog that can not write names its file', () async {
    final TH2TextModeFakeFilePicker picker = TH2TextModeTestAux.installPicker();
    final Directory directory = TH2TextModeTestAux.tempDirectory();
    final TH2FileEditController controller = await TH2TextModeTestAux.open(
      _text,
      directory: directory,
    );
    final String target = p.join(directory.path, 'copy.th2');

    picker.error = FileSystemException('forced', target);
    await expectLater(
      controller.saveAsTH2File(),
      throwsA(isA<FileSystemException>()),
    );
    expect(controller.saveFailure!.cause, THTextSaveFailureCause.write);
    expect(controller.saveFailure!.path, target);
    expect(controller.hasUnsavedChanges, isFalse);
  });

  test('Save As of a character the encoding lacks says it too', () async {
    final TH2TextModeFakeFilePicker picker = TH2TextModeTestAux.installPicker();
    final TH2FileEditController controller = await TH2TextModeTestAux.open(
      _text,
    );

    TH2TextModeTestAux.setPointText(controller, '3 €');
    await expectLater(controller.saveAsTH2File(), throwsA(anything));
    expect(picker.saveFileCalls, 0);
    expect(controller.saveFailure!.unencodable!.character, '€');
  });

  test('from the canvas, the character is selected in text mode', () async {
    final TH2FileEditController controller = await TH2TextModeTestAux.open(
      _text,
    );

    TH2TextModeTestAux.setPointText(controller, '3 €');
    await controller.save();
    controller.revealUnencodableCharacter();
    await pumpEventQueue();

    expect(controller.editMode, TH2EditMode.text);

    final TH2TextEditController session = controller.textEditController!;
    final int offset = session.content.indexOf('€');

    expect(
      session.pendingSelectionRange,
      TextRange(start: offset, end: offset + 1),
    );
    expect(controller.saveFailure, isNotNull);

    /// The text says itself which character to replace once it is typed on.
    TH2TextModeTestAux.edit(
      controller,
      session.content
          .replaceFirst('€', 'e')
          .replaceFirst('endscrap', '# →\nendscrap'),
    );
    controller.revealUnencodableCharacter();
    await pumpEventQueue();
    expect(controller.saveFailure!.unencodable!.character, '→');
    expect(controller.saveFailure!.unencodable!.line, 4);

    TH2TextModeTestAux.edit(
      controller,
      session.content.replaceFirst('ISO8859-1', 'UTF-8'),
    );
    expect(await controller.saveTH2File(), TH2FileSaveStatus.saved);
    expect(controller.saveFailure, isNull);
    expect(
      File(controller.th2File.filename).readAsBytesSync(),
      utf8.encode(session.content),
    );
  });

  test('it goes when the text edits are discarded', () async {
    final TH2FileEditController controller = await TH2TextModeTestAux.open(
      _text,
    );

    await TH2TextModeTestAux.enter(controller);
    TH2TextModeTestAux.edit(controller, '$_text# €\n');
    controller.noteSaveFailure(null);
    expect(controller.saveFailure!.unencodable!.line, 5);
    await controller.discardTextEdits();
    expect(controller.saveFailure, isNull);
  });
}
