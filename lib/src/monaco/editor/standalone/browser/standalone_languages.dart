// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/standalone/browser/standaloneLanguages.ts
// @bfbf12b (864 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `StandaloneServices.get/withServices` is represented by the injectable
//     [StandaloneLanguagesEnvironment] (the global service locator is not yet
//     ported).
//   * Tokenization adapters preserve the original token ordering/clamping,
//     metadata deduplication and end-state identity check; theme matching and
//     Monarch construction are host callbacks.
//   * Language feature registration functions are 1:1 thin delegates to the
//     injected `ILanguageFeaturesService` registries.
//   * The `monaco.languages` facade is exported as a Dart map, retaining the
//     source's property names and enum/class references.
// ---------------------------------------------------------------------------

import 'dart:async';
import 'dart:typed_data';

import '../../../base/common/cancellation.dart' show CancellationToken;
import '../../../base/common/color.dart' show Color;
import '../../../base/common/lifecycle.dart' show IDisposable;
import '../../../base/common/uri.dart' show URI;
import '../../common/core/range.dart' show IRange, Range;
import '../../common/encoded_token_attributes.dart' show MetadataConsts;
import '../../common/language_selector.dart' as languageSelector show score;
import '../../common/languages.dart' as languages;
import '../../common/tokens/line_tokens.dart' show ILanguageIdCodec;
import '../../common/tokenization_registry.dart' show TokenizationRegistry;
import '../../../base/common/event.dart' show Event;
import '../../../base/common/lifecycle.dart' show toDisposable;
import '../../common/text_model_edit_source.dart' show EditDeltaInfo;
import '../common/standalone_theme.dart' show IStandaloneThemeServiceType;
import '../../common/languages/language.dart'
    show ILanguageExtensionPoint, ILanguageServiceType;
import '../../common/languages/language_configuration.dart'
    show LanguageConfiguration;
import '../../common/languages/modes_registry.dart' show ModesRegistry;
import '../../common/services/language_features.dart'
    show ILanguageFeaturesServiceType;
import '../../common/standalone/standalone_enums.dart' as standaloneEnums;

/// `IState` is an erased tokenization-state interface.
typedef IState = dynamic;

/// 1:1: `IToken`.
class IToken {
  const IToken(this.startIndex, this.scopes);

  final int startIndex;
  final String scopes;
}

/// 1:1: `ILineTokens`.
class ILineTokens {
  const ILineTokens(this.tokens, this.endState);

  final List<IToken> tokens;
  final IState endState;
}

/// 1:1: `IEncodedLineTokens`.
class IEncodedLineTokens {
  const IEncodedLineTokens(this.tokens, this.endState);

  final Uint32List tokens;
  final IState endState;
}

/// 1:1: a manual `TokensProvider`.
abstract class TokensProvider {
  IState getInitialState();
  ILineTokens tokenize(String line, IState state);
}

/// 1:1: a manual `EncodedTokensProvider`.
abstract class EncodedTokensProvider {
  IState getInitialState();
  IEncodedLineTokens tokenizeEncoded(String line, IState state);
  ILineTokens? tokenize(String line, IState state) => null;
}

/// 1:1: `TokensProviderFactory`.
abstract class TokensProviderFactory {
  FutureOr<Object?> create();
}

/// 1:1: `ITokenizationSupport` erased interface surface.
abstract class ITokenizationSupport implements IDisposable {
  IState getInitialState();
  languages.TokenizationResult tokenize(String line, bool hasEOL, IState state);
  languages.EncodedTokenizationResult tokenizeEncoded(String line, bool hasEOL, IState state);
}

/// 1:1: `EncodedTokenizationSupportAdapter`.
class EncodedTokenizationSupportAdapter
    implements ITokenizationSupport {
  EncodedTokenizationSupportAdapter(this.languageId, this.actual);

  final String languageId;
  final EncodedTokensProvider actual;

  @override
  void dispose() {
    // NOOP (source comment)
  }

  @override
  IState getInitialState() => actual.getInitialState();

  @override
  languages.TokenizationResult tokenize(
      String line, bool hasEOL, IState state) {
    final ILineTokens? result = actual.tokenize(line, state);
    if (result == null) {
      throw UnsupportedError('Not supported!');
    }
    return TokenizationSupportAdapter.adaptTokenize(languageId, result);
  }

  @override
  languages.EncodedTokenizationResult tokenizeEncoded(
      String line, bool hasEOL, IState state) {
    final IEncodedLineTokens result = actual.tokenizeEncoded(line, state);
    return languages.EncodedTokenizationResult(
        result.tokens, <Object?>[], result.endState);
  }
}

/// 1:1: `TokenizationSupportAdapter`.
class TokenizationSupportAdapter implements ITokenizationSupport {
  TokenizationSupportAdapter(
    this.languageId,
    this.actual,
    this.languageService,
    this.standaloneThemeService, {
    this.themeMatch,
  });

  final String languageId;
  final TokensProvider actual;
  final ILanguageServiceType languageService;
  final IStandaloneThemeServiceType standaloneThemeService;
  final int Function(int languageId, String scopes)? themeMatch;

  @override
  void dispose() {
    // NOOP (source comment)
  }

  @override
  IState getInitialState() => actual.getInitialState();

  /// 1:1: `_toClassicTokens(tokens, language)`.
  static List<languages.Token> toClassicTokens(
      List<IToken> tokens, String language) {
    final List<languages.Token> result = <languages.Token>[];
    int previousStartIndex = 0;
    for (int i = 0; i < tokens.length; i++) {
      final IToken t = tokens[i];
      int startIndex = t.startIndex;

      // Prevent issues stemming from a buggy external tokenizer.
      if (i == 0) {
        // Force first token to start at first index!
        startIndex = 0;
      } else if (startIndex < previousStartIndex) {
        // Force tokens to be after one another!
        startIndex = previousStartIndex;
      }

      result.add(languages.Token(startIndex, t.scopes, language));
      previousStartIndex = startIndex;
    }
    return result;
  }

  /// 1:1: `static adaptTokenize(language, actual, line, state)`.
  static languages.TokenizationResult adaptTokenize(
      String language, ILineTokens actualResult) {
    final List<languages.Token> tokens =
        toClassicTokens(actualResult.tokens, language);

    // try to save an object if possible
    final IState endState = actualResult.endState;
    return languages.TokenizationResult(tokens, endState);
  }

  @override
  languages.TokenizationResult tokenize(
      String line, bool hasEOL, IState state) {
    final ILineTokens actualResult = actual.tokenize(line, state);
    final List<languages.Token> tokens =
        toClassicTokens(actualResult.tokens, languageId);

    // try to save an object if possible
    final IState endState = actualResult.endState.equals(state)
        ? state
        : actualResult.endState;
    return languages.TokenizationResult(tokens, endState);
  }

  /// 1:1: `_toBinaryTokens(languageIdCodec, tokens)`.
  Uint32List toBinaryTokens(ILanguageIdCodec languageIdCodec,
      List<IToken> tokens) {
    final int encodedLanguageId = languageIdCodec.encodeLanguageId(languageId);
    final dynamic tokenTheme =
        (standaloneThemeService as dynamic).getColorTheme().tokenTheme;

    final List<int> result = <int>[];
    int previousStartIndex = 0;
    for (int i = 0; i < tokens.length; i++) {
      final IToken t = tokens[i];
      final int metadata =
          (themeMatch?.call(encodedLanguageId, t.scopes) ??
                  tokenTheme.match(encodedLanguageId, t.scopes) as int) |
              MetadataConsts.balancedBracketsMask;
      if (result.isNotEmpty && result[result.length - 1] == metadata) {
        // same metadata
        continue;
      }

      int startIndex = t.startIndex;

      // Prevent issues stemming from a buggy external tokenizer.
      if (i == 0) {
        // Force first token to start at first index!
        startIndex = 0;
      } else if (startIndex < previousStartIndex) {
        // Force tokens to be after one another!
        startIndex = previousStartIndex;
      }

      result.add(startIndex);
      result.add(metadata);
      previousStartIndex = startIndex;
    }

    return Uint32List.fromList(result);
  }

  @override
  languages.EncodedTokenizationResult tokenizeEncoded(
      String line, bool hasEOL, IState state) {
    final ILineTokens actualResult = actual.tokenize(line, state);
    final Uint32List tokens =
        toBinaryTokens(languageService.languageIdCodec, actualResult.tokens);

    // try to save an object if possible
    final IState endState = actualResult.endState.equals(state)
        ? state
        : actualResult.endState;
    return languages.EncodedTokenizationResult(tokens, <Object?>[], endState);
  }
}

/// 1:1: `isATokensProvider(provider)`.
bool isATokensProvider(Object provider) =>
    provider is TokensProvider || provider is EncodedTokensProvider;

/// 1:1: `isEncodedTokensProvider(provider)`.
bool isEncodedTokensProvider(Object provider) =>
    provider is EncodedTokensProvider;

/// 1:1: `isThenable<T>(obj)`.
bool isThenable(Object? obj) =>
    obj != null && (obj is Future || (obj as dynamic).then is Function);

/// Standalone service locator seam (`StandaloneServices` is not yet ported).
class StandaloneLanguagesEnvironment {
  const StandaloneLanguagesEnvironment({
    required this.languageService,
    required this.languageConfigurationService,
    required this.languageFeaturesService,
    required this.standaloneThemeService,
    required this.configurationService,
    required this.markerService,
    required this.tokenizationRegistry,
    required this.monarchTokenizerFactory,
  });

  final ILanguageServiceType Function() languageService;
  final dynamic Function() languageConfigurationService;
  final ILanguageFeaturesServiceType Function() languageFeaturesService;
  final IStandaloneThemeServiceType Function() standaloneThemeService;
  final dynamic Function() configurationService;
  final dynamic Function() markerService;
  final TokenizationRegistry<ITokenizationSupport> tokenizationRegistry;
  final Object Function(String languageId, Object languageDef)
      monarchTokenizerFactory;
}

StandaloneLanguagesEnvironment? standaloneLanguagesEnvironment;

/// Installs the host services used by the standalone languages facade.
void configureStandaloneLanguages(StandaloneLanguagesEnvironment environment) {
  standaloneLanguagesEnvironment = environment;
}

StandaloneLanguagesEnvironment _env() =>
    standaloneLanguagesEnvironment ??
    (throw StateError('StandaloneLanguagesEnvironment not configured'));

/// 1:1: `register(language)`.
void register(ILanguageExtensionPoint language) {
  // Intentionally using the `ModesRegistry` here to avoid
  // instantiating services too quickly in the standalone editor.
  ModesRegistry.registerLanguage(language);
}

/// 1:1: `getLanguages()`.
List<ILanguageExtensionPoint> getLanguages() {
  List<ILanguageExtensionPoint> result = <ILanguageExtensionPoint>[];
  result = <ILanguageExtensionPoint>[...result, ...ModesRegistry.getLanguages()];
  return result;
}

/// 1:1: `getEncodedLanguageId(languageId)`.
int getEncodedLanguageId(String languageId) =>
    _env().languageService().languageIdCodec.encodeLanguageId(languageId);

/// 1:1: `score(selector, candidateUri, candidateLanguage)`.
int scoreLanguageSelector(Object? selector, URI candidateUri,
        String candidateLanguage) =>
    languageSelector.score(selector, candidateUri, candidateLanguage, true, null, null);

/// 1:1: `onLanguage(languageId, callback)`.
IDisposable onLanguage(String languageId, void Function() callback) =>
    _onLanguageRequested(_env().languageService().onDidRequestRichLanguageFeatures,
        languageId, callback);

/// 1:1: `onLanguageEncountered(languageId, callback)`.
IDisposable onLanguageEncountered(String languageId, void Function() callback) =>
    _onLanguageRequested(_env().languageService().onDidRequestBasicLanguageFeatures,
        languageId, callback);

IDisposable _onLanguageRequested(
    Event<String> event, String languageId, void Function() callback) {
  bool isDisposed = false;
  late final IDisposable disposable;
  disposable = event((String encounteredLanguageId) {
    if (!isDisposed && encounteredLanguageId == languageId) {
      // stop listening
      isDisposed = true;
      disposable.dispose();
      // invoke actual listener
      callback();
    }
  });
  return toDisposable(() {
    isDisposed = true;
    disposable.dispose();
  });
}

/// 1:1: `setLanguageConfiguration(languageId, configuration)`.
IDisposable setLanguageConfiguration(
    String languageId, LanguageConfiguration configuration) {
  final ILanguageServiceType languageService = _env().languageService();
  if (!languageService.isRegisteredLanguageId(languageId)) {
    throw StateError('Cannot set configuration for unknown language $languageId');
  }
  return (_env().languageConfigurationService() as dynamic)
      .register(languageId, configuration, 100) as IDisposable;
}

/// 1:1: `createTokenizationSupportAdapter(languageId, provider)`.
ITokenizationSupport createTokenizationSupportAdapter(
    String languageId, Object provider) {
  if (isEncodedTokensProvider(provider)) {
    return EncodedTokenizationSupportAdapter(
        languageId, provider as EncodedTokensProvider);
  }
  if (provider is TokensProvider) {
    return TokenizationSupportAdapter(
      languageId,
      provider,
      _env().languageService(),
      _env().standaloneThemeService(),
    );
  }
  throw ArgumentError.value(provider, 'provider');
}

/// 1:1: `registerTokensProviderFactory(languageId, factory)`.
IDisposable registerTokensProviderFactory(
    String languageId, TokensProviderFactory factory) {
  final dynamic registry = _env().tokenizationRegistry;
  return (registry as dynamic).registerFactory(
      languageId,
      <String, Object?>{
        'create': () async {
          final Object? result = await factory.create();
          if (result == null) {
            return null;
          }
          if (isATokensProvider(result)) {
            return createTokenizationSupportAdapter(languageId, result);
          }
          return _env().monarchTokenizerFactory(languageId, result);
        },
      }) as IDisposable;
}

/// 1:1: `setTokensProvider(languageId, provider)`.
IDisposable setTokensProvider(String languageId, Object provider) {
  final ILanguageServiceType languageService = _env().languageService();
  if (!languageService.isRegisteredLanguageId(languageId)) {
    throw StateError('Cannot set tokens provider for unknown language $languageId');
  }
  if (isThenable(provider)) {
    return registerTokensProviderFactory(
        languageId, _FutureTokensProviderFactory(provider as Future<Object?>));
  }
  return (_env().tokenizationRegistry as dynamic)
      .register(languageId, createTokenizationSupportAdapter(languageId, provider)) as IDisposable;
}

class _FutureTokensProviderFactory implements TokensProviderFactory {
  _FutureTokensProviderFactory(this._future);
  final Future<Object?> _future;
  @override
  Future<Object?> create() => _future;
}

/// 1:1: `setMonarchTokensProvider(languageId, languageDef)`.
IDisposable setMonarchTokensProvider(String languageId, Object languageDef) {
  if (isThenable(languageDef)) {
    return registerTokensProviderFactory(
        languageId, _FutureTokensProviderFactory(languageDef as Future<Object?>));
  }
  final Object tokenizer =
      _env().monarchTokenizerFactory(languageId, languageDef);
  return (_env().tokenizationRegistry as dynamic)
      .register(languageId, tokenizer) as IDisposable;
}

/// The narrow provider-delegation surface used by the facade wrappers.
IDisposable _registerLanguageFeature(
    String property, Object? selector, Object provider) {
  final dynamic service = _env().languageFeaturesService();
  final dynamic registry = (service as dynamic)[property];
  return registry.register(selector, provider) as IDisposable;
}

/// 1:1: feature-registration facade methods.
IDisposable registerReferenceProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('referenceProvider', selector, provider);
IDisposable registerRenameProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('renameProvider', selector, provider);
IDisposable registerNewSymbolNameProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('newSymbolNamesProvider', selector, provider);
IDisposable registerSignatureHelpProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('signatureHelpProvider', selector, provider);
IDisposable registerHoverProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('hoverProvider', selector, provider);
IDisposable registerDocumentSymbolProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('documentSymbolProvider', selector, provider);
IDisposable registerDocumentHighlightProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('documentHighlightProvider', selector, provider);
IDisposable registerLinkedEditingRangeProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('linkedEditingRangeProvider', selector, provider);
IDisposable registerDefinitionProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('definitionProvider', selector, provider);
IDisposable registerImplementationProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('implementationProvider', selector, provider);
IDisposable registerTypeDefinitionProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('typeDefinitionProvider', selector, provider);
IDisposable registerCodeLensProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('codeLensProvider', selector, provider);
IDisposable registerDocumentFormattingEditProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('documentFormattingEditProvider', selector, provider);
IDisposable registerDocumentRangeFormattingEditProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('documentRangeFormattingEditProvider', selector, provider);
IDisposable registerOnTypeFormattingEditProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('onTypeFormattingEditProvider', selector, provider);
IDisposable registerLinkProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('linkProvider', selector, provider);
IDisposable registerCompletionItemProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('completionProvider', selector, provider);
IDisposable registerColorProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('colorProvider', selector, provider);
IDisposable registerFoldingRangeProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('foldingRangeProvider', selector, provider);
IDisposable registerDeclarationProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('declarationProvider', selector, provider);
IDisposable registerSelectionRangeProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('selectionRangeProvider', selector, provider);
IDisposable registerDocumentSemanticTokensProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('documentSemanticTokensProvider', selector, provider);
IDisposable registerDocumentRangeSemanticTokensProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('documentRangeSemanticTokensProvider', selector, provider);
IDisposable registerInlineCompletionsProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('inlineCompletionsProvider', selector, provider);
IDisposable registerInlayHintsProvider(Object? selector, Object provider) =>
    _registerLanguageFeature('inlayHintsProvider', selector, provider);

/// 1:1: `createMonacoLanguagesAPI()` — the facade includes the source's full
/// provider-registration and enum surfaces.
Map<String, Object?> createMonacoLanguagesAPI() => <String, Object?>{
      'register': register,
      'getLanguages': getLanguages,
      'onLanguage': onLanguage,
      'onLanguageEncountered': onLanguageEncountered,
      'getEncodedLanguageId': getEncodedLanguageId,
      'score': scoreLanguageSelector,
      'setLanguageConfiguration': setLanguageConfiguration,
      'setColorMap': setColorMap,
      'registerTokensProviderFactory': registerTokensProviderFactory,
      'setTokensProvider': setTokensProvider,
      'setMonarchTokensProvider': setMonarchTokensProvider,
      'registerReferenceProvider': registerReferenceProvider,
      'registerRenameProvider': registerRenameProvider,
      'registerNewSymbolNameProvider': registerNewSymbolNameProvider,
      'registerCompletionItemProvider': registerCompletionItemProvider,
      'registerSignatureHelpProvider': registerSignatureHelpProvider,
      'registerHoverProvider': registerHoverProvider,
      'registerDocumentSymbolProvider': registerDocumentSymbolProvider,
      'registerDocumentHighlightProvider': registerDocumentHighlightProvider,
      'registerLinkedEditingRangeProvider': registerLinkedEditingRangeProvider,
      'registerDefinitionProvider': registerDefinitionProvider,
      'registerImplementationProvider': registerImplementationProvider,
      'registerTypeDefinitionProvider': registerTypeDefinitionProvider,
      'registerCodeLensProvider': registerCodeLensProvider,
      'registerCodeActionProvider': registerCodeActionProvider,
      'registerDocumentFormattingEditProvider': registerDocumentFormattingEditProvider,
      'registerDocumentRangeFormattingEditProvider': registerDocumentRangeFormattingEditProvider,
      'registerOnTypeFormattingEditProvider': registerOnTypeFormattingEditProvider,
      'registerLinkProvider': registerLinkProvider,
      'registerColorProvider': registerColorProvider,
      'registerFoldingRangeProvider': registerFoldingRangeProvider,
      'registerDeclarationProvider': registerDeclarationProvider,
      'registerSelectionRangeProvider': registerSelectionRangeProvider,
      'registerDocumentSemanticTokensProvider': registerDocumentSemanticTokensProvider,
      'registerDocumentRangeSemanticTokensProvider': registerDocumentRangeSemanticTokensProvider,
      'registerInlineCompletionsProvider': registerInlineCompletionsProvider,
      'registerInlayHintsProvider': registerInlayHintsProvider,
      'DocumentHighlightKind': standaloneEnums.DocumentHighlightKind,
      'CompletionItemKind': standaloneEnums.CompletionItemKind,
      'CompletionItemTag': standaloneEnums.CompletionItemTag,
      'CompletionItemInsertTextRule': standaloneEnums.CompletionItemInsertTextRule,
      'SymbolKind': standaloneEnums.SymbolKind,
      'SymbolTag': standaloneEnums.SymbolTag,
      'IndentAction': standaloneEnums.IndentAction,
      'CompletionTriggerKind': standaloneEnums.CompletionTriggerKind,
      'SignatureHelpTriggerKind': standaloneEnums.SignatureHelpTriggerKind,
      'InlayHintKind': standaloneEnums.InlayHintKind,
      'InlineCompletionTriggerKind': standaloneEnums.InlineCompletionTriggerKind,
      'CodeActionTriggerType': standaloneEnums.CodeActionTriggerType,
      'NewSymbolNameTag': standaloneEnums.NewSymbolNameTag,
      'NewSymbolNameTriggerKind': standaloneEnums.NewSymbolNameTriggerKind,
      'PartialAcceptTriggerKind': standaloneEnums.PartialAcceptTriggerKind,
      'HoverVerbosityAction': standaloneEnums.HoverVerbosityAction,
      'InlineCompletionEndOfLifeReasonKind': standaloneEnums.InlineCompletionEndOfLifeReasonKind,
      'InlineCompletionHintStyle': standaloneEnums.InlineCompletionHintStyle,
      'FoldingRangeKind': languages.FoldingRangeKind,
      'SelectedSuggestionInfo': languages.SelectedSuggestionInfo,
      'EditDeltaInfo': EditDeltaInfo,
    };

/// 1:1: `setColorMap(colorMap)`.
void setColorMap(List<String>? colorMap) {
  final IStandaloneThemeServiceType themeService = _env().standaloneThemeService();
  if (colorMap != null) {
    final List<Color> result = <Color>[Color.transparentColor];
    for (int i = 1; i < colorMap.length; i++) {
      result.add(Color.fromHex(colorMap[i]));
    }
    themeService.setColorMapOverride(result);
  } else {
    themeService.setColorMapOverride(null);
  }
}

/// 1:1: `registerCodeActionProvider` (wraps marker data into the provider
/// context, exactly like the source).
IDisposable registerCodeActionProvider(
  Object? selector,
  Object provider, {
  Map<String, Object?>? metadata,
}) {
  final dynamic languageFeaturesService = _env().languageFeaturesService();
  final dynamic markerService = _env().markerService();
  return languageFeaturesService.codeActionProvider.register(selector, <String, Object?>{
    'providedCodeActionKinds': metadata?['providedCodeActionKinds'],
    'documentation': metadata?['documentation'],
    'provideCodeActions': (dynamic model, Range range, dynamic context, CancellationToken token) {
      final List<Object?> markers = (markerService as dynamic)
          .read(<String, Object?>{'resource': model.uri}) as List<Object?>;
      final List<Object?> intersecting = markers
          .where((Object? marker) => Range.areIntersectingOrTouching((marker as dynamic).range as IRange, range))
          .toList();
      return (provider as dynamic).provideCodeActions(
        model,
        range,
        <String, Object?>{
          'markers': intersecting,
          'only': context.only,
          'trigger': context.trigger,
        },
        token,
      );
    },
    'resolveCodeAction': (provider as dynamic).resolveCodeAction,
  }) as IDisposable;
}
