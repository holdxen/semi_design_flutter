// Document-range semantic-token providers and their feature service.
//
// Mirrors upstream `getDocumentRangeSemanticTokens` (getSemanticTokens.ts):
// only the highest-priority provider group (all providers sharing the top
// priority) is queried, and every provider in that group is asked at the same
// time (`Promise.all`). Results are then visited in provider order and the
// first non-null token result wins; providers that throw count as null results
// (`onUnexpectedExternalError`) and never reject the request. Unlike the
// document-wide semantic-token service, lower-priority groups are never
// consulted. `getDocumentRangeSemanticTokens` has no cancellation gate of its
// own: the caller's token is only forwarded to the providers.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';
import 'semantic_tokens.dart' show SemanticTokens, SemanticTokensLegend;

// 1:1: `DocumentRangeSemanticTokensProvider` (`languages.ts:2565`):
//
//     export interface DocumentRangeSemanticTokensProvider {
//         readonly onDidChange?: Event<void>;
//         getLegend(): SemanticTokensLegend;
//         provideDocumentRangeSemanticTokens(model, range, token): ProviderResult<SemanticTokens>;
//     }
//
// `onDidChange` is optional upstream, so it is exposed as a separate capability
// ([DocumentRangeSemanticTokensChangeNotifier]) instead of a required member of
// the provider interface: adding a required getter would break every existing
// implementer (the LSP adapter included).
abstract interface class DocumentRangeSemanticTokensProvider {
  SemanticTokensLegend get legend;

  Future<SemanticTokens?> provideDocumentRangeSemanticTokens(
    Document model,
    Range range,
    CancellationToken token,
  );
}

/// 1:1: `DocumentRangeSemanticTokensProvider.onDidChange?: Event<void>`.
///
/// `viewportSemanticTokens.test.ts` ("DocumentRangeSemanticTokens provider
/// onDidChange event should trigger refresh") relies on it: firing the event
/// cancels the outstanding requests and re-arms the viewport scheduler.
abstract interface class DocumentRangeSemanticTokensChangeNotifier {
  /// Registers [listener] for "the provider's tokens changed"; the returned
  /// disposable unregisters it. Null means the provider has no such event.
  ///
  /// Upstream's `Event<void>` is `(listener) => IDisposable`, so the getter
  /// returns a function that subscribes and hands back the port's
  /// [MonacoDisposable].
  MonacoDisposable Function(void Function() listener)? get onDidChange;
}

/// 1:1: `DocumentRangeSemanticTokensResult` (`getSemanticTokens.ts:145-150`):
/// the provider that answered together with its tokens (which may be `null`
/// when every provider in the top group returned none — upstream returns
/// `results[0]` even then).
///
/// The result's [provider] is what upstream uses to resolve the styling
/// (`this._semanticTokensStylingService.getStyling(provider)` in
/// `viewportSemanticTokens.ts:179-181`) and the legend
/// (`result.provider.getLegend()`, `getSemanticTokens.ts:188-226`).
class DocumentRangeSemanticTokensResult {
  const DocumentRangeSemanticTokensResult({
    required this.provider,
    this.tokens,
  });

  /// Upstream `DocumentRangeSemanticTokensResult.provider`.
  final DocumentRangeSemanticTokensProvider provider;

  /// Upstream `DocumentRangeSemanticTokensResult.tokens`; `null` when the
  /// provider returned no tokens (or threw).
  final SemanticTokens? tokens;

  /// `provider.getLegend()` — the legend the answering provider declared.
  SemanticTokensLegend get legend => provider.legend;
}

class DocumentRangeSemanticTokensService {
  DocumentRangeSemanticTokensService([
    LanguageFeatureRegistry<DocumentRangeSemanticTokensProvider>? registry,
  ]) : registry =
           registry ??
           LanguageFeatureRegistry<DocumentRangeSemanticTokensProvider>();

  final LanguageFeatureRegistry<DocumentRangeSemanticTokensProvider> registry;

  /// Whether any provider matches [languageId] (`hasDocumentRangeSemanticTokensProvider`).
  bool hasProvidersFor(String languageId) =>
      registry.hasProvidersFor(languageId);

  /// Candidate-scoring counterpart of [hasProvidersFor]: whether any
  /// registration scores > 0 for [candidate] — upstream
  /// `hasDocumentRangeSemanticTokensProvider` is `providers.has(model)`
  /// (`getSemanticTokens.ts:96-98`), and `LanguageFeatureRegistry.has(model)`
  /// is `_score > 0` over the model candidate (`languageFeatureRegistry.ts
  /// :92-94,171-189`). Production gates use this; the language-id-only
  /// [hasProvidersFor] is kept for legacy callers and tests.
  bool hasProvidersForCandidate(LanguageFeatureCandidate candidate) =>
      registry.hasProvidersForCandidate(candidate);

  /// Legend of the highest-priority matching provider, or `null` when none
  /// matches.
  ///
  /// 1:1: `_provideDocumentRangeSemanticTokensLegend`'s no-range branch
  /// (`getSemanticTokens.ts:196-229`): a single provider (or a call without a
  /// range, where the provider that would answer cannot be known yet) returns
  /// `providers[0].getLegend()`. When several top-group providers match and a
  /// range is known, upstream instead queries the range and reads
  /// `result.provider.getLegend()`; use [legendForRange] for that case.
  SemanticTokensLegend? legendFor({
    required MonacoEditorController controller,
  }) {
    // `_provideDocumentRangeSemanticTokensLegend` selects through
    // `getDocumentRangeSemanticTokensProviders` = `providers.orderedGroups
    // (model)` first group (`getSemanticTokens.ts:100-102`), i.e. the
    // candidate-scored top group for the controller's model.
    final List<DocumentRangeSemanticTokensProvider> providers = registry
        .topPriorityProvidersForCandidate(controller.languageFeatureCandidate);
    if (providers.isEmpty) return null;
    return providers.first.legend;
  }

  /// 1:1: `_provideDocumentRangeSemanticTokensLegend` with a range
  /// (`getSemanticTokens.ts:210-226`).
  ///
  /// * no top-group provider -> `null` (`undefined` upstream);
  /// * exactly one provider -> its legend, without issuing a request;
  /// * several providers -> query the range and return the legend of the
  ///   provider whose result won (`result.provider.getLegend()`). When every
  ///   provider returned `null` tokens upstream still returns `results[0]`, so
  ///   the first provider's legend is returned.
  Future<SemanticTokensLegend?> legendForRange({
    required MonacoEditorController controller,
    required Range range,
    CancellationToken? token,
  }) async {
    final List<DocumentRangeSemanticTokensProvider> providers = registry
        .topPriorityProvidersForCandidate(controller.languageFeatureCandidate);
    if (providers.isEmpty) return null;
    if (providers.length == 1) return providers.first.legend;
    final DocumentRangeSemanticTokensResult? result =
        await provideResultForModel(
          model: controller.model,
          languageId: controller.languageId,
          documentUri: controller.documentUri,
          range: range,
          token: token,
        );
    if (result == null) return null;
    return result.provider.legend;
  }

  Future<SemanticTokens?> provideTokens({
    required MonacoEditorController controller,
    required Range range,
    CancellationToken? token,
  }) async {
    final DocumentRangeSemanticTokensResult? result =
        await provideResultForModel(
          model: controller.model,
          languageId: controller.languageId,
          documentUri: controller.documentUri,
          range: range,
          token: token,
        );
    return _stampLegend(result);
  }

  /// 1:1: `getDocumentRangeSemanticTokens` (`getSemanticTokens.ts:156-192`),
  /// returning the full [`DocumentRangeSemanticTokensResult`] (provider +
  /// tokens) so the caller can resolve the answering provider's styling/legend.
  ///
  /// Every top-group provider is invoked before any of them is awaited
  /// (`Promise.all`); a provider that throws is turned into a `null` result
  /// (`onUnexpectedExternalError`); results are then visited in provider order
  /// and the first non-null token result wins. When every provider returned
  /// null, upstream returns `results[0]` (a result whose `tokens` is null);
  /// this method does the same. No top-group provider means `null`.
  Future<DocumentRangeSemanticTokensResult?> provideResultForModel({
    required Document model,
    required String languageId,
    // `model.uri` stand-in (`MonacoEditorController.documentUri`): null leaves
    // the candidate URI null, so every `scheme` / `pattern` / `globPattern`
    // filter scores 0 and only language/notebook-only selectors match — the
    // plain-language behaviour callers without a URI had before.
    String? documentUri,
    required Range range,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<DocumentRangeSemanticTokensProvider> providers = registry
        .topPriorityProvidersForCandidate(
          LanguageFeatureCandidate.forDocument(
            languageId: languageId,
            documentUri: documentUri,
            modelValueLength: model.getValueLengthInRange(
              model.getFullModelRange(),
            ),
            isForSimpleWidget: model.isForSimpleWidget,
          ),
        );
    if (providers.isEmpty) return null;
    // Get tokens from all providers at the same time.
    final List<DocumentRangeSemanticTokensResult> results =
        await Future.wait(<Future<DocumentRangeSemanticTokensResult>>[
          for (final DocumentRangeSemanticTokensProvider provider in providers)
            _provideResultOrNull(provider, model, range, effectiveToken),
        ]);
    // Try to return the first result with actual tokens.
    for (final DocumentRangeSemanticTokensResult result in results) {
      if (result.tokens != null) return result;
    }
    // Upstream returns `results[0]` (a result with no tokens) when every
    // provider returned null.
    return results.first;
  }

  Future<DocumentRangeSemanticTokensResult?> provideResult({
    required MonacoEditorController controller,
    required Range range,
    CancellationToken? token,
  }) => provideResultForModel(
    model: controller.model,
    languageId: controller.languageId,
    documentUri: controller.documentUri,
    range: range,
    token: token,
  );

  /// The same request against a bare model + language id.
  ///
  /// Mirrors the document-wide service's model-based entry point so controller-
  /// free drivers (the viewport renderer) share one code path with the view.
  /// This is `provideResultForModel` projected to the winning tokens; the
  /// returned tokens carry the answering provider's legend ([SemanticTokens
  /// .legend]) so a viewport driver can apply per-provider styling
  /// (`getStyling(provider)` upstream) without knowing the result's provider.
  Future<SemanticTokens?> provideTokensForModel({
    required Document model,
    required String languageId,
    String? documentUri,
    required Range range,
    CancellationToken? token,
  }) async {
    final DocumentRangeSemanticTokensResult? result =
        await provideResultForModel(
          model: model,
          languageId: languageId,
          documentUri: documentUri,
          range: range,
          token: token,
        );
    return _stampLegend(result);
  }

  /// Stamps [result]'s answering provider legend on its tokens
  /// (`provider.getLegend()`, what upstream's `getStyling(provider)` reads).
  SemanticTokens? _stampLegend(DocumentRangeSemanticTokensResult? result) {
    final SemanticTokens? tokens = result?.tokens;
    if (tokens == null || result == null) return null;
    return tokens.withLegend(result.provider.legend);
  }

  /// `try { result = await provider.provideDocumentRangeSemanticTokens(...); }
  /// catch (err) { onUnexpectedExternalError(err); result = null; }`
  /// (`getSemanticTokens.ts:161-166`). Also mirrors the following
  /// `!isSemanticTokens(result) => null` discriminant, which the port's typed
  /// `SemanticTokens?` return already enforces. A failing provider contributes
  /// `DocumentRangeSemanticTokensResult(provider, null)` and cannot reject the
  /// shared request.
  Future<DocumentRangeSemanticTokensResult> _provideResultOrNull(
    DocumentRangeSemanticTokensProvider provider,
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    SemanticTokens? tokens;
    try {
      tokens = await provider.provideDocumentRangeSemanticTokens(
        model,
        range,
        token,
      );
    } catch (_) {
      // `onUnexpectedExternalError(err)`; result = null.
      tokens = null;
    }
    return DocumentRangeSemanticTokensResult(
      provider: provider,
      tokens: tokens,
    );
  }

}
