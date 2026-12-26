// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/elements/command_options/th_command_option.dart';
import 'package:mapiah/src/elements/parts/th_position_part.dart';
import 'package:material_ui/material_ui.dart';

const int _count = 10;

/// Ten sketches, then ten stations: too many for a window without a bar.
List<THCommandOption> mpTestLongOptions() => <THCommandOption>[
  THSketchCommandOption.fromStringWithParentMPID(
    parentMPID: mpParentMPIDPlaceholder,
    filename: 'sketch.png',
    pointList: <String>['1', '2'],
  ).copyWith(
    sketches: <THSketchSpec>[
      for (int i = 0; i < _count; i++)
        THSketchSpec(
          filename: 'sketch-$i.png',
          point: THPositionPart.fromStringList(list: <String>['$i', '2']),
        ),
    ],
  ),
  THStationsCommandOption.forCWJM(
    parentMPID: mpParentMPIDPlaceholder,
    originalLineInTH2File: '',
    stations: <String>[for (int i = 0; i < _count; i++) '$i'],
  ),
];

/// The button that removes the first sketch or the first station.
Finder mpTestRemoveButton(THCommandOptionType type) =>
    (type == THCommandOptionType.sketch)
    ? find.byKey(const ValueKey<String>('MPSketchOptionWidget|Remove|0'))
    : find.widgetWithIcon(IconButton, Icons.remove_circle).first;
