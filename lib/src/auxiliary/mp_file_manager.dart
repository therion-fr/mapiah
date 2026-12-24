// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda

/// What renames, moves and deletes the files of a project, when it is another
/// program than Mapiah. `MPLocator.mpFileManager` holds the one in use.
abstract interface class MPFileManager {
  /// The entry of the menu of a file that calls [manage].
  String get menuLabel;

  /// Whether [manage] can be called for the file at [path].
  bool canManage(String path);

  /// Shows the file at [path] in the other program.
  void manage(String path);

  /// The entry of the menu of a file that asks for its new name.
  String get renameMenuLabel;

  /// Says what to write in the field of the new name.
  String get renameFieldLabel;

  /// The button that calls [rename].
  String get renameButtonLabel;

  /// Whether [rename] can be called for the file at [path].
  bool canRename(String path);

  /// Gives the file at [path] the name [name], without its extension, which
  /// stays the same. Returns why it can't, or `null` when it is done.
  Future<String?> rename(String path, String name);
}
