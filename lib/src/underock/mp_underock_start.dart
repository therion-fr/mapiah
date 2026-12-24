// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:http/http.dart' as http;
import 'package:mapiah/src/underock/mp_underock_address.dart';
import 'package:mapiah/src/underock/mp_underock_client.dart';
import 'package:mapiah/src/underock/mp_underock_draft_saver.dart';
import 'package:mapiah/src/underock/mp_underock_file_system.dart';
import 'package:mapiah/src/underock/mp_underock_image_picker.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:mapiah/src/underock/mp_underock_settings_store.dart';
import 'package:mapiah/src/underock/mp_underock_therion_backend.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// What [MPUnderockStart.prepare] gives.
sealed class MPUnderockStartResult {
  const MPUnderockStartResult();
}

/// The draft is ready: Mapiah can open [rootFile] in [fileSystem], save it
/// with [draftSaver], compile it with [therionBackend] and add images with
/// [imagePicker], with the settings of [settingsStore].
class MPUnderockStartReady extends MPUnderockStartResult {
  final MPUnderockClient client;

  final MPUnderockFileSystem fileSystem;

  final MPUnderockDraftSaver draftSaver;

  final MPUnderockTherionBackend therionBackend;

  final MPUnderockImagePicker imagePicker;

  /// The settings of the account. It is there even when they can't be read:
  /// the draft opens all the same.
  final MPUnderockSettingsStore settingsStore;

  /// The absolute path of the root file of the project, `null` when the
  /// shell gives none.
  final String? rootFile;

  const MPUnderockStartReady({
    required this.client,
    required this.fileSystem,
    required this.draftSaver,
    required this.therionBackend,
    required this.imagePicker,
    required this.settingsStore,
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

  /// Reads the draft at [address], `null` when the page names none, and the
  /// settings of the account with [client]. [context] is the one of the
  /// paths, [p.context] except in the tests. [onSessionExpired] is called each
  /// time the server answers that the person must log in, during the reading
  /// and afterwards.
  /// [onCompilationStarted] gets the identifier of each compilation Mapiah
  /// launches.
  static Future<MPUnderockStartResult> prepare({
    required MPUnderockAddress? address,
    required http.Client client,
    void Function()? onSessionExpired,
    void Function(String id)? onCompilationStarted,
    p.Context? context,
  }) async {
    if (address == null) {
      return const MPUnderockStartFailure(MPUnderockStartProblem.wrongAddress);
    }

    final MPUnderockClient underock = MPUnderockClient(
      address: address,
      client: client,
      onSessionExpired: onSessionExpired,
    );
    final MPUnderockFileSystem fileSystem = MPUnderockFileSystem(
      client: underock,
      context: context,
    );
    final Future<MPUnderockResult<void>?> loading = fileSystem.load();

    /// At the same time. It never fails: a draft that can't be opened doesn't
    /// wait for it.
    final Future<MPUnderockSettingsStore> loadingSettings =
        MPUnderockSettingsStore.load(client: underock);
    final MPUnderockResult<void>? failure = await loading;

    if (failure != null) {
      return MPUnderockStartFailure(
        _problemOf(failure),
        detail: MPUnderockMessages.detailOf(failure),
      );
    }

    final String? serverRootFile = address.rootFile;
    final String? rootFile = (serverRootFile == null)
        ? null
        : fileSystem.pathOf(serverRootFile);

    if ((rootFile != null) && !fileSystem.fileExistsSync(rootFile)) {
      return MPUnderockStartFailure(
        MPUnderockStartProblem.noRootFile,
        detail: serverRootFile,
      );
    }

    final MPUnderockDraftSaver draftSaver = MPUnderockDraftSaver(
      fileSystem: fileSystem,
    );
    final MPUnderockSettingsStore settingsStore = await loadingSettings;

    return MPUnderockStartReady(
      client: underock,
      fileSystem: fileSystem,
      draftSaver: draftSaver,
      therionBackend: MPUnderockTherionBackend(
        client: underock,
        fileSystem: fileSystem,
        draftSaver: draftSaver,
        onLaunch: settingsStore.resume,
        onStarted: onCompilationStarted,
      ),
      imagePicker: MPUnderockImagePicker(
        client: underock,
        fileSystem: fileSystem,
        saver: draftSaver,
      ),
      settingsStore: settingsStore,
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

  /// Whether the page is in the frame of the shell.
  final bool isInFrame;

  /// Puts a widget around the page.
  final TransitionBuilder? appBuilder;

  const MPUnderockStartFailurePage({
    super.key,
    required this.failure,
    this.isInFrame = false,
    this.appBuilder,
  });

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
      builder: appBuilder,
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
                        MPUnderockMessages.adviceOf(
                          failure.problem,
                          isInFrame: isInFrame,
                        ),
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
