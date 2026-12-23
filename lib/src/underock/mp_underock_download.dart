// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
/// Gives a file of the server to the person, as a download of the browser.
library;

export 'package:mapiah/src/underock/mp_underock_download_stub.dart'
    if (dart.library.js_interop) 'package:mapiah/src/underock/mp_underock_download_web.dart';
