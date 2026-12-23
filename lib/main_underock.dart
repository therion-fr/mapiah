// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:http/http.dart' as http;
import 'package:mapiah/main.dart' as mapiah;
import 'package:mapiah/src/underock/mp_underock_start.dart';
import 'package:material_ui/material_ui.dart';

/// Starts Mapiah on the draft of Underock the address of the page names. See
/// `MPUnderockAddress` for its parameters. Build it with
/// `flutter build web -t lib/main_underock.dart`.
///
/// It doesn't initialize Flutter before [mapiah.main], which does it in a
/// zone of its own.
Future<void> main() async {
  final MPUnderockStartResult result = await MPUnderockStart.prepare(
    page: Uri.base,
    client: http.Client(),
  );

  switch (result) {
    case final MPUnderockStartReady ready:
      mapiah.mpLocator
        ..mpFileSystem = ready.fileSystem
        ..mpTherionBackend = ready.therionBackend;

      /// Without an option: `--thconfig` would run Therion too.
      mapiah.main(<String>[ready.rootFile]);
    case final MPUnderockStartFailure failure:
      runApp(MPUnderockStartFailurePage(failure: failure));
  }
}
