// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/widgets.dart';
import 'package:mapiah/src/auxiliary/mp_dialog_aux.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';

/// What lets the user choose the image to add to a drawing.
/// `MPLocator.mpImagePicker` holds the one in use.
abstract interface class MPImagePicker {
  /// Asks the user for an image and makes sure that [drawing] can show it.
  /// The result is empty when there is nothing to add: the user knows why.
  Future<PickImageFileReturn> pickImage(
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
}
