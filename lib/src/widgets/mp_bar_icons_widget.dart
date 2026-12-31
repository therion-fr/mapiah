// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/widgets/mp_bar_metrics.dart';
import 'package:material_ui/material_ui.dart';

/// Makes the icon buttons of a bar, [child], follow the size of the text.
///
/// Up to 100 %, it changes nothing. It stays there, so that [child] keeps its
/// state when the size of the text changes.
class MPBarIconsWidget extends StatelessWidget {
  final Widget child;

  const MPBarIconsWidget({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final MPBarMetrics metrics = MPBarMetrics.of(context);
    final double? iconSize = metrics.isEnlarged ? metrics.iconSize : null;
    final IconButtonThemeData buttonTheme = IconButtonTheme.of(context);

    return IconButtonTheme(
      data: (iconSize == null)
          ? buttonTheme
          : IconButtonThemeData(
              style: (buttonTheme.style ?? const ButtonStyle()).copyWith(
                iconSize: WidgetStatePropertyAll<double>(iconSize),
              ),
              variant: buttonTheme.variant,
            ),
      // The button of a menu reads this one, not the theme of the buttons.
      child: IconTheme.merge(
        data: IconThemeData(size: iconSize),
        child: child,
      ),
    );
  }
}
