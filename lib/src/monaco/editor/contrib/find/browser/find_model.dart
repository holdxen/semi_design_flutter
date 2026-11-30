// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/find/browser/findModel.ts @bfbf12b
// (620 lines). Translated 1:1. Do not refactor.
//
// Adaptations (repo conventions, same carriers as findDecorations.dart):
//   - `IActiveCodeEditor` is a type-only carrier in the source; the ported
//     editor surface is accessed through a `dynamic` editor (the ported
//     FindDecorations does the same and only the find contribution reads it).
//     The model is the ported TextModel, which is the only implementation.
//   - `IModelContentChangedEvent` is the repo's structural `Map<String,dynamic>`
//     and `ICursorPositionChangedEvent` is read as a map (`reason`).
//   - `research(moveCursor, newFindScope?)` distinguishes "argument omitted"
//     (`undefined`, use decoration scopes) from "explicit null" (keep null).
//     Dart optional parameters cannot express that, so an internal `_undefined`
//     sentinel is used as the default value (control flow is unchanged).
//   - TS `ICommand` -> the ported `ICommand` from editor/common/commands.
//   - JS `String.replace(RegExp, ...)` in `_largeReplaceAll` is expressed with
//     Dart `replaceAll` / `replaceAllMapped` keeping the same branch and
//     replacement-pattern semantics (not exercised by this batch's tests,
//     which stay below MATCHES_LIMIT).
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays_find.dart'
    show findFirstIdxMonotonousOrArrLen;
import '../../../../base/common/async.dart' show RunOnceScheduler, TimeoutTimer;
import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../base/common/lifecycle.dart'
    show DisposableStore, IDisposable;
import '../../../../base/common/lifecycle.dart' as lifecycle;
import '../../../../base/common/uint.dart' show Constants;
import '../../../../platform/contextkey/common/contextkey.dart'
    show ContextKeyExpression, RawContextKey;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show IKeybindings, IKeybindingsPlatform;
import '../../../common/commands/command_interfaces.dart' show ICommand;
import '../../../common/commands/replace_command.dart'
    show ReplaceCommand, ReplaceCommandThatPreservesSelection;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/cursor_events.dart' show CursorChangeReason;
import '../../../common/editor_common.dart' show ScrollType;
import '../../../common/model.dart'
    show EndOfLinePreference, FindMatch, SearchData;
import '../../../common/model/text_model.dart' show TextModel;
import '../../../common/model/text_model_search.dart' show SearchParams;
import './find_decorations.dart' show FindDecorations;
import './find_state.dart' show FindReplaceState, FindReplaceStateChangedEvent;
import './replace_all_command.dart' show ReplaceAllCommand;
import './replace_pattern.dart' show ReplacePattern, parseReplaceString;

final RawContextKey<bool> CONTEXT_FIND_WIDGET_VISIBLE =
    RawContextKey<bool>('findWidgetVisible', false);
final ContextKeyExpression CONTEXT_FIND_WIDGET_NOT_VISIBLE =
    CONTEXT_FIND_WIDGET_VISIBLE.toNegated();
// Keep ContextKey use of 'Focussed' to not break when clauses
final RawContextKey<bool> CONTEXT_FIND_INPUT_FOCUSED =
    RawContextKey<bool>('findInputFocussed', false);
final RawContextKey<bool> CONTEXT_REPLACE_INPUT_FOCUSED =
    RawContextKey<bool>('replaceInputFocussed', false);

/// Context key that is true when any element within the Find widget has focus.
/// This includes the Find input, Replace input, checkboxes, buttons, etc.
final RawContextKey<bool> CONTEXT_FIND_WIDGET_FOCUSED =
    RawContextKey<bool>('findWidgetFocused', false);

final IKeybindings ToggleCaseSensitiveKeybinding = IKeybindings(
  primary: KeyMod.Alt | KeyCode.KeyC,
  mac: IKeybindingsPlatform(
      primary: KeyMod.CtrlCmd | KeyMod.Alt | KeyCode.KeyC),
);
final IKeybindings ToggleWholeWordKeybinding = IKeybindings(
  primary: KeyMod.Alt | KeyCode.KeyW,
  mac: IKeybindingsPlatform(
      primary: KeyMod.CtrlCmd | KeyMod.Alt | KeyCode.KeyW),
);
final IKeybindings ToggleRegexKeybinding = IKeybindings(
  primary: KeyMod.Alt | KeyCode.KeyR,
  mac: IKeybindingsPlatform(
      primary: KeyMod.CtrlCmd | KeyMod.Alt | KeyCode.KeyR),
);
final IKeybindings ToggleSearchScopeKeybinding = IKeybindings(
  primary: KeyMod.Alt | KeyCode.KeyL,
  mac: IKeybindingsPlatform(
      primary: KeyMod.CtrlCmd | KeyMod.Alt | KeyCode.KeyL),
);
final IKeybindings TogglePreserveCaseKeybinding = IKeybindings(
  primary: KeyMod.Alt | KeyCode.KeyP,
  mac: IKeybindingsPlatform(
      primary: KeyMod.CtrlCmd | KeyMod.Alt | KeyCode.KeyP),
);

const Map<String, String> FIND_IDS = <String, String>{
  'StartFindAction': 'actions.find',
  'StartFindWithSelection': 'actions.findWithSelection',
  'StartFindWithArgs': 'editor.actions.findWithArgs',
  'NextMatchFindAction': 'editor.action.nextMatchFindAction',
  'PreviousMatchFindAction': 'editor.action.previousMatchFindAction',
  'GoToMatchFindAction': 'editor.action.goToMatchFindAction',
  'NextSelectionMatchFindAction':
      'editor.action.nextSelectionMatchFindAction',
  'PreviousSelectionMatchFindAction':
      'editor.action.previousSelectionMatchFindAction',
  'StartFindReplaceAction': 'editor.action.startFindReplaceAction',
  'CloseFindWidgetCommand': 'closeFindWidget',
  'ToggleCaseSensitiveCommand': 'toggleFindCaseSensitive',
  'ToggleWholeWordCommand': 'toggleFindWholeWord',
  'ToggleRegexCommand': 'toggleFindRegex',
  'ToggleSearchScopeCommand': 'toggleFindInSelection',
  'TogglePreserveCaseCommand': 'togglePreserveCase',
  'ReplaceOneAction': 'editor.action.replaceOne',
  'ReplaceAllAction': 'editor.action.replaceAll',
  'SelectAllMatchesAction': 'editor.action.selectAllMatches',
};

const int MATCHES_LIMIT = 19999;
const int RESEARCH_DELAY = 240;

/// Sentinel used to model TS `undefined` for `research`'s optional argument.
class _Undefined {
  const _Undefined();
}

const Object _undefined = _Undefined();

/// 1:1: `FindModelBoundToEditorModel`.
class FindModelBoundToEditorModel {
  FindModelBoundToEditorModel(dynamic editor, FindReplaceState<Object> state)
      : _editor = editor,
        _state = state {
    _isDisposed = false;
    _startSearchingTimer = TimeoutTimer();

    _decorations = FindDecorations(_editor);
    _toDispose.add(_decorations);

    _updateDecorationsScheduler = RunOnceScheduler(() {
      if (!(_editor.hasModel() as bool)) {
        return;
      }
      return research(false);
    }, 100);
    _toDispose.add(_updateDecorationsScheduler);

    _toDispose.add(_editor.onDidChangeCursorPosition((Object? e) {
      final Map event = e as Map;
      final int reason = event['reason'] as int;
      if (reason == CursorChangeReason.Explicit ||
          reason == CursorChangeReason.Undo ||
          reason == CursorChangeReason.Redo) {
        _decorations.setStartPosition(_editor.getPosition());
      }
    }) as IDisposable);

    _ignoreModelContentChanged = false;
    _toDispose.add(_editor.onDidChangeModelContent((Object? e) {
      if (_ignoreModelContentChanged) {
        return;
      }
      final Map event = e as Map;
      if (event['isFlush'] == true) {
        // a model.setValue() was called
        _decorations.reset();
      }
      _decorations.setStartPosition(_editor.getPosition());
      _updateDecorationsScheduler.schedule();
    }) as IDisposable);

    _toDispose.add(_state.onFindReplaceStateChange(
        (FindReplaceStateChangedEvent e) => _onStateChanged(e)));

    research(false, _state.searchScope);
  }

  final dynamic _editor;
  final FindReplaceState<Object> _state;
  final DisposableStore _toDispose = DisposableStore();
  late FindDecorations _decorations;
  late bool _ignoreModelContentChanged;
  late TimeoutTimer _startSearchingTimer;

  late RunOnceScheduler _updateDecorationsScheduler;
  late bool _isDisposed;

  void dispose() {
    _isDisposed = true;
    lifecycle.dispose(_startSearchingTimer);
    _toDispose.dispose();
  }

  void _onStateChanged(FindReplaceStateChangedEvent e) {
    if (_isDisposed) {
      // The find model is disposed during a find state changed event
      return;
    }
    if (!(_editor.hasModel() as bool)) {
      // The find model will be disposed momentarily
      return;
    }
    if (e.searchString ||
        e.isReplaceRevealed ||
        e.isRegex ||
        e.wholeWord ||
        e.matchCase ||
        e.searchScope) {
      final TextModel model = _editor.getModel() as TextModel;

      if (model.isTooLargeForSyncing()) {
        _startSearchingTimer.cancel();

        _startSearchingTimer.setIfNotSet(() {
          if (e.searchScope) {
            research(e.moveCursor, _state.searchScope);
          } else {
            research(e.moveCursor);
          }
        }, RESEARCH_DELAY);
      } else {
        if (e.searchScope) {
          research(e.moveCursor, _state.searchScope);
        } else {
          research(e.moveCursor);
        }
      }
    }
  }

  static Range _getSearchRange(TextModel model, Range? findScope) {
    // If we have set now or before a find scope, use it for computing the search range
    if (findScope != null) {
      return findScope;
    }

    return model.getFullModelRange();
  }

  void research(bool moveCursor, [Object? newFindScope = _undefined]) {
    List<Range>? findScopes;
    if (!identical(newFindScope, _undefined)) {
      if (newFindScope != null) {
        if (newFindScope is! List<Range>) {
          findScopes = <Range>[newFindScope as Range];
        } else {
          findScopes = newFindScope;
        }
      }
    } else {
      findScopes = _decorations.getFindScopes();
    }
    if (findScopes != null) {
      findScopes = findScopes.map((Range findScope) {
        if (findScope.startLineNumber != findScope.endLineNumber) {
          int endLineNumber = findScope.endLineNumber;

          if (findScope.endColumn == 1) {
            endLineNumber = endLineNumber - 1;
          }

          return Range(
              findScope.startLineNumber,
              1,
              endLineNumber,
              (_editor.getModel() as TextModel).getLineMaxColumn(endLineNumber));
        }
        return findScope;
      }).toList();
    }

    final List<FindMatch> findMatches =
        _findMatches(findScopes, false, MATCHES_LIMIT);
    _decorations.set(findMatches, findScopes);

    final Selection editorSelection = _editor.getSelection() as Selection;
    int currentMatchesPosition =
        _decorations.getCurrentMatchesPosition(editorSelection);
    if (currentMatchesPosition == 0 && findMatches.isNotEmpty) {
      // current selection is not on top of a match
      // try to find its nearest result from the top of the document
      final int matchAfterSelection = findFirstIdxMonotonousOrArrLen<Range>(
          findMatches.map((FindMatch match) => match.range).toList(),
          (Range range) =>
              Range.compareRangesUsingStarts(range, editorSelection) >= 0);
      currentMatchesPosition =
          matchAfterSelection > 0 ? matchAfterSelection - 1 + 1 /** match position is one based */ : currentMatchesPosition;
    }

    _state.changeMatchInfo(
      currentMatchesPosition,
      _decorations.getCount(),
      null,
    );

    if (moveCursor && _cursorMoveOnType()) {
      _moveToNextMatch(_decorations.getStartPosition() as Position);
    }
  }

  /// `this._editor.getOption(EditorOption.find).cursorMoveOnType`.
  /// The ported configuration returns either the erased options map (test
  /// doubles) or an `IEditorFindOptions` instance.
  bool _cursorMoveOnType() {
    final Object? findOptions = _editor.getOption(EditorOption.find);
    if (findOptions is Map) {
      return findOptions['cursorMoveOnType'] == true;
    }
    return (findOptions as dynamic)?.cursorMoveOnType == true;
  }

  bool _hasMatches() {
    return (_state.matchesCount > 0);
  }

  bool _cannotFind() {
    if (!_hasMatches()) {
      final Range? findScope = _decorations.getFindScope();
      if (findScope != null) {
        // Reveal the selection so user is reminded that 'selection find' is on.
        _editor.revealRangeInCenterIfOutsideViewport(
            findScope, ScrollType.Smooth);
      }
      return true;
    }
    return false;
  }

  void _setCurrentFindMatch(Range match) {
    final int matchesPosition = _decorations.setCurrentFindMatch(match);
    _state.changeMatchInfo(
      matchesPosition,
      _decorations.getCount(),
      match,
    );

    _editor.setSelection(match);
    _editor.revealRangeInCenterIfOutsideViewport(match, ScrollType.Smooth);
  }

  Position _prevSearchPosition(Position before) {
    final bool isUsingLineStops = _state.isRegex &&
        (_state.searchString.indexOf('^') >= 0 ||
            _state.searchString.indexOf(r'$') >= 0);
    int lineNumber = before.lineNumber;
    int column = before.column;
    final TextModel model = _editor.getModel() as TextModel;

    if (isUsingLineStops || column == 1) {
      if (lineNumber == 1) {
        lineNumber = model.getLineCount();
      } else {
        lineNumber--;
      }
      column = model.getLineMaxColumn(lineNumber);
    } else {
      column--;
    }

    return Position(lineNumber, column);
  }

  void _moveToPrevMatch(Position before, [bool isRecursed = false]) {
    if (!_state.canNavigateBack()) {
      // we are beyond the first matched find result
      // instead of doing nothing, we should refocus the first item
      final Range? nextMatchRange = _decorations.matchAfterPosition(before);

      if (nextMatchRange != null) {
        _setCurrentFindMatch(nextMatchRange);
      }
      return;
    }
    if (_decorations.getCount() < MATCHES_LIMIT) {
      Range? prevMatchRange = _decorations.matchBeforePosition(before);

      if (prevMatchRange != null &&
          prevMatchRange.isEmpty() &&
          prevMatchRange.getStartPosition().equals(before)) {
        before = _prevSearchPosition(before);
        prevMatchRange = _decorations.matchBeforePosition(before);
      }

      if (prevMatchRange != null) {
        _setCurrentFindMatch(prevMatchRange);
      }

      return;
    }

    if (_cannotFind()) {
      return;
    }

    final Range? findScope = _decorations.getFindScope();
    final Range searchRange = FindModelBoundToEditorModel._getSearchRange(
        _editor.getModel() as TextModel, findScope);

    // ...(----)...|...
    if (searchRange.getEndPosition().isBefore(before)) {
      before = searchRange.getEndPosition();
    }

    // ...|...(----)...
    if (before.isBefore(searchRange.getStartPosition())) {
      before = searchRange.getEndPosition();
    }

    final int lineNumber = before.lineNumber;
    final int column = before.column;
    final TextModel model = _editor.getModel() as TextModel;

    Position position = Position(lineNumber, column);

    FindMatch? prevMatch = model.findPreviousMatch(
        _state.searchString,
        position,
        _state.isRegex,
        _state.matchCase,
        _state.wholeWord
            ? _editor.getOption(EditorOption.wordSeparators) as String?
            : null,
        false);

    if (prevMatch != null &&
        prevMatch.range.isEmpty() &&
        prevMatch.range.getStartPosition().equals(position)) {
      // Looks like we're stuck at this position, unacceptable!
      position = _prevSearchPosition(position);
      prevMatch = model.findPreviousMatch(
          _state.searchString,
          position,
          _state.isRegex,
          _state.matchCase,
          _state.wholeWord
              ? _editor.getOption(EditorOption.wordSeparators) as String?
              : null,
          false);
    }

    if (prevMatch == null) {
      // there is precisely one match and selection is on top of it
      return;
    }

    if (!isRecursed && !searchRange.containsRange(prevMatch.range)) {
      return _moveToPrevMatch(prevMatch.range.getStartPosition(), true);
    }

    _setCurrentFindMatch(prevMatch.range);
  }

  void moveToPrevMatch() {
    _moveToPrevMatch(
        (_editor.getSelection() as Selection).getStartPosition());
  }

  Position _nextSearchPosition(Position after) {
    final bool isUsingLineStops = _state.isRegex &&
        (_state.searchString.indexOf('^') >= 0 ||
            _state.searchString.indexOf(r'$') >= 0);

    int lineNumber = after.lineNumber;
    int column = after.column;
    final TextModel model = _editor.getModel() as TextModel;

    if (isUsingLineStops || column == model.getLineMaxColumn(lineNumber)) {
      if (lineNumber == model.getLineCount()) {
        lineNumber = 1;
      } else {
        lineNumber++;
      }
      column = 1;
    } else {
      column++;
    }

    return Position(lineNumber, column);
  }

  void _moveToNextMatch(Position after) {
    if (!_state.canNavigateForward()) {
      // we are beyond the last matched find result
      // instead of doing nothing, we should refocus the last item
      final Range? prevMatchRange = _decorations.matchBeforePosition(after);

      if (prevMatchRange != null) {
        _setCurrentFindMatch(prevMatchRange);
      }
      return;
    }
    if (_decorations.getCount() < MATCHES_LIMIT) {
      Range? nextMatchRange = _decorations.matchAfterPosition(after);

      if (nextMatchRange != null &&
          nextMatchRange.isEmpty() &&
          nextMatchRange.getStartPosition().equals(after)) {
        // Looks like we're stuck at this position, unacceptable!
        after = _nextSearchPosition(after);
        nextMatchRange = _decorations.matchAfterPosition(after);
      }
      if (nextMatchRange != null) {
        _setCurrentFindMatch(nextMatchRange);
      }

      return;
    }

    final FindMatch? nextMatch = _getNextMatch(after, false, true);
    if (nextMatch != null) {
      _setCurrentFindMatch(nextMatch.range);
    }
  }

  FindMatch? _getNextMatch(
      Position after, bool captureMatches, bool forceMove,
      [bool isRecursed = false]) {
    if (_cannotFind()) {
      return null;
    }

    final Range? findScope = _decorations.getFindScope();
    final Range searchRange = FindModelBoundToEditorModel._getSearchRange(
        _editor.getModel() as TextModel, findScope);

    // ...(----)...|...
    if (searchRange.getEndPosition().isBefore(after)) {
      after = searchRange.getStartPosition();
    }

    // ...|...(----)...
    if (after.isBefore(searchRange.getStartPosition())) {
      after = searchRange.getStartPosition();
    }

    final int lineNumber = after.lineNumber;
    final int column = after.column;
    final TextModel model = _editor.getModel() as TextModel;

    Position position = Position(lineNumber, column);

    FindMatch? nextMatch = model.findNextMatch(
        _state.searchString,
        position,
        _state.isRegex,
        _state.matchCase,
        _state.wholeWord
            ? _editor.getOption(EditorOption.wordSeparators) as String?
            : null,
        captureMatches);

    if (forceMove &&
        nextMatch != null &&
        nextMatch.range.isEmpty() &&
        nextMatch.range.getStartPosition().equals(position)) {
      // Looks like we're stuck at this position, unacceptable!
      position = _nextSearchPosition(position);
      nextMatch = model.findNextMatch(
          _state.searchString,
          position,
          _state.isRegex,
          _state.matchCase,
          _state.wholeWord
              ? _editor.getOption(EditorOption.wordSeparators) as String?
              : null,
          captureMatches);
    }

    if (nextMatch == null) {
      // there is precisely one match and selection is on top of it
      return null;
    }

    if (!isRecursed && !searchRange.containsRange(nextMatch.range)) {
      return _getNextMatch(
          nextMatch.range.getEndPosition(), captureMatches, forceMove, true);
    }

    return nextMatch;
  }

  void moveToNextMatch() {
    _moveToNextMatch((_editor.getSelection() as Selection).getEndPosition());
  }

  void _moveToMatch(int index) {
    final Range? decorationRange = _decorations.getDecorationRangeAt(index);
    if (decorationRange != null) {
      _setCurrentFindMatch(decorationRange);
    }
  }

  void moveToMatch(int index) {
    _moveToMatch(index);
  }

  ReplacePattern _getReplacePattern() {
    if (_state.isRegex) {
      return parseReplaceString(_state.replaceString);
    }
    return ReplacePattern.fromStaticValue(_state.replaceString);
  }

  void replace() {
    if (!_hasMatches()) {
      return;
    }

    final ReplacePattern replacePattern = _getReplacePattern();
    final Selection selection = _editor.getSelection() as Selection;
    final FindMatch? nextMatch =
        _getNextMatch(selection.getStartPosition(), true, false);
    if (nextMatch != null) {
      if (selection.equalsRange(nextMatch.range)) {
        // selection sits on a find match => replace it!
        final String replaceString =
            replacePattern.buildReplaceString(nextMatch.matches, _state.preserveCase);

        final ICommand command = ReplaceCommand(selection, replaceString);

        _executeEditorCommand('replace', command);

        _decorations.setStartPosition(Position(
            selection.startLineNumber,
            selection.startColumn + replaceString.length));
        research(true);
      } else {
        _decorations.setStartPosition(_editor.getPosition());
        _setCurrentFindMatch(nextMatch.range);
      }
    }
  }

  List<FindMatch> _findMatches(
      List<Range>? findScopes, bool captureMatches, int limitResultCount) {
    final List<Object?> scopes =
        findScopes == null ? <Object?>[null] : findScopes.cast<Object?>();
    final List<Range> searchRanges = scopes
        .map((Object? scope) => FindModelBoundToEditorModel._getSearchRange(
            _editor.getModel() as TextModel, scope as Range?))
        .toList();

    return (_editor.getModel() as TextModel).findMatches(
        _state.searchString,
        searchRanges,
        _state.isRegex,
        _state.matchCase,
        _state.wholeWord
            ? _editor.getOption(EditorOption.wordSeparators) as String?
            : null,
        captureMatches,
        limitResultCount);
  }

  void replaceAll() {
    if (!_hasMatches()) {
      return;
    }

    final List<Range>? findScopes = _decorations.getFindScopes();

    if (findScopes == null && _state.matchesCount >= MATCHES_LIMIT) {
      // Doing a replace on the entire file that is over ${MATCHES_LIMIT} matches
      _largeReplaceAll();
    } else {
      _regularReplaceAll(findScopes);
    }

    research(false);
  }

  void _largeReplaceAll() {
    final SearchParams searchParams = SearchParams(
        _state.searchString,
        _state.isRegex,
        _state.matchCase,
        _state.wholeWord
            ? _editor.getOption(EditorOption.wordSeparators) as String?
            : null);
    final SearchData? searchData = searchParams.parseSearchRequest();
    if (searchData == null) {
      return;
    }

    RegExp searchRegex = searchData.regex;
    if (!searchRegex.isMultiLine) {
      // TS rebuilds the regex with `mu` (+i/+g while collecting flags);
      // Dart RegExp always replaces globally and takes the flags explicitly.
      searchRegex = RegExp(searchRegex.pattern,
          caseSensitive: !searchRegex.isCaseSensitive,
          multiLine: true,
          unicode: true);
    }

    final TextModel model = _editor.getModel() as TextModel;
    final String modelText = model.getValue(EndOfLinePreference.LF);
    final Range fullModelRange = model.getFullModelRange();

    final ReplacePattern replacePattern = _getReplacePattern();
    String resultText;
    final bool preserveCase = _state.preserveCase;

    if (replacePattern.hasReplacementPatterns || preserveCase) {
      resultText = modelText.replaceAllMapped(searchRegex, (Match match) {
        final List<String> arguments = <String>[
          match.group(0) ?? '',
          for (int i = 1; i <= match.groupCount; i++) match.group(i) ?? ''
        ];
        return replacePattern.buildReplaceString(arguments, preserveCase);
      });
    } else {
      resultText = modelText.replaceAll(
          searchRegex, replacePattern.buildReplaceString(null, preserveCase));
    }

    final ICommand command = ReplaceCommandThatPreservesSelection(
        fullModelRange, resultText, _editor.getSelection() as Selection);
    _executeEditorCommand('replaceAll', command);
  }

  void _regularReplaceAll(List<Range>? findScopes) {
    final ReplacePattern replacePattern = _getReplacePattern();
    // Get all the ranges (even more than the highlighted ones)
    final List<FindMatch> matches = _findMatches(
        findScopes,
        replacePattern.hasReplacementPatterns || _state.preserveCase,
        Constants.MAX_SAFE_SMALL_INTEGER);

    final List<String> replaceStrings =
        List<String>.filled(matches.length, '');
    for (int i = 0, len = matches.length; i < len; i++) {
      replaceStrings[i] = replacePattern.buildReplaceString(
          matches[i].matches, _state.preserveCase);
    }

    final ICommand command = ReplaceAllCommand(_editor.getSelection() as Selection,
        matches.map((FindMatch m) => m.range).toList(), replaceStrings);
    _executeEditorCommand('replaceAll', command);
  }

  void selectAllMatches() {
    if (!_hasMatches()) {
      return;
    }

    final List<Range>? findScopes = _decorations.getFindScopes();

    // Get all the ranges (even more than the highlighted ones)
    final List<FindMatch> matches = _findMatches(
        findScopes, false, Constants.MAX_SAFE_SMALL_INTEGER);
    List<Selection> selections = matches
        .map((FindMatch m) => Selection(m.range.startLineNumber,
            m.range.startColumn, m.range.endLineNumber, m.range.endColumn))
        .toList();

    // If one of the ranges is the editor selection, then maintain it as primary
    final Selection editorSelection = _editor.getSelection() as Selection;
    for (int i = 0, len = selections.length; i < len; i++) {
      final Selection sel = selections[i];
      if (sel.equalsRange(editorSelection)) {
        selections = <Selection>[
          editorSelection,
          ...selections.sublist(0, i),
          ...selections.sublist(i + 1)
        ];
        break;
      }
    }

    _editor.setSelections(selections);
  }

  void _executeEditorCommand(String source, ICommand command) {
    try {
      _ignoreModelContentChanged = true;
      _editor.pushUndoStop();
      _editor.executeCommand(source, command);
      _editor.pushUndoStop();
    } finally {
      _ignoreModelContentChanged = false;
    }
  }
}
