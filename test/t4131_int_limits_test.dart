// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/constants/mp_int_limits_web.dart' as web_limits;

void main() {
  group('integer limits', () {
    test('the Dart VM keeps its 64-bit limits', () {
      expect(mpMinimumInt, -9223372036854775808);
      expect(mpMaximumInt, 9223372036854775807);
    });

    test('the browser limits are the JavaScript safe integers', () {
      expect(web_limits.mpMinimumInt, -9007199254740991);
      expect(web_limits.mpMaximumInt, 9007199254740991);
    });

    test('each pair of limits surrounds zero', () {
      expect(mpMinimumInt < 0, isTrue);
      expect(mpMaximumInt > 0, isTrue);
      expect(web_limits.mpMinimumInt < 0, isTrue);
      expect(web_limits.mpMaximumInt > 0, isTrue);
    });

    test('a counter that starts at the browser minimum can still increase', () {
      const int start = web_limits.mpMinimumInt;

      expect(start + 1 > start, isTrue);
    });
  });
}
