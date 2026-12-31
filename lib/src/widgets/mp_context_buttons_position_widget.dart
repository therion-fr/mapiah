// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/widgets/mp_bar_metrics.dart';
import 'package:mapiah/src/widgets/mp_drawing_buttons_layout.dart';
import 'package:mapiah/src/widgets/mp_drawing_buttons_layout_builder.dart';
import 'package:mapiah/src/widgets/mp_scroll_notification_stopper_widget.dart';
import 'package:material_ui/material_ui.dart';

/// Places the context buttons ([child]) at the left of the drawing, in its
/// [Stack].
///
/// With a text above 100 %, the drawing can be too small for them beside the
/// other buttons. They then go to other lines and scroll in the room left.
class MPContextButtonsPositionWidget extends StatelessWidget {
  final Widget child;

  /// How many buttons are in each row of [child].
  final List<int> buttonRows;

  /// The key of the visible buttons.
  final Key? groupKey;

  const MPContextButtonsPositionWidget({
    required this.child,
    required this.buttonRows,
    this.groupKey,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final Positioned atUsualPlace = Positioned(
      top: mpDrawingButtonsMargin,
      left: mpDrawingButtonsMargin,
      child: KeyedSubtree(key: groupKey, child: child),
    );

    if (!MPBarMetrics.of(context).isEnlarged) {
      return atUsualPlace;
    }

    return MPDrawingButtonsLayoutBuilder(
      builder: (BuildContext context, MPDrawingButtonsLayout layout) {
        if (layout.isContextAtUsualPlace(buttonRows)) {
          return atUsualPlace;
        }

        final Rect zone = layout.contextZone;

        return Positioned(
          top: zone.top,
          left: zone.left,
          child: ConstrainedBox(
            constraints: BoxConstraints.loose(zone.size),
            child: KeyedSubtree(
              key: groupKey,
              child: _MPScrollingContextButtons(
                /// Each kind of buttons starts from its first one.
                key: ValueKey<Type>(child.runtimeType),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MPScrollingContextButtons extends StatefulWidget {
  final Widget child;

  const _MPScrollingContextButtons({required this.child, super.key});

  @override
  State<_MPScrollingContextButtons> createState() =>
      _MPScrollingContextButtonsState();
}

class _MPScrollingContextButtonsState
    extends State<_MPScrollingContextButtons> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    /// The default color of the bar barely shows on the drawing.
    final Color barColor = Theme.of(context).colorScheme.onSurfaceVariant;

    return MPScrollNotificationStopperWidget(
      child: ScrollbarTheme(
        data: ScrollbarThemeData(
          thumbColor: WidgetStatePropertyAll<Color>(barColor),
          crossAxisMargin: 0,
        ),
        child: Scrollbar(
          controller: _scrollController,
          thumbVisibility: true,
          interactive: true,
          thickness: mpContextButtonsBarThickness,
          // In the space at the left of each button, so it covers none.
          scrollbarOrientation: ScrollbarOrientation.left,
          child: ScrollConfiguration(
            // This bar replaces the one a computer adds.
            behavior: ScrollConfiguration.of(context)
                .copyWith(scrollbars: false),
            child: SingleChildScrollView(
              controller: _scrollController,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
