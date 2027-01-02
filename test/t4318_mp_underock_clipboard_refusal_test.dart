// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_dialog_aux.dart';
import 'package:mapiah/src/auxiliary/mp_error_dialog.dart';
import 'package:mapiah/src/auxiliary/mp_file_location_aux.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/underock/mp_underock_clipboard_refusal.dart';
import 'package:material_ui/material_ui.dart';

import 'th_test_aux.dart';

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  final MPLocator locator = MPLocator();

  setUp(() {
    locator.appLocalizations = AppLocalizationsEn();
    locator.mpGeneralController.reset();
    locator.mpErrorReporter = MPUnderockClipboardRefusal.report;
  });

  tearDown(() => locator.mpErrorReporter = null);

  Future<void> fail(WidgetTester tester, Object error) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        navigatorKey: locator.mpGeneralController.activeWindow.navigatorKey,
        home: const Scaffold(),
      ),
    );
    MPDialogAux.showUnhandledErrorDialog(error, null).ignore();
    await tester.pumpAndSettle();
  }

  const Map<String, String> advices = <String, String>{
    'copy_fail': 'Ctrl+C',
    'paste_fail': 'Ctrl+V',
  };

  advices.forEach((String code, String advice) {
    testWidgets('$code gives the keys to press', (WidgetTester tester) async {
      await fail(tester, PlatformException(code: code));
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.textContaining(advice), findsOne);
      await tester.tap(find.text('Fermer'));
      await tester.pumpAndSettle();
    });
  });

  testWidgets('a path that is not copied is shown', (
    WidgetTester tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall call) async => (call.method == 'Clipboard.setData')
          ? throw PlatformException(code: 'copy_fail')
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        navigatorKey: locator.mpGeneralController.activeWindow.navigatorKey,
        home: Scaffold(
          body: Column(
            children: MPFileLocationAux.menuItems(
              rowId: 'row',
              path: '/cave/a.th',
              appLocalizations: locator.appLocalizations,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Copy path'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ce chemin :\n/cave/a.th\n'), findsOne);
    expect(find.textContaining('Ctrl+C'), findsNothing);
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();
  });

  testWidgets('another error is shown as before', (WidgetTester tester) async {
    await fail(tester, StateError('no'));
    expect(find.byType(MPErrorDialog), findsOne);
    expect(find.byType(SnackBar), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });
}
