// Inline-completion providers and their feature service.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

class MonacoInlineCompletion {
  const MonacoInlineCompletion({
    required this.insertText,
    this.range,
    this.filterText,
  });

  final String insertText;

  /// Optional replacement range; defaults to the caret in the UI.
  final Range? range;

  final String? filterText;
}

class InlineCompletionList {
  const InlineCompletionList({required this.items});

  final List<MonacoInlineCompletion> items;
}

abstract interface class InlineCompletionProvider {
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  );
}

class InlineCompletionService {
  InlineCompletionService([
    LanguageFeatureRegistry<InlineCompletionProvider>? registry,
  ]) : registry = registry ??
            LanguageFeatureRegistry<InlineCompletionProvider>();

  final LanguageFeatureRegistry<InlineCompletionProvider> registry;

  Future<List<MonacoInlineCompletion>> provideCompletions({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    for (final InlineCompletionProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) return const <MonacoInlineCompletion>[];
      try {
        final InlineCompletionList? list =
            await provider.provideInlineCompletions(
          controller.model,
          position,
          effectiveToken,
        );
        if (list != null &&
            list.items.isNotEmpty &&
            !effectiveToken.isCancelled) {
          return list.items;
        }
      } catch (_) {
        continue;
      }
    }
    return const <MonacoInlineCompletion>[];
  }
}
