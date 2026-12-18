// Document-range semantic-token providers and their feature service.
//
// Mirrors upstream `getDocumentRangeSemanticTokens` (getSemanticTokens.ts):
// only the highest-priority provider group (all providers sharing the top
// priority) is queried; the first non-null token result in priority order wins;
// providers that throw count as null results. Unlike the document-wide
// semantic-token service, lower-priority groups are never consulted.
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
    for (final DocumentRangeSemanticTokensProvider provider in providers) {
      if (effectiveToken.isCancelled) return null;
      try {
        final SemanticTokens? tokens = await provider
            .provideDocumentRangeSemanticTokens(
              model,
              range,
              effectiveToken,
            );
        if (tokens != null && !effectiveToken.isCancelled) return tokens;
      } catch (_) {
        continue;
      }
    }
    return null;
  }
}
