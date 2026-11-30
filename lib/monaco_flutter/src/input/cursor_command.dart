// P4 of docs/monaco_flutter_引擎接管方案.md §4: input semantics move to the
// engine's vocabulary.
//
// The component layer's `KeyboardAdapter` hard-codes arrow/page/home/end
// handling with its own `_nav(dLine, dColumn)` model. That model cannot express
// "move to the first non-whitespace character", "move a whole wrapped line", or
// column select — all of which the engine names precisely.
//
// This file maps a Flutter key event onto the engine's `cursor*` command id plus
// a `CursorMoveArguments`-shaped payload, so the command vocabulary matches VS
// Code. Executing those arguments is still the component layer's job (the engine
// runs them against its own cursor collection, which P4 has not adopted yet —
// see the multi-cursor note in the plan).

import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyEvent, LogicalKeyboardKey;

import 'package:semi_design_flutter/src/monaco/editor/browser/core_commands.dart'
    show CursorMoveDirection;

/// One engine cursor command: the VS Code id plus its argument payload.
class EditorCursorCommand {
  const EditorCursorCommand({
    required this.id,
    this.direction,
    this.unit,
    this.select = false,
    this.value,
  });

  /// A `cursor*` id from `coreCursorCommandIds` (`cursorLeft`, `cursorPageDown`,
  /// `cursorHome`, …).
  final String id;

  /// A `CursorMoveDirection` value for `cursorMove`; null for the fixed-direction
  /// command ids, where the direction is implied by the id itself.
  final int? direction;

  /// `CursorMoveUnit`: `'line'`, `'wrappedLine'`, `'character'`, `'halfLine'`,
  /// `'page'`, `'viewLine'`.
  final String? unit;

  /// Whether the move extends the selection (`Shift` held).
  final bool select;

  /// Number of units to move.
  final num? value;

  /// The args object shape `cursorMove` consumes.
  Map<String, Object?> toCursorMoveArgs() => <String, Object?>{
        'to': _directionName(direction),
        'by': unit,
        'value': value,
        'select': select,
      };

  static String? _directionName(int? direction) => switch (direction) {
        CursorMoveDirection.left => 'left',
        CursorMoveDirection.right => 'right',
        CursorMoveDirection.up => 'up',
        CursorMoveDirection.down => 'down',
        CursorMoveDirection.wrappedLineStart => 'wrappedLineStart',
        CursorMoveDirection.wrappedLineEnd => 'wrappedLineEnd',
        CursorMoveDirection.wrappedLineFirstNonWhitespaceCharacter =>
          'wrappedLineFirstNonWhitespaceCharacter',
        CursorMoveDirection.wrappedLineLastNonWhitespaceCharacter =>
          'wrappedLineLastNonWhitespaceCharacter',
        _ => null,
      };

  @override
  String toString() => 'EditorCursorCommand($id'
      '${direction != null ? ', to: ${_directionName(direction)}' : ''}'
      '${unit != null ? ', by: $unit' : ''}'
      '${value != null ? ', value: $value' : ''}'
      '${select ? ', select' : ''})';
}

/// Maps a Flutter key event onto the engine's cursor command vocabulary.
///
/// Returns null for keys the component layer must not handle as cursor motion
/// (printable characters, Backspace, Enter — those flow through the platform
/// input pipeline; and keys with no cursor meaning at all).
EditorCursorCommand? cursorCommandForKey(
  KeyEvent event, {
  required int pageSize,
  bool? shiftOverride,
}) {
  final LogicalKeyboardKey key = event.logicalKey;
  final bool shift =
      shiftOverride ?? HardwareKeyboard.instance.isShiftPressed;

  // Arrow keys: `cursorMove` with `by: 'character'` / `'line'`.
  if (key == LogicalKeyboardKey.arrowLeft) {
    return EditorCursorCommand(
      id: 'cursorMove',
      direction: CursorMoveDirection.left,
      unit: 'character',
      value: 1,
      select: shift,
    );
  }
  if (key == LogicalKeyboardKey.arrowRight) {
    return EditorCursorCommand(
      id: 'cursorMove',
      direction: CursorMoveDirection.right,
      unit: 'character',
      value: 1,
      select: shift,
    );
  }
  if (key == LogicalKeyboardKey.arrowUp) {
    return EditorCursorCommand(
      id: 'cursorMove',
      direction: CursorMoveDirection.up,
      unit: 'line',
      value: 1,
      select: shift,
    );
  }
  if (key == LogicalKeyboardKey.arrowDown) {
    return EditorCursorCommand(
      id: 'cursorMove',
      direction: CursorMoveDirection.down,
      unit: 'line',
      value: 1,
      select: shift,
    );
  }

  // Page keys: the engine models these as one `page` unit, not N lines.
  if (key == LogicalKeyboardKey.pageUp) {
    return EditorCursorCommand(
      id: 'cursorMove',
      direction: CursorMoveDirection.up,
      unit: 'page',
      value: 1,
      select: shift,
    );
  }
  if (key == LogicalKeyboardKey.pageDown) {
    return EditorCursorCommand(
      id: 'cursorMove',
      direction: CursorMoveDirection.down,
      unit: 'page',
      value: 1,
      select: shift,
    );
  }

  // Home/End: `cursorHome`/`cursorEnd` are their own ids in VS Code, and their
  // select variants carry the `Select` suffix rather than an argument.
  if (key == LogicalKeyboardKey.home) {
    return EditorCursorCommand(id: shift ? 'cursorHomeSelect' : 'cursorHome');
  }
  if (key == LogicalKeyboardKey.end) {
    return EditorCursorCommand(id: shift ? 'cursorEndSelect' : 'cursorEnd');
  }

  return null;
}

/// Resolves a `cursorMove` payload into concrete deltas.
///
/// Mirrors the component layer's `_nav(dLine, dColumn)` model so the adapter can
/// keep executing moves itself while the *vocabulary* is engine-shaped. `page`
/// resolves to `pageSize` lines, matching `expandCursorMoveBasedArgs`.
({int deltaLine, int deltaColumn}) resolveCursorMove(
  EditorCursorCommand command, {
  required int pageSize,
}) {
  final num value = command.value ?? 1;
  final int magnitude = value.toInt();
  switch (command.direction) {
    case CursorMoveDirection.left:
      return (deltaLine: 0, deltaColumn: -magnitude);
    case CursorMoveDirection.right:
      return (deltaLine: 0, deltaColumn: magnitude);
    case CursorMoveDirection.up:
      return (
        deltaLine: (command.unit == 'page' ? pageSize : magnitude) * -1,
        deltaColumn: 0,
      );
    case CursorMoveDirection.down:
      return (
        deltaLine: command.unit == 'page' ? pageSize : magnitude,
        deltaColumn: 0,
      );
    default:
      return (deltaLine: 0, deltaColumn: 0);
  }
}
