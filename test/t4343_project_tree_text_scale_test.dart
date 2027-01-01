// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/auxiliary/mp_text_to_user.dart';
import 'package:mapiah/src/auxiliary/th_project_tree_visible_row.dart';
import 'package:mapiah/src/auxiliary/th_project_unincluded_files_aux.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/mp_recent_projects_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th_project_tree_ui_controller.dart';
import 'package:mapiah/src/controllers/types/mp_setting_type.dart';
import 'package:mapiah/src/elements/th_project/th_project_node.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/mp_file_read_write/th_project_path_resolver.dart';
import 'package:mapiah/src/widgets/th2_element_type_icon_widget.dart';
import 'package:mapiah/src/widgets/th_project_tree_node_icon_widget.dart';
import 'package:mapiah/src/widgets/th_project_tree_row_shell_widget.dart';
import 'package:mapiah/src/widgets/th_project_tree_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'th2_element_tree_test_aux.dart';
import 'th_test_aux.dart';

const String _longSurvey = 'grande_salle_des_concretions_oubliees';
const String _longData = 'releves_de_la_galerie_principale_nord';
const String _longDrawing = 'plan_de_la_galerie_principale_nord';
const String _longScrap = 'scrap_du_plan_de_la_galerie_principale';
const String _longPoint = 'point_de_la_galerie_principale_nord';
const String _longUnincluded = 'ancien_plan_de_la_galerie_principale.th2';
const String _longOutside = 'dessin_ouvert_hors_du_projet_principal';
const int _nestedSurveys = 8;

final String _drawing =
    'encoding utf-8\n'
    'scrap $_longScrap -projection plan\n'
    '  point 1 1 station -id $_longPoint -name 1\n'
    '  line wall -id paroi_de_gauche_de_la_galerie\n'
    '    10 20\n'
    '    30 40\n'
    '  endline\n'
    'endscrap\n'
    'scrap s2 -projection plan\n'
    '  line wall -id paroi_de_droite_de_la_galerie\n'
    '    10 20\n'
    '    30 40\n'
    '  endline\n'
    'endscrap\n'
    'join paroi_de_gauche_de_la_galerie paroi_de_droite_de_la_galerie\n';

/// The project tree with a text of another size, as a person who enlarges
/// the text of the system or of the page sees it.
void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator mpLocator = MPLocator();
  late TH2TreeTestProject project;
  late TH2TreeTestProject outside;

  THProjectTreeUIController uiController() =>
      mpLocator.thProjectTreeUIController;

  String canonical(TH2TreeTestProject of, String name) =>
      THProjectPathResolver.canonicalize(p.absolute(of.pathOf(name)));

  setUpAll(() async {
    await mpLocator.mpSettingsController.initialized;
    await mpLocator.mpRecentProjectsController.loaded;
  });

  setUp(() async {
    mpLocator.appLocalizations = AppLocalizationsEn();
    await mpLocator.mpSettingsController.initialized;
    mpLocator.mpSettingsController.setBool(
      MPSettingID.Main_TelemetryConsent,
      false,
    );
    MPTextToUser.initialize();
    mpLocator.thProjectController.closeProject();
    mpLocator.mpGeneralController.reset();
    uiController().setFilterText('');
    uiController().expandedNodeIds.clear();
    uiController().expandedTH2ScrapIds.clear();
    mpLocator.thProjectUnincludedFilesController.scanner = (
      String folder,
    ) async => THProjectUnincludedFilesAux.scanSync(folder);
    if (mpLocator.thProjectUnincludedFilesController.isSectionCollapsed) {
      mpLocator.thProjectUnincludedFilesController.toggleSectionCollapsed();
    }

    project = TH2TreeTestProject.create();
    outside = TH2TreeTestProject.create();
    project.write('thconfig', 'source $_longData.th\n');
    project.write(
      '$_longData.th',
      'survey $_longSurvey\n'
          '  input $_longDrawing.th2\n'
          '${<String>[for (int i = 0; i < _nestedSurveys; i++) 'survey niveau_$i\n'].join()}'
          '${'endsurvey\n' * _nestedSurveys}'
          'endsurvey\n',
    );
    project.write('$_longDrawing.th2', _drawing);
    project.write(_longUnincluded, _drawing);
    outside.write('$_longOutside.th2', th2TreeValidContents);
  });

  tearDown(() {
    mpLocator.thProjectUnincludedFilesController.scanner =
        THProjectUnincludedFilesAux.scan;
    mpLocator.thProjectController.closeProject();
    mpLocator.mpGeneralController.reset();
    project.delete();
    outside.delete();
  });

  void setTextScale(WidgetTester tester, double scale) {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  /// The tree alone, [width] pixels wide.
  Future<void> pumpTree(
    WidgetTester tester, {
    required double scale,
    required double width,
    double height = 6000,
  }) async {
    setTextScale(tester, scale);
    tester.view.physicalSize = Size(1200, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, child: const THProjectTreeWidget()),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<TH2FileEditController> load(WidgetTester tester, String path) async {
    final TH2FileEditController controller = mpLocator.mpGeneralController
        .getTH2FileEditController(filename: path);

    await tester.runAsync(controller.load);

    return controller;
  }

  void expandAll(THProjectNode node) {
    uiController().expandedNodeIds.add(node.id);
    node.children.forEach(expandAll);
  }

  /// Every kind of row, all of them expanded.
  Future<void> openWholeProject(WidgetTester tester) async {
    await openTH2TreeProject(tester, project);
    await tester.runAsync(mpLocator.thProjectUnincludedFilesController.refresh);

    final String drawing = canonical(project, '$_longDrawing.th2');
    final String standalone = canonical(outside, '$_longOutside.th2');

    await load(tester, drawing);
    await load(tester, standalone);
    mpLocator.mpGeneralController.addFileTab(standalone);
    expandAll(mpLocator.thProjectController.projectRootNode!);
    expandTH2TreeScraps(drawing);
    await tester.pump();
    await tester.pump();
  }

  /// The paragraph of the name that contains [text] in the tree.
  RenderParagraph nameOf(WidgetTester tester, String text) =>
      tester.renderObject<RenderParagraph>(
        find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byWidgetPredicate(
                (Widget widget) =>
                    (widget is RichText) &&
                    widget.text.toPlainText().contains(text),
              ),
            )
            .first,
      );

  /// Whether nothing of [paragraph] is cut: it has all its lines, and each
  /// letter is inside its box.
  void expectWhole(RenderParagraph paragraph) {
    final String text = paragraph.text.toPlainText();

    expect(paragraph.didExceedMaxLines, isFalse, reason: text);
    expect(
      paragraph.size.height,
      greaterThanOrEqualTo(
        paragraph.getMaxIntrinsicHeight(paragraph.size.width) - 0.5,
      ),
      reason: text,
    );

    for (int i = 0; i < text.length; i++) {
      // The space at the end of a line may hang out of the box.
      if (text[i] == ' ') {
        continue;
      }

      final ui.TextBox box = paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: i, extentOffset: i + 1),
          )
          .single;

      expect(box.right, lessThanOrEqualTo(paragraph.size.width + 0.5));
      expect(box.bottom, lessThanOrEqualTo(paragraph.size.height + 0.5));
    }
  }

  const List<String> longNames = <String>[
    _longSurvey,
    _longData,
    _longDrawing,
    _longScrap,
    _longPoint,
    'paroi_de_gauche_de_la_galerie paroi_de_droite_de_la_galerie',
    _longUnincluded,
    _longOutside,
  ];

  testWidgets('up to 100 %, rows, headings and icons keep their sizes and '
      'names stay on one line', (WidgetTester tester) async {
    for (final double scale in <double>[1, 0.5]) {
      await pumpTree(tester, scale: scale, width: 240);
      await openWholeProject(tester);

      final Iterable<Element> rows = find
          .byType(THProjectTreeRowShellWidget)
          .evaluate();

      expect(rows.length, greaterThan(_nestedSurveys + longNames.length));

      for (final Element row in rows) {
        expect(row.size!.height, mpProjectTreeRowHeight);
      }

      for (final String key in <String>[
        'THProjectUnincludedHeaderRow',
        'TH2OutsideProjectHeaderRow',
      ]) {
        expect(
          tester.getSize(find.byKey(ValueKey<String>(key))).height,
          mpProjectTreeOutsideProjectHeaderHeight,
        );
      }

      for (final Type type in <Type>[
        THProjectTreeNodeIconWidget,
        TH2ElementTypeIconWidget,
      ]) {
        expect(
          tester.getSize(find.byType(type).first),
          const Size.square(mpSmallIconSize),
        );
      }

      for (final String name in longNames) {
        expect(nameOf(tester, name).maxLines, 1);
        expect(nameOf(tester, name).overflow, TextOverflow.ellipsis);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  for (final (double scale, double width) in <(double, double)>[
    (1.25, 240),
    (2, 480),
    (2, 240),
    (2, 180),
    (4, 180),
  ]) {
    testWidgets('at ${(scale * 100).round()} %, a tree of ${width.round()} '
        'pixels shows whole names', (WidgetTester tester) async {
      await pumpTree(tester, scale: scale, width: width, height: 20000);
      await openWholeProject(tester);

      expect(tester.takeException(), isNull);

      for (final Element row
          in find.byType(THProjectTreeRowShellWidget).evaluate()) {
        expect(
          row.size!.height,
          greaterThanOrEqualTo(mpProjectTreeRowHeight * scale - 0.01),
        );
      }

      // A letter at 400 % is wider than what 180 pixels leave to a name.
      if (scale <= 2) {
        for (final String name in <String>[
          ...longNames,
          'niveau_${_nestedSurveys - 1}',
          'Not included in the project',
          'outside the project',
        ]) {
          expectWhole(nameOf(tester, name));
        }
      }
    });
  }

  testWidgets('at 200 %, icons, arrows and buttons follow the text', (
    WidgetTester tester,
  ) async {
    await pumpTree(tester, scale: 2, width: 480);
    await openWholeProject(tester);

    for (final Type type in <Type>[
      THProjectTreeNodeIconWidget,
      TH2ElementTypeIconWidget,
    ]) {
      expect(
        tester.getSize(find.byType(type).first),
        const Size.square(mpSmallIconSize * 2),
      );
    }

    final String scrapRowId = th2ElementTreeRowId(
      th2FilePath: canonical(project, '$_longDrawing.th2'),
      elementMPID: mpLocator.mpGeneralController
          .getTH2FileEditControllerIfExists(
            canonical(project, '$_longDrawing.th2'),
          )!
          .th2File
          .scrapMPIDs
          .first,
    );

    expect(
      tester.getSize(
        find.byKey(ValueKey('TH2ElementTreeScrapChevron|$scrapRowId')),
      ),
      const Size(mpSmallIconSize * 2, mpProjectTreeRowHeight * 2),
    );
    expect(
      tester.getSize(
        find.byKey(ValueKey('TH2ElementTreeVisibility|$scrapRowId')),
      ),
      const Size.square(mpProjectTreeRowHeight * 2),
    );
  });

  testWidgets('at 200 %, the button of a file not included is there without '
      'the pointer, so the row keeps its height under it', (
    WidgetTester tester,
  ) async {
    await pumpTree(tester, scale: 2, width: 480);
    await openWholeProject(tester);

    expect(
      find.byKey(
        ValueKey(
          'THProjectUnincludedIncludeButton|${canonical(project, _longUnincluded)}',
        ),
      ),
      findsOneWidget,
    );
  });

  for (final double width in <double>[180, 240, 480]) {
    testWidgets('at 200 %, the header of a tree of ${width.round()} pixels '
        'shows its whole title, with its buttons', (WidgetTester tester) async {
      await pumpTree(tester, scale: 2, width: width);
      await openTH2TreeProject(tester, project);

      final RenderParagraph title = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.text('Project'),
          matching: find.byType(RichText),
        ),
      );

      expectWhole(title);

      final Rect titleRect = tester.getRect(find.text('Project'));

      for (final String key in <String>[
        'THProjectTreeCollapseButton',
        'THProjectTreeRecentProjectsButton',
        'THProjectTreeSearchButton',
        'THProjectTreeRefreshProjectButton',
        'THProjectTreeCloseProjectButton',
      ]) {
        final Rect button = tester.getRect(find.byKey(ValueKey<String>(key)));

        expect(button.size, const Size.square(mpProjectTreeRowHeight * 2));
        expect(button.right, lessThanOrEqualTo(width));
        expect(button.overlaps(titleRect), isFalse);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('at 200 %, a tree of ${width.round()} pixels without a project '
        'shows whole recent projects', (WidgetTester tester) async {
      final MPRecentProjectsController recent =
          mpLocator.mpRecentProjectsController;

      recent.clear();
      addTearDown(recent.clear);
      recent.recordOpened(canonical(outside, '$_longOutside.th2'));
      await pumpTree(tester, scale: 2, width: width, height: 3000);

      final Finder texts = find.descendant(
        of: find.byKey(const ValueKey<String>('THProjectTreeRecentProject|0')),
        matching: find.byType(RichText),
      );

      expect(texts, findsNWidgets(3));

      for (final RenderParagraph text
          in tester
              .renderObjectList<RenderParagraph>(texts)
              .where(
                (RenderParagraph text) =>
                    text.text.toPlainText().runes.length > 1,
              )) {
        expectWhole(text);
      }
      expect(tester.takeException(), isNull);

      await tester.tap(
        find.byKey(const ValueKey<String>('THProjectTreeRecentProjectsButton')),
      );
      await tester.pumpAndSettle();

      final Finder name = find.descendant(
        of: find.byKey(
          const ValueKey<String>('THProjectTreeRecentProjectsMenuItem|0'),
        ),
        matching: find.text('$_longOutside.th2'),
      );

      expectWhole(
        tester.renderObject<RenderParagraph>(
          find.descendant(of: name, matching: find.byType(RichText)),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }

  group('at 200 %, going to a row', () {
    /// Names of one to five lines, in stretches, so that no mean height holds
    /// for the whole tree.
    String pointID(int i) =>
        'p$i${'_de_la_galerie_principale' * ((i ~/ 40) % 5)}';

    late String path;

    Finder rowOf(String thID) => find.byKey(
      ValueKey(
        'TH2ElementTreeRowWidget|${th2ElementTreeRowId(th2FilePath: path, elementMPID: mpLocator.mpGeneralController.getTH2FileEditControllerIfExists(path)!.th2File.mpIDByTHID(thID)!)}',
      ),
    );

    ScrollPosition position(WidgetTester tester) => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    void reveal(String thID) {
      uiController().revealRows(<String>[
        th2ElementTreeRowId(
          th2FilePath: path,
          elementMPID: mpLocator.mpGeneralController
              .getTH2FileEditControllerIfExists(path)!
              .th2File
              .mpIDByTHID(thID)!,
        ),
      ]);
    }

    /// How many frames the scroll takes to stay still. The frames after the
    /// last move, as those of the scrollbar that fades out, don't count.
    Future<int> settle(WidgetTester tester) async {
      int lastMove = 0;

      await tester.pump();
      for (
        int frames = 1;
        tester.binding.hasScheduledFrame && (frames <= 100);
        frames++
      ) {
        final double before = position(tester).pixels;

        await tester.pump(const Duration(milliseconds: 16));
        if (position(tester).pixels != before) {
          lastMove = frames;
        }
      }

      return lastMove;
    }

    Rect viewport(WidgetTester tester) =>
        tester.getRect(find.byType(CustomScrollView));

    Future<void> openBigTree(
      WidgetTester tester, {
      double scale = 2,
      double width = 480,
      int points = 800,
    }) async {
      final StringBuffer drawing = StringBuffer(
        'encoding utf-8\nscrap s1 -projection plan\n',
      );

      for (int i = 0; i < points; i++) {
        drawing.write('  point $i 0 station -id ${pointID(i)} -name $i\n');
      }
      drawing.write('endscrap\n');
      project.write('$_longDrawing.th2', drawing.toString());
      path = canonical(project, '$_longDrawing.th2');

      await pumpTree(tester, scale: scale, width: width, height: 800);
      await openTH2TreeProject(tester, project);
      await load(tester, path);
      expandAll(mpLocator.thProjectController.projectRootNode!);
      expandTH2TreeScraps(path);
      await settle(tester);
    }

    testWidgets('builds only the rows near the viewport of a tree of 5 000 '
        'rows', (WidgetTester tester) async {
      await openBigTree(tester, points: 5000);

      expect(position(tester).maxScrollExtent, greaterThan(5000 * 56));
      expect(
        find.byType(THProjectTreeRowShellWidget, skipOffstage: false),
        findsAtLeastNWidgets(5),
      );
      expect(
        find
            .byType(THProjectTreeRowShellWidget, skipOffstage: false)
            .evaluate()
            .length,
        lessThan(60),
      );
    });

    for (final (double scale, double width, int points)
        in <(double, double, int)>[
          (1.25, 300, 800),
          (2, 480, 5000),
          (2, 240, 800),
          (2, 180, 800),
        ]) {
      testWidgets('shows it at the bottom from above and at the top from '
          'below (${(scale * 100).round()} %, ${width.round()} pixels, $points '
          'rows)', (WidgetTester tester) async {
        await openBigTree(tester, scale: scale, width: width, points: points);

        // Down, near and far, with rows of one line or of several.
        for (final int i in <int>[30, 170, 403, points - 1]) {
          reveal(pointID(i));

          final int frames = await settle(tester);
          final Rect row = tester.getRect(rowOf(pointID(i)));

          expect(frames, lessThan(mpProjectTreeMaxScrollJumps), reason: '$i');
          if (row.height <= viewport(tester).height) {
            expect(row.bottom, closeTo(viewport(tester).bottom, 1));
          } else {
            expect(row.top, closeTo(viewport(tester).top, 1));
          }
        }

        // Up.
        for (final int i in <int>[points - 10, points ~/ 2, 90, 1, 0]) {
          reveal(pointID(i));

          final int frames = await settle(tester);
          final Rect row = tester.getRect(rowOf(pointID(i)));

          expect(frames, lessThan(mpProjectTreeMaxScrollJumps), reason: '$i');
          expect(row.top, closeTo(viewport(tester).top, 1), reason: '$i');
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('does not scroll when the row is shown', (
      WidgetTester tester,
    ) async {
      await openBigTree(tester, width: 600);
      reveal(pointID(400));
      await settle(tester);

      final Rect shown = tester.getRect(rowOf(pointID(399)));

      expect(viewport(tester).expandToInclude(shown), viewport(tester));

      final double before = position(tester).pixels;

      reveal(pointID(399));
      await settle(tester);

      expect(position(tester).pixels, before);
    });

    testWidgets('leaves for a newer request', (WidgetTester tester) async {
      await openBigTree(tester);

      reveal(pointID(700));
      await tester.pump();
      await tester.pump();
      expect(position(tester).pixels, greaterThan(0));
      expect(tester.binding.hasScheduledFrame, isTrue);

      reveal(pointID(2));
      await settle(tester);

      expect(
        tester.getRect(rowOf(pointID(2))).top,
        closeTo(viewport(tester).top, 1),
      );
    });

    testWidgets('still works after the panel gets another width', (
      WidgetTester tester,
    ) async {
      await openBigTree(tester);

      for (final double width in <double>[240, 480]) {
        for (final int i in <int>[790, 750, 3, 120]) {
          // The width changes far from the start of the list.
          reveal(pointID(700));
          await settle(tester);
          await pumpTree(
            tester,
            scale: 2,
            width: (width == 480) ? 240 : 480,
            height: 800,
          );
          await settle(tester);
          await pumpTree(tester, scale: 2, width: width, height: 800);
          await settle(tester);
          reveal(pointID(i));
          await settle(tester);

          final Rect row = tester.getRect(rowOf(pointID(i)));

          expect(row.top, greaterThanOrEqualTo(viewport(tester).top - 1));
          expect(row.top, lessThan(viewport(tester).bottom));
          if (row.height <= viewport(tester).height) {
            expect(row.bottom, lessThanOrEqualTo(viewport(tester).bottom + 1));
          }
        }
      }
    });

    testWidgets('100 %, 200 %, then 100 % keeps the first row shown, and the '
        'tree still goes to the right rows', (WidgetTester tester) async {
      await openBigTree(tester, scale: 1);

      position(tester).jumpTo(400 * mpProjectTreeRowHeight);
      await settle(tester);

      Key firstShown() => find
          .byWidgetPredicate(
            (Widget widget) =>
                (widget is Material) &&
                '${widget.key}'.contains('TH2ElementTreeRowWidget|'),
          )
          .evaluate()
          .firstWhere(
            (Element row) =>
                tester.getRect(find.byKey(row.widget.key!)).bottom >
                viewport(tester).top + 1,
          )
          .widget
          .key!;

      final Key first = firstShown();

      for (final double scale in <double>[2, 1]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await settle(tester);

        expect(firstShown(), first);
        expect(
          tester.getRect(find.byKey(first)).top,
          closeTo(viewport(tester).top, 1),
        );
      }

      expect(
        position(tester).maxScrollExtent,
        lessThan((800 + 40) * mpProjectTreeRowHeight),
      );

      for (final int i in <int>[500, 100]) {
        reveal(pointID(i));
        await settle(tester);

        final Rect row = tester.getRect(rowOf(pointID(i)));

        expect(row.height, mpProjectTreeRowHeight);
        expect(row.top, greaterThanOrEqualTo(viewport(tester).top - 1));
        expect(row.bottom, lessThanOrEqualTo(viewport(tester).bottom + 1));
      }
    });
  });
}
