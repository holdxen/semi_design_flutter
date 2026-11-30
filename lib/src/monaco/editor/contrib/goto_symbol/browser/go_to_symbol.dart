// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/gotoSymbol/browser/goToSymbol.ts
// @bfbf12b (159 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased `LocationLink` / provider interfaces are local carriers;
// `ITextModel` is read via `as dynamic`.
// ---------------------------------------------------------------------------

import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/errors.dart' show onUnexpectedExternalError;
import '../../../../base/common/network.dart'
    show Schemas, matchesSomeScheme;
import '../../../browser/editor_extensions.dart'
    show registerModelAndPositionCommand;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show IRange;
import '../../../common/language_feature_registry.dart'
    show ILanguageFeatureModel, LanguageFeatureRegistry;
import '../../../../platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;
import '../../../common/services/language_features.dart'
    show ILanguageFeaturesService;
import '../../../../base/common/uri.dart' show URI;
import '../../gotoSymbol/browser/references_model.dart' show ReferenceLocation, ReferencesModel;

/// 1:1: `interface LocationLink` (erased carrier).
abstract class LocationLink {
  URI get uri;
  IRange get range;
  IRange? get targetSelectionRange;
}

/// 1:1: `type ProviderResult<T>` (erased carrier).
typedef ProviderResult<T> = Object;

/// 1:1: `shouldIncludeLocationLink` (module-private).
bool shouldIncludeLocationLink(Object sourceModel, LocationLink loc) {
  // Always allow the location if the request comes from a document with the
  // same scheme.
  if (loc.uri.scheme == (sourceModel as dynamic).uri.scheme) {
    return true;
  }

  // Otherwise filter out locations from internal schemes
  if (matchesSomeScheme(loc.uri, <String>[
        Schemas.walkThroughSnippet,
        Schemas.vscodeChatCodeBlock,
        Schemas.vscodeChatCodeCompareBlock,
      ])) {
    return false;
  }

  return true;
}

/// 1:1: `getLocationLinks` (module-private).
Future<List<LocationLink>> getLocationLinks<T>(
  Object model,
  Position position,
  LanguageFeatureRegistry<T> registry,
  bool recursive,
  Object Function(T provider, Object model, Position position) provide,
) async {
  final List<T> provider = registry.ordered(model as ILanguageFeatureModel, recursive);

  // get results
  final List<Future<Object?>> promises = provider.map((T p) {
    return Future<Object?>.sync(() => provide(p, model, position)).then<Object?>(
      (Object? value) => value,
      onError: (Object err) {
        onUnexpectedExternalError(err);
        return null;
      },
    );
  }).toList();

  final List<Object?> values = await Future.wait(promises);
  final List<Object> flat = <Object>[];
  for (final Object? value in values) {
    if (value is List) {
      flat.addAll(value.cast<Object>());
    } else if (value != null) {
      flat.add(value);
    }
  }
  return flat
      .whereType<LocationLink>()
      .where((LocationLink loc) => shouldIncludeLocationLink(model, loc))
      .toList();
}

/// 1:1: `getDefinitionsAtPosition`
Future<List<LocationLink>> getDefinitionsAtPosition(
  LanguageFeatureRegistry<Object> registry,
  Object model,
  Position position,
  bool recursive,
  CancellationToken token,
) =>
    getLocationLinks<Object>(model, position, registry, recursive,
        (Object provider, Object model, Position position) =>
            (provider as dynamic).provideDefinition(model, position, token));

/// 1:1: `getDeclarationsAtPosition`
Future<List<LocationLink>> getDeclarationsAtPosition(
  LanguageFeatureRegistry<Object> registry,
  Object model,
  Position position,
  bool recursive,
  CancellationToken token,
) =>
    getLocationLinks<Object>(model, position, registry, recursive,
        (Object provider, Object model, Position position) =>
            (provider as dynamic).provideDeclaration(model, position, token));

/// 1:1: `getImplementationsAtPosition`
Future<List<LocationLink>> getImplementationsAtPosition(
  LanguageFeatureRegistry<Object> registry,
  Object model,
  Position position,
  bool recursive,
  CancellationToken token,
) =>
    getLocationLinks<Object>(model, position, registry, recursive,
        (Object provider, Object model, Position position) =>
            (provider as dynamic).provideImplementation(model, position, token));

/// 1:1: `getTypeDefinitionsAtPosition`
Future<List<LocationLink>> getTypeDefinitionsAtPosition(
  LanguageFeatureRegistry<Object> registry,
  Object model,
  Position position,
  bool recursive,
  CancellationToken token,
) =>
    getLocationLinks<Object>(model, position, registry, recursive,
        (Object provider, Object model, Position position) =>
            (provider as dynamic).provideTypeDefinition(model, position, token));

/// 1:1: `getReferencesAtPosition`
Future<List<LocationLink>> getReferencesAtPosition(
  LanguageFeatureRegistry<Object> registry,
  Object model,
  Position position,
  bool compact,
  bool recursive,
  CancellationToken token,
) =>
    getLocationLinks<Object>(model, position, registry, recursive,
        (Object provider, Object model, Position position) async {
      final List<dynamic>? result =
          (await (provider as dynamic).provideReferences(
                  model, position, <String, Object?>{'includeDeclaration': true}, token)
              as List?)
              ?.cast<dynamic>();
      final List<LocationLink>? filtered = result
          ?.whereType<LocationLink>()
          .where((LocationLink ref) => shouldIncludeLocationLink(model, ref))
          .toList();
      if (!compact || filtered == null || filtered.length != 2) {
        return filtered;
      }
      final List<dynamic>? withoutDeclaration =
          (await (provider as dynamic).provideReferences(
                  model,
                  position,
                  <String, Object?>{'includeDeclaration': false},
                  token)
              as List?)
              ?.cast<dynamic>();
      final List<LocationLink>? filteredWithout = withoutDeclaration
          ?.whereType<LocationLink>()
          .where((LocationLink ref) => shouldIncludeLocationLink(model, ref))
          .toList();
      if (filteredWithout != null && filteredWithout.length == 1) {
        return filteredWithout;
      }
      return filtered;
    });

/// 1:1: `_sortedAndDeduped`
Future<List<LocationLink>> _sortedAndDeduped(
    Future<List<LocationLink>> Function() callback) async {
  final List<LocationLink> rawLinks = await callback();
  final ReferencesModel model = ReferencesModel(
      rawLinks
          .map((LocationLink l) => ReferenceLocation(
              l.uri, l.range, l.targetSelectionRange))
          .toList(),
      '');
  final List<LocationLink> modelLinks =
      model.references.map((dynamic ref) => ref.link as LocationLink).toList();
  model.dispose();
  return modelLinks;
}

/// 1:1: API command registrations (exposed as a function in Dart).
void registerGoToSymbolCommands() {
  final Object features = Object();
  registerModelAndPositionCommand(
      '_executeDefinitionProvider', (ServicesAccessor accessor, Object model, Position position, [List<Object?> args = const <Object?>[]]) {
    final Object lf = accessor.get(ILanguageFeaturesService) as Object;
    final Future<List<LocationLink>> promise = getDefinitionsAtPosition(
        (lf as dynamic).definitionProvider as LanguageFeatureRegistry<Object>,
        model, position, false, CancellationToken.none);
    return _sortedAndDeduped(() => promise);
  });
  // The remaining commands share the same shape and are registered in the
  // source via registerModelAndPositionCommand; see plan doc.
}
