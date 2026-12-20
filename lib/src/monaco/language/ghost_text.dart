// Port of VS Code `contrib/inlineCompletions/browser/model/ghostText.ts` and
// `computeGhostText.ts` (VS Code `bfbf12b35b9`).
//
// Ghost text is the part of an inline suggestion that is rendered without
// modifying the document: `computeGhostText` diffs the provider's replacement
// text against the text the edit would replace (`singleTextRemoveCommonPrefix`
// first, indentation handling next), and returns the insertable parts.
// `GhostTextPart(preview: true)` is the preview suffix of a suggest preview
// (`previewSuffixLength`); inline completions always pass 0.
import 'dart:math' as math;
import 'dart:typed_data';

import '../controller/editor_options.dart' show MonacoInlineSuggestMode;
import '../diff/diff_change.dart' show DiffChange;
import '../diff/lcs_diff.dart' show ISequence, LcsDiff;
import '../diff/string_edit.dart' show TextEdit, TextReplacement;
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'inline_completion.dart' show singleTextRemoveCommonPrefix;

/// 1:1: `strings.getLeadingWhitespace` length of leading spaces/tabs.
int _leadingWhitespaceLength(String str) {
  int i = 0;
  for (; i < str.length; i++) {
    final int ch = str.codeUnitAt(i);
    if (ch != 0x20 && ch != 0x09) break;
  }
  return i;
}

/// 1:1: `base/common/strings.ts#splitLines` — splits on `\r\n`, `\r`, `\n`.
List<String> _splitLines(String value) => value.split(RegExp(r'\r\n|\r|\n'));

/// 1:1: `GhostText` (`model/ghostText.ts`): one line of insertable parts.
class GhostText {
  GhostText(this.lineNumber, List<GhostTextPart> parts)
    : parts = List<GhostTextPart>.unmodifiable(parts) {
    for (int i = 1; i < parts.length; i++) {
      if (parts[i - 1].column > parts[i].column) {
        throw ArgumentError('Ghost text parts must be ordered by column');
      }
    }
  }

  final int lineNumber;
  final List<GhostTextPart> parts;

  bool equals(GhostText other) {
    if (lineNumber != other.lineNumber || parts.length != other.parts.length) {
      return false;
    }
    for (int i = 0; i < parts.length; i++) {
      if (!parts[i].equals(other.parts[i])) return false;
    }
    return true;
  }

  /// 1:1: `render(documentText, debug)`: inserts the parts into the line.
  String render(String documentText, {bool debug = false}) {
    return TextEdit(<TextReplacement>[
      for (final GhostTextPart p in parts)
        TextReplacement(
          Range.fromPositions(Position(lineNumber, p.column)),
          debug ? '[${p.lines.join('\n')}]' : p.lines.join('\n'),
        ),
    ]).applyToString(documentText);
  }

  /// 1:1: `renderForScreenReader(lineText)`.
  String renderForScreenReader(String lineText) {
    if (parts.isEmpty) return '';
    final GhostTextPart lastPart = parts[parts.length - 1];
    final String cappedLineText = lastPart.column - 1 <= lineText.length
        ? lineText.substring(0, lastPart.column - 1)
        : lineText;
    final String text = TextEdit(<TextReplacement>[
      for (final GhostTextPart p in parts)
        TextReplacement(
          Range.fromPositions(Position(1, p.column)),
          p.lines.join('\n'),
        ),
    ]).applyToString(cappedLineText);
    final int firstColumn = parts[0].column - 1;
    return text.length < firstColumn ? '' : text.substring(firstColumn);
  }

  /// 1:1: `isEmpty()`.
  bool get isEmpty => parts.every((GhostTextPart p) => p.lines.isEmpty);

  /// 1:1: `lineCount`.
  int get lineCount =>
      1 +
      parts.fold<int>(0, (int r, GhostTextPart p) => r + p.lines.length - 1);
}

/// 1:1: `GhostTextPart` (`model/ghostText.ts`).
class GhostTextPart {
  GhostTextPart(this.column, this.text, this.preview)
    : lines = List<String>.unmodifiable(_splitLines(text));

  final int column;
  final String text;

  /// `preview`: the part is the preview suffix of a suggest preview.
  final bool preview;

  final List<String> lines;

  bool equals(GhostTextPart other) {
    if (column != other.column || lines.length != other.lines.length) {
      return false;
    }
    for (int i = 0; i < lines.length; i++) {
      if (lines[i] != other.lines[i]) return false;
    }
    return true;
  }

  @override
  String toString() =>
      'GhostTextPart($column, ${lines.join(r'\n')}, preview: $preview)';
}

class _IntSequence implements ISequence {
  _IntSequence(this._elements);
  final Int32List _elements;

  @override
  Object getElements() => _elements;

  @override
  String? getStrictElement(int index) => null;
}

/// 1:1: `computeGhostText(edit, model, mode, cursorPosition,
/// previewSuffixLength)` (`model/computeGhostText.ts:19-118`).
///
/// Returns null when the edit's diff cannot be rendered as ghost text (the
/// edit would delete existing text, a change is multi-line, `mode: 'prefix'`
/// finds more than one insertion, or `subwordSmart` would put ghost text
/// before [cursorPosition]).
GhostText? computeGhostText({
  required TextReplacement edit,
  required Document model,
  required MonacoInlineSuggestMode mode,
  Position? cursorPosition,
  int previewSuffixLength = 0,
}) {
  TextReplacement e = singleTextRemoveCommonPrefix(edit, model);

  if (e.range.endLineNumber != e.range.startLineNumber) {
    // This edit might span multiple lines, but the first lines must be a
    // common prefix.
    return null;
  }

  final String sourceLine = model.getLineContent(e.range.startLineNumber);
  final int sourceIndentationLength = _leadingWhitespaceLength(sourceLine);

  final bool suggestionTouchesIndentation =
      e.range.startColumn - 1 <= sourceIndentationLength;
  if (suggestionTouchesIndentation) {
    final int suggestionAddedIndentationLength = _leadingWhitespaceLength(
      e.text,
    );
    final String replacedIndentation = sourceLine.substring(
      e.range.startColumn - 1,
      sourceIndentationLength,
    );
    final Position startPosition = e.range.getStartPosition();
    final Position endPosition = e.range.getEndPosition();
    final Position newStartPosition =
        startPosition.column + replacedIndentation.length <= endPosition.column
        ? startPosition.delta(deltaColumn: replacedIndentation.length)
        : endPosition;
    final Range rangeThatDoesNotReplaceIndentation = Range.fromPositions(
      newStartPosition,
      endPosition,
    );
    final String suggestionWithoutIndentationChange =
        e.text.startsWith(replacedIndentation)
        // Adds more indentation without changing existing indentation: we can
        // add ghost text for this.
        ? e.text.substring(replacedIndentation.length)
        // Changes or removes existing indentation. Only add ghost text for the
        // non-indentation part.
        : e.text.substring(suggestionAddedIndentationLength);
    e = TextReplacement(
      rangeThatDoesNotReplaceIndentation,
      suggestionWithoutIndentationChange,
    );
  }

  // This is a single line string.
  final String valueToBeReplaced = model.getValueInRange(
    model.validateRangeRelaxed(e.range),
  );

  final List<DiffChange>? changes = _cachingDiff(valueToBeReplaced, e.text);
  if (changes == null) {
    // No ghost text in case the diff would be too slow to compute.
    return null;
  }

  final int lineNumber = e.range.startLineNumber;
  final List<GhostTextPart> parts = <GhostTextPart>[];

  if (mode == MonacoInlineSuggestMode.prefix) {
    final List<DiffChange> filteredChanges = changes
        .where((DiffChange c) => c.originalLength == 0)
        .toList();
    if (filteredChanges.length > 1 ||
        (filteredChanges.length == 1 &&
            filteredChanges[0].originalStart != valueToBeReplaced.length)) {
      // Prefixes only have a single change.
      return null;
    }
  }

  final int previewStartInCompletionText = e.text.length - previewSuffixLength;

  for (final DiffChange c in changes) {
    final int insertColumn =
        e.range.startColumn + c.originalStart + c.originalLength;

    if (mode == MonacoInlineSuggestMode.subwordSmart &&
        cursorPosition != null &&
        cursorPosition.lineNumber == e.range.startLineNumber &&
        insertColumn < cursorPosition.column) {
      // No ghost text before cursor.
      return null;
    }

    if (c.originalLength > 0) {
      return null;
    }

    if (c.modifiedLength == 0) {
      continue;
    }

    final int modifiedEnd = c.modifiedStart + c.modifiedLength;
    final int nonPreviewTextEnd = math.max(
      c.modifiedStart,
      math.min(modifiedEnd, previewStartInCompletionText),
    );
    final String nonPreviewText = e.text.substring(
      c.modifiedStart,
      nonPreviewTextEnd,
    );
    final String italicText = e.text.substring(
      nonPreviewTextEnd,
      math.max(c.modifiedStart, modifiedEnd),
    );

    if (nonPreviewText.isNotEmpty) {
      parts.add(GhostTextPart(insertColumn, nonPreviewText, false));
    }
    if (italicText.isNotEmpty) {
      parts.add(GhostTextPart(insertColumn, italicText, true));
    }
  }

  return GhostText(lineNumber, parts);
}

class _DiffCacheEntry {
  const _DiffCacheEntry(this.originalValue, this.newValue, this.changes);
  final String originalValue;
  final String newValue;
  final List<DiffChange>? changes;
}

_DiffCacheEntry? _lastDiffRequest;

/// 1:1: `cachingDiff(originalValue, newValue)` (`computeGhostText.ts:120-145`).
List<DiffChange>? _cachingDiff(String originalValue, String newValue) {
  final _DiffCacheEntry? last = _lastDiffRequest;
  if (last != null &&
      last.originalValue == originalValue &&
      last.newValue == newValue) {
    return last.changes;
  }
  List<DiffChange>? changes = smartDiff(originalValue, newValue, true);
  if (changes != null) {
    final int deletedChars = _deletedCharacters(changes);
    if (deletedChars > 0) {
      // For performance reasons, don't compute diff if there is nothing to
      // improve.
      final List<DiffChange>? newChanges = smartDiff(
        originalValue,
        newValue,
        false,
      );
      if (newChanges != null && _deletedCharacters(newChanges) < deletedChars) {
        // Disabling smartness seems to be better here.
        changes = newChanges;
      }
    }
  }
  _lastDiffRequest = _DiffCacheEntry(originalValue, newValue, changes);
  return changes;
}

/// 1:1: `deletedCharacters(changes)`.
int _deletedCharacters(List<DiffChange> changes) {
  int sum = 0;
  for (final DiffChange c in changes) {
    sum += c.originalLength;
  }
  return sum;
}

/// 1:1: `smartDiff(originalValue, newValue, smartBracketMatching)`
/// (`computeGhostText.ts:162-214`): an LCS diff whose parenthesis characters
/// are replaced with level/group-specific unique codes when
/// [smartBracketMatching] is true, so nested parentheses align.
List<DiffChange>? smartDiff(
  String originalValue,
  String newValue,
  bool smartBracketMatching,
) {
  if (originalValue.length > 5000 || newValue.length > 5000) {
    // We don't want to work on strings that are too big.
    return null;
  }

  int getMaxCharCode(String val) {
    int maxCharCode = 0;
    for (int i = 0, len = val.length; i < len; i++) {
      final int charCode = val.codeUnitAt(i);
      if (charCode > maxCharCode) {
        maxCharCode = charCode;
      }
    }
    return maxCharCode;
  }

  final int maxCharCode = math.max(
    getMaxCharCode(originalValue),
    getMaxCharCode(newValue),
  );
  int getUniqueCharCode(int id) {
    if (id < 0) {
      throw StateError('unexpected');
    }
    return maxCharCode + id + 1;
  }

  Int32List getElements(String source) {
    int level = 0;
    int group = 0;
    final Int32List characters = Int32List(source.length);
    for (int i = 0, len = source.length; i < len; i++) {
      final int charCode = source.codeUnitAt(i);
      // TODO: support more brackets.
      if (smartBracketMatching && charCode == 0x28 /* ( */ ) {
        final int id = group * 100 + level;
        characters[i] = getUniqueCharCode(2 * id);
        level++;
      } else if (smartBracketMatching && charCode == 0x29 /* ) */ ) {
        level = math.max(level - 1, 0);
        final int id = group * 100 + level;
        characters[i] = getUniqueCharCode(2 * id + 1);
        if (level == 0) {
          group++;
        }
      } else {
        characters[i] = charCode;
      }
    }
    return characters;
  }

  final Int32List elements1 = getElements(originalValue);
  final Int32List elements2 = getElements(newValue);

  return LcsDiff(
    _IntSequence(elements1),
    _IntSequence(elements2),
  ).computeDiff(false).changes;
}
