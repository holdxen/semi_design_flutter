// Port of vscode `src/vs/editor/common/cursor/cursorAtomicMoveOperations.ts`
// (`AtomicTabMoveOperations`, `Direction`).
//
// Kept under `textbuffer/` because the operation is pure line/hit-testing
// logic over one line of content plus `CursorColumns.nextRenderTabStop`
// (`textbuffer/indentation.dart`, already ported), and because atomic-tab
// cursor movement belongs to the buffer-level cursor model rather than to a
// controller. The algorithm is unchanged: one walk over the leading whitespace
// produces the visible column plus the previous tab stop, and the direction
// decides whether to snap left, right or to the nearer stop.
//
// Both `position` and the returned position are 0-based code-unit offsets, as
// upstream documents.
import 'indentation.dart' show nextRenderTabStop;

/// 1:1: `enum Direction` — used by [AtomicTabMoveOperations.atomicPosition].
///
/// The declaration order matches upstream (`Left`, `Right`, `Nearest`), so
/// `Direction.values.indexOf` agrees with the `const enum` value.
enum AtomicMoveDirection { left, right, nearest }

/// 1:1: `AtomicTabMoveOperations`.
class AtomicTabMoveOperations {
  const AtomicTabMoveOperations._();

  /// 1:1: `whitespaceVisibleColumn`.
  ///
  /// Returns `(prevTabStopPosition, prevTabStopVisibleColumn, visibleColumn)`
  /// for [position] inside the leading whitespace. If a non-whitespace
  /// character is reached first, or the position is past the end of the line,
  /// all three values are `-1`.
  static List<int> whitespaceVisibleColumn(
    String lineContent,
    int position,
    int tabSize,
  ) {
    final int lineLength = lineContent.length;
    int visibleColumn = 0;
    int prevTabStopPosition = -1;
    int prevTabStopVisibleColumn = -1;
    for (int i = 0; i < lineLength; i++) {
      if (i == position) {
        return <int>[prevTabStopPosition, prevTabStopVisibleColumn, visibleColumn];
      }
      if (visibleColumn % tabSize == 0) {
        prevTabStopPosition = i;
        prevTabStopVisibleColumn = visibleColumn;
      }
      final int chCode = lineContent.codeUnitAt(i);
      switch (chCode) {
        case 0x20 /* Space */:
          visibleColumn += 1;
        case 0x09 /* Tab */:
          // Skip to the next multiple of tabSize.
          visibleColumn = nextRenderTabStop(visibleColumn, tabSize);
        default:
          return <int>[-1, -1, -1];
      }
    }
    if (position == lineLength) {
      return <int>[prevTabStopPosition, prevTabStopVisibleColumn, visibleColumn];
    }
    return <int>[-1, -1, -1];
  }

  /// 1:1: `atomicPosition`.
  ///
  /// The 0-based position a left/right arrow or a nearest-tab move should land
  /// on when atomic tabs are enabled, or `-1` when atomic tabs do not apply and
  /// the caller should fall back to normal movement.
  static int atomicPosition(
    String lineContent,
    int position,
    int tabSize,
    AtomicMoveDirection direction,
  ) {
    final int lineLength = lineContent.length;

    final List<int> info = whitespaceVisibleColumn(lineContent, position, tabSize);
    final int prevTabStopPosition = info[0];
    final int prevTabStopVisibleColumn = info[1];
    final int visibleColumn = info[2];

    if (visibleColumn == -1) {
      return -1;
    }

    // Whether the result sits left of the current position. `Nearest` with an
    // exact tab stop returns immediately.
    final bool left;
    switch (direction) {
      case AtomicMoveDirection.left:
        left = true;
      case AtomicMoveDirection.right:
        left = false;
      case AtomicMoveDirection.nearest:
        if (visibleColumn % tabSize == 0) {
          return position;
        }
        left = visibleColumn % tabSize <= (tabSize / 2);
    }

    if (left) {
      if (prevTabStopPosition == -1) {
        return -1;
      }
      // Keep scanning right to ensure the next tab stop is still whitespace, so
      // that left at the end of a partial indentation moves one character
      // (`'      foo'`, tab 4: position 6 -> 5, not 4).
      int currentVisibleColumn = prevTabStopVisibleColumn;
      for (int i = prevTabStopPosition; i < lineLength; ++i) {
        if (currentVisibleColumn == prevTabStopVisibleColumn + tabSize) {
          return prevTabStopPosition;
        }
        final int chCode = lineContent.codeUnitAt(i);
        switch (chCode) {
          case 0x20 /* Space */:
            currentVisibleColumn += 1;
          case 0x09 /* Tab */:
            currentVisibleColumn = nextRenderTabStop(currentVisibleColumn, tabSize);
          default:
            return -1;
        }
      }
      if (currentVisibleColumn == prevTabStopVisibleColumn + tabSize) {
        return prevTabStopPosition;
      }
      // It must have been a partial indentation.
      return -1;
    }

    // Going right.
    final int targetVisibleColumn = nextRenderTabStop(visibleColumn, tabSize);
    int currentVisibleColumn = visibleColumn;
    for (int i = position; i < lineLength; i++) {
      if (currentVisibleColumn == targetVisibleColumn) {
        return i;
      }
      final int chCode = lineContent.codeUnitAt(i);
      switch (chCode) {
        case 0x20 /* Space */:
          currentVisibleColumn += 1;
        case 0x09 /* Tab */:
          currentVisibleColumn = nextRenderTabStop(currentVisibleColumn, tabSize);
        default:
          return -1;
      }
    }
    // The target column is at the end of the line.
    if (currentVisibleColumn == targetVisibleColumn) {
      return lineLength;
    }
    return -1;
  }
}
