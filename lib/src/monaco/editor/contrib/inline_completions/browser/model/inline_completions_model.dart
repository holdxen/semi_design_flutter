// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/model/
//   inlineCompletionsModel.ts @bfbf12b (1348 lines). Translated 1:1.
//
// Adaptations (mechanical only; the algorithm is unchanged):
//   * `ICodeEditor`, `ITextModel` and the platform services are erased to
//     `dynamic` handles. The DI constructor tails are optional positional
//     parameters, mirroring the `@I...` decorators.
//   * The TS state union (`{kind:'ghostText'} | {kind:'inlineEdit'}`) becomes
//     [InlineCompletionsModelState], a carrier holding both member sets; the
//     unused ones stay null. `state.kind` keeps the original string tags.
//   * `GhostTextOrReplacement` is an erased empty interface in the port, so
//     member access goes through `dynamic` casts at the few call sites.
//   * Narrow model interfaces (`ITextModelForInlineUtils`,
//     `ITextModelForSingleTextEditHelpers`, `ITextModelForValueReference`,
//     `ITypingTextModel`, `ILanguageFeatureModel`) are satisfied by small
//     forwarding adapters below, so a concrete model never needs to implement
//     them explicitly.
//   * `Date.now()` → `DateTime.now().millisecondsSinceEpoch`.
//   * `new Set(...)` → `Set<String>`; `Array.prototype.filter(isDefined)` →
//     `.whereType<...>()`.
//   * `Emitter<void>.fire()` → `fire(null)`; `set(v, tx)` → `set(v, tx, null)`;
//     `signal.trigger(tx)` → `trigger(tx, null)`.
//   * `FadeoutDecoration` keeps its DOM writes through `dynamic` (`style`),
//     and disposes itself when the animation finishes.
//   * TS inline object literals for the two change trackers become the
//     `_DidUndoChangeTracker` / `_FetchChangeTracker` classes.
// ---------------------------------------------------------------------------

import '../../../../../base/browser/animated_value.dart'
    show AnimatedValue, ObservableAnimatedValue, easeOutCubic;
import '../../../../../base/common/arrays_find.dart' show mapFindFirst;
import '../../../../../base/common/default_account.dart' show IDefaultAccount;
import '../../../../../base/common/equals.dart' show arrayEqualsC;
import '../../../../../base/common/errors.dart'
    show BugIndicatingError, onUnexpectedExternalError;
import '../../../../../base/common/event.dart' show Emitter, Event;
import '../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, toDisposable;
import '../../../../../base/common/network.dart' show Schemas;
import '../../../../../base/common/observable.dart'
    show
        IChangeContext,
        IChangeTracker,
        IObservable,
        IObservableSignal,
        IObservableWithChange,
        IReader,
        ISettableObservable,
        ITransaction,
        autorun,
        constObservable,
        derived,
        derivedHandleChanges,
        derivedOpts,
        mapObservableArrayCached,
        observableFromEvent,
        observableSignal,
        observableValue,
        recomputeInitiallyAndOnChange,
        subtransaction,
        transaction;
import '../../../../../base/common/observable_internal/observables/derived.dart'
    show DerivedHandleChangesOpts, DerivedOpts;
import '../../../../../base/common/strings.dart' show firstNonWhitespaceIndex;
import '../../../../../base/common/uri.dart'
    show URI, UriComponents;
import '../../../../../platform/product/common/product.dart' show product;
import '../../../../browser/observable_code_editor.dart'
    show
        ICodeEditorForObservableCodeEditor,
        ObservableCodeEditor,
        observableCodeEditor;
import '../../../../browser/services/code_editor_service.dart'
    show ICodeEditorServiceType;
import '../../../../browser/services/inline_completions_service.dart'
    show IInlineCompletionsServiceType;
import '../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../common/core/cursor_columns.dart' show CursorColumns;
import '../../../../common/core/edits/string_edit.dart'
    show StringEdit, StringReplacement;
import '../../../../common/core/edits/text_edit.dart'
    show TextEdit, TextReplacement;
import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show Range;
import '../../../../common/core/ranges/line_range.dart' show LineRange;
import '../../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../../common/core/selection.dart' show Selection;
import '../../../../common/core/text/text_length.dart' show TextLength;
import '../../../../common/editor_common.dart' show ScrollType;
import '../../../../common/languages.dart'
    show
        IInlineCompletionChangeHint,
        InlineCompletion,
        InlineCompletionCommand,
        InlineCompletionEndOfLifeReason,
        InlineCompletionEndOfLifeReasonKind,
        InlineCompletionContextWithoutUuid,
        InlineCompletionTriggerKind,
        InlineCompletionsProvider,
        PartialAcceptInfo,
        PartialAcceptTriggerKind,
        ProviderId;
import '../../../../common/language_feature_registry.dart'
    show ILanguageFeatureModel;
import '../../../../common/model.dart' show EndOfLinePreference;
import '../../../../common/model/text_model_text.dart' show TextModelText;
import '../../../../common/services/language_features.dart'
    show ILanguageFeaturesServiceType;
import '../../../../common/text_model_edit_source.dart'
    show EditSources, TextModelEditSource;
import '../../../snippet/browser/snippet_controller2.dart'
    show ISnippetInsertOptionsPartial, SnippetController2;
import '../controller/common.dart' show getInlineCompletionsController;
import '../utils.dart'
    show
        ITextModelForInlineUtils,
        getEndPositionsAfterApplying,
        removeTextReplacementCommonSuffixPrefix;
import '../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart'
    show InlineCompletionViewData;
import '../../../inlineCompletions/browser/model/compute_ghost_text.dart' show computeGhostText;
import '../../../inlineCompletions/browser/model/ghost_text.dart'
    show
        GhostText,
        GhostTextOrReplacement,
        GhostTextPart,
        ghostTextOrReplacementEquals,
        ghostTextsOrReplacementsEqual;
import '../../../inlineCompletions/browser/model/inline_completions_source.dart'
    show InlineCompletionsSource, InlineCompletionsState;
import '../../../inlineCompletions/browser/model/inline_suggestion_item.dart'
    show
        IInlineSuggestionActionEdit,
        InlineCompletionItem,
        InlineEditItem,
        InlineSuggestionAction,
        InlineSuggestionItem;
import '../../../inlineCompletions/browser/model/provide_inline_completions.dart'
    show
        InlineCompletionEditorType,
        InlineSuggestRequestInfo,
        InlineSuggestSku,
        PartialAcceptance;
import '../../../inlineCompletions/browser/model/single_text_edit_helpers.dart'
    show
        ITextModelForSingleTextEditHelpers,
        singleTextEditAugments,
        singleTextRemoveCommonPrefix;
import '../../../inlineCompletions/browser/model/suggest_widget_adapter.dart' show SuggestItemInfo;
import '../../../inlineCompletions/browser/model/text_model_value_reference.dart'
    show ITextModelForValueReference;
import '../../../inlineCompletions/browser/model/typing_speed.dart'
    show ITypingTextModel, TypingInterval, TypingIntervalResult;

/// 1:1: `export enum VersionIdChangeReason`.
class VersionIdChangeReason {
  static const int Undo = 0;
  static const int Redo = 1;
  static const int AcceptWord = 2;
  static const int Other = 3;

  const VersionIdChangeReason._();
}

/// Carrier for the TS state union (`ghostText` | `inlineEdit`).
class InlineCompletionsModelState {
  InlineCompletionsModelState.ghostText({
    required this.edits,
    required this.primaryGhostText,
    required this.ghostTexts,
    required this.suggestItem,
    required this.inlineSuggestion,
  })  : kind = 'ghostText',
        cursorAtInlineEdit = null,
        nextEditUri = null;

  InlineCompletionsModelState.inlineEdit({
    required this.edits,
    required this.inlineSuggestion,
    required this.cursorAtInlineEdit,
    required this.nextEditUri,
  })  : kind = 'inlineEdit',
        primaryGhostText = null,
        ghostTexts = null,
        suggestItem = null;

  final String kind;
  final List<TextReplacement> edits;
  final GhostTextOrReplacement? primaryGhostText;
  final List<GhostTextOrReplacement>? ghostTexts;
  final SuggestItemInfo? suggestItem;
  final InlineSuggestionItem? inlineSuggestion;
  final IObservable<bool>? cursorAtInlineEdit;
  final URI? nextEditUri;
}

/// Carrier for the `_inlineSuggestionItems` derived value.
class _InlineSuggestionItems {
  _InlineSuggestionItems(this.inlineCompletions, this.inlineEdit);

  final List<InlineCompletionItem> inlineCompletions;
  final InlineEditItem? inlineEdit;
}

/// Carrier for `_computeAugmentation`'s result.
class _AugmentedCompletion {
  _AugmentedCompletion(this.completion, this.edit);

  final InlineCompletionItem completion;
  final TextReplacement edit;
}

/// Carrier for `{ edit, ghostText }` pairs inside `state`.
class _EditAndGhostText {
  _EditAndGhostText(this.edit, this.ghostText);

  final TextReplacement edit;
  final GhostText ghostText;
}

/// Carrier for `trigger(tx, options)`.
class TriggerOptions {
  TriggerOptions({
    this.onlyFetchInlineEdits = false,
    this.noDelay = false,
    this.provider,
    this.explicit = false,
    this.changeHint,
  });

  final bool onlyFetchInlineEdits;
  final bool noDelay;
  final InlineCompletionsProvider? provider;
  final bool explicit;
  final IInlineCompletionChangeHint? changeHint;
}

/// Carrier for `{ provider, changeHint }` in `_fetchSpecificProviderSignal`.
class _FetchProviderChange {
  _FetchProviderChange(this.provider, this.changeHint);

  final InlineCompletionsProvider provider;
  final IInlineCompletionChangeHint? changeHint;
}

class _DidUndoChangeSummary {
  bool didUndo = false;
}

class _FetchChangeSummary {
  bool dontRefetch = false;
  bool preserveCurrentCompletion = false;
  int inlineCompletionTriggerKind = InlineCompletionTriggerKind.Automatic;
  bool onlyRequestInlineEdits = false;
  bool shouldDebounce = true;
  InlineCompletionsProvider? provider;
  IInlineCompletionChangeHint? changeHint;
  bool textChange = false;
  String changeReason = '';
}

class _ShownInfo {
  _ShownInfo(this.alternateTextModelVersionId, this.inlineCompletion);

  final int alternateTextModelVersionId;
  final InlineSuggestionItem inlineCompletion;
}

class _AcceptedInfo {
  _AcceptedInfo(this.textModelVersionIdAfter, this.inlineCompletion);

  final int textModelVersionIdAfter;
  final InlineSuggestionItem inlineCompletion;
}

/// 1:1: `export class InlineCompletionsModel extends Disposable`.
class InlineCompletionsModel extends Disposable {
  InlineCompletionsModel(
    this.textModel,
    this._selectedSuggestItem,
    this._textModelVersionId,
    this._positions,
    this._debounceValue,
    this._enabled,
    this._isSuppressed,
    this._editor, [
    this._instantiationService,
    this._commandService,
    this._languageConfigurationService,
    this._accessibilityService,
    this._languageFeaturesService,
    this._codeEditorService,
    this._inlineCompletionsService,
    this._defaultAccountService,
  ]) : super() {
    final Object? chatAgent = product['defaultChatAgent'];
    final String? completionsEnablementSetting = chatAgent is Map
        ? chatAgent['completionsEnablementSetting'] as String?
        : null;

    _source = _instantiationService != null
        ? (_instantiationService as dynamic).createInstance(
            'InlineCompletionsSource',
            <Object?>[
              textModel,
              _textModelVersionId,
              _debounceValue,
              primaryPosition,
              completionsEnablementSetting,
              _languageConfigurationService,
              null,
              null,
              _instantiationService,
              null,
              null,
            ],
          ) as InlineCompletionsSource
        : InlineCompletionsSource(
            textModel,
            _textModelVersionId,
            _debounceValue,
            primaryPosition,
            completionsEnablementSetting,
            _languageConfigurationService,
            null,
            null,
            _instantiationService,
            null,
            null,
          );

    lastTriggerKind = _source.inlineCompletions.map(
        (dynamic v, IReader reader) =>
            v.request?.context.triggerKind as int?);

    _editorObs = observableCodeEditor(
        _editor as ICodeEditorForObservableCodeEditor);

    final IObservable<Object?> suggest =
        _editorObs.getOption(EditorOption.suggest);
    _suggestPreviewEnabled = suggest.map(
        (Object? v, IReader r) => (v as dynamic).preview as bool);
    _suggestPreviewMode = suggest.map(
        (Object? v, IReader r) => (v as dynamic).previewMode as String);

    final IObservable<Object?> inlineSuggest =
        _editorObs.getOption(EditorOption.inlineSuggest);
    _inlineSuggestMode = inlineSuggest.map(
        (Object? v, IReader r) => (v as dynamic).mode as String);
    _suppressedInlineCompletionGroupIds =
        inlineSuggest.map((Object? v, IReader r) {
      final String raw =
          (v as dynamic).experimental.suppressInlineSuggestions as String;
      return raw.split(',').toSet();
    });
    _inlineEditsEnabled = inlineSuggest.map(
        (Object? v, IReader r) => (v as dynamic).edits.enabled == true);
    _inlineEditsShowCollapsedEnabled = inlineSuggest.map(
        (Object? v, IReader r) => (v as dynamic).edits.showCollapsed as bool);
    _triggerCommandOnProviderChange = inlineSuggest.map((Object? v,
            IReader r) =>
        (v as dynamic).triggerCommandOnProviderChange as bool);
    _minShowDelay = inlineSuggest.map(
        (Object? v, IReader r) => (v as dynamic).minShowDelay as int);
    _showOnSuggestConflict = inlineSuggest.map(
        (Object? v, IReader r) => (v as dynamic).experimental.showOnSuggestConflict as String);
    _suppressInSnippetMode = inlineSuggest.map(
        (Object? v, IReader r) => (v as dynamic).suppressInSnippetMode as bool);

    final SnippetController2? snippetController =
        SnippetController2.get(_editor);
    _isInSnippetMode =
        snippetController?.isInSnippetObservable ?? constObservable(false);

    final dynamic defaultAccountService = _defaultAccountService;
    if (defaultAccountService != null) {
      final DisposableCallback<IDefaultAccount?> dcb =
          register(DisposableCallback<IDefaultAccount?>(
              (IDefaultAccount? account) =>
                  sku.set(skuFromAccount(account), null, null)));
      (defaultAccountService.getDefaultAccount() as Future<IDefaultAccount?>)
          .then(dcb.handler);
      register(defaultAccountService.onDidChangeDefaultAccount(
          (IDefaultAccount? account) =>
              sku.set(skuFromAccount(account), null, null)) as IDisposable);
    }

    _typing = register(TypingInterval(
        _TypingTextModelAdapter(this.textModel) as ITypingTextModel));

    final IInlineCompletionsServiceType? inlineCompletionsService =
        _inlineCompletionsService;
    if (inlineCompletionsService != null) {
      register(inlineCompletionsService.onDidChangeIsSnoozing(
          (isSnoozing) {
        if (isSnoozing) {
          stop();
        }
      }));
    }

    {
      final String uriScheme = (textModel as dynamic).uri.scheme as String;
      final bool isNotebook = uriScheme == Schemas.vscodeNotebookCell;
      final ICodeEditorServiceType? codeEditorService = _codeEditorService;
      final List<dynamic> diffEditors = codeEditorService == null
          ? <dynamic>[]
          : (codeEditorService.listDiffEditors())
              .where((dynamic d) =>
                  ((d as dynamic).getOriginalEditor().getId() as String) ==
                      ((_editor as dynamic).getId() as String) ||
                  ((d as dynamic).getModifiedEditor().getId() as String) ==
                      ((_editor as dynamic).getId() as String))
              .toList();
      final dynamic diffEditor = diffEditors.isEmpty ? null : diffEditors[0];

      isInDiffEditor = diffEditor != null;
      editorType = isNotebook
          ? InlineCompletionEditorType.Notebook
          : isInDiffEditor
              ? InlineCompletionEditorType.DiffEditor
              : InlineCompletionEditorType.TextEditor;
    }

    register(recomputeInitiallyAndOnChange(
        state, (InlineCompletionsModelState? s) {
      final InlineSuggestionItem? inlineSuggestion = s?.inlineSuggestion;
      if (inlineSuggestion != null && inlineCompletionsService != null) {
        inlineCompletionsService.reportNewCompletion(
            (inlineSuggestion as dynamic).requestUuid as String);
      }
    }));

    register(recomputeInitiallyAndOnChange(_fetchInlineCompletionsPromise));

    register(autorun((dynamic reader) {
      _editorObs.versionId.read(reader);
      _inAcceptFlow.set(false, null, null);
    }));

    register(autorun((dynamic reader) {
      final bool jumpToReset = state
          .map((InlineCompletionsModelState? s, IReader r) =>
              s == null ||
              (s.kind == 'inlineEdit' &&
                  !s.cursorAtInlineEdit!.read(r)))
          .read(reader);
      if (jumpToReset) {
        _jumpedToId.set(null, null, null);
      }
    }));

    register(autorun((dynamic reader) {
      final InlineSuggestionItem? inlineSuggestion = state
          .map((InlineCompletionsModelState? s, IReader r) => s?.inlineSuggestion)
          .read(reader);
      if (inlineSuggestion != null) {
        inlineSuggestion.addPerformanceMarker('activeSuggestion');
      }
    }));

    final IObservable<String?> inlineEditSemanticId = inlineEditState
        .map((InlineCompletionsModelState? s, IReader r) =>
            s?.inlineSuggestion?.semanticId);

    register(autorun((dynamic reader) {
      final String? id = inlineEditSemanticId.read(reader);
      if (id != null) {
        (_editor as dynamic).pushUndoStop();
        _lastShownInlineCompletionInfo = _ShownInfo(
          (textModel as dynamic).getAlternativeVersionId() as int,
          state.get()!.inlineSuggestion!,
        );
      }
    }));

    final ILanguageFeaturesServiceType? languageFeaturesService =
        _languageFeaturesService;
    if (languageFeaturesService != null) {
      final IObservable<List<InlineCompletionsProvider>> inlineCompletionProviders =
          observableFromEvent<List<InlineCompletionsProvider>, int>(
        this,
        languageFeaturesService.inlineCompletionsProvider.onDidChange,
        (int? _) => languageFeaturesService.inlineCompletionsProvider
            .all(_LanguageFeatureModelAdapter(textModel) as ILanguageFeatureModel)
            .whereType<InlineCompletionsProvider>()
            .toList(),
      );
      mapObservableArrayCached<InlineCompletionsProvider, void, String>(
        this,
        inlineCompletionProviders,
        (InlineCompletionsProvider provider, DisposableStore store) {
          if (provider.onDidChangeInlineCompletions == null) {
            return;
          }

          store.add((provider.onDidChangeInlineCompletions as dynamic)(
              (dynamic changeHint) {
            if (!_enabled.get()) {
              return;
            }

            final ICodeEditorServiceType? codeEditorService =
                _codeEditorService;
            final dynamic activeEditor = (codeEditorService
                        ?.getFocusedCodeEditor() ??
                    codeEditorService?.getActiveCodeEditor());
            if (codeEditorService != null && activeEditor != _editor) {
              return;
            }

            if (_triggerCommandOnProviderChange.get()) {
              trigger(null, TriggerOptions(onlyFetchInlineEdits: true));
              return;
            }

            final InlineCompletionsModelState? activeState = state.get();
            if (activeState != null &&
                ((activeState.inlineSuggestion != null ||
                        activeState.edits.isNotEmpty) &&
                    activeState.inlineSuggestion?.source.provider != provider)) {
              return;
            }

            transaction((ITransaction tx) {
              _fetchSpecificProviderSignal.trigger(
                  tx, _FetchProviderChange(provider, changeHint as IInlineCompletionChangeHint?));
              trigger(tx);
            });
          }) as IDisposable);
        },
      ).recomputeInitiallyAndOnChange(this);
    }

    _didUndoInlineEdits
        .recomputeInitiallyAndOnChange(this);
  }

  late final InlineCompletionsSource _source;
  late final ISettableObservable<bool, Object?> _isActive =
      observableValue<bool, Object?>(this, false);
  late final IObservableSignal<Object?> _onlyRequestInlineEditsSignal =
      observableSignal<Object?>(this);
  late final IObservableSignal<Object?> _forceUpdateExplicitlySignal =
      observableSignal<Object?>(this);
  late final IObservableSignal<Object?> _noDelaySignal =
      observableSignal<Object?>(this);

  late final IObservableSignal<_FetchProviderChange?> _fetchSpecificProviderSignal =
      observableSignal<_FetchProviderChange?>(this);

  late final ISettableObservable<String?, Object?> _selectedInlineCompletionId =
      observableValue<String?, Object?>(this, null);
  late final IObservable<Position> primaryPosition = derived<Position, void>(
      this,
      (IReader reader) {
        final List<Position> positions = _positions.read(reader);
        return positions.isNotEmpty ? positions[0] : Position(1, 1);
      });
  late final IObservable<List<Position>> allPositions =
      derived<List<Position>, void>(this, (IReader reader) => _positions.read(reader));

  late final ISettableObservable<InlineSuggestSku?, Object?> sku =
      observableValue<InlineSuggestSku?, Object?>(this, null);

  bool _isAcceptingPartially = false;
  late final IObservable<bool> _appearedInsideViewport =
      derived<bool, void>(this, (IReader reader) {
    final InlineCompletionsModelState? currentState = state.read(reader);
    final InlineSuggestionItem? inlineSuggestion = currentState?.inlineSuggestion;
    if (currentState == null || inlineSuggestion == null) {
      return false;
    }

    return isSuggestionInViewport(_editor, inlineSuggestion, reader);
  });
  bool get isAcceptingPartially => _isAcceptingPartially;

  late final Emitter<void> _onDidAccept;
  late final Event<void> onDidAccept;

  late final ObservableCodeEditor _editorObs;

  late final TypingInterval _typing;

  late final IObservable<bool> _suggestPreviewEnabled;
  late final IObservable<String> _suggestPreviewMode;
  late final IObservable<String> _inlineSuggestMode;
  late final IObservable<Set<String>> _suppressedInlineCompletionGroupIds;
  late final IObservable<bool> _inlineEditsEnabled;
  late final IObservable<bool> _inlineEditsShowCollapsedEnabled;
  late final IObservable<bool> _triggerCommandOnProviderChange;
  late final IObservable<int> _minShowDelay;
  late final IObservable<String> _showOnSuggestConflict;
  late final IObservable<bool> _suppressInSnippetMode;
  late final IObservable<bool> _isInSnippetMode;

  dynamic get editor => _editor;

  final dynamic textModel;
  final IObservable<SuggestItemInfo?> _selectedSuggestItem;
  final IObservableWithChange<int?, dynamic> _textModelVersionId;
  final IObservable<List<Position>> _positions;
  final dynamic _debounceValue;
  final IObservable<bool> _enabled;
  final bool Function() _isSuppressed;
  final dynamic _editor;
  final dynamic _instantiationService;
  final dynamic _commandService;
  final dynamic _languageConfigurationService;
  final dynamic _accessibilityService;
  final dynamic _languageFeaturesService;
  final dynamic _codeEditorService;
  final dynamic _inlineCompletionsService;
  final dynamic _defaultAccountService;

  _ShownInfo? _lastShownInlineCompletionInfo;
  _AcceptedInfo? _lastAcceptedInlineCompletionInfo;

  late final IObservableWithChange<bool, dynamic> _didUndoInlineEdits =
      derivedHandleChanges<bool, dynamic, _DidUndoChangeSummary>(
    DerivedHandleChangesOpts<_DidUndoChangeSummary, bool>(
      owner: this,
      changeTracker: _DidUndoChangeTracker(this),
    ),
    (dynamic reader, _DidUndoChangeSummary changeSummary) {
      final int? versionId = _textModelVersionId.read(reader);
      if (versionId != null &&
          _lastAcceptedInlineCompletionInfo != null &&
          _lastAcceptedInlineCompletionInfo!.textModelVersionIdAfter ==
              versionId - 1 &&
          _lastAcceptedInlineCompletionInfo!.inlineCompletion.isInlineEdit &&
          changeSummary.didUndo) {
        _lastAcceptedInlineCompletionInfo = null;
        return true;
      }
      return false;
    },
  );

  late final IObservableWithChange<Future<bool>?, dynamic>
      _fetchInlineCompletionsPromise =
      derivedHandleChanges<Future<bool>?, dynamic, _FetchChangeSummary>(
    DerivedHandleChangesOpts<_FetchChangeSummary, Future<bool>?>(
      owner: this,
      changeTracker: _FetchChangeTracker(this),
    ),
    (dynamic reader, _FetchChangeSummary changeSummary) {
      _source.clearOperationOnTextModelChange.read(reader);
      _noDelaySignal.read(reader);
      dontRefetchSignal.read(reader);
      _onlyRequestInlineEditsSignal.read(reader);
      _forceUpdateExplicitlySignal.read(reader);
      _fetchSpecificProviderSignal.read(reader);
      final bool shouldUpdate = !_isSuppressed() &&
          ((_enabled.read(reader) &&
                  _selectedSuggestItem.read(reader) != null) ||
              _isActive.read(reader)) &&
          (!((_inlineCompletionsService as dynamic)?.isSnoozing() == true) ||
              changeSummary.inlineCompletionTriggerKind ==
                  InlineCompletionTriggerKind.Explicit);
      if (!shouldUpdate) {
        _source.cancelUpdate();
        return null;
      }

      _textModelVersionId.read(reader);

      final InlineCompletionsState? suggestWidgetInlineCompletions =
          _source.suggestWidgetInlineCompletions.read(null);
      SuggestItemInfo? suggestItem = _selectedSuggestItem.read(reader);
      if (_shouldShowOnSuggestConflict.read(null)) {
        suggestItem = null;
      }
      if (suggestWidgetInlineCompletions != null && suggestItem == null) {
        _source.seedInlineCompletionsWithSuggestWidget();
      }

      if (changeSummary.dontRefetch) {
        return Future<bool>.value(true);
      }

      if (_didUndoInlineEdits.read(reader) &&
          changeSummary.inlineCompletionTriggerKind !=
              InlineCompletionTriggerKind.Explicit) {
        transaction((ITransaction tx) {
          _source.clear(tx);
        });
        return null;
      }

      String reason = '';
      if (changeSummary.provider != null) {
        reason += 'providerOnDidChange';
      } else if (changeSummary.inlineCompletionTriggerKind ==
          InlineCompletionTriggerKind.Explicit) {
        reason += 'explicit';
      }
      if (changeSummary.changeReason.isNotEmpty) {
        reason += reason.isNotEmpty
            ? ':${changeSummary.changeReason}'
            : changeSummary.changeReason;
      }

      final TypingIntervalResult typingInterval = _typing.getTypingInterval();
      final InlineSuggestRequestInfo requestInfo = InlineSuggestRequestInfo(
        editorType: editorType,
        startTime: DateTime.now().millisecondsSinceEpoch,
        languageId: (textModel as dynamic).getLanguageId() as String,
        reason: reason,
        typingInterval: typingInterval.averageInterval.round(),
        typingIntervalCharacterCount: typingInterval.characterCount,
        availableProviders: <ProviderId>[],
        sku: sku.read(null),
      );

      InlineCompletionContextWithoutUuid context =
          InlineCompletionContextWithoutUuid(
        triggerKind: changeSummary.inlineCompletionTriggerKind,
        selectedSuggestionInfo: suggestItem?.toSelectedSuggestionInfo(),
        includeInlineCompletions: !changeSummary.onlyRequestInlineEdits,
        includeInlineEdits: _inlineEditsEnabled.read(reader),
        requestIssuedDateTime: requestInfo.startTime,
        earliestShownDateTime: requestInfo.startTime +
            (changeSummary.inlineCompletionTriggerKind ==
                        InlineCompletionTriggerKind.Explicit ||
                    inAcceptFlow.read(null)
                ? 0
                : _minShowDelay.read(null)),
        changeHint: changeSummary.changeHint,
      );

      if (context.triggerKind == InlineCompletionTriggerKind.Automatic &&
          changeSummary.textChange) {
        if ((textModel as dynamic).getAlternativeVersionId() ==
            _lastShownInlineCompletionInfo?.alternateTextModelVersionId) {
          // When undoing back to a version where an inline edit/completion was
          // shown, we want to show an inline edit (or completion) again if it
          // was originally an inline edit (or completion).
          final bool wasInlineEdit =
              _lastShownInlineCompletionInfo!.inlineCompletion.isInlineEdit;
          context = InlineCompletionContextWithoutUuid(
            triggerKind: context.triggerKind,
            selectedSuggestionInfo: context.selectedSuggestionInfo,
            userPrompt: context.userPrompt,
            includeInlineCompletions: !wasInlineEdit,
            includeInlineEdits: wasInlineEdit,
            requestIssuedDateTime: context.requestIssuedDateTime,
            earliestShownDateTime: context.earliestShownDateTime,
            changeHint: context.changeHint,
          );
        }
      }

      final InlineSuggestionItem? itemToPreserveCandidate =
          selectedInlineCompletion.read(null) as InlineSuggestionItem? ??
              _inlineSuggestionItems.read(null)?.inlineEdit;
      final InlineSuggestionItem? itemToPreserve =
          changeSummary.preserveCurrentCompletion ||
                  (itemToPreserveCandidate?.forwardStable ?? false)
              ? itemToPreserveCandidate
              : null;
      final IObservable<bool> userJumpedToActiveCompletion = _jumpedToId.map(
          (String? jumpedTo, IReader reader) =>
              jumpedTo != null &&
              jumpedTo ==
                  _inlineSuggestionItems.read(reader)?.inlineEdit?.semanticId);

      final List<InlineCompletionsProvider> providers;
      final String? providersLabel;
      if (changeSummary.provider != null) {
        providers = <InlineCompletionsProvider>[changeSummary.provider!];
        providersLabel = 'single:' +
            (changeSummary.provider!.providerId?.toString() ?? 'undefined');
      } else {
        final dynamic registry =
            (_languageFeaturesService as dynamic)?.inlineCompletionsProvider;
        providers = registry == null
            ? <InlineCompletionsProvider>[]
            : (registry
                    .all(_LanguageFeatureModelAdapter(textModel)) as List)
                .whereType<InlineCompletionsProvider>()
                .toList();
        providersLabel = null;
      }
      final List<InlineCompletionsProvider> availableProviders =
          getAvailableProviders(providers);
      requestInfo.availableProviders.addAll(
          availableProviders.map((InlineCompletionsProvider p) => p.providerId)
              .whereType<ProviderId>());

      return _source.fetch(
        availableProviders,
        providersLabel,
        context,
        itemToPreserve?.identity,
        changeSummary.shouldDebounce,
        userJumpedToActiveCompletion,
        requestInfo,
      );
    },
  );

  IObservable<SuggestItemInfo?> debugGetSelectedSuggestItem() =>
      _selectedSuggestItem;

  Map<String, Object?> getIndentationInfo(IReader reader) {
    bool startsWithIndentation = false;
    bool startsWithIndentationLessThanTabSize = true;
    final dynamic ghostText = primaryGhostText.read(reader);
    if (ghostText != null &&
        (ghostText.parts as List).isNotEmpty) {
      final GhostTextPart firstPart = (ghostText.parts as List)[0] as GhostTextPart;

      final int column = firstPart.column;
      final String firstLine = firstPart.lines[0].line;

      final int indentationEndColumn =
          (textModel as dynamic).getLineIndentColumn(ghostText.lineNumber) as int;
      final bool inIndentation = column <= indentationEndColumn;

      if (inIndentation) {
        int firstNonWsIdx = firstNonWhitespaceIndex(firstLine);
        if (firstNonWsIdx == -1) {
          firstNonWsIdx = firstLine.length - 1;
        }
        startsWithIndentation = firstNonWsIdx > 0;

        final int tabSize = ((textModel as dynamic).getOptions().tabSize) as int;
        final int visibleColumnIndentation =
            CursorColumns.visibleColumnFromColumn(
                firstLine, firstNonWsIdx + 1, tabSize);
        startsWithIndentationLessThanTabSize =
            visibleColumnIndentation < tabSize;
      }
    }
    return <String, Object?>{
      'startsWithIndentation': startsWithIndentation,
      'startsWithIndentationLessThanTabSize':
          startsWithIndentationLessThanTabSize,
    };
  }

  final Set<int> _preserveCurrentCompletionReasons = <int>{
    VersionIdChangeReason.Redo,
    VersionIdChangeReason.Undo,
    VersionIdChangeReason.AcceptWord,
  };

  int _getReason(Object? e) {
    final dynamic change = e;
    if (change != null && change.isUndoing == true) {
      return VersionIdChangeReason.Undo;
    }
    if (change != null && change.isRedoing == true) {
      return VersionIdChangeReason.Redo;
    }
    if (isAcceptingPartially) {
      return VersionIdChangeReason.AcceptWord;
    }
    return VersionIdChangeReason.Other;
  }

  late final IObservableSignal<Object?> dontRefetchSignal =
      observableSignal<Object?>(this);

  Future<void> trigger([ITransaction? tx, TriggerOptions? options]) async {
    final TriggerOptions o = options ?? TriggerOptions();
    subtransaction(tx, (ITransaction tx) {
      if (o.onlyFetchInlineEdits) {
        _onlyRequestInlineEditsSignal.trigger(tx, null);
      }
      if (o.noDelay) {
        _noDelaySignal.trigger(tx, null);
      }
      _isActive.set(true, tx, null);

      if (o.explicit) {
        _inAcceptFlow.set(true, tx, null);
        _forceUpdateExplicitlySignal.trigger(tx, null);
      }
      if (o.provider != null) {
        _fetchSpecificProviderSignal.trigger(
            tx, _FetchProviderChange(o.provider!, o.changeHint));
      }
    });
    await _fetchInlineCompletionsPromise.get();
  }

  Future<void> triggerExplicitly(
          [ITransaction? tx, bool onlyFetchInlineEdits = false]) =>
      trigger(tx, TriggerOptions(
          onlyFetchInlineEdits: onlyFetchInlineEdits, explicit: true));

  // TODO: This is not an ideal implementation of excludesGroupIds, however as
  // this is currently still behind proposed API and due to the time
  // constraints, we are using a simplified approach.
  List<InlineCompletionsProvider> getAvailableProviders(
      List<InlineCompletionsProvider> providers) {
    final Set<String> suppressedProviderGroupIds =
        _suppressedInlineCompletionGroupIds.get();
    final List<InlineCompletionsProvider> unsuppressedProviders =
        providers.where((InlineCompletionsProvider provider) {
      return !(provider.groupId != null &&
          suppressedProviderGroupIds.contains(provider.groupId));
    }).toList();

    final Set<String> excludedGroupIds = <String>{};
    for (final InlineCompletionsProvider provider in unsuppressedProviders) {
      final List<String>? excludes = provider.excludesGroupIds;
      if (excludes != null) {
        for (final String p in excludes) {
          excludedGroupIds.add(p);
        }
      }
    }

    final List<InlineCompletionsProvider> availableProviders =
        <InlineCompletionsProvider>[];
    for (final InlineCompletionsProvider provider in unsuppressedProviders) {
      if (provider.groupId != null &&
          excludedGroupIds.contains(provider.groupId)) {
        continue;
      }
      availableProviders.add(provider);
    }

    return availableProviders;
  }

  void stop([String stopReason = 'automatic', ITransaction? tx]) {
    subtransaction(tx, (ITransaction tx) {
      if (stopReason == 'explicitCancel') {
        final InlineSuggestionItem? inlineCompletion = state.get()?.inlineSuggestion;
        if (inlineCompletion != null) {
          inlineCompletion.reportEndOfLife(InlineCompletionEndOfLifeReason(
              kind: InlineCompletionEndOfLifeReasonKind.Rejected));
        }
      }

      _isActive.set(false, tx, null);
      _source.clear(tx);
    });
  }

  late final IObservable<_InlineSuggestionItems?> _inlineSuggestionItems =
      derivedOpts<_InlineSuggestionItems?>(
    DerivedOpts<_InlineSuggestionItems?>(owner: this),
    (IReader reader) {
      final InlineCompletionsState? c = _source.inlineCompletions.read(reader);
      if (c == null) {
        return null;
      }
      final Position cursorPosition = primaryPosition.read(reader);
      InlineEditItem? inlineEdit;
      final List<InlineCompletionItem> visibleCompletions =
          <InlineCompletionItem>[];
      for (final InlineSuggestionItem completion in c.inlineCompletions) {
        if (!completion.isInlineEdit) {
          final InlineCompletionItem item = completion as InlineCompletionItem;
          if (item.isVisible(textModel, cursorPosition)) {
            visibleCompletions.add(item);
          }
        } else {
          inlineEdit = completion as InlineEditItem;
        }
      }

      if (visibleCompletions.isNotEmpty) {
        // Don't show the inline edit if there is a visible completion.
        inlineEdit = null;
      }

      return _InlineSuggestionItems(visibleCompletions, inlineEdit);
    },
  );

  late final IObservable<List<InlineCompletionItem>> _inlineCompletionItems =
      derivedOpts<List<InlineCompletionItem>>(
    DerivedOpts<List<InlineCompletionItem>>(
      owner: this,
      equalsFn: arrayEqualsC<InlineCompletionItem>(),
    ),
    (IReader reader) =>
        _inlineSuggestionItems.read(reader)?.inlineCompletions ??
        const <InlineCompletionItem>[],
  );

  late final IObservable<int> selectedInlineCompletionIndex =
      derived<int, void>(this, (IReader reader) {
    final String? selectedInlineCompletionId =
        _selectedInlineCompletionId.read(reader);
    final List<InlineCompletionItem> filteredCompletions =
        _inlineCompletionItems.read(reader);
    final int idx = selectedInlineCompletionId == null
        ? -1
        : filteredCompletions.indexWhere((InlineCompletionItem v) =>
            v.semanticId == selectedInlineCompletionId);
    if (idx == -1) {
      // Reset the selection so that the selection does not jump back when it
      // appears again.
      _selectedInlineCompletionId.set(null, null, null);
      return 0;
    }
    return idx;
  });

  late final IObservable<InlineCompletionItem?> selectedInlineCompletion =
      derived<InlineCompletionItem?, void>(this, (IReader reader) {
    final List<InlineCompletionItem> filteredCompletions =
        _inlineCompletionItems.read(reader);
    final int idx = selectedInlineCompletionIndex.read(reader);
    return idx < filteredCompletions.length ? filteredCompletions[idx] : null;
  });

  late final IObservable<List<InlineCompletionCommand>> activeCommands =
      derivedOpts<List<InlineCompletionCommand>>(
    DerivedOpts<List<InlineCompletionCommand>>(
      owner: this,
      equalsFn: arrayEqualsC<InlineCompletionCommand>(),
    ),
    (IReader r) =>
        selectedInlineCompletion.read(r)?.source.inlineSuggestions.commands ??
        const <InlineCompletionCommand>[],
  );

  late final IObservable<int?> lastTriggerKind;

  late final IObservable<int?> inlineCompletionsCount =
      derived<int?, void>(this, (IReader reader) {
    if (lastTriggerKind.read(reader) == InlineCompletionTriggerKind.Explicit) {
      return _inlineCompletionItems.read(reader).length;
    } else {
      return null;
    }
  });

  late final IObservable<bool> _hasVisiblePeekWidgets =
      derived<bool, void>(this, (IReader reader) {
    return _editorObs.openedPeekWidgets.read(reader) > 0;
  });

  late final IObservable<bool> _shouldShowOnSuggestConflict =
      derived<bool, void>(this, (IReader reader) {
    final String showOnSuggestConflict = _showOnSuggestConflict.read(reader);
    if (showOnSuggestConflict != 'never') {
      final bool hasInlineCompletion =
          selectedInlineCompletion.read(reader) != null;
      if (hasInlineCompletion) {
        final SuggestItemInfo? item = _selectedSuggestItem.read(reader);
        if (item == null) {
          return false;
        }
        if (showOnSuggestConflict == 'whenSuggestListIsIncomplete') {
          return item.listIncomplete;
        }
        return true;
      }
    }
    return false;
  });

  late final IObservable<InlineCompletionsModelState?> state =
      derivedOpts<InlineCompletionsModelState?>(
    DerivedOpts<InlineCompletionsModelState?>(
      owner: this,
      equalsFn: (InlineCompletionsModelState? a, InlineCompletionsModelState? b) {
        if (a == null || b == null) {
          return identical(a, b);
        }

        if (a.kind == 'ghostText' && b.kind == 'ghostText') {
          return ghostTextsOrReplacementsEqual(a.ghostTexts, b.ghostTexts) &&
              identical(a.inlineSuggestion, b.inlineSuggestion) &&
              identical(a.suggestItem, b.suggestItem);
        } else if (a.kind == 'inlineEdit' && b.kind == 'inlineEdit') {
          return identical(a.inlineSuggestion, b.inlineSuggestion);
        }
        return false;
      },
    ),
    (IReader reader) {
      if (_suppressInSnippetMode.read(reader) && _isInSnippetMode.read(reader)) {
        return null;
      }

      final _InlineSuggestionItems? item = _inlineSuggestionItems.read(reader);
      final InlineEditItem? inlineEditResult = item?.inlineEdit;
      if (inlineEditResult != null) {
        if (_hasVisiblePeekWidgets.read(reader)) {
          return null;
        }
        final IObservable<bool> cursorAtInlineEdit =
            primaryPosition.map((Position cursorPos, IReader r) {
          final LineRange lineRange =
              LineRange.fromRangeInclusive(inlineEditResult.targetRange);
          return lineRange
              .addMargin(1, 1)
              .contains(cursorPos.lineNumber);
        });
        final InlineSuggestionAction? inlineEditAction =
            inlineEditResult.action;
        final StringEdit? stringEdit = inlineEditAction?.kind == 'edit'
            ? (inlineEditAction as IInlineSuggestionActionEdit).stringEdit
            : null;
        final List<TextReplacement> replacements = stringEdit != null
            ? TextEdit.fromStringEdit(
                    stringEdit, TextModelText(this.textModel))
                .replacements
            : <TextReplacement>[];

        URI? nextEditUri;
        final dynamic editCommand = inlineEditResult.command;
        final dynamic editArguments = editCommand == null
            ? null
            : (editCommand as dynamic).arguments;
        if ((editCommand != null &&
                ((editCommand as dynamic).id == 'vscode.open' ||
                    (editCommand as dynamic).id == '_workbench.open')) &&
            editArguments is List &&
            editArguments.isNotEmpty) {
          final Object? arg = editArguments[0];
          nextEditUri = arg is URI ? arg : URI.from(arg as UriComponents);
        }
        if (!inlineEditResult.originalTextRef
            .targets(_ValueReferenceModelAdapter(textModel))) {
          nextEditUri = inlineEditResult.originalTextRef.uri;
        }
        return InlineCompletionsModelState.inlineEdit(
          edits: replacements,
          inlineSuggestion: inlineEditResult,
          cursorAtInlineEdit: cursorAtInlineEdit,
          nextEditUri: nextEditUri,
        );
      }

      final SuggestItemInfo? suggestItem = _selectedSuggestItem.read(reader);
      if (!_shouldShowOnSuggestConflict.read(reader) && suggestItem != null) {
        final TextReplacement suggestCompletionEdit =
            singleTextRemoveCommonPrefix(
                suggestItem.getSingleTextEdit(),
                _SingleTextEditModelAdapter(textModel));
        final _AugmentedCompletion? augmentation =
            _computeAugmentation(suggestCompletionEdit, reader);

        final bool isSuggestionPreviewEnabled =
            _suggestPreviewEnabled.read(reader);
        if (!isSuggestionPreviewEnabled && augmentation == null) {
          return null;
        }

        final TextReplacement fullEdit =
            augmentation?.edit ?? suggestCompletionEdit;
        final int fullEditPreviewLength = augmentation != null
            ? augmentation.edit.text.length -
                suggestCompletionEdit.text.length
            : 0;

        final String mode = _suggestPreviewMode.read(reader);
        final List<Position> positions = _positions.read(reader);
        final List<TextReplacement> allPotentialEdits = <TextReplacement>[
          fullEdit,
          ...getSecondaryEdits(textModel, positions, fullEdit)
              .whereType<TextReplacement>(),
        ];
        final List<_EditAndGhostText> validEditsAndGhostTexts =
            <_EditAndGhostText>[];
        for (int idx = 0; idx < allPotentialEdits.length; idx++) {
          final TextReplacement edit = allPotentialEdits[idx];
          final GhostText? ghostText = computeGhostText(
              edit,
              _SingleTextEditModelAdapter(textModel),
              mode,
              positions[idx],
              fullEditPreviewLength);
          if (ghostText != null) {
            validEditsAndGhostTexts.add(_EditAndGhostText(edit, ghostText));
          }
        }
        final List<TextReplacement> edits = validEditsAndGhostTexts
            .map((_EditAndGhostText v) => v.edit)
            .toList();
        final List<GhostTextOrReplacement> ghostTexts =
            validEditsAndGhostTexts
                .map((_EditAndGhostText v) =>
                    v.ghostText as GhostTextOrReplacement)
                .toList();
        final GhostTextOrReplacement primaryGhostText =
            ghostTexts.isNotEmpty
                ? ghostTexts[0]
                : GhostText(
                    fullEdit.range.endLineNumber, const <GhostTextPart>[]);
        return InlineCompletionsModelState.ghostText(
          edits: edits,
          primaryGhostText: primaryGhostText,
          ghostTexts: ghostTexts,
          inlineSuggestion: augmentation?.completion,
          suggestItem: suggestItem,
        );
      } else {
        if (!_isActive.read(reader)) {
          return null;
        }
        final InlineCompletionItem? inlineSuggestion =
            selectedInlineCompletion.read(reader);
        if (inlineSuggestion == null) {
          return null;
        }

        final TextReplacement replacement =
            inlineSuggestion.getSingleTextEdit();
        final String mode = _inlineSuggestMode.read(reader);
        final List<Position> positions = _positions.read(reader);
        final List<TextReplacement> allPotentialEdits = <TextReplacement>[
          replacement,
          ...getSecondaryEdits(textModel, positions, replacement)
              .whereType<TextReplacement>(),
        ];
        final List<_EditAndGhostText> validEditsAndGhostTexts =
            <_EditAndGhostText>[];
        for (int idx = 0; idx < allPotentialEdits.length; idx++) {
          final TextReplacement edit = allPotentialEdits[idx];
          final GhostText? ghostText = computeGhostText(
              edit,
              _SingleTextEditModelAdapter(textModel),
              mode,
              positions[idx],
              0);
          if (ghostText != null) {
            validEditsAndGhostTexts.add(_EditAndGhostText(edit, ghostText));
          }
        }
        final List<TextReplacement> edits = validEditsAndGhostTexts
            .map((_EditAndGhostText v) => v.edit)
            .toList();
        final List<GhostTextOrReplacement> ghostTexts =
            validEditsAndGhostTexts
                .map((_EditAndGhostText v) =>
                    v.ghostText as GhostTextOrReplacement)
                .toList();
        if (ghostTexts.isEmpty) {
          return null;
        }
        return InlineCompletionsModelState.ghostText(
          edits: edits,
          primaryGhostText: ghostTexts[0],
          ghostTexts: ghostTexts,
          inlineSuggestion: inlineSuggestion,
          suggestItem: null,
        );
      }
    },
  );

  late final IObservable<String> status =
      derived<String, void>(this, (IReader reader) {
    if (_source.loading.read(reader)) {
      return 'loading';
    }
    final InlineCompletionsModelState? s = state.read(reader);
    if (s?.kind == 'ghostText') {
      return 'ghostText';
    }
    if (s?.kind == 'inlineEdit') {
      return 'inlineEdit';
    }
    return 'noSuggestion';
  });

  late final IObservable<InlineCompletionsModelState?> inlineCompletionState =
      derived<InlineCompletionsModelState?, void>(this, (IReader reader) {
    final InlineCompletionsModelState? s = state.read(reader);
    if (s == null || s.kind != 'ghostText') {
      return null;
    }
    if (_editorObs.inComposition.read(reader)) {
      return null;
    }
    return s;
  });

  late final IObservable<InlineCompletionsModelState?> inlineEditState =
      derived<InlineCompletionsModelState?, void>(this, (IReader reader) {
    final InlineCompletionsModelState? s = state.read(reader);
    if (s == null || s.kind != 'inlineEdit') {
      return null;
    }
    return s;
  });

  late final IObservable<bool> inlineEditAvailable =
      derived<bool, void>(this, (IReader reader) {
    final InlineCompletionsModelState? s = inlineEditState.read(reader);
    return s != null;
  });

  late final IObservable<Object?> warning =
      derived<Object?, void>(this, (IReader reader) {
    return inlineCompletionState
        .read(reader)?.inlineSuggestion?.warning;
  });

  late final IObservable<List<GhostTextOrReplacement>?> ghostTexts =
      derivedOpts<List<GhostTextOrReplacement>?>(
    DerivedOpts<List<GhostTextOrReplacement>?>(
      owner: this,
      equalsFn: ghostTextsOrReplacementsEqual,
    ),
    (IReader reader) {
      final InlineCompletionsModelState? v =
          inlineCompletionState.read(reader);
      if (v == null) {
        return null;
      }
      return v.ghostTexts;
    },
  );

  late final IObservable<GhostTextOrReplacement?> primaryGhostText =
      derivedOpts<GhostTextOrReplacement?>(
    DerivedOpts<GhostTextOrReplacement?>(
      owner: this,
      equalsFn: ghostTextOrReplacementEquals,
    ),
    (IReader reader) {
      final InlineCompletionsModelState? v =
          inlineCompletionState.read(reader);
      if (v == null) {
        return null;
      }
      return v.primaryGhostText;
    },
  );

  late final IObservable<bool> showCollapsed =
      derived<bool, void>(this, (IReader reader) {
    final InlineCompletionsModelState? currentState = state.read(reader);
    if (currentState == null || currentState.kind != 'inlineEdit') {
      return false;
    }

    final InlineEditItem inlineSuggestion =
        currentState.inlineSuggestion as InlineEditItem;
    if (inlineSuggestion.hint != null ||
        inlineSuggestion.action?.kind == 'jumpTo') {
      return false;
    }

    final bool isCurrentModelVersion =
        inlineSuggestion.updatedEditModelVersion ==
            (_textModelVersionId.read(reader));
    return (_inlineEditsShowCollapsedEnabled.read(reader) ||
            !isCurrentModelVersion) &&
        _jumpedToId.read(reader) != inlineSuggestion.semanticId &&
        !_inAcceptFlow.read(reader);
  });

  late final IObservable<bool> _tabShouldIndent =
      derived<bool, void>(this, (IReader reader) {
    if (_inAcceptFlow.read(reader)) {
      return false;
    }

    bool isMultiLine(Range range) =>
        range.startLineNumber != range.endLineNumber;

    Range getNonIndentationRange(dynamic model, int lineNumber) {
      final int columnStart =
          model.getLineIndentColumn(lineNumber) as int;
      final int lastNonWsColumn =
          model.getLineLastNonWhitespaceColumn(lineNumber) as int;
      final int columnEnd =
          lastNonWsColumn > columnStart ? lastNonWsColumn : columnStart;
      return Range(lineNumber, columnStart, lineNumber, columnEnd);
    }

    final List<Selection>? selections =
        _editorObs.selections.read(reader);
    return selections?.any((Selection s) {
          if (s.isEmpty()) {
            return (textModel as dynamic)
                    .getLineLength(s.startLineNumber) ==
                0;
          } else {
            return isMultiLine(s) ||
                s.containsRange(
                    getNonIndentationRange(textModel, s.startLineNumber));
          }
        }) ??
        false;
  });

  late final IObservable<bool> tabShouldJumpToInlineEdit =
      derived<bool, void>(this, (IReader reader) {
    if (_tabShouldIndent.read(reader)) {
      return false;
    }

    final InlineCompletionsModelState? s = inlineEditState.read(reader);
    if (s == null) {
      return false;
    }

    if (s.inlineSuggestion!.action?.kind == 'jumpTo') {
      return true;
    }

    if (showCollapsed.read(reader)) {
      return true;
    }

    if (_inAcceptFlow.read(reader) && _appearedInsideViewport.read(reader)) {
      return false;
    }

    return !s.cursorAtInlineEdit!.read(reader);
  });

  late final IObservable<bool> tabShouldAcceptInlineEdit =
      derived<bool, void>(this, (IReader reader) {
    final InlineCompletionsModelState? s = inlineEditState.read(reader);
    if (s == null) {
      return false;
    }
    if (s.inlineSuggestion!.action?.kind == 'jumpTo') {
      return false;
    }
    if (showCollapsed.read(reader)) {
      return false;
    }
    if (_tabShouldIndent.read(reader)) {
      return false;
    }
    if (_inAcceptFlow.read(reader) && _appearedInsideViewport.read(reader)) {
      return true;
    }
    if (s.inlineSuggestion!.targetRange.startLineNumber ==
        _editorObs.cursorLineNumber.read(reader)) {
      return true;
    }
    if (_jumpedToId.read(reader) == s.inlineSuggestion!.semanticId) {
      return true;
    }

    return s.cursorAtInlineEdit!.read(reader);
  });

  late final bool isInDiffEditor;

  late final String editorType;

  late final ISettableObservable<String?, Object?> _jumpedToId =
      observableValue<String?, Object?>(this, null);
  late final ISettableObservable<bool, Object?> _inAcceptFlow =
      observableValue<bool, Object?>(this, false);
  late final IObservable<bool> inAcceptFlow = _inAcceptFlow;

  Future<void> _deltaSelectedInlineCompletionIndex(int delta) async {
    await triggerExplicitly();

    final List<InlineCompletionItem> completions =
        _inlineCompletionItems.get();
    if (completions.isNotEmpty) {
      final int newIdx = (selectedInlineCompletionIndex.get() +
              delta +
              completions.length) %
          completions.length;
      _selectedInlineCompletionId.set(completions[newIdx].semanticId, null, null);
    } else {
      _selectedInlineCompletionId.set(null, null, null);
    }
  }

  Future<void> next() => _deltaSelectedInlineCompletionIndex(1);

  Future<void> previous() => _deltaSelectedInlineCompletionIndex(-1);

  TextModelEditSource _getMetadata(InlineSuggestionItem completion,
      String languageId, [String? type]) {
    final ProviderId? providerId = completion.source.provider.providerId;
    if (type != null) {
      return EditSources.inlineCompletionPartialAccept(
        nes: completion.isInlineEdit,
        requestUuid: completion.requestUuid,
        providerId: providerId,
        languageId: languageId,
        type: type,
        correlationId: completion.getSourceCompletion().correlationId,
      );
    } else {
      return EditSources.inlineCompletionAccept(
        nes: completion.isInlineEdit,
        requestUuid: completion.requestUuid,
        correlationId: completion.getSourceCompletion().correlationId,
        providerId: providerId,
        languageId: languageId,
      );
    }
  }

  Future<void> accept([dynamic editor, bool alternativeAction = false]) async {
    final dynamic ed = editor ?? _editor;
    if (!identical(ed.getModel(), textModel)) {
      throw BugIndicatingError();
    }

    final InlineSuggestionItem completion;
    bool isNextEditUri = false;
    final InlineCompletionsModelState? currentState = state.get();
    if (currentState != null && currentState.kind == 'ghostText') {
      if ((currentState.primaryGhostText as dynamic).isEmpty() == true ||
          currentState.inlineSuggestion == null) {
        return;
      }
      completion = currentState.inlineSuggestion!;
    } else if (currentState != null && currentState.kind == 'inlineEdit') {
      completion = currentState.inlineSuggestion!;
      isNextEditUri = currentState.nextEditUri != null;
    } else {
      return;
    }

    // Make sure the completion list will not be disposed before the text
    // change is sent.
    completion.addRef();

    try {
      bool followUpTrigger = false;
      ed.pushUndoStop();

      if (!completion.originalTextRef
          .targets(_ValueReferenceModelAdapter(textModel))) {
        // The edit targets a different document, open it and transplant the
        // completion.
        final dynamic targetEditor = _codeEditorService == null
            ? null
            : await (_codeEditorService as dynamic).openCodeEditor(
                <String, Object?>{
                  'resource': completion.originalTextRef.uri,
                },
                _editor);
        if (targetEditor != null) {
          final Object? controller =
              getInlineCompletionsController(targetEditor);
          final Object? m =
              controller == null ? null : (controller as dynamic).model.get();
          targetEditor.focus();
          if (m != null) {
            (m as dynamic).transplantCompletion(completion);
          }
          targetEditor.revealLineInCenter(completion.targetRange.startLineNumber);
        }
      } else if (isNextEditUri) {
        // Do nothing.
      } else if (completion.action?.kind == 'edit') {
        final IInlineSuggestionActionEdit action =
            completion.action as IInlineSuggestionActionEdit;
        if (alternativeAction && action.alternativeAction != null) {
          followUpTrigger = true;
          final dynamic altCommand = action.alternativeAction!.command;
          await (_commandService as dynamic)
              .executeCommand(altCommand.id as String,
                  (altCommand.arguments as List<Object?>?) ?? <Object?>[])
              .then((Object? _) => null, onUnexpectedExternalError);
        } else if (action.snippetInfo != null) {
          final TextReplacement mainEdit =
              TextReplacement.delete(action.textReplacement.range);
          final List<TextReplacement> additionalEdits = (completion as InlineCompletionItem)
              .additionalTextEdits
              .map((Object e) => TextReplacement(
                  Range.lift((e as dynamic).range as Range)!,
                  ((e as dynamic).text as String?) ?? ''))
              .toList();
          final TextEdit edit = TextEdit.fromParallelReplacementsUnsorted(
              <TextReplacement>[mainEdit, ...additionalEdits]);
          ed.edit(edit,
              _getMetadata(completion, (textModel as dynamic).getLanguageId() as String));

          ed.setPosition(action.snippetInfo!.range.getStartPosition(),
              'inlineCompletionAccept');
          SnippetController2.get(ed)?.insert(action.snippetInfo!.snippet,
              ISnippetInsertOptionsPartial(undoStopBefore: false));
        } else {
          final List<TextReplacement> edits = currentState.edits;

          // The cursor should move to the end of the edit, not the end of the
          // range provided by the extension.
          List<TextReplacement> minimalEdits = edits;
          if (currentState.kind == 'ghostText') {
            minimalEdits =
                removeTextReplacementCommonSuffixPrefix(
                    edits, _InlineUtilsModelAdapter(textModel));
          }
          final List<Selection> selections = getEndPositionsAfterApplying(minimalEdits)
              .map(Selection.fromPositions)
              .toList();

          final List<TextReplacement> additionalEdits = (completion as InlineCompletionItem)
              .additionalTextEdits
              .map((Object e) => TextReplacement(
                  Range.lift((e as dynamic).range as Range)!,
                  ((e as dynamic).text as String?) ?? ''))
              .toList();
          final TextEdit edit = TextEdit.fromParallelReplacementsUnsorted(
              <TextReplacement>[...edits, ...additionalEdits]);

          ed.edit(edit,
              _getMetadata(completion, (textModel as dynamic).getLanguageId() as String));

          if (completion.hint == null) {
            ed.setSelections(
                currentState.kind == 'inlineEdit'
                    ? selections.sublist(selections.length - 1)
                    : selections,
                'inlineCompletionAccept');
          }

          if (currentState.kind == 'inlineEdit' &&
              !(_accessibilityService?.isMotionReduced() as bool? ?? false)) {
            register(FadeoutDecoration(ed, edit.getNewRanges()));
          }
        }
      }

      _onDidAccept.fire(null);

      // Reset before invoking the command, as the command might cause a follow
      // up trigger (which we don't want to reset).
      stop();

      if (completion.command != null) {
        final dynamic command = completion.command;
        await (_commandService as dynamic)
            .executeCommand(command.id as String,
                (command.arguments as List<Object?>?) ?? <Object?>[])
            .then((Object? _) => null, onUnexpectedExternalError);
      }

      // TODO: how can we make alternative actions to retrigger?
      if (followUpTrigger) {
        trigger();
      }

      completion.reportEndOfLife(InlineCompletionEndOfLifeReason(
          kind: InlineCompletionEndOfLifeReasonKind.Accepted,
          alternativeAction: alternativeAction));
    } finally {
      completion.removeRef();
      _inAcceptFlow.set(true, null, null);
      _lastAcceptedInlineCompletionInfo = _AcceptedInfo(
          (textModel as dynamic).getVersionId() as int, completion);
    }
  }

  Future<void> acceptNextWord() async {
    await _acceptNext(_editor, 'word', (Position pos, String text) {
      final String langId = (textModel as dynamic)
          .getLanguageIdAtPosition(pos.lineNumber, pos.column) as String;
      final dynamic config =
          (_languageConfigurationService as dynamic).getLanguageConfiguration(langId);
      final RegExp wordDefinition = (config as dynamic).wordDefinition as RegExp;
      final RegExp wordRegExp = RegExp(wordDefinition.pattern,
          caseSensitive: wordDefinition.isCaseSensitive,
          multiLine: wordDefinition.isMultiLine);

      final RegExpMatch? m1 = wordRegExp.firstMatch(text);
      int acceptUntilIndexExclusive = 0;
      if (m1 != null) {
        if (m1.start == 0) {
          acceptUntilIndexExclusive = m1.group(0)!.length;
        } else {
          acceptUntilIndexExclusive = m1.start;
        }
      } else {
        acceptUntilIndexExclusive = text.length;
      }

      final RegExp wsRegExp = RegExp(r'\s+');
      final RegExpMatch? m2 = wsRegExp.firstMatch(text);
      if (m2 != null) {
        if (m2.start + m2.group(0)!.length < acceptUntilIndexExclusive) {
          acceptUntilIndexExclusive = m2.start + m2.group(0)!.length;
        }
      }
      return acceptUntilIndexExclusive;
    }, PartialAcceptTriggerKind.Word);
  }

  Future<void> acceptNextLine() async {
    await _acceptNext(_editor, 'line', (Position pos, String text) {
      final RegExpMatch? m = RegExp('\n').firstMatch(text);
      if (m != null) {
        return m.start + 1;
      }
      return text.length;
    }, PartialAcceptTriggerKind.Line);
  }

  Future<void> _acceptNext(
    dynamic editor,
    String type,
    int Function(Position position, String text) getAcceptUntilIndex,
    int kind,
  ) async {
    final dynamic ed = editor;
    if (!identical(ed.getModel(), textModel)) {
      throw BugIndicatingError();
    }

    final InlineCompletionsModelState? currentState = inlineCompletionState.get();
    if (currentState == null ||
        (currentState.primaryGhostText as dynamic).isEmpty() == true ||
        currentState.inlineSuggestion == null) {
      return;
    }
    final dynamic ghostText = currentState.primaryGhostText!;
    final InlineCompletionItem completion =
        currentState.inlineSuggestion! as InlineCompletionItem;

    if (completion.snippetInfo != null) {
      // not in WYSIWYG mode, partial commit might change completion, thus it
      // is not supported.
      await accept(editor);
      return;
    }

    final GhostTextPart firstPart = (ghostText.parts as List)[0] as GhostTextPart;
    final Position ghostTextPos =
        Position(ghostText.lineNumber as int, firstPart.column);
    final String ghostTextVal = firstPart.text;
    final int acceptUntilIndexExclusive =
        getAcceptUntilIndex(ghostTextPos, ghostTextVal);
    if (acceptUntilIndexExclusive == ghostTextVal.length &&
        (ghostText.parts as List).length == 1) {
      accept(editor);
      return;
    }
    final String partialGhostTextVal =
        ghostTextVal.substring(0, acceptUntilIndexExclusive);

    final List<Position> positions = _positions.get();
    final Position cursorPosition = positions[0];

    // Executing the edit might free the completion, so we have to hold a
    // reference on it.
    completion.addRef();
    try {
      _isAcceptingPartially = true;
      try {
        ed.pushUndoStop();
        final Range replaceRange =
            Range.fromPositions(cursorPosition, end: ghostTextPos);
        final String newText =
            (ed.getModel() as dynamic).getValueInRange(replaceRange) as String;
        final TextReplacement primaryEdit =
            TextReplacement(replaceRange, newText + partialGhostTextVal);
        final List<TextReplacement> edits = <TextReplacement>[
          primaryEdit,
          ...getSecondaryEdits(textModel, positions, primaryEdit)
              .whereType<TextReplacement>(),
        ];
        final List<Selection> selections =
            getEndPositionsAfterApplying(edits)
                .map(Selection.fromPositions)
                .toList();

        ed.edit(
            TextEdit.fromParallelReplacementsUnsorted(edits),
            _getMetadata(completion,
                (textModel as dynamic).getLanguageId() as String, type));
        ed.setSelections(selections, 'inlineCompletionPartialAccept');
        ed.revealPositionInCenterIfOutsideViewport(
            ed.getPosition() as Position, ScrollType.Smooth);
      } finally {
        _isAcceptingPartially = false;
      }

      final Range acceptedRange = Range.fromPositions(
          completion.editRange.getStartPosition(),
          end: TextLength.ofText(partialGhostTextVal)
              .addToPosition(ghostTextPos));
      // This assumes that the inline completion and the model use the same EOL
      // style.
      final String text = (ed.getModel() as dynamic).getValueInRange(
          acceptedRange, EndOfLinePreference.LF) as String;
      final int acceptedLength = text.length;
      completion.reportPartialAccept(
        acceptedLength,
        PartialAcceptInfo(kind: kind, acceptedLength: acceptedLength),
        PartialAcceptance(
          characters: acceptUntilIndexExclusive,
          ratio: acceptUntilIndexExclusive / ghostTextVal.length,
          count: 1,
        ),
      );
    } finally {
      completion.removeRef();
    }
  }

  void handleSuggestAccepted(SuggestItemInfo item) {
    final TextReplacement itemEdit = singleTextRemoveCommonPrefix(
        item.getSingleTextEdit(), _SingleTextEditModelAdapter(textModel));
    final _AugmentedCompletion? augmentedCompletion =
        _computeAugmentation(itemEdit, null);
    if (augmentedCompletion == null) {
      return;
    }

    // This assumes that the inline completion and the model use the same EOL
    // style.
    final int alreadyAcceptedLength = ((textModel as dynamic).getValueInRange(
        augmentedCompletion.completion.editRange,
        EndOfLinePreference.LF) as String)
        .length;
    final int acceptedLength = alreadyAcceptedLength + itemEdit.text.length;

    augmentedCompletion.completion.reportPartialAccept(
      itemEdit.text.length,
      PartialAcceptInfo(
        kind: PartialAcceptTriggerKind.Suggest,
        acceptedLength: acceptedLength,
      ),
      PartialAcceptance(
        characters: itemEdit.text.length,
        count: 1,
        ratio: 1,
      ),
    );
  }

  Repro extractReproSample() {
    final String value = (textModel as dynamic).getValue() as String;
    final InlineSuggestionItem? item = state.get()?.inlineSuggestion;
    return Repro(
      documentValue: value,
      inlineCompletion:
          item == null ? null : item.getSourceCompletion(),
    );
  }

  void jump() {
    final InlineCompletionsModelState? s = inlineEditState.get();
    if (s == null) {
      return;
    }

    final InlineSuggestionItem suggestion = s.inlineSuggestion!;

    if (!suggestion.originalTextRef
        .targets(_ValueReferenceModelAdapter(textModel))) {
      accept(_editor);
      return;
    }

    suggestion.addRef();
    try {
      transaction((ITransaction tx) {
        if (suggestion.action?.kind == 'jumpTo') {
          stop('automatic', tx);
          suggestion.reportEndOfLife(InlineCompletionEndOfLifeReason(
              kind: InlineCompletionEndOfLifeReasonKind.Accepted,
              alternativeAction: false));
        }

        _jumpedToId.set(s.inlineSuggestion!.semanticId, tx, null);
        dontRefetchSignal.trigger(tx, null);
        final Range targetRange = s.inlineSuggestion!.targetRange;
        final Position targetPosition = targetRange.getStartPosition();
        (_editor as dynamic)
            .setPosition(targetPosition, 'inlineCompletions.jump');

        // TODO: consider using view information to reveal it.
        final bool isSingleLineChange =
            targetRange.isSingleLine() &&
                (s.inlineSuggestion!.hint != null ||
                    (s.inlineSuggestion!.action?.kind == 'edit' &&
                        !(s.inlineSuggestion!.action as IInlineSuggestionActionEdit)
                            .textReplacement
                            .text
                            .contains('\n')));
        if (isSingleLineChange ||
            s.inlineSuggestion!.action?.kind == 'jumpTo') {
          (_editor as dynamic).revealPosition(targetPosition, ScrollType.Smooth);
        } else {
          final Range revealRange = Range(
              targetRange.startLineNumber - 1,
              1,
              targetRange.endLineNumber + 1,
              1);
          (_editor as dynamic).revealRange(revealRange, ScrollType.Smooth);
        }

        s.inlineSuggestion!.identity.setJumpTo(tx);

        (_editor as dynamic).focus();
      });
    } finally {
      suggestion.removeRef();
    }
  }

  Future<void> handleInlineSuggestionShown(
    InlineSuggestionItem inlineCompletion,
    String viewKind,
    InlineCompletionViewData viewData,
    int timeWhenShown,
  ) async {
    inlineCompletion.reportInlineEditShown(
        _commandService, viewKind, viewData, textModel, timeWhenShown);
  }

  /// Transplants an inline completion from another model to this one.
  /// Used for cross-file inline edits.
  void transplantCompletion(InlineSuggestionItem item) {
    // No explicit addRef needed: `seedWithCompletion` creates a new
    // `InlineCompletionsState` which calls `addRef` on every item it holds and
    // pairs it with `removeRef` in dispose.
    transaction((ITransaction tx) {
      _source.seedWithCompletion(item, tx);
      _isActive.set(true, tx, null);
      _inAcceptFlow.set(true, tx, null);
      dontRefetchSignal.trigger(tx, null);
    });
  }

  _AugmentedCompletion? _computeAugmentation(
      TextReplacement suggestCompletion, IReader? reader) {
    final InlineCompletionsState? suggestWidgetInlineCompletions =
        _source.suggestWidgetInlineCompletions.read(reader);
    final List<InlineCompletionItem> candidateInlineCompletions =
        suggestWidgetInlineCompletions != null
            ? suggestWidgetInlineCompletions.inlineCompletions
                .whereType<InlineCompletionItem>()
                .where((InlineCompletionItem c) => !c.isInlineEdit)
                .toList()
            : <InlineCompletionItem>[
                if (selectedInlineCompletion.read(reader) != null)
                  selectedInlineCompletion.read(reader)!,
              ];

    return mapFindFirst<InlineCompletionItem, _AugmentedCompletion>(
        candidateInlineCompletions, (InlineCompletionItem completion) {
      TextReplacement r = completion.getSingleTextEdit();
      r = singleTextRemoveCommonPrefix(
        r,
        _SingleTextEditModelAdapter(textModel),
        Range.fromPositions(r.range.getStartPosition(),
            end: suggestCompletion.range.getEndPosition()),
      );
      return singleTextEditAugments(r, suggestCompletion)
          ? _AugmentedCompletion(completion, r)
          : null;
    });
  }
}

/// 1:1: `interface Repro`.
class Repro {
  Repro({required this.documentValue, this.inlineCompletion});

  final String documentValue;
  final InlineCompletion? inlineCompletion;
}

/// 1:1: `export function getSecondaryEdits(textModel, positions, primaryTextRepl)`.
List<TextReplacement?> getSecondaryEdits(dynamic textModel,
    List<Position> positions, TextReplacement primaryTextRepl) {
  if (positions.length == 1) {
    // No secondary cursor positions
    return <TextReplacement?>[];
  }
  final TextModelText text = TextModelText(textModel);
  final dynamic textTransformer = text.getTransformer();
  final int primaryOffset =
      textTransformer.getOffset(positions[0]) as int;
  final List<int> secondaryOffsets = positions
      .sublist(1)
      .map((Position pos) => textTransformer.getOffset(pos) as int)
      .toList();

  primaryTextRepl = primaryTextRepl.removeCommonPrefixAndSuffix(text);
  final StringReplacement primaryStringRepl =
      textTransformer.getStringReplacement(primaryTextRepl)
          as StringReplacement;

  final int deltaFromOffsetToRangeStart =
      primaryStringRepl.replaceRange.start - primaryOffset;
  final OffsetRange primaryContextRange = primaryStringRepl.replaceRange
      .join(OffsetRange.emptyAt(primaryOffset));
  final String primaryContextValue = text.getValueOfOffsetRange(primaryContextRange);

  final List<TextReplacement> replacements = <TextReplacement>[];
  for (final int secondaryOffset in secondaryOffsets) {
    final int newRangeStart = secondaryOffset + deltaFromOffsetToRangeStart;
    final int newRangeEnd = newRangeStart + primaryStringRepl.replaceRange.length;
    final OffsetRange range = OffsetRange(newRangeStart, newRangeEnd);

    final OffsetRange contextRange =
        range.join(OffsetRange.emptyAt(secondaryOffset));
    final String contextValue = text.getValueOfOffsetRange(contextRange);
    if (contextValue != primaryContextValue) {
      continue;
    }

    final StringReplacement stringRepl =
        StringReplacement(range, primaryStringRepl.newText);
    final TextReplacement repl =
        textTransformer.getTextReplacement(stringRepl) as TextReplacement;
    replacements.add(repl);
  }

  return replacements;
}

/// 1:1: `export function isSuggestionInViewport(editor, suggestion, reader?)`.
bool isSuggestionInViewport(Object editor, InlineSuggestionItem suggestion,
    [IReader? reader]) {
  final Range targetRange = suggestion.targetRange;

  // TODO make getVisibleRanges reactive!
  observableCodeEditor(editor as ICodeEditorForObservableCodeEditor)
      .scrollTop
      .read(reader);
  final dynamic ed = editor;
  final List<Range> visibleRanges =
      (ed.getVisibleRanges() as List).cast<Range>();

  if (visibleRanges.length < 1) {
    return false;
  }

  final Range viewportRange = Range(
    visibleRanges[0].startLineNumber,
    visibleRanges[0].startColumn,
    visibleRanges[visibleRanges.length - 1].endLineNumber,
    visibleRanges[visibleRanges.length - 1].endColumn,
  );
  return viewportRange.containsRange(targetRange);
}

/// JS truthiness (`account?.entitlementsData?.x && ...`).
bool _truthy(Object? value) =>
    value != null && value != false && value != '' && value != 0;

/// 1:1: `function skuFromAccount(account)`.
InlineSuggestSku? skuFromAccount(IDefaultAccount? account) {
  final dynamic a = account;
  final dynamic entitlements = a?.entitlementsData;
  if (entitlements != null &&
      _truthy(entitlements.access_type_sku) &&
      _truthy(entitlements.copilot_plan)) {
    return InlineSuggestSku(
      type: entitlements.access_type_sku as String,
      plan: entitlements.copilot_plan as String,
    );
  }
  return null;
}

/// 1:1: `class DisposableCallback<T>`.
class DisposableCallback<T> implements IDisposable {
  DisposableCallback(this._cb);

  void Function(T e)? _cb;

  @override
  void dispose() {
    _cb = null;
  }

  void Function(T e) get handler => (T val) {
        _cb?.call(val);
      };
}

/// 1:1: `function createDisposableCb(cb, store)`.
void Function(T e) createDisposableCb<T>(
    void Function(T e) cb, DisposableStore store) {
  final DisposableCallback<T> dcb = DisposableCallback<T>(cb);
  store.add(dcb);
  return dcb.handler;
}

/// 1:1: `class FadeoutDecoration extends Disposable`.
class FadeoutDecoration extends Disposable {
  FadeoutDecoration(Object editor, List<Range> ranges, [void Function()? onDispose]) {
    if (onDispose != null) {
      register(toDisposable(onDispose));
    }

    register(observableCodeEditor(editor as ICodeEditorForObservableCodeEditor)
        .setDecorations(constObservable(ranges.map<Object?>((Range range) {
      return <String, Object?>{
        'range': range,
        'options': <String, Object?>{
          'description': 'animation',
          'className': 'edits-fadeout-decoration',
          'zIndex': 1,
        },
      };
    }).toList())));

    final ObservableAnimatedValue<AnimatedValue> val =
        ObservableAnimatedValue<AnimatedValue>(
            AnimatedValue.startNow(1, 0, 1000, easeOutCubic));

    register(autorun((dynamic reader) {
      final num opacity = val.getValue(reader);
      (editor as dynamic)
          .getContainerDomNode()
          .style
          .setProperty('--animation-opacity', opacity.toString());
      if (val.isFinished(reader)) {
        dispose();
      }
    }));
  }
}

/// 1:1: the inline `changeTracker` of `_didUndoInlineEdits`.
class _DidUndoChangeTracker
    implements IChangeTracker<_DidUndoChangeSummary> {
  _DidUndoChangeTracker(this._model);

  final InlineCompletionsModel _model;

  @override
  _DidUndoChangeSummary createChangeSummary(
          _DidUndoChangeSummary? previousChangeSummary) =>
      _DidUndoChangeSummary();

  @override
  bool handleChange(
      IChangeContext ctx, _DidUndoChangeSummary changeSummary) {
    final dynamic change = ctx.change;
    changeSummary.didUndo = ctx.didChange(_model._textModelVersionId) &&
        change?.isUndoing == true;
    return true;
  }

  @override
  void beforeUpdate(IReader reader, _DidUndoChangeSummary change) {}
}

/// 1:1: the inline `changeTracker` of `_fetchInlineCompletionsPromise`.
class _FetchChangeTracker implements IChangeTracker<_FetchChangeSummary> {
  _FetchChangeTracker(this._model);

  final InlineCompletionsModel _model;

  @override
  _FetchChangeSummary createChangeSummary(
          _FetchChangeSummary? previousChangeSummary) =>
      _FetchChangeSummary();

  @override
  bool handleChange(IChangeContext ctx, _FetchChangeSummary changeSummary) {
    final dynamic change = ctx.change;
    if (ctx.didChange(_model._textModelVersionId)) {
      final int reason = _model._getReason(change);
      if (_model._preserveCurrentCompletionReasons.contains(reason)) {
        changeSummary.preserveCurrentCompletion = true;
      }
      final dynamic detailedReasons = change?.detailedReasons;
      final List<dynamic> reasons =
          detailedReasons is List ? detailedReasons : <dynamic>[];
      changeSummary.changeReason = reasons.isNotEmpty
          ? (reasons[0] as dynamic).getType() as String
          : '';
      changeSummary.textChange = true;
    } else if (ctx.didChange(_model._forceUpdateExplicitlySignal)) {
      changeSummary.preserveCurrentCompletion = true;
      changeSummary.inlineCompletionTriggerKind =
          InlineCompletionTriggerKind.Explicit;
    } else if (ctx.didChange(_model.dontRefetchSignal)) {
      changeSummary.dontRefetch = true;
    } else if (ctx.didChange(_model._onlyRequestInlineEditsSignal)) {
      changeSummary.onlyRequestInlineEdits = true;
    } else if (ctx.didChange(_model._fetchSpecificProviderSignal)) {
      final _FetchProviderChange? c = change as _FetchProviderChange?;
      changeSummary.provider = c?.provider;
      changeSummary.changeHint = c?.changeHint;
    }
    return true;
  }

  @override
  void beforeUpdate(IReader reader, _FetchChangeSummary change) {}
}

// ---------------------------------------------------------------------------
// Forwarding adapters for the narrow model interfaces.
// ---------------------------------------------------------------------------

class _InlineUtilsModelAdapter implements ITextModelForInlineUtils {
  _InlineUtilsModelAdapter(this._model);

  final dynamic _model;

  @override
  String getValue() => _model.getValue() as String;
}

class _SingleTextEditModelAdapter
    implements ITextModelForSingleTextEditHelpers {
  _SingleTextEditModelAdapter(this._model);

  final dynamic _model;

  @override
  String getValueInRange(Range range, [int? endOfLinePreference]) {
    if (endOfLinePreference == null) {
      return _model.getValueInRange(range) as String;
    }
    return _model.getValueInRange(range, endOfLinePreference) as String;
  }
}

class _ValueReferenceModelAdapter implements ITextModelForValueReference {
  _ValueReferenceModelAdapter(this._model);

  final dynamic _model;

  @override
  URI get uri => _model.uri as URI;

  @override
  int getVersionId() => _model.getVersionId() as int;

  @override
  String getValueInRange(Range range) => _model.getValueInRange(range) as String;

  @override
  int getLineLength(int lineNumber) => _model.getLineLength(lineNumber) as int;

  @override
  int getLineCount() => _model.getLineCount() as int;

  @override
  String getEOL() => _model.getEOL() as String;

  @override
  Position getPositionAt(int offset) => _model.getPositionAt(offset) as Position;
}

class _TypingTextModelAdapter implements ITypingTextModel {
  _TypingTextModelAdapter(this._model);

  final dynamic _model;

  @override
  Object get onDidChangeContent =>
      _model.onDidChangeContent as Object;
}

class _LanguageFeatureModelAdapter implements ILanguageFeatureModel {
  _LanguageFeatureModelAdapter(this._model);

  final dynamic _model;

  @override
  URI get uri => _model.uri as URI;

  @override
  String getLanguageId() => _model.getLanguageId() as String;

  @override
  bool isTooLargeForSyncing() => _model.isTooLargeForSyncing() as bool;

  @override
  bool get isForSimpleWidget => _model.isForSimpleWidget as bool;
}