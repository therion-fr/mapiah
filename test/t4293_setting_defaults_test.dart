// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/mp_settings_controller.dart';
import 'package:mapiah/src/controllers/types/mp_setting_type.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'th_test_aux.dart';

const MPSettingID _fontSize = MPSettingID.TextEditor_FontSize;

const Map<MPSettingID, double> _otherDefaults = <MPSettingID, double>{
  _fontSize: 16,
};

void main() {
  THTestAux.ensureTestEnvironment();

  late SharedPreferencesAsyncPlatform? previousStore;

  setUp(() {
    previousStore = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  tearDown(() {
    SharedPreferencesAsyncPlatform.instance = previousStore;
  });

  /// A controller that has read the settings [stored].
  Future<MPSettingsController> controllerWith({
    Map<MPSettingID, double> doubleDefaults = const <MPSettingID, double>{},
    Map<String, Object> stored = const <String, Object>{},
  }) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData(stored);

    final MPSettingsController settings = MPSettingsController(
      doubleDefaults: doubleDefaults,
    );

    await settings.initialized;

    return settings;
  }

  test('without other defaults, the text keeps the size of Mapiah', () async {
    final MPSettingsController settings = await controllerWith();

    expect(mpTextEditorFontSize, 13);
    expect(settings.getDefaultDouble(_fontSize), 13);
    expect(settings.textEditorFontSize, 13);
  });

  test('another default is used, also after a reset', () async {
    final MPSettingsController settings = await controllerWith(
      doubleDefaults: _otherDefaults,
    );

    expect(settings.getDefaultDouble(_fontSize), 16);
    expect(settings.isDoubleSet(_fontSize), isFalse);
    expect(settings.textEditorFontSize, 16);

    settings.setDouble(_fontSize, 20);
    expect(settings.textEditorFontSize, 20);

    settings.resetDouble(_fontSize);
    expect(settings.textEditorFontSize, 16);
  });

  test('another default does not change the other settings', () async {
    final MPSettingsController standard = await controllerWith();
    final MPSettingsController settings = await controllerWith(
      doubleDefaults: _otherDefaults,
    );

    for (final MPSettingID id in MPSettingID.values) {
      if ((id.type() == MPSettingType.double) && (id != _fontSize)) {
        expect(
          settings.getDefaultDouble(id),
          standard.getDefaultDouble(id),
          reason: id.name,
        );
      }
    }
  });

  test('a stored size comes before another default', () async {
    for (final double size in <double>[13, 18]) {
      final MPSettingsController settings = await controllerWith(
        doubleDefaults: _otherDefaults,
        stored: <String, Object>{_fontSize.name: size},
      );

      expect(settings.textEditorFontSize, size);
      expect(settings.getDefaultDouble(_fontSize), 16);
    }
  });

  test('only the settings with a decimal value can have another default', () {
    expect(
      () => MPSettingsController(
        doubleDefaults: const <MPSettingID, double>{
          MPSettingID.TH2Edit_ShowLoupe: 1,
        },
      ),
      throwsAssertionError,
    );
  });

  test('the locator gives its defaults to the controller it creates', () async {
    final MPLocator locator = MPLocator();
    final MPSettingsController? previous = locator
        .setSettingsControllerForTesting(null);

    addTearDown(() {
      locator
        ..mpDoubleSettingDefaults = const <MPSettingID, double>{}
        ..setSettingsControllerForTesting(previous);
    });
    expect(locator.mpDoubleSettingDefaults, isEmpty);
    locator.mpDoubleSettingDefaults = _otherDefaults;
    await locator.mpSettingsController.initialized;
    expect(locator.mpSettingsController.textEditorFontSize, 16);
  });
}
