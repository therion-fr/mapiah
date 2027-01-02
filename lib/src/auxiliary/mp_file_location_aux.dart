// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:mapiah/src/auxiliary/mp_dialog_aux.dart';
import 'package:mapiah/src/auxiliary/mp_file_manager_aux.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/auxiliary/mp_platform.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The clipboard didn't take the paths of these files.
class MPCopyPathsFailure implements Exception {
  final List<String> paths;

  const MPCopyPathsFailure(this.paths);
}

/// Where a file is on disk: what the right-click menus of the project
/// tree's file rows and of the tabs offer. See
/// `docs/plans/2027-01-01-project-file-locations.md`, decisions 2 to 4.
class MPFileLocationAux {
  const MPFileLocationAux._();

  /// Whether the folders of the files can be opened. A browser has no file
  /// manager to open them in. Tests replace it.
  @visibleForTesting
  static bool Function() canOpenFolders = () => !MPPlatform.isWeb;

  /// Whether a screen reader leaves out the path that a row of the project
  /// tree has as tooltip. A browser reads it before the name of the row, which
  /// would come last, after a long path. _Copy path_ still gives it.
  /// Tests replace it.
  static bool Function() isPathTooltipSilent = () => MPPlatform.isWeb;

  /// _Copy path_ and _Open containing folder_, for the file [path] of the
  /// row or tab [rowId]. [pathsToCopy] has the files to copy the paths of
  /// when they aren't only [path]. None for a drawing without a file, whose
  /// name isn't a path.
  static List<Widget> menuItems({
    required String rowId,
    required String path,
    required AppLocalizations appLocalizations,
    List<String>? pathsToCopy,
  }) => path.startsWith(mpNewFilePrefix)
      ? const <Widget>[]
      : <Widget>[
          _copyPathMenuItem(
            rowId: rowId,
            paths: pathsToCopy ?? <String>[path],
            appLocalizations: appLocalizations,
          ),
          if (canOpenFolders())
            MenuItemButton(
              key: ValueKey('MPFileLocationOpenFolder|$rowId'),
              onPressed: MPFileManagerAux.instance.canOpenContainingFolder(path)
                  ? () => unawaited(MPDialogAux.openContainingFolder(path))
                  : null,
              child: Text(appLocalizations.projectTreeOpenContainingFolder),
            ),
        ];

  /// _Copy path_ and _Open folder_, for the folder [path] of the row
  /// [rowId].
  static List<Widget> folderMenuItems({
    required String rowId,
    required String path,
    required AppLocalizations appLocalizations,
  }) => <Widget>[
    _copyPathMenuItem(
      rowId: rowId,
      paths: <String>[path],
      appLocalizations: appLocalizations,
    ),
    if (canOpenFolders())
      MenuItemButton(
        key: ValueKey('MPFileLocationOpenFolder|$rowId'),
        onPressed: MPFileManagerAux.instance.canOpenFolder(path)
            ? () => unawaited(MPDialogAux.openFolder(path))
            : null,
        child: Text(appLocalizations.projectTreeOpenFolder),
      ),
  ];

  /// _Copy path_, for the files [paths]. With several, it says how many and
  /// copies one per line.
  static Widget _copyPathMenuItem({
    required String rowId,
    required List<String> paths,
    required AppLocalizations appLocalizations,
  }) {
    assert(paths.isNotEmpty);

    return MenuItemButton(
      key: ValueKey('MPFileLocationCopyPath|$rowId'),
      onPressed: () => unawaited(_copyPaths(paths)),
      child: Text(
        (paths.length == 1)
            ? appLocalizations.th2BrokenFileCopyPath
            : appLocalizations.projectTreeCopyPaths(paths.length),
      ),
    );
  }

  static Future<void> _copyPaths(List<String> paths) async {
    try {
      await Clipboard.setData(ClipboardData(text: paths.join(mpUnixLineBreak)));
    } on PlatformException catch (error, stackTrace) {
      MPLocator().mpLog.e(
        'Failed to copy a path',
        error: error,
        stackTrace: stackTrace,
      );
      MPLocator().mpErrorReporter?.call(MPCopyPathsFailure(paths));
    }
  }
}
