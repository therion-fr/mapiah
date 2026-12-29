// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/mp_settings_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/controllers/types/mp_setting_type.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/pages/mp_settings_page.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_settings_store.dart';
import 'package:mapiah/src/widgets/th_text_editor_line_number_gutter_widget.dart';
import 'package:mapiah/src/widgets/th_text_editor_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'mp_underock_fake_server.dart';
import 'mp_underock_fake_timers.dart';
import 'th_test_aux.dart';

const MPSettingID _setting = MPSettingID.TextEditor_FontSize;

final String _key = _setting.name;

/// The size of the text of the editors in Underock, from the settings of the
/// account to the screen, with the defaults `main_underock.dart` sets.
void main() {
  THTestAux.ensureTestEnvironment();

  final MPLocator locator = MPLocator();

  late MPUnderockFakeServer server;
  late MPUnderockFakeTimers timers;
  late SharedPreferencesAsyncPlatform? originalStore;
  late MPSettingsController? originalSettings;

  setUp(() {
    server = MPUnderockFakeServer();
    timers = MPUnderockFakeTimers();
    originalStore = SharedPreferencesAsyncPlatform.instance;
    originalSettings = locator.setSettingsControllerForTesting(null);
    locator
      ..appLocalizations = AppLocalizationsEn()
      ..mpDoubleSettingDefaults = mpUnderockDoubleSettingDefaults;
  });

  /// The test files of a shard share one process.
  tearDown(() {
    locator
      ..mpDoubleSettingDefaults = const <MPSettingID, double>{}
      ..setSettingsControllerForTesting(originalSettings);
    SharedPreferencesAsyncPlatform.instance = originalStore;
  });

  /// Opens Mapiah in a new tab on the account.
  Future<void> open(WidgetTester tester) => tester.runAsync(() async {
    SharedPreferencesAsyncPlatform.instance =
        await MPUnderockSettingsStore.load(
          client: server.client,
          startTimer: timers.start,
        );
    locator.setSettingsControllerForTesting(null);
    await locator.mpSettingsController.initialized;
  });

  /// Lets the changes of the settings leave.
  Future<void> send(WidgetTester tester) async {
    timers.active.single.fire();
    await tester.pumpAndSettle();
  }

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view
      ..physicalSize = const Size(1200, 6000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The row of the setting in the page of the settings.
  Finder row() => find
      .ancestor(
        of: find.text(
          locator.appLocalizations.mpSettingsSettingTextEditorFontSize,
        ),
        matching: find.byWidgetPredicate(
          (Widget widget) => (widget is Row) || (widget is Column),
        ),
      )
      .first;

  Finder field() =>
      find.descendant(of: row(), matching: find.byType(TextFormField));

  String shownSize(WidgetTester tester) => tester
      .widget<EditableText>(
        find.descendant(of: field(), matching: find.byType(EditableText)),
      )
      .controller
      .text;

  Future<void> apply(WidgetTester tester) async {
    await tester.tap(find.text(locator.appLocalizations.mpButtonApply));
    await tester.pumpAndSettle();
  }

  double size() => locator.mpSettingsController.textEditorFontSize;

  testWidgets('it is 16 for an account without a size, and applying the page '
      'of the settings sends nothing', (WidgetTester tester) async {
    await open(tester);
    expect(size(), 16);

    await pump(tester, const MPSettingsPage());
    expect(shownSize(tester), '16.0');

    await apply(tester);
    expect(timers.all, isEmpty);
    expect(server.settingsChanges, isEmpty);
    expect(size(), 16);
  });

  testWidgets('the size of the account is kept, 13 included', (
    WidgetTester tester,
  ) async {
    for (final double stored in <double>[13, 18]) {
      server.settings[_key] = stored;
      await open(tester);
      expect(size(), stored);

      await pump(tester, const MPSettingsPage());
      expect(shownSize(tester), '$stored');

      await apply(tester);
      expect(timers.all, isEmpty);
      expect(server.settings, <String, Object>{_key: stored});
      await tester.pumpWidget(const SizedBox());
    }

    expect(server.settingsChanges, isEmpty);
  });

  testWidgets('a person can choose 13', (WidgetTester tester) async {
    await open(tester);
    await pump(tester, const MPSettingsPage());
    await tester.enterText(field(), '13');
    await apply(tester);
    await send(tester);
    expect(server.settingsChanges, <Object>[
      <String, Object>{_key: 13},
    ]);

    await open(tester);
    expect(size(), 13);
  });

  testWidgets('both resets of the page give 16, which is sent in place of '
      'the size of the account', (WidgetTester tester) async {
    final List<Finder Function()> resets = <Finder Function()>[
      () =>
          find.descendant(of: row(), matching: find.byIcon(Icons.restart_alt)),
      () => find.text(locator.appLocalizations.mpButtonResetAllSettings),
    ];

    for (final Finder Function() reset in resets) {
      server.settings[_key] = 18;
      server.settingsChanges.clear();
      await open(tester);
      await pump(tester, const MPSettingsPage());
      expect(shownSize(tester), '18.0');

      await tester.tap(reset());
      await tester.pumpAndSettle();
      expect(shownSize(tester), '16.0');

      await apply(tester);
      await send(tester);
      expect(server.settingsChanges, <Object>[
        <String, Object>{_key: 16},
      ]);

      await open(tester);
      expect(size(), 16);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the text and the line numbers of an editor have it', (
    WidgetTester tester,
  ) async {
    await open(tester);

    final THTextEditorController controller = THTextEditorController(
      projectController: locator.thProjectController,
    )..setContent('survey s1\nendsurvey\n');

    addTearDown(() {
      controller
        ..cancelPendingReparse()
        ..dispose();
    });
    await pump(
      tester,
      Scaffold(body: THTextEditorWidget(controller: controller)),
    );
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(
                const ValueKey<String>('THTextEditorWidget|TextField'),
              ),
              matching: find.byType(EditableText),
            ),
          )
          .style
          .fontSize,
      16,
    );
    expect(
      tester
          .widget<THTextEditorLineNumberGutterWidget>(
            find.byType(THTextEditorLineNumberGutterWidget),
          )
          .fontSize,
      16,
    );
  });
}
