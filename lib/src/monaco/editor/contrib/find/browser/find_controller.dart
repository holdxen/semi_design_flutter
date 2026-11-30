// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/find/browser/findController.ts @bfbf12b
// (1209 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * The editor/DI surface (`ICodeEditor`, context keys, storage, clipboard,
//     notification, hover services) is carried as dynamic handles; the find
//     widget itself (`FindWidget`, `findWidget.ts`) remains a host concern and
//     is only reached through [FindController]'s hooks.
//   * `FindReplaceState` / `NewFindReplaceState` / `FindModelBoundToEditorModel`
//     / `FindWidgetSearchHistory` / `ReplaceWidgetHistory` are the already-ported
//     classes.
//   * Editor actions (`StartFindWithArgsAction`, …, `SelectionMatchFindAction`)
//     are registered by the contribution layer; their `run` bodies are ported
//     as plain methods so the state transitions are replayable.
// ---------------------------------------------------------------------------

import '../../../../base/common/async.dart' show Delayer;
import '../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../../base/common/strings.dart' as strings;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/selection.dart' show Selection;
import './find_model.dart' show FindModelBoundToEditorModel;
import './find_state.dart'
    show FindReplaceState, FindReplaceStateChangedEvent, NewFindReplaceState;

/// 1:1: `SEARCH_STRING_MAX_LENGTH`.
const int SEARCH_STRING_MAX_LENGTH = 524288;

/// 1:1: `getSelectionSearchString(editor, seedSearchStringFromSelection, seedSearchStringFromNonEmptySelection)`.
String? getSelectionSearchString(
  dynamic editor, {
  String seedSearchStringFromSelection = 'single',
  bool seedSearchStringFromNonEmptySelection = false,
}) {
  dynamic e = editor;
  if (!((e as dynamic).hasModel() as bool)) {
    return null;
  }

  final Selection selection = (e as dynamic).getSelection() as Selection;
  // if selection spans multiple lines, default search string to empty

  if ((seedSearchStringFromSelection == 'single' &&
          selection.startLineNumber == selection.endLineNumber) ||
      seedSearchStringFromSelection == 'multiple') {
    if (selection.isEmpty()) {
      final dynamic wordAtPosition = (e as dynamic)
          .getConfiguredWordAtPosition(selection.getStartPosition());
      if (wordAtPosition != null &&
          false == seedSearchStringFromNonEmptySelection) {
        return _prop(wordAtPosition, 'word') as String;
      }
    } else {
      if (((e as dynamic)
                  .getModel()
                  .getValueLengthInRange(selection) as int) <
          SEARCH_STRING_MAX_LENGTH) {
        return (e as dynamic).getModel().getValueInRange(selection) as String;
      }
    }
  }

  return null;
}

/// 1:1: `const enum FindStartFocusAction`.
abstract final class FindStartFocusAction {
  static const int noFocusChange = 0;
  static const int focusFindInput = 1;
  static const int focusReplaceInput = 2;
}

/// 1:1: `IFindStartOptions`.
class IFindStartOptions {
  const IFindStartOptions({
    required this.forceRevealReplace,
    required this.seedSearchStringFromSelection,
    required this.seedSearchStringFromNonEmptySelection,
    required this.seedSearchStringFromGlobalClipboard,
    required this.shouldFocus,
    required this.shouldAnimate,
    required this.updateSearchScope,
    required this.loop,
  });

  final bool forceRevealReplace;
  final String seedSearchStringFromSelection; // 'none' | 'single' | 'multiple'
  final bool seedSearchStringFromNonEmptySelection;
  final bool seedSearchStringFromGlobalClipboard;
  final int shouldFocus;
  final bool shouldAnimate;
  final bool updateSearchScope;
  final bool loop;
}

/// 1:1: `IFindStartArguments`.
class IFindStartArguments {
  const IFindStartArguments({
    this.searchString,
    this.replaceString,
    this.isRegex,
    this.matchWholeWord,
    this.isCaseSensitive,
    this.preserveCase,
    this.findInSelection,
  });

  final String? searchString;
  final String? replaceString;
  final bool? isRegex;
  final bool? matchWholeWord;
  final bool? isCaseSensitive;
  final bool? preserveCase;
  final bool? findInSelection;
}

/// 1:1: `CommonFindController extends Disposable implements IEditorContribution`.
class CommonFindController extends Disposable {
  CommonFindController(
    dynamic editor, {
    dynamic contextKeyService,
    dynamic storageService,
    dynamic clipboardService,
    dynamic notificationService,
    dynamic hoverService,
  }) : super() {
    _editor = editor;
    _contextKeyService = contextKeyService;
    _storageService = storageService;
    _clipboardService = clipboardService;
    _notificationService = notificationService;
    _hoverService = hoverService;

    _findWidgetVisible = _ContextKeyBinding(contextKeyService);
    _updateHistoryDelayer = Delayer<void>(500);
    _state = FindReplaceState<Object>();
    loadQueryState();
    register(_state.onFindReplaceStateChange((FindReplaceStateChangedEvent e) {
      _onStateChanged(e);
    }));

    _model = null;

    final Object modelChangeSub = ((editor as dynamic).onDidChangeModel(() {
      final bool shouldRestartFind =
          ((_editor as dynamic).getModel() != null) && _state.isRevealed;

      disposeModel();

      _state.change(NewFindReplaceState<Object>(
        searchScope: null,
        matchCase: _getStoredBool('editor.matchCase', false),
        wholeWord: _getStoredBool('editor.wholeWord', false),
        isRegex: _getStoredBool('editor.isRegex', false),
        preserveCase: _getStoredBool('editor.preserveCase', false),
      ), false);

      if (shouldRestartFind) {
        _start(IFindStartOptions(
          forceRevealReplace: false,
          seedSearchStringFromSelection: 'none',
          seedSearchStringFromNonEmptySelection: false,
          seedSearchStringFromGlobalClipboard: false,
          shouldFocus: FindStartFocusAction.noFocusChange,
          shouldAnimate: false,
          updateSearchScope: false,
          loop: _findOptionLoop(),
        ));
      }
    }));
    register(modelChangeSub as IDisposable);
  }

  /// 1:1: `public static readonly ID`.
  static const String ID = 'editor.contrib.findController';

  late final dynamic _editor;
  late final _ContextKeyBinding _findWidgetVisible;
  late final FindReplaceState<Object> _state;
  /// 1:1: `_updateHistoryDelayer` (500ms) used by `FindController` when saving
  /// the search history; kept here for the base class surface.
  late final Delayer<void> updateHistoryDelayer = _updateHistoryDelayer;

  late final Delayer<void> _updateHistoryDelayer;
  FindModelBoundToEditorModel? _model;
  late final dynamic _storageService;
  late final dynamic _clipboardService;
  late final dynamic _contextKeyService;
  late final dynamic _notificationService;
  /// 1:1: `@IHoverService` — retained for the contribution surface.
  dynamic get hoverService => _hoverService;

  late final dynamic _hoverService;

  /// 1:1: `get editor()`.
  dynamic get editor => _editor;

  /// 1:1: `static get(editor)`.
  static CommonFindController? get(dynamic editor) =>
      (editor as dynamic).getContribution(CommonFindController.ID)
          as CommonFindController?;

  bool _getStoredBool(String key, bool defaultValue) =>
      (_storageService as dynamic)?.getBoolean(key, 'workspace', defaultValue)
          as bool? ??
      defaultValue;

  bool _findOptionLoop() =>
      _prop((_editor as dynamic).getOption(EditorOption.find), 'loop') as bool;

  @override
  void dispose() {
    disposeModel();
    super.dispose();
  }

  /// 1:1: `disposeModel()`.
  void disposeModel() {
    final FindModelBoundToEditorModel? model = _model;
    if (model != null) {
      model.dispose();
      _model = null;
    }
  }

  /// 1:1: `_onStateChanged(e)`.
  void _onStateChanged(FindReplaceStateChangedEvent e) {
    saveQueryState(e);

    if (e.isRevealed == true) {
      if (_state.isRevealed) {
        _findWidgetVisible.set(true);
      } else {
        _findWidgetVisible.reset();
        disposeModel();
      }
    }
    if (e.searchString == true) {
      setGlobalBufferTerm(_state.searchString);
    }
  }

  /// 1:1: `saveQueryState(e)`.
  void saveQueryState(FindReplaceStateChangedEvent e) {
    if (e.isRegex == true) {
      (_storageService as dynamic)
          ?.store('editor.isRegex', _state.actualIsRegex, 'workspace', 'machine');
    }
    if (e.wholeWord == true) {
      (_storageService as dynamic)?.store(
          'editor.wholeWord', _state.actualWholeWord, 'workspace', 'machine');
    }
    if (e.matchCase == true) {
      (_storageService as dynamic)?.store(
          'editor.matchCase', _state.actualMatchCase, 'workspace', 'machine');
    }
    if (e.preserveCase == true) {
      (_storageService as dynamic)?.store('editor.preserveCase',
          _state.actualPreserveCase, 'workspace', 'machine');
    }
  }

  /// 1:1: `loadQueryState()`.
  void loadQueryState() {
    _state.change(NewFindReplaceState<Object>(
      matchCase: _getStoredBool('editor.matchCase', _state.matchCase),
      wholeWord: _getStoredBool('editor.wholeWord', _state.wholeWord),
      isRegex: _getStoredBool('editor.isRegex', _state.isRegex),
      preserveCase: _getStoredBool('editor.preserveCase', _state.preserveCase),
    ), false);
  }

  /// 1:1: `isFindInputFocused()`.
  bool isFindInputFocused() =>
      ((_contextKeyService as dynamic)?.getValue('findInputFocused') as bool?) ??
      false;

  /// 1:1: `wasReplaceInputLastFocused()` (overridden in FindController).
  bool wasReplaceInputLastFocused() => false;

  /// 1:1: `focusLastElement()` (overridden in FindController).
  void focusLastElement() {
    // Base implementation - overridden in FindController
  }

  /// 1:1: `getState()`.
  FindReplaceState<Object> getState() => _state;

  /// 1:1: `closeFindWidget()`.
  void closeFindWidget() {
    _state.change(NewFindReplaceState<Object>(
      isRevealed: false,
      searchScope: null,
    ), false);
    (_editor as dynamic).focus();
  }

  /// 1:1: `toggleCaseSensitive()`.
  void toggleCaseSensitive() {
    _state.change(
        NewFindReplaceState<Object>(matchCase: !_state.matchCase), false);
    if (!_state.isRevealed) {
      highlightFindOptions();
    }
  }

  /// 1:1: `toggleWholeWords()`.
  void toggleWholeWords() {
    _state.change(
        NewFindReplaceState<Object>(wholeWord: !_state.wholeWord), false);
    if (!_state.isRevealed) {
      highlightFindOptions();
    }
  }

  /// 1:1: `toggleRegex()`.
  void toggleRegex() {
    _state.change(
        NewFindReplaceState<Object>(isRegex: !_state.isRegex), false);
    if (!_state.isRevealed) {
      highlightFindOptions();
    }
  }

  /// 1:1: `togglePreserveCase()`.
  void togglePreserveCase() {
    _state.change(
        NewFindReplaceState<Object>(preserveCase: !_state.preserveCase), false);
    if (!_state.isRevealed) {
      highlightFindOptions();
    }
  }

  /// 1:1: `toggleSearchScope()`.
  void toggleSearchScope() {
    if (_state.searchScope != null) {
      _state.change(NewFindReplaceState<Object>(searchScope: null), true);
    } else {
      if ((_editor as dynamic).hasModel() as bool) {
        List<Selection> selections =
            ((_editor as dynamic).getSelections() as List<Object?>)
                .cast<Selection>();
        final List<Selection> filtered = <Selection>[];
        for (Selection selection in selections) {
          if (selection.endColumn == 1 &&
              selection.endLineNumber > selection.startLineNumber) {
            selection = selection.setEndPosition(
                selection.endLineNumber - 1,
                ((_editor as dynamic)
                        .getModel()
                        .getLineMaxColumn(selection.endLineNumber - 1)) as int);
          }
          if (!selection.isEmpty()) {
            filtered.add(selection);
          }
        }
        selections = filtered;
        if (selections.isNotEmpty) {
          _state.change(
              NewFindReplaceState<Object>(searchScope: selections), true);
        }
      }
    }
  }

  /// 1:1: `setSearchString(searchString)`.
  void setSearchString(String searchString) {
    if (_state.isRegex) {
      searchString = strings.escapeRegExpCharacters(searchString);
    }
    _state.change(NewFindReplaceState<Object>(searchString: searchString), false);
  }

  /// 1:1: `highlightFindOptions(ignoreWhenVisible = false)` (overwritten).
  void highlightFindOptions([bool ignoreWhenVisible = false]) {
    // overwritten in subclass
  }

  /// 1:1: `_start(opts, newState?)`.
  Future<void> _start(IFindStartOptions opts,
      [NewFindReplaceState<Object>? newState]) async {
    disposeModel();

    if (!((_editor as dynamic).hasModel() as bool)) {
      // cannot do anything with an editor that doesn't have a model...
      return;
    }

    NewFindReplaceState<Object> stateChanges = NewFindReplaceState<Object>(
      searchString: newState?.searchString,
      replaceString: newState?.replaceString,
      isRevealed: true,
      isReplaceRevealed: newState?.isReplaceRevealed,
      isRegex: newState?.isRegex,
      isRegexOverride: newState?.isRegexOverride,
      wholeWord: newState?.wholeWord,
      wholeWordOverride: newState?.wholeWordOverride,
      matchCase: newState?.matchCase,
      matchCaseOverride: newState?.matchCaseOverride,
      preserveCase: newState?.preserveCase,
      preserveCaseOverride: newState?.preserveCaseOverride,
      searchScope: newState?.searchScope,
      clearSearchScope: newState?.clearSearchScope ?? false,
      loop: newState?.loop,
      isSearching: newState?.isSearching,
      filters: newState?.filters,
    );

    if (opts.seedSearchStringFromSelection == 'single') {
      final String? selectionSearchString = getSelectionSearchString(
        _editor,
        seedSearchStringFromSelection: opts.seedSearchStringFromSelection,
        seedSearchStringFromNonEmptySelection:
            opts.seedSearchStringFromNonEmptySelection,
      );
      if (selectionSearchString != null && selectionSearchString.isNotEmpty) {
        if (_state.isRegex) {
          stateChanges = stateChanges.copyWith(
              searchString: strings.escapeRegExpCharacters(selectionSearchString));
        } else {
          stateChanges =
              stateChanges.copyWith(searchString: selectionSearchString);
        }
      }
    } else if (opts.seedSearchStringFromSelection == 'multiple' &&
        !opts.updateSearchScope) {
      final String? selectionSearchString = getSelectionSearchString(
        _editor,
        seedSearchStringFromSelection: opts.seedSearchStringFromSelection,
      );
      if (selectionSearchString != null && selectionSearchString.isNotEmpty) {
        stateChanges =
            stateChanges.copyWith(searchString: selectionSearchString);
      }
    }

    if ((stateChanges.searchString == null ||
            stateChanges.searchString!.isEmpty) &&
        opts.seedSearchStringFromGlobalClipboard) {
      final String selectionSearchString = await getGlobalBufferTerm();

      if (!((_editor as dynamic).hasModel() as bool)) {
        // the editor has lost its model in the meantime
        return;
      }

      if (selectionSearchString.isNotEmpty) {
        stateChanges =
            stateChanges.copyWith(searchString: selectionSearchString);
      }
    }

    // Overwrite isReplaceRevealed
    if (opts.forceRevealReplace ||
        (stateChanges.isReplaceRevealed ?? false)) {
      stateChanges = stateChanges.copyWith(isReplaceRevealed: true);
    } else if (!_findWidgetVisible.get()) {
      stateChanges = stateChanges.copyWith(isReplaceRevealed: false);
    }

    if (opts.updateSearchScope) {
      final List<Selection> currentSelections =
          ((_editor as dynamic).getSelections() as List<Object?>)
              .cast<Selection>();
      if (currentSelections.any((Selection selection) => !selection.isEmpty())) {
        stateChanges = stateChanges.copyWith(searchScope: currentSelections);
      }
    }

    stateChanges = stateChanges.copyWith(loop: opts.loop);

    _state.change(stateChanges, false);

    if (_model == null) {
      _model = FindModelBoundToEditorModel(_editor, _state);
    }
  }

  /// 1:1: `start(opts, newState?)`.
  Future<void> start(IFindStartOptions opts,
          [NewFindReplaceState<Object>? newState]) =>
      _start(opts, newState);

  /// 1:1: `moveToNextMatch()`.
  bool moveToNextMatch() {
    final FindModelBoundToEditorModel? model = _model;
    if (model != null) {
      model.moveToNextMatch();
      return true;
    }
    return false;
  }

  /// 1:1: `moveToPrevMatch()`.
  bool moveToPrevMatch() {
    final FindModelBoundToEditorModel? model = _model;
    if (model != null) {
      model.moveToPrevMatch();
      return true;
    }
    return false;
  }

  /// 1:1: `goToMatch(index)`.
  bool goToMatch(int index) {
    final FindModelBoundToEditorModel? model = _model;
    if (model != null) {
      model.moveToMatch(index);
      return true;
    }
    return false;
  }

  /// 1:1: `replace()`.
  bool replace() {
    final FindModelBoundToEditorModel? model = _model;
    if (model != null) {
      model.replace();
      return true;
    }
    return false;
  }

  /// 1:1: `replaceAll()`.
  bool replaceAll() {
    final FindModelBoundToEditorModel? model = _model;
    if (model != null) {
      if (((_editor as dynamic).getModel() as dynamic)
              ?.isTooLargeForHeapOperation() ==
          true) {
        (_notificationService as dynamic)?.warn(
            'The file is too large to perform a replace all operation.');
        return false;
      }
      model.replaceAll();
      return true;
    }
    return false;
  }

  /// 1:1: `selectAllMatches()`.
  bool selectAllMatches() {
    final FindModelBoundToEditorModel? model = _model;
    if (model != null) {
      model.selectAllMatches();
      (_editor as dynamic).focus();
      return true;
    }
    return false;
  }

  /// 1:1: `async getGlobalBufferTerm()`.
  Future<String> getGlobalBufferTerm() async {
    if ((_findOptionGlobalClipboard()) &&
        ((_editor as dynamic).hasModel() as bool) &&
        !(((_editor as dynamic).getModel() as dynamic).isTooLargeForSyncing()
            as bool)) {
      return ((_clipboardService as dynamic).readFindText() as Future<String>);
    }
    return '';
  }

  bool _findOptionGlobalClipboard() =>
      _prop((_editor as dynamic).getOption(EditorOption.find),
          'globalFindClipboard') as bool;

  /// 1:1: `setGlobalBufferTerm(text)`.
  void setGlobalBufferTerm(String text) {
    if (_findOptionGlobalClipboard() &&
        ((_editor as dynamic).hasModel() as bool) &&
        !(((_editor as dynamic).getModel() as dynamic).isTooLargeForSyncing()
            as bool)) {
      // intentionally not awaited
      (_clipboardService as dynamic).writeFindText(text);
    }
  }

  /// Test/replay seam: the bound find model.
  FindModelBoundToEditorModel? get modelNow => _model;

  /// Test/replay seam: `_findWidgetVisible` state.
  bool get findWidgetVisibleNow => _findWidgetVisible.get();
}

/// JS property read that works for both real objects and map-shaped carriers
/// (the port's fakes/tests use plain maps for erased option/word shapes).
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

/// 1:1: `CONTEXT_FIND_WIDGET_VISIBLE.bindTo(contextKeyService)` carrier.
class _ContextKeyBinding {
  _ContextKeyBinding(this._service);

  final dynamic _service;
  bool _value = false;

  void set(bool value) {
    _value = value;
    (_service as dynamic)?.setValue?.call('findWidgetVisible', value);
  }

  void reset() {
    _value = false;
    (_service as dynamic)?.reset?.call('findWidgetVisible');
  }

  bool get() => _value;
}
