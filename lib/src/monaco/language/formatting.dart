// Document formatting providers and their feature service.
//
// A provider returns a list of text edits in model coordinates; the caller
// (controller command/UI) applies them. This file only owns provider selection,
// cancellation and error isolation. Range/on-type formatting variants can be
// added alongside this interface later.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

class MonacoTextEdit {
  const MonacoTextEdit({required this.range, required this.newText});

  final Range range;
  final String newText;
}

abstract interface class DocumentFormattingProvider {
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  );
}

class DocumentFormattingService {
  DocumentFormattingService([
    LanguageFeatureRegistry<DocumentFormattingProvider>? registry,
  ]) : registry =
            registry ?? LanguageFeatureRegistry<DocumentFormattingProvider>();

  final LanguageFeatureRegistry<DocumentFormattingProvider> registry;

  Future<List<MonacoTextEdit>?> provideFormatting({
    required MonacoEditorController controller,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    for (final DocumentFormattingProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) return null;
      try {
        final List<MonacoTextEdit>? edits =
            await provider.provideDocumentFormattingEdits(
          controller.model,
          effectiveToken,
        );
        if (edits != null && edits.isNotEmpty && !effectiveToken.isCancelled) {
          return edits;
        }
      } catch (_) {
        continue;
      }
    }
    return null;
  }
}
