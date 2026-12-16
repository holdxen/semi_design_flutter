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

abstract interface class DocumentRangeSemanticTokensProvider {
  SemanticTokensLegend get legend;

  Future<SemanticTokens?> provideDocumentRangeSemanticTokens(
    Document model,
    Range range,
    CancellationToken token,
  );
}

class DocumentRangeSemanticTokensService {
  DocumentRangeSemanticTokensService([
    LanguageFeatureRegistry<DocumentRangeSemanticTokensProvider>? registry,
  ]) : registry =
           registry ??
           LanguageFeatureRegistry<DocumentRangeSemanticTokensProvider>();

  final LanguageFeatureRegistry<DocumentRangeSemanticTokensProvider> registry;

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
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<DocumentRangeSemanticTokensProvider> providers = registry
        .topPriorityProvidersFor(controller.languageId);
    for (final DocumentRangeSemanticTokensProvider provider in providers) {
      if (effectiveToken.isCancelled) return null;
      try {
        final SemanticTokens? tokens = await provider
            .provideDocumentRangeSemanticTokens(
              controller.model,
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
