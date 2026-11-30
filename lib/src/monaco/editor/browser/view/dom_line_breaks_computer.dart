// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/view/domLineBreaksComputer.ts @bfbf12b
// (483 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - DOM objects (Window/Document/Range/HTMLElement) are opaque carriers read
//     via `as dynamic`; the Dart host supplies them.
//   - `WeakRef<Window>` -> `WeakReference<Object>`.
//   - Erased `ILineBreaksComputerContext` is a local structural contract.
// ---------------------------------------------------------------------------

import '../../../base/browser/trusted_types.dart' show createTrustedTypesPolicy;
import '../../../base/common/char_code.dart' show CharCode;
import '../../../base/common/strings.dart' as strings;
import '../../../base/common/types.dart' show assertReturnsDefined;
import '../config/dom_font_info.dart' show applyFontInfo;
import '../../common/config/editor_options.dart' show WrappingIndent;
import '../../common/config/font_info.dart' show FontInfo;
import '../../common/core/string_builder.dart' show StringBuilder;
import '../../common/model_line_projection_data.dart'
    show
        ILineBreaksComputer,
        ILineBreaksComputerContext,
        ModelLineProjectionData;
import '../../common/text_model_events.dart' show LineInjectedText;

final Object? _ttPolicy = createTrustedTypesPolicy(
    'domLineBreaksComputer', <String, Object?>{'createHTML': (String v) => v});

/// 1:1: `export class DOMLineBreaksComputerFactory`
class DOMLineBreaksComputerFactory {
  DOMLineBreaksComputerFactory(this._targetWindow);

  final WeakReference<Object> _targetWindow;

  static DOMLineBreaksComputerFactory create(Object targetWindow) =>
      DOMLineBreaksComputerFactory(WeakReference<Object>(targetWindow));

  ILineBreaksComputer createLineBreaksComputer(
    ILineBreaksComputerContext context,
    FontInfo fontInfo,
    int tabSize,
    int wrappingColumn,
    int wrappingIndent,
    String wordBreak,
    bool wrapOnEscapedLineFeeds,
    bool useTwoCellFullwidthCharacters,
  ) {
    final List<int> lineNumbers = <int>[];
    return _DomLineBreaksComputer(
      lineNumbers: lineNumbers,
      finalize: () => createLineBreaks(
          assertReturnsDefined(_targetWindow.target) as Object,
          context,
          lineNumbers,
          fontInfo,
          tabSize,
          wrappingColumn,
          wrappingIndent,
          wordBreak,
          useTwoCellFullwidthCharacters),
    );
  }
}

class _DomLineBreaksComputer implements ILineBreaksComputer {
  _DomLineBreaksComputer({required this.lineNumbers, required List<ModelLineProjectionData?> Function() finalize})
      : _finalize = finalize;

  final List<int> lineNumbers;
  final List<ModelLineProjectionData?> Function() _finalize;

  @override
  void addRequest(int lineNumber, ModelLineProjectionData? previousLineBreakData) {
    lineNumbers.add(lineNumber);
  }

  @override
  List<ModelLineProjectionData?> finalize() => _finalize();
}

/// 1:1: `createLineBreaks` (module-private).
List<ModelLineProjectionData?> createLineBreaks(
  Object targetWindow,
  ILineBreaksComputerContext context,
  List<int> lineNumbers,
  FontInfo fontInfo,
  int tabSize,
  int firstLineBreakColumn,
  int wrappingIndent,
  String wordBreak,
  bool useTwoCellFullwidthCharacters,
) {
  ModelLineProjectionData? createEmptyLineBreakWithPossiblyInjectedText(
      int lineNumber) {
    final List<dynamic>? injectedTexts = context.getLineInjectedText(lineNumber);
    if (injectedTexts != null) {
      final String lineContent = context.getLineContent(lineNumber);
      final String lineText =
          LineInjectedText.applyInjectedText(lineContent, injectedTexts.cast<LineInjectedText>());

      final List<Map<String, dynamic>> injectionOptions =
          injectedTexts.map((dynamic t) => t.options as Map<String, dynamic>).toList();
      final List<int> injectionOffsets =
          injectedTexts.map<int>((dynamic text) => (text.column as int) - 1).toList();

      // creating a `LineBreakData` with an invalid `breakOffsetsVisibleColumn`
      // is OK because it will never be used for injected text.
      return ModelLineProjectionData(injectionOffsets, injectionOptions,
          <int>[lineText.length], <num>[], 0);
    } else {
      return null;
    }
  }

  if (firstLineBreakColumn == -1) {
    final List<ModelLineProjectionData?> result =
        List<ModelLineProjectionData?>.filled(lineNumbers.length, null);
    for (int i = 0; i < lineNumbers.length; i++) {
      result[i] = createEmptyLineBreakWithPossiblyInjectedText(lineNumbers[i]);
    }
    return result;
  }

  final int overallWidth = (firstLineBreakColumn *
          fontInfo.typicalHalfwidthCharacterWidth)
      .round();
  final int additionalIndent = wrappingIndent == WrappingIndent.DeepIndent
      ? 2
      : wrappingIndent == WrappingIndent.Indent
          ? 1
          : 0;
  final int additionalIndentSize = (tabSize * additionalIndent).round();
  final int additionalIndentLength =
      (fontInfo.spaceWidth * additionalIndentSize).ceil();
  // Stretching full-width characters to two cells makes their width
  // independent of the font, so the font's width must not be used below.
  final num? fullwidthCharacterWidth = useTwoCellFullwidthCharacters
      ? 2 * fontInfo.spaceWidth
      : null;

  final Object containerDomNode = (targetWindow as dynamic).document.createElement('div');
  applyFontInfo(containerDomNode as dynamic, fontInfo);

  final StringBuilder sb = StringBuilder(10000);
  final List<int> firstNonWhitespaceIndices = <int>[];
  final List<int> wrappedTextIndentLengths = <int>[];
  final List<String> renderLineContents = <String>[];
  final List<List<int>> allCharOffsets = <List<int>>[];
  final List<List<int>> allSpanStartOffsets = <List<int>>[];
  final List<List<int>> allVisibleColumns = <List<int>>[];
  for (int i = 0; i < lineNumbers.length; i++) {
    final int lineNumber = lineNumbers[i];
    final List<dynamic>? injectedTexts = context.getLineInjectedText(lineNumber);
    final String lineContent = LineInjectedText.applyInjectedText(
        context.getLineContent(lineNumber),
        injectedTexts?.cast<LineInjectedText>());
    final List<Map<String, dynamic>> fixedWidthRanges =
        LineInjectedText.getFixedWidthInjectedTextRanges(
                injectedTexts?.cast<LineInjectedText>())
            .map((dynamic e) => (e as Map).cast<String, dynamic>())
            .toList();

    int firstNonWhitespaceIndex = 0;
    int wrappedTextIndentLength = 0;
    int width = overallWidth;

    if (wrappingIndent != WrappingIndent.None) {
      firstNonWhitespaceIndex = strings.firstNonWhitespaceIndex(lineContent);
      if (firstNonWhitespaceIndex == -1) {
        // all whitespace line
        firstNonWhitespaceIndex = 0;
      } else {
        // Track existing indent
        for (int j = 0; j < firstNonWhitespaceIndex; j++) {
          final Map<String, dynamic>? fixedWidthRange =
              fixedWidthRanges.isEmpty ? null : fixedWidthRanges[0];
          final bool isFixedWidthStart = fixedWidthRange != null &&
              (fixedWidthRange['startOffset'] as int) == j;
          if (isFixedWidthStart) {
            firstNonWhitespaceIndex = j;
            break;
          } else {
            final int charWidth = (lineContent.codeUnitAt(j) == CharCode.Tab
                ? (tabSize - (wrappedTextIndentLength % tabSize))
                : 1);
            wrappedTextIndentLength += charWidth;
          }
        }
        final int indentWidth =
            (fontInfo.spaceWidth * wrappedTextIndentLength).ceil();

        // Force sticking to beginning of line if no character would fit except
        // for the indentation.
        if (indentWidth +
                (fullwidthCharacterWidth ?? fontInfo.typicalFullwidthCharacterWidth) >
            overallWidth) {
          firstNonWhitespaceIndex = 0;
          wrappedTextIndentLength = 0;
        } else {
          width = overallWidth - indentWidth;
        }
      }
    }

    final String renderLineContent =
        lineContent.substring(firstNonWhitespaceIndex);
    final List<Map<String, dynamic>> shiftedFixedWidthRanges =
        firstNonWhitespaceIndex == 0
            ? fixedWidthRanges
            : fixedWidthRanges
                .map((Map<String, dynamic> range) => <String, dynamic>{
                      'startOffset':
                          _maxI(0, (range['startOffset'] as int) - firstNonWhitespaceIndex),
                      'endOffset':
                          (range['endOffset'] as int) - firstNonWhitespaceIndex,
                      'widthInEm': range['widthInEm'],
                    })
                .toList();
    final List<List<int>> tmp = renderLine(
        renderLineContent,
        wrappedTextIndentLength,
        tabSize,
        width,
        sb,
        additionalIndentLength,
        shiftedFixedWidthRanges,
        fullwidthCharacterWidth);
    firstNonWhitespaceIndices.add(firstNonWhitespaceIndex);
    wrappedTextIndentLengths.add(wrappedTextIndentLength);
    renderLineContents.add(renderLineContent);
    allCharOffsets.add(tmp[0]);
    allSpanStartOffsets.add(tmp[2]);
    allVisibleColumns.add(tmp[1]);
  }
  final String html = sb.build();
  final Object trustedhtml = _ttPolicy == null
      ? html
      : (_ttPolicy as dynamic).createHTML(html) ?? html;
  (containerDomNode as dynamic).innerHTML = trustedhtml;

  (containerDomNode as dynamic).style.position = 'absolute';
  (containerDomNode as dynamic).style.top = '10000px';
  if (wordBreak == 'keepAll') {
    (containerDomNode as dynamic).style.wordBreak = 'keep-all';
    (containerDomNode as dynamic).style.overflowWrap = 'anywhere';
  } else {
    (containerDomNode as dynamic).style.wordBreak = 'inherit';
    (containerDomNode as dynamic).style.overflowWrap = 'break-word';
  }
  (targetWindow as dynamic).document.body.appendChild(containerDomNode);

  final Object range = (targetWindow as dynamic).document.createRange();
  final List<Object> lineDomNodes =
      ((containerDomNode as dynamic).children as List).cast<Object>();

  final List<ModelLineProjectionData?> result =
      List<ModelLineProjectionData?>.filled(lineNumbers.length, null);
  for (int i = 0; i < lineNumbers.length; i++) {
    final int lineNumber = lineNumbers[i];
    final Object lineDomNode = lineDomNodes[i];
    final List<int>? breakOffsets = readLineBreaks(range, lineDomNode,
        renderLineContents[i], allCharOffsets[i], allSpanStartOffsets[i]);
    if (breakOffsets == null) {
      result[i] = createEmptyLineBreakWithPossiblyInjectedText(lineNumber);
      continue;
    }

    final int firstNonWhitespaceIndex = firstNonWhitespaceIndices[i];
    final int wrappedTextIndentLength =
        wrappedTextIndentLengths[i] + additionalIndentSize;
    final List<int> visibleColumns = allVisibleColumns[i];

    final List<num> breakOffsetsVisibleColumn = <num>[];
    for (int j = 0; j < breakOffsets.length; j++) {
      breakOffsetsVisibleColumn.add(visibleColumns[breakOffsets[j]]);
    }

    if (firstNonWhitespaceIndex != 0) {
      // All break offsets are relative to the renderLineContent, make them
      // absolute again.
      for (int j = 0; j < breakOffsets.length; j++) {
        breakOffsets[j] += firstNonWhitespaceIndex;
      }
    }

    List<Map<String, dynamic>>? injectionOptions;
    List<int>? injectionOffsets;
    final List<dynamic>? curInjectedTexts =
        context.getLineInjectedText(lineNumber);
    if (curInjectedTexts != null) {
      injectionOptions = curInjectedTexts
          .map((dynamic t) => t.options as Map<String, dynamic>)
          .toList();
      injectionOffsets = curInjectedTexts
          .map<int>((dynamic text) => (text.column as int) - 1)
          .toList();
    } else {
      injectionOptions = null;
      injectionOffsets = null;
    }

    result[i] = ModelLineProjectionData(injectionOffsets, injectionOptions,
        breakOffsets, breakOffsetsVisibleColumn, wrappedTextIndentLength);
  }

  (containerDomNode as dynamic).remove();
  return result;
}

const int _SPAN_MODULO_LIMIT = 16384;

/// 1:1: `renderLine` (module-private).
List<List<int>> renderLine(
  String lineContent,
  int initialVisibleColumn,
  int tabSize,
  int width,
  StringBuilder sb,
  int wrappingIndentLength,
  List<Map<String, dynamic>> fixedWidthRanges,
  num? fullwidthCharacterWidth,
) {
  if (wrappingIndentLength != 0) {
    final String hangingOffset = wrappingIndentLength.toString();
    sb.appendString('<div style="text-indent: -');
    sb.appendString(hangingOffset);
    sb.appendString('px; padding-left: ');
    sb.appendString(hangingOffset);
    sb.appendString('px; box-sizing: border-box; width:');
  } else {
    sb.appendString('<div style="width:');
  }
  sb.appendString(width.toString());
  sb.appendString('px;">');

  final int len = lineContent.length;
  int visibleColumn = initialVisibleColumn;
  int charOffset = 0;
  int fixedWidthRangeIndex = 0;
  final List<int> charOffsets = <int>[];
  final List<int> spanStartOffsets = <int>[0];
  final List<int> visibleColumns = <int>[];
  bool spanOpen = true;

  sb.appendString('<span>');
  for (int charIndex = 0; charIndex < len; charIndex++) {
    Map<String, dynamic>? fixedWidthRange = fixedWidthRanges.isEmpty
        ? null
        : (fixedWidthRangeIndex < fixedWidthRanges.length
            ? fixedWidthRanges[fixedWidthRangeIndex]
            : null);
    final bool startsFixedWidth = fixedWidthRange != null &&
        (fixedWidthRange['startOffset'] as int) == charIndex;
    final int charCode = lineContent.codeUnitAt(charIndex);
    final bool isFullWidthCharacter = fullwidthCharacterWidth != null &&
        strings.isFullWidthCharacter(charCode);
    if (startsFixedWidth) {
      if (spanOpen) {
        sb.appendString('</span>');
      }
      while (fixedWidthRange != null &&
          (fixedWidthRange['startOffset'] as int) == charIndex &&
          (fixedWidthRange['endOffset'] as int) == charIndex) {
        sb.appendString(
            '<span style="display:inline-block;box-sizing:border-box;white-space:nowrap;width:');
        sb.appendString(fixedWidthRange['widthInEm'].toString());
        sb.appendString('em;">');
        sb.appendString('</span>');
        spanStartOffsets.add(charOffset);
        fixedWidthRangeIndex++;
        fixedWidthRange = fixedWidthRangeIndex < fixedWidthRanges.length
            ? fixedWidthRanges[fixedWidthRangeIndex]
            : null;
      }
      if (fixedWidthRange != null &&
          (fixedWidthRange['startOffset'] as int) == charIndex) {
        sb.appendString(
            '<span style="display:inline-block;box-sizing:border-box;white-space:nowrap;width:');
        sb.appendString(fixedWidthRange['widthInEm'].toString());
        sb.appendString('em;">');
      } else {
        sb.appendString('<span>');
      }
      spanStartOffsets.add(charOffset);
      spanOpen = true;
    } else if (isFullWidthCharacter) {
      if (spanOpen) {
        sb.appendString('</span>');
      }
      sb.appendString('<span class="mtkfullwidth" style="width:');
      sb.appendString(fullwidthCharacterWidth.toString());
      sb.appendString('px;">');
      spanStartOffsets.add(charOffset);
      spanOpen = true;
    } else if (!spanOpen) {
      sb.appendString('<span>');
      spanStartOffsets.add(charOffset);
      spanOpen = true;
    } else if ((fixedWidthRange == null ||
            charIndex < (fixedWidthRange['startOffset'] as int)) &&
        charIndex != 0 &&
        charIndex % _SPAN_MODULO_LIMIT == 0) {
      sb.appendString('</span><span>');
      spanStartOffsets.add(charOffset);
    }

    charOffsets.add(charOffset);
    visibleColumns.add(visibleColumn);
    int producedCharacters = 1;
    int charWidth = 1;
    if (isFullWidthCharacter) {
      sb.appendCharCode(charCode);
      charWidth = 2;
      sb.appendString('</span>');
      spanOpen = false;
    } else {
      switch (charCode) {
        case CharCode.Tab:
          producedCharacters = (tabSize - (visibleColumn % tabSize));
          charWidth = producedCharacters;
          for (int space = 1; space <= producedCharacters; space++) {
            if (space < producedCharacters) {
              sb.appendCharCode(0xA0); // &nbsp;
            } else {
              sb.appendASCIICharCode(CharCode.Space);
            }
          }
          break;
        case CharCode.Space:
          // charCodeAt past the end yields NaN in JS, not a space either.
          if (charIndex + 1 < len &&
              lineContent.codeUnitAt(charIndex + 1) == CharCode.Space) {
            sb.appendCharCode(0xA0); // &nbsp;
          } else {
            sb.appendASCIICharCode(CharCode.Space);
          }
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
          sb.appendString('&#00;');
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
          if (charCode < 32) {
            sb.appendCharCode(9216 + charCode);
          } else {
            sb.appendCharCode(charCode);
          }
      }
    }

    charOffset += producedCharacters;
    visibleColumn += charWidth;

    // A range that covers no character has already been closed above, and
    // must not be consumed here.
    if (fixedWidthRange != null &&
        (fixedWidthRange['startOffset'] as int) <
            (fixedWidthRange['endOffset'] as int) &&
        charIndex + 1 == (fixedWidthRange['endOffset'] as int)) {
      sb.appendString('</span>');
      spanOpen = false;
      fixedWidthRangeIndex++;
    }
  }
  if (spanOpen) {
    sb.appendString('</span>');
  }

  charOffsets.add(charOffset);
  visibleColumns.add(visibleColumn);

  sb.appendString('</div>');

  return <List<int>>[charOffsets, visibleColumns, spanStartOffsets];
}

/// 1:1: `readLineBreaks` (module-private).
List<int>? readLineBreaks(Object range, Object lineDomNode, String lineContent,
    List<int> charOffsets, List<int> spanStartOffsets) {
  if (lineContent.length <= 1) {
    return null;
  }
  final List<Object> spans =
      ((lineDomNode as dynamic).children as List).cast<Object>();

  final List<int> breakOffsets = <int>[];
  try {
    discoverBreaks(range, spans, charOffsets, spanStartOffsets, 0, null,
        lineContent.length - 1, null, breakOffsets);
  } catch (err) {
    return null;
  }

  if (breakOffsets.isEmpty) {
    return null;
  }

  breakOffsets.add(lineContent.length);
  return breakOffsets;
}

/// 1:1: `discoverBreaks` (module-private).
void discoverBreaks(
  Object range,
  List<Object> spans,
  List<int> charOffsets,
  List<int> spanStartOffsets,
  int low,
  num? lowTop,
  int high,
  num? highTop,
  List<int> result,
) {
  if (low == high) {
    return;
  }

  lowTop = lowTop ?? readLineTop(range, spans, charOffsets, spanStartOffsets, low);
  highTop =
      highTop ?? readLineTop(range, spans, charOffsets, spanStartOffsets, high);

  if (((lowTop! - highTop!).abs()) <= 0.1) {
    // same line
    return;
  }

  // there is at least one line break between these two offsets
  if (low + 1 == high) {
    // the two characters are adjacent, so the line break must be exactly
    // between them
    result.add(high);
    return;
  }

  final int mid = low + (((high - low) / 2).toInt());
  final num midTop =
      readLineTop(range, spans, charOffsets, spanStartOffsets, mid);
  discoverBreaks(range, spans, charOffsets, spanStartOffsets, low, lowTop, mid,
      midTop, result);
  discoverBreaks(range, spans, charOffsets, spanStartOffsets, mid, midTop, high,
      highTop, result);
}

/// The top of the line that the character at `charIndex` is on.
num readLineTop(Object range, List<Object> spans, List<int> charOffsets,
    List<int> spanStartOffsets, int charIndex) {
  for (int i = charIndex; i >= 0; i--) {
    final List<dynamic> rects = readClientRect(
        range, spans, charOffsets[i], charOffsets[i + 1], spanStartOffsets);
    if (rects.isNotEmpty) {
      return rects[0].top as num;
    }
  }
  for (int i = charIndex + 1; i < charOffsets.length - 1; i++) {
    final List<dynamic> rects = readClientRect(
        range, spans, charOffsets[i], charOffsets[i + 1], spanStartOffsets);
    if (rects.isNotEmpty) {
      return rects[0].top as num;
    }
  }
  throw StateError('No character of the line has client rects');
}

/// 1:1: `readClientRect` (module-private).
List<dynamic> readClientRect(Object range, List<Object> spans, int startOffset,
    int endOffset, List<int> spanStartOffsets) {
  if (spanStartOffsets.isEmpty) {
    (range as dynamic)
        .setStart((spans[(startOffset / _SPAN_MODULO_LIMIT).toInt()] as dynamic).firstChild,
            startOffset % _SPAN_MODULO_LIMIT);
    (range as dynamic)
        .setEnd((spans[(endOffset / _SPAN_MODULO_LIMIT).toInt()] as dynamic).firstChild,
            endOffset % _SPAN_MODULO_LIMIT);
    return (range as dynamic).getClientRects() as List<dynamic>;
  }
  // A character lies within the text of a single span.
  final int spanIndex = findSpanIndex(spanStartOffsets, startOffset);
  final Object text = (spans[spanIndex] as dynamic).firstChild;
  (range as dynamic).setStart(text, startOffset - spanStartOffsets[spanIndex]);
  (range as dynamic).setEnd(text, endOffset - spanStartOffsets[spanIndex]);
  return (range as dynamic).getClientRects() as List<dynamic>;
}

/// 1:1: `findSpanIndex` (module-private).
int findSpanIndex(List<int> spanStartOffsets, int offset) {
  int low = 0;
  int high = spanStartOffsets.length;
  while (low < high) {
    final int mid = (low + high) >>> 1;
    if (spanStartOffsets[mid] <= offset) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low - 1;
}

int _maxI(int a, int b) => a > b ? a : b;
