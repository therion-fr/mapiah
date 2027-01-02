// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/underock/mp_underock_address.dart';
import 'package:mapiah/src/underock/mp_underock_browser.dart';
import 'package:mapiah/src/underock/mp_underock_closed_tabs_dialog.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_diagnostics.dart';
import 'package:mapiah/src/underock/mp_underock_documents.dart';
import 'package:mapiah/src/underock/mp_underock_draft_saver.dart';
import 'package:mapiah/src/underock/mp_underock_file_manager.dart';
import 'package:mapiah/src/underock/mp_underock_file_rename.dart';
import 'package:mapiah/src/underock/mp_underock_focus.dart';
import 'package:mapiah/src/underock/mp_underock_lines.dart';
import 'package:mapiah/src/underock/mp_underock_link.dart';
import 'package:mapiah/src/underock/mp_underock_messages.dart';
import 'package:mapiah/src/underock/mp_underock_notice.dart';
import 'package:mapiah/src/underock/mp_underock_reload.dart';
import 'package:mapiah/src/underock/mp_underock_save_state.dart';
import 'package:mapiah/src/underock/mp_underock_start.dart';
import 'package:mapiah/src/underock/mp_underock_veil.dart';
import 'package:mapiah/src/underock/mp_underock_write_queue.dart';
import 'package:mobx/mobx.dart';
import 'package:path/path.dart' as p;

/// What is around Mapiah on the web: the page of the browser and, when that
/// page is in a frame, the shell of Underock, behind an [MPUnderockLink].
class MPUnderockHost {
  /// The groups of messages, as the protocol names them (T-PMW-13).
  static const String _accessGroup = 'access';
  static const String _compilationGroup = 'compilation';
  static const String _diagnosticsGroup = 'diagnostics';
  static const String _focusGroup = 'focus';
  static const String _openGroup = 'open';
  static const String _reloadGroup = 'reload';
  static const String _revealGroup = 'reveal';
  static const String _saveGroup = 'save';
  static const String _sessionGroup = 'session';
  static const String _textScaleGroup = 'textScale';

  /// The groups of messages of the shell Mapiah reads.
  static const List<String> _capabilities = <String>[
    _openGroup,
    _saveGroup,
    _revealGroup,
    _reloadGroup,
    _diagnosticsGroup,
    _accessGroup,
    _textScaleGroup,
    _focusGroup,
    _sessionGroup,
  ];

  final MPUnderockBrowser _browser;

  /// Whether the page is in the frame of the shell.
  final bool isInFrame;

  /// The link with the shell, `null` without a shell.
  MPUnderockLink? _link;

  /// The draft to open, `null` when nobody names one.
  MPUnderockAddress? _address;

  /// The repository, as [MPLocator.mpProjectScope]: the paths of the files of
  /// every repository start the same. Empty without a draft.
  String get projectScope => switch (_address) {
    final MPUnderockAddress address =>
      '${address.owner}/${address.repository}:',
    null => '',
  };

  /// The draft, once it is read.
  MPUnderockStartReady? _draft;

  /// Why the draft can't be opened, `null` when it can.
  MPUnderockStartFailure? _failure;

  MPUnderockDocuments? _documents;

  MPUnderockReload? _reloader;

  MPUnderockFileRename? _rename;

  MPUnderockDiagnostics? _diagnostics;

  MPUnderockSaveStates? _saveStates;

  /// What follows the project and its tabs, once the app is there.
  ReactionDisposer? _stopFollowing;

  /// Whether the shell knows that the person must log in again.
  bool _isSessionExpired = false;

  bool _isShutDown = false;

  /// Whether the person knows that the settings were not read, if so.
  bool _areUnreadSettingsTold = false;

  /// Whether the shell opened the link in read-only.
  bool _isReadOnlyAtFirst = false;

  MPUnderockGestureEnd? _gestureEnd;

  late final MPUnderockFocus _focus;

  MPUnderockHost._(this._browser) : isInFrame = _browser.isInFrame {
    /// Not on demand: F6 leaves the frame even before Flutter starts.
    _focus = MPUnderockFocus(browser: _browser, leave: _leaveFrame);
  }

  bool _leaveFrame({
    required bool isBackward,
    required MPUnderockFocusCause cause,
  }) =>
      _link?.notify(_focusGroup, 'focus/leave', <String, Object?>{
        'direction': isBackward ? 'backward' : 'forward',
        'cause': cause.name,
      }) ??
      false;

  /// What shows a file of the draft in the shell, `null` without a shell.
  MPUnderockFileManager? get fileManager => switch ((_draft, _link)) {
    (final MPUnderockStartReady draft, final MPUnderockLink link) =>
      MPUnderockFileManager(draft.fileSystem, link, _rename!),
    _ => null,
  };

  /// Goes around the whole app, or around its failure page.
  Widget appBuilder(BuildContext context, Widget? child) {
    followProject();
    _tellUnreadSettings();

    return _focus.wrap(context, child);
  }

  /// Says once, over the first image of the app, that the settings were not
  /// read.
  void _tellUnreadSettings() {
    final MPUnderockStartReady? draft = _draft;

    if ((draft == null) ||
        draft.settingsStore.isRead ||
        _areUnreadSettingsTold) {
      return;
    }

    _areUnreadSettingsTold = true;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => MPUnderockNotice.show(
        MPUnderockMessages.settingsNotRead(isInFrame: isInFrame),
      ),
    );
  }

  /// Finds what is around Mapiah. In a frame, it waits until the shell opens
  /// the link, and the shell names the draft. Otherwise the address of
  /// [page] does. [clientVersion] is the version of Mapiah.
  static Future<MPUnderockHost> open({
    required MPUnderockBrowser browser,
    required Uri page,
    required Future<String> clientVersion,
  }) async {
    final MPUnderockHost host = MPUnderockHost._(browser);

    if (host.isInFrame) {
      await host._openLink(page: page, clientVersion: clientVersion);
    } else {
      host._address = MPUnderockAddress.tryParse(page);
    }

    return host;
  }

  Future<void> _openLink({
    required Uri page,
    required Future<String> clientVersion,
  }) async {
    final MPUnderockLink link = MPUnderockLink(
      port: await MPUnderockOpening.open(_browser),
      methods: _methods,
      onError: (Object error, StackTrace stackTrace) => MPLocator().mpLog.e(
        'A message of the shell failed',
        error: error,
        stackTrace: stackTrace,
      ),
    );

    _link = link;

    try {
      final Map<String, Object?> welcome = await link.initialize(
        clientVersion: await clientVersion,
        capabilities: _capabilities,
      );

      _address = MPUnderockAddress.fromProject(welcome['project'], page: page);

      _isReadOnlyAtFirst = welcome['readOnly'] == true;

      final Object? appearance = welcome['appearance'];

      if (appearance is Map<String, Object?>) {
        _applyAppearance(appearance);
      }
    } on MPUnderockLinkException catch (error) {
      MPLocator().mpLog.e('The shell did not open the link', error: error);
    }
  }

  late final Map<String, MPUnderockMethod> _methods =
      <String, MPUnderockMethod>{
        'document/open': MPUnderockRequest(MPUnderockLane.ordered, _open),
        'appearance/changed': MPUnderockNotification(
          MPUnderockLane.immediate,
          _applyAppearance,
        ),
        'document/flush': MPUnderockRequest(
          MPUnderockLane.ordered,
          (_) => _flush(),
          timeout: mpUnderockSaveTimeout,
          onTimeout: () => _flushAnswer(_draft?.draftSaver.unsavedFiles),
        ),
        'document/reload': MPUnderockRequest(MPUnderockLane.ordered, _reload),
        'reveal': MPUnderockNotification(MPUnderockLane.ordered, _reveal),
        'diagnostics/set': MPUnderockNotification(
          MPUnderockLane.ordered,
          (Map<String, Object?> params) => _diagnostics?.set(
            MPUnderockShellDiagnostic.listFrom(params['items']),
          ),
        ),
        'access/changed': MPUnderockNotification(
          MPUnderockLane.ordered,
          _changeAccess,
        ),
        'focus/enter': MPUnderockNotification(
          MPUnderockLane.afterReading,
          (Map<String, Object?> params) => _focus.enter(_targetOf(params)),
        ),
        'session/renewed': MPUnderockNotification(
          MPUnderockLane.immediate,
          (_) => _renewSession(),
        ),
        'shutdown': MPUnderockNotification(
          MPUnderockLane.immediate,
          (_) => _shutDown(),
        ),
      };

  /// Reads the draft. [client] and [context] are those of
  /// [MPUnderockStart.prepare].
  Future<MPUnderockStartResult> readDraft({
    required http.Client client,
    p.Context? context,
  }) async {
    final MPUnderockStartResult result = (isInFrame && (_address == null))
        ? const MPUnderockStartFailure(MPUnderockStartProblem.noLink)
        : await MPUnderockStart.prepare(
            address: _address,
            client: client,
            context: context,
            onSessionExpired: _expireSession,
            onCompilationStarted: (String id) => _link?.notify(
              _compilationGroup,
              'compilation/started',
              <String, Object?>{'id': id},
            ),
          );

    switch (result) {
      case MPUnderockStartReady():
        _attach(result);
      case MPUnderockStartFailure():
        _failure = result;

        /// The shell must not wait for a project that never comes.
        _endReading();
    }

    return result;
  }

  /// The project is read: the messages of the shell that wait are treated.
  void _endReading() => _link?.endReading();

  void _attach(MPUnderockStartReady draft) {
    _draft = draft;
    _documents = MPUnderockDocuments(draft.fileSystem);

    final MPUnderockReload reloader = MPUnderockReload(
      fileSystem: draft.fileSystem,
      saver: draft.draftSaver,
      onTabsClosed: MPUnderockClosedTabsDialog.show,
      waitForGesture: () async => await _gestureEnd?.wait(),
    );

    _reloader = reloader;
    _rename = MPUnderockFileRename(
      client: draft.client,
      fileSystem: draft.fileSystem,
      saver: draft.draftSaver,
      reload: reloader,
    );

    /// The drawings keep the lines of their elements from now on.
    MPLocator().mpIDEBridgeController;
    _diagnostics = MPUnderockDiagnostics(
      fileSystem: draft.fileSystem,
      rootFile: draft.rootFile,
    );
    _browser.confirmLeaving(
      () =>
          !_isShutDown &&
          (draft.draftSaver.unsavedFiles.isNotEmpty ||
              (draft.imagePicker.sendingPath != null)),
    );

    if (_isReadOnlyAtFirst) {
      _setReadOnly(MPUnderockMessages.readOnlyReason);
    }

    if (_link != null) {
      _saveStates = MPUnderockSaveStates(
        fileSystem: draft.fileSystem,
        saver: draft.draftSaver,
        onChange: _tellSaveState,
      );
    }
  }

  void _tellSaveState(String path, MPUnderockSaveState state) =>
      _link?.notify(_saveGroup, 'document/saveState', <String, Object?>{
        'file': path,
        'state': state.step.name,
        'code': ?state.code,
      });

  /// Writes every text that waits (T-PMW-19), then the line of an image that
  /// is on its way: the image itself counts as a text that waits. A queue that
  /// stopped gets a new try, as before a compilation: the person may have
  /// logged in again, or ended the update of the draft.
  Future<Map<String, Object?>> _flush() async {
    final MPUnderockStartReady? draft = _draft;

    if (draft == null) {
      return _flushAnswer(null);
    }

    draft.fileSystem.queue.resume();
    draft.settingsStore.resume();

    MPUnderockSaveReport report = await draft.draftSaver.saveAll();

    /// The texts don't wait for a slow image.
    if (draft.imagePicker.isBusy &&
        await draft.imagePicker.settle(timeout: mpUnderockSaveTimeout)) {
      report = await draft.draftSaver.saveAll();
    }

    return _flushAnswer(report.unsaved);
  }

  /// A drawing without a name has no path to give.
  Map<String, Object?> _flushAnswer(List<MPUnderockUnsavedFile>? unsaved) =>
      <String, Object?>{
        'unsaved': <String>[
          for (final MPUnderockUnsavedFile file
              in unsaved ?? const <MPUnderockUnsavedFile>[])
            ?file.path,
          ?_draft?.imagePicker.sendingPath,
        ],
      };

  /// Says which file is on top, from the end of the reading of the project
  /// (T-PMW-25). A draft without a root file has no project to read.
  void followProject() {
    final MPUnderockStartReady? draft = _draft;
    final MPUnderockDocuments? documents = _documents;

    if ((_link == null) ||
        (documents == null) ||
        (_stopFollowing != null) ||
        _isShutDown) {
      return;
    }

    _gestureEnd = MPUnderockGestureEnd();

    bool isRead = draft!.rootFile == null;
    String? told;
    bool isTold = false;

    _stopFollowing = autorun((_) {
      isRead = isRead || documents.isProjectRead;

      if (!isRead) {
        return;
      }

      final String? shown = documents.shownPath;

      if (!isTold || (shown != told)) {
        isTold = true;
        told = shown;
        _link?.notify(_openGroup, 'document/shown', <String, Object?>{
          'file': shown,
        });
      }

      _endReading();
    });
  }

  Future<Map<String, Object?>> _open(Map<String, Object?> params) async {
    final Object? file = params['file'];
    final bool takesFocus = _flagOf(params, 'focus');

    if ((file is! String) || !MPUnderockAddress.isValidPath(file)) {
      throw const MPUnderockInvalidParams('file');
    }

    /// Without a draft, the failure page is there.
    final MPUnderockOpenProblem? problem = (_documents == null)
        ? MPUnderockOpenProblem.unreadable
        : await _documents!.open(
            file,
            beforeShowing: takesFocus ? _focus.take : () {},
          );

    return <String, Object?>{'ok': problem == null, 'error': ?problem?.code};
  }

  Future<Map<String, Object?>> _reload(Map<String, Object?> params) async {
    final Object? files = params['files'];

    if ((files != null) &&
        ((files is! List<Object?>) ||
            !files.every(
              (Object? file) =>
                  (file is String) && MPUnderockAddress.isValidPath(file),
            ))) {
      throw const MPUnderockInvalidParams('files');
    }

    await _reloader?.run(
      files: (files as List<Object?>?)?.cast<String>().toSet(),
      discards: _flagOf(params, 'discard'),
    );

    return const <String, Object?>{};
  }

  /// Lets nobody change the files, or lets them again (T-PMW-22). The change
  /// of a gesture that is under way still counts: the shell asks for the
  /// texts that wait just after.
  Future<void> _changeAccess(Map<String, Object?> params) async {
    final Object? isReadOnly = params['readOnly'];
    final Object? reason = params['reason'];

    if (isReadOnly is! bool) {
      throw const MPUnderockInvalidParams('readOnly');
    }

    if (reason is! String?) {
      throw const MPUnderockInvalidParams('reason');
    }

    if (!isReadOnly) {
      _setReadOnly(null);

      return;
    }

    final bool isGiven = reason?.trim().isNotEmpty ?? false;

    _setReadOnly(isGiven ? reason : MPUnderockMessages.readOnlyReason);
    await _gestureEnd?.wait();
  }

  void _setReadOnly(String? reason) {
    final MPUnderockStartReady? draft = _draft;

    /// Without a draft, the failure page says what to do.
    if (draft != null) {
      draft.draftSaver.isReadOnly = reason != null;
      _focus.cover(reason);
    }
  }

  Future<void> _reveal(Map<String, Object?> params) async {
    final bool takesFocus = _flagOf(params, 'focus');

    await _documents?.reveal(
      MPUnderockLineTarget.listFrom(params['targets']),
      opens: _flagOf(params, 'open'),
      takesFocus: takesFocus,
      beforeShowing: takesFocus ? _focus.take : () {},
    );
  }

  static bool _flagOf(Map<String, Object?> params, String name) {
    final Object flag = params[name] ?? false;

    return (flag is bool) ? flag : throw MPUnderockInvalidParams(name);
  }

  /// Follows the size of the text the person chose in the shell. Its theme
  /// is ignored: Mapiah has no dark one.
  void _applyAppearance(Map<String, Object?> params) {
    final Object? scale = params['textScale'];

    if (scale is num) {
      _browser.setTextScale(
        scale.toDouble().clamp(mpUnderockMinTextScale, mpUnderockMaxTextScale),
      );
    }
  }

  static MPUnderockFocusTarget _targetOf(Map<String, Object?> params) =>
      MPUnderockFocusTarget.values.asNameMap()[params['target']] ??
      (throw const MPUnderockInvalidParams('target'));

  void _expireSession() {
    if (_isSessionExpired) {
      return;
    }

    _isSessionExpired = true;
    _link?.notify(_sessionGroup, 'session/expired', const <String, Object?>{});
  }

  /// The person logged in again. Without a draft, Mapiah starts again: no
  /// text is lost.
  void _renewSession() {
    _isSessionExpired = false;

    if (_failure?.problem == MPUnderockStartProblem.sessionExpired) {
      _browser.reload();

      return;
    }

    final MPUnderockWriteQueue? queue = _draft?.fileSystem.queue;

    if (queue?.stopReason == MPUnderockStopReason.sessionExpired) {
      queue!.resume();
    }

    _draft?.settingsStore.resume();
  }

  /// The shell takes the frame away: nothing is written any more
  /// (T-PMW-24).
  void _shutDown() {
    _isShutDown = true;
    _stopFollowing?.call();
    _saveStates?.dispose();
    _diagnostics?.dispose();
    _gestureEnd?.dispose();
    _draft?.draftSaver.dispose();
    _draft?.settingsStore.dispose();
    _link?.close();
  }
}
