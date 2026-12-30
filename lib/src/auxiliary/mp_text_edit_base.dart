// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';

import 'package:mapiah/src/auxiliary/mp_undo_compression.dart';

/// The whole text of a drawing at one end of a text edit, compressed. The
/// small steps of the edit give the one of the other end.
class MPTextEditBase {
  /// The state of the drawing it is the text of.
  final int state;

  final List<int> _compressed;

  MPTextEditBase({required this.state, required String text})
    : _compressed = MPUndoCompression.codec.encode(utf8.encode(text));

  String get text => utf8.decode(MPUndoCompression.codec.decode(_compressed));
}
