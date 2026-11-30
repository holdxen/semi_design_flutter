// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/pieceTreeTextBuffer/pieceTreeBase.ts
// (1882 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `Uint16Array`/`Uint32Array` -> `Uint16List`/`Uint32List` (both
// are `List<int>`). JS auto-growing array writes (`r[rLength++] = v`) become
// `r.add(v)`. `str.charCodeAt` -> `codeUnitAt`. Regex literals become
// `RegExp`. `searcher._wordSeparators` is read through the public
// `Searcher.wordSeparators` getter. `nodeAt`/`nodeAt2` return null on miss
// (TS `null!`) — callers assert. `node.parent === null` (detached) tests use
// the exported [DETACHED] marker node. `positionInBuffer` overloads merge
// into an optional `ret` parameter. `Math.floor` -> `.floor()`, the `| 0`
// truncation in the binary search is `~/` (low <= high keeps it non-negative).
// The change buffer's lineStarts stays a plain growable `List<int>` (TS casts
// to `number[]` for pop/concat), other buffers may carry typed lists.
// ---------------------------------------------------------------------------

import 'dart:math' as math;
import 'dart:typed_data' show Uint16List, Uint32List;
import 'dart:convert' show Match;

import '../../../../base/common/char_code.dart' show CharCode;
import '../../core/position.dart' show Position;
import '../../core/range.dart' show Range;
import '../../model.dart' show FindMatch, SearchData;
import '../../core/word_character_classifier.dart' show WordCharacterClassifier;
import '../text_model_search.dart' show Searcher, createFindMatch, isValidMatch;
import '../pieceTreeTextBuffer/rb_tree_base.dart'
    show
        DETACHED,
        NodeColor,
        SENTINEL,
        TreeNode,
        fixInsert,
        leftest,
        rbDelete,
        righttest,
        updateTreeMetadata;

const int AverageBufferSize = 65535;

List<int> createUintArray(List<int> arr) {
  List<int> r;
  if (arr[arr.length - 1] < 65536) {
    r = Uint16List(arr.length);
  } else {
    r = Uint32List(arr.length);
  }
  for (int i = 0; i < arr.length; i++) {
    r[i] = arr[i];
  }
  return r;
}

/// 1:1: `class LineStarts`.
class LineStarts {
  LineStarts(
      this.lineStarts, this.cr, this.lf, this.crlf, this.isBasicASCII);
  final List<int> lineStarts;
  final int cr;
  final int lf;
  final int crlf;
  final bool isBasicASCII;
}

List<int> createLineStartsFast(String str, [bool readonly = true]) {
  final List<int> r = <int>[0];
  int rLength = 1;

  for (int i = 0, len = str.length; i < len; i++) {
    final int chr = str.codeUnitAt(i);

    if (chr == CharCode.CarriageReturn) {
      if (i + 1 < len && str.codeUnitAt(i + 1) == CharCode.LineFeed) {
        // \r\n... case
        r.add(i + 2);
        rLength++;
        i++; // skip \n
      } else {
        // \r... case
        r.add(i + 1);
        rLength++;
      }
    } else if (chr == CharCode.LineFeed) {
      r.add(i + 1);
      rLength++;
    }
  }
  if (readonly) {
    return createUintArray(r);
  } else {
    return r;
  }
}

LineStarts createLineStarts(List<int> r, String str) {
  r.clear();
  r.add(0);
  int rLength = 1;
  int cr = 0, lf = 0, crlf = 0;
  bool isBasicASCII = true;
  for (int i = 0, len = str.length; i < len; i++) {
    final int chr = str.codeUnitAt(i);

    if (chr == CharCode.CarriageReturn) {
      if (i + 1 < len && str.codeUnitAt(i + 1) == CharCode.LineFeed) {
        // \r\n... case
        crlf++;
        r.add(i + 2);
        rLength++;
        i++; // skip \n
      } else {
        cr++;
        // \r... case
        r.add(i + 1);
        rLength++;
      }
    } else if (chr == CharCode.LineFeed) {
      lf++;
      r.add(i + 1);
      rLength++;
    } else {
      if (isBasicASCII) {
        if (chr != CharCode.Tab && (chr < 32 || chr > 126)) {
          isBasicASCII = false;
        }
      }
    }
  }
  final LineStarts result =
      LineStarts(createUintArray(r), cr, lf, crlf, isBasicASCII);
  r.clear();

  return result;
}

/// 1:1: `interface NodePosition`.
class NodePosition {
  /// Piece Index
  final TreeNode node;

  /// remainder in current piece.
  final int remainder;

  /// node start offset in document.
  final int nodeStartOffset;
  NodePosition(this.node, this.remainder, this.nodeStartOffset);
}

/// 1:1: `interface BufferCursor`.
class BufferCursor {
  /// Line number in current buffer
  int line;

  /// Column number in current buffer
  int column;
  BufferCursor(this.line, this.column);
}

/// 1:1: `export class Piece`.
class Piece {
  final int bufferIndex;
  final BufferCursor start;
  final BufferCursor end;
  final int length;
  final int lineFeedCnt;

  Piece(this.bufferIndex, this.start, this.end, this.lineFeedCnt, this.length);
}

/// 1:1: `export class StringBuffer` (shadows dart:core's intentionally).
class StringBuffer {
  String buffer;
  List<int> lineStarts;

  StringBuffer(this.buffer, this.lineStarts);
}

/// 1:1: `interface ITextSnapshot` (from ../../model.ts; carried locally until
/// model.dart grows the interface).
abstract class ITextSnapshot {
  String? read();
}

/// Readonly snapshot for piece tree.
/// In a real multiple thread environment, to make snapshot reading always work
/// correctly, we need to
/// 1. Make TreeNode.piece immutable, then reading and writing can run in
///    parallel.
/// 2. TreeNode/Buffers normalization should not happen during snapshot reading.
class PieceTreeSnapshot implements ITextSnapshot {
  final List<Piece> _pieces = <Piece>[];
  int _index = 0;
  final PieceTreeBase _tree;
  final String _BOM;

  PieceTreeSnapshot(PieceTreeBase tree, this._BOM) : _tree = tree {
    if (!identical(tree.root, SENTINEL)) {
      tree.iterate(tree.root, (TreeNode node) {
        if (!identical(node, SENTINEL)) {
          _pieces.add(node.piece!);
        }
        return true;
      });
    }
  }

  @override
  String? read() {
    if (_pieces.isEmpty) {
      if (_index == 0) {
        _index++;
        return _BOM;
      } else {
        return null;
      }
    }

    if (_index > _pieces.length - 1) {
      return null;
    }

    if (_index == 0) {
      return _BOM + _tree.getPieceContent(_pieces[_index++]);
    }
    return _tree.getPieceContent(_pieces[_index++]);
  }
}

/// 1:1: `interface CacheEntry`.
class CacheEntry {
  final TreeNode node;
  final int nodeStartOffset;
  final int? nodeStartLineNumber;
  CacheEntry(this.node, this.nodeStartOffset, [this.nodeStartLineNumber]);
}

class PieceTreeSearchCache {
  final int _limit;
  List<CacheEntry> _cache = <CacheEntry>[];

  PieceTreeSearchCache(this._limit);

  CacheEntry? get(int offset) {
    for (int i = _cache.length - 1; i >= 0; i--) {
      final CacheEntry nodePos = _cache[i];
      if (nodePos.nodeStartOffset <= offset &&
          nodePos.nodeStartOffset + nodePos.node.piece!.length >= offset) {
        return nodePos;
      }
    }
    return null;
  }

  CacheEntry? get2(int lineNumber) {
    for (int i = _cache.length - 1; i >= 0; i--) {
      final CacheEntry nodePos = _cache[i];
      if (nodePos.nodeStartLineNumber != null &&
          nodePos.nodeStartLineNumber! < lineNumber &&
          nodePos.nodeStartLineNumber! + nodePos.node.piece!.lineFeedCnt >=
              lineNumber) {
        return nodePos;
      }
    }
    return null;
  }

  void set(CacheEntry nodePosition) {
    if (_cache.length >= _limit) {
      _cache.removeAt(0);
    }
    _cache.add(nodePosition);
  }

  void validate(int offset) {
    bool hasInvalidVal = false;
    // 1:1: TS nulls entries in place; Dart List<CacheEntry> cannot hold null,
    // so the nulling happens on a copy before rebuilding.
    final List<CacheEntry?> tmp = <CacheEntry?>[..._cache];
    for (int i = 0; i < tmp.length; i++) {
      final CacheEntry nodePos = tmp[i]!;
      if (identical(nodePos.node.parent, DETACHED) ||
          nodePos.nodeStartOffset >= offset) {
        tmp[i] = null;
        hasInvalidVal = true;
        continue;
      }
    }

    if (hasInvalidVal) {
      final List<CacheEntry> newArr = <CacheEntry>[];
      for (final CacheEntry? entry in tmp) {
        if (entry != null) {
          newArr.add(entry);
        }
      }

      _cache = newArr;
    }
  }
}

class PieceTreeBase {
  // 1:1: TS declares `root!: TreeNode`; assigned in `create()`.
  late TreeNode root;
  List<StringBuffer> _buffers = <StringBuffer>[]; // 0 is change buffer, others are readonly original buffer.
  int _lineCnt = 0;
  int _length = 0;
  String _EOL = '\n';
  int _EOLLength = 0;
  bool _EOLNormalized = false;
  late BufferCursor _lastChangeBufferPos;
  late PieceTreeSearchCache _searchCache;
  int _lastVisitedLineNumber = 0;
  String _lastVisitedLineValue = '';

  PieceTreeBase(
      List<StringBuffer> chunks, String eol, bool eolNormalized) {
    create(chunks, eol, eolNormalized);
  }

  void create(List<StringBuffer> chunks, String eol, bool eolNormalized) {
    _buffers = <StringBuffer>[
      StringBuffer('', <int>[0]),
    ];
    _lastChangeBufferPos = BufferCursor(0, 0);
    root = SENTINEL;
    _lineCnt = 1;
    _length = 0;
    _EOL = eol;
    _EOLLength = eol.length;
    _EOLNormalized = eolNormalized;

    TreeNode? lastNode;
    for (int i = 0, len = chunks.length; i < len; i++) {
      if (chunks[i].buffer.isNotEmpty) {
        // 1:1: TS checks `!chunks[i].lineStarts` (undefined); buffers always
        // carry at least [0], so emptiness is the equivalent test.
        if (chunks[i].lineStarts.isEmpty) {
          chunks[i].lineStarts = createLineStartsFast(chunks[i].buffer);
        }

        final Piece piece = Piece(
            i + 1,
            BufferCursor(0, 0),
            BufferCursor(
                chunks[i].lineStarts.length - 1,
                chunks[i].buffer.length -
                    chunks[i]
                        .lineStarts[chunks[i].lineStarts.length - 1]),
            chunks[i].lineStarts.length - 1,
            chunks[i].buffer.length);
        _buffers.add(chunks[i]);
        lastNode = rbInsertRight(lastNode, piece);
      }
    }

    _searchCache = PieceTreeSearchCache(1);
    _lastVisitedLineNumber = 0;
    _lastVisitedLineValue = '';
    computeBufferMetadata();
  }

  void normalizeEOL(String eol) {
    final int averageBufferSize = AverageBufferSize;
    final int min = averageBufferSize - (averageBufferSize ~/ 3);
    final int max = min * 2;

    String tempChunk = '';
    int tempChunkLen = 0;
    final List<StringBuffer> chunks = <StringBuffer>[];

    iterate(root, (TreeNode node) {
      final String str = getNodeContent(node);
      final int len = str.length;
      if (tempChunkLen <= min || tempChunkLen + len < max) {
        tempChunk += str;
        tempChunkLen += len;
        return true;
      }

      // flush anyways
      final String text =
          tempChunk.replaceAll(RegExp(r'\r\n|\r|\n'), eol);
      chunks.add(StringBuffer(text, createLineStartsFast(text)));
      tempChunk = str;
      tempChunkLen = len;
      return true;
    });

    if (tempChunkLen > 0) {
      final String text = tempChunk.replaceAll(RegExp(r'\r\n|\r|\n'), eol);
      chunks.add(StringBuffer(text, createLineStartsFast(text)));
    }

    create(chunks, eol, true);
  }

  // #region Buffer API
  String getEOL() {
    return _EOL;
  }

  void setEOL(String newEOL) {
    _EOL = newEOL;
    _EOLLength = _EOL.length;
    normalizeEOL(newEOL);
  }

  ITextSnapshot createSnapshot(String BOM) {
    return PieceTreeSnapshot(this, BOM);
  }

  bool equal(PieceTreeBase other) {
    if (getLength() != other.getLength()) {
      return false;
    }
    if (getLineCount() != other.getLineCount()) {
      return false;
    }

    int offset = 0;
    final bool ret = iterate(root, (TreeNode node) {
      if (identical(node, SENTINEL)) {
        return true;
      }
      final String str = getNodeContent(node);
      final int len = str.length;
      final NodePosition startPosition = other.nodeAt(offset)!;
      final NodePosition endPosition = other.nodeAt(offset + len)!;
      final String val = other.getValueInRange2(startPosition, endPosition);

      offset += len;
      return str == val;
    });

    return ret;
  }

  int getOffsetAt(int lineNumber, int column) {
    int leftLen = 0; // inorder

    TreeNode x = root;

    while (!identical(x, SENTINEL)) {
      if (!identical(x.left, SENTINEL) && x.lf_left + 1 >= lineNumber) {
        x = x.left;
      } else if (x.lf_left + x.piece!.lineFeedCnt + 1 >= lineNumber) {
        leftLen += x.size_left;
        // lineNumber >= 2
        final int accumualtedValInCurrentIndex =
            getAccumulatedValue(x, lineNumber - x.lf_left - 2);
        leftLen += accumualtedValInCurrentIndex + column - 1;
        return leftLen;
      } else {
        lineNumber -= x.lf_left + x.piece!.lineFeedCnt;
        leftLen += x.size_left + x.piece!.length;
        x = x.right;
      }
    }

    return leftLen;
  }

  Position getPositionAt(int offset) {
    offset = offset.floor();
    offset = math.max(0, offset);

    TreeNode x = root;
    int lfCnt = 0;
    final int originalOffset = offset;

    while (!identical(x, SENTINEL)) {
      if (x.size_left != 0 && x.size_left >= offset) {
        x = x.left;
      } else if (x.size_left + x.piece!.length >= offset) {
        final GetIndexOfResult out = getIndexOf(x, offset - x.size_left);

        lfCnt += x.lf_left + out.index;

        if (out.index == 0) {
          final int lineStartOffset = getOffsetAt(lfCnt + 1, 1);
          final int column = originalOffset - lineStartOffset;
          return Position(lfCnt + 1, column + 1);
        }

        return Position(lfCnt + 1, out.remainder + 1);
      } else {
        offset -= x.size_left + x.piece!.length;
        lfCnt += x.lf_left + x.piece!.lineFeedCnt;

        if (identical(x.right, SENTINEL)) {
          // last node
          final int lineStartOffset = getOffsetAt(lfCnt + 1, 1);
          final int column = originalOffset - offset - lineStartOffset;
          return Position(lfCnt + 1, column + 1);
        } else {
          x = x.right;
        }
      }
    }

    return Position(1, 1);
  }

  String getValueInRange(Range range, [String? eol]) {
    if (range.startLineNumber == range.endLineNumber &&
        range.startColumn == range.endColumn) {
      return '';
    }

    final NodePosition startPosition =
        nodeAt2(range.startLineNumber, range.startColumn)!;
    final NodePosition endPosition =
        nodeAt2(range.endLineNumber, range.endColumn)!;

    final String value = getValueInRange2(startPosition, endPosition);
    if (eol != null) {
      if (eol != _EOL || !_EOLNormalized) {
        return value.replaceAll(RegExp(r'\r\n|\r|\n'), eol);
      }

      if (eol == getEOL() && _EOLNormalized) {
        if (eol == '\r\n') {}
        return value;
      }
      return value.replaceAll(RegExp(r'\r\n|\r|\n'), eol);
    }
    return value;
  }

  String getValueInRange2(NodePosition startPosition, NodePosition endPosition) {
    if (identical(startPosition.node, endPosition.node)) {
      final TreeNode node = startPosition.node;
      final String buffer = _buffers[node.piece!.bufferIndex].buffer;
      final int startOffset =
          offsetInBuffer(node.piece!.bufferIndex, node.piece!.start);
      return buffer.substring(
          startOffset + startPosition.remainder, startOffset + endPosition.remainder);
    }

    TreeNode x = startPosition.node;
    final String buffer = _buffers[x.piece!.bufferIndex].buffer;
    final int startOffset =
        offsetInBuffer(x.piece!.bufferIndex, x.piece!.start);
    String ret = buffer.substring(
        startOffset + startPosition.remainder, startOffset + x.piece!.length);

    x = x.next;
    while (!identical(x, SENTINEL)) {
      final String buffer2 = _buffers[x.piece!.bufferIndex].buffer;
      final int startOffset2 =
          offsetInBuffer(x.piece!.bufferIndex, x.piece!.start);

      if (identical(x, endPosition.node)) {
        ret += buffer2.substring(startOffset2, startOffset2 + endPosition.remainder);
        break;
      } else {
        ret += buffer2.substring(startOffset2, startOffset2 + x.piece!.length);
      }

      x = x.next;
    }

    return ret;
  }

  List<String> getLinesContent() {
    final List<String> lines = <String>[];
    int linesLength = 0;
    String currentLine = '';
    bool danglingCR = false;

    iterate(root, (TreeNode node) {
      if (identical(node, SENTINEL)) {
        return true;
      }

      final Piece piece = node.piece!;
      int pieceLength = piece.length;
      if (pieceLength == 0) {
        return true;
      }

      final String buffer = _buffers[piece.bufferIndex].buffer;
      final List<int> lineStarts = _buffers[piece.bufferIndex].lineStarts;

      final int pieceStartLine = piece.start.line;
      final int pieceEndLine = piece.end.line;
      int pieceStartOffset = lineStarts[pieceStartLine] + piece.start.column;

      if (danglingCR) {
        if (buffer.codeUnitAt(pieceStartOffset) == CharCode.LineFeed) {
          // pretend the \n was in the previous piece..
          pieceStartOffset++;
          pieceLength--;
        }
        lines.add(currentLine);
        linesLength++;
        currentLine = '';
        danglingCR = false;
        if (pieceLength == 0) {
          return true;
        }
      }

      if (pieceStartLine == pieceEndLine) {
        // this piece has no new lines
        if (!_EOLNormalized &&
            buffer.codeUnitAt(pieceStartOffset + pieceLength - 1) ==
                CharCode.CarriageReturn) {
          danglingCR = true;
          currentLine += buffer.substring(pieceStartOffset, pieceStartOffset + pieceLength - 1);
        } else {
          currentLine += buffer.substring(pieceStartOffset, pieceStartOffset + pieceLength);
        }
        return true;
      }

      // add the text before the first line start in this piece
      currentLine += (_EOLNormalized
          ? buffer.substring(pieceStartOffset, math.max(pieceStartOffset, lineStarts[pieceStartLine + 1] - _EOLLength))
          : buffer
              .substring(pieceStartOffset, lineStarts[pieceStartLine + 1])
              .replaceAll(RegExp(r'(\r\n|\r|\n)$'), ''));
      lines.add(currentLine);
      linesLength++;

      for (int line = pieceStartLine + 1; line < pieceEndLine; line++) {
        currentLine = (_EOLNormalized
            ? buffer.substring(lineStarts[line], lineStarts[line + 1] - _EOLLength)
            : buffer.substring(lineStarts[line], lineStarts[line + 1]).replaceAll(RegExp(r'(\r\n|\r|\n)$'), ''));
        lines.add(currentLine);
        linesLength++;
      }

      if (!_EOLNormalized &&
          buffer.codeUnitAt(lineStarts[pieceEndLine] + piece.end.column - 1) ==
              CharCode.CarriageReturn) {
        danglingCR = true;
        if (piece.end.column == 0) {
          // The last line ended with a \r, let's undo the push, it will be pushed by next iteration
          linesLength--;
        } else {
          currentLine =
              buffer.substring(lineStarts[pieceEndLine], lineStarts[pieceEndLine] + piece.end.column - 1);
        }
      } else {
        currentLine =
            buffer.substring(lineStarts[pieceEndLine], lineStarts[pieceEndLine] + piece.end.column);
      }

      return true;
    });

    if (danglingCR) {
      lines.add(currentLine);
      linesLength++;
      currentLine = '';
    }

    lines.add(currentLine);
    linesLength++;
    return lines;
  }

  int getLength() {
    return _length;
  }

  int getLineCount() {
    return _lineCnt;
  }

  String getLineContent(int lineNumber) {
    if (_lastVisitedLineNumber == lineNumber) {
      return _lastVisitedLineValue;
    }

    _lastVisitedLineNumber = lineNumber;

    if (lineNumber == _lineCnt) {
      _lastVisitedLineValue = getLineRawContent(lineNumber);
    } else if (_EOLNormalized) {
      _lastVisitedLineValue = getLineRawContent(lineNumber, _EOLLength);
    } else {
      _lastVisitedLineValue = getLineRawContent(lineNumber)
          .replaceAll(RegExp(r'(\r\n|\r|\n)$'), '');
    }

    return _lastVisitedLineValue;
  }

  int _getCharCode(NodePosition nodePos) {
    if (nodePos.remainder == nodePos.node.piece!.length) {
      // the char we want to fetch is at the head of next node.
      final TreeNode matchingNode = nodePos.node.next;
      // 1:1: TS tests `!matchingNode` (never true for SENTINEL) — kept as a
      // null check with identical semantics.
      if (matchingNode == null) {
        return 0;
      }

      final StringBuffer buffer = _buffers[matchingNode.piece!.bufferIndex];
      final int startOffset = offsetInBuffer(
          matchingNode.piece!.bufferIndex, matchingNode.piece!.start);
      return buffer.buffer.codeUnitAt(startOffset);
    } else {
      final StringBuffer buffer = _buffers[nodePos.node.piece!.bufferIndex];
      final int startOffset =
          offsetInBuffer(nodePos.node.piece!.bufferIndex, nodePos.node.piece!.start);
      final int targetOffset = startOffset + nodePos.remainder;

      return buffer.buffer.codeUnitAt(targetOffset);
    }
  }

  int getLineCharCode(int lineNumber, int index) {
    final NodePosition nodePos = nodeAt2(lineNumber, index + 1)!;
    return _getCharCode(nodePos);
  }

  int getLineLength(int lineNumber) {
    if (lineNumber == getLineCount()) {
      final int startOffset = getOffsetAt(lineNumber, 1);
      return getLength() - startOffset;
    }
    return getOffsetAt(lineNumber + 1, 1) - getOffsetAt(lineNumber, 1) - _EOLLength;
  }

  int getCharCode(int offset) {
    final NodePosition nodePos = nodeAt(offset)!;
    return _getCharCode(nodePos);
  }

  String getNearestChunk(int offset) {
    final NodePosition nodePos = nodeAt(offset)!;
    if (nodePos.remainder == nodePos.node.piece!.length) {
      // the offset is at the head of next node.
      final TreeNode matchingNode = nodePos.node.next;
      if (matchingNode == null || identical(matchingNode, SENTINEL)) {
        return '';
      }

      final StringBuffer buffer = _buffers[matchingNode.piece!.bufferIndex];
      final int startOffset = offsetInBuffer(
          matchingNode.piece!.bufferIndex, matchingNode.piece!.start);
      return buffer.buffer.substring(startOffset, startOffset + matchingNode.piece!.length);
    } else {
      final StringBuffer buffer = _buffers[nodePos.node.piece!.bufferIndex];
      final int startOffset =
          offsetInBuffer(nodePos.node.piece!.bufferIndex, nodePos.node.piece!.start);
      final int targetOffset = startOffset + nodePos.remainder;
      final int targetEnd = startOffset + nodePos.node.piece!.length;
      return buffer.buffer.substring(targetOffset, targetEnd);
    }
  }

  int findMatchesInNode(
      TreeNode node,
      Searcher searcher,
      int startLineNumber,
      int startColumn,
      BufferCursor startCursor,
      BufferCursor endCursor,
      SearchData searchData,
      bool captureMatches,
      int limitResultCount,
      int resultLen,
      List<FindMatch> result) {
    final StringBuffer buffer = _buffers[node.piece!.bufferIndex];
    final int startOffsetInBuffer =
        offsetInBuffer(node.piece!.bufferIndex, node.piece!.start);
    final int start = offsetInBuffer(node.piece!.bufferIndex, startCursor);
    final int end = offsetInBuffer(node.piece!.bufferIndex, endCursor);

    Match? m;
    // Reset regex to search from the beginning
    final BufferCursor ret = BufferCursor(0, 0);
    String searchText;
    int Function(int offset) offsetInBufferFn;

    if (searcher.wordSeparators != null) {
      searchText = buffer.buffer.substring(start, end);
      offsetInBufferFn = (int offset) => offset + start;
      searcher.reset(0);
    } else {
      searchText = buffer.buffer;
      offsetInBufferFn = (int offset) => offset;
      searcher.reset(start);
    }

    do {
      m = searcher.next(searchText);

      if (m != null) {
        if (offsetInBufferFn(m.start) >= end) {
          return resultLen;
        }
        positionInBufferInto(node, offsetInBufferFn(m.start) - startOffsetInBuffer, ret);
        final int lineFeedCnt =
            getLineFeedCnt(node.piece!.bufferIndex, startCursor, ret);
        final int retStartColumn = ret.line == startCursor.line
            ? ret.column - startCursor.column + startColumn
            : ret.column + 1;
        final int retEndColumn = retStartColumn + m.group(0)!.length;
        result.add(createFindMatch(
            Range(startLineNumber + lineFeedCnt, retStartColumn,
                startLineNumber + lineFeedCnt, retEndColumn),
            m,
            captureMatches));
        resultLen++;

        if (offsetInBufferFn(m.start) + m.group(0)!.length >= end) {
          return resultLen;
        }
        if (resultLen >= limitResultCount) {
          return resultLen;
        }
      }
    } while (m != null);

    return resultLen;
  }

  List<FindMatch> findMatchesLineByLine(
      Range searchRange, SearchData searchData, bool captureMatches, int limitResultCount) {
    final List<FindMatch> result = <FindMatch>[];
    int resultLen = 0;
    final Searcher searcher = Searcher(searchData.wordSeparators, searchData.regex);

    NodePosition? startPosition =
        nodeAt2(searchRange.startLineNumber, searchRange.startColumn);
    if (startPosition == null) {
      return <FindMatch>[];
    }
    final NodePosition? endPosition =
        nodeAt2(searchRange.endLineNumber, searchRange.endColumn);
    if (endPosition == null) {
      return <FindMatch>[];
    }
    BufferCursor start =
        positionInBuffer(startPosition.node, startPosition.remainder);
    final BufferCursor end =
        positionInBuffer(endPosition.node, endPosition.remainder);

    if (identical(startPosition.node, endPosition.node)) {
      findMatchesInNode(startPosition.node, searcher, searchRange.startLineNumber,
          searchRange.startColumn, start, end, searchData, captureMatches,
          limitResultCount, resultLen, result);
      return result;
    }

    int startLineNumber = searchRange.startLineNumber;

    TreeNode currentNode = startPosition.node;
    while (!identical(currentNode, endPosition.node)) {
      final int lineBreakCnt = getLineFeedCnt(
          currentNode.piece!.bufferIndex, start, currentNode.piece!.end);

      if (lineBreakCnt >= 1) {
        // last line break position
        final List<int> lineStarts =
            _buffers[currentNode.piece!.bufferIndex].lineStarts;
        final int startOffsetInBuffer =
            offsetInBuffer(currentNode.piece!.bufferIndex, currentNode.piece!.start);
        final int nextLineStartOffset = lineStarts[start.line + lineBreakCnt];
        final int startColumn = startLineNumber == searchRange.startLineNumber
            ? searchRange.startColumn
            : 1;
        resultLen = findMatchesInNode(
            currentNode,
            searcher,
            startLineNumber,
            startColumn,
            start,
            positionInBuffer(
                currentNode, nextLineStartOffset - startOffsetInBuffer),
            searchData,
            captureMatches,
            limitResultCount,
            resultLen,
            result);

        if (resultLen >= limitResultCount) {
          return result;
        }

        startLineNumber += lineBreakCnt;
      }

      int startColumn = startLineNumber == searchRange.startLineNumber
          ? searchRange.startColumn - 1
          : 0;
      // search for the remaining content
      if (startLineNumber == searchRange.endLineNumber) {
        final String text = getLineContent(startLineNumber)
            .substring(startColumn, searchRange.endColumn - 1);
        resultLen = _findMatchesInLine(searchData, searcher, text,
            searchRange.endLineNumber, startColumn, resultLen, result,
            captureMatches, limitResultCount);
        return result;
      }

      resultLen = _findMatchesInLine(
          searchData,
          searcher,
          getLineContent(startLineNumber).substring(startColumn),
          startLineNumber,
          startColumn,
          resultLen,
          result,
          captureMatches,
          limitResultCount);

      if (resultLen >= limitResultCount) {
        return result;
      }

      startLineNumber++;
      startPosition = nodeAt2(startLineNumber, 1)!;
      currentNode = startPosition.node;
      start = positionInBuffer(startPosition.node, startPosition.remainder);
    }

    if (startLineNumber == searchRange.endLineNumber) {
      final int startColumn = startLineNumber == searchRange.startLineNumber
          ? searchRange.startColumn - 1
          : 0;
      final String text = getLineContent(startLineNumber)
          .substring(startColumn, searchRange.endColumn - 1);
      resultLen = _findMatchesInLine(searchData, searcher, text,
          searchRange.endLineNumber, startColumn, resultLen, result,
          captureMatches, limitResultCount);
      return result;
    }

    final int startColumn = startLineNumber == searchRange.startLineNumber
        ? searchRange.startColumn
        : 1;
    resultLen = findMatchesInNode(endPosition.node, searcher, startLineNumber,
        startColumn, start, end, searchData, captureMatches, limitResultCount,
        resultLen, result);
    return result;
  }

  int _findMatchesInLine(
      SearchData searchData,
      Searcher searcher,
      String text,
      int lineNumber,
      int deltaOffset,
      int resultLen,
      List<FindMatch> result,
      bool captureMatches,
      int limitResultCount) {
    final WordCharacterClassifier? wordSeparators = searchData.wordSeparators;
    if (!captureMatches && searchData.simpleSearch != null) {
      final String searchString = searchData.simpleSearch!;
      final int searchStringLen = searchString.length;
      final int textLength = text.length;

      int lastMatchIndex = -searchStringLen;
      while ((lastMatchIndex =
              text.indexOf(searchString, lastMatchIndex + searchStringLen)) !=
          -1) {
        if (wordSeparators == null ||
            isValidMatch(wordSeparators, text, textLength, lastMatchIndex,
                searchStringLen)) {
          result.add(FindMatch(
              Range(lineNumber, lastMatchIndex + 1 + deltaOffset, lineNumber,
                  lastMatchIndex + 1 + searchStringLen + deltaOffset),
              null));
          resultLen++;
          if (resultLen >= limitResultCount) {
            return resultLen;
          }
        }
      }
      return resultLen;
    }

    Match? m;
    // Reset regex to search from the beginning
    searcher.reset(0);
    do {
      m = searcher.next(text);
      if (m != null) {
        result.add(createFindMatch(
            Range(lineNumber, m.start + 1 + deltaOffset, lineNumber,
                m.start + 1 + m.group(0)!.length + deltaOffset),
            m,
            captureMatches));
        resultLen++;
        if (resultLen >= limitResultCount) {
          return resultLen;
        }
      }
    } while (m != null);
    return resultLen;
  }

  // #endregion

  // #region Piece Table
  void insert(int offset, String value, [bool eolNormalized = false]) {
    _EOLNormalized = _EOLNormalized && eolNormalized;
    _lastVisitedLineNumber = 0;
    _lastVisitedLineValue = '';

    if (!identical(root, SENTINEL)) {
      final NodePosition nodePos = nodeAt(offset)!;
      final TreeNode node = nodePos.node;
      final int remainder = nodePos.remainder;
      final int nodeStartOffset = nodePos.nodeStartOffset;
      final Piece piece = node.piece!;
      final int bufferIndex = piece.bufferIndex;
      final BufferCursor insertPosInBuffer = positionInBuffer(node, remainder);
      if (node.piece!.bufferIndex == 0 &&
          piece.end.line == _lastChangeBufferPos.line &&
          piece.end.column == _lastChangeBufferPos.column &&
          (nodeStartOffset + piece.length == offset) &&
          value.length < AverageBufferSize) {
        // changed buffer
        appendToNode(node, value);
        computeBufferMetadata();
        return;
      }

      if (nodeStartOffset == offset) {
        insertContentToNodeLeft(value, node);
        _searchCache.validate(offset);
      } else if (nodeStartOffset + node.piece!.length > offset) {
        // we are inserting into the middle of a node.
        final List<TreeNode> nodesToDel = <TreeNode>[];
        Piece newRightPiece = Piece(
            piece.bufferIndex,
            insertPosInBuffer,
            piece.end,
            getLineFeedCnt(piece.bufferIndex, insertPosInBuffer, piece.end),
            offsetInBuffer(bufferIndex, piece.end) -
                offsetInBuffer(bufferIndex, insertPosInBuffer));

        if (shouldCheckCRLF() && endWithCR(value)) {
          final int headOfRight = nodeCharCodeAt(node, remainder);

          if (headOfRight == 10 /* \n */) {
            final BufferCursor newStart =
                BufferCursor(newRightPiece.start.line + 1, 0);
            newRightPiece = Piece(
                newRightPiece.bufferIndex,
                newStart,
                newRightPiece.end,
                getLineFeedCnt(newRightPiece.bufferIndex, newStart, newRightPiece.end),
                newRightPiece.length - 1);

            value += '\n';
          }
        }

        // reuse node for content before insertion point.
        if (shouldCheckCRLF() && startWithLF(value)) {
          final int tailOfLeft = nodeCharCodeAt(node, remainder - 1);
          if (tailOfLeft == 13 /* \r */) {
            final BufferCursor previousPos = positionInBuffer(node, remainder - 1);
            deleteNodeTail(node, previousPos);
            value = '\r' + value;

            if (node.piece!.length == 0) {
              nodesToDel.add(node);
            }
          } else {
            deleteNodeTail(node, insertPosInBuffer);
          }
        } else {
          deleteNodeTail(node, insertPosInBuffer);
        }

        final List<Piece> newPieces = createNewPieces(value);
        if (newRightPiece.length > 0) {
          rbInsertRight(node, newRightPiece);
        }

        TreeNode tmpNode = node;
        for (int k = 0; k < newPieces.length; k++) {
          tmpNode = rbInsertRight(tmpNode, newPieces[k]);
        }
        deleteNodes(nodesToDel);
      } else {
        insertContentToNodeRight(value, node);
      }
    } else {
      // insert new node
      final List<Piece> pieces = createNewPieces(value);
      TreeNode node = rbInsertLeft(null, pieces[0]);

      for (int k = 1; k < pieces.length; k++) {
        node = rbInsertRight(node, pieces[k]);
      }
    }

    // todo, this is too brutal. Total line feed count should be updated the same way as lf_left.
    computeBufferMetadata();
  }

  void delete(int offset, int cnt) {
    _lastVisitedLineNumber = 0;
    _lastVisitedLineValue = '';

    if (cnt <= 0 || identical(root, SENTINEL)) {
      return;
    }

    final NodePosition startPosition = nodeAt(offset)!;
    final NodePosition endPosition = nodeAt(offset + cnt)!;
    final TreeNode startNode = startPosition.node;
    final TreeNode endNode = endPosition.node;

    if (identical(startNode, endNode)) {
      final BufferCursor startSplitPosInBuffer =
          positionInBuffer(startNode, startPosition.remainder);
      final BufferCursor endSplitPosInBuffer =
          positionInBuffer(startNode, endPosition.remainder);

      if (startPosition.nodeStartOffset == offset) {
        if (cnt == startNode.piece!.length) {
          // delete node
          final TreeNode next = startNode.next;
          rbDelete(this, startNode);
          validateCRLFWithPrevNode(next);
          computeBufferMetadata();
          return;
        }
        deleteNodeHead(startNode, endSplitPosInBuffer);
        _searchCache.validate(offset);
        validateCRLFWithPrevNode(startNode);
        computeBufferMetadata();
        return;
      }

      if (startPosition.nodeStartOffset + startNode.piece!.length == offset + cnt) {
        deleteNodeTail(startNode, startSplitPosInBuffer);
        validateCRLFWithNextNode(startNode);
        computeBufferMetadata();
        return;
      }

      // delete content in the middle, this node will be splitted to nodes
      shrinkNode(startNode, startSplitPosInBuffer, endSplitPosInBuffer);
      computeBufferMetadata();
      return;
    }

    final List<TreeNode> nodesToDel = <TreeNode>[];

    final BufferCursor startSplitPosInBuffer =
        positionInBuffer(startNode, startPosition.remainder);
    deleteNodeTail(startNode, startSplitPosInBuffer);
    _searchCache.validate(offset);
    if (startNode.piece!.length == 0) {
      nodesToDel.add(startNode);
    }

    // update last touched node
    final BufferCursor endSplitPosInBuffer =
        positionInBuffer(endNode, endPosition.remainder);
    deleteNodeHead(endNode, endSplitPosInBuffer);
    if (endNode.piece!.length == 0) {
      nodesToDel.add(endNode);
    }

    // delete nodes in between
    final TreeNode secondNode = startNode.next;
    for (TreeNode node = secondNode;
        !identical(node, SENTINEL) && !identical(node, endNode);
        node = node.next) {
      nodesToDel.add(node);
    }

    final TreeNode prev =
        startNode.piece!.length == 0 ? startNode.prev : startNode;
    deleteNodes(nodesToDel);
    validateCRLFWithNextNode(prev);
    computeBufferMetadata();
  }

  void insertContentToNodeLeft(String value, TreeNode node) {
    // we are inserting content to the beginning of node
    final List<TreeNode> nodesToDel = <TreeNode>[];
    if (shouldCheckCRLF() && endWithCR(value) && startWithLF(node)) {
      // move `\n` to new node.

      final Piece piece = node.piece!;
      final BufferCursor newStart = BufferCursor(piece.start.line + 1, 0);
      final Piece nPiece = Piece(
          piece.bufferIndex,
          newStart,
          piece.end,
          getLineFeedCnt(piece.bufferIndex, newStart, piece.end),
          piece.length - 1);

      node.piece = nPiece;

      value += '\n';
      updateTreeMetadata(this, node, -1, -1);

      if (node.piece!.length == 0) {
        nodesToDel.add(node);
      }
    }

    final List<Piece> newPieces = createNewPieces(value);
    TreeNode newNode = rbInsertLeft(node, newPieces[newPieces.length - 1]);
    for (int k = newPieces.length - 2; k >= 0; k--) {
      newNode = rbInsertLeft(newNode, newPieces[k]);
    }
    validateCRLFWithPrevNode(newNode);
    deleteNodes(nodesToDel);
  }

  void insertContentToNodeRight(String value, TreeNode node) {
    // we are inserting to the right of this node.
    if (adjustCarriageReturnFromNext(value, node)) {
      // move \n to the new node.
      value += '\n';
    }

    final List<Piece> newPieces = createNewPieces(value);
    final TreeNode newNode = rbInsertRight(node, newPieces[0]);
    TreeNode tmpNode = newNode;

    for (int k = 1; k < newPieces.length; k++) {
      tmpNode = rbInsertRight(tmpNode, newPieces[k]);
    }

    validateCRLFWithPrevNode(newNode);
  }

  /// 1:1: `positionInBuffer(node, remainder)`.
  BufferCursor positionInBuffer(TreeNode node, int remainder) {
    final _MidPosition mid = _positionInBufferCalc(node, remainder);
    return BufferCursor(mid.line, mid.column);
  }

  /// 1:1: `positionInBuffer(node, remainder, ret)` overload — writes into
  /// `ret` in place (TS returns null).
  void positionInBufferInto(TreeNode node, int remainder, BufferCursor ret) {
    final _MidPosition mid = _positionInBufferCalc(node, remainder);
    ret.line = mid.line;
    ret.column = mid.column;
  }

  _MidPosition _positionInBufferCalc(TreeNode node, int remainder) {
    final Piece piece = node.piece!;
    final int bufferIndex = node.piece!.bufferIndex;
    final List<int> lineStarts = _buffers[bufferIndex].lineStarts;

    final int startOffset = lineStarts[piece.start.line] + piece.start.column;

    final int offset = startOffset + remainder;

    // binary search offset between startOffset and endOffset
    int low = piece.start.line;
    int high = piece.end.line;

    int mid = 0;
    int midStart = 0;

    while (low <= high) {
      mid = low + ((high - low) ~/ 2); // 1:1: `| 0` truncation, low <= high
      midStart = lineStarts[mid];

      if (mid == high) {
        break;
      }

      final int midStop = lineStarts[mid + 1];

      if (offset < midStart) {
        high = mid - 1;
      } else if (offset >= midStop) {
        low = mid + 1;
      } else {
        break;
      }
    }

    return _MidPosition(mid, offset - midStart);
  }

  int getLineFeedCnt(int bufferIndex, BufferCursor start, BufferCursor end) {
    // we don't need to worry about start: abc\r|\n, or abc|\r, or abc|\n, or abc|\r\n doesn't change the fact that, there is one line break after start.
    // now let's take care of end: abc\r|\n, if end is in between \r and \n, we need to add line feed count by 1
    if (end.column == 0) {
      return end.line - start.line;
    }

    final List<int> lineStarts = _buffers[bufferIndex].lineStarts;
    if (end.line == lineStarts.length - 1) {
      // it means, there is no \n after end, otherwise, there will be one more lineStart.
      return end.line - start.line;
    }

    final int nextLineStartOffset = lineStarts[end.line + 1];
    final int endOffset = lineStarts[end.line] + end.column;
    if (nextLineStartOffset > endOffset + 1) {
      // there are more than 1 character after end, which means it can't be \n
      return end.line - start.line;
    }
    // endOffset + 1 === nextLineStartOffset
    // character at endOffset is \n, so we check the character before first
    // if character at endOffset is \r, end.column is 0 and we can't get here.
    final int previousCharOffset = endOffset - 1; // end.column > 0 so it's okay.
    final String buffer = _buffers[bufferIndex].buffer;

    if (buffer.codeUnitAt(previousCharOffset) == 13) {
      return end.line - start.line + 1;
    } else {
      return end.line - start.line;
    }
  }

  int offsetInBuffer(int bufferIndex, BufferCursor cursor) {
    final List<int> lineStarts = _buffers[bufferIndex].lineStarts;
    return lineStarts[cursor.line] + cursor.column;
  }

  void deleteNodes(List<TreeNode> nodes) {
    for (int i = 0; i < nodes.length; i++) {
      rbDelete(this, nodes[i]);
    }
  }

  List<Piece> createNewPieces(String text) {
    if (text.length > AverageBufferSize) {
      // the content is large, operations like substring, charCode becomes slow
      // so here we split it into smaller chunks, just like what we did for CR/LF normalization
      final List<Piece> newPieces = <Piece>[];
      while (text.length > AverageBufferSize) {
        final int lastChar = text.codeUnitAt(AverageBufferSize - 1);
        String splitText;
        if (lastChar == CharCode.CarriageReturn ||
            (lastChar >= 0xD800 && lastChar <= 0xDBFF)) {
          // last character is \r or a high surrogate => keep it back
          splitText = text.substring(0, AverageBufferSize - 1);
          text = text.substring(AverageBufferSize - 1);
        } else {
          splitText = text.substring(0, AverageBufferSize);
          text = text.substring(AverageBufferSize);
        }

        final List<int> lineStarts = createLineStartsFast(splitText);
        newPieces.add(Piece(
            _buffers.length /* buffer index */,
            BufferCursor(0, 0),
            BufferCursor(lineStarts.length - 1,
                splitText.length - lineStarts[lineStarts.length - 1]),
            lineStarts.length - 1,
            splitText.length));
        _buffers.add(StringBuffer(splitText, lineStarts));
      }

      final List<int> lineStarts = createLineStartsFast(text);
      newPieces.add(Piece(
          _buffers.length /* buffer index */,
          BufferCursor(0, 0),
          BufferCursor(lineStarts.length - 1,
              text.length - lineStarts[lineStarts.length - 1]),
          lineStarts.length - 1,
          text.length));
      _buffers.add(StringBuffer(text, lineStarts));

      return newPieces;
    }

    int startOffset = _buffers[0].buffer.length;
    final List<int> lineStarts = createLineStartsFast(text, false);

    BufferCursor start = _lastChangeBufferPos;
    if (_buffers[0].lineStarts[_buffers[0].lineStarts.length - 1] == startOffset &&
        startOffset != 0 &&
        startWithLF(text) &&
        endWithCR(_buffers[0].buffer) // todo, we can check this._lastChangeBufferPos's column as it's the last one
        ) {
      _lastChangeBufferPos =
          BufferCursor(_lastChangeBufferPos.line, _lastChangeBufferPos.column + 1);
      start = _lastChangeBufferPos;

      for (int i = 0; i < lineStarts.length; i++) {
        lineStarts[i] += startOffset + 1;
      }

      _buffers[0].lineStarts =
          <int>[..._buffers[0].lineStarts, ...lineStarts.sublist(1)];
      _buffers[0].buffer += '_' + text;
      startOffset += 1;
    } else {
      if (startOffset != 0) {
        for (int i = 0; i < lineStarts.length; i++) {
          lineStarts[i] += startOffset;
        }
      }
      _buffers[0].lineStarts =
          <int>[..._buffers[0].lineStarts, ...lineStarts.sublist(1)];
      _buffers[0].buffer += text;
    }

    final int endOffset = _buffers[0].buffer.length;
    final int endIndex = _buffers[0].lineStarts.length - 1;
    final int endColumn = endOffset - _buffers[0].lineStarts[endIndex];
    final BufferCursor endPos = BufferCursor(endIndex, endColumn);
    final Piece newPiece = Piece(
        0 /* todo@peng */,
        start,
        endPos,
        getLineFeedCnt(0, start, endPos),
        endOffset - startOffset);
    _lastChangeBufferPos = endPos;
    return <Piece>[newPiece];
  }

  String getLinesRawContent() {
    return getContentOfSubTree(root);
  }

  String getLineRawContent(int lineNumber, [int endOffset = 0]) {
    TreeNode x = root;

    String ret = '';
    final CacheEntry? cache = _searchCache.get2(lineNumber);
    if (cache != null) {
      x = cache.node;
      final int prevAccumulatedValue =
          getAccumulatedValue(x, lineNumber - cache.nodeStartLineNumber! - 1);
      final String buffer = _buffers[x.piece!.bufferIndex].buffer;
      final int startOffset =
          offsetInBuffer(x.piece!.bufferIndex, x.piece!.start);
      if (cache.nodeStartLineNumber! + x.piece!.lineFeedCnt == lineNumber) {
        ret = buffer.substring(startOffset + prevAccumulatedValue, startOffset + x.piece!.length);
      } else {
        final int accumulatedValue =
            getAccumulatedValue(x, lineNumber - cache.nodeStartLineNumber!);
        return buffer.substring(startOffset + prevAccumulatedValue, startOffset + accumulatedValue - endOffset);
      }
    } else {
      int nodeStartOffset = 0;
      final int originalLineNumber = lineNumber;
      while (!identical(x, SENTINEL)) {
        if (!identical(x.left, SENTINEL) && x.lf_left >= lineNumber - 1) {
          x = x.left;
        } else if (x.lf_left + x.piece!.lineFeedCnt > lineNumber - 1) {
          final int prevAccumulatedValue =
              getAccumulatedValue(x, lineNumber - x.lf_left - 2);
          final int accumulatedValue =
              getAccumulatedValue(x, lineNumber - x.lf_left - 1);
          final String buffer = _buffers[x.piece!.bufferIndex].buffer;
          final int startOffset =
              offsetInBuffer(x.piece!.bufferIndex, x.piece!.start);
          nodeStartOffset += x.size_left;
          _searchCache.set(CacheEntry(x, nodeStartOffset,
              originalLineNumber - (lineNumber - 1 - x.lf_left)));

          return buffer.substring(startOffset + prevAccumulatedValue, startOffset + accumulatedValue - endOffset);
        } else if (x.lf_left + x.piece!.lineFeedCnt == lineNumber - 1) {
          final int prevAccumulatedValue =
              getAccumulatedValue(x, lineNumber - x.lf_left - 2);
          final String buffer = _buffers[x.piece!.bufferIndex].buffer;
          final int startOffset =
              offsetInBuffer(x.piece!.bufferIndex, x.piece!.start);

          ret = buffer.substring(startOffset + prevAccumulatedValue, startOffset + x.piece!.length);
          break;
        } else {
          lineNumber -= x.lf_left + x.piece!.lineFeedCnt;
          nodeStartOffset += x.size_left + x.piece!.length;
          x = x.right;
        }
      }
    }

    // search in order, to find the node contains end column
    x = x.next;
    while (!identical(x, SENTINEL)) {
      final String buffer = _buffers[x.piece!.bufferIndex].buffer;

      if (x.piece!.lineFeedCnt > 0) {
        final int accumulatedValue = getAccumulatedValue(x, 0);
        final int startOffset =
            offsetInBuffer(x.piece!.bufferIndex, x.piece!.start);

        ret += buffer.substring(startOffset, startOffset + accumulatedValue - endOffset);
        return ret;
      } else {
        final int startOffset =
            offsetInBuffer(x.piece!.bufferIndex, x.piece!.start);
        ret += buffer.substring(startOffset, startOffset + x.piece!.length);
      }

      x = x.next;
    }

    return ret;
  }

  void computeBufferMetadata() {
    TreeNode x = root;

    int lfCnt = 1;
    int len = 0;

    while (!identical(x, SENTINEL)) {
      lfCnt += x.lf_left + x.piece!.lineFeedCnt;
      len += x.size_left + x.piece!.length;
      x = x.right;
    }

    _lineCnt = lfCnt;
    _length = len;
    _searchCache.validate(_length);
  }

  // #region node operations
  GetIndexOfResult getIndexOf(TreeNode node, int accumulatedValue) {
    final Piece piece = node.piece!;
    final BufferCursor pos = positionInBuffer(node, accumulatedValue)!;
    final int lineCnt = pos.line - piece.start.line;

    if (offsetInBuffer(piece.bufferIndex, piece.end) -
            offsetInBuffer(piece.bufferIndex, piece.start) ==
        accumulatedValue) {
      // we are checking the end of this node, so a CRLF check is necessary.
      final int realLineCnt =
          getLineFeedCnt(node.piece!.bufferIndex, piece.start, pos);
      if (realLineCnt != lineCnt) {
        // aha yes, CRLF
        return GetIndexOfResult(realLineCnt, 0);
      }
    }

    return GetIndexOfResult(lineCnt, pos.column);
  }

  int getAccumulatedValue(TreeNode node, int index) {
    if (index < 0) {
      return 0;
    }
    final Piece piece = node.piece!;
    final List<int> lineStarts = _buffers[piece.bufferIndex].lineStarts;
    final int expectedLineStartIndex = piece.start.line + index + 1;
    if (expectedLineStartIndex > piece.end.line) {
      return lineStarts[piece.end.line] +
          piece.end.column -
          lineStarts[piece.start.line] -
          piece.start.column;
    } else {
      return lineStarts[expectedLineStartIndex] -
          lineStarts[piece.start.line] -
          piece.start.column;
    }
  }

  void deleteNodeTail(TreeNode node, BufferCursor pos) {
    final Piece piece = node.piece!;
    final int originalLFCnt = piece.lineFeedCnt;
    final int originalEndOffset = offsetInBuffer(piece.bufferIndex, piece.end);

    final BufferCursor newEnd = pos;
    final int newEndOffset = offsetInBuffer(piece.bufferIndex, newEnd);
    final int newLineFeedCnt =
        getLineFeedCnt(piece.bufferIndex, piece.start, newEnd);

    final int lf_delta = newLineFeedCnt - originalLFCnt;
    final int size_delta = newEndOffset - originalEndOffset;
    final int newLength = piece.length + size_delta;

    node.piece = Piece(
        piece.bufferIndex,
        piece.start,
        newEnd,
        newLineFeedCnt,
        newLength);

    updateTreeMetadata(this, node, size_delta, lf_delta);
  }

  void deleteNodeHead(TreeNode node, BufferCursor pos) {
    final Piece piece = node.piece!;
    final int originalLFCnt = piece.lineFeedCnt;
    final int originalStartOffset =
        offsetInBuffer(piece.bufferIndex, piece.start);

    final BufferCursor newStart = pos;
    final int newLineFeedCnt =
        getLineFeedCnt(piece.bufferIndex, newStart, piece.end);
    final int newStartOffset = offsetInBuffer(piece.bufferIndex, newStart);
    final int lf_delta = newLineFeedCnt - originalLFCnt;
    final int size_delta = originalStartOffset - newStartOffset;
    final int newLength = piece.length + size_delta;
    node.piece = Piece(
        piece.bufferIndex,
        newStart,
        piece.end,
        newLineFeedCnt,
        newLength);

    updateTreeMetadata(this, node, size_delta, lf_delta);
  }

  void shrinkNode(TreeNode node, BufferCursor start, BufferCursor end) {
    final Piece piece = node.piece!;
    final BufferCursor originalStartPos = piece.start;
    final BufferCursor originalEndPos = piece.end;

    // old piece, originalStartPos, start
    final int oldLength = piece.length;
    final int oldLFCnt = piece.lineFeedCnt;
    final BufferCursor newEnd = start;
    final int newLineFeedCnt =
        getLineFeedCnt(piece.bufferIndex, piece.start, newEnd);
    final int newLength = offsetInBuffer(piece.bufferIndex, start) -
        offsetInBuffer(piece.bufferIndex, originalStartPos);

    node.piece = Piece(
        piece.bufferIndex,
        piece.start,
        newEnd,
        newLineFeedCnt,
        newLength);

    updateTreeMetadata(this, node, newLength - oldLength, newLineFeedCnt - oldLFCnt);

    // new right piece, end, originalEndPos
    final Piece newPiece = Piece(
        piece.bufferIndex,
        end,
        originalEndPos,
        getLineFeedCnt(piece.bufferIndex, end, originalEndPos),
        offsetInBuffer(piece.bufferIndex, originalEndPos) -
            offsetInBuffer(piece.bufferIndex, end));

    final TreeNode newNode = rbInsertRight(node, newPiece);
    validateCRLFWithPrevNode(newNode);
  }

  void appendToNode(TreeNode node, String value) {
    if (adjustCarriageReturnFromNext(value, node)) {
      value += '\n';
    }

    final bool hitCRLF =
        shouldCheckCRLF() && startWithLF(value) && endWithCR(node);
    final int startOffset = _buffers[0].buffer.length;
    _buffers[0].buffer += value;
    final List<int> lineStarts = createLineStartsFast(value, false);
    for (int i = 0; i < lineStarts.length; i++) {
      lineStarts[i] += startOffset;
    }
    if (hitCRLF) {
      final int prevStartOffset =
          _buffers[0].lineStarts[_buffers[0].lineStarts.length - 2];
      _buffers[0].lineStarts.removeLast();
      // _lastChangeBufferPos is already wrong
      _lastChangeBufferPos =
          BufferCursor(_lastChangeBufferPos.line - 1, startOffset - prevStartOffset);
    }

    _buffers[0].lineStarts =
        <int>[..._buffers[0].lineStarts, ...lineStarts.sublist(1)];
    final int endIndex = _buffers[0].lineStarts.length - 1;
    final int endColumn = _buffers[0].buffer.length - _buffers[0].lineStarts[endIndex];
    final BufferCursor newEnd = BufferCursor(endIndex, endColumn);
    final int newLength = node.piece!.length + value.length;
    final int oldLineFeedCnt = node.piece!.lineFeedCnt;
    final int newLineFeedCnt = getLineFeedCnt(0, node.piece!.start, newEnd);
    final int lf_delta = newLineFeedCnt - oldLineFeedCnt;

    node.piece = Piece(
        node.piece!.bufferIndex,
        node.piece!.start,
        newEnd,
        newLineFeedCnt,
        newLength);

    _lastChangeBufferPos = newEnd;
    updateTreeMetadata(this, node, value.length, lf_delta);
  }

  NodePosition? nodeAt(int offset) {
    TreeNode x = root;
    final CacheEntry? cache = _searchCache.get(offset);
    if (cache != null) {
      return NodePosition(cache.node, offset - cache.nodeStartOffset, cache.nodeStartOffset);
    }

    int nodeStartOffset = 0;

    while (!identical(x, SENTINEL)) {
      if (x.size_left > offset) {
        x = x.left;
      } else if (x.size_left + x.piece!.length >= offset) {
        nodeStartOffset += x.size_left;
        final NodePosition ret =
            NodePosition(x, offset - x.size_left, nodeStartOffset);
        _searchCache.set(CacheEntry(ret.node, ret.nodeStartOffset));
        return ret;
      } else {
        offset -= x.size_left + x.piece!.length;
        nodeStartOffset += x.size_left + x.piece!.length;
        x = x.right;
      }
    }

    return null;
  }

  NodePosition? nodeAt2(int lineNumber, int column) {
    TreeNode x = root;
    int nodeStartOffset = 0;

    while (!identical(x, SENTINEL)) {
      if (!identical(x.left, SENTINEL) && x.lf_left >= lineNumber - 1) {
        x = x.left;
      } else if (x.lf_left + x.piece!.lineFeedCnt > lineNumber - 1) {
        final int prevAccumualtedValue =
            getAccumulatedValue(x, lineNumber - x.lf_left - 2);
        final int accumulatedValue =
            getAccumulatedValue(x, lineNumber - x.lf_left - 1);
        nodeStartOffset += x.size_left;

        return NodePosition(
            x,
            math.min(prevAccumualtedValue + column - 1, accumulatedValue),
            nodeStartOffset);
      } else if (x.lf_left + x.piece!.lineFeedCnt == lineNumber - 1) {
        final int prevAccumualtedValue =
            getAccumulatedValue(x, lineNumber - x.lf_left - 2);
        if (prevAccumualtedValue + column - 1 <= x.piece!.length) {
          return NodePosition(
              x, prevAccumualtedValue + column - 1, nodeStartOffset);
        } else {
          column -= x.piece!.length - prevAccumualtedValue;
          break;
        }
      } else {
        lineNumber -= x.lf_left + x.piece!.lineFeedCnt;
        nodeStartOffset += x.size_left + x.piece!.length;
        x = x.right;
      }
    }

    // search in order, to find the node contains position.column
    x = x.next;
    while (!identical(x, SENTINEL)) {
      if (x.piece!.lineFeedCnt > 0) {
        final int accumulatedValue = getAccumulatedValue(x, 0);
        final int nodeStartOffset2 = offsetOfNode(x);
        return NodePosition(
            x, math.min(column - 1, accumulatedValue), nodeStartOffset2);
      } else {
        if (x.piece!.length >= column - 1) {
          final int nodeStartOffset2 = offsetOfNode(x);
          return NodePosition(x, column - 1, nodeStartOffset2);
        } else {
          column -= x.piece!.length;
        }
      }

      x = x.next;
    }

    return null;
  }

  int nodeCharCodeAt(TreeNode node, int offset) {
    if (node.piece!.lineFeedCnt < 1) {
      return -1;
    }
    final StringBuffer buffer = _buffers[node.piece!.bufferIndex];
    final int newOffset =
        offsetInBuffer(node.piece!.bufferIndex, node.piece!.start) + offset;
    return buffer.buffer.codeUnitAt(newOffset);
  }

  int offsetOfNode(TreeNode? node) {
    if (node == null) {
      return 0;
    }
    TreeNode n = node;
    int pos = n.size_left;
    while (!identical(n, root)) {
      if (identical(n.parent.right, n)) {
        pos += n.parent.size_left + n.parent.piece!.length;
      }

      n = n.parent;
    }

    return pos;
  }

  // #endregion

  // #region CRLF
  bool shouldCheckCRLF() {
    return !(_EOLNormalized && _EOL == '\n');
  }

  bool startWithLF(Object val) {
    if (val is String) {
      return val.isEmpty ? false : val.codeUnitAt(0) == 10;
    }

    final TreeNode node = val as TreeNode;
    if (identical(node, SENTINEL) || node.piece!.lineFeedCnt == 0) {
      return false;
    }

    final Piece piece = node.piece!;
    final List<int> lineStarts = _buffers[piece.bufferIndex].lineStarts;
    final int line = piece.start.line;
    final int startOffset = lineStarts[line] + piece.start.column;
    if (line == lineStarts.length - 1) {
      // last line, so there is no line feed at the end of this line
      return false;
    }
    final int nextLineOffset = lineStarts[line + 1];
    if (nextLineOffset > startOffset + 1) {
      return false;
    }
    return _buffers[piece.bufferIndex].buffer.codeUnitAt(startOffset) == 10;
  }

  bool endWithCR(Object val) {
    if (val is String) {
      return val.isEmpty ? false : val.codeUnitAt(val.length - 1) == 13;
    }

    final TreeNode node = val as TreeNode;
    if (identical(node, SENTINEL) || node.piece!.lineFeedCnt == 0) {
      return false;
    }

    return nodeCharCodeAt(node, node.piece!.length - 1) == 13;
  }

  void validateCRLFWithPrevNode(TreeNode nextNode) {
    if (shouldCheckCRLF() && startWithLF(nextNode)) {
      final TreeNode node = nextNode.prev;
      if (endWithCR(node)) {
        fixCRLF(node, nextNode);
      }
    }
  }

  void validateCRLFWithNextNode(TreeNode node) {
    if (shouldCheckCRLF() && endWithCR(node)) {
      final TreeNode nextNode = node.next;
      if (startWithLF(nextNode)) {
        fixCRLF(node, nextNode);
      }
    }
  }

  void fixCRLF(TreeNode prev, TreeNode next) {
    final List<TreeNode> nodesToDel = <TreeNode>[];
    // update node
    final List<int> lineStarts = _buffers[prev.piece!.bufferIndex].lineStarts;
    BufferCursor newEnd;
    if (prev.piece!.end.column == 0) {
      // it means, last line ends with \r, not \r\n
      newEnd = BufferCursor(prev.piece!.end.line - 1,
          lineStarts[prev.piece!.end.line] - lineStarts[prev.piece!.end.line - 1] - 1);
    } else {
      // \r\n
      newEnd = BufferCursor(prev.piece!.end.line, prev.piece!.end.column - 1);
    }

    final int prevNewLength = prev.piece!.length - 1;
    final int prevNewLFCnt = prev.piece!.lineFeedCnt - 1;
    prev.piece = Piece(
        prev.piece!.bufferIndex,
        prev.piece!.start,
        newEnd,
        prevNewLFCnt,
        prevNewLength);

    updateTreeMetadata(this, prev, -1, -1);
    if (prev.piece!.length == 0) {
      nodesToDel.add(prev);
    }

    // update nextNode
    final BufferCursor newStart = BufferCursor(next.piece!.start.line + 1, 0);
    final int newLength = next.piece!.length - 1;
    final int newLineFeedCnt =
        getLineFeedCnt(next.piece!.bufferIndex, newStart, next.piece!.end);
    next.piece = Piece(
        next.piece!.bufferIndex,
        newStart,
        next.piece!.end,
        newLineFeedCnt,
        newLength);

    updateTreeMetadata(this, next, -1, -1);
    if (next.piece!.length == 0) {
      nodesToDel.add(next);
    }

    // create new piece which contains \r\n
    final List<Piece> pieces = createNewPieces('\r\n');
    rbInsertRight(prev, pieces[0]);
    // delete empty nodes

    for (int i = 0; i < nodesToDel.length; i++) {
      rbDelete(this, nodesToDel[i]);
    }
  }

  bool adjustCarriageReturnFromNext(String value, TreeNode node) {
    if (shouldCheckCRLF() && endWithCR(value)) {
      final TreeNode nextNode = node.next;
      if (startWithLF(nextNode)) {
        // move `\n` forward
        value += '\n';

        if (nextNode.piece!.length == 1) {
          rbDelete(this, nextNode);
        } else {
          final Piece piece = nextNode.piece!;
          final BufferCursor newStart = BufferCursor(piece.start.line + 1, 0);
          final int newLength = piece.length - 1;
          final int newLineFeedCnt =
              getLineFeedCnt(piece.bufferIndex, newStart, piece.end);
          nextNode.piece = Piece(
              piece.bufferIndex,
              newStart,
              piece.end,
              newLineFeedCnt,
              newLength);

          updateTreeMetadata(this, nextNode, -1, -1);
        }
        return true;
      }
    }

    return false;
  }

  // #endregion

  // #endregion

  // #region Tree operations
  bool iterate(TreeNode node, bool Function(TreeNode node) callback) {
    if (identical(node, SENTINEL)) {
      return callback(SENTINEL);
    }

    final bool leftRet = iterate(node.left, callback);
    if (!leftRet) {
      return leftRet;
    }

    return callback(node) && iterate(node.right, callback);
  }

  String getNodeContent(TreeNode node) {
    if (identical(node, SENTINEL)) {
      return '';
    }
    final StringBuffer buffer = _buffers[node.piece!.bufferIndex];
    final Piece piece = node.piece!;
    final int startOffset = offsetInBuffer(piece.bufferIndex, piece.start);
    final int endOffset = offsetInBuffer(piece.bufferIndex, piece.end);
    final String currentContent = buffer.buffer.substring(startOffset, endOffset);
    return currentContent;
  }

  String getPieceContent(Piece piece) {
    final StringBuffer buffer = _buffers[piece.bufferIndex];
    final int startOffset = offsetInBuffer(piece.bufferIndex, piece.start);
    final int endOffset = offsetInBuffer(piece.bufferIndex, piece.end);
    final String currentContent = buffer.buffer.substring(startOffset, endOffset);
    return currentContent;
  }

  ///      node              node
  ///     /  \              /  \
  ///    a   b    <----   a    b
  ///                         /
  ///                        z
  TreeNode rbInsertRight(TreeNode? node, Piece p) {
    final TreeNode z = TreeNode(p, NodeColor.Red);
    z.left = SENTINEL;
    z.right = SENTINEL;
    z.parent = SENTINEL;
    z.size_left = 0;
    z.lf_left = 0;

    final TreeNode x = root;
    if (identical(x, SENTINEL)) {
      root = z;
      z.color = NodeColor.Black;
    } else if (identical(node!.right, SENTINEL)) {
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

  ///      node              node
  ///     /  \              /  \
  ///    a   b     ---->   a    b
  ///                       \
  ///                        z
  TreeNode rbInsertLeft(TreeNode? node, Piece p) {
    final TreeNode z = TreeNode(p, NodeColor.Red);
    z.left = SENTINEL;
    z.right = SENTINEL;
    z.parent = SENTINEL;
    z.size_left = 0;
    z.lf_left = 0;

    if (identical(root, SENTINEL)) {
      root = z;
      z.color = NodeColor.Black;
    } else if (identical(node!.left, SENTINEL)) {
      node.left = z;
      z.parent = node;
    } else {
      final TreeNode prevNode = righttest(node.left); // a
      prevNode.right = z;
      z.parent = prevNode;
    }

    fixInsert(this, z);
    return z;
  }

  String getContentOfSubTree(TreeNode node) {
    String str = '';

    iterate(node, (TreeNode n) {
      str += getNodeContent(n);
      return true;
    });

    return str;
  }
  // #endregion
}

/// 1:1: `getIndexOf` return shape `{ index, remainder }`.
class GetIndexOfResult {
  final int index;
  final int remainder;
  const GetIndexOfResult(this.index, this.remainder);
}

/// 1:1: shared `{ line, column }` computation result of `positionInBuffer`.
class _MidPosition {
  final int line;
  final int column;
  const _MidPosition(this.line, this.column);
}
