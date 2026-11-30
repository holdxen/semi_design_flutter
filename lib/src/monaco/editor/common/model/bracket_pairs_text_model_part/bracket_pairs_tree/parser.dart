// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/bracketPairsTextModelPart/
// bracketPairsTree/parser.ts (179 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import './ast.dart'
    show
        AstNode,
        AstNodeKind,
        BracketAstNode,
        InvalidBracketAstNode,
        ListAstNode,
        PairAstNode,
        TextAstNode;
import '../../bracketPairsTextModelPart/bracketPairsTree/before_edit_position_mapper.dart'
    show BeforeEditPositionMapper, TextEditInfo;
import '../../bracketPairsTextModelPart/bracketPairsTree/concat23_trees.dart' show concat23Trees, concat23TreesOfSameHeight;
import './length.dart' show Length, lengthIsZero, lengthLessThan;
import '../../bracketPairsTextModelPart/bracketPairsTree/node_reader.dart' show NodeReader;
import '../../bracketPairsTextModelPart/bracketPairsTree/small_immutable_set.dart' show SmallImmutableSet;
import './tokenizer.dart' show OpeningBracketId, Token, TokenKind, Tokenizer;

/// Non incrementally built ASTs are immutable.
/// 1:1: `export function parseDocument`.
AstNode parseDocument(Tokenizer tokenizer, List<TextEditInfo> edits,
    AstNode? oldNode, bool createImmutableLists) {
  final Parser parser =
      Parser(tokenizer, edits, oldNode, createImmutableLists);
  return parser.parseDocument();
}

/// Non incrementally built ASTs are immutable.
/// 1:1: `class Parser`.
class Parser {
  Parser(this._tokenizer, List<TextEditInfo> edits, AstNode? oldNode,
      this._createImmutableLists) {
    if (oldNode != null && _createImmutableLists) {
      throw StateError('Not supported');
    }

    _oldNodeReader = oldNode != null ? NodeReader<AstNode>(oldNode) : null;
    _positionMapper = BeforeEditPositionMapper(edits);
  }

  final Tokenizer _tokenizer;

  late final NodeReader<AstNode>? _oldNodeReader;
  late final BeforeEditPositionMapper _positionMapper;

  final bool _createImmutableLists;

  int _itemsConstructed = 0;
  int _itemsFromCache = 0;

  /// Reports how many nodes were constructed in the last parse operation.
  int get nodesConstructed => _itemsConstructed;

  /// Reports how many nodes were reused in the last parse operation.
  int get nodesReused => _itemsFromCache;

  AstNode parseDocument() {
    _itemsConstructed = 0;
    _itemsFromCache = 0;

    AstNode? result = _parseList(SmallImmutableSet.getEmpty(), 0);
    if (result == null) {
      result = ListAstNode.getEmpty();
    }

    return result;
  }

  AstNode? _parseList(
    SmallImmutableSet<OpeningBracketId> openedBracketIds,
    int level,
  ) {
    final List<AstNode> items = <AstNode>[];

    while (true) {
      AstNode? child = _tryReadChildFromCache(openedBracketIds);

      if (child == null) {
        final Token? token = _tokenizer.peek();
        if (token == null ||
            (token.kind == TokenKind.ClosingBracket &&
                token.bracketIds.intersects(openedBracketIds))) {
          break;
        }

        child = _parseChild(openedBracketIds, level + 1);
      }

      if (child.kind == AstNodeKind.List && child.childrenLength == 0) {
        continue;
      }

      items.add(child);
    }

    // When there is no oldNodeReader, all items are created from scratch and
    // must have the same height.
    final AstNode? result = _oldNodeReader != null
        ? concat23Trees(items)
        : concat23TreesOfSameHeight(items, _createImmutableLists);
    return result;
  }

  AstNode? _tryReadChildFromCache(
      SmallImmutableSet<OpeningBracketId> openedBracketIds) {
    final NodeReader<AstNode>? oldNodeReader = _oldNodeReader;
    if (oldNodeReader != null) {
      final Length? maxCacheableLength =
          _positionMapper.getDistanceToNextChange(_tokenizer.offset);
      if (maxCacheableLength == null || !lengthIsZero(maxCacheableLength)) {
        final AstNode? cachedNode = oldNodeReader.readLongestNodeAt(
            _positionMapper.getOffsetBeforeChange(_tokenizer.offset),
            (AstNode curNode) {
          // The edit could extend the ending token, thus we cannot re-use
          // nodes that touch the edit.
          // If there is no edit anymore, we can re-use the node in any case.
          if (maxCacheableLength != null &&
              !lengthLessThan(curNode.length, maxCacheableLength)) {
            // Either the node contains edited text or touches edited text.
            // In the latter case, brackets might have been extended
            // (`end` -> `ending`), so even touching nodes cannot be reused.
            return false;
          }
          final bool canBeReused = curNode.canBeReused(openedBracketIds);
          return canBeReused;
        });

        if (cachedNode != null) {
          _itemsFromCache++;
          _tokenizer.skip(cachedNode.length);
          return cachedNode;
        }
      }
    }
    return null;
  }

  AstNode _parseChild(
    SmallImmutableSet<OpeningBracketId> openedBracketIds,
    int level,
  ) {
    _itemsConstructed++;

    final Token token = _tokenizer.read()!;

    switch (token.kind) {
      case TokenKind.ClosingBracket:
        return InvalidBracketAstNode(token.bracketIds, token.length);

      case TokenKind.Text:
        return token.astNode as TextAstNode;

      case TokenKind.OpeningBracket:
        if (level > 300) {
          // To prevent stack overflows
          return TextAstNode(token.length);
        }

        final SmallImmutableSet<OpeningBracketId> set =
            openedBracketIds.merge(token.bracketIds);
        final AstNode? child = _parseList(set, level + 1);

        final Token? nextToken = _tokenizer.peek();
        if (nextToken != null &&
            nextToken.kind == TokenKind.ClosingBracket &&
            (nextToken.bracketId == token.bracketId ||
                nextToken.bracketIds.intersects(token.bracketIds))) {
          _tokenizer.read();
          return PairAstNode.create(
            token.astNode as BracketAstNode,
            child,
            nextToken.astNode as BracketAstNode,
          );
        } else {
          return PairAstNode.create(
            token.astNode as BracketAstNode,
            child,
            null,
          );
        }

      default:
        throw StateError('unexpected');
    }
  }
}
