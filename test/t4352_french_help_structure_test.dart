// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/widgets/mp_help_dialog_widget.dart';
import 'package:path/path.dart' as p;

/// The marks of a heading, whose number is its level.
final RegExp _headingRegExp = RegExp(r'^(#{1,6})\s', multiLine: true);

/// A Markdown link to a heading of the same page.
final RegExp _localLinkRegExp = RegExp(r'\]\(#([^)]+)\)');

List<int> _headingLevels(String markdown) => _headingRegExp
    .allMatches(markdown)
    .map((RegExpMatch match) => match.group(1)!.length)
    .toList();

/// The position, among the headings of the page, of the one each link goes to:
/// null for a link that reaches none.
List<int?> _linkTargets(String markdown) {
  final Map<String, int> headings = mpBuildHelpHeadingAnchorToIndexMap(
    markdown,
  );

  return _localLinkRegExp
      .allMatches(markdown)
      .map(
        (RegExpMatch match) => headings[mpSlugifyHelpHeading(match.group(1)!)],
      )
      .toList();
}

void main() {
  final Iterable<String> pages = Directory(p.join('assets', 'help', 'en'))
      .listSync()
      .whereType<File>()
      .map((File page) => p.basename(page.path));

  String readPage(String locale, String page) =>
      File(p.join('assets', 'help', locale, page)).readAsStringSync();

  for (final String page in pages) {
    test('$page has the same headings in French as in English', () {
      expect(
        _headingLevels(readPage('fr', page)),
        _headingLevels(readPage('en', page)),
      );
    });

    test('the links inside $page go to the same headings in French', () {
      final List<int?> targets = _linkTargets(readPage('fr', page));

      expect(targets, isNot(contains(null)));
      expect(targets, _linkTargets(readPage('en', page)));
    });
  }
}
