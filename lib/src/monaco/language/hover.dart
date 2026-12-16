// Hover providers and one feature service that merges them.
//
// The provider receives the model, model position and a cancellation token;
// providers are consulted in priority order and the first non-null result wins.
// Rendering is intentionally left to the widget layer (SemiCodeEditor).
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

class MonacoHover {
  const MonacoHover({required this.contents, this.range});

  /// Markdown/plain text shown to the user.
  final String contents;

  /// Optional model range the hover applies to.
  final Range? range;
}

abstract interface class HoverProvider {
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  );
}

class HoverService {
  HoverService([LanguageFeatureRegistry<HoverProvider>? registry])
      : registry = registry ?? LanguageFeatureRegistry<HoverProvider>();

  final LanguageFeatureRegistry<HoverProvider> registry;

  Future<MonacoHover?> provideHover({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    for (final HoverProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) return null;
      try {
        final MonacoHover? result = await provider.provideHover(
          controller.model,
          position,
          effectiveToken,
        );
        if (result != null && !effectiveToken.isCancelled) return result;
      } catch (_) {
        // A failing provider must not take down other hover providers.
        continue;
      }
    }
    return null;
  }
}
