// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:mapiah/src/widgets/mp_dialog_buttons_widget.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:mapiah/src/auxiliary/mp_display_aux.dart';
import 'package:mapiah/src/auxiliary/mp_interaction_aux.dart';
import 'package:mapiah/src/auxiliary/mp_locator.dart';
import 'package:mapiah/src/auxiliary/mp_shortcut.dart';
import 'package:mapiah/src/auxiliary/mp_text_context_menu_aux.dart';
import 'package:mapiah/src/constants/mp_constants.dart';
import 'package:mapiah/src/controllers/th2_file_edit_controller.dart';
import 'package:mapiah/src/controllers/th2_file_edit_overlay_window_controller.dart';
import 'package:mapiah/src/controllers/types/mp_window_type.dart';
import 'package:mapiah/src/widgets/mp_workspace_window_scope.dart';
import 'package:mapiah/src/widgets/types/mp_overlay_window_type.dart';
import 'package:mapiah/src/widgets/mp_panel_title_mover_widget.dart';
import 'package:mapiah/src/widgets/mp_popped_out_overlay_window_scope.dart';
import 'package:mapiah/src/widgets/mp_sideways_scroll_widget.dart';
import 'package:mapiah/src/widgets/types/mp_widget_position_type.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobx/mobx.dart' hide Listener;

class MPOverlayWindowWidget extends StatefulWidget {
  final TH2FileEditController th2FileEditController;
  final String title;
  final List<Widget> children;

  /// What stays in view below the title and the [children], which scroll.
  final Widget? bottom;
  final MPOverlayWindowType overlayWindowType;
  final Offset outerAnchorPosition;
  final MPWidgetPositionType innerAnchorType;
  final ValueChanged<KeyDownEvent>? onKeyDownEvent;
  final ValueChanged<KeyUpEvent>? onKeyUpEvent;

  /// Whether all of the [children] can be as narrow as a sub-panel, whatever
  /// the size of the text, by getting narrower or going to another line. The
  /// other windows scroll sideways there.
  final bool fitsPanelWidth;

  const MPOverlayWindowWidget({
    super.key,
    required this.th2FileEditController,
    required this.title,
    required this.overlayWindowType,
    required this.children,
    this.bottom,
    required this.outerAnchorPosition,
    required this.innerAnchorType,
    this.onKeyDownEvent,
    this.onKeyUpEvent,
    this.fitsPanelWidth = false,
  });

  @override
  State<MPOverlayWindowWidget> createState() => _MPOverlayWindowWidgetState();
}

class _MPOverlayWindowWidgetState extends State<MPOverlayWindowWidget> {
  late final TH2FileEditController th2FileEditController;
  late final TH2FileEditOverlayWindowController overlayWindowController;
  late Offset position;
  final GlobalKey _windowKey = GlobalKey();

  final ScrollController _scrollController = ScrollController();
  final ScrollController _horizontalScrollController = ScrollController();
  final FocusNode _paneFocusNode = FocusNode(
    debugLabel: 'MPOverlayWindow',
    skipTraversal: true,
  );
  bool _initialPositionSet = false;

  /// Whether this window goes back into the drawing area after this frame.
  bool _isFitScheduled = false;
  late final ReactionDisposer _stopFollowingDrawingArea;
  LogicalKeyboardKey? logicalKeyPressed;

  bool _isRightDragging = false;

  Offset? _rightDragStartGlobal;
  Offset? _rightDragStartPosition;

  @override
  void initState() {
    super.initState();

    th2FileEditController = widget.th2FileEditController;
    overlayWindowController = th2FileEditController.overlayWindowController;
    position = widget.outerAnchorPosition;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _updateCoordinates();
    });
    _stopFollowingDrawingArea = reaction(
      (_) => th2FileEditController.screenBoundingBox,
      (Rect _) => _scheduleFitInDrawingArea(),
    );
  }

  @override
  void dispose() {
    _stopFollowingDrawingArea();
    overlayWindowController.paneFocusNodes.remove(_paneFocusNode);
    _paneFocusNode.dispose();
    _scrollController.dispose();
    _horizontalScrollController.dispose();
    super.dispose();
  }

  void _updateCoordinates() {
    if (!mounted ||
        (context
                .getInheritedWidgetOfExactType<
                  MPPoppedOutOverlayWindowScope
                >() !=
            null)) {
      return;
    }

    if (!_initialPositionSet) {
      final RenderBox? renderBox =
          _windowKey.currentContext?.findRenderObject() as RenderBox?;

      if (renderBox != null) {
        final Size size = renderBox.size;

        setState(() {
          Offset newPosition = widget.outerAnchorPosition;

          switch (widget.innerAnchorType) {
            case MPWidgetPositionType.bottomCenter:
              newPosition =
                  widget.outerAnchorPosition -
                  Offset(size.width / 2, size.height);
            case MPWidgetPositionType.bottomLeft:
              newPosition = widget.outerAnchorPosition - Offset(0, size.height);
            case MPWidgetPositionType.bottomRight:
              newPosition =
                  widget.outerAnchorPosition - Offset(size.width, size.height);
            case MPWidgetPositionType.center:
              newPosition =
                  widget.outerAnchorPosition -
                  (Offset(size.width, size.height) / 2);
            case MPWidgetPositionType.centerLeft:
              newPosition =
                  widget.outerAnchorPosition - Offset(0, size.height / 2);
            case MPWidgetPositionType.centerRight:
              newPosition =
                  widget.outerAnchorPosition -
                  Offset(size.width, size.height / 2);
            case MPWidgetPositionType.topCenter:
              newPosition =
                  widget.outerAnchorPosition - Offset(size.width / 2, 0);
            case MPWidgetPositionType.topLeft:
              newPosition = widget.outerAnchorPosition;
            case MPWidgetPositionType.topRight:
              newPosition = widget.outerAnchorPosition - Offset(size.width, 0);
          }

          Rect? thFileBoundingBox = MPInteractionAux.getWidgetRectFromGlobalKey(
            widgetGlobalKey: th2FileEditController.getTH2FileWidgetGlobalKey(),
          );

          thFileBoundingBox ??= th2FileEditController.screenBoundingBox;

          /// Up to here newPosition is the position inside the TH2FileWidget
          /// window. Adjusting it to global coordinates as overlay windows
          /// are positioned in global coordinates.
          newPosition += thFileBoundingBox.topLeft;

          if (thFileBoundingBox.bottom < (newPosition.dy + size.height)) {
            newPosition = Offset(
              newPosition.dx,
              thFileBoundingBox.bottom - size.height,
            );
          }

          if (newPosition.dy < thFileBoundingBox.top) {
            newPosition = Offset(newPosition.dx, thFileBoundingBox.top);
          }

          if (thFileBoundingBox.right < (newPosition.dx + size.width)) {
            newPosition = Offset(
              thFileBoundingBox.right - size.width,
              newPosition.dy,
            );
          }

          if (newPosition.dx < thFileBoundingBox.left) {
            newPosition = Offset(thFileBoundingBox.left, newPosition.dy);
          }

          position = newPosition;
          _initialPositionSet = true;
        });

        if (!_opensInPanel(context)) {
          overlayWindowController.paneFocusNodes.add(_paneFocusNode);
        }

        _popOutAfterFrame(size);
      }
    }
  }

  Rect _getBoundingBoxForClamping() {
    Rect? thFileBoundingBox = MPInteractionAux.getWidgetRectFromGlobalKey(
      widgetGlobalKey: th2FileEditController.getTH2FileWidgetGlobalKey(),
    );

    thFileBoundingBox ??= th2FileEditController.screenBoundingBox;
    return thFileBoundingBox;
  }

  Offset _clampPositionToBoundingBox({
    required Offset newPosition,
    required Size size,
  }) {
    final Rect boundingBox = _getBoundingBoxForClamping();

    if (boundingBox.bottom < (newPosition.dy + size.height)) {
      newPosition = Offset(newPosition.dx, boundingBox.bottom - size.height);
    }

    if (newPosition.dy < boundingBox.top) {
      newPosition = Offset(newPosition.dx, boundingBox.top);
    }

    if (boundingBox.right < (newPosition.dx + size.width)) {
      newPosition = Offset(boundingBox.right - size.width, newPosition.dy);
    }

    if (newPosition.dx < boundingBox.left) {
      newPosition = Offset(boundingBox.left, newPosition.dy);
    }

    return newPosition;
  }

  bool _onSizeChanged(SizeChangedLayoutNotification _) {
    _scheduleFitInDrawingArea();

    return true;
  }

  /// Fits this window in the drawing area after this frame: its size and the
  /// drawing area's change during the layout, too late to build it again.
  void _scheduleFitInDrawingArea() {
    if (!_initialPositionSet || _isFitScheduled) {
      return;
    }

    _isFitScheduled = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _isFitScheduled = false;
        _fitInDrawingArea();
      })
      ..ensureVisualUpdate();
  }

  /// Builds this window again, with the drawing area's largest size, and moves
  /// it only where it is out of the drawing area.
  void _fitInDrawingArea() {
    final RenderBox? renderBox =
        _windowKey.currentContext?.findRenderObject() as RenderBox?;

    if (!mounted || (renderBox == null)) {
      return;
    }

    setState(() {
      position = _clampPositionToBoundingBox(
        newPosition: position,
        size: renderBox.size,
      );
    });
  }

  /// The keys of the window that also work in this overlay window, which isn't
  /// inside of the window's widget, even in its text fields.
  KeyEventResult _onPaneKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }

    final bool isNext = MPShortcut.nextPane.matches(event);

    if (isNext || MPShortcut.previousPane.matches(event)) {
      final BuildContext? drawingContext = th2FileEditController
          .getTH2FileWidgetGlobalKey()
          .currentContext;

      if (drawingContext != null) {
        MPWorkspaceWindowScope.maybeOf(
          drawingContext,
          listen: false,
        )?.moveToPane?.call(isNext ? 1 : -1);
      }

      return KeyEventResult.handled;
    }

    final EditableTextState? field = MPTextContextMenuAux.focusedField;

    if ((field != null) && MPShortcut.openContextMenu.matches(event)) {
      unawaited(MPTextContextMenuAux.open(field));

      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!_initialPositionSet) {
      return;
    }

    if ((event.kind != PointerDeviceKind.mouse) ||
        (event.buttons != kSecondaryMouseButton)) {
      return;
    }

    final RenderBox? renderBox =
        _windowKey.currentContext?.findRenderObject() as RenderBox?;

    if (renderBox == null) {
      return;
    }

    setState(() {
      _isRightDragging = true;
      _rightDragStartGlobal = event.position;
      _rightDragStartPosition = position;
    });
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_isRightDragging) {
      return;
    }

    final Offset? dragStartGlobal = _rightDragStartGlobal;
    final Offset? dragStartPosition = _rightDragStartPosition;

    if ((dragStartGlobal == null) || (dragStartPosition == null)) {
      return;
    }

    final RenderBox? renderBox =
        _windowKey.currentContext?.findRenderObject() as RenderBox?;

    if (renderBox == null) {
      return;
    }

    final Offset delta = event.position - dragStartGlobal;
    final Offset unclamped = dragStartPosition + delta;
    final Offset clamped = _clampPositionToBoundingBox(
      newPosition: unclamped,
      size: renderBox.size,
    );

    setState(() {
      position = clamped;
    });
  }

  void _stopRightDrag() {
    if (!_isRightDragging) {
      return;
    }

    setState(() {
      _isRightDragging = false;
      _rightDragStartGlobal = null;
      _rightDragStartPosition = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    /// In a panel (phase 3A, step 7C), the window fills it: the system's
    /// title bar, or its own title, moves it, so it has no place, clamping or right-button drag.
    if (MPPoppedOutOverlayWindowScope.maybeOf(context) != null) {
      return Material(
        color: Theme.of(context).colorScheme.primaryFixed,
        child: _buildWithBottom(_buildPanelContent(context), isInPanel: true),
      );
    }

    /// The drawing area's size, as its last layout recorded it: its widget
    /// can't be measured here, as it can be on its way out of the tree while
    /// this window still builds.
    final Size maxSize = th2FileEditController.screenBoundingBox.size;

    final double minWidth = (widget.bottom == null)
        ? mpOverlayWindowMinWidth
        : mpOverlayWindowWithBottomMinWidth;

    return Positioned(
      left: position.dx,
      top: position.dy,
      child: Visibility.maintain(
        visible: _initialPositionSet && !_opensInPanel(context),
        child: NotificationListener<SizeChangedLayoutNotification>(
          onNotification: _onSizeChanged,
          child: SizeChangedLayoutNotifier(
            child: Material(
              key: _windowKey,
              color: Theme.of(context).colorScheme.primaryFixed,
              borderRadius: BorderRadius.circular(mpOverlayWindowCornerRadius),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints.loose(maxSize),
                child: Focus(
                  focusNode: _paneFocusNode,
                  onKeyEvent: _onPaneKeyEvent,
                  child: MPPanelKeyForwardingWidget(
                    actuator: th2FileEditController.stateController,
                    autofocus: false,
                    child: _buildWithBottom(
                      _buildScrollableContent(
                        context,
                        minWidth: math.min(minWidth, maxSize.width),
                      ),
                      isInPanel: false,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// [content], which scrolls, with this window's bottom under it: at the
  /// bottom of the panel with [isInPanel], else both as wide as the wider one.
  /// The buttons have their keys in both.
  Widget _buildWithBottom(Widget content, {required bool isInPanel}) {
    final Widget? bottom = widget.bottom;

    if (bottom == null) {
      return MPDialogKeysWidget(child: content);
    }

    final Widget column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Flexible(
          fit: isInPanel ? FlexFit.tight : FlexFit.loose,
          child: content,
        ),
        bottom,
      ],
    );

    return MPDialogKeysWidget(
      child: isInPanel ? column : IntrinsicWidth(child: column),
    );
  }

  /// The title and the content in the drawing area, at least [minWidth] wide
  /// with their margins. Where they are larger than the drawing area, they
  /// scroll both ways, and a bar in the bottom margin shows it sideways.
  Widget _buildScrollableContent(
    BuildContext context, {
    required double minWidth,
  }) {
    return ScrollbarTheme(
      data: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll<Color>(_barColor(context)),
      ),
      child: Scrollbar(
        controller: _horizontalScrollController,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _horizontalScrollController,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(mpOverlayWindowPadding),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: math.max(0, minWidth - (2 * mpOverlayWindowPadding)),
            ),
            child: IntrinsicWidth(
              child: SingleChildScrollView(
                controller: _scrollController,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children:
                      <Widget>[_buildDrawingAreaTitle(context)] +
                      widget.children,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The title in the drawing area, which moves this window with the secondary
  /// button.
  Widget _buildDrawingAreaTitle(BuildContext context) {
    /// No drag pointer here: only the secondary button moves the window in the
    /// drawing area.
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: (_) => _stopRightDrag(),
      onPointerCancel: (_) => _stopRightDrag(),
      child: _opensInPanel(context)
          ? _buildPanelTitleRow(context)
          : _buildTitle(context),
    );
  }

  /// The title and the content in a panel, with their margins. The user can
  /// make a panel narrower than its content, which then also scrolls sideways.
  Widget _buildPanelContent(BuildContext context) {
    final MPWindowType? type = MPOverlayWindowTypeScope.typeOf(context);
    final bool isSubPanel =
        (type == null) || overlayWindowController.isSubPanel(type);

    if (isSubPanel && !widget.fitsPanelWidth) {
      return _buildSubPanelContent(context);
    }

    final Widget content = SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[_buildPanelTitleRow(context)] + widget.children,
      ),
    );

    return Padding(
      padding: const EdgeInsets.all(mpOverlayWindowPadding),
      child: isSubPanel
          ? content
          : LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                    child: IntrinsicWidth(child: content),
                  ),
                );
              },
            ),
    );
  }

  /// The title and the content in a sub-panel, which is as wide as its content
  /// up to a limit. A wider content scrolls sideways under the title, whose
  /// close button stays in view.
  Widget _buildSubPanelContent(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: mpOverlayWindowTitlePadding,
          child: _buildPanelTitleRow(context),
        ),
        Flexible(
          child: MPSidewaysScrollWidget(
            controller: _horizontalScrollController,
            padding: mpOverlayWindowBelowTitlePadding,
            barColor: _barColor(context),
            child: SingleChildScrollView(
              controller: _scrollController,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: widget.children,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The default color of the bar barely shows on this window.
  Color _barColor(BuildContext context) =>
      Theme.of(context).colorScheme.onPrimaryFixedVariant;

  /// Whether this overlay window opens in a panel. In the drawing area it is
  /// then only measured, hidden, with a panel's title, so the panel gets the
  /// place and the size it would have there.
  bool _opensInPanel(BuildContext context) {
    final MPWindowType? type = MPOverlayWindowTypeScope.typeOf(context);

    return (type != null) && overlayWindowController.opensInPanel(type);
  }

  /// The title in a panel, with the close button.
  Widget _buildPanelTitleRow(BuildContext context) {
    final MPWindowType? type = MPOverlayWindowTypeScope.typeOf(context);

    if (type == null) {
      return _buildTitle(context);
    }

    return Row(
      children: <Widget>[
        Expanded(
          child: MPPanelTitleMoverWidget(
            panel: overlayWindowController.panelOf(type),
            child: _buildTitle(context),
          ),
        ),
        IconButton(
          key: const ValueKey<String>('MPOverlayWindowCloseButton'),
          icon: const Icon(Icons.close),
          iconSize: mpOverlayWindowTitleButtonIconSize,
          visualDensity: VisualDensity.compact,
          color: Theme.of(context).colorScheme.onPrimaryFixed,
          tooltip: MPLocator().appLocalizations.buttonClose,
          onPressed: () =>
              overlayWindowController.setShowOverlayWindow(type, false),
        ),
      ],
    );
  }

  /// Calls [_popOutIfNeeded] once the current frame is done. On Windows,
  /// creating or resizing a native window can run a whole frame before it
  /// returns: inside another frame, it breaks the outer one, whose remaining
  /// callbacks fail with a null check error.
  void _popOutAfterFrame(Size size) {
    if (!_opensInPanel(context)) {
      return;
    }

    Timer.run(() {
      if (mounted) {
        _popOutIfNeeded(size);
      }
    });
  }

  /// Moves this overlay window, just placed and still never painted in the
  /// drawing area, into a panel of its own at that place, with [size]'s
  /// content, where the host shows panels.
  void _popOutIfNeeded(Size size) {
    final MPWindowType? type = MPOverlayWindowTypeScope.typeOf(context);

    if ((type == null) || !overlayWindowController.canPopOut(type)) {
      return;
    }

    overlayWindowController.popOutOverlayWindow(
      type,
      rect: position & size,
      size: _panelSize(size),
      title: widget.title,
    );
  }

  /// The size of this overlay window's panel, given its [size] in the drawing
  /// area: with the whole content, even where the drawing area is too small for
  /// it. Only the screen limits it.
  Size _panelSize(Size size) {
    final double hiddenWidth = _hiddenExtent(_horizontalScrollController);
    final double hiddenHeight = _hiddenExtent(_scrollController);
    final Size largestSize = MPDisplayAux.largestPanelSizeOn(
      MPDisplayAux.logicalSize(View.of(context).display),
    );

    return Size(
      math.min(
        size.width + hiddenWidth + mpPanelSizeRoundingMargin,
        largestSize.width,
      ),
      math.min(
        size.height + hiddenHeight + mpPanelSizeRoundingMargin,
        largestSize.height,
      ),
    );
  }

  double _hiddenExtent(ScrollController controller) =>
      controller.hasClients ? controller.position.maxScrollExtent : 0;

  Widget _buildTitle(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Text(
        widget.title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: Theme.of(context).colorScheme.onPrimaryFixed,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
