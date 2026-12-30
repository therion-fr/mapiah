// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:io';

import 'package:mapiah/src/auxiliary/mp_platform.dart';
import 'package:mapiah/src/constants/mp_constants.dart';

/// How the undo history of the drawings keeps its texts and contents:
/// compressed, or as they are on the web, where [GZipCodec] always throws.
class MPUndoCompression {
  MPUndoCompression._();

  static final Codec<List<int>, List<int>> codec = codecFor(
    isWeb: MPPlatform.isWeb,
  );

  static Codec<List<int>, List<int>> codecFor({required bool isWeb}) => isWeb
      ? const _MPSameBytesCodec()
      : GZipCodec(level: mpUndoHistoryCompressionLevel);
}

class _MPSameBytesCodec extends Codec<List<int>, List<int>> {
  const _MPSameBytesCodec();

  @override
  Converter<List<int>, List<int>> get encoder => const _MPSameBytesConverter();

  @override
  Converter<List<int>, List<int>> get decoder => const _MPSameBytesConverter();
}

class _MPSameBytesConverter extends Converter<List<int>, List<int>> {
  const _MPSameBytesConverter();

  @override
  List<int> convert(List<int> input) => input;
}
