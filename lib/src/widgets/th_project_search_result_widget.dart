// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mapiah/main.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/elements/th_project_search/th_project_search_file_result.dart';
import 'package:mapiah/src/elements/th_project_search/th_project_search_match.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/widgets/th_project_tree_row_shell_widget.dart';
import 'package:material_ui/material_ui.dart';

/// One file group in the multi-file search results: a header row with the
/// (relative) path, match count, optional search-only badge, and an
/// expand/collapse control, above the match rows.
class THProjectSearchResultWidget extends StatelessWidget {
  final THProjectSearchFileResult fileResult;
  final void Function(THProjectSearchMatch match) onActivateMatch;

  const THProjectSearchResultWidget({
    super.key,
    required this.fileResult,
    required this.onActivateMatch,
  });

  @override
  Widget build(BuildContext context) {
    final AppLocalizations appLocalizations = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final THProjectTreeMetrics metrics = THProjectTreeMetrics.of(context);

    return Observer(
      builder: (_) {
        final bool expanded = mpLocator
            .thProjectSearchController
            .expandedResultPaths
            .contains(fileResult.canonicalPath);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            InkWell(
              key: ValueKey<String>(
                'THProjectSearchResultWidget|Group|${fileResult.canonicalPath}',
              ),
              onTap: () => mpLocator.thProjectSearchController.toggleExpanded(
                fileResult.canonicalPath,
              ),
              child: THProjectTreeRowBoxWidget(
                minHeight: mpProjectSearchGroupRowHeight,
                child: _ResultRow(
                  leading: <Widget>[
                    Icon(
                      expanded ? Icons.expand_more : Icons.chevron_right,
                      size: metrics.iconSize,
                    ),
                    const SizedBox(width: 2),
                  ],
                  name: Text(
                    fileResult.displayPath,
                    maxLines: metrics.nameMaxLines,
                    overflow: metrics.nameOverflow,
                    style: theme.textTheme.bodySmall,
                  ),
                  markCount: fileResult.isReplaceEligible ? 1 : 2,
                  marks: <Widget>[
                    if (!fileResult.isReplaceEligible)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Tooltip(
                          message:
                              appLocalizations.projectSearchStandaloneTooltip,
                          child: Text(
                            appLocalizations.projectSearchStandaloneIndicator,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.outline,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(width: 4),
                    Text(
                      appLocalizations.projectSearchFileMatchCount(
                        fileResult.matchCount,
                      ),
                      style: theme.textTheme.labelSmall,
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
            if (expanded)
              for (final THProjectSearchMatch match in fileResult.matches)
                _MatchRow(
                  match: match,
                  onActivate: () => onActivateMatch(match),
                ),
          ],
        );
      },
    );
  }
}

class _MatchRow extends StatelessWidget {
  final THProjectSearchMatch match;
  final VoidCallback onActivate;

  const _MatchRow({required this.match, required this.onActivate});

  @override
  Widget build(BuildContext context) {
    final AppLocalizations appLocalizations = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final THProjectTreeMetrics metrics = THProjectTreeMetrics.of(context);
    final TextStyle baseStyle = theme.textTheme.bodySmall ?? const TextStyle();
    final int emphasisStart = match.previewMatchRange.start.clamp(
      0,
      match.linePreview.length,
    );
    final int emphasisEnd = match.previewMatchRange.end.clamp(
      emphasisStart,
      match.linePreview.length,
    );

    return InkWell(
      key: ValueKey<String>(
        'THProjectSearchResultWidget|Match|${match.canonicalPath}|'
        '${match.range.start}',
      ),
      onTap: onActivate,
      child: Padding(
        padding: const EdgeInsets.only(left: 20),
        child: THProjectTreeRowBoxWidget(
          minHeight: mpProjectSearchResultRowHeight,
          child: _ResultRow(
            name: RichText(
              maxLines: metrics.nameMaxLines,
              overflow: metrics.nameOverflow ?? TextOverflow.clip,
              textScaler: metrics.isEnlarged
                  ? MediaQuery.textScalerOf(context)
                  : TextScaler.noScaling,
              text: TextSpan(
                style: baseStyle,
                children: <InlineSpan>[
                  TextSpan(text: match.linePreview.substring(0, emphasisStart)),
                  TextSpan(
                    text: match.linePreview.substring(
                      emphasisStart,
                      emphasisEnd,
                    ),
                    style: baseStyle.copyWith(
                      fontWeight: FontWeight.bold,
                      backgroundColor: theme.colorScheme.primaryContainer,
                    ),
                  ),
                  TextSpan(text: match.linePreview.substring(emphasisEnd)),
                ],
              ),
            ),
            marks: <Widget>[
              const SizedBox(width: 6),
              Text(
                appLocalizations.projectSearchMatchLocation(
                  match.lineNumber,
                  match.columnNumber,
                ),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The line of a file or of a match: [leading], [name], then [marks].
///
/// With an enlarged text in a narrow panel, [marks] goes below the name.
class _ResultRow extends StatelessWidget {
  final List<Widget> leading;
  final Widget name;
  final List<Widget> marks;

  /// How many of [marks] are texts.
  final int markCount;

  const _ResultRow({
    this.leading = const <Widget>[],
    required this.name,
    required this.marks,
    this.markCount = 1,
  });

  @override
  Widget build(BuildContext context) {
    final THProjectTreeMetrics metrics = THProjectTreeMetrics.of(context);

    if (!metrics.isEnlarged) {
      return Row(
        children: <Widget>[
          ...leading,
          Expanded(child: name),
          ...marks,
        ],
      );
    }

    final Widget paddedName = Padding(
      padding: metrics.namePadding,
      child: name,
    );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double nameWidth =
            constraints.maxWidth -
            (leading.isEmpty ? 0 : metrics.iconSize) -
            (markCount * mpProjectSearchResultMarkWidth * metrics.scale);
        final bool areMarksBelow =
            nameWidth < (mpProjectTreeMinNameWidth * metrics.scale);

        return Row(
          children: <Widget>[
            ...leading,
            Expanded(
              child: areMarksBelow
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        paddedName,
                        Wrap(children: marks),
                      ],
                    )
                  : paddedName,
            ),
            if (!areMarksBelow) ...marks,
          ],
        );
      },
    );
  }
}
