// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mapiah/src/auxiliary/mp_file_location_aux.dart';
import 'package:mapiah/main.dart';
import 'package:mapiah/src/auxiliary/mp_version_check_aux.dart';
import 'package:mapiah/src/auxiliary/mp_local_therion_backend.dart';
import 'package:mapiah/src/auxiliary/mp_system_open_files_aux.dart';
import 'package:mapiah/src/auxiliary/mp_therion_backend.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/mp_autosave_controller.dart';
import 'package:mapiah/src/controllers/mp_settings_controller.dart';
import 'package:mapiah/src/controllers/mp_telemetry_controller.dart';
import 'package:mapiah/src/controllers/types/mp_setting_type.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/pages/mp_settings_page.dart';
import 'package:mapiah/src/pages/th2_file_tabs_page.dart';
import 'package:mapiah/src/widgets/mp_telemetry_consent_dialog.dart';
import 'package:material_ui/material_ui.dart';

import 'th_test_aux.dart';

/// The local backend, but for a Mapiah without an executable to choose.
class _NoExecutableTherionBackend extends MPLocalTherionBackend {
  const _NoExecutableTherionBackend();

  @override
  bool get usesLocalExecutable => false;
}

/// What Mapiah leaves out where the platform doesn't have it, as on the web:
/// the auto save backups, the telemetry and the settings of both and of the
/// Therion executable.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final bool Function() originalAutosaveIsSupported =
      MPAutosaveController.isSupported;
  final bool Function() originalTelemetryIsSupported =
      MPTelemetryControllerBase.isSupported;
  final MPTherionBackend originalBackend = mpLocator.mpTherionBackend;

  void leaveOutEverything() {
    MPAutosaveController.isSupported = () => false;
    MPTelemetryControllerBase.isSupported = () => false;
    mpLocator.mpTherionBackend = const _NoExecutableTherionBackend();
  }

  setUpAll(() async {
    await mpLocator.mpSettingsController.initialized;
  });

  setUp(() {
    mpLocator.appLocalizations = AppLocalizationsEn();
    mpLocator.mpSettingsController.reset();
    mpLocator.mpTelemetryController
      ..consentState = null
      ..isEnabledInThisBuild = true;
  });

  tearDown(() {
    mpLocator.mpTelemetryController.isEnabledInThisBuild = false;
    MPAutosaveController.isSupported = originalAutosaveIsSupported;
    MPTelemetryControllerBase.isSupported = originalTelemetryIsSupported;
    mpLocator.mpTherionBackend = originalBackend;
    mpLocator.mpTelemetryController.consentState = null;
    mpLocator.mpSettingsController.reset();
  });

  test('a desktop Mapiah has everything', () {
    expect(MPAutosaveController.isSupported(), isTrue);
    expect(MPTelemetryControllerBase.isSupported(), isTrue);
    expect(mpLocator.mpTherionBackend.usesLocalExecutable, isTrue);
  });

  test('without support, auto save never asks for its folder', () async {
    leaveOutEverything();

    int folderRequestCount = 0;
    final MPAutosaveController autosave = MPAutosaveController(
      settingsController: mpLocator.mpSettingsController,
      generalController: mpLocator.mpGeneralController,
      projectController: mpLocator.thProjectController,
      autosaveDirectory: () async {
        folderRequestCount++;

        return Directory.systemTemp;
      },
    );

    await autosave.start();

    expect(autosave.session, isNull);
    expect(autosave.timerInterval, isNull);
    expect(await autosave.findRecoverable(), isEmpty);

    await autosave.backupNow();
    await autosave.endSession();

    expect(folderRequestCount, 0);
    expect(autosave.writeCount, 0);
  });

  test('without a file manager, only the path can be copied', () {
    final bool Function() original = MPFileLocationAux.canOpenFolders;

    addTearDown(() => MPFileLocationAux.canOpenFolders = original);

    final String path = Directory.systemTemp.path;

    List<int> entryCounts() => <int>[
      MPFileLocationAux.menuItems(
        rowId: 'row',
        path: path,
        appLocalizations: mpLocator.appLocalizations,
      ).length,
      MPFileLocationAux.folderMenuItems(
        rowId: 'row',
        path: path,
        appLocalizations: mpLocator.appLocalizations,
      ).length,
    ];

    expect(entryCounts(), <int>[2, 2]);
    MPFileLocationAux.canOpenFolders = () => false;
    expect(entryCounts(), <int>[1, 1]);
  });

  test('a drawing without a file has no path to copy', () {
    expect(
      MPFileLocationAux.menuItems(
        rowId: 'row',
        path: '${mpNewFilePrefix}_1',
        appLocalizations: mpLocator.appLocalizations,
      ),
      isEmpty,
    );
  });

  group('telemetry', () {
    /// Runs [body] and returns the requests it sent.
    Future<List<Uri>> requestsOf(Future<void> Function() body) async {
      final List<Uri> requests = <Uri>[];

      await http.runWithClient(
        () async {
          await body();
          await Future<void>.delayed(Duration.zero);
        },
        () => MockClient((http.Request request) async {
          requests.add(request.url);

          return http.Response('', HttpStatus.ok);
        }),
      );

      return requests;
    }

    test('an answer is sent where it is supported', () async {
      final List<Uri> requests = await requestsOf(
        () => mpLocator.mpTelemetryController.setConsent(false),
      );

      expect(requests, hasLength(1));
      expect(mpLocator.mpTelemetryController.consentState, isFalse);
    });

    test('without support, no answer is kept or sent', () async {
      leaveOutEverything();

      final MPTelemetryController telemetry = mpLocator.mpTelemetryController;
      final List<Uri> requests = await requestsOf(() async {
        await telemetry.setConsent(false);
        await telemetry.setConsent(true);
      });

      expect(requests, isEmpty);
      expect(telemetry.consentState, isNull);
      expect(
        mpLocator.mpSettingsController.isBoolSet(
          MPSettingID.Main_TelemetryConsent,
        ),
        isFalse,
      );
    });

    test('without support, an earlier consent is not used', () async {
      leaveOutEverything();
      mpLocator.mpSettingsController.setBool(
        MPSettingID.Main_TelemetryConsent,
        true,
      );

      final List<Uri> requests = await requestsOf(
        mpLocator.mpTelemetryController.initialize,
      );

      expect(requests, isEmpty);
      expect(mpLocator.mpTelemetryController.consentState, isNull);
    });
  });

  group('UI', () {
    Future<void> pumpPage(WidgetTester tester, Widget page) async {
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: page,
        ),
      );
    }

    /// Opens the main page, without its check for new versions, as one was
    /// just made, and without asking the system for files to open, which a
    /// test's fake clock never sees answered.
    Future<void> pumpMainPage(WidgetTester tester) async {
      final bool Function() originalOpenFilesIsSupported =
          MPSystemOpenFilesAux.isSupported;

      MPSystemOpenFilesAux.isSupported = () => false;
      addTearDown(() {
        MPSystemOpenFilesAux.isSupported = originalOpenFilesIsSupported;
      });

      await tester.runAsync(
        () => claimUpdateCheck(
          prefs: mpLocator.mpSettingsController.prefs,
          now: DateTime.now().toUtc(),
          ignorePause: true,
        ),
      );
      await pumpPage(tester, const TH2FileTabsPage());
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('the main page asks for the telemetry consent', (
      WidgetTester tester,
    ) async {
      await pumpMainPage(tester);

      expect(find.byType(MPTelemetryConsentDialog), findsOneWidget);

      await tester.tap(
        find.text(mpLocator.appLocalizations.telemetryConsentDialogDecline),
      );
      await tester.pumpAndSettle();
    });

    testWidgets('without support, the main page asks nothing', (
      WidgetTester tester,
    ) async {
      leaveOutEverything();
      await pumpMainPage(tester);

      expect(find.byType(MPTelemetryConsentDialog), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
    });

    List<String> optionalSettingLabels() {
      final AppLocalizations appLocalizations = mpLocator.appLocalizations;

      return <String>[
        appLocalizations.mpSettingsSettingMainAutoSaveIntervalMinutes,
        appLocalizations.telemetrySettingsToggleLabel,
        appLocalizations.telemetrySettingsReviewLink,
        appLocalizations.mpSettingsSettingMainTherionExecutablePath,
        appLocalizations.mpSettingsSettingMainTherionRunParameters,
      ];
    }

    testWidgets('the settings page has every setting', (
      WidgetTester tester,
    ) async {
      await pumpPage(tester, const MPSettingsPage());

      for (final String label in optionalSettingLabels()) {
        expect(find.text(label), findsWidgets, reason: label);
      }
    });

    testWidgets('without support, the settings page hides the settings of '
        'what is left out, and Apply leaves them alone', (
      WidgetTester tester,
    ) async {
      leaveOutEverything();
      await pumpPage(tester, const MPSettingsPage());

      for (final String label in optionalSettingLabels()) {
        expect(find.text(label), findsNothing, reason: label);
      }

      expect(
        find.text(mpLocator.appLocalizations.mpSettingsSettingTherionDebugLog1),
        findsOneWidget,
      );

      await tester.tap(find.text(mpLocator.appLocalizations.mpButtonApply));
      await tester.pump();

      final MPSettingsController settings = mpLocator.mpSettingsController;

      expect(settings.isBoolSet(MPSettingID.Main_TelemetryConsent), isFalse);
      expect(
        settings.getIntIfSet(MPSettingID.Main_AutoSaveIntervalMinutes),
        isNull,
      );
      expect(
        settings.getStringIfSet(MPSettingID.Therion_ExecutablePath),
        isNull,
      );
      expect(
        settings.getStringIfSet(MPSettingID.Therion_RunParameters),
        isNull,
      );

      /// A shown setting is saved.
      expect(settings.getStringIfSet(MPSettingID.Main_LocaleID), isNotNull);
    });
  });
}
