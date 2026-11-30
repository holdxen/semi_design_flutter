// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/bracketPairsTextModelPart/
// bracketPairsTree/bracketPairsTree.ts (537 lines). Translated 1:1.
// Do not refactor.
//
// Narrowed carriers (textModel.ts is still pending):
//   - BracketPairsTreeTextModel: TextModel surface read by this file, also
//     implements ITextModelForAst/ITokenizerSource for AST min-indentation and
//     TextBufferTokenizer.
//   - BracketPairsTreeTokenization: the tokenization sub-surface
//     (hasTokens/backgroundTokenizationState/hasAccurateTokensForLine) plus
//     the nested getLineTokens contract.
//   - IModelTokensChangedEventForBracketPairs /
//     IModelContentChangedEventForBracketPairs: the event shapes accepted by
//     handleDidChangeTokens/handleContentChanged.
// `textModelBracketPairs.dart` still carries PairAstNodeForBracketInfo; pair
// results are wrapped into that carrier (same exposed bracketInfo surface).
// ---------------------------------------------------------------------------

import '../../../../../base/common/arrays.dart' show CallbackIterable;
import '../../../../../base/common/event.dart' show Emitter, Event;
import '../../../../../base/common/lifecycle.dart' show Disposable;
import '../../../core/position.dart' show Position;
import '../../../core/range.dart' show Range;
import '../../../languages/language_configuration_registry.dart'
    show ResolvedLanguageConfiguration;
import '../../../languages/supports/language_brackets_configuration.dart'
    show ClosingBracketKind, OpeningBracketKind;
import '../../mirror_text_model.dart' show IModelContentChange;
import '../../../text_model_bracket_pairs.dart'
    show
        BracketAstNodeInfoForBracketPairs,
        BracketInfo,
        BracketPairWithMinIndentationInfo,
        IFoundBracket,
        PairAstNodeForBracketInfo;
import '../../../tokenization_text_model_part.dart'
    show BackgroundTokenizationState;
import '../../../tokens/line_tokens.dart' show IViewLineTokens;
import './ast.dart' show AstNode, AstNodeKind, BracketAstNode, ITextModelForAst,
    IEditorOptionsForAst, PairAstNode;
import '../../bracketPairsTextModelPart/bracketPairsTree/before_edit_position_mapper.dart' show TextEditInfo;
import './brackets.dart' show LanguageAgnosticBracketTokens;
import '../../bracketPairsTextModelPart/bracketPairsTree/combine_text_edit_infos.dart' show combineTextEditInfos;
import './length.dart'
    show
        Length,
        lengthAdd,
        lengthGreaterThanEqual,
        lengthLessThan,
        lengthLessThanEqual,
        lengthsToRange,
        lengthZero,
        positionToLength,
        toLength;
import './parser.dart' show parseDocument;
import '../../bracketPairsTextModelPart/bracketPairsTree/small_immutable_set.dart' show DenseKeyProvider;
import './tokenizer.dart'
    show
        FastTokenizer,
        ITokenizerSource,
        ITokenizerTokenization,
        TextBufferTokenizer,
        Token,
        TokenKind,
        Tokenizer;

/// Narrowed from `IModelTokensChangedEvent` (source `textModelEvents.ts`).
abstract class IModelTokensChangedEventForBracketPairs {
  List<({int fromLineNumber, int toLineNumber})> get ranges;
}

/// Narrowed from `IModelContentChangedEvent` (source `textModelEvents.ts`).
abstract class IModelContentChangedEventForBracketPairs {
  List<IModelContentChange> get changes;
}

/// Narrowed from `TextModel` (source `textModel.js`). `textModel.ts` will
/// implement this interface once ported.
abstract class BracketPairsTreeTextModel
    implements ITokenizerSource, ITextModelForAst {
  @override
  String getValue();

  @override
  int getLineCount();

  @override
  int getLineLength(int lineNumber);

  @override
  BracketPairsTreeTokenization get tokenization;

  String getLanguageId();

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber);

  @override
  String getLineContent(int lineNumber);

  @override
  IEditorOptionsForAst getOptions();
}

/// Narrowed from `ITokenizationTextModelPart` (source
/// `tokenizationTextModelPart.ts`); only the members read by this file.
abstract class BracketPairsTreeTokenization implements ITokenizerTokenization {
  bool get hasTokens;

  int get backgroundTokenizationState;

  bool hasAccurateTokensForLine(int lineNumber);

  @override
  IViewLineTokens getLineTokens(int lineNumber);
}

/// 1:1: `export class BracketPairsTree`.
class BracketPairsTree extends Disposable {
  BracketPairsTree(this.textModel, this.getLanguageConfiguration) {
    _didChangeEmitter = register(Emitter<void>());
    _denseKeyProvider = DenseKeyProvider<String>();
    _brackets = LanguageAgnosticBracketTokens(
        _denseKeyProvider, getLanguageConfiguration);
    onDidChange = _didChangeEmitter.event;
    _queuedTextEditsForInitialAstWithoutTokens = <TextEditInfo>[];
    _queuedTextEdits = <TextEditInfo>[];

    if (!textModel.tokenization.hasTokens) {
      final brackets = _brackets
          .getSingleLanguageBracketTokens(textModel.getLanguageId());
      final Tokenizer tokenizer = FastTokenizer(
          textModel.getValue(), brackets);
      initialAstWithoutTokens =
          parseDocument(tokenizer, <TextEditInfo>[], null, true);
      astWithTokens = initialAstWithoutTokens;
    } else if (textModel.tokenization.backgroundTokenizationState ==
        BackgroundTokenizationState.Completed) {
      // Skip the initial ast, as there is no flickering.
      // Directly create the tree with token information.
      initialAstWithoutTokens = null;
      astWithTokens = _parseDocumentFromTextBuffer(
          <TextEditInfo>[], null, false);
    } else {
      // We missed some token changes already, so we cannot use the fast
      // tokenizer + delta increments
      initialAstWithoutTokens = _parseDocumentFromTextBuffer(
          <TextEditInfo>[], null, true);
      astWithTokens = initialAstWithoutTokens;
    }
  }

  final BracketPairsTreeTextModel textModel;
  final ResolvedLanguageConfiguration Function(String languageId)
      getLanguageConfiguration;

  late final Emitter<void> _didChangeEmitter;

  /*
    There are two trees:
    * The initial tree that has no token information and is used for
      performant initial bracket colorization.
    * The tree that used token information to detect bracket pairs.

    To prevent flickering, we only switch from the initial tree to tree with
    token information when tokenization completes.
    Since the text can be edited while background tokenization is in progress,
    we need to update both trees.
  */
  AstNode? initialAstWithoutTokens;
  AstNode? astWithTokens;

  late final DenseKeyProvider<String> _denseKeyProvider;
  late final LanguageAgnosticBracketTokens _brackets;

  bool didLanguageChange(String languageId) {
    return _brackets.didLanguageChange(languageId);
  }

  late final Event<void> onDidChange;
  late List<TextEditInfo> _queuedTextEditsForInitialAstWithoutTokens;
  late List<TextEditInfo> _queuedTextEdits;

  //#region TextModel events

  void handleDidChangeBackgroundTokenizationState() {
    if (textModel.tokenization.backgroundTokenizationState ==
        BackgroundTokenizationState.Completed) {
      final bool wasUndefined = initialAstWithoutTokens == null;
      // Clear the initial tree as we can use the tree with token information
      // now.
      initialAstWithoutTokens = null;
      if (!wasUndefined) {
        _didChangeEmitter.fire(null);
      }
    }
  }

  void handleDidChangeTokens(IModelTokensChangedEventForBracketPairs event) {
    final List<TextEditInfo> edits =
        event.ranges.map((({int fromLineNumber, int toLineNumber}) r) {
      return TextEditInfo(
        toLength(r.fromLineNumber - 1, 0),
        toLength(r.toLineNumber, 0),
        toLength(r.toLineNumber - r.fromLineNumber + 1, 0),
      );
    }).toList();

    _handleEdits(edits, true);

    if (initialAstWithoutTokens == null) {
      _didChangeEmitter.fire(null);
    }
  }

  void handleContentChanged(IModelContentChangedEventForBracketPairs change) {
    final List<TextEditInfo> edits =
        TextEditInfo.fromModelContentChanges(change.changes);
    _handleEdits(edits, false);
  }

  void _handleEdits(List<TextEditInfo> edits, bool tokenChange) {
    // Lazily queue the edits and only apply them when the tree is accessed.
    final List<TextEditInfo> result =
        combineTextEditInfos(_queuedTextEdits, edits);

    _queuedTextEdits = result;
    if (initialAstWithoutTokens != null && !tokenChange) {
      _queuedTextEditsForInitialAstWithoutTokens = combineTextEditInfos(
          _queuedTextEditsForInitialAstWithoutTokens, edits);
    }
  }

  //#endregion

  void _flushQueue() {
    if (_queuedTextEdits.isNotEmpty) {
      astWithTokens = _parseDocumentFromTextBuffer(
          _queuedTextEdits, astWithTokens, false);
      _queuedTextEdits = <TextEditInfo>[];
    }
    if (_queuedTextEditsForInitialAstWithoutTokens.isNotEmpty) {
      if (initialAstWithoutTokens != null) {
        initialAstWithoutTokens = _parseDocumentFromTextBuffer(
            _queuedTextEditsForInitialAstWithoutTokens,
            initialAstWithoutTokens,
            false);
      }
      _queuedTextEditsForInitialAstWithoutTokens = <TextEditInfo>[];
    }
  }

  /// @pure (only if isPure = true)
  AstNode _parseDocumentFromTextBuffer(
      List<TextEditInfo> edits, AstNode? previousAst, bool immutable) {
    // Is much faster if `isPure = false` (the source always passes false).
    final AstNode? previousAstClone = previousAst;
    final TextBufferTokenizer tokenizer =
        TextBufferTokenizer(textModel, _brackets);
    final AstNode result =
        parseDocument(tokenizer, edits, previousAstClone, immutable);
    return result;
  }

  CallbackIterable<BracketInfo> getBracketsInRange(
      Range range, bool onlyColorizedBrackets) {
    _flushQueue();

    final Length startOffset =
        toLength(range.startLineNumber - 1, range.startColumn - 1);
    final Length endOffset =
        toLength(range.endLineNumber - 1, range.endColumn - 1);
    return CallbackIterable<BracketInfo>((bool Function(BracketInfo) cb) {
      final AstNode node = initialAstWithoutTokens ?? astWithTokens!;
      _collectBrackets(node, lengthZero, node.length, startOffset, endOffset,
          cb, 0, 0, <String, int>{}, onlyColorizedBrackets);
    });
  }

  CallbackIterable<BracketPairWithMinIndentationInfo>
      getBracketPairsInRange(
          Range range, bool includeMinIndentation) {
    _flushQueue();

    final Length startLength = positionToLength(range.getStartPosition());
    final Length endLength = positionToLength(range.getEndPosition());

    return CallbackIterable<BracketPairWithMinIndentationInfo>(
        (bool Function(BracketPairWithMinIndentationInfo) cb) {
      final AstNode node = initialAstWithoutTokens ?? astWithTokens!;
      final _CollectBracketPairsContext context = _CollectBracketPairsContext(
          cb, includeMinIndentation, textModel);
      _collectBracketPairs(node, lengthZero, node.length, startLength,
          endLength, context, 0, <String, int>{});
    });
  }

  bool hasUnmatchedClosingBracketAfter(
      Position position, OpeningBracketKind openingBracket) {
    // Defer semantic bracket checks until tokenization is accurate for the
    // entire model.
    if (!textModel.tokenization
        .hasAccurateTokensForLine(textModel.getLineCount())) {
      return false;
    }
    _flushQueue();
    final Token? openingBracketToken = _brackets.getToken(
        openingBracket.bracketText, openingBracket.languageId);
    if (openingBracketToken == null ||
        openingBracketToken.kind != TokenKind.OpeningBracket) {
      return false;
    }
    final AstNode node = astWithTokens!;
    return _hasUnmatchedClosingBracketAfter(
        node, positionToLength(position), openingBracketToken);
  }

  IFoundBracket? getFirstBracketAfter(Position position) {
    _flushQueue();

    final AstNode node = initialAstWithoutTokens ?? astWithTokens!;
    return _getFirstBracketAfter(
        node, lengthZero, node.length, positionToLength(position));
  }

  IFoundBracket? getFirstBracketBefore(Position position) {
    _flushQueue();

    final AstNode node = initialAstWithoutTokens ?? astWithTokens!;
    return _getFirstBracketBefore(
        node, lengthZero, node.length, positionToLength(position));
  }
}

/// 1:1: `function hasUnmatchedClosingBracketAfter`.
bool _hasUnmatchedClosingBracketAfter(
    AstNode root, Length positionLength, Token openingBracketToken) {
  final openingBracketIds = openingBracketToken.bracketIds;
  if (!root.missingOpeningBracketIds.intersects(openingBracketIds)) {
    return false;
  }
  final List<({AstNode node, Length offset})> nodesToVisit =
      <({AstNode node, Length offset})>[
    (node: root, offset: lengthZero)
  ];
  while (nodesToVisit.isNotEmpty) {
    final ({AstNode node, Length offset}) entry = nodesToVisit.removeLast();
    final AstNode node = entry.node;
    final Length offset = entry.offset;
    // UnexpectedClosingBracket nodes represent globally unmatched closing
    // brackets.
    if (node.kind == AstNodeKind.UnexpectedClosingBracket) {
      // Ignore unmatched closers before the cursor because the new opener
      // cannot pair with them.
      if (lengthGreaterThanEqual(offset, positionLength)) {
        return true;
      }
      continue;
    }
    Length childOffset = offset;
    for (final AstNode child in node.children) {
      // child.length is the span of source text represented by that AST
      // child—not its number of descendants
      final Length childEndOffset = lengthAdd(childOffset, child.length);
      final bool childEndsAfterPosition =
          lengthGreaterThanEqual(childEndOffset, positionLength);
      final bool childCanContainMatchingOrphan =
          child.missingOpeningBracketIds.intersects(openingBracketIds);
      // Visit only children that are after the cursor and may contain the
      // matching orphan
      if (childEndsAfterPosition && childCanContainMatchingOrphan) {
        nodesToVisit.add((node: child, offset: childOffset));
      }
      childOffset = childEndOffset;
    }
  }
  return false;
}

/// 1:1: `function getFirstBracketBefore`.
IFoundBracket? _getFirstBracketBefore(AstNode node, Length nodeOffsetStart,
    Length nodeOffsetEnd, Length position) {
  if (node.kind == AstNodeKind.List || node.kind == AstNodeKind.Pair) {
    final List<({Length nodeOffsetStart, Length nodeOffsetEnd})> lengths =
        <({Length nodeOffsetStart, Length nodeOffsetEnd})>[];
    for (final AstNode child in node.children) {
      nodeOffsetEnd = lengthAdd(nodeOffsetStart, child.length);
      lengths.add(
          (nodeOffsetStart: nodeOffsetStart, nodeOffsetEnd: nodeOffsetEnd));
      nodeOffsetStart = nodeOffsetEnd;
    }
    for (int i = lengths.length - 1; i >= 0; i--) {
      final ({Length nodeOffsetStart, Length nodeOffsetEnd}) entry = lengths[i];
      if (lengthLessThan(entry.nodeOffsetStart, position)) {
        final IFoundBracket? result = _getFirstBracketBefore(node.children[i],
            entry.nodeOffsetStart, entry.nodeOffsetEnd, position);
        if (result != null) {
          return result;
        }
      }
    }
    return null;
  } else if (node.kind == AstNodeKind.UnexpectedClosingBracket) {
    return null;
  } else if (node.kind == AstNodeKind.Bracket) {
    final Range range = lengthsToRange(nodeOffsetStart, nodeOffsetEnd);
    return IFoundBracket(range, (node as BracketAstNode).bracketInfo);
  }
  return null;
}

/// 1:1: `function getFirstBracketAfter`.
IFoundBracket? _getFirstBracketAfter(AstNode node, Length nodeOffsetStart,
    Length nodeOffsetEnd, Length position) {
  if (node.kind == AstNodeKind.List || node.kind == AstNodeKind.Pair) {
    for (final AstNode child in node.children) {
      nodeOffsetEnd = lengthAdd(nodeOffsetStart, child.length);
      if (lengthLessThan(position, nodeOffsetEnd)) {
        final IFoundBracket? result = _getFirstBracketAfter(
            child, nodeOffsetStart, nodeOffsetEnd, position);
        if (result != null) {
          return result;
        }
      }
      nodeOffsetStart = nodeOffsetEnd;
    }
    return null;
  } else if (node.kind == AstNodeKind.UnexpectedClosingBracket) {
    return null;
  } else if (node.kind == AstNodeKind.Bracket) {
    final Range range = lengthsToRange(nodeOffsetStart, nodeOffsetEnd);
    return IFoundBracket(range, (node as BracketAstNode).bracketInfo);
  }
  return null;
}

/// 1:1: `function collectBrackets`.
bool _collectBrackets(
  AstNode node,
  Length nodeOffsetStart,
  Length nodeOffsetEnd,
  Length startOffset,
  Length endOffset,
  bool Function(BracketInfo item) push,
  int level,
  int nestingLevelOfEqualBracketType,
  Map<String, int> levelPerBracketType,
  bool onlyColorizedBrackets, [
  bool parentPairIsIncomplete = false,
]) {
  if (level > 200) {
    return true;
  }

  whileLoop:
  while (true) {
    switch (node.kind) {
      case AstNodeKind.List:
        {
          final int childCount = node.childrenLength;
          for (int i = 0; i < childCount; i++) {
            final AstNode? child = node.getChild(i);
            if (child == null) {
              continue;
            }
            nodeOffsetEnd = lengthAdd(nodeOffsetStart, child.length);
            if (lengthLessThanEqual(nodeOffsetStart, endOffset) &&
                lengthGreaterThanEqual(nodeOffsetEnd, startOffset)) {
              final bool childEndsAfterEnd =
                  lengthGreaterThanEqual(nodeOffsetEnd, endOffset);
              if (childEndsAfterEnd) {
                // No child after this child in the requested window, don't
                // recurse
                node = child;
                continue whileLoop;
              }

              final bool shouldContinue = _collectBrackets(
                  child,
                  nodeOffsetStart,
                  nodeOffsetEnd,
                  startOffset,
                  endOffset,
                  push,
                  level,
                  0,
                  levelPerBracketType,
                  onlyColorizedBrackets);
              if (!shouldContinue) {
                return false;
              }
            }
            nodeOffsetStart = nodeOffsetEnd;
          }
          return true;
        }

      case AstNodeKind.Pair:
        {
          final PairAstNode pair = node as PairAstNode;
          final BracketAstNode? closingBracket = pair.closingBracket;
          final bool colorize = !onlyColorizedBrackets ||
              closingBracket == null ||
              (closingBracket.bracketInfo as ClosingBracketKind)
                  .closesColorized(
                      pair.openingBracket.bracketInfo as OpeningBracketKind);

          int levelPerBracket = 0;
          int? existing = levelPerBracketType[pair.openingBracket.text];
          if (existing == null) {
            existing = 0;
          }
          levelPerBracket = existing;
          if (colorize) {
            existing++;
            levelPerBracketType[pair.openingBracket.text] = existing;
          }

          final int childCount = node.childrenLength;
          for (int i = 0; i < childCount; i++) {
            final AstNode? child = node.getChild(i);
            if (child == null) {
              continue;
            }
            nodeOffsetEnd = lengthAdd(nodeOffsetStart, child.length);
            if (lengthLessThanEqual(nodeOffsetStart, endOffset) &&
                lengthGreaterThanEqual(nodeOffsetEnd, startOffset)) {
              final bool childEndsAfterEnd =
                  lengthGreaterThanEqual(nodeOffsetEnd, endOffset);
              if (childEndsAfterEnd && child.kind != AstNodeKind.Bracket) {
                // No child after this child in the requested window, don't
                // recurse
                // Don't do this for brackets because of unclosed/unopened
                // brackets
                node = child;
                if (colorize) {
                  level++;
                  nestingLevelOfEqualBracketType = levelPerBracket + 1;
                } else {
                  nestingLevelOfEqualBracketType = levelPerBracket;
                }
                continue whileLoop;
              }

              if (colorize ||
                  child.kind != AstNodeKind.Bracket ||
                  pair.closingBracket == null) {
                final bool shouldContinue = _collectBrackets(
                    child,
                    nodeOffsetStart,
                    nodeOffsetEnd,
                    startOffset,
                    endOffset,
                    push,
                    colorize ? level + 1 : level,
                    colorize ? levelPerBracket + 1 : levelPerBracket,
                    levelPerBracketType,
                    onlyColorizedBrackets,
                    pair.closingBracket == null);
                if (!shouldContinue) {
                  return false;
                }
              }
            }
            nodeOffsetStart = nodeOffsetEnd;
          }

          levelPerBracketType[pair.openingBracket.text] = levelPerBracket;

          return true;
        }

      case AstNodeKind.UnexpectedClosingBracket:
        {
          final Range range = lengthsToRange(nodeOffsetStart, nodeOffsetEnd);
          return push(BracketInfo(range, level - 1, 0, true));
        }

      case AstNodeKind.Bracket:
        {
          final Range range = lengthsToRange(nodeOffsetStart, nodeOffsetEnd);
          return push(BracketInfo(range, level - 1,
              nestingLevelOfEqualBracketType - 1, parentPairIsIncomplete));
        }

      case AstNodeKind.Text:
        return true;
    }
  }
}

/// 1:1: `class _CollectBracketPairsContext`.
class _CollectBracketPairsContext {
  _CollectBracketPairsContext(
    this.push,
    this.includeMinIndentation,
    this.textModel,
  );

  final bool Function(BracketPairWithMinIndentationInfo item) push;
  final bool includeMinIndentation;
  final BracketPairsTreeTextModel textModel;
}

/// Wraps the real [PairAstNode] into the carrier consumed by
/// [BracketPairWithMinIndentationInfo].
PairAstNodeForBracketInfo _toBracketPairNode(PairAstNode node) {
  return PairAstNodeForBracketInfo(
    BracketAstNodeInfoForBracketPairs(node.openingBracket.bracketInfo),
    node.closingBracket == null
        ? null
        : BracketAstNodeInfoForBracketPairs(node.closingBracket!.bracketInfo),
  );
}

/// 1:1: `function collectBracketPairs`.
bool _collectBracketPairs(
  AstNode node,
  Length nodeOffsetStart,
  Length nodeOffsetEnd,
  Length startOffset,
  Length endOffset,
  _CollectBracketPairsContext context,
  int level,
  Map<String, int> levelPerBracketType,
) {
  if (level > 200) {
    return true;
  }

  bool shouldContinue = true;

  if (node.kind == AstNodeKind.Pair) {
    final PairAstNode pair = node as PairAstNode;
    int levelPerBracket = 0;
    int? existing = levelPerBracketType[pair.openingBracket.text];
    if (existing == null) {
      existing = 0;
    }
    levelPerBracket = existing;
    existing++;
    levelPerBracketType[pair.openingBracket.text] = existing;

    final Length openingBracketEnd =
        lengthAdd(nodeOffsetStart, pair.openingBracket.length);
    int minIndentation = -1;
    if (context.includeMinIndentation) {
      minIndentation = pair.computeMinIndentation(nodeOffsetStart, context.textModel);
    }

    shouldContinue = context.push(BracketPairWithMinIndentationInfo(
      lengthsToRange(nodeOffsetStart, nodeOffsetEnd),
      lengthsToRange(nodeOffsetStart, openingBracketEnd),
      pair.closingBracket != null
          ? lengthsToRange(
              lengthAdd(openingBracketEnd, pair.child?.length ?? lengthZero),
              nodeOffsetEnd)
          : null,
      level,
      levelPerBracket,
      _toBracketPairNode(pair),
      minIndentation,
    ));

    nodeOffsetStart = openingBracketEnd;
    if (shouldContinue && pair.child != null) {
      final AstNode child = pair.child!;
      nodeOffsetEnd = lengthAdd(nodeOffsetStart, child.length);
      if (lengthLessThanEqual(nodeOffsetStart, endOffset) &&
          lengthGreaterThanEqual(nodeOffsetEnd, startOffset)) {
        shouldContinue = _collectBracketPairs(
          child,
          nodeOffsetStart,
          nodeOffsetEnd,
          startOffset,
          endOffset,
          context,
          level + 1,
          levelPerBracketType,
        );
        if (!shouldContinue) {
          return false;
        }
      }
    }

    levelPerBracketType[pair.openingBracket.text] = levelPerBracket;
  } else {
    Length curOffset = nodeOffsetStart;
    for (final AstNode child in node.children) {
      final Length childOffset = curOffset;
      curOffset = lengthAdd(curOffset, child.length);

      if (lengthLessThanEqual(childOffset, endOffset) &&
          lengthLessThanEqual(startOffset, curOffset)) {
        shouldContinue = _collectBracketPairs(
          child,
          childOffset,
          curOffset,
          startOffset,
          endOffset,
          context,
          level,
          levelPerBracketType,
        );
        if (!shouldContinue) {
          return false;
        }
      }
    }
  }
  return shouldContinue;
}