// Port of vscode-textbuffer / vscode `src/vs/editor/common/core/position.ts`
//
// 1:1 port. Structural typing in TS (`IPosition`) is expressed here as an
// abstract class, which both `Position` and any carrier can implement.
//
// Dart differences from the TS source (documented per member):
//  * `with` is a Dart keyword, so the TS `with(newLineNumber?, newColumn?)` is
//    exposed as `withPosition(...)`. Same for the static/instance name clashes
//    (`equals`, `isBefore`, `isBeforeOrEqual` are static-only; the instance
//    forms are `equalsPosition`, `isBeforePosition`, `isBeforeOrEqualPosition`).
//  * `a && b` guards become explicit null checks; there is no truthiness.
//  * `| 0` (ToInt32) becomes `.toInt()` — the values are always small ints here,
//    so the truncation semantics are equivalent.
//  * `toJSON` is kept as `toJson` returning a `Map<String, Object?>`.

/// 1:1: `export interface IPosition`.
abstract class IPosition {
  /// line number (starts at 1)
  int get lineNumber;

  /// column (the first character in a line is between column 1 and column 2)
  int get column;
}

/// 1:1: `export class Position implements IPosition`.
class Position implements IPosition {
  const Position(this.lineNumber, this.column);

  @override
  final int lineNumber;

  @override
  final int column;

  /// 1:1: `with(newLineNumber?, newColumn?)` — renamed for the Dart keyword.
  ///
  /// Returns `this` when nothing changes, matching the TS identity short-circuit
  /// (callers rely on it to avoid allocations).
  Position withPosition({int? newLineNumber, int? newColumn}) {
    final int line = newLineNumber ?? lineNumber;
    final int col = newColumn ?? column;
    if (line == lineNumber && col == column) return this;
    return Position(line, col);
  }

  /// 1:1: `delta(deltaLineNumber?, deltaColumn?)`.
  Position delta({int deltaLineNumber = 0, int deltaColumn = 0}) {
    final int line = lineNumber + deltaLineNumber;
    final int col = column + deltaColumn;
    return withPosition(
      newLineNumber: line < 1 ? 1 : line,
      newColumn: col < 1 ? 1 : col,
    );
  }

  /// 1:1: `equals(other)`.
  bool equalsPosition(IPosition other) => equals(other, other);

  /// 1:1: `static equals(a, b)`.
  static bool equals(IPosition? a, IPosition? b) {
    if (a == null && b == null) return true;
    return a != null &&
        b != null &&
        a.lineNumber == b.lineNumber &&
        a.column == b.column;
  }

  /// 1:1: `isBefore(other)`.
  bool isBeforePosition(IPosition other) => isBefore(this, other);

  /// 1:1: `static isBefore(a, b)` — false when the two are equal.
  static bool isBefore(IPosition a, IPosition b) {
    if (a.lineNumber < b.lineNumber) return true;
    if (b.lineNumber < a.lineNumber) return false;
    return a.column < b.column;
  }

  /// 1:1: `isBeforeOrEqual(other)`.
  bool isBeforeOrEqualPosition(IPosition other) =>
      isBeforeOrEqual(this, other);

  /// 1:1: `static isBeforeOrEqual(a, b)` — true when the two are equal.
  static bool isBeforeOrEqual(IPosition a, IPosition b) {
    if (a.lineNumber < b.lineNumber) return true;
    if (b.lineNumber < a.lineNumber) return false;
    return a.column <= b.column;
  }

  /// 1:1: `static compare(a, b)` — negative when [a] sorts first.
  static int compare(IPosition a, IPosition b) {
    final int aLine = a.lineNumber.toInt();
    final int bLine = b.lineNumber.toInt();
    if (aLine == bLine) {
      final int aColumn = a.column.toInt();
      final int bColumn = b.column.toInt();
      return aColumn - bColumn;
    }
    return aLine - bLine;
  }

  /// 1:1: `clone()`.
  Position clone() => Position(lineNumber, column);

  @override
  String toString() => '($lineNumber,$column)';

  /// 1:1: `static lift(pos)`.
  static Position lift(IPosition pos) => Position(pos.lineNumber, pos.column);

  /// 1:1: `static isIPosition(obj)`.
  ///
  /// TS checks `typeof obj.lineNumber === 'number'`; the Dart `IPosition`
  /// interface already guarantees `int`, so the `is` test is the whole check.
  static bool isIPosition(Object? obj) => obj is IPosition;

  /// 1:1: `toJSON()`.
  Map<String, Object?> toJson() =>
      <String, Object?>{'lineNumber': lineNumber, 'column': column};

  @override
  bool operator ==(Object other) =>
      other is IPosition && Position.equals(this, other);

  @override
  int get hashCode => Object.hash(lineNumber, column);

  /// 1:1: `Position.NONE` — the sentinel used by `Range` (and by callers that
  /// need "no position" without nullability).
  static const Position none = Position(-1, -1);
}
