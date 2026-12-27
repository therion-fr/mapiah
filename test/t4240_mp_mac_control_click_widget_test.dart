// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/widgets/mp_mac_control_click_widget.dart';
import 'package:mapiah/src/widgets/th_project_tree_row_context_menu_widget.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('opens a menu on a row of the tree and in a text only', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              THProjectTreeRowContextMenuWidget(
                rowId: 'row',
                menuChildrenBuilder: () => <Widget>[],
                child: const Text('row'),
              ),
              const TextField(),
              const Text('elsewhere'),
            ],
          ),
        ),
      ),
    );

    bool opensMenuOn(Finder finder) =>
        MPMacControlClickWidget.opensMenuAt(tester.getCenter(finder));

    expect(opensMenuOn(find.text('row')), isTrue);
    expect(opensMenuOn(find.byType(EditableText)), isTrue);
    expect(opensMenuOn(find.text('elsewhere')), isFalse);
  });
}
