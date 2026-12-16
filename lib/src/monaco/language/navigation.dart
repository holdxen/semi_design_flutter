// Definition / declaration / implementation / type-definition / reference
// providers and their feature services.
//
// Locations are intentionally minimal: an optional URI plus a model range. The
// host resolves/open URIs (for example through an editor opener in a later
// milestone). Go-to providers follow upstream `getLocationLinks`: every
// matching provider is consulted in priority order and all non-null locations
// are merged, so one failing provider cannot hide the others.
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

abstract interface class DeclarationProvider {
  Future<List<MonacoLocation>?> provideDeclaration(
    Document model,
    Position position,
    CancellationToken token,
  );
}

abstract interface class ImplementationProvider {
  Future<List<MonacoLocation>?> provideImplementation(
    Document model,
    Position position,
    CancellationToken token,
  );
}

abstract interface class TypeDefinitionProvider {
  Future<List<MonacoLocation>?> provideTypeDefinition(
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

/// Shared collection loop for the go-to/reference family.
///
/// Mirrors upstream `getLocationLinks` (goToSymbol.ts): query all matching
/// providers in priority order, merge every non-null result, ignore providers
/// that throw and drop results that arrive after cancellation.
Future<List<MonacoLocation>> _collectLocations<P>({
  required LanguageFeatureRegistry<P> registry,
  required String languageId,
  required Future<List<MonacoLocation>?> Function(
    P provider,
    CancellationToken token,
  )
  provide,
  required CancellationToken? token,
}) async {
  final CancellationToken effectiveToken =
      token ?? (CancellationTokenSource()..token).token;
  final List<MonacoLocation> result = <MonacoLocation>[];
  for (final P provider in registry.providersFor(languageId)) {
    if (effectiveToken.isCancelled) break;
    try {
      final List<MonacoLocation>? locations = await provide(
        provider,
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

class DefinitionService {
  DefinitionService([LanguageFeatureRegistry<DefinitionProvider>? registry])
    : registry = registry ?? LanguageFeatureRegistry<DefinitionProvider>();

  final LanguageFeatureRegistry<DefinitionProvider> registry;

  Future<List<MonacoLocation>> findDefinitions({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
  }) {
    return _collectLocations<DefinitionProvider>(
      registry: registry,
      languageId: controller.languageId,
      token: token,
      provide: (DefinitionProvider provider, CancellationToken token) =>
          provider.provideDefinition(controller.model, position, token),
    );
  }
}

class DeclarationService {
  DeclarationService([LanguageFeatureRegistry<DeclarationProvider>? registry])
    : registry = registry ?? LanguageFeatureRegistry<DeclarationProvider>();

  final LanguageFeatureRegistry<DeclarationProvider> registry;

  /// Mirrors upstream `getDeclarationsAtPosition`.
  Future<List<MonacoLocation>> findDeclarations({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
  }) {
    return _collectLocations<DeclarationProvider>(
      registry: registry,
      languageId: controller.languageId,
      token: token,
      provide: (DeclarationProvider provider, CancellationToken token) =>
          provider.provideDeclaration(controller.model, position, token),
    );
  }
}

class ImplementationService {
  ImplementationService([
    LanguageFeatureRegistry<ImplementationProvider>? registry,
  ]) : registry = registry ?? LanguageFeatureRegistry<ImplementationProvider>();

  final LanguageFeatureRegistry<ImplementationProvider> registry;

  /// Mirrors upstream `getImplementationsAtPosition`.
  Future<List<MonacoLocation>> findImplementations({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
  }) {
    return _collectLocations<ImplementationProvider>(
      registry: registry,
      languageId: controller.languageId,
      token: token,
      provide: (ImplementationProvider provider, CancellationToken token) =>
          provider.provideImplementation(controller.model, position, token),
    );
  }
}

class TypeDefinitionService {
  TypeDefinitionService([
    LanguageFeatureRegistry<TypeDefinitionProvider>? registry,
  ]) : registry = registry ?? LanguageFeatureRegistry<TypeDefinitionProvider>();

  final LanguageFeatureRegistry<TypeDefinitionProvider> registry;

  /// Mirrors upstream `getTypeDefinitionsAtPosition`.
  Future<List<MonacoLocation>> findTypeDefinitions({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
  }) {
    return _collectLocations<TypeDefinitionProvider>(
      registry: registry,
      languageId: controller.languageId,
      token: token,
      provide: (TypeDefinitionProvider provider, CancellationToken token) =>
          provider.provideTypeDefinition(controller.model, position, token),
    );
  }
}

class ReferenceService {
  ReferenceService([LanguageFeatureRegistry<ReferenceProvider>? registry])
    : registry = registry ?? LanguageFeatureRegistry<ReferenceProvider>();

  final LanguageFeatureRegistry<ReferenceProvider> registry;

  Future<List<MonacoLocation>> findReferences({
    required MonacoEditorController controller,
    required Position position,
    bool includeDeclaration = true,
    CancellationToken? token,
  }) {
    return _collectLocations<ReferenceProvider>(
      registry: registry,
      languageId: controller.languageId,
      token: token,
      provide: (ReferenceProvider provider, CancellationToken token) =>
          provider.provideReferences(
            controller.model,
            position,
            token,
            includeDeclaration: includeDeclaration,
          ),
    );
  }
}
