import '../controller/editor_options.dart' show MonacoRenderWhitespace;
import 'syntax_highlighter.dart' show SyntaxSpan;

int _tabWidth(int column, int tabSize) {
  final int ts = tabSize <= 0 ? 4 : tabSize;
  return ts - (column % ts);
}

/// Visual (tab-expanded) columns occupied by the first [rawIndex] code units.
int visualColumnForRawIndex(String text, int rawIndex, int tabSize) {
  final int limit = rawIndex.clamp(0, text.length);
  int column = 0;
  for (int i = 0; i < limit; i++) {
    column += text.codeUnitAt(i) == 0x09 ? _tabWidth(column, tabSize) : 1;
  }
  return column;
}

/// Raw code-unit index whose visual span contains [visualColumn].
int rawIndexForVisualColumn(String text, int visualColumn, int tabSize) {
  final int target = visualColumn < 0 ? 0 : visualColumn;
  int column = 0;
  for (int i = 0; i < text.length; i++) {
    final int width = text.codeUnitAt(i) == 0x09
        ? _tabWidth(column, tabSize)
        : 1;
    if (target < column + width) return i;
    column += width;
    if (target == column) return i + 1;
  }
  return text.length;
}

/// Re-maps raw-offset spans onto the tab-expanded display text.
List<SyntaxSpan> shiftSpansForTabs(
  List<SyntaxSpan> spans,
  String raw,
  int tabSize,
) {
  if (!raw.contains('\t')) return spans;
  return <SyntaxSpan>[
    for (final SyntaxSpan span in spans)
      // Only the offsets change: every styling field (including the CSS-facing
      // font/decoration/padding metadata) must survive the tab remap.
      span.withOffsets(
        visualColumnForRawIndex(raw, span.start, tabSize),
        visualColumnForRawIndex(raw, span.end, tabSize),
      ),
  ];
}

/// Builds the display text: tabs expanded to spaces and, when requested,
/// whitespace shown as `·` (space) / `→` (tab) glyphs.
///
/// [showWhitespace] receives the raw index, the model column (1-based) and
/// whether the character is a tab.
String buildDisplayText(
  String raw,
  int tabSize, {
  MonacoRenderWhitespace mode = MonacoRenderWhitespace.none,
  int modelStartColumn = 1,
  List<({int startColumn, int endColumn})> selections =
      const <({int startColumn, int endColumn})>[],
  int? modelLineNumber,
  int? selectionStartLine,
  int? selectionEndLine,
  void Function(int displayOffset)? onWhitespaceMarker,
}) {
  if (raw.isEmpty) return raw;
  final bool hasTab = raw.contains('\t');
  if (mode == MonacoRenderWhitespace.none && !hasTab) return raw;

  int firstNonWhitespace = -1;
  int lastNonWhitespace = -1;
  for (int i = 0; i < raw.length; i++) {
    final int c = raw.codeUnitAt(i);
    if (c != 0x20 && c != 0x09) {
      if (firstNonWhitespace == -1) firstNonWhitespace = i;
      lastNonWhitespace = i;
    }
  }

  bool selected(int rawIndex, int column) {
    if (selections.isEmpty) return false;
    if (modelLineNumber != null &&
        selectionStartLine != null &&
        selectionEndLine != null) {
      if (modelLineNumber < selectionStartLine ||
          modelLineNumber > selectionEndLine) {
        return false;
      }
    }
    for (final ({int startColumn, int endColumn}) range in selections) {
      if (column >= range.startColumn && column < range.endColumn) return true;
    }
    return false;
  }

  bool shouldShow(int rawIndex, int column, bool isTab) {
    switch (mode) {
      case MonacoRenderWhitespace.none:
        return false;
      case MonacoRenderWhitespace.all:
        return true;
      case MonacoRenderWhitespace.trailing:
        return lastNonWhitespace == -1 || rawIndex > lastNonWhitespace;
      case MonacoRenderWhitespace.boundary:
        return firstNonWhitespace == -1 ||
            rawIndex < firstNonWhitespace ||
            rawIndex > lastNonWhitespace;
      case MonacoRenderWhitespace.selection:
        return selected(rawIndex, column);
    }
  }

  final StringBuffer out = StringBuffer();
  int column = 0;
  for (int i = 0; i < raw.length; i++) {
    final int c = raw.codeUnitAt(i);
    final int modelColumn = modelStartColumn + i;
    if (c == 0x09) {
      final int width = _tabWidth(column, tabSize);
      if (shouldShow(i, modelColumn, true)) {
        onWhitespaceMarker?.call(column);
        out.write('→');
        for (int k = 1; k < width; k++) {
          onWhitespaceMarker?.call(column + k);
          out.write('·');
        }
      } else {
        out.write(' ' * width);
      }
      column += width;
    } else if (c == 0x20) {
      if (shouldShow(i, modelColumn, false)) {
        onWhitespaceMarker?.call(column);
        out.write('·');
      } else {
        out.write(' ');
      }
      column++;
    } else {
      out.writeCharCode(c);
      column++;
    }
  }
  return out.toString();
}
