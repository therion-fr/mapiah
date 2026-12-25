// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/foundation.dart' show immutable;
import 'package:mapiah/src/auxiliary/mp_encoding_aux.dart';

/// What kept a text file from being saved, as far as the user can act on it.
enum THTextSaveFailureCause {
  /// The encoding of the text lacks one of its characters.
  encoding,

  /// The file couldn't be written.
  write,

  /// The project has other changes to the file, which was opened before it
  /// joined the project.
  divergedCopy,

  /// _Save as…_ was given a file of the project, or one open in a tab.
  destinationCollision,

  /// Something the user can't correct from the text, such as a project that
  /// changed meanwhile.
  other,
}

/// Why the last save of a text file failed. The text editor shows it until
/// the file is saved or its changes are dropped.
@immutable
class THTextSaveFailure {
  final THTextSaveFailureCause cause;

  /// The file that wasn't written: with _Save as…_, the one chosen.
  final String path;

  /// Only for [THTextSaveFailureCause.encoding].
  final MPUnencodableCharacter? unencodable;

  /// The name of the encoding that lacks [unencodable].
  final String? encodingName;

  /// The technical description of the error, not localized, or `null`.
  final String? detail;

  const THTextSaveFailure({
    required this.cause,
    required this.path,
    this.unencodable,
    this.encodingName,
    this.detail,
  });

  @override
  bool operator ==(Object other) =>
      (other is THTextSaveFailure) &&
      (other.cause == cause) &&
      (other.path == path) &&
      (other.unencodable == unencodable) &&
      (other.encodingName == encodingName) &&
      (other.detail == detail);

  @override
  int get hashCode =>
      Object.hash(cause, path, unencodable, encodingName, detail);
}
