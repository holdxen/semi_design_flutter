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
import 'references_model.dart';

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
/// that throw and drop results that arrive after cancellation. Upstream
/// builds the list with `registry.ordered(model, recursive)`
/// (`goToSymbol.ts:34-37`; every production call passes `recursive = false`),
/// so [candidate] scores each selector like `_updateScores`
/// (`languageFeatureRegistry.ts:171-203`): a glob / relative-pattern /
/// `scheme` filter and the 50 MB synchronization gate apply.
Future<List<MonacoLocation>> _collectLocations<P>({
  required LanguageFeatureRegistry<P> registry,
  required LanguageFeatureCandidate candidate,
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
  for (final P provider in registry.providersForCandidate(candidate)) {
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
      candidate: controller.languageFeatureCandidate,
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
      candidate: controller.languageFeatureCandidate,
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
      candidate: controller.languageFeatureCandidate,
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
      candidate: controller.languageFeatureCandidate,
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
      candidate: controller.languageFeatureCandidate,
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

  /// Upstream `getReferencesAtPosition(registry, model, position, compact,
  /// recursive, token)` (`contrib/gotoSymbol/browser/goToSymbol.ts`).
  ///
  /// Every matching provider is asked with `includeDeclaration: true`; results
  /// are filtered through [shouldIncludeLocationLink]. In `compact` mode, a
  /// result of exactly two locations (the declaration plus one reference) is
  /// re-queried with `includeDeclaration: false` and replaced by the single
  /// reference when that query returns exactly one location (upstream's
  /// "declaration plus one usage" compaction).
  ///
  /// Upstream always queries `includeDeclaration: true` here; the compact
  /// retry is the only call that asks without the declaration.
  ///
  /// [sourceUri] is the requesting document's uri; when it is `null` (the port
  /// has no document uri) the scheme filter is skipped.
  Future<List<ReferenceLocation>> findReferenceLinks({
    required MonacoEditorController controller,
    required Position position,
    bool compact = false,
    String? sourceUri,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<ReferenceLocation> result = <ReferenceLocation>[];
    // Same candidate-scored selection as `getLocationLinks`
    // (`goToSymbol.ts:34-37`, `:77-88`).
    for (final ReferenceProvider provider in registry
        .providersForCandidate(controller.languageFeatureCandidate)) {
      if (effectiveToken.isCancelled) break;
      try {
        final List<MonacoLocation>? declared = await provider.provideReferences(
          controller.model,
          position,
          effectiveToken,
          includeDeclaration: true,
        );
        if (declared == null || effectiveToken.isCancelled) continue;
        List<ReferenceLocation> filtered = _referenceLocations(
          declared,
          sourceUri: sourceUri,
        );
        if (compact && filtered.length == 2) {
          final List<MonacoLocation>? withoutDeclaration = await provider
              .provideReferences(
                controller.model,
                position,
                effectiveToken,
                includeDeclaration: false,
              );
          if (withoutDeclaration != null && !effectiveToken.isCancelled) {
            final List<ReferenceLocation> filteredWithout = _referenceLocations(
              withoutDeclaration,
              sourceUri: sourceUri,
            );
            if (filteredWithout.length == 1) {
              filtered = filteredWithout;
            }
          }
        }
        result.addAll(filtered);
      } catch (_) {
        continue;
      }
    }
    return result;
  }

  /// Upstream `_sortedAndDeduped(() => getReferencesAtPosition(...))`
  /// (`goToSymbol.ts`): the command path sorts references by resource then
  /// range and drops duplicates through [ReferencesModel].
  List<ReferenceLocation> sortAndDedupeReferenceLocations(
    List<ReferenceLocation> links,
  ) {
    if (links.isEmpty) return const <ReferenceLocation>[];
    final ReferencesModel model = ReferencesModel(links, '');
    try {
      return <ReferenceLocation>[
        for (final OneReference reference in model.references) reference.link,
      ];
    } finally {
      model.dispose();
    }
  }
}

/// Schemes upstream filters out of location links unless the request comes from
/// the same scheme (`common/network.ts` `Schemas`).
const Set<String> filteredLocationSchemes = <String>{
  'walkThroughSnippet',
  'vscodeChatCodeBlock',
  'vscodeChatCodeCompareBlock',
};

/// Upstream `ctxReferenceSearchVisible`
/// (`contrib/gotoSymbol/browser/peek/referencesController.ts`): the references
/// peek view is visible. The reference-navigation commands
/// (`goToNextReference`, `goToPreviousReference`, `closeReferenceSearch`, …)
/// are gated on it.
const String referenceSearchVisibleContextKey = 'referenceSearchVisible';

/// The scheme (`'file'`, `'untitled'`, …) of a uri string, or `null` when the
/// value is not a uri (the port's locations may carry no uri).
String? uriSchemeOf(String? uri) {
  if (uri == null || uri.isEmpty) return null;
  for (int i = 0; i < uri.length; i++) {
    final int code = uri.codeUnitAt(i);
    if (code == 0x3A /* ':' */ ) {
      if (i == 0) return null;
      return uri.substring(0, i);
    }
    if (code == 0x2F /* '/' */ ) return null;
  }
  return null;
}

/// Upstream `shouldIncludeLocationLink(sourceModel, loc)` (`goToSymbol.ts`).
///
/// A link is always visible when its scheme matches the requesting document.
/// Links from internal schemes are filtered out otherwise. When [sourceUri] is
/// `null` (no document uri in the port) nothing can be compared, so every link
/// is kept.
bool shouldIncludeLocationLink({
  required ReferenceLocation loc,
  String? sourceUri,
}) {
  final String? scheme = uriSchemeOf(loc.uri);
  if (scheme == null) return true;
  final String? sourceScheme = uriSchemeOf(sourceUri);
  if (sourceScheme == null) return true;
  if (scheme == sourceScheme) return true;
  return !filteredLocationSchemes.contains(scheme);
}

/// Filters [locations] through [shouldIncludeLocationLink] and normalises them
/// into the references model's [ReferenceLocation] shape.
List<ReferenceLocation> _referenceLocations(
  List<MonacoLocation> locations, {
  required String? sourceUri,
}) {
  final List<ReferenceLocation> result = <ReferenceLocation>[];
  for (final MonacoLocation location in locations) {
    final ReferenceLocation reference = ReferenceLocation(
      uri: location.uri ?? '',
      range: location.range,
    );
    if (shouldIncludeLocationLink(loc: reference, sourceUri: sourceUri)) {
      result.add(reference);
    }
  }
  return result;
}
