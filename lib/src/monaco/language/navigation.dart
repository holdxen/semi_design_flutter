// Definition / reference providers and their feature services.
//
// Locations are intentionally minimal for now: an optional URI plus a model
// range. The host resolves/open URIs (for example through an editor opener in a
// later milestone). Services merge all matching providers and skip failures.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

class MonacoLocation {
  const MonacoLocation({required this.range, this.uri});

  final Range range;
  final String? uri;
}

abstract interface class DefinitionProvider {
  Future<List<MonacoLocation>?> provideDefinition(
    Document model,
    Position position,
    CancellationToken token,
  );
}

abstract interface class ReferenceProvider {
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  });
}

class DefinitionService {
  DefinitionService([
    LanguageFeatureRegistry<DefinitionProvider>? registry,
  ]) : registry = registry ?? LanguageFeatureRegistry<DefinitionProvider>();

  final LanguageFeatureRegistry<DefinitionProvider> registry;

  Future<List<MonacoLocation>> findDefinitions({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<MonacoLocation> result = <MonacoLocation>[];
    for (final DefinitionProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) break;
      try {
        final List<MonacoLocation>? locations =
            await provider.provideDefinition(
          controller.model,
          position,
          effectiveToken,
        );
        if (locations != null && !effectiveToken.isCancelled) {
          result.addAll(locations);
        }
      } catch (_) {
        continue;
      }
    }
    return result;
  }
}

class ReferenceService {
  ReferenceService([
    LanguageFeatureRegistry<ReferenceProvider>? registry,
  ]) : registry = registry ?? LanguageFeatureRegistry<ReferenceProvider>();

  final LanguageFeatureRegistry<ReferenceProvider> registry;

  Future<List<MonacoLocation>> findReferences({
    required MonacoEditorController controller,
    required Position position,
    bool includeDeclaration = true,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<MonacoLocation> result = <MonacoLocation>[];
    for (final ReferenceProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) break;
      try {
        final List<MonacoLocation>? locations =
            await provider.provideReferences(
          controller.model,
          position,
          effectiveToken,
          includeDeclaration: includeDeclaration,
        );
        if (locations != null && !effectiveToken.isCancelled) {
          result.addAll(locations);
        }
      } catch (_) {
        continue;
      }
    }
    return result;
  }
}
