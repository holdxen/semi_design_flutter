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
    this.suppressSuggestions = false,
  });

  final String insertText;

  /// Optional replacement range; defaults to the caret in the UI.
  final Range? range;

  final String? filterText;

  /// `InlineCompletion.suppressSuggestions`: while this suggestion is visible
  /// the suggest widget is not shown automatically
  /// (`canShowQuickSuggest` in `contrib/suggest/browser/suggestModel.ts`).
  final bool suppressSuggestions;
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

/// `InlineCompletionTriggerKind` (`common/languages.ts`): `Automatic` requests
/// follow typing, `Explicit` requests come from the trigger command.
enum InlineCompletionTriggerKind { automatic, explicit }

/// `InlineCompletionContext` (`common/languages.ts`), reduced to the trigger
/// kind the port uses.
class InlineCompletionContext {
  const InlineCompletionContext({
    this.triggerKind = InlineCompletionTriggerKind.automatic,
  });

  final InlineCompletionTriggerKind triggerKind;
}

/// Optional capability for [InlineCompletionProvider] implementations that
/// want the trigger context. The base interface stays source-compatible with
/// existing providers; the service prefers this method when present
/// (upstream providers always receive the context).
abstract interface class InlineCompletionContextProvider {
  Future<InlineCompletionList?> provideInlineCompletionsWithContext(
    Document model,
    Position position,
    InlineCompletionContext context,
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
    InlineCompletionContext context = const InlineCompletionContext(),
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    for (final InlineCompletionProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) return const <MonacoInlineCompletion>[];
      try {
        final InlineCompletionContextProvider? contextual =
            provider is InlineCompletionContextProvider
            ? provider as InlineCompletionContextProvider
            : null;
        final InlineCompletionList? list = contextual != null
            ? await contextual.provideInlineCompletionsWithContext(
                controller.model,
                position,
                context,
                effectiveToken,
              )
            : await provider.provideInlineCompletions(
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
