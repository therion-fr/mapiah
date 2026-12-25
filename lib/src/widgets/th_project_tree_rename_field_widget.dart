// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:mapiah/main.dart';
import 'package:mapiah/src/auxiliary/mp_file_manager.dart';
import 'package:mapiah/src/elements/th_project/th_project_file_node.dart';
import 'package:mapiah/src/generated/i18n/app_localizations.dart';
import 'package:mapiah/src/widgets/th_project_tree_node_icon_widget.dart';
import 'package:mapiah/src/widgets/th_project_tree_row_shell_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Takes the place of the row of a file in the project tree while the person
/// writes its new name.
///
/// Enter renames the file and Escape gives up, as the two buttons do. A name
/// that is refused stays in the field, with the reason. A click elsewhere
/// only closes a field that has no change.
class THProjectTreeRenameFieldWidget extends StatefulWidget {
  final THProjectFileNode node;

  final int depth;

  final MPFileManager fileManager;

  const THProjectTreeRenameFieldWidget({
    super.key,
    required this.node,
    required this.depth,
    required this.fileManager,
  });

  @override
  State<THProjectTreeRenameFieldWidget> createState() =>
      _THProjectTreeRenameFieldWidgetState();
}

class _THProjectTreeRenameFieldWidgetState
    extends State<THProjectTreeRenameFieldWidget> {
  static const double _textSize = 16;
  static const double _gap = 8;
  static const int _maxErrorLines = 12;
  static const Size _buttonSize = Size(48, 48);

  late final String _nodeId = widget.node.id;

  late final String _path = widget.node.absolutePath;

  late final String _extension = p.extension(_path);

  late final String _oldName = p.basenameWithoutExtension(_path);

  late final TextEditingController _controller =
      TextEditingController.fromValue(
        TextEditingValue(
          text: _oldName,
          selection: TextSelection(
            baseOffset: 0,
            extentOffset: _oldName.length,
          ),
        ),
      );

  final FocusNode _focusNode = FocusNode();

  /// Why the name was refused.
  String? _problem;

  bool _isRenaming = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);

    /// The menu that opened the field first gives the focus back.
    _focusAfterFrame();
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _focusAfterFrame() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) {
      _focusNode.requestFocus();
    }
  });

  void _onFocusChange() {
    if (!_focusNode.hasFocus &&
        !_isRenaming &&
        (_problem == null) &&
        (_controller.text == _oldName)) {
      _close();
    }
  }

  /// The row is already gone when its file has a new name. Another row may
  /// have the field by now.
  void _close() {
    if (mpLocator.thProjectTreeUIController.renamedNodeId == _nodeId) {
      mpLocator.thProjectTreeUIController.stopRenaming();
    }
  }

  Future<void> _rename() async {
    if (_isRenaming) {
      return;
    }

    if (_controller.text == _oldName) {
      _close();

      return;
    }

    _isRenaming = true;

    final String? problem = await widget.fileManager.rename(
      _path,
      _controller.text,
    );

    _isRenaming = false;

    if (problem == null) {
      _close();
    } else if (mounted) {
      setState(() => _problem = problem);
      _focusAfterFrame();
    }
  }

  @override
  Widget build(BuildContext context) {
    const TextStyle textStyle = TextStyle(fontSize: _textSize);
    final ButtonStyle buttonStyle = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll<Size>(_buttonSize),

      /// A desktop makes it smaller otherwise.
      visualDensity: VisualDensity.standard,
      textStyle: const WidgetStatePropertyAll<TextStyle>(textStyle),
    );

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _close,
      },
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) => Padding(
          padding: EdgeInsets.only(
            left:
                THProjectTreeMetrics.of(context)
                    .indentFor(widget.depth, constraints.maxWidth) +
                _gap,
            top: _gap,
            right: _gap,
            bottom: _gap,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  THProjectTreeNodeIconWidget(node: widget.node),
                  const SizedBox(width: _gap),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      style: textStyle,
                      decoration: InputDecoration(
                        labelText: widget.fileManager.renameFieldLabel,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) {
                        if (_problem != null) {
                          setState(() => _problem = null);
                        }
                      },

                      /// Without it, Enter also takes the focus away.
                      onEditingComplete: () => unawaited(_rename()),
                    ),
                  ),
                  const SizedBox(width: _gap),
                  Text(_extension, style: textStyle),
                ],
              ),
              if (_problem != null)
                Padding(
                  padding: const EdgeInsets.only(top: _gap),
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    child: Text(
                      _problem!,
                      maxLines: _maxErrorLines,
                      overflow: TextOverflow.ellipsis,
                      style: textStyle.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: _gap),
              Wrap(
                spacing: _gap,
                runSpacing: _gap,
                children: <Widget>[
                  FilledButton(
                    style: buttonStyle,
                    onPressed: () => unawaited(_rename()),
                    child: Text(widget.fileManager.renameButtonLabel),
                  ),
                  OutlinedButton(
                    style: buttonStyle,
                    onPressed: _close,
                    child: Text(AppLocalizations.of(context).mpButtonCancel),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
