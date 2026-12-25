// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/th_text_save_failure.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Says, above the text or the drawing of a tab, that its file is not saved,
/// why, and what to do. It shows nothing while
/// [THTextSaveFailureOwner.saveFailure] is null.
///
/// It takes at most [maxHeight]: a long message scrolls, and the button stays
/// in view.
class THTextSaveFailureBannerWidget extends StatelessWidget {
  final THTextSaveFailureOwner controller;

  final double maxHeight;

  const THTextSaveFailureBannerWidget({
    super.key,
    required this.controller,
    required this.maxHeight,
  });

  @override
  Widget build(BuildContext context) {
    return Observer(
      builder: (BuildContext context) {
        final THTextSaveFailure? failure = controller.saveFailure;

        if (failure == null) {
          return const SizedBox.shrink();
        }

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Material(
            key: const ValueKey<String>('THTextSaveFailureBannerWidget|Banner'),
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Flexible(child: _buildMessage(context, failure)),
                ?_buildButton(failure),
                const Divider(height: 1),
              ],
            ),
          ),
        );
      },
    );
  }

  /// What a screen reader says as soon as it appears.
  Widget _buildMessage(BuildContext context, THTextSaveFailure failure) {
    final ThemeData theme = Theme.of(context);
    final TextStyle? textStyle = theme.textTheme.bodyLarge?.copyWith(
      fontSize: mpTextSaveFailureFontSize,
    );
    final String? detail = failure.detail;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(mpTextSaveFailurePadding),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(Icons.error_outline, color: theme.colorScheme.error),
            const SizedBox(width: mpTextSaveFailurePadding),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(_messageOf(failure), style: textStyle),
                  if (detail != null)
                    Text(
                      MPLocator().appLocalizations.textSaveFailedDetail(detail),
                      style: textStyle?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _messageOf(THTextSaveFailure failure) {
    final AppLocalizations appLocalizations = MPLocator().appLocalizations;
    final String fileName = p.basename(failure.path);

    return switch (failure.cause) {
      THTextSaveFailureCause.encoding =>
        appLocalizations.textSaveFailedEncoding(
          fileName,
          failure.unencodable!.label,
          failure.unencodable!.line,
          failure.encodingName!,
        ),
      THTextSaveFailureCause.write => appLocalizations.textSaveFailedWrite(
        fileName,
      ),
      THTextSaveFailureCause.divergedCopy =>
        appLocalizations.thProjectSaveDivergedCopy(failure.path),
      THTextSaveFailureCause.destinationCollision =>
        appLocalizations.textSaveFailedDestination(fileName),
      THTextSaveFailureCause.other => appLocalizations.textSaveFailedOther(
        fileName,
      ),
      THTextSaveFailureCause.otherInDrawing =>
        appLocalizations.th2SaveFailedOther(fileName),
    };
  }

  /// _Go to the line_ for a character to replace; _Close_ when a failed _Save
  /// as…_ leaves nothing to save, so nothing else would hide the banner.
  Widget? _buildButton(THTextSaveFailure failure) {
    final AppLocalizations appLocalizations = MPLocator().appLocalizations;
    final bool goesToLine = failure.cause == THTextSaveFailureCause.encoding;

    if (!goesToLine && !controller.canDismissSaveFailure) {
      return null;
    }

    return Padding(
      padding: const EdgeInsets.only(
        left: mpTextSaveFailurePadding,
        right: mpTextSaveFailurePadding,
        bottom: mpTextSaveFailurePadding,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: OutlinedButton(
          key: const ValueKey<String>('THTextSaveFailureBannerWidget|Button'),
          style: OutlinedButton.styleFrom(
            minimumSize: mpTextSaveFailureButtonSize,

            /// A desktop makes it smaller otherwise.
            visualDensity: VisualDensity.standard,
            textStyle: const TextStyle(fontSize: mpTextSaveFailureFontSize),
          ),
          onPressed: goesToLine
              ? controller.revealUnencodableCharacter
              : controller.dismissSaveFailure,
          child: Text(
            goesToLine
                ? appLocalizations.textSaveFailedGoToLine
                : appLocalizations.buttonClose,
          ),
        ),
      ),
    );
  }
}
