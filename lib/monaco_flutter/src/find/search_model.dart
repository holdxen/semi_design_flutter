import '../controller/monaco_editor_controller.dart';
import 'search_match.dart';

/// Plain-text / regex search over the editor document.
class SearchModel {
  const SearchModel._();

  /// Finds all matches of [query] in the controller's text.
  static List<SearchMatch> find(
    MonacoEditorController controller, {
    required String query,
    bool matchCase = false,
    bool wholeWord = false,
    bool regex = false,
  }) {
    if (query.isEmpty) return const <SearchMatch>[];
    final String text = controller.text;
    final List<({int start, int end})> ranges = regex
        ? _regexRanges(text, query, matchCase, wholeWord)
        : _plainRanges(text, query, matchCase, wholeWord);
    return <SearchMatch>[
      for (final ({int start, int end}) r in ranges) _toMatch(text, r.start, r.end),
    ];
  }

  static List<({int start, int end})> _plainRanges(
      String text, String query, bool matchCase, bool wholeWord) {
    final String hay = matchCase ? text : text.toLowerCase();
    final String needle = matchCase ? query : query.toLowerCase();
    final List<({int start, int end})> out = <({int start, int end})>[];
    int from = 0;
    while (from <= hay.length) {
      final int i = hay.indexOf(needle, from);
      if (i < 0) break;
      final int e = i + needle.length;
      if (!wholeWord || _isBoundary(text, i, e)) {
        out.add((start: i, end: e));
      }
      from = e > i ? e : i + 1;
    }
    return out;
  }

  static List<({int start, int end})> _regexRanges(
      String text, String query, bool matchCase, bool wholeWord) {
    final List<({int start, int end})> out = <({int start, int end})>[];
    RegExp re;
    try {
      re = RegExp(query, caseSensitive: matchCase, multiLine: true);
    } on FormatException {
      return out; // invalid regex → no matches
    }
    for (final RegExpMatch m in re.allMatches(text)) {
      if (m.start == m.end) continue;
      if (wholeWord && !_isBoundary(text, m.start, m.end)) continue;
      out.add((start: m.start, end: m.end));
    }
    return out;
  }

  static bool _isWord(int c) =>
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A) ||
      c == 0x5F;

  static bool _isBoundary(String text, int start, int end) {
    final bool beforeOk = start == 0 || !_isWord(text.codeUnitAt(start - 1));
    final bool afterOk = end >= text.length || !_isWord(text.codeUnitAt(end));
    return beforeOk && afterOk;
  }

  static SearchMatch _toMatch(String text, int start, int end) {
    final ({int line, int column}) s = _position(text, start);
    final ({int line, int column}) e = _position(text, end);
    return SearchMatch(
      startOffset: start,
      endOffset: end,
      startLine: s.line,
      startColumn: s.column,
      endLine: e.line,
      endColumn: e.column,
    );
  }

  /// 1-based (line, column) at UTF-16 [offset].
  static ({int line, int column}) _position(String text, int offset) {
    int line = 1;
    int lineStart = 0;
    final int limit = offset.clamp(0, text.length);
    for (int i = 0; i < limit; i++) {
      if (text.codeUnitAt(i) == 0x0A) {
        line++;
        lineStart = i + 1;
      }
    }
    return (line: line, column: limit - lineStart + 1);
  }
}
