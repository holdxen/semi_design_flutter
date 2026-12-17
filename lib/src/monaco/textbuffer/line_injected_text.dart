// Injected text on a model line: `LineInjectedText` from VS Code's
// `src/vs/editor/common/textModelEvents.ts`.
//
// A decoration with `before` / `after` options injects text at its range's
// start / end column. The model exposes those injections through
// `TextModel.getLineInjectedText`; view models and the line-projection layer
// use [LineInjectedText.applyInjectedText] to build the rendered line text and
// [LineInjectedText.getFixedWidthInjectedTextRanges] to know which rendered
// ranges occupy a fixed em width.
//
// Faithful details kept from upstream:
//  * a decoration only contributes injected text when its options actually
//    occupy horizontal space: non-empty `content`, or a positive `widthInEm`
//    (width-only injections such as inline hints);
//  * `before` injections are ordered before `after` injections at the same
//    column (order 0 vs 1), and the sort is stable so decorations created
//    earlier at the same position come first;
//  * `applyInjectedText` assumes the injections are sorted by column, which is
//    what [fromDecorations] returns;
//  * fixed-width ranges are laid out after the cumulative injected content, so
//    same-column injections never overlap.
//
// Dart difference: `IModelDecorationOptions.before/after` are typed `Object?` on
// the shared options carrier (`ModelDecorationInjectedTextOptions` or a raw
// map); [LineInjectedText.fromDecorations] normalises them through
// `ModelDecorationInjectedTextOptions.from` like `_normalizeOptions` does.

import 'decorations.dart'
    show ModelDecoration, ModelDecorationInjectedTextOptions;

/// 1:1: `FixedWidthInjectedTextRange` — the span of `applyInjectedText(...)`
/// rendered at a fixed width (`widthInEm`).
class FixedWidthInjectedTextRange {
  const FixedWidthInjectedTextRange({
    required this.startOffset,
    required this.endOffset,
    required this.widthInEm,
  });

  final int startOffset;
  final int endOffset;
  final double widthInEm;

  @override
  String toString() =>
      'FixedWidthInjectedTextRange($startOffset..$endOffset, ${widthInEm}em)';
}

/// 1:1: `LineInjectedText` — one injected text run on a line.
class LineInjectedText {
  const LineInjectedText(
    this.ownerId,
    this.lineNumber,
    this.column,
    this.options,
    this.order,
  );

  final int ownerId;
  final int lineNumber;
  final int column;
  final ModelDecorationInjectedTextOptions options;

  /// 0 for `before` injections, 1 for `after` injections.
  final int order;

  /// Whether [options] reserves horizontal space (non-empty content or a
  /// positive `widthInEm`).
  static bool _occupiesHorizontalSpace(
      ModelDecorationInjectedTextOptions options) {
    final double? widthInEm = options.widthInEm;
    return options.content.isNotEmpty ||
        (widthInEm != null && widthInEm > 0);
  }

  /// 1:1: `LineInjectedText.applyInjectedText(lineText, injectedTexts)`.
  ///
  /// Inserts each injection at `column - 1` of the *original* line text.
  /// [injectedTexts] must be sorted by column (as [fromDecorations] returns).
  static String applyInjectedText(
      String lineText, List<LineInjectedText>? injectedTexts) {
    if (injectedTexts == null || injectedTexts.isEmpty) {
      return lineText;
    }
    final StringBuffer result = StringBuffer();
    int lastOriginalOffset = 0;
    for (final LineInjectedText injectedText in injectedTexts) {
      final int columnOffset = injectedText.column - 1;
      result.write(
          _jsSubstring(lineText, lastOriginalOffset, columnOffset));
      lastOriginalOffset = columnOffset;
      result.write(injectedText.options.content);
    }
    result.write(
        _jsSubstring(lineText, lastOriginalOffset, lineText.length));
    return result.toString();
  }

  /// 1:1: `LineInjectedText.fromDecorations(decorations)`.
  ///
  /// Turns decorations carrying `before` / `after` options into sorted
  /// [LineInjectedText] runs. Decorations whose options occupy no horizontal
  /// space are skipped. The sort is stable (decoration creation order wins when
  /// line, column and order are equal), matching JavaScript's `Array.sort`.
  static List<LineInjectedText> fromDecorations(
      List<ModelDecoration> decorations) {
    final List<LineInjectedText> result = <LineInjectedText>[];
    for (final ModelDecoration decoration in decorations) {
      final Object? rawBefore = decoration.options.before;
      if (rawBefore != null) {
        final ModelDecorationInjectedTextOptions before =
            ModelDecorationInjectedTextOptions.from(rawBefore);
        if (_occupiesHorizontalSpace(before)) {
          result.add(LineInjectedText(
            decoration.ownerId,
            decoration.range.startLineNumber,
            decoration.range.startColumn,
            before,
            0,
          ));
        }
      }
      final Object? rawAfter = decoration.options.after;
      if (rawAfter != null) {
        final ModelDecorationInjectedTextOptions after =
            ModelDecorationInjectedTextOptions.from(rawAfter);
        if (_occupiesHorizontalSpace(after)) {
          result.add(LineInjectedText(
            decoration.ownerId,
            decoration.range.endLineNumber,
            decoration.range.endColumn,
            after,
            1,
          ));
        }
      }
    }
    // Stable sort: tie-break equal (line, column, order) by insertion index.
    final List<int> indices = List<int>.generate(result.length, (int i) => i);
    indices.sort((int a, int b) {
      final LineInjectedText left = result[a];
      final LineInjectedText right = result[b];
      if (left.lineNumber != right.lineNumber) {
        return left.lineNumber - right.lineNumber;
      }
      if (left.column != right.column) {
        return left.column - right.column;
      }
      if (left.order != right.order) {
        return left.order - right.order;
      }
      return a - b;
    });
    return <LineInjectedText>[for (final int index in indices) result[index]];
  }

  /// 1:1: `LineInjectedText.getFixedWidthInjectedTextRanges(injectedTexts)`.
  ///
  /// Returns the rendered spans that reserve a fixed width. Width-only injected
  /// text (empty content, positive [ModelDecorationInjectedTextOptions.widthInEm])
  /// yields an empty `[startOffset, endOffset)` range.
  static List<FixedWidthInjectedTextRange> getFixedWidthInjectedTextRanges(
      List<LineInjectedText>? injectedTexts) {
    final List<FixedWidthInjectedTextRange> result =
        <FixedWidthInjectedTextRange>[];
    int injectedTextLength = 0;
    for (final LineInjectedText injectedText
        in injectedTexts ?? const <LineInjectedText>[]) {
      final int length = injectedText.options.content.length;
      final int startOffset = injectedText.column - 1 + injectedTextLength;
      final int endOffset = startOffset + length;
      final double? widthInEm = injectedText.options.widthInEm;
      if (widthInEm != null) {
        result.add(FixedWidthInjectedTextRange(
          startOffset: startOffset,
          endOffset: endOffset,
          widthInEm: widthInEm,
        ));
      }
      injectedTextLength += length;
    }
    return result;
  }

  /// 1:1: `LineInjectedText.withText(text)` — a copy with different content.
  LineInjectedText withText(String text) => LineInjectedText(
        ownerId,
        lineNumber,
        column,
        ModelDecorationInjectedTextOptions(
          content: text,
          inlineClassName: options.inlineClassName,
          inlineClassNameAffectsLetterSpacing:
              options.inlineClassNameAffectsLetterSpacing,
          widthInEm: options.widthInEm,
          attachedData: options.attachedData,
          cursorStops: options.cursorStops,
          tokens: options.tokens,
        ),
        order,
      );

  @override
  String toString() => 'LineInjectedText($ownerId, $lineNumber:$column, '
      'order $order, "${options.content}")';
}

/// JavaScript `String.prototype.substring` semantics (swap when `start > end`),
/// so [LineInjectedText.applyInjectedText] also behaves like upstream for an
/// unsorted injection list.
String _jsSubstring(String text, int start, int end) {
  int a = start.clamp(0, text.length);
  int b = end.clamp(0, text.length);
  if (a > b) {
    final int swap = a;
    a = b;
    b = swap;
  }
  return text.substring(a, b);
}
