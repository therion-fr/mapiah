// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/mp_settings_controller.dart';
import 'package:mapiah/src/controllers/types/mp_setting_type.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/types.dart';

/// Keeps the settings of Mapiah in the account of the person on Underock.
///
/// Mapiah reads and writes them in memory. Each write is then compared with
/// what the server has, and sent in the background when the person changed
/// something: one request at a time, with only the last value of each
/// setting. A write never throws, as nobody waits for it.
base class MPUnderockSettingsStore extends InMemorySharedPreferencesAsync {
  /// The settings that say something about this computer or this visit: they
  /// never go to the server.
  static const Set<MPSettingID> _localSettings = <MPSettingID>{
    MPSettingID.Internal_RecentProjects,
    MPSettingID.Internal_WindowPlacement,
    MPSettingID.Main_TelemetryConsent,
    MPSettingID.Therion_ExecutablePath,
    MPSettingID.Therion_RunParameters,
  };
  static const List<String> _localPrefixes = <String>[
    'Internal_Last',
    'Internal_Telemetry',
  ];

  /// The settings the server keeps, by key.
  static final Map<String, MPSettingID> _keptSettings = <String, MPSettingID>{
    for (final MPSettingID id in MPSettingID.values)
      if (!_localSettings.contains(id) &&
          !_localPrefixes.any(id.name.startsWith))
        id.name: id,
  };

  static const int _badRequestStatus = 400;
  static const int _tooLargeStatus = 413;

  final MPUnderockClient _client;

  /// Gives the default value of a setting, as the store keeps it.
  final Object Function(MPSettingID id) _defaultValueOf;

  final MPUnderockTimerFactory _startTimer;

  /// Whether the settings of the account were read. Otherwise nothing is
  /// sent: Mapiah doesn't know them and could erase them.
  final bool isRead;

  /// What the server has, as far as Mapiah knows, by key.
  final Map<String, Object> _known;

  /// The changes that wait, by key. A `null` removes the setting.
  final Map<String, Object?> _waiting = <String, Object?>{};

  /// The changes of the request under way.
  Map<String, Object?> _sending = const <String, Object?>{};

  /// The keys of the requests without an answer: the server may have made
  /// their changes, so [_known] can't be trusted for them.
  final Set<String> _uncertain = <String>{};

  /// The keys to send one by one: the server refused them together, without
  /// saying which one is wrong.
  final Set<String> _alone = <String>{};

  /// The last value the server refused for a key.
  final Map<String, Object?> _refused = <String, Object?>{};

  /// The end of the wait before the next request.
  Timer? _timer;

  int _cutCount = 0;

  bool _waitsForSession = false;

  /// Whether nothing is sent until the page is loaded again.
  bool _isClosed;

  MPUnderockSettingsStore._({
    required MPUnderockClient client,
    required Object Function(MPSettingID id) defaultValueOf,
    required MPUnderockTimerFactory startTimer,
    required Map<String, Object>? settings,
  }) : _client = client,
       _defaultValueOf = defaultValueOf,
       _startTimer = startTimer,
       isRead = settings != null,
       _isClosed = settings == null,
       _known = Map<String, Object>.of(settings ?? const <String, Object>{}),
       super.withData(settings ?? const <String, Object>{});

  /// Reads the settings of the account with [client]. It tries again after a
  /// cut or a trouble of the server, and never throws: when they can't be
  /// read, the store is empty and sends nothing. [defaultValueOf] and
  /// [startTimer] are replaced in the tests.
  static Future<MPUnderockSettingsStore> load({
    required MPUnderockClient client,
    Object Function(MPSettingID id) defaultValueOf = defaultValueInMapiah,
    MPUnderockTimerFactory startTimer = Timer.new,
  }) async {
    MPUnderockResult<Map<String, Object?>> result = await client.readSettings();

    for (final Duration delay in mpUnderockSettingsReadRetryDelays) {
      if (!_isTemporary(result)) {
        break;
      }

      final Completer<void> end = Completer<void>();

      startTimer(delay, end.complete);
      await end.future;
      result = await client.readSettings();
    }

    if (result is! MPUnderockData<Map<String, Object?>>) {
      MPLocator().mpLog.w(
        'The settings of the account were not read: '
        '${MPUnderockMessages.detailOf(result)}',
      );
    }

    return MPUnderockSettingsStore._(
      client: client,
      defaultValueOf: defaultValueOf,
      startTimer: startTimer,
      settings: switch (result) {
        MPUnderockData<Map<String, Object?>>(
          value: final Map<String, Object?> settings,
        ) =>
          _usableSettingsOf(settings),
        _ => null,
      },
    );
  }

  /// The default value of [id] in the settings controller of Mapiah, which
  /// must exist: it reads this store when it is created.
  static Object defaultValueInMapiah(MPSettingID id) {
    final MPSettingsController settings = MPLocator().mpSettingsController;

    return switch (id.type()) {
      MPSettingType.bool => settings.getDefaultBool(id),
      MPSettingType.double => settings.getDefaultDouble(id),
      MPSettingType.enumeration => id.enumDefinition().storedValue(
        settings.getDefaultEnum(id),
      ),
      MPSettingType.int => settings.getDefaultInt(id),
      MPSettingType.string ||
      MPSettingType.filePickerExec => settings.getDefaultString(id),
      MPSettingType.stringList => settings.getDefaultStringList(id),
    };
  }

  static bool _isTemporary(MPUnderockResult<Object?> result) =>
      switch (result) {
        MPUnderockCut<Object?>() => true,
        final MPUnderockRefusal<Object?> refusal => refusal.isTemporary,
        MPUnderockData<Object?>() => false,
      };

  /// The values among [settings], the answer of the server, Mapiah can use.
  static Map<String, Object> _usableSettingsOf(Map<String, Object?> settings) =>
      <String, Object>{
        for (final MapEntry<String, MPSettingID> kept in _keptSettings.entries)
          kept.key: ?_valueOf(kept.value, settings[kept.key]),
      };

  /// [json] with the type of [id], `null` when it is not of this type. JSON
  /// does not tell `4` from `4.0`.
  static Object? _valueOf(MPSettingID id, Object? json) => switch (id.type()) {
    MPSettingType.bool => (json is bool) ? json : null,
    MPSettingType.double =>
      ((json is num) && json.isFinite) ? json.toDouble() : null,
    MPSettingType.enumeration =>
      ((json is String) &&
              (id.enumDefinition().tryParseStoredValue(json) != null))
          ? json
          : null,
    MPSettingType.int =>
      ((json is num) && json.isFinite && (json == json.truncate()))
          ? json.toInt()
          : null,
    MPSettingType.string ||
    MPSettingType.filePickerExec => (json is String) ? json : null,
    MPSettingType.stringList =>
      ((json is List<Object?>) &&
              json.every((Object? entry) => entry is String))
          ? List<String>.unmodifiable(json.cast<String>())
          : null,
  };

  @override
  Future<bool> setBool(
    String key,
    bool value,
    SharedPreferencesOptions options,
  ) {
    _change(key, value);

    return super.setBool(key, value, options);
  }

  @override
  Future<bool> setDouble(
    String key,
    double value,
    SharedPreferencesOptions options,
  ) {
    /// JSON has neither of the other values.
    if (value.isFinite) {
      _change(key, value);
    }

    return super.setDouble(key, value, options);
  }

  @override
  Future<bool> setInt(String key, int value, SharedPreferencesOptions options) {
    _change(key, value);

    return super.setInt(key, value, options);
  }

  @override
  Future<bool> setString(
    String key,
    String value,
    SharedPreferencesOptions options,
  ) {
    _change(key, value);

    return super.setString(key, value, options);
  }

  @override
  Future<bool> setStringList(
    String key,
    List<String> value,
    SharedPreferencesOptions options,
  ) {
    /// The caller may change its list later.
    final List<String> copy = List<String>.unmodifiable(value);

    _change(key, copy);

    return super.setStringList(key, copy, options);
  }

  /// Removes the settings [parameters] names. It is also how one setting is
  /// removed.
  @override
  Future<bool> clear(
    ClearPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) {
    for (final String key
        in parameters.filter.allowList ?? _keptSettings.keys) {
      _change(key, null);
    }

    return super.clear(parameters, options);
  }

  /// Makes [value] the last value of [key], `null` when it is removed.
  void _change(String key, Object? value) {
    if (_isClosed || !_keptSettings.containsKey(key)) {
      return;
    }

    if (_mustBeSent(key, value)) {
      _waiting[key] = value;
      _sendAfter(mpUnderockSettingsPause);
    } else {
      _waiting.remove(key);
    }
  }

  /// Whether the server needs [value] to have what the person chose.
  bool _mustBeSent(String key, Object? value) {
    if (_refused.containsKey(key) && _areEqual(_refused[key], value)) {
      return false;
    }

    if (_sending.containsKey(key) || _uncertain.contains(key)) {
      return true;
    }

    if (_known.containsKey(key)) {
      return !_areEqual(_known[key], value);
    }

    /// The settings page also writes the values the person never chose.
    return (value != null) &&
        !_areEqual(_defaultValueOf(_keptSettings[key]!), value);
  }

  static bool _areEqual(Object? a, Object? b) =>
      ((a is List<String>) && (b is List<String>)) ? listEquals(a, b) : a == b;

  /// Sends what waits after [delay], unless a request or a wait is under
  /// way.
  void _sendAfter(Duration delay) {
    if (_isClosed ||
        _waitsForSession ||
        _waiting.isEmpty ||
        _sending.isNotEmpty ||
        (_timer != null)) {
      return;
    }

    _timer = _startTimer(delay, () {
      _timer = null;
      unawaited(_send());
    });
  }

  Future<void> _send() async {
    if (_isClosed || _waiting.isEmpty || _sending.isNotEmpty) {
      return;
    }

    _alone.retainAll(_waiting.keys);

    final Iterable<String> keys = _alone.isEmpty
        ? _waiting.keys
        : _alone.take(1);

    _sending = <String, Object?>{
      for (final String key in keys) key: _waiting[key],
    };
    _waiting.removeWhere((String key, _) => _sending.containsKey(key));

    final MPUnderockResult<void> result = await _client.changeSettings(
      _sending,
    );
    final Map<String, Object?> sent = _sending;

    _sending = const <String, Object?>{};

    if (!_isClosed) {
      _handle(result, sent);
    }
  }

  void _handle(MPUnderockResult<void> result, Map<String, Object?> sent) {
    switch (result) {
      case MPUnderockData<void>():
        _cutCount = 0;
        _uncertain.removeAll(sent.keys);
        _alone.removeAll(sent.keys);
        sent.forEach((String key, Object? value) {
          if (value == null) {
            _known.remove(key);
          } else {
            _known[key] = value;
          }
        });
      case _ when _isTemporary(result):
        _log(result, sent);
        _uncertain.addAll(sent.keys);
        _putBack(sent);
        _sendAfter(
          mpUnderockRetryDelays[math.min(
            _cutCount,
            mpUnderockRetryDelays.length - 1,
          )],
        );
        _cutCount++;

        return;
      case MPUnderockRefusal<void>(status: MPUnderockRefusal.unauthorized):
        _log(result, sent);
        _putBack(sent);
        _waitsForSession = true;

        return;
      case MPUnderockRefusal<void>(
        status: _badRequestStatus || _tooLargeStatus,
      ):
        _log(result, sent);
        _cutCount = 0;

        if (sent.length == 1) {
          _refused.addAll(sent);
          _alone.removeAll(sent.keys);
        } else {
          _putBack(sent);
          _alone.addAll(sent.keys);
        }
      case _:
        _log(result, sent);
        dispose();

        return;
    }

    /// The server may now have what waits.
    _waiting.removeWhere(
      (String key, Object? value) => !_mustBeSent(key, value),
    );

    if (_alone.any(_waiting.containsKey)) {
      unawaited(_send());
    } else {
      _sendAfter(mpUnderockSettingsPause);
    }
  }

  /// Makes the changes of [sent] wait again, but those the person changed
  /// since.
  void _putBack(Map<String, Object?> sent) => sent.forEach(
    (String key, Object? value) => _waiting.putIfAbsent(key, () => value),
  );

  /// Never says the values: some are texts of the person.
  static void _log(MPUnderockResult<void> result, Map<String, Object?> sent) =>
      MPLocator().mpLog.w(
        'The server did not keep the settings ${sent.keys.join(', ')}: '
        '${MPUnderockMessages.detailOf(result)}',
      );

  /// Sends again after the session expired: the person may have logged in.
  void resume() {
    if (_waitsForSession) {
      _waitsForSession = false;
      _cutCount = 0;
      unawaited(_send());
    }
  }

  /// Sends nothing any more.
  void dispose() {
    _isClosed = true;
    _timer?.cancel();
    _timer = null;
    _waiting.clear();
  }
}
