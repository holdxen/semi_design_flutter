// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/view_parts/minimap/minimapDirtyRows.ts
// (89 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

/// 1:1: `IDirtyRows`.
class IDirtyRows {
  const IDirtyRows(this.start, this.end);
  final num start;
  final num end;
}

/// 1:1: `RowSignatures`.
class RowSignatures {
  RowSignatures(this.height) : _rows = List<String>.filled(height, '');

  final int height;
  final List<String> _rows;

  /// Records a drawing covering rows from `y` to `y + height`.
  void add(num y, num height, String signature, bool uniform) {
    final num bottom = y + height;
    final int first = y < 0 ? 0 : y.floor();
    final int last = bottom > this.height ? this.height : bottom.ceil();
    for (int row = first; row < last; row++) {
      final num coveredFrom = y > row ? y : row;
      final num coveredTo = bottom < row + 1 ? bottom : row + 1;
      final String coverage = '${coveredFrom - row},${coveredTo - row}';
      _rows[row] += uniform
          ? '$signature@$coverage;'
          : '$signature@${row - y},$coverage;';
    }
  }

  /// Smallest band containing every row drawn differently.
  static IDirtyRows? diff(RowSignatures? previous, RowSignatures next) {
    if (previous == null || previous.height != next.height) {
      return next.height > 0 ? IDirtyRows(0, next.height) : null;
    }
    final List<String> a = previous._rows;
    final List<String> b = next._rows;
    int start = 0;
    while (start < next.height && a[start] == b[start]) {
      start++;
    }
    if (start == next.height) return null;
    int end = next.height;
    while (end > start && a[end - 1] == b[end - 1]) {
      end--;
    }
    return IDirtyRows(start, end);
  }

  List<String> get rowsForTest => _rows;
}

/// 1:1: canvas target subset.
abstract class ICanvasTarget {
  set fillStyle(String value);
  void fillRect(num x, num y, num width, num height);
}

class _RecordedDrawing {
  _RecordedDrawing(this.top, this.bottom, this.draw);
  final num top;
  final num bottom;
  final void Function(ICanvasTarget target) draw;
}

/// 1:1: `RecordedFrame`.
class RecordedFrame {
  RecordedFrame(this.height) : rows = RowSignatures(height);

  final int height;
  final RowSignatures rows;
  final List<_RecordedDrawing> _drawings = <_RecordedDrawing>[];

  void fillRect(String fillStyle, num x, num y, num width, num height) {
    if (width == 0 || height == 0) return;
    add(y, height, 'rect:$fillStyle:$x:$width', true, (ICanvasTarget target) {
      target.fillStyle = fillStyle;
      target.fillRect(x, y, width, height);
    });
  }

  void add(
    num y,
    num height,
    String signature,
    bool uniform,
    void Function(ICanvasTarget target) draw,
  ) {
    rows.add(y, height, signature, uniform);
    _drawings.add(_RecordedDrawing(y, y + height, draw));
  }

  void replay(ICanvasTarget target, IDirtyRows dirtyRows) {
    for (final _RecordedDrawing drawing in _drawings) {
      if (drawing.bottom > dirtyRows.start && drawing.top < dirtyRows.end) {
        drawing.draw(target);
      }
    }
  }
}
