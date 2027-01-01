// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:math' as math;

import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:material_ui/material_ui.dart';

/// The sizes of the project tree for the text size of the system or of the
/// page.
///
/// Up to 100 %, they are the fixed sizes of the tree. Above it, they follow
/// the text, and a name takes as many lines as it needs.
@immutable
class THProjectTreeMetrics {
  /// How many times larger than at 100 % the text is, never below 1.
  final double scale;

  const THProjectTreeMetrics({required this.scale});

  factory THProjectTreeMetrics.of(BuildContext context) {
    final double scaledFontSize = MediaQuery.textScalerOf(context)
        .scale(mpProjectTreeBaseFontSize);

    return THProjectTreeMetrics(
      scale: math.max(1, scaledFontSize / mpProjectTreeBaseFontSize),
    );
  }

  bool get isEnlarged => scale > 1;

  double get rowHeight => mpProjectTreeRowHeight * scale;

  double get iconSize => mpSmallIconSize * scale;

  double get statusDotSize => mpProjectTreeStatusDotSize * scale;

  /// One line up to 100 %, no limit above it.
  int? get nameMaxLines => isEnlarged ? null : 1;

  TextOverflow? get nameOverflow => isEnlarged ? null : TextOverflow.ellipsis;

  /// Above 100 %, keeps the lines of a name apart from those of the next row.
  EdgeInsets get namePadding => isEnlarged
      ? EdgeInsets.symmetric(vertical: mpProjectTreeRowGap * scale)
      : EdgeInsets.zero;

  /// The indent of a row at [depth] in a tree [width] pixels wide. An
  /// enlarged text keeps most of the width for the name.
  double indentFor(int depth, double width) {
    final double indent = depth * mpProjectTreeIndent;

    return isEnlarged
        ? math.min(indent, width * mpProjectTreeMaxIndentShare)
        : indent;
  }
}

/// The height of a project tree row: exactly [minHeight] up to 100 %. Above
/// it, at least [minHeight] times the scale of the text, and more when
/// [child] needs it.
class THProjectTreeRowBoxWidget extends StatelessWidget {
  /// The row's height at 100 %.
  final double minHeight;

  final Widget child;

  const THProjectTreeRowBoxWidget({
    super.key,
    this.minHeight = mpProjectTreeRowHeight,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final THProjectTreeMetrics metrics = THProjectTreeMetrics.of(context);

    return metrics.isEnlarged
        ? ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight * metrics.scale),
            child: child,
          )
        : SizedBox(height: minHeight, child: child);
  }
}

/// The layout every project tree row shares: the indent, [leading] (the
/// arrow and the icon), [name], then [trailing] (marks and buttons).
///
/// With an enlarged text in a narrow tree, [trailing] goes below the name.
class THProjectTreeRowShellWidget extends StatelessWidget {
  final int depth;

  final List<Widget> leading;

  final Widget name;

  final List<Widget> trailing;

  const THProjectTreeRowShellWidget({
    super.key,
    required this.depth,
    required this.leading,
    required this.name,
    this.trailing = const <Widget>[],
  });

  @override
  Widget build(BuildContext context) {
    final THProjectTreeMetrics metrics = THProjectTreeMetrics.of(context);

    return THProjectTreeRowBoxWidget(
      child: metrics.isEnlarged
          ? LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) =>
                  _buildEnlargedRow(metrics, constraints.maxWidth),
            )
          : Row(
              children: <Widget>[
                SizedBox(width: depth * mpProjectTreeIndent),
                ...leading,
                const SizedBox(width: mpProjectTreeRowGap),
                Expanded(child: name),
                ...trailing,
                const SizedBox(width: mpProjectTreeRowEndPadding),
              ],
            ),
    );
  }

  Widget _buildEnlargedRow(THProjectTreeMetrics metrics, double width) {
    final double indent = metrics.indentFor(depth, width);
    final double maxLeadingWidth = width * mpProjectTreeMaxLeadingShare;
    final double nameWidth =
        width -
        indent -
        math.min(maxLeadingWidth, leading.length * metrics.iconSize);
    final bool isTrailingBelow =
        trailing.isNotEmpty &&
        (nameWidth < (mpProjectTreeMinNameWidth * metrics.scale));

    final Widget paddedName = Padding(
      padding: metrics.namePadding,
      child: name,
    );

    return Row(
      children: <Widget>[
        SizedBox(width: indent),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxLeadingWidth),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: leading),
          ),
        ),
        const SizedBox(width: mpProjectTreeRowGap),
        Expanded(
          child: isTrailingBelow
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    paddedName,
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: trailing,
                    ),
                  ],
                )
              : paddedName,
        ),
        if (!isTrailingBelow) ...trailing,
        const SizedBox(width: mpProjectTreeRowEndPadding),
      ],
    );
  }
}
