// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/mp_settings_controller.dart';
import 'package:mapiah/src/controllers/types/mp_pan_mouse_button.dart';
import 'package:mapiah/src/controllers/types/mp_setting_type.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_settings_store.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import 'mp_underock_fake_server.dart';
import 'mp_underock_fake_timers.dart';
import 'th_test_aux.dart';

/// Every setting, with a value that is not its default one.
final Map<String, Object> _otherValues = <String, Object>{
  for (final MPSettingID id in MPSettingID.values)
    id.name: switch (id.type()) {
      MPSettingType.bool =>
        !(MPUnderockSettingsStore.defaultValueInMapiah(id) as bool),
      MPSettingType.double => 12.5,
      MPSettingType.enumeration =>
        id
            .enumDefinition()
            .values
            .firstWhere(
              (Enum value) => value != id.enumDefinition().defaultValue,
            )
            .name,
      MPSettingType.int => 7,
      MPSettingType.string || MPSettingType.filePickerExec => 'autre',
      MPSettingType.stringList => <String>['a', 'b'],
    },
};

/// The settings of [_otherValues] that never go to the server.
const Set<String> _localKeys = <String>{
  'Internal_LastNewVersionReportMS',
  'Internal_LastSingleWindowDialogMS',
  'Internal_LastUpdateCheckMS',
  'Internal_LastUpdateCheckFailureReportMS',
  'Internal_RecentProjects',
  'Internal_TelemetryCurrentDate',
  'Internal_TelemetryCurrentDayTH2Files',
  'Internal_TelemetryCurrentDayTH2OpenCount',
  'Internal_TelemetryCurrentDayTH2TimeSecs',
  'Internal_TelemetryCurrentDayTHConfigFiles',
  'Internal_TelemetryCurrentDayTherionRunCount',
  'Internal_TelemetryCurrentDayTherionTimeSecs',
  'Internal_TelemetryPendingRecords',
  'Internal_WindowPlacement',
  'Main_TelemetryConsent',
  'Therion_ExecutablePath',
  'Therion_RunParameters',
};

const SharedPreferencesOptions _options = SharedPreferencesOptions();

const String _fontSize = 'TextEditor_FontSize';
const String _locale = 'Main_LocaleID';
const String _loupe = 'TH2Edit_ShowLoupe';
const String _opacity = 'TH2Edit_AreaPatternOpacityPercent';
const String _panButton = 'TH2Edit_PanMouseButton';
const String _areaOptions = 'Internal_DefaultAreaOptions';

/// Writes the way the settings controller does.
extension on MPUnderockSettingsStore {
  Future<bool> write(String key, Object value) => switch (value) {
    final bool flag => setBool(key, flag, _options),
    final int number => setInt(key, number, _options),
    final double number => setDouble(key, number, _options),
    final String text => setString(key, text, _options),
    final List<String> texts => setStringList(key, texts, _options),
    _ => throw ArgumentError.value(value),
  };

  Future<bool> remove(String key) => clear(
    ClearPreferencesParameters(
      filter: PreferencesFilters(allowList: <String>{key}),
    ),
    _options,
  );

  Future<Map<String, Object>> get values => getPreferences(
    const GetPreferencesParameters(filter: PreferencesFilters()),
    _options,
  );
}

void main() {
  if (!THTestAux.ensureTestEnvironment()) {
    throw StateError('The test environment could not be initialized.');
  }

  late MPUnderockFakeServer server;
  late MPUnderockFakeTimers timers;

  setUp(() {
    server = MPUnderockFakeServer();
    timers = MPUnderockFakeTimers();
  });

  Future<MPUnderockSettingsStore> load() => MPUnderockSettingsStore.load(
    client: server.client,
    startTimer: timers.start,
  );

  /// Ends the wait under way, the only one, and what follows it.
  Future<void> elapse() async {
    timers.active.single.fire();
    await pumpEventQueue();
  }

  List<Duration> delays() =>
      timers.all.map((MPUnderockFakeTimer timer) => timer.delay).toList();

  group('the reading', () {
    test('gives each setting its type', () async {
      server.settings.addAll(<String, Object?>{
        _fontSize: 18,
        'TH2Edit_LineThickness': 1.5,
        _opacity: 40.0,
        _loupe: false,
        _locale: 'fr',
        _panButton: 'middle',
        _areaOptions: <String>['a', 'é'],
        'Internal_DefaultLineOptions': <String>[],
      });

      final MPUnderockSettingsStore store = await load();
      final Map<String, Object> values = await store.values;

      expect(store.isRead, isTrue);
      expect(values, server.settings);
      expect(values[_fontSize], isA<double>());
      expect(values[_opacity], isA<int>());
      expect(values[_areaOptions], isA<List<String>>());
    });

    test('leaves out what Mapiah does not know or can not use', () async {
      server.settings.addAll(<String, Object?>{
        _fontSize: '18',
        _opacity: 40.5,
        _loupe: 1,
        _locale: true,
        _panButton: 'later',
        _areaOptions: <Object>['a', 1],
        'Later_Setting': 3,
        'Internal_RecentProjects': <String>['/x'],
      });

      final Map<String, Object?> before = Map<String, Object?>.of(
        server.settings,
      );
      final MPUnderockSettingsStore store = await load();

      expect(await store.values, isEmpty);
      expect(store.isRead, isTrue);
      expect(timers.all, isEmpty);
      expect(server.settings, before);
    });

    test('tries again twice after a cut or a trouble of the server', () async {
      server.settings[_loupe] = false;
      server.settingsFaults.addAll(const <MPUnderockFakeFault>[
        MPUnderockCutBefore(),
        MPUnderockAnswer(503),
      ]);

      final Future<MPUnderockSettingsStore> loading = load();

      await pumpEventQueue();
      await elapse();
      await elapse();

      final MPUnderockSettingsStore store = await loading;

      expect(delays(), mpUnderockSettingsReadRetryDelays);
      expect(store.isRead, isTrue);
      expect(await store.values, <String, Object>{_loupe: false});
    });

    test('sends nothing when it failed', () async {
      for (final List<MPUnderockFakeFault> faults
          in <List<MPUnderockFakeFault>>[
            List<MPUnderockFakeFault>.filled(3, const MPUnderockCutBefore()),
            List<MPUnderockFakeFault>.filled(3, const MPUnderockAnswer(500)),
            List<MPUnderockFakeFault>.filled(
              3,
              const MPUnderockAnswer(200, '{"reglages": []}'),
            ),
            <MPUnderockFakeFault>[MPUnderockAnswer.code(404, 'introuvable')],
            const <MPUnderockFakeFault>[MPUnderockAnswer(401)],
          ]) {
        timers.all.clear();
        server.settingsFaults.addAll(faults);

        final Future<MPUnderockSettingsStore> loading = load();

        for (int i = 1; i < faults.length; i++) {
          await pumpEventQueue();
          await elapse();
        }

        final MPUnderockSettingsStore store = await loading;

        expect(timers.all, hasLength(faults.length - 1));
        expect(store.isRead, isFalse);
        expect(await store.values, isEmpty);
        await store.write(_fontSize, 18.0);
        store.resume();
        await pumpEventQueue();
        expect(await store.values, <String, Object>{_fontSize: 18.0});
        expect(timers.active, isEmpty);
      }

      expect(server.settingsChanges, isEmpty);
    });
  });

  group('nothing is sent for', () {
    test('the value the server has', () async {
      server.settings.addAll(<String, Object?>{
        _fontSize: 18,
        _areaOptions: <String>['a', 'b'],
      });

      final MPUnderockSettingsStore store = await load();

      await store.write(_fontSize, 18.0);
      await store.write(_areaOptions, <String>['a', 'b']);
      expect(timers.all, isEmpty);

      await store.write(_areaOptions, <String>['b', 'a']);
      await elapse();
      expect(server.settingsChanges, <Object>[
        <String, Object>{
          _areaOptions: <String>['b', 'a'],
        },
      ]);
    });

    test('the default value of a setting the server does not have', () async {
      final MPUnderockSettingsStore store = await load();

      for (final MPSettingID id in MPSettingID.values) {
        await store.write(
          id.name,
          MPUnderockSettingsStore.defaultValueInMapiah(id),
        );
      }

      expect(timers.all, isEmpty);
      expect(await store.values, hasLength(MPSettingID.values.length));
    });

    test('a number JSON does not have', () async {
      final MPUnderockSettingsStore store = await load();

      for (final double value in <double>[
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        await store.write(_fontSize, value);
      }

      expect(timers.all, isEmpty);
    });

    test('the removal of a setting the server does not have', () async {
      final MPUnderockSettingsStore store = await load();

      await store.remove(_fontSize);
      expect(timers.all, isEmpty);
    });

    test('a change taken back before it is sent', () async {
      final MPUnderockSettingsStore store = await load();

      await store.write(_loupe, false);
      await store.write(_loupe, true);
      await elapse();
      expect(server.settingsChanges, isEmpty);
    });

    test('the settings of this computer', () async {
      final MPUnderockSettingsStore store = await load();

      for (final MapEntry<String, Object> other in _otherValues.entries) {
        await store.write(other.key, other.value);
      }

      await elapse();
      expect(
        server.settingsChanges.single,
        Map<String, Object>.of(_otherValues)
          ..removeWhere((String key, _) => _localKeys.contains(key)),
      );
      expect(await store.values, _otherValues);
    });
  });

  group('the sending', () {
    test('gathers the changes of a second', () async {
      final MPUnderockSettingsStore store = await load();

      await store.write(_fontSize, 17.0);
      await store.write(_loupe, false);
      await store.write(_fontSize, 18.0);
      expect(delays(), <Duration>[const Duration(seconds: 1)]);
      expect(server.settingsChanges, isEmpty);
      await elapse();
      expect(server.settingsChanges, <Object>[
        <String, Object>{_fontSize: 18, _loupe: false},
      ]);
      expect(timers.active, isEmpty);

      /// The values sent are now the ones of the server.
      await store.write(_fontSize, 18.0);
      expect(timers.active, isEmpty);
    });

    test('sends the default value of a setting the server has', () async {
      server.settings[_loupe] = false;

      final MPUnderockSettingsStore store = await load();

      await store.write(_loupe, true);
      await elapse();
      expect(server.settings, <String, Object>{_loupe: true});
    });

    test('removes a setting with a null', () async {
      server.settings.addAll(<String, Object?>{_loupe: false, _locale: 'fr'});

      final MPUnderockSettingsStore store = await load();

      await store.remove(_loupe);
      await elapse();
      expect(server.settingsChanges, <Object>[
        <String, Object?>{_loupe: null},
      ]);
      expect(await store.values, <String, Object>{_locale: 'fr'});

      await store.write(_loupe, true);
      expect(timers.active, isEmpty);

      await store.clear(
        const ClearPreferencesParameters(filter: PreferencesFilters()),
        _options,
      );
      await elapse();
      expect(server.settings, isEmpty);
      expect(await store.values, isEmpty);
    });

    test('keeps a list the caller changes later', () async {
      final MPUnderockSettingsStore store = await load();
      final List<String> options = <String>['a'];

      await store.write(_areaOptions, options);
      options.add('b');
      await elapse();
      expect(server.settings[_areaOptions], <String>['a']);
      await store.write(_areaOptions, options);
      await elapse();
      expect(server.settings[_areaOptions], <String>['a', 'b']);
    });

    test('sends one request at a time, then the last values', () async {
      final MPUnderockSettingsStore store = await load();
      final Completer<void> gate = server.settingsGate = Completer<void>();

      await store.write(_loupe, false);
      await elapse();
      await store.write(_loupe, true);
      await store.write(_fontSize, 17.0);
      await store.write(_fontSize, 18.0);
      expect(timers.active, isEmpty);
      expect(server.settingsChanges, hasLength(1));

      gate.complete();
      await pumpEventQueue();
      await elapse();
      expect(server.settingsChanges.last, <String, Object>{
        _loupe: true,
        _fontSize: 18,
      });
      expect(server.settingsChanges, hasLength(2));
    });

    test('does not send again a value sent meanwhile', () async {
      final MPUnderockSettingsStore store = await load();
      final Completer<void> gate = server.settingsGate = Completer<void>();

      await store.write(_loupe, false);
      await elapse();
      await store.write(_loupe, false);
      gate.complete();
      await pumpEventQueue();
      expect(timers.active, isEmpty);
      expect(server.settingsChanges, hasLength(1));
    });

    test('after a cut or a 5xx, sends the same values and the new ones, at '
        'the delays of the files', () async {
      final MPUnderockSettingsStore store = await load();

      server.settingsFaults.addAll(<MPUnderockFakeFault>[
        const MPUnderockCutAfter(),
        MPUnderockAnswer.code(500, 'stockage_indisponible'),
        const MPUnderockAnswer(200, '<html>Log in</html>'),
        for (int i = 0; i < 4; i++) const MPUnderockCutBefore(),
      ]);
      await store.write(_loupe, false);
      await store.write(_opacity, 50);
      await elapse();
      await store.write(_fontSize, 18.0);

      /// The server may have the other value: this one is not useless.
      await store.write(_loupe, true);

      for (int i = 0; i < 7; i++) {
        await elapse();
      }

      expect(delays(), <Duration>[
        mpUnderockSettingsPause,
        ...mpUnderockRetryDelays,
        mpUnderockRetryDelays.last,
      ]);
      expect(server.settingsChanges.last, <String, Object>{
        _loupe: true,
        _opacity: 50,
        _fontSize: 18,
      });
      expect(server.settings, server.settingsChanges.last);

      await store.write(_loupe, false);
      expect(timers.active.single.delay, mpUnderockSettingsPause);
    });

    test('after a 401, waits for resume', () async {
      final MPUnderockSettingsStore store = await load();

      server.isSessionOpen = false;
      await store.write(_loupe, false);
      await elapse();
      await store.write(_fontSize, 18.0);
      expect(timers.active, isEmpty);

      server.isSessionOpen = true;
      store.resume();
      await pumpEventQueue();
      expect(server.settings, <String, Object>{_loupe: false, _fontSize: 18});

      /// Nothing more when it does not wait.
      store.resume();
      await pumpEventQueue();
      expect(server.settingsChanges, hasLength(2));
    });

    test('never sends again a value refused alone', () async {
      for (final int status in <int>[400, 413]) {
        final MPUnderockSettingsStore store = await load();

        server.settingsChanges.clear();
        server.settingsFaults.add(MPUnderockAnswer(status));
        await store.write(_locale, 'x');
        await elapse();
        await store.write(_locale, 'x');
        expect(timers.active, isEmpty);

        await store.write(_locale, 'fr$status');
        await elapse();
        expect(server.settingsChanges, <Object>[
          <String, Object>{_locale: 'x'},
          <String, Object>{_locale: 'fr$status'},
        ]);
        expect(server.settings[_locale], 'fr$status');
      }
    });

    test('sends one by one, once, what is refused together', () async {
      final MPUnderockSettingsStore store = await load();

      server.refusedSettings.add(_loupe);
      await store.write(_fontSize, 18.0);
      await store.write(_loupe, false);
      await store.write(_opacity, 50);
      await elapse();
      expect(server.settingsChanges.skip(1), <Object>[
        <String, Object>{_fontSize: 18},
        <String, Object>{_loupe: false},
        <String, Object>{_opacity: 50},
      ]);
      expect(server.settings, <String, Object>{_fontSize: 18, _opacity: 50});
      expect(timers.active, isEmpty);

      /// The next changes go together again.
      await store.write(_fontSize, 19.0);
      await store.write(_opacity, 51);
      await elapse();
      expect(server.settingsChanges, hasLength(5));
    });

    test('goes on one by one after a cut', () async {
      final MPUnderockSettingsStore store = await load();

      server.settingsFaults.addAll(const <MPUnderockFakeFault>[
        MPUnderockAnswer(413),
        MPUnderockCutBefore(),
      ]);
      await store.write(_fontSize, 18.0);
      await store.write(_opacity, 50);
      await elapse();
      expect(timers.active.single.delay, mpUnderockRetryDelays.first);
      await elapse();
      expect(server.settingsChanges.skip(1), <Object>[
        <String, Object>{_fontSize: 18},
        <String, Object>{_opacity: 50},
      ]);
    });

    test('after a 403, sends nothing any more', () async {
      final MPUnderockSettingsStore store = await load();

      server.settingsFaults.add(const MPUnderockAnswer(403));
      await store.write(_loupe, false);
      await elapse();
      await store.write(_fontSize, 18.0);
      store.resume();
      await pumpEventQueue();
      expect(timers.active, isEmpty);
      expect(server.settingsChanges, hasLength(1));
      expect((await store.values)[_fontSize], 18);
    });

    test('sends nothing once disposed', () async {
      final MPUnderockSettingsStore store = await load();

      await store.write(_loupe, false);
      store.dispose();
      await store.write(_fontSize, 18.0);
      await pumpEventQueue();
      expect(timers.active, isEmpty);
      expect(server.settingsChanges, isEmpty);
    });
  });

  group('with the settings controller', () {
    late SharedPreferencesAsyncPlatform? originalPlatform;

    setUp(() async {
      /// The one of the application keeps its own store.
      await MPLocator().mpSettingsController.initialized;
      originalPlatform = SharedPreferencesAsyncPlatform.instance;
    });

    tearDown(
      () => SharedPreferencesAsyncPlatform.instance =
          originalPlatform ?? InMemorySharedPreferencesAsync.empty(),
    );

    /// Mapiah in a new tab.
    Future<MPSettingsController> open() async {
      SharedPreferencesAsyncPlatform.instance = await load();

      final MPSettingsController settings = MPSettingsController();

      await settings.initialized;

      return settings;
    }

    /// Writes every setting as the page of the settings does.
    void apply(MPSettingsController settings) {
      for (final MPSettingID id in MPSettingID.values) {
        switch (id.type()) {
          case MPSettingType.bool:
            settings.setBool(id, settings.getBoolWithDefault(id));
          case MPSettingType.double:
            settings.setDouble(
              id,
              double.parse('${settings.getDoubleWithDefault(id)}'),
            );
          case MPSettingType.enumeration:
            settings.setEnum(id, settings.getEnumWithDefault(id));
          case MPSettingType.int:
            settings.setInt(id, settings.getIntWithDefault(id));
          case MPSettingType.string || MPSettingType.filePickerExec:
            settings.setString(id, settings.getStringWithDefault(id));
          case MPSettingType.stringList:
            settings.setStringList(id, settings.getStringListWithDefault(id));
        }
      }
    }

    test('sends nothing at the start, nor when nothing changes', () async {
      server.settings.addAll(<String, Object?>{
        ..._otherValues,
        _fontSize: 18,
        _panButton: 'later',
        'Later_Setting': 1,
      });

      final MPSettingsController settings = await open();

      expect(settings.textEditorFontSize, 18);
      expect(settings.showLoupe, isFalse);
      apply(settings);
      await pumpEventQueue();
      expect(timers.all, isEmpty);
    });

    test('keeps what the person changes for the next opening', () async {
      final MPSettingsController settings = await open();

      settings
        ..setEnum(MPSettingID.TH2Edit_PanMouseButton, MPPanMouseButton.middle)
        ..setDouble(MPSettingID.TextEditor_FontSize, 20)
        ..setBool(MPSettingID.TH2Edit_ShowLoupe, false);
      await elapse();
      settings.resetBool(MPSettingID.TH2Edit_ShowLoupe);
      await elapse();

      final MPSettingsController next = await open();

      expect(
        next.getEnumWithDefault(MPSettingID.TH2Edit_PanMouseButton),
        MPPanMouseButton.middle,
      );
      expect(next.textEditorFontSize, 20);
      expect(next.isBoolSet(MPSettingID.TH2Edit_ShowLoupe), isFalse);
    });

    test(
      'the older of two tabs does not erase the choice of the other',
      () async {
        server.settings[_locale] = 'pt';

        final MPSettingsController older = await open();
        final MPSettingsController newer = await open();

        newer
          ..setString(MPSettingID.Main_LocaleID, 'fr')
          ..setDouble(MPSettingID.TextEditor_FontSize, 20);
        await elapse();
        older.setBool(MPSettingID.TH2Edit_ShowLoupe, false);
        apply(older);
        await elapse();
        expect(server.settings, <String, Object>{
          _locale: 'fr',
          _fontSize: 20,
          _loupe: false,
        });
      },
    );
  });
}
