// Hover providers and one feature service that merges them.
//
// The provider receives the model, model position and a cancellation token;
// providers are consulted in priority order; all non-null results are merged.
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
    final List<String> contents = <String>[];
    Range? range;
    for (final HoverProvider provider in registry.providersFor(
      controller.languageId,
    )) {
      if (effectiveToken.isCancelled) break;
      try {
        final MonacoHover? result = await provider.provideHover(
          controller.model,
          position,
          effectiveToken,
        );
        if (result != null &&
            result.contents.isNotEmpty &&
            !effectiveToken.isCancelled) {
          contents.add(result.contents);
          range ??= result.range;
        }
      } catch (_) {
        // A failing provider must not take down other hover providers.
        continue;
      }
    }
    if (contents.isEmpty) return null;
    return MonacoHover(contents: contents.join('\n\n---\n\n'), range: range);
  }
}
