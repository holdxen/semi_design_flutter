// Port of VSCode `src/vs/editor/common/diff/verifyLinesDiff.ts` (`bfbf12b35b9`).
//
// Upstream:
//
// ```ts
// export type LinesDiffValidity = 'valid' | 'invalid' | 'unverified';
//
// export function verifyLinesDiff(diff: LinesDiff, originalLines: string[],
//     modifiedLines: string[], ignoreTrimWhitespace: boolean): LinesDiffValidity {
//   if (diff.changes.some(c => !c.innerChanges)) { return 'unverified'; }
//   try {
//     const edit = DetailedLineRangeMapping.toTextEdit(
//       diff.changes, new ArrayText(modifiedLines));
//     const actual = edit.normalize().apply(new ArrayText(originalLines));
//     if (!ignoreTrimWhitespace) {
//       return actual === modifiedLines.join('\n') ? 'valid' : 'invalid';
//     }
//     const actualLines = actual.split('\n');
//     return actualLines.length === modifiedLines.length
//       && actualLines.every((line, i) => line.trim() === modifiedLines[i].trim())
//       ? 'valid' : 'invalid';
//   } catch {
//     return 'invalid';
//   }
// }
// ```
//
// `DetailedLineRangeMapping.toTextEdit` / `TextEdit.normalize` / `TextEdit.apply`
// and `ArrayText.getValueOfRange` are reproduced below (the Dart port's
// `range_mapping.dart` deliberately carries no edit/AbstractText methods — its
// header says so), so the heuristic stays byte-for-byte the upstream one. The
// helpers work on a `join('\n')` projection of the line arrays, which is exactly
// what upstream's `ArrayText` builds internally (`PositionOffsetTransformer`
// over `getValue()`).

import 'dart:math' as math;

import '../textbuffer/range.dart';
import 'lines_diff_computer.dart';
import 'range_mapping.dart';

/// Whether a diff is correct: applying its inner changes to the original
/// reproduces the modified text.
///
/// `unverified` if the diff has changes without inner changes, which cannot be
/// checked.
enum LinesDiffValidity { valid, invalid, unverified }

/// Checks that applying the inner changes of [diff] to [originalLines]
/// reproduces [modifiedLines].
///
/// When [ignoreTrimWhitespace] is true, lines only need to agree after trimming.
///
/// 1:1: `verifyLinesDiff` in `verifyLinesDiff.ts`.
LinesDiffValidity verifyLinesDiff(
  LinesDiff diff,
  List<String> originalLines,
  List<String> modifiedLines,
  bool ignoreTrimWhitespace,
) {
  if (diff.changes.any(
    (DetailedLineRangeMapping change) => change.innerChanges == null,
  )) {
    return LinesDiffValidity.unverified;
  }
  try {
    // `DetailedLineRangeMapping.toTextEdit(diff.changes, new ArrayText(modifiedLines))`.
    final List<_TextReplacement> replacements = <_TextReplacement>[];
    for (final DetailedLineRangeMapping change in diff.changes) {
      for (final RangeMapping inner in change.innerChanges ?? const <RangeMapping>[]) {
        replacements.add(
          _TextReplacement(
            inner.originalRange,
            _getValueOfRange(modifiedLines, inner.modifiedRange),
          ),
        );
      }
    }
    // `TextEdit.fromParallelReplacementsUnsorted` sorts by
    // `Range.compareRangesUsingStarts`; `toTextEdit` already receives sorted
    // mappings, but sorting keeps the apply step safe for hand-built diffs.
    replacements.sort(_compareReplacements);
    final List<_TextReplacement> normalized = _normalize(replacements);
    final String actual = _apply(normalized, originalLines);
    if (!ignoreTrimWhitespace) {
      return actual == modifiedLines.join('\n')
          ? LinesDiffValidity.valid
          : LinesDiffValidity.invalid;
    }
    final List<String> actualLines = actual.split('\n');
    if (actualLines.length != modifiedLines.length) {
      return LinesDiffValidity.invalid;
    }
    for (int i = 0; i < actualLines.length; i++) {
      if (actualLines[i].trim() != modifiedLines[i].trim()) {
        return LinesDiffValidity.invalid;
      }
    }
    return LinesDiffValidity.valid;
  } catch (_) {
    return LinesDiffValidity.invalid;
  }
}

/// `Range.compareRangesUsingStarts`: start line, start column, end line,
/// end column.
int _compareReplacements(_TextReplacement a, _TextReplacement b) {
  final Range ra = a.range;
  final Range rb = b.range;
  int compare = ra.startLineNumber.compareTo(rb.startLineNumber);
  if (compare != 0) return compare;
  compare = ra.startColumn.compareTo(rb.startColumn);
  if (compare != 0) return compare;
  compare = ra.endLineNumber.compareTo(rb.endLineNumber);
  if (compare != 0) return compare;
  return ra.endColumn.compareTo(rb.endColumn);
}

/// `TextEdit.normalize()`: joins touching edits and removes empty edits.
List<_TextReplacement> _normalize(List<_TextReplacement> replacements) {
  final List<_TextReplacement> result = <_TextReplacement>[];
  for (final _TextReplacement replacement in replacements) {
    if (result.isNotEmpty &&
        result.last.range.getEndPosition().lineNumber ==
            replacement.range.getStartPosition().lineNumber &&
        result.last.range.getEndPosition().column ==
            replacement.range.getStartPosition().column) {
      final _TextReplacement last = result.last;
      result[result.length - 1] = _TextReplacement(
        // `last.range.plusRange(r.range)`.
        Range.plusRange(last.range, replacement.range),
        last.text + replacement.text,
      );
    } else if (!replacement.isEmpty) {
      result.add(replacement);
    }
  }
  return result;
}

/// `TextEdit.apply(text)`: concatenates the unedited gaps with the replacement
/// texts, in `replacements` order (sorted, non-overlapping).
String _apply(List<_TextReplacement> replacements, List<String> lines) {
  final List<int> lineStarts = _lineStarts(lines);
  final String text = lines.join('\n');
  final StringBuffer result = StringBuffer();
  int lastEditEnd = 0;
  for (final _TextReplacement replacement in replacements) {
    final int editStart = _offsetOf(lineStarts, lines, replacement.range.startLineNumber, replacement.range.startColumn);
    final int editEnd = _offsetOf(lineStarts, lines, replacement.range.endLineNumber, replacement.range.endColumn);
    if (editStart > lastEditEnd) {
      result.write(text.substring(lastEditEnd, editStart));
    } else if (editStart < lastEditEnd) {
      // `TextEdit`'s constructor asserts adjacent items; an overlap is an
      // invalid edit, which `verifyLinesDiff` maps to `'invalid'`.
      throw ArgumentError(
        'Overlapping replacements: $lastEditEnd > $editStart',
      );
    }
    result.write(replacement.text);
    lastEditEnd = editEnd;
  }
  if (lastEditEnd < text.length) {
    result.write(text.substring(lastEditEnd));
  }
  return result.toString();
}

int _offsetOf(
  List<int> lineStarts,
  List<String> lines,
  int lineNumber,
  int column,
) {
  final int lineIndex = math.min(math.max(lineNumber - 1, 0), lines.length - 1);
  final int lineLength = lines[lineIndex].length;
  final int clampedColumn = math.min(math.max(column - 1, 0), lineLength);
  return lineStarts[lineIndex] + clampedColumn;
}

List<int> _lineStarts(List<String> lines) {
  final List<int> starts = <int>[];
  int offset = 0;
  for (final String line in lines) {
    starts.add(offset);
    offset += line.length + 1;
  }
  return starts;
}

/// `ArrayText.getValueOfRange(range)` (JS `substring` clamps out-of-range
/// columns instead of throwing, which this matches).
String _getValueOfRange(List<String> lines, Range range) {
  final int startLine = math.min(math.max(range.startLineNumber, 1), lines.length);
  final int endLine = math.min(math.max(range.endLineNumber, 1), lines.length);
  if (startLine == endLine) {
    final String line = lines[startLine - 1];
    return _substring(line, range.startColumn - 1, range.endColumn - 1);
  }
  final StringBuffer result = StringBuffer();
  result.write(_substring(lines[startLine - 1], range.startColumn - 1, null));
  for (int line = startLine + 1; line < endLine; line++) {
    result.write('\n');
    result.write(lines[line - 1]);
  }
  result.write('\n');
  result.write(_substring(lines[endLine - 1], 0, range.endColumn - 1));
  return result.toString();
}

/// JS `String.prototype.substring(begin, end)`: clamps to `[0, length]`, and
/// swaps the arguments when `begin > end`.
String _substring(String text, int begin, int? end) {
  int start = math.min(math.max(begin, 0), text.length);
  int stop = end == null ? text.length : math.min(math.max(end, 0), text.length);
  if (start > stop) {
    final int swap = start;
    start = stop;
    stop = swap;
  }
  return text.substring(start, stop);
}

/// `TextReplacement`: a range of the original text plus its replacement text.
class _TextReplacement {
  const _TextReplacement(this.range, this.text);

  final Range range;
  final String text;

  /// `TextReplacement.isEmpty`: the range is empty and the text is empty.
  bool get isEmpty => range.isEmptyRange() && text.isEmpty;
}
