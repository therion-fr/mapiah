// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_help_shortcuts.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/auxiliary/mp_shortcut.dart';
import 'package:mapiah/src/auxiliary/mp_shortcut_aux.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_pt.dart';

void main() {
  final MPLocator mpLocator = MPLocator();

  setUp(() => mpLocator.appLocalizations = AppLocalizationsEn());

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    mpLocator.appLocalizations = AppLocalizationsEn();
  });

  test('F6, the full screen and the zoom of the page are left to the page', () {
    const Map<MPShortcut, List<String>> expected = <MPShortcut, List<String>>{
      MPShortcut.nextPane: <String>[],
      MPShortcut.previousPane: <String>[],
      MPShortcut.toggleFullScreen: <String>[],
      MPShortcut.zoomIn: <String>['=', '+'],
      MPShortcut.zoomOneToOne: <String>['1'],
      MPShortcut.zoomOut: <String>['-', '_'],
    };

    for (final TargetPlatform platform in <TargetPlatform>[
      TargetPlatform.linux,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    ]) {
      debugDefaultTargetPlatformOverride = platform;

      for (final MPShortcut shortcut in MPShortcut.values) {
        expect(
          shortcut
              .keysFor(isWeb: true)
              .map((MPShortcutKeys keys) => keys.label),
          expected[shortcut] ??
              shortcut
                  .keysFor(isWeb: false)
                  .map((MPShortcutKeys keys) => keys.label),
          reason: '${shortcut.name} on ${platform.name}',
        );
      }
    }
  });

  group('the help has the keys of macOS in words', () {
    const String note = '<!-- keys-note -->\n\n_Note_\n\n<!-- /keys-note -->\n';

    String shown(String markdown) => mpHelpForSystem(
      markdown,
      MPHelpSystem.macos,
      macOSWords: MPShortcutAux.wordsOfSymbols(),
    );

    test('for each kind of keys', () {
      const Map<String, String> expected = <String, String>{
        '_Ctrl+Shift+Z_ redoes': '_Command+Shift+Z_ redoes',
        'Ctrl+Alt+Shift+L': 'Alt+Command+Shift+L',
        'Ctrl+] and Ctrl+[': 'Command+] and Command+[',
        'Ctrl++ or Ctrl+-': 'Command++ or Command+-',
        'Ctrl+click': 'Command+click',
        'Hold **Ctrl**, to': 'Hold **Command**, to',
        'F1<!-- macos: F1 or ⌘? -->': 'F1 or Command+?',
        '**Shift+F10<!-- macos: ⌃Return -->**': '**Ctrl+Return**',
        'F11<!-- macos: ⌃⌘F -->': 'Ctrl+Command+F',
      };

      for (final MapEntry<String, String> entry in expected.entries) {
        expect(shown('$note\n${entry.key}'), entry.value);
      }
    });

    test('on every English and Portuguese page', () {
      for (final String locale in <String>['en', 'pt']) {
        mpLocator.appLocalizations = (locale == 'en')
            ? AppLocalizationsEn()
            : AppLocalizationsPt();

        for (final File page
            in Directory('assets/help/$locale')
                .listSync()
                .whereType<File>()
                .where((File file) => file.path.endsWith('.md'))) {
          expect(
            shown(page.readAsStringSync()),
            isNot(matches(RegExp('[⌘⌥⇧⌃]'))),
            reason: page.path,
          );
        }
      }
    });
  });
}
