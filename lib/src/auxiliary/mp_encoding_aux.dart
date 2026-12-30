// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart';
import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:mapiah/src/constants/mp_constants.dart';

/// A character that the encoding of its text lacks.
@immutable
class MPUnencodableCharacter {
  /// The whole character as the user sees it, with its combining marks.
  final String character;

  /// Its line in the text, from 1.
  final int line;

  /// Where it starts in the text, in UTF-16 code units.
  final int offset;

  const MPUnencodableCharacter({
    required this.character,
    required this.line,
    required this.offset,
  });

  /// Spaces, controls, and code points without a glyph of their own.
  static final RegExp _invisibleRegex = RegExp(
    r'^[\p{Z}\p{C}]+$',
    unicode: true,
  );

  /// Where it ends in the text.
  int get end => offset + character.length;

  /// The character, or the codes (`U+200B`) of an invisible one.
  String get label {
    if (!_invisibleRegex.hasMatch(character)) {
      return character;
    }

    return character.runes
        .map(
          (int rune) =>
              'U+${rune.toRadixString(16).toUpperCase().padLeft(4, '0')}',
        )
        .join(' ');
  }

  @override
  bool operator ==(Object other) =>
      (other is MPUnencodableCharacter) &&
      (other.character == character) &&
      (other.line == line) &&
      (other.offset == offset);

  @override
  int get hashCode => Object.hash(character, line, offset);
}

/// Encodes and decodes Therion file contents by the encoding name written in
/// the file (`encoding <name>`). Readers and writers share it, so a file is
/// always written with the same encoding it is read with.
class MPEncodingAux {
  /// Therion ISO charset names have no hyphen after "ISO" (`ISO8859-2`), but
  /// charset.dart expects one (`ISO-8859-2`).
  static final RegExp _therionISONameRegex = RegExp(
    r'^iso([^_-].*)$',
    caseSensitive: false,
  );

  /// The encoding for a Therion encoding name, or `null` when there is none.
  static Encoding? encodingByTherionName(String encodingName) {
    final String normalizedName = encodingName.toUpperCase();

    switch (normalizedName) {
      case 'UTF-8':
        return utf8;
      case 'ASCII':
        return ascii;
      case 'ISO8859-1':
      case 'ISO-8859-1':
        return latin1;
    }

    final RegExpMatch? isoMatch = _therionISONameRegex.firstMatch(
      normalizedName,
    );
    final String charsetName = (isoMatch == null)
        ? normalizedName
        : 'ISO-${isoMatch.group(1)}';

    return Charset.getByName(charsetName);
  }

  /// First code point of the private-use range that stands for the invalid
  /// bytes kept by [decode] with `escapeInvalidBytes`: byte `b` (0x80–0xFF)
  /// becomes U+F700 + `b`, i.e. U+F780–U+F7FF. Private-use characters, unlike
  /// the lone surrogates of Python's "surrogateescape", are well-formed
  /// UTF-16, which Flutter's text rendering requires.
  static const int _escapedByteBase = 0xF700;

  static const int _firstEscapedByteCodeUnit = _escapedByteBase + 0x80;

  static const int _lastEscapedByteCodeUnit = _escapedByteBase + 0xFF;

  /// The UTF-8 byte order mark, U+FEFF.
  static const List<int> _byteOrderMark = <int>[0xEF, 0xBB, 0xBF];

  /// An `encoding` line that is the first command of a text, after blank lines
  /// and comments: what precedes the name of the encoding, then the name.
  static final RegExp _firstEncodingLineRegex = RegExp(
    r'^((?:[ \t\r]*(?:#[^\n]*)?\n)*[ \t]*encoding[ \t]+)'
    r'("[^"\n]*"|[^\s"#\\]+)',
    caseSensitive: false,
  );

  /// Decodes [bytes] with [encodingName], or as UTF-8 when the name is
  /// unknown.
  ///
  /// UTF-8 text never starts with the byte order mark of its file: Therion
  /// takes the mark for a part of the first word, so it refuses the file. The
  /// next save writes the file without it.
  ///
  /// The mark says that the file is UTF-8, whatever its `encoding` line names.
  /// When all of its bytes are valid, the text names UTF-8 on this line, which
  /// would be wrong in the saved file.
  ///
  /// With [escapeInvalidBytes], bytes that are not valid UTF-8 don't throw a
  /// [FormatException]: each one becomes its own private-use character
  /// (U+F780–U+F7FF), which [encode] turns back into the same byte, so text
  /// that is not edited is written back byte for byte. Only UTF-8 is
  /// affected; other encodings decode as without it.
  static String decode(
    List<int> bytes,
    String encodingName, {
    bool escapeInvalidBytes = false,
  }) {
    final Encoding encoding = encodingByTherionName(encodingName) ?? utf8;

    final String text = (escapeInvalidBytes && (encoding == utf8))
        ? _decodeUTF8EscapingInvalidBytes(bytes)
        : encoding.decode(bytes);

    if ((encoding == utf8) &&
        _startsWithByteOrderMark(bytes) &&
        !_hasEscapedByte(text)) {
      return _withUTF8EncodingLine(text);
    }

    return text;
  }

  /// [text] with UTF-8 as the encoding its first command names, if this
  /// command is `encoding`. Nothing else of the line changes.
  static String _withUTF8EncodingLine(String text) {
    return text.replaceFirstMapped(_firstEncodingLineRegex, (Match match) {
      final String name = match[2]!;
      final bool isUTF8 =
          name.replaceAll('"', '').toUpperCase() == mpDefaultEncoding;

      return '${match[1]}${isUTF8 ? name : mpDefaultEncoding}';
    });
  }

  /// Encodes [text] with [encodingName], or as UTF-8 when the name is
  /// unknown. The private-use characters [decode] uses for invalid bytes
  /// (U+F780–U+F7FF) are written as the bytes they stand for.
  static Uint8List encode(String text, String encodingName) {
    final Encoding encoding = encodingByTherionName(encodingName) ?? utf8;

    if (!_hasEscapedByte(text)) {
      return Uint8List.fromList(encoding.encode(text));
    }

    final BytesBuilder builder = BytesBuilder(copy: false);
    final int length = text.length;
    int segmentStart = 0;

    for (int i = 0; i < length; i++) {
      final int codeUnit = text.codeUnitAt(i);

      if (!_isEscapedByte(codeUnit)) {
        continue;
      }

      if (i > segmentStart) {
        builder.add(encoding.encode(text.substring(segmentStart, i)));
      }
      builder.addByte(codeUnit - _escapedByteBase);
      segmentStart = i + 1;
    }

    if (segmentStart < length) {
      builder.add(encoding.encode(text.substring(segmentStart)));
    }

    return builder.takeBytes();
  }

  /// The first character of [text] that [encode] can't write with
  /// [encodingName], or `null` when it can write them all.
  static MPUnencodableCharacter? firstUnencodable(
    String text,
    String encodingName,
  ) {
    final List<String> lines = text.split('\n');
    final int lineCount = lines.length;
    int lineStart = 0;

    for (int i = 0; i < lineCount; i++) {
      final String line = lines[i];

      if (!_canEncode(line, encodingName)) {
        int offset = lineStart;

        for (final String character in line.characters) {
          if (!_canEncode(character, encodingName)) {
            return MPUnencodableCharacter(
              character: character,
              line: i + 1,
              offset: offset,
            );
          }
          offset += character.length;
        }
      }
      lineStart += line.length + 1;
    }

    return null;
  }

  /// The encoders have no other way to say that they lack a character, and
  /// each throws an error of its own.
  static bool _canEncode(String text, String encodingName) {
    try {
      encode(text, encodingName);

      return true;
    } catch (_) {
      return false;
    }
  }

  static bool _isEscapedByte(int codeUnit) {
    return (codeUnit >= _firstEscapedByteCodeUnit) &&
        (codeUnit <= _lastEscapedByteCodeUnit);
  }

  static bool _hasEscapedByte(String text) {
    final int length = text.length;

    for (int i = 0; i < length; i++) {
      if (_isEscapedByte(text.codeUnitAt(i))) {
        return true;
      }
    }

    return false;
  }

  static bool _isContinuationByte(List<int> bytes, int index, int end) {
    return (index < end) && ((bytes[index] & 0xC0) == 0x80);
  }

  static bool _startsWithByteOrderMark(List<int> bytes) {
    final int markLength = _byteOrderMark.length;

    return (bytes.length >= markLength) &&
        listEquals(bytes.sublist(0, markLength), _byteOrderMark);
  }

  /// Decodes UTF-8, turning each byte that doesn't start a valid sequence
  /// into U+F700 + byte. Rejects what [utf8] rejects: overlong forms,
  /// surrogates and code points above U+10FFFF. Skips the byte order mark at
  /// the start, as [utf8] does.
  static String _decodeUTF8EscapingInvalidBytes(List<int> bytes) {
    final StringBuffer buffer = StringBuffer();
    final int end = bytes.length;
    int i = _startsWithByteOrderMark(bytes) ? _byteOrderMark.length : 0;

    while (i < end) {
      final int b0 = bytes[i];

      if (b0 < 0x80) {
        buffer.writeCharCode(b0);
        i++;
        continue;
      }

      int sequenceLength = 0;
      int minSecond = 0x80;
      int maxSecond = 0xBF;

      if ((b0 >= 0xC2) && (b0 <= 0xDF)) {
        sequenceLength = 2;
      } else if ((b0 >= 0xE0) && (b0 <= 0xEF)) {
        sequenceLength = 3;
        if (b0 == 0xE0) {
          minSecond = 0xA0;
        } else if (b0 == 0xED) {
          maxSecond = 0x9F;
        }
      } else if ((b0 >= 0xF0) && (b0 <= 0xF4)) {
        sequenceLength = 4;
        if (b0 == 0xF0) {
          minSecond = 0x90;
        } else if (b0 == 0xF4) {
          maxSecond = 0x8F;
        }
      }

      bool isValid =
          (sequenceLength > 0) &&
          ((i + 1) < end) &&
          (bytes[i + 1] >= minSecond) &&
          (bytes[i + 1] <= maxSecond);

      for (int k = 2; isValid && (k < sequenceLength); k++) {
        isValid = _isContinuationByte(bytes, i + k, end);
      }

      if (!isValid) {
        buffer.writeCharCode(_escapedByteBase + b0);
        i++;
        continue;
      }

      int codePoint = b0 & (0xFF >> (sequenceLength + 1));
      for (int k = 1; k < sequenceLength; k++) {
        codePoint = (codePoint << 6) | (bytes[i + k] & 0x3F);
      }
      buffer.writeCharCode(codePoint);
      i += sequenceLength;
    }

    return buffer.toString();
  }
}
