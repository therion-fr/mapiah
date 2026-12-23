// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:math' as math;

import 'package:flutter/services.dart' show TextRange;
import 'package:mapiah/src/underock/mp_underock_address.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_link.dart';

/// Lines of a file, as the shell names them (T-PMW-15): from 1, the last one
/// included, in the text written on the server.
class MPUnderockLineTarget {
  /// The path, relative to the repository.
  final String file;

  final int firstLine;

  final int lastLine;

  const MPUnderockLineTarget({
    required this.file,
    required this.firstLine,
    required this.lastLine,
  });

  /// The targets of `reveal`. Throws an [MPUnderockInvalidParams] when one of
  /// them can't be used.
  static List<MPUnderockLineTarget> listFrom(Object? json) {
    if ((json is! List<Object?>) ||
        json.isEmpty ||
        (json.length > mpUnderockMaxItemsPerMessage)) {
      throw const MPUnderockInvalidParams('targets');
    }

    return json.map(_from).toList();
  }

  static MPUnderockLineTarget _from(Object? json) {
    if (json is Map<String, Object?>) {
      final Object? file = json['file'];
      final Object? firstLine = json['firstLine'];
      final Object? lastLine = json['lastLine'] ?? firstLine;

      if ((file is String) &&
          MPUnderockAddress.isValidPath(file) &&
          (firstLine is int) &&
          (lastLine is int) &&
          (firstLine >= 1) &&
          (lastLine >= firstLine)) {
        return MPUnderockLineTarget(
          file: file,
          firstLine: firstLine,
          lastLine: lastLine,
        );
      }
    }

    throw const MPUnderockInvalidParams('targets');
  }
}

/// Finds in the text on screen the lines the shell names in the text on the
/// server: the person may have changed the text since.
class MPUnderockLineAux {
  MPUnderockLineAux._();

  /// The lines of [text], without their endings. The end of the last line
  /// starts no other one.
  static List<String> linesOf(String text) {
    final List<String> lines = text
        .split('\n')
        .map(
          (String line) =>
              line.endsWith('\r') ? line.substring(0, line.length - 1) : line,
        )
        .toList();

    if ((lines.length > 1) && lines.last.isEmpty) {
      lines.removeLast();
    }

    return lines;
  }

  /// [line], from 1, within a text of [lineCount] lines.
  static int clampLine(int line, int lineCount) =>
      line.clamp(1, math.max(lineCount, 1));

  /// Where the characters of the lines [firstLine] to [lastLine] of
  /// [written] are in [shown], without the last line ending.
  static TextRange rangeOf({
    required String written,
    required String shown,
    required int firstLine,
    required int lastLine,
  }) {
    final List<String> writtenLines = linesOf(written);
    final List<String> shownLines = linesOf(shown);
    final int first = _shownLine(writtenLines, shownLines, firstLine);
    final int last = math.max(
      first,
      _shownLine(writtenLines, shownLines, lastLine),
    );
    int start = 0;

    for (int line = 1; line < first; line++) {
      start = shown.indexOf('\n', start) + 1;
    }

    int end = start;

    for (int line = first; line < last; line++) {
      end = shown.indexOf('\n', end) + 1;
    }

    return TextRange(start: start, end: end + shownLines[last - 1].length);
  }

  /// The line of [shown] that is [line] of [written]. What changed between
  /// them is one block: a line of the block gives the closest one left.
  static int _shownLine(List<String> written, List<String> shown, int line) {
    final int index = clampLine(line, written.length) - 1;
    final int shortest = math.min(written.length, shown.length);
    int before = 0;
    int after = 0;

    while ((before < shortest) && (written[before] == shown[before])) {
      before++;
    }

    while ((after < shortest - before) &&
        (written[written.length - 1 - after] ==
            shown[shown.length - 1 - after])) {
      after++;
    }

    if (index < before) {
      return index + 1;
    }

    if (index >= written.length - after) {
      return index + shown.length - written.length + 1;
    }

    return clampLine(
      math.min(index + 1, math.max(shown.length - after, before + 1)),
      shown.length,
    );
  }
}
