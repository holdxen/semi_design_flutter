import '../../../src/monaco/editor/common/core/position.dart' show Position;
import '../../../src/monaco/editor/common/core/range.dart' show Range;
import '../../../src/monaco/editor/common/core/word_helper.dart'
    show USUAL_WORD_SEPARATORS;
import '../../../src/monaco/editor/common/model.dart'
    show EndOfLinePreference, FindMatch;
import '../../../src/monaco/editor/common/model/text_model_search.dart'
    show ITextModelForSearch, LIMIT_FIND_COUNT, SearchParams, TextModelSearch;
import '../controller/monaco_editor_controller.dart';
import 'search_match.dart';

/// Plain-text / regex search over the editor document, backed by the **ported
/// Monaco `TextModelSearch`** (same `SearchParams` parsing, word separators,
/// multiline handling and zero-length-match advance).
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
    final _ControllerSearchModel model = _ControllerSearchModel(controller);
    final int lastLine = model.getLineCount();
    final Range range =
        Range(1, 1, lastLine, model.getLineMaxColumn(lastLine));
    final SearchParams params = SearchParams(
      query,
      regex,
      matchCase,
      wholeWord ? USUAL_WORD_SEPARATORS : null,
    );
    final List<FindMatch> matches = TextModelSearch.findMatches(
      model,
      params,
      range,
      false,
      LIMIT_FIND_COUNT,
    );
    return <SearchMatch>[
      for (final FindMatch m in matches)
        SearchMatch(
          startOffset: model.getOffsetAt(m.range.getStartPosition()),
          endOffset: model.getOffsetAt(m.range.getEndPosition()),
          startLine: m.range.startLineNumber,
          startColumn: m.range.startColumn,
          endLine: m.range.endLineNumber,
          endColumn: m.range.endColumn,
        ),
    ];
  }
}

/// Minimal `ITextModelForSearch` over [MonacoEditorController] (the controller
/// still uses the lightweight [EngineBinding]; the adapter supplies exactly the
/// members `TextModelSearch` reads).
class _ControllerSearchModel implements ITextModelForSearch {
  _ControllerSearchModel(this.controller);
  final MonacoEditorController controller;

  @override
  int getLineCount() => controller.lineCount;

  @override
  String getLineContent(int lineNumber) => controller.lineAt(lineNumber);

  @override
  int getLineMaxColumn(int lineNumber) => controller.lineLength(lineNumber) + 1;

  @override
  String getEOL() => '\n';

  @override
  String getValueInRange(Range range, [int? eol]) {
    // Monaco passes an `EndOfLinePreference` (TextDefined/LF/CRLF), not a char
    // code; misreading it as a char code produced a NUL separator and broke
    // multiline search.
    final int preference = eol ?? EndOfLinePreference.TextDefined;
    final String separator = preference == EndOfLinePreference.LF
        ? '\n'
        : preference == EndOfLinePreference.CRLF
            ? '\r\n'
            : getEOL();
    final List<String> parts = <String>[];
    for (int line = range.startLineNumber; line <= range.endLineNumber; line++) {
      final String content = getLineContent(line);
      final int start = line == range.startLineNumber ? range.startColumn - 1 : 0;
      final int end =
          line == range.endLineNumber ? range.endColumn - 1 : content.length;
      parts.add(content.substring(
        start.clamp(0, content.length),
        end.clamp(0, content.length),
      ));
    }
    return parts.join(separator);
  }

  @override
  Position getPositionAt(int offset) {
    int remaining = offset.clamp(0, controller.text.length);
    for (int line = 1; line <= controller.lineCount; line++) {
      final int length = controller.lineLength(line);
      if (remaining <= length) return Position(line, remaining + 1);
      remaining -= length + 1;
    }
    final int last = controller.lineCount;
    return Position(last, controller.lineLength(last) + 1);
  }

  @override
  int getOffsetAt(Position position) {
    int offset = 0;
    for (int line = 1; line < position.lineNumber; line++) {
      offset += controller.lineLength(line) + 1;
    }
    return offset + (position.column - 1).clamp(0, controller.lineLength(position.lineNumber));
  }
}
