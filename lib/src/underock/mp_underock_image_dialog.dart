// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/underock/mp_underock_image_upload.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:material_ui/material_ui.dart';

/// How [MPUnderockImageDialog] ended.
enum MPUnderockImageOutcome {
  /// The image is in the draft.
  sent,

  /// The person gave up while the image was on its way: nobody knows whether
  /// the server has it.
  cancelled,

  /// The image is not in the draft, and the person knows why.
  refused,
}

/// Says that an image is on its way to the draft, then why it is not there
/// and what to do. It leaves by itself once the image is there.
class MPUnderockImageDialog extends StatefulWidget {
  static const double _textSize = 18;
  static const double _titleSize = 22;
  static const double _lineHeight = 1.5;
  static const double _gap = 16;
  static const double _maxWidth = 560;
  static const Size _buttonSize = Size(96, 48);

  /// How dark the window behind is, as for the other dialogs.
  static const double _scrimShare = 0.32;

  /// The image to send, `null` when [problem] says why it can't be.
  final MPUnderockImageUpload? upload;

  final MPUnderockImageProblem? problem;

  const MPUnderockImageDialog._({this.upload, this.problem});

  /// Sends [upload] in a dialog over the window on top.
  static Future<MPUnderockImageOutcome> send(
    MPUnderockImageUpload upload,
  ) async =>
      await _show(MPUnderockImageDialog._(upload: upload)) ??
      MPUnderockImageOutcome.cancelled;

  /// Says why an image is not sent at all.
  static Future<void> explain(MPUnderockImageProblem problem) =>
      _show(MPUnderockImageDialog._(problem: problem));

  static Future<MPUnderockImageOutcome?> _show(
    MPUnderockImageDialog dialog,
  ) async {
    final BuildContext? context = MPLocator()
        .mpGeneralController
        .activeWindow
        .navigatorKey
        .currentContext;

    if ((context == null) || !context.mounted) {
      return null;
    }

    final NavigatorState navigator = Navigator.of(context, rootNavigator: true);

    return navigator.push(
      _TopDialogRoute<MPUnderockImageOutcome>(
        context: context,
        themes: InheritedTheme.capture(from: context, to: navigator.context),
        barrierColor:
            DialogTheme.of(context).barrierColor ??
            Theme.of(context).colorScheme.scrim.withValues(alpha: _scrimShare),
        barrierDismissible: false,
        traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
        builder: (BuildContext _) => dialog,
      ),
    );
  }

  @override
  State<MPUnderockImageDialog> createState() => _MPUnderockImageDialogState();
}

class _MPUnderockImageDialogState extends State<MPUnderockImageDialog> {
  final Completer<void> _cancelled = Completer<void>();

  /// `null` while the image is on its way.
  MPUnderockImageProblem? _problem;

  @override
  void initState() {
    super.initState();
    _problem = widget.problem;

    if (_problem == null) {
      unawaited(_send());
    }
  }

  /// The image is not awaited any more: its request stops.
  @override
  void dispose() {
    _cancelled.complete();
    super.dispose();
  }

  Future<void> _send() async {
    final MPUnderockImageProblem? problem = await widget.upload!.send(
      cancelled: _cancelled.future,
    );

    if (!mounted) {
      return;
    }

    if (problem == null) {
      _close(MPUnderockImageOutcome.sent);
    } else {
      setState(() => _problem = problem);
    }
  }

  void _retry() {
    if (_problem!.kind == MPUnderockImageProblemKind.nameTaken) {
      widget.upload!.takeFreeName();
    }

    setState(() => _problem = null);
    unawaited(_send());
  }

  void _close(MPUnderockImageOutcome outcome) =>
      Navigator.of(context).pop(outcome);

  @override
  Widget build(BuildContext context) {
    const TextStyle textStyle = TextStyle(
      fontSize: MPUnderockImageDialog._textSize,
      height: MPUnderockImageDialog._lineHeight,
    );
    final MPUnderockImageProblem? problem = _problem;
    final String? retryLabel = ((problem == null) || (widget.upload == null))
        ? null
        : MPUnderockMessages.retryLabelOf(problem.kind);

    return AlertDialog(
      scrollable: true,
      constraints: const BoxConstraints(
        maxWidth: MPUnderockImageDialog._maxWidth,
      ),
      title: Text(
        (problem == null)
            ? MPUnderockMessages.sendingImageTitle
            : MPUnderockMessages.imageNotAddedTitle,
        style: const TextStyle(fontSize: MPUnderockImageDialog._titleSize),
      ),
      content: Semantics(
        liveRegion: true,
        container: true,
        child: (problem == null)
            ? _buildSending(textStyle)
            : Text(MPUnderockMessages.imageProblem(problem), style: textStyle),
      ),
      actions: <Widget>[
        if (problem == null)
          _button(
            MPUnderockMessages.cancelSending,
            textStyle,
            () => _close(MPUnderockImageOutcome.cancelled),
          )
        else ...<Widget>[
          _button(
            MPUnderockMessages.close,
            textStyle,
            () => _close(MPUnderockImageOutcome.refused),
            isMain: retryLabel == null,
          ),
          if (retryLabel != null)
            _button(retryLabel, textStyle, _retry, isMain: true),
        ],
      ],
    );
  }

  Widget _buildSending(TextStyle textStyle) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Text(
        MPUnderockMessages.sendingImage(
          name: widget.upload!.name,
          size: widget.upload!.bytes.length,
        ),
        style: textStyle,
      ),
      const SizedBox(height: MPUnderockImageDialog._gap),
      const LinearProgressIndicator(),
    ],
  );

  static Widget _button(
    String label,
    TextStyle textStyle,
    VoidCallback onPressed, {
    bool isMain = false,
  }) {
    final Widget text = Text(label, textAlign: TextAlign.center);

    return isMain
        ? FilledButton(
            key: ValueKey<String>(label),
            autofocus: true,
            style: FilledButton.styleFrom(
              minimumSize: MPUnderockImageDialog._buttonSize,

              /// A desktop makes it smaller otherwise.
              visualDensity: VisualDensity.standard,
              textStyle: textStyle,
            ),
            onPressed: onPressed,
            child: text,
          )
        : OutlinedButton(
            key: ValueKey<String>(label),
            style: OutlinedButton.styleFrom(
              minimumSize: MPUnderockImageDialog._buttonSize,
              visualDensity: VisualDensity.standard,
              textStyle: textStyle,
            ),
            onPressed: onPressed,
            child: text,
          );
  }
}

/// A dialog above the option windows of a drawing. These are in the overlay
/// without a route, and [Navigator] puts such entries above its routes each
/// time it arranges them: when a route comes, and again once its transition
/// ends. The person could then close the option during the sending.
class _TopDialogRoute<T> extends DialogRoute<T> {
  _TopDialogRoute({
    required super.context,
    required super.builder,
    super.themes,
    super.barrierColor,
    super.barrierDismissible,
    super.traversalEdgeBehavior,
  });

  @override
  TickerFuture didPush() {
    final TickerFuture transition = super.didPush();

    _raise();
    transition.whenCompleteOrCancel(_raise);

    return transition;
  }

  /// The route above left.
  @override
  void didPopNext(Route<dynamic> nextRoute) {
    super.didPopNext(nextRoute);
    _raise();
  }

  /// A route above left without a pop.
  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    super.didChangeNext(nextRoute);
    _raise();
  }

  /// Puts the dialog on top once [Navigator] has arranged its routes, before
  /// the next frame.
  void _raise() => scheduleMicrotask(() {
    if (!isCurrent) {
      return;
    }

    final OverlayState overlay = navigator!.overlay!;

    for (final OverlayEntry entry in overlayEntries) {
      entry.remove();
      overlay.insert(entry);
    }
  });
}
