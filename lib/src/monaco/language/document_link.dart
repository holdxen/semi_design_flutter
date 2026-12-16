// Document-link providers and their feature service.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

class MonacoDocumentLink {
  const MonacoDocumentLink({
    required this.range,
    this.target,
    this.tooltip,
  });

  final Range range;
  final String? target;
  final String? tooltip;
}

abstract interface class DocumentLinkProvider {
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  );
}

class DocumentLinkService {
  DocumentLinkService([
    LanguageFeatureRegistry<DocumentLinkProvider>? registry,
  ]) : registry = registry ??
            LanguageFeatureRegistry<DocumentLinkProvider>();

  final LanguageFeatureRegistry<DocumentLinkProvider> registry;

  Future<List<MonacoDocumentLink>> provideLinks({
    required MonacoEditorController controller,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<MonacoDocumentLink> result = <MonacoDocumentLink>[];
    for (final DocumentLinkProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) break;
      try {
        final List<MonacoDocumentLink>? links =
            await provider.provideDocumentLinks(
          controller.model,
          effectiveToken,
        );
        if (links != null && !effectiveToken.isCancelled) {
          result.addAll(links);
        }
      } catch (_) {
        continue;
      }
    }
    return result;
  }
}
