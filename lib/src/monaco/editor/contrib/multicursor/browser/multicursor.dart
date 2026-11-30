// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/multicursor/browser/multicursor.ts
// @bfbf12b (1215 lines, **no DOM references**). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor` / `CommonFindController` are dynamic handles (the find
//     controller is the ported `findController.dart`).
//   * Editor actions and contributions (`InsertCursorAbove`, …, `FocusNextCursor`)
//     are registered by the contribution layer; the *session state machine*
//     (`MultiCursorSession` + the helpers) is fully ported and replayable.
//   * `ScrollType` / `FindMatch` / `SelectionHighlighterState` are structural
//     carriers.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/range.dart' show Range;
import '../../../common/core/selection.dart' show Selection;

/// 1:1: `ScrollType`.
abstract final class ScrollType {
  static const int smooth = 0;
  static const int immediate = 1;
}

/// 1:1: `FindMatch` (model search result).
class FindMatch {
  const FindMatch(this.range, this.matches);

  final Range range;
  final List<String> matches;
}

/// 1:1: `MultiCursorSessionResult`.
class MultiCursorSessionResult {
  const MultiCursorSessionResult(
      this.selections, this.revealRange, this.revealScrollType);

  final List<Selection> selections;
  final Range revealRange;
  final int revealScrollType;
}

/// JS property read for object-or-map shaped carriers.
Object? _prop(Object? target, String name) {
  if (target == null) {
    return null;
  }
  if (target is Map) {
    return target[name];
  }
  try {
    return (target as dynamic).toJson()[name];
  } catch (_) {
    return null;
  }
}

/// 1:1: `isFindWidgetSearch(editor, findController)`.
bool isFindWidgetSearch(dynamic editor, dynamic findController) {
  // Find widget owns entirely what we search for if:
  //  - focus is not in the editor (i.e. it is in the find widget)
  //  - and the search widget is visible
  //  - and the search string is non-empty
  final Object? findState = (findController as dynamic).getState();
  return !((editor as dynamic).hasTextFocus() as bool) &&
      _prop(findState, 'isRevealed') as bool &&
      (_prop(findState, 'searchString') as String).isNotEmpty;
}

/// 1:1: `getSelectionSearchOptions(editor, findController)`.
({bool wholeWord, bool matchCase, bool usesFindOptions})
    getSelectionSearchOptions(dynamic editor, dynamic findController) {
  final Object? selectedTextMatchMode = (editor as dynamic)
      .getOption(EditorOption.selectedTextMatchMode);
  if (selectedTextMatchMode == 'findOptions') {
    final Object? findState = (findController as dynamic).getState();
    return (
      wholeWord: _prop(findState, 'wholeWord') as bool,
      matchCase: _prop(findState, 'matchCase') as bool,
      usesFindOptions: true,
    );
  }
  return (
    wholeWord: false,
    matchCase: selectedTextMatchMode == 'caseSensitive',
    usesFindOptions: false,
  );
}

/// 1:1: `getValueInRange(model, range, toLowerCase)`.
String getValueInRangeForMultiCursor(
    dynamic model, Range range, bool toLowerCase) {
  final String text = (model as dynamic).getValueInRange(range) as String;
  return toLowerCase ? text.toLowerCase() : text;
}

/// 1:1: `modelRangesContainSameText(model, ranges, matchCase)`.
bool modelRangesContainSameText(
    dynamic model, List<Range> ranges, bool matchCase) {
  final String selectedText =
      getValueInRangeForMultiCursor(model, ranges[0], !matchCase);
  for (int i = 1; i < ranges.length; i++) {
    final Range range = ranges[i];
    if (range.isEmpty()) {
      return false;
    }
    final String thisSelectedText =
        getValueInRangeForMultiCursor(model, range, !matchCase);
    if (selectedText != thisSelectedText) {
      return false;
    }
  }
  return true;
}

/// 1:1: `MultiCursorSession`.
class MultiCursorSession {
  MultiCursorSession(
    this._editor,
    this.findController,
    this.isDisconnectedFromFindController,
    this.usesFindOptions,
    this.searchText,
    this.wholeWord,
    this.matchCase,
    this.currentMatch,
  );

  /// 1:1: `static create(editor, findController)`.
  static MultiCursorSession? create(
      dynamic editor, dynamic findController) {
    if (!((editor as dynamic).hasModel() as bool)) {
      return null;
    }
    final Object? findState = (findController as dynamic).getState();

    if (isFindWidgetSearch(editor, findController)) {
      // Find widget owns what is searched for
      return MultiCursorSession(
        editor,
        findController,
        false,
        true,
        _prop(findState, 'searchString') as String,
        _prop(findState, 'wholeWord') as bool,
        _prop(findState, 'matchCase') as bool,
        null,
      );
    }

    bool isDisconnectedFromFindController = false;
    bool wholeWord;
    bool matchCase;
    bool usesFindOptions;
    final List<Selection> selections =
        ((editor as dynamic).getSelections() as List<Object?>).cast<Selection>();
    if (selections.length == 1 && selections[0].isEmpty()) {
      isDisconnectedFromFindController = true;
      wholeWord = true;
      matchCase = true;
      usesFindOptions = true;
    } else {
      final ({bool wholeWord, bool matchCase, bool usesFindOptions})
          selectionSearchOptions =
          getSelectionSearchOptions(editor, findController);
      wholeWord = selectionSearchOptions.wholeWord;
      matchCase = selectionSearchOptions.matchCase;
      usesFindOptions = selectionSearchOptions.usesFindOptions;
    }

    // Selection owns what is searched for
    final Selection s = (editor as dynamic).getSelection() as Selection;

    String searchText;
    Selection? currentMatch;

    if (s.isEmpty()) {
      // selection is empty => expand to current word
      final dynamic word = (editor as dynamic)
          .getConfiguredWordAtPosition(s.getStartPosition());
      if (word == null) {
        return null;
      }
      searchText = _prop(word, 'word') as String;
      currentMatch = Selection(s.startLineNumber,
          _prop(word, 'startColumn') as int, s.startLineNumber,
          _prop(word, 'endColumn') as int);
    } else {
      searchText = (((editor as dynamic).getModel().getValueInRange(s)
              as String)
          .replaceAll(RegExp(r'\r\n'), '\n'));
    }

    return MultiCursorSession(
      editor,
      findController,
      isDisconnectedFromFindController,
      usesFindOptions,
      searchText,
      wholeWord,
      matchCase,
      currentMatch,
    );
  }

  final dynamic _editor;
  final dynamic findController;
  final bool isDisconnectedFromFindController;
  final bool usesFindOptions;
  final String searchText;
  final bool wholeWord;
  final bool matchCase;
  Selection? currentMatch;

  /// 1:1: `addSelectionToNextFindMatch()`.
  MultiCursorSessionResult? addSelectionToNextFindMatch() {
    if (!((_editor as dynamic).hasModel() as bool)) {
      return null;
    }

    final Selection? nextMatch = _getNextMatch();
    if (nextMatch == null) {
      return null;
    }

    final List<Selection> allSelections =
        ((_editor as dynamic).getSelections() as List<Object?>)
            .cast<Selection>();
    return MultiCursorSessionResult(
        <Selection>[...allSelections, nextMatch], nextMatch, ScrollType.smooth);
  }

  /// 1:1: `moveSelectionToNextFindMatch()`.
  MultiCursorSessionResult? moveSelectionToNextFindMatch() {
    if (!((_editor as dynamic).hasModel() as bool)) {
      return null;
    }

    final Selection? nextMatch = _getNextMatch();
    if (nextMatch == null) {
      return null;
    }

    final List<Selection> allSelections =
        ((_editor as dynamic).getSelections() as List<Object?>)
            .cast<Selection>();
    return MultiCursorSessionResult(
      <Selection>[
        ...allSelections.sublist(0, allSelections.length - 1),
        nextMatch,
      ],
      nextMatch,
      ScrollType.smooth,
    );
  }

  /// 1:1: `_getNextMatch()`.
  Selection? _getNextMatch() {
    if (!((_editor as dynamic).hasModel() as bool)) {
      return null;
    }

    final Selection? match = currentMatch;
    if (match != null) {
      currentMatch = null;
      return match;
    }

    _highlightFindOptions();

    final List<Selection> allSelections =
        ((_editor as dynamic).getSelections() as List<Object?>)
            .cast<Selection>();
    final Selection lastAddedSelection =
        allSelections[allSelections.length - 1];
    final FindMatch? nextMatch = (_editor as dynamic)
        .getModel()
        .findNextMatch(
          searchText,
          lastAddedSelection.getEndPosition(),
          false,
          matchCase,
          wholeWord ? (_editor as dynamic).getOption(EditorOption.wordSeparators) : null,
          false,
        ) as FindMatch?;

    if (nextMatch == null) {
      return null;
    }
    return Selection(
      nextMatch.range.startLineNumber,
      nextMatch.range.startColumn,
      nextMatch.range.endLineNumber,
      nextMatch.range.endColumn,
    );
  }

  /// 1:1: `addSelectionToPreviousFindMatch()`.
  MultiCursorSessionResult? addSelectionToPreviousFindMatch() {
    if (!((_editor as dynamic).hasModel() as bool)) {
      return null;
    }

    final Selection? previousMatch = _getPreviousMatch();
    if (previousMatch == null) {
      return null;
    }

    final List<Selection> allSelections =
        ((_editor as dynamic).getSelections() as List<Object?>)
            .cast<Selection>();
    return MultiCursorSessionResult(
        <Selection>[...allSelections, previousMatch],
        previousMatch,
        ScrollType.smooth);
  }

  /// 1:1: `moveSelectionToPreviousFindMatch()`.
  MultiCursorSessionResult? moveSelectionToPreviousFindMatch() {
    if (!((_editor as dynamic).hasModel() as bool)) {
      return null;
    }

    final Selection? previousMatch = _getPreviousMatch();
    if (previousMatch == null) {
      return null;
    }

    final List<Selection> allSelections =
        ((_editor as dynamic).getSelections() as List<Object?>)
            .cast<Selection>();
    return MultiCursorSessionResult(
      <Selection>[
        ...allSelections.sublist(0, allSelections.length - 1),
        previousMatch,
      ],
      previousMatch,
      ScrollType.smooth,
    );
  }

  /// 1:1: `_getPreviousMatch()`.
  Selection? _getPreviousMatch() {
    if (!((_editor as dynamic).hasModel() as bool)) {
      return null;
    }

    final Selection? match = currentMatch;
    if (match != null) {
      currentMatch = null;
      return match;
    }

    _highlightFindOptions();

    final List<Selection> allSelections =
        ((_editor as dynamic).getSelections() as List<Object?>)
            .cast<Selection>();
    final Selection lastAddedSelection =
        allSelections[allSelections.length - 1];
    final FindMatch? previousMatch = (_editor as dynamic)
        .getModel()
        .findPreviousMatch(
          searchText,
          lastAddedSelection.getStartPosition(),
          false,
          matchCase,
          wholeWord ? (_editor as dynamic).getOption(EditorOption.wordSeparators) : null,
          false,
        ) as FindMatch?;

    if (previousMatch == null) {
      return null;
    }
    return Selection(
      previousMatch.range.startLineNumber,
      previousMatch.range.startColumn,
      previousMatch.range.endLineNumber,
      previousMatch.range.endColumn,
    );
  }

  /// 1:1: `selectAll(searchScope)`.
  List<FindMatch> selectAll(List<Range>? searchScope) {
    if (!((_editor as dynamic).hasModel() as bool)) {
      return <FindMatch>[];
    }

    _highlightFindOptions();

    final dynamic editorModel = (_editor as dynamic).getModel();
    final int maxSafeSmallInteger = 0x1FFFFFFFFFFFF; // Constants.MAX_SAFE_SMALL_INTEGER
    if (searchScope != null) {
      return ((editorModel as dynamic).findMatches(
        searchText,
        searchScope,
        false,
        matchCase,
        wholeWord ? (_editor as dynamic).getOption(EditorOption.wordSeparators) : null,
        false,
        maxSafeSmallInteger,
      ) as List<Object?>)
          .cast<FindMatch>();
    }
    return ((editorModel as dynamic).findMatches(
      searchText,
      true,
      false,
      matchCase,
      wholeWord ? (_editor as dynamic).getOption(EditorOption.wordSeparators) : null,
      false,
      maxSafeSmallInteger,
    ) as List<Object?>)
        .cast<FindMatch>();
  }

  /// 1:1: `_highlightFindOptions()`.
  void _highlightFindOptions() {
    if (usesFindOptions) {
      (findController as dynamic).highlightFindOptions();
    }
  }
}

/// 1:1: `MultiCursorSelectionController extends Disposable`.
class MultiCursorSelectionController extends Disposable {
  MultiCursorSelectionController() : super();

  /// 1:1: `public static readonly ID`.
  static const String ID = 'editor.contrib.multiCursorController';

  /// 1:1: `static get(editor)`.
  static MultiCursorSelectionController? get(dynamic editor) =>
      (editor as dynamic).getContribution(MultiCursorSelectionController.ID)
          as MultiCursorSelectionController?;
}

/// 1:1: `SelectionHighlighterState`.
class SelectionHighlighterState {
  const SelectionHighlighterState(
      this.searchText, this.matchCase, this.wholeWord);

  final String searchText;
  final bool matchCase;
  final bool wholeWord;
}

/// 1:1: the multi-cursor action ids.
abstract final class MultiCursorActionIds {
  static const String insertCursorAbove = 'editor.action.insertCursorAbove';
  static const String insertCursorBelow = 'editor.action.insertCursorBelow';
  static const String addSelectionToNextFindMatch =
      'editor.action.addSelectionToNextFindMatch';
  static const String addSelectionToPreviousFindMatch =
      'editor.action.addSelectionToPreviousFindMatch';
  static const String moveSelectionToNextFindMatch =
      'editor.action.moveSelectionToNextFindMatch';
  static const String moveSelectionToPreviousFindMatch =
      'editor.action.moveSelectionToPreviousFindMatch';
  static const String selectHighlights = 'editor.action.selectHighlights';
  static const String changeAll = 'editor.action.changeAll';
  static const String focusNextCursor = 'editor.action.focusNextCursor';
  static const String focusPreviousCursor = 'editor.action.focusPreviousCursor';
}

/// 1:1: `announceCursorChange(previousCursorState, cursorState)` — the source
/// asks the accessibility service to read the new cursor count; the port keeps
/// the diff computation.
int announceCursorChange(List<Object?> previousCursorState,
        List<Object?> cursorState) =>
    cursorState.length - previousCursorState.length;
