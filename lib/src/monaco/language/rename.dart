// Rename provider + feature service. Edits use the shared MonacoTextEdit shape.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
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

/// Result of `prepareRename`: the range/placeholder to edit and an optional
/// reason the rename is not allowed.
class RenamePrepareResult {
  const RenamePrepareResult({this.range, this.placeholder, this.rejectReason});

  final Range? range;
  final String? placeholder;
  final String? rejectReason;
}

/// Optional capability allowing a provider to reject a rename and supply the
/// range/placeholder before the input is shown.
abstract interface class RenamePrepareProvider {
  Future<RenamePrepareResult?> prepareRename(
    Document model,
    Position position,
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
    for (final RenameProvider provider in registry.providersFor(
      controller.languageId,
    )) {
      if (effectiveToken.isCancelled) return null;
      try {
        final List<MonacoTextEdit>? edits = await provider.provideRenameEdits(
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

  Future<RenamePrepareResult?> prepareRename({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    for (final RenameProvider provider in registry.providersFor(
      controller.languageId,
    )) {
      if (effectiveToken.isCancelled) return null;
      if (provider is! RenamePrepareProvider) continue;
      try {
        final RenamePrepareResult? result =
            await (provider as RenamePrepareProvider).prepareRename(
              controller.model,
              position,
              effectiveToken,
            );
        if (result != null && !effectiveToken.isCancelled) return result;
      } catch (_) {
        continue;
      }
    }
    return null;
  }
}
