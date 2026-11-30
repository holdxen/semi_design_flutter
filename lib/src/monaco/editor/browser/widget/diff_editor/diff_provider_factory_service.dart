// 1:1 port of vscode/src/vs/editor/browser/widget/diff_editor/diffProviderFactoryService.ts
// File-local carriers and replay configurators mirror the truth harness seams.
// Dart has no top-level statements, so the module-level decorator/singleton
// side effects are exposed through the idempotent `ensureRegistered()` gate.

import 'dart:convert' show jsonEncode;

import '../../../../base/common/event.dart' show Event;
import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../platform/instantiation/common/extensions.dart'
    show InstantiationType, registerSingleton;
import '../../../../platform/instantiation/common/instantiation.dart'
    show ServiceIdentifier, createDecorator;

/// 1:1: `export const IDiffProviderFactoryService = createDecorator<IDiffProviderFactoryService>('diffProviderFactoryService')`
final ServiceIdentifier<IDiffProviderFactoryServiceType>
    IDiffProviderFactoryService =
    createDecorator<IDiffProviderFactoryServiceType>('diffProviderFactoryService');

/// 1:1: `export interface IDiffProviderFactoryService`
abstract class IDiffProviderFactoryServiceType {
  Object createDiffProvider(IDocumentDiffFactoryOptions options);
}

/// 1:1: `export interface IDocumentDiffFactoryOptions`
class IDocumentDiffFactoryOptions {
  IDocumentDiffFactoryOptions({this.diffAlgorithm});

  /// 'legacy' | 'advanced' | 'advanced-external' | 'advanced-wasm'
  Object? diffAlgorithm;
}

/// 1:1: `interface IWorkerBasedDocumentDiffProviderOptions`
class IWorkerBasedDocumentDiffProviderOptions {
  IWorkerBasedDocumentDiffProviderOptions({this.diffAlgorithm});

  Object? diffAlgorithm;
}

void Function(ServiceIdentifier, String, int)? _registerSingletonForReplay;

void configureRegisterSingletonForReplay(
        void Function(ServiceIdentifier, String, int)? recorder) =>
    _registerSingletonForReplay = recorder;

void _registerService(
  ServiceIdentifier id,
  String className,
  Object ctor,
  int type,
) {
  final void Function(ServiceIdentifier, String, int)? recorder =
      _registerSingletonForReplay;
  if (recorder != null) {
    recorder(id, className, type);
    return;
  }
  registerSingleton(id, ctor, type);
}

bool _registered = false;

void ensureRegistered() {
  if (_registered) return;
  _registered = true;
  _registerService(
    IDiffProviderFactoryService,
    'WorkerBasedDiffProviderFactoryService',
    WorkerBasedDiffProviderFactoryService.new,
    InstantiationType.Delayed,
  );
}

// --- replay carriers --------------------------------------------------------

final List<Map<String, Object?>> _events = <Map<String, Object?>>[];

void _record(String kind, [Map<String, Object?> data = const <String, Object?>{}]) {
  _events.add(<String, Object?>{'kind': kind, ...data});
}

Object? _stable(Object? value) {
  if (value == null || value is String || value is num || value is bool) {
    return value;
  }
  if (value is _DocumentDiff) return value.toJson();
  if (value is _DetailedLineRangeMapping) return value.toJson();
  if (value is _RangeMapping) return value.toJson();
  if (value is _LineRange) return value.toJson();
  if (value is _Range) return value.toJson();
  if (value is _Uri) return value.toString();
  if (value is _TextModel) return value.label;
  if (value is Map) {
    final Map<String, Object?> out = <String, Object?>{};
    final List<String> keys = value.keys.map((Object? k) => '$k').toList()
      ..sort();
    for (final String key in keys) {
      if (key.startsWith('_')) continue;
      out[key] = _stable(value[key]);
    }
    return out;
  }
  if (value is Iterable) return value.map(_stable).toList();
  return value.toString();
}

Map<String, Object?> _map(Object? value) =>
    value == null ? <String, Object?>{} : (value as Map).cast<String, Object?>();

List<Object?> _list(Object? value) =>
    value == null ? <Object?>[] : (value as List).cast<Object?>();

class _Disposable implements IDisposable {
  _Disposable([void Function()? action]) : _action = action;

  final void Function()? _action;
  bool disposed = false;

  @override
  void dispose() {
    if (disposed) return;
    disposed = true;
    _action?.call();
  }
}

int _emitterCounter = 0;

class _Emitter {
  _Emitter() : id = ++_emitterCounter {
    _record('emitter.create', <String, Object?>{'id': id});
  }

  final int id;
  final List<dynamic> _listeners = <dynamic>[];
  bool disposed = false;

  Event<void> get event => (dynamic listener,
      [dynamic thisArgs, dynamic disposables]) {
        if (disposed) return _Disposable();
        _listeners.add(listener);
        _record('emitter.listen', <String, Object?>{'id': id});
        return _Disposable(() {
          _listeners.removeWhere((Object? l) => identical(l, listener));
          _record('emitter.disposeListener', <String, Object?>{'id': id});
        });
      };

  void fire([Object? value]) {
    _record('emitter.fire', <String, Object?>{'id': id});
    if (disposed) return;
    for (final dynamic listener in List<dynamic>.from(_listeners)) {
      listener(value);
    }
  }

  void dispose() {
    if (disposed) return;
    disposed = true;
    _listeners.clear();
    _record('emitter.dispose', <String, Object?>{'id': id});
  }
}

class _Uri {
  _Uri(this.value);

  final String value;

  @override
  String toString() => value;
}

class _Range {
  _Range(this.startLineNumber, this.startColumn, this.endLineNumber,
      this.endColumn);

  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;

  List<Object?> toJson() =>
      <Object?>[startLineNumber, startColumn, endLineNumber, endColumn];
}

class _LineRange {
  _LineRange(this.startLineNumber, this.endLineNumberExclusive);

  final int startLineNumber;
  final int endLineNumberExclusive;

  List<Object?> toJson() => <Object?>[startLineNumber, endLineNumberExclusive];
}

class _RangeMapping {
  _RangeMapping(this.originalRange, this.modifiedRange);

  final _Range originalRange;
  final _Range modifiedRange;

  Map<String, Object?> toJson() => <String, Object?>{
        'originalRange': originalRange.toJson(),
        'modifiedRange': modifiedRange.toJson(),
      };
}

class _DetailedLineRangeMapping {
  _DetailedLineRangeMapping(this.original, this.modified, this.innerChanges);

  final _LineRange original;
  final _LineRange modified;
  final List<_RangeMapping> innerChanges;

  Map<String, Object?> toJson() => <String, Object?>{
        'original': original.toJson(),
        'modified': modified.toJson(),
        'innerChanges': innerChanges.map((_RangeMapping c) => c.toJson()).toList(),
      };
}

class _DocumentDiff {
  _DocumentDiff({
    required this.changes,
    required this.identical,
    required this.quitEarly,
    required this.moves,
    this.validity,
    this.fallback,
  });

  final List<_DetailedLineRangeMapping> changes;
  final bool identical;
  final bool quitEarly;
  final List<Object?> moves;
  final Object? validity;
  final Object? fallback;

  Map<String, Object?> toJson() => <String, Object?>{
        'changes': changes.map((_DetailedLineRangeMapping c) => c.toJson()).toList(),
        'identical': identical,
        'quitEarly': quitEarly,
        'moves': moves,
        if (validity != null) 'validity': validity,
        if (fallback != null) 'fallback': fallback,
      };
}

_DocumentDiff _mkDiff(Object? raw) {
  if (raw == null) return _emptyDiff();
  final Map<String, Object?> spec = _map(raw);
  final List<_DetailedLineRangeMapping> changes = <_DetailedLineRangeMapping>[];
  for (final Object? rawChange in _list(spec['changes'])) {
    final Map<String, Object?> change = _map(rawChange);
    final List<Object?> original = _list(change['original']);
    final List<Object?> modified = _list(change['modified']);
    final List<_RangeMapping> inner = <_RangeMapping>[];
    for (final Object? rawInner in _list(change['inner'])) {
      final List<Object?> r = _list(rawInner);
      inner.add(_RangeMapping(
        _Range(r[0] as int, r[1] as int, r[2] as int, r[3] as int),
        _Range(r[4] as int, r[5] as int, r[6] as int, r[7] as int),
      ));
    }
    changes.add(_DetailedLineRangeMapping(
      _LineRange(original[0] as int, original[1] as int),
      _LineRange(modified[0] as int, modified[1] as int),
      inner,
    ));
  }
  return _DocumentDiff(
    changes: changes,
    identical: spec['identical'] == true,
    quitEarly: spec['quitEarly'] == true,
    moves: _list(spec['moves']),
    validity: spec['validity'],
    fallback: spec['fallback'],
  );
}

_DocumentDiff _emptyDiff() => _DocumentDiff(
      changes: <_DetailedLineRangeMapping>[],
      identical: true,
      quitEarly: false,
      moves: <Object?>[],
    );

class _TextModel {
  _TextModel(this.label, Map<String, Object?> spec)
      : id = (spec['id'] as String?) ?? label,
        uri = _Uri((spec['uri'] as String?) ?? 'file:///unknown'),
        _alternativeVersionId =
            spec['alternativeVersionId'] as int? ?? 0,
        _lineCount = spec['lineCount'] as int? ?? 1,
        _maxColumn = spec['maxColumn'] as int? ?? 1,
        _disposed = spec['disposed'] == true;

  final String label;
  final String id;
  final _Uri uri;
  final int _alternativeVersionId;
  final int _lineCount;
  final int _maxColumn;
  final bool _disposed;

  bool isDisposed() => _disposed;
  int getLineCount() => _lineCount;
  int getLineMaxColumn(int lineNumber) => _maxColumn;
  int getAlternativeVersionId() => _alternativeVersionId;
  _Range getFullModelRange() => _Range(1, 1, _lineCount, _maxColumn);
}

class _CancellationToken {
  _CancellationToken(this._isCancellationRequested);

  final bool Function() _isCancellationRequested;

  bool get isCancellationRequested => _isCancellationRequested();
}

class _AlgorithmProvider {
  _AlgorithmProvider(this.label, this.onDidChange, this._results);

  final String label;
  final Event<void> onDidChange;
  final List<Object?> _results;
  int _index = 0;

  Future<_DocumentDiff> computeDiff(
    _TextModel original,
    _TextModel modified,
    Map<String, Object?> options,
    _CancellationToken token,
  ) async {
    final int index = _index++;
    _record('delegate.computeDiff', <String, Object?>{
      'label': label,
      'original': original.label,
      'modified': modified.label,
      'options': _stable(options),
      'canceled': token.isCancellationRequested,
      'index': index,
    });
    final Object? spec = _results.isEmpty
        ? null
        : _results[index < _results.length - 1 ? index : _results.length - 1];
    return _mkDiff(spec);
  }

  void fireChange() => _emitter.fire();

  late final _Emitter _emitter;
}

class _InstantiationService implements _InstantiationServiceType {
  @override
  Object createInstance(Object ctor, Object options) {
    _record('createInstance', <String, Object?>{'class': _ctorName(ctor)});
    final WorkerBasedDocumentDiffProvider provider =
        WorkerBasedDocumentDiffProvider(
      options as IWorkerBasedDocumentDiffProviderOptions,
      _workerService!,
      _telemetryService!,
      _configurationService!,
    );
    _provider = provider;
    return provider;
  }

  String _ctorName(Object ctor) =>
      ctor is String ? ctor : 'WorkerBasedDocumentDiffProvider';
}

class _EditorWorkerService {
  Future<_DocumentDiff?> computeDiff(
    _Uri originalUri,
    _Uri modifiedUri,
    Map<String, Object?> options,
    Object? algorithm,
    bool verify,
  ) async {
    final List<Object?> results = _workerResults;
    final int index = _workerIndex++;
    _record('worker.computeDiff', <String, Object?>{
      'original': originalUri.toString(),
      'modified': modifiedUri.toString(),
      'options': _stable(options),
      'algorithm': _stable(algorithm),
      'verify': verify,
      'index': index,
    });
    final Object? spec = results.isEmpty
        ? null
        : results[index < results.length - 1 ? index : results.length - 1];
    return spec == null ? null : _mkDiff(spec);
  }
}

class _TelemetryService {
  void publicLog2(String name, Map<String, Object?> data) {
    _record('telemetry.publicLog2', <String, Object?>{
      'name': name,
      'data': _stable(data),
    });
  }
}

class _ConfigurationService {
  Object? getValue(String key) {
    final Object? value = _configuration[key];
    _record('config.getValue', <String, Object?>{
      'key': key,
      'value': _stable(value),
    });
    return value;
  }
}

class _StopWatch {
  static _StopWatch create() {
    _record('stopwatch.create');
    return _StopWatch();
  }

  num elapsed() {
    final List<Object?> values =
        _elapsedValues.isEmpty ? <Object?>[7] : _elapsedValues;
    final int index = _workerIndex - 1 < 0 ? 0 : _workerIndex - 1;
    final num value = (values[index < values.length - 1 ? index : values.length - 1]
        as num);
    _record('stopwatch.elapsed', <String, Object?>{'value': value});
    return value;
  }
}

class _CacheEntry {
  _CacheEntry(this.result, this.context);

  final _DocumentDiff result;
  final String context;
}

abstract class _InstantiationServiceType {
  Object createInstance(Object ctor, Object options);
}

/// 1:1: `export class WorkerBasedDiffProviderFactoryService implements IDiffProviderFactoryService`
class WorkerBasedDiffProviderFactoryService
    implements IDiffProviderFactoryServiceType {
  WorkerBasedDiffProviderFactoryService(this.instantiationService);

  final _InstantiationServiceType instantiationService;

  @override
  Object createDiffProvider(IDocumentDiffFactoryOptions options) =>
      instantiationService.createInstance(
        WorkerBasedDocumentDiffProvider,
        IWorkerBasedDocumentDiffProviderOptions(diffAlgorithm: options.diffAlgorithm),
      );
}

/// 1:1: `export class WorkerBasedDocumentDiffProvider implements IDocumentDiffProvider, IDisposable`
class WorkerBasedDocumentDiffProvider implements IDisposable {
  WorkerBasedDocumentDiffProvider(
    IWorkerBasedDocumentDiffProviderOptions options,
    this.editorWorkerService,
    this.telemetryService,
    this.configurationService,
  ) {
    setOptions(options);
  }

  final _Emitter onDidChangeEventEmitter = _Emitter();

  Event<void> get onDidChange => onDidChangeEventEmitter.event;

  Object diffAlgorithm = 'advanced';
  IDisposable? diffAlgorithmOnDidChangeSubscription;

  static final Map<String, _CacheEntry> diffCache = <String, _CacheEntry>{};
  static const int maxVerifiedLineCount = 50000;

  final _EditorWorkerService editorWorkerService;
  final _TelemetryService telemetryService;
  final _ConfigurationService configurationService;

  @override
  void dispose() {
    diffAlgorithmOnDidChangeSubscription?.dispose();
    onDidChangeEventEmitter.dispose();
  }

  Future<_DocumentDiff> computeDiff(
    _TextModel original,
    _TextModel modified,
    Map<String, Object?> options,
    _CancellationToken cancellationToken,
  ) async {
    if (diffAlgorithm is! String) {
      return (diffAlgorithm as _AlgorithmProvider)
          .computeDiff(original, modified, options, cancellationToken);
    }

    if (original.isDisposed() || modified.isDisposed()) {
      return _DocumentDiff(
        changes: <_DetailedLineRangeMapping>[],
        identical: true,
        quitEarly: false,
        moves: <Object?>[],
      );
    }

    if (original.getLineCount() == 1 && original.getLineMaxColumn(1) == 1) {
      if (modified.getLineCount() == 1 && modified.getLineMaxColumn(1) == 1) {
        return _DocumentDiff(
          changes: <_DetailedLineRangeMapping>[],
          identical: true,
          quitEarly: false,
          moves: <Object?>[],
        );
      }
      return _DocumentDiff(
        changes: <_DetailedLineRangeMapping>[
          _DetailedLineRangeMapping(
            _LineRange(1, 2),
            _LineRange(1, modified.getLineCount() + 1),
            <_RangeMapping>[
              _RangeMapping(
                original.getFullModelRange(),
                modified.getFullModelRange(),
              ),
            ],
          ),
        ],
        identical: false,
        quitEarly: false,
        moves: <Object?>[],
      );
    }

    final String uriKey = jsonEncode(<Object?>[
      original.uri.toString(),
      modified.uri.toString(),
    ]);
    final String context = jsonEncode(<Object?>[
      original.id,
      modified.id,
      original.getAlternativeVersionId(),
      modified.getAlternativeVersionId(),
      jsonEncode(options),
    ]);
    final _CacheEntry? c = diffCache[uriKey];
    if (c != null && c.context == context) {
      return c.result;
    }

    final _StopWatch sw = _StopWatch.create();
    final bool verify = _shouldVerify(original, modified);
    final _DocumentDiff? result = await editorWorkerService.computeDiff(
      original.uri,
      modified.uri,
      options,
      diffAlgorithm,
      verify,
    );
    final num timeMs = sw.elapsed();

    telemetryService.publicLog2('diffEditor.computeDiff', <String, Object?>{
      'timeMs': timeMs,
      'timedOut': result == null ? true : result.quitEarly,
      'detectedMoves': options['computeMoves'] == true
          ? (result == null ? 0 : result.moves.length)
          : -1,
      'diffAlgorithm': diffAlgorithm,
      'ignoreTrimWhitespace': options['ignoreTrimWhitespace'],
      'validity': result?.validity ?? 'notChecked',
      'fallback': result?.fallback ?? 'none',
    });

    if (cancellationToken.isCancellationRequested) {
      return _DocumentDiff(
        changes: <_DetailedLineRangeMapping>[],
        identical: false,
        quitEarly: true,
        moves: <Object?>[],
      );
    }

    if (result == null) {
      throw StateError('no diff result available');
    }

    if (diffCache.length > 10) {
      diffCache.remove(diffCache.keys.first);
    }
    diffCache[uriKey] = _CacheEntry(result, context);
    return result;
  }

  bool _shouldVerify(_TextModel original, _TextModel modified) {
    final Object? rawSampleRate =
        configurationService.getValue('diffEditor.experimental.verifyDiffSampleRate');
    final num sampleRate = rawSampleRate is num ? rawSampleRate : 0;
    final List<Object?> randomValues =
        _randomValues.isEmpty ? <Object?>[0.5] : _randomValues;
    final int randomIndex =
        _workerIndex < randomValues.length ? _workerIndex : randomValues.length - 1;
    final num randomValue = randomValues[randomIndex] as num;
    _record('math.random', <String, Object?>{'value': randomValue});
    return randomValue < sampleRate &&
        original.getLineCount() <= maxVerifiedLineCount &&
        modified.getLineCount() <= maxVerifiedLineCount;
  }

  void setOptions(IWorkerBasedDocumentDiffProviderOptions newOptions) {
    bool didChange = false;
    if (newOptions.diffAlgorithm != null) {
      if (!_sameAlgorithm(diffAlgorithm, newOptions.diffAlgorithm!)) {
        diffAlgorithmOnDidChangeSubscription?.dispose();
        diffAlgorithmOnDidChangeSubscription = null;

        diffAlgorithm = newOptions.diffAlgorithm!;
        if (diffAlgorithm is! String) {
          final _AlgorithmProvider provider = diffAlgorithm as _AlgorithmProvider;
          diffAlgorithmOnDidChangeSubscription =
              provider.onDidChange((_) => onDidChangeEventEmitter.fire());
        }
        didChange = true;
      }
    }
    if (didChange) {
      onDidChangeEventEmitter.fire();
    }
  }

  bool _sameAlgorithm(Object? a, Object? b) =>
      identical(a, b) || (a is String && a == b);
}

// --- replay configurators ---------------------------------------------------

Map<String, Object?> _configuration = <String, Object?>{};
List<Object?> _workerResults = <Object?>[];
List<Object?> _elapsedValues = <Object?>[];
List<Object?> _randomValues = <Object?>[];
int _workerIndex = 0;
bool _canceled = false;
WorkerBasedDocumentDiffProvider? _provider;
_InstantiationService? _instantiationService;
_EditorWorkerService? _workerService;
_TelemetryService? _telemetryService;
_ConfigurationService? _configurationService;
final Map<String, _AlgorithmProvider> _algorithmProviders =
    <String, _AlgorithmProvider>{};

void _resetReplayState() {
  _events.clear();
  _emitterCounter = 0;
  _workerIndex = 0;
  _canceled = false;
  _configuration = <String, Object?>{};
  _workerResults = <Object?>[];
  _elapsedValues = <Object?>[];
  _randomValues = <Object?>[];
  _provider = null;
  _algorithmProviders.clear();
  WorkerBasedDocumentDiffProvider.diffCache.clear();
  _workerService = _EditorWorkerService();
  _telemetryService = _TelemetryService();
  _configurationService = _ConfigurationService();
  _instantiationService = _InstantiationService();
}

_AlgorithmProvider _makeProvider(Map<String, Object?> spec) {
  final String label = (spec['provider'] as String?) ?? 'provider';
  final _AlgorithmProvider? existing = _algorithmProviders[label];
  if (existing != null) return existing;
  final _Emitter emitter = _Emitter();
  final _AlgorithmProvider provider = _AlgorithmProvider(
    label,
    emitter.event,
    _list(spec['results']),
  );
  provider._emitter = emitter;
  _algorithmProviders[label] = provider;
  return provider;
}

Map<String, Object?> _workerOptions(Object? raw) {
  final Map<String, Object?> spec = _map(raw);
  final Map<String, Object?> result = <String, Object?>{};
  if (spec.containsKey('diffAlgorithm')) {
    final Object? algorithm = spec['diffAlgorithm'];
    result['diffAlgorithm'] = algorithm is String
        ? algorithm
        : _makeProvider(_map(algorithm));
  }
  return result;
}

IWorkerBasedDocumentDiffProviderOptions _optionsFromMap(Map<String, Object?> spec) =>
    IWorkerBasedDocumentDiffProviderOptions(diffAlgorithm: spec['diffAlgorithm']);

Map<String, Object?> _snapshot(String label) {
  final WorkerBasedDocumentDiffProvider? provider = _provider;
  final Map<String, Object?> state = <String, Object?>{
    'cacheCount': WorkerBasedDocumentDiffProvider.diffCache.length,
    'cacheKeys': WorkerBasedDocumentDiffProvider.diffCache.keys.toList()..sort(),
    'diffAlgorithm': provider == null
        ? null
        : (provider.diffAlgorithm is String
            ? provider.diffAlgorithm
            : (provider.diffAlgorithm as _AlgorithmProvider).label),
    'subscription': provider == null
        ? null
        : (provider.diffAlgorithmOnDidChangeSubscription == null
            ? 'none'
            : 'active'),
    'emitterDisposed': provider?.onDidChangeEventEmitter.disposed,
    'canceled': _canceled,
  };
  final Map<String, Object?> snapshot = <String, Object?>{
    'label': label,
    'trace': _events.map((Map<String, Object?> e) => _stable(e)).toList(),
    'state': state,
  };
  _events.clear();
  return snapshot;
}

Future<Map<String, Object?>> _runScenario(Map<String, dynamic> config) async {
  _resetReplayState();
  _configuration = _map(config['configuration']);
  _workerResults = _list(_map(config['worker'])['results']);
  _elapsedValues = _list(config['elapsedValues']);
  _randomValues = _list(config['randomValues']);

  // Module load side effects (the harness loads a fresh module per scenario).
  _record('createDecorator', <String, Object?>{
    'id': IDiffProviderFactoryService.serviceId,
  });
  final void Function(ServiceIdentifier, String, int)? previous =
      _registerSingletonForReplay;
  _registerSingletonForReplay =
      (ServiceIdentifier id, String className, int type) {
    _record('registerSingleton', <String, Object?>{
      'serviceId': id.serviceId,
      'class': className,
      'type': type,
    });
  };
  _registerService(
    IDiffProviderFactoryService,
    'WorkerBasedDiffProviderFactoryService',
    WorkerBasedDiffProviderFactoryService.new,
    InstantiationType.Delayed,
  );
  _registerSingletonForReplay = previous;

  final List<Object?> snapshots = <Object?>[];
  final _CancellationToken token =
      _CancellationToken(() => _canceled);

  for (final Object? rawStep in _list(config['steps'])) {
    final Map<String, Object?> step = _map(rawStep);
    final String label = (step['label'] as String?) ?? 'step';

    if (step.containsKey('createProvider')) {
      final WorkerBasedDiffProviderFactoryService factory =
          WorkerBasedDiffProviderFactoryService(_instantiationService!);
      final WorkerBasedDocumentDiffProvider provider =
          factory.createDiffProvider(IDocumentDiffFactoryOptions(
              diffAlgorithm: _map(step['createProvider'])['diffAlgorithm']))
              as WorkerBasedDocumentDiffProvider;
      _record('provider.create', <String, Object?>{
        'algorithm': provider.diffAlgorithm is String
            ? provider.diffAlgorithm
            : (provider.diffAlgorithm as _AlgorithmProvider).label,
      });
    }
    if (step.containsKey('construct')) {
      final Map<String, Object?> options = _workerOptions(step['construct']);
      _provider = WorkerBasedDocumentDiffProvider(
        _optionsFromMap(options),
        _workerService!,
        _telemetryService!,
        _configurationService!,
      );
      _record('provider.construct', <String, Object?>{
        'algorithm': _provider!.diffAlgorithm is String
            ? _provider!.diffAlgorithm
            : (_provider!.diffAlgorithm as _AlgorithmProvider).label,
      });
    }
    if (step.containsKey('cancel')) _canceled = step['cancel'] == true;
    if (step.containsKey('compute')) {
      final Map<String, Object?> spec = _map(step['compute']);
      final _TextModel original =
          _TextModel('original', _map(spec['original']));
      final _TextModel modified =
          _TextModel('modified', _map(spec['modified']));
      final Map<String, Object?> options = _map(spec['options']);
      try {
        final _DocumentDiff result = await _provider!.computeDiff(
          original,
          modified,
          options,
          token,
        );
        _record('result', <String, Object?>{'value': _stable(result)});
      } catch (error) {
        _record('throw', <String, Object?>{
          'message': error is StateError ? error.message : error.toString(),
        });
      }
    }
    if (step.containsKey('setOptions')) {
      _provider!.setOptions(
        _optionsFromMap(_workerOptions(step['setOptions'])),
      );
    }
    if (step['fireAlgorithmChange'] == true) {
      final Object? algorithm = _provider?.diffAlgorithm;
      if (algorithm is _AlgorithmProvider) algorithm.fireChange();
    }
    if (step['dispose'] == true) _provider?.dispose();

    snapshots.add(_snapshot(label));
  }
  return <String, Object?>{'snapshots': snapshots};
}

Map<String, Object?> replayScenario(
  String category,
  Map<String, dynamic> config,
) {
  switch (category) {
    case 'meta':
      return <String, Object?>{
        'exports': <Object?>[
          'IDiffProviderFactoryService',
          'WorkerBasedDiffProviderFactoryService',
          'WorkerBasedDocumentDiffProvider',
        ],
      };
    default:
      throw StateError('unknown category $category');
  }
}

Future<Map<String, Object?>> replayScenarioAsync(
  String category,
  Map<String, dynamic> config,
) async {
  switch (category) {
    case 'scenario':
      return _runScenario(config);
    default:
      return replayScenario(category, config);
  }
}
