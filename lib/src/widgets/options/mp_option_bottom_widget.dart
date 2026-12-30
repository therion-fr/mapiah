// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/widgets/mp_dialog_bottom_widget.dart';
import 'package:mapiah/src/widgets/mp_dialog_buttons_widget.dart';
import 'package:material_ui/material_ui.dart';

/// OK and Cancel below the content of an option window that scrolls: they are
/// always in view, one below the other where they lack room.
class MPOptionBottomWidget extends StatelessWidget {
  /// What OK does, `null` while it can't be pressed.
  final VoidCallback? onPressedOk;
  final VoidCallback onPressedCancel;

  const MPOptionBottomWidget({
    super.key,
    required this.onPressedOk,
    required this.onPressedCancel,
  });

  @override
  Widget build(BuildContext context) {
    return MPDialogBottomWidget(
      child: MPDialogButtonsWidget.okCancel(
        onPressedOk: onPressedOk,
        onPressedCancel: onPressedCancel,
      ),
    );
  }
}
