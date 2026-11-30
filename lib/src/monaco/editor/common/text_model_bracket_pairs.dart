// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/textModelBracketPairs.ts (130 lines).
// Translated 1:1.
//
// Adaptations: `PairAstNode` (bracketPairsTree/ast.ts, pending) is a local
// carrier exposing the two bracketInfo members read by the info classes.
// ---------------------------------------------------------------------------

import '../../base/common/arrays.dart' show CallbackIterable;
import '../../base/common/event.dart' show Event;
import './core/position.dart' show IPosition;
import './core/range.dart' show IRange, Range;
import './languages/supports/language_brackets_configuration.dart'
    show ClosingBracketKind, OpeningBracketKind;

/// 1:1: `interface IBracketPairsTextModelPart`.
abstract class IBracketPairsTextModelPart {
  Event<void> get onDidChange;

  CallbackIterable<BracketPairInfo> getBracketPairsInRange(IRange range);

  CallbackIterable<BracketPairWithMinIndentationInfo>
      getBracketPairsInRangeWithMinIndentation(IRange range);

  CallbackIterable<BracketInfo> getBracketsInRange(IRange range,
      [bool? onlyColorizedBrackets]);

  bool hasUnmatchedClosingBracketAfter(IPosition position, String openingBracket);

  Range? findMatchingBracketUp(String bracket, IPosition position,
      [int? maxDuration]);

  IFoundBracket? findPrevBracket(IPosition position);
  IFoundBracket? findNextBracket(IPosition position);

  List<Range>? findEnclosingBrackets(IPosition position, [int? maxDuration]);
  List<Range>? matchBracket(IPosition position, [int? maxDuration]);
}

/// 1:1: `interface IFoundBracket`.
class IFoundBracket {
  IFoundBracket(this.range, this.bracketInfo);
  final Range range;
  final Object bracketInfo;
}

/// 1:1: `PairAstNode` carrier.
class PairAstNodeForBracketInfo {
  PairAstNodeForBracketInfo(this.openingBracket, [this.closingBracket]);

  final BracketAstNodeInfoForBracketPairs openingBracket;
  final BracketAstNodeInfoForBracketPairs? closingBracket;
}

class BracketAstNodeInfoForBracketPairs {
  BracketAstNodeInfoForBracketPairs(this.bracketInfo);
  final Object bracketInfo;
}

/// 1:1: `export class BracketInfo`.
class BracketInfo {
  BracketInfo(
    this.range,
    this.nestingLevel,
    this.nestingLevelOfEqualBracketType,
    this.isInvalid,
  );

  final Range range;
  final int nestingLevel;
  final int nestingLevelOfEqualBracketType;
  final bool isInvalid;
}

/// 1:1: `export class BracketPairInfo`.
class BracketPairInfo {
  BracketPairInfo(
    this.range,
    this.openingBracketRange,
    this.closingBracketRange,
    this.nestingLevel,
    this.nestingLevelOfEqualBracketType,
    this._bracketPairNode,
  );

  final Range range;
  final Range openingBracketRange;
  final Range? closingBracketRange;
  final int nestingLevel;
  final int nestingLevelOfEqualBracketType;
  final PairAstNodeForBracketInfo _bracketPairNode;

  /// 1:1: `openingBracketInfo`.
  OpeningBracketKind get openingBracketInfo =>
      _bracketPairNode.openingBracket.bracketInfo as OpeningBracketKind;

  /// 1:1: `closingBracketInfo`.
  ClosingBracketKind? get closingBracketInfo {
    final BracketAstNodeInfoForBracketPairs? closing = _bracketPairNode.closingBracket;
    return closing == null ? null : closing.bracketInfo as ClosingBracketKind;
  }
}

/// 1:1: `export class BracketPairWithMinIndentationInfo`.
class BracketPairWithMinIndentationInfo extends BracketPairInfo {
  BracketPairWithMinIndentationInfo(
    Range range,
    Range openingBracketRange,
    Range? closingBracketRange,
    int nestingLevel,
    int nestingLevelOfEqualBracketType,
    PairAstNodeForBracketInfo bracketPairNode,
    this.minVisibleColumnIndentation,
  ) : super(
          range,
          openingBracketRange,
          closingBracketRange,
          nestingLevel,
          nestingLevelOfEqualBracketType,
          bracketPairNode,
        );

  final int minVisibleColumnIndentation;
}
