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

/// Formatting options passed to on-type formatting providers.
///
/// Mirrors upstream `FormattingOptions` (`tabSize`, `insertSpaces`); the
/// defaults match the editor defaults used elsewhere in this package.
class MonacoFormattingOptions {
  const MonacoFormattingOptions({this.tabSize = 4, this.insertSpaces = true});

  /// Size of a tab in spaces.
  final int tabSize;

  /// Whether spaces are preferred over tabs.
  final bool insertSpaces;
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

abstract interface class DocumentRangeFormattingProvider {
  Future<List<MonacoTextEdit>?> provideDocumentRangeFormattingEdits(
    Document model,
    Range range,
    CancellationToken token,
  );
}

class DocumentRangeFormattingService {
  DocumentRangeFormattingService([
    LanguageFeatureRegistry<DocumentRangeFormattingProvider>? registry,
  ]) : registry = registry ??
            LanguageFeatureRegistry<DocumentRangeFormattingProvider>();

  final LanguageFeatureRegistry<DocumentRangeFormattingProvider> registry;

  Future<List<MonacoTextEdit>?> provideFormatting({
    required MonacoEditorController controller,
    required Range range,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    for (final DocumentRangeFormattingProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) return null;
      try {
        final List<MonacoTextEdit>? edits =
            await provider.provideDocumentRangeFormattingEdits(
          controller.model,
          range,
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
