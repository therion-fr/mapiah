// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/widgets/mp_dialog_bottom_widget.dart';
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
    final AppLocalizations appLocalizations = MPLocator().appLocalizations;

    return MPDialogBottomWidget(
      /// Not a `Wrap`, whose width to fit leaves out the space between OK and
      /// Cancel: they would never be side by side in a window that fits them.
      child: OverflowBar(
        alignment: MainAxisAlignment.start,
        spacing: mpButtonSpace,
        overflowSpacing: mpButtonSpace,
        children: <Widget>[
          ElevatedButton(
            onPressed: onPressedOk,
            style: ElevatedButton.styleFrom(
              elevation: (onPressedOk == null) ? 0.0 : null,
            ),
            child: Text(appLocalizations.mpButtonOK),
          ),
          ElevatedButton(
            onPressed: onPressedCancel,
            child: Text(appLocalizations.mpButtonCancel),
          ),
        ],
      ),
    );
  }
}
