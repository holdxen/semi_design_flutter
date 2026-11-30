// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/model/
//   inlineCompletionsSource.ts @bfbf12b (740 lines). Translated 1:1.
// Do not refactor.
//
// Adaptations (Dart port surfaces):
//   - `StringEdit.compose` -> `StringEdit.composeStatic`
//   - `value.set(v, tx)` -> `set(v, tx, change)`
//   - `obs.map(owner, fn)` -> `map((v, reader) => ...)`
//   - `derived(owner, fn)` -> `derived(owner, (reader) => ...)`
//   - `runOnChange(obs, () => ...)` -> callback `(value, previous, deltas)`
//   - `thisEqualsC()` -> a custom comparer for `SelectedSuggestionInfo.equals`
//   - DI `createInstance(Class, ...args)` uses the repo's string-identifier form
//     (see changeRecorder.dart).
//   - `wait` comes from ../utils.dart; `toDisposable` from lifecycle.
// ---------------------------------------------------------------------------

import '../../../../../base/common/arrays.dart'
    show booleanComparator, compareBy, compareUndefinedSmallest, numberComparator;
import '../../../../../base/common/arrays_find.dart' show findLastMax;
import '../../../../../base/common/async.dart'
    show IAsyncIterator, IteratorResult, RunOnceScheduler;
import '../../../../../base/common/cancellation.dart' show CancellationTokenSource;
import '../../../../../base/common/equals.dart' show EqualityComparer, equalsIfDefined;
import '../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, MutableDisposable, toDisposable;
import '../../../../../base/common/objects.dart' show cloneAndChange;
import '../../../../../base/common/observable.dart'
    show
        IObservable,
        IObservableWithChange,
        IReader,
        ISettableObservable,
        ITransaction,
        derived,
        observableValue,
        transaction;
import '../../../../../base/common/observableInternal/change_tracker.dart'
    show ChangeSummary, recordChangesLazy;
import '../../../../../base/common/observable_internal/experimental/reducer.dart'
    show IReducerOptions, observableReducerSettable;
import '../../../../../base/common/observableInternal/utils/run_on_change.dart'
    show runOnChange;
import '../../../../../base/common/types.dart' show isDefined, isObject;
import '../../../../../base/common/uri.dart' show URI;
import '../../../../../platform/dataChannel/browser/forwarding_telemetry_service.dart'
    show isCopilotLikeExtension;
import '../../../../../platform/observable/common/platform_observable_utils.dart'
    show observableConfigValue;
import '../../../../common/core/edits/string_edit.dart' show StringEdit;
import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show Range;
import '../../../../common/languages.dart'
    show
        InlineCompletionContextWithoutUuid,
        InlineCompletionEndOfLifeReason,
        InlineCompletionEndOfLifeReasonKind,
        InlineCompletionTriggerKind,
        InlineCompletionsDisposeReason,
        InlineCompletionsProvider;
import '../../../../common/model/text_model_string_edit.dart'
    show offsetEditFromContentChanges;
import '../../../../common/services/completions_enablement.dart'
    show isCompletionsEnabledFromObject;
import '../../../inlineCompletions/browser/structured_logger.dart' show formatRecordableLogEntry;
import '../telemetry.dart'
    show InlineCompletionEndOfLifeEvent, sendInlineCompletionsEndOfLifeTelemetry;
import '../utils.dart' show wait;
import '../../../inlineCompletions/browser/model/inline_suggestion_item.dart'
    show InlineSuggestionIdentity, InlineSuggestionItem;
import '../../../inlineCompletions/browser/model/provide_inline_completions.dart'
    show
        IInlineCompletionProviderResult,
        IInlineSuggestDataAction,
        IInlineSuggestDataActionEdit,
        InlineSuggestData,
        InlineSuggestRequestInfo,
        InlineSuggestionList,
        provideInlineCompletions,
        runWhenCancelled;
import '../../../inlineCompletions/browser/model/rename_symbol_processor.dart' show RenameSymbolProcessor;
import '../../../inlineCompletions/browser/model/text_model_value_reference.dart' show TextModelValueReference;

class _State {
  _State(this.inlineCompletions, this.suggestWidgetInlineCompletions);

  final InlineCompletionsState inlineCompletions;
  final InlineCompletionsState suggestWidgetInlineCompletions;
}

/// 1:1: `export class InlineCompletionsSource`.
class InlineCompletionsSource extends Disposable {
  InlineCompletionsSource(
    dynamic textModel,
    IObservableWithChange<int?, dynamic> versionId,
    dynamic debounceValue,
    IObservable<Position> cursorPosition,
    String? completionsEnablementSetting,
    dynamic languageConfigurationService,
    dynamic logService,
    dynamic configurationService,
    dynamic instantiationService,
    dynamic contextKeyService,
    dynamic textModelService,
  )   : _textModel = textModel,
        _versionId = versionId,
        _debounceValue = debounceValue,
        _cursorPosition = cursorPosition,
        _languageConfigurationService = languageConfigurationService,
        _logService = logService,
        _configurationService = configurationService,
        _contextKeyService = contextKeyService,
        _textModelService = textModelService {
    _state = observableReducerSettable<_State, ChangeSummary, Object?>(
        this,
        IReducerOptions<_State, ChangeSummary, Object?>(
          initial: () => _State(
              InlineCompletionsState.createEmpty(),
              InlineCompletionsState.createEmpty()),
          disposeFinal: (_State values) {
            values.inlineCompletions.dispose();
            values.suggestWidgetInlineCompletions.dispose();
          },
          changeTracker: recordChangesLazy(
              () => <String, IObservableWithChange<Object?, Object?>>{
                    'versionId': _versionId
                        as IObservableWithChange<Object?, Object?>,
                  }),
          update:
              (IReader reader, _State previousValue, ChangeSummary changes) {
            final List<StringEdit> edits = <StringEdit>[];
            for (final dynamic c in changes.changes) {
              final Object? change = (c as dynamic).change;
              edits.add(change != null
                  ? offsetEditFromContentChanges((change as dynamic).changes)
                  : StringEdit.empty);
            }
            final StringEdit edit =
                StringEdit.composeStatic(edits.where(isDefined).toList());
            if (edit.replacements.isEmpty) {
              return previousValue;
            }
            try {
              return _State(
                previousValue.inlineCompletions
                    .createStateWithAppliedEdit(edit, _textModel),
                previousValue.suggestWidgetInlineCompletions
                    .createStateWithAppliedEdit(edit, _textModel),
              );
            } finally {
              previousValue.inlineCompletions.dispose();
              previousValue.suggestWidgetInlineCompletions.dispose();
            }
          },
        ));

    _dataChannelTelemetryService = (instantiationService as dynamic)
        .createInstance('DataChannelForwardingTelemetryService', <Object?>[]);
    _loggingEnabled = observableConfigValue<bool>(
            'editor.inlineSuggest.logFetch', false, configurationService)
        .recomputeInitiallyAndOnChange(this);
    _sendRequestData = observableConfigValue<bool>(
            'editor.inlineSuggest.emptyResponseInformation', true,
            configurationService)
        .recomputeInitiallyAndOnChange(this);
    _structuredFetchLogger = (instantiationService as dynamic).createInstance(
        'StructuredLogger', <Object?>['editor.inlineSuggest.logFetch.commandId']);

    _renameProcessor = register((instantiationService as dynamic)
        .createInstance('RenameSymbolProcessor', <Object?>[]) as RenameSymbolProcessor);

    clearOperationOnTextModelChange.recomputeInitiallyAndOnChange(this);

    if (completionsEnablementSetting != null) {
      _updateCompletionsEnablement(completionsEnablementSetting);
      register((configurationService as dynamic).onDidChangeConfiguration(
          (dynamic e) {
        if ((e as dynamic).affectsConfiguration(completionsEnablementSetting)) {
          _updateCompletionsEnablement(completionsEnablementSetting);
        }
      }) as IDisposable);
    }

    _state.recomputeInitiallyAndOnChange(this);
  }

  static int _requestId = 0;

  final MutableDisposable<UpdateOperation> _updateOperation =
      MutableDisposable<UpdateOperation>();

  late final IObservable<bool> _loggingEnabled;
  late final IObservable<bool> _sendRequestData;
  late final dynamic _structuredFetchLogger;

  late final ISettableObservable<_State, Object?> _state;
  late final RenameSymbolProcessor _renameProcessor;
  late final dynamic _dataChannelTelemetryService;
  Map<String, bool>? _completionsEnabled;

  final dynamic _textModel;
  final IObservableWithChange<int?, dynamic> _versionId;
  final dynamic _debounceValue;
  final IObservable<Position> _cursorPosition;
  final dynamic _languageConfigurationService;
  final dynamic _logService;
  final dynamic _configurationService;
  final dynamic _contextKeyService;
  final dynamic _textModelService;

  IObservable<InlineCompletionsState> get inlineCompletions =>
      _state.map((_State v, IReader reader) => v.inlineCompletions);

  IObservable<InlineCompletionsState> get suggestWidgetInlineCompletions =>
      _state.map((_State v, IReader reader) => v.suggestWidgetInlineCompletions);

  void _updateCompletionsEnablement(String enablementSetting) {
    final dynamic result = (_configurationService as dynamic)
        .getValue(enablementSetting);
    if (!isObject(result)) {
      _completionsEnabled = null;
    } else {
      _completionsEnabled = (result as Map).cast<String, bool>();
    }
  }

  IObservable<void> get clearOperationOnTextModelChange =>
      derived<void, Object?>(this, (IReader reader) {
        _versionId.read(reader);
        _updateOperation.clear();
      });

  void _log(Map<String, Object?> entry) {
    if (_loggingEnabled.get()) {
      (_logService as dynamic).info(formatRecordableLogEntry(entry));
    }
    (_structuredFetchLogger as dynamic).log(entry);
  }

  late final ISettableObservable<int, Object?> _loadingCount =
      observableValue<int, Object?>(this, 0);

  IObservable<bool> get loading =>
      _loadingCount.map((int v, IReader reader) => v > 0);

  Future<bool> fetch(
    List<InlineCompletionsProvider> providers,
    String? providersLabel,
    InlineCompletionContextWithoutUuid context,
    InlineSuggestionIdentity? activeInlineCompletion,
    bool withDebounce,
    IObservable<bool> userJumpedToActiveCompletion,
    InlineSuggestRequestInfo requestInfo,
  ) {
    final Position position = _cursorPosition.get();
    final UpdateRequest request = UpdateRequest(
        position,
        context,
        _textModel.getVersionId() as int,
        Set<InlineCompletionsProvider>.of(providers));

    final InlineCompletionsState target = context.selectedSuggestionInfo != null
        ? suggestWidgetInlineCompletions.get()
        : inlineCompletions.get();

    final UpdateOperation? currentOp = _updateOperation.value;
    if (currentOp != null && currentOp.request.satisfies(request)) {
      return currentOp.promise;
    } else if (target.request != null && target.request!.satisfies(request)) {
      return Future<bool>.value(true);
    }

    final bool updateOngoing = _updateOperation.value != null;
    _updateOperation.clear();

    final CancellationTokenSource source = CancellationTokenSource();

    final Future<bool> promise = () async {
      final DisposableStore store = DisposableStore();

      _loadingCount.set(_loadingCount.get() + 1, null, null);
      bool didDecrease = false;
      void decreaseLoadingCount() {
        if (!didDecrease) {
          didDecrease = true;
          _loadingCount.set(_loadingCount.get() - 1, null, null);
        }
      }

      final RunOnceScheduler loadingReset =
          RunOnceScheduler(decreaseLoadingCount, 10 * 1000);
      store.add(loadingReset);
      loadingReset.schedule();

      final List<InlineCompletionsProvider> inlineSuggestionsProviders =
          providers.where((InlineCompletionsProvider p) => p.providerId != null).toList();
      final RequestResponseData requestResponseInfo =
          RequestResponseData(context, requestInfo, inlineSuggestionsProviders);

      try {
        final int recommendedDebounceValue =
            (_debounceValue as dynamic).get(_textModel) as int;
        final int debounceValue = findLastMax<int?>(
                providers
                    .map((InlineCompletionsProvider p) => p.debounceDelayMs)
                    .toList(),
                compareUndefinedSmallest<int>(numberComparator)) ??
            recommendedDebounceValue;

        final bool shouldDebounce = updateOngoing ||
            (withDebounce &&
                context.triggerKind == InlineCompletionTriggerKind.Automatic);
        if (shouldDebounce) {
          await wait(debounceValue, source.token);
        }

        if (source.token.isCancellationRequested ||
            storeIsDisposed ||
            _textModel.getVersionId() != request.versionId) {
          requestResponseInfo.setNoSuggestionReasonIfNotSet('canceled:beforeFetch');
          return false;
        }

        final int requestId = InlineCompletionsSource._requestId++;
        if (_loggingEnabled.get() ||
            (_structuredFetchLogger as dynamic).isEnabled.get() as bool) {
          _log(<String, Object?>{
            'sourceId': 'InlineCompletions.fetch',
            'kind': 'start',
            'requestId': requestId,
            'modelUri': _textModel.uri,
            'modelVersion': _textModel.getVersionId(),
            'context': <String, Object?>{
              'triggerKind': context.triggerKind,
              'suggestInfo':
                  context.selectedSuggestionInfo != null ? true : null,
            },
            'time': DateTime.now().millisecondsSinceEpoch,
            'provider': providersLabel,
          });
        }

        final int startTime = DateTime.now().millisecondsSinceEpoch;
        final IInlineCompletionProviderResult providerResult =
            provideInlineCompletions(
                providers,
                _cursorPosition.get(),
                _textModel,
                context,
                requestInfo,
                _languageConfigurationService);

        runWhenCancelled(source.token, () {
          providerResult.cancelAndDispose(
              InlineCompletionsDisposeReason(InlineCompletionsDisposeReason.tokenCancellation));
        });

        bool shouldStopEarly = false;
        bool producedSuggestion = false;

        final List<InlineSuggestionItem> providerSuggestions =
            <InlineSuggestionItem>[];
        final IAsyncIterator<InlineSuggestionList?> listsIterator =
            providerResult.lists.asyncIterator();
        while (true) {
          final IteratorResult<InlineSuggestionList?> iterResult =
              await listsIterator.next();
          if (iterResult.done) {
            break;
          }
          final InlineSuggestionList? list = iterResult.value;
          if (list == null) {
            continue;
          }
          list.addRef();
          store.add(toDisposable(() {
            list.removeRef(list.inlineSuggestionsData.isEmpty
                ? InlineCompletionsDisposeReason(InlineCompletionsDisposeReason.empty)
                : InlineCompletionsDisposeReason(InlineCompletionsDisposeReason.notTaken));
          }));

          for (final InlineSuggestData item in list.inlineSuggestionsData) {
            producedSuggestion = true;
            if (!context.includeInlineEdits &&
                (item.isInlineEdit || item.showInlineEditMenu)) {
              item.setNotShownReason('notInlineEditRequested');
              continue;
            }
            if (!context.includeInlineCompletions &&
                !(item.isInlineEdit || item.showInlineEditMenu)) {
              item.setNotShownReason('notInlineCompletionRequested');
              continue;
            }

            item.addPerformanceMarker('providerReturned');

            final IInlineSuggestDataAction? action = item.action;
            final URI? targetUri =
                action is IInlineSuggestDataActionEdit ? action.uri : null;
            dynamic targetModel;
            IDisposable? disposable;

            if (targetUri != null &&
                targetUri.toString() != (_textModel.uri as URI).toString()) {
              final dynamic modelRef =
                  await (_textModelService as dynamic).createModelReference(targetUri);
              targetModel = (modelRef as dynamic).object.textEditorModel;
              disposable = modelRef as IDisposable;
            } else {
              targetModel = _textModel;
              disposable = null;
            }

            final TextModelValueReference ref =
                TextModelValueReference.snapshot(targetModel);

            final InlineSuggestionItem i =
                InlineSuggestionItem.create(item, ref);
            if (disposable != null) {
              store.add(runOnChange<Object?, Object?>(i.identity.onDispose,
                  (Object? value, Object? previous, List<Object?> deltas) {
                disposable?.dispose();
              }));
            }

            item.addPerformanceMarker('itemCreated');
            providerSuggestions.add(i);
            if (!i.isInlineEdit &&
                !i.showInlineEditMenu &&
                context.triggerKind == InlineCompletionTriggerKind.Automatic) {
              if ((i as dynamic).isVisible(_textModel, _cursorPosition.get()) as bool) {
                shouldStopEarly = true;
              }
            }
          }

          if (shouldStopEarly) {
            break;
          }
        }

        for (final InlineSuggestionItem s in providerSuggestions) {
          s.addPerformanceMarker('providersResolved');
        }

        final List<InlineSuggestionItem> suggestions =
            await Future.wait(providerSuggestions.map(
                (InlineSuggestionItem s) =>
                    _renameProcessor.proposeRenameRefactoring(
                        _textModel, s, context)));

        for (final InlineSuggestionItem s in suggestions) {
          s.addPerformanceMarker('renameProcessed');
        }

        providerResult.cancelAndDispose(
            InlineCompletionsDisposeReason(InlineCompletionsDisposeReason.lostRace));

        if (_loggingEnabled.get() ||
            (_structuredFetchLogger as dynamic).isEnabled.get() as bool) {
          final bool didAllProvidersReturn = providerResult.didAllProvidersReturn;
          String? error;
          if (source.token.isCancellationRequested ||
              storeIsDisposed ||
              _textModel.getVersionId() != request.versionId) {
            error = 'canceled';
          }
          final List<Object?> result = <Object?>[];
          for (final InlineSuggestionItem c in suggestions) {
            final dynamic comp = c.getSourceCompletion();
            if ((comp.doNotLog as bool?) ?? false) {
              continue;
            }
            result.add(cloneAndChange(<String, Object?>{
              'insertText': comp.insertText,
              'range': comp.range,
              'additionalTextEdits': comp.additionalTextEdits,
              'uri': comp.uri,
              'command': comp.command,
              'gutterMenuLinkAction': comp.gutterMenuLinkAction,
              'shownCommand': comp.shownCommand,
              'completeBracketPairs': comp.completeBracketPairs,
              'isInlineEdit': comp.isInlineEdit,
              'showInlineEditMenu': comp.showInlineEditMenu,
              'showRange': comp.showRange,
              'warning': comp.warning,
              'hint': comp.hint,
              'supportsRename': comp.supportsRename,
              'correlationId': comp.correlationId,
              'jumpToPosition': comp.jumpToPosition,
            }, (Object? v) {
              if (Range.isIRange(v)) {
                return Range.lift(v as dynamic).toString();
              }
              if (Position.isIPosition(v)) {
                return Position.lift(v as dynamic).toString();
              }
              return v;
            }));
          }
          _log(<String, Object?>{
            'sourceId': 'InlineCompletions.fetch',
            'kind': 'end',
            'requestId': requestId,
            'durationMs': DateTime.now().millisecondsSinceEpoch - startTime,
            'error': error,
            'result': result,
            'time': DateTime.now().millisecondsSinceEpoch,
            'didAllProvidersReturn': didAllProvidersReturn,
          });
        }

        requestResponseInfo.setRequestUuid(providerResult.contextWithUuid.requestUuid);
        if (producedSuggestion) {
          requestResponseInfo.setHasProducedSuggestion();
          if (suggestions.isNotEmpty && source.token.isCancellationRequested) {
            for (final InlineSuggestionItem s in suggestions) {
              s.setNotShownReasonIfNotSet('canceled:whileAwaitingOtherProviders');
            }
          }
        } else {
          if (source.token.isCancellationRequested) {
            requestResponseInfo
                .setNoSuggestionReasonIfNotSet('canceled:whileFetching');
          } else {
            final bool? completionsQuotaExceeded =
                (_contextKeyService as dynamic)
                    .getContextKeyValue('completionsQuotaExceeded') as bool?;
            requestResponseInfo.setNoSuggestionReasonIfNotSet(
                (completionsQuotaExceeded ?? false)
                    ? 'completionsQuotaExceeded'
                    : 'noSuggestion');
          }
        }

        final int remainingTimeToWait = context.earliestShownDateTime -
            DateTime.now().millisecondsSinceEpoch;
        if (remainingTimeToWait > 0) {
          await wait(remainingTimeToWait, source.token);
        }

        for (final InlineSuggestionItem s in suggestions) {
          s.addPerformanceMarker('minShowDelayPassed');
        }

        if (source.token.isCancellationRequested ||
            storeIsDisposed ||
            _textModel.getVersionId() != request.versionId ||
            userJumpedToActiveCompletion.get()) {
          final String notShownReason = source.token.isCancellationRequested
              ? 'canceled:afterMinShowDelay'
              : storeIsDisposed
                  ? 'canceled:disposed'
                  : _textModel.getVersionId() != request.versionId
                      ? 'canceled:documentChanged'
                      : userJumpedToActiveCompletion.get()
                          ? 'canceled:userJumped'
                          : 'unknown';
          for (final InlineSuggestionItem s in suggestions) {
            s.setNotShownReasonIfNotSet(notShownReason);
          }
          return false;
        }

        final int endTime = DateTime.now().millisecondsSinceEpoch;
        (_debounceValue as dynamic).update(_textModel, endTime - startTime);

        final Position cursorPosition = _cursorPosition.get();
        _updateOperation.clear();
        transaction((ITransaction tx) {
          final _State v = _state.get();

          if (context.selectedSuggestionInfo != null) {
            _state.set(
                _State(
                  InlineCompletionsState.createEmpty(),
                  v.suggestWidgetInlineCompletions.createStateWithAppliedResults(
                      suggestions,
                      request,
                      _textModel,
                      cursorPosition,
                      activeInlineCompletion),
                ),
                tx,
                null);
          } else {
            _state.set(
                _State(
                  v.inlineCompletions.createStateWithAppliedResults(suggestions,
                      request, _textModel, cursorPosition, activeInlineCompletion),
                  InlineCompletionsState.createEmpty(),
                ),
                tx,
                null);
          }

          v.inlineCompletions.dispose();
          v.suggestWidgetInlineCompletions.dispose();
        });
      } finally {
        store.dispose();
        decreaseLoadingCount();
        _sendInlineCompletionsRequestTelemetry(requestResponseInfo);
      }

      return true;
    }();

    final UpdateOperation updateOperation =
        UpdateOperation(request, source, promise);
    _updateOperation.value = updateOperation;

    return promise;
  }

  void clear(ITransaction tx) {
    if (storeIsDisposed) {
      return;
    }
    _updateOperation.clear();
    final _State v = _state.get();
    _state.set(
        _State(
          InlineCompletionsState.createEmpty(),
          InlineCompletionsState.createEmpty(),
        ),
        tx,
        null);
    v.inlineCompletions.dispose();
    v.suggestWidgetInlineCompletions.dispose();
  }

  void seedInlineCompletionsWithSuggestWidget() {
    final InlineCompletionsState inlineCompletionsState = inlineCompletions.get();
    final InlineCompletionsState suggestWidgetInlineCompletionsState =
        suggestWidgetInlineCompletions.get();
    transaction((ITransaction tx) {
      if ((suggestWidgetInlineCompletionsState.request?.versionId ?? -1) >
          (inlineCompletionsState.request?.versionId ?? -1)) {
        inlineCompletionsState.dispose();
        final _State s = _state.get();
        _state.set(
            _State(
              suggestWidgetInlineCompletionsState.clone(),
              InlineCompletionsState.createEmpty(),
            ),
            tx,
            null);
        s.inlineCompletions.dispose();
        s.suggestWidgetInlineCompletions.dispose();
      }
      clearSuggestWidgetInlineCompletions(tx);
    });
  }

  /// Seeds the inline completions with an external inline completion item.
  void seedWithCompletion(InlineSuggestionItem item, ITransaction tx) {
    final _State s = _state.get();
    _state.set(
        _State(
          InlineCompletionsState(<InlineSuggestionItem>[item], null),
          InlineCompletionsState.createEmpty(),
        ),
        tx,
        null);
    s.inlineCompletions.dispose();
    s.suggestWidgetInlineCompletions.dispose();
  }

  void _sendInlineCompletionsRequestTelemetry(
      RequestResponseData requestResponseInfo) {
    if (!_sendRequestData.get() &&
        !((_contextKeyService as dynamic)
                .getContextKeyValue('isRunningUnificationExperiment') as bool? ??
            false)) {
      return;
    }

    if (requestResponseInfo.requestUuid == null ||
        requestResponseInfo.hasProducedSuggestion) {
      return;
    }

    if (!isCompletionsEnabledFromObject(
        _completionsEnabled, _textModel.getLanguageId() as String)) {
      return;
    }

    if (!requestResponseInfo.providers.any((InlineCompletionsProvider p) =>
        isCopilotLikeExtension(p.providerId?.extensionId))) {
      return;
    }

    final InlineCompletionEndOfLifeEvent event = InlineCompletionEndOfLifeEvent(
      opportunityId: requestResponseInfo.requestUuid ?? '',
      noSuggestionReason: requestResponseInfo.noSuggestionReason ?? 'unknown',
      extensionId: 'vscode-core',
      extensionVersion: '0.0.0',
      groupId: 'empty',
      shown: false,
      skuPlan: requestResponseInfo.requestInfo.sku?.plan,
      skuType: requestResponseInfo.requestInfo.sku?.type,
      editorType: requestResponseInfo.requestInfo.editorType,
      requestReason: requestResponseInfo.requestInfo.reason,
      typingInterval: requestResponseInfo.requestInfo.typingInterval,
      typingIntervalCharacterCount:
          requestResponseInfo.requestInfo.typingIntervalCharacterCount,
      languageId: requestResponseInfo.requestInfo.languageId,
      selectedSuggestionInfo:
          requestResponseInfo.context.selectedSuggestionInfo != null,
      availableProviders: requestResponseInfo.providers
          .map((InlineCompletionsProvider p) => p.providerId?.toString())
          .where(isDefined)
          .join(','),
      renameCreated: false,
      renameTimedOut: false,
    );

    sendInlineCompletionsEndOfLifeTelemetry(
        _dataChannelTelemetryService, event);
  }

  void clearSuggestWidgetInlineCompletions(ITransaction tx) {
    if (_updateOperation.value?.request.context.selectedSuggestionInfo != null) {
      _updateOperation.clear();
    }
  }

  void cancelUpdate() {
    _updateOperation.clear();
  }
}

/// 1:1: `class UpdateRequest`.
class UpdateRequest {
  UpdateRequest(this.position, this.context, this.versionId, this.providers);

  final Position position;
  final InlineCompletionContextWithoutUuid context;
  final int versionId;
  final Set<InlineCompletionsProvider> providers;

  bool satisfies(UpdateRequest other) {
    return position.equals(other.position) &&
        equalsIfDefined<Object?>(
            context.selectedSuggestionInfo,
            other.context.selectedSuggestionInfo,
            _selectedSuggestionInfoEquals) &&
        (other.context.triggerKind == InlineCompletionTriggerKind.Automatic ||
            context.triggerKind == InlineCompletionTriggerKind.Explicit) &&
        versionId == other.versionId &&
        isSubset(other.providers, providers);
  }

  bool get isExplicitRequest =>
      context.triggerKind == InlineCompletionTriggerKind.Explicit;
}

final EqualityComparer<Object?> _selectedSuggestionInfoEquals =
    (Object? a, Object? b) {
  if (a == null || b == null) {
    return a == null && b == null;
  }
  if (identical(a, b)) {
    return true;
  }
  return (a as dynamic).equals(b) as bool;
};

/// 1:1: `class RequestResponseData`.
class RequestResponseData {
  RequestResponseData(this.context, this.requestInfo, this.providers);

  final InlineCompletionContextWithoutUuid context;
  final InlineSuggestRequestInfo requestInfo;
  final List<InlineCompletionsProvider> providers;

  String? requestUuid;
  String? noSuggestionReason;
  bool hasProducedSuggestion = false;

  void setRequestUuid(String uuid) {
    requestUuid = uuid;
  }

  void setNoSuggestionReasonIfNotSet(String type) {
    noSuggestionReason ??= type;
  }

  void setHasProducedSuggestion() {
    hasProducedSuggestion = true;
  }
}

bool isSubset<T>(Set<T> set1, Set<T> set2) {
  return set1.every(set2.contains);
}

/// 1:1: `class UpdateOperation`.
class UpdateOperation implements IDisposable {
  UpdateOperation(this.request, this.cancellationTokenSource, this.promise);

  final UpdateRequest request;
  final CancellationTokenSource cancellationTokenSource;
  final Future<bool> promise;

  @override
  void dispose() {
    cancellationTokenSource.cancel();
  }
}

/// 1:1: `export class InlineCompletionsState`.
class InlineCompletionsState extends Disposable {
  InlineCompletionsState(this.inlineCompletions, this.request) {
    for (final InlineSuggestionItem inlineCompletion in inlineCompletions) {
      inlineCompletion.addRef();
    }
    register(_Disposable(() {
      for (final InlineSuggestionItem inlineCompletion in inlineCompletions) {
        inlineCompletion.removeRef();
      }
    }));
  }

  static InlineCompletionsState createEmpty() =>
      InlineCompletionsState(<InlineSuggestionItem>[], null);

  final List<InlineSuggestionItem> inlineCompletions;
  final UpdateRequest? request;

  InlineSuggestionItem? _findById(InlineSuggestionIdentity id) {
    for (final InlineSuggestionItem i in inlineCompletions) {
      if (identical(i.identity, id)) {
        return i;
      }
    }
    return null;
  }

  InlineSuggestionItem? _findByHash(String hash) {
    for (final InlineSuggestionItem i in inlineCompletions) {
      if (i.hash == hash) {
        return i;
      }
    }
    return null;
  }

  /// Applies the edit on the state.
  InlineCompletionsState createStateWithAppliedEdit(
      StringEdit edit, dynamic textModel) {
    final List<InlineSuggestionItem> newInlineCompletions = inlineCompletions
        .map((InlineSuggestionItem i) => i.withEdit(edit, textModel))
        .whereType<InlineSuggestionItem>()
        .toList();
    return InlineCompletionsState(newInlineCompletions, request);
  }

  InlineCompletionsState createStateWithAppliedResults(
    List<InlineSuggestionItem> updatedSuggestions,
    UpdateRequest request,
    dynamic textModel,
    Position cursorPosition,
    InlineSuggestionIdentity? itemIdToPreserveAtTop,
  ) {
    InlineSuggestionItem? itemToPreserve;
    List<InlineSuggestionItem> suggestions = updatedSuggestions;
    if (itemIdToPreserveAtTop != null) {
      final InlineSuggestionItem? candidate =
          _findById(itemIdToPreserveAtTop);
      if (candidate != null &&
          candidate.canBeReused(textModel, request.position)) {
        itemToPreserve = candidate;

        InlineSuggestionItem? updatedItemToPreserve;
        for (final InlineSuggestionItem s in suggestions) {
          if (s.hash == candidate.hash) {
            updatedItemToPreserve = s;
            break;
          }
        }
        if (updatedItemToPreserve != null) {
          suggestions = moveToFront(updatedItemToPreserve, suggestions);
        } else {
          suggestions = <InlineSuggestionItem>[candidate, ...suggestions];
        }
      }
    }

    final bool preferInlineCompletions = itemToPreserve != null
        ? !itemToPreserve.isInlineEdit
        : suggestions.any((InlineSuggestionItem i) =>
            !i.isInlineEdit &&
            (i as dynamic).isVisible(textModel, cursorPosition) as bool);

    List<InlineSuggestionItem> updatedItems = <InlineSuggestionItem>[];
    for (final InlineSuggestionItem i in suggestions) {
      final InlineSuggestionItem? oldItem = _findByHash(i.hash);
      InlineSuggestionItem item;
      if (oldItem != null && !identical(oldItem, i)) {
        item = i.withIdentity(oldItem.identity);
        i.setIsPreceeded(oldItem);
        oldItem.setEndOfLifeReason(InlineCompletionEndOfLifeReason(
          kind: InlineCompletionEndOfLifeReasonKind.Ignored,
          userTypingDisagreed: false,
          supersededBy: i.getSourceCompletion(),
        ));
      } else {
        item = i;
      }
      if (preferInlineCompletions != item.isInlineEdit) {
        updatedItems.add(item);
      }
    }

    updatedItems.sort(compareBy<InlineSuggestionItem, bool>(
        (InlineSuggestionItem i) => i.showInlineEditMenu, booleanComparator));
    updatedItems = distinctByKey(
        updatedItems, (InlineSuggestionItem i) => i.semanticId);

    return InlineCompletionsState(updatedItems, request);
  }

  InlineCompletionsState clone() =>
      InlineCompletionsState(inlineCompletions, request);
}

/// Keeps the first item in case of duplicates.
List<T> distinctByKey<T>(List<T> items, Object Function(T item) key) {
  final Set<Object> seen = <Object>{};
  return items.where((T item) {
    final Object k = key(item);
    if (seen.contains(k)) {
      return false;
    }
    seen.add(k);
    return true;
  }).toList();
}

List<T> moveToFront<T>(T item, List<T> items) {
  final int index = items.indexOf(item);
  if (index > -1) {
    return <T>[item, ...items.sublist(0, index), ...items.sublist(index + 1)];
  }
  return items;
}

class _Disposable implements IDisposable {
  _Disposable(this._fn);
  final void Function() _fn;
  @override
  void dispose() => _fn();
}