// P5 of docs/monaco_flutter_引擎接管方案.md §4: folding semantics come from the
// engine.
//
// The component layer used to walk its own region list to decide which lines are
// visible, and `visibleLines` (P2) pushed a hand-computed `start + 1 .. end`
// hidden range into the engine's view model. Two implementations of the same
// rule, which is exactly the duplication P5 is supposed to remove.
//
// The engine's rule lives in `HiddenRangeModel.updateHiddenRanges`:
//   * a collapsed region hides `startLineNumber + 1 .. endLineNumber`
//     (the first line stays visible — that is the line the fold glyph sits on),
//   * a region contained inside an already-collapsed region is ignored.
//
// This file is that algorithm, extracted so both the component layer and the
// engine hand-off compute the identical set.

import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;

/// One collapsed fold region, in model lines (1-based, inclusive).
class FoldSpan {
  const FoldSpan(this.startLine, this.endLine);

  final int startLine;
  final int endLine;

  @override
  String toString() => 'FoldSpan($startLine..$endLine)';
}

/// Computes the hidden line ranges for [collapsed] regions.
///
/// 1:1: `HiddenRangeModel.updateHiddenRanges` — same `+1` on the start line, same
/// "ignore nested" rule, same output order.
///
/// [maxDocumentLine] is only used to drop spans that have become invalid after
/// an edit shrank the document (the engine handles that through its decoration
/// tracking, which the component layer does not have yet).
List<Range> computeHiddenRanges(
  List<FoldSpan> collapsed, {
  int? maxDocumentLine,
}) {
  // The engine iterates regions in document order; a caller's list may not be
  // sorted, so normalise first (stable for equal starts, matching FoldingRegions
  // which never emits two regions with the same start).
  final List<FoldSpan> ordered = List<FoldSpan>.of(collapsed)
    ..sort((FoldSpan a, FoldSpan b) => a.startLine.compareTo(b.startLine));

  final List<Range> out = <Range>[];
  double lastCollapsedStart = double.maxFinite; // 1:1: Number.MAX_VALUE
  int lastCollapsedEnd = -1;

  for (final FoldSpan span in ordered) {
    if (span.endLine <= span.startLine) {
      // A zero-height fold hides nothing; the engine never creates one, but a
      // component-layer caller might.
      continue;
    }
    if (maxDocumentLine != null && span.startLine >= maxDocumentLine) {
      continue;
    }

    final int startLineNumber = span.startLine + 1; // first line is not hidden
    final int endLineNumber =
        maxDocumentLine == null || span.endLine <= maxDocumentLine
            ? span.endLine
            : maxDocumentLine;

    if (lastCollapsedStart <= startLineNumber &&
        endLineNumber <= lastCollapsedEnd) {
      // ignore ranges contained in collapsed regions
      continue;
    }

    out.add(Range(startLineNumber, 1, endLineNumber, 1));
    lastCollapsedStart = startLineNumber.toDouble();
    lastCollapsedEnd = endLineNumber;
  }
  return out;
}

/// The model lines left visible given [hidden] ranges.
///
/// Kept next to [computeHiddenRanges] so the two can never disagree about the
/// `+1` rule.
List<int> visibleModelLines(int lineCount, List<Range> hidden) {
  final List<int> out = <int>[];
  int line = 1;
  int hiddenIndex = 0;
  while (line <= lineCount) {
    // Skip every hidden run that starts at or before this line.
    while (hiddenIndex < hidden.length &&
        hidden[hiddenIndex].endLineNumber < line) {
      hiddenIndex++;
    }
    if (hiddenIndex < hidden.length &&
        line >= hidden[hiddenIndex].startLineNumber &&
        line <= hidden[hiddenIndex].endLineNumber) {
      // Inside a hidden run: jump past it without emitting.
      line = hidden[hiddenIndex].endLineNumber + 1;
      hiddenIndex++;
      continue;
    }
    out.add(line);
    line++;
  }
  return out;
}

