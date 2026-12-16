// Port of vscode-textbuffer `src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeBase.ts`.
//
// The piece tree: immutable buffer chunks + a mutable change buffer, indexed by a
// red-black tree whose nodes carry `size_left` / `lf_left`, so offset↔position
// conversion is O(log n) and edits touch O(log n) nodes.
//
// Dart differences (per member where it matters):
//  * `{ line, column }` literals → [BufferCursor].
//  * `private` members are library-private (`_name`).
//  * `substr` → `substring`; `charCodeAt` → `codeUnitAt`.
//  * `Uint16Array | Uint32Array | number[]` → `List<int>`.
//  * `nodeAt` / `nodeAt2` return `NodePosition`; TS returns `null!` at the end,
//    which cannot happen for in-range input, so the port clamps instead.
//  * `positionInBuffer`'s TS overloads (write into `ret`, or return) collapse to
//    two methods: [positionInBuffer] returns, [positionInBufferInto] fills `ret`.

import 'char_code.dart';
import 'piece_tree_types.dart';
import 'position.dart';
import 'range.dart';
import 'rb_tree_base.dart';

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
  // `_createUintArray` must copy: the caller's scratch list `r` is cleared
  // immediately after (TS allocates a new typed array here, so the reset is
  // safe there but would empty a shared list in Dart).
  final LineStarts result =
      LineStarts(List<int>.of(r), cr, lf, crlf, isBasicASCII);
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
class PieceTreeSearchCache {
  PieceTreeSearchCache(this._limit);

  final int _limit;
  final List<_CacheEntry> _byOffset = <_CacheEntry>[];
  final List<_CacheEntry> _byLine = <_CacheEntry>[];

  NodePosition? get(int offset) {
    for (int i = _byOffset.length - 1; i >= 0; i--) {
      final _CacheEntry c = _byOffset[i];
      if (c.nodeStartOffset <= offset &&
          offset <= c.nodeStartOffset + c.node.piece.length) {
        return NodePosition(
            c.node, offset - c.nodeStartOffset, c.nodeStartOffset);
      }
    }
    return null;
  }

  ({TreeNode node, int nodeStartLineNumber})? get2(int lineNumber) {
    for (int i = _byLine.length - 1; i >= 0; i--) {
      final _CacheEntry c = _byLine[i];
      final int? start = c.nodeStartLineNumber;
      if (start == null || start < 1) continue;
      // 1:1 with Upstream `PieceTreeSearchCache.get2`: the cached node must
      // start *before* the requested line, so `getLineRawContent` can index
      // `lineNumber - nodeStartLineNumber - 1 >= 0`.
      if (start < lineNumber &&
          start + c.node.piece.lineFeedCnt >= lineNumber) {
        return (node: c.node, nodeStartLineNumber: start);
      }
    }
    return null;
  }

  void set(_CacheEntry value) {
    _insert(_byOffset, value, (a, b) => a.nodeStartOffset == b.nodeStartOffset);
    if (value.nodeStartLineNumber != null) {
      _insert(_byLine, value,
          (a, b) => a.nodeStartLineNumber == b.nodeStartLineNumber);
    }
  }

  void _insert(List<_CacheEntry> list, _CacheEntry value,
      bool Function(_CacheEntry, _CacheEntry) same) {
    for (int i = 0; i < list.length; i++) {
      if (identical(list[i].node, value.node) && same(list[i], value)) {
        list[i] = value;
        return;
      }
    }
    if (list.length >= _limit) list.removeAt(0);
    list.add(value);
  }

  /// 1:1: `validate(offset)` — drops entries whose node was detached or that
  /// start at/after [offset].
  ///
  /// The `parent == null` half is essential: a deleted node keeps a stale
  /// `nodeStartOffset`, so an offset-only check would hand back a node that is no
  /// longer in the tree and every later walk would loop on it.
  void validate(int offset) {
    _byOffset.removeWhere((_CacheEntry c) =>
        !c.node.isLinked || c.nodeStartOffset >= offset);
    _byLine.removeWhere((_CacheEntry c) =>
        !c.node.isLinked || c.nodeStartOffset >= offset);
  }

  void reset() {
    _byOffset.clear();
    _byLine.clear();
  }
}

class _CacheEntry {
  _CacheEntry(this.node, this.nodeStartOffset, [this.nodeStartLineNumber]);

  final TreeNode node;
  final int nodeStartOffset;

  /// Set only by `getLineRawContent`; `nodeAt` caches by offset alone.
  final int? nodeStartLineNumber;
}

/// 1:1: `class PieceTreeSnapshot implements ITextSnapshot`.
///
/// Yields one piece of content per `read()`, with the BOM prepended to the first
/// chunk (TS does it in the first iteration).
class PieceTreeSnapshot implements ITextSnapshot {
  PieceTreeSnapshot(PieceTreeBase tree, this._BOM) : _tree = tree {
    final List<Piece> pieces = <Piece>[];
    if (!identical(tree.root, sentinel)) {
      tree.iterate(tree.root, (TreeNode node) {
        if (!identical(node, sentinel)) pieces.add(node.piece);
        return true;
      });
    }
    _pieces.addAll(pieces);
  }

  final PieceTreeBase _tree;
  final String _BOM;
  final List<Piece> _pieces = <Piece>[];
  int _index = 0;

  @override
  String? read() {
    if (_index >= _pieces.length) {
      if (_index == 0) {
        _index++;
        return _BOM;
      }
      return null;
    }

    final Piece piece = _pieces[_index];
    _index++;
    final String content = _tree.getPieceContent(piece);
    if (_index == 1) return _BOM + content;
    return content;
  }
}

/// 1:1: `export class PieceTreeBase`.
class PieceTreeBase {
  PieceTreeBase(List<StringBufferHolder> chunks, String eol,
      bool eolNormalized) {
    create(chunks, eol, eolNormalized);
  }

  TreeNode root = sentinel;

  /// 0 is the change buffer; the rest are the read-only original chunks.
  List<StringBufferHolder> buffers = <StringBufferHolder>[];

  int _lineCnt = 1;
  int _length = 0;
  String _EOL = '\n';

  /// Length of [_EOL] in UTF-16 units.
  int _EOLLength = 1;

  bool _EOLNormalized = false;
  BufferCursor _lastChangeBufferPos = const BufferCursor(0, 0);
  late PieceTreeSearchCache _searchCache;
  ({int lineNumber, String value}) _lastVisitedLine =
      (lineNumber: 0, value: '');

  // ---------------------------------------------------------------------------
  // Construction
  // ---------------------------------------------------------------------------

  void create(List<StringBufferHolder> chunks, String eol, bool eolNormalized) {
    _buffers = <StringBufferHolder>[StringBufferHolder('', <int>[0])];
    _lastChangeBufferPos = const BufferCursor(0, 0);
    root = sentinel;
    _lineCnt = 1;
    _length = 0;
    _EOL = eol;
    _EOLLength = eol.length;
    _EOLNormalized = eolNormalized;

    TreeNode? lastNode;
    for (int i = 0; i < chunks.length; i++) {
      if (chunks[i].buffer.isNotEmpty) {
        final List<int> lineStarts = chunks[i].lineStarts;
        final Piece piece = Piece(
          i + 1,
          const BufferCursor(0, 0),
          BufferCursor(lineStarts.length - 1,
              chunks[i].buffer.length - lineStarts[lineStarts.length - 1]),
          lineStarts.length - 1,
          chunks[i].buffer.length,
        );
        _buffers.add(chunks[i]);
        lastNode = _rbInsertRight(lastNode, piece);
      }
    }

    _searchCache = PieceTreeSearchCache(1);
    _lastVisitedLine = (lineNumber: 0, value: '');
    _computeBufferMetadata();
  }

  /// 1:1: `normalizeEOL(eol)` rebuilds the tree in ~64KB chunks.
  void normalizeEOL(String eol) {
    final int min = averageBufferSize - (averageBufferSize ~/ 3);
    final int max = min * 2;

    String tempChunk = '';
    int tempChunkLen = 0;
    final List<StringBufferHolder> chunks = <StringBufferHolder>[];

    iterate(root, (TreeNode node) {
      final String str = _getNodeContent(node);
      final int len = str.length;
      if (tempChunkLen <= min || tempChunkLen + len < max) {
        tempChunk += str;
        tempChunkLen += len;
        return true;
      }

      // flush anyways
      final String text =
          tempChunk.replaceAll(RegExp(r'\r\n|\r|\n'), eol);
      chunks.add(StringBufferHolder(text, createLineStartsFast(text)));
      tempChunk = str;
      tempChunkLen = len;
      return true;
    });

    if (tempChunkLen > 0) {
      final String text = tempChunk.replaceAll(RegExp(r'\r\n|\r|\n'), eol);
      chunks.add(StringBufferHolder(text, createLineStartsFast(text)));
    }

    create(chunks, eol, true);
  }

  // ---------------------------------------------------------------------------
  // Buffer API
  // ---------------------------------------------------------------------------

  /// 1:1: `getEOL()`.
  String getEOL() => _EOL;

  /// 1:1: `setEOL(newEOL)`.
  void setEOL(String newEOL) {
    _EOL = newEOL;
    _EOLLength = _EOL.length;
    normalizeEOL(newEOL);
  }

  /// 1:1: `createSnapshot(BOM)`.
  ITextSnapshot createSnapshot(String BOM) => PieceTreeSnapshot(this, BOM);

  /// 1:1: `equal(other)` — same length, same line count, same content.
  bool equal(PieceTreeBase other) {
    if (getLength() != other.getLength()) return false;
    if (getLineCount() != other.getLineCount()) return false;

    int offset = 0;
    return iterate(root, (TreeNode node) {
      if (identical(node, sentinel)) return true;
      final String str = _getNodeContent(node);
      final int len = str.length;
      final NodePosition startPosition = other.nodeAt(offset);
      final NodePosition endPosition = other.nodeAt(offset + len);
      final String val =
          other.getValueInRange2(startPosition, endPosition);

      offset += len;
      return str == val;
    });
  }

  /// 1:1: `getOffsetAt(lineNumber, column)`.
  int getOffsetAt(int lineNumber, int column) {
    int leftLen = 0; // inorder

    TreeNode x = root;
    while (!identical(x, sentinel)) {
      if (!identical(x.left, sentinel) && x.lf_left + 1 >= lineNumber) {
        x = x.left;
      } else if (x.lf_left + x.piece.lineFeedCnt + 1 >= lineNumber) {
        leftLen += x.size_left;
        // lineNumber >= 2
        final int accumulatedValInCurrentIndex =
            _getAccumulatedValue(x, lineNumber - x.lf_left - 2);
        return leftLen += accumulatedValInCurrentIndex + column - 1;
      } else {
        lineNumber -= x.lf_left + x.piece.lineFeedCnt;
        leftLen += x.size_left + x.piece.length;
        x = x.right;
      }
    }

    return leftLen;
  }

  /// 1:1: `getPositionAt(offset)`.
  Position getPositionAt(int offset) {
    offset = offset.floor();
    if (offset < 0) offset = 0;

    TreeNode x = root;
    int lfCnt = 0;
    final int originalOffset = offset;

    while (!identical(x, sentinel)) {
      if (x.size_left != 0 && x.size_left >= offset) {
        x = x.left;
      } else if (x.size_left + x.piece.length >= offset) {
        final IndexRemainder out = _getIndexOf(x, offset - x.size_left);
        lfCnt += x.lf_left + out.index;

        if (out.index == 0) {
          final int lineStartOffset = getOffsetAt(lfCnt + 1, 1);
          final int column = originalOffset - lineStartOffset;
          return Position(lfCnt + 1, column + 1);
        }

        return Position(lfCnt + 1, out.remainder + 1);
      } else {
        offset -= x.size_left + x.piece.length;
        lfCnt += x.lf_left + x.piece.lineFeedCnt;

        if (identical(x.right, sentinel)) {
          // last node
          final int lineStartOffset = getOffsetAt(lfCnt + 1, 1);
          final int column = originalOffset - offset - lineStartOffset;
          return Position(lfCnt + 1, column + 1);
        } else {
          x = x.right;
        }
      }
    }

    return const Position(1, 1);
  }

  /// 1:1: `getValueInRange(range, eol?)`.
  String getValueInRange(Range range, [String? eol]) {
    if (range.startLineNumber == range.endLineNumber &&
        range.startColumn == range.endColumn) {
      return '';
    }

    final NodePosition startPosition =
        nodeAt2(range.startLineNumber, range.startColumn);
    final NodePosition endPosition =
        nodeAt2(range.endLineNumber, range.endColumn);

    final String value = getValueInRange2(startPosition, endPosition);
    if (eol != null) {
      if (eol != _EOL || !_EOLNormalized) {
        return value.replaceAll(RegExp(r'\r\n|\r|\n'), eol);
      }

      if (eol == getEOL() && _EOLNormalized) {
        return value;
      }
      return value.replaceAll(RegExp(r'\r\n|\r|\n'), eol);
    }
    return value;
  }

  /// 1:1: `getValueInRange2(startPosition, endPosition)`.
  String getValueInRange2(NodePosition startPosition, NodePosition endPosition) {
    if (identical(startPosition.node, endPosition.node)) {
      final TreeNode node = startPosition.node as TreeNode;
      final String buffer = _buffers[node.piece.bufferIndex].buffer;
      final int startOffset =
          _offsetInBuffer(node.piece.bufferIndex, node.piece.start);
      return buffer.substring(startOffset + startPosition.remainder,
          startOffset + endPosition.remainder);
    }

    TreeNode x = startPosition.node as TreeNode;
    final String buffer = _buffers[x.piece.bufferIndex].buffer;
    final int startOffset = _offsetInBuffer(x.piece.bufferIndex, x.piece.start);
    final StringBuffer ret = StringBuffer(
        buffer.substring(startOffset + startPosition.remainder,
            startOffset + x.piece.length));

    x = x.next();
    while (!identical(x, sentinel)) {
      final String nodeBuffer = _buffers[x.piece.bufferIndex].buffer;
      final int nodeStartOffset =
          _offsetInBuffer(x.piece.bufferIndex, x.piece.start);

      if (identical(x, endPosition.node)) {
        ret.write(nodeBuffer.substring(
            nodeStartOffset, nodeStartOffset + endPosition.remainder));
        break;
      } else {
        ret.write(nodeBuffer.substring(
            nodeStartOffset, nodeStartOffset + x.piece.length));
      }

      x = x.next();
    }

    return ret.toString();
  }

  /// 1:1: `getLinesContent()`.
  ///
  /// Handles dangling CRs across piece boundaries, which is why it cannot simply
  /// split the result of [getLinesRawContent].
  List<String> getLinesContent() {
    final List<String> lines = <String>[];
    String currentLine = '';
    bool danglingCR = false;

    iterate(root, (TreeNode node) {
      if (identical(node, sentinel)) return true;

      final Piece piece = node.piece;
      int pieceLength = piece.length;
      if (pieceLength == 0) return true;

      final String buffer = _buffers[piece.bufferIndex].buffer;
      final List<int> lineStarts = _buffers[piece.bufferIndex].lineStarts;

      final int pieceStartLine = piece.start.line;
      final int pieceEndLine = piece.end.line;
      int pieceStartOffset = lineStarts[pieceStartLine] + piece.start.column;

      if (danglingCR) {
        if (buffer.codeUnitAt(pieceStartOffset) == CharCode.lineFeed) {
          // pretend the \n was in the previous piece..
          pieceStartOffset++;
          pieceLength--;
        }
        lines.add(currentLine);
        currentLine = '';
        danglingCR = false;
        if (pieceLength == 0) return true;
      }

      if (pieceStartLine == pieceEndLine) {
        // this piece has no new lines
        if (!_EOLNormalized &&
            buffer.codeUnitAt(pieceStartOffset + pieceLength - 1) ==
                CharCode.carriageReturn) {
          danglingCR = true;
          currentLine +=
              buffer.substring(pieceStartOffset, pieceStartOffset + pieceLength - 1);
        } else {
          currentLine +=
              buffer.substring(pieceStartOffset, pieceStartOffset + pieceLength);
        }
        return true;
      }

      // add the text before the first line start in this piece
      currentLine += _EOLNormalized
          ? buffer.substring(pieceStartOffset,
              _max(pieceStartOffset, lineStarts[pieceStartLine + 1] - _EOLLength))
          : buffer
              .substring(pieceStartOffset, lineStarts[pieceStartLine + 1])
              .replaceFirst(RegExp(r'(\r\n|\r|\n)$'), '');
      lines.add(currentLine);

      for (int line = pieceStartLine + 1; line < pieceEndLine; line++) {
        currentLine = _EOLNormalized
            ? buffer.substring(
                lineStarts[line], lineStarts[line + 1] - _EOLLength)
            : buffer
                .substring(lineStarts[line], lineStarts[line + 1])
                .replaceFirst(RegExp(r'(\r\n|\r|\n)$'), '');
        lines.add(currentLine);
      }

      if (!_EOLNormalized &&
          buffer.codeUnitAt(lineStarts[pieceEndLine] + piece.end.column - 1) ==
              CharCode.carriageReturn) {
        danglingCR = true;
        if (piece.end.column == 0) {
          // The last line ended with a \r; undo the push, the next iteration
          // will push it.
          lines.removeLast();
        } else {
          currentLine = buffer.substring(
              lineStarts[pieceEndLine], lineStarts[pieceEndLine] + piece.end.column - 1);
        }
      } else {
        currentLine = buffer.substring(
            lineStarts[pieceEndLine], lineStarts[pieceEndLine] + piece.end.column);
      }

      return true;
    });

    if (danglingCR) {
      lines.add(currentLine);
      currentLine = '';
    }

    lines.add(currentLine);
    return lines;
  }

  /// 1:1: `getLength()`.
  int getLength() => _length;

  /// 1:1: `getLineCount()`.
  int getLineCount() => _lineCnt;

  /// 1:1: `getLineContent(lineNumber)`.
  String getLineContent(int lineNumber) {
    if (_lastVisitedLine.lineNumber == lineNumber) {
      return _lastVisitedLine.value;
    }

    _lastVisitedLine = (lineNumber: lineNumber, value: '');

    final String value;
    if (lineNumber == _lineCnt) {
      value = getLineRawContent(lineNumber);
    } else if (_EOLNormalized) {
      value = getLineRawContent(lineNumber, _EOLLength);
    } else {
      value = getLineRawContent(lineNumber)
          .replaceFirst(RegExp(r'(\r\n|\r|\n)$'), '');
    }
    _lastVisitedLine = (lineNumber: lineNumber, value: value);
    return value;
  }

  /// 1:1: `getLineCharCode(lineNumber, index)`.
  int getLineCharCode(int lineNumber, int index) {
    final NodePosition nodePos = nodeAt2(lineNumber, index + 1);
    return _getCharCode(nodePos);
  }

  /// 1:1: `getCharCode(offset)`.
  int getCharCode(int offset) {
    final NodePosition nodePos = nodeAt(offset);
    return _getCharCode(nodePos);
  }

  /// 1:1: `private _getCharCode(nodePos)`.
  int _getCharCode(NodePosition nodePos) {
    final TreeNode node = nodePos.node as TreeNode;
    if (nodePos.remainder == node.piece.length) {
      // the char is at the head of the next node
      final TreeNode matchingNode = node.next();
      if (identical(matchingNode, sentinel)) return 0;

      final StringBufferHolder buffer = _buffers[matchingNode.piece.bufferIndex];
      final int startOffset = _offsetInBuffer(
          matchingNode.piece.bufferIndex, matchingNode.piece.start);
      if (startOffset >= buffer.buffer.length) return 0;
      return buffer.buffer.codeUnitAt(startOffset);
    } else {
      final StringBufferHolder buffer = _buffers[node.piece.bufferIndex];
      final int startOffset =
          _offsetInBuffer(node.piece.bufferIndex, node.piece.start);
      final int targetOffset = startOffset + nodePos.remainder;
      if (targetOffset >= buffer.buffer.length) return 0;
      return buffer.buffer.codeUnitAt(targetOffset);
    }
  }

  /// 1:1: `getNearestChunk(offset)`.
  String getNearestChunk(int offset) {
    final NodePosition nodePos = nodeAt(offset);
    final TreeNode node = nodePos.node as TreeNode;
    if (nodePos.remainder == node.piece.length) {
      // the offset is at the head of the next node
      final TreeNode matchingNode = node.next();
      if (identical(matchingNode, sentinel)) return '';

      final StringBufferHolder buffer = _buffers[matchingNode.piece.bufferIndex];
      final int startOffset = _offsetInBuffer(
          matchingNode.piece.bufferIndex, matchingNode.piece.start);
      return buffer.buffer.substring(
          startOffset, startOffset + matchingNode.piece.length);
    } else {
      final StringBufferHolder buffer = _buffers[node.piece.bufferIndex];
      final int startOffset =
          _offsetInBuffer(node.piece.bufferIndex, node.piece.start);
      final int targetOffset = startOffset + nodePos.remainder;
      final int targetEnd = startOffset + node.piece.length;
      return buffer.buffer.substring(targetOffset, targetEnd);
    }
  }

  /// 1:1: `getLineLength(lineNumber)`.
  int getLineLength(int lineNumber) {
    if (lineNumber == getLineCount()) {
      final int startOffset = getOffsetAt(lineNumber, 1);
      return getLength() - startOffset;
    }
    return getOffsetAt(lineNumber + 1, 1) -
        getOffsetAt(lineNumber, 1) -
        _EOLLength;
  }

  /// 1:1: `getLinesRawContent()`.
  String getLinesRawContent() => _getContentOfSubTree(root);

  // ---------------------------------------------------------------------------
  // Internal accessors (library-private, 1:1 with the TS `private`s)
  // ---------------------------------------------------------------------------

  List<StringBufferHolder> get _buffers => buffers;
  set _buffers(List<StringBufferHolder> value) => buffers = value;

  static int _max(int a, int b) => a > b ? a : b;

  static int _min(int a, int b) => a < b ? a : b;

  /// 1:1: `private offsetInBuffer(bufferIndex, cursor)`.
  int _offsetInBuffer(int bufferIndex, BufferCursor cursor) =>
      _buffers[bufferIndex].lineStarts[cursor.line] + cursor.column;

  /// 1:1: `private getLineFeedCnt(bufferIndex, start, end)`.
  int _getLineFeedCnt(int bufferIndex, BufferCursor start, BufferCursor end) {
    // A line break after `start` does not depend on where in it `start` sits.
    // `end` needs care: `abc\r|\n` contains a break the naive line diff misses.
    if (end.column == 0) {
      return end.line - start.line;
    }

    final List<int> lineStarts = _buffers[bufferIndex].lineStarts;
    if (end.line == lineStarts.length - 1) {
      // no \n after end, otherwise there would be one more lineStart
      return end.line - start.line;
    }

    final int nextLineStartOffset = lineStarts[end.line + 1];
    final int endOffset = lineStarts[end.line] + end.column;
    if (nextLineStartOffset > endOffset + 1) {
      // more than 1 character after end, so it cannot be \n
      return end.line - start.line;
    }
    // endOffset + 1 == nextLineStartOffset, so the char at endOffset is \n;
    // check the character before it.
    final int previousCharOffset = endOffset - 1;
    final String buffer = _buffers[bufferIndex].buffer;

    if (buffer.codeUnitAt(previousCharOffset) == CharCode.carriageReturn) {
      return end.line - start.line + 1;
    }
    return end.line - start.line;
  }

  /// 1:1: `private positionInBuffer(node, remainder)`.
  BufferCursor positionInBuffer(TreeNode node, int remainder) {
    final BufferCursor ret = const BufferCursor(0, 0);
    return positionInBufferInto(node, remainder, ret);
  }

  /// 1:1: the `positionInBuffer(node, remainder, ret)` overload.
  ///
  /// Returns the same value as [ret] so callers that used the TS overloads get
  /// the filled cursor back.
  BufferCursor positionInBufferInto(
      TreeNode node, int remainder, BufferCursor ret) {
    final Piece piece = node.piece;
    final int bufferIndex = node.piece.bufferIndex;
    final List<int> lineStarts = _buffers[bufferIndex].lineStarts;

    final int startOffset =
        lineStarts[piece.start.line] + piece.start.column;
    final int offset = startOffset + remainder;

    // binary search offset between startOffset and endOffset
    int low = piece.start.line;
    int high = piece.end.line;

    int mid = 0;
    int midStop = 0;
    int midStart = 0;

    while (low <= high) {
      mid = low + ((high - low) ~/ 2);
      midStart = lineStarts[mid];

      if (mid == high) break;

      midStop = lineStarts[mid + 1];

      if (offset < midStart) {
        high = mid - 1;
      } else if (offset >= midStop) {
        low = mid + 1;
      } else {
        break;
      }
    }

    final int line = mid;
    final int column = offset - midStart;
    ret = BufferCursor(line, column);
    return ret;
  }

  /// 1:1: `private getIndexOf(node, accumulatedValue)`.
  IndexRemainder _getIndexOf(TreeNode node, int accumulatedValue) {
    final Piece piece = node.piece;
    final BufferCursor pos = positionInBuffer(node, accumulatedValue);
    final int lineCnt = pos.line - piece.start.line;

    if (_offsetInBuffer(piece.bufferIndex, piece.end) -
            _offsetInBuffer(piece.bufferIndex, piece.start) ==
        accumulatedValue) {
      // We are checking the end of this node, so a CRLF check is necessary.
      final int realLineCnt =
          _getLineFeedCnt(piece.bufferIndex, piece.start, pos);
      if (realLineCnt != lineCnt) {
        // aha yes, CRLF
        return IndexRemainder(realLineCnt, 0);
      }
    }

    return IndexRemainder(lineCnt, pos.column);
  }

  /// 1:1: `private getAccumulatedValue(node, index)`.
  int _getAccumulatedValue(TreeNode node, int index) {
    if (index < 0) return 0;
    final Piece piece = node.piece;
    final List<int> lineStarts = _buffers[piece.bufferIndex].lineStarts;
    final int expectedLineStartIndex = piece.start.line + index + 1;
    if (expectedLineStartIndex > piece.end.line) {
      return lineStarts[piece.end.line] +
          piece.end.column -
          lineStarts[piece.start.line] -
          piece.start.column;
    }
    return lineStarts[expectedLineStartIndex] -
        lineStarts[piece.start.line] -
        piece.start.column;
  }

  /// 1:1: `private getNodeContent(node)`.
  String _getNodeContent(TreeNode node) {
    if (identical(node, sentinel)) return '';
    final StringBufferHolder buffer = _buffers[node.piece.bufferIndex];
    final Piece piece = node.piece;
    final int startOffset = _offsetInBuffer(piece.bufferIndex, piece.start);
    final int endOffset = _offsetInBuffer(piece.bufferIndex, piece.end);
    return buffer.buffer.substring(startOffset, endOffset);
  }

  /// 1:1: `getPieceContent(piece)`.
  String getPieceContent(Piece piece) {
    final StringBufferHolder buffer = _buffers[piece.bufferIndex];
    final int startOffset = _offsetInBuffer(piece.bufferIndex, piece.start);
    final int endOffset = _offsetInBuffer(piece.bufferIndex, piece.end);
    return buffer.buffer.substring(startOffset, endOffset);
  }

  /// 1:1: `private getContentOfSubTree(node)`.
  String _getContentOfSubTree(TreeNode node) {
    final StringBuffer str = StringBuffer();
    iterate(node, (TreeNode n) {
      str.write(_getNodeContent(n));
      return true;
    });
    return str.toString();
  }

  /// 1:1: `iterate(node, callback)`.
  bool iterate(TreeNode node, bool Function(TreeNode node) callback) {
    if (identical(node, sentinel)) {
      return callback(sentinel);
    }

    final bool leftRet = iterate(node.left, callback);
    if (!leftRet) return leftRet;

    return callback(node) && iterate(node.right, callback);
  }

  /// 1:1: `private computeBufferMetadata()`.
  void _computeBufferMetadata() {
    TreeNode x = root;
    int lfCnt = 1;
    int len = 0;

    while (!identical(x, sentinel)) {
      lfCnt += x.lf_left + x.piece.lineFeedCnt;
      len += x.size_left + x.piece.length;
      x = x.right;
    }

    _lineCnt = lfCnt;
    _length = len;
    // Any mutation changes offsets. TS keeps a validated cache; the port resets
    // it outright because a stale entry here produced an infinite tree walk
    // (insert → delete → insert at the same offset).
    _searchCache.reset();
  }

  // ---------------------------------------------------------------------------
  // Tree insertion (1:1 with TS `rbInsertRight` / `rbInsertLeft`)
  // ---------------------------------------------------------------------------

  TreeNode _rbInsertRight(TreeNode? node, Piece p) {
    final TreeNode z = TreeNode(p, NodeColor.red);
    z.left = sentinel;
    z.right = sentinel;
    z.parent = sentinel;
    z.size_left = 0;
    z.lf_left = 0;

    final TreeNode x = root;
    if (identical(x, sentinel)) {
      root = z;
      z.color = NodeColor.black;
    } else if (identical(node!.right, sentinel)) {
      node.right = z;
      z.parent = node;
    } else {
      final TreeNode nextNode = leftest(node.right);
      nextNode.left = z;
      z.parent = nextNode;
    }

    fixInsert(this, z);
    return z;
  }

  TreeNode _rbInsertLeft(TreeNode? node, Piece p) {
    final TreeNode z = TreeNode(p, NodeColor.red);
    z.left = sentinel;
    z.right = sentinel;
    z.parent = sentinel;
    z.size_left = 0;
    z.lf_left = 0;

    if (identical(root, sentinel)) {
      root = z;
      z.color = NodeColor.black;
    } else if (identical(node!.left, sentinel)) {
      node.left = z;
      z.parent = node;
    } else {
      final TreeNode prevNode = rightmost(node.left);
      prevNode.right = z;
      z.parent = prevNode;
    }

    fixInsert(this, z);
    return z;
  }

  // ---------------------------------------------------------------------------
  // Editing (1:1 with TS `insert` / `delete` and their helpers)
  // ---------------------------------------------------------------------------

  /// 1:1: `insert(offset, value, eolNormalized = false)`.
  void insert(int offset, String value, [bool eolNormalized = false]) {
    _EOLNormalized = _EOLNormalized && eolNormalized;
    _lastVisitedLine = (lineNumber: 0, value: '');

    if (!identical(root, sentinel)) {
      final NodePosition pos = nodeAt(offset);
      final TreeNode node = pos.node as TreeNode;
      final Piece piece = node.piece;
      final BufferCursor insertPosInBuffer =
          positionInBuffer(node, pos.remainder);

      if (piece.bufferIndex == 0 &&
          piece.end.line == _lastChangeBufferPos.line &&
          piece.end.column == _lastChangeBufferPos.column &&
          (pos.nodeStartOffset + piece.length == offset) &&
          value.length < averageBufferSize) {
        // changed buffer
        _appendToNode(node, value);
        _computeBufferMetadata();
        return;
      }

      if (pos.nodeStartOffset == offset) {
        _insertContentToNodeLeft(value, node);
        _searchCache.validate(offset);
      } else if (pos.nodeStartOffset + node.piece.length > offset) {
        // inserting into the middle of a node
        final List<TreeNode> nodesToDel = <TreeNode>[];
        Piece newRightPiece = Piece(
          piece.bufferIndex,
          insertPosInBuffer,
          piece.end,
          _getLineFeedCnt(piece.bufferIndex, insertPosInBuffer, piece.end),
          _offsetInBuffer(piece.bufferIndex, piece.end) -
              _offsetInBuffer(piece.bufferIndex, insertPosInBuffer),
        );

        if (_shouldCheckCRLF() && _endWithCRString(value)) {
          final int headOfRight = _nodeCharCodeAt(node, pos.remainder);
          if (headOfRight == 10) {
            final BufferCursor newStart =
                BufferCursor(newRightPiece.start.line + 1, 0);
            newRightPiece = Piece(
              newRightPiece.bufferIndex,
              newStart,
              newRightPiece.end,
              _getLineFeedCnt(
                  newRightPiece.bufferIndex, newStart, newRightPiece.end),
              newRightPiece.length - 1,
            );
            value += '\n';
          }
        }

        // reuse node for content before the insertion point
        if (_shouldCheckCRLF() && _startWithLFString(value)) {
          final int tailOfLeft = _nodeCharCodeAt(node, pos.remainder - 1);
          if (tailOfLeft == 13) {
            final BufferCursor previousPos =
                positionInBuffer(node, pos.remainder - 1);
            _deleteNodeTail(node, previousPos);
            value = '\r$value';
            if (node.piece.length == 0) nodesToDel.add(node);
          } else {
            _deleteNodeTail(node, insertPosInBuffer);
          }
        } else {
          _deleteNodeTail(node, insertPosInBuffer);
        }

        final List<Piece> newPieces = _createNewPieces(value);
        if (newRightPiece.length > 0) {
          _rbInsertRight(node, newRightPiece);
        }

        TreeNode tmpNode = node;
        for (int k = 0; k < newPieces.length; k++) {
          tmpNode = _rbInsertRight(tmpNode, newPieces[k]);
        }
        _deleteNodes(nodesToDel);
      } else {
        _insertContentToNodeRight(value, node);
      }
    } else {
      // insert new node
      final List<Piece> pieces = _createNewPieces(value);
      TreeNode? node = _rbInsertLeft(null, pieces[0]);
      for (int k = 1; k < pieces.length; k++) {
        node = _rbInsertRight(node, pieces[k]);
      }
    }

    _computeBufferMetadata();
  }

  /// 1:1: `delete(offset, cnt)`.
  void delete(int offset, int cnt) {
    _lastVisitedLine = (lineNumber: 0, value: '');

    if (cnt <= 0 || identical(root, sentinel)) return;

    final NodePosition startPosition = nodeAt(offset);
    final NodePosition endPosition = nodeAt(offset + cnt);
    final TreeNode startNode = startPosition.node as TreeNode;
    final TreeNode endNode = endPosition.node as TreeNode;

    if (identical(startNode, endNode)) {
      final BufferCursor startSplitPosInBuffer =
          positionInBuffer(startNode, startPosition.remainder);
      final BufferCursor endSplitPosInBuffer =
          positionInBuffer(startNode, endPosition.remainder);

      if (startPosition.nodeStartOffset == offset) {
        if (cnt == startNode.piece.length) {
          // delete node
          final TreeNode next = startNode.next();
          rbDelete(this, startNode);
          _validateCRLFWithPrevNode(next);
          _computeBufferMetadata();
          return;
        }
        _deleteNodeHead(startNode, endSplitPosInBuffer);
        _searchCache.validate(offset);
        _validateCRLFWithPrevNode(startNode);
        _computeBufferMetadata();
        return;
      }

      if (startPosition.nodeStartOffset + startNode.piece.length == offset + cnt) {
        _deleteNodeTail(startNode, startSplitPosInBuffer);
        _validateCRLFWithNextNode(startNode);
        _computeBufferMetadata();
        return;
      }

      // delete content in the middle: this node is split in two
      _shrinkNode(startNode, startSplitPosInBuffer, endSplitPosInBuffer);
      _computeBufferMetadata();
      return;
    }

    // delete from the middle of startNode to the middle of endNode
    final List<TreeNode> nodesToDel = <TreeNode>[];

    final BufferCursor startSplitPosInBuffer =
        positionInBuffer(startNode, startPosition.remainder);
    _deleteNodeTail(startNode, startSplitPosInBuffer);
    _searchCache.validate(offset);
    if (startNode.piece.length == 0) nodesToDel.add(startNode);

    // delete the head of endNode
    final BufferCursor endSplitPosInBuffer =
        positionInBuffer(endNode, endPosition.remainder);
    _deleteNodeHead(endNode, endSplitPosInBuffer);
    _searchCache.validate(offset);
    if (endNode.piece.length == 0) nodesToDel.add(endNode);

    // delete nodes in between
    final TreeNode secondNode = startNode.next();
    for (TreeNode node = secondNode;
        !identical(node, sentinel) && !identical(node, endNode);
        node = node.next()) {
      nodesToDel.add(node);
    }

    final TreeNode prev =
        startNode.piece.length == 0 ? startNode.prev() : startNode;
    _deleteNodes(nodesToDel);
    _validateCRLFWithNextNode(prev);
    _computeBufferMetadata();
  }

  void _deleteNodes(List<TreeNode> nodes) {
    for (final TreeNode n in nodes) {
      rbDelete(this, n);
    }
  }

  /// 1:1: `private insertContentToNodeLeft(value, node)`.
  void _insertContentToNodeLeft(String value, TreeNode node) {
    final List<TreeNode> nodesToDel = <TreeNode>[];
    if (_shouldCheckCRLF() &&
        _endWithCRString(value) &&
        _startWithLFNode(node)) {
      // move `\n` to the new node
      final Piece piece = node.piece;
      final BufferCursor newStart = BufferCursor(piece.start.line + 1, 0);
      final Piece nPiece = Piece(
        piece.bufferIndex,
        newStart,
        piece.end,
        _getLineFeedCnt(piece.bufferIndex, newStart, piece.end),
        piece.length - 1,
      );

      node.piece = nPiece;
      value += '\n';
      updateTreeMetadata(this, node, -1, -1);

      if (node.piece.length == 0) nodesToDel.add(node);
    }

    final List<Piece> newPieces = _createNewPieces(value);
    TreeNode newNode = _rbInsertLeft(node, newPieces[newPieces.length - 1]);
    for (int k = newPieces.length - 2; k >= 0; k--) {
      newNode = _rbInsertLeft(newNode, newPieces[k]);
    }
    _validateCRLFWithPrevNode(newNode);
    _deleteNodes(nodesToDel);
  }

  /// 1:1: `private insertContentToNodeRight(value, node)`.
  void _insertContentToNodeRight(String value, TreeNode node) {
    String text = value;
    if (_adjustCarriageReturnFromNext(text, node)) {
      // move \n to the new node
      text += '\n';
    }

    final List<Piece> newPieces = _createNewPieces(text);
    final TreeNode newNode = _rbInsertRight(node, newPieces[0]);
    TreeNode tmpNode = newNode;

    for (int k = 1; k < newPieces.length; k++) {
      tmpNode = _rbInsertRight(tmpNode, newPieces[k]);
    }

    _validateCRLFWithPrevNode(newNode);
  }

  /// 1:1: `private deleteNodeTail(node, pos)`.
  void _deleteNodeTail(TreeNode node, BufferCursor pos) {
    final Piece piece = node.piece;
    final int originalLFCnt = piece.lineFeedCnt;
    final int originalEndOffset =
        _offsetInBuffer(piece.bufferIndex, piece.end);

    final BufferCursor newEnd = pos;
    final int newEndOffset = _offsetInBuffer(piece.bufferIndex, newEnd);
    final int newLineFeedCnt =
        _getLineFeedCnt(piece.bufferIndex, piece.start, newEnd);

    final int lfDelta = newLineFeedCnt - originalLFCnt;
    final int sizeDelta = newEndOffset - originalEndOffset;
    final int newLength = piece.length + sizeDelta;

    node.piece =
        Piece(piece.bufferIndex, piece.start, newEnd, newLineFeedCnt, newLength);

    updateTreeMetadata(this, node, sizeDelta, lfDelta);
  }

  /// 1:1: `private deleteNodeHead(node, pos)`.
  void _deleteNodeHead(TreeNode node, BufferCursor pos) {
    final Piece piece = node.piece;
    final int originalLFCnt = piece.lineFeedCnt;
    final int originalStartOffset =
        _offsetInBuffer(piece.bufferIndex, piece.start);

    final BufferCursor newStart = pos;
    final int newStartOffset = _offsetInBuffer(piece.bufferIndex, newStart);
    final int newLineFeedCnt =
        _getLineFeedCnt(piece.bufferIndex, newStart, piece.end);

    final int lfDelta = newLineFeedCnt - originalLFCnt;
    final int sizeDelta = originalStartOffset - newStartOffset;
    final int newLength = piece.length + sizeDelta;

    node.piece =
        Piece(piece.bufferIndex, newStart, piece.end, newLineFeedCnt, newLength);

    updateTreeMetadata(this, node, sizeDelta, lfDelta);
  }

  /// 1:1: `private shrinkNode(node, start, end)`.
  void _shrinkNode(TreeNode node, BufferCursor start, BufferCursor end) {
    final Piece piece = node.piece;
    final BufferCursor originalStartPos = piece.start;
    final BufferCursor originalEndPos = piece.end;

    // old piece: originalStartPos .. start
    final int oldLength = piece.length;
    final int oldLFCnt = piece.lineFeedCnt;
    final int newLineFeedCnt =
        _getLineFeedCnt(piece.bufferIndex, piece.start, start);
    final int newLength = _offsetInBuffer(piece.bufferIndex, start) -
        _offsetInBuffer(piece.bufferIndex, originalStartPos);

    node.piece = Piece(
      piece.bufferIndex,
      piece.start,
      start,
      newLineFeedCnt,
      newLength,
    );

    updateTreeMetadata(
        this, node, newLength - oldLength, newLineFeedCnt - oldLFCnt);

    // new right piece: end .. originalEndPos
    final Piece newPiece = Piece(
      piece.bufferIndex,
      end,
      originalEndPos,
      _getLineFeedCnt(piece.bufferIndex, end, originalEndPos),
      _offsetInBuffer(piece.bufferIndex, originalEndPos) -
          _offsetInBuffer(piece.bufferIndex, end),
    );

    final TreeNode newNode = _rbInsertRight(node, newPiece);
    _validateCRLFWithPrevNode(newNode);
  }

  /// 1:1: `private createNewPieces(text)`.
  List<Piece> _createNewPieces(String text) {
    if (text.length > averageBufferSize) {
      // Large content: substring/charCode get slow, so split into ~64KB chunks
      // the same way CRLF normalization does.
      final List<Piece> newPieces = <Piece>[];
      String remaining = text;
      while (remaining.length > averageBufferSize) {
        final int lastChar = remaining.codeUnitAt(averageBufferSize - 1);
        final String splitText;
        if (lastChar == CharCode.carriageReturn ||
            (lastChar >= 0xD800 && lastChar <= 0xDBFF)) {
          // keep a \r or a high surrogate back
          splitText = remaining.substring(0, averageBufferSize - 1);
          remaining = remaining.substring(averageBufferSize - 1);
        } else {
          splitText = remaining.substring(0, averageBufferSize);
          remaining = remaining.substring(averageBufferSize);
        }

        final List<int> lineStarts = createLineStartsFast(splitText);
        newPieces.add(Piece(
          _buffers.length,
          const BufferCursor(0, 0),
          BufferCursor(lineStarts.length - 1,
              splitText.length - lineStarts[lineStarts.length - 1]),
          lineStarts.length - 1,
          splitText.length,
        ));
        _buffers.add(StringBufferHolder(splitText, lineStarts));
      }

      final List<int> lineStarts = createLineStartsFast(remaining);
      newPieces.add(Piece(
        _buffers.length,
        const BufferCursor(0, 0),
        BufferCursor(lineStarts.length - 1,
            remaining.length - lineStarts[lineStarts.length - 1]),
        lineStarts.length - 1,
        remaining.length,
      ));
      _buffers.add(StringBufferHolder(remaining, lineStarts));

      return newPieces;
    }

    int startOffset = _buffers[0].buffer.length;
    final List<int> lineStarts = createLineStartsFast(text, false);

    BufferCursor start = _lastChangeBufferPos;
    final List<int> changeBufferLineStarts = _buffers[0].lineStarts;
    if (changeBufferLineStarts[changeBufferLineStarts.length - 1] ==
            startOffset &&
        startOffset != 0 &&
        _startWithLFString(text) &&
        _endWithCRString(_buffers[0].buffer)) {
      _lastChangeBufferPos =
          BufferCursor(_lastChangeBufferPos.line, _lastChangeBufferPos.column + 1);
      start = _lastChangeBufferPos;

      for (int i = 0; i < lineStarts.length; i++) {
        lineStarts[i] += startOffset + 1;
      }

      _buffers[0] = StringBufferHolder(
        '${_buffers[0].buffer}_$text',
        <int>[..._buffers[0].lineStarts, ...lineStarts.sublist(1)],
      );
      startOffset += 1;
    } else {
      if (startOffset != 0) {
        for (int i = 0; i < lineStarts.length; i++) {
          lineStarts[i] += startOffset;
        }
      }
      _buffers[0] = StringBufferHolder(
        _buffers[0].buffer + text,
        <int>[..._buffers[0].lineStarts, ...lineStarts.sublist(1)],
      );
    }

    final int endOffset = _buffers[0].buffer.length;
    final int endIndex = _buffers[0].lineStarts.length - 1;
    final int endColumn = endOffset - _buffers[0].lineStarts[endIndex];
    final BufferCursor endPos = BufferCursor(endIndex, endColumn);
    final Piece newPiece = Piece(
      0,
      start,
      endPos,
      _getLineFeedCnt(0, start, endPos),
      endOffset - startOffset,
    );
    _lastChangeBufferPos = endPos;
    return <Piece>[newPiece];
  }

  /// 1:1: `private appendToNode(node, value)`.
  void _appendToNode(TreeNode node, String value) {
    String text = value;
    if (_adjustCarriageReturnFromNext(text, node)) {
      text += '\n';
    }

    final bool hitCRLF =
        _shouldCheckCRLF() && _startWithLFString(text) && _endWithCRNode(node);
    final int startOffset = _buffers[0].buffer.length;
    _buffers[0] = StringBufferHolder(_buffers[0].buffer + text, _buffers[0].lineStarts);

    final List<int> lineStarts = createLineStartsFast(text, false);
    for (int i = 0; i < lineStarts.length; i++) {
      lineStarts[i] += startOffset;
    }
    if (hitCRLF) {
      final int prevStartOffset =
          _buffers[0].lineStarts[_buffers[0].lineStarts.length - 2];
      final List<int> newStarts = List<int>.of(_buffers[0].lineStarts)..removeLast();
      _buffers[0] = StringBufferHolder(_buffers[0].buffer, newStarts);
      // `_lastChangeBufferPos` is already wrong
      _lastChangeBufferPos = BufferCursor(
          _lastChangeBufferPos.line - 1, startOffset - prevStartOffset);
    }

    _buffers[0] = StringBufferHolder(
      _buffers[0].buffer,
      <int>[..._buffers[0].lineStarts, ...lineStarts.sublist(1)],
    );

    final int endIndex = _buffers[0].lineStarts.length - 1;
    final int endColumn =
        _buffers[0].buffer.length - _buffers[0].lineStarts[endIndex];
    final BufferCursor newEnd = BufferCursor(endIndex, endColumn);
    final int newLength = node.piece.length + text.length;
    final int oldLineFeedCnt = node.piece.lineFeedCnt;
    final int newLineFeedCnt = _getLineFeedCnt(0, node.piece.start, newEnd);
    final int lfDelta = newLineFeedCnt - oldLineFeedCnt;

    node.piece = Piece(node.piece.bufferIndex, node.piece.start, newEnd,
        newLineFeedCnt, newLength);

    _lastChangeBufferPos = newEnd;
    updateTreeMetadata(this, node, text.length, lfDelta);
  }

  /// 1:1: `private nodeAt(offset)`.
  NodePosition nodeAt(int offset) {
    final NodePosition? cached = _searchCache.get(offset);
    if (cached != null) return cached;

    TreeNode x = root;
    int nodeStartOffset = 0;

    while (!identical(x, sentinel)) {
      if (x.size_left != 0 && x.size_left > offset) {
        x = x.left;
      } else if (x.size_left + x.piece.length >= offset) {
        nodeStartOffset += x.size_left;
        final NodePosition ret =
            NodePosition(x, offset - x.size_left, nodeStartOffset);
        _searchCache.set(_CacheEntry(x, nodeStartOffset));
        return ret;
      } else {
        offset -= x.size_left + x.piece.length;
        nodeStartOffset += x.size_left + x.piece.length;
        x = x.right;
      }
    }

    // Out-of-range offsets clamp to the end of the document.
    return NodePosition(root, 0, 0);
  }

  /// 1:1: `private nodeAt2(lineNumber, column)`.
  NodePosition nodeAt2(int lineNumber, int column) {
    TreeNode x = root;
    int nodeStartOffset = 0;

    while (!identical(x, sentinel)) {
      if (!identical(x.left, sentinel) && x.lf_left >= lineNumber - 1) {
        x = x.left;
      } else if (x.lf_left + x.piece.lineFeedCnt > lineNumber - 1) {
        final int prevAccumulatedValue =
            _getAccumulatedValue(x, lineNumber - x.lf_left - 2);
        final int accumulatedValue =
            _getAccumulatedValue(x, lineNumber - x.lf_left - 1);
        nodeStartOffset += x.size_left;

        return NodePosition(
          x,
          _min(prevAccumulatedValue + column - 1, accumulatedValue),
          nodeStartOffset,
        );
      } else if (x.lf_left + x.piece.lineFeedCnt == lineNumber - 1) {
        final int prevAccumulatedValue =
            _getAccumulatedValue(x, lineNumber - x.lf_left - 2);
        if (prevAccumulatedValue + column - 1 <= x.piece.length) {
          return NodePosition(
            x,
            prevAccumulatedValue + column - 1,
            nodeStartOffset,
          );
        } else {
          column -= x.piece.length - prevAccumulatedValue;
          break;
        }
      } else {
        lineNumber -= x.lf_left + x.piece.lineFeedCnt;
        nodeStartOffset += x.size_left + x.piece.length;
        x = x.right;
      }
    }

    // search in order, to find the node that contains `position.column`
    x = x.next();
    while (!identical(x, sentinel)) {
      if (x.piece.lineFeedCnt > 0) {
        final int accumulatedValue = _getAccumulatedValue(x, 0);
        final int startOffset = _offsetOfNode(x);
        return NodePosition(
          x,
          _min(column - 1, accumulatedValue),
          startOffset,
        );
      } else {
        if (x.piece.length >= column - 1) {
          final int startOffset = _offsetOfNode(x);
          return NodePosition(x, column - 1, startOffset);
        } else {
          column -= x.piece.length;
        }
      }

      x = x.next();
    }

    // Out-of-range input clamps to the document end (TS returns null!).
    return NodePosition(root, 0, 0);
  }

  /// 1:1: `private offsetOfNode(node)`.
  int _offsetOfNode(TreeNode node) {
    int pos = node.size_left;
    TreeNode x = node;
    while (!identical(x, root)) {
      if (identical(x.parent.right, x)) {
        pos += x.parent.size_left + x.parent.piece.length;
      }
      x = x.parent;
    }
    return pos;
  }

  /// 1:1: `private nodeCharCodeAt(node, offset)`.
  int _nodeCharCodeAt(TreeNode node, int offset) {
    if (node.piece.lineFeedCnt < 1) return -1;
    if (offset < 0) return -1;
    final StringBufferHolder buffer = _buffers[node.piece.bufferIndex];
    final int newOffset =
        _offsetInBuffer(node.piece.bufferIndex, node.piece.start) + offset;
    if (newOffset >= buffer.buffer.length) return -1;
    return buffer.buffer.codeUnitAt(newOffset);
  }

  /// 1:1: `getLineRawContent(lineNumber, endOffset = 0)`.
  String getLineRawContent(int lineNumber, [int endOffset = 0]) {
    TreeNode x = root;
    String ret = '';

    final ({TreeNode node, int nodeStartLineNumber})? cache =
        _searchCache.get2(lineNumber);
    if (cache != null) {
      x = cache.node;
      final int prevAccumulatedValue = _getAccumulatedValue(
          x, lineNumber - cache.nodeStartLineNumber - 1);
      final String buffer = _buffers[x.piece.bufferIndex].buffer;
      final int startOffset =
          _offsetInBuffer(x.piece.bufferIndex, x.piece.start);
      if (cache.nodeStartLineNumber + x.piece.lineFeedCnt == lineNumber) {
        ret = buffer.substring(
            startOffset + prevAccumulatedValue, startOffset + x.piece.length);
      } else {
        final int accumulatedValue =
            _getAccumulatedValue(x, lineNumber - cache.nodeStartLineNumber);
        return buffer.substring(startOffset + prevAccumulatedValue,
            startOffset + accumulatedValue - endOffset);
      }
    } else {
      int nodeStartOffset = 0;
      final int originalLineNumber = lineNumber;
      while (!identical(x, sentinel)) {
        if (!identical(x.left, sentinel) && x.lf_left >= lineNumber - 1) {
          x = x.left;
        } else if (x.lf_left + x.piece.lineFeedCnt > lineNumber - 1) {
          final int prevAccumulatedValue =
              _getAccumulatedValue(x, lineNumber - x.lf_left - 2);
          final int accumulatedValue =
              _getAccumulatedValue(x, lineNumber - x.lf_left - 1);
          final String buffer = _buffers[x.piece.bufferIndex].buffer;
          final int startOffset =
              _offsetInBuffer(x.piece.bufferIndex, x.piece.start);
          nodeStartOffset += x.size_left;
          _searchCache.set(_CacheEntry(x, nodeStartOffset,
              originalLineNumber - (lineNumber - 1 - x.lf_left)));

          return buffer.substring(startOffset + prevAccumulatedValue,
              startOffset + accumulatedValue - endOffset);
        } else if (x.lf_left + x.piece.lineFeedCnt == lineNumber - 1) {
          final int prevAccumulatedValue =
              _getAccumulatedValue(x, lineNumber - x.lf_left - 2);
          final String buffer = _buffers[x.piece.bufferIndex].buffer;
          final int startOffset =
              _offsetInBuffer(x.piece.bufferIndex, x.piece.start);

          ret = buffer.substring(
              startOffset + prevAccumulatedValue, startOffset + x.piece.length);
          break;
        } else {
          lineNumber -= x.lf_left + x.piece.lineFeedCnt;
          nodeStartOffset += x.size_left + x.piece.length;
          x = x.right;
        }
      }
    }

    // search in order, to find the node that contains the end column
    x = x.next();
    while (!identical(x, sentinel)) {
      final String buffer = _buffers[x.piece.bufferIndex].buffer;

      if (x.piece.lineFeedCnt > 0) {
        final int accumulatedValue = _getAccumulatedValue(x, 0);
        final int startOffset =
            _offsetInBuffer(x.piece.bufferIndex, x.piece.start);

        ret += buffer.substring(
            startOffset, startOffset + accumulatedValue - endOffset);
        return ret;
      } else {
        final int startOffset =
            _offsetInBuffer(x.piece.bufferIndex, x.piece.start);
        ret += buffer.substring(startOffset, startOffset + x.piece.length);
      }

      x = x.next();
    }

    return ret;
  }

  // ---------------------------------------------------------------------------
  // CRLF helpers (1:1 with the TS `#region CRLF`)
  // ---------------------------------------------------------------------------

  bool _shouldCheckCRLF() => !(_EOLNormalized && _EOL == '\n');

  bool _startWithLFString(String val) =>
      val.isNotEmpty && val.codeUnitAt(0) == 10;

  bool _endWithCRString(String val) =>
      val.isNotEmpty && val.codeUnitAt(val.length - 1) == 13;

  bool _startWithLFNode(TreeNode val) {
    if (identical(val, sentinel) || val.piece.lineFeedCnt == 0) return false;

    final Piece piece = val.piece;
    final List<int> lineStarts = _buffers[piece.bufferIndex].lineStarts;
    final int line = piece.start.line;
    final int startOffset = lineStarts[line] + piece.start.column;
    if (line == lineStarts.length - 1) {
      // last line, so there is no line feed at the end of this line
      return false;
    }
    final int nextLineOffset = lineStarts[line + 1];
    if (nextLineOffset > startOffset + 1) return false;
    return _buffers[piece.bufferIndex].buffer.codeUnitAt(startOffset) == 10;
  }

  bool _endWithCRNode(TreeNode val) {
    if (identical(val, sentinel) || val.piece.lineFeedCnt == 0) return false;
    return _nodeCharCodeAt(val, val.piece.length - 1) == 13;
  }

  void _validateCRLFWithPrevNode(TreeNode nextNode) {
    if (_shouldCheckCRLF() && _startWithLFNode(nextNode)) {
      final TreeNode node = nextNode.prev();
      if (_endWithCRNode(node)) {
        _fixCRLF(node, nextNode);
      }
    }
  }

  void _validateCRLFWithNextNode(TreeNode node) {
    if (_shouldCheckCRLF() && _endWithCRNode(node)) {
      final TreeNode nextNode = node.next();
      if (_startWithLFNode(nextNode)) {
        _fixCRLF(node, nextNode);
      }
    }
  }

  /// 1:1: `private fixCRLF(prev, next)`.
  void _fixCRLF(TreeNode prev, TreeNode next) {
    final List<TreeNode> nodesToDel = <TreeNode>[];

    // update prev
    final List<int> lineStarts = _buffers[prev.piece.bufferIndex].lineStarts;
    final BufferCursor newEnd;
    if (prev.piece.end.column == 0) {
      // last line ends with \r, not \r\n
      newEnd = BufferCursor(prev.piece.end.line - 1,
          lineStarts[prev.piece.end.line] - lineStarts[prev.piece.end.line - 1] - 1);
    } else {
      newEnd = BufferCursor(prev.piece.end.line, prev.piece.end.column - 1);
    }

    prev.piece = Piece(
      prev.piece.bufferIndex,
      prev.piece.start,
      newEnd,
      prev.piece.lineFeedCnt - 1,
      prev.piece.length - 1,
    );

    updateTreeMetadata(this, prev, -1, -1);
    if (prev.piece.length == 0) nodesToDel.add(prev);

    // update next
    final BufferCursor newStart = BufferCursor(next.piece.start.line + 1, 0);
    final int newLength = next.piece.length - 1;
    final int newLineFeedCnt = _getLineFeedCnt(
        next.piece.bufferIndex, newStart, next.piece.end);
    next.piece = Piece(
      next.piece.bufferIndex,
      newStart,
      next.piece.end,
      newLineFeedCnt,
      newLength,
    );

    updateTreeMetadata(this, next, -1, -1);
    if (next.piece.length == 0) nodesToDel.add(next);

    // create a new piece containing \r\n
    final List<Piece> pieces = _createNewPieces('\r\n');
    _rbInsertRight(prev, pieces[0]);

    for (final TreeNode n in nodesToDel) {
      rbDelete(this, n);
    }
  }

  /// 1:1: `private adjustCarriageReturnFromNext(value, node)`.
  bool _adjustCarriageReturnFromNext(String value, TreeNode node) {
    if (_shouldCheckCRLF() && _endWithCRString(value)) {
      final TreeNode nextNode = node.next();
      if (_startWithLFNode(nextNode)) {
        if (nextNode.piece.length == 1) {
          rbDelete(this, nextNode);
        } else {
          final Piece piece = nextNode.piece;
          final BufferCursor newStart = BufferCursor(piece.start.line + 1, 0);
          final Piece newPiece = Piece(
            piece.bufferIndex,
            newStart,
            piece.end,
            _getLineFeedCnt(piece.bufferIndex, newStart, piece.end),
            piece.length - 1,
          );
          nextNode.piece = newPiece;
          updateTreeMetadata(this, nextNode, -1, -1);
        }
        return true;
      }
    }
    return false;
  }
}
