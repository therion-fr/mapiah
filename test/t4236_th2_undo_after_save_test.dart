// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/commands/factories/mp_command_factory.dart';
import 'package:mapiah/src/commands/mp_command.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th2_text_edit_controller.dart';
import 'package:mapiah/src/controllers/th_text_file_save_result.dart';
import 'package:mapiah/src/controllers/types/th2_edit_mode.dart';
import 'package:mapiah/src/elements/command_options/th_command_option.dart';
import 'package:mapiah/src/elements/parts/th_double_part.dart';
import 'package:mapiah/src/elements/parts/th_position_part.dart';
import 'package:mapiah/src/elements/th_element.dart';
import 'package:mapiah/src/elements/types/th_point_type.dart';
import 'package:mapiah/src/mp_file_read_write/th_project_path_resolver.dart';
import 'package:path/path.dart' as p;

import 'th2_text_mode_test_aux.dart';
import 'th_test_aux.dart';

/// The spaces show which lines Mapiah wrote again.
const String _text =
    'encoding  utf-8\n'
    'scrap   s1\n'
    '  point 1 1   station -id p1\n'
    '  point   2 2 label -id p2  -text "a"\n'
    '  line wall   -id l1\n'
    '    5   5\n'
    '    6 6\n'
    '  endline\n'
    'endscrap\n';

const String _broken =
    'encoding utf-8\n'
    'scrap s1\n'
    '  poin 1 1 station -id p1\n'
    'endscrap\n';

/// The path of its image is relative to its folder.
const String _imageText =
    'encoding utf-8\n'
    '##XTHERION## xth_me_image_insert {-36 1 1} 28 "sketches/s.jpg" 0 {}\n'
    'scrap s1\n'
    '  point 1 1 station -id p1\n'
    'endscrap\n';

/// The undo history of a drawing stays after a save, and says whether the
/// drawing is the saved one.
void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator locator = MPLocator();

  setUp(TH2TextModeTestAux.setUp);

  tearDown(() {
    TH2FileEditControllerBase.beforeWriteFileForTesting = null;
    locator.thProjectController.closeProject();
    locator.mpGeneralController.reset();
  });

  THPoint pointOf(TH2FileEditController controller, String thID) =>
      controller.th2File.elementByTHID(thID) as THPoint;

  MPCommand moveCommand(TH2FileEditController controller, double to) {
    final THPoint point = pointOf(controller, 'p1');

    return MPMovePointCommand(
      pointMPID: point.mpID,
      fromPosition: point.position,
      toPosition: THPositionPart(coordinates: Offset(to, to)),
      fromOriginalLineInTH2File: point.originalLineInTH2File,
      toOriginalLineInTH2File: '',
    );
  }

  void move(TH2FileEditController controller, double to) =>
      controller.execute(moveCommand(controller, to));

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

  void expectModified(TH2FileEditController controller, bool isModified) {
    final String path = THProjectPathResolver.canonicalize(
      p.absolute(controller.th2File.filename),
    );

    expect(controller.hasUnsavedChanges, isModified);
    expect(controller.canSave, isModified);
    expect(controller.enableSaveButton, isModified);
    expect(
      locator.thProjectController.dirtyFilePaths.contains(path),
      isModified,
    );
  }

  String drawingText(TH2FileEditController controller) =>
      controller.serializeForTextMode().$1;

  Future<void> save(TH2FileEditController controller) async {
    expect(await controller.saveTH2File(), TH2FileSaveStatus.saved);
    expectModified(controller, false);
    expect(drawingText(controller), TH2TextModeTestAux.readFile(controller));
  }

  group('the saved position', () {
    test('a save keeps the steps to undo and to redo', () async {
      final TH2FileEditController controller = await TH2TextModeTestAux.open(
        _text,
      );

      expectModified(controller, false);
      move(controller, 7);
      move(controller, 8);
      move(controller, 9);
      controller.undo();
      expectModified(controller, true);
      await save(controller);
      expect(controller.undoCount, 2);
      expect(controller.hasUndo, isTrue);
      expect(controller.hasRedo, isTrue);

      controller.undo();
      expectModified(controller, true);
      expect(drawingText(controller), contains('point 7 7'));

      controller.redo();
      expectModified(controller, false);

      controller.redo();
      expectModified(controller, true);
      expect(drawingText(controller), contains('point 9 9'));

      controller.undo();
      expectModified(controller, false);
    });

    test('a state before the save can be saved', () async {
      final TH2FileEditController controller = await TH2TextModeTestAux.open(
        _text,
      );

      move(controller, 7);
      await save(controller);
      controller.undo();
      await save(controller);
      expect(TH2TextModeTestAux.readFile(controller), _text);

      controller.redo();
      expectModified(controller, true);
      await save(controller);
      expect(TH2TextModeTestAux.readFile(controller), contains('point 7 7'));
    });

    test('a change after an undo keeps the way back to the save', () async {
      final TH2FileEditController controller = await TH2TextModeTestAux.open(
        _text,
      );

      move(controller, 7);
      move(controller, 8);
      move(controller, 9);
      await save(controller);

      final String saved = TH2TextModeTestAux.readFile(controller);

      controller.undo();
      controller.undo();
      move(controller, 10);

      /// The two undone steps, their inverses and the new step.
      expect(controller.undoCount, 6);
      expectModified(controller, true);

      for (int step = 0; step < 2; step++) {
        controller.undo();
        expectModified(controller, true);
      }
      controller.undo();
      expectModified(controller, false);
      expect(drawingText(controller), saved);
    });

    test('replacing the last step before the save loses it', () async {
      final TH2FileEditController controller = await TH2TextModeTestAux.open(
        _text,
      );

      move(controller, 7);
      move(controller, 8);
      await save(controller);

      /// Going on with the curve of a line that is being drawn does it.
      controller.executeSubstitutingLastUndo(
        MPSetOptionToElementCommand(
          toOption: THTextCommandOption(
            parentMPID: pointOf(controller, 'p2').mpID,
            textContent: 'b',
          ),
        ),
      );
      expect(drawingText(controller), contains('point 7 7'));
      expect(controller.undoCount, 2);
      expectModified(controller, true);

      controller.undo();
      expectModified(controller, true);
      controller.undo();
      expectModified(controller, true);
      controller.redo();
      controller.redo();
      expectModified(controller, true);

      await save(controller);
      controller.undo();
      expectModified(controller, true);
      controller.redo();
      expectModified(controller, false);
    });

    test('replacing a step after the save keeps it', () async {
      final TH2FileEditController controller = await TH2TextModeTestAux.open(
        _text,
      );

      move(controller, 7);
      await save(controller);
      move(controller, 8);
      controller.executeSubstitutingLastUndo(moveCommand(controller, 9));
      expectModified(controller, true);
      controller.undo();
      expectModified(controller, false);
    });

    test('dropping the last step before the save loses it', () async {
      final TH2FileEditController controller = await TH2TextModeTestAux.open(
        _text,
      );

      move(controller, 7);
      await save(controller);
      controller.revertLastUndoWithoutRedo();
      expect(controller.hasUndo, isFalse);
      expect(drawingText(controller), _text);
      expectModified(controller, true);

      move(controller, 8);
      expectModified(controller, true);
      controller.revertLastUndoWithoutRedo();
      await save(controller);
      expect(TH2TextModeTestAux.readFile(controller), _text);
    });

    test('dropping a step after the save keeps it', () async {
      final TH2FileEditController controller = await TH2TextModeTestAux.open(
        _text,
      );

      move(controller, 7);
      await save(controller);
      move(controller, 8);
      controller.revertLastUndoWithoutRedo();
      expectModified(controller, false);
    });

    test('a failed save does not move it', () async {
      final TH2FileEditController controller = await TH2TextModeTestAux.open(
        _text,
      );

      move(controller, 7);
      await save(controller);
      move(controller, 8);

      /// Not an error of the disk: the file is as it was.
      TH2FileEditControllerBase.beforeWriteFileForTesting = () =>
          throw StateError('forced');
      await expectLater(controller.saveTH2File(), throwsStateError);
      TH2FileEditControllerBase.beforeWriteFileForTesting = null;
      expectModified(controller, true);
      expect(controller.saveFailure, isNotNull);
      expect(controller.undoCount, 2);

      controller.undo();
      expectModified(controller, false);
      expect(controller.saveFailure, isNull);
    });

    test(
      'a file that may be cut stays to save at the saved position',
      () async {
        final TH2FileEditController controller = await TH2TextModeTestAux.open(
          _text,
        );

        move(controller, 7);
        await save(controller);

        final String saved = TH2TextModeTestAux.readFile(controller);

        move(controller, 8);
        TH2FileEditControllerBase.beforeWriteFileForTesting = () =>
            throw const FileSystemException('forced');
        await expectLater(
          controller.saveTH2File(),
          throwsA(isA<FileSystemException>()),
        );
        TH2FileEditControllerBase.beforeWriteFileForTesting = null;
        controller.undo();
        expectModified(controller, true);
        expect(controller.saveFailure, isNotNull);

        await save(controller);
        expect(TH2TextModeTestAux.readFile(controller), saved);
        expect(controller.saveFailure, isNull);
        controller.undo();
        expectModified(controller, true);
      },
    );

    test(
      'a corrected file is to save, and can not become broken again',
      () async {
        final TH2FileEditController controller = await TH2TextModeTestAux.open(
          _broken,
        );

        await TH2TextModeTestAux.enter(controller);
        TH2TextModeTestAux.edit(
          controller,
          _broken.replaceFirst('poin ', 'point '),
        );
        await controller.leaveTextMode();
        expect(controller.hasUndo, isFalse);
        expectModified(controller, true);

        move(controller, 7);
        controller.undo();
        expectModified(controller, true);

        controller.redo();
        await save(controller);
        controller.undo();
        expect(controller.hasUndo, isFalse);
        expect(controller.isBroken, isFalse);
        expectModified(controller, true);
        controller.redo();
        expectModified(controller, false);
      },
    );
  });

  group('undo and redo around a save give the texts back', () {
    Future<void> applyText(TH2FileEditController controller) async {
      await TH2TextModeTestAux.enter(controller);
      TH2TextModeTestAux.edit(
        controller,
        _text
            .replaceFirst('point 1 1   station', 'point   3 3 station')
            .replaceFirst('    6 6\n', '    6 6\n    8   8\n'),
      );
      await controller.leaveTextMode();
      expect(controller.editMode, TH2EditMode.canvas);
    }

    final Map<String, Future<void> Function(TH2FileEditController)> changes =
        <String, Future<void> Function(TH2FileEditController)>{
          'a move': (TH2FileEditController controller) async =>
              move(controller, 7),
          'a removal': (TH2FileEditController controller) async =>
              controller.execute(
                MPCommandFactory.removePointFromExisting(
                  existingPointMPID: pointOf(controller, 'p1').mpID,
                  th2File: controller.th2File,
                ),
              ),
          'an option': (TH2FileEditController controller) async =>
              controller.execute(
                MPSetOptionToElementCommand(
                  toOption: THTextCommandOption(
                    parentMPID: pointOf(controller, 'p2').mpID,
                    textContent: 'b',
                  ),
                ),
              ),
          'a type': (TH2FileEditController controller) async =>
              controller.execute(
                MPCommandFactory.editPointsType(
                  pointMPIDs: <int>[pointOf(controller, 'p1').mpID],
                  newPointType: THPointType.altitude,
                  unknownPLAType: '',
                ),
              ),
          'an applied text': applyText,
        };

    for (final MapEntry<String, Future<void> Function(TH2FileEditController)>
        change
        in changes.entries) {
      test(change.key, () async {
        final TH2FileEditController controller = await TH2TextModeTestAux.open(
          _text,
        );

        await change.value(controller);
        await save(controller);

        final String saved = TH2TextModeTestAux.readFile(controller);

        expect(saved, isNot(_text));
        controller.undo();
        expect(controller.hasUndo, isFalse);
        expectModified(controller, true);
        controller.redo();
        expectModified(controller, false);
        expect(drawingText(controller), saved);

        controller.undo();
        await save(controller);
        expect(TH2TextModeTestAux.readFile(controller), _text);
      });
    }
  });

  test('in text mode, Ctrl+Z after a save undoes the applied text', () async {
    final TH2FileEditController controller = await TH2TextModeTestAux.open(
      _text,
    );
    final TH2TextEditController session = await TH2TextModeTestAux.enter(
      controller,
    );
    final String edited = _text.replaceFirst('point 1 1   ', 'point 7   7 ');

    TH2TextModeTestAux.edit(controller, edited);
    await save(controller);
    expect(session.content, edited);

    await session.requestCanvasHistory(redo: false);
    expect(controller.editMode, TH2EditMode.text);
    expect(session.content, _text);
    expectModified(controller, true);

    await session.requestCanvasHistory(redo: true);
    expect(session.content, edited);
    expectModified(controller, false);

    await session.requestCanvasHistory(redo: false);
    await save(controller);
    expect(TH2TextModeTestAux.readFile(controller), _text);
  });

  group('Save As', () {
    late TH2TextModeFakeFilePicker picker;
    late Directory directory;

    setUp(() {
      picker = TH2TextModeTestAux.installPicker();
      directory = TH2TextModeTestAux.tempDirectory();
      Directory(p.join(directory.path, 'sub')).createSync();
    });

    MPRuntimeImageInsertConfigMixin imageOf(TH2FileEditController controller) =>
        controller.th2File.getImages().single;

    void moveImage(TH2FileEditController controller) {
      final MPRuntimeImageInsertConfigMixin image = imageOf(controller);

      controller.execute(
        MPMoveImageInsertConfigCommand(
          imageMPID: (image as THElement).mpID,
          fromXX: image.xx.value,
          fromYY: image.yy.value,
          toXX: 100,
          toYY: 100,
          fromOriginalLineInTH2File: (image as THElement).originalLineInTH2File,
          toOriginalLineInTH2File: '',
        ),
      );
    }

    void removeImage(TH2FileEditController controller) => controller.execute(
      MPCommandFactory.removeElements(
        mpIDs: <int>[
          (imageOf(controller) as THElement).mpID,
          pointOf(controller, 'p1').mpID,
        ],
        th2File: controller.th2File,
      ),
    );

    Future<void> applyText(TH2FileEditController controller) async {
      await TH2TextModeTestAux.enter(controller);
      TH2TextModeTestAux.edit(
        controller,
        _imageText.replaceFirst('point 1 1', 'point 7 7'),
      );
      await controller.leaveTextMode();
    }

    Future<void> saveAs(
      TH2FileEditController controller,
      List<String> target,
    ) async {
      final String path = p.joinAll(<String>[directory.path, ...target]);

      picker.result = Uri.file(path);
      expect(await controller.saveAsTH2File(), TH2FileSaveStatus.saved);
      expect(controller.th2File.filename, path);
      expectModified(controller, false);
    }

    final Map<String, Future<void> Function(TH2FileEditController)> changes =
        <String, Future<void> Function(TH2FileEditController)>{
          'a moved image': (TH2FileEditController controller) async =>
              moveImage(controller),
          'a removed image': (TH2FileEditController controller) async =>
              removeImage(controller),
          'an applied text with an image': applyText,
        };

    for (final MapEntry<String, Future<void> Function(TH2FileEditController)>
        change
        in changes.entries) {
      test('${change.key}: the same folder keeps the history', () async {
        final TH2FileEditController controller = await TH2TextModeTestAux.open(
          _imageText,
          directory: directory,
        );

        await change.value(controller);
        await saveAs(controller, <String>['copy.th2']);
        expect(controller.undoCount, 1);

        controller.undo();
        expectModified(controller, true);
        expect(
          p.normalize(imageOf(controller).filename),
          p.join('sketches', 's.jpg'),
        );
        controller.redo();
        expectModified(controller, false);
      });

      for (final bool undone in <bool>[false, true]) {
        test('${change.key}${undone ? ', undone' : ''}: another folder clears '
            'the history', () async {
          final TH2FileEditController controller =
              await TH2TextModeTestAux.open(_imageText, directory: directory);

          await change.value(controller);
          if (undone) {
            controller.undo();
          }
          await saveAs(controller, <String>['sub', 'copy.th2']);
          expect(controller.hasUndo, isFalse);
          expect(controller.hasRedo, isFalse);

          /// The new history starts at the save.
          addPoint(controller);
          expectModified(controller, true);
          controller.undo();
          expectModified(controller, false);
        });
      }
    }

    test('another folder keeps a history without images', () async {
      final TH2FileEditController controller = await TH2TextModeTestAux.open(
        _imageText,
        directory: directory,
      );

      move(controller, 7);
      await saveAs(controller, <String>['sub', 'copy.th2']);

      final String saved = drawingText(controller);

      expect(controller.undoCount, 1);
      expect(imageOf(controller).filename, '../sketches/s.jpg');

      controller.undo();
      expectModified(controller, true);
      expect(imageOf(controller).filename, '../sketches/s.jpg');
      controller.redo();
      expectModified(controller, false);
      expect(drawingText(controller), saved);
    });

    test('another folder keeps a history that only reorders images', () async {
      final TH2FileEditController controller = await TH2TextModeTestAux.open(
        _imageText.replaceFirst(
          'scrap s1',
          '##XTHERION## xth_me_image_insert {0 1 1} 0 "sketches/t.jpg" 0 {}\n'
              'scrap s1',
        ),
        directory: directory,
      );

      List<String> paths() => controller.th2File
          .getImages()
          .map((MPRuntimeImageInsertConfigMixin image) => image.filename)
          .toList();

      controller.execute(MPReorderImagesCommand(oldIndex: 0, newIndex: 1));
      expect(paths(), <String>['sketches/t.jpg', 'sketches/s.jpg']);
      await saveAs(controller, <String>['sub', 'copy.th2']);
      expect(controller.undoCount, 1);
      controller.undo();
      expect(paths(), <String>['../sketches/s.jpg', '../sketches/t.jpg']);
    });

    for (final bool withImage in <bool>[false, true]) {
      test('a new drawing ${withImage ? 'with' : 'without'} an image in its '
          'history', () async {
        final TH2FileEditController controller = locator.mpGeneralController
            .getTH2FileEditControllerForNewFile(
              scrapTHID: 's1',
              scrapOptions: const <THCommandOption>[],
              encoding: mpDefaultEncoding,
            );

        locator.mpGeneralController.addFileTab(controller.th2File.filename);
        addPoint(controller);
        if (withImage) {
          controller.execute(
            MPAddImageInsertConfigCommand(
              imageInsertConfigPositionInParent:
                  mpAddChildAtEndOfParentChildrenList,
              newImageInsertConfig: THXTherionImageInsertConfig(
                parentMPID: controller.th2File.mpID,
                filename: p.join(directory.path, 'sketches', 's.jpg'),
                xx: THDoublePart(value: 0),
                yy: THDoublePart(value: 0),
              ),
              posCommand: null,
            ),
          );
        }
        await saveAs(controller, <String>['new.th2']);
        expect(controller.undoCount, withImage ? 0 : 1);
        if (withImage) {
          expect(imageOf(controller).filename, './sketches/s.jpg');
        }
      });
    }

    test('a failed write keeps the history', () async {
      final TH2FileEditController controller = await TH2TextModeTestAux.open(
        _imageText,
        directory: directory,
      );

      moveImage(controller);
      picker.result = Uri.file(p.join(directory.path, 'sub', 'copy.th2'));
      TH2FileEditControllerBase.beforeWriteFileForTesting = () =>
          throw const FileSystemException('forced');
      await expectLater(
        controller.saveAsTH2File(),
        throwsA(isA<FileSystemException>()),
      );
      expect(controller.undoCount, 1);
      expectModified(controller, true);

      controller.undo();
      expectModified(controller, false);
      expect(drawingText(controller), _imageText);
    });
  });
}
