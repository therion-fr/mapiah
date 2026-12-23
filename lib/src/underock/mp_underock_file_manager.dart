// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/auxiliary/mp_file_manager.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_link.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';

/// Asks the shell to show a file on its page of the files of the draft, where
/// the person renames, moves or deletes it. The shell itself asks for the
/// texts that wait before it leaves Mapiah.
class MPUnderockFileManager implements MPFileManager {
  /// The group of `file/manage`, as the protocol names it.
  static const String group = 'files';

  final MPUnderockFileSystem _fileSystem;

  final MPUnderockLink _link;

  const MPUnderockFileManager(this._fileSystem, this._link);

  @override
  String get menuLabel => MPUnderockMessages.manageFile;

  /// Not a file the project names but the draft lacks.
  @override
  bool canManage(String path) =>
      _link.reads(group) && _fileSystem.fileExistsSync(path);

  @override
  void manage(String path) => _link.notify(
    group,
    'file/manage',
    <String, Object?>{'file': _fileSystem.serverPathOf(path)},
  );
}
