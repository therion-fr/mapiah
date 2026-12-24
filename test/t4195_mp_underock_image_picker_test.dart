// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_image_picker.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/elements/th_element.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_image_name.dart';
import 'package:mapiah/src/controllers/types/mp_global_key_widget_type.dart';
import 'package:material_ui/material_ui.dart';

import 'mp_fake_platform_file.dart';
import 'mp_underock_fake_server.dart';
import 'mp_underock_host_test_aux.dart';
import 'th_test_aux.dart';

/// A PNG of one point.
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
);

const String _sketch =
    'set XVIgrids {1.0 m}\n'
    'set XVIstations {\n}\n'
    'set XVIshots {\n}\n'
    'set XVIsketchlines {\n}\n'
    'set XVIgrid {0.0 0.0 10.0 0.0 0.0 10.0 4 5}\n';

/// A file on the computer of the person.
final class _PickedFile extends MPFakePlatformFile {
  final Uint8List bytes;

  final int? size;

  _PickedFile(super.path, this.bytes, {this.size});

  @override
  Future<int> length() async => size ?? bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => bytes;
}

class _FakeFilePicker extends FilePickerPlatform {
  PlatformFile? file;

  List<String>? offered;

  /// The person takes the time it takes to choose, `null` for none.
  Future<void>? choice;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    offered = allowedExtensions;
    await choice;

    return file;
  }
}

/// A PNG of [width] by [width] points.
Future<Uint8List> _pngOf(int width) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();

  Canvas(recorder).drawColor(const Color(0xFFE6E0D4), BlendMode.src);

  final ui.Image image = await recorder.endRecording().toImage(width, width);
  final ByteData data = (await image.toByteData(
    format: ui.ImageByteFormat.png,
  ))!;

  return data.buffer.asUint8List();
}

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  group('the name in the draft', () {
    const Map<String, String> names = <String, String>{
      'plan.png': 'plan.png',
      'Relevé été 1.PNG': 'Releve-ete-1.PNG',
      'E\u0301tage.jpg': 'Etage.jpg',
      'ŒUVRE cœur.gif': 'OEUVRE-coeur.gif',
      '.cache.png': 'cache.png',
      '--(1)--.png': '1.png',
      '日本.png': 'image.png',
      'a.b.c.jpeg': 'a.b.c.jpeg',
    };

    names.forEach((String name, String expected) {
      test('of $name is $expected', () {
        expect(MPUnderockImageName.of(name), expected);
      });
    });

    test('has 100 characters at most, with its number and extension', () {
      final String name = MPUnderockImageName.of(
        '${'a' * 200}.png',
        number: 12,
      );

      expect(name, hasLength(mpUnderockMaxImageNameLength));
      expect(name, endsWith('a-12.png'));
    });
  });

  group('adding an image to a drawing', () {
    final MPLocator locator = MPLocator();

    late MPUnderockHostTestAux aux;
    late MPUnderockFakeServer server;
    late _FakeFilePicker picker;
    late FilePickerPlatform originalPicker;
    late MPImagePicker originalImagePicker;
    late TH2FileEditController drawing;

    setUp(() {
      originalPicker = FilePickerPlatform.instance;
      originalImagePicker = locator.mpImagePicker;
      picker = _FakeFilePicker();
      FilePickerPlatform.instance = picker;
      aux = MPUnderockHostTestAux();
      server = aux.server..addText('plans/salle.th2', mpUnderockTestDrawing);
    });

    tearDown(() {
      FilePickerPlatform.instance = originalPicker;
      locator.mpImagePicker = originalImagePicker;
      aux.dispose();
    });

    /// Lets the real work go on, as decoding an image, until [isDone].
    Future<void> pumpUntil(WidgetTester tester, bool Function() isDone) async {
      for (int i = 0; (i < 200) && !isDone(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(isDone(), isTrue, reason: 'it takes too long');
    }

    Future<void> start(WidgetTester tester, {String path = 'plan.th2'}) async {
      await tester.runAsync(() async {
        await aux.start();
        aux.host.followProject();
        drawing = await aux.openDrawing(path);
      });
      locator.mpImagePicker = aux.draft.imagePicker;
      server.requests.clear();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: aux.general.activeWindow.navigatorKey,
          home: Scaffold(
            body: SizedBox(
              key:
                  drawing
                      .overlayWindowController
                      .globalKeyWidgetKeyByType[MPGlobalKeyWidgetType
                      .changeImageButton],
            ),
          ),
        ),
      );
    }

    /// Chooses [file], and goes on until [isDone]: by default, until nothing
    /// is left to do.
    Future<void> add(
      WidgetTester tester,
      PlatformFile? file, {
      bool Function()? isDone,
    }) async {
      bool isOver = false;

      picker.file = file;
      unawaited(
        drawing.elementEditController.addImage().whenComplete(
          () => isOver = true,
        ),
      );
      await pumpUntil(tester, isDone ?? () => isOver);
    }

    Future<void> saveAll(WidgetTester tester) async {
      bool isOver = false;

      unawaited(
        aux.draft.draftSaver.saveAll().whenComplete(() => isOver = true),
      );
      await pumpUntil(tester, () => isOver);
    }

    Finder dialogText(String text) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.textContaining(text),
    );

    bool Function() shows(String text) =>
        () => dialogText(text).evaluate().isNotEmpty;

    List<String> imagesOf(TH2FileEditController drawing) => drawing.th2File
        .getImages()
        .map((MPRuntimeImageInsertConfigMixin image) => image.filename)
        .toList();

    testWidgets('sends it beside the drawing, then writes its line', (
      WidgetTester tester,
    ) async {
      await start(tester, path: 'plans/salle.th2');
      await add(tester, _PickedFile('/home/x/Relevé 1.png', _png));

      expect(server.files['plans/img/Releve-1.png']!.bytes, _png);
      expect(imagesOf(drawing), <String>['./img/Releve-1.png']);

      final MPRuntimeRasterImageInsertConfigMixin image = drawing.th2File
          .getImages()
          .single
          .asRasterImage!;

      expect(image.decodedRasterImage?.width, 1, reason: 'the image shows');

      /// Nothing comes back from the server.
      expect(server.requests, <String>['PUT plans/img/Releve-1.png']);
      expect(picker.offered, containsAll(<String>['png', 'pnm', 'xvi']));
      expect(picker.offered, isNot(contains('svg')));

      await saveAll(tester);
      expect(server.textOf('plans/salle.th2'), contains('xth_me_image_insert'));

      /// Undone, the line goes, and the image stays.
      drawing.undo();
      expect(imagesOf(drawing), isEmpty);
      await saveAll(tester);
      expect(server.textOf('plans/salle.th2'), mpUnderockTestDrawing);
      expect(server.files, contains('plans/img/Releve-1.png'));
    });

    testWidgets('shows the whole of an image bigger than the screen', (
      WidgetTester tester,
    ) async {
      await start(tester);
      drawing
        ..updateScreenSize(const Size(800, 600))
        ..setCanvasScale(1);

      final Uint8List bigImage = (await tester.runAsync(() => _pngOf(3000)))!;

      await add(tester, _PickedFile('/home/x/big.png', bigImage));

      final Rect bounds = drawing.th2File.getImages().single.getBoundingBox(
        drawing,
      )!;

      expect(bounds.width, 3000);
      expect(
        drawing.visibleCanvasArea.expandToInclude(bounds),
        drawing.visibleCanvasArea,
      );
      expect(drawing.canvasScale, lessThan(1));

      /// One inside the drawing leaves the whole file, and so the zoom, as is.
      final double scale = drawing.canvasScale;

      await add(tester, _PickedFile('/home/x/small.png', _png));
      expect(drawing.th2File.getImages(), hasLength(2));
      expect(drawing.canvasScale, scale);
    });

    testWidgets('can be removed while it is moved', (
      WidgetTester tester,
    ) async {
      await start(tester);
      await add(tester, _PickedFile('/home/x/a.png', _png));

      final int mpID = drawing.th2File.getImages().single.mpID;

      drawing.moveScaleRotateElementController.prepareImageMoveState(mpID);
      drawing.performSetMousePosition(const Offset(10, 10));
      drawing.elementEditController.removeImage(mpID);
      drawing.performSetMousePosition(const Offset(20, 20));

      expect(drawing.th2File.getImages(), isEmpty);
      expect(
        drawing.stateController.isImageOperationActiveForImage(mpID),
        isFalse,
      );
    });

    testWidgets('sends a sketch as a text', (WidgetTester tester) async {
      await start(tester);

      final Uint8List bytes = utf8.encode(_sketch);

      await add(tester, _PickedFile('/home/x/salle.xvi', bytes));
      expect(server.textOf('img/salle.xvi'), _sketch);
      expect(imagesOf(drawing), <String>['./img/salle.xvi']);

      /// The same one again: the server already has it.
      server.requests.clear();
      await add(tester, _PickedFile('/home/x/salle.xvi', bytes));
      expect(server.requests, <String>[
        'PUT img/salle.xvi',
        'GET img/salle.xvi',
      ]);
      expect(imagesOf(drawing), hasLength(2));
    });

    testWidgets('does nothing when the person chooses no file', (
      WidgetTester tester,
    ) async {
      await start(tester);
      await add(tester, null);
      expect(server.requests, isEmpty);
      expect(find.byType(AlertDialog), findsNothing);
    });

    final Map<String, (PlatformFile, String)> refusedFiles =
        <String, (PlatformFile, String)>{
          'an SVG image': (
            _PickedFile('/home/x/plan.svg', utf8.encode('<svg/>')),
            "n'accepte pas les fichiers comme plan.svg",
          ),
          'an image too big': (
            _PickedFile(
              '/home/x/plan.png',
              _png,
              size: mpUnderockMaxImageBytes + 1,
            ),
            'trop grosse',
          ),
          'a sketch too big': (
            _PickedFile(
              '/home/x/plan.xvi',
              _png,
              size: mpUnderockMaxTextBytes + 1,
            ),
            'trop gros',
          ),
          'a file that is no image': (
            _PickedFile('/home/x/plan.png', utf8.encode('no')),
            "n'est pas une image",
          ),
          'a file that is no sketch': (
            _PickedFile('/home/x/plan.xvi', utf8.encode('set XVIgrids {')),
            "n'arrive pas à lire ce croquis",
          ),
        };

    refusedFiles.forEach((String name, (PlatformFile, String) refused) {
      testWidgets('refuses $name without sending it', (
        WidgetTester tester,
      ) async {
        await start(tester);
        await add(tester, refused.$1, isDone: shows(refused.$2));
        expect(find.text('Réessayer'), findsNothing);
        await tester.tap(find.text('Fermer'));
        await pumpUntil(tester, () => !drawing.isOperationBusy);
        expect(server.requests, isEmpty);
        expect(imagesOf(drawing), isEmpty);
      });
    });

    final Map<MPUnderockFakeFault, String>
    faults = <MPUnderockFakeFault, String>{
      const MPUnderockAnswer(401): 'Votre connexion a expiré',
      const MPUnderockCutBefore(): "n'a pas confirmé",
      const MPUnderockCutAfter(): "n'a pas confirmé",
      const MPUnderockAnswer(409, '{"code":"fichier_reserve","nom":"Alice"}'):
          'Alice modifie en ce moment',
      MPUnderockAnswer.code(409, 'mise_a_jour_en_cours'): 'attend vos choix',
      MPUnderockAnswer.code(502, 'image_envoi_refuse'): "n'a pas pu ajouter",
    };

    faults.forEach((MPUnderockFakeFault fault, String cause) {
      testWidgets('after « $cause », another try adds it (${fault.hashCode})', (
        WidgetTester tester,
      ) async {
        await start(tester);
        server.writeFaults.add(fault);
        await add(
          tester,
          _PickedFile('/home/x/plan.png', _png),
          isDone: shows(cause),
        );
        expect(imagesOf(drawing), isEmpty);
        await tester.tap(find.text('Réessayer'));
        await pumpUntil(tester, () => !drawing.isOperationBusy);
        expect(imagesOf(drawing), <String>['./img/plan.png']);
        expect(server.files['img/plan.png']!.bytes, _png);
      });
    });

    final Map<MPUnderockAnswer, String> finalRefusals =
        <MPUnderockAnswer, String>{
          MPUnderockAnswer.code(403, 'sans_droit'): "n'avez pas le droit",
          MPUnderockAnswer.code(404, 'introuvable'): "n'existe plus",
          MPUnderockAnswer.code(409, 'fichier_ignore'):
              "n'accepte pas de nouvelle image",
          MPUnderockAnswer.code(413, 'image_trop_grosse'): 'trop grosse',
          const MPUnderockAnswer(413): 'trop grosse',
          MPUnderockAnswer.code(415, 'format_image_refuse'):
              "n'a pas le format",
          MPUnderockAnswer.code(422, 'image_illisible'): 'abîmé',
        };

    finalRefusals.forEach((MPUnderockAnswer answer, String cause) {
      testWidgets('writes no line after ${answer.status} ${answer.body}', (
        WidgetTester tester,
      ) async {
        await start(tester);
        server.writeFaults.add(answer);
        await add(
          tester,
          _PickedFile('/home/x/plan.png', _png),
          isDone: shows(cause),
        );
        expect(find.text('Réessayer'), findsNothing);
        await tester.tap(find.text('Fermer'));
        await pumpUntil(tester, () => !drawing.isOperationBusy);
        expect(imagesOf(drawing), isEmpty);
        expect(drawing.hasUnsavedChanges, isFalse);
      });
    });

    testWidgets('takes the same image again, and another name for another', (
      WidgetTester tester,
    ) async {
      await start(tester);
      server.files['img/plan.png'] = MPUnderockFakeFile(_png);
      server.files['img/coupe.png'] = MPUnderockFakeFile(
        Uint8List.fromList(<int>[1]),
      );
      await add(tester, _PickedFile('/home/x/plan.png', _png));
      expect(imagesOf(drawing), <String>['./img/plan.png']);

      await add(
        tester,
        _PickedFile('/home/x/coupe.png', _png),
        isDone: shows('porte déjà le nom coupe.png'),
      );
      await tester.tap(find.text('Ajouter sous un autre nom'));
      await pumpUntil(tester, () => !drawing.isOperationBusy);
      expect(imagesOf(drawing).last, './img/coupe-2.png');
      expect(server.files['img/coupe.png']!.bytes, <int>[1]);
      expect(server.files['img/coupe-2.png']!.bytes, _png);
    });

    testWidgets('says that it is on its way, and asks before the page closes', (
      WidgetTester tester,
    ) async {
      await start(tester);
      server.gate = Completer<void>();
      await add(
        tester,
        _PickedFile('/home/x/plan.png', _png),
        isDone: shows('0,1 Mo'),
      );
      expect(dialogText('plusieurs minutes'), findsOne);
      expect(aux.browser.asksBeforeLeaving, isTrue);

      /// The shell asks for the texts: it waits for the line too.
      aux.port.request('f', 'document/flush');
      await tester.pump(const Duration(milliseconds: 100));
      expect(aux.port.answerTo('f'), isNull);
      server.gate!.complete();
      server.gate = null;
      await pumpUntil(tester, () => aux.port.answerTo('f') != null);
      expect(aux.port.answerTo('f'), <String, Object?>{'unsaved': <String>[]});
      expect(server.textOf('plan.th2'), contains('./img/plan.png'));
      expect(aux.browser.asksBeforeLeaving, isFalse);
    });

    testWidgets('names it to the shell when it takes too long', (
      WidgetTester tester,
    ) async {
      await start(tester);
      server.gate = Completer<void>();
      await add(
        tester,
        _PickedFile('/home/x/plan.png', _png),
        isDone: shows('Mo'),
      );
      aux.port.request('f', 'document/flush');
      await tester.pump(mpUnderockSaveTimeout);
      await tester.pump(const Duration(seconds: 1));
      expect(aux.port.answerTo('f'), <String, Object?>{
        'unsaved': <String>['img/plan.png'],
      });
      server.gate!.complete();
      server.gate = null;
      await pumpUntil(tester, () => !drawing.isOperationBusy);
      await tester.pump(mpUnderockSaveTimeout);
    });

    testWidgets('writes no line when the person gives up', (
      WidgetTester tester,
    ) async {
      await start(tester);
      server.gate = Completer<void>();
      await add(
        tester,
        _PickedFile('/home/x/plan.png', _png),
        isDone: shows('Mo'),
      );
      await tester.tap(find.text("Annuler l'envoi"));
      await pumpUntil(tester, () => !drawing.isOperationBusy);
      server.gate!.complete();
      server.gate = null;
      await pumpUntil(tester, () => aux.draft.imagePicker.sendingPath == null);
      expect(imagesOf(drawing), isEmpty);
      expect(find.textContaining("L'envoi est annulé"), findsOne);
      await tester.pumpAndSettle(const Duration(seconds: 31));
    });

    testWidgets('says that the drawing was read again meanwhile', (
      WidgetTester tester,
    ) async {
      await start(tester);
      server.gate = Completer<void>();
      await add(
        tester,
        _PickedFile('/home/x/plan.png', _png),
        isDone: shows('Mo'),
      );
      server.addText('plan.th2', mpUnderockTestEditedDrawing);
      aux.port.request('r', 'document/reload');
      server.gate!.complete();
      server.gate = null;
      await pumpUntil(
        tester,
        () => find
            .textContaining('mais pas dans le dessin')
            .evaluate()
            .isNotEmpty,
      );
      expect(server.files, contains('img/plan.png'));
      expect(server.textOf('plan.th2'), mpUnderockTestEditedDrawing);
      await tester.pumpAndSettle(const Duration(seconds: 31));
    });

    testWidgets('waits for the end of the read-only state', (
      WidgetTester tester,
    ) async {
      await start(tester);
      server.gate = Completer<void>();
      await add(
        tester,
        _PickedFile('/home/x/plan.png', _png),
        isDone: shows('Mo'),
      );
      aux.port.notify('access/changed', <String, Object?>{'readOnly': true});
      await tester.pump();
      server.gate!.complete();
      server.gate = null;
      await pumpUntil(tester, () => aux.draft.imagePicker.sendingPath == null);
      await tester.pump(const Duration(seconds: 1));
      expect(imagesOf(drawing), isEmpty);

      /// The shell does not wait for the line, which nobody can write.
      aux.port.request('f', 'document/flush');
      await pumpUntil(tester, () => aux.port.answerTo('f') != null);
      aux.port.notify('access/changed', <String, Object?>{'readOnly': false});
      await pumpUntil(tester, () => !drawing.isOperationBusy);
      expect(imagesOf(drawing), <String>['./img/plan.png']);
    });

    testWidgets('makes nobody wait while the person chooses another one', (
      WidgetTester tester,
    ) async {
      final Completer<void> choice = Completer<void>();

      await start(tester);
      await add(tester, _PickedFile('/home/x/plan.png', _png));
      picker.choice = choice.future;
      await add(tester, null, isDone: () => drawing.isOperationBusy);
      expect(aux.draft.imagePicker.isBusy, isFalse);

      choice.complete();
      await pumpUntil(tester, () => !drawing.isOperationBusy);
    });

    testWidgets('keeps the drawing when the files are read again', (
      WidgetTester tester,
    ) async {
      await start(tester);
      await add(tester, _PickedFile('/home/x/plan.png', _png));
      await saveAll(tester);
      aux.port.request('r', 'document/reload');
      await pumpUntil(tester, () => aux.port.answerTo('r') != null);
      expect(drawing.isDisposed, isFalse);
      expect(drawing.hasUndo, isTrue);
    });
  });
}
