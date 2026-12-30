// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Why an option window closed before its OK button was pressed.
enum MPOptionNotAppliedCause { drawingReadAgain, undoOrRedo }

/// Says that what was entered in an option window wasn't applied, at the
/// bottom of the window of the drawing. It stays longer than the other
/// messages, as it has several sentences, and has a button that closes it.
class MPOptionNotAppliedNotice {
  MPOptionNotAppliedNotice._();

  static void show({
    required String filename,
    required MPOptionNotAppliedCause cause,
  }) {
    final BuildContext? context = MPLocator().mpGeneralController
        .navigatorKeyForFile(filename)
        .currentContext;

    if ((context == null) || !context.mounted) {
      return;
    }

    final AppLocalizations appLocalizations = MPLocator().appLocalizations;
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
      context,
    );
    final ThemeData theme = Theme.of(context);
    final Color textColor = theme.colorScheme.onInverseSurface;
    final TextStyle textStyle = (theme.textTheme.bodyLarge ?? const TextStyle())
        .copyWith(fontSize: mpOptionNotAppliedNoticeFontSize, color: textColor);

    messenger?.showSnackBar(
      SnackBar(
        duration: mpOptionNotAppliedNoticeDuration,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            /// The text scrolls on a small screen with a large text, and the
            /// button stays in view.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight:
                    MediaQuery.sizeOf(context).height *
                    mpOptionNotAppliedNoticeMaxHeightShare,
              ),
              child: SingleChildScrollView(
                child: Text(switch (cause) {
                  MPOptionNotAppliedCause.drawingReadAgain =>
                    appLocalizations.optionNotAppliedDrawingReadAgain,
                  MPOptionNotAppliedCause.undoOrRedo =>
                    appLocalizations.optionNotAppliedUndoOrRedo,
                }, style: textStyle),
              ),
            ),
            const SizedBox(height: mpButtonSpace),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                /// The density of a desktop would take from the height.
                visualDensity: VisualDensity.standard,
                minimumSize: mpOptionNotAppliedNoticeButtonMinimumSize,
                foregroundColor: textColor,
                side: BorderSide(color: textColor),
                textStyle: textStyle,
              ),
              onPressed: messenger.hideCurrentSnackBar,
              child: Text(appLocalizations.buttonClose),
            ),
          ],
        ),
      ),
    );
  }
}
