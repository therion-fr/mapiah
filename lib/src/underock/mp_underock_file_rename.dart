// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';

import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/elements/th_project/th_config_file_node.dart';
import 'package:mapiah/src/underock/mp_underock_busy_route.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_draft_saver.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:mapiah/src/underock/mp_underock_notice.dart';
import 'package:mapiah/src/underock/mp_underock_reload.dart';

/// Renames a file of the draft from the project tree. The server corrects the
/// lines that name it. A message then says what changed, and can undo it.
class MPUnderockFileRename {
  /// The most bytes a name can have on the server, with its extension.
  static const int _maxNameLength = 245;

  final MPUnderockClient _client;

  final MPUnderockFileSystem _fileSystem;

  final MPUnderockDraftSaver _saver;

  final MPUnderockReload _reload;

  /// Whether a file is being renamed.
  bool _isRunning = false;

  MPUnderockFileRename({
    required MPUnderockClient client,
    required MPUnderockFileSystem fileSystem,
    required MPUnderockDraftSaver saver,
    required MPUnderockReload reload,
  }) : _client = client,
       _fileSystem = fileSystem,
       _saver = saver,
       _reload = reload;

  /// Whether the file at [path] can have another name: not a configuration
  /// file, which is where the project starts.
  bool canRename(String path) {
    final String name = _fileSystem.context.basename(path).toLowerCase();

    return _fileSystem.fileExistsSync(path) &&
        !name.startsWith(mpTherionConfigFileName) &&
        !name.endsWith(mpTherionConfigFileExtension) &&
        (MPLocator().thProjectController.nodeByCanonicalPath(path)
            is! THConfigFileNode);
  }

  /// Gives the file at [path] the name [name], without its extension. Returns
  /// why it can't, or `null` when it is done.
  Future<String?> rename(String path, String name) async {
    final String extension = _fileSystem.context.extension(path);
    final String trimmed = name.trim();
    final String newName = trimmed.endsWith(extension)
        ? trimmed
        : '$trimmed$extension';
    final String? problem = _problemOfName(newName, extension: extension);

    if (problem != null) {
      return problem;
    }

    final String from = _fileSystem.serverPathOf(path);
    final int nameStart = from.lastIndexOf('/') + 1;

    return _run(from: from, to: '${from.substring(0, nameStart)}$newName');
  }

  static String? _problemOfName(String name, {required String extension}) {
    if (name == extension) {
      return MPUnderockMessages.renameNoName;
    }

    if (name.startsWith('.')) {
      return MPUnderockMessages.renameHiddenName;
    }

    if (name.contains(RegExp(r'[/\\\x00-\x1f\x7f]'))) {
      return MPUnderockMessages.renameWrongCharacter;
    }

    return (utf8.encode(name).length > _maxNameLength)
        ? MPUnderockMessages.renameNameTooLong
        : null;
  }

  /// Renames the file at [from] to [to], paths in the repository, while the
  /// person can't change anything.
  Future<String?> _run({
    required String from,
    required String to,
    bool isUndo = false,
  }) async {
    if (from == to) {
      return null;
    }

    if (_isRunning) {
      return MPUnderockMessages.renameBusy;
    }

    if (_fileSystem.fileExistsSync(_fileSystem.pathOf(to))) {
      return MPUnderockMessages.renameNameTaken(to.split('/').last);
    }

    _isRunning = true;

    try {
      return await MPUnderockBusyRoute.during(
        () => _move(from: from, to: to, isUndo: isUndo),
        message: MPUnderockMessages.renaming,
      );
    } on Object catch (error, stackTrace) {
      MPLocator().mpLog.e(
        'Could not rename $from',
        error: error,
        stackTrace: stackTrace,
      );

      return MPUnderockMessages.renameNotShown;
    } finally {
      _isRunning = false;
    }
  }

  Future<String?> _move({
    required String from,
    required String to,
    required bool isUndo,
  }) async {
    /// As before a compilation: the person may have logged in again.
    _fileSystem.queue.resume();

    final MPUnderockSaveReport report = await _saver.saveAll();
    final List<MPUnderockUnsavedFile> unsaved = report.unsaved
        .where(
          (MPUnderockUnsavedFile file) =>
              file.reason != MPUnderockUnsavedReason.unnamed,
        )
        .toList();

    if (unsaved.isNotEmpty) {
      return MPUnderockMessages.renameUnsaved(
        unsaved,
        stopReason: report.stopReason,
      );
    }

    final String? fingerprint = _fileSystem.knownFingerprintOf(from);

    if (fingerprint == null) {
      return MPUnderockMessages.renameRefused(
        const MPUnderockRefusal<int>(status: MPUnderockRefusal.notFound),
        name: to.split('/').last,
      );
    }

    final bool hasOptionWithOK =
        MPLocator().mpGeneralController
            .getTH2FileEditControllerIfExists(_fileSystem.pathOf(from))
            ?.overlayWindowController
            .isOptionWithOKShown ??
        false;
    final MPUnderockMove move = await _reload.move(
      from: from,
      to: to,
      request: () => _client.move(from, to, fingerprint: fingerprint),
    );
    final MPUnderockResult<int> result = move.result;

    if (!move.isShown) {
      return (result is MPUnderockData<int>)
          ? MPUnderockMessages.renameNotShown
          : MPUnderockMessages.renameRefused(result, name: to.split('/').last);
    }

    MPUnderockNotice.show(
      <String>[
        MPUnderockMessages.renamed(
          from: from.split('/').last,
          to: to.split('/').last,
          fixedLines: (result is MPUnderockData<int>) ? result.value : 0,
        ),

        /// In this message, as it takes the place of the one before.
        if (hasOptionWithOK)
          MPLocator().appLocalizations.optionNotAppliedDrawingReadAgain,
      ].join('\n\n'),
      actionLabel: isUndo ? null : MPUnderockMessages.undoRename,
      onAction: isUndo ? null : () => unawaited(_undo(from: from, to: to)),
    );

    return null;
  }

  Future<void> _undo({required String from, required String to}) async {
    final String? problem = await _run(from: to, to: from, isUndo: true);

    if (problem != null) {
      MPUnderockNotice.show(problem);
    }
  }
}
