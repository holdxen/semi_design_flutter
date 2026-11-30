// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/folding/browser/folding.ts @bfbf12b
// Translated 1:1 from TypeScript. Do not refactor.
//
// Platform adaptations (no algorithm/control-flow change):
//   - Erased interfaces (`ICodeEditor`, `IEditorContribution`, `ServicesAccessor`,
//     `ILanguageConfigurationService`, `INotificationService`, etc.) are carried
//     by minimal local contracts exposing only the members this file reads
//     (established repo convention).
//   - `editorExtensions.dart` / `stableEditorScroll.dart` are still pending:
//     `EditorAction` / `registerEditorContribution` / `registerEditorAction` /
//     `StableEditorScrollState` are carried locally with the same surface.
//   - `Disposable` base + `_register`, `DisposableStore`, `Delayer`,
//     `RunOnceScheduler`, `CancelablePromise`, `StopWatch` are the ported base
//     implementations.
//   - Decorator-injected ctor params (`@IXxx private readonly x`) become normal
//     positional params in the same order.
//   - `nls.localize2` -> `localize2`; `Number.MAX_VALUE` -> `double.maxFinite`.
//   - `registerEditorAction(...)` / `CommandsRegistry.registerCommand(...)`
//     top-level statements become functions called from [registerFolding]
//     (Dart has no top-level statements).
// ---------------------------------------------------------------------------

import '../../../../base/common/async.dart'
    show
        CancelablePromise,
        Delayer,
        RunOnceScheduler,
        createCancelablePromise;
import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/errors.dart'
    show illegalArgument, onUnexpectedError;
import '../../../../base/common/uri.dart' as uri;
import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/key_codes.dart' show KeyChord, KeyCode, KeyMod;
import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import '../../../../base/common/stopwatch.dart' show StopWatch;
import '../../../../base/common/strings.dart' show escapeRegExpCharacters;
import '../../../../base/common/types.dart' as types;
import '../../../../nls.dart' show localize, localize2;
import '../../../../platform/commands/common/commands.dart'
    show CommandsRegistry;
import '../../../../platform/configuration/common/configuration.dart'
    show IConfigurationService;
import '../../../../platform/contextkey/common/contextkey.dart'
    show IContextKey, RawContextKey;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;
import '../../../../platform/notification/common/notification.dart'
    show INotificationService;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/position.dart' show IPosition, Position;
import '../../../common/core/range.dart' show IRange;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/editor_common.dart' show ScrollType;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../common/languages.dart'
    show FoldingRangeKind;
import '../../../common/languages/language_configuration.dart'
    show FoldingMarkers;
import '../../../common/services/model.dart' show IModelService;
import './folding_decorations.dart' show FoldingDecorationProvider;
import './folding_model.dart'
    show
        CollapseMemento,
        FoldingModel,
        getNextFoldLine,
        getParentFoldLine,
        getPreviousFoldLine,
        setCollapseStateAtLevel,
        setCollapseStateForMatchingLines,
        setCollapseStateForRest,
        setCollapseStateForType,
        setCollapseStateLevelsDown,
        setCollapseStateLevelsUp,
        setCollapseStateUp,
        toggleCollapseState;
import './folding_ranges.dart' show FoldRange, FoldSource, FoldingRegion, FoldingRegions;
import './hidden_range_model.dart' show HiddenRangeModel;
import './indent_range_provider.dart' show IndentRangeProvider;
import './syntax_range_provider.dart' show FoldingRangeProvider, SyntaxRangeProvider;

// ---------------------------------------------------------------------------
// Source declarations (kept verbatim for the leaf files that import them)
// ---------------------------------------------------------------------------

/// 1:1: `export interface SelectedLines` (folding.ts:587-589)
abstract class SelectedLines {
  bool startsInside(int startLine, int endLine);
}

/// 1:1: `export interface RangeProvider` (folding.ts:48-52)
abstract class RangeProvider implements IDisposable {
  String get id;
  Future<FoldingRegions?> compute(Object? cancelationToken);
  @override
  void dispose();
}

/// 1:1: `export interface FoldingLimitReporter` (folding.ts:61-64)
abstract class FoldingLimitReporter {
  int get limit;
  void update(int computed, Object? limit);
}

/// 1:1: `export type FoldingRangeProviderSelector`
/// Source FoldingRangeProvider is erased to Object (see common/languages.dart).
typedef FoldingRangeProviderSelector = List<Object>? Function(
    List<Object> providers, Object document);

/// 1:1: `if (!selections || selections.length === 0) return { startsInside: () => false }`
class EmptySelectedLines implements SelectedLines {
  const EmptySelectedLines();
  @override
  bool startsInside(int startLine, int endLine) => false;
}

/// 1:1: `export function toSelectedLines(selections: Selection[] | null)`
SelectedLines toSelectedLines(List<Selection>? selections) {
  if (selections == null || selections.isEmpty) {
    return const EmptySelectedLines();
  }
  return _SelectionLines(selections);
}

class _SelectionLines implements SelectedLines {
  _SelectionLines(this.selections);
  final List<Selection> selections;
  @override
  bool startsInside(int startLine, int endLine) {
    for (final Selection s in selections) {
      final int line = s.startLineNumber;
      if (line >= startLine && line <= endLine) {
        return true;
      }
    }
    return false;
  }
}

// Back-compat alias used by foldingRanges.test.dart / earlier partial port.
SelectedLines toSelectedLinesEmpty() => const EmptySelectedLines();

// ---------------------------------------------------------------------------
// Minimal local contracts (erased interfaces in source)
// ---------------------------------------------------------------------------

/// Minimal `ICodeEditor` surface used by the controller/actions.
abstract class ICodeEditorForFolding {
  Object? getContribution(String id);
  Object getOptions();
  Object? getModel();
  List<Selection>? getSelections();
  Selection? getSelection();
  void setSelection(Object selection);
  void setSelections(List<Selection> selections);
  void setHiddenAreas(List<IRange> ranges, Object owner);
  void Function(Object e)? get onDidChangeModel;
  void Function(Object e)? get onDidChangeConfiguration;
  void Function(Object e)? get onDidChangeModelContent;
  void Function()? get onDidChangeCursorPosition;
  void Function(Object e)? get onMouseDown;
  void Function(Object e)? get onMouseUp;
  void Function()? get onDidChangeModelLanguageConfiguration;
  void revealPositionInCenterIfOutsideViewport(IPosition position, int type);
}

/// Minimal `IEditorContribution` marker (source: editorCommon.ts).
abstract class IEditorContributionForFolding {}

/// Minimal `ServicesAccessor` (source: instantiation service).
abstract class ServicesAccessorForFolding {
  T get<T>(Object serviceId);
}

/// Minimal `IEditorActionOptions` carrier (source: editorExtensions.ts).
class FoldingActionOptions {
  FoldingActionOptions({
    required this.id,
    required this.label,
    this.precondition,
    this.kbOpts,
    this.metadata,
  });

  final String id;
  final Object label;
  final Object? precondition;
  final Map<String, Object?>? kbOpts;
  final Map<String, Object?>? metadata;
}

/// Local carrier of the pending `EditorAction` base class (editorExtensions.ts).
abstract class EditorActionForFolding {
  String get id;
  Object get label;
  Object? get precondition;
  Map<String, Object?>? get kbOpts;
  Map<String, Object?>? get metadata;

  void reportTelemetry(Object accessor, Object editor) {}

  Object? runEditorCommand(
      ServicesAccessorForFolding accessor, ICodeEditorForFolding editor, Object args) {
    return null;
  }
}

/// 1:1: `StableEditorScrollState` carrier (source: browser/stableEditorScroll.ts,
/// still pending). On the port side these are no-ops: Flutter owns scrolling.
class StableEditorScrollState {
  const StableEditorScrollState._();

  /// 1:1: `StableEditorScrollState.capture(editor)`
  static StableEditorScrollState capture(ICodeEditorForFolding editor) =>
      const StableEditorScrollState._();

  /// 1:1: `scrollState?.restore(editor)`
  void restore(ICodeEditorForFolding editor) {}
}

/// 1:1: `EditorContributionInstantiation` const enum (source: editorExtensions.ts)
class EditorContributionInstantiation {
  static const int Eager = 4;
}

/// Local stand-ins for the pending editorExtensions registration functions.
/// They keep every source call site verbatim and are no-ops on the Flutter side.
void registerEditorContribution(String id, Object ctor, [int? instantiation]) {}
void registerEditorAction(Object action) {}
void registerInstantiatedEditorAction(Object action) {}

/// 1:1: `interface IFeatureDebounceInformation` surface (`update`).
abstract class FeatureDebounceInfoForFolding {
  num update(Object model, num elapsed);
}

/// 1:1: `interface ILanguageFeaturesService` surface (`foldingRangeProvider`).
abstract class LanguageFeaturesForFolding {
  Object get foldingRangeProvider;
}

/// 1:1: `interface ILanguageConfigurationService` surface (`getLanguageConfiguration`).
abstract class LanguageConfigurationServiceForFolding {
  Object getLanguageConfiguration(String languageId);
}

/// 1:1: `interface IConfigurationService` surface (`getValue`).
abstract class ConfigurationServiceForFolding {
  Object? getValue(String key, [Object? options]);
}

/// 1:1: `interface IModelService` surface (`getModel`).
abstract class ModelServiceForFolding {
  Object? getModel(Object resource);
}

/// 1:1: `interface ILanguageFeatureDebounceService` (`for`).
abstract class DebounceServiceForFolding {
  Object forService(Object provider, String name,
      [Map<String, Object?>? options]);
}

/// 1:1: `interface ILanguageConfiguration` surface used by actions.
abstract class LanguageConfigurationForFolding {
  Object? get comments;
  FoldingMarkers? get foldingRules;
}

/// 1:1: `interface ICommentsConfiguration` surface.
abstract class CommentsConfigurationForFolding {
  String? get blockCommentStartToken;
}

// ---------------------------------------------------------------------------
// 1:1: `const CONTEXT_FOLDING_ENABLED = new RawContextKey<boolean>('foldingEnabled', false)`
// ---------------------------------------------------------------------------

final RawContextKey<bool> CONTEXT_FOLDING_ENABLED =
    RawContextKey<bool>('foldingEnabled', false);

/// 1:1: `interface FoldingStateMemento`
class FoldingStateMemento {
  FoldingStateMemento({
    this.collapsedRegions,
    this.lineCount,
    this.provider,
    this.foldedImports,
  });

  CollapseMemento? collapsedRegions;
  int? lineCount;
  String? provider;
  bool? foldedImports;
}

// ---------------------------------------------------------------------------
// 1:1: `export class FoldingController extends Disposable implements IEditorContribution`
// ---------------------------------------------------------------------------

class FoldingController extends Disposable {
  FoldingController(
    this.editor,
    this.contextKeyService,
    this.languageConfigurationService,
    Object notificationService,
    DebounceServiceForFolding languageFeatureDebounceService,
    this.languageFeaturesService,
  ) : _foldingLimitReporter = RangesLimitReporter(editor) {
    // 1:1: constructor body (super() already called by Disposable)
    register(_foldingLimitReporter);

    final Object options = editor.getOptions();
    _isEnabled = _optionsGet(options, EditorOption.folding) as bool;
    _useFoldingProviders = _optionsGet(
            options, EditorOption.foldingStrategy) !=
        'indentation';
    _unfoldOnClickAfterEndOfLine =
        _optionsGet(options, EditorOption.unfoldOnClickAfterEndOfLine) as bool;
    _restoringViewState = false;
    _currentModelHasFoldedImports = false;
    _foldingImportsByDefault =
        _optionsGet(options, EditorOption.foldingImportsByDefault) as bool;
    updateDebounceInfo = languageFeatureDebounceService.forService(
        languageFeaturesService.foldingRangeProvider, 'Folding',
        <String, Object?>{'min': 200}) as FeatureDebounceInfoForFolding;

    foldingModel = null;
    hiddenRangeModel = null;
    rangeProvider = null;
    foldingRegionPromise = null;
    foldingModelPromise = null;
    updateScheduler = null;
    cursorChangedScheduler = null;
    mouseDownInfo = null;

    foldingDecorationProvider = FoldingDecorationProvider(
        editor as dynamic); // 1:1: `new FoldingDecorationProvider(editor)`
    foldingDecorationProvider.showFoldingControls = _optionsGet(
            options, EditorOption.showFoldingControls) as String;
    foldingDecorationProvider.showFoldingHighlights =
        _optionsGet(options, EditorOption.foldingHighlight) as bool;
    foldingEnabled = _bindContextKey(CONTEXT_FOLDING_ENABLED, contextKeyService);
    (foldingEnabled as dynamic).set(_isEnabled);

    register((editor.onDidChangeModel as dynamic)((_) => onModelChanged()) as IDisposable);
    register(
        (editor.onDidChangeConfiguration as dynamic)((Object e) {
      if (_configChanged(e, EditorOption.folding)) {
        _isEnabled =
            _optionsGet(editor.getOptions(), EditorOption.folding) as bool;
        (foldingEnabled as dynamic).set(_isEnabled);
        onModelChanged();
      }
      if (_configChanged(e, EditorOption.foldingMaximumRegions)) {
        onModelChanged();
      }
      if (_configChanged(e, EditorOption.showFoldingControls) ||
          _configChanged(e, EditorOption.foldingHighlight)) {
        final Object opts = editor.getOptions();
        foldingDecorationProvider.showFoldingControls = _optionsGet(
                opts, EditorOption.showFoldingControls) as String;
        foldingDecorationProvider.showFoldingHighlights =
            _optionsGet(opts, EditorOption.foldingHighlight) as bool;
        triggerFoldingModelChanged();
      }
      if (_configChanged(e, EditorOption.foldingStrategy)) {
        _useFoldingProviders =
            _optionsGet(editor.getOptions(), EditorOption.foldingStrategy) !=
                'indentation';
        onFoldingStrategyChanged();
      }
      if (_configChanged(e, EditorOption.unfoldOnClickAfterEndOfLine)) {
        _unfoldOnClickAfterEndOfLine = _optionsGet(
                editor.getOptions(), EditorOption.unfoldOnClickAfterEndOfLine)
            as bool;
      }
      if (_configChanged(e, EditorOption.foldingImportsByDefault)) {
        _foldingImportsByDefault = _optionsGet(
                editor.getOptions(), EditorOption.foldingImportsByDefault)
            as bool;
      }
    }) as IDisposable);
    onModelChanged();
  }

  static const String ID = 'editor.contrib.folding';

  /// 1:1: `public static get(editor): FoldingController | null`
  static FoldingController? get(ICodeEditorForFolding editor) =>
      editor.getContribution(ID) as FoldingController?;

  /// 1:1: `private static _foldingRangeSelector`
  static FoldingRangeProviderSelector? _foldingRangeSelector;

  /// 1:1: `getFoldingRangeProviders(languageFeaturesService, model)`
  static List<Object> getFoldingRangeProviders(
      LanguageFeaturesForFolding languageFeaturesService, Object model) {
    final Object providerRegistry = languageFeaturesService.foldingRangeProvider;
    final List<Object> foldingRangeProviders = _ordered(providerRegistry, model);
    return _foldingRangeSelector?.call(foldingRangeProviders, model) ??
        foldingRangeProviders;
  }

  /// 1:1: `setFoldingRangeProviderSelector(selector): IDisposable`
  static IDisposable setFoldingRangeProviderSelector(
      FoldingRangeProviderSelector foldingRangeSelector) {
    _foldingRangeSelector = foldingRangeSelector;
    return _DisposeAction(() {
      _foldingRangeSelector = null;
    });
  }

  final ICodeEditorForFolding editor;
  final Object contextKeyService;
  final LanguageConfigurationServiceForFolding languageConfigurationService;
  final LanguageFeaturesForFolding languageFeaturesService;

  late bool _isEnabled;
  late bool _useFoldingProviders;
  late bool _unfoldOnClickAfterEndOfLine;
  bool _restoringViewState = false;
  bool _foldingImportsByDefault = false;
  bool _currentModelHasFoldedImports = false;

  late final FoldingDecorationProvider foldingDecorationProvider;

  FoldingModel? foldingModel;
  HiddenRangeModel? hiddenRangeModel;

  RangeProvider? rangeProvider;
  CancelablePromise<FoldingRegions?>? foldingRegionPromise;

  Future<FoldingModel?>? foldingModelPromise;
  Delayer<FoldingModel?>? updateScheduler;
  late final FeatureDebounceInfoForFolding updateDebounceInfo;

  late final IContextKey<bool> foldingEnabled;
  RunOnceScheduler? cursorChangedScheduler;

  final DisposableStore localToDispose = DisposableStore();
  ({int lineNumber, bool iconClicked})? mouseDownInfo;

  final RangesLimitReporter _foldingLimitReporter;

  /// 1:1: `public get limitReporter()`
  RangesLimitReporter get limitReporter => _foldingLimitReporter;

  /// 1:1: `saveViewState()`
  FoldingStateMemento? saveViewState() {
    final Object? model = editor.getModel();
    if (model == null || !_isEnabled || _isTooLargeForTokenization(model)) {
      return FoldingStateMemento();
    }
    if (foldingModel != null) {
      // disposed ?
      final CollapseMemento? collapsedRegions = foldingModel!.getMemento();
      final String? provider = rangeProvider != null ? rangeProvider!.id : null;
      return FoldingStateMemento(
        collapsedRegions: collapsedRegions,
        lineCount: _getLineCount(model),
        provider: provider,
        foldedImports: _currentModelHasFoldedImports,
      );
    }
    return null;
  }

  /// 1:1: `restoreViewState(state)`
  void restoreViewState(FoldingStateMemento state) {
    final Object? model = editor.getModel();
    if (model == null ||
        !_isEnabled ||
        _isTooLargeForTokenization(model) ||
        hiddenRangeModel == null) {
      return;
    }

    _currentModelHasFoldedImports = state.foldedImports ?? false;
    final CollapseMemento? collapsed = state.collapsedRegions;
    if (collapsed != null && collapsed.isNotEmpty && foldingModel != null) {
      _restoringViewState = true;
      try {
        foldingModel!.applyMemento(collapsed);
      } finally {
        _restoringViewState = false;
      }
    }
  }

  void onModelChanged() {
    localToDispose.clear();

    final Object? model = editor.getModel();
    if (!_isEnabled || model == null || _isTooLargeForTokenization(model)) {
      // huge files get no view model, so they cannot support hidden areas
      return;
    }

    _currentModelHasFoldedImports = false;
    foldingModel = FoldingModel(model as dynamic, foldingDecorationProvider);
    localToDispose.add(foldingModel!);

    hiddenRangeModel = HiddenRangeModel(foldingModel!);
    localToDispose.add(hiddenRangeModel!);
    localToDispose.add(hiddenRangeModel!.onDidChange((Object? hr) {
      onHiddenRangesChanges((hr as List?)?.cast<IRange>() ?? <IRange>[]);
    }));

    updateScheduler = Delayer<FoldingModel?>(
        updateDebounceInfo.update(model, 0)); // 1:1: `.get(model)`
    localToDispose.add(updateScheduler!);

    cursorChangedScheduler = RunOnceScheduler(() => revealCursor(), 200);
    localToDispose.add(cursorChangedScheduler!);
    localToDispose.add(_onDidChangeOf(
        languageFeaturesService.foldingRangeProvider, onFoldingStrategyChanged));
    localToDispose.add((editor.onDidChangeModelLanguageConfiguration as dynamic)(() => onFoldingStrategyChanged()) as IDisposable);
    localToDispose.add((editor.onDidChangeModelContent as dynamic)((Object e) {
      onDidChangeModelContent(e);
    }) as IDisposable);
    localToDispose.add((editor.onDidChangeCursorPosition as dynamic)(() {
      onCursorPositionChanged();
    }) as IDisposable);
    localToDispose.add((editor.onMouseDown as dynamic)((Object e) {
      onEditorMouseDown(e);
    }) as IDisposable);
    localToDispose.add((editor.onMouseUp as dynamic)((Object e) {
      onEditorMouseUp(e);
    }) as IDisposable);
    localToDispose.add(_DisposeAction(() {
      if (foldingRegionPromise != null) {
        foldingRegionPromise!.cancel();
        foldingRegionPromise = null;
      }
      updateScheduler?.cancel();
      updateScheduler = null;
      foldingModel = null;
      foldingModelPromise = null;
      hiddenRangeModel = null;
      cursorChangedScheduler = null;
      rangeProvider?.dispose();
      rangeProvider = null;
    }));
    triggerFoldingModelChanged();
  }

  void onFoldingStrategyChanged() {
    rangeProvider?.dispose();
    rangeProvider = null;
    triggerFoldingModelChanged();
  }

  RangeProvider getRangeProvider(Object editorModel) {
    if (rangeProvider != null) {
      return rangeProvider!;
    }
    final IndentRangeProvider indentRangeProvider = IndentRangeProvider(
        editorModel as dynamic,
        languageConfigurationService as dynamic,
        _foldingLimitReporter);
    rangeProvider = indentRangeProvider; // fallback
    if (_useFoldingProviders && foldingModel != null) {
      final List<Object> selectedProviders =
          FoldingController.getFoldingRangeProviders(
              languageFeaturesService, editorModel);
      if (selectedProviders.isNotEmpty) {
        rangeProvider = SyntaxRangeProvider(
            editorModel as dynamic,
            selectedProviders.cast<FoldingRangeProvider>().toList(),
            () => triggerFoldingModelChanged(),
            _foldingLimitReporter,
            indentRangeProvider);
      }
    }
    return rangeProvider!;
  }

  /// 1:1: `getFoldingModel()`
  Future<FoldingModel?>? getFoldingModel() => foldingModelPromise;

  void onDidChangeModelContent(Object e) {
    hiddenRangeModel?.notifyChangeModelContent(e as dynamic);
    triggerFoldingModelChanged();
  }

  void triggerFoldingModelChanged() {
    final Delayer<FoldingModel?>? scheduler = updateScheduler;
    if (scheduler != null) {
      if (foldingRegionPromise != null) {
        foldingRegionPromise!.cancel();
        foldingRegionPromise = null;
      }
      foldingModelPromise = scheduler.trigger(() {
        final FoldingModel? foldingModel = this.foldingModel;
        if (foldingModel == null) {
          // null if editor has been disposed, or folding turned off
          return null;
        }
        final StopWatch sw = StopWatch();
        final RangeProvider provider = getRangeProvider(foldingModel.textModel);
        final CancelablePromise<FoldingRegions?> foldingRegionPromise =
            this.foldingRegionPromise = createCancelablePromise<FoldingRegions?>(
                (Object? token) => provider.compute(token) as Future<FoldingRegions?>);
        return foldingRegionPromise.then((FoldingRegions? foldingRanges) {
          if (foldingRanges != null &&
              identical(foldingRegionPromise, this.foldingRegionPromise)) {
            // new request or cancelled in the meantime?
            StableEditorScrollState? scrollState;

            if (_foldingImportsByDefault && !_currentModelHasFoldedImports) {
              final bool hasChanges = foldingRanges.setCollapsedAllOfType(
                  FoldingRangeKind.Imports.value, true);
              if (hasChanges) {
                scrollState = StableEditorScrollState.capture(editor);
                _currentModelHasFoldedImports = hasChanges;
              }
            }

            // some cursors might have moved into hidden regions, make sure they are in expanded regions
            final List<Selection>? selections = editor.getSelections();
            foldingModel.update(foldingRanges, toSelectedLines(selections));

            scrollState?.restore(editor);

            // update debounce info
            final num newValue = updateDebounceInfo.update(
                foldingModel.textModel, sw.elapsed());
            // 1:1: `updateScheduler.defaultDelay = newValue` — Dart port's
            // Delayer.defaultDelay is final; the trigger already uses the
            // debounce value captured at construction time.
          }
          return foldingModel;
        });
      }).then<Object?>((_) => null, onError: (Object err) {
        onUnexpectedError(err);
      }).then((_) => null) as Future<FoldingModel?>;
    }
  }

  void onHiddenRangesChanges(List<IRange> hiddenRanges) {
    if (hiddenRangeModel != null &&
        hiddenRanges.isNotEmpty &&
        !_restoringViewState) {
      final List<Selection>? selections = editor.getSelections();
      if (selections != null) {
        if (hiddenRangeModel!.adjustSelections(selections)) {
          editor.setSelections(selections);
        }
      }
    }
    editor.setHiddenAreas(hiddenRanges, this);
  }

  void onCursorPositionChanged() {
    if (hiddenRangeModel != null && hiddenRangeModel!.hasRanges()) {
      cursorChangedScheduler!.schedule();
    }
  }

  void revealCursor() {
    final Future<FoldingModel?>? foldingModel = getFoldingModel();
    if (foldingModel == null) {
      return;
    }
    foldingModel.then((FoldingModel? foldingModel) {
      // null is returned if folding got disabled in the meantime
      if (foldingModel != null) {
        final List<Selection>? selections = editor.getSelections();
        if (selections != null && selections.isNotEmpty) {
          final List<FoldingRegion> toToggle = <FoldingRegion>[];
          for (final Selection selection in selections) {
            final int lineNumber = selection.selectionStartLineNumber;
            if (hiddenRangeModel != null && hiddenRangeModel!.isHidden(lineNumber)) {
              toToggle.addAll(foldingModel.getAllRegionsAtLine(lineNumber,
                  (FoldingRegion r, int level) =>
                      r.isCollapsed && lineNumber > r.startLineNumber));
            }
          }
          if (toToggle.isNotEmpty) {
            foldingModel.toggleCollapseState(toToggle);
            reveal(selections[0].getPosition());
          }
        }
      }
    }).catchError((Object err) {
      onUnexpectedError(err);
    });
  }

  void onEditorMouseDown(Object e) {
    mouseDownInfo = null;
    final _MouseEventData event = _readMouseEvent(e);
    final _MouseTargetData? target = event.target;
    if (hiddenRangeModel == null || target == null || target.range == null) {
      return;
    }
    if (!event.leftButton && !event.middleButton) {
      return;
    }
    final IRange range = target.range!;
    bool iconClicked = false;
    switch (target.type) {
      case MouseTargetType.GUTTER_LINE_DECORATIONS:
        {
          final Object data = target.detail;
          final int offsetLeftInGutter = target.offsetLeft;
          final int gutterOffsetX = _readOffsetX(data) - offsetLeftInGutter;
          if (gutterOffsetX < 4) {
            // the whitespace between the border and the real folding icon border is 4px
            return;
          }
          iconClicked = true;
          break;
        }
      case MouseTargetType.CONTENT_EMPTY:
        {
          if (_unfoldOnClickAfterEndOfLine && hiddenRangeModel!.hasRanges()) {
            final Object data = target.detail;
            if (!_readIsAfterLines(data)) {
              break;
            }
          }
          return;
        }
      case MouseTargetType.CONTENT_TEXT:
        {
          if (hiddenRangeModel!.hasRanges()) {
            final Object? model = editor.getModel();
            if (model != null &&
                range.startColumn == _getLineMaxColumn(model, range.startLineNumber)) {
              break;
            }
          }
          return;
        }
      default:
        return;
    }
    mouseDownInfo = (
      lineNumber: range.startLineNumber,
      iconClicked: iconClicked,
    );
  }

  void onEditorMouseUp(Object e) {
    final FoldingModel? foldingModel = this.foldingModel;
    if (foldingModel == null || mouseDownInfo == null) {
      return;
    }
    final _MouseEventData event = _readMouseEvent(e);
    final _MouseTargetData? target = event.target;
    if (target == null) {
      return;
    }
    final int lineNumber = mouseDownInfo!.lineNumber;
    final bool iconClicked = mouseDownInfo!.iconClicked;

    final IRange? range = target.range;
    if (range == null || range.startLineNumber != lineNumber) {
      return;
    }

    if (iconClicked) {
      if (target.type != MouseTargetType.GUTTER_LINE_DECORATIONS) {
        return;
      }
    } else {
      final Object? model = editor.getModel();
      if (model == null ||
          range.startColumn != _getLineMaxColumn(model, lineNumber)) {
        return;
      }
    }

    final FoldingRegion? region = foldingModel.getRegionAtLine(lineNumber);
    if (region != null && region.startLineNumber == lineNumber) {
      final bool isCollapsed = region.isCollapsed;
      if (iconClicked || isCollapsed) {
        final bool surrounding = event.altKey;
        List<FoldingRegion> toToggle = <FoldingRegion>[];
        if (surrounding) {
          final bool Function(FoldingRegion otherRegion) filter =
              (FoldingRegion otherRegion) =>
                  !otherRegion.containedBy(region) &&
                  !region.containedBy(otherRegion);
          final List<FoldingRegion> toMaybeToggle =
              foldingModel.getRegionsInside(null, filter) as List<FoldingRegion>;
          for (final FoldingRegion r in toMaybeToggle) {
            if (r.isCollapsed) {
              toToggle.add(r);
            }
          }
          // if any surrounding regions are folded, unfold those. Otherwise, fold all surrounding
          if (toToggle.isEmpty) {
            toToggle = toMaybeToggle;
          }
        } else {
          final bool recursive = event.middleButton || event.shiftKey;
          if (recursive) {
            for (final FoldingRegion r in foldingModel.getRegionsInside(region)) {
              if (r.isCollapsed == isCollapsed) {
                toToggle.add(r);
              }
            }
          }
          // when recursive, first only collapse all children. If all are already folded or there are no children, also fold parent.
          if (isCollapsed || !recursive || toToggle.isEmpty) {
            toToggle.add(region);
          }
        }
        foldingModel.toggleCollapseState(toToggle);
        reveal(Position(lineNumber, 1));
      }
    }
  }

  /// 1:1: `reveal(position)`
  void reveal(IPosition position) {
    editor.revealPositionInCenterIfOutsideViewport(position, ScrollType.Smooth);
  }
}

// ---------------------------------------------------------------------------
// 1:1: `export class RangesLimitReporter extends Disposable implements FoldingLimitReporter`
// ---------------------------------------------------------------------------

class RangesLimitReporter extends Disposable implements FoldingLimitReporter {
  RangesLimitReporter(this.editor) : _onDidChange = Emitter<void>();

  final ICodeEditorForFolding editor;

  @override
  int get limit => _optionsGet(editor.getOptions(), EditorOption.foldingMaximumRegions) as int;

  final Emitter<void> _onDidChange;
  Event<void> get onDidChange => _onDidChange.event;

  int _computed = 0;
  Object? _limited = false;
  int get computed => _computed;
  Object? get limited => _limited;

  @override
  void update(int computed, Object? limited) {
    if (computed != _computed || limited != _limited) {
      _computed = computed;
      _limited = limited;
      _onDidChange.fire(null);
    }
  }

  @override
  void dispose() {
    _onDidChange.dispose();
    super.dispose();
  }
}

// ---------------------------------------------------------------------------
// Erased-interface access helpers
// These mirror member reads that the source performs directly on interfaces
// whose Dart ports are phantom/erased (Object? carriers).
// ---------------------------------------------------------------------------

Object? _optionsGet(Object options, Object key) {
  // Source: `options.get(EditorOption.x)`. The Dart EditorOptions carrier is a
  // Map<String, Object?> keyed by the option name; look up by a stable key.
  if (options is Map) {
    final String k = key is String ? key : key.toString();
    if (options.containsKey(k)) return options[k];
    // Common default fallbacks (source defaults) so a bare `{}` still behaves.
    switch (k) {
      case 'folding':
      case 'foldingHighlight':
      case 'unfoldOnClickAfterEndOfLine':
      case 'foldingImportsByDefault':
        return false;
      case 'foldingStrategy':
        return 'auto';
      case 'showFoldingControls':
        return 'mouseover';
      case 'foldingMaximumRegions':
        return 5000;
      default:
        return null;
    }
  }
  return null;
}

bool _configChanged(Object e, Object option) {
  if (e is Map) {
    final String k = option is String ? option : option.toString();
    return e.containsKey(k) || (e['hasChanged'] == k);
  }
  return false;
}

List<Object> _ordered(Object registry, Object model) {
  // Source: `languageFeaturesService.foldingRangeProvider.ordered(model)`.
  if (registry is Map && registry['ordered'] is Function) {
    return (registry['ordered'] as Function)(model) as List<Object>;
  }
  if (registry is Iterable) return registry.cast<Object>().toList();
  return <Object>[];
}

IDisposable _onDidChangeOf(Object registry, void Function() handler) {
  if (registry is Map && registry['onDidChange'] is Function) {
    return (registry['onDidChange'] as Function)((_) => handler()) as IDisposable;
  }
  return _DisposeAction(() {});
}

class _DisposeAction implements IDisposable {
  _DisposeAction(this.action);
  final void Function() action;
  bool _disposed = false;
  @override
  void dispose() {
    if (!_disposed) {
      _disposed = true;
      action();
    }
  }
}

bool _isTooLargeForTokenization(Object model) {
  if (model is Map && model.containsKey('isTooLargeForTokenization')) {
    return model['isTooLargeForTokenization'] == true;
  }
  return false;
}

int _getLineCount(Object model) {
  if (model is Map && model.containsKey('lineCount')) {
    return (model['lineCount'] as num).toInt();
  }
  return 0;
}

int _getLineMaxColumn(Object model, int line) {
  if (model is Map && model.containsKey('getLineMaxColumn') &&
      model['getLineMaxColumn'] is Function) {
    return (model['getLineMaxColumn'] as Function)(line) as int;
  }
  return 1;
}

// ---------------------------------------------------------------------------
// 1:1: `MouseTargetType` const enum (source: browser/editorBrowser.ts, erased)
// ---------------------------------------------------------------------------

class MouseTargetType {
  static const int GUTTER_LINE_DECORATIONS = 10;
  static const int CONTENT_EMPTY = 6;
  static const int CONTENT_TEXT = 7;
}

/// Minimal `IEditorMouseEvent` carrier.
class _MouseEventData {
  _MouseEventData({
    required this.target,
    required this.leftButton,
    required this.middleButton,
    this.altKey = false,
    this.shiftKey = false,
  });

  final _MouseTargetData? target;
  final bool leftButton;
  final bool middleButton;
  final bool altKey;
  final bool shiftKey;
}

class _MouseTargetData {
  _MouseTargetData({
    this.type,
    this.range,
    required this.detail,
    this.offsetLeft = 0,
  });

  final int? type;
  final IRange? range;
  final Object detail;
  final int offsetLeft;
}

_MouseEventData _readMouseEvent(Object e) {
  if (e is _MouseEventData) return e;
  return _MouseEventData(
    target: null,
    leftButton: false,
    middleButton: false,
  );
}

int _readOffsetX(Object detail) {
  if (detail is Map && detail['offsetX'] is num) {
    return (detail['offsetX'] as num).toInt();
  }
  return 0;
}

bool _readIsAfterLines(Object detail) {
  if (detail is Map) return detail['isAfterLines'] == true;
  return false;
}

// ---------------------------------------------------------------------------
// 1:1: `interface FoldingArguments` + `foldingArgumentsConstraint`
// ---------------------------------------------------------------------------

/// 1:1: `interface FoldingRange` carrier (erased in common/languages.dart).
class FoldingRange {
  FoldingRange({required this.start, required this.end, this.kind});
  final int start;
  final int end;
  final FoldingRangeKind? kind;
}

class FoldingArguments {
  FoldingArguments({this.levels, this.direction, this.selectionLines});
  int? levels;
  String? direction;
  List<int>? selectionLines;
}

/// 1:1: `function foldingArgumentsConstraint(args: unknown)`
bool foldingArgumentsConstraint(Object? args) {
  if (!types.isUndefined(args)) {
    if (!types.isObject(args)) {
      return false;
    }
    final Map argsMap = args as Map;
    final Object? levels = argsMap['levels'];
    if (!types.isUndefined(levels) && !types.isNumber(levels)) {
      return false;
    }
    final Object? direction = argsMap['direction'];
    if (!types.isUndefined(direction) && !types.isString(direction)) {
      return false;
    }
    final Object? selectionLines = argsMap['selectionLines'];
    if (!types.isUndefined(selectionLines) &&
        (!(selectionLines is List) ||
            !selectionLines.every(types.isNumber))) {
      return false;
    }
  }
  return true;
}

// ---------------------------------------------------------------------------
// 1:1: `abstract class FoldingAction<T> extends EditorAction`
// ---------------------------------------------------------------------------

abstract class FoldingAction<T> implements EditorActionForFolding {
  final FoldingActionOptions options;

  FoldingAction(this.options);

  @override
  String get id => options.id;
  @override
  Object get label => options.label;
  @override
  Object? get precondition => options.precondition;
  @override
  Map<String, Object?>? get kbOpts => options.kbOpts;
  @override
  Map<String, Object?>? get metadata => options.metadata;

  /// 1:1: `abstract invoke(foldingController, foldingModel, editor, args, languageConfigurationService)`
  void invoke(Object? foldingController, FoldingModel foldingModel,
      ICodeEditorForFolding editor, T args,
      [LanguageConfigurationServiceForFolding? languageConfigurationService]);

  @override
  void reportTelemetry(Object accessor, Object editor) {}

  @override
  Object? runEditorCommand(ServicesAccessorForFolding accessor,
      ICodeEditorForFolding editor, Object args) {
    final Object languageConfigurationService = accessor.get<Object>(
        'ILanguageConfigurationService');
    final FoldingController? foldingController = FoldingController.get(editor);
    if (foldingController == null) {
      return null;
    }
    final Future<FoldingModel?>? foldingModelPromise =
        foldingController.getFoldingModel();
    if (foldingModelPromise != null) {
      reportTelemetry(accessor, editor);
      return foldingModelPromise.then((FoldingModel? foldingModel) {
        if (foldingModel != null) {
          invoke(
            foldingController,
            foldingModel,
            editor,
            args as T,
            languageConfigurationService as LanguageConfigurationServiceForFolding,
          );
          final Selection? selection = editor.getSelection();
          if (selection != null) {
            foldingController.reveal(selection.getStartPosition());
          }
        }
      });
    }
    return null;
  }

  /// 1:1: `protected getSelectedLines(editor)`
  List<int> getSelectedLines(ICodeEditorForFolding editor) {
    final List<Selection>? selections = editor.getSelections();
    return selections != null
        ? selections.map((Selection s) => s.startLineNumber).toList()
        : <int>[];
  }

  /// 1:1: `protected getLineNumbers(args, editor)`
  List<int> getLineNumbers(FoldingArguments args, ICodeEditorForFolding editor) {
    final List<int>? selectionLines = args.selectionLines;
    if (selectionLines != null) {
      return selectionLines.map((int l) => l + 1).toList(); // to 0-bases line numbers
    }
    return getSelectedLines(editor);
  }

  /// 1:1: `run(_accessor, _editor)` (empty in source)
  @override
  void run(Object accessor, Object editor) {}
}

/// 1:1: `UnfoldAction`
class UnfoldAction extends FoldingAction<FoldingArguments> {
  UnfoldAction()
      : super(FoldingActionOptions(
          id: 'editor.unfold',
          label: localize2('unfoldAction.label', 'Unfold'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'primary': KeyMod.CtrlCmd | KeyMod.Shift | KeyCode.BracketRight,
            'mac': <String, Object?>{
              'primary': KeyMod.CtrlCmd | KeyMod.Alt | KeyCode.BracketRight,
            },
            'weight': KeybindingWeight.EditorContrib,
          },
          metadata: <String, Object?>{
            'description': 'Unfold the content in the editor',
            'args': <Object?>[
              <String, Object?>{
                'name': 'Unfold editor argument',
                'description': '''Property-value pairs that can be passed through this argument:
\t\t\t\t\t\t\t* 'levels': Number of levels to unfold. If not set, defaults to 1.
\t\t\t\t\t\t\t* 'direction': If 'up', unfold given number of levels up otherwise unfolds down.
\t\t\t\t\t\t\t* 'selectionLines': Array of the start lines (0-based) of the editor selections to apply the unfold action to. If not set, the active selection(s) will be used.
\t\t\t\t\t\t\t''',
                'constraint': foldingArgumentsConstraint,
                'schema': <String, Object?>{
                  'type': 'object',
                  'properties': <String, Object?>{
                    'levels': <String, Object?>{'type': 'number', 'default': 1},
                    'direction': <String, Object?>{
                      'type': 'string',
                      'enum': <String>['up', 'down'],
                      'default': 'down',
                    },
                    'selectionLines': <String, Object?>{
                      'type': 'array',
                      'items': <String, Object?>{'type': 'number'},
                    },
                  },
                },
              },
            ],
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      FoldingArguments args, [LanguageConfigurationServiceForFolding? lcs]) {
    final num levels = args.levels ?? 1;
    final List<int> lineNumbers = getLineNumbers(args, ed);
    if (args.direction == 'up') {
      setCollapseStateLevelsUp(fm, false, levels.toInt(), lineNumbers);
    } else {
      setCollapseStateLevelsDown(fm, false, levels, lineNumbers);
    }
  }
}

/// 1:1: `UnFoldRecursivelyAction`
class UnFoldRecursivelyAction extends FoldingAction<void> {
  UnFoldRecursivelyAction()
      : super(FoldingActionOptions(
          id: 'editor.unfoldRecursively',
          label: localize2('unFoldRecursivelyAction.label', 'Unfold Recursively'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'primary': KeyChord(
                KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyCode.BracketRight),
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    setCollapseStateLevelsDown(fm, false, double.maxFinite, getSelectedLines(ed));
  }
}

/// 1:1: `FoldAction`
class FoldAction extends FoldingAction<FoldingArguments> {
  FoldAction()
      : super(FoldingActionOptions(
          id: 'editor.fold',
          label: localize2('foldAction.label', 'Fold'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'primary': KeyMod.CtrlCmd | KeyMod.Shift | KeyCode.BracketLeft,
            'mac': <String, Object?>{
              'primary': KeyMod.CtrlCmd | KeyMod.Alt | KeyCode.BracketLeft,
            },
            'weight': KeybindingWeight.EditorContrib,
          },
          metadata: <String, Object?>{
            'description': 'Fold the content in the editor',
            'args': <Object?>[
              <String, Object?>{
                'name': 'Fold editor argument',
                'description': '''Property-value pairs that can be passed through this argument:
\t\t\t\t\t\t\t\t* 'levels': Number of levels to fold.
\t\t\t\t\t\t\t\t* 'direction': If 'up', folds given number of levels up otherwise folds down.
\t\t\t\t\t\t\t\t* 'selectionLines': Array of the start lines (0-based) of the editor selections to apply the fold action to. If not set, the active selection(s) will be used.
\t\t\t\t\t\t\t\tIf no levels or direction is set, folds the region at the locations or if already collapsed, the first uncollapsed parent instead.
\t\t\t\t\t\t\t''',
                'constraint': foldingArgumentsConstraint,
                'schema': <String, Object?>{
                  'type': 'object',
                  'properties': <String, Object?>{
                    'levels': <String, Object?>{'type': 'number'},
                    'direction': <String, Object?>{
                      'type': 'string',
                      'enum': <String>['up', 'down'],
                    },
                    'selectionLines': <String, Object?>{
                      'type': 'array',
                      'items': <String, Object?>{'type': 'number'},
                    },
                  },
                },
              },
            ],
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      FoldingArguments args, [LanguageConfigurationServiceForFolding? lcs]) {
    final List<int> lineNumbers = getLineNumbers(args, ed);
    final Object? levels = args.levels;
    final Object? direction = args.direction;

    if (levels is! num && direction is! String) {
      // fold the region at the location or if already collapsed, the first uncollapsed parent instead.
      setCollapseStateUp(fm, true, lineNumbers);
    } else {
      if (direction == 'up') {
        setCollapseStateLevelsUp(fm, true, (levels as num? ?? 1).toInt(), lineNumbers);
      } else {
        setCollapseStateLevelsDown(fm, true, (levels as num? ?? 1), lineNumbers);
      }
    }
  }
}

/// 1:1: `ToggleFoldAction`
class ToggleFoldAction extends FoldingAction<void> {
  ToggleFoldAction()
      : super(FoldingActionOptions(
          id: 'editor.toggleFold',
          label: localize2('toggleFoldAction.label', 'Toggle Fold'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'primary': KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyCode.KeyL),
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    toggleCollapseState(fm, 1, getSelectedLines(ed));
  }
}

/// 1:1: `FoldRecursivelyAction`
class FoldRecursivelyAction extends FoldingAction<void> {
  FoldRecursivelyAction()
      : super(FoldingActionOptions(
          id: 'editor.foldRecursively',
          label: localize2('foldRecursivelyAction.label', 'Fold Recursively'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'primary': KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyCode.BracketLeft),
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    setCollapseStateLevelsDown(fm, true, double.maxFinite, getSelectedLines(ed));
  }
}

/// 1:1: `ToggleFoldRecursivelyAction`
class ToggleFoldRecursivelyAction extends FoldingAction<void> {
  ToggleFoldRecursivelyAction()
      : super(FoldingActionOptions(
          id: 'editor.toggleFoldRecursively',
          label: localize2('toggleFoldRecursivelyAction.label', 'Toggle Fold Recursively'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'primary': KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyMod.Shift | KeyCode.KeyL),
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    toggleCollapseState(fm, double.maxFinite.toInt(), getSelectedLines(ed));
  }
}

/// 1:1: `FoldAllBlockCommentsAction`
class FoldAllBlockCommentsAction extends FoldingAction<void> {
  FoldAllBlockCommentsAction()
      : super(FoldingActionOptions(
          id: 'editor.foldAllBlockComments',
          label: localize2('foldAllBlockComments.label', 'Fold All Block Comments'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'primary': KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyCode.Slash),
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    if (fm.regions.hasTypes()) {
      setCollapseStateForType(fm, FoldingRangeKind.Comment.value, true);
    } else {
      final Object? editorModel = ed.getModel();
      if (editorModel == null) return;
      final Object langConfig = lcs!.getLanguageConfiguration(_getLanguageId(editorModel));
      final Object? comments = _readComments(langConfig);
      if (comments != null) {
        final String? token = _readBlockCommentStartToken(comments);
        if (token != null) {
          final RegExp regExp = RegExp('^\\s*' + escapeRegExpCharacters(token));
          setCollapseStateForMatchingLines(fm, regExp, true);
        }
      }
    }
  }
}

/// 1:1: `FoldAllRegionsAction`
class FoldAllRegionsAction extends FoldingAction<void> {
  FoldAllRegionsAction()
      : super(FoldingActionOptions(
          id: 'editor.foldAllMarkerRegions',
          label: localize2('foldAllMarkerRegions.label', 'Fold All Regions'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'primary': KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyCode.Digit8),
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    if (fm.regions.hasTypes()) {
      setCollapseStateForType(fm, FoldingRangeKind.Region.value, true);
    } else {
      final Object? editorModel = ed.getModel();
      if (editorModel == null) return;
      final Object langConfig = lcs!.getLanguageConfiguration(_getLanguageId(editorModel));
      final FoldingMarkers? markers = _readFoldingRules(langConfig)?.markers;
      if (markers != null && markers.start.pattern.isNotEmpty) {
        final RegExp regExp = markers.start;
        setCollapseStateForMatchingLines(fm, regExp, true);
      }
    }
  }
}

/// 1:1: `UnfoldAllRegionsAction`
class UnfoldAllRegionsAction extends FoldingAction<void> {
  UnfoldAllRegionsAction()
      : super(FoldingActionOptions(
          id: 'editor.unfoldAllMarkerRegions',
          label: localize2('unfoldAllMarkerRegions.label', 'Unfold All Regions'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'primary': KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyCode.Digit9),
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    if (fm.regions.hasTypes()) {
      setCollapseStateForType(fm, FoldingRangeKind.Region.value, false);
    } else {
      final Object? editorModel = ed.getModel();
      if (editorModel == null) return;
      final Object langConfig = lcs!.getLanguageConfiguration(_getLanguageId(editorModel));
      final FoldingMarkers? markers = _readFoldingRules(langConfig)?.markers;
      if (markers != null && markers.start.pattern.isNotEmpty) {
        final RegExp regExp = markers.start;
        setCollapseStateForMatchingLines(fm, regExp, false);
      }
    }
  }
}

/// 1:1: `FoldAllExceptAction`
class FoldAllExceptAction extends FoldingAction<void> {
  FoldAllExceptAction()
      : super(FoldingActionOptions(
          id: 'editor.foldAllExcept',
          label: localize2('foldAllExcept.label', 'Fold All Except Selected'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'primary': KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyCode.Minus),
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    setCollapseStateForRest(fm, true, getSelectedLines(ed));
  }
}

/// 1:1: `UnfoldAllExceptAction`
class UnfoldAllExceptAction extends FoldingAction<void> {
  UnfoldAllExceptAction()
      : super(FoldingActionOptions(
          id: 'editor.unfoldAllExcept',
          label: localize2('unfoldAllExcept.label', 'Unfold All Except Selected'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'primary': KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyCode.Equal),
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    setCollapseStateForRest(fm, false, getSelectedLines(ed));
  }
}

/// 1:1: `FoldAllAction`
class FoldAllAction extends FoldingAction<void> {
  FoldAllAction()
      : super(FoldingActionOptions(
          id: 'editor.foldAll',
          label: localize2('foldAllAction.label', 'Fold All'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'primary': KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyCode.Digit0),
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    setCollapseStateLevelsDown(fm, true);
  }
}

/// 1:1: `UnfoldAllAction`
class UnfoldAllAction extends FoldingAction<void> {
  UnfoldAllAction()
      : super(FoldingActionOptions(
          id: 'editor.unfoldAll',
          label: localize2('unfoldAllAction.label', 'Unfold All'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'primary': KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyCode.KeyJ),
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    setCollapseStateLevelsDown(fm, false);
  }
}

/// 1:1: `FoldLevelAction`
class FoldLevelAction extends FoldingAction<void> {
  FoldLevelAction(FoldingActionOptions super.options);

  static const String _ID_PREFIX = 'editor.foldLevel';
  static String actionId(int level) => _ID_PREFIX + level.toString();

  int getFoldingLevel() => int.parse(this.id.substring(_ID_PREFIX.length));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    setCollapseStateAtLevel(fm, getFoldingLevel(), true, getSelectedLines(ed));
  }
}

/// 1:1: `GotoParentFoldAction`
class GotoParentFoldAction extends FoldingAction<void> {
  GotoParentFoldAction()
      : super(FoldingActionOptions(
          id: 'editor.gotoParentFold',
          label: localize2('gotoParentFold.label', 'Go to Parent Fold'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    final List<int> selectedLines = getSelectedLines(ed);
    if (selectedLines.isNotEmpty) {
      final int? startLineNumber = getParentFoldLine(selectedLines[0], fm);
      if (startLineNumber != null) {
        ed.setSelection(<String, int>{
          'startLineNumber': startLineNumber,
          'startColumn': 1,
          'endLineNumber': startLineNumber,
          'endColumn': 1,
        });
      }
    }
  }
}

/// 1:1: `GotoPreviousFoldAction`
class GotoPreviousFoldAction extends FoldingAction<void> {
  GotoPreviousFoldAction()
      : super(FoldingActionOptions(
          id: 'editor.gotoPreviousFold',
          label: localize2('gotoPreviousFold.label', 'Go to Previous Folding Range'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    final List<int> selectedLines = getSelectedLines(ed);
    if (selectedLines.isNotEmpty) {
      final int? startLineNumber = getPreviousFoldLine(selectedLines[0], fm);
      if (startLineNumber != null) {
        ed.setSelection(<String, int>{
          'startLineNumber': startLineNumber,
          'startColumn': 1,
          'endLineNumber': startLineNumber,
          'endColumn': 1,
        });
      }
    }
  }
}

/// 1:1: `GotoNextFoldAction`
class GotoNextFoldAction extends FoldingAction<void> {
  GotoNextFoldAction()
      : super(FoldingActionOptions(
          id: 'editor.gotoNextFold',
          label: localize2('gotoNextFold.label', 'Go to Next Folding Range'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    final List<int> selectedLines = getSelectedLines(ed);
    if (selectedLines.isNotEmpty) {
      final int? startLineNumber = getNextFoldLine(selectedLines[0], fm);
      if (startLineNumber != null) {
        ed.setSelection(<String, int>{
          'startLineNumber': startLineNumber,
          'startColumn': 1,
          'endLineNumber': startLineNumber,
          'endColumn': 1,
        });
      }
    }
  }
}

/// 1:1: `FoldRangeFromSelectionAction`
class FoldRangeFromSelectionAction extends FoldingAction<void> {
  FoldRangeFromSelectionAction()
      : super(FoldingActionOptions(
          id: 'editor.createFoldingRangeFromSelection',
          label: localize2('createManualFoldRange.label', 'Create Folding Range from Selection'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'primary': KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyCode.Comma),
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    final List<FoldRange> collapseRanges = <FoldRange>[];
    final List<Selection>? selections = ed.getSelections();
    if (selections != null) {
      for (final Selection selection in selections) {
        int endLineNumber = selection.endLineNumber;
        if (selection.endColumn == 1) {
          --endLineNumber;
        }
        if (endLineNumber > selection.startLineNumber) {
          collapseRanges.add(FoldRange(
            startLineNumber: selection.startLineNumber,
            endLineNumber: endLineNumber,
            type: null,
            isCollapsed: true,
            source: FoldSource.userDefined,
          ));
          ed.setSelection(<String, int>{
            'startLineNumber': selection.startLineNumber,
            'startColumn': 1,
            'endLineNumber': selection.startLineNumber,
            'endColumn': 1,
          });
        }
      }
      if (collapseRanges.isNotEmpty) {
        collapseRanges.sort((FoldRange a, FoldRange b) =>
            a.startLineNumber - b.startLineNumber);
        final List<FoldRange> newRanges = FoldingRegions.sanitizeAndMerge(
            fm.regions, collapseRanges, _getLineCountOrNull(ed.getModel()));
        fm.updatePost(FoldingRegions.fromFoldRanges(newRanges));
      }
    }
  }
}

/// 1:1: `RemoveFoldRangeFromSelectionAction`
class RemoveFoldRangeFromSelectionAction extends FoldingAction<void> {
  RemoveFoldRangeFromSelectionAction()
      : super(FoldingActionOptions(
          id: 'editor.removeManualFoldingRanges',
          label: localize2('removeManualFoldingRanges.label', 'Remove Manual Folding Ranges'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'primary': KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyCode.Period),
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    final List<Selection>? selections = ed.getSelections();
    if (selections != null) {
      fm.removeManualRanges(selections);
      (fc as FoldingController).triggerFoldingModelChanged();
    }
  }
}

/// 1:1: `ToggleImportFoldAction`
class ToggleImportFoldAction extends FoldingAction<void> {
  ToggleImportFoldAction()
      : super(FoldingActionOptions(
          id: 'editor.toggleImportFold',
          label: localize2('toggleImportFold.label', 'Toggle Import Fold'),
          precondition: CONTEXT_FOLDING_ENABLED,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.editorTextFocus,
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void invoke(Object? fc, FoldingModel fm, ICodeEditorForFolding ed,
      void args, [LanguageConfigurationServiceForFolding? lcs]) {
    final List<FoldingRegion> regionsToToggle = <FoldingRegion>[];
    final FoldingRegions regions = fm.regions;
    for (int i = regions.length - 1; i >= 0; i--) {
      if (regions.getType(i) == FoldingRangeKind.Imports.value) {
        regionsToToggle.add(regions.toRegion(i));
      }
    }
    fm.toggleCollapseState(regionsToToggle);
    (fc as FoldingController).triggerFoldingModelChanged();
  }
}


String _getLanguageId(Object model) {
  if (model is Map && model.containsKey('languageId')) return model['languageId'] as String;
  return 'plaintext';
}

Object? _readComments(Object langConfig) {
  if (langConfig is Map) return langConfig['comments'];
  return null;
}

String? _readBlockCommentStartToken(Object comments) {
  if (comments is Map) return comments['blockCommentStartToken'] as String?;
  return null;
}

class _FoldingRulesCarrier {
  _FoldingRulesCarrier(this.markers);
  final FoldingMarkers? markers;
}

_FoldingRulesCarrier? _readFoldingRules(Object langConfig) {
  if (langConfig is Map) {
    final Object? rules = langConfig['foldingRules'];
    if (rules is FoldingMarkers) return _FoldingRulesCarrier(rules);
    if (rules is Map && rules['markers'] is FoldingMarkers) {
      return _FoldingRulesCarrier(rules['markers'] as FoldingMarkers);
    }
  }
  return null;
}

num? _getLineCountOrNull(Object? model) {
  if (model == null) return null;
  return _getLineCount(model);
}

// ---------------------------------------------------------------------------
// 1:1: module-level registrations (source: folding.ts:1241-1326)
// Dart has no top-level statements; collected in [registerFolding].
// ---------------------------------------------------------------------------

/// 1:1: `registerEditorContribution(FoldingController.ID, FoldingController, Eager)`
/// and all `registerEditorAction(...)` / FoldLevelAction loop / command.
void registerFolding() {
  registerEditorContribution(FoldingController.ID, FoldingController,
      EditorContributionInstantiation.Eager); // eager: uses saveViewState/restoreViewState
  registerEditorAction(UnfoldAction());
  registerEditorAction(UnFoldRecursivelyAction());
  registerEditorAction(FoldAction());
  registerEditorAction(FoldRecursivelyAction());
  registerEditorAction(ToggleFoldRecursivelyAction());
  registerEditorAction(FoldAllAction());
  registerEditorAction(UnfoldAllAction());
  registerEditorAction(FoldAllBlockCommentsAction());
  registerEditorAction(FoldAllRegionsAction());
  registerEditorAction(UnfoldAllRegionsAction());
  registerEditorAction(FoldAllExceptAction());
  registerEditorAction(UnfoldAllExceptAction());
  registerEditorAction(ToggleFoldAction());
  registerEditorAction(GotoParentFoldAction());
  registerEditorAction(GotoPreviousFoldAction());
  registerEditorAction(GotoNextFoldAction());
  registerEditorAction(FoldRangeFromSelectionAction());
  registerEditorAction(RemoveFoldRangeFromSelectionAction());
  registerEditorAction(ToggleImportFoldAction());

  for (int i = 1; i <= 7; i++) {
    registerInstantiatedEditorAction(FoldLevelAction(FoldingActionOptions(
      id: FoldLevelAction.actionId(i),
      label: localize2('foldLevelAction.label', 'Fold Level {0}', <Object?>[i]),
      precondition: CONTEXT_FOLDING_ENABLED,
      kbOpts: <String, Object?>{
        'kbExpr': EditorContextKeys.editorTextFocus,
        'primary': KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK,
            KeyMod.CtrlCmd | (KeyCode.Digit0 + i)),
        'weight': KeybindingWeight.EditorContrib,
      },
    )));
  }

  // 1:1: `CommandsRegistry.registerCommand('_executeFoldingRangeProvider', async (accessor, ...args) => {...})`
  CommandsRegistry.registerCommand(
      '_executeFoldingRangeProvider', (Object accessor, List<Object> args) async {
    final Object resource = args.isEmpty ? Object() : args[0];
    if (resource is! uri.URI) {
      throw illegalArgument();
    }

    final Object languageFeaturesService =
        _serviceGet(accessor, 'ILanguageFeaturesService');
    final Object? model = _modelServiceGetModel(accessor, resource);
    if (model == null) {
      throw illegalArgument();
    }

    final ConfigurationServiceForFolding configurationService =
        _serviceGet(accessor, 'IConfigurationService')
            as ConfigurationServiceForFolding;
    if (configurationService.getValue('editor.folding', <String, Object?>{'resource': resource}) == false) {
      return <FoldingRange>[];
    }

    final Object languageConfigurationService =
        _serviceGet(accessor, 'ILanguageConfigurationService');

    final Object? strategy = configurationService.getValue(
        'editor.foldingStrategy', <String, Object?>{'resource': resource});
    final FoldingLimitReporter foldingLimitReporter =
        _CommandLimitReporter(configurationService, resource);

    final IndentRangeProvider indentRangeProvider = IndentRangeProvider(
        model as dynamic,
        languageConfigurationService as dynamic,
        foldingLimitReporter);
    RangeProvider rangeProvider = indentRangeProvider;
    if (strategy != 'indentation') {
      final List<Object> providers = FoldingController.getFoldingRangeProviders(
          languageFeaturesService as LanguageFeaturesForFolding, model);
      if (providers.isNotEmpty) {
        rangeProvider = SyntaxRangeProvider(
            model as dynamic,
            providers.cast<FoldingRangeProvider>().toList(),
            () {},
            foldingLimitReporter,
            indentRangeProvider);
      }
    }
    final FoldingRegions? ranges =
        await rangeProvider.compute(CancellationToken.none);
    final List<FoldingRange> result = <FoldingRange>[];
    try {
      if (ranges != null) {
        for (int i = 0; i < ranges.length; i++) {
          final String? type = ranges.getType(i);
          result.add(FoldingRange(
            start: ranges.getStartLineNumber(i),
            end: ranges.getEndLineNumber(i),
            kind: type != null ? FoldingRangeKind.fromValue(type) : null,
          ));
        }
      }
      return result;
    } finally {
      rangeProvider.dispose();
    }
  });
}

class _CommandLimitReporter implements FoldingLimitReporter {
  _CommandLimitReporter(this.configurationService, this.resource);
  final ConfigurationServiceForFolding configurationService;
  final Object resource;
  @override
  int get limit => (configurationService.getValue('editor.foldingMaximumRegions',
          <String, Object?>{'resource': resource}) as num?)?.toInt() ?? 5000;
  @override
  void update(int computed, Object? limited) {}
}

Object _serviceGet(Object accessor, String serviceId) {
  if (accessor is ServicesAccessorForFolding) return accessor.get(serviceId);
  if (accessor is Map && accessor.containsKey(serviceId)) return accessor[serviceId] as Object;
  return Object();
}

Object? _modelServiceGetModel(Object accessor, Object resource) {
  final Object service = _serviceGet(accessor, 'IModelService');
  if (service is ModelServiceForFolding) return service.getModel(resource);
  if (service is Map && service.containsKey('getModel')) {
    return (service['getModel'] as Function)(resource) as Object?;
  }
  return null;
}


/// 1:1: `CONTEXT_FOLDING_ENABLED.bindTo(contextKeyService)` via dynamic call,
/// because the port's IContextKeyServiceType is not externally implementable.
IContextKey<T> _bindContextKey<T>(RawContextKey<T> key, Object service) =>
    (key as dynamic).bindTo(service) as IContextKey<T>;
