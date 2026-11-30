// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/services/editorWorkerService.ts
// @bfbf12b (541 lines). Translated 1:1. Do not refactor.
//
// Dart-side adaptations (forced by the language, no semantic changes):
//   * constructor decorators -> positional parameters (repo convention).
//   * `Proxied<EditorWorker>` (the worker object reached through the ported
//     web-worker proxy) is carried as `Object`; the `$`-methods are dispatched
//     dynamically, exactly like the TS proxy is accessed structurally.
//   * `IEditorWorkerService` -> [IEditorWorkerServiceType]; the source's
//     `IDocumentDiff` / `IDocumentDiffProviderOptions` live in two libraries in
//     the port (services/editorWorker.dart and diff/documentDiffProvider.dart),
//     so the interface signatures use the former (empty carriers) while the
//     concrete diff object implements both.
//   * `languages.CompletionItemProvider` / `CompletionList` are not part of the
//     ported `languages.dart` surface yet (pending TS interfaces), so the word
//     based provider is a plain class and its result is a local carrier.
//   * `SynchronousWorkerClient<T>`: `proxy` is the instance itself; the TS
//     `as Proxied<T>` assertion has no runtime effect, so the port returns it
//     unchanged.
//   * `EditorWorkerHost` is an abstract class in the port (TS object literal),
//     so a small private implementation forwards `$fhr`.
//   * `WorkerTextModelSyncClient` receives the remote channel proxy through a
//     private adapter that reproduces the TS proxy's `$`-prefixed protocol
//     method names (`$acceptNewModel` / `$acceptModelChanged` /
//     `$acceptRemovedModel`).
//   * `FileAccess.asBrowserUri` / `new URL(..., import.meta.url)` are opaque
//     carriers here; the bundler location is a lazily built `Uri`.
// ---------------------------------------------------------------------------

import '../../../base/browser/dom.dart' show WindowIntervalTimer;
import '../../../base/browser/window.dart' show mainWindow;
import '../../../base/common/arrays.dart' show isNonEmptyArray;
import '../../../base/common/async.dart' show RunOnceScheduler, timeout;
import '../../../base/common/errors.dart' show canceled, onUnexpectedError;
import '../../../base/common/lifecycle.dart'
    show Disposable, IDisposable, toDisposable;
import '../../../base/common/network.dart' show FileAccess;
import '../../../base/common/stopwatch.dart' show StopWatch;
import '../../../base/common/uri.dart' show URI;
import '../../../base/common/worker/web_worker.dart'
    show IWebWorkerClient, logOnceWebWorkerWarning;
import '../../../platform/log/common/log.dart' show ILogServiceType;
import '../../../platform/web_worker/browser/web_worker_descriptor.dart'
    show WebWorkerDescriptor;
import '../../../platform/web_worker/browser/web_worker_service.dart'
    show IWebWorkerServiceType;
import '../../common/core/edits/string_edit.dart'
    show ISerializedStringReplacement, StringEdit;
import '../../common/core/position.dart' show IPosition, Position;
import '../../common/core/range.dart' show IRange, Range;
import '../../common/core/ranges/line_range.dart' show LineRange;
import '../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../common/diff/lines_diff_computer.dart'
    show ILinesDiffComputerOptions, MovedText;
import '../../common/diff/range_mapping.dart'
    show DetailedLineRangeMapping, LineRangeMapping, RangeMapping;
import '../../common/languages/language_configuration_registry.dart'
    show ILanguageConfigurationServiceForRegistry, ResolvedLanguageConfiguration;
import '../../common/services/completions_enablement.dart'
    show isCompletionsEnabledWithTextResourceConfig;
import '../../common/services/editor_web_worker.dart'
    show EditorWorker, IDiffComputationResult;
import '../../common/services/editor_worker.dart' as ew
    show
        DiffAlgorithmName,
        IDocumentDiff,
        IEditorWorkerServiceType,
        ICharChange,
        ILineChange,
        IStringDiffOptions,
        IStringEditFromDiff,
        IUnicodeHighlightsResult;
import '../../common/services/editor_worker_host.dart' show EditorWorkerHost;
import '../../common/services/language_features_service.dart'
    show LanguageFeaturesService;
import '../../common/services/model.dart'
    show IModelServiceType, ITextModelForModelService;
import '../../common/services/text_model_sync/text_model_sync.impl.dart'
    show WorkerTextModelSyncClient;
import '../../common/services/text_model_sync/text_model_sync.protocol.dart'
    show IRawModelData, IWorkerTextModelSyncChannelServer;
import '../../common/services/text_resource_configuration.dart'
    show ITextResourceConfigurationServiceType;
import '../../common/model/mirror_text_model.dart' show IModelChangedEvent;

/// 1:1: `const STOP_WORKER_DELTA_TIME_MS = 5 * 60 * 1000`.
const int STOP_WORKER_DELTA_TIME_MS = 5 * 60 * 1000;

/// 1:1: `function canSyncModel(modelService, resource): boolean`.
bool _canSyncModel(IModelServiceType modelService, URI resource) {
  final ITextModelForModelService? model = modelService.getModel(resource);
  if (model == null) {
    return false;
  }
  if ((model as dynamic).isTooLargeForSyncing() as bool) {
    return false;
  }
  return true;
}

/// 1:1: `export class EditorWorkerService extends Disposable implements
/// IEditorWorkerService`.
class EditorWorkerService extends Disposable
    implements ew.IEditorWorkerServiceType {
  /// 1:1: `public static readonly workerDescriptor = new WebWorkerDescriptor({...})`.
  static final WebWorkerDescriptor workerDescriptor = WebWorkerDescriptor(
    label: 'editorWorkerService',
    esmModuleLocation: () => FileAccess.asBrowserUri(
        'vs/editor/common/services/editorWebWorkerMain.js'),
    esmModuleLocationBundler: () =>
        Uri.parse('file:///vs/editor/common/services/editorWebWorkerMain.ts?esm'),
  );

  final IModelServiceType _modelService;
  late final WorkerManager _workerManager;
  final ILogServiceType _logService;
  final ILanguageConfigurationServiceForRegistry _languageConfigurationService;

  EditorWorkerService(
    this._modelService,
    ITextResourceConfigurationServiceType configurationService,
    this._logService,
    this._languageConfigurationService,
    LanguageFeaturesService languageFeaturesService,
    IWebWorkerServiceType? webWorkerService,
  ) {
    _workerManager = register(WorkerManager(
        EditorWorkerService.workerDescriptor,
        this._modelService,
        webWorkerService));

    // register default link-provider and default completions-provider
    register(languageFeaturesService.linkProvider.register(
        <String, Object?>{'language': '*', 'hasAccessToAllModels': true},
        <String, Object?>{
          'provideLinks': (dynamic model, Object? token) async {
            if (!_canSyncModel(this._modelService, model.uri as URI)) {
              return <String, Object?>{'links': <Object?>[]}; // File too large
            }
            final dynamic worker = await this._workerWithResources(
                <URI>[model.uri as URI]);
            final Object? links = await worker.$computeLinks(
                (model.uri as URI).toString());
            return links != null ? <String, Object?>{'links': links} : null;
          }
        }));
    register(languageFeaturesService.completionProvider.register(
        '*',
        WordBasedCompletionItemProvider(
            this._workerManager,
            configurationService,
            this._modelService,
            this._languageConfigurationService,
            this._logService,
            languageFeaturesService)));
  }

  /// 1:1: `canComputeUnicodeHighlights(uri): boolean`.
  bool canComputeUnicodeHighlights(URI uri) {
    return _canSyncModel(this._modelService, uri);
  }

  /// 1:1: `async computedUnicodeHighlights(uri, options, range?)`.
  Future<ew.IUnicodeHighlightsResult> computedUnicodeHighlights(
      URI uri, Object options, [IRange? range]) async {
    final dynamic worker =
        await this._workerWithResources(<URI>[uri]);
    return await worker.$computeUnicodeHighlights(
            uri.toString(), options, range)
        as ew.IUnicodeHighlightsResult;
  }

  /// 1:1: `async computeDiff(original, modified, options, algorithm, verify?)`.
  Future<ew.IDocumentDiff?> computeDiff(
      URI original,
      URI modified,
      Object options,
      ew.DiffAlgorithmName algorithm,
      [bool? verify]) async {
    final dynamic worker = await this._workerWithResources(
        <URI>[original, modified], true); // forceLargeModels
    final Object? raw = await worker.$computeDiff(
        original.toString(), modified.toString(), options, algorithm, verify);
    if (raw == null) {
      return null;
    }
    final IDiffComputationResult result = raw as IDiffComputationResult;
    // Convert from space efficient JSON data to rich objects.
    return _DocumentDiff(
      identical: result.identical,
      quitEarly: result.quitEarly,
      validity: result.validity,
      fallback: result.fallback,
      changes: _toLineRangeMappings(result.changes),
      moves: result.moves
          .map<MovedText>((dynamic m) => MovedText(
                LineRangeMapping(
                    LineRange(m.$1 as int, m.$2 as int),
                    LineRange(m.$3 as int, m.$4 as int)),
                _toLineRangeMappings((m.$5 as List).cast<ew.ILineChange>()),
              ))
          .toList(),
    );
  }

  /// 1:1: `function toLineRangeMappings(changes)` (hoisted in `computeDiff`).
  List<DetailedLineRangeMapping> _toLineRangeMappings(
      List<ew.ILineChange> changes) {
    return changes.map<DetailedLineRangeMapping>((ew.ILineChange c) {
      return DetailedLineRangeMapping(
        LineRange(c.$1, c.$2),
        LineRange(c.$3, c.$4),
        c.$5
            ?.map<RangeMapping>((ew.ICharChange cc) => RangeMapping(
                  Range(cc.$1, cc.$2, cc.$3, cc.$4),
                  Range(cc.$5, cc.$6, cc.$7, cc.$8),
                ))
            .toList(),
      );
    }).toList();
  }

  /// 1:1: `canComputeDirtyDiff(original, modified): boolean`.
  bool canComputeDirtyDiff(URI original, URI modified) {
    return _canSyncModel(this._modelService, original) &&
        _canSyncModel(this._modelService, modified);
  }

  /// 1:1: `async computeDirtyDiff(original, modified, ignoreTrimWhitespace)`.
  Future<List<Object>?> computeDirtyDiff(
      URI original, URI modified, bool ignoreTrimWhitespace) async {
    final dynamic worker = await this._workerWithResources(
        <URI>[original, modified]);
    return await worker.$computeDirtyDiff(original.toString(),
        modified.toString(), ignoreTrimWhitespace) as List<Object>?;
  }

  /// 1:1: `async computeMoreMinimalEdits(resource, edits, pretty = false)`.
  Future<List<Object>?> computeMoreMinimalEdits(URI resource, Object? edits,
      [bool? pretty]) {
    if (isNonEmptyArray<Object?>(edits)) {
      if (!_canSyncModel(this._modelService, resource)) {
        return Future<List<Object>?>.value(
            (edits as List).cast<Object>()); // File too large
      }
      final StopWatch sw = StopWatch.create();
      final Future<List<Object>?> result = this
          ._workerWithResources(<URI>[resource])
          .then((Object worker) async {
        return await (worker as dynamic).$computeMoreMinimalEdits(
            resource.toString(), edits, pretty ?? false) as List<Object>?;
      });
      result.whenComplete(() => this._logService.trace(
          'FORMAT#computeMoreMinimalEdits',
          <Object?>[resource.toString(true), sw.elapsed()]));
      final dynamic fallback = timeout(1000);
      return Future.any<List<Object>?>(
          <Future<List<Object>?>>[result, fallback.then((_) => (edits as List).cast<Object>())]);
    } else {
      return Future<List<Object>?>.value(null);
    }
  }

  /// 1:1: `computeHumanReadableDiff(resource, edits)`.
  Future<List<Object>?> computeHumanReadableDiff(URI resource, Object? edits) {
    if (isNonEmptyArray<Object?>(edits)) {
      if (!_canSyncModel(this._modelService, resource)) {
        return Future<List<Object>?>.value(
            (edits as List).cast<Object>()); // File too large
      }
      final StopWatch sw = StopWatch.create();
      final ILinesDiffComputerOptions opts = ILinesDiffComputerOptions(
          ignoreTrimWhitespace: false,
          maxComputationTimeMs: 1000,
          computeMoves: false);
      final Future<List<Object>?> result =
          this._workerWithResources(<URI>[resource]).then((Object worker) async {
        return await (worker as dynamic).$computeHumanReadableDiff(
            resource.toString(), edits, opts) as List<Object>?;
      }).catchError((Object err) {
        onUnexpectedError(err);
        // In case of an exception, fall back to computeMoreMinimalEdits
        return this.computeMoreMinimalEdits(resource, edits, true);
      });
      result.whenComplete(() => this._logService.trace(
          'FORMAT#computeHumanReadableDiff',
          <Object?>[resource.toString(true), sw.elapsed()]));
      return result;
    } else {
      return Future<List<Object>?>.value(null);
    }
  }

  /// 1:1: `async computeStringEditFromDiff(original, modified, options,
  /// algorithm): Promise<StringEdit>`.
  Future<Object> computeStringEditFromDiff(String original, String modified,
      ew.IStringDiffOptions options, ew.DiffAlgorithmName algorithm) async {
    return (await this.computeStringEditFromDiffWithMetadata(
            original, modified, options, algorithm))
        .edit;
  }

  /// 1:1: `async computeStringEditFromDiffWithMetadata(...)`.
  Future<ew.IStringEditFromDiff> computeStringEditFromDiffWithMetadata(
      String original,
      String modified,
      ew.IStringDiffOptions options,
      ew.DiffAlgorithmName algorithm) async {
    try {
      final dynamic worker = await this._workerWithResources(<URI>[]);
      final Object? result = await worker.$computeStringDiff(
          original, modified, options, algorithm);
      final dynamic r = result;
      return _StringEditFromDiff(
        StringEdit.fromJson((r.edit as List)
            .cast<ISerializedStringReplacement>()),
        r.isCoarse as bool,
      );
    } catch (e) {
      onUnexpectedError(e);
      return _StringEditFromDiff(
          StringEdit.replace(OffsetRange.ofLength(original.length), modified),
          true);
    }
  }

  /// 1:1: `canNavigateValueSet(resource): boolean`.
  bool canNavigateValueSet(URI resource) {
    return _canSyncModel(this._modelService, resource);
  }

  /// 1:1: `async navigateValueSet(resource, range, up)`.
  Future<Object?> navigateValueSet(URI resource, IRange range, bool up) async {
    final ITextModelForModelService? model = this._modelService.getModel(resource);
    if (model == null) {
      return null;
    }
    final dynamic m = model;
    final ResolvedLanguageConfiguration langConfig = this
        ._languageConfigurationService
        .getLanguageConfiguration(m.getLanguageId() as String);
    final dynamic wordDefRegExp = langConfig.getWordDefinition();
    final String wordDef = wordDefRegExp.source as String;
    final String wordDefFlags = wordDefRegExp.flags as String;
    final dynamic worker = await this._workerWithResources(<URI>[resource]);
    return await worker.$navigateValueSet(
        resource.toString(), range, up, wordDef, wordDefFlags);
  }

  /// 1:1: `canComputeWordRanges(resource): boolean`.
  bool canComputeWordRanges(URI resource) {
    return _canSyncModel(this._modelService, resource);
  }

  /// 1:1: `async computeWordRanges(resource, range)`.
  Future<Map<String, List<IRange>>?> computeWordRanges(
      URI resource, IRange range) async {
    final ITextModelForModelService? model = this._modelService.getModel(resource);
    if (model == null) {
      return null;
    }
    final dynamic m = model;
    final ResolvedLanguageConfiguration langConfig = this
        ._languageConfigurationService
        .getLanguageConfiguration(m.getLanguageId() as String);
    final dynamic wordDefRegExp = langConfig.getWordDefinition();
    final String wordDef = wordDefRegExp.source as String;
    final String wordDefFlags = wordDefRegExp.flags as String;
    final dynamic worker = await this._workerWithResources(<URI>[resource]);
    return await worker.$computeWordRanges(
            resource.toString(), range, wordDef, wordDefFlags)
        as Map<String, List<IRange>>?;
  }

  /// 1:1: `async findSectionHeaders(uri, options)`.
  Future<List<Object>> findSectionHeaders(URI uri, Object options) async {
    final dynamic worker = await this._workerWithResources(<URI>[uri]);
    return await worker.$findSectionHeaders(uri.toString(), options)
        as List<Object>;
  }

  /// 1:1: `async computeDefaultDocumentColors(uri)`.
  Future<List<Object>?> computeDefaultDocumentColors(URI uri) async {
    final dynamic worker = await this._workerWithResources(<URI>[uri]);
    return await worker.$computeDefaultDocumentColors(uri.toString())
        as List<Object>?;
  }

  /// 1:1: `private async _workerWithResources(resources, forceLargeModels)`.
  Future<Object> _workerWithResources(List<URI> resources,
      [bool forceLargeModels = false]) async {
    final EditorWorkerClient worker = await this._workerManager.withWorker();
    return await worker.workerWithSyncedResources(resources, forceLargeModels);
  }
}

/// 1:1: `class WordBasedCompletionItemProvider implements
/// languages.CompletionItemProvider`.
///
/// `languages.CompletionItemProvider` is still a pending interface in the port;
/// the class is registered as an opaque provider and keeps the source names.
class WordBasedCompletionItemProvider {
  WordBasedCompletionItemProvider(
    this._workerManager,
    this._configurationService,
    this._modelService,
    this._languageConfigurationService,
    this._logService,
    this._languageFeaturesService,
  );

  final WorkerManager _workerManager;
  final ITextResourceConfigurationServiceType _configurationService;
  final IModelServiceType _modelService;
  final ILanguageConfigurationServiceForRegistry _languageConfigurationService;
  final ILogServiceType _logService;
  final LanguageFeaturesService _languageFeaturesService;

  /// 1:1: `readonly _debugDisplayName = 'wordbasedCompletions'`.
  // ignore: unused_field
  final String _debugDisplayName = 'wordbasedCompletions';

  /// 1:1: `async provideCompletionItems(model, position)`.
  Future<_CompletionList?> provideCompletionItems(
      dynamic model, Position position) async {
    final dynamic config = this._configurationService.getValue$2(
        model.uri as URI, position, 'editor');
    if (config.wordBasedSuggestions == 'off') {
      return null;
    }

    if (config.wordBasedSuggestions == 'offWithInlineSuggestions' &&
        this._languageFeaturesService.inlineCompletionsProvider
            .has(model) &&
        isCompletionsEnabledWithTextResourceConfig(
            this._configurationService,
            model.uri as URI,
            model.getLanguageId() as String)) {
      return null;
    }

    final List<URI> models = <URI>[];
    if (config.wordBasedSuggestions == 'currentDocument') {
      // only current file and only if not too large
      if (_canSyncModel(this._modelService, model.uri as URI)) {
        models.add(model.uri as URI);
      }
    } else {
      // either all files or files of same language
      for (final ITextModelForModelService candidate
          in this._modelService.getModels()) {
        final dynamic c = candidate;
        if (!_canSyncModel(
            this._modelService, c.uri as URI)) {
          continue;
        }
        if (identical(candidate, model)) {
          models.insert(0, c.uri as URI);
        } else if (config.wordBasedSuggestions == 'allDocuments' ||
            c.getLanguageId() == model.getLanguageId()) {
          models.add(c.uri as URI);
        }
      }
    }

    if (models.isEmpty) {
      return null; // File too large, no other files
    }

    final dynamic wordDefRegExp = this
        ._languageConfigurationService
        .getLanguageConfiguration(model.getLanguageId() as String)
        .getWordDefinition();
    final IPosition? word = model.getWordAtPosition(position) as IPosition?;
    final Range replace = word == null
        ? Range.fromPositions(position)
        : Range(position.lineNumber, (word as dynamic).startColumn as int,
            position.lineNumber, (word as dynamic).endColumn as int);
    final Range insert =
        replace.setEndPosition(position.lineNumber, position.column);

    // Trace logging about the word and replace/insert ranges
    this._logService.trace('[WordBasedCompletionItemProvider]',
        <Object?>[
          'word: "${(word as dynamic)?.word ?? ''}", wordDef: "$wordDefRegExp", '
              'replace: [$replace], insert: [$insert]'
        ]);

    final EditorWorkerClient client = await this._workerManager.withWorker();
    final Object? data = await client.textualSuggest(
        models, (word as dynamic)?.word as String?, wordDefRegExp);
    if (data == null) {
      return null;
    }

    final dynamic d = data;
    return _CompletionList(
      duration: d.duration as num,
      suggestions: (d.words as List).map<Object?>((dynamic w) {
        return <String, Object?>{
          'kind': 18, // languages.CompletionItemKind.Text
          'label': w,
          'insertText': w,
          'range': <String, Object?>{'insert': insert, 'replace': replace},
        };
      }).toList(),
    );
  }
}

/// 1:1: `class WorkerManager extends Disposable`.
class WorkerManager extends Disposable {
  WorkerManager(
    this._workerDescriptor,
    this._modelService,
    this._webWorkerService,
  ) {
    _editorWorkerClient = null;
    _lastWorkerUsedTime = DateTime.now().millisecondsSinceEpoch;

    final WindowIntervalTimer stopWorkerInterval = register(WindowIntervalTimer());
    stopWorkerInterval.cancelAndSet(
        () => this._checkStopIdleWorker(),
        (STOP_WORKER_DELTA_TIME_MS / 2).round(),
        mainWindow);

    // check once per burst of removals, `getModels` is O(n) and many models can
    // be disposed at once
    final RunOnceScheduler checkStopEmptyWorker =
        register(RunOnceScheduler(() => this._checkStopEmptyWorker(), 0));
    register(this._modelService.onModelRemoved((dynamic _) {
      if (this._editorWorkerClient != null &&
          !checkStopEmptyWorker.isScheduled()) {
        checkStopEmptyWorker.schedule();
      }
    }));
  }

  final WebWorkerDescriptor _workerDescriptor;
  final IModelServiceType _modelService;
  final IWebWorkerServiceType? _webWorkerService;
  EditorWorkerClient? _editorWorkerClient;
  int _lastWorkerUsedTime = 0;

  @override
  void dispose() {
    if (this._editorWorkerClient != null) {
      this._editorWorkerClient!.dispose();
      this._editorWorkerClient = null;
    }
    super.dispose();
  }

  /// Check if the model service has no more models and stop the worker if that
  /// is the case.
  void _checkStopEmptyWorker() {
    if (this._editorWorkerClient == null) {
      return;
    }

    final List<ITextModelForModelService> models = this._modelService.getModels();
    if (models.isEmpty) {
      // There are no more models => nothing possible for me to do
      this._editorWorkerClient!.dispose();
      this._editorWorkerClient = null;
    }
  }

  /// Check if the worker has been idle for a while and then stop it.
  void _checkStopIdleWorker() {
    if (this._editorWorkerClient == null) {
      return;
    }

    final int timeSinceLastWorkerUsedTime =
        DateTime.now().millisecondsSinceEpoch - this._lastWorkerUsedTime;
    if (timeSinceLastWorkerUsedTime > STOP_WORKER_DELTA_TIME_MS) {
      this._editorWorkerClient!.dispose();
      this._editorWorkerClient = null;
    }
  }

  Future<EditorWorkerClient> withWorker() {
    this._lastWorkerUsedTime = DateTime.now().millisecondsSinceEpoch;
    if (this._editorWorkerClient == null) {
      this._editorWorkerClient = EditorWorkerClient(this._workerDescriptor,
          false, this._modelService, this._webWorkerService);
    }
    return Future<EditorWorkerClient>.value(this._editorWorkerClient);
  }
}

/// 1:1: `class SynchronousWorkerClient<T extends IDisposable> implements
/// IWebWorkerClient<T>`.
class SynchronousWorkerClient<T extends IDisposable>
    implements IWebWorkerClient {
  SynchronousWorkerClient(this._instance);

  final T _instance;

  @override
  Object get proxy => _instance;

  @override
  void dispose() {
    _instance.dispose();
  }

  @override
  void setChannel(String channel, Object handler) {
    throw StateError('Not supported');
  }

  @override
  Object getChannel(String channel) {
    throw StateError('Not supported');
  }
}

/// 1:1: `export interface IEditorWorkerClient`.
abstract class IEditorWorkerClient {
  Future<Object?> fhr(String method, List<Object?> args);
}

/// 1:1: `export class EditorWorkerClient extends Disposable implements
/// IEditorWorkerClient`.
class EditorWorkerClient extends Disposable implements IEditorWorkerClient {
  EditorWorkerClient(
    this._workerDescriptorOrWorker,
    this._keepIdleModels,
    this._modelService,
    this._webWorkerService,
  ) {
    _worker = null;
    _modelManager = null;
  }

  final Object _workerDescriptorOrWorker;
  final IModelServiceType _modelService;
  final Object? _webWorkerService;
  final bool _keepIdleModels;
  Object? _worker;
  WorkerTextModelSyncClient? _modelManager;
  bool _disposed = false;

  // foreign host request
  @override
  Future<Object?> fhr(String method, List<Object?> args) {
    throw StateError('Not implemented!');
  }

  Object _getOrCreateWorker() {
    if (_worker == null) {
      try {
        final IWebWorkerClient client =
            (this._webWorkerService as IWebWorkerServiceType)
                .createWorkerClient(this._workerDescriptorOrWorker);
        this._worker = client;
        // `IWebWorkerClient` exposes `dispose()` but is not nominally
        // `IDisposable` in the port; register the same teardown via
        // `toDisposable(client.dispose)`.
        register(toDisposable(client.dispose));
        EditorWorkerHost.setChannel(client, _createEditorWorkerHost());
      } catch (err) {
        logOnceWebWorkerWarning(err);
        this._worker = _createFallbackLocalWorker();
      }
    }
    return this._worker!;
  }

  Future<Object> _getProxy() async {
    try {
      final dynamic proxy = (this._getOrCreateWorker() as dynamic).proxy;
      await proxy.$ping();
      return proxy as Object;
    } catch (err) {
      logOnceWebWorkerWarning(err);
      this._worker = _createFallbackLocalWorker();
      return (this._worker as dynamic).proxy as Object;
    }
  }

  SynchronousWorkerClient<EditorWorker> _createFallbackLocalWorker() {
    return SynchronousWorkerClient<EditorWorker>(EditorWorker(null));
  }

  EditorWorkerHost _createEditorWorkerHost() {
    return _EditorWorkerHost(this);
  }

  WorkerTextModelSyncClient _getOrCreateModelManager(Object proxy) {
    if (this._modelManager == null) {
      this._modelManager = register(WorkerTextModelSyncClient(
          proxy is IWorkerTextModelSyncChannelServer
              ? proxy
              : _RemoteWorkerTextModelSyncChannelServer(proxy),
          this._modelService,
          this._keepIdleModels));
    }
    return this._modelManager!;
  }

  Future<Object> workerWithSyncedResources(List<URI> resources,
      [bool forceLargeModels = false]) async {
    if (this._disposed) {
      return Future<Object>.error(canceled());
    }
    final Object proxy = await this._getProxy();
    this
        ._getOrCreateModelManager(proxy)
        .ensureSyncedResources(resources, forceLargeModels);
    return proxy;
  }

  Future<Object?> textualSuggest(
      List<URI> resources, String? leadingWord, dynamic wordDefRegExp) async {
    final dynamic proxy = await this.workerWithSyncedResources(resources);
    final String wordDef = wordDefRegExp.source as String;
    final String wordDefFlags = wordDefRegExp.flags as String;
    return await proxy.$textualSuggest(
        resources.map((URI r) => r.toString()).toList(),
        leadingWord,
        wordDef,
        wordDefFlags);
  }

  @override
  void dispose() {
    super.dispose();
    this._disposed = true;
  }
}

/// Private `EditorWorkerHost` object literal (`_createEditorWorkerHost`).
class _EditorWorkerHost extends EditorWorkerHost {
  _EditorWorkerHost(this._client);

  final EditorWorkerClient _client;

  @override
  Future<Object?> $fhr(String method, List<Object?> args) =>
      _client.fhr(method, args);
}

/// Bridges the remote web-worker proxy to the ported
/// `IWorkerTextModelSyncChannelServer` (TS accesses the proxy structurally;
/// the ported protocol methods drop the `$` prefix while the remote proxy
/// exposes the `$` names).
class _RemoteWorkerTextModelSyncChannelServer
    implements IWorkerTextModelSyncChannelServer {
  _RemoteWorkerTextModelSyncChannelServer(this._proxy);

  final dynamic _proxy;

  @override
  void acceptNewModel(IRawModelData data) => _proxy.$acceptNewModel(data);

  @override
  void acceptModelChanged(String strURL, IModelChangedEvent e) =>
      _proxy.$acceptModelChanged(strURL, e);

  @override
  void acceptRemovedModel(String strURL) => _proxy.$acceptRemovedModel(strURL);
}

/// 1:1: `{ duration, suggestions }` `languages.CompletionList` carrier.
class _CompletionList {
  _CompletionList({required this.duration, required this.suggestions});

  final num duration;
  final List<Object?> suggestions;
}

/// 1:1: `IDocumentDiff` concrete carrier (`computeDiff` result).
class _DocumentDiff implements ew.IDocumentDiff {
  _DocumentDiff({
    required this.identical,
    required this.quitEarly,
    required this.validity,
    required this.fallback,
    required this.changes,
    required this.moves,
  });

  final bool identical;
  final bool quitEarly;
  final String? validity;
  final String? fallback;
  final List<DetailedLineRangeMapping> changes;
  final List<MovedText> moves;
}

/// 1:1: `IStringEditFromDiff` concrete carrier.
class _StringEditFromDiff implements ew.IStringEditFromDiff {
  _StringEditFromDiff(this.edit, this.isCoarse);

  @override
  final Object edit;
  @override
  final bool isCoarse;
}
