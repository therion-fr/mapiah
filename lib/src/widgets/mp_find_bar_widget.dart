// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mapiah/src/auxiliary/mp_shortcut.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/mp_find_controller.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/widgets/mp_bar_icons_widget.dart';
import 'package:mapiah/src/widgets/mp_bar_metrics.dart';
import 'package:material_ui/material_ui.dart';

/// The row of a find bar: the find field, the count of matches and the buttons.
/// Used by the text editors and the help pages.
class MPFindBarWidget extends StatefulWidget {
  /// The start of the keys of the field and the buttons.
  final String keyPrefix;

  /// What goes before the find field, if anything.
  final Widget? leading;
  final MPFindController find;
  final TextEditingController textController;
  final FocusNode focusNode;
  final TapRegionCallback onTapOutside;

  /// Replaces what Enter does to the focus, which by default leaves the field.
  final VoidCallback? onEditingComplete;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onClose;

  const MPFindBarWidget({
    super.key,
    required this.keyPrefix,
    this.leading,
    required this.find,
    required this.textController,
    required this.focusNode,
    required this.onTapOutside,
    this.onEditingComplete,
    required this.onNext,
    required this.onPrevious,
    required this.onClose,
  });

  /// Whether the buttons of a find bar [width] pixels wide go below its field:
  /// only with a text above 100 %, when the field would lack room beside them.
  static bool areActionsBelow(MPBarMetrics metrics, double width) =>
      metrics.isEnlarged && (width < _rowMinWidth(metrics));

  /// The narrowest find bar whose field keeps enough room beside the buttons.
  static double _rowMinWidth(MPBarMetrics metrics) =>
      (mpTextEditorFindBarButtonCount * metrics.iconButtonSize) +
      ((mpTextEditorFindMatchCountWidth + mpTextEditorFindFieldMinWidth) *
          metrics.scale);

  static Widget actionsBelow(List<Widget> actions) => Wrap(
    alignment: WrapAlignment.end,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: actions,
  );

  @override
  State<MPFindBarWidget> createState() => _MPFindBarWidgetState();
}

class _MPFindBarWidgetState extends State<MPFindBarWidget> {
  /// Keeps the state of the field when its row changes.
  final GlobalKey _fieldKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final String keyPrefix = widget.keyPrefix;
    final MPFindController find = widget.find;
    final AppLocalizations appLocalizations = AppLocalizations.of(context);

    final MPBarMetrics metrics = MPBarMetrics.of(context);
    final Widget? leading = widget.leading;
    final Widget field = KeyedSubtree(
      key: _fieldKey,
      child: TextField(
        key: ValueKey<String>('$keyPrefix|FindField'),
        controller: widget.textController,
        focusNode: widget.focusNode,
        onTapOutside: widget.onTapOutside,
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          hintText: appLocalizations.textEditorFindHint,
        ),
        onEditingComplete: widget.onEditingComplete,
        onSubmitted: (_) => widget.onNext(),
      ),
    );
    final List<Widget> actions = <Widget>[
      Observer(
        builder: (_) => Text(
          key: ValueKey<String>('$keyPrefix|FindMatchCountLabel'),
          appLocalizations.textEditorFindMatchCount(
            (find.activeMatchIndex ?? -1) + 1,
            find.findMatches.length,
          ),
        ),
      ),
      Observer(
        builder: (BuildContext context) => IconButton(
          key: ValueKey<String>('$keyPrefix|FindCaseSensitiveToggle'),
          icon: Icon(
            Icons.text_fields,
            color: find.findCaseSensitive
                ? Theme.of(context).colorScheme.primary
                : null,
          ),
          tooltip: appLocalizations.textEditorFindCaseSensitiveTooltip,
          onPressed: () => find.setFindCaseSensitive(!find.findCaseSensitive),
        ),
      ),
      IconButton(
        key: ValueKey<String>('$keyPrefix|FindPreviousButton'),
        icon: const Icon(Icons.keyboard_arrow_up),
        tooltip: MPShortcut.findPrevious.tooltip(
          appLocalizations.textEditorFindPreviousTooltip,
        ),
        onPressed: widget.onPrevious,
      ),
      IconButton(
        key: ValueKey<String>('$keyPrefix|FindNextButton'),
        icon: const Icon(Icons.keyboard_arrow_down),
        tooltip: MPShortcut.findNext.tooltip(
          appLocalizations.textEditorFindNextTooltip,
        ),
        onPressed: widget.onNext,
      ),
      IconButton(
        key: ValueKey<String>('$keyPrefix|FindCloseButton'),
        icon: const Icon(Icons.close),
        tooltip: appLocalizations.textEditorFindCloseTooltip,
        onPressed: widget.onClose,
      ),
    ];

    return MPBarIconsWidget(
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool areActionsBelow = MPFindBarWidget.areActionsBelow(
            metrics,
            constraints.maxWidth,
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  ?leading,
                  Expanded(child: field),
                  if (!areActionsBelow) ...actions,
                ],
              ),
              if (areActionsBelow) MPFindBarWidget.actionsBelow(actions),
            ],
          );
        },
      ),
    );
  }
}
