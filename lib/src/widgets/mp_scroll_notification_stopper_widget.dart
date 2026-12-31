// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/widgets.dart';

/// Keeps the scrolling of [child] from the app bar, which would take another
/// color, as if the drawing scrolled under it.
class MPScrollNotificationStopperWidget extends StatelessWidget {
  final Widget child;

  const MPScrollNotificationStopperWidget({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    return NotificationListener<Notification>(
      onNotification: (Notification notification) =>
          (notification is ScrollNotification) ||
          (notification is ScrollMetricsNotification),
      child: child,
    );
  }
}
