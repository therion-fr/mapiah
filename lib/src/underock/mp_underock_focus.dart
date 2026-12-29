// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/controllers/mp_workspace_window_controller.dart';
import 'package:mapiah/src/underock/mp_underock_browser.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';
import 'package:mapiah/src/underock/mp_underock_veil.dart';
import 'package:mapiah/src/widgets/mp_dialog_buttons_widget.dart';

/// The control that takes the focus when it enters the frame (T-PMW-33).
enum MPUnderockFocusTarget { first, last, previous }

/// Why the focus leaves the frame (T-PMW-31).
enum MPUnderockFocusCause {
  /// F6, past the last pane or before the first one.
  key,

  /// Tab, past the last control or before the first one.
  edge,
}

/// The focus of the keyboard between Mapiah and the shell around its frame.
///
/// Mapiah never takes the focus by itself (T-PMW-34): while the page does not
/// have it, [_gate] is shut and no control of Mapiah can ask for it, however
/// late a file finishes to load. The web engine asks the browser without a
/// control, as when the veil leaves: the gate stops it too. The gate opens
/// when the person or the shell gives the focus to the frame.
class MPUnderockFocus {
  final MPUnderockBrowser _browser;

  /// Tells the shell that the focus leaves. Returns false when nobody takes
  /// it.
  final bool Function({
    required bool isBackward,
    required MPUnderockFocusCause cause,
  })
  _leave;

  /// Holds every control of Mapiah, and is none itself.
  final FocusNode _gate;

  /// The veil, the only control of Mapiah while it is there.
  final FocusNode _veil = FocusNode(debugLabel: 'Veil of Mapiah');

  /// Why the person can't change the files, `null` when they can.
  final ValueNotifier<String?> _veilReason = ValueNotifier<String?>(null);

  /// The last control that had the focus, the veil apart.
  FocusNode? _last;

  /// The control that keeps the focus after it entered, until [_check] finds
  /// it settled: the browser may give it to another one just after.
  FocusNode? _held;

  /// Whether [_held] gives the focus back for a frame, to get it again.
  bool _isAskingAgain = false;

  Timer? _timer;

  /// Whether the veil just left: [_last] is to have the focus again, so what
  /// has it meanwhile does not count.
  bool _isReturning = false;

  /// Whether Flutter is there.
  bool _isAttached = false;

  MPUnderockFocus({
    required MPUnderockBrowser browser,
    required bool Function({
      required bool isBackward,
      required MPUnderockFocusCause cause,
    })
    leave,
  }) : _browser = browser,
       _leave = leave,
       _gate = FocusNode(
         debugLabel: 'Frame of Mapiah',
         canRequestFocus: false,
         skipTraversal: true,
         descendantsAreFocusable: !browser.isInFrame || browser.hasFocus,
       ) {
    _browser
      ..listenFocusArrival(_arrive)
      ..listenLeavingKey(
        ({required bool isBackward}) =>
            _moveToPane(isBackward: isBackward) ||
            leave(isBackward: isBackward, cause: MPUnderockFocusCause.key),
      );

    if (_browser.isInFrame) {
      _browser
        ..listenFocusLoss(_lose)
        ..refuseFocus(() => _isShut && !_browser.hasFocus);
    }
  }

  /// F6 first goes through the panes of the window, and leaves past the last
  /// one, or past the first one with Shift. Returns false when it is to leave:
  /// also from a dialog, from the veil and before Flutter is there.
  bool _moveToPane({required bool isBackward}) {
    if (!_isAttached || _isVeiled) {
      return false;
    }

    if (_isDialogOpen) {
      return false;
    }

    /// The control that keeps the focus would take it back.
    _release();

    return _window.moveToPane?.call(isBackward ? -1 : 1, wraps: false) ?? false;
  }

  static MPWorkspaceWindowController get _window =>
      MPLocator().mpGeneralController.activeWindow;

  /// Whether a dialog is over the window: a route, or one that is not, as the
  /// help.
  bool get _isDialogOpen =>
      (_window.navigatorKey.currentState?.canPop() ?? false) ||
      _gate.descendants.whereType<FocusScopeNode>().any(
        (FocusScopeNode scope) =>
            scope.context
                ?.findAncestorWidgetOfExactType<MPDialogKeysWidget>() !=
            null,
      );

  bool get _isShut => !_gate.descendantsAreFocusable;

  /// Starts to follow the focus, once Flutter is there.
  void attach() {
    _isAttached = true;
    FocusManager.instance.addListener(_follow);

    if (_isVeiled) {
      _afterFrame(_focusVeil);
    }
  }

  void detach() {
    _isAttached = false;
    FocusManager.instance.removeListener(_follow);
    _release();
  }

  /// The shell asks Mapiah to take the focus, for a file about to show.
  void take() {
    _gate.descendantsAreFocusable = true;
    _browser.takeFocus();
  }

  /// Gives the focus to [target]. Without the focus of the browser, the
  /// person is already elsewhere.
  void enter(MPUnderockFocusTarget target) {
    if (!_browser.hasFocus) {
      return;
    }

    _gate.descendantsAreFocusable = true;
    _release();

    final FocusNode? node = _find(target);

    if (node != null) {
      _hold(node);
    }
  }

  /// Gives the focus to [node], which keeps it until it is settled.
  void _hold(FocusNode node) {
    _release();
    _held = node;
    node.requestFocus();
    _checkLater(node, goodChecks: 0, checksLeft: mpUnderockFocusMaxChecks);
  }

  /// Checks [node] once the delay is over and a frame is drawn: on a slow
  /// computer, the browser moves the focus with a frame that comes late.
  void _checkLater(
    FocusNode node, {
    required int goodChecks,
    required int checksLeft,
  }) => _timer = Timer(mpUnderockFocusHoldTime, () {
    _afterFrame(() {
      if (_held == node) {
        _check(node, goodChecks: goodChecks, checksLeft: checksLeft - 1);
      }
    });
  });

  void _check(
    FocusNode node, {
    required int goodChecks,
    required int checksLeft,
  }) {
    final bool isGood = !_isText(node) || _browser.isTextFocused;
    final int count = isGood ? goodChecks + 1 : 0;

    if ((count == mpUnderockFocusGoodChecks) || (checksLeft == 0)) {
      _release();

      return;
    }

    if (isGood) {
      _checkLater(node, goodChecks: count, checksLeft: checksLeft);
    } else {
      _askAgain(node, checksLeft: checksLeft);
    }
  }

  static bool _isText(FocusNode node) =>
      node.context?.findAncestorStateOfType<EditableTextState>() != null;

  /// Flutter has the focus on [node], a text field, but the browser took it
  /// from the element that gets the keys. Flutter gives it to that element
  /// again only when the field gets the focus. The next check waits for that:
  /// when a frame takes longer than the delay, it would come with the same
  /// frame, find no focus yet and take it from the field again, each time.
  void _askAgain(FocusNode node, {required int checksLeft}) {
    _isAskingAgain = true;
    FocusManager.instance.rootScope.requestScopeFocus();
    _afterFrame(() {
      if (_held == node) {
        _isAskingAgain = false;
        node.requestFocus();
        _checkLater(node, goodChecks: 0, checksLeft: checksLeft);
      }
    });
  }

  bool get _isVeiled => _veilReason.value != null;

  /// Covers Mapiah and says [reason], or uncovers it when it is `null`. The
  /// veil takes the focus Mapiah has, and gives it back.
  void cover(String? reason) {
    final bool wasVeiled = _isVeiled;

    _veilReason.value = reason;

    if (_isAttached && (_isVeiled != wasVeiled)) {
      _release();

      if (_isVeiled) {
        _afterFrame(_focusVeil);
      } else {
        /// The browser first drops the focus with the element of the veil, and
        /// Flutter gives it to any control: a text field that took it before
        /// would get no key.
        _isReturning = true;
        _afterFrame(() {
          if (_isReturning && (_timer == null)) {
            _timer = Timer(mpUnderockFocusHoldTime, _uncover);
          }
        });
      }
    }
  }

  /// The controls can have the focus, or not any more, once they are built
  /// again.
  static void _afterFrame(void Function() callback) => WidgetsBinding.instance
    ..addPostFrameCallback((_) => callback())
    ..scheduleFrame();

  void _focusVeil() {
    if (_isVeiled && _browser.hasFocus) {
      _veil.requestFocus();
    }
  }

  void _uncover() {
    _release();

    if (_isVeiled || !_browser.hasFocus) {
      return;
    }

    final FocusNode? node = _find(MPUnderockFocusTarget.previous);
    final MPWorkspaceWindowController window = _window;

    /// A file that was read again has a new control in its tab.
    if ((node != _last) && (window.activeFilename != null) && !_isDialogOpen) {
      window.requestTabFocus();
      _afterFrame(() {
        final FocusNode? focused = _focused;

        if (focused != null) {
          _hold(focused);
        }
      });
    } else if (node != null) {
      _hold(node);
    }
  }

  /// Leaves past an edge with Tab. Returns false when nobody takes the
  /// focus.
  bool leaveEdge({required bool isBackward}) {
    _release();

    return _leave(isBackward: isBackward, cause: MPUnderockFocusCause.edge);
  }

  /// The focus comes to the page, or is about to. What asked for it while
  /// the gate was shut did not get it: after the time the shell needs to name
  /// a control, the last one takes it.
  void _arrive() {
    if (!_isShut) {
      return;
    }

    _gate.descendantsAreFocusable = true;
    _timer = Timer(mpUnderockFocusHoldTime, () {
      _release();

      if (_browser.hasFocus && (_focused == null)) {
        _find(MPUnderockFocusTarget.previous)?.requestFocus();
      }
    });
  }

  /// The focus leaves the page. The gate shuts once nothing below it has the
  /// focus: otherwise Flutter would give it to what holds the gate, and take
  /// it back from the shell.
  void _lose() {
    _release();

    if (_isAttached) {
      FocusManager.instance.rootScope.requestScopeFocus();
    }

    scheduleMicrotask(() {
      if (!_browser.hasFocus) {
        _gate.descendantsAreFocusable = false;
      }
    });
  }

  void _release() {
    _timer?.cancel();
    _timer = null;
    _held = null;
    _isAskingAgain = false;
    _isReturning = false;
  }

  /// The person chooses a control with a pointer: none keeps the focus.
  void _releaseHeld() {
    if (_held != null) {
      _release();
    }
  }

  /// The control of Mapiah that has the focus.
  FocusNode? get _focused {
    final FocusNode? node = FocusManager.instance.primaryFocus;

    return ((node == null) ||
            (node is FocusScopeNode) ||
            (node == _veil) ||
            !node.ancestors.contains(_gate))
        ? null
        : node;
  }

  void _follow() {
    if (_isReturning || _isAskingAgain) {
      return;
    }

    final FocusNode? held = _held;

    if ((held != null) && (FocusManager.instance.primaryFocus != held)) {
      /// A dialog that opens takes the focus.
      if (held.canRequestFocus &&
          (held.context != null) &&
          ((held == _veil) || _isShown(held))) {
        held.requestFocus();

        return;
      }

      _release();
    }

    _last = _focused ?? _last;
  }

  /// The page or the dialog on top.
  FocusScopeNode? get _shownScope {
    FocusScopeNode? childOf(FocusScopeNode? parent) => _gate.descendants
        .whereType<FocusScopeNode>()
        .where((FocusScopeNode scope) => scope.enclosingScope == parent)
        .lastOrNull;

    final FocusScopeNode? navigator = childOf(_gate.enclosingScope);

    if (navigator == null) {
      return null;
    }

    final FocusNode? top = navigator.focusedChild;

    return (top is FocusScopeNode) ? top : (childOf(navigator) ?? navigator);
  }

  /// Whether [node] is in the page or the dialog on top, or in an option
  /// window, which is above the page but in none of its scopes.
  bool _isShown(FocusNode node) {
    final FocusScopeNode? scope = _shownScope;

    return (scope != null) &&
        (node.ancestors.contains(scope) ||
            ((node.enclosingScope == scope.enclosingScope) && !_isDialogOpen));
  }

  FocusNode? _find(MPUnderockFocusTarget target) {
    if (_isVeiled) {
      return _veil;
    }

    final FocusScopeNode? scope = _shownScope;

    if (scope == null) {
      return null;
    }

    final FocusNode? last = _last;

    if ((target == MPUnderockFocusTarget.previous) &&
        (last?.context != null) &&
        last!.canRequestFocus &&
        _isShown(last)) {
      return last;
    }

    final bool isFromEnd = target == MPUnderockFocusTarget.last;
    FocusNode node = scope;

    /// The first stop of a page may be a scope with stops of its own.
    while (node is FocusScopeNode) {
      final FocusTraversalPolicy policy =
          FocusTraversalGroup.maybeOfNode(node) ??
          ReadingOrderTraversalPolicy();
      final FocusNode? next = isFromEnd
          ? policy.findLastFocus(node, ignoreCurrentFocus: true)
          : policy.findFirstFocus(node, ignoreCurrentFocus: true);

      if ((next == null) || (next == node)) {
        return null;
      }

      node = next;
    }

    return node;
  }

  /// Puts what follows the focus around [child], the navigator of an app.
  Widget wrap(BuildContext context, Widget? child) =>
      _MPUnderockShellWidget(focus: this, child: child!);
}

class _MPUnderockShellWidget extends StatefulWidget {
  final MPUnderockFocus focus;

  final Widget child;

  const _MPUnderockShellWidget({required this.focus, required this.child});

  @override
  State<_MPUnderockShellWidget> createState() => _MPUnderockShellWidgetState();
}

class _MPUnderockShellWidgetState extends State<_MPUnderockShellWidget> {
  /// Screen readers get the controls without a button to turn them on.
  final SemanticsHandle _semantics = SemanticsBinding.instance
      .ensureSemantics();

  @override
  void initState() {
    super.initState();
    widget.focus.attach();
  }

  @override
  void dispose() {
    widget.focus.detach();
    _semantics.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Actions(
    actions: <Type, Action<Intent>>{
      NextFocusIntent: _MPNextFocusAction(widget.focus),
      PreviousFocusIntent: _MPPreviousFocusAction(widget.focus),
    },
    child: Focus.withExternalFocusNode(
      focusNode: widget.focus._gate,
      includeSemantics: false,
      child: ValueListenableBuilder<String?>(
        valueListenable: widget.focus._veilReason,
        builder: (BuildContext _, String? reason, Widget? child) =>
            MPUnderockVeil(
              reason: reason,
              focusNode: widget.focus._veil,
              onLeave: widget.focus.leaveEdge,
              child: child!,
            ),
        child: Listener(
          onPointerDown: (_) => widget.focus._releaseHeld(),
          child: widget.child,
        ),
      ),
    ),
  );
}

class _MPNextFocusAction extends NextFocusAction {
  final MPUnderockFocus _focus;

  _MPNextFocusAction(this._focus);

  @override
  bool invoke(NextFocusIntent intent) {
    _focus._release();

    return super.invoke(intent) || _focus.leaveEdge(isBackward: false);
  }
}

class _MPPreviousFocusAction extends PreviousFocusAction {
  final MPUnderockFocus _focus;

  _MPPreviousFocusAction(this._focus);

  @override
  bool invoke(PreviousFocusIntent intent) {
    _focus._release();

    return super.invoke(intent) || _focus.leaveEdge(isBackward: true);
  }
}
