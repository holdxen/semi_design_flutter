// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/semanticTokens/browser/
// viewportSemanticTokens.ts @bfbf12b (183 lines). Translated 1:1.
//
// Adaptations: erased services/editor/model are read via `as dynamic`.
// ---------------------------------------------------------------------------

import '../../../../base/common/async.dart'
    show CancelablePromise, RunOnceScheduler, createCancelablePromise;
import '../../../../base/common/lifecycle.dart'
    show Disposable, IDisposable;
import '../../../browser/editor_extensions.dart'
    show EditorContributionInstantiation, registerEditorContribution;
import '../../../common/core/range.dart' show Range;
import '../../../common/language_feature_registry.dart'
    show LanguageFeatureRegistry;
import '../../../common/services/semantic_tokens_provider_styling.dart'
    show toMultilineTokens2;
import '../../semanticTokens/common/get_semantic_tokens.dart'
    show
        DocumentRangeSemanticTokensResult,
        IDocumentRangeSemanticTokensProvider,
        ISemanticTokensModel,
        getDocumentRangeSemanticTokens,
        hasDocumentRangeSemanticTokensProvider;
import '../../semanticTokens/common/semantic_tokens_config.dart'
    show SEMANTIC_HIGHLIGHTING_SETTING_ID, isSemanticColoringEnabled;
import '../../../../platform/theme/common/theme_service.dart' show IThemeServiceType;
import '../../../../platform/configuration/common/configuration.dart'
    show IConfigurationServiceType;
import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../common/services/semantic_tokens_provider_styling.dart'
    show SemanticTokensProviderStyling;
import '../../semanticTokens/common/get_semantic_tokens.dart' show SemanticTokens;
import '../../../common/language_feature_registry.dart' show ILanguageFeatureModel;
import '../../../../base/common/stopwatch.dart' show StopWatch;

/// 1:1: `export class ViewportSemanticTokensContribution`
class ViewportSemanticTokensContribution extends Disposable {
  ViewportSemanticTokensContribution(
    this._editor,
    Object semanticTokensStylingService,
    Object themeService,
    Object configurationService,
    Object languageFeatureDebounceService,
    Object languageFeaturesService,
  ) : super() {
    _semanticTokensStylingService = semanticTokensStylingService;
    _themeService = themeService;
    _configurationService = configurationService;
    _provider = (languageFeaturesService as dynamic)
        .documentRangeSemanticTokensProvider
        as LanguageFeatureRegistry<IDocumentRangeSemanticTokensProvider>;
    _debounceInformation = (languageFeatureDebounceService as dynamic).forFeature(
        _provider,
        'DocumentRangeSemanticTokens',
        <String, Object?>{'min': 100, 'max': 500});
    _tokenizeViewport =
        register(RunOnceScheduler(() => _tokenizeViewportNow(), 100));
    _outstandingRequests = <CancelablePromise<Object?>>[];
    _rangeProvidersChangeListeners = <IDisposable>[];

    void scheduleTokenizeViewport() {
      if ((_editor as dynamic).hasModel() as bool) {
        _tokenizeViewport.schedule(
            (_debounceInformation as dynamic).get((_editor as dynamic).getModel()) as int);
      }
    }

    void bindRangeProvidersChangeListeners() {
      _cleanupProviderListeners();
      if ((_editor as dynamic).hasModel() as bool) {
        final Object model = (_editor as dynamic).getModel() as Object;
        for (final IDocumentRangeSemanticTokensProvider p in _provider.all(model as ILanguageFeatureModel)) {
          final Object? disposable = (p as dynamic).onDidChange?.call(() {
            _cancelAll();
            scheduleTokenizeViewport();
          }) as Object?;
          if (disposable != null) {
            _rangeProvidersChangeListeners.add(disposable as IDisposable);
          }
        }
      }
    }

    register((_editor as dynamic).onDidScrollChange((Object e) {
      scheduleTokenizeViewport();
    }));
    register((_editor as dynamic).onDidChangeModel((Object e) {
      bindRangeProvidersChangeListeners();
      _cancelAll();
      scheduleTokenizeViewport();
    }));
    register((_editor as dynamic).onDidChangeModelLanguage((Object e) {
      // The cleanup of the model's semantic tokens happens in the
      // DocumentSemanticTokensFeature
      bindRangeProvidersChangeListeners();
      _cancelAll();
      scheduleTokenizeViewport();
    }));
    register((_editor as dynamic).onDidChangeModelContent((Object e) {
      _cancelAll();
      scheduleTokenizeViewport();
    }));

    bindRangeProvidersChangeListeners();
    register(_provider.onDidChange((Object e) {
      bindRangeProvidersChangeListeners();
      _cancelAll();
      scheduleTokenizeViewport();
    }));
    register((_configurationService as dynamic).onDidChangeConfiguration((Object e) {
      if ((e as dynamic)
          .affectsConfiguration(SEMANTIC_HIGHLIGHTING_SETTING_ID) as bool) {
        _cancelAll();
        scheduleTokenizeViewport();
      }
    }));
    register((_themeService as dynamic).onDidColorThemeChange(() {
      _cancelAll();
      scheduleTokenizeViewport();
    }));
    scheduleTokenizeViewport();
  }

  static const String ID = 'editor.contrib.viewportSemanticTokens';

  static ViewportSemanticTokensContribution? get(Object editor) =>
      (editor as dynamic).getContribution<ViewportSemanticTokensContribution>(ID)
          as ViewportSemanticTokensContribution?;

  final Object _editor;
  late final Object _semanticTokensStylingService;
  late final Object _themeService;
  late final Object _configurationService;
  late final LanguageFeatureRegistry<IDocumentRangeSemanticTokensProvider> _provider;
  late final Object _debounceInformation;
  late final RunOnceScheduler _tokenizeViewport;
  late List<CancelablePromise<Object?>> _outstandingRequests;
  late List<IDisposable> _rangeProvidersChangeListeners;

  @override
  void dispose() {
    _cleanupProviderListeners();
    super.dispose();
  }

  void _cleanupProviderListeners() {
    for (final IDisposable d in _rangeProvidersChangeListeners) {
      d.dispose();
    }
    _rangeProvidersChangeListeners = <IDisposable>[];
  }

  void _cancelAll() {
    for (final CancelablePromise<Object?> request in _outstandingRequests) {
      request.cancel();
    }
    _outstandingRequests = <CancelablePromise<Object?>>[];
  }

  void _removeOutstandingRequest(CancelablePromise<Object?> req) {
    for (int i = 0; i < _outstandingRequests.length; i++) {
      if (identical(_outstandingRequests[i], req)) {
        _outstandingRequests.removeAt(i);
        return;
      }
    }
  }

  /// Bridge for the port verification test (source member is private).
  void tokenizeViewportNowForTest() => _tokenizeViewportNow();

  void _tokenizeViewportNow() {
    if (!((_editor as dynamic).hasModel() as bool)) {
      return;
    }
    final Object model = (_editor as dynamic).getModel() as Object;
    if ((model as dynamic).tokenization.hasCompleteSemanticTokens() as bool) {
      return;
    }
    if (!(isSemanticColoringEnabled as dynamic)(
        model, _themeService, _configurationService)) {
      if ((model as dynamic).tokenization.hasSomeSemanticTokens() as bool) {
        (model as dynamic).tokenization.setSemanticTokens(null, false);
      }
      return;
    }
    if (!(hasDocumentRangeSemanticTokensProvider as dynamic)(_provider, model)) {
      if ((model as dynamic).tokenization.hasSomeSemanticTokens() as bool) {
        (model as dynamic).tokenization.setSemanticTokens(null, false);
      }
      return;
    }
    final List<Range> visibleRanges = ((_editor as dynamic)
            .getVisibleRangesPlusViewportAboveBelow() as List)
        .cast<Range>();

    _outstandingRequests = <CancelablePromise<Object?>>[
      ..._outstandingRequests,
      ...visibleRanges.map((Range range) => _requestRange(model, range)),
    ];
  }

  CancelablePromise<Object?> _requestRange(Object model, Range range) {
    final int requestVersionId = (model as dynamic).getVersionId() as int;
    final CancelablePromise<Object?> request =
        createCancelablePromise<Object?>((Object token) async {
      return getDocumentRangeSemanticTokens(_provider, model as ISemanticTokensModel,
          range, token as CancellationToken);
    });
    final StopWatch sw = StopWatch(false);
    request.then((Object? r) {
      (_debounceInformation as dynamic).update(model, sw.elapsed());
      if (r == null ||
          (r as DocumentRangeSemanticTokensResult).tokens == null ||
          (model as dynamic).isDisposed() as bool ||
          (model as dynamic).getVersionId() != requestVersionId) {
        return;
      }
      final DocumentRangeSemanticTokensResult result = r;
      final SemanticTokensProviderStyling styling =
          (_semanticTokensStylingService as dynamic)
          .getStyling(result.provider) as SemanticTokensProviderStyling;
      (model as dynamic).tokenization.setPartialSemanticTokens(
          range,
          toMultilineTokens2(
              result.tokens as SemanticTokens, styling,
              (model as dynamic).getLanguageId() as String));
    }).then((_) => _removeOutstandingRequest(request),
        onError: (Object _) => _removeOutstandingRequest(request));
    return request;
  }
}

/// 1:1: module-level registration (exposed as a function in Dart).
void registerViewportSemanticTokens() {
  registerEditorContribution(
      ViewportSemanticTokensContribution.ID,
      ViewportSemanticTokensContribution,
      EditorContributionInstantiation.AfterFirstRender);
}
