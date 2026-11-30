// 1:1 port of
// vscode/src/vs/editor/browser/widget/diff_editor/components/diffEditorDecorations.ts
//
// File-local carriers reproduce the observable/disposable, line-range, mapping,
// diff-model, option and registration boundaries; replay configurators let the
// harness drive those boundaries and read the recorded decorations.

// ---------------------------------------------------------------------------
// reactive carrier (deterministic mirror of the truth harness)
// ---------------------------------------------------------------------------

abstract class _Node {
  int get version;
  Object? get rawValue;
}

class _Reader {
  _Reader();

  final Set<_Node> deps = <_Node>{};

  T read<T>(IObservable<T> observable) {
    deps.add(observable);
    return observable.get();
  }
}

abstract class IObservable<T> implements _Node {
  T get();
  T read(_Reader reader);
  IObservable<R> map<R>(R Function(T value, _Reader reader) fn);
}

final List<_Derived<Object?>> _deriveds = <_Derived<Object?>>[];

void _resetReactivity() => _deriveds.clear();

void _invalidateDependents(_Node node, Set<_Node> changed) {
  for (final _Derived<Object?> d in _deriveds) {
    if (d.deps.contains(node) && !d.isDirty) {
      d.invalidate();
      changed.add(d);
      _invalidateDependents(d, changed);
    }
  }
}

class _Obs<T> implements IObservable<T> {
  _Obs(this._value);

  T _value;
  int _version = 0;
  final Set<_Node> deps = <_Node>{};

  @override
  int get version => _version;

  @override
  Object? get rawValue => _value;

  @override
  T get() => _value;

  @override
  T read(_Reader reader) {
    reader.deps.add(this);
    return _value;
  }

  void set(T value) {
    if (value == _value) return;
    _value = value;
    _version++;
    final Set<_Node> changed = <_Node>{this};
    _invalidateDependents(this, changed);
  }

  @override
  IObservable<R> map<R>(R Function(T value, _Reader reader) fn) =>
      _Derived<R>((reader) => fn(read(reader), reader));
}

class _Derived<T> implements IObservable<T> {
  _Derived(this._compute) {
    _deriveds.add(this);
  }

  final T Function(_Reader reader) _compute;
  final Set<_Node> deps = <_Node>{};
  int _version = 0;
  T? _cache;
  bool _dirty = true;

  @override
  int get version => _version;

  @override
  Object? get rawValue => _cache;

  bool get isDirty => _dirty;

  @override
  T get() {
    if (_dirty) {
      final _Reader reader = _Reader();
      _cache = _compute(reader);
      deps
        ..clear()
        ..addAll(reader.deps);
      _dirty = false;
      _version++;
    }
    return _cache as T;
  }

  @override
  T read(_Reader reader) {
    reader.deps.add(this);
    return get();
  }

  void invalidate() {
    if (!_dirty) {
      _dirty = true;
      _version++;
    }
  }

  @override
  IObservable<R> map<R>(R Function(T value, _Reader reader) fn) =>
      _Derived<R>((reader) => fn(read(reader), reader));
}

IObservable<T> observableValue<T>(Object? owner, T value) => _Obs<T>(value);

IObservable<T> derived<T>(Object? owner, T Function(_Reader reader) compute) =>
    _Derived<T>(compute);

// ---------------------------------------------------------------------------
// disposable/lifecycle carrier
// ---------------------------------------------------------------------------

abstract class _IDisposable {
  void dispose();
}

class _Disposable implements _IDisposable {
  _Disposable(this._fn);
  final void Function() _fn;

  @override
  void dispose() => _fn();
}

class _DisposableStore {
  final List<_IDisposable> items = <_IDisposable>[];

  _IDisposable add(_IDisposable value) {
    items.add(value);
    return value;
  }

  void dispose() {
    for (final _IDisposable item in items) {
      item.dispose();
    }
    items.clear();
  }
}

class Disposable {
  final _DisposableStore _store = _DisposableStore();

  _IDisposable _register(_IDisposable value) => _store.add(value);

  void dispose() => _store.dispose();
}

// ---------------------------------------------------------------------------
// deterministic range/mapping/model carriers
// ---------------------------------------------------------------------------

class Range {
  const Range(this.startLineNumber, this.startColumn, this.endLineNumber,
      this.endColumn);

  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;

  bool isEmpty() =>
      startLineNumber == endLineNumber && startColumn == endColumn;

  Map<String, Object?> toJson() => <String, Object?>{
        'startLineNumber': startLineNumber,
        'startColumn': startColumn,
        'endLineNumber': endLineNumber,
        'endColumn': endColumn,
      };
}

class LineRange {
  const LineRange(this.startLineNumber, this.endLineNumberExclusive);

  final int startLineNumber;
  final int endLineNumberExclusive;

  bool get isEmpty => startLineNumber == endLineNumberExclusive;

  Range? toInclusiveRange() => isEmpty
      ? null
      : Range(startLineNumber, 1, endLineNumberExclusive - 1, 9007199254740991);

  bool contains(int lineNumber) =>
      startLineNumber <= lineNumber && lineNumber < endLineNumberExclusive;
}

class _InnerChange {
  _InnerChange(this.originalRange, this.modifiedRange);

  final Range originalRange;
  final Range modifiedRange;
}

class _LineRangeMapping {
  _LineRangeMapping(this.original, this.modified, this.innerChanges, this.label);

  final LineRange original;
  final LineRange modified;
  final List<_InnerChange>? innerChanges;
  final String label;
}

class _Mapping {
  _Mapping(this.lineRangeMapping);

  final _LineRangeMapping lineRangeMapping;
}

class _DetailedChange {
  _DetailedChange(this.original, this.modified, this.innerChanges);

  final LineRange original;
  final LineRange modified;
  final List<_InnerChange>? innerChanges;
}

class _MovedTextToCompare {
  _MovedTextToCompare(this.changes);

  final List<_DetailedChange> changes;
}

class _MovedText {
  _MovedText(this.original, this.modified, this.label);

  final LineRange original;
  final LineRange modified;
  final String label;
}

class _Diff {
  _Diff(this.mappings, this.movedTexts);

  final List<_Mapping> mappings;
  final List<_MovedText> movedTexts;
}

class _TextModel {
  _TextModel(this._deletedText);

  final String? _deletedText;

  String getValueInRange(Range range) {
    final String key = <Object>[
      range.startLineNumber,
      range.startColumn,
      range.endLineNumber,
      range.endColumn,
    ].join(',');
    _getValueCalls.add(<Object?>['original', key]);
    return _deletedText ?? 'deleted@$key';
  }
}

class _Model {
  _Model(this.original);

  final _TextModel original;
}

class _DiffViewModel {
  _DiffViewModel(this.diff, this.movedTextToCompare, this.activeMovedText,
      this.model);

  final IObservable<_Diff?> diff;
  final IObservable<_MovedTextToCompare?> movedTextToCompare;
  final IObservable<_MovedText?> activeMovedText;
  final _Model model;
}

class _Options {
  _Options(this.renderIndicators, this.showEmptyDecorations,
      this.useTrueInlineDiffRendering);

  final IObservable<bool> renderIndicators;
  final IObservable<bool> showEmptyDecorations;
  final IObservable<bool> useTrueInlineDiffRendering;
}

class _Editors {
  _Editors(this.original, this.modified);

  final Object original;
  final Object modified;
}

// ---------------------------------------------------------------------------
// registration decoration constants (1:1 names)
// ---------------------------------------------------------------------------

final Map<String, Object?> diffAddDecoration =
    <String, Object?>{'id': 'diffAddDecoration'};
final Map<String, Object?> diffAddDecorationEmpty =
    <String, Object?>{'id': 'diffAddDecorationEmpty'};
final Map<String, Object?> diffDeleteDecoration =
    <String, Object?>{'id': 'diffDeleteDecoration'};
final Map<String, Object?> diffDeleteDecorationEmpty =
    <String, Object?>{'id': 'diffDeleteDecorationEmpty'};
final Map<String, Object?> diffLineAddDecorationBackground =
    <String, Object?>{'id': 'diffLineAddDecorationBackground'};
final Map<String, Object?> diffLineAddDecorationBackgroundWithIndicator =
    <String, Object?>{'id': 'diffLineAddDecorationBackgroundWithIndicator'};
final Map<String, Object?> diffLineDeleteDecorationBackground =
    <String, Object?>{'id': 'diffLineDeleteDecorationBackground'};
final Map<String, Object?> diffLineDeleteDecorationBackgroundWithIndicator =
    <String, Object?>{'id': 'diffLineDeleteDecorationBackgroundWithIndicator'};
final Map<String, Object?> diffWholeLineAddDecoration =
    <String, Object?>{'id': 'diffWholeLineAddDecoration'};
final Map<String, Object?> diffWholeLineDeleteDecoration =
    <String, Object?>{'id': 'diffWholeLineDeleteDecoration'};

class MovedBlocksLinesFeature {
  static const int movedCodeBlockPadding = 9;
}

final List<Object?> _inlineCalls = <Object?>[];
final List<Object?> _getValueCalls = <Object?>[];
bool _inlineAllowed = false;

bool allowsTrueInlineDiffRendering(Object mapping) {
  final String label =
      mapping is _LineRangeMapping ? mapping.label : 'mapping';
  _inlineCalls.add(<Object?>[label, _inlineAllowed]);
  return _inlineAllowed;
}

final List<Object?> _applyCalls = <Object?>[];
final List<IObservable<List<Object?>>> _applyObservables =
    <IObservable<List<Object?>>>[];
final List<Object?> _disposeCalls = <Object?>[];

_IDisposable applyObservableDecorations(
    Object editor, IObservable<List<Object?>> observable) {
  _applyCalls.add(editor);
  _applyObservables.add(observable);
  return _Disposable(() => _disposeCalls.add(editor));
}

// ---------------------------------------------------------------------------
// ported class
// ---------------------------------------------------------------------------

class DiffEditorDecorations extends Disposable {
  DiffEditorDecorations(
      this._editors, this._diffModel, this._options, Object? widget) {
    _decorations = derived<Map<String, Object?>?>(
        null, (reader) => _computeDecorations(_diffModel, _options, reader));
    _register(applyObservableDecorations(
        _editors.original,
        _decorations.map<List<Object?>>(
            (Map<String, Object?>? d, _Reader reader) =>
                d?['originalDecorations'] as List<Object?>? ?? <Object?>[])));
    _register(applyObservableDecorations(
        _editors.modified,
        _decorations.map<List<Object?>>(
            (Map<String, Object?>? d, _Reader reader) =>
                d?['modifiedDecorations'] as List<Object?>? ?? <Object?>[])));
  }

  final _Editors _editors;
  final IObservable<_DiffViewModel?> _diffModel;
  final _Options _options;
  late final IObservable<Map<String, Object?>?> _decorations;
}

Map<String, Object?>? _computeDecorations(IObservable<_DiffViewModel?> modelObs,
    _Options options, _Reader reader) {
  final _DiffViewModel? maybeModel = reader.read(modelObs);
  if (maybeModel == null) {
    return null;
  }
  final _DiffViewModel diffModel = maybeModel;
  final _Diff? diff = reader.read(diffModel.diff);
  if (diff == null) {
    return null;
  }

  final _MovedTextToCompare? movedTextToCompare =
      reader.read(diffModel.movedTextToCompare);
  final bool renderIndicators = reader.read(options.renderIndicators);
  final bool showEmptyDecorations = reader.read(options.showEmptyDecorations);

  final List<Object?> originalDecorations = <Object?>[];
  final List<Object?> modifiedDecorations = <Object?>[];
  if (movedTextToCompare == null) {
    for (final _Mapping m in diff.mappings) {
      final _LineRangeMapping lr = m.lineRangeMapping;
      if (!lr.original.isEmpty) {
        originalDecorations.add(<String, Object?>{
          'range': lr.original.toInclusiveRange()!,
          'options': renderIndicators
              ? diffLineDeleteDecorationBackgroundWithIndicator
              : diffLineDeleteDecorationBackground,
        });
      }
      if (!lr.modified.isEmpty) {
        modifiedDecorations.add(<String, Object?>{
          'range': lr.modified.toInclusiveRange()!,
          'options': renderIndicators
              ? diffLineAddDecorationBackgroundWithIndicator
              : diffLineAddDecorationBackground,
        });
      }

      if (lr.modified.isEmpty || lr.original.isEmpty) {
        if (!lr.original.isEmpty) {
          originalDecorations.add(<String, Object?>{
            'range': lr.original.toInclusiveRange()!,
            'options': diffWholeLineDeleteDecoration,
          });
        }
        if (!lr.modified.isEmpty) {
          modifiedDecorations.add(<String, Object?>{
            'range': lr.modified.toInclusiveRange()!,
            'options': diffWholeLineAddDecoration,
          });
        }
      } else {
        final bool useInlineDiff =
            reader.read(options.useTrueInlineDiffRendering) &&
                allowsTrueInlineDiffRendering(lr);
        for (final _InnerChange i in lr.innerChanges ?? <_InnerChange>[]) {
          if (lr.original.contains(i.originalRange.startLineNumber)) {
            originalDecorations.add(<String, Object?>{
              'range': i.originalRange,
              'options': (i.originalRange.isEmpty() && showEmptyDecorations)
                  ? diffDeleteDecorationEmpty
                  : diffDeleteDecoration,
            });
          }
          if (lr.modified.contains(i.modifiedRange.startLineNumber)) {
            modifiedDecorations.add(<String, Object?>{
              'range': i.modifiedRange,
              'options': (i.modifiedRange.isEmpty() &&
                          showEmptyDecorations &&
                          !useInlineDiff)
                  ? diffAddDecorationEmpty
                  : diffAddDecoration,
            });
          }
          if (useInlineDiff) {
            final String deletedText =
                diffModel.model.original.getValueInRange(i.originalRange);
            modifiedDecorations.add(<String, Object?>{
              'range': i.modifiedRange,
              'options': <String, Object?>{
                'description': 'deleted-text',
                'before': <String, Object?>{
                  'content': deletedText,
                  'inlineClassName': 'inline-deleted-text',
                },
                'zIndex': 100000,
                'showIfCollapsed': true,
              },
            });
          }
        }
      }
    }
  }

  if (movedTextToCompare != null) {
    for (final _DetailedChange m in movedTextToCompare.changes) {
      final Range? fullRangeOriginal = m.original.toInclusiveRange();
      if (fullRangeOriginal != null) {
        originalDecorations.add(<String, Object?>{
          'range': fullRangeOriginal,
          'options': renderIndicators
              ? diffLineDeleteDecorationBackgroundWithIndicator
              : diffLineDeleteDecorationBackground,
        });
      }
      final Range? fullRangeModified = m.modified.toInclusiveRange();
      if (fullRangeModified != null) {
        modifiedDecorations.add(<String, Object?>{
          'range': fullRangeModified,
          'options': renderIndicators
              ? diffLineAddDecorationBackgroundWithIndicator
              : diffLineAddDecorationBackground,
        });
      }

      for (final _InnerChange i in m.innerChanges ?? <_InnerChange>[]) {
        originalDecorations.add(<String, Object?>{
          'range': i.originalRange,
          'options': diffDeleteDecoration,
        });
        modifiedDecorations.add(<String, Object?>{
          'range': i.modifiedRange,
          'options': diffAddDecoration,
        });
      }
    }
  }
  final _MovedText? activeMovedText = reader.read(diffModel.activeMovedText);

  for (final _MovedText m in diff.movedTexts) {
    originalDecorations.add(<String, Object?>{
      'range': m.original.toInclusiveRange()!,
      'options': <String, Object?>{
        'description': 'moved',
        'blockClassName':
            'movedOriginal${m == activeMovedText ? ' currentMove' : ''}',
        'blockPadding': <Object?>[
          MovedBlocksLinesFeature.movedCodeBlockPadding,
          0,
          MovedBlocksLinesFeature.movedCodeBlockPadding,
          MovedBlocksLinesFeature.movedCodeBlockPadding,
        ],
      },
    });

    modifiedDecorations.add(<String, Object?>{
      'range': m.modified.toInclusiveRange()!,
      'options': <String, Object?>{
        'description': 'moved',
        'blockClassName':
            'movedModified${m == activeMovedText ? ' currentMove' : ''}',
        'blockPadding': <Object?>[4, 0, 4, 4],
      },
    });
  }

  return <String, Object?>{
    'originalDecorations': originalDecorations,
    'modifiedDecorations': modifiedDecorations,
  };
}

// ---------------------------------------------------------------------------
// replay configurators
// ---------------------------------------------------------------------------

Object? _stable(Object? value) {
  if (value == null || value is num || value is String || value is bool) {
    return value;
  }
  if (value is Range) return value.toJson();
  if (value is List<Object?>) return value.map(_stable).toList();
  if (value is Map<String, Object?>) {
    return value.map((String k, Object? v) => MapEntry<String, Object?>(k, _stable(v)));
  }
  return value;
}

LineRange _lineRange(List<Object?> spec) =>
    LineRange(spec[0] as int, spec[1] as int);

Range _range(List<Object?> spec) => Range(
      spec[0] as int,
      spec[1] as int,
      spec[2] as int,
      spec[3] as int,
    );

List<_InnerChange>? _innerChanges(Object? spec) {
  if (spec == null) return null;
  final List<_InnerChange> result = <_InnerChange>[];
  for (final Object? item in spec as List<Object?>) {
    final List<Object?> pair = item as List<Object?>;
    result.add(_InnerChange(_range(pair[0] as List<Object?>),
        _range(pair[1] as List<Object?>)));
  }
  return result;
}

Map<String, Object?> replayScenario(
    String category, Map<String, dynamic> config) {
  _resetReactivity();
  _inlineCalls.clear();
  _getValueCalls.clear();
  _applyCalls.clear();
  _applyObservables.clear();
  _disposeCalls.clear();
  _inlineAllowed = config['inlineAllowed'] as bool? ?? false;
  switch (category) {
    case 'meta':
      return <String, Object?>{
        'exports': <Object?>['DiffEditorDecorations'],
      };
    case 'scenario':
      return _runScenario(config);
    default:
      throw StateError('unknown category $category');
  }
}

Map<String, Object?> _runScenario(Map<String, dynamic> config) {
  final _Diff diff = _Diff(
    (config['mappings'] as List<Object?>? ?? <Object?>[])
        .asMap()
        .entries
        .map((MapEntry<int, Object?> entry) {
      final Map<String, dynamic> m = entry.value as Map<String, dynamic>;
      return _Mapping(_LineRangeMapping(
        _lineRange(m['original'] as List<Object?>),
        _lineRange(m['modified'] as List<Object?>),
        _innerChanges(m['inner']),
        'mapping${entry.key}',
      ));
    }).toList(),
    (config['movedTexts'] as List<Object?>? ?? <Object?>[]).map((Object? spec) {
      final Map<String, dynamic> m = spec as Map<String, dynamic>;
      return _MovedText(
        _lineRange(m['original'] as List<Object?>),
        _lineRange(m['modified'] as List<Object?>),
        'moved',
      );
    }).toList(),
  );

  final Object? activeIndex = config['activeMovedText'];
  final _MovedText? activeMovedText = activeIndex == null
      ? null
      : diff.movedTexts[activeIndex as int];

  final Object? compareSpec = config['movedTextToCompare'];
  final _MovedTextToCompare? compare = compareSpec == null
      ? null
      : _MovedTextToCompare(
          ((compareSpec as Map<String, dynamic>)['changes'] as List<Object?>)
              .map((Object? spec) {
            final Map<String, dynamic> c = spec as Map<String, dynamic>;
            return _DetailedChange(
              _lineRange(c['original'] as List<Object?>),
              _lineRange(c['modified'] as List<Object?>),
              _innerChanges(c['inner']),
            );
          }).toList(),
        );

  final String? deletedText = config['deletedText'] as String?;
  final _DiffViewModel diffModel = _DiffViewModel(
    observableValue<_Diff?>(null, config['hasDiff'] == true ? diff : null),
    observableValue<_MovedTextToCompare?>(null, compare),
    observableValue<_MovedText?>(null, activeMovedText),
    _Model(_TextModel(deletedText)),
  );
  final IObservable<_DiffViewModel?> diffModelObs =
      observableValue<_DiffViewModel?>(
          null, config['hasModel'] == false ? null : diffModel);
  final _Options options = _Options(
    observableValue<bool>(null, config['renderIndicators'] == true),
    observableValue<bool>(null, config['showEmptyDecorations'] == true),
    observableValue<bool>(null, config['useTrueInlineDiffRendering'] == true),
  );

  final DiffEditorDecorations instance = DiffEditorDecorations(
    _Editors('originalEditor', 'modifiedEditor'),
    diffModelObs,
    options,
    <String, Object?>{'label': 'widget'},
  );

  final List<Object?> snapshots = <Object?>[];
  void snap(String label) {
    _inlineCalls.clear();
    _getValueCalls.clear();
    final List<Object?> originalDecorations = _applyObservables[0].get();
    final List<Object?> modifiedDecorations = _applyObservables[1].get();
    snapshots.add(<String, Object?>{
      'label': label,
      'originalDecorations': originalDecorations.map(_stable).toList(),
      'modifiedDecorations': modifiedDecorations.map(_stable).toList(),
      'inlineCalls': _inlineCalls.map(_stable).toList(),
      'getValueCalls': _getValueCalls.map(_stable).toList(),
    });
  }

  snap('init');
  for (final Object? spec in config['steps'] as List<Object?>? ?? <Object?>[]) {
    final Map<String, dynamic> step = spec as Map<String, dynamic>;
    if (step.containsKey('renderIndicators')) {
      (options.renderIndicators as _Obs<bool>).set(step['renderIndicators'] as bool);
    }
    if (step.containsKey('showEmptyDecorations')) {
      (options.showEmptyDecorations as _Obs<bool>)
          .set(step['showEmptyDecorations'] as bool);
    }
    if (step.containsKey('useTrueInlineDiffRendering')) {
      (options.useTrueInlineDiffRendering as _Obs<bool>)
          .set(step['useTrueInlineDiffRendering'] as bool);
    }
    if (step.containsKey('inlineAllowed')) {
      _inlineAllowed = step['inlineAllowed'] as bool;
    }
    if (step.containsKey('hasDiff')) {
      (diffModel.diff as _Obs<_Diff?>)
          .set(step['hasDiff'] == true ? diff : null);
    }
    snap(step['label'] as String);
  }

  final int registrations = instance._store.items.length;
  instance.dispose();
  return <String, Object?>{
    'snapshots': snapshots,
    'registrations': registrations,
    'applyCalls': _applyCalls.map(_stable).toList(),
    'disposeCalls': _disposeCalls.map(_stable).toList(),
  };
}
