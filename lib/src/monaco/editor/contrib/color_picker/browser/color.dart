// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/colorPicker/browser/color.ts @bfbf12b
// (115 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased interfaces are local carriers; `ITextModel` is read via
// `as dynamic`; `CancellationToken.None` -> `CancellationToken.none`.
// ---------------------------------------------------------------------------

import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/errors.dart'
    show illegalArgument, onUnexpectedExternalError;
import '../../../../base/common/uri.dart' show URI;
import '../../../common/core/range.dart' show IRange;
import '../../../common/language_feature_registry.dart'
    show ILanguageFeatureModel, LanguageFeatureRegistry;
import '../../../common/languages/default_document_colors_computer.dart'
    show IColorInformation;
import '../../../common/services/language_features.dart'
    show ILanguageFeaturesService;
import '../../../../platform/configuration/common/configuration.dart'
    show IConfigurationServiceType;
import '../../../browser/editor_extensions_contracts.dart'
    show ServicesAccessor;
import '../../../common/services/model.dart' show IModelService;
import '../../colorPicker/browser/color_picker_model.dart' show IColorPresentation;
import '../../colorPicker/browser/default_document_color_provider.dart' show DefaultDocumentColorProvider;

/// 1:1: `interface DocumentColorProvider` (erased carrier).
abstract class DocumentColorProvider {
  Future<List<IColorInformation>?> provideDocumentColors(
      Object model, CancellationToken token);

  Future<List<IColorPresentation>?> provideColorPresentations(
      Object model, IColorInformation colorInfo, CancellationToken token);
}

/// 1:1: `interface IColorData`
class IColorData {
  IColorData({required this.colorInfo, required this.provider});

  final IColorInformation colorInfo;
  final DocumentColorProvider provider;
}

/// 1:1: `interface IExtColorData`
class IExtColorData {
  IExtColorData({required this.range, required this.color});

  final IRange range;
  final List<num> color;
}

/// 1:1: `interface DataCollector<T>`
abstract class DataCollector<T> {
  Future<bool> compute(DocumentColorProvider provider, Object model,
      CancellationToken token, List<T> result);
}

/// 1:1: `class ColorDataCollector`
class ColorDataCollector implements DataCollector<IColorData> {
  @override
  Future<bool> compute(DocumentColorProvider provider, Object model,
      CancellationToken token, List<IColorData> colors) async {
    final List<IColorInformation>? documentColors =
        await provider.provideDocumentColors(model, token);
    if (documentColors != null) {
      for (final IColorInformation colorInfo in documentColors) {
        colors.add(IColorData(colorInfo: colorInfo, provider: provider));
      }
    }
    return documentColors != null;
  }
}

/// 1:1: `export class ExtColorDataCollector`
class ExtColorDataCollector implements DataCollector<IExtColorData> {
  @override
  Future<bool> compute(DocumentColorProvider provider, Object model,
      CancellationToken token, List<IExtColorData> colors) async {
    final List<IColorInformation>? documentColors =
        await provider.provideDocumentColors(model, token);
    if (documentColors != null) {
      for (final IColorInformation colorInfo in documentColors) {
        colors.add(IExtColorData(
          range: colorInfo.range,
          color: <num>[
            colorInfo.color.red,
            colorInfo.color.green,
            colorInfo.color.blue,
            colorInfo.color.alpha,
          ],
        ));
      }
    }
    return documentColors != null;
  }
}

/// 1:1: `export class ColorPresentationsCollector`
class ColorPresentationsCollector implements DataCollector<IColorPresentation> {
  ColorPresentationsCollector(this.colorInfo);

  final IColorInformation colorInfo;

  @override
  Future<bool> compute(
    DocumentColorProvider provider,
    Object model,
    CancellationToken token,
    List<IColorPresentation> colors,
  ) async {
    final List<IColorPresentation>? documentColors =
        await provider.provideColorPresentations(
            model, colorInfo, CancellationToken.none);
    if (documentColors != null) {
      colors.addAll(documentColors);
    }
    return documentColors != null;
  }
}

/// 1:1: `export async function getColors`
Future<List<IColorData>> getColors(
  LanguageFeatureRegistry<DocumentColorProvider> colorProviderRegistry,
  Object model,
  CancellationToken token, [
  String defaultColorDecoratorsEnablement = 'auto',
]) =>
    findColorData<IColorData>(
        ColorDataCollector(),
        colorProviderRegistry,
        model,
        token,
        defaultColorDecoratorsEnablement);

/// 1:1: `export function getColorPresentations`
Future<List<IColorPresentation>?> getColorPresentations(
  Object model,
  IColorInformation colorInfo,
  DocumentColorProvider provider,
  CancellationToken token) =>
    Future.value(provider.provideColorPresentations(model, colorInfo, token));

/// 1:1: `export async function _findColorData`
Future<List<T>> findColorData<T>(
  DataCollector<T> collector,
  LanguageFeatureRegistry<DocumentColorProvider> colorProviderRegistry,
  Object model,
  CancellationToken token,
  String defaultColorDecoratorsEnablement,
) async {
  bool validDocumentColorProviderFound = false;
  DefaultDocumentColorProvider? defaultProvider;
  final List<T> colorData = <T>[];
  final List<DocumentColorProvider> documentColorProviders =
      colorProviderRegistry.ordered(model as ILanguageFeatureModel);
  for (int i = documentColorProviders.length - 1; i >= 0; i--) {
    final DocumentColorProvider provider = documentColorProviders[i];
    if (defaultColorDecoratorsEnablement != 'always' &&
        provider is DefaultDocumentColorProvider) {
      defaultProvider = provider as DefaultDocumentColorProvider;
    } else {
      try {
        if (await collector.compute(provider, model, token, colorData)) {
          validDocumentColorProviderFound = true;
        }
      } catch (e) {
        onUnexpectedExternalError(e);
      }
    }
  }
  if (validDocumentColorProviderFound) {
    return colorData;
  }
  if (defaultProvider != null && defaultColorDecoratorsEnablement != 'never') {
    await collector.compute(defaultProvider as DocumentColorProvider, model,
        token, colorData);
    return colorData;
  }
  return <T>[];
}

/// 1:1: `export function _setupColorCommand`
Map<String, Object?> setupColorCommand(ServicesAccessor accessor, URI resource) {
  final Object languageFeatures = accessor.get(ILanguageFeaturesService) as Object;
  final LanguageFeatureRegistry<DocumentColorProvider> colorProviderRegistry =
      (languageFeatures as dynamic).colorProvider
          as LanguageFeatureRegistry<DocumentColorProvider>;
  final Object? modelOrNull =
      (accessor.get(IModelService) as dynamic).getModel(resource) as Object?;
  if (modelOrNull == null) {
    throw illegalArgument();
  }
  final Object model = modelOrNull;
  final String defaultColorDecoratorsEnablement =
      (accessor.get(IConfigurationServiceType) as dynamic).getValue(
              'editor.defaultColorDecorators', <String, Object?>{'resource': resource})
          as String;
  return <String, Object?>{
    'model': model,
    'colorProviderRegistry': colorProviderRegistry,
    'defaultColorDecoratorsEnablement': defaultColorDecoratorsEnablement,
  };
}
