// Port of vscode-textbuffer `src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeBase.ts`.
//
// The piece tree: an immutable set of buffer chunks plus a mutable change buffer,
// indexed by a red-black tree whose nodes carry `size_left` / `lf_left` so that
// offset<->position conversion is O(log n).
//
// Dart differences:
//  * `{ line, column }` literals → [BufferCursor].
//  * `private` members are library-private (`_name`).
//  * `substr` → `substring`; `charCodeAt` → `codeUnitAt`.
//  * `Uint16Array | Uint32Array | number[]` → `List<int>` (see [createLineStartsFast]).
//  * Nullable node parameters use `TreeNode?`; the sentinel is [sentinel].

import 'char_code.dart';
import 'piece_tree_types.dart';
import 'position.dart';
import 'range.dart';
import 'rb_tree_base.dart';

/// 1:1: `function createUintArray(arr)`.
List<int> _createUintArray(List<int> arr) => arr;

/// 1:1: `class LineStarts`.
class LineStarts {
  const LineStarts(
      this.lineStarts, this.cr, this.lf, this.crlf, this.isBasicASCII);

  final List<int> lineStarts;
  final int cr;
  final int lf;
  final int crlf;
  final bool isBasicASCII;
}

/// 1:1: `const AverageBufferSize = 65535`.
const int averageBufferSize = 65535;

/// 1:1: `export function createLineStartsFast(str, readonly = true)`.
List<int> createLineStartsFast(String str, [bool readOnly = true]) {
  final List<int> r = <int>[0];
  final int len = str.length;

  for (int i = 0; i < len; i++) {
    final int chr = str.codeUnitAt(i);
    if (chr == CharCode.carriageReturn) {
      if (i + 1 < len && str.codeUnitAt(i + 1) == CharCode.lineFeed) {
        r.add(i + 2);
        i++; // skip \n
      } else {
        r.add(i + 1);
      }
    } else if (chr == CharCode.lineFeed) {
      r.add(i + 1);
    }
  }
  return readOnly ? _createUintArray(r) : r;
}

/// 1:1: `export function createLineStarts(r, str)`.
LineStarts createLineStarts(List<int> r, String str) {
  r.clear();
  r.add(0);
  int cr = 0;
  int lf = 0;
  int crlf = 0;
  bool isBasicASCII = true;
  final int len = str.length;

  for (int i = 0; i < len; i++) {
    final int chr = str.codeUnitAt(i);
    if (chr == CharCode.carriageReturn) {
      if (i + 1 < len && str.codeUnitAt(i + 1) == CharCode.lineFeed) {
        crlf++;
        r.add(i + 2);
        i++; // skip \n
      } else {
        cr++;
        r.add(i + 1);
      }
    } else if (chr == CharCode.lineFeed) {
      lf++;
      r.add(i + 1);
    } else if (isBasicASCII) {
      if (chr != CharCode.tab && (chr < 32 || chr > 126)) {
        isBasicASCII = false;
      }
    }
  }
  final LineStarts result =
      LineStarts(_createUintArray(r), cr, lf, crlf, isBasicASCII);
  r.clear();
  return result;
}

/// 1:1: `private getIndexOf`'s return shape.
class IndexRemainder {
  const IndexRemainder(this.index, this.remainder);

  final int index;
  final int remainder;
}

/// 1:1: `class PieceTreeSearchCache`.
///
/// Caches the last few `nodeAt`/`getLineRawContent` lookups by offset so
/// repeated reads (scrolling, repaint) do not re-walk the tree.
class PieceTreeSearchCache {
  PieceTreeSearchCache(this._limit);

  final int _limit;
  final List<_NodeAtOffsetCache> _cache = <_NodeAtOffsetCache>[];

  NodePosition? get(int offset) {
    for (final _NodeAtOffsetCache c in _cache) {
      if (c.nodeStartOffset <= offset &&
          offset < c.nodeStartOffset + c.node.piece.length) {
        return NodePosition(
            c.node, offset - c.nodeStartOffset, c.nodeStartOffset);
      }
    }
    return null;
  }

  ({TreeNode node, int nodeStartLineNumber})? get2(int lineNumber) {
    for (final _NodeAtOffsetCache c in _cache) {
      if (c.nodeStartLineNumber != null &&
          c.nodeStartLineNumber! <= lineNumber &&
          lineNumber < c.nodeStartLineNumber! + c.node.piece.lineFeedCnt + 1) {
        return (
          node: c.node,
          nodeStartLineNumber: c.nodeStartLineNumber!,
        );
      }
    }
    return null;
  }

  void set(_NodeAtOffsetCache value) {
    for (int i = 0; i < _cache.length; i++) {
      if (identical(_cache[i].node, value.node) &&
          _cache[i].nodeStartOffset == value.nodeStartOffset) {
        _cache[i] = value;
        return;
      }
    }
    if (_cache.length >= _limit) _cache.removeAt(0);
    _cache.add(value);
  }

  void validate(int offset) {
    for (int i = 0; i < _cache.length; i++) {
      if (offset < _cache[i].nodeStartOffset) {
        _cache.removeAt(i--);
      }
    }
  }

  void reset() => _cache.clear();
}

class _NodeAtOffsetCache {
  _NodeAtOffsetCache(this.node, this.nodeStartOffset, this.nodeStartLineNumber);

  final TreeNode node;
  final int nodeStartOffset;
  final int? nodeStartLineNumber;
}

/// 1:1: `class PieceTreeSnapshot implements ITextSnapshot`.
class PieceTreeSnapshot implements ITextSnapshot {
  PieceTreeSnapshot(PieceTreeBase tree, this._BOM) {
    if (!identical(tree.root, sentinel)) {
      tree.iterate(tree.root, (TreeNode node) {
        if (!identical(node, sentinel)) {
          _pieces.add(node.piece);
        }
        return true;
      });
    }
  }

  final List<Piece> _pieces = <Piece>[];
  int _index = 0;
  final String _BOM;

  @override
  String? read() {
    if (_index >= _pieces.length) {
      if (_index == 0) {
        _index++;
        return _BOM;
      }
      return null;
    }

    if (_index == 0) {
      // Prepend the BOM to the first chunk.
      _index++;
      return _BOM + _getContentOfPiece(_pieces[0]);
    }

    final String content = _getContentOfPiece(_pieces[_index - 1]);
    _index++;
    return content;
  }

  String _getContentOfPiece(Piece piece) => '';
}
