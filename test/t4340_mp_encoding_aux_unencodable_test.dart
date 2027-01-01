// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_encoding_aux.dart';

/// [MPEncodingAux.firstUnencodable]: the character that keeps a text from
/// being written in its encoding.
void main() {
  void expectFound(
    String text,
    String encodingName, {
    required String character,
    required int line,
    String? label,
  }) {
    final MPUnencodableCharacter? found = MPEncodingAux.firstUnencodable(
      text,
      encodingName,
    );

    expect(() => MPEncodingAux.encode(text, encodingName), throwsA(anything));
    expect(
      found,
      MPUnencodableCharacter(
        character: character,
        line: line,
        offset: text.indexOf(character),
      ),
    );
    expect(text.substring(found!.offset, found.end), character);
    expect(found.label, label ?? character);
  }

  test('the euro sign in ISO8859-1', () {
    expectFound(
      'encoding ISO8859-1\n# été\n# 3 € et 4 €\n',
      'ISO8859-1',
      character: '€',
      line: 3,
    );
  });

  test('an accented letter in ASCII', () {
    expectFound('# ete\n# été\n', 'ASCII', character: 'é', line: 2);
  });

  test('a letter of another alphabet in ISO8859-2', () {
    expectFound('# łódź\n# Ω\n', 'ISO8859-2', character: 'Ω', line: 2);
  });

  test('a letter with a combining mark is shown whole', () {
    expectFound('# e\u0301te\n', 'ISO8859-1', character: 'e\u0301', line: 1);
  });

  test('an emoji is shown whole', () {
    const String family = '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}';

    expectFound('# a\n# $family b\n', 'ISO8859-1', character: family, line: 2);
  });

  test('CRLF line endings', () {
    expectFound('# a\r\n# b\r\n# €\r\n', 'ISO8859-1', character: '€', line: 3);
  });

  test('an invisible character is named by its code', () {
    expectFound(
      '# a\u200Bb\n',
      'ISO8859-1',
      character: '\u200B',
      line: 1,
      label: 'U+200B',
    );
    expectFound(
      '# a\u00A0b\n',
      'ASCII',
      character: '\u00A0',
      line: 1,
      label: 'U+00A0',
    );
  });

  test('the bytes kept from a malformed file can be written', () {
    const String kept = '# \uF780\uF7E9\uF7FF\n';

    for (final String encodingName in <String>['UTF-8', 'ASCII']) {
      expect(MPEncodingAux.firstUnencodable(kept, encodingName), isNull);
    }
    expectFound('$kept# \uF7E9 €\n', 'ISO8859-1', character: '€', line: 2);
  });

  test('a text its encoding can write', () {
    expect(MPEncodingAux.firstUnencodable('', 'ASCII'), isNull);
    expect(MPEncodingAux.firstUnencodable('# été\n', 'ISO8859-1'), isNull);
    expect(MPEncodingAux.firstUnencodable('# € 🦇\n', 'UTF-8'), isNull);
    expect(MPEncodingAux.firstUnencodable('# € 🦇\n', 'unknown'), isNull);
  });
}
