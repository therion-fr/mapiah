// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:ui' show Offset;

import 'package:mapiah/src/auxiliary/mp_file_system.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/commands/mp_command.dart';
import 'package:mapiah/src/controllers/mp_general_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/elements/parts/th_position_part.dart';
import 'package:mapiah/src/elements/th_element.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_host.dart';
import 'package:mapiah/src/underock/mp_underock_start.dart';

import 'mp_underock_fake_browser.dart';
import 'mp_underock_fake_server.dart';
import 'th2_text_mode_test_aux.dart';

/// A drawing, and the same one after a change.
const String mpUnderockTestDrawing =
    'encoding utf-8\n'
    'scrap s1\n'
    '  point 1 1 station -id p1\n'
    'endscrap\n';
final String mpUnderockTestEditedDrawing = mpUnderockTestDrawing.replaceFirst(
  'point 1 1',
  'point 7 7',
);

/// Mapiah on a small invented draft, in the frame of a shell the test plays,
/// or alone.
class MPUnderockHostTestAux {
  final MPLocator _locator = MPLocator();

  late final MPFileSystem _originalFileSystem;

  final MPUnderockFakeServer server = MPUnderockFakeServer()
    ..addText('thconfig', 'encoding utf-8\nsource a.th\nsource b.th\n')
    ..addText('a.th', 'survey a\n  input plan.th2\nendsurvey\n')
    ..addText('b.th', 'survey b\nendsurvey\n')
    ..addText('plan.th2', mpUnderockTestDrawing)
    ..addText('loose.th', 'encoding iso8859-1\n# e\n')
    ..addText('notes.txt', 'x\n')
    ..addText('croquis.xvi', 'x\n');

  final MPUnderockFakeBrowser browser;

  late final MPUnderockHost host;

  late final MPUnderockStartReady draft;

  MPUnderockHostTestAux({bool isInFrame = true})
    : browser = MPUnderockFakeBrowser(isInFrame: isInFrame);

  MPUnderockFakePort get port => browser.port;

  MPGeneralController get general => _locator.mpGeneralController;

  MPUnderockFileSystem get fileSystem => draft.fileSystem;

  /// Reads the draft and, with [opensProject], opens its project.
  Future<void> start({
    Map<String, Object?>? welcome,
    bool opensProject = true,
  }) async {
    await TH2TextModeTestAux.setUp();
    _originalFileSystem = _locator.mpFileSystem;

    final Future<MPUnderockHost> opening = MPUnderockHost.open(
      browser: browser,
      page: MPUnderockFakeServer.page,
      clientVersion: Future<String>.value('1.7.0'),
    );

    if (browser.isInFrame) {
      await browser.openLink(welcome);
    }

    host = await opening;
    draft =
        await host.readDraft(client: server.httpClient) as MPUnderockStartReady;
    _locator.mpFileSystem = fileSystem;

    if (opensProject) {
      await openProject();
    }
  }

  Future<void> openProject() =>
      _locator.thProjectController.openProject(draft.rootFile!);

  void dispose() {
    server.gate = null;

    if (browser.isInFrame) {
      port.notify('shutdown');
    }

    draft.draftSaver.dispose();
    _locator.thProjectController.closeProject();
    general.reset();
    _locator.mpFileSystem = _originalFileSystem;
    _locator.setIDEBridgeControllerForTesting(null);
  }

  Future<THTextEditorController> openText(String path) async {
    final String filename = fileSystem.pathOf(path);
    final THTextEditorController controller = general.getTextEditorController(
      filename,
    );

    general.addFileTab(filename);
    await controller.loadFile(filename);

    return controller;
  }

  Future<TH2FileEditController> openDrawing(String path) async {
    final String filename = fileSystem.pathOf(path);
    final TH2FileEditController controller = general.getTH2FileEditController(
      filename: filename,
    );

    await controller.load();
    general.addFileTab(filename);

    return controller;
  }

  /// Changes the text of a drawing in text mode.
  Future<TH2FileEditController> editDrawing(String path, String text) async {
    final TH2FileEditController controller = await openDrawing(path);

    if (controller.textEditController == null) {
      await TH2TextModeTestAux.enter(controller);
    }

    TH2TextModeTestAux.edit(controller, text);

    return controller;
  }

  /// Moves the point `p1` of a drawing on the canvas, as one undo step.
  static void movePoint(TH2FileEditController controller, Offset position) {
    final THPoint point = controller.th2File.getPoints().single;

    controller.execute(
      MPMovePointCommand(
        pointMPID: point.mpID,
        fromPosition: point.position,
        toPosition: THPositionPart(coordinates: position),
        fromOriginalLineInTH2File: point.originalLineInTH2File,
        toOriginalLineInTH2File: '',
      ),
    );
  }

  /// What the shell knows of each file, by path, as `state` or `state code`.
  Map<String, String> get saveStates {
    final Map<String, String> states = <String, String>{};

    for (final Object? params in port.paramsOf('document/saveState')) {
      final Map<String, Object?> fields = params! as Map<String, Object?>;

      states[fields['file']! as String] = <Object?>[
        fields['state'],
        ?fields['code'],
      ].join(' ');
    }

    return states;
  }

  /// The states the shell got for [path], in order.
  List<Object?> stepsOf(String path) => <Object?>[
    for (final Object? params in port.paramsOf('document/saveState'))
      if ((params! as Map<String, Object?>)['file'] == path)
        (params as Map<String, Object?>)['state'],
  ];
}
