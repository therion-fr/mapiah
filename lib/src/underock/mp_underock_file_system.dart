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

/// What [MPUnderockFileSystem.refresh] changed in the files of Mapiah, by path
/// in the repository.
class MPUnderockFileChanges {
  /// The files that are new, or whose content is another one.
  final Set<String> changed;

  /// The files that are not there any more.
  final Set<String> removed;

  /// Why the server did not give its files, `null` when it did.
  final MPUnderockResult<void>? failure;

  const MPUnderockFileChanges({
    required this.changed,
    required this.removed,
    this.failure,
  });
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

  /// The files [takeSent] took, by key: the server has not said their date
  /// yet.
  final Set<String> _undated = <String>{};

  /// The bytes of the images [takeSent] took, by key, until they are read
  /// once: a slow connection doesn't bring back what it just sent.
  final Map<String, Uint8List> _sentImages = <String, Uint8List>{};

  /// Advances with each [refresh]: what a read that started before gives may
  /// be old.
  int _refreshCount = 0;

  /// The keys of the files a [refresh] changed, until [endRefresh].
  final Set<String> _refreshed = <String>{};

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

  bool _isImage(String path) =>
      mpUnderockImageExtensions.contains(_extensionOf(path));

  /// The extension of [path], without its dot and in lower case.
  String _extensionOf(String path) =>
      context.extension(path).toLowerCase().replaceFirst('.', '');

  /// Reads the list of the files, then the texts the list leaves out. Call it
  /// once, before any other use. Returns `null` when it is done, or what
  /// stopped it: a refusal or a cut.
  Future<MPUnderockResult<void>?> load() async {
    switch (await _client.listFiles()) {
      case MPUnderockData<List<MPUnderockListedFile>>(
        value: final List<MPUnderockListedFile> files,
      ):
        files.forEach(_addListedFile);

        return _readTexts(
          files.where(_mustRead),
          onRead: (MPUnderockListedFile file, MPUnderockContent? content) =>
              (content == null)
              ? _forget(_keyOf(pathOf(file.path)))
              : _storeLoaded(_keyOf(pathOf(file.path)), content),
        );
      case final MPUnderockRefusal<List<MPUnderockListedFile>> refusal:
        return refusal.cast<void>();
      case final MPUnderockCut<List<MPUnderockListedFile>> cut:
        return cut.cast<void>();
    }
  }

  /// Whether the list leaves out the text of [file].
  static bool _mustRead(MPUnderockListedFile file) =>
      (file.fingerprint != null) && (file.bytes == null);

  /// Reads the list of the files of the server again and takes those of
  /// [files], paths in the repository, that changed: every file when it is
  /// `null`. The queue must be held.
  ///
  /// A file whose last text is not on the server stays as it is, with what
  /// Mapiah knew of the server: one of the queue, or one of [modifiedPaths],
  /// which Mapiah has not written. With [discards], it takes the text of the
  /// server, or the last one Mapiah knew if the server does not answer.
  ///
  /// It takes the files in one step, after [waitForGesture]: [modifiedPaths]
  /// is what is modified then. The files that changed can't be written before
  /// [endRefresh].
  Future<MPUnderockFileChanges> refresh({
    required Set<String>? files,
    required bool discards,
    required Future<void> Function() waitForGesture,
    required Set<String> Function() modifiedPaths,
  }) async {
    final MPUnderockResult<List<MPUnderockListedFile>> listing = await _client
        .listFiles();
    final Map<String, MPUnderockContent?> contents =
        <String, MPUnderockContent?>{};
    MPUnderockResult<void>? failure;
    List<MPUnderockListedFile> listed = const <MPUnderockListedFile>[];

    switch (listing) {
      case MPUnderockData<List<MPUnderockListedFile>>():
        listed = listing.value;
        failure = await _readTexts(
          listed.where(
            (MPUnderockListedFile file) =>
                _mustRead(file) &&
                (files?.contains(file.path) ?? true) &&
                (file.fingerprint != knownFingerprintOf(file.path)),
          ),
          onRead: (MPUnderockListedFile file, MPUnderockContent? content) =>
              contents[file.path] = content,
        );
      case final MPUnderockRefusal<List<MPUnderockListedFile>> refusal:
        failure = refusal.cast<void>();
      case final MPUnderockCut<List<MPUnderockListedFile>> cut:
        failure = cut.cast<void>();
    }

    await waitForGesture();

    /// Nothing waits from here on.
    _refreshCount++;

    final Set<String> modified = modifiedPaths();
    final Map<String, MPUnderockListedFile> listedByPath =
        <String, MPUnderockListedFile>{
          for (final MPUnderockListedFile file in listed)
            if (!contents.containsKey(file.path) ||
                (contents[file.path] != null))
              file.path: file,
        };
    final Set<String> known = <String>{
      ..._listed.keys.map(serverPathOf),
      ...queue.trackedPaths,
    };
    final Set<String> changed = <String>{};
    final Set<String> removed = <String>{};

    /// The files that are not there any more go first: a directory may have
    /// the name of one of them now.
    for (final String path
        in (files ?? <String>{...known, ...listedByPath.keys}).toList()..sort(
          (String a, String b) => (listedByPath.containsKey(a) ? 1 : 0)
              .compareTo(listedByPath.containsKey(b) ? 1 : 0),
        )) {
      final bool isUnsaved = queue.isUnsaved(path) || modified.contains(path);
      final bool existed = fileExistsSync(pathOf(path));

      if (failure != null) {
        if (discards && isUnsaved) {
          _takeLastKnown(path);
          (fileExistsSync(pathOf(path)) ? changed : removed).add(path);
        }

        continue;
      }

      final MPUnderockListedFile? file = listedByPath[path];

      if (isUnsaved && !discards) {
        queue.retryIfKnown(path, file?.fingerprint);
      } else if (file == null) {
        queue.forget(path);
        _forget(_keyOf(pathOf(path)));

        if (existed) {
          removed.add(path);
        }
      } else if (_take(file, contents[path]) || isUnsaved) {
        changed.add(path);
      }
    }

    changed.removeAll(removed);
    _refreshed.addAll(
      <String>{
        ...changed,
        ...removed,
      }.map((String path) => _keyOf(pathOf(path))),
    );

    return MPUnderockFileChanges(
      changed: changed,
      removed: removed,
      failure: failure,
    );
  }

  /// The editors show what the last [refresh] changed.
  void endRefresh() => _refreshed.clear();

  /// The fingerprint of the text of the server Mapiah has at [path], a path in
  /// the repository, `null` when it has none.
  String? knownFingerprintOf(String path) => queue.isTracked(path)
      ? queue.serverFileOf(path)!.content?.fingerprint
      : _listed[_keyOf(pathOf(path))]?.fingerprint;

  /// Takes the [file] of the server, with its [content] if it had to be read.
  /// Returns whether it is another one than that of Mapiah.
  bool _take(MPUnderockListedFile file, MPUnderockContent? content) {
    final String key = _keyOf(pathOf(file.path));
    final _MPListedFile? listed = _listed[key];
    final String? fingerprint = file.fingerprint;
    final bool isSame =
        _memory.fileExistsSync(key) &&
        !queue.isUnsaved(file.path) &&
        ((fingerprint == null)
            ? ((listed?.size == file.size) &&
                  (_undated.contains(key) ||
                      (listed?.modified == file.modified)))
            : (fingerprint == knownFingerprintOf(file.path)));
    final bool isUndated = _undated.remove(key);

    if (isSame) {
      if (isUndated) {
        _listed[key] = _MPListedFile(
          size: file.size,
          modified: file.modified,
          fingerprint: listed?.fingerprint,
        );
      }

      return false;
    }

    _sentImages.remove(key);
    queue.forget(file.path);
    _readOnly.remove(key);

    if (_memory.directoryExistsSync(key)) {
      _memory.deleteDirectorySync(key, recursive: true);
    }

    _addListedFile(file);

    if (content != null) {
      _storeLoaded(key, content);
    }

    return true;
  }

  /// Takes the file at [path] in the repository, whose [bytes] the server just
  /// got without the [queue]. [fingerprint] is that of a text, `null` for an
  /// image.
  void takeSent(String path, Uint8List bytes, {String? fingerprint}) {
    final String key = _keyOf(pathOf(path));

    /// The queue already follows this text.
    if (queue.isTracked(path)) {
      _restoreFile(path, bytes);

      return;
    }

    _addListedFile(
      MPUnderockListedFile(
        path: path,
        size: bytes.length,
        modified: DateTime.now(),
        isEditable: fingerprint != null,
        fingerprint: fingerprint,
        bytes: (fingerprint == null) ? null : bytes,
      ),
    );
    _undated.add(key);

    /// A browser can't show the bytes of the other formats.
    if ((fingerprint == null) &&
        !mpUnderockConvertedImageExtensions.contains(_extensionOf(path))) {
      _sentImages[key] = bytes;
    }
  }

  /// Gives up the text of the file at [path] for the last one of the server
  /// Mapiah knew.
  void _takeLastKnown(String path) {
    final MPUnderockServerFile? server = queue.serverFileOf(path);

    /// Changed in an editor only.
    if (server == null) {
      return;
    }

    final MPUnderockContent? content = server.content;
    final String key = _keyOf(pathOf(path));

    queue.forget(path);
    _forget(key);

    if (!server.exists) {
      return;
    }

    _addListedFile(
      MPUnderockListedFile(
        path: path,
        size: content?.bytes.length ?? 0,
        modified: DateTime.now(),
        isEditable: true,
        fingerprint: content?.fingerprint,
        bytes: content?.bytes,
      ),
    );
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

  /// Reads [files], a few at a time, and gives each content to [onRead],
  /// `null` for a file deleted since the list. Returns the first failure that
  /// is not about one file only.
  Future<MPUnderockResult<void>?> _readTexts(
    Iterable<MPUnderockListedFile> files, {
    required void Function(
      MPUnderockListedFile file,
      MPUnderockContent? content,
    )
    onRead,
  }) async {
    final Iterator<MPUnderockListedFile> waiting = files.toList().iterator;
    MPUnderockResult<void>? failure;

    Future<void> readInTurn() async {
      while ((failure == null) && waiting.moveNext()) {
        failure ??= await _readText(waiting.current, onRead: onRead);
      }
    }

    await Future.wait(<Future<void>>[
      for (int i = 0; i < mpUnderockMaxParallelRequests; i++) readInTurn(),
    ]);

    return failure;
  }

  /// Reads [file]. A refusal of this file only, other than its absence, leaves
  /// it not loaded: opening it fails, not the whole project.
  Future<MPUnderockResult<void>?> _readText(
    MPUnderockListedFile file, {
    required void Function(
      MPUnderockListedFile file,
      MPUnderockContent? content,
    )
    onRead,
  }) async {
    switch (await _client.readBytes(file.path)) {
      case MPUnderockData<MPUnderockContent>(
        value: final MPUnderockContent content,
      ):
        onRead(file, content);

        return null;
      case MPUnderockRefusal<MPUnderockContent>(
        status: MPUnderockRefusal.notFound,
      ):
        onRead(file, null);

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
    _undated.remove(key);
    _sentImages.remove(key);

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
    MPUnderockResult<MPUnderockContent> result;
    int refreshCount;

    do {
      refreshCount = _refreshCount;
      result = await _client.readBytes(serverPathOf(path));
    } while ((refreshCount != _refreshCount) && _isUnloaded(key));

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
    final String key = _keyOf(path);

    if (_isImage(path) || _readOnly.contains(key) || _refreshed.contains(key)) {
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
      final Uint8List? sent = _sentImages.remove(_keyOf(path));

      if (sent != null) {
        return sent;
      }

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
