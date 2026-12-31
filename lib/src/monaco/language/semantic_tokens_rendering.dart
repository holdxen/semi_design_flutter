// Semantic-token rendering state: provider result -> per-line styled spans.
//
// 1:1 reference: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/semanticTokens/browser/documentSemanticTokens.ts`
//    (`ModelSemanticColoring`) — the request lifecycle:
//      - debounced re-request after a content change (`REQUEST_MIN_DELAY` 300ms /
//        `REQUEST_MAX_DELAY` 2000ms upstream; the port takes the delay as a
//        parameter and defaults to the 300ms minimum, see the note below);
//      - at most one in-flight request; content changes during a request are
//        collected and trigger a reschedule when it finishes;
//      - a response whose model version moved on is applied to the *previous*
//        token set only after the pending edits are replayed over it
//        (`area.applyEdit`), then re-requested;
//      - an unapplicable delta takes `rejectInvalidEdits(true)` (:331-343):
//        release the invalid edits' resultId, clear the tokens
//        (`setSemanticTokens(null, true)`), `schedule(0)` a full refresh and
//        return;
//      - a response that lands after cancel/dispose is dropped, but the
//        resultId the service accepted for it is released (:316-321);
//      - `setSemanticTokens(null, isComplete: true)` clears them when the
//        provider goes away;
//      - theme change clears the tokens and refetches with the new styling;
//      - provider `onDidChange` refetches;
//  * `DocumentSemanticTokensFeature` (`documentSemanticTokens.ts:77-118,212-215`)
//    — the feature layer that binds the registry's `onDidChange` and each
//    relevant provider's `onDidChange`, re-evaluates the relevant providers on
//    a registry change, and only forwards a provider event when that provider
//    applies to the model. The port's driver owns those bindings itself because
//    it is the document-wide counterpart of this feature;
//  * `src/vs/editor/contrib/semanticTokens/browser/viewportSemanticTokens.ts`
//    (`ViewportSemanticTokensContribution`) — range providers fill the visible
//    viewport when no document provider produced complete tokens; a result whose
//    `getVersionId()` moved on is dropped.
//
// The port keeps upstream's structure but not its services: there is no
// `IModelService`/`IThemeService`, so the owner passes the model, the language id,
// the styling (theme-derived) and a "is semantic colouring enabled" flag.
//
// Deliberate deviations, stated once:
//  * no background tokenization: the port has no worker, so a request runs on the
//    Dart event loop and the *result* is applied synchronously.
//  * the debounce delay is a constructor parameter instead of
//    `ILanguageFeatureDebounceService`'s measured value.
//  * `resolveDocumentSemanticTokens` does not exist in VS Code
//    `bfbf12b35b9`/Monaco 0.57 (`DocumentSemanticTokensProvider` only has
//    `provideDocumentSemanticTokens` + `releaseDocumentSemanticTokens`), so the
//    port implements exactly the three-method contract, not a resolve step.
import 'dart:async';

import '../editor_view/syntax_highlighter.dart' show SyntaxSpan;
import '../editor_view/text_model.dart' show TextModel;
import '../textbuffer/document.dart';
import 'semantic_token_merge.dart';
import 'semantic_token_styling.dart';
import 'language_features.dart'
    show
        CancellationTokenSource,
        LanguageFeatureCandidate,
        MonacoDisposable;
import 'semantic_tokens.dart';

/// 1:1: `ModelSemanticColoring.REQUEST_MIN_DELAY` (300ms).
const Duration kSemanticTokensRequestMinDelay = Duration(milliseconds: 300);

/// 1:1: `ModelSemanticColoring.REQUEST_MAX_DELAY` (2000ms).
const Duration kSemanticTokensRequestMaxDelay = Duration(milliseconds: 2000);

/// 1:1: `ViewportSemanticTokensContribution`'s scheduler delay (100ms).
const Duration kSemanticTokensViewportDelay = Duration(milliseconds: 100);

/// 1:1: `RunOnceScheduler` — a one-shot delayed callback that can be rescheduled
/// and cancelled.
///
/// Upstream's `ModelSemanticColoring` owns one of these
/// (`_fetchDocumentSemanticTokens`) and debounces content changes through it. The
/// port keeps the seam explicit so a host can supply a fake scheduler (tests)
/// instead of real timers.
abstract interface class SemanticTokensScheduler {
  /// 1:1: `isScheduled()`.
  bool get isScheduled;

  /// 1:1: `schedule(delay)`: replaces any pending run.
  void schedule(Duration delay);

  /// 1:1: `cancel()`.
  void cancel();
}

/// Builds a [SemanticTokensScheduler] around a one-shot callback.
///
/// Shares the shape of upstream's `RunOnceScheduler` construction
/// (`new RunOnceScheduler(fn, delay)`), and lets tests inject a fake scheduler.
typedef SemanticTokensSchedulerFactory =
    SemanticTokensScheduler Function(void Function() callback);

/// The default [SemanticTokensScheduler], backed by a `dart:async` [Timer].
class TimerSemanticTokensScheduler implements SemanticTokensScheduler {
  TimerSemanticTokensScheduler(this._callback) : _delay = kSemanticTokensRequestMinDelay;

  final void Function() _callback;
  Timer? _timer;
  Duration _delay;

  @override
  bool get isScheduled => _timer != null;

  /// The delay the pending run was scheduled with (tests).
  Duration get delay => _delay;

  @override
  void schedule(Duration delay) {
    _timer?.cancel();
    _delay = delay;
    _timer = Timer(delay, () {
      _timer = null;
      _callback();
    });
  }

  @override
  void cancel() {
    _timer?.cancel();
    _timer = null;
  }
}

/// The semantic tokens of one model line, ready to be merged over the grammar
/// spans.
class SemanticTokenLineTokens {
  const SemanticTokenLineTokens({required this.lineNumber, required this.spans});

  /// 1-based line number.
  final int lineNumber;
  final List<SemanticTokenLineSpan> spans;

  @override
  String toString() => 'SemanticTokenLineTokens($lineNumber, $spans)';
}

/// 1:1: `ModelSemanticColoring` — per-model semantic-token state.
///
/// The owner (an editor view, or a test) calls [requestTokens] to (re)query and
/// reads [lineTokensFor] while painting. [handleContentChanged] mirrors
/// `onDidChangeContent`'s "schedule a refetch", [handleThemeChange] mirrors the
/// theme listener and [handleProviderDidChange] mirrors the provider's
/// `onDidChange` event.
class SemanticTokenRendering {
  SemanticTokenRendering({
    required this.service,
    required this.model,
    required this.languageId,
    required this.styling,
    this.documentUri,
    this.requestDelay = kSemanticTokensRequestMinDelay,
    this.isEnabled = true,
    this.onDidChange,
    this.schedulerFactory,
  }) {
    _scheduler = (schedulerFactory ?? TimerSemanticTokensScheduler.new)(
      () => requestTokens(),
    );
    // 1:1: `DocumentSemanticTokensFeature`'s constructor:
    // `_updateRelevantProviders()`, `bindProviderChangeListeners()` and
    // `provider.onDidChange(() => { bindProviderChangeListeners(); ... })`.
    _updateRelevantProviders();
    _bindProviderChangeListeners();
    _registrySubscription = service.registry.onDidChange(handleRegistryChange);
  }

  /// Builds the debounce scheduler; null uses [TimerSemanticTokensScheduler].
  final SemanticTokensScheduler Function(void Function() callback)?
  schedulerFactory;

  /// The provider service (`getDocumentSemanticTokens`).
  final SemanticTokensService service;

  /// The model the tokens belong to.
  final TextModel model;

  /// The model's language id, used for provider selection and styling.
  final String languageId;

  /// The host's `documentUri` — the port's stand-in for upstream `model.uri`
  /// (`MonacoEditorController.documentUri`), because the port's [TextModel]
  /// carries no URI of its own. Null when the owner had none.
  ///
  /// It only feeds [LanguageFeatureCandidate]'s `candidateUri` for provider
  /// selection (see [_candidate]); nothing else in this driver reads it.
  final String? documentUri;

  /// The theme-derived styling (`SemanticTokensProviderStyling`).
  final SemanticTokenStyling styling;

  /// 1:1: the debounce delay (`_debounceInformation.get(model)`).
  final Duration requestDelay;

  /// 1:1: `isSemanticColoringEnabled(model, themeService, configurationService)`.
  ///
  /// When false, no request is issued and any existing tokens are cleared
  /// (`_tokenizeViewportNow`'s "clear when disabled" branch).
  final bool isEnabled;

  /// Called when the tokens changed so the owner can repaint
  /// (`setSemanticTokens`'s `onDidChangeTokens`).
  final void Function()? onDidChange;

  /// 1:1: `_currentDocumentResponse` — the result the last request produced.
  SemanticTokens? _currentResponse;

  /// 1:1: `SparseTokensStore._isComplete` — whether the last
  /// `setSemanticTokens` call claimed completeness (`hasCompleteSemanticTokens()`).
  ///
  /// A provider that answers `null` marks the store complete-but-empty, which is
  /// how upstream stops the range provider from querying the viewport.
  bool _isComplete = false;

  /// 1:1: `_currentDocumentRequestCancellationTokenSource`.
  CancellationTokenSource? _requestTokenSource;

  /// 1:1: `_providersChangedDuringRequest`.
  bool _providersChangedDuringRequest = false;

  /// 1:1: `pendingChanges` — content events that arrived mid-request.
  final List<DocumentContentChangedEvent> _pendingChanges =
      <DocumentContentChangedEvent>[];

  /// 1:1: `_fetchDocumentSemanticTokens` (`RunOnceScheduler`).
  late final SemanticTokensScheduler _scheduler;

  /// 1:1: `_relevantProviders` — every document provider registered for
  /// [languageId] (`provider.all(model)`), across all priority groups.
  ///
  /// A provider's `onDidChange` is only honoured while it is in this set
  /// (`handleProviderDidChange`'s `_relevantProviders.has(provider)` check).
  final Set<SemanticTokensProvider> _relevantProviders =
      Set<SemanticTokensProvider>.identity();

  /// 1:1: `_providerChangeListeners` — the subscriptions to each relevant
  /// provider's `onDidChange`, re-bound whenever the registry changes.
  final List<MonacoDisposable> _providerChangeListeners = <MonacoDisposable>[];

  /// 1:1: the feature's `provider.onDidChange` subscription (registry
  /// add/remove/replace), disposed with the driver.
  MonacoDisposable? _registrySubscription;

  /// Whether a debounced fetch is pending (`_fetchDocumentSemanticTokens.isScheduled()`).
  bool get isScheduled => _scheduler.isScheduled;

  /// Whether a request is in flight (`_currentDocumentRequestCancellationTokenSource`).
  bool get hasPendingRequest => _requestTokenSource != null;

  /// 1:1: `hasCompleteSemanticTokens()` — the last response was applied as a
  /// complete token set (possibly empty).
  bool get hasCompleteSemanticTokens => _isComplete;

  /// 1:1: `hasSomeSemanticTokens()` — true when at least one line has tokens.
  bool get hasSomeSemanticTokens => _lineTokens.isNotEmpty;

  /// The response the last successful request produced (tests/diagnostics).
  SemanticTokens? get currentResponse => _currentResponse;

  /// Whether a clear must dispose a response: the one currently applied or one
  /// the service accepted for a result this driver dropped (the service keeps
  /// the latest delta handshake even when the tokens are not applied).
  bool get _hasDisposableResponse =>
      _currentResponse != null || service.hasResponseFor(model.document);

  /// Diagnostics collected while turning raw data into line tokens.
  SemanticTokenDiagnostics get diagnostics => _diagnostics;
  final SemanticTokenDiagnostics _diagnostics = SemanticTokenDiagnostics();

  /// Per-line tokens, 1-based (`SparseTokensStore._pieces`).
  Map<int, SemanticTokenLineTokens> get lineTokens => _lineTokens;
  final Map<int, SemanticTokenLineTokens> _lineTokens =
      <int, SemanticTokenLineTokens>{};

  /// 1:1: `getLineTokens(lineNumber)`'s semantic half — the tokens for one
  /// 1-based line, or an empty list.
  List<SemanticTokenLineSpan> lineTokensFor(int lineNumber) =>
      _lineTokens[lineNumber]?.spans ?? const <SemanticTokenLineSpan>[];

  /// Merges this model line's semantic tokens over [grammarSpans].
  ///
  /// 1:1: `tokenizationTextModelPart.getLineTokens` — the one call site that
  /// combines grammar and semantic tokens. Returns [grammarSpans] unchanged when
  /// this line has no semantic tokens.
  List<SyntaxSpan> mergeIntoLine(
    int lineNumber,
    String lineText,
    List<SyntaxSpan> grammarSpans,
  ) {
    final List<SemanticTokenLineSpan> semantic = lineTokensFor(lineNumber);
    if (semantic.isEmpty) return grammarSpans;
    return mergeSemanticTokens(grammarSpans, semantic, lineText);
  }

  /// 1:1: `_fetchDocumentSemanticTokens.schedule(delay)`.
  void schedule([Duration? delay]) {
    _scheduler.schedule(delay ?? requestDelay);
  }

  /// 1:1: `onDidChangeContent` -> "schedule if not already scheduled".
  void handleContentChanged(DocumentContentChangedEvent event) {
    if (_requestTokenSource != null) {
      // `pendingChanges.push(e)`: replay the edits over the response when it
      // lands, then refetch.
      _pendingChanges.add(event);
      return;
    }
    if (!_scheduler.isScheduled) schedule();
  }

  /// 1:1: `handleThemeChange` — drop the tokens (the colours are stale) and
  /// refetch with the new styling.
  void handleThemeChange() {
    _setDocumentSemanticTokens(null, complete: false);
    schedule();
  }

  /// 1:1: `handleProviderDidChange`.
  ///
  /// An event from a provider that does not apply to this model is ignored
  /// (`if (!this._relevantProviders.has(provider)) return`). With no argument
  /// the change is treated as relevant, which is what the pre-existing direct
  /// trigger did.
  void handleProviderDidChange([SemanticTokensProvider? provider]) {
    if (provider != null && !_relevantProviders.contains(provider)) return;
    if (_requestTokenSource != null) {
      // "there is already a request running" -> refetch when it finishes.
      _providersChangedDuringRequest = true;
      return;
    }
    schedule(Duration.zero);
  }

  /// 1:1: `handleRegistryChange` (`documentSemanticTokens.ts:195-198`) — the
  /// provider set changed: re-evaluate the relevant providers, re-bind their
  /// `onDidChange` listeners and refetch with the debounce delay.
  void handleRegistryChange() {
    _updateRelevantProviders();
    _bindProviderChangeListeners();
    schedule();
  }

  /// The registry scoring candidate for this model — the port's counterpart
  /// of upstream's `MatchCandidate(model.uri, model.getLanguageId(), …)` built
  /// by `LanguageFeatureRegistry._updateScores`
  /// (`languageFeatureRegistry.ts:171-179`) and scored with
  /// `shouldSynchronizeModel(model)` (`model.ts:1629-1633`).
  ///
  /// The candidate language is [languageId] (the model's language id; upstream
  /// never scores against `getLanguageIdAtPosition`), the URI is the host's
  /// [documentUri] (null when the host supplied none) and `isSynchronized`
  /// comes from the model's buffer length and its `isForSimpleWidget`
  /// (`model.ts:1629-1633`).
  LanguageFeatureCandidate get _candidate => LanguageFeatureCandidate
      .forDocument(
        languageId: languageId,
        documentUri: documentUri,
        modelValueLength: model.getValueLength(),
        isForSimpleWidget: model.document.isForSimpleWidget,
      );

  /// 1:1: `_updateRelevantProviders` (`documentSemanticTokens.ts:212-214`) —
  /// `this._relevantProviders = new Set(this._provider.all(this._model))`,
  /// where `all(model)` scores every registration against the model
  /// (`languageFeatureRegistry.ts:105-121`).
  void _updateRelevantProviders() {
    _relevantProviders
      ..clear()
      ..addAll(service.registry.providersForCandidate(_candidate));
  }

  /// 1:1: `bindProviderChangeListeners` (`documentSemanticTokens.ts:77-86`):
  /// drop the old subscriptions and subscribe to every relevant provider that
  /// exposes `onDidChange`, forwarding its event with the provider identity so
  /// [handleProviderDidChange] can apply the relevance filter.
  void _bindProviderChangeListeners() {
    _disposeProviderChangeListeners();
    for (final SemanticTokensProvider provider in _relevantProviders) {
      if (provider is! SemanticTokensDeltaProvider) continue;
      final SemanticTokensDeltaProvider deltaProvider =
          provider as SemanticTokensDeltaProvider;
      final MonacoDisposable Function(void Function() listener)? subscribe =
          deltaProvider.onDidChange;
      if (subscribe == null) continue;
      _providerChangeListeners.add(
        subscribe(() => handleProviderDidChange(provider)),
      );
    }
  }

  void _disposeProviderChangeListeners() {
    for (final MonacoDisposable dispose in _providerChangeListeners) {
      dispose();
    }
    _providerChangeListeners.clear();
  }

  /// 1:1: `_fetchDocumentSemanticTokensNow`.
  Future<void> requestTokens() async {
    if (_requestTokenSource != null) {
      // "there is already a request running, let it finish..."
      return;
    }
    if (!isEnabled) {
      // `_tokenizeViewportNow`: disabled -> clear whatever is there.
      if (_hasDisposableResponse) {
        _setDocumentSemanticTokens(null, complete: false);
      }
      return;
    }
    // 1:1: `hasDocumentSemanticTokensProvider(this._provider, this._model)`
    // (`documentSemanticTokens.ts:237` -> `getSemanticTokens.ts:36-38`:
    // `registry.has(model)`).
    if (!service.registry.hasProvidersForCandidate(_candidate)) {
      // "there is no provider" -> clear the tokens.
      if (_hasDisposableResponse) {
        _setDocumentSemanticTokens(null, complete: false);
      }
      return;
    }

    final CancellationTokenSource tokenSource = CancellationTokenSource();
    _requestTokenSource = tokenSource;
    _providersChangedDuringRequest = false;
    _pendingChanges.clear();

    final SemanticTokensService effectiveService = service;
    final int requestVersion = model.getVersionId();
    SemanticTokens? tokens;
    Object? error;
    try {
      tokens = await effectiveService.provideTokensForModel(
        model: model.document,
        languageId: languageId,
        documentUri: documentUri,
        token: tokenSource.token,
      );
    } catch (caught) {
      // 1:1: "Semantic tokens eats up all errors and considers errors to mean
      // that the result is temporarily not available".
      error = caught;
    }
    _requestTokenSource = null;
    if (tokenSource.isCancelled) {
      // 1:1: `_setDocumentSemanticTokens`'s `_isDisposed` branch
      // (`documentSemanticTokens.ts:316-321`): a response that lands after the
      // request was cancelled by `dispose()` is dropped, but the resultId the
      // service accepted for it must still be released
      // (`provider.releaseDocumentSemanticTokens(tokens.resultId)`). The
      // service's cancellation gate used to hide this case by returning null;
      // the service itself no longer drops cancelled results, like upstream
      // `getDocumentSemanticTokens`.
      service.releaseLastResultFor(model.document);
      return;
    }

    final List<DocumentContentChangedEvent> pendingChanges =
        List<DocumentContentChangedEvent>.of(_pendingChanges);
    _pendingChanges.clear();

    // 1:1: `rejectInvalidEdits(true)` (`documentSemanticTokens.ts:331-343`).
    // The service could not apply the provider's delta and already disposed the
    // previous response and released the invalid edits' own resultId. Mirror
    // `this._model.tokenization.setSemanticTokens(null, true)` and
    // `this._fetchDocumentSemanticTokens.schedule(0)`, then return: the loop
    // stopped at the invalid delta, so no later provider's result is applied.
    if (service.consumeInvalidDeltaRefresh(model.document)) {
      _setDocumentSemanticTokens(null, complete: true);
      schedule(Duration.zero);
      return;
    }

    if (error != null) {
      // A failed request keeps the previous tokens (they are still the best
      // guess) and only reschedules when something changed meanwhile.
      _rescheduleIfNeeded(pendingChanges.isNotEmpty);
      return;
    }
    if (tokens == null) {
      _setDocumentSemanticTokens(null, complete: true);
      _rescheduleIfNeeded(pendingChanges.isNotEmpty);
      return;
    }

    // 1:1: "More changes occurred while the request was running" — the raw data
    // belongs to the *old* text, so applying it as-is would misplace tokens. The
    // port drops the response and refetches instead of porting
    // `SparseMultilineTokens.applyEdit` (the port has no token areas to shift);
    // the observable outcome — tokens that match the current text — is the same,
    // and it is what upstream ends up with after the reschedule.
    if (pendingChanges.isNotEmpty || model.getVersionId() != requestVersion) {
      schedule();
      return;
    }

    _applyResponse(tokens);
    _rescheduleIfNeeded(pendingChanges.isNotEmpty);
  }

  /// 1:1: `rescheduleIfNeeded` (`documentSemanticTokens.ts:306-311`):
  /// "if (pendingChanges.length > 0 || providersChangedDuringRequest) &&
  /// !isScheduled() -> schedule".
  void _rescheduleIfNeeded(bool hadPendingChanges) {
    if ((hadPendingChanges || _providersChangedDuringRequest) &&
        !_scheduler.isScheduled) {
      schedule();
    }
  }

  /// 1:1: `_setDocumentSemanticTokens(provider, tokens, styling, pendingChanges)`
  /// for the "tokens applied" branch.
  ///
  /// 1:1: `_setDocumentSemanticTokens` disposes the response it replaces first
  /// (`documentSemanticTokens.ts:312-315`). The service did that when it
  /// accepted [tokens] (`SemanticTokensService._firstResult`), so this method
  /// only installs the new state and emits the change.
  void _applyResponse(SemanticTokens tokens) {
    _currentResponse = tokens;
    _isComplete = true;
    // Upstream resolves the styling from the answering provider
    // (`getStyling(provider)` -> `provider.getLegend()`); the service stamps
    // that legend on the winning result, so restyle with it when it differs
    // from the driver's construction-time styling.
    final SemanticTokenStyling effectiveStyling =
        tokens.legend == null ? styling : styling.withLegend(tokens.legend!);
    final List<SemanticTokenLine> lines = toSemanticTokenLines(
      tokens,
      effectiveStyling,
      languageId,
      diagnostics: _diagnostics,
    );
    _lineTokens.clear();
    for (final SemanticTokenLine line in lines) {
      _lineTokens[line.lineNumber] = SemanticTokenLineTokens(
        lineNumber: line.lineNumber,
        spans: line.spans,
      );
    }
    onDidChange?.call();
  }

  /// 1:1: `setSemanticTokens(null, isComplete)`.
  ///
  /// 1:1: the response being replaced/cleared is disposed before the token
  /// store changes (`documentSemanticTokens.ts:312-315`). A replacement goes
  /// through [_applyResponse], where the service has already disposed the
  /// response the new one replaces; clearing releases the current response
  /// here.
  void _setDocumentSemanticTokens(
    SemanticTokens? tokens, {
    required bool complete,
  }) {
    if (tokens == null) {
      service.releaseLastResultFor(model.document);
    }
    _currentResponse = tokens;
    _isComplete = complete;
    _lineTokens.clear();
    onDidChange?.call();
  }

  /// Releases the last response's `resultId`
  /// (`SemanticTokensResponse.dispose` -> `releaseDocumentSemanticTokens`).
  ///
  /// 1:1: `ModelSemanticColoring.dispose` disposes `_currentDocumentResponse`
  /// (`documentSemanticTokens.ts:216-222`). The service holds the resultId
  /// handshake, so release it unconditionally: the last accepted response can
  /// be newer than the applied `_currentResponse` (or exist with none when the
  /// version guard dropped it).
  void dispose() {
    _scheduler.cancel();
    _requestTokenSource?.cancel();
    _requestTokenSource = null;
    _pendingChanges.clear();
    _registrySubscription?.call();
    _registrySubscription = null;
    _disposeProviderChangeListeners();
    _relevantProviders.clear();
    service.releaseLastResultFor(model.document);
    _currentResponse = null;
    _isComplete = false;
    _lineTokens.clear();
  }
}
