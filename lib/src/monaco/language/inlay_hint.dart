// Inlay-hint providers and their feature service.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

enum InlayHintKind { type, parameter, other }

class MonacoInlayHint {
  const MonacoInlayHint({
    required this.position,
    required this.label,
    this.kind = InlayHintKind.other,
    this.paddingLeft = true,
    this.paddingRight = true,
  });

  final Position position;
  final String label;
  final InlayHintKind kind;
  final bool paddingLeft;
  final bool paddingRight;
}

abstract interface class InlayHintProvider {
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  );
}

class InlayHintService {
  InlayHintService([LanguageFeatureRegistry<InlayHintProvider>? registry])
      : registry = registry ?? LanguageFeatureRegistry<InlayHintProvider>();

  final LanguageFeatureRegistry<InlayHintProvider> registry;

  Future<List<MonacoInlayHint>> provideHints({
    required MonacoEditorController controller,
    required Range range,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<MonacoInlayHint> result = <MonacoInlayHint>[];
    for (final InlayHintProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) break;
      try {
        final List<MonacoInlayHint>? hints = await provider.provideInlayHints(
          controller.model,
          range,
          effectiveToken,
        );
        if (hints != null && !effectiveToken.isCancelled) {
          result.addAll(hints);
        }
      } catch (_) {
        continue;
      }
    }
    return result;
  }
}
