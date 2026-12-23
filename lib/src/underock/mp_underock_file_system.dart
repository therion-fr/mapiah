// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';
import 'dart:io' show FileSystemException, OSError, PathNotFoundException;
import 'dart:typed_data';

import 'package:mapiah/src/auxiliary/mp_file_system.dart';
import 'package:mapiah/src/auxiliary/mp_memory_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';
import 'package:path/path.dart' as p;

/// What the list of the server says of a file Mapiah has not changed.
class _MPListedFile {
  final int size;

  final DateTime modified;

  /// The fingerprint of the bytes in memory, `null` while the file is not
  /// loaded.
  final String? fingerprint;

  const _MPListedFile({
    required this.size,
    required this.modified,
    this.fingerprint,
  });

  bool get isLoaded => fingerprint != null;
}

/// The files of a draft of Underock, as an [MPFileSystem].
///
/// The texts of the project are in memory since [load]. A sketch `.xvi`, or
/// another file that is not of the project, is read from the server when it
/// is first read asynchronously, then stays in memory. An image is read from
/// the server each time: the browser keeps it. Reading synchronously a file
/// that is not in memory throws; the other synchronous operations always
/// answer.
///
/// A write changes the memory and returns at once, even with `flush`:
/// [queue] sends it to the server and says what became of it.
///
/// The root of the draft is the root of [context], which holds nothing else.
class MPUnderockFileSystem extends MPFileSystem {
  /// The paths: [p.context], the URL one on the web, except in the tests.
  final p.Context context;

  final MPUnderockClient _client;

  final MPMemoryFileSystem _memory;

  late final MPUnderockWriteQueue queue;

  /// The files Mapiah has not changed, by key. One that is not loaded is
  /// empty in [_memory].
  final Map<String, _MPListedFile> _listed = <String, _MPListedFile>{};

  /// The keys of the files the server refuses to change.
  final Set<String> _readOnly = <String>{};

  /// The reads of files that are not loaded, under way.
  final Map<String, Future<void>> _loads = <String, Future<void>>{};

  /// The path of the root of the draft.
  final String root;

  MPUnderockFileSystem({
    required MPUnderockClient client,
    p.Context? context,
    MPUnderockTimerFactory? startTimer,
  }) : this._(client, context ?? p.context, startTimer);

  MPUnderockFileSystem._(
    this._client,
    this.context,
    MPUnderockTimerFactory? startTimer,
  ) : _memory = MPMemoryFileSystem(context: context),
      root = context.rootPrefix(context.absolute(context.separator)) {
    queue = MPUnderockWriteQueue(
      client: _client,
      startTimer: startTimer,
      onFileRestored: _restoreFile,
    );
  }

  /// [path] made absolute and normalized.
  String _keyOf(String path) => context.normalize(context.absolute(path));

  /// The path of the server's file [serverPath], relative to the
  /// repository.
  ///
  /// It is not [p.Context.join]: a file name with a `:` can look like an
  /// absolute URL.
  String pathOf(String serverPath) => root.endsWith(context.separator)
      ? '$root$serverPath'
      : '$root${context.separator}$serverPath';

  /// The path on the server, relative to the repository, of the file at
  /// [path].
  String serverPathOf(String path) =>
      context.split(_keyOf(path)).skip(1).join('/');

  bool _isImage(String path) {
    final String extension = context.extension(path).toLowerCase();

    return extension.isNotEmpty &&
        mpUnderockImageExtensions.contains(extension.substring(1));
  }

  /// Reads the list of the files, then the texts the list leaves out. Call it
  /// once, before any other use. Returns `null` when it is done, or what
  /// stopped it: a refusal or a cut.
  Future<MPUnderockResult<void>?> load() async {
    switch (await _client.listFiles()) {
      case MPUnderockData<List<MPUnderockListedFile>>(
        value: final List<MPUnderockListedFile> files,
      ):
        files.forEach(_addListedFile);

        return _loadTexts(
          files
              .where(
                (MPUnderockListedFile file) =>
                    (file.fingerprint != null) && (file.bytes == null),
              )
              .toList(),
        );
      case final MPUnderockRefusal<List<MPUnderockListedFile>> refusal:
        return refusal.cast<void>();
      case final MPUnderockCut<List<MPUnderockListedFile>> cut:
        return cut.cast<void>();
    }
  }

  void _addListedFile(MPUnderockListedFile file) {
    final String key = _keyOf(pathOf(file.path));
    final Uint8List? bytes = file.bytes;

    _memory.createDirectorySync(context.dirname(key), recursive: true);
    _memory.writeAsBytesSync(key, bytes ?? const <int>[]);
    _listed[key] = _MPListedFile(
      size: file.size,
      modified: file.modified,
      fingerprint: (bytes == null) ? null : file.fingerprint,
    );

    if (!file.isEditable) {
      _readOnly.add(key);
    }
  }

  /// Reads [files], a few at a time. Returns the first failure that is not
  /// about one file only.
  Future<MPUnderockResult<void>?> _loadTexts(
    List<MPUnderockListedFile> files,
  ) async {
    final Iterator<MPUnderockListedFile> waiting = files.iterator;
    MPUnderockResult<void>? failure;

    Future<void> readInTurn() async {
      while ((failure == null) && waiting.moveNext()) {
        failure ??= await _loadText(waiting.current);
      }
    }

    await Future.wait(<Future<void>>[
      for (int i = 0; i < mpUnderockMaxParallelRequests; i++) readInTurn(),
    ]);

    return failure;
  }

  /// Reads [file]. A file deleted since the list is forgotten. Another
  /// refusal of this file only leaves it not loaded: opening it fails, not
  /// the whole project.
  Future<MPUnderockResult<void>?> _loadText(MPUnderockListedFile file) async {
    final String key = _keyOf(pathOf(file.path));

    switch (await _client.readBytes(file.path)) {
      case MPUnderockData<MPUnderockContent>(
        value: final MPUnderockContent content,
      ):
        _storeLoaded(key, content);

        return null;
      case MPUnderockRefusal<MPUnderockContent>(
        status: MPUnderockRefusal.notFound,
      ):
        _forget(key);

        return null;
      case final MPUnderockRefusal<MPUnderockContent> refusal:
        final bool concernsEveryFile =
            refusal.isTemporary ||
            (refusal.status == MPUnderockRefusal.unauthorized) ||
            (refusal.code == MPUnderockRefusal.noRightCode);

        return concernsEveryFile ? refusal.cast<void>() : null;
      case final MPUnderockCut<MPUnderockContent> cut:
        return cut.cast<void>();
    }
  }

  void _storeLoaded(String key, MPUnderockContent content) {
    _memory.writeAsBytesSync(key, content.bytes);
    _listed[key] = _MPListedFile(
      size: content.bytes.length,
      modified: _listed[key]!.modified,
      fingerprint: content.fingerprint,
    );
  }

  void _forget(String key) {
    _listed.remove(key);
    _readOnly.remove(key);

    if (_memory.fileExistsSync(key)) {
      _memory.deleteFileSync(key);
    }
  }

  /// Puts [bytes], or no file when it is `null`, at the path [serverPath]:
  /// what the queue gives back.
  void _restoreFile(String serverPath, Uint8List? bytes) {
    final String key = _keyOf(pathOf(serverPath));

    if (bytes == null) {
      _forget(key);

      return;
    }

    _memory.createDirectorySync(context.dirname(key), recursive: true);
    _memory.writeAsBytesSync(key, bytes);
  }

  bool _isUnloaded(String key) => !(_listed[key]?.isLoaded ?? true);

  /// Throws when the file at [path] is not in memory.
  void _checkLoaded(String path) {
    if (_isUnloaded(_keyOf(path))) {
      throw FileSystemException('The file is not loaded yet', path);
    }
  }

  /// Reads the file at [path] from the server if it is not in memory. Two
  /// calls at the same time send one request.
  Future<void> _ensureLoaded(String path) async {
    final String key = _keyOf(path);

    if (!_isUnloaded(key)) {
      return;
    }

    await (_loads[key] ??= _loadLater(key, path));
  }

  Future<void> _loadLater(String key, String path) async {
    final MPUnderockResult<MPUnderockContent> result = await _client.readBytes(
      serverPathOf(path),
    );

    _loads.remove(key);

    /// Written or deleted meanwhile: the memory is right.
    if (!_isUnloaded(key)) {
      return;
    }

    _storeLoaded(key, _valueOf(result, path));
  }

  /// The value of [result], a read of [path], or the exception `dart:io`
  /// would throw.
  static T _valueOf<T>(
    MPUnderockResult<T> result,
    String path,
  ) => switch (result) {
    MPUnderockData<T>(value: final T value) => value,
    MPUnderockRefusal<T>(status: MPUnderockRefusal.notFound) =>
      throw PathNotFoundException(
        path,
        const OSError('No such file or directory', 2),
        'The server does not have the file',
      ),
    MPUnderockRefusal<T>(status: final int status, code: final String? code) =>
      throw FileSystemException(
        'The server refuses to give the file: $status ${code ?? ''}',
        path,
      ),
    MPUnderockCut<T>(reason: final Object reason) => throw FileSystemException(
      'The server does not give the file: $reason',
      path,
    ),
  };

  /// Throws when the server does not accept to change the file at [path].
  void _checkEditable(String path) {
    if (_isImage(path) || _readOnly.contains(_keyOf(path))) {
      throw FileSystemException(
        'The server does not accept to change this file',
        path,
      );
    }
  }

  /// Tells the queue what the server has at [path], before the first change
  /// of the file.
  void _track(String path) {
    final String key = _keyOf(path);
    final String serverPath = serverPathOf(path);

    if (queue.isTracked(serverPath)) {
      return;
    }

    final _MPListedFile? listed = _listed[key];
    final String? fingerprint = listed?.fingerprint;

    if (listed == null) {
      queue.track(serverPath, const MPUnderockServerFile.absent());
    } else if (fingerprint == null) {
      queue.track(serverPath, const MPUnderockServerFile.unread());
    } else {
      queue.track(
        serverPath,
        MPUnderockServerFile.read(
          MPUnderockContent(
            bytes: _memory.readAsBytesSync(key),
            fingerprint: fingerprint,
          ),
        ),
      );
    }
  }

  /// Changes the memory with [change], which may throw, then forgets what
  /// the list said of the file at [path].
  void _change(String path, void Function() change) {
    _checkEditable(path);

    final MPFileSystemEntityType type = _memory.typeSync(path);

    /// The memory refuses to change a directory as a file.
    if (type != MPFileSystemEntityType.directory) {
      _track(path);
    }

    change();
    _listed.remove(_keyOf(path));
  }

  @override
  bool get canAlwaysReadSync => false;

  @override
  bool fileExistsSync(String path) => _memory.fileExistsSync(path);

  @override
  Future<bool> fileExists(String path) async => fileExistsSync(path);

  @override
  bool directoryExistsSync(String path) => _memory.directoryExistsSync(path);

  @override
  Future<bool> directoryExists(String path) async => directoryExistsSync(path);

  @override
  MPFileSystemEntityType typeSync(String path, {bool followLinks = true}) =>
      _memory.typeSync(path, followLinks: followLinks);

  @override
  Future<MPFileSystemEntityType> type(
    String path, {
    bool followLinks = true,
  }) async => typeSync(path, followLinks: followLinks);

  @override
  MPFileStat statSync(String path) {
    final _MPListedFile? listed = _listed[_keyOf(path)];

    if (listed == null) {
      return _memory.statSync(path);
    }

    return MPFileStat(
      type: MPFileSystemEntityType.file,
      size: listed.size,
      modified: listed.modified,
    );
  }

  @override
  Future<MPFileStat> stat(String path) async => statSync(path);

  @override
  Uint8List readAsBytesSync(String path) {
    _checkLoaded(path);

    return _memory.readAsBytesSync(path);
  }

  @override
  Future<Uint8List> readAsBytes(String path) async {
    if (_isImage(path) && fileExistsSync(path)) {
      return _valueOf(await _client.readImage(serverPathOf(path)), path);
    }

    await _ensureLoaded(path);

    return _memory.readAsBytesSync(path);
  }

  @override
  String readAsStringSync(String path, {Encoding encoding = utf8}) {
    _checkLoaded(path);

    return _memory.readAsStringSync(path, encoding: encoding);
  }

  @override
  Future<String> readAsString(String path, {Encoding encoding = utf8}) async {
    if (!_isImage(path)) {
      await _ensureLoaded(path);
    }

    return readAsStringSync(path, encoding: encoding);
  }

  @override
  void createFileSync(String path) {
    /// The memory says what is wrong with a path that is taken.
    if (typeSync(path) != MPFileSystemEntityType.notFound) {
      _memory.createFileSync(path);
    }

    _change(path, () => _memory.createFileSync(path));
    queue.write(serverPathOf(path), Uint8List(0));
  }

  @override
  Future<void> createFile(String path) async {
    createFileSync(path);
  }

  @override
  void writeAsBytesSync(String path, List<int> bytes, {bool flush = false}) {
    _change(path, () => _memory.writeAsBytesSync(path, bytes));
    queue.write(serverPathOf(path), Uint8List.fromList(bytes));
  }

  @override
  Future<void> writeAsBytes(
    String path,
    List<int> bytes, {
    bool flush = false,
  }) async {
    writeAsBytesSync(path, bytes, flush: flush);
  }

  @override
  void writeAsStringSync(
    String path,
    String contents, {
    Encoding encoding = utf8,
    bool flush = false,
  }) {
    writeAsBytesSync(path, encoding.encode(contents), flush: flush);
  }

  @override
  Future<void> writeAsString(
    String path,
    String contents, {
    Encoding encoding = utf8,
    bool flush = false,
  }) async {
    writeAsStringSync(path, contents, encoding: encoding, flush: flush);
  }

  @override
  void copyFileSync({required String source, required String destination}) {
    writeAsBytesSync(destination, readAsBytesSync(source));
  }

  @override
  Future<void> copyFile({
    required String source,
    required String destination,
  }) async {
    writeAsBytesSync(destination, await readAsBytes(source));
  }

  @override
  void renameFileSync({required String source, required String destination}) {
    _checkEditable(source);
    _checkEditable(destination);

    final Uint8List bytes = readAsBytesSync(source);

    if (_keyOf(source) == _keyOf(destination)) {
      return;
    }

    _change(
      source,
      () => _change(
        destination,
        () => _memory.renameFileSync(source: source, destination: destination),
      ),
    );
    queue.rename(
      source: serverPathOf(source),
      destination: serverPathOf(destination),
      bytes: bytes,
    );
  }

  @override
  Future<void> renameFile({
    required String source,
    required String destination,
  }) async {
    _checkEditable(source);
    await _ensureLoaded(source);
    renameFileSync(source: source, destination: destination);
  }

  @override
  void deleteFileSync(String path) {
    /// The memory says what is wrong with a path that is not a file.
    if (!fileExistsSync(path)) {
      _memory.deleteFileSync(path);
    }

    _change(path, () => _memory.deleteFileSync(path));
    queue.delete(serverPathOf(path));
  }

  @override
  Future<void> deleteFile(String path) async {
    deleteFileSync(path);
  }

  /// The server makes a directory with its first file: until then it is in
  /// memory only.
  @override
  void createDirectorySync(String path, {bool recursive = false}) {
    _memory.createDirectorySync(path, recursive: recursive);
  }

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) async {
    createDirectorySync(path, recursive: recursive);
  }

  @override
  void deleteDirectorySync(String path, {bool recursive = false}) {
    final bool isRoot = (_keyOf(path) == _keyOf(root));

    /// The memory refuses to delete the root.
    if (recursive && !isRoot && directoryExistsSync(path)) {
      final List<String> files = listDirectorySync(path, recursive: true)
          .where(
            (MPFileSystemEntry entry) =>
                entry.type == MPFileSystemEntityType.file,
          )
          .map((MPFileSystemEntry entry) => entry.path)
          .toList();

      files.forEach(_checkEditable);
      files.forEach(deleteFileSync);
    }

    _memory.deleteDirectorySync(path, recursive: recursive);
  }

  @override
  Future<void> deleteDirectory(String path, {bool recursive = false}) async {
    deleteDirectorySync(path, recursive: recursive);
  }

  @override
  List<MPFileSystemEntry> listDirectorySync(
    String path, {
    bool recursive = false,
    bool followLinks = true,
  }) => _memory.listDirectorySync(
    path,
    recursive: recursive,
    followLinks: followLinks,
  );

  @override
  Future<List<MPFileSystemEntry>> listDirectory(
    String path, {
    bool recursive = false,
    bool followLinks = true,
  }) async =>
      listDirectorySync(path, recursive: recursive, followLinks: followLinks);
}
