// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Writes files through a temporary file that then takes their place, so an
/// interruption never leaves a file empty or cut.
class MPSafeWriteAux {
  /// ENOSPC, then EDQUOT on Linux and on macOS.
  static const Set<int> _posixLackOfSpaceCodes = <int>{28, 122, 69};

  /// ERROR_HANDLE_DISK_FULL, ERROR_DISK_FULL and ERROR_DISK_QUOTA_EXCEEDED.
  static const Set<int> _windowsLackOfSpaceCodes = <int>{39, 112, 1295};

  /// Replaces the contents of [file] with [bytes], through [temporaryFile],
  /// in the same folder. On a failure, [file] keeps its contents,
  /// [temporaryFile] is deleted, and the error is thrown.
  static void replaceSync({
    required File file,
    required File temporaryFile,
    required List<int> bytes,
  }) {
    try {
      temporaryFile.writeAsBytesSync(bytes, flush: true);
      temporaryFile.renameSync(file.path);
    } on Object {
      deleteIfPossibleSync(temporaryFile);

      rethrow;
    }
  }

  /// Deletes [temporaryFile]. One that can't be deleted stays: nothing reads
  /// it, and the next save of the same file tries again.
  static void deleteIfPossibleSync(File temporaryFile) {
    try {
      temporaryFile.deleteSync();
    } on FileSystemException {
      // See above.
    }
  }

  /// Whether [error] says that the disk, or the user's share of it, is full.
  static bool isLackOfSpace(FileSystemException error) {
    final Set<int> codes = Platform.isWindows
        ? _windowsLackOfSpaceCodes
        : _posixLackOfSpaceCodes;

    return codes.contains(error.osError?.errorCode);
  }
}

/// One replacement of the contents of a file of the computer's disk.
///
/// The file keeps its whole old contents, or has the whole new ones. When a
/// new file in its place would change more than the contents (its owner, its
/// access list, its hard links) or can't be made, [run] writes in the file
/// itself, as `File.writeAsBytesSync` does.
class MPLocalFileReplacement {
  static const String temporaryFilePrefix = '.~';
  static const String temporaryFileSuffix = '.mapiah.tmp';

  static const int _maxCreateAttempts = 2;

  /// The permission bits of `FileStat.mode`.
  static const int _permissionsMask = 0xFFF;
  static const int _octalRadix = 8;

  /// In a line of `ls -ln`: the permissions, the number of hard links, the
  /// owner and the group.
  static const int _identityFieldCount = 4;

  /// How long the permissions are in `ls -ln`, without the mark that follows
  /// them for a file with more than permissions.
  static const int _permissionsLength = 10;

  /// The mark of a file with only a SELinux context.
  static const String _securityContextMark = '.';

  final String path;
  final List<int> bytes;

  /// Called with the path of the empty temporary file, before the contents
  /// are written in it.
  final void Function(String temporaryPath)? beforeWriteForTesting;

  /// Called with the path of the complete temporary file, before it takes the
  /// place of the file.
  final void Function(String temporaryPath)? beforeRenameForTesting;

  const MPLocalFileReplacement({
    required this.path,
    required this.bytes,
    this.beforeWriteForTesting,
    this.beforeRenameForTesting,
  });

  /// Replaces the contents of the file. Throws a [FileSystemException] that
  /// names [path] when it can't.
  void run() {
    final File? target = _replaceableTarget();
    final File? temporaryFile = (target == null)
        ? null
        : _createTemporaryFile(target);

    if ((target == null) || (temporaryFile == null)) {
      _writeDirectly();

      return;
    }

    if (!_takesAttributes(target: target, temporaryFile: temporaryFile)) {
      MPSafeWriteAux.deleteIfPossibleSync(temporaryFile);
      _writeDirectly();

      return;
    }

    _writeTemporaryFile(temporaryFile);

    if (!_renameOver(target: target, temporaryFile: temporaryFile)) {
      _writeDirectly();
    }
  }

  void _writeDirectly() {
    File(path).writeAsBytesSync(bytes, flush: true);
  }

  /// [error], of the temporary file, as an error of the file at [path], the
  /// one the user knows.
  FileSystemException _errorOfPath(FileSystemException error) =>
      FileSystemException(error.message, path, error.osError);

  /// The file to replace, a link followed to what it points to. Null when it
  /// isn't an existing file that can be written: a direct write then creates
  /// it, or gives the right error.
  File? _replaceableTarget() {
    try {
      final File target = File(File(path).resolveSymbolicLinksSync());

      if (target.statSync().type != FileSystemEntityType.file) {
        return null;
      }

      /// Changes nothing, but fails for a read-only file, which a rename would
      /// replace all the same.
      target.openSync(mode: FileMode.writeOnlyAppend).closeSync();

      return target;
    } on FileSystemException {
      return null;
    }
  }

  /// Creates the empty temporary file of [target], in the same folder, after
  /// deleting the one an interruption left. Null when the folder doesn't let
  /// it. Throws when the disk is full.
  File? _createTemporaryFile(File target) {
    final String name = p.basename(target.path);
    final File temporaryFile = File(
      p.join(
        p.dirname(target.path),
        '$temporaryFilePrefix$name$temporaryFileSuffix',
      ),
    );

    for (int attempt = 1; attempt <= _maxCreateAttempts; attempt++) {
      try {
        temporaryFile.createSync(exclusive: true);

        return temporaryFile;
      } on PathExistsException {
        MPSafeWriteAux.deleteIfPossibleSync(temporaryFile);
      } on FileSystemException catch (error) {
        if (MPSafeWriteAux.isLackOfSpace(error)) {
          throw _errorOfPath(error);
        }

        return null;
      }
    }

    return null;
  }

  /// Gives [temporaryFile], still empty, the permissions of [target]. Returns
  /// whether it can then take its place without changing its owner, its group,
  /// its access list or its hard links.
  bool _takesAttributes({required File target, required File temporaryFile}) {
    if (Platform.isWindows) {
      return true;
    }

    try {
      final int permissions = target.statSync().mode & _permissionsMask;

      if ((temporaryFile.statSync().mode & _permissionsMask) != permissions) {
        final ProcessResult result = Process.runSync('chmod', <String>[
          permissions.toRadixString(_octalRadix),
          temporaryFile.path,
        ]);

        if (result.exitCode != 0) {
          return false;
        }
      }

      final String? identity = _identityOf(target);

      return (identity != null) && (identity == _identityOf(temporaryFile));
    } on ProcessException {
      return false;
    }
  }

  /// The permissions, number of hard links, owner and group of [file]. Null
  /// when they are unknown, or when `ls` marks that the file has something
  /// else, which it doesn't compare: an access list, or on macOS extended
  /// attributes, such as the tags of the Finder.
  static String? _identityOf(File file) {
    final ProcessResult result = Process.runSync(
      'ls',
      <String>['-dln', file.path],
      stdoutEncoding: latin1,
      stderrEncoding: latin1,
    );
    final List<String> fields = (result.stdout as String).split(RegExp(r'\s+'));

    if ((result.exitCode != 0) || (fields.length <= _identityFieldCount)) {
      return null;
    }

    final String permissions = fields.first;
    final String mark = (permissions.length > _permissionsLength)
        ? permissions.substring(_permissionsLength)
        : '';

    if (mark.isNotEmpty && (mark != _securityContextMark)) {
      return null;
    }

    return fields.take(_identityFieldCount).join(' ');
  }

  /// Writes [bytes] in [temporaryFile]. A failure is thrown, without a direct
  /// write: it would empty the file and then fail the same way.
  void _writeTemporaryFile(File temporaryFile) {
    try {
      beforeWriteForTesting?.call(temporaryFile.path);
      temporaryFile.writeAsBytesSync(bytes, flush: true);
    } on FileSystemException catch (error, stackTrace) {
      MPSafeWriteAux.deleteIfPossibleSync(temporaryFile);

      Error.throwWithStackTrace(_errorOfPath(error), stackTrace);
    }
  }

  /// Puts [temporaryFile] in the place of [target]. Returns false when the
  /// system refuses, as Windows does for a file open in another program, and
  /// [target] still has its old contents.
  bool _renameOver({required File target, required File temporaryFile}) {
    final FileStat before = target.statSync();

    try {
      beforeRenameForTesting?.call(temporaryFile.path);
      temporaryFile.renameSync(target.path);

      return true;
    } on FileSystemException catch (error, stackTrace) {
      final FileStat after = target.statSync();
      final bool isIntact =
          (after.type == before.type) &&
          (after.size == before.size) &&
          (after.modified == before.modified);

      /// The temporary file stays when the old contents are no longer there:
      /// it may be the only whole copy.
      if (isIntact) {
        MPSafeWriteAux.deleteIfPossibleSync(temporaryFile);
      }

      if (!isIntact || MPSafeWriteAux.isLackOfSpace(error)) {
        Error.throwWithStackTrace(_errorOfPath(error), stackTrace);
      }

      return false;
    }
  }
}
