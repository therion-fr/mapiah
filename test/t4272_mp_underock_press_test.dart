// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/underock/mp_underock_press.dart';
import 'package:mapiah/src/widgets/th_project_tree_row_context_menu_widget.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late int taps;

  /// Two rows, with the menu of the first one open.
  Future<void> pumpOpenMenu(WidgetTester tester) async {
    taps = 0;

    Widget row(String name) => THProjectTreeRowContextMenuWidget(
      rowId: name,
      menuChildrenBuilder: () => <Widget>[
        MenuItemButton(onPressed: () {}, child: const Text('Rename')),
      ],
      child: InkWell(
        onTap: () => taps++,
        child: SizedBox(width: 400, height: 40, child: Text(name)),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Column(children: <Widget>[row('a'), row('b')])),
      ),
    );
    await tester.tap(find.text('a'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget);
  }

  group('a press that Flutter keeps for itself', () {
    testWidgets('closes the menu on another row', (WidgetTester tester) async {
      await pumpOpenMenu(tester);
      MPUnderockPress.tellTapRegions(
        tester.getTopLeft(find.text('b')) + const Offset(390, 5),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rename'), findsNothing);
      expect(taps, 0);
    });

    testWidgets('closes the menu on its own row', (WidgetTester tester) async {
      await pumpOpenMenu(tester);
      MPUnderockPress.tellTapRegions(
        tester.getTopLeft(find.byType(InkWell).first) + const Offset(5, 5),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rename'), findsNothing);
      expect(taps, 0);
    });

    testWidgets('leaves the menu open on one of its entries', (
      WidgetTester tester,
    ) async {
      await pumpOpenMenu(tester);
      MPUnderockPress.tellTapRegions(tester.getCenter(find.text('Rename')));
      await tester.pumpAndSettle();

      expect(find.text('Rename'), findsOneWidget);
    });
  });
}
