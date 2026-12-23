// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_link.dart';

import 'mp_underock_fake_browser.dart';

void main() {
  late MPUnderockFakePort port;
  late List<String> treated;
  late List<Object> errors;
  late Completer<void> slow;
  late MPUnderockLink link;

  void create() {
    port = MPUnderockFakePort();
    treated = <String>[];
    errors = <Object>[];
    slow = Completer<void>();
    link = MPUnderockLink(
      port: port,
      onError: (Object error, StackTrace _) => errors.add(error),
      methods: <String, MPUnderockMethod>{
        'slow': MPUnderockRequest(MPUnderockLane.ordered, (_) async {
          treated.add('slow starts');
          await slow.future;
          treated.add('slow ends');

          return const <String, Object?>{'slow': true};
        }),
        'timed': MPUnderockRequest(
          MPUnderockLane.ordered,
          (_) async {
            treated.add('timed');

            return const <String, Object?>{'late': true};
          },
          timeout: const Duration(seconds: 5),
          onTimeout: () => const <String, Object?>{'late': false},
        ),
        'open': MPUnderockRequest(MPUnderockLane.ordered, (
          Map<String, Object?> params,
        ) async {
          final Object? file = params['file'];

          if (file is! String) {
            throw const MPUnderockInvalidParams('file');
          }

          treated.add('open $file');

          return <String, Object?>{'ok': true};
        }),
        'broken': MPUnderockRequest(
          MPUnderockLane.immediate,
          (_) async => throw StateError('broken'),
        ),
        'free': MPUnderockNotification(
          MPUnderockLane.afterReading,
          (_) => treated.add('free'),
        ),
        'urgent': MPUnderockNotification(MPUnderockLane.immediate, (
          Map<String, Object?> params,
        ) {
          if (params['bad'] == true) {
            throw const MPUnderockInvalidParams('bad');
          }

          treated.add('urgent');
        }),
      },
    );
  }

  setUp(create);

  Future<void> open([Map<String, Object?>? welcome]) async {
    final Future<Map<String, Object?>> opening = link.initialize(
      clientVersion: '1.7.0',
      capabilities: const <String>['open'],
    );

    port.receive(<String, Object?>{
      'id': port.sent.single['id'],
      'result': welcome ?? mpUnderockWelcome(),
    });
    await opening;
  }

  test('initialize says who asks, and gives the answer', () async {
    await open(mpUnderockWelcome(groups: <String>['open', 'later']));
    expect(port.sent.single, <String, Object?>{
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'initialize',
      'params': <String, Object?>{
        'protocolVersion': 1,
        'client': <String, Object?>{'name': 'Mapiah', 'version': '1.7.0'},
        'capabilities': <String>['open'],
      },
    });
    expect(link.reads('open'), isTrue);
    expect(link.reads('save'), isFalse);
  });

  test(
    'a version Mapiah does not know, or an error, closes the port',
    () async {
      for (final Map<String, Object?> answer in <Map<String, Object?>>[
        <String, Object?>{'result': mpUnderockWelcome(version: 2)},
        <String, Object?>{'result': mpUnderockWelcome(version: null)},
        <String, Object?>{'result': 'yes'},
        <String, Object?>{
          'error': <String, Object?>{'code': -32600, 'message': 'no'},
        },
      ]) {
        port = MPUnderockFakePort();
        link = MPUnderockLink(
          port: port,
          methods: const <String, MPUnderockMethod>{},
          onError: (_, _) {},
        );

        final Future<void> opening = expectLater(
          link.initialize(clientVersion: '', capabilities: const <String>[]),
          throwsA(isA<MPUnderockLinkException>()),
        );

        port.receive(<String, Object?>{'id': 1, ...answer});
        await opening;
        expect(port.isClosed, isTrue);
        expect(link.reads('open'), isFalse);
      }
    },
  );

  test('sends nothing to a group the shell does not read', () async {
    expect(link.notify('open', 'document/shown', const {}), isFalse);
    await open(mpUnderockWelcome(groups: <String>['save']));
    expect(link.notify('open', 'document/shown', const {}), isFalse);
    expect(link.notify('save', 'document/saveState', const {}), isTrue);
    expect(port.sent.last['method'], 'document/saveState');
    link.close();
    expect(link.notify('save', 'document/saveState', const {}), isFalse);
    expect(port.isClosed, isTrue);
  });

  test('answers the errors of JSON-RPC', () async {
    await open();
    link.endReading();
    port
      ..receiveText('{')
      ..request(1, 'unknown')
      ..request('two', 'open', const <String, Object?>{'file': 3})
      ..request(3, 'open', const <Object?>['a.th'])
      ..request(4, 'broken')
      /// A notification asked as a request is not a known request.
      ..request(5, 'free');
    await pumpEventQueue();

    int codeOf(Object? id) =>
        (port.answerTo(id)! as Map<String, Object?>)['code']! as int;

    expect(codeOf(null), -32700);
    expect(codeOf(1), -32601);
    expect(codeOf('two'), -32602);
    expect(codeOf(3), -32602);
    expect(codeOf(4), -32603);
    expect(codeOf(5), -32601);
    expect(errors.single, isStateError);
    expect(treated, isEmpty);
  });

  test('ignores what it can not read, without an answer', () async {
    await open();
    link.endReading();

    final int sentCount = port.sent.length;

    port
      ..receiveText(null)
      ..receiveText('[]')
      ..receiveText('3')
      ..receiveText('{"jsonrpc": "2.0", "id": null, "method": "urgent"}')
      ..receiveText(
        '{"method": "urgent", "params": {}}'.padRight(
          mpUnderockMaxMessageLength + 1,
        ),
      )
      ..notify('unknown')
      ..notify('open', const <String, Object?>{'file': 'a.th'})
      ..notify('urgent', const <String, Object?>{'bad': true})
      ..notify('urgent', 3)
      ..receive(<String, Object?>{'id': 99, 'result': <String, Object?>{}});
    await pumpEventQueue();
    expect(port.sent, hasLength(sentCount));
    expect(treated, isEmpty);

    /// An unknown field, a message without parameters and one of the longest
    /// allowed are read.
    port
      ..notify('urgent', const <String, Object?>{'later': 1})
      ..receiveText('{"method": "urgent"}')
      ..receiveText(
        '{"method": "urgent"}'.padRight(mpUnderockMaxMessageLength),
      );
    expect(treated, <String>['urgent', 'urgent', 'urgent']);
  });

  test('before the project is read, only the urgent messages pass', () async {
    await open();
    port
      ..request(1, 'open', const <String, Object?>{'file': 'a.th'})
      ..notify('free')
      ..notify('urgent');
    await pumpEventQueue();
    expect(treated, <String>['urgent']);
    link.endReading();
    await pumpEventQueue();
    expect(treated, unorderedEquals(<String>['urgent', 'open a.th', 'free']));
    expect(port.answerTo(1), <String, Object?>{'ok': true});
  });

  test('the ordered messages wait for each other, the others not', () async {
    await open();
    link.endReading();
    port
      ..request(1, 'slow')
      ..request(2, 'open', const <String, Object?>{'file': 'a.th'})
      ..request(3, 'open', const <String, Object?>{'file': 'b.th'})
      ..notify('free')
      ..notify('urgent');
    await pumpEventQueue();
    expect(treated, unorderedEquals(<String>['slow starts', 'urgent', 'free']));
    treated.clear();
    slow.complete();
    await pumpEventQueue();
    expect(treated, <String>['slow ends', 'open a.th', 'open b.th']);
    expect(port.answerTo(1), <String, Object?>{'slow': true});
  });

  testWidgets('a request with a delay is answered in time, once', (
    WidgetTester tester,
  ) async {
    /// Again, as the clock of the test only drives what starts in it.
    create();
    await open();
    link.endReading();
    port
      ..request(1, 'slow')
      ..request(2, 'timed');
    await tester.pump(const Duration(seconds: 4));
    expect(port.answerTo(2), isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(port.answerTo(2), <String, Object?>{'late': false});

    final int sentCount = port.sent.length;

    slow.complete();
    await tester.pump();
    expect(treated.last, 'timed');
    expect(port.sent, hasLength(sentCount + 1), reason: 'the answer to 1');

    port.request(3, 'timed');
    await tester.pump();
    expect(port.answerTo(3), <String, Object?>{'late': true});
  });

  test('treats nothing once closed', () async {
    await open();
    port.request(1, 'open', const <String, Object?>{'file': 'a.th'});
    link
      ..close()
      ..endReading();
    port.notify('urgent');
    await pumpEventQueue();
    expect(treated, isEmpty);
    expect(port.answerTo(1), isNull);
  });
}
