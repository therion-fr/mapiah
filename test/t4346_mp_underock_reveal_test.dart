// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:ui' show TextRange;

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/commands/mp_command.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th_text_editor_controller.dart';
import 'package:mapiah/src/controllers/types/th2_edit_mode.dart';
import 'package:mapiah/src/elements/command_options/th_command_option.dart';
import 'package:mapiah/src/elements/th_element.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_lines.dart';

import 'mp_underock_fake_browser.dart';
import 'mp_underock_host_test_aux.dart';
import 'th_test_aux.dart';

/// Lines, from 1: 3 p1, 4 p2, 5 to 8 l1.
const String _lines =
    'encoding utf-8\n'
    'scrap s1\n'
    '  point 1 1 station -id p1\n'
    '  point 2 2 station -id p2\n'
    '  line wall -id l1\n'
    '    0 0\n'
    '    9 9\n'
    '  endline\n'
    'endscrap\n';

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  late MPUnderockHostTestAux aux;
  late MPUnderockFakePort port;

  Future<void> start() async {
    aux = MPUnderockHostTestAux();
    port = aux.port;
    aux.server
      ..addText('lignes.th2', _lines)
      ..addText('casse.th2', _lines.replaceFirst('point 1 1', 'point x'));
    await aux.start();
    addTearDown(aux.dispose);
    aux.host.followProject();
  }

  Map<String, Object?> target(String file, Object? first, [Object? last]) =>
      <String, Object?>{'file': file, 'firstLine': first, 'lastLine': ?last};

  Future<void> reveal(
    List<Object?> targets, {
    Object? open,
    Object? focus,
  }) async {
    port.notify('reveal', <String, Object?>{
      'targets': targets,
      'open': ?open,
      'focus': ?focus,
    });
    await pumpEventQueue();
  }

  /// The characters a text is about to select.
  String? selected(THTextEditorController text) =>
      text.pendingSelectionRange?.textInside(text.content);

  /// The ids of the selected elements of a drawing.
  Set<String> selectedIds(TH2FileEditController drawing) => <String>{
    for (final int mpID
        in drawing.selectionController.mpSelectedElementsLogical.keys)
      ((drawing.th2File.elementByMPID(mpID) as THHasOptionsMixin).getOption(
                THCommandOptionType.id,
              )!
              as THIDCommandOption)
          .thID,
  };

  group('a line of the server in the text on screen', () {
    String? found(String written, String shown, int first, [int? last]) {
      final TextRange range = MPUnderockLineAux.rangeOf(
        written: written,
        shown: shown,
        firstLine: first,
        lastLine: last ?? first,
      );

      return range.textInside(shown);
    }

    test('is the same line of the same text', () {
      expect(found('a\nb\nc\n', 'a\nb\nc\n', 2), 'b');
      expect(found('a\nb\nc\n', 'a\nb\nc\n', 1, 2), 'a\nb');
      expect(found('a\r\nb\r\nc', 'a\r\nb\r\nc', 2), 'b');
      expect(found('', '', 1), '');
    });

    test('follows the lines added or removed before it', () {
      expect(found('a\nb\nc\n', 'a\nx\ny\nb\nc\n', 3), 'c');
      expect(found('a\nb\nc\n', 'c\n', 3), 'c');
      expect(found('a\nb\nc\n', 'a\nb\nx\nc\n', 1), 'a');
    });

    test('is the closest one when it changed', () {
      expect(found('a\nb\nc\n', 'a\nB\nc\n', 2), 'B');
      expect(found('a\nb\nc\nd\n', 'a\nd\n', 2), 'd');
      expect(found('a\nb\n', 'x\n', 2), 'x');
    });

    test('is the last one when it is too large', () {
      expect(found('a\nb\n', 'a\nb\n', 99), 'b');
      expect(found('a\nb\n', 'a\nb\n', 2, 99), 'b');
    });
  });

  test('selects the lines of a text it opens', () async {
    await start();
    await reveal(<Object?>[target('a.th', 2)], open: true);

    final THTextEditorController text = aux.general.getTextEditorController(
      aux.fileSystem.pathOf('a.th'),
    );

    expect(selected(text), '  input plan.th2');
    expect(text.pendingSelectionRequestsFocus, isFalse);
    expect(aux.browser.hasFocus, isFalse);

    await reveal(<Object?>[target('a.th', 1, 2)], open: true, focus: true);
    expect(selected(text), 'survey a\n  input plan.th2');
    expect(text.pendingSelectionRequestsFocus, isTrue);
    expect(aux.browser.hasFocus, isTrue);
  });

  test('the lines are those of the server, not of the screen', () async {
    await start();

    final THTextEditorController text = await aux.openText('a.th');

    text.setContent('survey a\n# x\n# y\n  input plan.th2\nendsurvey\n');
    await reveal(<Object?>[target('a.th', 2)]);
    expect(selected(text), '  input plan.th2');
  });

  test('selects the elements of the lines of a drawing', () async {
    await start();

    final TH2FileEditController drawing = await aux.openDrawing('lignes.th2');

    await reveal(<Object?>[target('lignes.th2', 4)]);
    expect(selectedIds(drawing), <String>{'p2'});
    await reveal(<Object?>[
      target('lignes.th2', 3),
      target('a.th', 1),
      target('lignes.th2', 5, 8),
    ]);
    expect(selectedIds(drawing), <String>{'p1', 'l1'});
    expect(aux.general.mainWindow.openFileOrder, hasLength(1));
  });

  test('the lines of a drawing follow what Mapiah writes', () async {
    await start();

    final TH2FileEditController drawing = await aux.openDrawing('lignes.th2');
    final THPoint first = drawing.th2File.getPoints().first;

    drawing.execute(
      MPRemovePointCommand(pointMPID: first.mpID, preCommand: null),
    );
    await reveal(<Object?>[target('lignes.th2', 4)]);
    expect(selectedIds(drawing), <String>{'p2'});

    await aux.draft.draftSaver.writeAll();
    await reveal(<Object?>[target('lignes.th2', 3)]);
    expect(selectedIds(drawing), <String>{'p2'});

    drawing.undo();
    await aux.draft.draftSaver.writeAll();
    expect(aux.fileSystem.readAsStringSync(drawing.filename), _lines);
    await reveal(<Object?>[target('lignes.th2', 3)]);
    expect(selectedIds(drawing), <String>{'p1'});
  });

  test('a drawing in text mode selects the characters', () async {
    await start();

    final TH2FileEditController drawing = await aux.editDrawing(
      'lignes.th2',
      _lines.replaceFirst('scrap s1\n', 'scrap s1\n  # x\n'),
    );

    await reveal(<Object?>[target('lignes.th2', 3)]);
    expect(
      drawing.textEditController!.pendingSelectionRange!.textInside(
        drawing.textEditController!.content,
      ),
      '  point 1 1 station -id p1',
    );
  });

  test('the lines of a text follow the elements back on the canvas', () async {
    await start();

    final TH2FileEditController drawing = await aux.editDrawing(
      'lignes.th2',
      _lines.replaceFirst('  point 1', '  point 0 0 station -id p0\n  point 1'),
    );

    await aux.draft.draftSaver.writeAll();
    await drawing.leaveTextMode();
    expect(drawing.editMode, TH2EditMode.canvas);

    /// Nothing is written since.
    await reveal(<Object?>[target('lignes.th2', 4)]);
    expect(selectedIds(drawing), <String>{'p1'});
    await reveal(<Object?>[target('lignes.th2', 3)]);
    expect(selectedIds(drawing), <String>{'p0'});
  });

  test('no element is shown for a text Mapiah writes another way', () async {
    await start();

    /// Mapiah adds the first line back on the canvas.
    final TH2FileEditController drawing = await aux.editDrawing(
      'lignes.th2',
      _lines.replaceFirst('encoding utf-8\n', ''),
    );

    await aux.draft.draftSaver.writeAll();
    await drawing.leaveTextMode();
    expect(drawing.editMode, TH2EditMode.canvas);
    drawing.selectionController.clearSelectedElements();
    await reveal(<Object?>[target('lignes.th2', 3)]);
    expect(selectedIds(drawing), isEmpty);

    await aux.draft.draftSaver.writeAll();
    await reveal(<Object?>[target('lignes.th2', 3)]);
    expect(selectedIds(drawing), <String>{'p1'});
  });

  test('a drawing Mapiah cannot read shows its text', () async {
    await start();
    await reveal(<Object?>[target('casse.th2', 3)], open: true);

    final TH2FileEditController drawing = aux.general.getTH2FileEditController(
      filename: aux.fileSystem.pathOf('casse.th2'),
    );

    for (int i = 0; (i < 100) && (drawing.editMode != TH2EditMode.text); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    await pumpEventQueue();
    expect(
      drawing.textEditController!.pendingSelectionRange!.textInside(
        drawing.textEditController!.content,
      ),
      contains('point x'),
    );
  });

  test('without open, only a file that has a tab shows', () async {
    await start();
    await reveal(<Object?>[target('a.th', 1)]);
    expect(aux.general.mainWindow.openFileOrder, isEmpty);

    await aux.openText('b.th');
    await aux.openText('a.th');
    await reveal(<Object?>[target('b.th', 1), target('a.th', 1)]);
    expect(
      aux.general.mainWindow.activeFilename,
      aux.fileSystem.pathOf('a.th'),
    );
    await reveal(<Object?>[target('b.th', 1)]);
    expect(
      aux.general.mainWindow.activeFilename,
      aux.fileSystem.pathOf('b.th'),
    );
  });

  test('a line that comes just after the opening of its file waits', () async {
    await start();
    port
      ..request(7, 'document/open', <String, Object?>{'file': 'a.th'})
      ..notify('reveal', <String, Object?>{
        'targets': <Object?>[target('a.th', 3)],
      });
    await pumpEventQueue();
    expect(port.answerTo(7), <String, Object?>{'ok': true});
    expect(
      selected(
        aux.general.getTextEditorController(aux.fileSystem.pathOf('a.th')),
      ),
      'endsurvey',
    );
  });

  test('too many targets do nothing', () async {
    await start();

    for (final (int count, int tabs) in const <(int, int)>[
      (mpUnderockMaxItemsPerMessage + 1, 0),
      (mpUnderockMaxItemsPerMessage, 1),
    ]) {
      await reveal(List<Object?>.filled(count, target('a.th', 1)), open: true);
      expect(aux.general.mainWindow.openFileOrder, hasLength(tabs));
    }
  });

  test('a target that is not valid does nothing', () async {
    await start();
    final int sent = port.sent.length;

    for (final Object? wrong in <Object?>[
      3,
      target('../a.th', 1),
      target('a.th', 0),
      target('a.th', '1'),
      target('a.th', 2, 1),
      target('absent.th', 1),
    ]) {
      await reveal(<Object?>[wrong], open: true);
    }

    await reveal(<Object?>[], open: true);
    await reveal(<Object?>[target('a.th', 1)], open: 'yes');
    expect(aux.general.mainWindow.openFileOrder, isEmpty);
    expect(port.sent, hasLength(sent));
  });
}
