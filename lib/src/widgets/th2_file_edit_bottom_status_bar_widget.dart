// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:math' as math;

import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mapiah/main.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/widgets/mp_bar_metrics.dart';
import 'package:mapiah/src/widgets/mp_ide_bridge_status_widget.dart';
import 'package:mapiah/src/widgets/mp_status_bar_message_widget.dart';
import 'package:mapiah/src/widgets/mp_zoom_percentage_widget.dart';
import 'package:material_ui/material_ui.dart';

class TH2FileEditBottomStatusBarWidget extends StatefulWidget {
  final TH2FileEditController th2FileEditController;

  const TH2FileEditBottomStatusBarWidget({
    required this.th2FileEditController,
    super.key,
  });

  @override
  State<TH2FileEditBottomStatusBarWidget> createState() =>
      _TH2FileEditBottomStatusBarWidgetState();
}

class _TH2FileEditBottomStatusBarWidgetState
    extends State<TH2FileEditBottomStatusBarWidget> {
  /// Keeps the zoom being typed when the bar goes from one line to two.
  final GlobalKey _zoomKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final MPBarMetrics metrics = MPBarMetrics.of(context);
    final TextStyle infoStyle = TextStyle(color: colorScheme.onSecondary);
    final TH2FileEditController th2FileEditController =
        widget.th2FileEditController;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints barConstraints) {
        final double barWidth = barConstraints.maxWidth;

        return BottomAppBar(
          height: metrics.statusBarHeight(barWidth),
          padding: const EdgeInsets.symmetric(
            horizontal: mpStatusBarHorizontalPadding,
            vertical: mpStatusBarVerticalPadding,
          ),
          color: colorScheme.secondary,
          child: Observer(
            builder: (_) {
              final Widget scrapName = Text(
                th2FileEditController.currentScrapName,
                style: infoStyle,
                textAlign: TextAlign.left,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
              final Widget message = MPStatusBarMessageWidget(
                message: th2FileEditController.statusBarMessage,
                textStyle: infoStyle.copyWith(fontStyle: FontStyle.italic),
              );
              final Offset? movingMousePosition =
                  th2FileEditController.movingMousePosition;
              final Widget? position = (movingMousePosition == null)
                  ? null
                  : Text(
                      _movingMousePositionText(movingMousePosition),
                      style: infoStyle,
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    );
              final Widget zoom = MPZoomPercentageWidget(
                key: _zoomKey,
                th2FileEditController: th2FileEditController,
                canvasScaleAsPercentageText:
                    th2FileEditController.canvasScaleAsPercentageText,
                textStyle: infoStyle,
              );

              return LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double width = constraints.maxWidth;

                  return metrics.isStatusBarSplit(barWidth)
                      ? _buildTwoLines(
                          metrics: metrics,
                          width: width,
                          scrapName: scrapName,
                          message: message,
                          position: position,
                          zoom: zoom,
                          infoStyle: infoStyle,
                        )
                      : _buildOneLine(
                          metrics: metrics,
                          width: width,
                          scrapName: scrapName,
                          message: message,
                          position: position,
                          zoom: zoom,
                          infoStyle: infoStyle,
                        );
                },
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildOneLine({
    required MPBarMetrics metrics,
    required double width,
    required Widget scrapName,
    required Widget message,
    required Widget? position,
    required Widget zoom,
    required TextStyle infoStyle,
  }) {
    final double maxPartWidth = width * mpStatusBarMaxPartShare;
    final Widget ideLink = MPIDEBridgeStatusWidget(textStyle: infoStyle);

    if (!metrics.isEnlarged) {
      return Row(
        children: <Widget>[
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxPartWidth),
            child: scrapName,
          ),
          const SizedBox(width: mpButtonMargin),
          Expanded(
            child: _buildMessageAndInfo(
              message: message,
              position: position,
              ideLink: ideLink,
            ),
          ),
          const SizedBox(width: mpButtonMargin),
          Align(alignment: Alignment.centerRight, child: zoom),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxPartWidth),
          child: scrapName,
        ),
        const SizedBox(width: mpButtonMargin),
        Expanded(child: message),
        if (position != null) ...<Widget>[
          const SizedBox(width: mpButtonMargin),
          _shrunkToFit(position, maxWidth: width * mpStatusBarMaxPositionShare),
        ],
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxPartWidth),
          child: ideLink,
        ),
        const SizedBox(width: mpButtonMargin),
        _shrunkToFit(zoom, maxWidth: maxPartWidth),
      ],
    );
  }

  /// Where they don't all fit, the message gives way first, then the IDE link
  /// and last the mouse position.
  Widget _buildMessageAndInfo({
    required Widget message,
    required Widget? position,
    required Widget ideLink,
  }) {
    final double ideBridgeMinWidth = MPIDEBridgeStatusWidget.isShown
        ? mpIDEBridgeStatusMinWidth
        : 0;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        return Row(
          children: <Widget>[
            Expanded(child: message),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (position != null)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: math.max(
                          0,
                          constraints.maxWidth - ideBridgeMinWidth,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.only(left: mpButtonMargin),
                        child: position,
                      ),
                    ),
                  Flexible(child: ideLink),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// The message, then the rest below it. During a move, the position takes
  /// the place of the scrap, and of the whole line in a narrow bar, where it
  /// would be too small to read beside the rest.
  Widget _buildTwoLines({
    required MPBarMetrics metrics,
    required double width,
    required Widget scrapName,
    required Widget message,
    required Widget? position,
    required Widget zoom,
    required TextStyle infoStyle,
  }) {
    final bool isPositionAlone =
        (position != null) &&
        (width < (mpStatusBarPositionAloneMaxWidth * metrics.scale));

    return Column(
      children: <Widget>[
        SizedBox(
          height: metrics.statusBarLineHeight,
          child: Align(alignment: Alignment.centerLeft, child: message),
        ),
        SizedBox(
          height: metrics.statusBarLineHeight,
          child: Row(
            children: <Widget>[
              Expanded(
                child: (position == null)
                    ? scrapName
                    : Align(
                        alignment: Alignment.centerLeft,
                        child: _shrunkToFit(position, maxWidth: width),
                      ),
              ),
              if (!isPositionAlone) ...<Widget>[
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: width * mpStatusBarMaxSplitIDELinkShare,
                  ),
                  child: MPIDEBridgeStatusWidget(
                    textStyle: infoStyle,
                    leftMargin: mpButtonSpace,
                  ),
                ),
                const SizedBox(width: mpButtonSpace),
                _shrunkToFit(
                  zoom,
                  maxWidth: width * mpStatusBarMaxSplitZoomShare,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// [child], whole, smaller when it is wider than [maxWidth].
  Widget _shrunkToFit(Widget child, {required double maxWidth}) =>
      ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: FittedBox(fit: BoxFit.scaleDown, child: child),
      );

  String _movingMousePositionText(Offset movingMousePosition) =>
      mpLocator.appLocalizations.mpTH2FileEditPageMousePosition(
        movingMousePosition.dx.toStringAsFixed(1),
        movingMousePosition.dy.toStringAsFixed(1),
      );
}
