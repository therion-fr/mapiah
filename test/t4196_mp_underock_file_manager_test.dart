// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/elements/th_project/th_project_file_node.dart';
import 'package:mapiah/src/elements/th_project/th_project_node.dart';
import 'package:mapiah/src/elements/th_project/th_survey_node.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/underock/mp_underock_file_manager.dart';
import 'package:mapiah/src/widgets/th_project_tree_node_widget.dart';
import 'package:material_ui/material_ui.dart';

import 'mp_underock_fake_browser.dart';
import 'mp_underock_host_test_aux.dart';
import 'th_test_aux.dart';

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  const String label = 'Renommer, déplacer ou supprimer…';

  final MPLocator locator = MPLocator();

  late MPUnderockHostTestAux aux;

  void createAux({bool isInFrame = true}) {
    aux = MPUnderockHostTestAux(isInFrame: isInFrame);
    addTearDown(() {
      locator.mpFileManager = null;
      aux.dispose();
    });
  }

  Future<void> start(WidgetTester tester, {required List<String> groups}) =>
      tester.runAsync(() async {
        createAux();
        aux.server.addText(
          'a.th',
          'survey a\n  input plans/salle.th2\n  input absent.th2\nendsurvey\n',
        );
        aux.server.addText('plans/salle.th2', mpUnderockTestDrawing);
        await aux.start(welcome: mpUnderockWelcome(groups: groups));
        locator.mpFileManager = aux.host.fileManager;
      });

  List<THProjectNode> allNodes() {
    final List<THProjectNode> nodes = <THProjectNode>[];

    void visit(THProjectNode node) {
      nodes.add(node);
      node.children.forEach(visit);
    }

    visit(locator.thProjectController.projectRootNode!);

    return nodes;
  }

  THProjectNode fileNode(String path) =>
      allNodes().whereType<THProjectFileNode>().firstWhere(
        (THProjectFileNode node) =>
            node.absolutePath == aux.fileSystem.pathOf(path),
      );

  Future<void> openMenu(WidgetTester tester, THProjectNode node) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: THProjectTreeNodeWidget(
            key: UniqueKey(),
            node: node,
            depth: 0,
            isSelected: false,
            isDirty: false,
          ),
        ),
      ),
    );
    await tester.tap(
      find.byType(THProjectTreeNodeWidget),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('each file of the draft can be shown in the shell', (
    WidgetTester tester,
  ) async {
    await start(
      tester,
      groups: <String>[
        ...mpUnderockAllShellGroups,
        MPUnderockFileManager.group,
      ],
    );

    for (final String path in <String>['thconfig', 'a.th', 'plans/salle.th2']) {
      await openMenu(tester, fileNode(path));
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(aux.port.paramsOf('file/manage').last, <String, Object?>{
        'file': path,
      });
    }

    expect(aux.port.paramsOf('file/manage'), hasLength(3));
  });

  testWidgets('a survey and a missing file have no such entry', (
    WidgetTester tester,
  ) async {
    await start(
      tester,
      groups: <String>[
        ...mpUnderockAllShellGroups,
        MPUnderockFileManager.group,
      ],
    );
    await openMenu(tester, allNodes().whereType<THSurveyNode>().first);
    expect(find.byType(MenuItemButton), findsWidgets);
    expect(find.text(label), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await openMenu(tester, fileNode('absent.th2'));
    expect(find.text(label), findsNothing);
  });

  testWidgets('a shell that does not know the message gets none', (
    WidgetTester tester,
  ) async {
    await start(tester, groups: mpUnderockAllShellGroups);
    await openMenu(tester, fileNode('a.th'));
    expect(find.byType(MenuItemButton), findsWidgets);
    expect(find.text(label), findsNothing);
  });

  testWidgets('nothing is there without a shell', (WidgetTester tester) async {
    await tester.runAsync(() async {
      createAux(isInFrame: false);
      await aux.start();
    });
    expect(aux.host.fileManager, isNull);
  });
}
