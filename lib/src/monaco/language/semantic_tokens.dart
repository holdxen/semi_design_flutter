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
//    providers of that group asked in parallel, "first result with actual
//    tokens or the first result which threw an error (!!)";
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
/// that group is asked in parallel and the first non-null result (in priority
/// order) wins. A provider that throws counts as a null result. When the last
/// used provider answers with a delta, it is applied to the previous raw data
/// ([applySemanticTokensEdits]) and the merged array is re-decoded.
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

    final List<Future<Object?>> pending = <Future<Object?>>[
      for (final SemanticTokensProvider provider in providers)
        _provideOrNull(provider, model, effectiveToken),
    ];
    final List<Object?> results = await Future.wait(pending);
    if (effectiveToken.isCancelled) return null;
    return _firstResult(providers, results, effectiveToken);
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

  /// `getDocumentSemanticTokens`'s post-processing: first tokens win, then the
  /// first error is rethrown, then the first (empty) result is returned.
  SemanticTokens? _firstResult(
    List<SemanticTokensProvider> providers,
    List<Object?> results,
    CancellationToken token,
  ) {
    if (token.isCancelled) return null;
    // `getDocumentSemanticTokens` (getSemanticTokens.ts:71-88): "Try to return
    // the first result with actual tokens or the first result which threw an
    // error (!!)". The error is only rethrown when no provider in the group
    // produced tokens.
    Object? firstError;
    for (int i = 0; i < providers.length; i++) {
      final SemanticTokensProvider provider = providers[i];
      final Object? result = results[i];
      if (result is _ProviderFailure) {
        firstError ??= result.error;
        continue;
      }
      if (result == null) continue;
      if (result is SemanticTokens) {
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
          // `rejectInvalidEdits(true)`: drop the response and ask again.
          _lastProvider = null;
          _lastResultId = null;
          _lastRawData = const <int>[];
          continue;
        }
        _lastProvider = provider;
        _lastResultId = result.resultId;
        _lastRawData = merged;
        return SemanticTokens(
          data: decodeSemanticTokens(merged, provider.legend),
          resultId: result.resultId,
          rawData: merged,
        );
      }
    }
    if (firstError != null) throw firstError;
    return null;
  }

  /// Releases the last response's `resultId` (`releaseDocumentSemanticTokens`).
  void releaseLastResult() {
    final SemanticTokensProvider? provider = _lastProvider;
    final String? resultId = _lastResultId;
    if (provider is SemanticTokensDeltaProvider) {
      (provider as SemanticTokensDeltaProvider)
          .releaseDocumentSemanticTokens(resultId);
    }
    _lastProvider = null;
    _lastResultId = null;
    _lastRawData = const <int>[];
  }

  Future<Object?> _provideOrNull(
    SemanticTokensProvider provider,
    Document model,
    CancellationToken token,
  ) async {
    try {
      if (provider is SemanticTokensDeltaProvider) {
        final SemanticTokensDeltaProvider deltaProvider =
            provider as SemanticTokensDeltaProvider;
        final bool sameProvider = identical(provider, _lastProvider);
        return await deltaProvider.provideDocumentSemanticTokensWithResultId(
          model,
          sameProvider ? _lastResultId : null,
          token,
        );
      }
      return await provider.provideDocumentSemanticTokens(model, token);
    } catch (error) {
      return _ProviderFailure(error);
    }
  }
}

/// Internal marker for a provider that threw
/// (`DocumentSemanticTokensResult.error`).
class _ProviderFailure {
  const _ProviderFailure(this.error);

  final Object error;
}
