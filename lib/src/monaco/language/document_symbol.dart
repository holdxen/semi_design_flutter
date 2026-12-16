// Document-symbol providers and the service that merges them.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

class DocumentSymbol {
  const DocumentSymbol({
    required this.name,
    required this.range,
    required this.selectionRange,
    this.detail,
    this.kind,
    this.children = const <DocumentSymbol>[],
  });

  final String name;
  final String? detail;
  final String? kind;

  /// Full range of the symbol (including its body).
  final Range range;

  /// Range used when the symbol is selected/revealed.
  final Range selectionRange;

  final List<DocumentSymbol> children;
}

abstract interface class DocumentSymbolProvider {
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  );
}

class DocumentSymbolService {
  DocumentSymbolService([
    LanguageFeatureRegistry<DocumentSymbolProvider>? registry,
  ]) : registry = registry ?? LanguageFeatureRegistry<DocumentSymbolProvider>();

  final LanguageFeatureRegistry<DocumentSymbolProvider> registry;

  Future<List<DocumentSymbol>> provideSymbols({
    required MonacoEditorController controller,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<DocumentSymbol> result = <DocumentSymbol>[];
    for (final DocumentSymbolProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) break;
      try {
        final List<DocumentSymbol>? symbols =
            await provider.provideDocumentSymbols(
          controller.model,
          effectiveToken,
        );
        if (symbols != null && !effectiveToken.isCancelled) {
          result.addAll(symbols);
        }
      } catch (_) {
        continue;
      }
    }
    return result;
  }
}
