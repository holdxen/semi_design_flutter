// 1:1 port of
// vscode/src/vs/editor/browser/widget/diff_editor/components/diffEditorSash.ts
//
// File-local carriers reproduce the observable (including derivedWithSetter),
// autorun, event/emitter/disposable, sash, diff editor option and dimension
// boundaries; replay configurators let the harness drive those boundaries and
// read the recorded layouts, states and boundary-sash assignments.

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

abstract class ISettableObservable<T> implements IObservable<T> {
  void set(T value, [Object? tx]);
}

final List<_Derived<Object?>> _deriveds = <_Derived<Object?>>[];
final List<_Autorun> _autoruns = <_Autorun>[];

void _resetReactivity() {
  _deriveds.clear();
  _autoruns.clear();
}

void _invalidateDependents(_Node node) {
  for (final _Derived<Object?> d in _deriveds) {
    if (d.deps.contains(node) && !d.isDirty) {
      d.invalidate();
      _invalidateDependents(d);
    }
  }
}

bool _sameValue(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is num && b is num) return a == b;
  if (a is String && b is String) return a == b;
  if (a is bool && b is bool) return a == b;
  return false;
}

class _Obs<T> implements ISettableObservable<T> {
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

  @override
  void set(T value, [Object? tx]) {
    if (_sameValue(value, _value)) return;
    _value = value;
    _version++;
    _invalidateDependents(this);
    _flush();
  }

  @override
  IObservable<R> map<R>(R Function(T value, _Reader reader) fn) =>
      _Derived<R>((reader) => fn(read(reader), reader));
}

class _Derived<T> implements IObservable<T> {
  _Derived(this._compute, [this._equalsFn]) {
    _deriveds.add(this);
  }

  final T Function(_Reader reader) _compute;
  final bool Function(T a, T b)? _equalsFn;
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
      final T next = _compute(reader);
      final bool Function(T a, T b)? equalsFn = _equalsFn;
      final bool equal =
          equalsFn != null && _cache != null && equalsFn(_cache as T, next);
      _cache = next;
      if (!equal) _version++;
      deps
        ..clear()
        ..addAll(reader.deps);
      _dirty = false;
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

class _DerivedSettable<T> extends _Derived<T>
    implements ISettableObservable<T> {
  _DerivedSettable(super.compute, this._setter);

  final void Function(T value, Object? tx) _setter;

  @override
  void set(T value, [Object? tx]) => _setter(value, tx);
}

IObservable<T> observableValue<T>(Object? owner, T value) => _Obs<T>(value);

ISettableObservable<T> derivedWithSetter<T>(
  Object? owner,
  T Function(_Reader reader) compute,
  void Function(T value, Object? tx) setter,
) =>
    _DerivedSettable<T>(compute, setter);

// ---------------------------------------------------------------------------
// event / emitter / disposable carrier
// ---------------------------------------------------------------------------

typedef _EventListener = void Function(Object? event);

class _Event {
  final List<_EventListener> _listeners = <_EventListener>[];

  _IDisposable call(_EventListener listener) {
    _listeners.add(listener);
    return _Disposable(() {
      final int index = _listeners.indexOf(listener);
      if (index >= 0) _listeners.removeAt(index);
    });
  }

  void fire([Object? event]) {
    for (final _EventListener listener in _listeners.toList()) {
      listener(event);
    }
  }
}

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

  T _register<T extends _IDisposable>(T value) {
    _store.add(value);
    return value;
  }

  void dispose() => _store.dispose();
}

class _Autorun implements _IDisposable {
  _Autorun(this.fn) {
    _autoruns.add(this);
    _run();
  }

  final void Function(_Reader reader) fn;
  final Set<_Node> deps = <_Node>{};
  final Map<_Node, int> seen = <_Node, int>{};
  bool disposed = false;

  @override
  void dispose() => disposed = true;

  void _run() {
    final _Reader reader = _Reader();
    fn(reader);
    deps
      ..clear()
      ..addAll(reader.deps);
    seen.clear();
    for (final _Node dep in deps) {
      seen[dep] = dep.version;
    }
  }
}

_Autorun autorun(void Function(_Reader reader) fn) => _Autorun(fn);

void _flush() {
  for (final _Autorun a in _autoruns.toList()) {
    if (a.disposed) continue;
    bool dirty = false;
    for (final _Node dep in a.deps) {
      dep.rawValue;
      if (dep.version > (a.seen[dep] ?? 0)) {
        dirty = true;
        break;
      }
    }
    if (dirty) a._run();
  }
}

// ---------------------------------------------------------------------------
// sash / options / dimension carriers
// ---------------------------------------------------------------------------

class SashState {
  static const String Disabled = 'Disabled';
  static const String AtMinimum = 'AtMinimum';
  static const String AtMaximum = 'AtMaximum';
  static const String Enabled = 'Enabled';
}

class Orientation {
  static const String VERTICAL = 'VERTICAL';
  static const String HORIZONTAL = 'HORIZONTAL';
}

class ISashEvent {
  const ISashEvent(this.startX, this.currentX);

  final num startX;
  final num currentX;
}

class _DomNode {
  const _DomNode(this.label);

  final String label;
}

class Sash implements _IDisposable {
  Sash(_DomNode domNode, this._layoutProvider, this.options)
      : _label = domNode.label {
    _state = SashState.Enabled;
    _replayState.sashCreates.add(<String, Object?>{
      'domNode': _label,
      'orientation': options!.orientation,
      'top': _layoutProvider!.getVerticalSashTop(this),
      'left': _layoutProvider.getVerticalSashLeft(this),
      'height': _layoutProvider.getVerticalSashHeight(this),
    });
  }

  Sash.label(String label)
      : _label = label,
        _layoutProvider = null,
        options = null;

  final String _label;
  final SashLayoutProvider? _layoutProvider;
  final SashOptions? options;

  final _Event onDidStart = _Event();
  final _Event onDidChange = _Event();
  final _Event onDidEnd = _Event();
  final _Event onDidReset = _Event();

  String _state = SashState.Enabled;
  Sash? _orthogonalEndSash;

  String get state => _state;

  set state(String value) {
    if (_state == value) return;
    _state = value;
    _replayState.stateChanges.add(value);
  }

  Sash? get orthogonalEndSash => _orthogonalEndSash;

  set orthogonalEndSash(Sash? value) {
    if (identical(_orthogonalEndSash, value)) return;
    _orthogonalEndSash = value;
    _replayState.orthogonalAssignments.add(value?._label);
  }

  void layout() {
    final SashLayoutProvider provider = _layoutProvider!;
    _replayState.layouts.add(<String, Object?>{
      'top': provider.getVerticalSashTop(this),
      'left': provider.getVerticalSashLeft(this),
      'height': provider.getVerticalSashHeight(this),
    });
  }

  @override
  void dispose() {}
}

class SashLayoutProvider {
  const SashLayoutProvider({
    required this.getVerticalSashTop,
    required this.getVerticalSashLeft,
    required this.getVerticalSashHeight,
  });

  final num Function(Sash sash) getVerticalSashTop;
  final num Function(Sash sash) getVerticalSashLeft;
  final num Function(Sash sash) getVerticalSashHeight;
}

class SashOptions {
  const SashOptions({required this.orientation});

  final String orientation;
}

class IBoundarySashes {
  IBoundarySashes({this.top, this.right, this.bottom, this.left});

  final Sash? top;
  final Sash? right;
  final Sash? bottom;
  final Sash? left;
}

class DiffEditorOptions {
  DiffEditorOptions({
    required this.splitViewDefaultRatio,
    required this.enableSplitViewResizing,
  });

  final IObservable<num> splitViewDefaultRatio;
  final IObservable<bool> enableSplitViewResizing;

  factory DiffEditorOptions.fromReplay(Map<String, dynamic> config) {
    return DiffEditorOptions(
      splitViewDefaultRatio: observableValue<num>(
          null, config['splitViewDefaultRatio'] ?? 0.5),
      enableSplitViewResizing:
          observableValue<bool>(null, config['enableSplitViewResizing'] != false),
    );
  }
}

class Dimensions {
  Dimensions({required this.height, required this.width});

  final IObservable<num> height;
  final IObservable<num> width;

  factory Dimensions.fromReplay(Map<String, dynamic> config) {
    return Dimensions(
      height: observableValue<num>(null, config['height'] ?? 200),
      width: observableValue<num>(null, config['width'] ?? 300),
    );
  }
}

// ---------------------------------------------------------------------------
// ported classes
// ---------------------------------------------------------------------------

class SashLayout {
  SashLayout(this._options, this.dimensions) {
    sashLeft = derivedWithSetter<num>(
      this,
      (reader) {
        final num ratio = reader.read(_sashRatio) ??
            reader.read(_options.splitViewDefaultRatio);
        return _computeSashLeft(ratio, reader);
      },
      (value, tx) {
        final num contentWidth = dimensions.width.get();
        (_sashRatio as _Obs<num?>).set(value / contentWidth, tx);
      },
    );
  }

  late final ISettableObservable<num> sashLeft;

  final IObservable<num?> _sashRatio = observableValue<num?>(null, null);
  final DiffEditorOptions _options;
  final Dimensions dimensions;

  void resetSash() {
    (_sashRatio as _Obs<num?>).set(null, null);
  }

  num _computeSashLeft(num desiredRatio, _Reader? reader) {
    final num contentWidth = dimensions.width.read(reader!);
    final int midPoint =
        (_options.splitViewDefaultRatio.read(reader) * contentWidth).floor();
    final int sashLeft = _options.enableSplitViewResizing.read(reader)
        ? (desiredRatio * contentWidth).floor()
        : midPoint;

    const int minimumEditorWidth = 100;
    if (contentWidth <= minimumEditorWidth * 2) {
      return midPoint;
    }
    if (sashLeft < minimumEditorWidth) {
      return minimumEditorWidth;
    }
    if (sashLeft > contentWidth - minimumEditorWidth) {
      return contentWidth - minimumEditorWidth;
    }
    return sashLeft;
  }
}

class DiffEditorSash extends Disposable {
  DiffEditorSash(
    this._domNode,
    this._dimensions,
    this._enabled,
    this._boundarySashes,
    this.sashLeft,
    this._resetSash,
  ) {
    _sash = _register(Sash(
      _domNode,
      SashLayoutProvider(
        getVerticalSashTop: (_) => 0,
        getVerticalSashLeft: (_) => sashLeft.get(),
        getVerticalSashHeight: (_) => _dimensions.height.get(),
      ),
      const SashOptions(orientation: Orientation.VERTICAL),
    ));

    _register(_sash.onDidStart((_) {
      _startSashPosition = sashLeft.get();
    }));
    _register(_sash.onDidChange((Object? e) {
      final ISashEvent event = e as ISashEvent;
      sashLeft.set(_startSashPosition! + (event.currentX - event.startX), null);
    }));
    _register(_sash.onDidEnd((_) => _sash.layout()));
    _register(_sash.onDidReset((_) => _resetSash()));

    _register(autorun((reader) {
      final IBoundarySashes? sashes = reader.read(_boundarySashes);
      if (sashes != null) {
        _sash.orthogonalEndSash = sashes.bottom;
      }
    }));

    _register(autorun((reader) {
      final bool enabled = reader.read(_enabled);
      _sash.state = enabled ? SashState.Enabled : SashState.Disabled;
      reader.read(sashLeft);
      reader.read(_dimensions.height);
      _sash.layout();
    }));
  }

  final _DomNode _domNode;
  final Dimensions _dimensions;
  final IObservable<bool> _enabled;
  final IObservable<IBoundarySashes?> _boundarySashes;
  final ISettableObservable<num> sashLeft;
  final void Function() _resetSash;

  late final Sash _sash;
  num? _startSashPosition;
}

// ---------------------------------------------------------------------------
// replay configurators
// ---------------------------------------------------------------------------

class _ReplayState {
  final List<Object?> sashCreates = <Object?>[];
  final List<Object?> layouts = <Object?>[];
  final List<Object?> stateChanges = <Object?>[];
  final List<Object?> orthogonalAssignments = <Object?>[];
}

_ReplayState _replayState = _ReplayState();

IBoundarySashes? _mkBoundarySashes(Object? label) {
  if (label == null) return null;
  return IBoundarySashes(bottom: Sash.label(label as String));
}

Map<String, Object?> _snapshot(
    SashLayout layout, DiffEditorSash instance, String label) {
  final num? ratio = layout._sashRatio.get();
  final Map<String, Object?> current = <String, Object?>{
    'label': label,
    'sashLeft': layout.sashLeft.get(),
    'sashRatio': ratio,
    'sashState': instance._sash.state,
    'orthogonalEndSash': instance._sash.orthogonalEndSash?._label,
    'sashCreates': _replayState.sashCreates.toList(),
    'layouts': _replayState.layouts.toList(),
    'stateChanges': _replayState.stateChanges.toList(),
    'orthogonalAssignments': _replayState.orthogonalAssignments.toList(),
  };
  _replayState.sashCreates.clear();
  _replayState.layouts.clear();
  _replayState.stateChanges.clear();
  _replayState.orthogonalAssignments.clear();
  return current;
}

void _applyStep(
  Map<String, dynamic> step,
  DiffEditorOptions options,
  Dimensions dimensions,
  IObservable<bool> enabled,
  IObservable<IBoundarySashes?> boundarySashes,
  SashLayout layout,
  DiffEditorSash instance,
) {
  if (step.containsKey('setRatio')) {
    (options.splitViewDefaultRatio as _Obs<num>).set(step['setRatio'] as num);
  }
  if (step.containsKey('setEnableResizing')) {
    (options.enableSplitViewResizing as _Obs<bool>)
        .set(step['setEnableResizing'] as bool);
  }
  if (step.containsKey('setWidth')) {
    (dimensions.width as _Obs<num>).set(step['setWidth'] as num);
  }
  if (step.containsKey('setHeight')) {
    (dimensions.height as _Obs<num>).set(step['setHeight'] as num);
  }
  if (step.containsKey('setEnabled')) {
    (enabled as _Obs<bool>).set(step['setEnabled'] as bool);
  }
  if (step.containsKey('setBoundarySashes')) {
    (boundarySashes as _Obs<IBoundarySashes?>)
        .set(_mkBoundarySashes(step['setBoundarySashes']));
  }
  if (step.containsKey('setSashLeft')) {
    layout.sashLeft.set(step['setSashLeft'] as num, null);
  }
  if (step.containsKey('reset')) {
    layout.resetSash();
  }
  if (step.containsKey('start')) {
    final num start = step['start'] as num;
    instance._sash.onDidStart.fire(ISashEvent(start, start));
  }
  if (step.containsKey('change')) {
    final Map<String, dynamic> spec = (step['change'] as Map).cast<String, dynamic>();
    instance._sash.onDidChange.fire(
        ISashEvent(spec['startX'] as num, spec['currentX'] as num));
  }
  if (step.containsKey('end')) {
    instance._sash.onDidEnd.fire();
  }
  if (step.containsKey('sashReset')) {
    instance._sash.onDidReset.fire();
  }
}

Map<String, Object?> replayScenario(
    String category, Map<String, dynamic> config) {
  _resetReactivity();
  _replayState = _ReplayState();
  switch (category) {
    case 'meta':
      return <String, Object?>{
        'exports': <Object?>['DiffEditorSash', 'SashLayout'],
      };
    case 'scenario':
      return _runScenario(config);
    default:
      throw StateError('unknown category $category');
  }
}

Map<String, Object?> _runScenario(Map<String, dynamic> config) {
  final DiffEditorOptions options = DiffEditorOptions.fromReplay(config);
  final Dimensions dimensions = Dimensions.fromReplay(config);
  final SashLayout layout = SashLayout(options, dimensions);
  final _DomNode domNode = _DomNode(config['domNode'] as String? ?? 'domNode');
  final IObservable<bool> enabled =
      observableValue<bool>(null, config['enabled'] != false);
  final IObservable<IBoundarySashes?> boundarySashes =
      observableValue<IBoundarySashes?>(
          null, _mkBoundarySashes(config['boundarySashes']));

  final DiffEditorSash instance = DiffEditorSash(
    domNode,
    dimensions,
    enabled,
    boundarySashes,
    layout.sashLeft,
    layout.resetSash,
  );

  final List<Object?> snapshots = <Object?>[
    _snapshot(layout, instance, 'init'),
  ];
  for (final Object? rawStep in config['steps'] as List<Object?>? ?? <Object?>[]) {
    final Map<String, dynamic> step = (rawStep as Map).cast<String, dynamic>();
    _applyStep(step, options, dimensions, enabled, boundarySashes, layout,
        instance);
    snapshots.add(_snapshot(layout, instance, step['label'] as String));
  }

  final int registrations = instance._store.items.length;
  instance.dispose();
  return <String, Object?>{
    'snapshots': snapshots,
    'registrations': registrations,
    'disposed': instance._store.items.isEmpty,
  };
}
