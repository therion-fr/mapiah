// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:http/http.dart' as http;
import 'package:mapiah/src/underock/mp_underock_address.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_draft_saver.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:mapiah/src/underock/mp_underock_therion_backend.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// What [MPUnderockStart.prepare] gives.
sealed class MPUnderockStartResult {
  const MPUnderockStartResult();
}

/// The draft is ready: Mapiah can open [rootFile] in [fileSystem] and
/// compile it with [therionBackend].
class MPUnderockStartReady extends MPUnderockStartResult {
  final MPUnderockFileSystem fileSystem;

  final MPUnderockTherionBackend therionBackend;

  /// The absolute path of the root file of the project.
  final String rootFile;

  const MPUnderockStartReady({
    required this.fileSystem,
    required this.therionBackend,
    required this.rootFile,
  });
}

/// The draft can't be opened.
class MPUnderockStartFailure extends MPUnderockStartResult {
  final MPUnderockStartProblem problem;

  /// What the server or the network said, `null` when there is nothing.
  final String? detail;

  const MPUnderockStartFailure(this.problem, {this.detail});
}

/// Prepares Mapiah to open a draft of Underock.
class MPUnderockStart {
  MPUnderockStart._();

  /// Reads the draft the address of [page] names, with [client]. [context]
  /// is the one of the paths, [p.context] except in the tests.
  static Future<MPUnderockStartResult> prepare({
    required Uri page,
    required http.Client client,
    p.Context? context,
  }) async {
    final MPUnderockAddress? address = MPUnderockAddress.tryParse(page);

    if (address == null) {
      return const MPUnderockStartFailure(MPUnderockStartProblem.wrongAddress);
    }

    final MPUnderockClient underock = MPUnderockClient(
      address: address,
      client: client,
    );
    final MPUnderockFileSystem fileSystem = MPUnderockFileSystem(
      client: underock,
      context: context,
    );
    final MPUnderockResult<void>? failure = await fileSystem.load();

    if (failure != null) {
      return MPUnderockStartFailure(
        _problemOf(failure),
        detail: MPUnderockMessages.detailOf(failure),
      );
    }

    final String rootFile = fileSystem.pathOf(address.rootFile);

    if (!fileSystem.fileExistsSync(rootFile)) {
      return MPUnderockStartFailure(
        MPUnderockStartProblem.noRootFile,
        detail: address.rootFile,
      );
    }

    return MPUnderockStartReady(
      fileSystem: fileSystem,
      therionBackend: MPUnderockTherionBackend(
        client: underock,
        fileSystem: fileSystem,
        draftSaver: MPUnderockDraftSaver(fileSystem: fileSystem),
      ),
      rootFile: rootFile,
    );
  }

  static MPUnderockStartProblem _problemOf(MPUnderockResult<void> failure) =>
      switch (failure) {
        MPUnderockRefusal<void>(status: MPUnderockRefusal.unauthorized) =>
          MPUnderockStartProblem.sessionExpired,
        MPUnderockRefusal<void>(code: MPUnderockRefusal.noRightCode) =>
          MPUnderockStartProblem.noRight,
        MPUnderockRefusal<void>(status: MPUnderockRefusal.notFound) =>
          MPUnderockStartProblem.noDraft,
        MPUnderockRefusal<void>() => MPUnderockStartProblem.serverTrouble,
        _ => MPUnderockStartProblem.noAnswer,
      };
}

/// The page shown instead of Mapiah when the draft can't be opened: what
/// happened, then what to do.
class MPUnderockStartFailurePage extends StatelessWidget {
  static const double _textSize = 18;
  static const double _titleSize = 26;
  static const double _lineHeight = 1.5;
  static const double _margin = 24;
  static const double _maxWidth = 640;

  final MPUnderockStartFailure failure;

  const MPUnderockStartFailurePage({super.key, required this.failure});

  @override
  Widget build(BuildContext context) {
    const TextStyle textStyle = TextStyle(
      fontSize: _textSize,
      height: _lineHeight,
    );
    const SizedBox gap = SizedBox(height: _margin);
    final String? detail = failure.detail;

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: MPUnderockMessages.startFailureTitle,
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(_margin),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _maxWidth),
                child: SelectionArea(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Semantics(
                        header: true,
                        child: const Text(
                          MPUnderockMessages.startFailureTitle,
                          style: TextStyle(
                            fontSize: _titleSize,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      gap,
                      Text(
                        MPUnderockMessages.causeOf(failure.problem),
                        style: textStyle,
                      ),
                      gap,
                      Text(
                        MPUnderockMessages.adviceOf(failure.problem),
                        style: textStyle,
                      ),
                      if (detail != null) ...<Widget>[
                        gap,
                        Text(
                          '${MPUnderockMessages.detailLabel} $detail',
                          style: textStyle,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
