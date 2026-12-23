// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_draft_saver.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_image_name.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:mobx/mobx.dart';

/// Why an image is not in the draft.
class MPUnderockImageProblem {
  final MPUnderockImageProblemKind kind;

  /// The name of the file, when it says the problem or the next name.
  final String? fileName;

  /// The name of the person who changes the file now, when it is known.
  final String? holder;

  /// What the server or the network said, `null` when there is nothing.
  final String? detail;

  const MPUnderockImageProblem(
    this.kind, {
    this.fileName,
    this.holder,
    this.detail,
  });
}

/// An image of the person on its way to the draft. [send] can be called
/// again after a problem.
class MPUnderockImageUpload {
  final MPUnderockClient _client;

  final MPUnderockFileSystem _fileSystem;

  final MPUnderockDraftSaver _saver;

  /// The name of the file on the computer of the person.
  final String fileName;

  final Uint8List bytes;

  /// The path of the folder of the image, in the repository.
  final String folder;

  /// Added to the name when another image has it.
  int? _number;

  final Observable<bool> _isSending = Observable<bool>(false);

  final Observable<bool> _isSent = Observable<bool>(false);

  MPUnderockImageUpload({
    required MPUnderockClient client,
    required MPUnderockFileSystem fileSystem,
    required MPUnderockDraftSaver saver,
    required this.fileName,
    required this.bytes,
    required this.folder,
  }) : _client = client,
       _fileSystem = fileSystem,
       _saver = saver;

  /// The name of the image in the draft.
  String get name => MPUnderockImageName.of(fileName, number: _number);

  /// The path of the image in the repository.
  String get path => '$folder/$name';

  bool get _isSketch =>
      MPUnderockImageName.extensionOf(fileName) == mpUnderockSketchExtension;

  /// Whether a request is under way. Observable.
  bool get isSending => _isSending.value;

  /// Whether the image is in the draft. Observable.
  bool get isSent => _isSent.value;

  /// Takes another name, as the server has another file at [path].
  void takeFreeName() {
    int number = _number ?? 1;

    do {
      number++;
      _number = number;
    } while (_fileSystem.fileExistsSync(_fileSystem.pathOf(path)));
  }

  /// Sends the image, and makes Mapiah know it once the server has it. It
  /// never throws. Returns why it is not in the draft, `null` when it is. It
  /// gives up when [cancelled] completes: the server may have it all the same.
  Future<MPUnderockImageProblem?> send({
    required Future<void> cancelled,
  }) async {
    runInAction(() => _isSending.value = true);

    try {
      final MPUnderockResult<String?> result = _isSketch
          ? await _sendSketch(cancelled)
          : await _sendImage(cancelled);

      if (result is! MPUnderockData<String?>) {
        return _problemOf(result);
      }

      final String sentPath = path;

      /// Not while the files are read again: the list of the server may be
      /// older than the image.
      await _saver.runAlone(
        () async =>
            _fileSystem.takeSent(sentPath, bytes, fingerprint: result.value),
      );

      runInAction(() => _isSent.value = true);

      return null;
    } finally {
      runInAction(() => _isSending.value = false);
    }
  }

  /// An image has no fingerprint to keep.
  Future<MPUnderockResult<String?>> _sendImage(Future<void> cancelled) async =>
      switch (await _client.addImage(path, bytes, cancelled: cancelled)) {
        MPUnderockData<void>() => const MPUnderockData<String?>(null),
        final MPUnderockRefusal<void> refusal => refusal.cast<String?>(),
        final MPUnderockCut<void> cut => cut.cast<String?>(),
      };

  /// A sketch is a text, which the server creates only once: the same one may
  /// already be there, as after a cut (T-FIC-06).
  Future<MPUnderockResult<String?>> _sendSketch(Future<void> cancelled) async {
    final MPUnderockResult<String> created = await _client.create(
      path,
      bytes,
      timeout: mpUnderockUploadTimeout,
      cancelled: cancelled,
    );

    if ((created is! MPUnderockRefusal<String>) ||
        (created.code != MPUnderockRefusal.fileExistsCode)) {
      return created;
    }

    final MPUnderockResult<MPUnderockContent> read = await _client.readBytes(
      path,
    );

    return switch (read) {
      MPUnderockData<MPUnderockContent>(
        value: final MPUnderockContent content,
      ) =>
        const ListEquality<int>().equals(content.bytes, bytes)
            ? MPUnderockData<String?>(content.fingerprint)
            : created,

      /// A folder may have the name.
      final MPUnderockRefusal<MPUnderockContent> refusal =>
        (refusal.status == MPUnderockRefusal.notFound)
            ? created
            : refusal.cast<String?>(),
      final MPUnderockCut<MPUnderockContent> cut => cut.cast<String?>(),
    };
  }

  MPUnderockImageProblem _problemOf(MPUnderockResult<String?> result) {
    final MPUnderockImageProblemKind kind = switch (result) {
      MPUnderockRefusal<String?>(status: MPUnderockRefusal.unauthorized) =>
        MPUnderockImageProblemKind.sessionExpired,
      MPUnderockRefusal<String?>(code: final String code) => switch (code) {
        MPUnderockRefusal.noRightCode => MPUnderockImageProblemKind.noRight,
        MPUnderockRefusal.imageExistsCode || MPUnderockRefusal.fileExistsCode =>
          MPUnderockImageProblemKind.nameTaken,
        MPUnderockRefusal.fileReservedCode =>
          MPUnderockImageProblemKind.reserved,
        MPUnderockRefusal.updatingCode => MPUnderockImageProblemKind.updating,
        MPUnderockRefusal.imageTooBigCode => MPUnderockImageProblemKind.tooBig,
        MPUnderockRefusal.fileTooBigCode =>
          MPUnderockImageProblemKind.sketchTooBig,
        MPUnderockRefusal.wrongImageFormatCode =>
          MPUnderockImageProblemKind.wrongContent,
        MPUnderockRefusal.imageUnreadableCode ||
        MPUnderockRefusal.binaryTextCode =>
          MPUnderockImageProblemKind.unreadable,
        MPUnderockRefusal.fileIgnoredCode ||
        MPUnderockRefusal.fileProtectedCode =>
          MPUnderockImageProblemKind.placeRefused,
        _ =>
          (result.status == MPUnderockRefusal.notFound)
              ? MPUnderockImageProblemKind.noDraft
              : MPUnderockImageProblemKind.serverTrouble,
      },
      MPUnderockRefusal<String?>(status: MPUnderockRefusal.payloadTooLarge) =>
        MPUnderockImageProblemKind.tooBig,
      MPUnderockRefusal<String?>() => MPUnderockImageProblemKind.serverTrouble,
      _ => MPUnderockImageProblemKind.noAnswer,
    };

    return MPUnderockImageProblem(
      kind,
      fileName: name,
      holder: (result is MPUnderockRefusal<String?>) ? result.holder : null,
      detail: MPUnderockMessages.detailOf(result),
    );
  }
}
