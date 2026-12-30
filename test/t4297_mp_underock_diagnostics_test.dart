// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_ide_bridge_overlay.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/auxiliary/th_text_editor_diagnostic.dart';
import 'package:mapiah/src/commands/mp_command.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/elements/th_element.dart';
import 'package:mapiah/src/elements/th_project/th_project_parse_error.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_diagnostics.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';

import 'mp_underock_fake_browser.dart';
import 'mp_underock_fake_server.dart';
import 'mp_underock_host_test_aux.dart';
import 'th_test_aux.dart';

class _CountingFileSystem extends MPUnderockFileSystem {
  final List<String> reads = <String>[];

  _CountingFileSystem(MPUnderockFakeServer server)
    : super(client: server.client);

  @override
  Uint8List readAsBytesSync(String path) {
    reads.add(path);

    return super.readAsBytesSync(path);
  }
}

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  late MPUnderockHostTestAux aux;
  late MPUnderockFakePort port;

  Future<void> start({String? drawing}) async {
    aux = MPUnderockHostTestAux();
    port = aux.port;

    if (drawing != null) {
      aux.server.addText('plan.th2', drawing);
    }

    await aux.start();
    addTearDown(aux.dispose);
    aux.host.followProject();
  }

  Map<String, Object?> item({
    Object? severity = 'error',
    Object? file,
    Object? line,
    Object? message = 'station does not exist -- 4',
    Object? advice,
  }) => <String, Object?>{
    'severity': severity,
    'file': file,
    'line': line,
    'message': message,
    'advice': advice,
  };

  Future<void> set(Object? items) async {
    port.notify('diagnostics/set', <String, Object?>{'items': items});
    await pumpEventQueue();
  }

  /// The problems of the project, as `path:line message`, without the root.
  List<String> shown() => <String>[
    for (final THProjectParseError error
        in MPLocator().thProjectController.compilerErrors)
      '${aux.fileSystem.serverPathOf(error.filePath)}:${error.lineNumber} '
          '${error.message}',
  ];

  /// What a drawing shows on its elements, by element: `style tooltip`.
  Map<int, String> onDrawing(TH2FileEditController drawing) => <int, String>{
    for (final MapEntry<int, MPIDEBridgeElementOverlay> entry
        in MPLocator().mpIDEBridgeController.elementOverlaysOf(drawing).entries)
      entry.key:
          '${entry.value.styles.map((MPIDEBridgeOverlayStyle style) => style.name).join(',')} '
          '${entry.value.tooltips.join(' | ')}',
  };

  test('gives each file its problems, with the severity in words', () async {
    await start();
    await set(<Object?>[
      item(file: 'a.th', line: 2, advice: 'Vérifiez le nom de la station.'),
      item(severity: 'warning', file: 'b.th', line: 1, message: 'x'),
      item(file: 'plan.th2', message: 'y'),
    ]);
    expect(shown(), <String>[
      'a.th:2 Erreur : station does not exist -- 4\n'
          'Conseil : Vérifiez le nom de la station.',
      'b.th:1 Avertissement : x',
      'plan.th2:0 Erreur : y',
    ]);

    final THTextEditorController text = await aux.openText('a.th');
    final THTextEditorDiagnostic diagnostic = text.diagnostics.single;

    expect(diagnostic.line, 1);
    expect(diagnostic.severity, THTextEditorDiagnosticSeverity.error);
  });

  test('a problem without a file of the project goes to its root', () async {
    await start();
    await set(<Object?>[
      item(message: 'x'),
      item(file: 'loose.th', line: 2, message: 'y'),
    ]);
    expect(shown(), <String>[
      'thconfig:0 Erreur : x',
      'thconfig:0 Erreur : loose.th, ligne 2 : y',
    ]);
  });

  test('a line past the end is the last one', () async {
    await start();
    await set(<Object?>[item(file: 'a.th', line: 99, message: 'x')]);
    expect(shown(), <String>['a.th:3 Erreur : x']);
  });

  test('the problems past the limit of a message are left out', () async {
    await start();
    await set(<Object?>[
      for (int i = 0; i <= mpUnderockMaxItemsPerMessage; i++)
        item(file: 'a.th', line: 99, message: '$i'),
    ]);
    expect(shown(), hasLength(mpUnderockMaxItemsPerMessage));
    expect(shown().last, 'a.th:3 Erreur : ${mpUnderockMaxItemsPerMessage - 1}');
  });

  test('a file is read once, whatever the number of its problems', () async {
    await start();

    final _CountingFileSystem files = _CountingFileSystem(aux.server);

    await files.load();

    final MPUnderockDiagnostics diagnostics = MPUnderockDiagnostics(
      fileSystem: files,
      rootFile: aux.draft.rootFile,
    );

    addTearDown(diagnostics.dispose);
    diagnostics.set(
      MPUnderockShellDiagnostic.listFrom(<Object?>[
        for (int i = 1; i <= 5; i++) ...<Object?>[
          item(file: 'a.th', line: i),
          item(file: 'b.th', line: i),
        ],
      ]),
    );
    expect(shown(), hasLength(10));
    expect(files.reads.map(files.serverPathOf), <String>['a.th', 'b.th']);
  });

  test('each list replaces the one before', () async {
    await start();

    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    await set(<Object?>[item(file: 'plan.th2', line: 3)]);
    expect(onDrawing(drawing), hasLength(1));
    await set(<Object?>[item(file: 'a.th', line: 1, message: 'x')]);
    expect(shown(), <String>['a.th:1 Erreur : x']);
    expect(onDrawing(drawing), isEmpty);
    await set(<Object?>[]);
    expect(shown(), isEmpty);
  });

  test('marks the elements of a drawing, before and after changes', () async {
    await start(
      drawing: mpUnderockTestDrawing.replaceFirst(
        'endscrap',
        '  point 2 2 station -id p2\nendscrap',
      ),
    );

    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');
    final List<int> points = drawing.th2File
        .getPoints()
        .map((THPoint point) => point.mpID)
        .toList();

    await set(<Object?>[
      item(severity: 'warning', file: 'plan.th2', line: 4, message: 'x'),
    ]);
    expect(onDrawing(drawing), <int, String>{
      points[1]: 'warning Avertissement : x',
    });

    drawing.execute(
      MPRemovePointCommand(pointMPID: points[0], preCommand: null),
    );
    expect(onDrawing(drawing).keys, <int>[points[1]]);

    /// The drawing is written: its lines are other ones now.
    await aux.draft.draftSaver.writeAll();
    await set(<Object?>[item(file: 'plan.th2', line: 3, message: 'y')]);
    expect(onDrawing(drawing), <int, String>{points[1]: 'error Erreur : y'});
  });

  test('the problems of a compilation Mapiah launched show too', () async {
    await start();

    final TH2FileEditController drawing = await aux.openDrawing('plan.th2');

    MPLocator().thProjectController.applyTherionRunDiagnostics(
      <THProjectParseError>[
        THProjectParseError(
          message: 'z',
          severity: THProjectParseErrorSeverity.error,
          filePath: drawing.filename,
          lineNumber: 3,
        ),
      ],
    );
    expect(onDrawing(drawing).values, <String>['error Erreur : z']);
  });

  test('a list that is not valid changes nothing', () async {
    await start();
    await set(<Object?>[item(file: 'a.th', line: 1, message: 'x')]);

    for (final Object? wrong in <Object?>[
      null,
      <Object?>[3],
      <Object?>[item(severity: 'info')],
      <Object?>[item(file: '../a.th')],
      <Object?>[item(line: 0)],
      <Object?>[item(message: null)],
      <Object?>[item(advice: 3)],
    ]) {
      await set(wrong);
      expect(shown(), hasLength(1), reason: '$wrong');
    }
  });
}
