// Document color providers and the service that merges them.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

class MonacoColor {
  const MonacoColor(this.argb);

  /// Premultiplied ARGB, matching Flutter's `Color.toARGB32` convention.
  final int argb;
}

class MonacoColorInformation {
  const MonacoColorInformation({required this.range, required this.color});

  final Range range;
  final MonacoColor color;
}

abstract interface class DocumentColorProvider {
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  );
}

class DocumentColorService {
  DocumentColorService([
    LanguageFeatureRegistry<DocumentColorProvider>? registry,
  ]) : registry = registry ??
            LanguageFeatureRegistry<DocumentColorProvider>();

  final LanguageFeatureRegistry<DocumentColorProvider> registry;

  Future<List<MonacoColorInformation>> provideColors({
    required MonacoEditorController controller,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<MonacoColorInformation> result = <MonacoColorInformation>[];
    for (final DocumentColorProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) break;
      try {
        final List<MonacoColorInformation>? colors =
            await provider.provideDocumentColors(
          controller.model,
          effectiveToken,
        );
        if (colors != null && !effectiveToken.isCancelled) {
          result.addAll(colors);
        }
      } catch (_) {
        continue;
      }
    }
    return result;
  }
}
