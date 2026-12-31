// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda

// Without Flutter imports: scripts/generate_user_guides.dart uses it too.

/// Shows the keyboard shortcuts of a help page as the system in use has them.
///
/// The pages are written with the keys of Linux and Windows (`Ctrl+Shift+Z`).
/// On macOS they are converted (`⇧⌘Z`) when displayed. The Markdown files stay
/// readable as they are, on GitHub and in the PDF guides, as all the marks are
/// HTML comments:
///
/// * `<!-- keys-note -->` and `<!-- /keys-note -->` enclose the note for those
///   who read the file itself, about the keys of macOS. It is taken out when
///   displayed. Only pages with this note are converted: the others explain
///   the keys of macOS by themselves.
/// * `Ctrl+Space<!-- macos: ⌥Esc -->` gives the keys of a system, `linux`,
///   `macos` or `windows`, when they aren't the ones written, or on macOS the
///   same ones with Command. Several can follow each other.
/// * `Ctrl+W<!-- web: — -->` gives the keys in a browser, on every system:
///   there, it wins over the marks of the systems, in any order.
/// * `<!-- not-web -->` and `<!-- /not-web -->` enclose what isn't shown in a
///   browser, such as a sentence about keys that it keeps for itself.
enum MPHelpSystem { linux, macos, windows }

final RegExp _keysNote = RegExp(
  r'<!--\s*keys-note\s*-->.*?<!--\s*/keys-note\s*-->\s*',
  dotAll: true,
);

final RegExp _notWeb = RegExp(
  r'<!--\s*not-web\s*-->.*?<!--\s*/not-web\s*-->',
  dotAll: true,
);

const String _webMark = 'web';

final RegExp _systemKeys = RegExp(
  r'([^\s_*(|]+)((?:<!--\s*(?:linux|macos|web|windows):.*?-->)+)',
);

final RegExp _systemKeysMark = RegExp(
  r'<!--\s*(linux|macos|web|windows):\s*(.*?)\s*-->',
);

/// A combination with Ctrl, Alt or Shift (Maj in French): its modifiers and, for
/// a key instead of a mouse gesture, the key. A gesture (`Ctrl+click`) starts
/// with a lower case word, and keeps its `+`.
final RegExp _keys = RegExp(
  r'(?<![A-Za-z0-9+])((?:Ctrl|Alt|Shift|Maj)(?:\+(?:Ctrl|Alt|Shift|Maj))*)'
  r'(?![A-Za-z0-9])'
  r'(?:\+([A-Z][a-zà-ÿ]*(?![A-Za-z0-9])|F\d+|\d(?![A-Za-z0-9])|[^\w\s]))?',
);

/// The modifiers in the order macOS shows them.
const Map<String, String> _macOSModifiers = <String, String>{
  'Alt': '⌥',
  'Shift': '⇧',
  'Maj': '⇧',
  'Ctrl': '⌘',
};

/// Keys with the symbols of macOS, and whether a key follows them.
final RegExp _symbolicKeys = RegExp(r'([⌃⌥⇧⌘]+)(?=([^\s⌃⌥⇧⌘])?)');

/// Protects the keys given by a mark from the conversion.
const String _protected = '\u0000';

/// Whether [markdown] has the note that makes its keys be converted.
bool mpHasHelpKeysNote(String markdown) => _keysNote.hasMatch(markdown);

/// The keys of [text] with [words] instead of the symbols of macOS: `⇧⌘Z`
/// becomes `Command+Shift+Z`. The modifiers are in the order of [words].
String _inWords(String text, Map<String, String> words) =>
    text.replaceAllMapped(_symbolicKeys, (Match match) {
      final String keys = <String>[
        for (final MapEntry<String, String> word in words.entries)
          if (match.group(1)!.contains(word.key)) word.value,
      ].join('+');

      return (match.group(2) == null) ? keys : '$keys+';
    });

/// [markdown] with the keys of [system], in a browser with [isWeb].
/// [macOSWords] gives the word of each
/// symbol of the keys of macOS, where these can't be shown, in the order the
/// modifiers are written.
String mpHelpForSystem(
  String markdown,
  MPHelpSystem system, {
  bool isWeb = false,
  Map<String, String>? macOSWords,
}) {
  if (!mpHasHelpKeysNote(markdown)) {
    return markdown;
  }

  String shown(String keys) =>
      (macOSWords == null) ? keys : _inWords(keys, macOSWords);

  final List<String> given = <String>[];
  final String page = markdown.replaceAll(_keysNote, '');
  final String marked = (isWeb ? page.replaceAll(_notWeb, '') : page)
      .replaceAllMapped(_systemKeys, (Match match) {
        final Map<String, String> marks = <String, String>{
          for (final Match mark in _systemKeysMark.allMatches(match.group(2)!))
            mark.group(1)!: mark.group(2)!,
        };
        final String? keys =
            (isWeb ? marks[_webMark] : null) ?? marks[system.name];

        if (keys == null) {
          return match.group(1)!;
        }
        given.add(shown(keys));

        return _protected;
      });
  final String converted = system != MPHelpSystem.macos
      ? marked
      : marked.replaceAllMapped(_keys, (Match match) {
          final List<String> modifiers = match.group(1)!.split('+');

          final String keys = <String>[
            for (final MapEntry<String, String> modifier
                in _macOSModifiers.entries)
              if (modifiers.contains(modifier.key)) modifier.value,
            match.group(2) ?? '',
          ].join();

          return shown(keys);
        });
  int index = 0;

  return converted.replaceAllMapped(_protected, (_) => given[index++]);
}

/// The tables of a page of shortcuts with only the rows whose keys are others
/// on macOS, each under its heading.
String mpMacOSShortcutTables(String markdown) {
  final List<String> original = mpHelpForSystem(
    markdown,
    MPHelpSystem.linux,
  ).split('\n');
  final List<String> converted = mpHelpForSystem(
    markdown,
    MPHelpSystem.macos,
  ).split('\n');
  final StringBuffer tables = StringBuffer();
  String heading = '';

  for (int line = 0; line < original.length; line++) {
    if (original[line].startsWith('#')) {
      heading = original[line];
    } else if (original[line].startsWith('|') &&
        (original[line] != converted[line])) {
      if (heading.isNotEmpty) {
        final int header = original.indexWhere(
          (String text) => text.startsWith('|'),
          original.lastIndexOf(heading, line),
        );

        tables.writeln('\n#$heading\n');
        tables.writeln(original[header]);
        tables.writeln(original[header + 1]);
        heading = '';
      }
      tables.writeln(converted[line]);
    }
  }

  return tables.toString();
}
