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

/// 1:1: `export enum InjectedTextCursorStops` (`common/model.ts`).
///
/// Upstream keeps the numeric values (`Both = 0`, `Right = 1`, `Left = 2`,
/// `None = 3`); the port stores the value in
/// `ModelDecorationInjectedTextOptions.cursorStops` (typed `Object?` there), so
/// this enum is the typed way to fill that field.
abstract final class InjectedTextCursorStops {
  /// The cursor may stop on both edges of the injected text (the default when
  /// `cursorStops` is unset).
  static const int both = 0;

  /// The cursor may stop only on the right edge.
  static const int right = 1;

  /// The cursor may stop only on the left edge.
  static const int left = 2;

  /// The cursor never stops on the injected text.
  static const int none = 3;
}

/// 1:1: `hasRightCursorStop(cursorStop)` (`modelLineProjectionData.ts`).
///
/// An unset (`null`/`undefined`) `cursorStops` behaves like
/// [InjectedTextCursorStops.both], i.e. both edges are cursor stops.
bool hasRightCursorStop(Object? cursorStop) {
  if (cursorStop == null) return true;
  return cursorStop == InjectedTextCursorStops.right ||
      cursorStop == InjectedTextCursorStops.both;
}

/// 1:1: `hasLeftCursorStop(cursorStop)` (`modelLineProjectionData.ts`).
bool hasLeftCursorStop(Object? cursorStop) {
  if (cursorStop == null) return true;
  return cursorStop == InjectedTextCursorStops.left ||
      cursorStop == InjectedTextCursorStops.both;
}

/// Upstream `PositionAffinity` (`common/model.ts`) restricted to what the
/// injected-text projection distinguishes.
///
/// The view layer's own `PositionAffinity` (`editor_view/view_zones.dart`) only
/// models the two wrap-boundary choices, so it cannot express upstream's
/// `None` / `*OfInjectedText` cases; this enum is the projection-local one.
enum InjectedTextPositionAffinity {
  /// Upstream `PositionAffinity.None` — respect the right cursor stops when an
  /// offset sits exactly after injected text.
  none,

  /// Upstream `PositionAffinity.Left`.
  left,

  /// Upstream `PositionAffinity.Right`.
  right,

  /// Upstream `PositionAffinity.LeftOfInjectedText`.
  leftOfInjectedText,

  /// Upstream `PositionAffinity.RightOfInjectedText`.
  rightOfInjectedText,
}

/// 1:1: the `{ injectedTextIndex, offsetInInputWithInjections, length }` value
/// `ModelLineProjectionData.getInjectedTextAtOffset` returns.
class InjectedTextAtOffset {
  const InjectedTextAtOffset({
    required this.injectedTextIndex,
    required this.offsetInInputWithInjections,
    required this.length,
  });

  final int injectedTextIndex;

  /// Offset of the injected run inside the *input with injections* string.
  final int offsetInInputWithInjections;

  /// Rendered length of the run (0 for a width-only injection).
  final int length;

  @override
  String toString() => 'InjectedTextAtOffset($injectedTextIndex, '
      '$offsetInInputWithInjections..${offsetInInputWithInjections + length})';
}

/// 1:1: the injected-text half of `ModelLineProjectionData`
/// (`common/modelLineProjectionData.ts`), restricted to one unwrapped model
/// line: `breakOffsets = [renderedLineLength]` and
/// `wrappedTextIndentLength = 0`.
///
/// Only the offset/position conversions that injected text changes are ported.
/// They are what makes an inlay hint affect the column mapping and the caret
/// movement: the rendered line is longer than the model line, an offset that
/// falls inside injected text maps back to the injection's model offset, and
/// `cursorStops` decides whether the caret may sit on the right edge.
class InjectedTextProjection {
  InjectedTextProjection(this.injectedTexts)
      : assert(
          injectedTexts.isEmpty ||
              _isSortedByColumn(injectedTexts),
          'injectedTexts must be sorted by column (LineInjectedText order)',
        );

  /// The line's injected runs, sorted by column — exactly what
  /// [LineInjectedText.fromDecorations] (and therefore
  /// `TextModel.getLineInjectedText`) returns.
  final List<LineInjectedText> injectedTexts;

  static bool _isSortedByColumn(List<LineInjectedText> texts) {
    for (int i = 1; i < texts.length; i++) {
      if (texts[i].column < texts[i - 1].column) return false;
    }
    return true;
  }

  /// Total rendered length of the injected runs.
  int get injectedLength {
    int total = 0;
    for (final LineInjectedText text in injectedTexts) {
      total += text.options.content.length;
    }
    return total;
  }

  /// Length of the rendered line (`length(input) + injectedLength`).
  int renderedLength(int lineLength) => lineLength + injectedLength;

  /// 1:1: `translateToOutputPosition(inputOffset, affinity)` for a single
  /// output line. Returns the *rendered* offset of a model offset.
  ///
  /// With the default affinity an offset that sits exactly on an injection
  /// stays before the injected text; `Right` / `RightOfInjectedText` move it
  /// past the injection.
  int translateToOutputOffset(
    int inputOffset, {
    InjectedTextPositionAffinity affinity = InjectedTextPositionAffinity.none,
  }) {
    int result = inputOffset;
    for (final LineInjectedText text in injectedTexts) {
      final int injectionOffset = text.column - 1;
      if (inputOffset < injectionOffset) break;
      if (affinity != InjectedTextPositionAffinity.right &&
          affinity != InjectedTextPositionAffinity.rightOfInjectedText &&
          inputOffset == injectionOffset) {
        break;
      }
      result += text.options.content.length;
    }
    return result;
  }

  /// 1:1: `translateToInputOffset(outputLineIndex, outputOffset)` for a single
  /// output line. An offset inside injected text collapses to the injection's
  /// model offset.
  int translateToInputOffset(int outputOffset) {
    int result = outputOffset;
    for (final LineInjectedText text in injectedTexts) {
      final int injectionOffset = text.column - 1;
      if (result <= injectionOffset) break;
      final int length = text.options.content.length;
      if (result < injectionOffset + length) {
        result = injectionOffset;
      } else {
        result -= length;
      }
    }
    return result;
  }

  /// 1:1: `getInjectedTextAtOffset(offsetInInputWithInjections)`.
  InjectedTextAtOffset? getInjectedTextAtOffset(int outputOffset) {
    int totalInjectedTextLengthBefore = 0;
    for (int i = 0; i < injectedTexts.length; i++) {
      final LineInjectedText text = injectedTexts[i];
      final int length = text.options.content.length;
      final int start = (text.column - 1) + totalInjectedTextLengthBefore;
      final int end = start + length;
      if (start > outputOffset) break;
      if (outputOffset <= end) {
        return InjectedTextAtOffset(
          injectedTextIndex: i,
          offsetInInputWithInjections: start,
          length: length,
        );
      }
      totalInjectedTextLengthBefore += length;
    }
    return null;
  }

  /// 1:1: `normalizeOutputPosition(outputLineIndex, outputOffset, affinity)`
  /// restricted to its injected-text half
  /// (`normalizeOffsetInInputWithInjectionsAroundInjections`).
  ///
  /// This is the caret-movement rule: an offset inside injected text moves to
  /// the left edge, unless the run allows a right cursor stop and the caret
  /// sits on its right edge.
  int normalizeOutputOffset(
    int outputOffset, {
    InjectedTextPositionAffinity affinity = InjectedTextPositionAffinity.none,
  }) {
    final InjectedTextAtOffset? injected = getInjectedTextAtOffset(outputOffset);
    if (injected == null) return outputOffset;
    final int index = injected.injectedTextIndex;
    final Object? cursorStops = injectedTexts[index].options.cursorStops;
    switch (affinity) {
      case InjectedTextPositionAffinity.none:
        if (outputOffset ==
                injected.offsetInInputWithInjections + injected.length &&
            hasRightCursorStop(cursorStops)) {
          return outputOffset;
        }
        int result = injected.offsetInInputWithInjections;
        if (hasLeftCursorStop(cursorStops)) return result;
        int previous = index - 1;
        while (previous >= 0 &&
            injectedTexts[previous].column ==
                injectedTexts[index].column) {
          final Object? previousStops =
              injectedTexts[previous].options.cursorStops;
          if (hasRightCursorStop(previousStops)) break;
          result -= injectedTexts[previous].options.content.length;
          if (hasLeftCursorStop(previousStops)) break;
          previous--;
        }
        return result;
      case InjectedTextPositionAffinity.right:
      case InjectedTextPositionAffinity.rightOfInjectedText:
        int result = injected.offsetInInputWithInjections + injected.length;
        int next = index;
        while (next + 1 < injectedTexts.length &&
            injectedTexts[next + 1].column == injectedTexts[next].column) {
          result += injectedTexts[next + 1].options.content.length;
          next++;
        }
        return result;
      case InjectedTextPositionAffinity.left:
      case InjectedTextPositionAffinity.leftOfInjectedText:
        int result = injected.offsetInInputWithInjections;
        int previous = index;
        while (previous - 1 >= 0 &&
            injectedTexts[previous - 1].column ==
                injectedTexts[previous].column) {
          result -= injectedTexts[previous - 1].options.content.length;
          previous--;
        }
        return result;
    }
  }

  @override
  String toString() =>
      'InjectedTextProjection(${injectedTexts.map((LineInjectedText t) => '${t.column}:${t.options.content}').join(', ')})';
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
