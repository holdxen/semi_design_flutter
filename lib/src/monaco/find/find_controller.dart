// Find/replace state for one editor controller.
//
// Service-layer port of vscode's find contribution:
//
//   * `findState.ts`  — `FindReplaceState`: `matchesPosition` (1-based, 0 when
//                       the selection is not on a match), `matchesCount`, `loop`
//                       and `canNavigateBack`/`canNavigateForward`.
//   * `findModel.ts`  — `FindModelBoundToEditorModel`: `research()`, the
//                       `matchAfterPosition`/`matchBeforePosition` navigation
//                       state machine, `_nextSearchPosition`/`_prevSearchPosition`
//                       (the "stuck on an empty match" rule), `replace()`,
//                       `replaceAll()` and `selectAllMatches()`.
//   * `findDecorations.ts` — the `matchAfterPosition`/`matchBeforePosition`
//                       lookup rules, including their wrap-around fallbacks.
//   * `replaceAllCommand.ts` — merged edits + tracked editor selection.
//
// The matching itself comes from `text_model_search.dart` (a port of Monaco's
// TextModelSearch): regex/multiline, case sensitivity and whole-word matching
// all reuse that code. This layer turns the match list into selection moves and
// replacements, all routed through the controller so edits share undo and
// user-input semantics with typing.
import 'dart:async';

import '../controller/monaco_editor_controller.dart';
import '../textbuffer/piece_tree_types.dart' show FindMatch;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import '../textbuffer/strings.dart';
import '../textbuffer/text_model_search.dart';
import '../textbuffer/word_character_classifier.dart';
import 'find_start.dart';
import 'replace_pattern.dart';

/// Process-wide fallback for the shared "find clipboard" term
/// (`IClipboardService.readFindText` / `writeFindText`): used by
/// [FindController.getGlobalBufferTerm] / [setGlobalBufferTerm] when the host
/// has not attached its own `MonacoEditorController.readFindText` /
/// `writeFindText` callbacks. A host with a real clipboard service should wire
/// those callbacks instead.
const int _modelSyncLimit = 50 * 1024 * 1024;

class MonacoFindTextClipboard {
  MonacoFindTextClipboard();

  String _text = '';

  String get text => _text;

  set text(String value) {
    _text = value;
  }

  void clear() {
    _text = '';
  }
}

/// The default shared find term buffer (the port's `IClipboardService` stand-in).
final MonacoFindTextClipboard findTextClipboard = MonacoFindTextClipboard();

/// 1:1: `IFindReplaceState.searchString`, `replaceString`, `isRegex`,
/// `wholeWord`, `matchCase` and `preserveCase` (the Dart-side subset).
class FindOptions {
  const FindOptions({
    this.searchString = '',
    this.replaceString = '',
    this.matchCase = false,
    this.wholeWord = false,
    this.regex = false,
    this.preserveCase = false,
  });

  final String searchString;
  final String replaceString;
  final bool matchCase;
  final bool wholeWord;
  final bool regex;

  /// 1:1: `preserveCase` — a static replacement is re-cased from the match.
  final bool preserveCase;

  FindOptions copyWith({
    String? searchString,
    String? replaceString,
    bool? matchCase,
    bool? wholeWord,
    bool? regex,
    bool? preserveCase,
  }) {
    return FindOptions(
      searchString: searchString ?? this.searchString,
      replaceString: replaceString ?? this.replaceString,
      matchCase: matchCase ?? this.matchCase,
      wholeWord: wholeWord ?? this.wholeWord,
      regex: regex ?? this.regex,
      preserveCase: preserveCase ?? this.preserveCase,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FindOptions &&
      other.searchString == searchString &&
      other.replaceString == replaceString &&
      other.matchCase == matchCase &&
      other.wholeWord == wholeWord &&
      other.regex == regex &&
      other.preserveCase == preserveCase;

  @override
  int get hashCode => Object.hash(
    searchString,
    replaceString,
    matchCase,
    wholeWord,
    regex,
    preserveCase,
  );
}

class FindController {
  /// [loop] defaults to `editor.find.loop` when omitted, like upstream's find
  /// state, which starts with `loop: true` and is set from the option when a
  /// find is started.
  FindController(this.editor, {FindOptions? options, bool? loop})
    : _options = options ?? const FindOptions(),
      loop = loop ?? editor.options.find.loop,
      _startPosition = editor.primarySelection.getPosition() {
    editor.addListener(_onEditorChanged);
    // 1:1: the find model constructor calls `research(false, state.searchScope)`,
    // which derives `matchesPosition` from the editor selection.
    _research();
  }

  final MonacoEditorController editor;

  FindOptions _options;

  /// 1:1: `FindReplaceState.loop` (upstream's `find.loop` editor option feeds it
  /// when a find starts).
  bool loop;

  /// `_updateDecorationsScheduler` (`findModel.ts:105-111`): a 100ms
  /// `RunOnceScheduler` that debounces content-change research. Without it every
  /// keystroke triggers a full re-search; upstream coalesces them.
  Timer? _contentChangeResearchTimer;

  /// `_ignoreModelContentChanged` (`findModel.ts:117-134`): set while a replace
  /// edit changes the document, so the content-change handler researches
  /// synchronously instead of debouncing.
  bool _ignoreModelContentChanged = false;

  /// 1:1: `FindDecorations._startPosition` — the position the current find
  /// started/continued from. Used by `research(moveCursor)`.
  Position _startPosition;

  List<Range>? _searchScopes;

  List<FindMatch> _matches = const <FindMatch>[];

  /// 1:1: `FindReplaceState.isRevealed` — the find widget is on screen. The
  /// view owns the widget, so it mirrors its visibility here (upstream keeps
  /// this on `FindReplaceState`, which the widget mutates).
  bool _isRevealed = false;

  /// 1:1: `FindReplaceState.isReplaceRevealed` — the replace input row is
  /// expanded. Mirrored from the view like [isRevealed].
  bool _isReplaceRevealed = false;

  /// 1:1: `FindReplaceState.matchesPosition` — one based, 0 when the editor
  /// selection is not on a match.
  int _matchesPosition = 0;

  bool _selecting = false;
  bool _disposed = false;
  final List<void Function()> _listeners = <void Function()>[];

  /// 1:1: `MATCHES_LIMIT` in `findModel.ts`.
  static const int _matchLimit = 19999;

  /// 1:1: `Constants.MAX_SAFE_SMALL_INTEGER` — "no limit" for the replace-all
  /// and select-all-matches passes.
  static const int _maxSafeSmallInteger = 2147483647;

  FindOptions get options => _options;
  Range? get searchScope => _searchScopes != null && _searchScopes!.length == 1
      ? _searchScopes!.first
      : null;

  /// 1:1: `FindDecorations.getFindScopes()` — the raw (unexpanded) scopes.
  List<Range>? get searchScopes => _searchScopes;

  List<FindMatch> get matches => List<FindMatch>.unmodifiable(_matches);

  /// 1:1: `FindReplaceState.matchesCount`.
  int get matchesCount => _matches.length;

  /// Alias kept for the existing Dart API/UI (`matchCount`).
  int get matchCount => _matches.length;

  /// 1:1: `FindReplaceState.matchesPosition`.
  int get matchesPosition => _matchesPosition;

  /// Zero based match index, or -1 when the selection is not on a match.
  int get currentIndex => _matchesPosition > 0 ? _matchesPosition - 1 : -1;

  FindMatch? get currentMatch =>
      _matchesPosition > 0 && _matchesPosition <= _matches.length
      ? _matches[_matchesPosition - 1]
      : null;

  bool get hasMatches => _matches.isNotEmpty;

  /// 1:1: `FindReplaceState.isRevealed`.
  bool get isRevealed => _isRevealed;

  /// Sets [isRevealed], notifying listeners (upstream `_state.change(
  /// { isRevealed }, …)` fires `onFindReplaceStateChange`).
  void setRevealed(bool value) {
    if (_isRevealed == value) return;
    _isRevealed = value;
    _notify();
  }

  /// 1:1: `FindReplaceState.isReplaceRevealed`.
  bool get isReplaceRevealed => _isReplaceRevealed;

  /// Sets [isReplaceRevealed], notifying listeners.
  void setReplaceRevealed(bool value) {
    if (_isReplaceRevealed == value) return;
    _isReplaceRevealed = value;
    _notify();
  }

  /// 1:1: `FindReplaceState.canNavigateBack()`.
  bool get canNavigateBack => _canNavigateInLoop() || _matchesPosition != 1;

  /// 1:1: `FindReplaceState.canNavigateForward()`.
  bool get canNavigateForward =>
      _canNavigateInLoop() || _matchesPosition < _matches.length;

  /// 1:1: `canNavigateInLoop()`.
  bool _canNavigateInLoop() => loop || _matches.length >= _matchLimit;

  void addListener(void Function() listener) => _listeners.add(listener);
  void removeListener(void Function() listener) => _listeners.remove(listener);

  /// Restricts matching to [scope] when non-null (find-in-selection).
  void setSearchScope(Range? scope, {bool moveCursor = false}) =>
      setSearchScopes(
        scope == null ? null : <Range>[scope],
        moveCursor: moveCursor,
      );

  /// Restricts matching to the given ranges (find-in-selection with multiple
  /// selections); null means the whole document.
  ///
  /// [moveCursor] is upstream's `change({ searchScope }, moveCursor)` flag: the
  /// find widget's "find in selection" toggle passes `true`, so research moves
  /// the editor selection to the next match inside the new scope.
  void setSearchScopes(List<Range>? scopes, {bool moveCursor = false}) {
    if (_disposed) return;
    if (_disposed) return;
    final List<Range>? next = scopes == null || scopes.isEmpty
        ? null
        : List<Range>.unmodifiable(scopes);
    if (_sameScopes(next, _searchScopes)) return;
    _searchScopes = next;
    // 1:1: a `searchScope` state change calls `research(e.moveCursor)`.
    _research(moveCursor: moveCursor);
  }

  bool _sameScopes(List<Range>? a, List<Range>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// 1:1: `CommonFindController.setSearchString(searchString)` — a regex
  /// search escapes the value so the literal text still matches.
  void setSearchString(String searchString) {
    if (_disposed) return;
    if (_options.regex) {
      searchString = escapeRegExpCharacters(searchString);
    }
    updateOptions(_options.copyWith(searchString: searchString));
  }

  /// Updates every find/replace option.
  ///
  /// [moveCursor] is upstream's `change(newState, moveCursor)` flag: when the
  /// search string is typed (`findOnType`), research can move the editor
  /// selection to the next match (`editor.find.cursorMoveOnType`).
  void updateOptions(FindOptions options, {bool moveCursor = false}) {
    if (_disposed || options == _options) return;
    final bool searchStringChanged =
        options.searchString != _options.searchString;
    _options = options;
    _research(moveCursor: moveCursor);
    // 1:1: `FindController._onStateChanged` (`findController.ts:193-195`):
    // `if (e.searchString) { this.setGlobalBufferTerm(this._state.searchString); }`
    if (searchStringChanged) setGlobalBufferTerm(_options.searchString);
  }

  /// 1:1: `TextModel.isTooLargeForSyncing()` (`textModel.ts:188,368`: the
  /// model text is longer than 50 MB).
  bool get _modelTooLargeForSyncing => editor.value.length > _modelSyncLimit;

  /// 1:1: `FindController.getGlobalBufferTerm()` (`findController.ts:441-448`).
  ///
  /// Returns the host's shared "find clipboard" term when
  /// `editor.find.globalFindClipboard` is on and the model is not too large for
  /// syncing; otherwise `''`. The host seam is
  /// `MonacoEditorController.readFindText`; without a host reader the
  /// process-wide default buffer in [findTextClipboard] is consulted.
  String getGlobalBufferTerm() {
    if (!editor.options.find.globalFindClipboard) return '';
    if (_modelTooLargeForSyncing) return '';
    final String Function()? read = editor.readFindText;
    if (read != null) return read();
    return findTextClipboard.text;
  }

  /// 1:1: `FindController.setGlobalBufferTerm(text)` (`findController.ts:451-459`).
  ///
  /// Writes the shared find term when `editor.find.globalFindClipboard` is on
  /// and the model is not too large for syncing (intentionally not awaited
  /// upstream). The host seam is `MonacoEditorController.writeFindText`;
  /// without a host writer the process-wide default buffer is updated.
  void setGlobalBufferTerm(String text) {
    if (!editor.options.find.globalFindClipboard) return;
    if (_modelTooLargeForSyncing) return;
    final void Function(String text)? write = editor.writeFindText;
    if (write != null) {
      write(text);
    } else {
      findTextClipboard.text = text;
    }
  }

  /// Updates the replacement text without re-running the search.
  void setReplaceString(String value) {
    if (_disposed || value == _options.replaceString) return;
    _options = _options.copyWith(replaceString: value);
  }

  /// Re-runs the query; call after an external document edit if desired (content
  /// changes already do this through the editor listener).
  void refresh() {
    if (!_disposed) _research();
  }

  /// 1:1: `CommonFindController.start(opts, newState)` — the find-start path.
  ///
  /// Seeds the search string from the editor selection, optionally turns the
  /// current selections into a find scope, applies `editor.find.loop` and
  /// re-runs the search. Visibility/replace reveal stay with the widget.
  void startFind(FindStartOptions startOptions) {
    if (_disposed) return;
    FindOptions next = _options;
    // 1:1: `_start`'s seed block (`findController.ts:330-359`): the selection
    // seed first, then `seedSearchStringFromGlobalClipboard` (armed by every
    // start action from `editor.find.globalFindClipboard`).
    final FindStartSeedOptions seedOptions =
        startOptions.seed ??
        const FindStartSeedOptions(
          seedSearchStringFromSelection: FindSeedSearchString.single,
          seedSearchStringFromNonEmptySelection: true,
          seedSearchStringFromGlobalClipboard: true,
        );
    final String? seed = seedSearchStringForFindStart(
      editor,
      seedOptions,
      isRegex: _options.regex,
      updateSearchScope: startOptions.updateSearchScope,
    );
    if (seed != null) next = next.copyWith(searchString: seed);
    if (startOptions.loop != null) loop = startOptions.loop!;
    List<Range>? scopes = _searchScopes;
    if (startOptions.updateSearchScope) {
      // 1:1: `if (currentSelections.some(selection => !selection.isEmpty()))`
      // then `stateChanges.searchScope = currentSelections`.
      final List<Selection> selections = editor.selections;
      if (selections.any(
        (Selection selection) => !selection.getRange().isEmptyRange(),
      )) {
        scopes = <Range>[
          for (final Selection selection in selections) selection.getRange(),
        ];
      }
    }
    // 1:1: `_start` disposes and recreates the find model, so its start
    // position is the editor position again.
    _startPosition = editor.primarySelection.getPosition();
    final bool optionsChanged = next != _options;
    final bool scopesChanged = !_sameScopes(scopes, _searchScopes);
    _options = next;
    _searchScopes = scopes == null || scopes.isEmpty
        ? null
        : List<Range>.unmodifiable(scopes);
    if (optionsChanged || scopesChanged) {
      _research();
    }
  }

  //#region research

  /// 1:1: `FindModelBoundToEditorModel.research(moveCursor, newFindScope)`.
  void _research({bool moveCursor = false}) {
    if (_disposed) return;
    final List<FindMatch> found = _findMatches(
      _searchScopes,
      captureMatches: true,
      limitResultCount: _matchLimit,
    );
    _matches = found;
    _matchesPosition = _currentMatchesPosition(found);
    _notify();
    if (moveCursor && editor.options.find.cursorMoveOnType) {
      // 1:1: `moveCursor && editor.getOption(find).cursorMoveOnType`
      // (`findModel.ts:234`).
      _moveToNextMatch(_startPosition);
    }
  }

  /// 1:1: the `currentMatchesPosition` computation of `research()`.
  ///
  /// `decorations.getCurrentMatchesPosition(selection)` returns the one-based
  /// position of the match under the selection (0 when there is none); when it
  /// is 0 the nearest match at or after the selection start picks the *match
  /// before* that position, so a selection between matches reports the
  /// previous match.
  int _currentMatchesPosition(List<FindMatch> matches) {
    if (matches.isEmpty) return 0;
    final Range selection = editor.primarySelection.getRange();
    int position = _getCurrentMatchesPosition(matches, selection);
    if (position == 0) {
      final int matchAfterSelection = _firstMatchIndexAtOrAfter(
        matches,
        selection,
      );
      if (matchAfterSelection > 0) {
        // `match position is one based`
        position = matchAfterSelection;
      }
    }
    if (position > matches.length) return matches.length;
    return position;
  }

  /// 1:1: `FindDecorations.getCurrentMatchesPosition(desiredRange)` — the
  /// one-based index of the match the selection sits on, or 0.
  int _getCurrentMatchesPosition(List<FindMatch> matches, Range selection) {
    for (int i = 0; i < matches.length; i++) {
      final Range range = matches[i].range;
      if (Range.equalsRange(range, selection)) return i + 1;
      if (!selection.isEmptyRange() && Range.containsRange(range, selection)) {
        return i + 1;
      }
    }
    return 0;
  }

  /// 1:1: `findFirstIdxMonotonousOrArrLen(matches, range => Range.compareRangesUsingStarts(range, selection) >= 0)`.
  int _firstMatchIndexAtOrAfter(List<FindMatch> matches, Range selection) {
    for (int i = 0; i < matches.length; i++) {
      if (Range.compareRangesUsingStarts(matches[i].range, selection) >= 0) {
        return i;
      }
    }
    return matches.length;
  }

  /// 1:1: `research()`'s find-scope expansion, followed by upstream
  /// `ITextModel.findMatches`'s "merge intersecting search ranges" step.
  ///
  /// Returns one search range per disjoint scope; null means the whole model.
  List<Range> _searchRanges(List<Range>? scopes) {
    if (scopes == null || scopes.isEmpty) {
      return <Range>[editor.model.getFullModelRange()];
    }
    final List<Range> expanded = <Range>[
      for (final Range scope in scopes) _expandFindScope(scope),
    ];
    // 1:1: `searchRanges.sort((d1, d2) => d1.startLineNumber - ...)`.
    expanded.sort((Range a, Range b) => Range.compareRangesUsingStarts(a, b));
    // 1:1: intersecting scopes are merged with `plusRange` before searching.
    final List<Range> unique = <Range>[];
    Range previous = expanded.first;
    for (int i = 1; i < expanded.length; i++) {
      final Range current = expanded[i];
      if (Range.areIntersecting(previous, current)) {
        previous = Range.plusRange(previous, current);
      } else {
        unique.add(previous);
        previous = current;
      }
    }
    unique.add(previous);
    return unique;
  }

  /// 1:1: the multi-line find scope expansion of `research()`: the first line
  /// from column 1 and the last line to its max column; a scope ending at
  /// column 1 drops that end line entirely.
  Range _expandFindScope(Range findScope) {
    if (findScope.startLineNumber != findScope.endLineNumber) {
      int endLineNumber = findScope.endLineNumber;
      if (findScope.endColumn == 1) {
        endLineNumber = endLineNumber - 1;
      }
      return Range(
        findScope.startLineNumber,
        1,
        endLineNumber,
        editor.model.getLineMaxColumn(endLineNumber),
      );
    }
    return findScope;
  }

  /// 1:1: `_findMatches(findScopes, captureMatches, limitResultCount)`.
  List<FindMatch> _findMatches(
    List<Range>? scopes, {
    required bool captureMatches,
    required int limitResultCount,
  }) {
    final SearchParams params = _searchParams;
    final List<FindMatch> found = <FindMatch>[];
    for (final Range range in _searchRanges(scopes)) {
      if (found.length >= limitResultCount) break;
      found.addAll(
        TextModelSearch.findMatches(
          editor.model,
          params,
          range,
          captureMatches,
          limitResultCount - found.length,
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
    return found;
  }

  /// 1:1: `new SearchParams(searchString, isRegex, matchCase, wholeWord ? wordSeparators : null)`.
  SearchParams get _searchParams => SearchParams(
    _options.searchString,
    _options.regex,
    _options.matchCase,
    _options.wholeWord ? usualWordSeparators : null,
  );

  void _notify() {
    for (final void Function() listener in List<void Function()>.of(
      _listeners,
    )) {
      listener();
    }
  }

  void _onEditorChanged(MonacoEditorChange change) {
    if (_disposed) return;
    if (change.content || change.model) {
      // 1:1: content changes (and `setModel`) set the find model's start
      // position and schedule `research(false)` — debounced through the 100ms
      // `_updateDecorationsScheduler` (`findModel.ts:105-111,133`).
      _startPosition = editor.primarySelection.getPosition();
      // `_ignoreModelContentChanged` (`findModel.ts:117-134`): replace edits set
      // it so the content-change handler researches synchronously instead of
      // debouncing (the matches must update immediately for the next
      // navigation).
      if (_ignoreModelContentChanged) {
        _ignoreModelContentChanged = false;
        _research();
      } else {
          _contentChangeResearchTimer?.cancel();
          _contentChangeResearchTimer = Timer(const Duration(milliseconds: 100), () {
            if (!_disposed) _research();
          });
        }
    } else if (change.selection && !_selecting) {
      // 1:1: `onDidChangeCursorPosition` sets the find model's start position
      // (upstream for the explicit/undo/redo reasons; the Dart port has no
      // cursor-change reason, so every non-self selection change does).
      _startPosition = editor.primarySelection.getPosition();
    }
  }

  int _offsetOfPosition(Position position) =>
      editor.model.getOffsetAt(position.lineNumber, position.column);

  //#endregion

  //#region navigation

  /// 1:1: `FindModelBoundToEditorModel.moveToNextMatch()`.
  ///
  /// Returns true when the selection moved to a match. With `loop` disabled the
  /// last match is re-focused instead of wrapping around, and `false` is
  /// returned because the selection did not move.
  bool findNext() => _moveToNextMatch(editor.primarySelection.getEndPosition());

  /// 1:1: `FindModelBoundToEditorModel.moveToPrevMatch()`.
  bool findPrevious() =>
      _moveToPrevMatch(editor.primarySelection.getStartPosition());

  /// 1:1: `CommonFindController.goToMatch(index)` →
  /// `FindModelBoundToEditorModel.moveToMatch(index)`.
  ///
  /// [index] is the zero-based match index `MoveToMatchFindAction`'s quick
  /// input computes (`toFindMatchIndex`); upstream `_moveToMatch` silently
  /// ignores an index without a match range, which the port reports as
  /// `false`.
  bool goToMatch(int index) => moveToMatch(index);

  /// 1:1: `_moveToNextMatch(after)`.
  bool _moveToNextMatch(Position after) {
    if (_disposed || _matches.isEmpty) return false;
    if (!canNavigateForward) {
      // we are beyond the last matched find result; instead of doing nothing,
      // refocus the last item.
      final FindMatch? previous = _matchBeforePosition(after);
      if (previous != null) _setCurrentFindMatch(previous.range);
      return false;
    }
    if (_matches.length < _matchLimit) {
      FindMatch? next = _matchAfterPosition(after);
      if (next != null &&
          next.range.isEmptyRange() &&
          next.range.getStartPosition().equalsPosition(after)) {
        // Looks like we're stuck at this position, unacceptable!
        after = _nextSearchPosition(after);
        next = _matchAfterPosition(after);
      }
      if (next == null) return false;
      _setCurrentFindMatch(next.range);
      return true;
    }
    // 1:1: `_getNextMatch(after, false, true)` once the match list is capped.
    final FindMatch? nextMatch = _getNextMatch(
      after,
      captureMatches: false,
      forceMove: true,
    );
    if (nextMatch == null) return false;
    _setCurrentFindMatch(nextMatch.range);
    return true;
  }

  /// 1:1: `_moveToPrevMatch(before)`.
  bool _moveToPrevMatch(Position before) {
    if (_disposed || _matches.isEmpty) return false;
    if (!canNavigateBack) {
      // we are beyond the first matched find result; refocus the first item.
      final FindMatch? next = _matchAfterPosition(before);
      if (next != null) _setCurrentFindMatch(next.range);
      return false;
    }
    if (_matches.length < _matchLimit) {
      FindMatch? previous = _matchBeforePosition(before);
      if (previous != null &&
          previous.range.isEmptyRange() &&
          previous.range.getStartPosition().equalsPosition(before)) {
        before = _prevSearchPosition(before);
        previous = _matchBeforePosition(before);
      }
      if (previous == null) return false;
      _setCurrentFindMatch(previous.range);
      return true;
    }
    final FindMatch? previousMatch = _getPreviousMatch(
      before,
      captureMatches: false,
    );
    if (previousMatch == null) return false;
    _setCurrentFindMatch(previousMatch.range);
    return true;
  }

  /// 1:1: `FindDecorations.matchAfterPosition(position)`.
  ///
  /// The first match at or after [position]; when nothing is after it, the find
  /// decorations wrap and return the first match.
  FindMatch? _matchAfterPosition(Position position) {
    if (_matches.isEmpty) return null;
    for (final FindMatch match in _matches) {
      final Range range = match.range;
      if (range.startLineNumber < position.lineNumber) continue;
      if (range.startLineNumber > position.lineNumber) return match;
      if (range.startColumn < position.column) continue;
      return match;
    }
    return _matches.first;
  }

  /// 1:1: `FindDecorations.matchBeforePosition(position)`.
  ///
  /// The last match ending at or before [position]; when nothing is before it,
  /// the find decorations wrap and return the last match.
  FindMatch? _matchBeforePosition(Position position) {
    if (_matches.isEmpty) return null;
    for (int i = _matches.length - 1; i >= 0; i--) {
      final Range range = _matches[i].range;
      if (range.endLineNumber > position.lineNumber) continue;
      if (range.endLineNumber < position.lineNumber) return _matches[i];
      if (range.endColumn > position.column) continue;
      return _matches[i];
    }
    return _matches.last;
  }

  /// 1:1: `isUsingLineStops` — a regex anchored with `^` or `$` advances a
  /// whole line after an empty match, otherwise one column.
  bool get _isUsingLineStops =>
      _options.regex &&
      (_options.searchString.contains('^') ||
          _options.searchString.contains(r'$'));

  /// 1:1: `_nextSearchPosition(after)`.
  Position _nextSearchPosition(Position after) {
    final model = editor.model;
    if (_isUsingLineStops ||
        after.column == model.getLineMaxColumn(after.lineNumber)) {
      final int lineNumber = after.lineNumber == model.getLineCount()
          ? 1
          : after.lineNumber + 1;
      return Position(lineNumber, 1);
    }
    return Position(after.lineNumber, after.column + 1);
  }

  /// 1:1: `_prevSearchPosition(before)`.
  Position _prevSearchPosition(Position before) {
    final model = editor.model;
    if (_isUsingLineStops || before.column == 1) {
      final int lineNumber = before.lineNumber == 1
          ? model.getLineCount()
          : before.lineNumber - 1;
      return Position(lineNumber, model.getLineMaxColumn(lineNumber));
    }
    return Position(before.lineNumber, before.column - 1);
  }

  /// 1:1: `_getSearchRange(model, findScope)` used by the capped navigation
  /// path; upstream uses the deprecated single `getFindScope()`.
  Range get _navigationSearchRange {
    final List<Range>? scopes = _searchScopes;
    if (scopes != null && scopes.isNotEmpty) {
      return _expandFindScope(scopes.first);
    }
    return editor.model.getFullModelRange();
  }

  /// 1:1: `_getNextMatch(after, captureMatches, forceMove, isRecursed)`.
  ///
  /// The capped-navigation path: the whole model is re-searched instead of
  /// walking the (limited) match list.
  FindMatch? _getNextMatch(
    Position after, {
    required bool captureMatches,
    required bool forceMove,
    bool isRecursed = false,
  }) {
    if (!hasMatches) {
      // 1:1: `_cannotFind()`.
      return null;
    }
    final Range searchRange = _navigationSearchRange;
    Position position = Position(after.lineNumber, after.column);
    if (Position.isBefore(searchRange.getEndPosition(), position)) {
      position = searchRange.getStartPosition();
    }
    if (Position.isBefore(position, searchRange.getStartPosition())) {
      position = searchRange.getStartPosition();
    }
    final SearchParams params = _searchParams;
    FindMatch? match = TextModelSearch.findNextMatch(
      editor.model,
      params,
      position,
      captureMatches,
    );
    if (forceMove &&
        match != null &&
        match.range.isEmptyRange() &&
        match.range.getStartPosition().equalsPosition(position)) {
      // Looks like we're stuck at this position, unacceptable!
      position = _nextSearchPosition(position);
      match = TextModelSearch.findNextMatch(
        editor.model,
        params,
        position,
        captureMatches,
      );
    }
    if (match == null) {
      // there is precisely one match and the selection is on top of it
      return null;
    }
    if (!isRecursed && !Range.containsRange(searchRange, match.range)) {
      return _getNextMatch(
        match.range.getEndPosition(),
        captureMatches: captureMatches,
        forceMove: forceMove,
        isRecursed: true,
      );
    }
    return match;
  }

  /// 1:1: the capped `_moveToPrevMatch(before, isRecursed)` search path.
  ///
  /// A previous match is always searched with `forceMove` semantics: an empty
  /// match sitting exactly at [before] first steps back one search position.
  FindMatch? _getPreviousMatch(
    Position before, {
    required bool captureMatches,
    bool isRecursed = false,
  }) {
    if (!hasMatches) {
      // 1:1: `_cannotFind()`.
      return null;
    }
    final Range searchRange = _navigationSearchRange;
    Position position = Position(before.lineNumber, before.column);
    // 1:1: `// ...(----)...|...` then `// ...|...(----)...`
    if (Position.isBefore(searchRange.getEndPosition(), position)) {
      position = searchRange.getEndPosition();
    }
    if (Position.isBefore(position, searchRange.getStartPosition())) {
      position = searchRange.getEndPosition();
    }
    final SearchParams params = _searchParams;
    FindMatch? previous = TextModelSearch.findPreviousMatch(
      editor.model,
      params,
      position,
      captureMatches,
    );
    if (previous != null &&
        previous.range.isEmptyRange() &&
        previous.range.getStartPosition().equalsPosition(position)) {
      // Looks like we're stuck at this position, unacceptable!
      position = _prevSearchPosition(position);
      previous = TextModelSearch.findPreviousMatch(
        editor.model,
        params,
        position,
        captureMatches,
      );
    }
    if (previous == null) {
      // there is precisely one match and the selection is on top of it
      return null;
    }
    if (!isRecursed && !Range.containsRange(searchRange, previous.range)) {
      return _getPreviousMatch(
        previous.range.getStartPosition(),
        captureMatches: captureMatches,
        isRecursed: true,
      );
    }
    return previous;
  }

  /// 1:1: `_setCurrentFindMatch(match)`.
  void _setCurrentFindMatch(Range match) {
    int matchesPosition = 0;
    for (int i = 0; i < _matches.length; i++) {
      if (Range.equalsRange(_matches[i].range, match)) {
        matchesPosition = i + 1;
        break;
      }
    }
    _matchesPosition = matchesPosition;
    _selecting = true;
    try {
      editor.setSelections(<Selection>[
        Selection(
          match.startLineNumber,
          match.startColumn,
          match.endLineNumber,
          match.endColumn,
        ),
      ]);
    } finally {
      _selecting = false;
    }
    _notify();
  }

  /// 1:1: `moveToMatch(index)` — a zero based index into the find decorations.
  bool moveToMatch(int index) {
    if (_disposed || index < 0 || index >= _matches.length) return false;
    _setCurrentFindMatch(_matches[index].range);
    return true;
  }

  //#endregion

  //#region replace

  /// 1:1: `_getReplacePattern()`.
  ReplacePattern get _replacePattern => _options.regex
      ? parseReplaceString(_options.replaceString)
      : ReplacePattern.fromStaticValue(_options.replaceString);

  /// 1:1: `FindModelBoundToEditorModel.replace()`.
  ///
  /// The selection must sit on a match to be replaced; otherwise the next
  /// match is selected (the find widget's "replace" then replaces it).
  bool replace() {
    if (_disposed || !hasMatches) return false;
    final ReplacePattern replacePattern = _replacePattern;
    final Selection selection = editor.primarySelection;
    final FindMatch? nextMatch = _getNextMatch(
      selection.getStartPosition(),
      captureMatches: true,
      forceMove: false,
    );
    if (nextMatch == null) return false;
    if (Range.equalsRange(selection.getRange(), nextMatch.range)) {
      // selection sits on a find match => replace it!
      final String replaceString = replacePattern.buildReplaceString(
        nextMatch.matches,
        _options.preserveCase,
      );
      final int start = _offsetOfPosition(nextMatch.range.getStartPosition());
      final int end = _offsetOfPosition(nextMatch.range.getEndPosition());
      final String value = editor.value;
      final String newText =
          value.substring(0, start) + replaceString + value.substring(end);
      final int newCaret = start + replaceString.length;
      _ignoreModelContentChanged = true;
      editor.applyTextInput(
        newText,
        selectionAnchorOffset: newCaret,
        selectionExtentOffset: newCaret,
        closeUndoGroup: true,
        // Upstream `replace` executes `ReplaceCommand` (`findModel.ts:494-496`),
        // not keyboard `_type`, so `onWillType` never fires.
        captureOvertyping: false,
      );
      // 1:1: `decorations.setStartPosition(...)` + `research(true)`: the
      // content change listener already re-researched; move to the next match
      // from the position right after the replacement (`cursorMoveOnType` is
      // on by default).
      _startPosition = editor.primarySelection.getPosition();
      _moveToNextMatch(_startPosition);
      return true;
    }
    // 1:1: `decorations.setStartPosition(editor.getPosition())` and
    // `_setCurrentFindMatch(nextMatch.range)`.
    _startPosition = editor.primarySelection.getPosition();
    _setCurrentFindMatch(nextMatch.range);
    return true;
  }

  /// 1:1: `FindModelBoundToEditorModel.replaceAll()` — replaces every
  /// occurrence (not just the highlighted `MATCHES_LIMIT` ones) in one undo
  /// step and returns how many replacements were made.
  int replaceAll() {
    if (_disposed || !hasMatches) return 0;
    final List<Range>? scopes = _searchScopes;
    // 1:1: `_regularReplaceAll(findScopes)`: all matches are recomputed with
    // `MAX_SAFE_SMALL_INTEGER`, so the display cap does not limit the edit.
    // (Upstream's `_largeReplaceAll()` regex shortcut is a performance path for
    // the same observable result and is not needed here.)
    final ReplacePattern replacePattern = _replacePattern;
    final List<FindMatch> matches = _findMatches(
      scopes,
      captureMatches:
          replacePattern.hasReplacementPatterns || _options.preserveCase,
      limitResultCount: _maxSafeSmallInteger,
    );
    if (matches.isEmpty) return 0;
    final List<String> replaceStrings = <String>[
      for (final FindMatch match in matches)
        replacePattern.buildReplaceString(match.matches, _options.preserveCase),
    ];

    // 1:1: `ReplaceAllCommand`: sort the edit operations by start, merge the
    // operations that touch each other, then apply them.
    final List<_ReplaceEdit> edits = <_ReplaceEdit>[];
    int cursor = 0;
    for (int i = 0; i < matches.length; i++) {
      final int start = _offsetOfPosition(matches[i].range.getStartPosition());
      final int end = _offsetOfPosition(matches[i].range.getEndPosition());
      if (start < cursor) continue;
      final String replacement = replaceStrings[i];
      if (edits.isNotEmpty && edits.last.end == start) {
        edits.last.text += replacement;
        edits.last.end = end;
      } else {
        edits.add(_ReplaceEdit(start, end, replacement));
      }
      cursor = end;
    }
    if (edits.isEmpty) return 0;

    final String value = editor.value;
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
    final bool stickToPreviousCharacter =
        emptySelection &&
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

    // Upstream `ReplaceAllCommand` applies the edits with `executeEdits` and
    // tracks the selection through them. `applyTextInput` is the typing entry
    // point: with multiple cursors it types at every cursor, which would
    // duplicate the new text. The document-level `value` setter applies the
    // smallest single edit (one undo step) and maps the existing selections
    // through it.
    if (editor.options.readOnly) return 0;
    _ignoreModelContentChanged = true;
    editor.value = newText;
    final Position anchorPosition = editor.model.getPositionAt(anchor);
    final Position extentPosition = editor.model.getPositionAt(extent);
    editor.setSelections(<Selection>[
      Selection(
        anchorPosition.lineNumber,
        anchorPosition.column,
        extentPosition.lineNumber,
        extentPosition.column,
      ),
    ]);
    return matches.length;
  }

  /// 1:1: `FindModelBoundToEditorModel.selectAllMatches()`.
  ///
  /// Selects every match (not limited by `MATCHES_LIMIT`) and keeps the editor
  /// selection as the primary one when it is one of the matches.
  void selectAllMatches() {
    if (_disposed || !hasMatches) return;
    final List<FindMatch> matches = _findMatches(
      _searchScopes,
      captureMatches: false,
      limitResultCount: _maxSafeSmallInteger,
    );
    if (matches.isEmpty) return;
    List<Selection> selections = <Selection>[
      for (final FindMatch match in matches)
        Selection(
          match.range.startLineNumber,
          match.range.startColumn,
          match.range.endLineNumber,
          match.range.endColumn,
        ),
    ];
    // If one of the ranges is the editor selection, then maintain it as primary
    final Selection editorSelection = editor.primarySelection;
    for (int i = 0; i < selections.length; i++) {
      if (Range.equalsRange(
        selections[i].getRange(),
        editorSelection.getRange(),
      )) {
        selections = <Selection>[
          editorSelection,
          ...selections.sublist(0, i),
          ...selections.sublist(i + 1),
        ];
        break;
      }
    }
    editor.setSelections(selections);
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
  int _trackOffset(int offset, int start, int end, int inserting, bool stick) {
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

  //#endregion

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _contentChangeResearchTimer?.cancel();
    _contentChangeResearchTimer = null;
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
