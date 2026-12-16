// Find/replace state for one editor controller.
//
// The matching itself comes from `text_model_search.dart` (a port of Monaco's
// TextModelSearch): regex/multiline, case sensitivity and whole-word matching
// all reuse that code. This layer turns the match list into selection moves and
// replacements, all routed through the controller so edits share undo and
// user-input semantics with typing.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/piece_tree_types.dart' show FindMatch;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import '../textbuffer/text_model_search.dart';
import '../textbuffer/word_character_classifier.dart';
import 'replace_pattern.dart';

class FindOptions {
  const FindOptions({
    this.searchString = '',
    this.replaceString = '',
    this.matchCase = false,
    this.wholeWord = false,
    this.regex = false,
  });

  final String searchString;
  final String replaceString;
  final bool matchCase;
  final bool wholeWord;
  final bool regex;

  FindOptions copyWith({
    String? searchString,
    String? replaceString,
    bool? matchCase,
    bool? wholeWord,
    bool? regex,
  }) {
    return FindOptions(
      searchString: searchString ?? this.searchString,
      replaceString: replaceString ?? this.replaceString,
      matchCase: matchCase ?? this.matchCase,
      wholeWord: wholeWord ?? this.wholeWord,
      regex: regex ?? this.regex,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FindOptions &&
      other.searchString == searchString &&
      other.replaceString == replaceString &&
      other.matchCase == matchCase &&
      other.wholeWord == wholeWord &&
      other.regex == regex;

  @override
  int get hashCode =>
      Object.hash(searchString, replaceString, matchCase, wholeWord, regex);
}

class FindController {
  FindController(
    this.editor, {
    FindOptions options = const FindOptions(),
    this.loop = true,
  }) : _options = options {
    editor.addListener(_onEditorChanged);
    _refresh();
    // 1:1: research() derives the current match from the editor selection.
    // Seed it here so an initial selection covering a match behaves like
    // Monaco (findNext moves past it, findPrevious moves before it).
    _syncCurrentFromSelection();
  }

  final MonacoEditorController editor;

  FindOptions _options;
  bool loop;
  List<Range>? _searchScopes;
  List<FindMatch> _matches = const <FindMatch>[];
  int _currentIndex = -1;
  bool _selecting = false;
  bool _disposed = false;
  final List<void Function()> _listeners = <void Function()>[];

  /// 1:1: `MATCHES_LIMIT` in `findModel.ts`.
  static const int _matchLimit = 19999;

  FindOptions get options => _options;
  Range? get searchScope => _searchScopes != null && _searchScopes!.length == 1
      ? _searchScopes!.first
      : null;

  /// Restricts matching to [scope] when non-null (find-in-selection).
  void setSearchScope(Range? scope) =>
      setSearchScopes(scope == null ? null : <Range>[scope]);

  /// Restricts matching to the given ranges (find-in-selection with multiple
  /// cursors); null means the whole document.
  void setSearchScopes(List<Range>? scopes) {
    if (_disposed) return;
    final List<Range>? next = scopes == null || scopes.isEmpty
        ? null
        : List<Range>.unmodifiable(scopes);
    if (_sameScopes(next, _searchScopes)) return;
    _searchScopes = next;
    _refresh();
  }

  bool _sameScopes(List<Range>? a, List<Range>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  List<FindMatch> get matches => List<FindMatch>.unmodifiable(_matches);
  int get matchCount => _matches.length;
  int get currentIndex => _currentIndex;
  FindMatch? get currentMatch =>
      _currentIndex >= 0 && _currentIndex < _matches.length
      ? _matches[_currentIndex]
      : null;
  bool get hasMatches => _matches.isNotEmpty;

  void addListener(void Function() listener) => _listeners.add(listener);
  void removeListener(void Function() listener) => _listeners.remove(listener);

  void updateOptions(FindOptions options) {
    if (_disposed || options == _options) return;
    _options = options;
    _refresh();
  }

  /// Updates the replacement text without re-running the search.
  void setReplaceString(String value) {
    if (_disposed || value == _options.replaceString) return;
    _options = _options.copyWith(replaceString: value);
  }

  /// Re-runs the query; call after an external document edit if desired (content
  /// changes already do this through the editor listener).
  void refresh() {
    if (!_disposed) _refresh();
  }

  void _refresh() {
    if (_options.searchString.isEmpty) {
      _matches = const <FindMatch>[];
      _currentIndex = -1;
      _notify();
      return;
    }
    final SearchParams params = SearchParams(
      _options.searchString,
      _options.regex,
      _options.matchCase,
      _options.wholeWord ? usualWordSeparators : null,
    );
    final int lastLine = editor.model.getLineCount();
    final Range fullRange = Range(
      1,
      1,
      lastLine,
      editor.model.getLineMaxColumn(lastLine),
    );
    // 1:1: `research()` expands a multi-line find scope to whole lines: the
    // first line from column 1 and the last line to its max column. When the
    // scope ends at column 1, that end line is dropped entirely so the scope
    // stops at the previous line's end.
    final List<Range> ranges = (_searchScopes ?? <Range>[fullRange])
        .map((Range scope) {
          if (scope.startLineNumber != scope.endLineNumber) {
            int endLineNumber = scope.endLineNumber;
            if (scope.endColumn == 1) {
              endLineNumber = endLineNumber - 1;
            }
            return Range(
              scope.startLineNumber,
              1,
              endLineNumber,
              editor.model.getLineMaxColumn(endLineNumber),
            );
          }
          return scope;
        })
        .toList(growable: false);
    final List<FindMatch> found = <FindMatch>[];
    for (final Range range in ranges) {
      if (found.length >= _matchLimit) break;
      found.addAll(
        TextModelSearch.findMatches(
          editor.model,
          params,
          range,
          true,
          _matchLimit - found.length,
        ),
      );
    }
    found.sort((FindMatch a, FindMatch b) {
      final int aStart = _offsetOfPosition(
        Position(a.range.startLineNumber, a.range.startColumn),
      );
      final int bStart = _offsetOfPosition(
        Position(b.range.startLineNumber, b.range.startColumn),
      );
      return aStart.compareTo(bStart);
    });
    final Set<String> seen = <String>{};
    _matches = <FindMatch>[
      for (final FindMatch match in found)
        if (seen.add(
          '${match.range.startLineNumber}:${match.range.startColumn}:'
          '${match.range.endLineNumber}:${match.range.endColumn}',
        ))
          match,
    ];
    _currentIndex = -1;
    _notify();
  }

  void _notify() {
    for (final void Function() listener in List<void Function()>.of(
      _listeners,
    )) {
      listener();
    }
  }

  void _onEditorChanged(MonacoEditorChange change) {
    if (_disposed) return;
    if (change.content) {
      _refresh();
    } else if (change.selection && !_selecting) {
      _syncCurrentFromSelection();
    }
  }

  void _syncCurrentFromSelection() {
    final Selection selection = editor.primarySelection;
    final Range selectionRange = selection.getRange();
    int found = -1;
    for (int i = 0; i < _matches.length; i++) {
      final FindMatch match = _matches[i];
      if (match.range.startLineNumber == selectionRange.startLineNumber &&
          match.range.startColumn == selectionRange.startColumn &&
          match.range.endLineNumber == selectionRange.endLineNumber &&
          match.range.endColumn == selectionRange.endColumn) {
        found = i;
        break;
      }
    }
    if (found != _currentIndex) {
      _currentIndex = found;
      _notify();
    }
  }

  int _offsetOfPosition(Position position) =>
      editor.model.getOffsetAt(position.lineNumber, position.column);

  bool findNext() {
    if (_disposed || _matches.isEmpty) return false;
    if (_currentIndex >= 0) {
      if (!loop && _currentIndex == _matches.length - 1) return false;
      _selectMatch((_currentIndex + 1) % _matches.length);
      return true;
    }
    final int caret = _offsetOfPosition(
      editor.primarySelection.getStartPosition(),
    );
    int next = -1;
    for (int i = 0; i < _matches.length; i++) {
      final FindMatch match = _matches[i];
      final int start = _offsetOfPosition(
        Position(match.range.startLineNumber, match.range.startColumn),
      );
      if (start >= caret) {
        next = i;
        break;
      }
    }
    if (next < 0) {
      if (!loop) return false;
      next = 0;
    }
    _selectMatch(next);
    return true;
  }

  bool findPrevious() {
    if (_disposed || _matches.isEmpty) return false;
    if (_currentIndex >= 0) {
      if (!loop && _currentIndex == 0) return false;
      _selectMatch((_currentIndex - 1 + _matches.length) % _matches.length);
      return true;
    }
    final int caret = _offsetOfPosition(
      editor.primarySelection.getStartPosition(),
    );
    int previous = -1;
    for (int i = _matches.length - 1; i >= 0; i--) {
      final FindMatch match = _matches[i];
      final int end = _offsetOfPosition(
        Position(match.range.endLineNumber, match.range.endColumn),
      );
      if (end <= caret) {
        previous = i;
        break;
      }
    }
    if (previous < 0) {
      if (!loop) return false;
      previous = _matches.length - 1;
    }
    _selectMatch(previous);
    return true;
  }

  void _selectMatch(int index) {
    _currentIndex = index;
    final FindMatch match = _matches[index];
    _selecting = true;
    try {
      editor.setSelections(<Selection>[
        Selection(
          match.range.startLineNumber,
          match.range.startColumn,
          match.range.endLineNumber,
          match.range.endColumn,
        ),
      ]);
    } finally {
      _selecting = false;
    }
    _notify();
  }

  /// Expands `$1`, `$2`, … and `$&`/`$0` capture references in a replacement,
  /// plus the regex replacement escapes/operators from `replacePattern.ts`.
  String _expandReplacement(String replacement, List<String>? groups) {
    if (!_options.regex) return replacement;
    return parseReplaceString(replacement).buildReplaceString(groups);
  }

  bool replace() {
    if (_disposed || _currentIndex < 0 || _currentIndex >= _matches.length) {
      return false;
    }
    final FindMatch match = _matches[_currentIndex];
    final String value = editor.value;
    final int start = editor.model.getOffsetAt(
      match.range.startLineNumber,
      match.range.startColumn,
    );
    final int end = editor.model.getOffsetAt(
      match.range.endLineNumber,
      match.range.endColumn,
    );
    final String replacement = _expandReplacement(
      _options.replaceString,
      match.matches,
    );
    final String newText =
        value.substring(0, start) + replacement + value.substring(end);
    final int newCaret = start + replacement.length;
    editor.applyTextInput(
      newText,
      selectionAnchorOffset: newCaret,
      selectionExtentOffset: newCaret,
      closeUndoGroup: true,
    );
    // The content change refreshed and cleared the current match; select the
    // next occurrence after the replacement.
    findNext();
    return true;
  }

  /// Replaces every current match in one undo step; returns the count.
  int replaceAll() {
    if (_disposed || _matches.isEmpty) return 0;
    final String value = editor.value;
    final List<_ReplaceEdit> edits = <_ReplaceEdit>[];
    int cursor = 0;
    int replacedCount = 0;
    for (final FindMatch match in _matches) {
      final int start = editor.model.getOffsetAt(
        match.range.startLineNumber,
        match.range.startColumn,
      );
      final int end = editor.model.getOffsetAt(
        match.range.endLineNumber,
        match.range.endColumn,
      );
      if (start < cursor) continue;
      final String replacement = _expandReplacement(
        _options.replaceString,
        match.matches,
      );
      // ReplaceAllCommand merges edit operations that touch each other before
      // applying them; selection tracking below sees the merged operations.
      if (edits.isNotEmpty && edits.last.end == start) {
        edits.last.text += replacement;
        edits.last.end = end;
      } else {
        edits.add(_ReplaceEdit(start, end, replacement));
      }
      replacedCount++;
      cursor = end;
    }
    if (replacedCount == 0) return 0;

    final StringBuffer out = StringBuffer();
    int valueCursor = 0;
    for (final _ReplaceEdit edit in edits) {
      out.write(value.substring(valueCursor, edit.start));
      out.write(edit.text);
      valueCursor = edit.end;
    }
    out.write(value.substring(valueCursor));
    final String newText = out.toString();

    // 1:1: ReplaceAllCommand tracks the editor selection through the edits
    // (`builder.trackSelection` / `helper.getTrackedSelection`). A non-empty
    // selection end sticks to the previous character; a collapsed caret
    // sticks only when it sits at the end of a line.
    final Selection selection = editor.primarySelection;
    final Range selectionRange = selection.getRange();
    final bool emptySelection = selectionRange.isEmptyRange();
    final bool stickToPreviousCharacter = emptySelection &&
        selectionRange.startColumn ==
            editor.model.getLineMaxColumn(selectionRange.startLineNumber);
    final int trackedStart = _trackOffsetThroughEdits(
      _offsetOfPosition(selectionRange.getStartPosition()),
      edits,
      stickToPreviousCharacter,
    );
    final int trackedEnd = _trackOffsetThroughEdits(
      _offsetOfPosition(selectionRange.getEndPosition()),
      edits,
      emptySelection ? stickToPreviousCharacter : true,
    );
    final bool reversed = selection.getDirection() == 1;
    final int anchor = reversed ? trackedEnd : trackedStart;
    final int extent = reversed ? trackedStart : trackedEnd;

    _currentIndex = -1;
    editor.applyTextInput(
      newText,
      selectionAnchorOffset: anchor,
      selectionExtentOffset: extent,
      closeUndoGroup: true,
    );
    return replacedCount;
  }

  /// Maps one marker offset through all [edits] (ascending, non-overlapping).
  int _trackOffsetThroughEdits(
    int offset,
    List<_ReplaceEdit> edits,
    bool stickToPreviousCharacter,
  ) {
    int tracked = offset;
    int delta = 0;
    for (final _ReplaceEdit edit in edits) {
      final int start = edit.start + delta;
      final int end = edit.end + delta;
      tracked = _trackOffset(
        tracked,
        start,
        end,
        edit.text.length,
        stickToPreviousCharacter,
      );
      delta += edit.text.length - (edit.end - edit.start);
    }
    return tracked;
  }

  /// 1:1: `nodeAcceptEdit` in `intervalTree.ts` for a single marker.
  ///
  /// [start]..[end] is the replaced range and [inserting] the replacement
  /// length; [stick] is whether the marker sticks to the previous character
  /// (`startStickToPreviousCharacter` / `endStickToPreviousCharacter`).
  int _trackOffset(
    int offset,
    int start,
    int end,
    int inserting,
    bool stick,
  ) {
    final int deleting = end - start;
    final int common = deleting < inserting ? deleting : inserting;
    bool done = false;
    int result = offset;

    // Marker at the edit start. Replacements keep a marker at their start; a
    // pure insertion only keeps it when the marker sticks to the previous
    // character.
    if (offset < start) {
      done = true;
    } else if (offset == start) {
      if (deleting > 0 || stick) done = true;
    }

    // Marker inside the replaced common prefix.
    if (!done && common > 0) {
      final int checkOffset = start + common;
      if (offset < checkOffset) {
        done = true;
      } else if (offset == checkOffset) {
        if (deleting > inserting || stick) done = true;
      }
    }

    // Marker at the edit end (when the common prefix did not decide, i.e. for
    // replacements that grow the text).
    if (!done) {
      if (offset < end) {
        done = true;
      } else if (offset == end && stick) {
        result = start + inserting;
        done = true;
      }
    }

    if (!done) {
      result = offset + (inserting - deleting);
    }
    return result < 0 ? 0 : result;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    editor.removeListener(_onEditorChanged);
    _listeners.clear();
  }
}

/// One merged replacement operation used by [FindController.replaceAll].
class _ReplaceEdit {
  _ReplaceEdit(this.start, this.end, this.text);

  final int start;
  int end;
  String text;
}
