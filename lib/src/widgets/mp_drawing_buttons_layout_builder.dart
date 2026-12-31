// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/widgets/mp_drawing_buttons_layout.dart';
import 'package:material_ui/material_ui.dart';

/// Builds a [Positioned] group of round buttons from the layout of the drawing,
/// whose [Stack] it fills. The drawing gets the clicks beside the buttons.
class MPDrawingButtonsLayoutBuilder extends StatelessWidget {
  final Positioned Function(BuildContext context, MPDrawingButtonsLayout layout)
  builder;

  const MPDrawingButtonsLayoutBuilder({required this.builder, super.key});

  @override
  Widget build(BuildContext context) {
    /// As a [FloatingActionButton] sizes itself.
    final double buttonSize = switch (Theme.of(context).materialTapTargetSize) {
      MaterialTapTargetSize.padded => kMinInteractiveDimension,
      MaterialTapTargetSize.shrinkWrap => mpMiniButtonSize,
    };

    return Positioned.fill(
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) => Stack(
          children: <Widget>[
            builder(
              context,
              MPDrawingButtonsLayout(
                drawingSize: constraints.biggest,
                buttonSize: buttonSize,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
