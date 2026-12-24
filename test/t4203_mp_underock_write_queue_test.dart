// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';

import 'mp_underock_fake_server.dart';

/// A timer the test fires itself.
class _FakeTimer implements Timer {
  final Duration delay;

  final void Function() callback;

  @override
  bool isActive = true;

  _FakeTimer(this.delay, this.callback);

  @override
  void cancel() => isActive = false;

  @override
  int get tick => 0;

  void fire() {
    isActive = false;
    callback();
  }
}

void main() {
  late MPUnderockFakeServer server;
  late MPUnderockWriteQueue queue;
  late List<_FakeTimer> timers;
  late Map<String, Uint8List?> restored;

  const MPUnderockFileStatus saved = MPUnderockFileStatus(
    MPUnderockFileState.saved,
  );
  const MPUnderockFileStatus cut = MPUnderockFileStatus(
    MPUnderockFileState.pending,
    isAfterCut: true,
  );
  const MPUnderockFileStatus pending = MPUnderockFileStatus(
    MPUnderockFileState.pending,
  );
  const MPUnderockFileStatus sending = MPUnderockFileStatus(
    MPUnderockFileState.sending,
  );

  MPUnderockFileStatus refused(int httpStatus, String? code) =>
      MPUnderockFileStatus(
        MPUnderockFileState.refused,
        httpStatus: httpStatus,
        code: code,
      );

  MPUnderockFileStatus stopped(MPUnderockStopReason reason) =>
      MPUnderockFileStatus(MPUnderockFileState.stopped, stopReason: reason);

  setUp(() {
    server = MPUnderockFakeServer();
    timers = <_FakeTimer>[];
    restored = <String, Uint8List?>{};
    queue = MPUnderockWriteQueue(
      client: server.client,
      startTimer: (Duration delay, void Function() callback) {
        final _FakeTimer timer = _FakeTimer(delay, callback);

        timers.add(timer);

        return timer;
      },
      onFileRestored: (String path, Uint8List? bytes) => restored[path] = bytes,
    );
  });

  tearDown(() => queue.dispose());

  /// Lets the requests that can be answered be.
  Future<void> settle() => pumpEventQueue();

  List<_FakeTimer> activeTimers() =>
      timers.where((_FakeTimer timer) => timer.isActive).toList();

  /// Fires the only timer that runs.
  Future<void> retry() async {
    activeTimers().single.fire();
    await settle();
  }

  /// Puts [contents] on the server at [path] and tells the queue.
  void addTracked(String path, String contents) {
    server.addText(path, contents);
    queue.track(
      path,
      MPUnderockServerFile.read(
        MPUnderockContent(
          bytes: server.files[path]!.bytes,
          fingerprint: server.fingerprintOf(server.files[path]!.bytes),
        ),
      ),
    );
  }

  void write(String path, String contents) =>
      queue.write(path, utf8.encode(contents));

  /// Changes the file at [path] as somebody else would.
  void changeElsewhere(String path, String contents) =>
      server.addText(path, contents);

  group('one file', () {
    test('is replaced, and its status goes from pending to saved', () async {
      final List<MPUnderockFileStatus?> seen = <MPUnderockFileStatus?>[];

      addTracked('a.th', 'one');
      queue.statuses.observe((_) => seen.add(queue.statuses['a.th']));
      write('a.th', 'two');
      expect(queue.unsavedPaths, <String>['a.th']);
      await settle();

      expect(seen.toSet().toList(), <MPUnderockFileStatus>[
        pending,
        sending,
        saved,
      ]);
      expect(server.textOf('a.th'), 'two');
      expect(server.requests, <String>['PUT a.th']);
      expect(queue.unsavedPaths, isEmpty);
    });

    test('is created, then deleted', () async {
      queue.track('a.th', const MPUnderockServerFile.absent());
      write('a.th', 'one');
      await settle();
      expect(server.textOf('a.th'), 'one');

      queue.delete('a.th');
      await settle();
      expect(server.files, isEmpty);
      expect(queue.statuses, isEmpty);
    });

    test('sends nothing when its bytes do not change', () async {
      addTracked('a.th', 'one');
      write('a.th', 'one');
      expect(queue.statuses['a.th'], saved);
      write('a.th', 'two');
      write('a.th', 'one');
      await settle();
      expect(server.requests, isEmpty);
      expect(queue.statuses['a.th'], saved);
    });

    test('created and deleted before anything is sent sends nothing', () async {
      queue.track('a.th', const MPUnderockServerFile.absent());
      write('a.th', 'one');
      queue.delete('a.th');
      await settle();
      expect(server.requests, isEmpty);
      expect(queue.statuses, isEmpty);
    });

    test('sends one request at a time, and only its last text', () async {
      addTracked('a.th', 'one');
      server.gate = Completer<void>();
      write('a.th', 'two');
      await settle();
      write('a.th', 'three');
      write('a.th', 'four');
      await settle();
      expect(server.requests, <String>['PUT a.th']);

      server.gate!.complete();
      await settle();
      expect(server.requests, <String>['PUT a.th', 'PUT a.th']);
      expect(server.maxRunningRequests, 1);
      expect(server.textOf('a.th'), 'four');
    });

    test('keeps every byte', () async {
      final Uint8List bytes = Uint8List.fromList(<int>[
        0xef, 0xbb, 0xbf, // A byte order mark
        ...latin1.encode('Référence\r\n\rfin'),
      ]);

      queue.track('a.th', const MPUnderockServerFile.absent());
      queue.write('a.th', bytes);
      await settle();
      expect(server.files['a.th']!.bytes, bytes);
    });

    test('nobody has read is read before its first change', () async {
      server.addText('a.xvi', 'one');
      queue.track('a.xvi', const MPUnderockServerFile.unread());
      write('a.xvi', 'two');
      await settle();
      expect(server.requests, <String>['GET a.xvi', 'PUT a.xvi']);
      expect(server.textOf('a.xvi'), 'two');
    });
  });

  group('a cut', () {
    test('waits longer and longer', () async {
      addTracked('a.th', 'one');
      server.writeFaults.addAll(<MPUnderockFakeFault>[
        const MPUnderockCutBefore(),
        const MPUnderockAnswer(429),
        MPUnderockAnswer.code(503, 'ngkarst_indisponible'),
        const MPUnderockAnswer(500),
        for (int i = 0; i < 3; i++) const MPUnderockCutBefore(),
      ]);
      write('a.th', 'two');
      await settle();

      for (int i = 0; i < 7; i++) {
        expect(queue.statuses['a.th'], cut);
        await retry();
      }

      expect(timers.map((_FakeTimer timer) => timer.delay.inSeconds), <int>[
        1,
        2,
        4,
        8,
        16,
        30,
        30,
      ]);
      expect(server.textOf('a.th'), 'two');
      expect(queue.statuses['a.th'], saved);
    });

    test('after the effect of a creation finds the file', () async {
      queue.track('a.th', const MPUnderockServerFile.absent());
      server.writeFaults.add(const MPUnderockCutAfter());
      write('a.th', 'one');
      await settle();

      /// The newer text waits: the same request goes first.
      write('a.th', 'two');
      await settle();
      expect(server.textOf('a.th'), 'one');
      await retry();
      expect(server.requests, <String>[
        'PUT a.th',
        'PUT a.th',
        'GET a.th',
        'PUT a.th',
      ]);
      expect(server.textOf('a.th'), 'two');
      expect(queue.statuses['a.th'], saved);
    });

    test('after the effect of a replacement sends the same bytes', () async {
      addTracked('a.th', 'one');
      server.writeFaults.add(const MPUnderockCutAfter());
      write('a.th', 'two');
      await settle();
      write('a.th', 'three');
      await retry();
      expect(server.textOf('a.th'), 'three');
      expect(queue.statuses['a.th'], saved);
    });

    test('after the effect of a deletion finds no file', () async {
      addTracked('a.th', 'one');
      server.writeFaults.add(const MPUnderockCutAfter());
      queue.delete('a.th');
      await settle();
      expect(queue.statuses['a.th'], cut);
      await retry();
      expect(queue.statuses, isEmpty);
      expect(queue.unsavedPaths, isEmpty);
    });

    test('while the existing file is read tries again', () async {
      queue.track('a.th', const MPUnderockServerFile.absent());
      server.writeFaults.add(const MPUnderockCutAfter());
      server.readFaults.add(const MPUnderockCutBefore());
      write('a.th', 'one');
      await settle();
      await retry();
      expect(queue.statuses['a.th'], cut);
      await retry();
      expect(queue.statuses['a.th'], saved);
    });
  });

  group('a refusal', () {
    test('of a changed file keeps the text and never sends it', () async {
      addTracked('a.th', 'one');
      changeElsewhere('a.th', 'theirs');
      write('a.th', 'mine');
      await settle();
      expect(queue.statuses['a.th'], refused(409, 'fichier_change'));
      expect(utf8.decode(queue.refusedBytes('a.th')!), 'mine');

      write('a.th', 'mine again');
      await settle();
      expect(await queue.flush(), <String>['a.th']);
      expect(utf8.decode(queue.refusedBytes('a.th')!), 'mine again');
      expect(server.requests, <String>['PUT a.th']);
      expect(server.textOf('a.th'), 'theirs');
      expect(activeTimers(), isEmpty);
    });

    test('of a file somebody else created keeps the text', () async {
      queue.track('a.th', const MPUnderockServerFile.absent());
      changeElsewhere('a.th', 'theirs');
      write('a.th', 'mine');
      await settle();
      expect(queue.statuses['a.th'], refused(409, 'fichier_existe'));
      write('a.th', 'mine again');
      await settle();
      expect(server.requests, <String>['PUT a.th', 'GET a.th']);
      expect(server.textOf('a.th'), 'theirs');
    });

    test('of a created file with the same bytes is no refusal', () async {
      queue.track('a.th', const MPUnderockServerFile.absent());
      changeElsewhere('a.th', 'same');
      write('a.th', 'same');
      await settle();
      expect(queue.statuses['a.th'], saved);
      write('a.th', 'new');
      await settle();
      expect(server.textOf('a.th'), 'new');
    });

    test('for another reason lets the next text try once', () async {
      queue.track('a.exe', const MPUnderockServerFile.absent());
      server.writeFaults.addAll(<MPUnderockFakeFault>[
        MPUnderockAnswer.code(403, 'fichier_protege'),
        const MPUnderockAnswer(400),
      ]);
      write('a.exe', 'one');
      await settle();
      expect(queue.statuses['a.exe'], refused(403, 'fichier_protege'));
      await settle();
      expect(server.requests, hasLength(1));

      write('a.exe', 'two');
      await settle();
      expect(queue.statuses['a.exe'], refused(400, null));
      expect(server.requests, hasLength(2));

      write('a.exe', 'three');
      await settle();
      expect(queue.statuses['a.exe'], saved);
    });

    test('of an old text does not stop the newer one', () async {
      addTracked('a.th', 'one');
      server.gate = Completer<void>();
      server.writeFaults.add(MPUnderockAnswer.code(413, 'trop_gros'));
      write('a.th', 'too big');
      await settle();
      write('a.th', 'small');
      server.gate!.complete();
      await settle();
      expect(server.textOf('a.th'), 'small');
      expect(queue.statuses['a.th'], saved);
    });

    test('of a deletion has no text to keep', () async {
      addTracked('a.th', 'one');
      changeElsewhere('a.th', 'theirs');
      queue.delete('a.th');
      await settle();
      expect(queue.statuses['a.th'], refused(409, 'fichier_change'));
      expect(queue.refusedBytes('a.th'), isNull);
      expect(server.textOf('a.th'), 'theirs');
    });

    test('is discarded for the file of the server', () async {
      addTracked('a.th', 'one');
      changeElsewhere('a.th', 'theirs');
      expect(await queue.discardRefused('a.th'), isFalse);
      write('a.th', 'mine');
      await settle();

      server.readFaults.add(const MPUnderockCutBefore());
      expect(await queue.discardRefused('a.th'), isFalse);
      expect(utf8.decode(queue.refusedBytes('a.th')!), 'mine');

      expect(await queue.discardRefused('a.th'), isTrue);
      expect(utf8.decode(restored['a.th']!), 'theirs');
      expect(queue.statuses['a.th'], saved);
      expect(queue.refusedBytes('a.th'), isNull);

      write('a.th', 'both');
      await settle();
      expect(server.textOf('a.th'), 'both');
    });

    test('is discarded for no file when the server has none', () async {
      addTracked('a.th', 'one');
      server.files.clear();
      write('a.th', 'mine');
      await settle();
      expect(queue.statuses['a.th'], refused(404, 'introuvable'));
      expect(await queue.discardRefused('a.th'), isTrue);
      expect(restored, <String, Uint8List?>{'a.th': null});
      expect(queue.statuses, isEmpty);
    });

    test('is not discarded when the text changes meanwhile', () async {
      addTracked('a.th', 'one');
      changeElsewhere('a.th', 'theirs');
      write('a.th', 'mine');
      await settle();

      final Future<bool> discarded = queue.discardRefused('a.th');

      write('a.th', 'newer');
      expect(await discarded, isFalse);
      expect(utf8.decode(queue.refusedBytes('a.th')!), 'newer');
    });
  });

  group('the whole queue', () {
    for (final (MPUnderockStopReason, void Function(bool)) stop
        in <(MPUnderockStopReason, void Function(bool))>[
          (
            MPUnderockStopReason.sessionExpired,
            (bool isOn) => server.isSessionOpen = !isOn,
          ),
          (
            MPUnderockStopReason.noRight,
            (bool isOn) => server.hasRight = !isOn,
          ),
          (
            MPUnderockStopReason.updating,
            (bool isOn) => server.isUpdating = isOn,
          ),
        ]) {
      test('stops for ${stop.$1.name}, until it resumes', () async {
        addTracked('a.th', 'one');
        addTracked('b.th', 'one');
        stop.$2(true);
        write('a.th', 'two');
        await settle();
        expect(queue.stopReason, stop.$1);
        write('b.th', 'two');
        write('a.th', 'three');
        await settle();
        expect(queue.statuses['a.th'], stopped(stop.$1));
        expect(queue.statuses['b.th'], stopped(stop.$1));
        expect(server.requests, hasLength(1));
        expect(await queue.flush(), <String>['a.th', 'b.th']);
        expect(server.requests, hasLength(1));

        stop.$2(false);
        queue.resume();
        expect(queue.stopReason, isNull);
        expect(queue.statuses['a.th'], pending);
        await settle();
        expect(server.textOf('a.th'), 'three');
        expect(server.textOf('b.th'), 'two');
        expect(server.requests, hasLength(3));
        expect(queue.unsavedPaths, isEmpty);
      });
    }

    test('stopped after a cut sends the same request again', () async {
      queue.track('a.th', const MPUnderockServerFile.absent());
      server.writeFaults.add(const MPUnderockCutAfter());
      write('a.th', 'one');
      await settle();
      server.isSessionOpen = false;
      await retry();
      write('a.th', 'two');
      server.isSessionOpen = true;
      queue.resume();
      await settle();
      expect(server.textOf('a.th'), 'two');
      expect(queue.statuses['a.th'], saved);
    });

    test('sends a few files at the same time', () async {
      const int fileCount = 3 * mpUnderockMaxParallelRequests;

      for (int i = 0; i < fileCount; i++) {
        addTracked('$i.th', 'one');
        write('$i.th', 'two');
      }

      server.gate = Completer<void>();
      await settle();
      expect(server.requests, hasLength(mpUnderockMaxParallelRequests));
      expect(
        queue.statuses.values.where(
          (MPUnderockFileStatus status) => status == pending,
        ),
        hasLength(fileCount - mpUnderockMaxParallelRequests),
      );
      server.gate!.complete();
      expect(await queue.flush(), isEmpty);
      expect(server.requests, hasLength(fileCount));
      expect(server.maxRunningRequests, mpUnderockMaxParallelRequests);
    });

    test('flushes at once what waits for a new attempt', () async {
      addTracked('a.th', 'one');
      server.writeFaults.add(const MPUnderockCutBefore());
      write('a.th', 'two');
      await settle();
      expect(activeTimers(), hasLength(1));
      expect(await queue.flush(), isEmpty);
      expect(server.textOf('a.th'), 'two');
      expect(activeTimers(), isEmpty);
    });

    test('gives the files it could not flush in time', () async {
      addTracked('a.th', 'one');
      addTracked('b.th', 'one');
      server.writeFaults.add(const MPUnderockCutBefore());
      write('a.th', 'two');
      write('b.th', 'two');

      const Duration timeout = Duration(seconds: 5);
      List<String>? unsaved;

      unawaited(
        queue
            .flush(timeout: timeout)
            .then((List<String> paths) => unsaved = paths),
      );
      await settle();
      expect(unsaved, isNull);
      activeTimers()
          .singleWhere((_FakeTimer timer) => timer.delay == timeout)
          .fire();
      await settle();
      expect(unsaved, <String>['a.th']);
    });
  });

  group('a rename', () {
    void rename(String source, String destination, String contents) {
      if (!queue.isTracked(destination)) {
        queue.track(destination, const MPUnderockServerFile.absent());
      }

      queue.rename(
        source: source,
        destination: destination,
        bytes: utf8.encode(contents),
      );
    }

    test('deletes the source once the destination is saved', () async {
      addTracked('a.th', 'one');
      server.gate = Completer<void>();
      rename('a.th', 'b.th', 'one');
      await settle();
      expect(server.requests, <String>['PUT b.th']);
      expect(queue.statuses['a.th'], pending);
      server.gate!.complete();
      await settle();
      expect(server.requests, <String>['PUT b.th', 'DELETE a.th']);
      expect(server.files.keys, <String>['b.th']);
      expect(queue.unsavedPaths, isEmpty);
    });

    test('over another file replaces it', () async {
      addTracked('a.th', 'one');
      addTracked('b.th', 'two');
      rename('a.th', 'b.th', 'one');
      await settle();
      expect(server.textOf('b.th'), 'one');
      expect(server.files, hasLength(1));
    });

    test('that is refused gives the source back', () async {
      addTracked('a.th', 'one');
      changeElsewhere('b.th', 'theirs');
      rename('a.th', 'b.th', 'one');
      await settle();
      expect(queue.statuses['b.th'], refused(409, 'fichier_existe'));
      expect(utf8.decode(restored['a.th']!), 'one');
      expect(queue.statuses['a.th'], saved);
      expect(server.requests, <String>['PUT b.th', 'GET b.th']);
      expect(server.files.keys, unorderedEquals(<String>['a.th', 'b.th']));
    });

    test('to a file already refused gives the source back', () async {
      addTracked('a.th', 'one');
      addTracked('b.th', 'one');
      changeElsewhere('b.th', 'theirs');
      write('b.th', 'mine');
      await settle();
      rename('a.th', 'b.th', 'one');
      expect(utf8.decode(restored['a.th']!), 'one');
      expect(await queue.flush(), <String>['b.th']);
      expect(server.textOf('a.th'), 'one');
    });

    test('twice waits for the last name', () async {
      addTracked('a.th', 'one');
      rename('a.th', 'b.th', 'one');
      changeElsewhere('c.th', 'theirs');
      rename('b.th', 'c.th', 'one');
      await settle();
      expect(queue.statuses['c.th'], refused(409, 'fichier_existe'));
      expect(server.textOf('a.th'), 'one');
      expect(restored.keys, containsAll(<String>['a.th', 'b.th']));
    });

    test('there and back changes nothing', () async {
      addTracked('a.th', 'one');
      rename('a.th', 'b.th', 'one');
      rename('b.th', 'a.th', 'one');
      expect(await queue.flush(), isEmpty);
      expect(server.requests, isEmpty);
      expect(server.textOf('a.th'), 'one');
    });

    test('then a new file at the source keeps both', () async {
      addTracked('a.th', 'one');
      rename('a.th', 'b.th', 'one');
      write('a.th', 'new');
      expect(await queue.flush(), isEmpty);
      expect(server.textOf('a.th'), 'new');
      expect(server.textOf('b.th'), 'one');
    });
  });
}
