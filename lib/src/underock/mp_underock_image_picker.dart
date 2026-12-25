// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:mapiah/src/auxiliary/mp_dialog_aux.dart';
import 'package:mapiah/src/auxiliary/mp_image_picker.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/elements/xvi/xvi_file.dart';
import 'package:mapiah/src/mp_file_read_write/xvi_file_parser.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_draft_saver.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_image_dialog.dart';
import 'package:mapiah/src/underock/mp_underock_image_name.dart';
import 'package:mapiah/src/underock/mp_underock_image_upload.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:mapiah/src/underock/mp_underock_notice.dart';
import 'package:mobx/mobx.dart';

/// Picks an image of the computer of the person and sends it to the draft,
/// in the folder [mpUnderockImageFolder] beside the drawing. The drawing gets
/// its line, or the scrap its sketch, only once the server has the image.
/// Undoing takes that away; the image stays in the draft, where another
/// drawing may use it.
class MPUnderockImagePicker implements MPImagePicker {
  static final PickImageFileReturn _nothing = PickImageFileReturn(
    type: PickImageFileReturnType.empty,
  );

  final MPUnderockClient _client;

  final MPUnderockFileSystem _fileSystem;

  final MPUnderockDraftSaver _saver;

  /// The last image sent.
  final Observable<MPUnderockImageUpload?> _upload =
      Observable<MPUnderockImageUpload?>(null);

  /// The drawing that gets the line of the last image.
  final Observable<TH2FileEditController?> _target =
      Observable<TH2FileEditController?>(null);

  MPUnderockImagePicker({
    required MPUnderockClient client,
    required MPUnderockFileSystem fileSystem,
    required MPUnderockDraftSaver saver,
  }) : _client = client,
       _fileSystem = fileSystem,
       _saver = saver;

  /// The path in the repository of the image on its way, `null` without one.
  /// Observable.
  String? get sendingPath {
    final MPUnderockImageUpload? upload = _upload.value;

    return (upload?.isSending ?? false) ? upload!.path : null;
  }

  /// Whether a drawing gets a line now. It waits while nobody can change the
  /// files, so the shell must not wait for it.
  bool get _isInserting =>
      !_saver.isReadOnly &&
      (_upload.value?.isSent ?? false) &&
      (_target.value?.isOperationBusy ?? false);

  /// Whether an image is on its way, or a drawing gets its line. Observable.
  bool get isBusy => (sendingPath != null) || _isInserting;

  /// Waits until [isBusy] is false, [timeout] at most. Returns whether it is.
  Future<bool> settle({required Duration timeout}) async {
    try {
      await asyncWhen((_) => !isBusy).timeout(timeout);
    } on TimeoutException {
      return false;
    }

    return true;
  }

  @override
  Future<PickImageFileReturn> pickImage(
    BuildContext context, {
    required TH2FileEditController drawing,
  }) => _pickAndSend(drawing, takesXVI: true);

  @override
  Future<String?> pickSketch(
    BuildContext context, {
    required TH2FileEditController drawing,
  }) async => (await _pickAndSend(drawing, takesXVI: false)).filename;

  /// With [takesXVI], the image can be a sketch of Therion.
  Future<PickImageFileReturn> _pickAndSend(
    TH2FileEditController drawing, {
    required bool takesXVI,
  }) async {
    if (drawing.th2File.isNewFile) {
      return _explain(MPUnderockImageProblemKind.unnamedDrawing);
    }

    final PlatformFile? picked;

    try {
      picked = await FilePicker.pickFile(
        dialogTitle: MPLocator().appLocalizations.th2FilePickSelectImageFile,
        type: FileType.custom,
        allowedExtensions: MPDialogAux.getMulticaseList(<String>[
          ...mpUnderockImageExtensions,
          if (takesXVI) mpUnderockSketchExtension,
        ]).toList(),
      );
    } on Object catch (error, stackTrace) {
      unawaited(
        MPDialogAux.showFilePickerErrorDialog(
          'Error picking an image',
          error,
          stackTrace,
        ),
      );

      return _nothing;
    }

    return (picked == null)
        ? _nothing
        : await _add(picked, drawing, takesXVI: takesXVI);
  }

  static Future<PickImageFileReturn> _explain(
    MPUnderockImageProblemKind kind, {
    String? fileName,
    String? detail,
  }) async {
    await MPUnderockImageDialog.explain(
      MPUnderockImageProblem(kind, fileName: fileName, detail: detail),
    );

    return _nothing;
  }

  Future<PickImageFileReturn> _add(
    PlatformFile picked,
    TH2FileEditController drawing, {
    required bool takesXVI,
  }) async {
    final String extension = MPUnderockImageName.extensionOf(picked.name);
    final bool isSketch = extension == mpUnderockSketchExtension;

    /// Some browsers let the person choose any file.
    if (isSketch && !takesXVI) {
      return _explain(MPUnderockImageProblemKind.xviUnderScrap);
    }

    if (!isSketch && !mpUnderockImageExtensions.contains(extension)) {
      return _explain(
        MPUnderockImageProblemKind.wrongFormat,
        fileName: picked.name,
      );
    }

    final Uint8List bytes;

    try {
      final int size = await picked.length() ?? 0;

      if (size >
          (isSketch ? mpUnderockMaxTextBytes : mpUnderockMaxImageBytes)) {
        return await _explain(
          isSketch
              ? MPUnderockImageProblemKind.sketchTooBig
              : MPUnderockImageProblemKind.tooBig,
        );
      }

      bytes = await picked.readAsBytes();
    } on Object catch (error) {
      return _explain(
        MPUnderockImageProblemKind.fileUnreadable,
        detail: '$error',
      );
    }

    XVIFile? sketch;

    if (isSketch) {
      final (XVIFile? parsed, bool isSuccessful, List<String> errors) =
          await XVIFileParser.parseInBackground(picked.name, fileBytes: bytes);

      if (!isSuccessful || errors.isNotEmpty || (parsed == null)) {
        return _explain(
          MPUnderockImageProblemKind.sketchUnreadable,
          detail: errors.firstOrNull,
        );
      }

      sketch = parsed;
    } else if (!mpUnderockConvertedImageExtensions.contains(extension) &&
        !await _canShow(bytes)) {
      return _explain(MPUnderockImageProblemKind.unreadable);
    }

    final MPUnderockImageUpload upload = MPUnderockImageUpload(
      client: _client,
      fileSystem: _fileSystem,
      saver: _saver,
      fileName: picked.name,
      bytes: bytes,
      folder: _folderOf(drawing),
    );

    runInAction(() {
      _upload.value = upload;
      _target.value = drawing;
    });

    switch (await MPUnderockImageDialog.send(upload)) {
      case MPUnderockImageOutcome.sent:
        break;
      case MPUnderockImageOutcome.cancelled:
        MPUnderockNotice.show(MPUnderockMessages.sendingCancelled);

        return _nothing;
      case MPUnderockImageOutcome.refused:
        return _nothing;
    }

    /// The shell made the files read-only meanwhile: the line waits.
    await asyncWhen((_) => !_saver.isReadOnly);

    final String filename = _fileSystem.pathOf(upload.path);

    if (drawing.isDisposed || !_fileSystem.fileExistsSync(filename)) {
      MPUnderockNotice.show(
        drawing.isDisposed
            ? MPUnderockMessages.drawingClosed(upload.name)
            : MPUnderockMessages.imageGone(upload.name),
      );
      _forgetUpload();

      return _nothing;
    }

    unawaited(_watchInsertion(drawing, upload.name));

    return PickImageFileReturn(
      type: isSketch
          ? PickImageFileReturnType.xviFile
          : PickImageFileReturnType.rasterImage,
      xviFile: sketch,
      filename: filename,
    );
  }

  /// Says it when [drawing] leaves before it has the line of the image [name]:
  /// the files can be read again at that very moment.
  /// Then forgets the image: the drawing is busy again as soon as the person
  /// chooses another one.
  Future<void> _watchInsertion(
    TH2FileEditController drawing,
    String name,
  ) async {
    await asyncWhen((_) => !drawing.isOperationBusy);

    if (drawing.isDisposed) {
      MPUnderockNotice.show(MPUnderockMessages.drawingClosed(name));
    }

    _forgetUpload();
  }

  void _forgetUpload() => runInAction(() {
    _upload.value = null;
    _target.value = null;
  });

  /// The path in the repository of the folder of the images of [drawing].
  String _folderOf(TH2FileEditController drawing) {
    final String path = _fileSystem.serverPathOf(drawing.th2File.filename);
    final int slash = path.lastIndexOf('/');

    return '${path.substring(0, slash + 1)}$mpUnderockImageFolder';
  }

  /// Whether the browser can show the image [bytes].
  static Future<bool> _canShow(Uint8List bytes) async {
    try {
      final ui.Codec codec = await ui.instantiateImageCodec(bytes);
      final ui.FrameInfo frame = await codec.getNextFrame();

      frame.image.dispose();
      codec.dispose();

      return true;
    } on Object {
      return false;
    }
  }
}
