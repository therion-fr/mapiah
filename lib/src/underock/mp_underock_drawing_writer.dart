// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/foundation.dart';
import 'package:mapiah/src/auxiliary/mp_encoding_aux.dart';
import 'package:mapiah/src/auxiliary/mp_file_system.dart';
import 'package:mapiah/src/auxiliary/th2_text_line_map.dart';
import 'package:mapiah/src/auxiliary/th2_text_validator.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th2_text_edit_controller.dart';
import 'package:mapiah/src/controllers/th_text_file_save_result.dart';
import 'package:mapiah/src/controllers/types/th2_edit_mode.dart';
import 'package:mapiah/src/exceptions/th2_unsupported_line_ending_exception.dart';
import 'package:mobx/mobx.dart';

/// What [MPUnderockDrawingWriter] wrote for a drawing.
@immutable
class _MPWrittenDrawing {
  /// The file as it was before the first write, `null` when there was none.
  final Uint8List? original;

  /// The elements of the lines of [original].
  final TH2TextLineMap? originalLineMap;

  /// The state of the drawing that is in the file.
  final Object state;

  /// The save the person asked for before the first write.
  final int diskTextRevision;

  const _MPWrittenDrawing({
    required this.original,
    required this.originalLineMap,
    required this.state,
    required this.diskTextRevision,
  });
}

/// Writes the `.th2` files without saving them as Ctrl+S does: the undo
/// history, the selection, the text and its cursor stay as they are.
///
/// For Mapiah, a drawing it wrote is thus still modified. This class knows
/// which changes are in the file.
class MPUnderockDrawingWriter {
  /// The state of a drawing without changes, or whose changes are all
  /// undone.
  static final Object _originalState = Object();

  final MPFileSystem _fileSystem;

  /// What is written, by [TH2FileEditController].
  final Expando<_MPWrittenDrawing> _written = Expando<_MPWrittenDrawing>();

  /// Stops waiting for the end of the text mode, by [TH2FileEditController].
  final Expando<ReactionDisposer> _lineMapWaits = Expando<ReactionDisposer>();

  /// Advances with each write, as [_written] is not observable.
  final Observable<int> _writeRevision = Observable<int>(0);

  MPUnderockDrawingWriter(this._fileSystem);

  /// What [controller] wrote since the last save the person asked for: after
  /// such a save, the file has another original.
  _MPWrittenDrawing? _writtenOf(TH2FileEditController controller) {
    _writeRevision.value;

    final _MPWrittenDrawing? written = _written[controller];

    return (written?.diskTextRevision == controller.diskTextRevision)
        ? written
        : null;
  }

  static TH2TextEditController? _modifiedTextOf(
    TH2FileEditController controller,
  ) {
    final TH2TextEditController? session = controller.textEditController;

    return (session?.isDirty ?? false) ? session : null;
  }

  /// Two equal states of a drawing have the same bytes. Observable in a MobX
  /// reaction.
  Object stateOf(TH2FileEditController controller) =>
      controller.hasUnsavedChanges
      ? (_modifiedTextOf(controller)?.content ?? controller.modelRevision)
      : _originalState;

  /// Whether the file is not the drawing as it is now: it lacks changes, or
  /// it has changes that are undone since. A file that is only open never is.
  /// Observable in a MobX reaction.
  bool isUnsaved(TH2FileEditController controller) =>
      stateOf(controller) != (_writtenOf(controller)?.state ?? _originalState);

  /// Writes the drawing of [controller] if [isUnsaved]. It throws when the
  /// file can't be written. The drawing then says why, in
  /// [TH2FileEditController.saveFailure].
  ///
  /// It gives [TH2FileSaveStatus.textHasProblems], and writes nothing, for a
  /// text Mapiah can't read or a character that the encoding of the file
  /// lacks, and [TH2FileSaveStatus.cancelled] when the text changed meanwhile.
  Future<TH2FileSaveStatus> write(TH2FileEditController controller) async {
    try {
      return await _writeUnsaved(controller);
    } catch (error) {
      controller.noteSaveFailure(error);
      rethrow;
    }
  }

  Future<TH2FileSaveStatus> _writeUnsaved(
    TH2FileEditController controller,
  ) async {
    if (!isUnsaved(controller)) {
      return TH2FileSaveStatus.alreadySaved;
    }

    if (writeOriginal(controller)) {
      return TH2FileSaveStatus.saved;
    }

    final TH2TextEditController? session = _modifiedTextOf(controller);

    if (session != null) {
      return _writeText(controller, session);
    }

    /// The file could not be read and its text is now corrected. Nothing can
    /// be undone, so a plain save loses nothing.
    if (controller.hasUnsavedBaseline &&
        !controller.hasUndo &&
        !controller.hasRedo &&
        !controller.isOperationBusy &&
        !(controller.textEditController?.isOpen ?? false)) {
      return controller.saveTH2File();
    }

    final Uint8List? bytes = controller.autosaveContent()?.bytes;

    if (bytes == null) {
      controller.noteSaveFailure(null);

      return controller.hasUnencodableCharacter
          ? TH2FileSaveStatus.textHasProblems
          : TH2FileSaveStatus.saveFailed;
    }

    _write(controller, bytes, lineMap: controller.savedLineMap());

    return TH2FileSaveStatus.saved;
  }

  /// Gives its first bytes back to a file whose changes are all undone.
  /// Returns whether it had to.
  bool writeOriginal(TH2FileEditController controller) {
    final _MPWrittenDrawing? written = _writtenOf(controller);

    if ((written == null) ||
        controller.hasUnsavedChanges ||
        !isUnsaved(controller)) {
      return false;
    }

    _write(controller, written.original, lineMap: written.originalLineMap);

    return true;
  }

  /// Writes the text as the person typed it.
  Future<TH2FileSaveStatus> _writeText(
    TH2FileEditController controller,
    TH2TextEditController session,
  ) async {
    final String content = session.content;
    final int sessionRevision = session.sessionRevision;
    final int diskTextRevision = controller.diskTextRevision;
    final TH2TextValidationResult result = await session.validationCache
        .validate(
          content,
          filename: controller.th2File.filename,
          th2FileMPID: controller.th2File.mpID,
          lineEnding: controller.th2File.lineEnding,
        );

    if (controller.isDisposed ||
        !session.isOpen ||
        (session.sessionRevision != sessionRevision) ||
        (session.content != content) ||
        (controller.diskTextRevision != diskTextRevision)) {
      return TH2FileSaveStatus.cancelled;
    }

    if (!result.isValid) {
      /// The markers of the text say its other problems.
      if (controller.hasUnencodableCharacter) {
        controller.noteSaveFailure(null);
      }

      return TH2FileSaveStatus.textHasProblems;
    }

    _write(
      controller,
      MPEncodingAux.encode(content, result.detachedFile.encoding),

      /// The elements of this text are not in the drawing yet.
      lineMap: null,
    );
    _mapLinesOnCanvas(controller, content);

    return TH2FileSaveStatus.saved;
  }

  /// Gives [text], which was just written, the elements of its lines once the
  /// person leaves the text mode: the drawing has them then. If the drawing
  /// writes itself in another way, no line has an element until it is written
  /// again.
  void _mapLinesOnCanvas(TH2FileEditController controller, String text) {
    final int diskTextRevision = controller.diskTextRevision;

    _lineMapWaits[controller] = when(
      (_) => controller.editMode != TH2EditMode.text,
      () {
        if (controller.isDisposed ||
            (controller.diskTextRevision != diskTextRevision)) {
          return;
        }

        try {
          final (String canvasText, TH2TextLineMap lineMap) = controller
              .serializeForTextMode();

          if (canvasText == text) {
            controller.setDiskLineMap(lineMap);
          }
        } on TH2UnsupportedLineEndingException {
          /// The lines of such a file have no elements.
        }
      },
    );
  }

  /// Writes [bytes], the drawing as it is now. `null` leaves the file as it
  /// is: it had no original. [lineMap] gives the elements of its lines.
  void _write(
    TH2FileEditController controller,
    Uint8List? bytes, {
    required TH2TextLineMap? lineMap,
  }) {
    _lineMapWaits[controller]?.call();
    _lineMapWaits[controller] = null;

    final String filename = controller.th2File.filename;
    final _MPWrittenDrawing? written = _writtenOf(controller);
    final Uint8List? original = (written != null)
        ? written.original
        : _fileSystem.fileExistsSync(filename)
        ? _fileSystem.readAsBytesSync(filename)
        : null;
    final TH2TextLineMap? originalLineMap = (written != null)
        ? written.originalLineMap
        : controller.diskLineMap;

    if (bytes != null) {
      _fileSystem.writeAsBytesSync(filename, bytes, flush: true);
    }

    controller
      ..setDiskLineMap(lineMap)
      ..noteFileWritten();

    _written[controller] = _MPWrittenDrawing(
      original: original,
      originalLineMap: originalLineMap,
      state: stateOf(controller),
      diskTextRevision: controller.diskTextRevision,
    );
    runInAction(() => _writeRevision.value++);
  }
}
