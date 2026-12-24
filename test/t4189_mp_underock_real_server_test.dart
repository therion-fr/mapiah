// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:mapiah/src/auxiliary/mp_therion_backend.dart';
import 'package:mapiah/src/auxiliary/mp_windows_therion_runner.dart';
import 'package:mapiah/src/controllers/th_project_therion_diagnostics_aux.dart';
import 'package:mapiah/src/elements/th_project/th_project_parse_error.dart';
import 'package:mapiah/src/underock/mp_underock_address.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_settings_store.dart';
import 'package:mapiah/src/underock/mp_underock_start.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences_platform_interface/types.dart';

/// Tries the file system against a real Underock server, one of development
/// with its demonstration repository, on this computer:
///
/// ```sh
/// UNDEROCK_TEST_URL=http://127.0.0.1:8080 \
///   flutter test test/t4189_mp_underock_real_server_test.dart
/// ```
///
/// It works in a draft of its own, which it deletes. The server needs an
/// executor of the compilations for the tests of Therion, which are skipped
/// without one.
const String _serverVariable = 'UNDEROCK_TEST_URL';

const String _depot = 'demo/grotte-exemple';

/// The HTTP client of `dart:io`, which `flutter_test` replaces with one that
/// answers 400.
class _RealHttpOverrides extends HttpOverrides {}

/// Adds what a browser adds: the cookies of the session and the origin.
class _BrowserClient extends http.BaseClient {
  final http.Client _client;

  final Uri origin;

  final Map<String, String> cookies = <String, String>{};

  _BrowserClient(this.origin)
    : _client = IOClient(
        HttpOverrides.runWithHttpOverrides(
          HttpClient.new,
          _RealHttpOverrides(),
        ),
      );

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    request.followRedirects = false;

    /// The server closes the connection of a write it refuses before it read
    /// the body: a browser opens another one, `dart:io` fails.
    request.persistentConnection = false;
    request.headers['Cookie'] = cookies.entries
        .map(
          (MapEntry<String, String> cookie) => '${cookie.key}=${cookie.value}',
        )
        .join('; ');
    request.headers['Origin'] = origin.toString();

    final http.StreamedResponse response = await _client.send(request);

    for (final String field
        in response.headersSplitValues['set-cookie'] ?? const <String>[]) {
      final Cookie cookie = Cookie.fromSetCookieValue(field);

      cookies[cookie.name] = cookie.value;
    }

    return response;
  }

  @override
  void close() => _client.close();

  /// Logs in as the account [name] of the development login.
  Future<void> logIn(String name) async {
    final http.Response page = await get(origin.resolve('/auth/login'));
    final RegExpMatch token = RegExp(r'name="jeton" value="([^"]+)"')
        .firstMatch(page.body)!;
    final http.Response answer = await post(
      origin.resolve('/auth/callback'),
      body: <String, String>{'jeton': token.group(1)!, 'compte': name},
    );

    expect(answer.statusCode, 303, reason: answer.body);
  }
}

void main() {
  final String? url = Platform.environment[_serverVariable];
  final Uri origin = Uri.parse(url ?? 'http://127.0.0.1');

  if (!<String>{'127.0.0.1', 'localhost', '::1'}.contains(origin.host)) {
    throw ArgumentError.value(
      url,
      _serverVariable,
      'The test writes on the server: it must be on this computer',
    );
  }

  group('a real Underock server', skip: url == null, () {
    late _BrowserClient browser;
    late Uri drafts;
    late String draft;

    setUp(() async {
      browser = _BrowserClient(origin);
      await browser.logIn('alice');
      drafts = origin.resolve('/api/projets/$_depot/brouillons');

      final http.Response created = await browser.post(
        drafts,
        headers: const <String, String>{'Content-Type': 'application/json'},
        body: jsonEncode(<String, String>{'nom': 'Essai de Mapiah'}),
      );

      expect(created.statusCode, 201, reason: created.body);
      draft = '${(jsonDecode(created.body) as Map<String, dynamic>)['id']}';
    });

    tearDown(() async {
      final http.Response deleted = await browser.delete(
        Uri.parse('$drafts/$draft'),
      );

      browser.close();
      expect(deleted.statusCode, lessThan(300), reason: deleted.body);
    });

    /// Opens the draft as Mapiah does on the web.
    Future<MPUnderockStartReady> start() async {
      final MPUnderockStartResult result = await MPUnderockStart.prepare(
        address: MPUnderockAddress.tryParse(
          origin.replace(
            path: '/mapiah/',
            queryParameters: <String, String>{
              'depot': _depot,
              'brouillon': draft,
              'topo': 'thconfig',
            },
          ),
        ),
        client: browser,
        context: p.Context(
          style: p.Style.url,
          current: origin.resolve('/mapiah/').toString(),
        ),
      );
      final MPUnderockStartReady ready = result as MPUnderockStartReady;

      addTearDown(ready.fileSystem.queue.dispose);

      return ready;
    }

    Future<MPUnderockFileSystem> open() async => (await start()).fileSystem;

    test('gives the files and the images of the draft', () async {
      final MPUnderockFileSystem fileSystem = await open();

      expect(
        fileSystem.readAsStringSync('/thconfig'),
        contains('source grotte.th'),
      );

      for (final String image in <String>[
        '/img/petite.pnm',
        '/img/lourde.pgm',
      ]) {
        expect(fileSystem.statSync(image).size, greaterThan(0));
        expect((await fileSystem.readAsBytes(image)).take(8), <int>[
          0x89,
          0x50,
          0x4e,
          0x47,
          0x0d,
          0x0a,
          0x1a,
          0x0a,
        ], reason: '$image comes as a PNG');
      }
    });

    test('keeps every byte of what it writes', () async {
      final MPUnderockFileSystem fileSystem = await open();
      final Map<String, Uint8List> texts = <String, Uint8List>{
        'grotte.th': Uint8List.fromList(<int>[
          ...ascii.encode('encoding iso8859-1\r\n# '),
          ...latin1.encode('Réseau supérieur\r\n\r\nfin'),
        ]),
        'réseau nord/salle #1 + 50%.th': Uint8List.fromList(<int>[
          0xef, 0xbb, 0xbf, // A byte order mark
          ...utf8.encode('# é\n\r'),
        ]),
        'fond.xvi': utf8.encode('set XVIgrids {1.0 m}\n'),
        'vide.th': Uint8List(0),
      };

      fileSystem.createDirectorySync('/réseau nord');

      for (final MapEntry<String, Uint8List> text in texts.entries) {
        fileSystem.writeAsBytesSync('/${text.key}', text.value, flush: true);
      }

      fileSystem.renameFileSync(
        source: '/galerie.th',
        destination: '/galerie renommée.th',
      );
      expect(await fileSystem.queue.flush(), isEmpty);

      final MPUnderockFileSystem reopened = await open();

      for (final MapEntry<String, Uint8List> text in texts.entries) {
        expect(
          await reopened.readAsBytes('/${text.key}'),
          text.value,
          reason: text.key,
        );
      }

      expect(reopened.fileExistsSync('/galerie.th'), isFalse);
      expect(
        reopened.readAsBytesSync('/galerie renommée.th'),
        fileSystem.readAsBytesSync('/galerie renommée.th'),
      );

      for (final String path in texts.keys) {
        reopened.deleteFileSync('/$path');
      }

      expect(await reopened.queue.flush(), isEmpty);
      expect((await open()).fileExistsSync('/grotte.th'), isFalse);
    });

    test('renames a file and corrects the line that names it', () async {
      final MPUnderockStartReady ready = await start();
      final MPUnderockFileSystem fileSystem = ready.fileSystem;
      final MPUnderockResult<int> result = await ready.client.move(
        'grotte.th',
        'réseau nord.th',
        fingerprint: fileSystem.knownFingerprintOf('grotte.th')!,
      );

      expect(result, isA<MPUnderockData<int>>());
      expect((result as MPUnderockData<int>).value, greaterThan(0));

      final MPUnderockFileSystem reopened = await open();

      expect(reopened.fileExistsSync('/grotte.th'), isFalse);
      expect(
        reopened.readAsBytesSync('/réseau nord.th'),
        fileSystem.readAsBytesSync('/grotte.th'),
      );
      expect(
        reopened.readAsStringSync('/thconfig'),
        contains('source "réseau nord.th"'),
      );
    });

    test('never erases the text of somebody else', () async {
      final MPUnderockFileSystem mine = await open();
      final MPUnderockFileSystem theirs = await open();

      theirs.writeAsStringSync('/grotte.th', '# theirs\n');
      theirs.writeAsStringSync('/neuf.th', '# theirs\n');
      expect(await theirs.queue.flush(), isEmpty);

      mine.writeAsStringSync('/grotte.th', '# mine\n');
      mine.writeAsStringSync('/neuf.th', '# mine\n');
      expect(await mine.queue.flush(), <String>['grotte.th', 'neuf.th']);
      expect(
        mine.queue.statuses.map(
          (String path, MPUnderockFileStatus status) =>
              MapEntry<String, String?>(path, status.code),
        ),
        <String, String>{
          'grotte.th': 'fichier_change',
          'neuf.th': 'fichier_existe',
        },
      );
      expect((await open()).readAsStringSync('/grotte.th'), '# theirs\n');
      expect(utf8.decode(mine.queue.refusedBytes('grotte.th')!), '# mine\n');
      expect(await mine.queue.discardRefused('grotte.th'), isTrue);
      expect(mine.readAsStringSync('/grotte.th'), '# theirs\n');
    });

    test('stops when the session ends, and resumes', () async {
      final MPUnderockFileSystem fileSystem = await open();

      browser.cookies.clear();
      fileSystem.writeAsStringSync('/grotte.th', '# after\n');
      expect(await fileSystem.queue.flush(), <String>['grotte.th']);
      expect(fileSystem.queue.stopReason, MPUnderockStopReason.sessionExpired);

      await browser.logIn('alice');
      fileSystem.queue.resume();
      expect(await fileSystem.queue.flush(), isEmpty);
      expect((await open()).readAsStringSync('/grotte.th'), '# after\n');
    });

    test('keeps the settings in the account', () async {
      const SharedPreferencesOptions options = SharedPreferencesOptions();
      const String size = 'TextEditor_FontSize';
      const String loupe = 'TH2Edit_ShowLoupe';
      const String areaOptions = 'Internal_DefaultAreaOptions';
      const Set<String> keys = <String>{size, loupe, areaOptions};

      Future<MPUnderockSettingsStore> openStore() async {
        final MPUnderockSettingsStore store = (await start()).settingsStore;

        addTearDown(store.dispose);
        expect(store.isRead, isTrue);

        return store;
      }

      /// The changes leave together, after their pause.
      Future<void> waitForChanges() =>
          Future<void>.delayed(mpUnderockSettingsPause * 2);

      Future<Map<String, Object>> valuesOf(MPUnderockSettingsStore store) =>
          store.getPreferences(
            const GetPreferencesParameters(
              filter: PreferencesFilters(allowList: keys),
            ),
            options,
          );

      Future<void> remove(MPUnderockSettingsStore store, Set<String> keys) =>
          store.clear(
            ClearPreferencesParameters(
              filter: PreferencesFilters(allowList: keys),
            ),
            options,
          );

      /// What an earlier test left.
      await remove(await openStore(), keys);
      await waitForChanges();

      final MPUnderockSettingsStore store = await openStore();

      expect(await valuesOf(store), isEmpty);
      await store.setDouble(size, 18, options);
      await store.setBool(loupe, false, options);
      await store.setStringList(areaOptions, <String>['é "x"', ''], options);
      await waitForChanges();

      final MPUnderockSettingsStore reopened = await openStore();
      final Map<String, Object> values = await valuesOf(reopened);

      expect(values, <String, Object>{
        size: 18.0,
        loupe: false,
        areaOptions: <String>['é "x"', ''],
      });
      expect(values[size], isA<double>());

      await remove(reopened, <String>{loupe});
      await waitForChanges();
      expect((await valuesOf(await openStore())).keys, <String>{
        size,
        areaOptions,
      });
      await remove(reopened, keys);
      await waitForChanges();
      expect(await valuesOf(await openStore()), isEmpty);
    });

    group('compiles', () {
      final DateTime since = DateTime(2000);

      /// Whether the server compiles; marks the test as skipped otherwise.
      Future<bool> canCompile() async {
        final http.Response answer = await browser.get(
          Uri.parse('$drafts/$draft/compilations/aucune'),
        );

        if (answer.body.contains(MPUnderockRefusal.noCompilationCode)) {
          markTestSkipped('The server has no executor');

          return false;
        }

        return true;
      }

      test('the demonstration project, then an error in it', () async {
        if (!await canCompile()) {
          return;
        }

        final MPUnderockStartReady ready = await start();
        final StringBuffer output = StringBuffer();

        MPTherionRun createRun() => ready.therionBackend.createRun(
          thConfigFilePath: ready.rootFile!,
          onOutput: output.write,
        );

        final MPTherionRun run = createRun();
        final MPTherionExecutionResult result = await run.execute();

        expect(result.localizedErrorMessage, isNull);
        expect(output.toString(), contains('Compilation réussie'));
        expect(
          utf8.decode((await run.readLog(since: since))!, allowMalformed: true),
          contains('therion'),
        );

        final List<String> files = await run.generatedFiles(since: since);

        expect(files, isNotEmpty);
        expect(files, everyElement(isNot(endsWith('.log'))));

        /// Still in the queue when the run starts.
        ready.fileSystem.writeAsStringSync(
          ready.fileSystem.pathOf('grotte.th'),
          'survey grotte\n  commande_inconnue\nendsurvey\n',
        );

        final MPTherionRun failed = createRun();
        final MPTherionExecutionResult failure = await failed.execute();

        expect(failure.localizedErrorMessage, contains("Therion s'est arrêté"));

        final String log = utf8.decode(
          (await failed.readLog(since: since))!,
          allowMalformed: true,
        );

        expect(
          parseTherionRunDiagnostics(
            outputLines: const LineSplitter().convert(output.toString()),
            logLines: const LineSplitter().convert(log),
            workingDirectory: '/projet',
          ).map(
            (THProjectParseError error) => (error.filePath, error.lineNumber),
          ),
          contains((p.join(p.separator, 'projet', 'grotte.th'), 2)),
          reason: log,
        );
      });

      test('nothing after a stop', () async {
        if (!await canCompile()) {
          return;
        }

        final MPUnderockStartReady ready = await start();
        final Completer<void> isLaunched = Completer<void>();

        ready.fileSystem.writeAsStringSync(
          ready.fileSystem.pathOf('neuf.th'),
          '# a compilation of its own\n',
        );

        final MPTherionRun run = ready.therionBackend.createRun(
          thConfigFilePath: ready.rootFile!,
          onOutput: (String text) {
            if (text.startsWith(RegExp('En attente|Compilation')) &&
                !isLaunched.isCompleted) {
              isLaunched.complete();
            }
          },
        );
        final Future<MPTherionExecutionResult> end = run.execute();

        await isLaunched.future;
        run.stop();
        expect((await end).localizedErrorMessage, contains('a été arrêtée'));
        expect(await run.readLog(since: since), isNull);
      });
    });
  });
}
