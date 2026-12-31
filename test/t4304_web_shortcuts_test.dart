// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_help_shortcuts.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/auxiliary/mp_shortcut.dart';
import 'package:mapiah/src/auxiliary/mp_shortcut_aux.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_en.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_fr.dart';
import 'package:mapiah/src/generated/i18n/app_localizations_pt.dart';

void main() {
  final MPLocator mpLocator = MPLocator();

  setUp(() => mpLocator.appLocalizations = AppLocalizationsEn());

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    mpLocator.appLocalizations = AppLocalizationsEn();
  });

  /// The languages of the help pages.
  final Map<String, AppLocalizations> localizations =
      <String, AppLocalizations>{
        'en': AppLocalizationsEn(),
        'fr': AppLocalizationsFr(),
        'pt': AppLocalizationsPt(),
      };

  /// The commands whose keys a browser keeps, on the web and elsewhere.
  const List<MPShortcut> keptByBrowsers = <MPShortcut>[
    MPShortcut.closeTab,
    MPShortcut.newProject,
    MPShortcut.nextTab,
    MPShortcut.openProjectAndRunTherion,
    MPShortcut.previousTab,
    MPShortcut.quit,
    MPShortcut.renameFile,
    MPShortcut.renameScrap,
  ];
  const List<TargetPlatform> platforms = <TargetPlatform>[
    TargetPlatform.linux,
    TargetPlatform.macOS,
    TargetPlatform.windows,
  ];

  test('F6, the full screen, the zoom of the page and the keys that a browser '
      'keeps are left to the page', () {
    final Map<MPShortcut, List<String>> expected = <MPShortcut, List<String>>{
      for (final MPShortcut shortcut in keptByBrowsers) shortcut: <String>[],
      MPShortcut.nextPane: <String>[],
      MPShortcut.previousPane: <String>[],
      MPShortcut.toggleFullScreen: <String>[],
      MPShortcut.zoomIn: <String>['=', '+'],
      MPShortcut.zoomOneToOne: <String>['1'],
      MPShortcut.zoomOut: <String>['-', '_'],
    };

    for (final TargetPlatform platform in platforms) {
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

  test('no command has a key that a browser keeps', () {
    for (final TargetPlatform platform in platforms) {
      debugDefaultTargetPlatformOverride = platform;

      final Set<String> kept = <String>{
        for (final MPShortcut shortcut in keptByBrowsers)
          for (final MPShortcutKeys keys in shortcut.keysFor(isWeb: false))
            keys.label,
      };

      for (final MPShortcut shortcut in MPShortcut.values) {
        for (final MPShortcutKeys keys in shortcut.keysFor(isWeb: true)) {
          expect(
            kept,
            isNot(contains(keys.label)),
            reason: '${shortcut.name} on ${platform.name}',
          );
        }
      }
    }
  });

  test('a command without keys shows none', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;

    expect(MPShortcut.openMainMenu.keys, isEmpty);
    expect(MPShortcut.openMainMenu.label, '');
    expect(MPShortcut.openMainMenu.tooltip('Menu'), 'Menu');
  });

  group('the help on the web', () {
    const String note = '<!-- keys-note -->\n\n_Note_\n\n<!-- /keys-note -->\n';

    test('has the marks of the web before those of the system', () {
      const Map<String, (String, String)> expected = <String, (String, String)>{
        'Ctrl+W<!-- web: — --> |': ('—', 'Ctrl+W'),
        'Ctrl+W<!-- windows: Ctrl+F4 --><!-- web: — --> |': ('—', 'Ctrl+F4'),
        'Ctrl+S<!-- windows: Ctrl+D --> |': ('Ctrl+D', 'Ctrl+D'),
        'a tab<!-- not-web -->, or Ctrl+N<!-- /not-web --> |': (
          'a tab',
          'a tab, or Ctrl+N',
        ),
        '<!-- not-web -->\n\nCtrl+N<!-- macos: N -->\n\n'
            '<!-- /not-web -->\nEsc |': (
          'Esc',
          'Ctrl+N\n\n\nEsc',
        ),
      };

      for (final MapEntry<String, (String, String)> entry in expected.entries) {
        String shown({required bool isWeb}) => mpHelpForSystem(
          '$note${entry.key}',
          MPHelpSystem.windows,
          isWeb: isWeb,
        ).replaceAll(RegExp('<!--.*?-->|[|]'), '').trim();

        expect(shown(isWeb: true), entry.value.$1, reason: entry.key);
        expect(shown(isWeb: false), entry.value.$2, reason: entry.key);
      }
    });

    test('shows no key that a browser keeps, in every language', () {
      const Map<TargetPlatform, MPHelpSystem> systems =
          <TargetPlatform, MPHelpSystem>{
            TargetPlatform.linux: MPHelpSystem.linux,
            TargetPlatform.macOS: MPHelpSystem.macos,
            TargetPlatform.windows: MPHelpSystem.windows,
          };

      for (final String locale in localizations.keys) {
        final Set<String> found = <String>{};

        mpLocator.appLocalizations = localizations[locale]!;

        for (final TargetPlatform platform in platforms) {
          debugDefaultTargetPlatformOverride = platform;

          final Iterable<String> kept = keptByBrowsers.expand(
            (MPShortcut shortcut) => shortcut
                .keysFor(isWeb: false)
                .map((MPShortcutKeys keys) => keys.label),
          );

          for (final File page
              in Directory('assets/help/$locale')
                  .listSync()
                  .whereType<File>()
                  .where((File file) => file.path.endsWith('.md'))) {
            final String text = page.readAsStringSync();
            final String web = mpHelpForSystem(
              text,
              systems[platform]!,
              isWeb: true,
            );
            final String desktop = mpHelpForSystem(text, systems[platform]!);

            for (final String keys in kept) {
              final RegExp shown = RegExp(
                '(?<![\\w+⌃⌥⇧⌘])${RegExp.escape(keys)}(?!\\w)',
              );

              expect(
                shown.allMatches(web).map((Match match) => match.start),
                isEmpty,
                reason: '$keys in ${page.path} on ${platform.name}',
              );

              if (shown.hasMatch(desktop)) {
                found.add('${platform.name} $keys');
              }
            }
          }

          /// The pages outside the web still have all of them.
          expect(
            found.where((String keys) => keys.startsWith(platform.name)),
            hasLength(kept.length),
          );
        }
      }
    });
  });

  group('the help has the keys of macOS in words', () {
    const String note = '<!-- keys-note -->\n\n_Note_\n\n<!-- /keys-note -->\n';

    String shown(String markdown) => mpHelpForSystem(
      markdown,
      MPHelpSystem.macos,
      isWeb: true,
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

    test('on every page', () {
      for (final String locale in localizations.keys) {
        mpLocator.appLocalizations = localizations[locale]!;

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
