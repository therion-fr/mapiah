// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/widgets/mp_file_tab_widget.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    MPLocator().appLocalizations = AppLocalizationsEn();
  });

  Future<void> pumpTab(
    WidgetTester tester,
    String filename, {
    bool isActive = false,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: MPFileTabWidget(
            filename: filename,
            isActive: isActive,
            onClose: () {},
          ),
        ),
      ),
    ),
  );

  final Map<String, IconData> iconsByFilename = <String, IconData>{
    '/caves/cave.th2': Icons.draw_outlined,
    '/caves/cave.TH2': Icons.draw_outlined,
    '${mpNewFilePrefix}1': Icons.draw_outlined,
    '/caves/cave.th': Icons.description_outlined,
    '/caves/thconfig': Icons.settings_suggest_outlined,
    '/caves/cave.thconfig': Icons.settings_suggest_outlined,
  };

  for (final MapEntry<String, IconData> entry in iconsByFilename.entries) {
    testWidgets('the tab of ${entry.key} shows the icon of its kind of file', (
      WidgetTester tester,
    ) async {
      for (final bool isActive in <bool>[false, true]) {
        await pumpTab(tester, entry.key, isActive: isActive);

        expect(find.byIcon(entry.value), findsOneWidget);
        expect(find.byTooltip(entry.key), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }

  for (final double scale in <double>[1, 2]) {
    testWidgets('the icons, buttons and name of a tab follow the text at '
        '${(scale * 100).round()} %', (WidgetTester tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpTab(tester, '/caves/${'long_name_' * 10}.th2');

      expect(
        tester.getSize(find.byIcon(Icons.draw_outlined)),
        Size.square(mpTabFileKindIconSize * scale),
      );
      expect(
        tester.getSize(find.byIcon(Icons.close)),
        Size.square(mpTabCloseIconSize * scale),
      );
      expect(
        tester.getSize(find.byType(Text)).width,
        closeTo(mpTabLabelMaxWidth * scale, 1),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an enlarged name leaves room for the button that closes the tab '
      'in a narrow window', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpTab(tester, '/caves/${'long_name_' * 10}.th2');

    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.byIcon(Icons.close)).right, lessThan(320));
    expect(tester.getSize(find.byType(Text)).width, greaterThan(100));
  });
}
