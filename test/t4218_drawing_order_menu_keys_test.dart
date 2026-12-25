// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/auxiliary/mp_shortcut_aux.dart';
import 'package:mapiah/src/auxiliary/mp_text_to_user.dart';
import 'package:mapiah/src/auxiliary/th_project_tree_visible_row.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:material_ui/material_ui.dart';

import 'th2_element_tree_test_aux.dart';
import 'th_test_aux.dart';

final RegExp _symbols = RegExp('[⌘⇧⌥⌃]');

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator mpLocator = MPLocator();

  group('MPShortcutAux.label in a browser', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    /// The keys of _Bring forward_ and _Bring to front_, then every modifier.
    Future<List<String>> labelsIn(String languageCode) async {
      final MaterialLocalizations localizations =
          await GlobalMaterialLocalizations.delegate.load(Locale(languageCode));

      return <SingleActivator>[
            MPShortcutAux.primary(LogicalKeyboardKey.bracketRight),
            MPShortcutAux.primary(LogicalKeyboardKey.bracketRight, shift: true),
            const SingleActivator(
              LogicalKeyboardKey.keyX,
              alt: true,
              control: true,
              meta: true,
              shift: true,
            ),
          ]
          .map(
            (SingleActivator activator) =>
                MPShortcutAux.label(activator, localizations, isWeb: true),
          )
          .toList();
    }

    const Map<String, List<String>> expectedByLanguage = <String, List<String>>{
      'en': <String>['Command+]', 'Command+Shift+]'],
      'pt': <String>['Command+]', 'Command+Shift+]'],
      'fr': <String>['Commande+]', 'Commande+Maj+]'],
    };

    for (final MapEntry<String, List<String>> expected
        in expectedByLanguage.entries) {
      test('names the keys on macOS in ${expected.key}', () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;

        final List<String> labels = await labelsIn(expected.key);

        expect(labels.take(expected.value.length), expected.value);
        expect(labels.where(_symbols.hasMatch), isEmpty);
      });
    }

    test('stays the same on Linux and Windows', () async {
      for (final TargetPlatform platform in <TargetPlatform>[
        TargetPlatform.linux,
        TargetPlatform.windows,
      ]) {
        debugDefaultTargetPlatformOverride = platform;

        expect((await labelsIn('en')).take(2), <String>[
          'Ctrl+]',
          'Ctrl+Shift+]',
        ]);
        expect((await labelsIn('fr')).take(2), <String>[
          'Ctrl+]',
          'Ctrl+Maj+]',
        ]);
      }
    });
  });

  group('drawing order menu on macOS', () {
    late TH2TreeTestProject project;

    setUp(() async {
      mpLocator.appLocalizations = AppLocalizationsEn();
      await mpLocator.mpSettingsController.initialized;
      MPTextToUser.initialize();
      mpLocator.thProjectController.closeProject();
      mpLocator.mpGeneralController.reset();
      mpLocator.thProjectTreeUIController.setFilterText('');
      mpLocator.thProjectTreeUIController.expandedNodeIds.clear();
      mpLocator.thProjectTreeUIController.expandedTH2ScrapIds.clear();
      mpLocator.mpGeneralController.mainWindow.setSidebarCollapsed(false);
      project = TH2TreeTestProject.create();
      addTearDown(project.delete);
    });

    for (final (String kind, String thID) in <(String, String)>[
      ('an element', 'l1'),
      ('a scrap', 's1'),
    ]) {
      testWidgets('$kind shows each shortcut once', (
        WidgetTester tester,
      ) async {
        tester.view.physicalSize = const Size(1600, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await tester.pumpWidget(buildTH2TreeTestApp());
        await openTH2TreeProject(tester, project);
        await tester.tap(
          find.byKey(
            ValueKey<String>(
              'THProjectTreeNodeChevron|${th2NodeOf(project, 'a.th2').id}',
            ),
          ),
        );
        await tester.pump();

        final String path = project.pathOf('a.th2');
        final TH2FileEditController controller = (await settleTH2Load(
          tester,
          path,
        ))!;

        expandTH2TreeScraps(path);
        await tester.pump();

        final String rowId = th2ElementTreeRowId(
          th2FilePath: path,
          elementMPID: controller.th2File.mpIDByTHID(thID)!,
        );

        await tester.tap(
          find.byKey(ValueKey<String>('TH2ElementTreeRowWidget|$rowId')),
          buttons: kSecondaryButton,
        );
        await tester.pump();
        await tester.pump();

        const Map<String, String> labelByAction = <String, String>{
          'BringForward': '⌘ ]',
          'SendBackward': '⌘ [',
          'BringToFront': '⇧ ⌘ ]',
          'SendToBack': '⇧ ⌘ [',
        };

        for (final MapEntry<String, String> entry in labelByAction.entries) {
          final Finder item = find.byKey(
            ValueKey<String>('THProjectTreeRowContextMenu${entry.key}|$rowId'),
          );

          expect(tester.widget<MenuItemButton>(item).shortcut, isNull);
          expect(
            find.descendant(of: item, matching: find.text(entry.value)),
            findsOneWidget,
          );
          expect(find.text(entry.value), findsOneWidget);
        }
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
    }
  });
}
