// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/viewLayout/viewLineRenderer.ts @bfbf12b
// (1267 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - `const enum` -> class + static const int.
//   - `Uint32Array` -> `Uint32List`; bit ops preserve JS `>>> 0` via `& 0xFFFFFFFF`.
//   - `nls.localize` takes an args list in the Dart port.
// ---------------------------------------------------------------------------

import 'dart:typed_data' show Uint32List;

import '../../../base/common/char_code.dart' show CharCode;
import '../../../base/common/strings.dart' as strings;
import '../../../nls.dart' show localize;
import '../core/ranges/offset_range.dart' show OffsetRange;
import '../core/string_builder.dart' show StringBuilder;
import '../model.dart' show TextDirection;
import '../tokens/line_tokens.dart' show IViewLineTokens;
import '../viewModel/inline_decorations.dart' show InlineDecorationType;
import '../viewLayout/line_decorations.dart'
    show DecorationSegment, LineDecoration, LineDecorationsNormalizer;
import '../viewLayout/line_part.dart' show LinePart, LinePartMetadata;

/// 1:1: `export const enum RenderWhitespace`
class RenderWhitespace {
  const RenderWhitespace._();

  static const int None = 0;
  static const int Boundary = 1;
  static const int Selection = 2;
  static const int Trailing = 3;
  static const int All = 4;
}

/// 1:1: `interface IRenderLineInputOptions`
class IRenderLineInputOptions {
  IRenderLineInputOptions({
    required this.useMonospaceOptimizations,
    required this.canUseHalfwidthRightwardsArrow,
    required this.lineContent,
    required this.continuesWithWrappedLine,
    required this.isBasicASCII,
    required this.containsRTL,
    required this.fauxIndentLength,
    required this.lineTokens,
    required this.lineDecorations,
    required this.tabSize,
    required this.startVisibleColumn,
    required this.spaceWidth,
    required this.middotWidth,
    required this.wsmiddotWidth,
    required this.stopRenderingLineAfter,
    required this.renderWhitespace,
    required this.renderControlCharacters,
    required this.fontLigatures,
    required this.selectionsOnLine,
    required this.textDirection,
    required this.verticalScrollbarSize,
    required this.renderNewLineWhenEmpty,
    required this.useTwoCellFullwidthCharacters,
  });

  final bool useMonospaceOptimizations;
  final bool canUseHalfwidthRightwardsArrow;
  final String lineContent;
  final bool continuesWithWrappedLine;
  final bool isBasicASCII;
  final bool containsRTL;
  final int fauxIndentLength;
  final IViewLineTokens lineTokens;
  final List<LineDecoration> lineDecorations;
  final int tabSize;
  final int startVisibleColumn;
  final int spaceWidth;
  final int middotWidth;
  final int wsmiddotWidth;
  final int stopRenderingLineAfter;
  final String renderWhitespace;
  final bool renderControlCharacters;
  final bool fontLigatures;
  final List<OffsetRange>? selectionsOnLine;
  final int? textDirection;
  final int verticalScrollbarSize;
  final bool renderNewLineWhenEmpty;
  final bool useTwoCellFullwidthCharacters;
}

/// 1:1: `export class RenderLineInput`
class RenderLineInput {
  RenderLineInput(
    this.useMonospaceOptimizations,
    this.canUseHalfwidthRightwardsArrow,
    this.lineContent,
    this.continuesWithWrappedLine,
    this.isBasicASCII,
    this.containsRTL,
    this.fauxIndentLength,
    this.lineTokens,
    List<LineDecoration> lineDecorations,
    this.tabSize,
    this.startVisibleColumn,
    this.spaceWidth,
    int middotWidth,
    int wsmiddotWidth,
    this.stopRenderingLineAfter,
    String renderWhitespace,
    this.renderControlCharacters,
    this.fontLigatures,
    List<OffsetRange>? selectionsOnLine,
    this.textDirection,
    this.verticalScrollbarSize, [
    this.renderNewLineWhenEmpty = false,
    this.useTwoCellFullwidthCharacters = false,
  ]) {
    this.lineDecorations = List<LineDecoration>.from(lineDecorations)
      ..sort(LineDecoration.compare);
    this.renderWhitespace = _toRenderWhitespace(renderWhitespace);
    if (selectionsOnLine == null) {
      this.selectionsOnLine = null;
    } else {
      final List<OffsetRange> sorted = List<OffsetRange>.from(selectionsOnLine)
        ..sort((OffsetRange a, OffsetRange b) => a.start < b.start ? -1 : 1);
      this.selectionsOnLine = sorted;
    }

    final int wsmiddotDiff = (wsmiddotWidth - spaceWidth).abs();
    final int middotDiff = (middotWidth - spaceWidth).abs();
    if (wsmiddotDiff < middotDiff) {
      renderSpaceWidth = wsmiddotWidth;
      renderSpaceCharCode = 0x2E31; // U+2E31 - WORD SEPARATOR MIDDLE DOT
    } else {
      renderSpaceWidth = middotWidth;
      renderSpaceCharCode = 0xB7; // U+00B7 - MIDDLE DOT
    }
  }

  static int _toRenderWhitespace(String s) {
    switch (s) {
      case 'all':
        return RenderWhitespace.All;
      case 'boundary':
        return RenderWhitespace.Boundary;
      case 'selection':
        return RenderWhitespace.Selection;
      case 'trailing':
        return RenderWhitespace.Trailing;
      default:
        return RenderWhitespace.None;
    }
  }

  final bool useMonospaceOptimizations;
  final bool canUseHalfwidthRightwardsArrow;
  final String lineContent;
  final bool continuesWithWrappedLine;
  final bool isBasicASCII;
  final bool containsRTL;
  final int fauxIndentLength;
  final IViewLineTokens lineTokens;
  late final List<LineDecoration> lineDecorations;
  final int tabSize;
  final int startVisibleColumn;
  final int spaceWidth;
  late final int renderSpaceWidth;
  late final int renderSpaceCharCode;
  final int stopRenderingLineAfter;
  late final int renderWhitespace;
  final bool renderControlCharacters;
  final bool fontLigatures;
  late final List<OffsetRange>? selectionsOnLine;
  final bool renderNewLineWhenEmpty;
  final bool useTwoCellFullwidthCharacters;
  final int? textDirection;
  final int verticalScrollbarSize;

  bool get isLTR => !containsRTL && textDirection != TextDirection.RTL;

  bool _sameSelection(List<OffsetRange>? otherSelections) {
    if (selectionsOnLine == null) {
      return otherSelections == null;
    }
    if (otherSelections == null) {
      return false;
    }
    if (otherSelections.length != selectionsOnLine!.length) {
      return false;
    }
    for (int i = 0; i < selectionsOnLine!.length; i++) {
      if (!OffsetRange.equalsStatic(selectionsOnLine![i], otherSelections[i])) {
        return false;
      }
    }
    return true;
  }

  bool equals(RenderLineInput other) =>
      useMonospaceOptimizations == other.useMonospaceOptimizations &&
      canUseHalfwidthRightwardsArrow == other.canUseHalfwidthRightwardsArrow &&
      lineContent == other.lineContent &&
      continuesWithWrappedLine == other.continuesWithWrappedLine &&
      isBasicASCII == other.isBasicASCII &&
      containsRTL == other.containsRTL &&
      fauxIndentLength == other.fauxIndentLength &&
      tabSize == other.tabSize &&
      startVisibleColumn == other.startVisibleColumn &&
      spaceWidth == other.spaceWidth &&
      renderSpaceWidth == other.renderSpaceWidth &&
      renderSpaceCharCode == other.renderSpaceCharCode &&
      stopRenderingLineAfter == other.stopRenderingLineAfter &&
      renderWhitespace == other.renderWhitespace &&
      renderControlCharacters == other.renderControlCharacters &&
      fontLigatures == other.fontLigatures &&
      LineDecoration.equalsArr(lineDecorations, other.lineDecorations) &&
      lineTokens.equals(other.lineTokens) &&
      _sameSelection(other.selectionsOnLine) &&
      textDirection == other.textDirection &&
      verticalScrollbarSize == other.verticalScrollbarSize &&
      renderNewLineWhenEmpty == other.renderNewLineWhenEmpty &&
      useTwoCellFullwidthCharacters == other.useTwoCellFullwidthCharacters;
}

const int _PART_INDEX_MASK = 0xFFFF0000;
const int _CHAR_INDEX_MASK = 0x0000FFFF;
const int _CHAR_INDEX_OFFSET = 0;
const int _PART_INDEX_OFFSET = 16;

/// 1:1: `export class DomPosition`
class DomPosition {
  DomPosition(this.partIndex, this.charIndex);

  final int partIndex;
  final int charIndex;
}

/// 1:1: `export class CharacterMapping`
class CharacterMapping {
  CharacterMapping(int length, int partCount)
      : length = length,
        _data = Uint32List(length),
        _horizontalOffset = Uint32List(length);

  static int _getPartIndex(int partData) =>
      (partData & _PART_INDEX_MASK) >>> _PART_INDEX_OFFSET;

  static int _getCharIndex(int partData) =>
      (partData & _CHAR_INDEX_MASK) >>> _CHAR_INDEX_OFFSET;

  final int length;
  final Uint32List _data;
  final Uint32List _horizontalOffset;

  void setColumnInfo(int column, int partIndex, int charIndex,
      int horizontalOffset) {
    final int partData =
        (((partIndex << _PART_INDEX_OFFSET) | (charIndex << _CHAR_INDEX_OFFSET)) &
            0xFFFFFFFF) >>>
        0;
    _data[column - 1] = partData;
    _horizontalOffset[column - 1] = horizontalOffset;
  }

  int getHorizontalOffset(int column) {
    if (_horizontalOffset.length == 0) {
      // No characters on this line
      return 0;
    }
    return _horizontalOffset[column - 1];
  }

  int _charOffsetToPartData(int charOffset) {
    if (length == 0) {
      return 0;
    }
    if (charOffset < 0) {
      return _data[0];
    }
    if (charOffset >= length) {
      return _data[length - 1];
    }
    return _data[charOffset];
  }

  DomPosition getDomPosition(int column) {
    final int partData = _charOffsetToPartData(column - 1);
    return DomPosition(
        _getPartIndex(partData), _getCharIndex(partData));
  }

  int getColumn(DomPosition domPosition, int partLength) =>
      _partDataToCharOffset(
          domPosition.partIndex, partLength, domPosition.charIndex) +
      1;

  int _partDataToCharOffset(int partIndex, int partLength, int charIndex) {
    if (length == 0) {
      return 0;
    }

    final int searchEntry =
        (((partIndex << _PART_INDEX_OFFSET) | (charIndex << _CHAR_INDEX_OFFSET)) &
                0xFFFFFFFF) >>>
            0;

    int min = 0;
    int max = length - 1;
    while (min + 1 < max) {
      final int mid = ((min + max) >>> 1);
      final int midEntry = _data[mid];
      if (midEntry == searchEntry) {
        return mid;
      } else if (midEntry > searchEntry) {
        max = mid;
      } else {
        min = mid;
      }
    }

    if (min == max) {
      return min;
    }

    final int minEntry = _data[min];
    final int maxEntry = _data[max];

    if (minEntry == searchEntry) {
      return min;
    }
    if (maxEntry == searchEntry) {
      return max;
    }

    final int minPartIndex = _getPartIndex(minEntry);
    final int minCharIndex = _getCharIndex(minEntry);

    final int maxPartIndex = _getPartIndex(maxEntry);
    late final int maxCharIndex;

    if (minPartIndex != maxPartIndex) {
      // sitting between parts
      maxCharIndex = partLength;
    } else {
      maxCharIndex = _getCharIndex(maxEntry);
    }

    final int minEntryDistance = charIndex - minCharIndex;
    final int maxEntryDistance = maxCharIndex - charIndex;

    if (minEntryDistance <= maxEntryDistance) {
      return min;
    }
    return max;
  }

  List<List<int>> inflate() {
    final List<List<int>> result = <List<int>>[];
    for (int i = 0; i < length; i++) {
      final int partData = _data[i];
      result.add(<int>[
        _getPartIndex(partData),
        _getCharIndex(partData),
        _horizontalOffset[i],
      ]);
    }
    return result;
  }
}

/// 1:1: `export const enum ForeignElementType`
class ForeignElementType {
  const ForeignElementType._();

  static const int None = 0;
  static const int Before = 1;
  static const int After = 2;
}

/// 1:1: `export class RenderLineOutput`
class RenderLineOutput {
  RenderLineOutput(this.characterMapping, this.containsForeignElements);

  final CharacterMapping characterMapping;
  final int containsForeignElements;
}

/// 1:1: `export function renderViewLine`
RenderLineOutput renderViewLine(RenderLineInput input, StringBuilder sb) {
  if (input.lineContent.isEmpty) {
    if (input.lineDecorations.isNotEmpty) {
      // This line is empty, but it contains inline decorations
      sb.appendString('<span>');

      int beforeCount = 0;
      int afterCount = 0;
      int containsForeignElements = ForeignElementType.None;
      for (final LineDecoration lineDecoration in input.lineDecorations) {
        if (lineDecoration.type == InlineDecorationType.Before ||
            lineDecoration.type == InlineDecorationType.After ||
            lineDecoration.type == InlineDecorationType.WidthOnly) {
          sb.appendString('<span class="');
          sb.appendString(lineDecoration.className);
          sb.appendString('"></span>');

          if (lineDecoration.type == InlineDecorationType.After) {
            containsForeignElements |= ForeignElementType.After;
            afterCount++;
          } else {
            // Width only decorations sit before the character at their column.
            containsForeignElements |= ForeignElementType.Before;
            beforeCount++;
          }
        }
      }

      sb.appendString('</span>');

      final CharacterMapping characterMapping =
          CharacterMapping(1, beforeCount + afterCount);
      characterMapping.setColumnInfo(1, beforeCount, 0, 0);

      return RenderLineOutput(characterMapping, containsForeignElements);
    }

    // completely empty line
    if (input.renderNewLineWhenEmpty) {
      sb.appendString('<span><span>\n</span></span>');
    } else {
      sb.appendString('<span><span></span></span>');
    }
    return RenderLineOutput(CharacterMapping(0, 0), ForeignElementType.None);
  }

  return _renderLine(_resolveRenderLineInput(input), sb);
}

/// 1:1: `export class RenderLineOutput2`
class RenderLineOutput2 {
  RenderLineOutput2(
    this.characterMapping,
    this.html,
    this.containsForeignElements,
  );

  final CharacterMapping characterMapping;
  final String html;
  final int containsForeignElements;
}

/// 1:1: `export function renderViewLine2`
RenderLineOutput2 renderViewLine2(RenderLineInput input) {
  final StringBuilder sb = StringBuilder(10000);
  final RenderLineOutput out = renderViewLine(input, sb);
  return RenderLineOutput2(
      out.characterMapping, sb.build(), out.containsForeignElements);
}

class _ResolvedRenderLineInput {
  _ResolvedRenderLineInput(
    this.fontIsMonospace,
    this.canUseHalfwidthRightwardsArrow,
    this.lineContent,
    this.len,
    this.isOverflowing,
    this.overflowingCharCount,
    this.parts,
    this.containsForeignElements,
    this.fauxIndentLength,
    this.tabSize,
    this.startVisibleColumn,
    this.spaceWidth,
    this.renderSpaceCharCode,
    this.renderWhitespace,
    this.renderControlCharacters,
    this.useTwoCellFullwidthCharacters,
  );

  final bool fontIsMonospace;
  final bool canUseHalfwidthRightwardsArrow;
  final String lineContent;
  final int len;
  final bool isOverflowing;
  final int overflowingCharCount;
  final List<LinePart> parts;
  final int containsForeignElements;
  final int fauxIndentLength;
  final int tabSize;
  final int startVisibleColumn;
  final int spaceWidth;
  final int renderSpaceCharCode;
  final int renderWhitespace;
  final bool renderControlCharacters;
  final bool useTwoCellFullwidthCharacters;
}

_ResolvedRenderLineInput _resolveRenderLineInput(RenderLineInput input) {
  final String lineContent = input.lineContent;

  late final bool isOverflowing;
  late final int overflowingCharCount;
  late final int len;

  if (input.stopRenderingLineAfter != -1 &&
      input.stopRenderingLineAfter < lineContent.length) {
    isOverflowing = true;
    overflowingCharCount =
        lineContent.length - input.stopRenderingLineAfter;
    len = input.stopRenderingLineAfter;
  } else {
    isOverflowing = false;
    overflowingCharCount = 0;
    len = lineContent.length;
  }

  List<LinePart> tokens = _transformAndRemoveOverflowing(lineContent,
      input.containsRTL, input.lineTokens, input.fauxIndentLength, len);
  if (input.renderControlCharacters && !input.isBasicASCII) {
    // Calling `extractControlCharacters` before adding (possibly empty) line parts
    // for inline decorations. `extractControlCharacters` removes empty line parts.
    tokens = _extractControlCharacters(lineContent, tokens);
  }
  if (input.renderWhitespace == RenderWhitespace.All ||
      input.renderWhitespace == RenderWhitespace.Boundary ||
      (input.renderWhitespace == RenderWhitespace.Selection &&
          input.selectionsOnLine != null) ||
      (input.renderWhitespace == RenderWhitespace.Trailing &&
          !input.continuesWithWrappedLine)) {
    tokens = _applyRenderWhitespace(input, lineContent, len, tokens);
  }
  int containsForeignElements = ForeignElementType.None;
  if (input.lineDecorations.isNotEmpty) {
    for (final LineDecoration lineDecoration in input.lineDecorations) {
      if (lineDecoration.type == InlineDecorationType.RegularAffectingLetterSpacing) {
        // Pretend there are foreign elements... although not 100% accurate.
        containsForeignElements |= ForeignElementType.Before;
      } else if (lineDecoration.type == InlineDecorationType.Before) {
        containsForeignElements |= ForeignElementType.Before;
      } else if (lineDecoration.type == InlineDecorationType.After) {
        containsForeignElements |= ForeignElementType.After;
      } else if (lineDecoration.type == InlineDecorationType.WidthOnly) {
        containsForeignElements |= ForeignElementType.Before;
      }
    }
    tokens = _applyInlineDecorations(
        lineContent, len, tokens, input.lineDecorations);
  }
  if (!input.containsRTL) {
    // We can never split RTL text, as it ruins the rendering
    tokens = _splitLargeTokens(lineContent, tokens,
        !input.isBasicASCII || input.fontLigatures);
  } else {
    // Split the first token if it contains both leading whitespace and RTL text
    tokens = _splitLeadingWhitespaceFromRTL(lineContent, tokens);
  }
  if (input.useTwoCellFullwidthCharacters) {
    tokens = _splitFullWidthCharacters(lineContent, tokens);
  }

  return _ResolvedRenderLineInput(
    input.useMonospaceOptimizations,
    input.canUseHalfwidthRightwardsArrow,
    lineContent,
    len,
    isOverflowing,
    overflowingCharCount,
    tokens,
    containsForeignElements,
    input.fauxIndentLength,
    input.tabSize,
    input.startVisibleColumn,
    input.spaceWidth,
    input.renderSpaceCharCode,
    input.renderWhitespace,
    input.renderControlCharacters,
    input.useTwoCellFullwidthCharacters,
  );
}

/// Splits parts such that every full-width character ends up in a part of its own.
List<LinePart> _splitFullWidthCharacters(
    String lineContent, List<LinePart> parts) {
  final List<LinePart> result = <LinePart>[];
  int startOffset = 0;
  for (final LinePart part in parts) {
    bool didSplit = false;
    for (int offset = startOffset; offset < part.endIndex; offset++) {
      if (!strings.isFullWidthCharacter(lineContent.codeUnitAt(offset))) {
        continue;
      }
      if (offset > startOffset) {
        result.add(LinePart(
            offset, part.type, part.metadata, part.containsRTL));
      }
      result.add(LinePart(
          offset + 1, part.type, part.metadata, part.containsRTL));
      startOffset = offset + 1;
      didSplit = true;
    }
    if (!didSplit || part.endIndex > startOffset) {
      result.add(part);
    }
    startOffset = part.endIndex;
  }
  return result;
}

/// Ensure that all tokens end before `len` and the last one ends precisely at `len`.
List<LinePart> _transformAndRemoveOverflowing(String lineContent,
    bool lineContainsRTL, IViewLineTokens tokens, int fauxIndentLength, int len) {
  final List<LinePart> result = <LinePart>[];
  int resultLen = 0;

  // The faux indent part of the line should have no token type
  if (fauxIndentLength > 0) {
    result.add(LinePart(fauxIndentLength, '', 0, false));
    resultLen++;
  }
  int startOffset = fauxIndentLength;
  for (int tokenIndex = 0, tokensLen = tokens.getCount();
      tokenIndex < tokensLen;
      tokenIndex++) {
    final int endIndex = tokens.getEndOffset(tokenIndex);
    if (endIndex <= fauxIndentLength) {
      // The faux indent part of the line should have no token type
      continue;
    }
    final String type = tokens.getClassName(tokenIndex);
    if (endIndex >= len) {
      final bool tokenContainsRTL = lineContainsRTL
          ? strings.containsRTL(lineContent.substring(startOffset, len))
          : false;
      result.add(LinePart(len, type, 0, tokenContainsRTL));
      resultLen++;
      break;
    }
    final bool tokenContainsRTL = lineContainsRTL
        ? strings.containsRTL(lineContent.substring(startOffset, endIndex))
        : false;
    result.add(LinePart(endIndex, type, 0, tokenContainsRTL));
    resultLen++;
    startOffset = endIndex;
  }

  return result;
}

const int _longToken = 50;

/// See https://github.com/microsoft/vscode/issues/6885.
List<LinePart> _splitLargeTokens(
    String lineContent, List<LinePart> tokens, bool onlyAtSpaces) {
  int lastTokenEndIndex = 0;
  final List<LinePart> result = <LinePart>[];
  int resultLen = 0;

  if (onlyAtSpaces) {
    // Split only at spaces => we need to walk each character
    for (final LinePart token in tokens) {
      final int tokenEndIndex = token.endIndex;
      if (lastTokenEndIndex + _longToken < tokenEndIndex) {
        final String tokenType = token.type;
        final int tokenMetadata = token.metadata;
        final bool tokenContainsRTL = token.containsRTL;

        int lastSpaceOffset = -1;
        int currTokenStart = lastTokenEndIndex;
        for (int j = lastTokenEndIndex; j < tokenEndIndex; j++) {
          if (lineContent.codeUnitAt(j) == CharCode.Space) {
            lastSpaceOffset = j;
          }
          if (lastSpaceOffset != -1 && j - currTokenStart >= _longToken) {
            // Split at `lastSpaceOffset` + 1
            result.add(LinePart(lastSpaceOffset + 1, tokenType, tokenMetadata,
                tokenContainsRTL));
            resultLen++;
            currTokenStart = lastSpaceOffset + 1;
            lastSpaceOffset = -1;
          }
        }
        if (currTokenStart != tokenEndIndex) {
          result.add(
              LinePart(tokenEndIndex, tokenType, tokenMetadata, tokenContainsRTL));
          resultLen++;
        }
      } else {
        result.add(token);
        resultLen++;
      }

      lastTokenEndIndex = tokenEndIndex;
    }
  } else {
    // Split anywhere => we don't need to walk each character
    for (final LinePart token in tokens) {
      final int tokenEndIndex = token.endIndex;
      final int diff = tokenEndIndex - lastTokenEndIndex;
      if (diff > _longToken) {
        final String tokenType = token.type;
        final int tokenMetadata = token.metadata;
        final bool tokenContainsRTL = token.containsRTL;
        final int piecesCount = (diff / _longToken).ceil();
        for (int j = 1; j < piecesCount; j++) {
          final int pieceEndIndex = lastTokenEndIndex + (j * _longToken);
          result.add(LinePart(
              pieceEndIndex, tokenType, tokenMetadata, tokenContainsRTL));
          resultLen++;
        }
        result.add(
            LinePart(tokenEndIndex, tokenType, tokenMetadata, tokenContainsRTL));
        resultLen++;
      } else {
        result.add(token);
        resultLen++;
      }
      lastTokenEndIndex = tokenEndIndex;
    }
  }

  return result;
}

/// Splits leading whitespace from the first token if it contains RTL text.
List<LinePart> _splitLeadingWhitespaceFromRTL(
    String lineContent, List<LinePart> tokens) {
  if (tokens.isEmpty) {
    return tokens;
  }

  final LinePart firstToken = tokens[0];
  if (!firstToken.containsRTL) {
    return tokens;
  }

  // Check if the first token starts with whitespace
  final int firstTokenEndIndex = firstToken.endIndex;
  int firstNonWhitespaceIndex = 0;
  for (int i = 0; i < firstTokenEndIndex; i++) {
    final int charCode = lineContent.codeUnitAt(i);
    if (charCode != CharCode.Space && charCode != CharCode.Tab) {
      firstNonWhitespaceIndex = i;
      break;
    }
  }

  if (firstNonWhitespaceIndex == 0) {
    // No leading whitespace
    return tokens;
  }

  // Split the first token into leading whitespace and the rest
  final List<LinePart> result = <LinePart>[];
  result.add(LinePart(firstNonWhitespaceIndex, firstToken.type,
      firstToken.metadata, false));
  result.add(LinePart(firstTokenEndIndex, firstToken.type, firstToken.metadata,
      firstToken.containsRTL));

  // Add remaining tokens
  for (int i = 1; i < tokens.length; i++) {
    result.add(tokens[i]);
  }

  return result;
}

bool _isControlCharacter(int charCode) {
  if (charCode < 32) {
    return (charCode != CharCode.Tab);
  }
  if (charCode == 127) {
    // DEL
    return true;
  }

  if ((charCode >= 0x202A && charCode <= 0x202E) ||
      (charCode >= 0x2066 && charCode <= 0x2069) ||
      (charCode >= 0x200E && charCode <= 0x200F) ||
      charCode == 0x061C) {
    // Unicode Directional Formatting Characters
    return true;
  }

  return false;
}

List<LinePart> _extractControlCharacters(
    String lineContent, List<LinePart> tokens) {
  final List<LinePart> result = <LinePart>[];
  LinePart lastLinePart = LinePart(0, '', 0, false);
  int charOffset = 0;
  for (final LinePart token in tokens) {
    final int tokenEndIndex = token.endIndex;
    for (; charOffset < tokenEndIndex; charOffset++) {
      final int charCode = lineContent.codeUnitAt(charOffset);
      if (_isControlCharacter(charCode)) {
        if (charOffset > lastLinePart.endIndex) {
          // emit previous part if it has text
          lastLinePart = LinePart(
              charOffset, token.type, token.metadata, token.containsRTL);
          result.add(lastLinePart);
        }
        lastLinePart =
            LinePart(charOffset + 1, 'mtkcontrol', token.metadata, false);
        result.add(lastLinePart);
      }
    }
    if (charOffset > lastLinePart.endIndex) {
      // emit previous part if it has text
      lastLinePart = LinePart(
          tokenEndIndex, token.type, token.metadata, token.containsRTL);
      result.add(lastLinePart);
    }
  }
  return result;
}

/// Whitespace is rendered by "replacing" tokens with a special-purpose `mtkw` type.
List<LinePart> _applyRenderWhitespace(RenderLineInput input, String lineContent,
    int len, List<LinePart> tokens) {
  final bool continuesWithWrappedLine = input.continuesWithWrappedLine;
  final int fauxIndentLength = input.fauxIndentLength;
  final int tabSize = input.tabSize;
  final int startVisibleColumn = input.startVisibleColumn;
  final bool useMonospaceOptimizations = input.useMonospaceOptimizations;
  final List<OffsetRange>? selections = input.selectionsOnLine;
  final bool onlyBoundary = (input.renderWhitespace == RenderWhitespace.Boundary);
  final bool onlyTrailing = (input.renderWhitespace == RenderWhitespace.Trailing);
  final bool generateLinePartForEachWhitespace =
      (input.renderSpaceWidth != input.spaceWidth);

  final List<LinePart> result = <LinePart>[];
  int resultLen = 0;
  int tokenIndex = 0;
  String tokenType = tokens[tokenIndex].type;
  bool tokenContainsRTL = tokens[tokenIndex].containsRTL;
  int tokenEndIndex = tokens[tokenIndex].endIndex;
  final int tokensLength = tokens.length;

  bool lineIsEmptyOrWhitespace = false;
  int firstNonWhitespaceIndex =
      strings.firstNonWhitespaceIndex(lineContent);
  late final int lastNonWhitespaceIndex;
  if (firstNonWhitespaceIndex == -1) {
    lineIsEmptyOrWhitespace = true;
    firstNonWhitespaceIndex = len;
    lastNonWhitespaceIndex = len;
  } else {
    lastNonWhitespaceIndex = strings.lastNonWhitespaceIndex(lineContent);
  }

  bool wasInWhitespace = false;
  int currentSelectionIndex = 0;
  OffsetRange? currentSelection =
      selections != null && selections.isNotEmpty ? selections[0] : null;
  int tmpIndent = startVisibleColumn % tabSize;
  for (int charIndex = fauxIndentLength; charIndex < len; charIndex++) {
    final int chCode = lineContent.codeUnitAt(charIndex);

    if (currentSelection != null &&
        currentSelection.endExclusive <= charIndex) {
      currentSelectionIndex++;
      currentSelection = selections != null &&
              currentSelectionIndex < selections.length
          ? selections[currentSelectionIndex]
          : null;
    }

    late bool isInWhitespace;
    if (charIndex < firstNonWhitespaceIndex ||
        charIndex > lastNonWhitespaceIndex) {
      // in leading or trailing whitespace
      isInWhitespace = true;
    } else if (chCode == CharCode.Tab) {
      // a tab character is rendered both in all and boundary cases
      isInWhitespace = true;
    } else if (chCode == CharCode.Space) {
      // hit a space character
      if (onlyBoundary) {
        // rendering only boundary whitespace
        if (wasInWhitespace) {
          isInWhitespace = true;
        } else {
          final int nextChCode = (charIndex + 1 < len
              ? lineContent.codeUnitAt(charIndex + 1)
              : CharCode.Null);
          isInWhitespace =
              (nextChCode == CharCode.Space || nextChCode == CharCode.Tab);
        }
      } else {
        isInWhitespace = true;
      }
    } else {
      isInWhitespace = false;
    }

    // If rendering whitespace on selection, check that the charIndex falls
    // within a selection
    if (isInWhitespace && selections != null) {
      isInWhitespace = currentSelection != null &&
          currentSelection.start <= charIndex &&
          charIndex < currentSelection.endExclusive;
    }

    // If rendering only trailing whitespace, check that the charIndex points
    // to trailing whitespace.
    if (isInWhitespace && onlyTrailing) {
      isInWhitespace =
          lineIsEmptyOrWhitespace || charIndex > lastNonWhitespaceIndex;
    }

    if (isInWhitespace && tokenContainsRTL) {
      // Avoid breaking RTL tokens in the middle; only leading/trailing
      // whitespace is rendered.
      if (charIndex >= firstNonWhitespaceIndex &&
          charIndex <= lastNonWhitespaceIndex) {
        isInWhitespace = false;
      }
    }

    if (wasInWhitespace) {
      // was in whitespace token
      if (!isInWhitespace ||
          (!useMonospaceOptimizations && tmpIndent >= tabSize)) {
        // leaving whitespace token or entering a new indent
        if (generateLinePartForEachWhitespace) {
          final int lastEndIndex =
              (resultLen > 0 ? result[resultLen - 1].endIndex : fauxIndentLength);
          for (int i = lastEndIndex + 1; i <= charIndex; i++) {
            result.add(LinePart(
                i, 'mtkw', LinePartMetadata.IS_WHITESPACE, false));
            resultLen++;
          }
        } else {
          result.add(LinePart(
              charIndex, 'mtkw', LinePartMetadata.IS_WHITESPACE, false));
          resultLen++;
        }
        tmpIndent = tmpIndent % tabSize;
      }
    } else {
      // was in regular token
      if (charIndex == tokenEndIndex ||
          (isInWhitespace && charIndex > fauxIndentLength)) {
        result.add(LinePart(charIndex, tokenType, 0, tokenContainsRTL));
        resultLen++;
        tmpIndent = tmpIndent % tabSize;
      }
    }

    if (chCode == CharCode.Tab) {
      tmpIndent = tabSize;
    } else if (strings.isFullWidthCharacter(chCode)) {
      tmpIndent += 2;
    } else {
      tmpIndent++;
    }

    wasInWhitespace = isInWhitespace;

    while (charIndex == tokenEndIndex) {
      tokenIndex++;
      if (tokenIndex < tokensLength) {
        tokenType = tokens[tokenIndex].type;
        tokenContainsRTL = tokens[tokenIndex].containsRTL;
        tokenEndIndex = tokens[tokenIndex].endIndex;
      } else {
        break;
      }
    }
  }

  bool generateWhitespace = false;
  if (wasInWhitespace) {
    // was in whitespace token
    if (continuesWithWrappedLine && onlyBoundary) {
      final int lastCharCode =
          (len > 0 ? lineContent.codeUnitAt(len - 1) : CharCode.Null);
      final int prevCharCode =
          (len > 1 ? lineContent.codeUnitAt(len - 2) : CharCode.Null);
      final bool isSingleTrailingSpace = (lastCharCode == CharCode.Space &&
          (prevCharCode != CharCode.Space && prevCharCode != CharCode.Tab));
      if (!isSingleTrailingSpace) {
        generateWhitespace = true;
      }
    } else {
      generateWhitespace = true;
    }
  }

  if (generateWhitespace) {
    if (generateLinePartForEachWhitespace) {
      final int lastEndIndex =
          (resultLen > 0 ? result[resultLen - 1].endIndex : fauxIndentLength);
      for (int i = lastEndIndex + 1; i <= len; i++) {
        result.add(
            LinePart(i, 'mtkw', LinePartMetadata.IS_WHITESPACE, false));
        resultLen++;
      }
    } else {
      result.add(
          LinePart(len, 'mtkw', LinePartMetadata.IS_WHITESPACE, false));
      resultLen++;
    }
  } else {
    result.add(LinePart(len, tokenType, 0, tokenContainsRTL));
    resultLen++;
  }

  return result;
}

/// Inline decorations are "merged" on top of tokens.
List<LinePart> _applyInlineDecorations(String lineContent, int len,
    List<LinePart> tokens, List<LineDecoration> _lineDecorations) {
  final List<LineDecoration> decorations =
      List<LineDecoration>.from(_lineDecorations)..sort(LineDecoration.compare);
  final List<DecorationSegment> lineDecorations =
      LineDecorationsNormalizer.normalize(lineContent, decorations);
  final int lineDecorationsLen = lineDecorations.length;

  int lineDecorationIndex = 0;
  final List<LinePart> result = <LinePart>[];
  int resultLen = 0;
  int lastResultEndIndex = 0;
  for (int tokenIndex = 0; tokenIndex < tokens.length; tokenIndex++) {
    final LinePart token = tokens[tokenIndex];
    final int tokenEndIndex = token.endIndex;
    final String tokenType = token.type;
    final int tokenMetadata = token.metadata;
    final bool tokenContainsRTL = token.containsRTL;

    while (lineDecorationIndex < lineDecorationsLen &&
        lineDecorations[lineDecorationIndex].startOffset < tokenEndIndex) {
      final DecorationSegment lineDecoration =
          lineDecorations[lineDecorationIndex];

      if (lineDecoration.startOffset > lastResultEndIndex) {
        lastResultEndIndex = lineDecoration.startOffset;
        result.add(LinePart(
            lastResultEndIndex, tokenType, tokenMetadata, tokenContainsRTL));
        resultLen++;
      }

      if (lineDecoration.endOffset + 1 <= tokenEndIndex) {
        // This line decoration ends before this token ends
        lastResultEndIndex = lineDecoration.endOffset + 1;
        result.add(LinePart(
          lastResultEndIndex,
          '$tokenType ${lineDecoration.className}',
          tokenMetadata | lineDecoration.metadata,
          tokenContainsRTL,
        ));
        resultLen++;
        lineDecorationIndex++;
      } else {
        // This line decoration continues on to the next token
        lastResultEndIndex = tokenEndIndex;
        result.add(LinePart(
          lastResultEndIndex,
          '$tokenType ${lineDecoration.className}',
          tokenMetadata | lineDecoration.metadata,
          tokenContainsRTL,
        ));
        resultLen++;
        break;
      }
    }

    if (tokenEndIndex > lastResultEndIndex) {
      lastResultEndIndex = tokenEndIndex;
      result.add(LinePart(
          lastResultEndIndex, tokenType, tokenMetadata, tokenContainsRTL));
      resultLen++;
    }
  }

  final int lastTokenEndIndex = tokens[tokens.length - 1].endIndex;
  if (lineDecorationIndex < lineDecorationsLen &&
      lineDecorations[lineDecorationIndex].startOffset == lastTokenEndIndex) {
    while (lineDecorationIndex < lineDecorationsLen &&
        lineDecorations[lineDecorationIndex].startOffset == lastTokenEndIndex) {
      final DecorationSegment lineDecoration =
          lineDecorations[lineDecorationIndex];
      result.add(LinePart(lastResultEndIndex, lineDecoration.className,
          lineDecoration.metadata, false));
      resultLen++;
      lineDecorationIndex++;
    }
  }

  return result;
}

/// This function is on purpose not split up into multiple functions to allow
/// runtime type inference (i.e. performance reasons).
RenderLineOutput _renderLine(_ResolvedRenderLineInput input, StringBuilder sb) {
  final bool fontIsMonospace = input.fontIsMonospace;
  final bool canUseHalfwidthRightwardsArrow =
      input.canUseHalfwidthRightwardsArrow;
  final int containsForeignElements = input.containsForeignElements;
  final String lineContent = input.lineContent;
  final int len = input.len;
  final bool isOverflowing = input.isOverflowing;
  final int overflowingCharCount = input.overflowingCharCount;
  final List<LinePart> parts = input.parts;
  final int fauxIndentLength = input.fauxIndentLength;
  final int tabSize = input.tabSize;
  int visibleColumn = input.startVisibleColumn;
  final int spaceWidth = input.spaceWidth;
  final int renderSpaceCharCode = input.renderSpaceCharCode;
  final int renderWhitespace = input.renderWhitespace;
  final bool renderControlCharacters = input.renderControlCharacters;
  final bool useTwoCellFullwidthCharacters =
      input.useTwoCellFullwidthCharacters;
  final int fullWidthCharacterWidth = 2 * input.spaceWidth;

  final CharacterMapping characterMapping =
      CharacterMapping(len + 1, parts.length);
  bool lastCharacterMappingDefined = false;

  int charIndex = 0;
  int charOffsetInPart = 0; // the character offset in the current part
  int charHorizontalOffset = 0; // horizontal position in chars relative to line start

  int partDisplacement = 0;

  sb.appendString('<span>');

  for (int partIndex = 0; partIndex < parts.length; partIndex++) {
    final LinePart part = parts[partIndex];
    final int partEndIndex = part.endIndex;
    final String partType = part.type;
    final bool partContainsRTL = part.containsRTL;
    final bool partRendersWhitespace =
        (renderWhitespace != RenderWhitespace.None && part.isWhitespace());
    final bool partRendersWhitespaceWithWidth = partRendersWhitespace &&
        !fontIsMonospace &&
        (partType == 'mtkw' /*only whitespace*/ || containsForeignElements == 0);
    final bool partIsEmptyAndHasPseudoAfter =
        (charIndex == partEndIndex && part.isPseudoAfter());
    // A full-width character is centered in two cells, unless the part already
    // needs its style attribute for bidi isolation.
    final bool partIsCenteredFullWidth = !partContainsRTL &&
        useTwoCellFullwidthCharacters &&
        strings.isFullWidthCharacter(lineContent.codeUnitAt(charIndex));
    charOffsetInPart = 0;

    sb.appendString('<span ');
    if (partContainsRTL) {
      sb.appendString('style="unicode-bidi:isolate" ');
    } else if (partIsCenteredFullWidth) {
      sb.appendString('style="width:');
      sb.appendString(fullWidthCharacterWidth.toString());
      sb.appendString('px" ');
    }
    sb.appendString('class="');
    sb.appendString(partRendersWhitespaceWithWidth ? 'mtkz' : partType);
    if (partIsCenteredFullWidth) {
      sb.appendString(' mtkfullwidth');
    }
    sb.appendASCIICharCode(CharCode.DoubleQuote);

    if (partRendersWhitespace) {
      int partWidth = 0;
      {
        int _charIndex = charIndex;
        int _visibleColumn = visibleColumn;

        for (; _charIndex < partEndIndex; _charIndex++) {
          final int charCode = lineContent.codeUnitAt(_charIndex);
          final int charWidth = (charCode == CharCode.Tab
                  ? (tabSize - (_visibleColumn % tabSize))
                  : 1) |
              0;
          partWidth += charWidth;
          if (_charIndex >= fauxIndentLength) {
            _visibleColumn += charWidth;
          }
        }
      }

      if (partRendersWhitespaceWithWidth) {
        sb.appendString(' style="width:');
        sb.appendString((spaceWidth * partWidth).toString());
        sb.appendString('px"');
      }
      sb.appendASCIICharCode(CharCode.GreaterThan);

      for (; charIndex < partEndIndex; charIndex++) {
        characterMapping.setColumnInfo(charIndex + 1,
            partIndex - partDisplacement, charOffsetInPart, charHorizontalOffset);
        partDisplacement = 0;
        final int charCode = lineContent.codeUnitAt(charIndex);

        late final int producedCharacters;
        late final int charWidth;

        if (charCode == CharCode.Tab) {
          producedCharacters = (tabSize - (visibleColumn % tabSize)) | 0;
          charWidth = producedCharacters;

          if (!canUseHalfwidthRightwardsArrow || charWidth > 1) {
            sb.appendCharCode(0x2192); // RIGHTWARDS ARROW
          } else {
            sb.appendCharCode(0xFFEB); // HALFWIDTH RIGHTWARDS ARROW
          }
          for (int space = 2; space <= charWidth; space++) {
            sb.appendCharCode(0xA0); // &nbsp;
          }
        } else {
          // must be CharCode.Space
          producedCharacters = 2;
          charWidth = 1;

          sb.appendCharCode(renderSpaceCharCode); // &middot; or word separator middle dot
          sb.appendCharCode(0x200C); // ZERO WIDTH NON-JOINER
        }

        charOffsetInPart += producedCharacters;
        charHorizontalOffset += charWidth;
        if (charIndex >= fauxIndentLength) {
          visibleColumn += charWidth;
        }
      }
    } else {
      sb.appendASCIICharCode(CharCode.GreaterThan);

      for (; charIndex < partEndIndex; charIndex++) {
        characterMapping.setColumnInfo(charIndex + 1,
            partIndex - partDisplacement, charOffsetInPart, charHorizontalOffset);
        partDisplacement = 0;
        final int charCode = lineContent.codeUnitAt(charIndex);

        int producedCharacters = 1;
        int charWidth = 1;

        switch (charCode) {
          case CharCode.Tab:
            producedCharacters = (tabSize - (visibleColumn % tabSize));
            charWidth = producedCharacters;
            for (int space = 1; space <= producedCharacters; space++) {
              sb.appendCharCode(0xA0); // &nbsp;
            }
            break;
          case CharCode.Space:
            sb.appendCharCode(0xA0); // &nbsp;
            break;
          case CharCode.LessThan:
            sb.appendString('&lt;');
            break;
          case CharCode.GreaterThan:
            sb.appendString('&gt;');
            break;
          case CharCode.Ampersand:
            sb.appendString('&amp;');
            break;
          case CharCode.Null:
            if (renderControlCharacters) {
              // See https://unicode-table.com/en/blocks/control-pictures/
              sb.appendCharCode(9216);
            } else {
              sb.appendString('&#00;');
            }
            break;
          case CharCode.UTF8_BOM:
          case CharCode.LINE_SEPARATOR:
          case CharCode.PARAGRAPH_SEPARATOR:
          case CharCode.NEXT_LINE:
            sb.appendCharCode(0xFFFD);
            break;
          default:
            if (strings.isFullWidthCharacter(charCode)) {
              charWidth++;
            }
            // See https://unicode-table.com/en/blocks/control-pictures/
            if (renderControlCharacters && charCode < 32) {
              sb.appendCharCode(9216 + charCode);
            } else if (renderControlCharacters && charCode == 127) {
              // DEL
              sb.appendCharCode(9249);
            } else if (renderControlCharacters &&
                _isControlCharacter(charCode)) {
              sb.appendString('[U+');
              sb.appendString(_to4CharHex(charCode));
              sb.appendString(']');
              producedCharacters = 8;
              charWidth = producedCharacters;
            } else {
              sb.appendCharCode(charCode);
            }
        }

        charOffsetInPart += producedCharacters;
        charHorizontalOffset += charWidth;
        if (charIndex >= fauxIndentLength) {
          visibleColumn += charWidth;
        }
      }
    }

    if (partIsEmptyAndHasPseudoAfter) {
      partDisplacement++;
    } else {
      partDisplacement = 0;
    }

    if (charIndex >= len &&
        !lastCharacterMappingDefined &&
        part.isPseudoAfter()) {
      lastCharacterMappingDefined = true;
      characterMapping.setColumnInfo(
          charIndex + 1, partIndex, charOffsetInPart, charHorizontalOffset);
    }

    sb.appendString('</span>');
  }

  if (!lastCharacterMappingDefined) {
    // When getting client rects for the last character, we will position the
    // text range at the end of the span, instead of at the beginning of next span.
    characterMapping.setColumnInfo(len + 1, parts.length - 1,
        charOffsetInPart, charHorizontalOffset);
  }

  if (isOverflowing) {
    sb.appendString('<span class="mtkoverflow">');
    sb.appendString(localize('showMore', 'Show more ({0})',
        <Object?>[_renderOverflowingCharCount(overflowingCharCount)]));
    sb.appendString('</span>');
  }

  sb.appendString('</span>');

  return RenderLineOutput(characterMapping, containsForeignElements);
}

String _to4CharHex(int n) =>
    n.toRadixString(16).toUpperCase().padLeft(4, '0');

String _renderOverflowingCharCount(int n) {
  if (n < 1024) {
    return localize('overflow.chars', '{0} chars', <Object?>[n]);
  }
  if (n < 1024 * 1024) {
    return '${(n / 1024).toStringAsFixed(1)} KB';
  }
  return '${(n / 1024 / 1024).toStringAsFixed(1)} MB';
}
