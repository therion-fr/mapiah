// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:mapiah/src/auxiliary/mp_dialog_aux.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:path/path.dart' as p;

/// What lets the user choose the image to add to a drawing, or to one of its
/// scraps as a sketch.
/// `MPLocator.mpImagePicker` holds the one in use.
abstract interface class MPImagePicker {
  /// Asks the user for an image and makes sure that [drawing] can show it.
  /// The result is empty when there is nothing to add: the user knows why.
  Future<PickImageFileReturn> pickImage(
    BuildContext context, {
    required TH2FileEditController drawing,
  });

  /// Asks the user for the image of a sketch of a scrap of [drawing], and
  /// makes sure that Therion will find it. The result is its path, `null` when
  /// there is nothing to add: the user knows why.
  Future<String?> pickSketch(
    BuildContext context, {
    required TH2FileEditController drawing,
  });
}

/// Picks a file of this computer, which stays where it is.
class MPLocalImagePicker implements MPImagePicker {
  const MPLocalImagePicker();

  @override
  Future<PickImageFileReturn> pickImage(
    BuildContext context, {
    required TH2FileEditController drawing,
  }) => MPDialogAux.pickImageFile(context);

  @override
  Future<String?> pickSketch(
    BuildContext context, {
    required TH2FileEditController drawing,
  }) async {
    final MPLocator locator = MPLocator();
    final String? path;

    try {
      final PlatformFile? picked = await FilePicker.pickFile(
        dialogTitle: locator.appLocalizations.th2FilePickSelectImageFile,
        type: FileType.image,
        linuxOptions: const LinuxOptions(lockParentWindow: true),
        windowsOptions: const WindowsOptions(lockParentWindow: true),
        initialDirectory: await MPDialogAux.pickerInitialDirectory(),
      );

      path = picked?.path;
    } catch (e, st) {
      unawaited(
        MPDialogAux.showFilePickerErrorDialog(
          'Error picking sketch file',
          e,
          st,
        ),
      );

      return null;
    }

    if (path != null) {
      locator.mpGeneralController.lastAccessedDirectory = p.dirname(path);
    }

    return path;
  }
}
