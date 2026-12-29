// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_undo_compression.dart';

void main() {
  final Map<String, Object?> contents = <String, Object?>{
    'text': 'point 1 1 station -name é\n' * 100,
  };

  for (final bool isWeb in <bool>[false, true]) {
    test('gives the contents back ${isWeb ? 'on the web' : 'elsewhere'}', () {
      final Codec<Object?, List<int>> codec = json
          .fuse(utf8)
          .fuse(MPUndoCompression.codecFor(isWeb: isWeb));
      final List<int> packed = codec.encode(contents);
      final int length = utf8.encode(json.encode(contents)).length;

      expect(codec.decode(packed), contents);
      expect(packed.length, isWeb ? length : lessThan(length));
    });
  }
}
