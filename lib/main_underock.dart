// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:mapiah/main.dart' as mapiah;
import 'package:mapiah/src/underock/mp_underock_autosave.dart';
import 'package:mapiah/src/underock/mp_underock_browser.dart';
import 'package:mapiah/src/underock/mp_underock_clipboard_refusal.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_host.dart';
import 'package:mapiah/src/underock/mp_underock_press.dart';
import 'package:mapiah/src/underock/mp_underock_start.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Starts Mapiah on a draft of Underock: the one the shell names when Mapiah
/// is in its frame, otherwise the one of the address of the page. See
/// `MPUnderockAddress` for its parameters. Build it with
/// `flutter build web -t lib/main_underock.dart`.
///
/// It doesn't initialize Flutter before [mapiah.main], which does it in a
/// zone of its own.
Future<void> main() async {
  final MPUnderockBrowser browser = mpUnderockBrowser()
    ..keepAddress()
    ..keepFocus()
    ..openMenuOnControlClick()
    ..listenControlPress(MPUnderockPress.tellTapRegions);
  final MPUnderockHost host = await MPUnderockHost.open(
    browser: browser,
    page: Uri.base,
    clientVersion: _readVersion(),
  );
  final MPUnderockStartResult result = await host.readDraft(
    client: http.Client(),
  );

  switch (result) {
    case final MPUnderockStartReady ready:
      final String? rootFile = ready.rootFile;

      /// Before the settings controller is created: it takes the store that is
      /// there.
      SharedPreferencesAsyncPlatform.instance = ready.settingsStore;
      mapiah.mpLocator
        ..mpFileSystem = ready.fileSystem
        ..mpTherionBackend = ready.therionBackend
        ..mpProjectScope = host.projectScope
        ..mpDoubleSettingDefaults = mpUnderockDoubleSettingDefaults
        ..mpBoolSettingDefaults = mpUnderockBoolSettingDefaults
        ..mpImagePicker = ready.imagePicker
        ..mpFileManager = host.fileManager
        ..mpErrorReporter = MPUnderockClipboardRefusal.report;

      /// Without an option: `--thconfig` would run Therion too.
      await mapiah.main(<String>[?rootFile], appBuilder: host.appBuilder);

      /// After it, as it initializes Flutter.
      MPUnderockAutosave(saver: ready.draftSaver);
    case final MPUnderockStartFailure failure:
      runApp(
        MPUnderockStartFailurePage(
          failure: failure,
          isInFrame: host.isInFrame,
          appBuilder: host.appBuilder,
        ),
      );
  }

  /// The menu of the browser would cover the one of Mapiah. After the start,
  /// as Flutter is there.
  unawaited(BrowserContextMenu.disableContextMenu());
}

/// The version of Mapiah, empty when it can't be read: the shell only shows
/// it.
Future<String> _readVersion() async {
  try {
    return (await PackageInfo.fromPlatform()).version;
  } on Object {
    return '';
  }
}
