// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/nodeReader.ts
// (136 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import './length.dart' show Length, lengthAdd, lengthLessThan, lengthZero;

/// 1:1: `AstNode` subset used by [NodeReader].
abstract class IReaderAstNode {
  Length get length;
  int get childrenLength;
  IReaderAstNode? getChild(int idx);
}

/// 1:1: `NodeReader`. The source reader is typed over `AstNode`; the Dart
/// type parameter [N] preserves that so callers receive `AstNode?` back
/// (source: `AstNode | undefined`) instead of the structural `IReaderAstNode`.
class NodeReader<N extends IReaderAstNode> {
  NodeReader(IReaderAstNode node)
      : _nextNodes = <IReaderAstNode>[node],
        _offsets = <Length>[lengthZero];

  final List<IReaderAstNode> _nextNodes;
  final List<Length> _offsets;
  final List<int> _idxs = <int>[];
  Length _lastOffset = lengthZero;

  /// Returns the longest node at [offset] satisfying [predicate].
  N? readLongestNodeAt(
    Length offset,
    bool Function(N node) predicate,
  ) {
    if (lengthLessThan(offset, _lastOffset)) {
      throw StateError('Invalid offset');
    }
    _lastOffset = offset;

    while (true) {
      final IReaderAstNode? curNode =
          _nextNodes.isNotEmpty ? _nextNodes.last : null;
      if (curNode == null) return null;
      final Length curNodeOffset = _offsets.last;

      if (lengthLessThan(offset, curNodeOffset)) {
        return null;
      }
      if (lengthLessThan(curNodeOffset, offset)) {
        if (lengthAdd(curNodeOffset, curNode.length) <= offset) {
          _nextNodeAfterCurrent();
        } else {
          final int nextChildIdx = _getNextChildIdx(curNode);
          if (nextChildIdx != -1) {
            _nextNodes.add(curNode.getChild(nextChildIdx)!);
            _offsets.add(curNodeOffset);
            _idxs.add(nextChildIdx);
          } else {
            _nextNodeAfterCurrent();
          }
        }
      } else {
        if (predicate(curNode as N)) {
          _nextNodeAfterCurrent();
          return curNode;
        }
        final int nextChildIdx = _getNextChildIdx(curNode);
        if (nextChildIdx == -1) {
          _nextNodeAfterCurrent();
          return null;
        }
        _nextNodes.add(curNode.getChild(nextChildIdx)!);
        _offsets.add(curNodeOffset);
        _idxs.add(nextChildIdx);
      }
    }
  }

  void _nextNodeAfterCurrent() {
    while (true) {
      final Length currentOffset = _offsets.last;
      final IReaderAstNode currentNode = _nextNodes.last;
      _nextNodes.removeLast();
      _offsets.removeLast();

      if (_idxs.isEmpty) break;

      final IReaderAstNode parent = _nextNodes.last;
      final int nextChildIdx = _getNextChildIdx(parent, _idxs.last);
      if (nextChildIdx != -1) {
        _nextNodes.add(parent.getChild(nextChildIdx)!);
        _offsets.add(lengthAdd(currentOffset, currentNode.length));
        _idxs[_idxs.length - 1] = nextChildIdx;
        break;
      }
      _idxs.removeLast();
    }
  }

  static int _getNextChildIdx(IReaderAstNode node, [int curIdx = -1]) {
    while (true) {
      curIdx++;
      if (curIdx >= node.childrenLength) return -1;
      if (node.getChild(curIdx) != null) return curIdx;
    }
  }
}
