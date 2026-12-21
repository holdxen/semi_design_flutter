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

  /// Legend of the highest-priority matching provider, or `null` when none
  /// matches. Mirrors upstream `_provideDocumentRangeSemanticTokensLegend`,
  /// which reads `providers[0].getLegend()`.
  SemanticTokensLegend? legendFor({
    required MonacoEditorController controller,
  }) {
    final List<DocumentRangeSemanticTokensProvider> providers = registry
        .topPriorityProvidersFor(controller.languageId);
    if (providers.isEmpty) return null;
    return providers.first.legend;
  }

  Future<SemanticTokens?> provideTokens({
    required MonacoEditorController controller,
    required Range range,
    CancellationToken? token,
  }) async {
    return provideTokensForModel(
      model: controller.model,
      languageId: controller.languageId,
      range: range,
      token: token,
    );
  }

  /// The same request against a bare model + language id.
  ///
  /// Mirrors the document-wide service's model-based entry point so controller-
  /// free drivers (the viewport renderer) share one code path with the view.
  ///
  /// 1:1: `getDocumentRangeSemanticTokens` (`getSemanticTokens.ts:106-139`):
  ///   * every top-group provider is invoked before any of them is awaited
  ///     (`Promise.all` at :110);
  ///   * a provider that throws is turned into a null result
  ///     (`onUnexpectedExternalError`, :114-117), so one failing provider
  ///     neither rejects the request nor hides a later provider's tokens;
  ///   * all results are awaited, then the first result with tokens in
  ///     **provider order** (not completion order) wins (:127-131);
  ///   * the service itself has no pre/post cancellation check. Upstream only
  ///     forwards `token` to the providers (:113); each provider is responsible
  ///     for honouring it (and the viewport driver drops stale results).
  Future<SemanticTokens?> provideTokensForModel({
    required Document model,
    required String languageId,
    required Range range,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<DocumentRangeSemanticTokensProvider> providers = registry
        .topPriorityProvidersFor(languageId);
    if (providers.isEmpty) return null;
    // Get tokens from all providers at the same time.
    final List<SemanticTokens?> results = await Future.wait(
      <Future<SemanticTokens?>>[
        for (final DocumentRangeSemanticTokensProvider provider in providers)
          _provideOrNull(provider, model, range, effectiveToken),
      ],
    );
    // Try to return the first result with actual tokens.
    for (final SemanticTokens? tokens in results) {
      if (tokens != null) return tokens;
    }
    // Upstream returns `results[0]` (a result with no tokens) when every
    // provider returned null; the port's `SemanticTokens?` projection is null.
    return null;
  }

  /// `try { result = await provider.provideDocumentRangeSemanticTokens(...); }
  /// catch (err) { onUnexpectedExternalError(err); result = null; }`
  /// (`getSemanticTokens.ts:112-117`). Also mirrors the following
  /// `!isSemanticTokens(result) => null` discriminant, which the port's typed
  /// `SemanticTokens?` return already enforces. A failing provider contributes
  /// null and cannot reject the shared request.
  Future<SemanticTokens?> _provideOrNull(
    DocumentRangeSemanticTokensProvider provider,
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    try {
      return await provider.provideDocumentRangeSemanticTokens(
        model,
        range,
        token,
      );
    } catch (_) {
      // `onUnexpectedExternalError(err)`; result = null.
      return null;
    }
  }
}
