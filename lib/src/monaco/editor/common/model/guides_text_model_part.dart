// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/guidesTextModelPart.ts (602 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations: `TextModel` is narrowed to [GuidesTextModelCarrier] — the
// members guidesTextModelPart reads/calls. `ILanguageConfigurationService`
// is narrowed to the members used here. `BracketPairWithMinIndentationInfo`
// uses the carrier from textModelBracketPairs.dart. The `TextModelPart` base
// class (assertNotDisposed) is the ported class from model/textModelPart.dart.
// ---------------------------------------------------------------------------

import 'dart:math' as math;

import '../../../base/common/arrays.dart' show CallbackIterable;
import '../../../base/common/arrays_find.dart' as arraysFind show findLast;
import '../../../base/common/errors.dart' show BugIndicatingError;
import '../../../base/common/strings.dart' as strings
    show firstNonWhitespaceIndex;
import '../core/cursor_columns.dart' show CursorColumns;
import '../core/position.dart' show Position;
import '../core/range.dart' show Range;
import '../languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        ResolvedLanguageConfiguration;
import '../text_model_bracket_pairs.dart'
    show
        BracketPairInfo,
        BracketPairWithMinIndentationInfo,
        IBracketPairsTextModelPart;
import '../text_model_guides.dart'
    show
        BracketGuideOptions,
        HorizontalGuidesState,
        IActiveIndentGuideInfo,
        IndentGuide,
        IndentGuideHorizontalLine;
import './text_model_part.dart' show TextModelPart;
import './utils.dart' show computeIndentLevel;

/// 1:1: narrowed `TextModel` — the members guidesTextModelPart reads.
abstract class GuidesTextModelCarrier {
  String getLineContent(int lineNumber);
  int getLineCount();
  int getLineMaxColumn(int lineNumber);
  String getLanguageId();
  int get tabSize;
  int get indentSize;
  bool get bracketPairIndependentColorPoolPerBracketType;
  IBracketPairsTextModelPart get bracketPairs;
}

/// 1:1: narrowed `ILanguageConfigurationService`.
abstract class LanguageConfigServiceForGuides {
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId);
}

/// 1:1: `export class GuidesTextModelPart extends TextModelPart implements
/// IGuidesTextModelPart`.
class GuidesTextModelPart extends TextModelPart {
  final GuidesTextModelCarrier textModel;
  final LanguageConfigServiceForGuides languageConfigurationService;

  GuidesTextModelPart(this.textModel, this.languageConfigurationService) {
    // 1:1: `super()` — the ported TextModelPart ctor handles Disposable setup.
  }

  ResolvedLanguageConfiguration _getLanguageConfiguration(String languageId) {
    return languageConfigurationService.getLanguageConfiguration(languageId);
  }

  int _computeIndentLevel(int lineIndex) {
    return computeIndentLevel(
        textModel.getLineContent(lineIndex + 1), textModel.tabSize);
  }

  /// 1:1: `getActiveIndentGuide`.
  IActiveIndentGuideInfo getActiveIndentGuide(
      int lineNumber, int minLineNumber, int maxLineNumber) {
    assertNotDisposed();
    final int lineCount = textModel.getLineCount();

    if (lineNumber < 1 || lineNumber > lineCount) {
      throw BugIndicatingError('Illegal value for lineNumber');
    }

    final foldingRules =
        _getLanguageConfiguration(textModel.getLanguageId()).foldingRules;
    final bool offSide = foldingRules.offSide == true;

    int up_aboveContentLineIndex =
        -2; /* -2 is a marker for not having computed it */
    int up_aboveContentLineIndent = -1;
    int up_belowContentLineIndex =
        -2; /* -2 is a marker for not having computed it */
    int up_belowContentLineIndent = -1;

    void up_resolveIndents(int lineNumber) {
      if (up_aboveContentLineIndex != -1 &&
          (up_aboveContentLineIndex == -2 ||
              up_aboveContentLineIndex > lineNumber - 1)) {
        up_aboveContentLineIndex = -1;
        up_aboveContentLineIndent = -1;

        // must find previous line with content
        for (int lineIndex = lineNumber - 2; lineIndex >= 0; lineIndex--) {
          final int indent = _computeIndentLevel(lineIndex);
          if (indent >= 0) {
            up_aboveContentLineIndex = lineIndex;
            up_aboveContentLineIndent = indent;
            break;
          }
        }
      }

      if (up_belowContentLineIndex == -2) {
        up_belowContentLineIndex = -1;
        up_belowContentLineIndent = -1;

        // must find next line with content
        for (int lineIndex = lineNumber; lineIndex < lineCount; lineIndex++) {
          final int indent = _computeIndentLevel(lineIndex);
          if (indent >= 0) {
            up_belowContentLineIndex = lineIndex;
            up_belowContentLineIndent = indent;
            break;
          }
        }
      }
    }

    int down_aboveContentLineIndex =
        -2; /* -2 is a marker for not having computed it */
    int down_aboveContentLineIndent = -1;
    int down_belowContentLineIndex =
        -2; /* -2 is a marker for not having computed it */
    int down_belowContentLineIndent = -1;

    void down_resolveIndents(int lineNumber) {
      if (down_aboveContentLineIndex == -2) {
        down_aboveContentLineIndex = -1;
        down_aboveContentLineIndent = -1;

        // must find previous line with content
        for (int lineIndex = lineNumber - 2; lineIndex >= 0; lineIndex--) {
          final int indent = _computeIndentLevel(lineIndex);
          if (indent >= 0) {
            down_aboveContentLineIndex = lineIndex;
            down_aboveContentLineIndent = indent;
            break;
          }
        }
      }

      if (down_belowContentLineIndex != -1 &&
          (down_belowContentLineIndex == -2 ||
              down_belowContentLineIndex < lineNumber - 1)) {
        down_belowContentLineIndex = -1;
        down_belowContentLineIndent = -1;

        // must find next line with content
        for (int lineIndex = lineNumber; lineIndex < lineCount; lineIndex++) {
          final int indent = _computeIndentLevel(lineIndex);
          if (indent >= 0) {
            down_belowContentLineIndex = lineIndex;
            down_belowContentLineIndent = indent;
            break;
          }
        }
      }
    }

    int startLineNumber = 0;
    bool goUp = true;
    int endLineNumber = 0;
    bool goDown = true;
    int indent = 0;

    int initialIndent = 0;

    for (int distance = 0; goUp || goDown; distance++) {
      final int upLineNumber = lineNumber - distance;
      final int downLineNumber = lineNumber + distance;

      if (distance > 1 && (upLineNumber < 1 || upLineNumber < minLineNumber)) {
        goUp = false;
      }
      if (distance > 1 &&
          (downLineNumber > lineCount || downLineNumber > maxLineNumber)) {
        goDown = false;
      }
      if (distance > 50000) {
        // stop processing
        goUp = false;
        goDown = false;
      }

      int upLineIndentLevel = -1;
      if (goUp && upLineNumber >= 1) {
        // compute indent level going up
        final int currentIndent = _computeIndentLevel(upLineNumber - 1);
        if (currentIndent >= 0) {
          // This line has content (besides whitespace)
          // Use the line's indent
          up_belowContentLineIndex = upLineNumber - 1;
          up_belowContentLineIndent = currentIndent;
          upLineIndentLevel =
              (currentIndent / textModel.indentSize).ceil();
        } else {
          up_resolveIndents(upLineNumber);
          upLineIndentLevel = _getIndentLevelForWhitespaceLine(
              offSide, up_aboveContentLineIndent, up_belowContentLineIndent);
        }
      }

      int downLineIndentLevel = -1;
      if (goDown && downLineNumber <= lineCount) {
        // compute indent level going down
        final int currentIndent = _computeIndentLevel(downLineNumber - 1);
        if (currentIndent >= 0) {
          // This line has content (besides whitespace)
          // Use the line's indent
          down_aboveContentLineIndex = downLineNumber - 1;
          down_aboveContentLineIndent = currentIndent;
          downLineIndentLevel =
              (currentIndent / textModel.indentSize).ceil();
        } else {
          down_resolveIndents(downLineNumber);
          downLineIndentLevel = _getIndentLevelForWhitespaceLine(
              offSide, down_aboveContentLineIndent, down_belowContentLineIndent);
        }
      }

      if (distance == 0) {
        initialIndent = upLineIndentLevel;
        continue;
      }

      if (distance == 1) {
        if (downLineNumber <= lineCount &&
            downLineIndentLevel >= 0 &&
            initialIndent + 1 == downLineIndentLevel) {
          // This is the beginning of a scope, we have special handling here,
          // since we want the child scope indent to be active, not the parent
          // scope
          goUp = false;
          startLineNumber = downLineNumber;
          endLineNumber = downLineNumber;
          indent = downLineIndentLevel;
          continue;
        }

        if (upLineNumber >= 1 &&
            upLineIndentLevel >= 0 &&
            upLineIndentLevel - 1 == initialIndent) {
          // This is the end of a scope, just like above
          goDown = false;
          startLineNumber = upLineNumber;
          endLineNumber = upLineNumber;
          indent = upLineIndentLevel;
          continue;
        }

        startLineNumber = lineNumber;
        endLineNumber = lineNumber;
        indent = initialIndent;
        if (indent == 0) {
          // No need to continue
          return IActiveIndentGuideInfo(
              startLineNumber: startLineNumber,
              endLineNumber: endLineNumber,
              indent: indent);
        }
      }

      if (goUp) {
        if (upLineIndentLevel >= indent) {
          startLineNumber = upLineNumber;
        } else {
          goUp = false;
        }
      }
      if (goDown) {
        if (downLineIndentLevel >= indent) {
          endLineNumber = downLineNumber;
        } else {
          goDown = false;
        }
      }
    }

    return IActiveIndentGuideInfo(
        startLineNumber: startLineNumber,
        endLineNumber: endLineNumber,
        indent: indent);
  }

  /// 1:1: `getLinesBracketGuides`.
  List<List<IndentGuide>> getLinesBracketGuides(
      int startLineNumber,
      int endLineNumber,
      Position? activePosition,
      BracketGuideOptions options) {
    final List<List<IndentGuide>> result = <List<IndentGuide>>[];
    for (int lineNumber = startLineNumber;
        lineNumber <= endLineNumber;
        lineNumber++) {
      result.add(<IndentGuide>[]);
    }

    // If requested, this could be made configurable.
    const bool includeSingleLinePairs = true;

    final CallbackIterable<BracketPairWithMinIndentationInfo> bracketPairsIter =
        textModel.bracketPairs.getBracketPairsInRangeWithMinIndentation(
            Range(startLineNumber, 1, endLineNumber,
                textModel.getLineMaxColumn(endLineNumber)));
    final List<BracketPairWithMinIndentationInfo> bracketPairs =
        bracketPairsIter.toArray();

    Range? activeBracketPairRange;
    if (activePosition != null && bracketPairs.isNotEmpty) {
      // 1:1: TS uses the union — Dart uses base type for the mixed ternary.
      final List<BracketPairInfo> bracketsContainingActivePosition =
          (startLineNumber <= activePosition.lineNumber &&
                  activePosition.lineNumber <= endLineNumber
              // We don't need to query the brackets again if the cursor is in
              // the viewport
              ? bracketPairs.cast<BracketPairInfo>().toList()
              : textModel.bracketPairs
                  .getBracketPairsInRange(
                      Range.fromPositions(activePosition))
                  .toArray())
              .where((bp) => Range.strictContainsPositionStatic(bp.range, activePosition))
              .toList();

      final BracketPairWithMinIndentationInfo? found = arraysFind.findLast(
          bracketsContainingActivePosition.cast<BracketPairWithMinIndentationInfo>().toList(),
          (BracketPairInfo i, int _) =>
              includeSingleLinePairs ||
              i.range.startLineNumber != i.range.endLineNumber);
      activeBracketPairRange = found?.range;
    }

    final bool independentColorPoolPerBracketType =
        textModel.bracketPairIndependentColorPoolPerBracketType;
    final BracketPairGuidesClassNames colorProvider = BracketPairGuidesClassNames();

    for (final BracketPairWithMinIndentationInfo pair in bracketPairs) {
      if (pair.closingBracketRange == null) {
        continue;
      }

      final bool isActive = activeBracketPairRange != null &&
          pair.range.equalsRange(activeBracketPairRange);

      if (!isActive && !options.includeInactive) {
        continue;
      }

      final String className = colorProvider.getInlineClassName(
              pair.nestingLevel,
              pair.nestingLevelOfEqualBracketType,
              independentColorPoolPerBracketType) +
          (options.highlightActive && isActive
              ? ' ${colorProvider.activeClassName}'
              : '');

      final Position start = pair.openingBracketRange.getStartPosition();
      final Position end = pair.closingBracketRange!.getStartPosition();

      final bool horizontalGuides =
          options.horizontalGuides == HorizontalGuidesState.Enabled ||
              (options.horizontalGuides == HorizontalGuidesState.EnabledForActive &&
                  isActive);

      if (pair.range.startLineNumber == pair.range.endLineNumber) {
        if (includeSingleLinePairs && horizontalGuides) {
          result[pair.range.startLineNumber - startLineNumber].add(IndentGuide(
              -1,
              pair.openingBracketRange.getEndPosition().column,
              className,
              IndentGuideHorizontalLine(false, end.column),
              -1,
              -1));
        }
        continue;
      }

      final int endVisibleColumn = _getVisibleColumnFromPosition(end);
      final int startVisibleColumn = _getVisibleColumnFromPosition(
          pair.openingBracketRange.getStartPosition());
      final int guideVisibleColumn = math.min(startVisibleColumn,
          math.min(endVisibleColumn, pair.minVisibleColumnIndentation + 1));

      bool renderHorizontalEndLineAtTheBottom = false;

      final int firstNonWsIndex = strings.firstNonWhitespaceIndex(
          textModel.getLineContent(pair.closingBracketRange!.startLineNumber));
      final bool hasTextBeforeClosingBracket =
          firstNonWsIndex < pair.closingBracketRange!.startColumn - 1;
      if (hasTextBeforeClosingBracket) {
        renderHorizontalEndLineAtTheBottom = true;
      }

      final int visibleGuideStartLineNumber =
          math.max(start.lineNumber, startLineNumber);
      final int visibleGuideEndLineNumber =
          math.min(end.lineNumber, endLineNumber);

      final int offset = renderHorizontalEndLineAtTheBottom ? 1 : 0;

      for (int l = visibleGuideStartLineNumber;
          l < visibleGuideEndLineNumber + offset;
          l++) {
        result[l - startLineNumber].add(IndentGuide(
            guideVisibleColumn,
            -1,
            className,
            null,
            l == start.lineNumber ? start.column : -1,
            l == end.lineNumber ? end.column : -1));
      }

      if (horizontalGuides) {
        if (start.lineNumber >= startLineNumber &&
            startVisibleColumn > guideVisibleColumn) {
          result[start.lineNumber - startLineNumber].add(IndentGuide(
              guideVisibleColumn,
              -1,
              className,
              IndentGuideHorizontalLine(false, start.column),
              -1,
              -1));
        }

        if (end.lineNumber <= endLineNumber &&
            endVisibleColumn > guideVisibleColumn) {
          result[end.lineNumber - startLineNumber].add(IndentGuide(
              guideVisibleColumn,
              -1,
              className,
              IndentGuideHorizontalLine(!renderHorizontalEndLineAtTheBottom, end.column),
              -1,
              -1));
        }
      }
    }

    for (final List<IndentGuide> guides in result) {
      guides.sort((IndentGuide a, IndentGuide b) =>
          a.visibleColumn - b.visibleColumn);
    }

    return result;
  }

  int _getVisibleColumnFromPosition(Position position) {
    return CursorColumns.visibleColumnFromColumn(
            textModel.getLineContent(position.lineNumber),
            position.column,
            textModel.tabSize) +
        1;
  }

  /// 1:1: `getLinesIndentGuides`.
  List<int> getLinesIndentGuides(int startLineNumber, int endLineNumber) {
    assertNotDisposed();
    final int lineCount = textModel.getLineCount();

    if (startLineNumber < 1 || startLineNumber > lineCount) {
      throw StateError('Illegal value for startLineNumber');
    }
    if (endLineNumber < 1 || endLineNumber > lineCount) {
      throw StateError('Illegal value for endLineNumber');
    }

    final int indentSize = textModel.indentSize;
    final foldingRules =
        _getLanguageConfiguration(textModel.getLanguageId()).foldingRules;
    final bool offSide = foldingRules.offSide == true;

    final List<int> result =
        List<int>.filled(endLineNumber - startLineNumber + 1, 0);

    int aboveContentLineIndex =
        -2; /* -2 is a marker for not having computed it */
    int aboveContentLineIndent = -1;

    int belowContentLineIndex =
        -2; /* -2 is a marker for not having computed it */
    int belowContentLineIndent = -1;

    for (int lineNumber = startLineNumber;
        lineNumber <= endLineNumber;
        lineNumber++) {
      final int resultIndex = lineNumber - startLineNumber;

      final int currentIndent = _computeIndentLevel(lineNumber - 1);
      if (currentIndent >= 0) {
        // This line has content (besides whitespace)
        // Use the line's indent
        aboveContentLineIndex = lineNumber - 1;
        aboveContentLineIndent = currentIndent;
        result[resultIndex] = (currentIndent / indentSize).ceil();
        continue;
      }

      if (aboveContentLineIndex == -2) {
        aboveContentLineIndex = -1;
        aboveContentLineIndent = -1;

        // must find previous line with content
        for (int lineIndex = lineNumber - 2; lineIndex >= 0; lineIndex--) {
          final int indent = _computeIndentLevel(lineIndex);
          if (indent >= 0) {
            aboveContentLineIndex = lineIndex;
            aboveContentLineIndent = indent;
            break;
          }
        }
      }

      if (belowContentLineIndex != -1 &&
          (belowContentLineIndex == -2 ||
              belowContentLineIndex < lineNumber - 1)) {
        belowContentLineIndex = -1;
        belowContentLineIndent = -1;

        // must find next line with content
        for (int lineIndex = lineNumber; lineIndex < lineCount; lineIndex++) {
          final int indent = _computeIndentLevel(lineIndex);
          if (indent >= 0) {
            belowContentLineIndex = lineIndex;
            belowContentLineIndent = indent;
            break;
          }
        }
      }

      result[resultIndex] = _getIndentLevelForWhitespaceLine(
          offSide, aboveContentLineIndent, belowContentLineIndent);
    }
    return result;
  }

  int _getIndentLevelForWhitespaceLine(bool offSide,
      int aboveContentLineIndent, int belowContentLineIndent) {
    final int indentSize = textModel.indentSize;

    if (aboveContentLineIndent == -1 || belowContentLineIndent == -1) {
      // At the top or bottom of the file
      return 0;
    } else if (aboveContentLineIndent < belowContentLineIndent) {
      // we are inside the region above
      return 1 + (aboveContentLineIndent / indentSize).floor();
    } else if (aboveContentLineIndent == belowContentLineIndent) {
      // we are in between two regions
      return (belowContentLineIndent / indentSize).ceil();
    } else {
      if (offSide) {
        // same level as region below
        return (belowContentLineIndent / indentSize).ceil();
      } else {
        // we are inside the region that ends below
        return 1 + (belowContentLineIndent / indentSize).floor();
      }
    }
  }
}

/// 1:1: `export class BracketPairGuidesClassNames`.
class BracketPairGuidesClassNames {
  final String activeClassName = 'indent-active';

  String getInlineClassName(int nestingLevel,
      int nestingLevelOfEqualBracketType, bool independentColorPoolPerBracketType) {
    return getInlineClassNameOfLevel(independentColorPoolPerBracketType
        ? nestingLevelOfEqualBracketType
        : nestingLevel);
  }

  String getInlineClassNameOfLevel(int level) {
    // To support a dynamic amount of colors up to 6 colors,
    // we use a number that is a lcm of all numbers from 1 to 6.
    return 'bracket-indent-guide lvl-${level % 30}';
  }
}
