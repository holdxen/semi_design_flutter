// Semantic-token providers and the feature service that drives them.
//
// 1:1 reference: VS Code `bfbf12b35b9`
//  * `src/vs/editor/common/languages.ts` — `DocumentSemanticTokensProvider`
//    (`getLegend`, `provideDocumentSemanticTokens(model, lastResultId, token)`,
//    `releaseDocumentSemanticTokens(resultId)`, `onDidChange?`). This revision
//    has **no** `resolveDocumentSemanticTokens` (verified against
//    `languages.ts:2558` and Monaco 0.57's `editor.api.d.ts:8598`), so the port
//    implements exactly the three-method contract;
//  * `src/vs/editor/contrib/semanticTokens/common/getSemanticTokens.ts`
//    (`getDocumentSemanticTokens`) — highest-priority provider group only, all
//    providers of that group asked in parallel. Results are visited in provider
//    order (upstream `orderedGroups(model)[0]`: highest score first, equal
//    scores later-registration-first): the first `result.error` encountered is
//    thrown even when a later provider returned tokens, and otherwise the first
//    result with actual tokens wins;
//  * `src/vs/editor/contrib/semanticTokens/browser/documentSemanticTokens.ts`
//    (`ModelSemanticColoring`) — the `lastResultId` handshake
//    (`provider === lastProvider ? lastResultId : null`) and
//    `releaseDocumentSemanticTokens` on replacement/dispose.
//
// The data types ([SemanticTokensLegend], [SemanticTokens], the `Edits` types,
// [decodeSemanticTokens], [encodeSemanticTokens], [applySemanticTokensEdits])
// live in `semantic_tokens_types.dart` and are re-exported here, so every
// existing `language/semantic_tokens.dart` import still sees them; this file
// only adds the provider contracts and the service.

import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import 'language_features.dart';
import 'semantic_tokens_types.dart';

export 'semantic_tokens_types.dart';

/// 1:1: `DocumentSemanticTokensProvider` (`languages.ts:2558`).
///
/// The port's provider interface is the *legacy* shape: it returns decoded
/// tokens. Providers that also support deltas implement
/// [SemanticTokensDeltaProvider] and receive `lastResultId`.
abstract interface class SemanticTokensProvider {
  SemanticTokensLegend get legend;

  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  );
}

/// Optional capability mirroring upstream's `lastResultId` argument,
/// `releaseDocumentSemanticTokens(resultId)` and `onDidChange`.
abstract interface class SemanticTokensDeltaProvider {
  /// Upstream `provideDocumentSemanticTokens(model, lastResultId, token)`:
  /// returns either full [SemanticTokens] or [SemanticTokensEdits].
  Future<Object?> provideDocumentSemanticTokensWithResultId(
    Document model,
    String? lastResultId,
    CancellationToken token,
  );

  /// Upstream `releaseDocumentSemanticTokens(resultId)`.
  void releaseDocumentSemanticTokens(String? resultId);

  /// Upstream `onDidChange`: fires when the provider's tokens changed and the
  /// model must re-request them.
  ///
  /// Upstream's `Event<void>` is `(listener) => IDisposable`; the port's
  /// listener-plus-disposable shape is [MonacoDisposable]. Null means the
  /// provider has no such event.
  MonacoDisposable Function(void Function() listener)? get onDidChange;
}

/// 1:1: `getDocumentSemanticTokens` (`getSemanticTokens.ts:49`).
///
/// Only the **highest-priority provider group** is queried; every provider in
/// that group is asked in parallel. Results are processed in provider order
/// (upstream `orderedGroups(model)[0]`: higher score first, equal scores
/// later-registration-first). A provider's error is rethrown as soon as it is
/// reached, before any later provider's tokens are considered; otherwise the
/// first result with tokens wins. When the last used provider answers with a
/// delta, it is applied to the previous raw data ([applySemanticTokensEdits])
/// and the merged array is re-decoded.
///
/// Like upstream, this entry point has no cancellation gate of its own: the
/// caller's [CancellationToken] is only forwarded to the providers
/// (`getSemanticTokens.ts:53`), and every result is visited regardless of its
/// state. Honouring the token is the provider's responsibility; the caller
/// (`ModelSemanticColoring`, here `SemanticTokenRendering`) drops stale results.
/// Provider results are normalized with [isSemanticTokens] /
/// [isSemanticTokensEdits] (`getSemanticTokens.ts:59-61`): a value that is
/// neither counts as a `null` result.
///
/// When the last used provider answers with a delta that cannot be applied, the
/// provider-order loop stops at that result (a later provider's tokens are not
/// considered): the previous response is disposed, the invalid edits' own
/// resultId is released, and [consumeInvalidDeltaRefresh] is set so the render
/// driver can mirror `rejectInvalidEdits(true)` (`documentSemanticTokens.ts:
/// 331-343`): clear the applied tokens and `schedule(0)` a full refresh.
class SemanticTokensService {
  SemanticTokensService([
    LanguageFeatureRegistry<SemanticTokensProvider>? registry,
  ]) : registry = registry ??
            LanguageFeatureRegistry<SemanticTokensProvider>();

  final LanguageFeatureRegistry<SemanticTokensProvider> registry;

  /// The provider/resultId pair the previous response came from
  /// (`_currentDocumentResponse` upstream).
  SemanticTokensProvider? _lastProvider;
  String? _lastResultId;
  List<int> _lastRawData = const <int>[];
  bool _invalidDeltaRefresh = false;

  /// Upstream `DocumentSemanticTokensResult.provider` of the last response.
  SemanticTokensProvider? get lastProvider => _lastProvider;

  /// Upstream `DocumentSemanticTokensResult.tokens.resultId`.
  String? get lastResultId => _lastResultId;

  /// The same request against a bare model + language id.
  ///
  /// `provideTokens` takes a `MonacoEditorController` because that is what the
  /// view layer owns; the render-side driver owns a `TextModel` instead, so it
  /// calls this entry point and both share one code path (upstream has a single
  /// `model`-based API, so this is the faithful shape).
  Future<SemanticTokens?> provideTokensForModel({
    required Document model,
    required String languageId,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<SemanticTokensProvider> providers =
        registry.highestPriorityGroupFor(languageId);
    if (providers.isEmpty) return null;
    // A new request starts from a clean slate; a previous request's
    // `requestFullRefresh` signal must not leak into this one.
    _invalidDeltaRefresh = false;

    final List<Future<Object?>> pending = <Future<Object?>>[
      for (final SemanticTokensProvider provider in providers)
        _provideOrNull(provider, model, effectiveToken),
    ];
    final List<Object?> results = await Future.wait(pending);
    return _firstResult(providers, results);
  }

  Future<SemanticTokens?> provideTokens({
    required MonacoEditorController controller,
    CancellationToken? token,
  }) =>
      provideTokensForModel(
        model: controller.model,
        languageId: controller.languageId,
        token: token,
      );

  /// `getDocumentSemanticTokens`'s post-processing (`getSemanticTokens.ts:67-77`).
  ///
  /// Visits results in provider order and mirrors upstream's loop exactly:
  ///
  /// ```ts
  /// for (const result of results) {
  ///     if (result.error) {
  ///         throw result.error;
  ///     }
  ///     if (result.tokens) {
  ///         return result;
  ///     }
  /// }
  /// ```
  ///
  /// So an error from an earlier provider in the group is thrown even when a
  /// later provider produced tokens, while tokens from an earlier provider win
  /// over an error from a later provider. The port returns `null` for
  /// upstream's trailing `results[0]` (a result with no tokens).
  SemanticTokens? _firstResult(
    List<SemanticTokensProvider> providers,
    List<Object?> results,
  ) {
    for (int i = 0; i < providers.length; i++) {
      final SemanticTokensProvider provider = providers[i];
      final Object? result = results[i];
      if (result is _ProviderFailure) {
        // Upstream checks `result.error` before `result.tokens` for each result
        // in provider order, so this error pre-empts any later provider's
        // tokens. (A token result from an earlier provider has already
        // returned above.)
        throw result.error;
      }
      if (result == null) continue;
      if (result is SemanticTokens) {
        // 1:1: `_setDocumentSemanticTokens` disposes the response it replaces
        // (`documentSemanticTokens.ts:312-315`) before installing the new one,
        // so the provider's previous result is released as soon as a new
        // response wins.
        _disposeLastResult();
        _lastProvider = provider;
        _lastResultId = result.resultId;
        _lastRawData = result.rawData;
        return result;
      }
      if (result is SemanticTokensEdits) {
        // Only the provider that produced the previous response may send a
        // delta (`provider === lastProvider ? lastResultId : null`).
        final bool sameProvider = identical(provider, _lastProvider);
        if (!sameProvider) continue;
        final List<int>? merged = applySemanticTokensEdits(
          _lastRawData,
          result,
        );
        if (merged == null) {
          // `rejectInvalidEdits(true)` (`documentSemanticTokens.ts:331-343`):
          // dispose the previous response and release the invalid edit's own
          // resultId, then drop the response and ask for full tokens again.
          // The loop returns here (`rejectInvalidEdits(true); return;`): a later
          // provider's full result is not considered.
          _disposeLastResult();
          _releaseResult(provider, result.resultId);
          // `requestFullRefresh` (`documentSemanticTokens.ts:335-341`); the
          // render driver clears its tokens and `schedule(0)`s a full refresh.
          _invalidDeltaRefresh = true;
          return null;
        }
        final List<int> mergedData = merged;
        // The response this delta replaces is disposed when the merged
        // response is installed (`documentSemanticTokens.ts:312-315`).
        _disposeLastResult();
        _lastProvider = provider;
        _lastResultId = result.resultId;
        _lastRawData = mergedData;
        return SemanticTokens(
          data: decodeSemanticTokens(mergedData, provider.legend),
          resultId: result.resultId,
          rawData: mergedData,
        );
      }
    }
    return null;
  }

  /// 1:1: `SemanticTokensResponse.dispose()` ->
  /// `provider.releaseDocumentSemanticTokens(resultId)`.
  void _releaseResult(SemanticTokensProvider provider, String? resultId) {
    if (provider is SemanticTokensDeltaProvider) {
      (provider as SemanticTokensDeltaProvider)
          .releaseDocumentSemanticTokens(resultId);
    }
  }

  /// 1:1: `if (this._currentDocumentResponse) dispose()`
  /// (`documentSemanticTokens.ts:312-315`): releases the response the service
  /// currently holds and forgets the delta handshake. A no-op when none is
  /// held.
  void _disposeLastResult() {
    final SemanticTokensProvider? provider = _lastProvider;
    if (provider != null) _releaseResult(provider, _lastResultId);
    _lastProvider = null;
    _lastResultId = null;
    _lastRawData = const <int>[];
  }

  /// Releases the last response's `resultId` (`releaseDocumentSemanticTokens`).
  void releaseLastResult() => _disposeLastResult();

  /// 1:1: `rejectInvalidEdits(true)`'s `requestFullRefresh` signal
  /// (`documentSemanticTokens.ts:335-341`).
  ///
  /// Set when the last request's delta could not be applied. The service has
  /// already disposed the previous response and released the invalid edits'
  /// own resultId, so the caller must mirror
  /// `this._model.tokenization.setSemanticTokens(null, true)` and
  /// `this._fetchDocumentSemanticTokens.schedule(0)`:
  /// `_setDocumentSemanticTokens(null, complete: true)` + `schedule(0)`.
  /// Reading the flag resets it; starting the next request also resets it.
  bool consumeInvalidDeltaRefresh() {
    final bool value = _invalidDeltaRefresh;
    _invalidDeltaRefresh = false;
    return value;
  }

  Future<Object?> _provideOrNull(
    SemanticTokensProvider provider,
    Document model,
    CancellationToken token,
  ) async {
    Object? result;
    try {
      if (provider is SemanticTokensDeltaProvider) {
        final SemanticTokensDeltaProvider deltaProvider =
            provider as SemanticTokensDeltaProvider;
        final bool sameProvider = identical(provider, _lastProvider);
        result = await deltaProvider.provideDocumentSemanticTokensWithResultId(
          model,
          sameProvider ? _lastResultId : null,
          token,
        );
      } else {
        result = await provider.provideDocumentSemanticTokens(model, token);
      }
    } catch (error) {
      return _ProviderFailure(error);
    }
    // 1:1: `getSemanticTokens.ts:59-61`:
    //   if (!result || (!isSemanticTokens(result) && !isSemanticTokensEdits(result))) {
    //       result = null;
    //   }
    // The delta-capable interface returns `Object?`, so a provider can hand
    // back something that is neither a token set nor an edit list. Upstream
    // treats such a value as `null`: it can neither win the provider-order loop
    // nor suppress a later provider's tokens.
    if (!isSemanticTokens(result) && !isSemanticTokensEdits(result)) {
      return null;
    }
    return result;
  }
}

/// Internal marker for a provider that threw
/// (`DocumentSemanticTokensResult.error`).
class _ProviderFailure {
  const _ProviderFailure(this.error);

  final Object error;
}
