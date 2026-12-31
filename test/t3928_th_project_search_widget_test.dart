// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/th_project_search_controller.dart';
import 'package:mapiah/src/controllers/th_project_tree_ui_controller.dart';
import 'package:mapiah/src/elements/th_project_search/th_project_search_scope.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/widgets/th_project_search_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'th_test_aux.dart';

void main() {
  final bool isEnvironmentReady = THTestAux.ensureTestEnvironment();

  if (!isEnvironmentReady) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator mpLocator = MPLocator();

  Directory? tempDir;

  THProjectSearchController c() => mpLocator.thProjectSearchController;

  // `THProjectController.openProject` schedules event-loop futures, so project
  // setup and searching must run in real async, outside the widget tester's
  // fake-async zone.
  Future<void> setUpQuery(
    WidgetTester tester,
    String query, {
    THProjectSearchScope scope = THProjectSearchScope.projectFiles,
  }) async {
    await tester.runAsync(() async {
      tempDir = Directory.systemTemp.createTempSync('mapiah_search_widget_');
      File(p.join(tempDir!.path, 'thconfig'))
          .writeAsStringSync('encoding UTF-8\nsource cave.th\n');
      File(p.join(tempDir!.path, 'cave.th'))
          .writeAsStringSync('survey cave\n# TODO marker\nendsurvey\n');
      await mpLocator.thProjectController.openProject(
        p.join(tempDir!.path, 'thconfig'),
      );
      c().setScope(scope);
      c().setQuery(query);
      await c().submitQuery();
    });
  }

  Widget wrap({double width = 320}) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    home: Scaffold(
      body: SizedBox(width: width, child: const THProjectSearchWidget()),
    ),
  );

  setUp(() {
    mpLocator.appLocalizations = AppLocalizationsEn();
    mpLocator.mpGeneralController.mainWindow.showTree();
  });

  tearDown(() async {
    c().setQuery('');
    await c().submitQuery();
    mpLocator.thProjectController.closeProject();
    mpLocator.mpGeneralController.reset();
    final Directory? dir = tempDir;
    if ((dir != null) && dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
    tempDir = null;
  });

  testWidgets('empty query shows its state; back action returns to tree', (
    WidgetTester tester,
  ) async {
    await setUpQuery(tester, '');

    await tester.pumpWidget(wrap());
    await tester.pump();

    expect(
      find.text(AppLocalizationsEn().projectSearchEmptyQuery),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('THProjectSearchWidget|BackButton')),
    );
    await tester.pump();

    expect(
      mpLocator.mpGeneralController.mainWindow.sidebarMode,
      THProjectSidebarMode.tree,
    );
  });

  testWidgets(
    'a query renders a grouped result, a summary and enables Replace All',
    (WidgetTester tester) async {
      await setUpQuery(tester, 'marker');

      await tester.pumpWidget(wrap());
      await tester.pump();

      expect(
        find.byKey(const ValueKey('THProjectSearchWidget|Summary')),
        findsOneWidget,
      );
      expect(
        find.byKey(
          ValueKey<String>(
            'THProjectSearchResultWidget|Group|'
            '${c().results.single.canonicalPath}',
          ),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(
                const ValueKey('THProjectSearchWidget|ReplaceAllButton'),
              ),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets('Replace All is disabled for an empty query', (
    WidgetTester tester,
  ) async {
    await setUpQuery(tester, '');

    await tester.pumpWidget(wrap());
    await tester.pump();

    expect(
      tester
          .widget<FilledButton>(
            find.byKey(
              const ValueKey('THProjectSearchWidget|ReplaceAllButton'),
            ),
          )
          .onPressed,
      isNull,
    );
  });

  group('with a text of another size', () {
    Finder keyed(String prefix) => find.byWidgetPredicate(
      (Widget widget) =>
          '${widget.key}'.contains('THProjectSearchResultWidget|$prefix|'),
    );

    Finder widgetKey(String name) =>
        find.byKey(ValueKey<String>('THProjectSearchWidget|$name'));

    Future<void> pumpResults(
      WidgetTester tester, {
      required double scale,
      required double width,
    }) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await setUpQuery(tester, 'marker');

      final String path = c().results.single.canonicalPath;

      if (!c().expandedResultPaths.contains(path)) {
        c().toggleExpanded(path);
      }
      await tester.pumpWidget(wrap(width: width));
      await tester.pump();
    }

    testWidgets('up to 100 %, the header and the results keep their sizes', (
      WidgetTester tester,
    ) async {
      for (final double scale in <double>[0.5, 1]) {
        await pumpResults(tester, scale: scale, width: 320);

        expect(
          tester.getSize(widgetKey('BackButton')).height,
          mpProjectTreeRowHeight,
        );
        expect(
          tester.getSize(keyed('Group')).height,
          mpProjectSearchGroupRowHeight,
        );
        expect(
          tester.getSize(keyed('Match')).height,
          mpProjectSearchResultRowHeight,
        );
        expect(tester.takeException(), isNull);
        tempDir!.deleteSync(recursive: true);
      }
    });

    for (final (double scale, double width) in <(double, double)>[
      (1.5, 360),
      (2, 480),
      (2, 240),
      (2, 180),
      (3, 240),
    ]) {
      testWidgets('at ${(scale * 100).round()} %, a panel of '
          '${width.round()} pixels shows whole titles and results', (
        WidgetTester tester,
      ) async {
        await pumpResults(tester, scale: scale, width: width);

        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(widgetKey('BackButton')).height,
          greaterThanOrEqualTo(mpProjectTreeRowHeight * scale),
        );
        expect(
          tester.getSize(keyed('Group')).height,
          greaterThanOrEqualTo(mpProjectSearchGroupRowHeight * scale),
        );
        expect(
          tester.getSize(keyed('Match')).height,
          greaterThanOrEqualTo(mpProjectSearchResultRowHeight * scale),
        );

        final Finder texts = find.descendant(
          of: find.byWidgetPredicate(
            (Widget widget) =>
                '${widget.key}'.contains('THProjectSearchResultWidget|') ||
                ((widget is Text) &&
                    (widget.data == AppLocalizationsEn().projectSearchTitle)),
          ),
          matching: find.byType(RichText),
        );

        expect(texts, findsAtLeastNWidgets(5));
        for (final RenderParagraph text
            in tester.renderObjectList<RenderParagraph>(texts)) {
          final String content = text.text.toPlainText();

          // An icon.
          if (content.runes.length == 1) {
            continue;
          }

          expect(text.didExceedMaxLines, isFalse, reason: content);
          expect(
            text.size.height,
            greaterThanOrEqualTo(
              text.getMaxIntrinsicHeight(text.size.width) - 0.5,
            ),
            reason: content,
          );
          expect(text.textScaler.scale(10), 10 * scale, reason: content);
        }

        for (final String name in <String>[
          'ToggleReplaceButton',
          'CaseSensitiveToggle',
          'RefreshButton',
          'ReplaceAllButton',
        ]) {
          expect(
            tester.getRect(widgetKey(name)).right,
            lessThanOrEqualTo(width),
          );
        }
        expect(
          tester.getSize(widgetKey('QueryField')).width,
          greaterThanOrEqualTo(100),
        );
      });
    }

    testWidgets('the query keeps its text and the focus when the size of the '
        'text changes', (WidgetTester tester) async {
      await pumpResults(tester, scale: 1, width: 240);
      await tester.tap(widgetKey('QueryField'));

      for (final double scale in <double>[2, 1]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pump();
        await tester.pump();

        final TextField field = tester.widget(widgetKey('QueryField'));

        expect(field.controller!.text, 'marker');
        expect(field.focusNode!.hasFocus, isTrue);
        expect(tester.takeException(), isNull);
      }
    });
  });
}
