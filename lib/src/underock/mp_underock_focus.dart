// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:mapiah/src/underock/mp_underock_browser.dart';
import 'package:mapiah/src/underock/mp_underock_constants.dart';

/// The control that takes the focus when it enters the frame (T-PMW-33).
enum MPUnderockFocusTarget { first, last, previous }

/// Why the focus leaves the frame (T-PMW-31).
enum MPUnderockFocusCause {
  /// F6.
  key,

  /// Tab, past the last control or before the first one.
  edge,
}

/// The focus of the keyboard between Mapiah and the shell around its frame.
///
/// Mapiah never takes the focus by itself (T-PMW-34): while the page does not
/// have it, [_gate] is shut and no control of Mapiah can ask for it, however
/// late a file finishes to load. The gate opens when the person or the shell
/// gives the focus to the frame.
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

  /// The last control that had the focus.
  FocusNode? _last;

  /// The control that keeps the focus a short time after it entered: the
  /// browser may give it to another one just after.
  FocusNode? _held;

  Timer? _timer;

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
            leave(isBackward: isBackward, cause: MPUnderockFocusCause.key),
      );

    if (_browser.isInFrame) {
      _browser.listenFocusLoss(_lose);
    }
  }

  /// Starts to follow the focus, once Flutter is there.
  void attach() {
    _isAttached = true;
    FocusManager.instance.addListener(_follow);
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

    if (node == null) {
      return;
    }

    _held = node;
    _timer = Timer(mpUnderockFocusHoldTime, _release);
    node.requestFocus();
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
    if (_gate.descendantsAreFocusable) {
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
  }

  /// The control of Mapiah that has the focus.
  FocusNode? get _focused {
    final FocusNode? node = FocusManager.instance.primaryFocus;

    return ((node == null) ||
            (node is FocusScopeNode) ||
            !node.ancestors.contains(_gate))
        ? null
        : node;
  }

  void _follow() {
    final FocusNode? held = _held;

    if ((held != null) && (FocusManager.instance.primaryFocus != held)) {
      if (held.canRequestFocus && (held.context != null)) {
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

  FocusNode? _find(MPUnderockFocusTarget target) {
    final FocusScopeNode? scope = _shownScope;

    if (scope == null) {
      return null;
    }

    final FocusNode? last = _last;

    if ((target == MPUnderockFocusTarget.previous) &&
        (last?.context != null) &&
        last!.canRequestFocus &&
        last.ancestors.contains(scope)) {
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
      child: widget.child,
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
