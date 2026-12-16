// Rename provider + feature service. Edits use the shared MonacoTextEdit shape.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import 'formatting.dart' show MonacoTextEdit;
import 'language_features.dart';

abstract interface class RenameProvider {
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  );
}

class RenameService {
  RenameService([LanguageFeatureRegistry<RenameProvider>? registry])
      : registry = registry ?? LanguageFeatureRegistry<RenameProvider>();

  final LanguageFeatureRegistry<RenameProvider> registry;

  Future<List<MonacoTextEdit>?> provideRename({
    required MonacoEditorController controller,
    required Position position,
    required String newName,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    for (final RenameProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) return null;
      try {
        final List<MonacoTextEdit>? edits =
            await provider.provideRenameEdits(
          controller.model,
          position,
          newName,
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
