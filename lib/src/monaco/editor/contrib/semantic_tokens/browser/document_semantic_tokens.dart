// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/semanticTokens/browser/
// documentSemanticTokens.ts @bfbf12b (446 lines). Translated 1:1.
//
// Adaptations:
//   - Erased services / `ITextModel` are read via `as dynamic`.
//   - `Uint32Array` is carried as `List<int>` (repo convention already used
//     by the SemanticTokens carrier).
//   - `dispose(this._watchers.values())` -> explicit loop + `values()`.
// ---------------------------------------------------------------------------

import '../../../../base/common/async.dart' show RunOnceScheduler;
import '../../../../base/common/cancellation.dart' show CancellationTokenSource;
import '../../../../base/common/errors.dart'
    show isCancellationError, onUnexpectedError;
import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import '../../../../base/common/map.dart' show ResourceMap;
import '../../../../base/common/stopwatch.dart' show StopWatch;
import '../../../../base/common/uri.dart' show URI;
import '../../../../platform/theme/common/theme_service.dart' show IThemeServiceType;
import '../../../../platform/configuration/common/configuration.dart'
    show IConfigurationServiceType;
import '../../../common/editor_features.dart' show registerEditorFeature;
import '../../../common/language_feature_registry.dart'
    show ILanguageFeatureModel, LanguageFeatureRegistry;
import '../../../common/services/semantic_tokens_provider_styling.dart'
    show SemanticTokensProviderStyling, toMultilineTokens2;
import '../../semanticTokens/common/get_semantic_tokens.dart'
    show
        DocumentSemanticTokensResult,
        IDocumentSemanticTokensProvider,
        SemanticTokens,
        SemanticTokensEdits,
        getDocumentSemanticTokens,
        hasDocumentSemanticTokensProvider,
        isSemanticTokens,
        isSemanticTokensEdits;
import '../../semanticTokens/common/semantic_tokens_config.dart'
    show SEMANTIC_HIGHLIGHTING_SETTING_ID, isSemanticColoringEnabled;

/// 1:1: `export class DocumentSemanticTokensFeature`
class DocumentSemanticTokensFeature extends Disposable {
  DocumentSemanticTokensFeature(
    Object semanticTokensStylingService,
    Object modelService,
    IThemeServiceType themeService,
    IConfigurationServiceType configurationService,
    Object languageFeatureDebounceService,
    Object languageFeaturesService,
  ) : super() {
    final ResourceMap<ModelSemanticColoring> watchers =
        ResourceMap<ModelSemanticColoring>();
    _watchers = watchers;
    final DisposableStore providerChangeListeners =
        register(DisposableStore());

    final Object provider =
        (languageFeaturesService as dynamic).documentSemanticTokensProvider;

    void _registerModel(Object model) {
      watchers.get((model as dynamic).uri as URI)?.dispose();
      watchers.set(
          (model as dynamic).uri as URI,
          ModelSemanticColoring(
              model,
              semanticTokensStylingService,
              languageFeatureDebounceService,
              languageFeaturesService));
    }

    void deregister(Object model, ModelSemanticColoring modelSemanticColoring) {
      modelSemanticColoring.dispose();
      watchers.delete((model as dynamic).uri as URI);
    }

    void handleSettingOrThemeChange(bool themeChanged) {
      for (final Object model in (modelService as dynamic).getModels() as List) {
        // Updating tokens can synchronously dispose another model in this snapshot.
        if (_modelIsDisposed(model)) {
          continue;
        }
        final ModelSemanticColoring? curr =
            watchers.get((model as dynamic).uri as URI);
        if (isSemanticColoringEnabled(model, themeService, configurationService)) {
          if (curr == null) {
            _registerModel(model);
          } else if (themeChanged) {
            try {
              curr.handleThemeChange();
            } catch (err) {
              onUnexpectedError(err);
            }
          }
        } else {
          if (curr != null) {
            deregister(model, curr);
          }
        }
      }
    }

    void bindProviderChangeListeners() {
      providerChangeListeners.clear();
      for (final Object p in (provider as dynamic).allNoModel() as List) {
        final Object? onDidChange = _readOnDidChange(p);
        if (onDidChange is Function) {
          // ADAPTATION (batch868): this port's `Event<T>` delivers one
          // argument even when `T` is `void`, so a zero-argument listener would
          // throw `NoSuchMethodError` on fire. Accept (and ignore) it, matching
          // the TS `() => void` listener that the event invokes without args.
          providerChangeListeners.add(onDidChange((dynamic _) {
            for (final ModelSemanticColoring watcher in watchers.values()) {
              watcher.handleProviderDidChange(p as IDocumentSemanticTokensProvider);
            }
          }) as IDisposable);
        }
      }
    }

    for (final Object model in (modelService as dynamic).getModels() as List) {
      if (isSemanticColoringEnabled(model, themeService, configurationService)) {
        _registerModel(model);
      }
    }
    register((modelService as dynamic).onModelAdded((Object model) {
      if (isSemanticColoringEnabled(model, themeService, configurationService)) {
        _registerModel(model);
      }
    }) as IDisposable);
    register((modelService as dynamic).onModelRemoved((Object model) {
      final ModelSemanticColoring? curr =
          watchers.get((model as dynamic).uri as URI);
      if (curr != null) {
        deregister(model, curr);
      }
    }) as IDisposable);
    register((configurationService as dynamic)
        .onDidChangeConfiguration((Object e) {
      if ((e as dynamic)
          .affectsConfiguration(SEMANTIC_HIGHLIGHTING_SETTING_ID) as bool) {
        handleSettingOrThemeChange(false);
      }
    }) as IDisposable);
    register((themeService as dynamic)
        .onDidColorThemeChange((dynamic _) => handleSettingOrThemeChange(true)) as IDisposable);
    bindProviderChangeListeners();
    register((provider as dynamic).onDidChange((dynamic _) {
      bindProviderChangeListeners();
      for (final ModelSemanticColoring watcher in watchers.values()) {
        watcher.handleRegistryChange();
      }
    }) as IDisposable);
  }

  late final ResourceMap<ModelSemanticColoring> _watchers;

  @override
  void dispose() {
    for (final ModelSemanticColoring watcher in _watchers.values()) {
      watcher.dispose();
    }
    _watchers.clear();
    super.dispose();
  }
}

class ModelSemanticColoring extends Disposable {
  ModelSemanticColoring(
    this._model,
    this._semanticTokensStylingService,
    Object languageFeatureDebounceService,
    Object languageFeaturesService,
  ) : super() {
    _provider = (languageFeaturesService as dynamic)
        .documentSemanticTokensProvider as LanguageFeatureRegistry<Object?>;
    _debounceInformation = (languageFeatureDebounceService as dynamic).forFeature(
        _provider,
        'DocumentSemanticTokens',
        <String, int>{'min': REQUEST_MIN_DELAY, 'max': REQUEST_MAX_DELAY});
    _fetchDocumentSemanticTokens = register(RunOnceScheduler(
        () => _fetchDocumentSemanticTokensNow(), REQUEST_MIN_DELAY));
    _currentDocumentResponse = null;
    _currentDocumentRequestCancellationTokenSource = null;
    _providersChangedDuringRequest = false;
    _updateRelevantProviders();

    register((_model as dynamic).onDidChangeContent((Object e) {
      if (!_fetchDocumentSemanticTokens.isScheduled()) {
        _fetchDocumentSemanticTokens.schedule(
            ((_debounceInformation as dynamic).get(_model) as num).toInt());
      }
    }) as IDisposable);
    register((_model as dynamic).onDidChangeAttached((dynamic _) {
      if (!_fetchDocumentSemanticTokens.isScheduled()) {
        _fetchDocumentSemanticTokens.schedule(
            ((_debounceInformation as dynamic).get(_model) as num).toInt());
      }
    }) as IDisposable);
    register((_model as dynamic).onDidChangeLanguage((dynamic _) {
      // clear any outstanding state
      if (_currentDocumentResponse != null) {
        _currentDocumentResponse!.dispose();
        _currentDocumentResponse = null;
      }
      if (_currentDocumentRequestCancellationTokenSource != null) {
        _currentDocumentRequestCancellationTokenSource!.cancel();
        _currentDocumentRequestCancellationTokenSource = null;
      }
      _setDocumentSemanticTokens(null, null, null, <Object?>[]);
      _updateRelevantProviders();
      _fetchDocumentSemanticTokens.schedule(0);
    }) as IDisposable);

    _fetchDocumentSemanticTokens.schedule(0);
  }

  static int REQUEST_MIN_DELAY = 300;
  static int REQUEST_MAX_DELAY = 2000;

  bool _isDisposed = false;
  final Object _model;
  late final LanguageFeatureRegistry<Object?> _provider;
  late final Object _debounceInformation;
  late final RunOnceScheduler _fetchDocumentSemanticTokens;
  SemanticTokensResponse? _currentDocumentResponse;
  CancellationTokenSource? _currentDocumentRequestCancellationTokenSource;
  Set<IDocumentSemanticTokensProvider> _relevantProviders =
      <IDocumentSemanticTokensProvider>{};
  bool _providersChangedDuringRequest = false;
  final Object _semanticTokensStylingService;

  void handleThemeChange() {
    _setDocumentSemanticTokens(null, null, null, <Object?>[]);
    _fetchDocumentSemanticTokens.schedule(
        ((_debounceInformation as dynamic).get(_model) as num).toInt());
  }

  void handleRegistryChange() {
    _updateRelevantProviders();
    _fetchDocumentSemanticTokens.schedule(
        ((_debounceInformation as dynamic).get(_model) as num).toInt());
  }

  void handleProviderDidChange(IDocumentSemanticTokensProvider provider) {
    if (!_relevantProviders.contains(provider)) {
      return;
    }
    if (_currentDocumentRequestCancellationTokenSource != null) {
      // there is already a request running,
      _providersChangedDuringRequest = true;
      return;
    }
    _fetchDocumentSemanticTokens.schedule(0);
  }

  void _updateRelevantProviders() {
    _relevantProviders =
        (_provider.all(_model as ILanguageFeatureModel) as List).cast<IDocumentSemanticTokensProvider>().toSet();
  }

  @override
  void dispose() {
    if (_currentDocumentResponse != null) {
      _currentDocumentResponse!.dispose();
      _currentDocumentResponse = null;
    }
    if (_currentDocumentRequestCancellationTokenSource != null) {
      _currentDocumentRequestCancellationTokenSource!.cancel();
      _currentDocumentRequestCancellationTokenSource = null;
    }
    _setDocumentSemanticTokens(null, null, null, <Object?>[]);
    _isDisposed = true;
    super.dispose();
  }

  void _fetchDocumentSemanticTokensNow() {
    if (_currentDocumentRequestCancellationTokenSource != null) {
      // there is already a request running, let it finish...
      return;
    }

    if (!hasDocumentSemanticTokensProvider(_provider, _model as ILanguageFeatureModel)) {
      // there is no provider
      if (_currentDocumentResponse != null) {
        // there are semantic tokens set
        (_model as dynamic).tokenization.setSemanticTokens(null, false);
      }
      return;
    }

    if (!((_model as dynamic).isAttachedToEditor() as bool)) {
      // this document is not visible, there is no need to fetch semantic tokens
      return;
    }

    final CancellationTokenSource cancellationTokenSource =
        CancellationTokenSource();
    final IDocumentSemanticTokensProvider? lastProvider =
        _currentDocumentResponse?.provider;
    final String? lastResultId =
        _currentDocumentResponse == null ? null : _currentDocumentResponse!.resultId;
    final Future<Object?> request = getDocumentSemanticTokens(
            _provider, _model, lastProvider, lastResultId,
            cancellationTokenSource.token);
    _currentDocumentRequestCancellationTokenSource = cancellationTokenSource;
    _providersChangedDuringRequest = false;

    final List<Object?> pendingChanges = <Object?>[];
    final Object contentChangeListener = (_model as dynamic)
        .onDidChangeContent((Object e) => pendingChanges.add(e)) as Object;

    final StopWatch sw = StopWatch(false);
    request.then((Object? res) {
      (_debounceInformation as dynamic).update(_model, sw.elapsed());
      _currentDocumentRequestCancellationTokenSource = null;
      (contentChangeListener as dynamic).dispose();

      if (res == null) {
        _setDocumentSemanticTokens(null, null, null, pendingChanges);
      } else {
        final DocumentSemanticTokensResult resTyped =
            res as DocumentSemanticTokensResult;
        final Object? tokens = resTyped.tokens;
        final SemanticTokensProviderStyling styling =
            (_semanticTokensStylingService as dynamic)
                .getStyling(resTyped.provider) as SemanticTokensProviderStyling;
        _setDocumentSemanticTokens(
            resTyped.provider, tokens, styling, pendingChanges);
      }
    }, onError: (Object err) {
      final bool isExpectedError = isCancellationError(err) ||
          (err.toString().contains('busy'));
      if (!isExpectedError) {
        onUnexpectedError(err);
      }

      // Semantic tokens eats up all errors and considers errors to mean that
      // the result is temporarily not available.
      _currentDocumentRequestCancellationTokenSource = null;
      (contentChangeListener as dynamic).dispose();

      if (pendingChanges.isNotEmpty || _providersChangedDuringRequest) {
        if (!_fetchDocumentSemanticTokens.isScheduled()) {
          _fetchDocumentSemanticTokens.schedule(
              ((_debounceInformation as dynamic).get(_model) as num).toInt());
        }
      }
    });
  }

  static void _copy(List<int> src, int srcOffset, List<int> dest,
      int destOffset, int length) {
    // protect against overflows
    length = _minI(length, dest.length - destOffset, src.length - srcOffset);
    for (int i = 0; i < length; i++) {
      dest[destOffset + i] = src[srcOffset + i];
    }
  }

  static int _minI(int a, int b, int c) => a < b ? (a < c ? a : c) : (b < c ? b : c);

  /// Bridge for the port verification test (source member is private).
  void setDocumentSemanticTokensForTest(
    IDocumentSemanticTokensProvider? provider,
    Object? tokens,
    SemanticTokensProviderStyling? styling,
    List<Object?> pendingChanges,
  ) =>
      _setDocumentSemanticTokens(provider, tokens, styling, pendingChanges);

  void _setDocumentSemanticTokens(
    IDocumentSemanticTokensProvider? provider,
    Object? tokens,
    SemanticTokensProviderStyling? styling,
    List<Object?> pendingChanges,
  ) {
    final SemanticTokensResponse? currentResponse = _currentDocumentResponse;
    void rescheduleIfNeeded() {
      if ((pendingChanges.isNotEmpty || _providersChangedDuringRequest) &&
          !_fetchDocumentSemanticTokens.isScheduled()) {
        _fetchDocumentSemanticTokens.schedule(
            ((_debounceInformation as dynamic).get(_model) as num).toInt());
      }
    }

    if (_currentDocumentResponse != null) {
      _currentDocumentResponse!.dispose();
      _currentDocumentResponse = null;
    }
    if (_isDisposed) {
      // disposed!
      if (provider != null && tokens != null) {
        provider.releaseDocumentSemanticTokens((tokens as dynamic).resultId as String);
      }
      return;
    }
    if (provider == null || styling == null) {
      (_model as dynamic).tokenization.setSemanticTokens(null, false);
      return;
    }
    if (tokens == null) {
      (_model as dynamic).tokenization.setSemanticTokens(null, true);
      rescheduleIfNeeded();
      return;
    }

    Object effectiveTokens = tokens;
    if (isSemanticTokensEdits(effectiveTokens)) {
      final SemanticTokensEdits edits = effectiveTokens as SemanticTokensEdits;
      final String? resultId = edits.label;
      final rejectInvalidEdits = (bool requestFullRefresh) {
        provider.releaseDocumentSemanticTokens(resultId ?? '');
        (_model as dynamic).tokenization.setSemanticTokens(null, true);
        if (requestFullRefresh) {
          _fetchDocumentSemanticTokens.schedule(0);
        }
      };
      if (currentResponse == null) {
        // not possible!
        rejectInvalidEdits(false);
        return;
      }
      if (edits.edits.isEmpty) {
        // nothing to do!
        effectiveTokens = SemanticTokens(<int>[...currentResponse.data]);
      } else {
        int deltaLength = 0;
        for (final Object? edit in edits.edits) {
          final dynamic e = edit;
          final List<int>? data = (e.data as List?)?.cast<int>();
          deltaLength += (data?.length ?? 0) - (e.deleteCount as int);
        }

        final List<int> srcData = currentResponse.data;
        final int destDataLength = srcData.length + deltaLength;
        if (destDataLength < 0) {
          styling.warnInvalidEditDeleteCount(currentResponse.resultId, resultId,
              srcData.length, deltaLength);
          rejectInvalidEdits(true);
          return;
        }
        final List<int> destData = List<int>.filled(destDataLength, 0);

        int srcLastStart = srcData.length;
        int destLastStart = destData.length;
        for (int i = edits.edits.length - 1; i >= 0; i--) {
          final dynamic edit = edits.edits[i];

          if ((edit.start as int) > srcData.length) {
            styling.warnInvalidEditStart(
                currentResponse.resultId, resultId, i, edit.start as int,
                srcData.length);
            rejectInvalidEdits(true);
            return;
          }

          final int copyCount = srcLastStart - ((edit.start as int) + (edit.deleteCount as int));
          if (copyCount > 0) {
            _copy(srcData, srcLastStart - copyCount, destData,
                destLastStart - copyCount, copyCount);
            destLastStart -= copyCount;
          }

          final List<int>? data = (edit.data as List?)?.cast<int>();
          if (data != null) {
            _copy(data, 0, destData, destLastStart - data.length, data.length);
            destLastStart -= data.length;
          }

          srcLastStart = edit.start as int;
        }

        if (srcLastStart > 0) {
          _copy(srcData, 0, destData, 0, srcLastStart);
        }

        effectiveTokens = SemanticTokens(destData);
      }
    }

    if (isSemanticTokens(effectiveTokens)) {
      final SemanticTokens tokensFull = effectiveTokens as SemanticTokens;
      _currentDocumentResponse = SemanticTokensResponse(
          provider, tokensFull.resultId, tokensFull.data);

      final Object result =
          toMultilineTokens2(tokensFull, styling, (_model as dynamic).getLanguageId() as String);

      // Adjust incoming semantic tokens
      if (pendingChanges.isNotEmpty) {
        // 1. Adjust incoming semantic tokens
        // 2. Request them again
        for (final Object? change in pendingChanges) {
          for (final Object area in (result as List)) {
            for (final Object singleChange in ((change as dynamic).changes as List)) {
              (area as dynamic).applyEdit(
                  (singleChange as dynamic).range, (singleChange as dynamic).text);
            }
          }
        }
      }

      (_model as dynamic).tokenization.setSemanticTokens(result, true);
    } else {
      (_model as dynamic).tokenization.setSemanticTokens(null, true);
    }

    rescheduleIfNeeded();
  }
}

/// `ITextModel.isDisposed()`; this port's `TextModel` exposes
/// `isModelDisposed()` (same adaptation as wordHighlighter/indentation).
bool _modelIsDisposed(Object model) {
  final dynamic m = model;
  try {
    return m.isModelDisposed() as bool;
  } on NoSuchMethodError {
    return m.isDisposed() as bool;
  }
}

/// JS `obj.onDidChange` semantics: a missing member yields `undefined` instead
/// of throwing (some providers have no `onDidChange`).
Object? _readOnDidChange(Object obj) {
  try {
    return (obj as dynamic).onDidChange;
  } on NoSuchMethodError {
    return null;
  }
}

/// 1:1: `class SemanticTokensResponse`
class SemanticTokensResponse {
  SemanticTokensResponse(this.provider, this.resultId, this.data);

  final IDocumentSemanticTokensProvider provider;
  final String? resultId;
  final List<int> data;

  void dispose() {
    provider.releaseDocumentSemanticTokens(resultId ?? '');
  }
}

/// 1:1: source module-level `registerEditorFeature(DocumentSemanticTokensFeature)`.
/// Dart has no top-level statements; the registration side effect is exposed
/// as a function that the host calls during editor feature setup.
void registerDocumentSemanticTokensFeature() {
  registerEditorFeature((a, b, c, d, e, f) =>
      DocumentSemanticTokensFeature(a, b, c, d, e, f));
}
