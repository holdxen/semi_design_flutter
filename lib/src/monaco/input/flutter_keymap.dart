// Translates Flutter keyboard events into the pure-Dart chord model used by
// the keybinding resolver. This is the only place in the key path that knows
// about `LogicalKeyboardKey` and `HardwareKeyboard`.
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';

import '../commands/keybinding.dart';

/// Maps Flutter's platform enum onto the three default keymap families.
MonacoOperatingSystem currentMonacoOperatingSystem() {
  switch (defaultTargetPlatform) {
    case TargetPlatform.macOS:
      return MonacoOperatingSystem.mac;
    case TargetPlatform.windows:
      return MonacoOperatingSystem.windows;
    case TargetPlatform.linux:
    case TargetPlatform.android:
    case TargetPlatform.iOS:
    case TargetPlatform.fuchsia:
      return MonacoOperatingSystem.linux;
  }
}

/// The editor key for a Flutter logical key, or null when the key is not part
/// of the built-in keymap.
EditorKey? editorKeyFor(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.arrowLeft) return EditorKey.arrowLeft;
  if (key == LogicalKeyboardKey.arrowRight) return EditorKey.arrowRight;
  if (key == LogicalKeyboardKey.arrowUp) return EditorKey.arrowUp;
  if (key == LogicalKeyboardKey.arrowDown) return EditorKey.arrowDown;
  if (key == LogicalKeyboardKey.home) return EditorKey.home;
  if (key == LogicalKeyboardKey.end) return EditorKey.end;
  if (key == LogicalKeyboardKey.pageUp) return EditorKey.pageUp;
  if (key == LogicalKeyboardKey.pageDown) return EditorKey.pageDown;
  if (key == LogicalKeyboardKey.backspace) return EditorKey.backspace;
  if (key == LogicalKeyboardKey.delete) return EditorKey.delete;
  if (key == LogicalKeyboardKey.enter) return EditorKey.enter;
  if (key == LogicalKeyboardKey.tab) return EditorKey.tab;
  if (key == LogicalKeyboardKey.escape) return EditorKey.escape;
  if (key == LogicalKeyboardKey.keyA) return EditorKey.keyA;
  if (key == LogicalKeyboardKey.keyB) return EditorKey.keyB;
  if (key == LogicalKeyboardKey.keyC) return EditorKey.keyC;
  if (key == LogicalKeyboardKey.keyD) return EditorKey.keyD;
  if (key == LogicalKeyboardKey.keyE) return EditorKey.keyE;
  if (key == LogicalKeyboardKey.keyF) return EditorKey.keyF;
  if (key == LogicalKeyboardKey.keyG) return EditorKey.keyG;
  if (key == LogicalKeyboardKey.keyH) return EditorKey.keyH;
  if (key == LogicalKeyboardKey.keyI) return EditorKey.keyI;
  if (key == LogicalKeyboardKey.keyJ) return EditorKey.keyJ;
  if (key == LogicalKeyboardKey.keyK) return EditorKey.keyK;
  if (key == LogicalKeyboardKey.keyL) return EditorKey.keyL;
  if (key == LogicalKeyboardKey.keyM) return EditorKey.keyM;
  if (key == LogicalKeyboardKey.keyN) return EditorKey.keyN;
  if (key == LogicalKeyboardKey.keyO) return EditorKey.keyO;
  if (key == LogicalKeyboardKey.keyP) return EditorKey.keyP;
  if (key == LogicalKeyboardKey.keyR) return EditorKey.keyR;
  if (key == LogicalKeyboardKey.keyT) return EditorKey.keyT;
  if (key == LogicalKeyboardKey.keyU) return EditorKey.keyU;
  if (key == LogicalKeyboardKey.keyV) return EditorKey.keyV;
  if (key == LogicalKeyboardKey.keyX) return EditorKey.keyX;
  if (key == LogicalKeyboardKey.slash) return EditorKey.slash;
  if (key == LogicalKeyboardKey.comma) return EditorKey.comma;
  if (key == LogicalKeyboardKey.period) return EditorKey.period;
  if (key == LogicalKeyboardKey.keyY) return EditorKey.keyY;
  if (key == LogicalKeyboardKey.keyZ) return EditorKey.keyZ;
  if (key == LogicalKeyboardKey.bracketLeft) return EditorKey.bracketLeft;
  if (key == LogicalKeyboardKey.bracketRight) return EditorKey.bracketRight;
  if (key == LogicalKeyboardKey.backslash) return EditorKey.backslash;
  if (key == LogicalKeyboardKey.f1) return EditorKey.f1;
  if (key == LogicalKeyboardKey.f2) return EditorKey.f2;
  if (key == LogicalKeyboardKey.f3) return EditorKey.f3;
  if (key == LogicalKeyboardKey.f4) return EditorKey.f4;
  if (key == LogicalKeyboardKey.f7) return EditorKey.f7;
  if (key == LogicalKeyboardKey.f8) return EditorKey.f8;
  if (key == LogicalKeyboardKey.f10) return EditorKey.f10;
  if (key == LogicalKeyboardKey.f12) return EditorKey.f12;
  if (key == LogicalKeyboardKey.digit0) return EditorKey.digit0;
  if (key == LogicalKeyboardKey.digit1) return EditorKey.digit1;
  if (key == LogicalKeyboardKey.digit2) return EditorKey.digit2;
  if (key == LogicalKeyboardKey.digit3) return EditorKey.digit3;
  if (key == LogicalKeyboardKey.digit4) return EditorKey.digit4;
  if (key == LogicalKeyboardKey.digit5) return EditorKey.digit5;
  if (key == LogicalKeyboardKey.digit6) return EditorKey.digit6;
  if (key == LogicalKeyboardKey.digit7) return EditorKey.digit7;
  if (key == LogicalKeyboardKey.digit8) return EditorKey.digit8;
  if (key == LogicalKeyboardKey.digit9) return EditorKey.digit9;
  if (key == LogicalKeyboardKey.minus) return EditorKey.minus;
  if (key == LogicalKeyboardKey.equal) return EditorKey.equal;
  if (key == LogicalKeyboardKey.space) return EditorKey.space;
  return null;
}

/// Converts a key-down/repeat event plus the currently pressed modifiers into
/// a chord. Returns null for key-up events, pure modifier presses and keys the
/// editor does not bind.
EditorKeyChord? chordForKeyboardEvent(KeyEvent event) {
  if (event is! KeyDownEvent && event is! KeyRepeatEvent) return null;
  final EditorKey? key = editorKeyFor(event.logicalKey);
  if (key == null) return null;
  final Set<LogicalKeyboardKey> pressed =
      HardwareKeyboard.instance.logicalKeysPressed;
  bool has(LogicalKeyboardKey left, LogicalKeyboardKey right) =>
      pressed.contains(left) || pressed.contains(right);
  return EditorKeyChord(
    key,
    ctrl: has(LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlRight),
    shift: has(LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.shiftRight),
    alt: has(LogicalKeyboardKey.altLeft, LogicalKeyboardKey.altRight),
    meta: has(LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaRight),
  );
}
