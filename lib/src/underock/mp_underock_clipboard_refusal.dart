// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/services.dart';
import 'package:mapiah/src/auxiliary/mp_file_location_aux.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:mapiah/src/underock/mp_underock_notice.dart';

/// Says what to do when the browser does not give the clipboard to a menu of
/// Mapiah: it asks the person, who may say no. The keys need no permission.
class MPUnderockClipboardRefusal {
  /// The codes of the errors of Flutter for the web.
  static const String _copyCode = 'copy_fail';
  static const String _pasteCode = 'paste_fail';

  MPUnderockClipboardRefusal._();

  /// Tells the person about [error] when it is such a refusal. Returns
  /// whether it is.
  static bool report(Object error) {
    final String? message = switch (error) {
      PlatformException(code: _copyCode) => MPUnderockMessages.copyRefused,
      PlatformException(code: _pasteCode) => MPUnderockMessages.pasteRefused,
      MPCopyPathsFailure(:final List<String> paths) =>
        MPUnderockMessages.copyPathsRefused(paths),
      _ => null,
    };

    if (message != null) {
      MPUnderockNotice.show(message);
    }

    return message != null;
  }
}
