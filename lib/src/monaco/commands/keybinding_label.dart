// Human-readable keybinding labels for command metadata.
//
// Quick command and quick help display the same chord-to-command mapping that
// `KeybindingResolver` uses, so the label is derived from the default keymap
// instead of being hardcoded per command. A descriptor may still override the
// label (for example `?` for quick help, which is a quick-access prefix rather
// than an editor chord).

import 'default_keybindings.dart';
import 'keybinding.dart';

/// Formats [chord] for display, e.g. `F1`, `Ctrl+Shift+Z` on Windows/Linux or
/// `⇧⌘Z` on macOS.
String formatMonacoKeybinding(
  EditorKeyChord chord, {
  required MonacoOperatingSystem os,
}) {
  final String keyLabel = _keyLabel(chord.key);
  if (os == MonacoOperatingSystem.mac) {
    final StringBuffer buffer = StringBuffer();
    // Standard macOS order: Control, Option, Shift, Command.
    if (chord.ctrl) buffer.write('⌃');
    if (chord.alt) buffer.write('⌥');
    if (chord.shift) buffer.write('⇧');
    if (chord.meta) buffer.write('⌘');
    buffer.write(keyLabel);
    return buffer.toString();
  }
  final List<String> parts = <String>[
    if (chord.ctrl) 'Ctrl',
    if (chord.shift) 'Shift',
    if (chord.alt) 'Alt',
    if (chord.meta) 'Meta',
    keyLabel,
  ];
  return parts.join('+');
}

/// Formats [rule]; two-chord sequences are separated by a space, matching
/// Monaco's `Ctrl+K Ctrl+C` notation.
String formatMonacoKeybindingRule(
  KeybindingRule rule, {
  required MonacoOperatingSystem os,
}) {
  final String first = formatMonacoKeybinding(rule.chord, os: os);
  final EditorKeyChord? next = rule.nextChord;
  if (next == null) return first;
  return '$first ${formatMonacoKeybinding(next, os: os)}';
}

/// Returns the display label for [commandId], or null when the command has no
/// keybinding.
///
/// [overrideLabel] wins when supplied (used for non-chord entries such as the
/// `?` quick help prefix). Otherwise the highest-weighted rule for
/// [commandId] in the default platform keymap plus [extraKeybindings] is
/// formatted. Extra keybindings are merged after the defaults, matching
/// `MonacoEditorView`'s resolver order.
String? monacoCommandKeybindingLabel(
  String commandId, {
  required MonacoOperatingSystem os,
  Iterable<KeybindingRule> extraKeybindings = const <KeybindingRule>[],
  String? overrideLabel,
}) {
  if (overrideLabel != null && overrideLabel.isNotEmpty) return overrideLabel;
  KeybindingRule? best;
  int bestWeight = -1 << 30;
  // Defaults first, then host overrides, so an equal-weight extra rule does
  // not shadow the built-in binding. A heavier extra rule does win, which is
  // what the resolver would do for that chord.
  for (final KeybindingRule rule in <KeybindingRule>[
    ...defaultMonacoKeybindings(os: os),
    ...extraKeybindings,
  ]) {
    if (rule.commandId != commandId) continue;
    if (rule.weight > bestWeight) {
      best = rule;
      bestWeight = rule.weight;
    }
  }
  if (best == null) return null;
  return formatMonacoKeybindingRule(best, os: os);
}

String _keyLabel(EditorKey key) {
  switch (key) {
    case EditorKey.arrowLeft:
      return '←';
    case EditorKey.arrowRight:
      return '→';
    case EditorKey.arrowUp:
      return '↑';
    case EditorKey.arrowDown:
      return '↓';
    case EditorKey.home:
      return 'Home';
    case EditorKey.end:
      return 'End';
    case EditorKey.pageUp:
      return 'PageUp';
    case EditorKey.pageDown:
      return 'PageDown';
    case EditorKey.backspace:
      return 'Backspace';
    case EditorKey.delete:
      return 'Delete';
    case EditorKey.enter:
      return 'Enter';
    case EditorKey.tab:
      return 'Tab';
    case EditorKey.escape:
      return 'Esc';
    case EditorKey.keyA:
      return 'A';
    case EditorKey.keyB:
      return 'B';
    case EditorKey.keyC:
      return 'C';
    case EditorKey.keyD:
      return 'D';
    case EditorKey.keyE:
      return 'E';
    case EditorKey.keyF:
      return 'F';
    case EditorKey.keyG:
      return 'G';
    case EditorKey.keyH:
      return 'H';
    case EditorKey.keyI:
      return 'I';
    case EditorKey.keyJ:
      return 'J';
    case EditorKey.keyK:
      return 'K';
    case EditorKey.keyL:
      return 'L';
    case EditorKey.keyM:
      return 'M';
    case EditorKey.keyN:
      return 'N';
    case EditorKey.keyO:
      return 'O';
    case EditorKey.keyP:
      return 'P';
    case EditorKey.keyR:
      return 'R';
    case EditorKey.keyT:
      return 'T';
    case EditorKey.keyU:
      return 'U';
    case EditorKey.keyV:
      return 'V';
    case EditorKey.keyX:
      return 'X';
    case EditorKey.slash:
      return '/';
    case EditorKey.comma:
      return ',';
    case EditorKey.period:
      return '.';
    case EditorKey.keyY:
      return 'Y';
    case EditorKey.keyZ:
      return 'Z';
    case EditorKey.bracketLeft:
      return '[';
    case EditorKey.bracketRight:
      return ']';
    case EditorKey.backslash:
      return r'\';
    case EditorKey.f1:
      return 'F1';
    case EditorKey.f2:
      return 'F2';
    case EditorKey.f3:
      return 'F3';
    case EditorKey.f4:
      return 'F4';
    case EditorKey.f7:
      return 'F7';
    case EditorKey.f8:
      return 'F8';
    case EditorKey.f10:
      return 'F10';
    case EditorKey.f12:
      return 'F12';
    case EditorKey.digit0:
      return '0';
    case EditorKey.digit1:
      return '1';
    case EditorKey.digit2:
      return '2';
    case EditorKey.digit3:
      return '3';
    case EditorKey.digit4:
      return '4';
    case EditorKey.digit5:
      return '5';
    case EditorKey.digit6:
      return '6';
    case EditorKey.digit7:
      return '7';
    case EditorKey.digit8:
      return '8';
    case EditorKey.digit9:
      return '9';
    case EditorKey.minus:
      return '-';
    case EditorKey.equal:
      return '=';
    case EditorKey.space:
      return 'Space';
  }
}
