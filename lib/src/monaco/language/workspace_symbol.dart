// Workspace-symbol providers and their feature service.
import '../controller/monaco_editor_controller.dart';
import 'language_features.dart';
import 'navigation.dart' show MonacoLocation;

class WorkspaceSymbol {
  const WorkspaceSymbol({
    required this.name,
    required this.location,
    this.kind,
    this.containerName,
  });

  final String name;
  final String? kind;
  final String? containerName;
  final MonacoLocation location;
}

abstract interface class WorkspaceSymbolProvider {
  Future<List<WorkspaceSymbol>?> provideWorkspaceSymbols(
    String query,
    CancellationToken token,
  );
}

class WorkspaceSymbolService {
  WorkspaceSymbolService([
    LanguageFeatureRegistry<WorkspaceSymbolProvider>? registry,
  ]) : registry = registry ??
            LanguageFeatureRegistry<WorkspaceSymbolProvider>();

  final LanguageFeatureRegistry<WorkspaceSymbolProvider> registry;

  Future<List<WorkspaceSymbol>> provideSymbols({
    required MonacoEditorController controller,
    required String query,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<WorkspaceSymbol> result = <WorkspaceSymbol>[];
    for (final WorkspaceSymbolProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) break;
      try {
        final List<WorkspaceSymbol>? symbols =
            await provider.provideWorkspaceSymbols(query, effectiveToken);
        if (symbols != null && !effectiveToken.isCancelled) {
          result.addAll(symbols);
        }
      } catch (_) {
        continue;
      }
    }
    return result;
  }
}
