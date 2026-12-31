// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapiah/src/auxiliary/mp_browser_keys.dart';
import 'package:mapiah/src/auxiliary/mp_interaction_aux.dart';

/// The keys of the drawing that the browser doesn't get, although no command
/// used them.
void main() {
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    MPInteractionAux.debugPressedKeysOverride = null;
  });

  bool isStopped(
    LogicalKeyboardKey key,
    Set<LogicalKeyboardKey> modifiers, {
    String? character,
    bool isWeb = true,
    bool isInDrawing = true,
    bool isRepeat = false,
  }) {
    MPInteractionAux.debugPressedKeysOverride = <LogicalKeyboardKey>{
      ...modifiers,
      key,
    };

    /// The physical key doesn't matter.
    const PhysicalKeyboardKey physicalKey = PhysicalKeyboardKey.keyA;

    return MPBrowserKeys.isStopped(
      isRepeat
          ? KeyRepeatEvent(
              physicalKey: physicalKey,
              logicalKey: key,
              character: character,
              timeStamp: Duration.zero,
            )
          : KeyDownEvent(
              physicalKey: physicalKey,
              logicalKey: key,
              character: character,
              timeStamp: Duration.zero,
            ),
      isWeb: isWeb,
      isInDrawing: isInDrawing,
    );
  }

  final Set<LogicalKeyboardKey> ctrl = <LogicalKeyboardKey>{
    LogicalKeyboardKey.controlLeft,
  };
  final Set<LogicalKeyboardKey> ctrlShift = <LogicalKeyboardKey>{
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.shiftLeft,
  };
  final Set<LogicalKeyboardKey> command = <LogicalKeyboardKey>{
    LogicalKeyboardKey.metaLeft,
  };

  test('stops the keys of the commands with Ctrl', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;

    expect(isStopped(LogicalKeyboardKey.keyJ, ctrl), isTrue);
    expect(isStopped(LogicalKeyboardKey.keyJ, ctrl, isRepeat: true), isTrue);
    expect(isStopped(LogicalKeyboardKey.keyM, ctrl), isTrue);
    expect(isStopped(LogicalKeyboardKey.keyB, ctrl), isTrue);
    expect(isStopped(LogicalKeyboardKey.keyI, ctrlShift), isTrue);
    expect(isStopped(LogicalKeyboardKey.bracketLeft, ctrl), isTrue);
  });

  test('leaves the keys that the browser keeps, and those of the zoom', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;

    for (final LogicalKeyboardKey key in <LogicalKeyboardKey>[
      LogicalKeyboardKey.keyN,
      LogicalKeyboardKey.keyQ,
      LogicalKeyboardKey.keyT,
      LogicalKeyboardKey.keyW,
      LogicalKeyboardKey.tab,
    ]) {
      expect(isStopped(key, ctrl), isFalse, reason: key.keyLabel);
    }
    expect(isStopped(LogicalKeyboardKey.keyN, ctrlShift), isFalse);
    expect(isStopped(LogicalKeyboardKey.keyP, ctrlShift), isFalse);
    expect(isStopped(LogicalKeyboardKey.tab, ctrlShift), isFalse);
    expect(
      isStopped(LogicalKeyboardKey.equal, ctrlShift, character: '+'),
      isFalse,
    );
    expect(isStopped(LogicalKeyboardKey.minus, ctrl, character: '-'), isFalse);
    expect(isStopped(LogicalKeyboardKey.digit0, ctrl, character: '0'), isFalse);
  });

  test('leaves the keys of no command, and those without Ctrl', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;

    expect(isStopped(LogicalKeyboardKey.keyU, ctrl), isFalse);
    expect(isStopped(LogicalKeyboardKey.f3, <LogicalKeyboardKey>{}), isFalse);
    expect(isStopped(LogicalKeyboardKey.keyJ, <LogicalKeyboardKey>{}), isFalse);
  });

  test('stops nothing outside the drawing, nor outside the web', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;

    expect(
      isStopped(LogicalKeyboardKey.keyJ, ctrl, isInDrawing: false),
      isFalse,
    );
    expect(isStopped(LogicalKeyboardKey.keyJ, ctrl, isWeb: false), isFalse);
  });

  test('stops the keys with Command on macOS, and leaves those with Ctrl', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;

    expect(isStopped(LogicalKeyboardKey.keyD, command), isTrue);
    expect(isStopped(LogicalKeyboardKey.keyD, ctrl), isFalse);
    expect(isStopped(LogicalKeyboardKey.keyW, command), isFalse);
  });
}
