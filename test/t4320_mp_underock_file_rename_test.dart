// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th_project_tree_ui_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/controllers/types/mp_project_tree_view.dart';
import 'package:mapiah/src/controllers/types/mp_setting_type.dart';
import 'package:mapiah/src/controllers/types/mp_window_type.dart';
import 'package:mapiah/src/elements/command_options/th_command_option.dart';
import 'package:mapiah/src/elements/th_element.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/pages/th2_file_tabs_page.dart';
import 'package:mapiah/src/underock/mp_underock_closed_tabs_dialog.dart';
import 'package:mapiah/src/underock/mp_underock_file_manager.dart';
import 'package:mapiah/src/widgets/mp_overlay_window_widget.dart';
import 'package:mapiah/src/widgets/mp_workspace_window_scope.dart';
import 'package:mapiah/src/widgets/options/mp_id_option_widget.dart';
import 'package:mapiah/src/widgets/th_project_tree_node_widget.dart';
import 'package:mapiah/src/widgets/th_project_tree_rename_field_widget.dart';
import 'package:mapiah/src/widgets/th_project_tree_widget.dart';
import 'package:material_ui/material_ui.dart';

import 'mp_underock_fake_browser.dart';
import 'mp_underock_fake_server.dart';
import 'mp_underock_host_test_aux.dart';
import 'th_test_aux.dart';

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator locator = MPLocator();
  final Finder field = find.byType(THProjectTreeRenameFieldWidget);

  late MPUnderockHostTestAux aux;
  late MPUnderockFakeServer server;

  Future<void> start() async {
    aux = MPUnderockHostTestAux();
    server = aux.server;
    await aux.start(
      welcome: mpUnderockWelcome(
        groups: <String>[
          ...mpUnderockAllShellGroups,
          MPUnderockFileManager.group,
        ],
      ),
    );
    aux.host.followProject();
    locator.mpFileManager = aux.host.fileManager;
    server.requests.clear();
    addTearDown(() {
      locator.mpFileManager = null;
      locator.thProjectTreeUIController.stopRenaming();
      aux.dispose();
    });
  }

  Future<String?> rename(String path, String name) =>
      locator.mpFileManager!.rename(aux.fileSystem.pathOf(path), name);

  List<String> tabs() => aux.general.mainWindow.openFileOrder
      .map(aux.fileSystem.serverPathOf)
      .toList();

  Iterable<String> writes() =>
      server.requests.where((String request) => !request.startsWith('GET'));

  group('the file', () {
    test('has its new name everywhere, and its tab stays', () async {
      await start();

      final THTextEditorController text = await aux.openText('a.th');
      final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

      await aux.openText('b.th');
      aux.general.setActiveTab(1);
      drawing.setCanvasView(center: const Offset(3, 4), scale: 5);
      text.setContent('${text.content}# last\n');

      expect(await rename('plan.th2', 'salle 2'), isNull);

      expect(server.files.keys, isNot(contains('plan.th2')));
      expect(server.textOf('salle 2.th2'), mpUnderockTestDrawing);
      expect(server.textOf('a.th'), contains('input salle 2.th2'));
      expect(server.textOf('a.th'), endsWith('# last\n'));
      expect(writes(), <String>['PUT a.th', 'POST deplacement']);

      expect(tabs(), <String>['a.th', 'salle 2.th2', 'b.th']);
      expect(aux.general.mainWindow.activeTabIndex, 1);
      expect(text.content, server.textOf('a.th'));
      expect(text.isDirty, isFalse);
      expect(aux.fileSystem.fileExistsSync(drawing.filename), isFalse);

      final TH2FileEditController renamed = aux.general
          .getTH2FileEditControllerIfExists(
            aux.fileSystem.pathOf('salle 2.th2'),
          )!;

      expect(renamed.isFileLoaded, isTrue);
      expect(renamed.canvasScale, 5);
      expect(renamed.canvasCenterX, 3);
      expect(renamed.canvasCenterY, 4);
      expect(
        (aux.port.paramsOf('document/shown').last!
            as Map<String, Object?>)['file'],
        'salle 2.th2',
      );
      expect(aux.draft.draftSaver.unsavedFiles, isEmpty);

      /// It is written under its new name.
      MPUnderockHostTestAux.movePoint(renamed, const Offset(7, 7));
      expect((await aux.draft.draftSaver.saveAll()).unsaved, isEmpty);
      expect(server.textOf('salle 2.th2'), contains('point 7 7'));
      expect(server.files.keys, isNot(contains('plan.th2')));
    });

    test('stays a text of the project', () async {
      await start();

      final THTextEditorController text = await aux.openText('a.th');

      expect(text.isProjectBound, isTrue);
      text.cursorLine = 1;
      expect(await rename('a.th', 'c'), isNull);
      expect(server.textOf('thconfig'), contains('source c.th'));

      final THTextEditorController renamed = aux.general
          .getTextEditorControllerIfExists(aux.fileSystem.pathOf('c.th'))!;

      expect(renamed.isProjectBound, isTrue);
      expect(renamed.content, server.textOf('c.th'));
      expect(
        locator.thProjectController.activeSelectedNodeId,
        'file:${aux.fileSystem.pathOf('c.th')}',
      );
      renamed.setContent('${renamed.content}# more\n');
      expect((await aux.draft.draftSaver.saveAll()).unsaved, isEmpty);
      expect(server.textOf('c.th'), endsWith('# more\n'));
    });

    test('keeps its rows open in the tree', () async {
      await start();

      final THProjectTreeUIController tree = locator.thProjectTreeUIController;
      final String from = aux.fileSystem.pathOf('a.th');
      final String to = aux.fileSystem.pathOf('c.th');

      tree
        ..expand('file:$from')
        ..expand('survey:$from:1');
      expect(await rename('a.th', 'c.th'), isNull);
      expect(tree.isExpanded('file:$to'), isTrue);
      expect(tree.isExpanded('survey:$to:1'), isTrue);
      expect(tree.isExpanded('file:$from'), isFalse);
    });

    test('keeps its rows open in the tree by folder', () async {
      await start();

      final THProjectTreeUIController tree = locator.thProjectTreeUIController;
      final String from = aux.fileSystem.pathOf('a.th');
      final String to = aux.fileSystem.pathOf('c.th');

      await locator.mpProjectTreeViewController.loaded;
      locator.mpProjectTreeViewController.choose(MPProjectTreeView.folder);
      addTearDown(
        () => locator.mpSettingsController.resetStringList(
          MPSettingID.Internal_ProjectTreeViews,
        ),
      );
      expect(tree.isByFolder, isTrue);
      tree
        ..expand('file:$from')
        ..expand('survey:$from:1');
      expect(await rename('a.th', 'c.th'), isNull);
      expect(tree.isExpanded('file:$to'), isTrue);
      expect(tree.isExpanded('survey:$to:1'), isTrue);
      expect(tree.isExpanded('file:$from'), isFalse);
    });

    testWidgets('closes the option window of its drawing, with a message', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.runAsync(start);

      final TH2FileEditController drawing = (await tester.runAsync(
        () => aux.openDrawing('plan.th2'),
      ))!;

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: aux.general.mainWindow.navigatorKey,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const TH2FileTabsPage(),
        ),
      );
      await tester.pumpAndSettle();
      drawing.setActiveScrapByChildElement(drawing.th2File.elementByTHID('p1'));
      drawing.selectionController.setSelectedElements(<THElement>[
        drawing.th2File.elementByTHID('p1'),
      ], setState: true);
      drawing.optionEditController
        ..showOptionsOverlayWindow()
        ..performToggleOptionShownStatus(
          optionType: THCommandOptionType.id,
          outerAnchorPosition: const Offset(500, 300),
          openerType: MPWindowType.commandOptions,
        );
      await tester.pumpAndSettle();
      expect(find.byType(MPIDOptionWidget), findsOneWidget);

      final Future<String?> renaming = rename('plan.th2', 'salle');
      final String renamedPath = aux.fileSystem.pathOf('salle.th2');

      TH2FileEditController? renamed() =>
          aux.general.getTH2FileEditControllerIfExists(renamedPath);

      for (int i = 0; (i < 200) && !(renamed()?.isFileLoaded ?? false); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }

      await tester.pumpAndSettle();
      expect(await renaming, isNull);
      expect(find.byType(MPOverlayWindowWidget), findsNothing);
      expect(
        find.textContaining(
          locator.appLocalizations.optionNotAppliedDrawingReadAgain,
        ),
        findsOneWidget,
      );
      expect(renamed()!.hasUnsavedChanges, isFalse);
      expect(renamed()!.th2FileFocusNode.hasFocus, isTrue);
    });

    test('is renamed when only the answer is lost', () async {
      await start();
      server.writeFaults.add(const MPUnderockCutAfter());
      expect(await rename('plan.th2', 'salle'), isNull);
      expect(server.files.keys, contains('salle.th2'));
      expect(
        aux.fileSystem.fileExistsSync(aux.fileSystem.pathOf('salle.th2')),
        isTrue,
      );
    });
  });

  group('nothing changes', () {
    Future<void> refuses(
      String name,
      String reason, {
      MPUnderockFakeFault? fault,
    }) async {
      await aux.openDrawing('plan.th2');

      if (fault != null) {
        server.writeFaults.add(fault);
      }

      expect(await rename('plan.th2', name), contains(reason));
      expect(server.files.keys, contains('plan.th2'));
      expect(tabs(), <String>['plan.th2']);
      expect(server.textOf('a.th'), contains('input plan.th2'));
    }

    test('for a name that is not one', () async {
      await start();
      server.addText('pris.th2', '');
      await refuses('  ', 'Écrivez un nom');
      await refuses('.cache', 'commencer par un point');
      await refuses('a/b', 'ne peut pas contenir');
      await refuses(r'a\b', 'ne peut pas contenir');
      await refuses('é' * 122, 'trop long');
      await refuses('a', 'nom « a.th2 »', fault: _refusal('fichier_existe'));
      expect(writes(), <String>['POST deplacement']);

      /// Another person made it since the draft was read.
      await refuses('pris', 'nom « pris.th2 »');
    });

    test('for the same name', () async {
      await start();
      expect(await rename('plan.th2', 'plan'), isNull);
      expect(server.requests, isEmpty);
    });

    test('when the server refuses', () async {
      await start();
      await refuses(
        'salle',
        'corriger toutes les lignes',
        fault: _refusal('correction_impossible'),
      );
      await refuses(
        'salle',
        'Alice modifie',
        fault: const MPUnderockAnswer(
          409,
          '{"code":"fichier_reserve","chemin":"a.th","nom":"Alice"}',
        ),
      );
      await refuses(
        'salle',
        "n'a pas répondu",
        fault: const MPUnderockCutBefore(),
      );
      await refuses(
        'salle',
        "n'a pas pu changer le nom",
        fault: const MPUnderockAnswer(500),
      );
    });

    test('while a text can not go to the server', () async {
      await start();

      final THTextEditorController text = await aux.openText('b.th');

      text.setContent('survey b\n# mine\nendsurvey\n');
      server.addText('b.th', 'survey b\n# another one\nendsurvey\n');
      expect(
        await rename('plan.th2', 'salle'),
        allOf(contains("Le nom n'a pas changé"), contains('b.th')),
      );
      expect(server.files.keys, contains('plan.th2'));
      expect(text.content, contains('# mine'));
    });

    test('for a file another person changed, which is read again', () async {
      await start();
      server.addText('plan.th2', mpUnderockTestEditedDrawing);
      expect(await rename('plan.th2', 'salle'), contains("Quelqu'un d'autre"));
      expect(
        aux.fileSystem.readAsStringSync(aux.fileSystem.pathOf('plan.th2')),
        mpUnderockTestEditedDrawing,
      );
      expect(await rename('plan.th2', 'salle'), isNull);
    });
  });

  test('a configuration file keeps its name', () async {
    await start();

    bool can(String path) =>
        locator.mpFileManager!.canRename(aux.fileSystem.pathOf(path));

    expect(can('thconfig'), isFalse);
    expect(can('absent.th'), isFalse);
    expect(can('a.th'), isTrue);
    expect(can('plan.th2'), isTrue);
  });

  group('the tree', () {
    Future<void> show(WidgetTester tester) async {
      await tester.runAsync(start);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: aux.general.mainWindow.navigatorKey,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MPWorkspaceWindowScope(
              window: aux.general.mainWindow,
              child: const THProjectTreeWidget(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder row(String label) =>
        find.widgetWithText(THProjectTreeNodeWidget, label);

    Future<void> openField(WidgetTester tester, String label) async {
      await tester.tap(row(label), buttons: kSecondaryButton);
      await tester.pumpAndSettle();

      /// Not the entry of the desktop too, which renames on the disk.
      expect(find.text('Rename file…'), findsNothing);
      await tester.ensureVisible(find.text('Renommer…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Renommer…'));
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
    }

    Future<void> settle(WidgetTester tester, bool Function() isDone) async {
      for (int i = 0; (i < 200) && !isDone(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }

      expect(isDone(), isTrue);
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> submit(WidgetTester tester, String name) async {
      await tester.enterText(find.byType(EditableText).last, name);
      await tester.testTextInput.receiveAction(TextInputAction.done);
    }

    testWidgets('renames with Enter, and undoes it', (
      WidgetTester tester,
    ) async {
      await show(tester);
      await openField(tester, 'a.th');

      final EditableText text = tester.widget(find.byType(EditableText).last);

      expect(text.focusNode.hasFocus, isTrue);
      expect(text.controller.text, 'a');
      expect(text.controller.selection.textInside('a'), 'a');
      await submit(tester, 'c');
      await settle(tester, () => row('c.th').evaluate().isNotEmpty);
      expect(field, findsNothing);
      expect(find.byType(MPUnderockClosedTabsDialog), findsNothing);
      expect(find.textContaining("« a.th » s'appelle"), findsOneWidget);
      expect(find.textContaining('corrigé la ligne'), findsOneWidget);

      await tester.tap(find.text('Annuler'));
      await settle(tester, () => row('a.th').evaluate().isNotEmpty);
      expect(server.textOf('thconfig'), contains('source a.th'));
      expect(find.text('Annuler'), findsNothing);
      expect(field, findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('keeps a name that is refused, with the reason', (
      WidgetTester tester,
    ) async {
      await show(tester);
      await openField(tester, 'a.th');
      await submit(tester, 'b');
      await settle(
        tester,
        () => find.textContaining('porte déjà').evaluate().isNotEmpty,
      );

      final EditableText text = tester.widget(find.byType(EditableText).last);

      expect(text.controller.text, 'b');
      expect(text.focusNode.hasFocus, isTrue);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(server.requests, isEmpty);
    });

    testWidgets('gives up with Escape, and closes a field without a change', (
      WidgetTester tester,
    ) async {
      await show(tester);
      await openField(tester, 'a.th');
      await tester.enterText(find.byType(EditableText).last, 'c');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(field, findsNothing);

      await openField(tester, 'a.th');
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(server.requests, isEmpty);
    });

    testWidgets('opens the field with F2 on a row that has the focus', (
      WidgetTester tester,
    ) async {
      await show(tester);
      Focus.of(tester.element(find.text('a.th'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
    });

    testWidgets('the project file has no such entry', (
      WidgetTester tester,
    ) async {
      await show(tester);
      await tester.tap(row('thconfig'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('Déplacer ou supprimer…'), findsOneWidget);
      expect(find.text('Renommer…'), findsNothing);
    });
  });
}

MPUnderockAnswer _refusal(String code) => MPUnderockAnswer.code(409, code);
