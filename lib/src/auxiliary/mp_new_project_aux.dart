// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:io' show FileSystemException;

import 'package:mapiah/src/auxiliary/mp_file_system.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:path/path.dart' as p;

/// Why a new project's name can't be used.
enum MPNewProjectNameProblem {
  empty,
  startsWithDash,
  invalidCharacters,
  tooLong,
}

/// What is at a new project's folder path: [missing] when it isn't a folder;
/// a folder is [usable] when none of its entries has the name of a starter
/// file, [clashes] otherwise.
enum MPNewProjectFolderState { missing, usable, clashes }

/// Creating a new project failed at [path].
class MPNewProjectException implements Exception {
  final String path;
  final String message;

  const MPNewProjectException(this.path, this.message);

  @override
  String toString() => '$path: $message';
}

/// Creates the starter files of a new Therion project in a chosen folder,
/// named after it, when it has no entries with the starter files' names. See `docs/plans/2026-12-07-new-project.md`.
///
/// Each method that looks at or writes files takes a file system, which
/// defaults to `MPLocator().mpFileSystem`.
class MPNewProjectAux {
  /// The name as it is used: without surrounding spaces.
  static String normalizeName(String name) => name.trim();

  /// Returns `null` when [name] can be a project name, otherwise why not.
  /// The name names the folder and the files and is the survey id and the
  /// base of the scrap id, so it must be a Therion keyword.
  static MPNewProjectNameProblem? validateName(String name) {
    final String normalized = normalizeName(name);

    if (normalized.isEmpty) {
      return MPNewProjectNameProblem.empty;
    }

    if (normalized.length > mpNewProjectNameMaxLength) {
      return MPNewProjectNameProblem.tooLong;
    }

    if (normalized.startsWith('-')) {
      return MPNewProjectNameProblem.startsWithDash;
    }

    if (!mpKeywordRegex.hasMatch(normalized)) {
      return MPNewProjectNameProblem.invalidCharacters;
    }

    return null;
  }

  static String thconfigContent(String name) =>
      'encoding UTF-8\n'
      'source $name$mpTherionDataFileExtension\n'
      'export map -output $name$mpNewProjectExportExtension\n';

  static String thContent(String name) =>
      'encoding UTF-8\n'
      'survey $name\n'
      'endsurvey\n';

  /// The project's name: its folder's name.
  static String projectName(String folder) => p.basename(folder);

  /// Returns `null` when [folder]'s name can be a project name, otherwise
  /// why not. Unlike a typed name, it isn't trimmed: surrounding spaces in a
  /// folder's name are invalid characters.
  static MPNewProjectNameProblem? validateFolderName(String folder) {
    final String name = projectName(folder);

    if (name.isNotEmpty && (name != normalizeName(name))) {
      return MPNewProjectNameProblem.invalidCharacters;
    }

    return validateName(name);
  }

  /// The configuration and data files in [folder]. No drawing (`.th2`) file
  /// is created: the user adds one from the project tree.
  static List<String> plannedPaths(String folder) {
    final String name = projectName(folder);

    return <String>[
      p.join(folder, '$name$mpTherionConfigFileExtension'),
      p.join(folder, '$name$mpTherionDataFileExtension'),
    ];
  }

  /// What is at [folder]. Entries in it don't matter unless they have a
  /// starter file's name ([clashingNames]).
  static MPNewProjectFolderState folderState(
    String folder, {
    MPFileSystem? fileSystem,
  }) {
    final MPFileSystem usedFileSystem = fileSystem ?? MPLocator().mpFileSystem;

    if (!usedFileSystem.directoryExistsSync(folder)) {
      return MPNewProjectFolderState.missing;
    }

    return clashingNames(folder, fileSystem: usedFileSystem).isEmpty
        ? MPNewProjectFolderState.usable
        : MPNewProjectFolderState.clashes;
  }

  /// The starter files' names (configuration, data) that already
  /// exist in [folder], as files, folders or links.
  static List<String> clashingNames(String folder, {MPFileSystem? fileSystem}) {
    final MPFileSystem usedFileSystem = fileSystem ?? MPLocator().mpFileSystem;

    return plannedPaths(folder)
        .where(
          (String path) =>
              usedFileSystem.typeSync(path, followLinks: false) !=
              MPFileSystemEntityType.notFound,
        )
        .map((String path) => p.basename(path))
        .toList();
  }

  /// Whether [parent] already has an entry called [name], trimmed.
  static bool nameTaken(
    String parent,
    String name, {
    MPFileSystem? fileSystem,
  }) {
    return (fileSystem ?? MPLocator().mpFileSystem).typeSync(
          p.join(parent, normalizeName(name)),
          followLinks: false,
        ) !=
        MPFileSystemEntityType.notFound;
  }

  /// Creates the folder [name], trimmed, inside [parent] and returns its
  /// path. The name must be a valid project name, since the folder's name
  /// is the project's. Throws an [MPNewProjectException] when the name is
  /// invalid or already taken, or the folder can't be created.
  static String createFolder(
    String parent,
    String name, {
    MPFileSystem? fileSystem,
  }) {
    final MPFileSystem usedFileSystem = fileSystem ?? MPLocator().mpFileSystem;
    final String normalized = normalizeName(name);
    final String folder = p.join(parent, normalized);

    if (validateName(normalized) != null) {
      throw MPNewProjectException(folder, 'invalid folder name');
    }

    if (nameTaken(parent, normalized, fileSystem: usedFileSystem)) {
      throw MPNewProjectException(folder, 'the name is already taken');
    }

    try {
      /// Not recursive: [parent] must exist.
      usedFileSystem.createDirectorySync(folder);
    } on FileSystemException catch (error) {
      throw MPNewProjectException(folder, _describe(error));
    }

    return folder;
  }

  /// Writes the two starter files in [folder], which must exist, named
  /// after it, and returns the configuration file's path. Never creates a
  /// folder.
  ///
  /// Nothing that existed before is overwritten or removed. On failure the
  /// files written by this call are removed and an [MPNewProjectException]
  /// is thrown.
  ///
  /// [beforeWriteForTesting] is called with each file's path just before it
  /// is created.
  static Future<String> createProject(
    String folder, {
    MPFileSystem? fileSystem,
    void Function(String path)? beforeWriteForTesting,
  }) async {
    final MPFileSystem usedFileSystem = fileSystem ?? MPLocator().mpFileSystem;
    final String name = projectName(folder);
    final List<String> paths = plannedPaths(folder);

    if (validateFolderName(folder) != null) {
      throw MPNewProjectException(folder, 'invalid project name');
    }

    final List<String> contents = <String>[
      thconfigContent(name),
      thContent(name),
    ];
    final List<String> written = <String>[];
    String currentPath = folder;

    try {
      switch (folderState(folder, fileSystem: usedFileSystem)) {
        case MPNewProjectFolderState.missing:
          throw MPNewProjectException(folder, 'the folder doesn\'t exist');
        case MPNewProjectFolderState.usable:
          break;
        case MPNewProjectFolderState.clashes:
          throw MPNewProjectException(
            folder,
            'the folder already has '
            '${clashingNames(folder, fileSystem: usedFileSystem).join(', ')}',
          );
      }

      for (int index = 0; index < contents.length; index++) {
        currentPath = paths[index];
        beforeWriteForTesting?.call(currentPath);

        /// Exclusive: a file that appeared meanwhile makes this fail
        /// instead of being overwritten.
        usedFileSystem.createFileSync(currentPath);
        written.add(currentPath);
        usedFileSystem.writeAsStringSync(
          currentPath,
          contents[index],
          flush: true,
        );
      }
    } on MPNewProjectException {
      _removeWritten(written, usedFileSystem);
      rethrow;
    } on FileSystemException catch (error) {
      _removeWritten(written, usedFileSystem);

      throw MPNewProjectException(currentPath, _describe(error));
    }

    return paths[0];
  }

  static String _describe(FileSystemException error) {
    final String? osMessage = error.osError?.message;

    return ((osMessage != null) && osMessage.isNotEmpty)
        ? osMessage
        : error.message;
  }

  /// Removes the files at [paths]. Errors are ignored: the original failure
  /// is the one reported.
  static void _removeWritten(List<String> paths, MPFileSystem fileSystem) {
    for (final String path in paths) {
      try {
        if (fileSystem.fileExistsSync(path)) {
          fileSystem.deleteFileSync(path);
        }
      } on FileSystemException {
        // Keep removing the others.
      }
    }
  }
}
