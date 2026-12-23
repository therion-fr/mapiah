// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:math' as math;

import 'package:mapiah/src/auxiliary/mp_text_to_user.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';

/// The names of the images Mapiah adds to a draft. The server takes letters
/// without accents, digits, `-`, `_` and `.` (T-IMG-06): XTherion and Therion
/// read them on every system.
class MPUnderockImageName {
  static const String _defaultStem = 'image';

  static final RegExp _combiningMark = RegExp(r'\p{M}', unicode: true);
  static final RegExp _refused = RegExp(r'[^A-Za-z0-9._-]+');

  /// A name that starts with a dot is that of a hidden file.
  static final RegExp _edges = RegExp(r'^[-.]+|-+$');

  static const Map<String, String> _ligatures = <String, String>{
    'œ': 'oe',
    'æ': 'ae',
    'ß': 'ss',
  };

  MPUnderockImageName._();

  /// The extension of [name], without its dot and in lower case. Empty
  /// without one.
  static String extensionOf(String name) =>
      _split(name).$2.toLowerCase().replaceFirst('.', '');

  /// The name of the server for the file [name] of the person. With a
  /// [number], it is another one, for a file whose name is taken. The
  /// extension stays as it is.
  static String of(String name, {int? number}) {
    final (String stem, String extension) = _split(name);
    final String end = (number == null) ? extension : '-$number$extension';
    final String plain = stem
        .replaceAll(_combiningMark, '')
        .split('')
        .map(_withoutAccent)
        .join()
        .replaceAll(_refused, '-')
        .replaceAll(_edges, '');
    final String kept = plain.isEmpty ? _defaultStem : plain;

    return kept.substring(
          0,
          math.min(kept.length, mpUnderockMaxImageNameLength - end.length),
        ) +
        end;
  }

  static String _withoutAccent(String character) {
    final String lower = character.toLowerCase();
    final String plain =
        _ligatures[lower] ?? MPTextToUser.removeDiacritics(lower);

    return (lower == character) ? plain : plain.toUpperCase();
  }

  /// The name of a file, then its extension with its dot.
  static (String, String) _split(String name) {
    final int dot = name.lastIndexOf('.');

    return (dot < 0)
        ? (name, '')
        : (name.substring(0, dot), name.substring(dot));
  }
}
