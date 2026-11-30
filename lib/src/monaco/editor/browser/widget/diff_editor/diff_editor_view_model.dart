// 1:1 port of
// vscode/src/vs/editor/browser/widget/diff_editor/diffEditorViewModel.ts
//
// File-local carriers reproduce the observable, async/scheduler/cancellation,
// diff-provider, hot-reload, line-range/range-mapping and text-edit boundaries;
// replay configurators let the harness drive those boundaries and read every
// observable write, transaction, diff computation and region transition.

// ---------------------------------------------------------------------------
// reactive carrier
// ---------------------------------------------------------------------------

class _Store {
  void add(Object? disposable) {}
}

class _Reader {
  _Reader(this.store);

  final _Store store;
  final Set<Object> deps = <Object>{};

  T read<T>(IObservable<T> observable) => observable.read(this);
}

abstract class IObservable<T> {
  T get();
  T read(_Reader? reader);
}

typedef IObservableWithChange<T> = IObservable<T>;

abstract class ISettableObservable<T> implements IObservable<T> {
  void set(T value, [Object? tx]);
}

final List<Map<String, Object?>> _events = <Map<String, Object?>>[];
final Map<Object, String> _obsLabels = <Object, String>{};
final Map<Object, int> _ownerCounts = <Object, int>{};
final Map<Object, String> _regionIds = <Object, String>{};
final List<void Function()> _autorunBodies = <void Function()>[];
final List<_Scheduler> _schedulers = <_Scheduler>[];
int _txCounter = 0;
int _regionCounter = 0;

void _resetReactivity() {
  _events.clear();
  _schedulers.clear();
  _autorunBodies.clear();
  _txCounter = 0;
}

bool _sameValue(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is num && b is num) return a == b;
  if (a is String && b is String) return a == b;
  if (a is bool && b is bool) return a == b;
  return false;
}

void _labelObservable(Object observable, Object? owner) {
  if (owner == null) return;
  final int idx = _ownerCounts[owner] ?? 0;
  _ownerCounts[owner] = idx + 1;
  if (owner is DiffEditorViewModel) {
    _obsLabels[observable] = <String>[
      'isDiffUpToDate',
      'diff',
      'unchangedRegions',
      'movedTextToCompare',
      '_activeMovedText',
      '_hoveredMovedText',
    ][idx];
  } else if (owner is UnchangedRegion) {
    final String id = _regionIds.putIfAbsent(owner, () => 'r${++_regionCounter}');
    _obsLabels[observable] = <String>[
      '$id.top',
      '$id.bottom',
      '$id.isDragged',
    ][idx];
  }
}

void _record(String kind, [Map<String, Object?> data = const <String, Object?>{}]) {
  _events.add(<String, Object?>{'kind': kind, ...data});
}

void _resultEvent(Object? value) =>
    _record('result', <String, Object?>{'value': _stable(value)});

class _Obs<T> implements ISettableObservable<T> {
  _Obs(this._value);

  T _value;

  @override
  T get() => _value;

  @override
  T read(_Reader? reader) {
    if (reader != null) reader.deps.add(this);
    return _value;
  }

  @override
  void set(T value, [Object? tx]) {
    if (_sameValue(value, _value)) return;
    _value = value;
    _record('set', <String, Object?>{
      'target': _obsLabels[this] ?? 'unknown',
      'value': _stable(value),
      'inTransaction': tx != null,
    });
  }
}

class _Derived<T> implements IObservable<T> {
  _Derived(this._compute);

  final T Function(_Reader reader) _compute;

  @override
  T get() => _compute(_Reader(_Store()));

  @override
  T read(_Reader? reader) {
    if (reader != null) reader.deps.add(this);
    return get();
  }
}

class _Signal {
  _Signal(this.name);

  final String name;

  void read(_Reader? reader) {
    if (reader != null) reader.deps.add(this);
  }

  void trigger(Object? value) =>
      _record('signal.trigger', <String, Object?>{'name': name, 'value': _stable(value)});
}

ISettableObservable<T> observableValue<T>(Object? owner, T value) {
  final _Obs<T> obs = _Obs<T>(value);
  _labelObservable(obs, owner);
  return obs;
}

IObservable<T> derived<T>(Object? owner, T Function(_Reader reader) compute) =>
    _Derived<T>(compute);

_Signal observableSignal(String name) => _Signal(name);

_Signal observableSignalFromEvent(String name, Object? event) => _Signal(name);

void transaction(void Function(Object? tx) fn) {
  final int id = ++_txCounter;
  _record('transactionStart', <String, Object?>{'id': id});
  fn(<String, Object?>{'id': id});
  _record('transactionEnd', <String, Object?>{'id': id});
}

void autorun(void Function(_Reader reader) fn) {
  final _Reader reader = _Reader(_Store());
  _autorunBodies.add(() => fn(reader));
  fn(reader);
}

void waitForState(
  IObservable<Object?> observable,
  Object? Function(Object? state) fn,
  Object? token,
) {
  _record('waitForState', <String, Object?>{
    'value': _stable(observable.get()),
    'canceled': _isCanceled(token),
  });
}

bool _isCanceled(Object? token) => token is _CancellationToken && token.isCancellationRequested;

// ---------------------------------------------------------------------------
// async / scheduler / cancellation / lifecycle carriers
// ---------------------------------------------------------------------------

const int _maxSafeInteger = 9007199254740991;

class _Scheduler {
  _Scheduler(this.callback, this.delay) {
    _schedulers.add(this);
  }

  final void Function() callback;
  final num delay;
  bool scheduled = false;

  void schedule() {
    _record('debouncer.schedule');
    scheduled = true;
  }

  void cancel() {
    _record('debouncer.cancel');
    scheduled = false;
  }

  void trigger() {
    if (!scheduled) return;
    scheduled = false;
    callback();
  }
}

class RunOnceScheduler extends _Scheduler {
  RunOnceScheduler(void Function() callback, num delay) : super(callback, delay);
}

Object? rejectIfNotCanceled(Object? error) => error;

class _CancellationToken {
  bool isCancellationRequested = false;
}

class CancellationTokenSource {
  CancellationTokenSource() : token = _CancellationToken();

  final _CancellationToken token;

  void cancel() {
    token.isCancellationRequested = true;
    _record('cancel');
  }
}

class Disposable {
  final List<Object?> _disposables = <Object?>[];

  Object? _register(Object? disposable) {
    _disposables.add(disposable);
    return disposable;
  }

  void dispose() {
    for (final Object? item in _disposables) {
      if (item is _DisposableAction) item.dispose();
    }
  }
}

class _DisposableAction {
  _DisposableAction(this._action);

  final void Function() _action;

  void dispose() => _action();
}

_DisposableAction toDisposable(void Function() action) => _DisposableAction(action);

// ---------------------------------------------------------------------------
// line range / range mapping carriers
// ---------------------------------------------------------------------------

class LineRange {
  const LineRange(this.startLineNumber, this.endLineNumberExclusive);

  final num startLineNumber;
  final num endLineNumberExclusive;

  static LineRange ofLength(num startLineNumber, num length) =>
      LineRange(startLineNumber, startLineNumber + length);

  static LineRange fromRangeInclusive(_RangeCarrier range) =>
      LineRange(range.startLineNumber, range.endLineNumber + 1);

  static LineRange deserialize(List<Object?> spec) =>
      LineRange(spec[0] as num, spec[1] as num);

  num get length => endLineNumberExclusive - startLineNumber;
  bool get isEmpty => startLineNumber == endLineNumberExclusive;
  num get endLineNumber => endLineNumberExclusive - 1;

  bool contains(num line) => startLineNumber <= line && line < endLineNumberExclusive;

  LineRange? intersect(LineRange other) {
    final num start = startLineNumber > other.startLineNumber ? startLineNumber : other.startLineNumber;
    final num end = endLineNumberExclusive < other.endLineNumberExclusive
        ? endLineNumberExclusive
        : other.endLineNumberExclusive;
    return start <= end ? LineRange(start, end) : null;
  }

  bool intersectsStrict(LineRange other) =>
      startLineNumber < other.endLineNumberExclusive &&
      other.startLineNumber < endLineNumberExclusive;

  _RangeCarrier? toInclusiveRange() {
    if (isEmpty) return null;
    return _RangeCarrier(<num>[startLineNumber, 1, endLineNumberExclusive - 1, _maxSafeInteger]);
  }

  List<Object?> serialize() => <Object?>[startLineNumber, endLineNumberExclusive];
}

class LineRangeSet {
  LineRangeSet([List<LineRange>? ranges]) : _normalizedRanges = ranges ?? <LineRange>[];

  final List<LineRange> _normalizedRanges;

  List<LineRange> get ranges => _normalizedRanges;

  LineRangeSet subtractFrom(LineRange range) {
    final List<LineRange> joined = _normalizedRanges
        .where((LineRange r) =>
            r.endLineNumberExclusive >= range.startLineNumber &&
            r.startLineNumber <= range.endLineNumberExclusive)
        .toList();
    if (joined.isEmpty) return LineRangeSet(<LineRange>[range]);
    final List<LineRange> result = <LineRange>[];
    num start = range.startLineNumber;
    for (final LineRange r in joined) {
      if (r.startLineNumber > start) result.add(LineRange(start, r.startLineNumber));
      start = r.endLineNumberExclusive;
    }
    if (start < range.endLineNumberExclusive) {
      result.add(LineRange(start, range.endLineNumberExclusive));
    }
    return LineRangeSet(result);
  }
}

class _RangeCarrier {
  _RangeCarrier(List<num> spec)
      : startLineNumber = spec[0],
        startColumn = spec[1],
        endLineNumber = spec[2],
        endColumn = spec[3];

  final num startLineNumber;
  final num startColumn;
  final num endLineNumber;
  final num endColumn;

  _RangeCarrier setEndPosition(num line, num column) => _RangeCarrier(<num>[
        startLineNumber,
        startColumn,
        line,
        column,
      ]);

  bool equalsRange(_RangeCarrier? other) =>
      other != null &&
      startLineNumber == other.startLineNumber &&
      startColumn == other.startColumn &&
      endLineNumber == other.endLineNumber &&
      endColumn == other.endColumn;
}

class LineRangeMapping {
  LineRangeMapping(this.original, this.modified);

  final LineRange original;
  final LineRange modified;

  static List<LineRangeMapping> inverse(
    List<LineRangeMapping> mapping,
    num originalLineCount,
    num modifiedLineCount,
  ) {
    final List<LineRangeMapping> result = <LineRangeMapping>[];
    num lastOriginalEndLineNumber = 1;
    num lastModifiedEndLineNumber = 1;
    for (final LineRangeMapping m in mapping) {
      final LineRangeMapping r = LineRangeMapping(
        LineRange(lastOriginalEndLineNumber, m.original.startLineNumber),
        LineRange(lastModifiedEndLineNumber, m.modified.startLineNumber),
      );
      if (!r.modified.isEmpty) result.add(r);
      lastOriginalEndLineNumber = m.original.endLineNumberExclusive;
      lastModifiedEndLineNumber = m.modified.endLineNumberExclusive;
    }
    final LineRangeMapping last = LineRangeMapping(
      LineRange(lastOriginalEndLineNumber, originalLineCount + 1),
      LineRange(lastModifiedEndLineNumber, modifiedLineCount + 1),
    );
    if (!last.modified.isEmpty) result.add(last);
    return result;
  }

  static List<LineRangeMapping> clip(
    List<LineRangeMapping> mapping,
    LineRange originalRange,
    LineRange modifiedRange,
  ) {
    final List<LineRangeMapping> result = <LineRangeMapping>[];
    for (final LineRangeMapping m in mapping) {
      final LineRange? original = m.original.intersect(originalRange);
      final LineRange? modified = m.modified.intersect(modifiedRange);
      if (original != null &&
          !original.isEmpty &&
          modified != null &&
          !modified.isEmpty) {
        result.add(LineRangeMapping(original, modified));
      }
    }
    return result;
  }
}

class DetailedLineRangeMapping extends LineRangeMapping {
  DetailedLineRangeMapping(
    LineRange original,
    LineRange modified, [
    this.innerChanges,
  ]) : super(original, modified);

  final List<RangeMapping>? innerChanges;
}

class RangeMapping {
  RangeMapping(this.originalRange, this.modifiedRange);

  final _RangeCarrier originalRange;
  final _RangeCarrier modifiedRange;
}

class MovedText {
  MovedText(this.lineRangeMapping, [List<DetailedLineRangeMapping>? changes])
      : changes = changes ?? <DetailedLineRangeMapping>[];

  final LineRangeMapping lineRangeMapping;
  final List<DetailedLineRangeMapping> changes;
}

// ---------------------------------------------------------------------------
// small deterministic helpers / stubs
// ---------------------------------------------------------------------------

List<T> filterWithPrevious<T>(
  List<T> arr,
  bool Function(T cur, T? prev) filter,
) {
  T? prev;
  final List<T> result = <T>[];
  for (final T cur in arr) {
    final bool keep = filter(cur, prev);
    prev = cur;
    if (keep) result.add(cur);
  }
  return result;
}

List<List<T>> groupAdjacentBy<T>(
  Iterable<T> items,
  bool Function(T a, T b) shouldBeGrouped,
) {
  final List<List<T>> result = <List<T>>[];
  List<T>? current;
  T? last;
  bool hasLast = false;
  for (final T item in items) {
    if (hasLast && shouldBeGrouped(last as T, item)) {
      current!.add(item);
    } else {
      if (current != null) result.add(current);
      current = <T>[item];
    }
    last = item;
    hasLast = true;
  }
  if (current != null) result.add(current);
  return result;
}

bool isDefined(Object? value) => value != null;

void softAssert(bool condition) =>
    _record('softAssert', <String, Object?>{'condition': condition});

class IDocumentDiff {
  IDocumentDiff(this.changes, this.moves, this.identical, this.quitEarly);

  final List<DetailedLineRangeMapping> changes;
  final List<MovedText> moves;
  final bool identical;
  final bool quitEarly;
}

class TextEditInfo {
  TextEditInfo(this.startOffset, this.endOffset, this.newLength);

  final num startOffset;
  final num endOffset;
  final num newLength;

  static List<TextEditInfo> fromModelContentChanges(List<Object?> changes) {
    _record('fromModelContentChanges', <String, Object?>{'changes': _stable(changes)});
    return changes
        .map((Object? e) => TextEditInfo(
              (e as List<Object?>)[0] as num,
              e[1] as num,
              e[2] as num,
            ))
        .toList();
  }
}

List<TextEditInfo> combineTextEditInfos(
  List<TextEditInfo> a,
  List<TextEditInfo> b,
) =>
    <TextEditInfo>[...a, ...b];

class DefaultLinesDiffComputer {
  final String name = 'DefaultLinesDiffComputer';
}

class OptimizeSequenceDiffs {
  final String name = 'optimizeSequenceDiffs';
}

final Object optimizeSequenceDiffs = OptimizeSequenceDiffs();
final Object defaultLinesDiffComputer = DefaultLinesDiffComputer();

void readHotReloadableExport(Object value, _Reader? reader) {
  final String name = value is DefaultLinesDiffComputer
      ? 'DefaultLinesDiffComputer'
      : 'optimizeSequenceDiffs';
  _record('hotReload', <String, Object?>{'name': name});
}

// ---------------------------------------------------------------------------
// options / model / provider carriers
// ---------------------------------------------------------------------------

class _DiffEditorOptionsStub {
  late final ISettableObservable<bool> hideUnchangedRegions;
  late final ISettableObservable<num> hideUnchangedRegionsMinimumLineCount;
  late final ISettableObservable<num> hideUnchangedRegionsContextLineCount;
  late final ISettableObservable<Object?> diffAlgorithm;
  late final ISettableObservable<bool> ignoreTrimWhitespace;
  late final ISettableObservable<num> maxComputationTimeMs;
  late final ISettableObservable<bool> showMoves;
}

_DiffEditorOptionsStub _mkOptions(Map<String, Object?> spec) {
  final _DiffEditorOptionsStub options = _DiffEditorOptionsStub()
    ..hideUnchangedRegions = observableValue<bool>(null, spec['hideUnchangedRegions'] == true)
    ..hideUnchangedRegionsMinimumLineCount = observableValue<num>(
        null,
        spec['hideUnchangedRegionsMinimumLineCount'] is num
            ? spec['hideUnchangedRegionsMinimumLineCount'] as num
            : 3)
    ..hideUnchangedRegionsContextLineCount = observableValue<num>(
        null,
        spec['hideUnchangedRegionsContextLineCount'] is num
            ? spec['hideUnchangedRegionsContextLineCount'] as num
            : 3)
    ..diffAlgorithm = observableValue<Object?>(
        null, spec['diffAlgorithm'] ?? 'advanced')
    ..ignoreTrimWhitespace = observableValue<bool>(
        null, spec['ignoreTrimWhitespace'] != false)
    ..maxComputationTimeMs = observableValue<num>(
        null,
        spec['maxComputationTimeMs'] is num
            ? spec['maxComputationTimeMs'] as num
            : 5000)
    ..showMoves = observableValue<bool>(null, spec['showMoves'] == true);
  return options;
}

class _TextModel {
  _TextModel(this.side, Map<String, Object?> spec)
      : _lineCount = (spec['lineCount'] as num?) ?? 1,
        _maxCols = _numList(spec['maxColumns']) ?? <num>[] {
    final Object? decorations = spec['decorations'];
    if (decorations is Map) {
      for (final Object? key in decorations.keys) {
        final Object? value = decorations[key];
        if (value is List) {
          _decorations[key as String] = value.cast<num>();
        }
      }
    }
  }

  final String side;
  late final num _lineCount;
  num get lineCount => _lineCount;
  void setLineCount(num count) => _lineCountValue = count;
  num _lineCountValue = -1;

  final List<num> _maxCols;
  final Map<String, List<num>> _decorations = <String, List<num>>{};
  int _decoCounter = 0;
  bool _disposed = false;

  final List<void Function(List<Object?>)> _listeners =
      <void Function(List<Object?>)>[];

  Object? onDidChangeContent(void Function(List<Object?>) listener) {
    _listeners.add(listener);
    return _DisposableAction(() {
      final int index = _listeners.indexOf(listener);
      if (index >= 0) _listeners.removeAt(index);
    });
  }

  void fire(List<Object?> changes) {
    _record('contentChange', <String, Object?>{
      'side': side,
      'changes': _stable(changes),
    });
    for (final void Function(List<Object?>) listener in _listeners.toList()) {
      listener(changes);
    }
  }

  num getLineCount() => _lineCountValue < 0 ? _lineCount : _lineCountValue;

  num getLineMaxColumn(num line) {
    final int index = line.toInt() - 1;
    if (index < 0 || index >= _maxCols.length) return 1;
    return _maxCols[index];
  }

  _RangeCarrier? getDecorationRange(String id) {
    final List<num>? value = _decorations[id];
    return value == null ? null : _RangeCarrier(value);
  }

  void setDecorationRange(String id, List<num> range) => _decorations[id] = range;

  List<String> deltaDecorations(
    List<String> oldIds,
    List<Map<String, Object?>> specs,
  ) {
    for (final String id in oldIds) {
      _decorations.remove(id);
    }
    final List<String> ids = <String>[];
    final List<Object?> ranges = <Object?>[];
    for (final Map<String, Object?> item in specs) {
      final String id = '${side[0]}d${++_decoCounter}';
      final _RangeCarrier range = item['range'] as _RangeCarrier;
      final List<num> r = <num>[
        range.startLineNumber,
        range.startColumn,
        range.endLineNumber,
        range.endColumn,
      ];
      _decorations[id] = r;
      ranges.add(r);
      ids.add(id);
    }
    _record('deltaDecorations', <String, Object?>{
      'side': side,
      'oldIds': oldIds,
      'ranges': ranges,
    });
    return ids;
  }

  bool isDisposed() => _disposed;

  void dispose() => _disposed = true;
}

List<num>? _numList(Object? value) {
  if (value is List) {
    return value.map((Object? e) => (e as num)).toList();
  }
  return null;
}

class IDiffEditorModel {
  IDiffEditorModel(this.label, this.original, this.modified);

  final String label;
  final _TextModel original;
  final _TextModel modified;
}

class _ProviderRef {
  _Provider? provider;
}

class _Provider {
  _Provider(this._spec) {
    final List<Object?> raw = (_spec['diffs'] as List<Object?>?) ?? <Object?>[];
    for (final Object? item in raw) {
      _diffs.add(_mkDiff(_map(item))!);
    }
    if (_diffs.isEmpty) {
      _diffs.add(IDocumentDiff(<DetailedLineRangeMapping>[], <MovedText>[], false, false));
    }
  }

  final Map<String, Object?> _spec;
  final Object _event = Object();
  final List<IDocumentDiff> _diffs = <IDocumentDiff>[];
  int _index = 0;
  IDocumentDiff? diffsOverride;

  void fireChange() => _record('provider.onDidChange');

  IDocumentDiff? computeDiff(
    _TextModel original,
    _TextModel modified,
    Map<String, Object?> options,
    _CancellationToken token,
  ) {
    _record('computeDiff', <String, Object?>{
      'options': <String, Object?>{
        'ignoreTrimWhitespace': _stable(options['ignoreTrimWhitespace']),
        'maxComputationTimeMs': _stable(options['maxComputationTimeMs']),
        'computeMoves': _stable(options['computeMoves']),
      },
      'originalLineCount': original.getLineCount(),
      'modifiedLineCount': modified.getLineCount(),
      'canceled': token.isCancellationRequested,
    });
    final IDocumentDiff? override = diffsOverride;
    if (override != null) return override;
    final IDocumentDiff result = _diffs[_index < _diffs.length - 1 ? _index++ : _diffs.length - 1];
    return result;
  }
}

class IDiffProviderFactoryService {
  IDiffProviderFactoryService(this._spec, this._ref);

  final Map<String, Object?> _spec;
  final _ProviderRef _ref;

  _Provider createDiffProvider(Map<String, Object?> options) {
    _record('createDiffProvider', <String, Object?>{
      'diffAlgorithm': _stable(options['diffAlgorithm']),
    });
    return _ref.provider ??= _Provider(_spec);
  }
}

// ---------------------------------------------------------------------------
// ported helpers
// ---------------------------------------------------------------------------

IDocumentDiff normalizeDocumentDiff(
  IDocumentDiff diff,
  _TextModel original,
  _TextModel modified,
) {
  return IDocumentDiff(
    diff.changes
        .map((DetailedLineRangeMapping c) => DetailedLineRangeMapping(
              c.original,
              c.modified,
              c.innerChanges == null
                  ? null
                  : c.innerChanges!
                      .map((RangeMapping i) =>
                          normalizeRangeMapping(i, original, modified))
                      .toList(),
            ))
        .toList(),
    diff.moves,
    diff.identical,
    diff.quitEarly,
  );
}

RangeMapping normalizeRangeMapping(
  RangeMapping rangeMapping,
  _TextModel original,
  _TextModel modified,
) {
  _RangeCarrier originalRange = rangeMapping.originalRange;
  _RangeCarrier modifiedRange = rangeMapping.modifiedRange;
  if (originalRange.startColumn == 1 &&
      modifiedRange.startColumn == 1 &&
      (originalRange.endColumn != 1 || modifiedRange.endColumn != 1) &&
      originalRange.endColumn == original.getLineMaxColumn(originalRange.endLineNumber) &&
      modifiedRange.endColumn == modified.getLineMaxColumn(modifiedRange.endLineNumber) &&
      originalRange.endLineNumber < original.getLineCount() &&
      modifiedRange.endLineNumber < modified.getLineCount()) {
    originalRange = originalRange.setEndPosition(originalRange.endLineNumber + 1, 1);
    modifiedRange = modifiedRange.setEndPosition(modifiedRange.endLineNumber + 1, 1);
  }
  return RangeMapping(originalRange, modifiedRange);
}

class SerializedState {
  SerializedState(this.collapsedRegions);

  List<Map<String, Object?>>? collapsedRegions;
}

IDocumentDiff? applyOriginalEdits(
  IDocumentDiff diff,
  List<TextEditInfo> textEdits,
  _TextModel originalTextModel,
  _TextModel modifiedTextModel,
) {
  return null;
}

IDocumentDiff? applyModifiedEdits(
  IDocumentDiff diff,
  List<TextEditInfo> textEdits,
  _TextModel originalTextModel,
  _TextModel modifiedTextModel,
) {
  return null;
}

// ---------------------------------------------------------------------------
// ported classes
// ---------------------------------------------------------------------------

class DiffMapping {
  DiffMapping(this.lineRangeMapping);

  final DetailedLineRangeMapping lineRangeMapping;
}

class DiffState {
  DiffState(this.mappings, this.movedTexts, this.identical, this.quitEarly);

  final List<DiffMapping> mappings;
  final List<MovedText> movedTexts;
  final bool identical;
  final bool quitEarly;

  static DiffState fromDiffResult(IDocumentDiff result) => DiffState(
        result.changes.map((DetailedLineRangeMapping c) => DiffMapping(c)).toList(),
        List<MovedText>.from(result.moves),
        result.identical,
        result.quitEarly,
      );
}

class RevealPreference {
  static const int FromCloserSide = 0;
  static const int FromTop = 1;
  static const int FromBottom = 2;
}

class UnchangedRegion {
  static List<UnchangedRegion> fromDiffs(
    List<DetailedLineRangeMapping> changes,
    num originalLineCount,
    num modifiedLineCount,
    num minHiddenLineCount,
    num minContext,
  ) {
    final List<LineRangeMapping> inversedMappings = LineRangeMapping.inverse(
      changes,
      originalLineCount,
      modifiedLineCount,
    );
    final List<UnchangedRegion> result = <UnchangedRegion>[];
    for (final LineRangeMapping mapping in inversedMappings) {
      num origStart = mapping.original.startLineNumber;
      num modStart = mapping.modified.startLineNumber;
      num length = mapping.original.length;

      final bool atStart = origStart == 1 && modStart == 1;
      final bool atEnd = origStart + length == originalLineCount + 1 &&
          modStart + length == modifiedLineCount + 1;

      if ((atStart || atEnd) && length >= minContext + minHiddenLineCount) {
        if (atStart && !atEnd) length -= minContext;
        if (atEnd && !atStart) {
          origStart += minContext;
          modStart += minContext;
          length -= minContext;
        }
        result.add(UnchangedRegion(origStart, modStart, length, 0, 0));
      } else if (length >= minContext * 2 + minHiddenLineCount) {
        origStart += minContext;
        modStart += minContext;
        length -= minContext * 2;
        result.add(UnchangedRegion(origStart, modStart, length, 0, 0));
      }
    }
    return result;
  }

  UnchangedRegion(
    this.originalLineNumber,
    this.modifiedLineNumber,
    this.lineCount,
    num visibleLineCountTop,
    num visibleLineCountBottom,
  ) {
    _visibleLineCountTop = observableValue<num>(this, 0);
    _visibleLineCountBottom = observableValue<num>(this, 0);
    _shouldHideControls = derived<bool>(this, (reader) =>
        _visibleLineCountTop.read(reader) + _visibleLineCountBottom.read(reader) ==
            lineCount &&
        isDragged.read(reader) == null);
    isDragged = observableValue<Object?>(this, null);

    final num top2 = _clamp(visibleLineCountTop, 0, lineCount);
    final num bottom2 = _clamp(visibleLineCountBottom, 0, lineCount - top2);
    softAssert(visibleLineCountTop == top2);
    softAssert(visibleLineCountBottom == bottom2);
    _visibleLineCountTop.set(top2);
    _visibleLineCountBottom.set(bottom2);
  }

  final num originalLineNumber;
  final num modifiedLineNumber;
  final num lineCount;

  late final ISettableObservable<num> _visibleLineCountTop;
  ISettableObservable<num> get visibleLineCountTop => _visibleLineCountTop;
  late final ISettableObservable<num> _visibleLineCountBottom;
  ISettableObservable<num> get visibleLineCountBottom => _visibleLineCountBottom;
  late final IObservable<bool> _shouldHideControls;
  late final ISettableObservable<Object?> isDragged;

  LineRange get originalUnchangedRange =>
      LineRange.ofLength(originalLineNumber, lineCount);

  LineRange get modifiedUnchangedRange =>
      LineRange.ofLength(modifiedLineNumber, lineCount);

  List<UnchangedRegion> setVisibleRanges(
    List<LineRangeMapping> visibleRanges,
    Object? tx,
  ) {
    final List<UnchangedRegion> result = <UnchangedRegion>[];
    final LineRangeSet hiddenModified = LineRangeSet(
      visibleRanges.map((LineRangeMapping r) => r.modified).toList(),
    ).subtractFrom(modifiedUnchangedRange);

    num originalStartLineNumber = originalLineNumber;
    num modifiedStartLineNumber = modifiedLineNumber;
    final num modifiedEndLineNumberEx = modifiedLineNumber + lineCount;
    if (hiddenModified.ranges.isEmpty) {
      showAll(tx);
      result.add(this);
    } else {
      int i = 0;
      for (final LineRange r in hiddenModified.ranges) {
        final bool isLast = i == hiddenModified.ranges.length - 1;
        i++;
        final num length = (isLast ? modifiedEndLineNumberEx : r.endLineNumberExclusive) -
            modifiedStartLineNumber;
        final UnchangedRegion newR = UnchangedRegion(
          originalStartLineNumber,
          modifiedStartLineNumber,
          length,
          0,
          0,
        );
        newR.setHiddenModifiedRange(r, tx);
        result.add(newR);
        originalStartLineNumber = newR.originalUnchangedRange.endLineNumberExclusive;
        modifiedStartLineNumber = newR.modifiedUnchangedRange.endLineNumberExclusive;
      }
    }
    return result;
  }

  bool shouldHideControls(_Reader? reader) => _shouldHideControls.read(reader);

  LineRange getHiddenOriginalRange(_Reader? reader) => LineRange.ofLength(
        originalLineNumber + _visibleLineCountTop.read(reader),
        lineCount -
            _visibleLineCountTop.read(reader) -
            _visibleLineCountBottom.read(reader),
      );

  LineRange getHiddenModifiedRange(_Reader? reader) => LineRange.ofLength(
        modifiedLineNumber + _visibleLineCountTop.read(reader),
        lineCount -
            _visibleLineCountTop.read(reader) -
            _visibleLineCountBottom.read(reader),
      );

  void setHiddenModifiedRange(LineRange range, Object? tx) {
    final num top = range.startLineNumber - modifiedLineNumber;
    final num bottom = (modifiedLineNumber + lineCount) - range.endLineNumberExclusive;
    setState(top, bottom, tx);
  }

  num getMaxVisibleLineCountTop() => lineCount - _visibleLineCountBottom.get();

  num getMaxVisibleLineCountBottom() => lineCount - _visibleLineCountTop.get();

  void showMoreAbove([num count = 10, Object? tx]) {
    final num max = getMaxVisibleLineCountTop();
    _visibleLineCountTop.set(_min(_visibleLineCountTop.get() + count, max), tx);
  }

  void showMoreBelow([num count = 10, Object? tx]) {
    final num max = lineCount - _visibleLineCountTop.get();
    _visibleLineCountBottom.set(_min(_visibleLineCountBottom.get() + count, max), tx);
  }

  void showAll(Object? tx) {
    _visibleLineCountBottom.set(lineCount - _visibleLineCountTop.get(), tx);
  }

  void showModifiedLine(num lineNumber, int preference, Object? tx) {
    final num top = lineNumber + 1 - (modifiedLineNumber + _visibleLineCountTop.get());
    final num bottom = (modifiedLineNumber - _visibleLineCountBottom.get() + lineCount) - lineNumber;
    if ((preference == RevealPreference.FromCloserSide && top < bottom) ||
        preference == RevealPreference.FromTop) {
      _visibleLineCountTop.set(_visibleLineCountTop.get() + top, tx);
    } else {
      _visibleLineCountBottom.set(_visibleLineCountBottom.get() + bottom, tx);
    }
  }

  void showOriginalLine(num lineNumber, int preference, Object? tx) {
    final num top = lineNumber - originalLineNumber;
    final num bottom = (originalLineNumber + lineCount) - lineNumber;
    if ((preference == RevealPreference.FromCloserSide && top < bottom) ||
        preference == RevealPreference.FromTop) {
      _visibleLineCountTop.set(
        _min(_visibleLineCountTop.get() + bottom - top, getMaxVisibleLineCountTop()),
        tx,
      );
    } else {
      _visibleLineCountBottom.set(
        _min(_visibleLineCountBottom.get() + top - bottom, getMaxVisibleLineCountBottom()),
        tx,
      );
    }
  }

  void collapseAll(Object? tx) {
    _visibleLineCountTop.set(0, tx);
    _visibleLineCountBottom.set(0, tx);
  }

  void setState(num top, num bottom, Object? tx) {
    final num t = _clamp(top, 0, lineCount);
    final num b = _clamp(bottom, 0, lineCount - t);
    _visibleLineCountTop.set(t, tx);
    _visibleLineCountBottom.set(b, tx);
  }
}

num _clamp(num value, num min, num max) {
  num r = value > max ? max : value;
  if (r < min) r = min;
  return r;
}

num _min(num a, num b) => a < b ? a : b;

class _UnchangedRegionsState {
  _UnchangedRegionsState(this.regions, this.originalDecorationIds, this.modifiedDecorationIds);

  final List<UnchangedRegion> regions;
  final List<String> originalDecorationIds;
  final List<String> modifiedDecorationIds;
}

class DiffEditorViewModel extends Disposable implements IDiffEditorViewModel {
  DiffEditorViewModel(
    this.model,
    this._options,
    this._diffProviderFactoryService,
  ) {
    _isDiffUpToDate = observableValue<bool>(this, false);
    isDiffUpToDate = _isDiffUpToDate;
    _diff = observableValue<DiffState?>(this, null);
    diff = _diff;
    _unchangedRegions = observableValue<_UnchangedRegionsState?>(this, null);
    unchangedRegions = derived<List<UnchangedRegion>>(this, (reader) {
      if (_options.hideUnchangedRegions.read(reader)) {
        return _unchangedRegions.read(reader)?.regions ?? <UnchangedRegion>[];
      }
      transaction((tx) {
        for (final UnchangedRegion r in _unchangedRegions.read(null)?.regions ?? <UnchangedRegion>[]) {
          r.collapseAll(tx);
        }
      });
      return <UnchangedRegion>[];
    });
    movedTextToCompare = observableValue<MovedText?>(this, null);
    _activeMovedText = observableValue<MovedText?>(this, null);
    _hoveredMovedText = observableValue<MovedText?>(this, null);
    activeMovedText = derived<MovedText?>(this, (reader) =>
        movedTextToCompare.read(reader) ??
        _hoveredMovedText.read(reader) ??
        _activeMovedText.read(reader));

    _cancellationTokenSource = CancellationTokenSource();
    _diffProvider = derived<Map<String, Object?>>(this, (reader) {
      final _Provider provider = _diffProviderFactoryService.createDiffProvider(
        <String, Object?>{'diffAlgorithm': _options.diffAlgorithm.read(reader)},
      );
      final _Signal onChangeSignal =
          observableSignalFromEvent('onDidChange', provider._event);
      return <String, Object?>{
        'diffProvider': provider,
        'onChangeSignal': onChangeSignal,
      };
    });

    _register(toDisposable(() => _cancellationTokenSource.cancel()));

    final _Signal contentChangedSignal = observableSignal('contentChangedSignal');
    final RunOnceScheduler debouncer = _register(
      RunOnceScheduler(() => contentChangedSignal.trigger(null), 200),
    ) as RunOnceScheduler;

    autorun((_Reader reader) {
      final _UnchangedRegionsState? lastUnchangedRegions = _unchangedRegions.read(reader);
      if (lastUnchangedRegions == null ||
          lastUnchangedRegions.regions.any((UnchangedRegion r) => r.isDragged.read(reader) != null)) {
        return;
      }

      final List<LineRange?> lastUnchangedRegionsOrigRanges = lastUnchangedRegions
          .originalDecorationIds
          .map((String id) {
            final _RangeCarrier? range = model.original.getDecorationRange(id);
            return range == null ? null : LineRange.fromRangeInclusive(range);
          })
          .toList();
      final List<LineRange?> lastUnchangedRegionsModRanges = lastUnchangedRegions
          .modifiedDecorationIds
          .map((String id) {
            final _RangeCarrier? range = model.modified.getDecorationRange(id);
            return range == null ? null : LineRange.fromRangeInclusive(range);
          })
          .toList();
      final List<UnchangedRegion?> updatedLastUnchangedRegions = <UnchangedRegion?>[];
      for (int idx = 0; idx < lastUnchangedRegions.regions.length; idx++) {
        final UnchangedRegion r = lastUnchangedRegions.regions[idx];
        final LineRange? origRange = idx < lastUnchangedRegionsOrigRanges.length
            ? lastUnchangedRegionsOrigRanges[idx]
            : null;
        final LineRange? modRange = idx < lastUnchangedRegionsModRanges.length
            ? lastUnchangedRegionsModRanges[idx]
            : null;
        if (origRange == null || modRange == null) {
          updatedLastUnchangedRegions.add(null);
        } else {
          updatedLastUnchangedRegions.add(UnchangedRegion(
            origRange.startLineNumber,
            modRange.startLineNumber,
            origRange.length,
            r.visibleLineCountTop.read(reader),
            r.visibleLineCountBottom.read(reader),
          ));
        }
      }
      final List<UnchangedRegion> regions = updatedLastUnchangedRegions
          .where(isDefined)
          .cast<UnchangedRegion>()
          .toList();

      final List<UnchangedRegion> newRanges = <UnchangedRegion>[];
      bool didChange = false;
      for (final List<UnchangedRegion> touching in groupAdjacentBy(
        regions,
        (UnchangedRegion a, UnchangedRegion b) =>
            a.getHiddenModifiedRange(reader).endLineNumberExclusive ==
            b.getHiddenModifiedRange(reader).startLineNumber,
      )) {
        if (touching.length > 1) {
          didChange = true;
          num sumLineCount = 0;
          for (final UnchangedRegion r in touching) {
            sumLineCount += r.lineCount;
          }
          newRanges.add(UnchangedRegion(
            touching.first.originalLineNumber,
            touching.first.modifiedLineNumber,
            sumLineCount,
            touching.first.visibleLineCountTop.read(null),
            touching.last.visibleLineCountBottom.read(null),
          ));
        } else {
          newRanges.add(touching.first);
        }
      }
      if (didChange) {
        final List<String> originalDecorationIds = model.original.deltaDecorations(
          lastUnchangedRegions.originalDecorationIds,
          newRanges.map((UnchangedRegion r) => <String, Object?>{
                'range': r.originalUnchangedRange.toInclusiveRange(),
                'options': <String, Object?>{'description': 'unchanged'},
              }).toList(),
        );
        final List<String> modifiedDecorationIds = model.modified.deltaDecorations(
          lastUnchangedRegions.modifiedDecorationIds,
          newRanges.map((UnchangedRegion r) => <String, Object?>{
                'range': r.modifiedUnchangedRange.toInclusiveRange(),
                'options': <String, Object?>{'description': 'unchanged'},
              }).toList(),
        );
        transaction((tx) {
          _unchangedRegions.set(
            _UnchangedRegionsState(
              newRanges,
              originalDecorationIds,
              modifiedDecorationIds,
            ),
            tx,
          );
        });
      }
    });

    void updateUnchangedRegions(IDocumentDiff result, Object? tx, [_Reader? reader]) {
      final List<UnchangedRegion> newUnchangedRegions = UnchangedRegion.fromDiffs(
        result.changes,
        model.original.getLineCount(),
        model.modified.getLineCount(),
        _options.hideUnchangedRegionsMinimumLineCount.read(reader),
        _options.hideUnchangedRegionsContextLineCount.read(reader),
      );

      List<LineRangeMapping>? visibleRegions;
      final _UnchangedRegionsState? lastUnchangedRegions = _unchangedRegions.get();
      if (lastUnchangedRegions != null) {
        final List<LineRange?> lastUnchangedRegionsOrigRanges = lastUnchangedRegions
            .originalDecorationIds
            .map((String id) {
              final _RangeCarrier? range = model.original.getDecorationRange(id);
              return range == null ? null : LineRange.fromRangeInclusive(range);
            })
            .toList();
        final List<LineRange?> lastUnchangedRegionsModRanges = lastUnchangedRegions
            .modifiedDecorationIds
            .map((String id) {
              final _RangeCarrier? range = model.modified.getDecorationRange(id);
              return range == null ? null : LineRange.fromRangeInclusive(range);
            })
            .toList();
        final List<UnchangedRegion> regions = <UnchangedRegion>[];
        for (int idx = 0; idx < lastUnchangedRegions.regions.length; idx++) {
          final UnchangedRegion r = lastUnchangedRegions.regions[idx];
          final LineRange? origRange = idx < lastUnchangedRegionsOrigRanges.length
              ? lastUnchangedRegionsOrigRanges[idx]
              : null;
          final LineRange? modRange = idx < lastUnchangedRegionsModRanges.length
              ? lastUnchangedRegionsModRanges[idx]
              : null;
          if (origRange == null || modRange == null) continue;
          final num length = origRange.length;
          regions.add(UnchangedRegion(
            origRange.startLineNumber,
            modRange.startLineNumber,
            length,
            _min(r.visibleLineCountTop.get(), length),
            _min(r.visibleLineCountBottom.get(), length - r.visibleLineCountTop.get()),
          ));
        }
        final List<UnchangedRegion> updatedLastUnchangedRegions = filterWithPrevious(
          regions,
          (UnchangedRegion cur, UnchangedRegion? prev) =>
              prev == null ||
              (cur.modifiedLineNumber >= prev.modifiedLineNumber + prev.lineCount &&
                  cur.originalLineNumber >= prev.originalLineNumber + prev.lineCount),
        );
        List<LineRangeMapping> hiddenRegions = updatedLastUnchangedRegions
            .map((UnchangedRegion r) => LineRangeMapping(
                  r.getHiddenOriginalRange(reader),
                  r.getHiddenModifiedRange(reader),
                ))
            .toList();
        hiddenRegions = LineRangeMapping.clip(
          hiddenRegions,
          LineRange.ofLength(1, model.original.getLineCount()),
          LineRange.ofLength(1, model.modified.getLineCount()),
        );
        visibleRegions = LineRangeMapping.inverse(
          hiddenRegions,
          model.original.getLineCount(),
          model.modified.getLineCount(),
        );
      }

      final List<UnchangedRegion> newUnchangedRegions2 = <UnchangedRegion>[];
      if (visibleRegions != null) {
        for (final UnchangedRegion r in newUnchangedRegions) {
          final List<LineRangeMapping> intersecting = visibleRegions
              .where((LineRangeMapping f) =>
                  f.original.intersectsStrict(r.originalUnchangedRange) &&
                  f.modified.intersectsStrict(r.modifiedUnchangedRange))
              .toList();
          newUnchangedRegions2.addAll(r.setVisibleRanges(intersecting, tx));
        }
      } else {
        newUnchangedRegions2.addAll(newUnchangedRegions);
      }

      final List<String> originalDecorationIds = model.original.deltaDecorations(
        lastUnchangedRegions?.originalDecorationIds ?? <String>[],
        newUnchangedRegions2.map((UnchangedRegion r) => <String, Object?>{
              'range': r.originalUnchangedRange.toInclusiveRange(),
              'options': <String, Object?>{'description': 'unchanged'},
            }).toList(),
      );
      final List<String> modifiedDecorationIds = model.modified.deltaDecorations(
        lastUnchangedRegions?.modifiedDecorationIds ?? <String>[],
        newUnchangedRegions2.map((UnchangedRegion r) => <String, Object?>{
              'range': r.modifiedUnchangedRange.toInclusiveRange(),
              'options': <String, Object?>{'description': 'unchanged'},
            }).toList(),
      );
      _unchangedRegions.set(
        _UnchangedRegionsState(
          newUnchangedRegions2,
          originalDecorationIds,
          modifiedDecorationIds,
        ),
        tx,
      );
    }
    _updateUnchangedRegions = updateUnchangedRegions;

    _register(model.modified.onDidChangeContent((List<Object?> e) {
      final DiffState? state = _diff.get();
      if (state != null) {
        final List<TextEditInfo> textEdits =
            TextEditInfo.fromModelContentChanges(e);
        final IDocumentDiff? result = applyModifiedEdits(
          _lastDiff!,
          textEdits,
          model.original,
          model.modified,
        );
        if (result != null) {
          _lastDiff = result;
          transaction((tx) {
            _diff.set(DiffState.fromDiffResult(_lastDiff!), tx);
            _updateUnchangedRegions(result, tx);
            final MovedText? current = movedTextToCompare.get();
            movedTextToCompare.set(
              current == null ? null : _findMovedText(_lastDiff!.moves, current),
              tx,
            );
          });
        }
      }
      _isDiffUpToDate.set(false, null);
      debouncer.schedule();
    }));
    _register(model.original.onDidChangeContent((List<Object?> e) {
      final DiffState? state = _diff.get();
      if (state != null) {
        final List<TextEditInfo> textEdits =
            TextEditInfo.fromModelContentChanges(e);
        final IDocumentDiff? result = applyOriginalEdits(
          _lastDiff!,
          textEdits,
          model.original,
          model.modified,
        );
        if (result != null) {
          _lastDiff = result;
          transaction((tx) {
            _diff.set(DiffState.fromDiffResult(_lastDiff!), tx);
            _updateUnchangedRegions(result, tx);
            final MovedText? current = movedTextToCompare.get();
            movedTextToCompare.set(
              current == null ? null : _findMovedText(_lastDiff!.moves, current),
              tx,
            );
          });
        }
      }
      _isDiffUpToDate.set(false, null);
      debouncer.schedule();
    }));

    autorun((_Reader reader) {
      reader.store.add(model.original.onDidChangeContent((List<Object?> e) {
        final List<TextEditInfo> edits = TextEditInfo.fromModelContentChanges(e);
        originalTextEditInfos = combineTextEditInfos(originalTextEditInfos, edits);
      }));
      reader.store.add(model.modified.onDidChangeContent((List<Object?> e) {
        final List<TextEditInfo> edits = TextEditInfo.fromModelContentChanges(e);
        modifiedTextEditInfos = combineTextEditInfos(modifiedTextEditInfos, edits);
      }));
      _computeDiffBody(reader, debouncer, contentChangedSignal,
          () => originalTextEditInfos, () => modifiedTextEditInfos);
    });
  }

  late final ISettableObservable<bool> _isDiffUpToDate;
  IObservable<bool> isDiffUpToDate = observableValue<bool>(null, false);
  IDocumentDiff? _lastDiff;
  late final ISettableObservable<DiffState?> _diff;
  IObservable<DiffState?> diff = observableValue<DiffState?>(null, null);
  late final ISettableObservable<_UnchangedRegionsState?> _unchangedRegions;
  IObservable<List<UnchangedRegion>> unchangedRegions =
      observableValue<List<UnchangedRegion>>(null, <UnchangedRegion>[]);
  late final ISettableObservable<MovedText?> movedTextToCompare;
  late final ISettableObservable<MovedText?> _activeMovedText;
  late final ISettableObservable<MovedText?> _hoveredMovedText;
  late final IObservable<MovedText?> activeMovedText;
  late final CancellationTokenSource _cancellationTokenSource;
  late final IObservable<Map<String, Object?>> _diffProvider;
  late final void Function(IDocumentDiff, Object?, [_Reader?]) _updateUnchangedRegions;
  List<TextEditInfo> originalTextEditInfos = <TextEditInfo>[];
  List<TextEditInfo> modifiedTextEditInfos = <TextEditInfo>[];

  final IDiffEditorModel model;
  final _DiffEditorOptionsStub _options;
  final IDiffProviderFactoryService _diffProviderFactoryService;

  void setActiveMovedText(MovedText? movedText) => _activeMovedText.set(movedText);
  void setHoveredMovedText(MovedText? movedText) => _hoveredMovedText.set(movedText);

  void _computeDiffBody(
    _Reader reader,
    _Scheduler debouncer,
    _Signal contentChangedSignal,
    List<TextEditInfo> Function() getOriginalEdits,
    List<TextEditInfo> Function() getModifiedEdits,
  ) {
    _options.hideUnchangedRegionsMinimumLineCount.read(reader);
    _options.hideUnchangedRegionsContextLineCount.read(reader);

    debouncer.cancel();
    contentChangedSignal.read(reader);
    final Map<String, Object?> documentDiffProvider = _diffProvider.read(reader);
    (documentDiffProvider['onChangeSignal'] as _Signal).read(reader);

    readHotReloadableExport(defaultLinesDiffComputer, reader);
    readHotReloadableExport(optimizeSequenceDiffs, reader);

    _isDiffUpToDate.set(false, null);

    final _Provider provider = documentDiffProvider['diffProvider'] as _Provider;
    IDocumentDiff? result = provider.computeDiff(
      model.original,
      model.modified,
      <String, Object?>{
        'ignoreTrimWhitespace': _options.ignoreTrimWhitespace.read(reader),
        'maxComputationTimeMs': _options.maxComputationTimeMs.read(reader),
        'computeMoves': _options.showMoves.read(reader),
      },
      _cancellationTokenSource.token,
    );

    if (result == null || _cancellationTokenSource.token.isCancellationRequested) return;
    if (model.original.isDisposed() || model.modified.isDisposed()) return;

    result = normalizeDocumentDiff(result, model.original, model.modified);
    result = applyOriginalEdits(result, getOriginalEdits(), model.original, model.modified) ?? result;
    result = applyModifiedEdits(result, getModifiedEdits(), model.original, model.modified) ?? result;

    transaction((tx) {
      _updateUnchangedRegions(result!, tx);
      _lastDiff = result;
      final DiffState state = DiffState.fromDiffResult(result);
      _diff.set(state, tx);
      _isDiffUpToDate.set(true, tx);
      final MovedText? current = movedTextToCompare.get();
      movedTextToCompare.set(
        current == null ? null : _findMovedText(result.moves, current),
        tx,
      );
    });
  }

  static MovedText? _findMovedText(List<MovedText> moves, MovedText current) {
    for (final MovedText m in moves) {
      final LineRange? intersection =
          m.lineRangeMapping.modified.intersect(current.lineRangeMapping.modified);
      if (intersection != null) return m;
    }
    return null;
  }

  void ensureModifiedLineIsVisible(num lineNumber, int preference, Object? tx) {
    if (_diff.get()?.mappings.isEmpty == true) return;
    for (final UnchangedRegion r in _unchangedRegions.get()?.regions ?? <UnchangedRegion>[]) {
      if (r.getHiddenModifiedRange(null).contains(lineNumber)) {
        r.showModifiedLine(lineNumber, preference, tx);
        return;
      }
    }
  }

  void ensureOriginalLineIsVisible(num lineNumber, int preference, Object? tx) {
    if (_diff.get()?.mappings.isEmpty == true) return;
    for (final UnchangedRegion r in _unchangedRegions.get()?.regions ?? <UnchangedRegion>[]) {
      if (r.getHiddenOriginalRange(null).contains(lineNumber)) {
        r.showOriginalLine(lineNumber, preference, tx);
        return;
      }
    }
  }

  Future<void> waitForDiff() async {
    waitForState(
      isDiffUpToDate,
      (Object? s) => s,
      _cancellationTokenSource.token,
    );
  }

  SerializedState serializeState() {
    final _UnchangedRegionsState? regions = _unchangedRegions.get();
    return SerializedState(
      regions?.regions
          .map((UnchangedRegion r) => <String, Object?>{
                'range': r.getHiddenModifiedRange(null).serialize(),
              })
          .toList(),
    );
  }

  void restoreSerializedState(SerializedState state) {
    final List<LineRange>? ranges = state.collapsedRegions
        ?.map((Map<String, Object?> r) =>
            LineRange.deserialize((r['range'] as List<Object?>)))
        .toList();
    final _UnchangedRegionsState? regions = _unchangedRegions.get();
    if (regions == null || ranges == null) return;
    transaction((tx) {
      for (final UnchangedRegion r in regions.regions) {
        for (final LineRange range in ranges) {
          if (r.modifiedUnchangedRange.intersect(range) != null) {
            r.setHiddenModifiedRange(range, tx);
            break;
          }
        }
      }
    });
  }
}

abstract class IDiffEditorViewModel {}

// ---------------------------------------------------------------------------
// replay configurators
// ---------------------------------------------------------------------------

Map<String, Object?> _map(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return value.cast<String, Object?>();
  return <String, Object?>{};
}

LineRange _mkLineRange(Object? spec) {
  final List<Object?> values = (spec as List<Object?>?) ?? <Object?>[1, 1];
  return LineRange(values[0] as num, values[1] as num);
}

_RangeCarrier _mkRange(Object? spec) {
  final List<Object?> values = (spec as List<Object?>?) ?? <Object?>[1, 1, 1, 1];
  return _RangeCarrier(values.cast<num>());
}

List<num> _mkRangeList(Object? spec) {
  final List<Object?> values = (spec as List<Object?>?) ?? <Object?>[1, 1, 1, 1];
  return values.cast<num>();
}

DetailedLineRangeMapping _mkMapping(Object? spec) {
  final Map<String, Object?> map = _map(spec);
  final Object? inner = map['innerChanges'];
  final List<RangeMapping>? innerChanges = inner == null
      ? null
      : (inner as List<Object?>)
          .map((Object? c) => RangeMapping(
                _mkRange(_map(c)['originalRange']),
                _mkRange(_map(c)['modifiedRange']),
              ))
          .toList();
  return DetailedLineRangeMapping(
    _mkLineRange(map['original']),
    _mkLineRange(map['modified']),
    innerChanges,
  );
}

MovedText _mkMovedText(Object? spec) {
  final Map<String, Object?> map = _map(spec);
  final List<DetailedLineRangeMapping> changes =
      ((map['changes'] as List<Object?>?) ?? <Object?>[])
          .map((Object? c) => _mkMapping(c))
          .toList();
  final Map<String, Object?> lineMapping = _map(map['lineRangeMapping']);
  return MovedText(
    LineRangeMapping(
      _mkLineRange(lineMapping['original']),
      _mkLineRange(lineMapping['modified']),
    ),
    changes,
  );
}

IDocumentDiff? _mkDiff(Object? spec) {
  if (spec == null) return null;
  final Map<String, Object?> map = _map(spec);
  return IDocumentDiff(
    ((map['changes'] as List<Object?>?) ?? <Object?>[])
        .map((Object? c) => _mkMapping(c))
        .toList(),
    ((map['moves'] as List<Object?>?) ?? <Object?>[])
        .map((Object? m) => _mkMovedText(m))
        .toList(),
    map['identical'] == true,
    map['quitEarly'] == true,
  );
}

List<TextEditInfo> _mkTextEditInfos(Object? edits) =>
    ((edits as List<Object?>?) ?? <Object?>[])
        .map((Object? e) => TextEditInfo(
              (e as List<Object?>)[0] as num,
              e[1] as num,
              e[2] as num,
            ))
        .toList();

Object? _stable(Object? value) {
  if (value == null || value is num || value is String || value is bool) {
    return value;
  }
  if (value is List) return value.map(_stable).toList();
  if (value is Set) return value.map(_stable).toList();
  if (value is DiffEditorViewModel) {
    return <String, Object?>{'label': value.model.label};
  }
  if (value is DiffState) {
    return <String, Object?>{
      'mappings': value.mappings.map(_stable).toList(),
      'movedTexts': value.movedTexts.map(_stable).toList(),
      'identical': value.identical,
      'quitEarly': value.quitEarly,
    };
  }
  if (value is DiffMapping) {
    return <String, Object?>{'lineRangeMapping': _stable(value.lineRangeMapping)};
  }
  if (value is UnchangedRegion) return _stableRegion(value);
  if (value is _UnchangedRegionsState) {
    return <String, Object?>{
      'regions': value.regions.map(_stable).toList(),
      'originalDecorationIds': value.originalDecorationIds,
      'modifiedDecorationIds': value.modifiedDecorationIds,
    };
  }
  if (value is LineRange) {
    return <Object?>[value.startLineNumber, value.endLineNumberExclusive];
  }
  if (value is _RangeCarrier) {
    return <Object?>[
      value.startLineNumber,
      value.startColumn,
      value.endLineNumber,
      value.endColumn,
    ];
  }
  if (value is RangeMapping) {
    return <String, Object?>{
      'originalRange': _stable(value.originalRange),
      'modifiedRange': _stable(value.modifiedRange),
    };
  }
  if (value is IDocumentDiff) {
    return <String, Object?>{
      'changes': value.changes.map(_stable).toList(),
      'moves': value.moves.map(_stable).toList(),
      'identical': value.identical,
      'quitEarly': value.quitEarly,
    };
  }
  if (value is SerializedState) {
    return <String, Object?>{
      'collapsedRegions': value.collapsedRegions?.map(_stable).toList(),
    };
  }
  if (value is MovedText) {
    return <String, Object?>{
      'lineRangeMapping': _stable(value.lineRangeMapping),
      'changes': value.changes.map(_stable).toList(),
    };
  }
  if (value is DetailedLineRangeMapping) {
    return <String, Object?>{
      'original': _stable(value.original),
      'modified': _stable(value.modified),
      'innerChanges': value.innerChanges?.map(_stable).toList(),
    };
  }
  if (value is LineRangeMapping) {
    return <String, Object?>{
      'original': _stable(value.original),
      'modified': _stable(value.modified),
    };
  }
  if (value is Map) {
    final Map<String, Object?> map = value.cast<String, Object?>();
    final List<String> keys = map.keys.toList()..sort();
    final Map<String, Object?> out = <String, Object?>{};
    for (final String key in keys) {
      if (key.startsWith('_')) continue;
      final Object? item = map[key];
      if (item is Function) continue;
      out[key] = _stable(item);
    }
    return out;
  }
  return value;
}

Map<String, Object?> _stableRegion(UnchangedRegion r) {
  final String id = _regionIds.putIfAbsent(r, () => 'r${++_regionCounter}');
  return <String, Object?>{
    'id': id,
    'originalLineNumber': r.originalLineNumber,
    'modifiedLineNumber': r.modifiedLineNumber,
    'lineCount': r.lineCount,
    'visibleLineCountTop': r._visibleLineCountTop.get(),
    'visibleLineCountBottom': r._visibleLineCountBottom.get(),
    'isDragged': r.isDragged.get(),
    'shouldHideControls': r.shouldHideControls(null),
    'hiddenOriginalRange': _stable(r.getHiddenOriginalRange(null)),
    'hiddenModifiedRange': _stable(r.getHiddenModifiedRange(null)),
    'originalUnchangedRange': _stable(r.originalUnchangedRange),
    'modifiedUnchangedRange': _stable(r.modifiedUnchangedRange),
  };
}

Map<String, Object?> _snapshot(String label, DiffEditorViewModel instance) {
  final _UnchangedRegionsState? regions = instance._unchangedRegions.get();
  final Map<String, Object?> state = <String, Object?>{
    'isDiffUpToDate': instance._isDiffUpToDate.get(),
    'diff': _stable(instance._diff.get()),
    'unchangedRegions': (regions?.regions ?? <UnchangedRegion>[])
        .map(_stableRegion)
        .toList(),
    'movedTextToCompare': _stable(instance.movedTextToCompare.get()),
    'activeMovedText': _stable(instance.activeMovedText.get()),
    'lastDiff': _stable(instance._lastDiff),
    'decorationIds': <String, Object?>{
      'original': regions?.originalDecorationIds ?? <String>[],
      'modified': regions?.modifiedDecorationIds ?? <String>[],
    },
  };
  final Map<String, Object?> result = <String, Object?>{
    'label': label,
    'trace': _events.map(_stable).toList(),
    'state': state,
  };
  _events.clear();
  return result;
}

List<Object?> _runRegionOps(UnchangedRegion region, Object? rawOps) {
  final List<Object?> results = <Object?>[];
  for (final Object? rawOp in (rawOps as List<Object?>?) ?? <Object?>[]) {
    final Map<String, Object?> op = _map(rawOp);
    final Object? tx = op['transaction'] == true ? <String, Object?>{'id': 'manual'} : null;
    switch (op['op']) {
      case 'showMoreAbove':
        region.showMoreAbove(op['count'] as num? ?? 10, tx);
      case 'showMoreBelow':
        region.showMoreBelow(op['count'] as num? ?? 10, tx);
      case 'showAll':
        region.showAll(tx);
      case 'showModifiedLine':
        region.showModifiedLine(op['line'] as num, op['preference'] as int, tx);
      case 'showOriginalLine':
        region.showOriginalLine(op['line'] as num, op['preference'] as int, tx);
      case 'collapseAll':
        region.collapseAll(tx);
      case 'setState':
        region.setState(op['top'] as num, op['bottom'] as num, tx);
      case 'setHiddenModifiedRange':
        region.setHiddenModifiedRange(_mkLineRange(op['range']), tx);
      case 'setVisibleRanges':
        results.add(_stable(region.setVisibleRanges(
          ((op['ranges'] as List<Object?>?) ?? <Object?>[])
              .map((Object? r) => LineRangeMapping(
                    _mkLineRange(_map(r)['original']),
                    _mkLineRange(_map(r)['modified']),
                  ))
              .toList(),
          tx,
        )));
      case 'getMaxVisibleLineCountTop':
        _resultEvent(region.getMaxVisibleLineCountTop());
      case 'getMaxVisibleLineCountBottom':
        _resultEvent(region.getMaxVisibleLineCountBottom());
      case 'shouldHideControls':
        _resultEvent(region.shouldHideControls(null));
      case 'getHiddenOriginalRange':
        _resultEvent(region.getHiddenOriginalRange(null));
      case 'getHiddenModifiedRange':
        _resultEvent(region.getHiddenModifiedRange(null));
      case 'originalUnchangedRange':
        _resultEvent(region.originalUnchangedRange);
      case 'modifiedUnchangedRange':
        _resultEvent(region.modifiedUnchangedRange);
      default:
        throw StateError('unknown region op ${op['op']}');
    }
  }
  return results;
}

Map<String, Object?> _runScenario(Map<String, dynamic> config) {
  final Map<String, Object?> modelSpec = _map(config['model']);
  final IDiffEditorModel model = IDiffEditorModel(
    (modelSpec['label'] as String?) ?? 'model',
    _TextModel('original', _map(modelSpec['original'])),
    _TextModel('modified', _map(modelSpec['modified'])),
  );
  final _DiffEditorOptionsStub options = _mkOptions(_map(config['options']));
  final _ProviderRef providerRef = _ProviderRef();
  final IDiffProviderFactoryService service =
      IDiffProviderFactoryService(_map(config['provider']), providerRef);
  final DiffEditorViewModel instance =
      DiffEditorViewModel(model, options, service);

  SerializedState? lastSerialized;
  final List<Object?> snapshots = <Object?>[_snapshot('init', instance)];
  for (final Object? rawStep in (config['steps'] as List<Object?>?) ?? <Object?>[]) {
    final Map<String, Object?> step = _map(rawStep);
    if (step['setOptions'] != null) {
      final Map<String, Object?> values = _map(step['setOptions']);
      for (final String key in values.keys) {
        final Object? value = values[key];
        switch (key) {
          case 'hideUnchangedRegions':
            options.hideUnchangedRegions.set(value == true);
          case 'hideUnchangedRegionsMinimumLineCount':
            options.hideUnchangedRegionsMinimumLineCount.set(value as num);
          case 'hideUnchangedRegionsContextLineCount':
            options.hideUnchangedRegionsContextLineCount.set(value as num);
          case 'diffAlgorithm':
            options.diffAlgorithm.set(value);
          case 'ignoreTrimWhitespace':
            options.ignoreTrimWhitespace.set(value == true);
          case 'maxComputationTimeMs':
            options.maxComputationTimeMs.set(value as num);
          case 'showMoves':
            options.showMoves.set(value == true);
        }
      }
    }
    if (step['setLineCount'] != null) {
      final Map<String, Object?> spec = _map(step['setLineCount']);
      final String side = spec['side'] as String;
      final num count = spec['count'] as num;
      if (side == 'original') model.original.setLineCount(count);
      if (side == 'modified') model.modified.setLineCount(count);
    }
    if (step['setDecorationRange'] != null) {
      final Object? raw = step['setDecorationRange'];
      final List<Object?> list = raw is List ? raw : <Object?>[raw];
      for (final Object? item in list) {
        final Map<String, Object?> spec = _map(item);
        final String side = spec['side'] as String;
        final String id = spec['id'] as String;
        final List<num> range = _mkRangeList(spec['range']);
        if (side == 'original') model.original.setDecorationRange(id, range);
        if (side == 'modified') model.modified.setDecorationRange(id, range);
      }
    }
    if (step['contentChange'] != null) {
      final Map<String, Object?> spec = _map(step['contentChange']);
      final String side = spec['side'] as String;
      final List<Object?> changes =
          (spec['changes'] as List<Object?>?) ?? <Object?>[];
      if (side == 'original') model.original.fire(changes);
      if (side == 'modified') model.modified.fire(changes);
    }
    if (step['flushDebouncer'] == true) {
      for (final _Scheduler scheduler in _schedulers) {
        scheduler.trigger();
      }
    }
    if (step['providerChange'] != null) {
      final Map<String, Object?> spec = _map(step['providerChange']);
      if (spec['diff'] != null) {
        providerRef.provider?.diffsOverride = _mkDiff(spec['diff']);
      }
      providerRef.provider?.fireChange();
    }
    if (step['recompute'] == true) {
      for (final void Function() body in _autorunBodies) {
        body();
      }
    }
    if (step.containsKey('setMovedToCompare')) {
      final Object? spec = step['setMovedToCompare'];
      instance.movedTextToCompare.set(spec == null ? null : _mkMovedText(spec));
    }
    if (step.containsKey('setActiveMovedText')) {
      final Object? spec = step['setActiveMovedText'];
      instance.setActiveMovedText(spec == null ? null : _mkMovedText(spec));
    }
    if (step.containsKey('setHoveredMovedText')) {
      final Object? spec = step['setHoveredMovedText'];
      instance.setHoveredMovedText(spec == null ? null : _mkMovedText(spec));
    }
    if (step['ensureModifiedLine'] != null) {
      final Map<String, Object?> spec = _map(step['ensureModifiedLine']);
      instance.ensureModifiedLineIsVisible(
        spec['line'] as num,
        spec['preference'] as int,
        null,
      );
    }
    if (step['ensureOriginalLine'] != null) {
      final Map<String, Object?> spec = _map(step['ensureOriginalLine']);
      instance.ensureOriginalLineIsVisible(
        spec['line'] as num,
        spec['preference'] as int,
        null,
      );
    }
    if (step['waitForDiff'] == true) {
      // The replay carrier completes synchronously; awaiting is still exercised.
      instance.waitForDiff();
    }
    if (step['serialize'] == true) {
      lastSerialized = instance.serializeState();
      _resultEvent(lastSerialized);
    }
    if (step['restore'] != null) {
      final Map<String, Object?> spec = _map(step['restore']);
      final Object? rangesRaw = spec['ranges'];
      final List<Object?> ranges = rangesRaw != null
          ? (rangesRaw as List<Object?>)
          : (lastSerialized?.collapsedRegions ?? <Map<String, Object?>>[])
              .map((Map<String, Object?> r) => r['range'])
              .toList();
      final SerializedState state = SerializedState(
        ranges
            .map((Object? r) => <String, Object?>{'range': r})
            .toList(),
      );
      _resultEvent(state);
      instance.restoreSerializedState(state);
    }
    if (step['regionOps'] != null) {
      final Map<String, Object?> spec = _map(step['regionOps']);
      final List<UnchangedRegion> regions =
          instance._unchangedRegions.get()?.regions ?? <UnchangedRegion>[];
      final UnchangedRegion region = regions[spec['index'] as int];
      _runRegionOps(region, spec['ops']);
    }
    if (step['cancel'] == true) {
      instance._cancellationTokenSource.cancel();
    }
    if (step['dispose'] == true) {
      _record('dispose');
      instance.dispose();
    }
    snapshots.add(_snapshot(step['label'] as String, instance));
  }
  return <String, Object?>{'snapshots': snapshots};
}

Map<String, Object?> _normalizeResult(Map<String, Object?> spec) {
  final _TextModel original = _TextModel(
    'original',
    <String, Object?>{
      'lineCount': spec['originalLineCount'],
      'maxColumns': spec['originalMaxColumns'],
    },
  );
  final _TextModel modified = _TextModel(
    'modified',
    <String, Object?>{
      'lineCount': spec['modifiedLineCount'],
      'maxColumns': spec['modifiedMaxColumns'],
    },
  );
  return <String, Object?>{
    'name': spec['name'],
    'result': _stable(
      normalizeDocumentDiff(_mkDiff(spec['diff'])!, original, modified),
    ),
  };
}

Map<String, Object?> _normalizeRangeResult(Map<String, Object?> spec) {
  final _TextModel original = _TextModel(
    'original',
    <String, Object?>{
      'lineCount': spec['originalLineCount'],
      'maxColumns': spec['originalMaxColumns'],
    },
  );
  final _TextModel modified = _TextModel(
    'modified',
    <String, Object?>{
      'lineCount': spec['modifiedLineCount'],
      'maxColumns': spec['modifiedMaxColumns'],
    },
  );
  final List<Object?> rawChanges =
      (_map(spec['diff'])['changes'] as List<Object?>?) ?? <Object?>[];
  final Object? first = rawChanges.isEmpty ? null : rawChanges.first;
  final Map<String, Object?> firstMap = _map(first);
  final Object? inner = firstMap['innerChanges'];
  final RangeMapping map = inner != null
      ? _mkMapping(first).innerChanges!.first
      : RangeMapping(_mkRange(<Object?>[2, 1, 3, 5]), _mkRange(<Object?>[2, 1, 4, 7]));
  return <String, Object?>{
    'name': spec['name'],
    'result': _stable(normalizeRangeMapping(map, original, modified)),
  };
}

Map<String, Object?> _diffStateResult(Map<String, Object?> spec) => <String, Object?>{
      'name': spec['name'],
      'result': _stable(DiffState.fromDiffResult(_mkDiff(spec['diff'])!)),
    };

Map<String, Object?> _fromDiffsResult(Map<String, Object?> spec) {
  final List<DetailedLineRangeMapping> changes =
      ((spec['changes'] as List<Object?>?) ?? <Object?>[])
          .map((Object? c) => _mkMapping(c))
          .toList();
  return <String, Object?>{
    'name': spec['name'],
    'result': UnchangedRegion.fromDiffs(
      changes,
      spec['originalLineCount'] as num,
      spec['modifiedLineCount'] as num,
      spec['minHiddenLineCount'] as num,
      spec['minContext'] as num,
    ).map(_stableRegion).toList(),
  };
}

Map<String, Object?> _unchangedRegionResult(Map<String, Object?> spec) {
  _resetReactivity();
  final UnchangedRegion region = UnchangedRegion(
    spec['originalLineNumber'] as num,
    spec['modifiedLineNumber'] as num,
    spec['lineCount'] as num,
    spec['visibleLineCountTop'] as num,
    spec['visibleLineCountBottom'] as num,
  );
  final List<Object?> extra = _runRegionOps(region, spec['ops']);
  return <String, Object?>{
    'name': spec['name'],
    'region': _stableRegion(region),
    'trace': _events.map(_stable).toList(),
    'extra': extra,
  };
}

Map<String, Object?> _applyEditsResult(Map<String, Object?> spec) {
  _resetReactivity();
  final _TextModel original = _TextModel('original', <String, Object?>{'lineCount': 10});
  final _TextModel modified = _TextModel('modified', <String, Object?>{'lineCount': 10});
  final IDocumentDiff diff = _mkDiff(spec['diff'])!;
  final List<TextEditInfo> edits = _mkTextEditInfos(spec['edits']);
  final IDocumentDiff? result = spec['side'] == 'modified'
      ? applyModifiedEdits(diff, edits, original, modified)
      : applyOriginalEdits(diff, edits, original, modified);
  return <String, Object?>{
    'name': spec['name'],
    'result': _stable(result),
    'trace': _events.map(_stable).toList(),
  };
}

List<Map<String, Object?>> _results(
  Object? cases,
  Map<String, Object?> Function(Map<String, Object?> spec) fn,
) =>
    ((cases as List<Object?>?) ?? <Object?>[])
        .map((Object? c) => fn(_map(c)))
        .toList();

Map<String, Object?> replayScenario(
  String category,
  Map<String, dynamic> config,
) {
  _resetReactivity();
  switch (category) {
    case 'meta':
      return <String, Object?>{
        'exports': <Object?>[
          'DiffEditorViewModel',
          'DiffMapping',
          'DiffState',
          'RevealPreference',
          'UnchangedRegion',
        ],
      };
    case 'scenario':
      return _runScenario(config);
    case 'normalize':
      return <String, Object?>{
        'results': _results(config['cases'], _normalizeResult),
      };
    case 'normalizeRange':
      return <String, Object?>{
        'results': _results(config['cases'], _normalizeRangeResult),
      };
    case 'diffState':
      return <String, Object?>{
        'results': _results(config['cases'], _diffStateResult),
      };
    case 'fromDiffs':
      return <String, Object?>{
        'results': _results(config['cases'], _fromDiffsResult),
      };
    case 'unchangedRegion':
      return <String, Object?>{
        'results': _results(config['cases'], _unchangedRegionResult),
      };
    case 'applyEdits':
      return <String, Object?>{
        'results': _results(config['cases'], _applyEditsResult),
      };
    default:
      throw StateError('unknown category $category');
  }
}
