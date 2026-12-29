// Go-to-line input parsing (`contrib/quickAccess/browser/gotoLineQuickAccess.ts`).
//
// Upstream `AbstractGotoLineQuickAccessProvider.parsePosition` turns the text
// typed into the quick input into a target position plus a picker prompt. The
// Dart editor shows a dedicated goto-line bar (Ctrl+G) instead of a quick pick,
// but the accepted syntax and clamping rules are the same:
//
//  * `line`, `line,col`, `line:col`, `line#col` (spaces around numbers are
//    ignored; numbers are parsed like JavaScript `parseInt`, so trailing text
//    is ignored);
//  * negative line numbers count from the end (`-1` is the last line) and all
//    line numbers are clamped to `1..lineCount`;
//  * the column is a *visible* column: tabs advance to the next tab stop and
//    are converted back to the corresponding model column; negative columns
//    count from the end of the line and clamp to `1..maxVisibleColumn`;
//  * a leading `:` selects offset mode (`:<offset>`): offsets are 1-based by
//    default and `0`-based when the zero-based toggle is on; negative offsets
//    count from the end of the buffer; out-of-range offsets clamp to the first
//    or last position.
//
// In the quick pick the first `:` is the quick-access prefix (`:`, and `::`
// selects offsets); the Dart bar strips one leading `:` before calling
// [GotoLineParser.parse] so `:3` means line 3 and `::10` means offset 10, while
// callers that already hold the post-prefix value (like upstream's
// `parsePosition` tests) can pass it directly.
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';

/// Upstream `AbstractGotoLineQuickAccessProvider.GO_TO_LINE_PREFIX`.
const String gotoLinePrefix = ':';

/// Upstream `AbstractGotoLineQuickAccessProvider.GO_TO_OFFSET_PREFIX`.
const String gotoLineOffsetPrefix = '::';

/// Upstream `AbstractGotoLineQuickAccessProvider.ZERO_BASED_OFFSET_STORAGE_KEY`
/// and its application-scoped boolean storage.
///
/// The quick picker shows an `indexZero` toggle button while the input is in
/// offset mode (`::...`). Toggling it persists `gotoLine.useZeroBasedOffset`
/// so the next picker starts with the same mode. The standalone port has no
/// storage service, so the preference lives on [GotoLinePreferences.instance]
/// (an injectable singleton hosts can replace); [GotoLinePreferences.storageKey]
/// is the upstream storage key a host adapter should persist.
class GotoLinePreferences {
  GotoLinePreferences({bool useZeroBasedOffset = false})
    : _useZeroBasedOffset = useZeroBasedOffset;

  /// Upstream storage key `gotoLine.useZeroBasedOffset`.
  static const String storageKey = 'gotoLine.useZeroBasedOffset';

  /// Application-wide default. Hosts that persist settings can pass their own
  /// [GotoLinePreferences] to `SemiCodeEditor.gotoLinePreferences`.
  static final GotoLinePreferences instance = GotoLinePreferences();

  bool _useZeroBasedOffset;

  bool get useZeroBasedOffset => _useZeroBasedOffset;

  set useZeroBasedOffset(bool value) {
    if (_useZeroBasedOffset == value) return;
    _useZeroBasedOffset = value;
  }
}

/// Result of parsing one goto-line input value.
class GotoLineResult {
  const GotoLineResult({
    this.lineNumber,
    this.column = 1,
    required this.label,
    this.inOffsetMode = false,
  });

  /// Target line, or `null` when the input is not a valid position yet.
  final int? lineNumber;

  /// Target model column (1-based).
  final int column;

  /// Prompt shown by the picker item (translated from upstream's `nls` text).
  final String label;

  /// Whether the input was interpreted in offset mode (`:` prefix).
  final bool inOffsetMode;

  bool get isValid => lineNumber != null;

  Position? get position =>
      lineNumber == null ? null : Position(lineNumber!, column);

  /// Upstream `parsePosition`'s `toRange(lineNumber, column)`: the collapsed
  /// range the picker reveals (`revealRangeInCenter`) and decorates while
  /// typing. Null for invalid input (the picker clears its decorations then).
  Range? get range {
    final int? line = lineNumber;
    if (line == null) return null;
    return Range(line, column, line, column);
  }

  /// Upstream picker `item.ariaLabel`: for a valid item the prompt repeats the
  /// resolved position ("Go to line {0}, column {1}. Press Enter to navigate."),
  /// otherwise it is the regular [label].
  String get ariaLabel =>
      isValid ? '按 Enter 转到第 $lineNumber 行第 $column 列。' : label;

  @override
  String toString() =>
      'GotoLineResult(line: $lineNumber, column: $column, '
      'inOffsetMode: $inOffsetMode, label: $label)';
}

/// Parser for goto-line quick input values.
class GotoLineParser {
  const GotoLineParser._();

  /// Parses the raw quick-pick value, i.e. the text the user typed including
  /// the `:` quick-access prefix.
  ///
  /// Upstream `updatePickerAndEditor` trims the picker value and drops exactly
  /// one `:` (`GO_TO_LINE_PREFIX`) before calling `parsePosition`, so `:3`
  /// means line 3 and `::3` means offset 3. Values without a leading `:` are
  /// passed through unchanged, which keeps [parse] usable for callers that
  /// already hold the post-prefix value (upstream's `parsePosition` tests).
  static GotoLineResult parsePickerValue(
    Document model,
    String value, {
    int tabSize = 4,
    bool useZeroBasedOffset = false,
  }) {
    final String trimmed = value.trim();
    final String withoutPrefix = trimmed.startsWith(gotoLinePrefix)
        ? trimmed.substring(gotoLinePrefix.length)
        : trimmed;
    return parse(
      model,
      withoutPrefix,
      tabSize: tabSize,
      useZeroBasedOffset: useZeroBasedOffset,
    );
  }

  /// Parses [value] for [model]. [tabSize] is the model's tab size used for
  /// visible-column conversions; [useZeroBasedOffset] mirrors the upstream
  /// `gotoLine.useZeroBasedOffset` toggle.
  static GotoLineResult parse(
    Document model,
    String value, {
    int tabSize = 4,
    bool useZeroBasedOffset = false,
  }) {
    final int maxLine = model.getLineCount();
    // Python `value.startsWith(':')`: offset mode.
    if (value.startsWith(':')) {
      final int? parsed = _parseInt(value.substring(1));
      final int maxOffset = model.getLength();
      if (parsed == null) {
        return GotoLineResult(
          inOffsetMode: true,
          label: useZeroBasedOffset
              ? '输入要转到的字符位置（0 至 ${maxOffset - 1}）。'
              : '输入要转到的字符位置（1 至 $maxOffset）。',
        );
      }
      int offset = parsed;
      final bool reverse = offset < 0;
      if (!useZeroBasedOffset) {
        // Convert 1-based offset to the model's 0-based offset.
        offset -= offset.sign;
      }
      if (reverse) {
        // Offset from the end of the buffer.
        offset += maxOffset;
      }
      final Position position = model.getPositionAt(offset);
      final int visibleColumn =
          visibleColumnFromColumn(
            model.getLineContent(position.lineNumber),
            position.column,
            tabSize,
          ) +
          1;
      return GotoLineResult(
        lineNumber: position.lineNumber,
        column: position.column,
        inOffsetMode: true,
        label: '按 Enter 转到第 ${position.lineNumber} 行第 $visibleColumn 列。',
      );
    }

    // Support `line,col`, `line:col` and `line#col`.
    final List<String> parts = value.split(RegExp('[,:#]'));
    final int? parsedLine = _parseInt(parts[0].trim());
    if (parts.isEmpty || parsedLine == null) {
      return GotoLineResult(label: '输入要转到的行号（1 至 $maxLine）。');
    }
    // Negative line numbers count from the end; clip to the valid range.
    int lineNumber = parsedLine >= 0 ? parsedLine : (maxLine + 1) + parsedLine;
    lineNumber = lineNumber.clamp(1, maxLine);

    final String lineContent = model.getLineContent(lineNumber);
    // Column numbers are visible columns.
    final int maxColumn =
        visibleColumnFromColumn(
          lineContent,
          model.getLineMaxColumn(lineNumber),
          tabSize,
        ) +
        1;
    final int? parsedColumn = parts.length >= 2
        ? _parseInt(parts[1].trim())
        : null;
    if (parts.length < 2 || parsedColumn == null) {
      return GotoLineResult(
        lineNumber: lineNumber,
        column: 1,
        label: parts.length < 2
            ? '按 Enter 转到第 $lineNumber 行，或输入冒号添加列号。'
            : '按 Enter 转到第 $lineNumber 行，或输入列号（1 至 $maxColumn）。',
      );
    }
    int column = parsedColumn >= 0 ? parsedColumn : maxColumn + parsedColumn;
    column = column.clamp(1, maxColumn);
    final int realColumn = columnFromVisibleColumn(
      lineContent,
      column - 1,
      tabSize,
    );
    return GotoLineResult(
      lineNumber: lineNumber,
      column: realColumn,
      label: '按 Enter 转到第 $lineNumber 行第 $column 列。',
    );
  }

  /// JavaScript `parseInt` prefix semantics (leading whitespace and sign are
  /// accepted, trailing characters are ignored).
  static int? _parseInt(String text) {
    final RegExpMatch? match = RegExp(r'^\s*([+-]?\d+)').firstMatch(text);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }
}

/// Next render tab stop after [visibleColumn] for [tabSize].
int nextGotoLineTabStop(int visibleColumn, int tabSize) =>
    visibleColumn + tabSize - (visibleColumn % tabSize);

/// `CursorColumns.visibleColumnFromColumn`: 1-based model column to 0-based
/// visible column. Mirrors upstream's tab-stop and full-width handling.
int visibleColumnFromColumn(String lineContent, int column, int tabSize) {
  final int limit = (column - 1).clamp(0, lineContent.length);
  int result = 0;
  int offset = 0;
  while (offset < limit) {
    // Upstream iterates the *truncated* prefix (`text = lineContent.substring(0,
    // textLen)`): a column that splits a surrogate pair sees the lone high
    // surrogate as one visible column, not the pair as two.
    final int codePoint = _codePointAt(lineContent, offset, limit);
    final int length = _graphemeLength(lineContent, offset, limit);
    offset += length;
    result = _nextVisibleColumn(codePoint, result, tabSize);
  }
  return result;
}

/// `CursorColumns.columnFromVisibleColumn`: 0-based visible column to 1-based
/// model column, preferring the closest boundary when the column falls inside
/// a tab or wide character.
int columnFromVisibleColumn(
  String lineContent,
  int visibleColumn,
  int tabSize,
) {
  if (visibleColumn <= 0) return 1;
  final int length = lineContent.length;
  int beforeVisibleColumn = 0;
  int beforeColumn = 1;
  int offset = 0;
  while (offset < length) {
    final int codePoint = _codePointAt(lineContent, offset, length);
    final int charLength = _graphemeLength(lineContent, offset, length);
    offset += charLength;
    final int afterVisibleColumn = _nextVisibleColumn(
      codePoint,
      beforeVisibleColumn,
      tabSize,
    );
    final int afterColumn = offset + 1;
    if (afterVisibleColumn >= visibleColumn) {
      final int beforeDelta = visibleColumn - beforeVisibleColumn;
      final int afterDelta = afterVisibleColumn - visibleColumn;
      return afterDelta < beforeDelta ? afterColumn : beforeColumn;
    }
    beforeVisibleColumn = afterVisibleColumn;
    beforeColumn = afterColumn;
  }
  return length + 1;
}

int _nextVisibleColumn(int codePoint, int visibleColumn, int tabSize) {
  if (codePoint == 0x09) {
    return nextGotoLineTabStop(visibleColumn, tabSize);
  }
  if (_isFullWidthCharacter(codePoint) || _isEmojiImprecise(codePoint)) {
    return visibleColumn + 2;
  }
  return visibleColumn + 1;
}

int _codePointAt(String text, int offset, [int? limit]) {
  final int first = text.codeUnitAt(offset);
  final int end = limit ?? text.length;
  if (first >= 0xD800 && first <= 0xDBFF && offset + 1 < end) {
    final int second = text.codeUnitAt(offset + 1);
    if (second >= 0xDC00 && second <= 0xDFFF) {
      return 0x10000 + ((first - 0xD800) << 10) + (second - 0xDC00);
    }
  }
  return first;
}

/// Length in UTF-16 code units of the grapheme cluster at [offset]. Keeps
/// combining marks and ZWJ sequences attached to their base character, like
/// upstream's `GraphemeIterator`.
int _graphemeLength(String text, int offset, int limit) {
  if (offset >= limit) return 1;
  // `characters` is a transitive dependency of the package (used by the
  // textbuffer helpers); avoid adding an import here by handling the common
  // cases: surrogate pairs and combining marks.
  final int first = _codePointAt(text, offset, limit);
  int length = first > 0xFFFF ? 2 : 1;
  // Trailing combining marks / variation selectors / ZWJ sequences stay with
  // the base character so column math does not split them.
  while (offset + length < limit) {
    final int next = _codePointAt(text, offset + length, limit);
    if (_isCombining(next) || next == 0x200D || next == 0xFE0F) {
      length += next > 0xFFFF ? 2 : 1;
      continue;
    }
    if (length >= 2 && text.codeUnitAt(offset + length - 1) == 0x200D) {
      length += next > 0xFFFF ? 2 : 1;
      continue;
    }
    break;
  }
  return length;
}

bool _isCombining(int codePoint) =>
    (codePoint >= 0x0300 && codePoint <= 0x036F) ||
    (codePoint >= 0x1AB0 && codePoint <= 0x1AFF) ||
    (codePoint >= 0x1DC0 && codePoint <= 0x1DFF) ||
    (codePoint >= 0x20D0 && codePoint <= 0x20FF) ||
    (codePoint >= 0xFE20 && codePoint <= 0xFE2F);

/// 1:1: `strings.isFullWidthCharacter` (CJK / full-width blocks).
bool _isFullWidthCharacter(int charCode) =>
    (charCode >= 0x2E80 && charCode <= 0xD7AF) ||
    (charCode >= 0xF900 && charCode <= 0xFAFF) ||
    (charCode >= 0xFF01 && charCode <= 0xFF5E) ||
    (charCode >= 0xFFE0 && charCode <= 0xFFE6);

/// 1:1: `strings.isEmojiImprecise` (`base/common/strings.ts:769-777`).
///
/// Upstream's `CursorColumns._nextVisibleColumn` counts these code points as
/// two visible columns, just like full-width CJK characters.
bool _isEmojiImprecise(int x) =>
    (x >= 0x1F1E6 && x <= 0x1F1FF) ||
    x == 8986 ||
    x == 8987 ||
    x == 9200 ||
    x == 9203 ||
    (x >= 9728 && x <= 10175) ||
    x == 11088 ||
    x == 11093 ||
    (x >= 127744 && x <= 128591) ||
    (x >= 128640 && x <= 128764) ||
    (x >= 128992 && x <= 129008) ||
    (x >= 129280 && x <= 129535) ||
    (x >= 129648 && x <= 129782);
