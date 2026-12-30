// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_dialog_aux.dart';
import 'package:mapiah/src/auxiliary/mp_error_dialog.dart';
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

  testWidgets('another error is shown as before', (WidgetTester tester) async {
    await fail(tester, StateError('no'));
    expect(find.byType(MPErrorDialog), findsOne);
    expect(find.byType(SnackBar), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });
}
