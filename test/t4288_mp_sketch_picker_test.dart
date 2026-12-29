// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_error_dialog.dart';
import 'package:mapiah/src/auxiliary/mp_image_picker.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_option_edit_controller.dart';
import 'package:mapiah/src/controllers/types/mp_window_type.dart';
import 'package:mapiah/src/elements/command_options/th_command_option.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/underock/mp_underock_busy_route.dart';
import 'package:mapiah/src/underock/mp_underock_image_dialog.dart';
import 'package:mapiah/src/underock/mp_underock_image_upload.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:mapiah/src/widgets/options/mp_sketch_option_widget.dart';
import 'package:mapiah/src/widgets/types/mp_option_state_type.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'mp_fake_platform_file.dart';
import 'mp_underock_fake_server.dart';
import 'mp_underock_host_test_aux.dart';
import 'mp_underock_image_picker_test_aux.dart';
import 'th_test_aux.dart';

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator locator = MPLocator();

  late MPFakeFilePicker picker;
  late FilePickerPlatform originalPicker;
  late MPImagePicker originalImagePicker;
  late TH2FileEditController drawing;

  setUp(() {
    originalPicker = FilePickerPlatform.instance;
    originalImagePicker = locator.mpImagePicker;
    picker = MPFakeFilePicker();
    FilePickerPlatform.instance = picker;
    locator.appLocalizations = AppLocalizationsEn();
  });

  tearDown(() {
    FilePickerPlatform.instance = originalPicker;
    locator.mpImagePicker = originalImagePicker;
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

  /// Opens the options of the first scrap of [drawing], then its sketches.
  Future<void> openSketches(WidgetTester tester) async {
    const Size screenSize = Size(1600, 1000);

    tester.view.physicalSize = screenSize;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    drawing.updateScreenSize(screenSize);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: locator.mpGeneralController.activeWindow.navigatorKey,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: SizedBox.expand(key: drawing.getTH2FileWidgetGlobalKey()),
        ),
      ),
    );
    drawing.optionEditController.setOptionsScrapMPID(
      drawing.th2File.scrapMPIDs.first,
    );
    drawing.overlayWindowController
      ..setShowOverlayWindow(
        MPWindowType.scrapOptions,
        true,
        outerAnchorPosition: Offset.zero,
      )
      ..showOptionChoicesOverlayWindow(
        outerAnchorPosition: const Offset(800, 500),
        optionInfo: MPOptionInfo(
          type: THCommandOptionType.sketch,
          state: MPOptionStateType.unset,
        ),
        openerType: MPWindowType.scrapOptions,
      );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        const ValueKey<String>(
          'MPSketchOptionWidget|RadioListTile|$mpNonMultipleChoiceSetID',
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Chooses [file] from the button of the option, and goes on until [isDone]:
  /// by default, until nothing is left to do.
  Future<void> add(
    WidgetTester tester,
    PlatformFile? file, {
    bool Function()? isDone,
  }) async {
    picker.file = file;
    await tester.tap(
      find.byKey(const ValueKey<String>('MPSketchOptionWidget|AddFromFile')),
    );
    await pumpUntil(tester, isDone ?? () => !drawing.isOperationBusy);
    await tester.pump();
  }

  Finder field(String name, int index) =>
      find.byKey(ValueKey<String>('MPSketchOptionWidget|$name|$index'));

  /// The names of the sketches the option shows.
  List<String> sketchesOf(WidgetTester tester) => <String>[
    for (int i = 0; field('Filename', i).evaluate().isNotEmpty; i++)
      tester.widget<TextField>(field('Filename', i)).controller!.text,
  ];

  group('on this computer', () {
    late Directory folder;

    setUp(() {
      locator.mpGeneralController.reset();
      folder = Directory.systemTemp.createTempSync('mapiah_t4215_');
    });

    tearDown(() {
      locator.mpGeneralController.reset();
      folder.deleteSync(recursive: true);
    });

    Future<void> start(WidgetTester tester) async {
      final String filename = p.join(folder.path, 'plan.th2');

      File(filename).writeAsStringSync('encoding UTF-8\nscrap s1\nendscrap\n');
      await tester.runAsync(() async {
        drawing = locator.mpGeneralController.getTH2FileEditController(
          filename: filename,
        );
        await drawing.load();
      });
      await openSketches(tester);
    }

    testWidgets('a file of any image type stays where it is', (
      WidgetTester tester,
    ) async {
      final String path = p.join(folder.path, 'scans', 'plan.bmp');

      await start(tester);
      await add(tester, MPFakePlatformFile(path));
      expect(picker.offeredType, FileType.image);
      expect(picker.offered, isNull);
      expect(sketchesOf(tester), <String>['./scans/plan.bmp']);
      expect(
        p.normalize(locator.mpGeneralController.lastAccessedDirectory),
        p.dirname(path),
      );
    });

    testWidgets('no file adds no sketch', (WidgetTester tester) async {
      await start(tester);
      await add(tester, null);
      expect(sketchesOf(tester), isEmpty);
      expect(find.byType(MPErrorDialog), findsNothing);
    });

    testWidgets('a picker that fails says it', (WidgetTester tester) async {
      await start(tester);
      picker.error = const FormatException('no picker');
      await add(tester, null);
      await tester.pumpAndSettle();
      expect(find.byType(MPErrorDialog), findsOne);
      expect(sketchesOf(tester), isEmpty);
    });

    testWidgets('a file chosen after the option closed is left', (
      WidgetTester tester,
    ) async {
      final Completer<void> choice = Completer<void>();

      await start(tester);
      picker.choice = choice.future;
      await add(
        tester,
        MPFakePlatformFile(p.join(folder.path, 'plan.png')),
        isDone: () => drawing.isOperationBusy,
      );
      drawing.overlayWindowController.clearOverlayWindows();
      await tester.pump();
      choice.complete();
      await pumpUntil(tester, () => !drawing.isOperationBusy);
      expect(find.byType(MPSketchOptionWidget), findsNothing);
      expect(drawing.hasUnsavedChanges, isFalse);
    });
  });

  group('in Underock', () {
    late MPUnderockHostTestAux aux;
    late MPUnderockFakeServer server;

    setUp(() {
      aux = MPUnderockHostTestAux();
      server = aux.server..addText('plans/salle.th2', mpUnderockTestDrawing);
    });

    tearDown(() => aux.dispose());

    Future<void> start(WidgetTester tester, {String path = 'plan.th2'}) async {
      await tester.runAsync(() async {
        await aux.start();
        aux.host.followProject();
        drawing = await aux.openDrawing(path);
      });
      locator.mpImagePicker = aux.draft.imagePicker;
      server.requests.clear();
      await openSketches(tester);
    }

    Future<void> saveAll(WidgetTester tester) async {
      bool isOver = false;

      unawaited(
        aux.draft.draftSaver.saveAll().whenComplete(() => isOver = true),
      );
      await pumpUntil(tester, () => isOver);
    }

    bool Function() shows(String text) =>
        () => find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.textContaining(text),
            )
            .evaluate()
            .isNotEmpty;

    /// Clicks where [label] is, whatever is there.
    Future<void> clickOn(WidgetTester tester, String label) async {
      await tester.tap(find.text(label));
      await pumpUntil(tester, () => !drawing.isOperationBusy);
      await tester.pumpAndSettle();
    }

    testWidgets('the dialog of an image stays above the option windows', (
      WidgetTester tester,
    ) async {
      await start(tester);

      final Offset unset = tester.getCenter(find.text('Unset'));

      unawaited(
        MPUnderockImageDialog.explain(
          const MPUnderockImageProblem(MPUnderockImageProblemKind.unreadable),
        ),
      );

      Future<void> expectOnTop() async {
        await tester.pumpAndSettle();
        expect(find.text('Fermer').hitTestable(), findsOne);
        await tester.tapAt(unset);
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            const ValueKey<String>('MPSketchOptionWidget|AddFromFile'),
          ),
          findsOne,
          reason: 'the option gets no click',
        );
      }

      await expectOnTop();

      /// Also after another route came, then was removed or closed.
      await MPUnderockBusyRoute.during(() async {
        await tester.pumpAndSettle();
      }, message: '');
      await expectOnTop();

      final NavigatorState navigator =
          locator.mpGeneralController.activeWindow.navigatorKey.currentState!;

      unawaited(
        navigator.push(
          RawDialogRoute<void>(
            pageBuilder: (BuildContext _, _, _) => const SizedBox(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      navigator.pop();
      await expectOnTop();
      await tester.tap(find.text('Fermer'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(MPSketchOptionWidget), findsOne);
    });

    testWidgets('an image goes beside the drawing, then under the scrap', (
      WidgetTester tester,
    ) async {
      await start(tester, path: 'plans/salle.th2');
      await add(tester, MPFakeBrowserFile('/home/x/Relevé 1.png', mpTestPNG));
      expect(picker.offered, containsAll(<String>['png', 'jpg', 'pnm']));
      expect(picker.offered, isNot(contains('xvi')));
      expect(server.requests, <String>['PUT plans/img/Releve-1.png']);
      expect(server.files['plans/img/Releve-1.png']!.bytes, mpTestPNG);
      expect(sketchesOf(tester), <String>['./img/Releve-1.png']);

      await tester.enterText(field('X', 0), '10');
      await tester.enterText(field('Y', 0), '20.5');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'OK'));
      await tester.pumpAndSettle();
      await saveAll(tester);
      expect(
        server.textOf('plans/salle.th2'),
        contains('scrap s1 -sketch ./img/Releve-1.png 10 20.5\n'),
      );
    });

    testWidgets('an image no browser shows is taken', (
      WidgetTester tester,
    ) async {
      await start(tester);
      await add(
        tester,
        MPFakeBrowserFile('/home/x/plan.pnm', utf8.encode('P1 1 1 0')),
      );
      expect(server.files, contains('img/plan.pnm'));
      expect(sketchesOf(tester), <String>['./img/plan.pnm']);
    });

    testWidgets('a sketch of Therion is refused without a request', (
      WidgetTester tester,
    ) async {
      await start(tester);
      await add(
        tester,
        MPFakeBrowserFile('/home/x/plan.XVI', utf8.encode(mpTestXVI)),
        isDone: shows('ne dessine pas un croquis XVI sous un scrap'),
      );
      expect(shows('Choisissez une image PNG ou JPEG')(), isTrue);
      expect(find.text('Réessayer'), findsNothing);
      await tester.pumpAndSettle();
      await clickOn(tester, 'Fermer');
      expect(server.requests, isEmpty);
      expect(sketchesOf(tester), isEmpty);
    });

    testWidgets('after a cut, another try adds the sketch', (
      WidgetTester tester,
    ) async {
      await start(tester);
      server.writeFaults.add(const MPUnderockCutBefore());
      await add(
        tester,
        MPFakeBrowserFile('/home/x/plan.png', mpTestPNG),
        isDone: shows("n'a pas confirmé"),
      );
      expect(sketchesOf(tester), isEmpty);
      await tester.pumpAndSettle();
      await clickOn(tester, 'Réessayer');
      expect(sketchesOf(tester), <String>['./img/plan.png']);
    });

    testWidgets('a name that is taken gives another one', (
      WidgetTester tester,
    ) async {
      await start(tester);
      server.files['img/plan.png'] = MPUnderockFakeFile(
        Uint8List.fromList(<int>[1]),
      );
      await add(
        tester,
        MPFakeBrowserFile('/home/x/plan.png', mpTestPNG),
        isDone: shows('porte déjà le nom plan.png'),
      );
      await tester.pumpAndSettle();
      await clickOn(tester, 'Ajouter sous un autre nom');
      expect(sketchesOf(tester), <String>['./img/plan-2.png']);
    });

    testWidgets('no sketch is added when the person gives up', (
      WidgetTester tester,
    ) async {
      await start(tester);

      final Offset optionCancel = tester.getCenter(
        find.widgetWithText(ElevatedButton, 'Cancel'),
      );

      server.gate = Completer<void>();
      await add(
        tester,
        MPFakeBrowserFile('/home/x/plan.png', mpTestPNG),
        isDone: shows('Mo'),
      );

      /// The transition of the dialog is over.
      await tester.pump(const Duration(seconds: 1));
      await tester.tapAt(optionCancel);
      await tester.pump();
      expect(find.byType(MPSketchOptionWidget), findsOne);
      await tester.tap(find.text("Annuler l'envoi"));
      await pumpUntil(tester, () => !drawing.isOperationBusy);
      server.gate!.complete();
      server.gate = null;
      await pumpUntil(tester, () => aux.draft.imagePicker.sendingPath == null);
      expect(sketchesOf(tester), isEmpty);
      expect(find.textContaining("L'envoi est annulé"), findsOne);
      await tester.pumpAndSettle(const Duration(seconds: 31));
    });

    testWidgets('a drawing without a file gets no sketch', (
      WidgetTester tester,
    ) async {
      await start(tester);
      drawing.th2File.isNewFile = true;
      await add(
        tester,
        MPFakeBrowserFile('/home/x/plan.png', mpTestPNG),
        isDone: shows("n'a pas encore de fichier"),
      );
      await tester.pumpAndSettle();
      await clickOn(tester, 'Fermer');
      expect(server.requests, isEmpty);
      expect(sketchesOf(tester), isEmpty);
    });

    testWidgets('a drawing read again meanwhile says where the image is', (
      WidgetTester tester,
    ) async {
      await start(tester);
      server.gate = Completer<void>();
      await add(
        tester,
        MPFakeBrowserFile('/home/x/plan.png', mpTestPNG),
        isDone: shows('Mo'),
      );
      server.addText('plan.th2', mpUnderockTestEditedDrawing);
      aux.port.request('r', 'document/reload');

      /// The files are being read when the image arrives.
      await pumpUntil(tester, () => server.requests.contains('GET fichiers'));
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
  });
}
