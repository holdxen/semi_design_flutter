// Find-start seeding — a 1:1 port of the parts of
// `src/vs/editor/contrib/find/browser/findController.ts` that turn the editor
// selection (and the `editor.find.seedSearchStringFromSelection` option) into
// the find widget's initial search string:
//
//   * `getSelectionSearchString(editor, seedSearchStringFromSelection, seedSearchStringFromNonEmptySelection)`
//   * the `IFindStartOptions.seedSearchStringFromSelection` /
//     `seedSearchStringFromNonEmptySelection` argument pair every find command
//     computes from the option
//   * the regex auto-escaping `_start()` applies to a seeded string
//
// The widget/UI owns visibility, replace reveal and clipboard seeding; this
// service layer owns the search string and the search scope that reach the
// match state.
import '../controller/editor_options.dart';
import '../controller/monaco_editor_controller.dart';
import 'find_controller.dart' show findTextClipboard;
import '../language/document_highlight.dart'
    show WordAtPosition;
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import '../textbuffer/strings.dart';

/// 1:1: `SEARCH_STRING_MAX_LENGTH` in `findController.ts`.
const int searchStringMaxLength = 524288;

/// 1:1: the `editor.find.autoFindInSelection` switch in `FindController._start`:
///
/// ```
/// case 'always':    updateSearchScope = true
/// case 'never':     updateSearchScope = false
/// case 'multiline': updateSearchScope =
///     selection.startLineNumber !== selection.endLineNumber
/// ```
///
/// The caller then applies upstream's `opts.updateSearchScope =
/// opts.updateSearchScope || updateSearchScope` and turns the non-empty
/// selections into the find scope (`CommonFindController._start`).
bool autoFindInSelectionUpdatesScope(
  MonacoAutoFindInSelection option,
  Selection selection,
) {
  switch (option) {
    case MonacoAutoFindInSelection.never:
      return false;
    case MonacoAutoFindInSelection.always:
      return true;
    case MonacoAutoFindInSelection.multiline:
      return selection.startLineNumber != selection.endLineNumber;
  }
}

/// 1:1: the `seedSearchStringFromSelection` argument union
/// `'single' | 'multiple'` of `getSelectionSearchString`.
enum FindSeedSearchString { single, multiple }

/// 1:1: the two seed arguments of `IFindStartOptions` that decide whether the
/// find widget's search string comes from the editor selection.
class FindStartSeedOptions {
  const FindStartSeedOptions({
    this.seedSearchStringFromSelection = FindSeedSearchString.single,
    this.seedSearchStringFromNonEmptySelection = false,
    this.seedSearchStringFromGlobalClipboard = false,
  });

  final FindSeedSearchString seedSearchStringFromSelection;

  /// 1:1: `seedSearchStringFromNonEmptySelection` — true only for
  /// `editor.find.seedSearchStringFromSelection: 'selection'`, which seeds the
  /// selection but not the word at the cursor.
  final bool seedSearchStringFromNonEmptySelection;

  /// 1:1: `seedSearchStringFromGlobalClipboard` — when no selection seed was
  /// found, the search string is the shared find-clipboard term
  /// (`findController.ts:347-359`; every `StartFindAction` /
  /// `MatchFindAction` arms it from `editor.find.globalFindClipboard`).
  final bool seedSearchStringFromGlobalClipboard;

  /// 1:1: the arguments `StartFindAction`, `StartFindReplaceAction` and
  /// `MatchFindAction` compute:
  ///
  /// ```
  /// seedSearchStringFromSelection: option !== 'never' ? 'single' : 'none'
  /// seedSearchStringFromNonEmptySelection: option === 'selection'
  /// ```
  ///
  /// `editor.find.seedSearchStringFromSelection` has the values
  /// `'never' | 'always' | 'selection'`; the Dart enum names them
  /// `never` / `always` / `singleSelection`. `null` means "never seed"
  /// (upstream's `'none'`).
  static FindStartSeedOptions? forOption(
    MonacoSeedSearchStringFromSelection option, {
    bool seedSearchStringFromGlobalClipboard = false,
  }) {
    switch (option) {
      case MonacoSeedSearchStringFromSelection.never:
        return null;
      case MonacoSeedSearchStringFromSelection.singleSelection:
        // `option === 'selection'`: only a non-empty selection seeds.
        return FindStartSeedOptions(
          seedSearchStringFromNonEmptySelection: true,
          seedSearchStringFromGlobalClipboard:
              seedSearchStringFromGlobalClipboard,
        );
      case MonacoSeedSearchStringFromSelection.always:
        // `option === 'always'`: a selection or the word at the cursor seeds.
        return FindStartSeedOptions(
          seedSearchStringFromGlobalClipboard:
              seedSearchStringFromGlobalClipboard,
        );
    }
  }

  /// 1:1: `StartFindWithSelectionAction` (Cmd/Ctrl+E) — always seeds from the
  /// selection, multiple lines allowed, no word-at-cursor fallback.
  static const FindStartSeedOptions withSelection = FindStartSeedOptions(
    seedSearchStringFromSelection: FindSeedSearchString.multiple,
  );

  @override
  bool operator ==(Object other) =>
      other is FindStartSeedOptions &&
      other.seedSearchStringFromSelection == seedSearchStringFromSelection &&
      other.seedSearchStringFromNonEmptySelection ==
          seedSearchStringFromNonEmptySelection &&
      other.seedSearchStringFromGlobalClipboard ==
          seedSearchStringFromGlobalClipboard;

  @override
  int get hashCode => Object.hash(
    seedSearchStringFromSelection,
    seedSearchStringFromNonEmptySelection,
    seedSearchStringFromGlobalClipboard,
  );
}

/// 1:1: the `'none'` seed arguments of `MatchFindAction` and
/// `StartFindReplaceAction`.
///
/// Both pass `seedSearchStringFromSelection: 'none'` while the find widget
/// already holds a search string:
/// `(controller.getState().searchString.length === 0) && option !== 'never'
///  ? 'single' : 'none'`.
FindStartSeedOptions? matchFindSeedOptions(
  MonacoSeedSearchStringFromSelection option, {
  required bool searchStringIsEmpty,
  bool seedSearchStringFromGlobalClipboard = false,
}) {
  if (!searchStringIsEmpty) return null;
  return FindStartSeedOptions.forOption(
    option,
    seedSearchStringFromGlobalClipboard: seedSearchStringFromGlobalClipboard,
  );
}

/// 1:1: `getSelectionSearchString(editor, seedSearchStringFromSelection, seedSearchStringFromNonEmptySelection)`.
///
/// With `single` only a single-line selection (or the word at a collapsed
/// caret) seeds; with `multiple` a multi-line selection seeds as well. Returns
/// null when nothing should be seeded.
String? getSelectionSearchString(
  MonacoEditorController editor, {
  FindSeedSearchString seedSearchStringFromSelection =
      FindSeedSearchString.single,
  bool seedSearchStringFromNonEmptySelection = false,
}) {
  final selection = editor.primarySelection;
  // If selection spans multiple lines, the default search string stays empty.
  if ((seedSearchStringFromSelection == FindSeedSearchString.single &&
          selection.startLineNumber == selection.endLineNumber) ||
      seedSearchStringFromSelection == FindSeedSearchString.multiple) {
    final Range selectionRange = selection.getRange();
    if (selectionRange.isEmptyRange()) {
      // 1:1: `editor.getConfiguredWordAtPosition(selection.getStartPosition())`
      // (`findController.ts:54`) — the `wordSeparators` /
      // `wordSegmenterLocales` classifier word, not the language `wordPattern`
      // behind the model-level `getWordAtPosition`.
      final WordAtPosition? wordAtPosition = editor
          .getConfiguredWordAtPosition(selection.getStartPosition());
      if (wordAtPosition != null && !seedSearchStringFromNonEmptySelection) {
        return wordAtPosition.word;
      }
    } else {
      if (editor.model.getValueLengthInRange(selectionRange) <
          searchStringMaxLength) {
        return editor.model.getValueInRange(selectionRange);
      }
    }
  }
  return null;
}

/// 1:1: the search-string part of `CommonFindController._start(opts, newState)`.
///
/// Computes the seeded search string for one find start; null means "keep the
/// current search string" (upstream only assigns `stateChanges.searchString`
/// when the computed value is truthy, and empty strings are falsy). A regex
/// find escapes the seeded text so the literal selection still matches
/// (`issue #6149: Auto-escape highlighted text for search and replace regex mode`).
///
/// [updateSearchScope] is `opts.updateSearchScope` as the widget ORs it
/// (`FindController._start`, `findController.ts:494-512`): it gates the
/// `'multiple'` branch only (`findController.ts:341`).
String? seedSearchStringForFindStart(
  MonacoEditorController editor,
  FindStartSeedOptions seed, {
  required bool isRegex,
  bool updateSearchScope = false,
}) {
  final String? selectionSearchString;
  if (seed.seedSearchStringFromSelection == FindSeedSearchString.single) {
    selectionSearchString = getSelectionSearchString(
      editor,
      seedSearchStringFromNonEmptySelection:
          seed.seedSearchStringFromNonEmptySelection,
    );
  } else if (!updateSearchScope) {
    // 1:1: `findController.ts:341`
    // `opts.seedSearchStringFromSelection === 'multiple' &&
    //  !opts.updateSearchScope`: Cmd/Ctrl+E's selection seed is skipped when
    //  the same start turns the selections into the find scope.
    // 1:1: `_start` calls `getSelectionSearchString(this._editor, 'multiple')`
    // for the multiple branch (no second argument).
    selectionSearchString = getSelectionSearchString(
      editor,
      seedSearchStringFromSelection: FindSeedSearchString.multiple,
    );
  } else {
    selectionSearchString = null;
  }
  if (selectionSearchString == null || selectionSearchString.isEmpty) {
    if (seed.seedSearchStringFromGlobalClipboard) {
      // 1:1: `findController.ts:347-359` — no selection seed, fall back to
      // `await this.getGlobalBufferTerm()` ('' when the option is off / the
      // model is too large; nothing seeded when empty).
      final String globalTerm = editor.options.find.globalFindClipboard
          ? _readGlobalBufferTerm(editor)
          : '';
      if (globalTerm.isEmpty) return null;
      return isRegex ? escapeRegExpCharacters(globalTerm) : globalTerm;
    }
    return null;
  }
  if (isRegex) {
    return escapeRegExpCharacters(selectionSearchString);
  }
  return selectionSearchString;
}

/// 1:1: `FindController.getGlobalBufferTerm()` (`findController.ts:441-448`)
/// read through the editor controller's host seam.
String _readGlobalBufferTerm(MonacoEditorController editor) {
  if (editor.value.length > 50 * 1024 * 1024) {
    return ''; // `isTooLargeForSyncing`
  }
  final String Function()? read = editor.readFindText;
  return read != null ? read() : findTextClipboard.text;
}

/// 1:1: `FindStartFocusAction` — only the UI needs it, but the enum is part of
/// the upstream start contract.
enum FindStartFocusAction { noFocusChange, focusFindInput, focusReplaceInput }

/// 1:1: `IFindStartOptions` (the subset this service can act on; visibility and
/// clipboard seeding are the widget's).
class FindStartOptions {
  const FindStartOptions({
    this.forceRevealReplace = false,
    this.seed,
    this.updateSearchScope = false,
    this.loop,
    this.shouldFocus = FindStartFocusAction.focusFindInput,
  });

  final bool forceRevealReplace;

  /// 1:1: `seedSearchStringFromSelection` — null is upstream's `'none'`
  /// (never seed; keep the current search string).
  final FindStartSeedOptions? seed;

  /// 1:1: `updateSearchScope` — turn the current selections into a find scope
  /// (`editor.actions.findWithArgs`'s `findInSelection`).
  final bool updateSearchScope;

  /// 1:1: `loop` — upstream fills it from `editor.find.loop`.
  final bool? loop;

  final FindStartFocusAction shouldFocus;
}
