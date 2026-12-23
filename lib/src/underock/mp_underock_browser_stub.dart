// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/underock/mp_underock_browser.dart';

/// Only the web version of Mapiah has a browser around it.
MPUnderockBrowser mpUnderockBrowser() =>
    throw UnsupportedError('Mapiah is not in a browser');
