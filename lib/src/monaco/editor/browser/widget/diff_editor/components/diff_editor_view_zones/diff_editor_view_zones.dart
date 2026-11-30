// 1:1 port of
// vscode/src/vs/editor/browser/widget/diff_editor/components/diff_editor_view_zones/diffEditorViewZones.ts
//
// File-local carriers reproduce the observable/derived/autorun, scheduler, dom,
// codicon/theme, font, editor/model, diff view model, renderLines/margin and
// service boundaries; replay configurators let the harness drive those
// boundaries and read the recorded zones, paddings, scroll sync and traces.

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
  late final _DisposableStore store;

  T read<T>(IObservable<T> observable) {
    deps.add(observable);
    return observable.get();
  }
}

abstract class IObservable<T> implements _Node {
  T get();
  T read(_Reader? reader);
  IObservable<R> map<R>(R Function(T value, _Reader reader) fn);
}

abstract class _ISettableObservable<T> implements IObservable<T> {
  void set(T value, [Object? tx]);
}

final List<_Derived<Object?>> _deriveds = <_Derived<Object?>>[];
final List<_Autorun> _autoruns = <_Autorun>[];
final Map<_Node, Map<String, Object?>> _changes =
    <_Node, Map<String, Object?>>{};

void _resetReactivity() {
  _deriveds.clear();
  _autoruns.clear();
  _changes.clear();
}

class _DisposableStore implements _IDisposable {
  final List<_IDisposable> items = <_IDisposable>[];

  _IDisposable add(_IDisposable value) {
    items.add(value);
    return value;
  }

  void clear() {
    for (final _IDisposable item in items) {
      item.dispose();
    }
    items.clear();
  }

  @override
  void dispose() => clear();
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

class _Obs<T> implements _ISettableObservable<T> {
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
  T read(_Reader? reader) {
    reader?.deps.add(this);
    return _value;
  }

  @override
  void set(T value, [Object? tx]) {
    if (_sameValue(value, _value)) return;
    _value = value;
    _version++;
    _invalidateDependents(this);
    _changes[this] = <String, Object?>{};
    _flush();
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
  _DisposableStore? _store;

  @override
  int get version => _version;

  @override
  Object? get rawValue => _cache;

  bool get isDirty => _dirty;

  @override
  T get() {
    if (_dirty) {
      _store?.dispose();
      final _Reader reader = _Reader();
      reader.store = _DisposableStore();
      final T next = _compute(reader);
      _store = reader.store;
      _cache = next;
      _version++;
      deps
        ..clear()
        ..addAll(reader.deps);
      _dirty = false;
    }
    return _cache as T;
  }

  @override
  T read(_Reader? reader) {
    reader?.deps.add(this);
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

IObservable<T> derived<T>(Object ownerOrCompute,
        [T Function(_Reader reader)? compute]) =>
    _Derived<T>(compute ?? ownerOrCompute as T Function(_Reader reader));

IObservable<T> observableFromEvent<T>(Object first,
    [Object? second, T Function()? third]) {
  final Object event = third != null ? second! : first;
  final T Function() getValue = (third ?? second as T Function());
  final _Obs<T> obs = _Obs<T>(getValue());
  // ignore: avoid_dynamic_calls
  (event as dynamic)((Object? _) => obs.set(getValue()));
  return obs;
}

// ---------------------------------------------------------------------------
// event / emitter / disposable carrier
// ---------------------------------------------------------------------------

typedef _EventListener = void Function(Object? event);

class _Event {
  _Event(this._state, this.label);

  final _ReplayState _state;
  final String label;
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
      final Object? trace = event == null
          ? null
          : event is _ConfigEvent
              ? <String, Object?>{}
              : _stable(event);
      _state.listenersFired.add(<Object?>[label, trace]);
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

class Disposable {
  final _DisposableStore _store = _DisposableStore();

  T _register<T extends _IDisposable>(T value) {
    _store.add(value);
    return value;
  }

  void dispose() => _store.dispose();
}

class _ConfigEvent {
  const _ConfigEvent(this.changed);

  final Set<String> changed;

  bool hasChanged(String option) => changed.contains(option);
}

class _RunOnceScheduler implements _IDisposable {
  _RunOnceScheduler(this._fn, this.delay, _ReplayState state)
      : _id = state.schedulers.length {
    state.schedulers.add(<Object?>[_id, delay]);
    _state = state;
  }

  final void Function() _fn;
  final int delay;
  final int _id;
  late final _ReplayState _state;

  void schedule() {
    _state.scheduled.add(_id);
    _state.schedulerQueue.add(_fn);
  }

  @override
  void dispose() => _state.schedulerDisposals.add(_id);
}

class _Autorun implements _IDisposable {
  _Autorun(this.fn) {
    _autoruns.add(this);
    _run();
  }

  final void Function(_Reader reader) fn;
  Set<_Node> deps = <_Node>{};
  final Map<_Node, int> seen = <_Node, int>{};
  bool disposed = false;

  @override
  void dispose() => disposed = true;

  void _run() {
    final _Reader reader = _Reader();
    fn(reader);
    deps = reader.deps;
    seen.clear();
    for (final _Node dep in deps) {
      seen[dep] = dep.version;
    }
  }
}

_Autorun autorun(void Function(_Reader reader) fn) => _Autorun(fn);

bool _flushing = false;

void _flush() {
  if (_flushing) return;
  _flushing = true;
  try {
    for (int pass = 0; pass < 10; pass++) {
      bool ran = false;
      for (final _Autorun a in _autoruns) {
        if (a.disposed) continue;
        bool dirty = false;
        for (final _Node dep in a.deps) {
          dep.rawValue;
          if (dep.version > (a.seen[dep] ?? 0)) {
            dirty = true;
            break;
          }
        }
        if (dirty) {
          a._run();
          ran = true;
        }
      }
      if (!ran) break;
    }
    _changes.clear();
  } finally {
    _flushing = false;
  }
}

// ---------------------------------------------------------------------------
// dom / value carriers
// ---------------------------------------------------------------------------

class _DomElement {
  _DomElement(this.label, this._state);

  final String label;
  final _ReplayState _state;
  String _className = '';

  set className(String value) {
    _className = value;
    _state.classNames.add(<Object?>[label, value]);
  }

  String get className => _className;

  void addClass(String name) => _state.classAdds.add(<Object?>[label, name]);

  void setAttribute(String name, String value) =>
      _state.attributes.add(<Object?>[label, name, value]);

  void appendChild(_DomElement child) =>
      _state.appends.add(<Object?>[label, child.label]);
}

class _DomFactory {
  _DomFactory(this._state);

  final _ReplayState _state;

  _DomElement createElement(String tag) {
    final _DomElement element =
        _DomElement('el${_state.elementCounter++}', _state);
    _state.domCreates.add(<Object?>[element.label, tag]);
    return element;
  }

  _DomElement dollar(String tag, Object? attrs, List<_DomElement> children) {
    final _DomElement element = createElement(tag);
    _state.dollarCalls.add(<Object?>[element.label, tag]);
    for (final _DomElement child in children) {
      element.appendChild(child);
    }
    return element;
  }

  _IDisposable addListener(
      _DomElement node, String type, void Function(Object? event) listener) {
    final _ListenerRecord record =
        _ListenerRecord(node.label, type, listener, _state);
    _state.listeners.add(record);
    _state.listenersAdded.add(<Object?>[node.label, type]);
    return _Disposable(() {
      if (!record.active) return;
      record.active = false;
      _state.listenersRemoved.add(<Object?>[node.label, type]);
    });
  }
}

class _ListenerRecord {
  _ListenerRecord(this.target, this.type, this.listener, this._state);

  final String target;
  final String type;
  final void Function(Object? event) listener;
  final _ReplayState _state;
  bool active = true;

  void fire() {
    if (!active) return;
    listener(<String, Object?>{});
    _state.listenersFired.add(<Object?>[target, type]);
  }
}

class _Labeled {
  const _Labeled(this.label);

  final String label;
}

class LineRange {
  const LineRange(this.startLineNumber, this.endLineNumberExclusive);

  final int startLineNumber;
  final int endLineNumberExclusive;

  static LineRange ofLength(int start, int length) =>
      LineRange(start, start + length);

  int get length => endLineNumberExclusive - startLineNumber;
  bool get isEmpty => length == 0;

  LineRange delta(int n) =>
      LineRange(startLineNumber + n, endLineNumberExclusive + n);

  LineRange deltaLength(int n) =>
      LineRange(startLineNumber, endLineNumberExclusive + n);

  bool contains(int line) =>
      startLineNumber <= line && line < endLineNumberExclusive;

  LineRange? intersect(LineRange? other) {
    if (other == null) return null;
    final int start =
        startLineNumber > other.startLineNumber ? startLineNumber : other.startLineNumber;
    final int end = endLineNumberExclusive < other.endLineNumberExclusive
        ? endLineNumberExclusive
        : other.endLineNumberExclusive;
    if (start >= end) return null;
    return LineRange(start, end);
  }

  List<T> mapToLineArray<T>(T Function(int line) fn) {
    final List<T> result = <T>[];
    for (int i = startLineNumber; i < endLineNumberExclusive; i++) {
      result.add(fn(i));
    }
    return result;
  }
}

class Range {
  const Range(this.startLineNumber, this.startColumn, this.endLineNumber,
      this.endColumn);

  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;

  bool get isEmpty =>
      startLineNumber == endLineNumber && startColumn == endColumn;

  Range delta([int deltaLineNumber = 0, int deltaColumn = 0]) => Range(
        startLineNumber + deltaLineNumber,
        startColumn + deltaColumn,
        endLineNumber + deltaLineNumber,
        endColumn + deltaColumn,
      );

  bool equalsRange(Range? other) =>
      other != null &&
      startLineNumber == other.startLineNumber &&
      startColumn == other.startColumn &&
      endLineNumber == other.endLineNumber &&
      endColumn == other.endColumn;
}

class Position {
  const Position(this.lineNumber, this.column);

  final int lineNumber;
  final int column;
}

class InlineDecoration {
  const InlineDecoration(this.range, this.className, this.type);

  final Range range;
  final String className;
  final InlineDecorationType type;
}

enum InlineDecorationType { Regular, Before, After }

class ArrayQueue<T> {
  ArrayQueue(List<T> items) : _items = List<T>.from(items);

  final List<T> _items;

  T? peek() => _items.isEmpty ? null : _items.first;
  T? dequeue() => _items.isEmpty ? null : _items.removeAt(0);

  List<T> takeWhile(bool Function(T value) predicate) {
    final List<T> result = <T>[];
    while (_items.isNotEmpty && predicate(_items.first)) {
      result.add(_items.removeAt(0));
    }
    return result;
  }
}

class EditorOption {
  static const String wrappingInfo = 'wrappingInfo';
  static const String lineHeight = 'lineHeight';
}

class ScrollType {
  static const int Immediate = 0;
  static const int Smooth = 1;
}

class BackgroundTokenizationState {
  static const int Completed = 3;
}

class Codicon {
  static const Map<String, Object?> arrowRight = <String, Object?>{'id': 'arrow-right'};
}

class ThemeIcon {
  static String asClassName(Map<String, Object?> icon) =>
      'codicon-${icon['id']}';
}

class RenderOptions {
  const RenderOptions._(this.fontInfo, this.lineDecorationsWidth);

  final String fontInfo;
  final int lineDecorationsWidth;

  static RenderOptions fromEditor(Object editor) {
    final _ReplayState state = _currentState;
    final String label = editor is _Labeled ? editor.label : 'undefined';
    final String fontInfo = 'font-$label';
    final Object? traceLabel = editor is _Labeled ? editor.label : null;
    final int width = label == 'original' ? 12 : 16;
    state.renderOptions.add(<Object?>[
      traceLabel,
      <String, Object?>{'fontInfo': fontInfo, 'lineDecorationsWidth': width}
    ]);
    return RenderOptions._(fontInfo, width);
  }
}

class LineSource {
  LineSource(List<Object?> tokens, List<Object?> lineBreaks,
      this.nonBasicASCII, this.rtl) {
    this.tokens = tokens
        .map((Object? t) => (t as Map<String, Object?>)['label'])
        .toList();
    this.lineBreaks = lineBreaks
        .map((Object? b) => (b as Map<String, Object?>)['count'])
        .toList();
    _currentState.lineSources.add(<String, Object?>{
      'tokens': this.tokens,
      'lineBreaks': this.lineBreaks,
      'nonBasicASCII': nonBasicASCII,
      'rtl': rtl,
    });
  }

  late final List<Object?> tokens;
  late final List<Object?> lineBreaks;
  final bool nonBasicASCII;
  final bool rtl;
}

class _RenderResult {
  const _RenderResult(this.heightInLines, this.viewLineCounts,
      this.minWidthInPx);

  final int heightInLines;
  final List<int> viewLineCounts;
  final int minWidthInPx;
}

_RenderResult renderLines(LineSource source, RenderOptions options,
    List<InlineDecoration> decorations, _DomElement domNode) {
  final List<int> counts =
      source.lineBreaks.map((Object? b) => b as int).toList();
  final _RenderResult result = _RenderResult(
      counts.length, counts, 100 + 7 * counts.length);
  _currentState.renderCalls.add(<String, Object?>{
    'source': <String, Object?>{
      'tokens': source.tokens,
      'lineBreaks': counts,
    },
    'domNode': domNode.label,
    'decorations': decorations.map(_decorationJson).toList(),
    'result': <String, Object?>{
      'heightInLines': result.heightInLines,
      'viewLineCounts': counts,
      'minWidthInPx': result.minWidthInPx,
    },
  });
  return result;
}

Map<String, Object?> _decorationJson(InlineDecoration decoration) =>
    <String, Object?>{
      'className': decoration.className,
      'range': <String, Object?>{
        'startLineNumber': decoration.range.startLineNumber,
        'startColumn': decoration.range.startColumn,
        'endLineNumber': decoration.range.endLineNumber,
        'endColumn': decoration.range.endColumn,
      },
      'type': decoration.type.index,
    };

class _InnerChange {
  const _InnerChange(this.originalRange, this.modifiedRange);

  final Range originalRange;
  final Range modifiedRange;
}

class _LineRangeMapping {
  _LineRangeMapping(this.original, this.modified, this.innerChanges);

  final LineRange original;
  final LineRange modified;
  final List<_InnerChange>? innerChanges;
}

class DiffMapping {
  DiffMapping(this.lineRangeMapping);

  final _LineRangeMapping lineRangeMapping;
}

class _DiffData {
  _DiffData(this.mappings);

  final List<DiffMapping> mappings;
}

class _MovedText {
  _MovedText(this.changes, this.lineRangeMapping);

  final List<_LineRangeMapping> changes;
  final _LineRangeMapping lineRangeMapping;
}

class _AdditionalLineHeightInfo {
  const _AdditionalLineHeightInfo(this.lineNumber, this.heightInPx);

  final int lineNumber;
  final int heightInPx;
}

class _ILineRangeAlignment {
  _ILineRangeAlignment(this.originalRange, this.modifiedRange,
      this.originalHeightInPx, this.modifiedHeightInPx, this.diff);

  final LineRange originalRange;
  final LineRange modifiedRange;
  final int originalHeightInPx;
  final int modifiedHeightInPx;
  final _LineRangeMapping? diff;
}

typedef _IObservableViewZone = Map<String, Object?>;
typedef _ZoneIdSetter = void Function(String id);

// ---------------------------------------------------------------------------
// additional carriers
// ---------------------------------------------------------------------------

IObservable<T> _animatedObservable<T>(
    _Labeled window, IObservable<T> obs, _DisposableStore store) {
  final _Obs<T> animated = _Obs<T>(obs.get());
  _currentState.animated.add(<Object?>[window.label, _stable(obs.get())]);
  _currentState.animatedTargets
      .add(_AnimatedTargetPair(obs as _Obs<Object?>, animated as _Obs<Object?>));
  return animated;
}

List<_AdditionalLineHeightInfo> _joinCombine(
  List<_AdditionalLineHeightInfo> a,
  List<_AdditionalLineHeightInfo> b,
  int Function(_AdditionalLineHeightInfo value) keyFn,
  _AdditionalLineHeightInfo Function(
          _AdditionalLineHeightInfo v1, _AdditionalLineHeightInfo v2)
      combine,
) {
  final List<_AdditionalLineHeightInfo> out =
      <_AdditionalLineHeightInfo>[];
  int i = 0;
  int j = 0;
  while (i < a.length || j < b.length) {
    if (j >= b.length || (i < a.length && keyFn(a[i]) <= keyFn(b[j]))) {
      out.add(a[i++]);
    } else if (i >= a.length || keyFn(b[j]) < keyFn(a[i])) {
      out.add(b[j++]);
    }
  }
  for (int k = 0; k + 1 < out.length; k++) {
    if (keyFn(out[k]) == keyFn(out[k + 1])) {
      out[k] = combine(out[k], out[k + 1]);
      out.removeAt(k + 1);
      k--;
    }
  }
  return out;
}

String _assertReturnsDefined(Object? value) {
  if (value == null) throw StateError('value is not defined');
  return value as String;
}

void _applyFontInfo(_DomElement node, RenderOptions fontInfo) =>
    _currentState.fontInfos.add(<Object?>[node.label, fontInfo.fontInfo]);

class _InlineDiffDeletedCodeMargin implements _IDisposable {
  _InlineDiffDeletedCodeMargin(this._getZoneId, this._marginDomNode,
      this._deletedCodeDomNode, Object editor, this._diff) {
    _currentState.marginObjects.add(this);
    _currentState.marginCreates.add(<String, Object?>{
      'marginDomNode': _marginDomNode.label,
      'deletedCodeDomNode': _deletedCodeDomNode.label,
      'editor': null,
      'diff': _stable(_diff),
    });
  }

  final String Function() _getZoneId;
  final _DomElement _marginDomNode;
  final _DomElement _deletedCodeDomNode;
  final _LineRangeMapping _diff;

  void readZoneId() =>
      _currentState.marginZoneIds.add(_getZoneId());

  @override
  void dispose() =>
      _currentState.marginDisposals.add(_marginDomNode.label);
}

// ---------------------------------------------------------------------------
// ported class
// ---------------------------------------------------------------------------

class DiffEditorViewZones extends Disposable {
  DiffEditorViewZones(
    this._targetWindow,
    this._editors,
    this._diffModel,
    this._options,
    this._diffEditorWidget,
    this._canIgnoreViewZoneUpdateEvent,
    this._origViewZonesToIgnore,
    this._modViewZonesToIgnore,
    Object clipboardService,
    Object contextMenuService,
  ) {
    _originalTopPadding = observableValue<int>(this, 0) as _Obs<int>;
    _originalScrollOffset = observableValue<int>(this, 0) as _Obs<int>;
    _originalScrollOffsetAnimated = _animatedObservable<int>(
        _targetWindow, _originalScrollOffset, _store);
    _modifiedTopPadding = observableValue<int>(this, 0) as _Obs<int>;
    _modifiedScrollOffset = observableValue<int>(this, 0) as _Obs<int>;
    _modifiedScrollOffsetAnimated = _animatedObservable<int>(
        _targetWindow, _modifiedScrollOffset, _store);

    final _Obs<int> state = observableValue<int>('invalidateAlignmentsState', 0)
        as _Obs<int>;
    final _RunOnceScheduler updateImmediately = _register(
        _RunOnceScheduler(() => state.set(state.get() + 1), 0, _currentState));

    _register(_editors.original.onDidChangeViewZones((Object? args) {
      if (!_canIgnoreViewZoneUpdateEvent()) updateImmediately.schedule();
    }));
    _register(_editors.modified.onDidChangeViewZones((Object? args) {
      if (!_canIgnoreViewZoneUpdateEvent()) updateImmediately.schedule();
    }));
    _register(_editors.original.onDidChangeConfiguration((Object? args) {
      if (args is _ConfigEvent &&
          (args.hasChanged(EditorOption.wrappingInfo) ||
              args.hasChanged(EditorOption.lineHeight))) {
        updateImmediately.schedule();
      }
    }));
    _register(_editors.modified.onDidChangeConfiguration((Object? args) {
      if (args is _ConfigEvent &&
          (args.hasChanged(EditorOption.wrappingInfo) ||
              args.hasChanged(EditorOption.lineHeight))) {
        updateImmediately.schedule();
      }
    }));

    final IObservable<IObservable<bool>?> tokenSource = _diffModel.map(
        (DiffEditorViewModel? m, _Reader reader) => m == null
            ? null
            : observableFromEvent<bool>(this, m.model.original.onDidChangeTokens,
                () => m.model.original.tokenizationState ==
                    BackgroundTokenizationState.Completed));
    final IObservable<bool?> originalModelTokenizationCompleted =
        tokenSource.map((IObservable<bool>? m, _Reader reader) =>
            m == null ? null : m.read(reader));

    final IObservable<List<_ILineRangeAlignment>?> alignments =
        derived<List<_ILineRangeAlignment>?>((_Reader reader) {
      final DiffEditorViewModel? diffModel = _diffModel.read(reader);
      final _DiffData? diff = diffModel?.diff.read(reader);
      if (diffModel == null || diff == null) return null;
      state.read(reader);
      final bool renderSideBySide = _options.renderSideBySide.read(reader);
      final bool innerHunkAlignment = renderSideBySide;
      return computeRangeAlignment(
        _editors.original,
        _editors.modified,
        diff.mappings,
        _origViewZonesToIgnore,
        _modViewZonesToIgnore,
        innerHunkAlignment,
      );
    });

    final IObservable<List<_ILineRangeAlignment>?> alignmentsSyncedMovedText =
        derived<List<_ILineRangeAlignment>?>((_Reader reader) {
      final _MovedText? syncedMovedText =
          _diffModel.read(reader)?.movedTextToCompare.read(reader);
      if (syncedMovedText == null) return null;
      state.read(reader);
      final List<DiffMapping> mappings = syncedMovedText.changes
          .map((_LineRangeMapping c) => DiffMapping(c))
          .toList();
      return computeRangeAlignment(
        _editors.original,
        _editors.modified,
        mappings,
        _origViewZonesToIgnore,
        _modViewZonesToIgnore,
        true,
      );
    });

    _DomElement createFakeLinesDiv() {
      final _DomElement r = _currentDom.createElement('div');
      r.className = 'diagonal-fill';
      return r;
    }

    final _DisposableStore alignmentViewZonesDisposables =
        _register(_DisposableStore());
    viewZones = derived<_ViewZones>(this, (_Reader reader) {
      alignmentViewZonesDisposables.clear();

      final List<_ILineRangeAlignment> alignmentsVal = alignments.read(reader) ??
          <_ILineRangeAlignment>[];

      final List<_IObservableViewZone> origViewZones =
          <_IObservableViewZone>[];
      final List<_IObservableViewZone> modViewZones =
          <_IObservableViewZone>[];

      final int modifiedTopPaddingVal = _modifiedTopPadding.read(reader);
      if (modifiedTopPaddingVal > 0) {
        modViewZones.add(<String, Object?>{
          'afterLineNumber': 0,
          'domNode': _currentDom.createElement('div'),
          'heightInPx': modifiedTopPaddingVal,
          'showInHiddenAreas': true,
          'suppressMouseDown': true,
        });
      }
      final int originalTopPaddingVal = _originalTopPadding.read(reader);
      if (originalTopPaddingVal > 0) {
        origViewZones.add(<String, Object?>{
          'afterLineNumber': 0,
          'domNode': _currentDom.createElement('div'),
          'heightInPx': originalTopPaddingVal,
          'showInHiddenAreas': true,
          'suppressMouseDown': true,
        });
      }

      final bool renderSideBySide = _options.renderSideBySide.read(reader);
      final _ILineBreaksComputerContext context = _ILineBreaksComputerContext(
        getLineContent: (int lineNumber) =>
            (_editors.original.getModel() as _TextModel).getLineContent(lineNumber),
        getLineInjectedText: (int lineNumber) => null,
      );
      final _LineBreaksComputer? deletedCodeLineBreaksComputer =
          !renderSideBySide
              ? _editors.modified.getViewModel()?.createLineBreaksComputer(context)
              : null;
      if (deletedCodeLineBreaksComputer != null) {
        final _TextModel originalModel = _editors.original.getModel() as _TextModel;
        for (final _ILineRangeAlignment a in alignmentsVal) {
          if (a.diff != null) {
            for (int i = a.originalRange.startLineNumber;
                i < a.originalRange.endLineNumberExclusive;
                i++) {
              if (i > originalModel.getLineCount()) {
                return _ViewZones(origViewZones, modViewZones);
              }
              deletedCodeLineBreaksComputer.addRequest(i, null);
            }
          }
        }
      }

      final List<Object?> lineBreakData =
          deletedCodeLineBreaksComputer?.finalize() ?? <Object?>[];
      int lineBreakDataIdx = 0;

      final int modLineHeight =
          _editors.modified.getOption(EditorOption.lineHeight) as int;

      final _MovedText? syncedMovedText =
          _diffModel.read(reader)?.movedTextToCompare.read(reader);

      final bool mightContainNonBasicASCII =
          _editors.original.getModel()?.mightContainNonBasicASCII() ?? false;
      final bool mightContainRTL =
          _editors.original.getModel()?.mightContainRTL() ?? false;
      final RenderOptions renderOptions =
          RenderOptions.fromEditor(_editors.modified);

      for (final _ILineRangeAlignment a in alignmentsVal) {
        if (a.diff != null &&
            !renderSideBySide &&
            (!_options.useTrueInlineDiffRendering.read(reader) ||
                !allowsTrueInlineDiffRendering(a.diff!))) {
          if (!a.originalRange.isEmpty) {
            originalModelTokenizationCompleted.read(reader);

            final _DomElement deletedCodeDomNode =
                _currentDom.createElement('div');
            for (final String cls in <String>[
              'view-lines',
              'line-delete',
              'line-delete-selectable',
              'monaco-mouse-cursor-text'
            ]) {
              deletedCodeDomNode.addClass(cls);
            }
            final _TextModel originalModel = _editors.original.getModel() as _TextModel;
            if (a.originalRange.endLineNumberExclusive - 1 >
                originalModel.getLineCount()) {
              return _ViewZones(origViewZones, modViewZones);
            }
            final LineSource source = LineSource(
              a.originalRange.mapToLineArray<Object?>(
                  (int l) => originalModel.getLineTokens(l)),
              a.originalRange.mapToLineArray<Object?>((_) =>
                  lineBreakData[lineBreakDataIdx++]),
              mightContainNonBasicASCII,
              mightContainRTL,
            );
            final List<InlineDecoration> decorations =
                <InlineDecoration>[];
            for (final _InnerChange i
                in a.diff!.innerChanges ?? <_InnerChange>[]) {
              decorations.add(InlineDecoration(
                i.originalRange.delta(-(a.diff!.original.startLineNumber - 1)),
                'diffDelete',
                InlineDecorationType.Regular,
              ));
            }
            final _RenderResult result =
                renderLines(source, renderOptions, decorations, deletedCodeDomNode);

            final _DomElement marginDomNode =
                _currentDom.createElement('div');
            marginDomNode.className = 'inline-deleted-margin-view-zone';
            _applyFontInfo(marginDomNode, renderOptions);

            if (_options.renderIndicators.read(reader)) {
              for (int i = 0; i < result.heightInLines; i++) {
                final _DomElement marginElement =
                    _currentDom.createElement('div');
                marginElement.className =
                    'delete-sign ${ThemeIcon.asClassName(const <String, Object?>{'id': 'remove'})}';
                marginElement.setAttribute(
                    'style',
                    'position:absolute;top:${i * modLineHeight}px;width:${renderOptions.lineDecorationsWidth}px;height:${modLineHeight}px;right:0;');
                marginDomNode.appendChild(marginElement);
              }
            }

            String? zoneId;
            alignmentViewZonesDisposables.add(
              _InlineDiffDeletedCodeMargin(
                () => _assertReturnsDefined(zoneId),
                marginDomNode,
                deletedCodeDomNode,
                _editors.modified,
                a.diff!,
              ),
            );

            for (int i = 0; i < result.viewLineCounts.length; i++) {
              final int count = result.viewLineCounts[i];
              if (count > 1) {
                origViewZones.add(<String, Object?>{
                  'afterLineNumber': a.originalRange.startLineNumber + i,
                  'domNode': createFakeLinesDiv(),
                  'heightInPx': (count - 1) * modLineHeight,
                  'showInHiddenAreas': true,
                  'suppressMouseDown': true,
                });
              }
            }

            modViewZones.add(<String, Object?>{
              'afterLineNumber': a.modifiedRange.startLineNumber - 1,
              'domNode': deletedCodeDomNode,
              'heightInPx': result.heightInLines * modLineHeight,
              'minWidthInPx': result.minWidthInPx,
              'marginDomNode': marginDomNode,
              'setZoneId': (String id) => zoneId = id,
              'showInHiddenAreas': true,
              'suppressMouseDown': false,
            });
          }

          final _DomElement gutterMarginDomNode =
              _currentDom.createElement('div');
          gutterMarginDomNode.className = 'gutter-delete';
          origViewZones.add(<String, Object?>{
            'afterLineNumber': a.originalRange.endLineNumberExclusive - 1,
            'domNode': createFakeLinesDiv(),
            'heightInPx': a.modifiedHeightInPx,
            'marginDomNode': gutterMarginDomNode,
            'showInHiddenAreas': true,
            'suppressMouseDown': true,
          });
        } else {
          final int delta = a.modifiedHeightInPx - a.originalHeightInPx;
          if (delta > 0) {
            if (syncedMovedText != null &&
                syncedMovedText.lineRangeMapping.original
                    .delta(-1)
                    .deltaLength(2)
                    .contains(a.originalRange.endLineNumberExclusive - 1)) {
              continue;
            }
            origViewZones.add(<String, Object?>{
              'afterLineNumber': a.originalRange.endLineNumberExclusive - 1,
              'domNode': createFakeLinesDiv(),
              'heightInPx': delta,
              'showInHiddenAreas': true,
              'suppressMouseDown': true,
            });
          } else {
            if (syncedMovedText != null &&
                syncedMovedText.lineRangeMapping.modified
                    .delta(-1)
                    .deltaLength(2)
                    .contains(a.modifiedRange.endLineNumberExclusive - 1)) {
              continue;
            }

            _DomElement createViewZoneMarginArrow() {
              final _DomElement arrow = _currentDom.createElement('div');
              arrow.className =
                  'arrow-revert-change ${ThemeIcon.asClassName(Codicon.arrowRight)}';
              reader.store.add(_currentDom.addListener(
                  arrow, 'mousedown', (Object? e) {}));
              reader.store.add(_currentDom.addListener(
                  arrow, 'click', (Object? e) {
                _diffEditorWidget.revert(a.diff);
              }));
              return _currentDom.dollar('div', <String, Object?>{},
                  <_DomElement>[arrow]);
            }

            _DomElement? marginDomNode;
            if (a.diff != null &&
                a.diff!.modified.isEmpty &&
                _options.shouldRenderOldRevertArrows.read(reader)) {
              marginDomNode = createViewZoneMarginArrow();
            }

            modViewZones.add(<String, Object?>{
              'afterLineNumber': a.modifiedRange.endLineNumberExclusive - 1,
              'domNode': createFakeLinesDiv(),
              'heightInPx': -delta,
              'marginDomNode': marginDomNode,
              'showInHiddenAreas': true,
              'suppressMouseDown': true,
            });
          }
        }
      }

      for (final _ILineRangeAlignment a
          in alignmentsSyncedMovedText.read(reader) ?? <_ILineRangeAlignment>[]) {
        if (syncedMovedText == null ||
            syncedMovedText.lineRangeMapping.original
                    .intersect(a.originalRange) ==
                null ||
            syncedMovedText.lineRangeMapping.modified
                    .intersect(a.modifiedRange) ==
                null) {
          continue;
        }
        final int delta = a.modifiedHeightInPx - a.originalHeightInPx;
        if (delta > 0) {
          origViewZones.add(<String, Object?>{
            'afterLineNumber': a.originalRange.endLineNumberExclusive - 1,
            'domNode': createFakeLinesDiv(),
            'heightInPx': delta,
            'showInHiddenAreas': true,
            'suppressMouseDown': true,
          });
        } else {
          modViewZones.add(<String, Object?>{
            'afterLineNumber': a.modifiedRange.endLineNumberExclusive - 1,
            'domNode': createFakeLinesDiv(),
            'heightInPx': -delta,
            'showInHiddenAreas': true,
            'suppressMouseDown': true,
          });
        }
      }

      return _ViewZones(origViewZones, modViewZones);
    });

    bool ignoreChange = false;
    _register(_editors.original.onDidScrollChange((Object? e) {
      final Map<String, Object?> event = _stringMap(e);
      if (event['scrollLeftChanged'] == true && !ignoreChange) {
        ignoreChange = true;
        _editors.modified.setScrollLeft(event['scrollLeft'] as int);
        ignoreChange = false;
      }
    }));
    _register(_editors.modified.onDidScrollChange((Object? e) {
      final Map<String, Object?> event = _stringMap(e);
      if (event['scrollLeftChanged'] == true && !ignoreChange) {
        ignoreChange = true;
        _editors.original.setScrollLeft(event['scrollLeft'] as int);
        ignoreChange = false;
      }
    }));

    _originalScrollTop = observableFromEvent<int>(
        _editors.original.onDidScrollChange,
        () => _editors.original.getScrollTop());
    _modifiedScrollTop = observableFromEvent<int>(
        _editors.modified.onDidScrollChange,
        () => _editors.modified.getScrollTop());

    _register(autorun((_Reader reader) {
      final int newScrollTopModified = reader.read(_originalScrollTop) -
          (reader.read(_originalScrollOffsetAnimated) -
              _modifiedScrollOffsetAnimated.read(reader)) -
          (_originalTopPadding.get() - reader.read(_modifiedTopPadding));
      if (newScrollTopModified != _editors.modified.getScrollTop()) {
        _editors.modified.setScrollTop(newScrollTopModified, ScrollType.Immediate);
      }
    }));

    _register(autorun((_Reader reader) {
      final int newScrollTopOriginal = reader.read(_modifiedScrollTop) -
          (reader.read(_modifiedScrollOffsetAnimated) -
              _originalScrollOffsetAnimated.read(reader)) -
          (_modifiedTopPadding.get() - reader.read(_originalTopPadding));
      if (newScrollTopOriginal != _editors.original.getScrollTop()) {
        _editors.original.setScrollTop(newScrollTopOriginal, ScrollType.Immediate);
      }
    }));

    _register(autorun((_Reader reader) {
      final _MovedText? m =
          _diffModel.read(reader)?.movedTextToCompare.read(reader);

      int deltaOrigToMod = 0;
      if (m != null) {
        final int trueTopOriginal = _editors.original.getTopForLineNumber(
                m.lineRangeMapping.original.startLineNumber, true) -
            _originalTopPadding.get();
        final int trueTopModified = _editors.modified.getTopForLineNumber(
                m.lineRangeMapping.modified.startLineNumber, true) -
            _modifiedTopPadding.get();
        deltaOrigToMod = trueTopModified - trueTopOriginal;
      }

      if (deltaOrigToMod > 0) {
        _modifiedTopPadding.set(0);
        _originalTopPadding.set(deltaOrigToMod);
      } else if (deltaOrigToMod < 0) {
        _modifiedTopPadding.set(-deltaOrigToMod);
        _originalTopPadding.set(0);
      } else {
        _currentState.timers.add(() {
          _modifiedTopPadding.set(0);
          _originalTopPadding.set(0);
        });
      }

      if (_editors.modified.hasTextFocus()) {
        _originalScrollOffset.set(_modifiedScrollOffset.get() - deltaOrigToMod);
      } else {
        _modifiedScrollOffset.set(_originalScrollOffset.get() + deltaOrigToMod);
      }
    }));
  }

  final _Labeled _targetWindow;
  final DiffEditorEditors _editors;
  final IObservable<DiffEditorViewModel?> _diffModel;
  final DiffEditorOptions _options;
  final DiffEditorWidget _diffEditorWidget;
  final bool Function() _canIgnoreViewZoneUpdateEvent;
  final Set<String> _origViewZonesToIgnore;
  final Set<String> _modViewZonesToIgnore;

  late final _Obs<int> _originalTopPadding;
  late final IObservable<int> _originalScrollTop;
  late final _Obs<int> _originalScrollOffset;
  late final IObservable<int> _originalScrollOffsetAnimated;
  late final _Obs<int> _modifiedTopPadding;
  late final IObservable<int> _modifiedScrollTop;
  late final _Obs<int> _modifiedScrollOffset;
  late final IObservable<int> _modifiedScrollOffsetAnimated;
  late final IObservable<_ViewZones> viewZones;
}

class _ViewZones {
  const _ViewZones(this.orig, this.mod);

  final List<_IObservableViewZone> orig;
  final List<_IObservableViewZone> mod;
}

List<_ILineRangeAlignment> computeRangeAlignment(
  CodeEditorWidget originalEditor,
  CodeEditorWidget modifiedEditor,
  List<DiffMapping> diffs,
  Set<String> originalEditorAlignmentViewZones,
  Set<String> modifiedEditorAlignmentViewZones,
  bool innerHunkAlignment,
) {
  final ArrayQueue<_AdditionalLineHeightInfo> originalLineHeightOverrides =
      ArrayQueue<_AdditionalLineHeightInfo>(
          getAdditionalLineHeights(originalEditor, originalEditorAlignmentViewZones));
  final ArrayQueue<_AdditionalLineHeightInfo> modifiedLineHeightOverrides =
      ArrayQueue<_AdditionalLineHeightInfo>(
          getAdditionalLineHeights(modifiedEditor, modifiedEditorAlignmentViewZones));

  final int origLineHeight =
      originalEditor.getOption(EditorOption.lineHeight) as int;
  final int modLineHeight =
      modifiedEditor.getOption(EditorOption.lineHeight) as int;

  final List<_ILineRangeAlignment> result = <_ILineRangeAlignment>[];

  int lastOriginalLineNumber = 0;
  int lastModifiedLineNumber = 0;

  void handleAlignmentsOutsideOfDiffs(
      int untilOriginalLineNumberExclusive,
      int untilModifiedLineNumberExclusive) {
    while (true) {
      _AdditionalLineHeightInfo? origNext = originalLineHeightOverrides.peek();
      _AdditionalLineHeightInfo? modNext = modifiedLineHeightOverrides.peek();
      if (origNext != null &&
          origNext.lineNumber >= untilOriginalLineNumberExclusive) {
        origNext = null;
      }
      if (modNext != null &&
          modNext.lineNumber >= untilModifiedLineNumberExclusive) {
        modNext = null;
      }
      if (origNext == null && modNext == null) break;

      final int distOrig = origNext != null
          ? origNext.lineNumber - lastOriginalLineNumber
          : 0x7fffffffffffffff;
      final int distNext = modNext != null
          ? modNext.lineNumber - lastModifiedLineNumber
          : 0x7fffffffffffffff;

      if (distOrig < distNext) {
        originalLineHeightOverrides.dequeue();
        modNext = _AdditionalLineHeightInfo(
            origNext!.lineNumber - lastOriginalLineNumber +
                lastModifiedLineNumber,
            0);
      } else if (distOrig > distNext) {
        modifiedLineHeightOverrides.dequeue();
        origNext = _AdditionalLineHeightInfo(
            modNext!.lineNumber - lastModifiedLineNumber +
                lastOriginalLineNumber,
            0);
      } else {
        originalLineHeightOverrides.dequeue();
        modifiedLineHeightOverrides.dequeue();
      }

      result.add(_ILineRangeAlignment(
        LineRange.ofLength(origNext!.lineNumber, 1),
        LineRange.ofLength(modNext!.lineNumber, 1),
        origLineHeight + origNext.heightInPx,
        modLineHeight + modNext.heightInPx,
        null,
      ));
    }
  }

  for (final DiffMapping m in diffs) {
    final _LineRangeMapping c = m.lineRangeMapping;
    handleAlignmentsOutsideOfDiffs(
        c.original.startLineNumber, c.modified.startLineNumber);

    bool first = true;
    int lastModLineNumber = c.modified.startLineNumber;
    int lastOrigLineNumber = c.original.startLineNumber;

    void emitAlignment(int origLineNumberExclusive, int modLineNumberExclusive,
        [bool forceAlignment = false]) {
      if (origLineNumberExclusive < lastOrigLineNumber ||
          modLineNumberExclusive < lastModLineNumber) {
        return;
      }
      if (first) {
        first = false;
      } else if (!forceAlignment &&
          (origLineNumberExclusive == lastOrigLineNumber ||
              modLineNumberExclusive == lastModLineNumber)) {
        return;
      }
      final LineRange originalRange =
          LineRange(lastOrigLineNumber, origLineNumberExclusive);
      final LineRange modifiedRange =
          LineRange(lastModLineNumber, modLineNumberExclusive);
      if (originalRange.isEmpty && modifiedRange.isEmpty) return;

      final int originalAdditionalHeight = originalLineHeightOverrides
          .takeWhile((_AdditionalLineHeightInfo v) =>
              v.lineNumber < origLineNumberExclusive)
          .fold<int>(0, (int p, _AdditionalLineHeightInfo c) => p + c.heightInPx);
      final int modifiedAdditionalHeight = modifiedLineHeightOverrides
          .takeWhile((_AdditionalLineHeightInfo v) =>
              v.lineNumber < modLineNumberExclusive)
          .fold<int>(0, (int p, _AdditionalLineHeightInfo c) => p + c.heightInPx);

      result.add(_ILineRangeAlignment(
        originalRange,
        modifiedRange,
        originalRange.length * origLineHeight + originalAdditionalHeight,
        modifiedRange.length * modLineHeight + modifiedAdditionalHeight,
        c,
      ));

      lastOrigLineNumber = origLineNumberExclusive;
      lastModLineNumber = modLineNumberExclusive;
    }

    if (innerHunkAlignment) {
      for (final _InnerChange i
          in c.innerChanges ?? <_InnerChange>[]) {
        if (i.originalRange.startColumn > 1 && i.modifiedRange.startColumn > 1) {
          emitAlignment(i.originalRange.startLineNumber,
              i.modifiedRange.startLineNumber);
        }
        final _TextModel originalModel = originalEditor.getModel() as _TextModel;
        final int maxColumn = i.originalRange.endLineNumber <=
                originalModel.getLineCount()
            ? originalModel.getLineMaxColumn(i.originalRange.endLineNumber)
            : 0x7fffffffffffffff;
        if (i.originalRange.endColumn < maxColumn) {
          emitAlignment(i.originalRange.endLineNumber, i.modifiedRange.endLineNumber);
        }
      }
    }

    emitAlignment(c.original.endLineNumberExclusive,
        c.modified.endLineNumberExclusive, true);

    lastOriginalLineNumber = c.original.endLineNumberExclusive;
    lastModifiedLineNumber = c.modified.endLineNumberExclusive;
  }
  handleAlignmentsOutsideOfDiffs(0x7fffffffffffffff, 0x7fffffffffffffff);

  return result;
}

List<_AdditionalLineHeightInfo> getAdditionalLineHeights(
    CodeEditorWidget editor, Set<String> viewZonesToIgnore) {
  final List<_AdditionalLineHeightInfo> viewZoneHeights =
      <_AdditionalLineHeightInfo>[];
  final List<_AdditionalLineHeightInfo> wrappingZoneHeights =
      <_AdditionalLineHeightInfo>[];

  final Object? wrapping = editor.getOption(EditorOption.wrappingInfo);
  final bool hasWrapping = wrapping is Map<String, Object?> &&
      wrapping['wrappingColumn'] != -1;
  final _CoordinatesConverter? converter = editor.getViewModel()?.coordinatesConverter;
  final int editorLineHeight = editor.getOption(EditorOption.lineHeight) as int;
  if (hasWrapping) {
    for (int i = 1; i <= (editor.getModel() as _TextModel).getLineCount(); i++) {
      final int lineCount = converter!.getModelLineViewLineCount(i);
      if (lineCount > 1) {
        wrappingZoneHeights.add(_AdditionalLineHeightInfo(
            i, editorLineHeight * (lineCount - 1)));
      }
    }
  }

  for (final _Whitespace w in editor.getWhitespaces()) {
    if (viewZonesToIgnore.contains(w.id)) continue;
    final int modelLineNumber = w.afterLineNumber == 0
        ? 0
        : converter!.convertViewPositionToModelPosition(
            Position(w.afterLineNumber, 1)).lineNumber;
    viewZoneHeights
        .add(_AdditionalLineHeightInfo(modelLineNumber, w.height));
  }

  return _joinCombine(
    viewZoneHeights,
    wrappingZoneHeights,
    (_AdditionalLineHeightInfo v) => v.lineNumber,
    (_AdditionalLineHeightInfo v1, _AdditionalLineHeightInfo v2) =>
        _AdditionalLineHeightInfo(
            v1.lineNumber, v1.heightInPx + v2.heightInPx),
  );
}

bool allowsTrueInlineDiffRendering(_LineRangeMapping mapping) {
  final List<_InnerChange>? innerChanges = mapping.innerChanges;
  if (innerChanges == null) return false;
  return innerChanges.every((_InnerChange c) =>
      (rangeIsSingleLine(c.modifiedRange) &&
          rangeIsSingleLine(c.originalRange)) ||
      c.originalRange.equalsRange(const Range(1, 1, 1, 1)));
}

bool rangeIsSingleLine(Range range) =>
    range.startLineNumber == range.endLineNumber;

// ---------------------------------------------------------------------------
// replay configurators
// ---------------------------------------------------------------------------

class _Whitespace {
  const _Whitespace(this.id, this.afterLineNumber, this.height);

  final String id;
  final int afterLineNumber;
  final int height;
}

class _CoordinatesConverter {
  _CoordinatesConverter(this._spec);

  final Map<String, Object?> _spec;

  int getModelLineViewLineCount(int line) {
    final Object? value = _spec['viewLineCounts'] is Map
        ? (_spec['viewLineCounts'] as Map)[line]
        : null;
    return value is int ? value : 1;
  }

  Position convertViewPositionToModelPosition(Position position) {
    final Object? map = _spec['viewToModel'];
    final Object? value = map is Map ? map[position.lineNumber] : null;
    return Position(value is int ? value : position.lineNumber, position.column);
  }
}

class _LineBreaksComputer {
  _LineBreaksComputer(this._state, this._label, this._converter);

  final _ReplayState _state;
  final String _label;
  final _CoordinatesConverter _converter;
  final List<int> _lines = <int>[];

  void addRequest(int line, Object? injected) {
    _state.lineBreakRequests
        .add(<Object?>[_label, line, injected]);
    _lines.add(line);
  }

  List<Object?> finalize() {
    final List<Object?> result = _lines.map((int line) {
      return <String, Object?>{
        'lineNumber': line,
        'count': _converter.getModelLineViewLineCount(line),
      };
    }).toList();
    _state.lineBreakFinals.add(<Object?>[_label, _stable(result)]);
    return result;
  }
}

class _TextModel {
  _TextModel(_ReplayState state, this.label, this._spec)
      : onDidChangeTokens = _Event(state, '$label-tokens'),
        tokenizationState = _spec['tokenizationCompleted'] == true ? 3 : 0;

  final String label;
  final Map<String, Object?> _spec;
  final _Event onDidChangeTokens;
  int tokenizationState;

  int getLineCount() => _intOf(_spec['lineCount'], 12);

  int getLineMaxColumn(int line) {
    final Object? map = _spec['maxColumns'];
    final Object? value = map is Map ? map[line] : null;
    return value is int ? value : 1000;
  }

  String getLineContent(int line) => 'line-$label-$line';

  bool mightContainNonBasicASCII() => _spec['nonBasicASCII'] == true;

  bool mightContainRTL() => _spec['rtl'] == true;

  Object? getLineTokens(int line) =>
      <String, Object?>{'label': 'tokens-$label-$line'};
}

class _ViewModel {
  _ViewModel(Map<String, Object?> spec, this.label)
      : coordinatesConverter = _CoordinatesConverter(spec);

  final String label;
  final _CoordinatesConverter coordinatesConverter;

  _LineBreaksComputer createLineBreaksComputer(
      _ILineBreaksComputerContext context) =>
      _LineBreaksComputer(_currentState, label, coordinatesConverter);
}

class _ILineBreaksComputerContext {
  _ILineBreaksComputerContext({
    required this.getLineContent,
    required this.getLineInjectedText,
  });

  final String Function(int lineNumber) getLineContent;
  final Object? Function(int lineNumber) getLineInjectedText;
}

class _EditorView implements CodeEditorWidget {
  _EditorView(this._state, this._model, this._spec, this._defaults)
      : onDidChangeViewZones =
            _Event(_state, '${_spec['label']}-viewZones'),
        onDidChangeConfiguration =
            _Event(_state, '${_spec['label']}-config'),
        onDidScrollChange = _Event(_state, '${_spec['label']}-scroll'),
        _viewModel = _ViewModel(_spec, _spec['label'] as String) {
    _scrollTop = _intOf(_spec['scrollTop'], 0);
    _scrollLeft = _intOf(_spec['scrollLeft'], 0);
    _focused = _spec['focused'] == true;
    _echoScroll = _spec['echoScroll'] == true;
    _lineHeight = _intOf(_spec['lineHeight'], _intOf(_defaults['lineHeight'], 20));
    _wrappingColumn =
        _intOf(_spec['wrappingColumn'], _intOf(_defaults['wrappingColumn'], -1));
    final Object? raw = _spec['whitespaces'];
    _whitespaces = raw is List<Object?>
        ? raw
            .map((Object? w) {
              final Map<String, Object?> spec = _mapOf(w);
              return _Whitespace(spec['id'] as String,
                  _intOf(spec['afterLineNumber'], 0),
                  _intOf(spec['height'], 0));
            })
            .toList()
        : <_Whitespace>[];
    final Object? tops = _spec['tops'];
    _tops = tops is Map<String, Object?>
        ? Map<String, Object?>.from(tops)
        : <String, Object?>{};
  }

  final _ReplayState _state;
  final _TextModel _model;
  final Map<String, Object?> _spec;
  final Map<String, Object?> _defaults;
  final _ViewModel _viewModel;
  final _Event onDidChangeViewZones;
  final _Event onDidChangeConfiguration;
  final _Event onDidScrollChange;
  late int _scrollTop;
  late int _scrollLeft;
  late bool _focused;
  late bool _echoScroll;
  late int _lineHeight;
  late int _wrappingColumn;
  late List<_Whitespace> _whitespaces;
  late Map<String, Object?> _tops;

  @override
  _TextModel? getModel() => _model;

  @override
  Object getOption(String option) => option == EditorOption.lineHeight
      ? _lineHeight
      : <String, Object?>{'wrappingColumn': _wrappingColumn};

  @override
  List<_Whitespace> getWhitespaces() => _whitespaces;

  @override
  _ViewModel? getViewModel() => _viewModel;

  @override
  int getScrollTop() => _scrollTop;

  @override
  void setScrollTop(int value, [int scrollType = 0]) {
    _state.scrollSets.add(<Object?>[_spec['label'], 'top', value, scrollType]);
    _scrollTop = value;
  }

  @override
  void setScrollLeft(int value) {
    _state.scrollSets.add(<Object?>[_spec['label'], 'left', value, null]);
    _scrollLeft = value;
    if (_echoScroll) {
      onDidScrollChange.fire(<String, Object?>{
        'scrollLeftChanged': true,
        'scrollLeft': value,
        'scrollTopChanged': false,
      });
    }
  }

  @override
  bool hasTextFocus() => _focused;

  @override
  int getTopForLineNumber(int lineNumber, [bool includePadding = false]) {
    _state.topQueries.add(<Object?>[_spec['label'], lineNumber]);
    final Object? top = _tops[lineNumber.toString()];
    return top is int ? top : lineNumber * _lineHeight;
  }
}

abstract class CodeEditorWidget {
  Object? getModel();
  Object getOption(String option);
  List<_Whitespace> getWhitespaces();
  _ViewModel? getViewModel();
  int getScrollTop();
  void setScrollTop(int value, [int scrollType = 0]);
  void setScrollLeft(int value);
  bool hasTextFocus();
  int getTopForLineNumber(int lineNumber, [bool includePadding = false]);
}

class DiffEditorEditors {
  DiffEditorEditors(this.original, this.modified);

  final _EditorView original;
  final _EditorView modified;
}

class DiffEditorViewModel {
  DiffEditorViewModel(this.diff, this.movedTextToCompare, this.model);

  final IObservable<_DiffData?> diff;
  final IObservable<_MovedText?> movedTextToCompare;
  final _DiffViewModel model;
}

class _DiffViewModel {
  _DiffViewModel(this.original);

  final _TextModel original;
}

class DiffEditorWidget {
  DiffEditorWidget(this._state);

  final _ReplayState _state;

  void revert(_LineRangeMapping? diff) =>
      _state.reverts.add(_stable(diff));
}

class DiffEditorOptions {
  DiffEditorOptions({
    required this.renderSideBySide,
    required this.useTrueInlineDiffRendering,
    required this.renderIndicators,
    required this.shouldRenderOldRevertArrows,
  });

  final IObservable<bool> renderSideBySide;
  final IObservable<bool> useTrueInlineDiffRendering;
  final IObservable<bool> renderIndicators;
  final IObservable<bool> shouldRenderOldRevertArrows;
}

// ---------------------------------------------------------------------------
// replay state / serialization
// ---------------------------------------------------------------------------

class _AnimatedTargetPair {
  _AnimatedTargetPair(this.source, this.animated);

  final _Obs<Object?> source;
  final _Obs<Object?> animated;
}

class _ReplayState {
  _ReplayState() {
    _currentState = this;
  }

  int elementCounter = 0;
  final List<Object?> domCreates = <Object?>[];
  final List<Object?> classNames = <Object?>[];
  final List<Object?> classAdds = <Object?>[];
  final List<Object?> attributes = <Object?>[];
  final List<Object?> appends = <Object?>[];
  final List<Object?> dollarCalls = <Object?>[];
  final List<_ListenerRecord> listeners = <_ListenerRecord>[];
  final List<Object?> listenersAdded = <Object?>[];
  final List<Object?> listenersRemoved = <Object?>[];
  final List<Object?> listenersFired = <Object?>[];
  final List<Object?> schedulers = <Object?>[];
  final List<Object?> scheduled = <Object?>[];
  final List<void Function()> schedulerQueue = <void Function()>[];
  final List<Object?> schedulerDisposals = <Object?>[];
  final List<void Function()> timers = <void Function()>[];
  final List<Object?> scrollSets = <Object?>[];
  final List<Object?> topQueries = <Object?>[];
  final List<Object?> reverts = <Object?>[];
  final List<Object?> lineBreakRequests = <Object?>[];
  final List<Object?> lineBreakFinals = <Object?>[];
  final List<Object?> lineSources = <Object?>[];
  final List<Object?> renderOptions = <Object?>[];
  final List<Object?> renderCalls = <Object?>[];
  final List<_InlineDiffDeletedCodeMargin> marginObjects =
      <_InlineDiffDeletedCodeMargin>[];
  final List<Object?> marginCreates = <Object?>[];
  final List<Object?> marginZoneIds = <Object?>[];
  final List<Object?> marginDisposals = <Object?>[];
  final List<Object?> fontInfos = <Object?>[];
  final List<Object?> animated = <Object?>[];
  final List<_AnimatedTargetPair> animatedTargets =
      <_AnimatedTargetPair>[];
}

late _ReplayState _currentState;
late _DomFactory _currentDom;

Object? _stable(Object? value) {
  if (value == null || value is num || value is String || value is bool) {
    return value;
  }
  if (value is LineRange) {
    return <String, Object?>{
      'startLineNumber': value.startLineNumber,
      'endLineNumberExclusive': value.endLineNumberExclusive,
    };
  }
  if (value is Range) {
    return <String, Object?>{
      'startLineNumber': value.startLineNumber,
      'startColumn': value.startColumn,
      'endLineNumber': value.endLineNumber,
      'endColumn': value.endColumn,
    };
  }
  if (value is _DomElement) return value.label;
  if (value is _InnerChange) {
    return <String, Object?>{
      'originalRange': _stable(value.originalRange),
      'modifiedRange': _stable(value.modifiedRange),
    };
  }
  if (value is _LineRangeMapping) {
    return <String, Object?>{
      'original': _stable(value.original),
      'modified': _stable(value.modified),
      'innerChanges': value.innerChanges == null
          ? null
          : value.innerChanges!.map(_stable).toList(),
    };
  }
  if (value is _MovedText) {
    return <String, Object?>{
      'changes': value.changes.map(_stable).toList(),
      'lineRangeMapping': _stable(value.lineRangeMapping),
    };
  }
  if (value is _DiffData) {
    return <String, Object?>{
      'mappings': value.mappings
          .map((DiffMapping m) => <String, Object?>{
                'lineRangeMapping': _stable(m.lineRangeMapping)
              })
          .toList(),
    };
  }
  if (value is _ILineRangeAlignment) {
    return <String, Object?>{
      'originalRange': _stable(value.originalRange),
      'modifiedRange': _stable(value.modifiedRange),
      'originalHeightInPx': value.originalHeightInPx,
      'modifiedHeightInPx': value.modifiedHeightInPx,
      'diff': _stable(value.diff),
    };
  }
  if (value is List<Object?>) return value.map(_stable).toList();
  if (value is Map<String, Object?>) {
    final List<String> keys = value.keys.toList()..sort();
    final Map<String, Object?> out = <String, Object?>{};
    for (final String key in keys) {
      if (key.startsWith('_')) continue;
      out[key] = _stable(value[key]);
    }
    return out;
  }
  if (value is Map) return _stable(value.cast<String, Object?>());
  return value;
}

Map<String, Object?> _stringMap(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return value.cast<String, Object?>();
  return <String, Object?>{};
}

int _intOf(Object? value, int fallback) =>
    value is int ? value : value is num ? value.toInt() : fallback;

Map<String, Object?> _mapOf(Object? value) =>
    value is Map ? value.cast<String, Object?>() : <String, Object?>{};

LineRange _lr(Object? spec) {
  final List<Object?> values = (spec as List<Object?>?) ?? <Object?>[];
  return LineRange(_intOf(values[0], 0), _intOf(values[1], 0));
}

Range _rng(Object? spec) {
  final List<Object?> values = (spec as List<Object?>?) ?? <Object?>[];
  return Range(_intOf(values[0], 1), _intOf(values[1], 1),
      _intOf(values[2], 1), _intOf(values[3], 1));
}

_LineRangeMapping _mkMapping(Object? spec) {
  final Map<String, Object?> m = _mapOf(spec);
  final Object? rawInner = m['innerChanges'];
  final List<_InnerChange>? inner = rawInner == null
      ? null
      : (rawInner as List<Object?>)
          .map((Object? c) {
            final Map<String, Object?> change = _mapOf(c);
            return _InnerChange(
              _rng(change['originalRange']),
              _rng(change['modifiedRange']),
            );
          })
          .toList();
  return _LineRangeMapping(_lr(m['original']), _lr(m['modified']), inner);
}

_DiffData? _mkDiff(Object? spec) {
  if (spec == null) return null;
  final List<Object?> mappings = (spec as Map)['mappings'] as List<Object?>;
  return _DiffData(mappings
      .map((Object? m) => DiffMapping(_mkMapping(m)))
      .toList());
}

_MovedText? _mkMoved(Object? spec) {
  if (spec == null) return null;
  final Map<String, Object?> m = _mapOf(spec);
  final List<Object?> changes = (m['changes'] as List<Object?>?) ?? <Object?>[];
  final List<_LineRangeMapping> mappings = changes
      .map((Object? change) => _mkMapping(change))
      .toList();
  return _MovedText(mappings, _mkMapping(m['lineRangeMapping']));
}

_TextModel _mkModel(
    _ReplayState state, String label, Map<String, Object?> spec) {
  return _TextModel(state, label, spec);
}

_EditorView _mkEditor(_ReplayState state, String label, Object? spec,
    Map<String, Object?> defaults) {
  final Map<String, Object?> editorSpec = _mapOf(spec);
  final Map<String, Object?> withLabel = <String, Object?>{
    ...editorSpec,
    'label': label,
  };
  final int lineCount = _intOf(withLabel['lineCount'], _intOf(defaults['lineCount'], 12));
  final int lineHeight =
      _intOf(withLabel['lineHeight'], _intOf(defaults['lineHeight'], 20));
  final Map<String, Object?> modelSpec = <String, Object?>{
    ...withLabel,
    'lineCount': lineCount,
    'lineHeight': lineHeight,
  };
  final _TextModel model = _mkModel(state, label, modelSpec);
  return _EditorView(state, model, withLabel, defaults);
}

class _ScenarioContext {
  _ScenarioContext({
    required this.original,
    required this.modified,
    required this.options,
    required this.diffObs,
    required this.movedObs,
    required this.modelHolder,
    required this.widget,
    required this.canIgnore,
    required this.origIgnoreSet,
    required this.modIgnoreSet,
  });

  final _EditorView original;
  final _EditorView modified;
  final DiffEditorOptions options;
  final _Obs<_DiffData?> diffObs;
  final _Obs<_MovedText?> movedObs;
  final _Obs<DiffEditorViewModel?> modelHolder;
  final DiffEditorWidget widget;
  bool canIgnore;
  final Set<String> origIgnoreSet;
  final Set<String> modIgnoreSet;
  DiffEditorViewZones? instance;
}

Map<String, Object?> _zoneDesc(_IObservableViewZone zone) {
  Object? node(Object? key) {
    final Object? value = zone[key];
    return value is _DomElement ? value.label : value;
  }

  return <String, Object?>{
    'afterLineNumber': zone['afterLineNumber'],
    'heightInPx': zone['heightInPx'],
    'minWidthInPx': zone['minWidthInPx'],
    'domNode': node('domNode'),
    'marginDomNode': node('marginDomNode'),
    'showInHiddenAreas': zone['showInHiddenAreas'],
    'suppressMouseDown': zone['suppressMouseDown'],
  };
}

Map<String, Object?> _drainStep(_ReplayState state) {
  final List<Object?> scheduled = state.scheduled.toList();
  state.scheduled.clear();
  int fires = 0;
  while (state.schedulerQueue.isNotEmpty) {
    final void Function() fn = state.schedulerQueue.removeAt(0);
    fn();
    fires++;
  }
  final int timerFires = state.timers.length;
  final List<void Function()> timers = state.timers.toList();
  state.timers.clear();
  for (final void Function() fn in timers) {
    fn();
  }
  return <String, Object?>{
    'scheduled': scheduled,
    'fires': fires,
    'timerFires': timerFires,
  };
}

Map<String, Object?> _snapshot(
    _ReplayState state, DiffEditorViewZones instance, _ScenarioContext ctx,
    String label, Map<String, Object?> drained) {
  final _ViewZones zones = instance.viewZones.get();
  final Map<String, Object?> current = <String, Object?>{
    'label': label,
    'zones': <String, Object?>{
      'orig': zones.orig.map(_zoneDesc).toList(),
      'mod': zones.mod.map(_zoneDesc).toList(),
    },
    'scroll': <String, Object?>{
      'origTop': ctx.original.getScrollTop(),
      'modTop': ctx.modified.getScrollTop(),
      'origLeft': ctx.original._scrollLeft,
      'modLeft': ctx.modified._scrollLeft,
    },
    'scheduled': drained['scheduled'],
    'schedulerFires': drained['fires'],
    'timerFires': drained['timerFires'],
    'domCreates': state.domCreates.map(_stable).toList(),
    'classNames': state.classNames.map(_stable).toList(),
    'classAdds': state.classAdds.map(_stable).toList(),
    'attributes': state.attributes.map(_stable).toList(),
    'appends': state.appends.map(_stable).toList(),
    'dollarCalls': state.dollarCalls.map(_stable).toList(),
    'listenersAdded': state.listenersAdded.map(_stable).toList(),
    'listenersRemoved': state.listenersRemoved.map(_stable).toList(),
    'listenersFired': state.listenersFired.map(_stable).toList(),
    'scrollSets': state.scrollSets.map(_stable).toList(),
    'topQueries': state.topQueries.map(_stable).toList(),
    'reverts': state.reverts.map(_stable).toList(),
    'lineBreaks': <String, Object?>{
      'requests': state.lineBreakRequests.map(_stable).toList(),
      'finals': state.lineBreakFinals.map(_stable).toList(),
    },
    'rendering': <String, Object?>{
      'sources': state.lineSources.map(_stable).toList(),
      'options': state.renderOptions.map(_stable).toList(),
      'calls': state.renderCalls.map(_stable).toList(),
      'decorations': state.renderCalls
          .map((Object? c) => (c as Map<String, Object?>)['decorations'])
          .expand((Object? d) => (d as List<Object?>))
          .toList(),
    },
    'margins': <String, Object?>{
      'creates': state.marginCreates.map(_stable).toList(),
      'zoneIds': state.marginZoneIds.map(_stable).toList(),
      'disposals': state.marginDisposals.map(_stable).toList(),
    },
    'fontInfos': state.fontInfos.map(_stable).toList(),
    'animated': state.animated.map(_stable).toList(),
    'registrations': instance._store.items.length,
  };
  for (final List<Object?> list in <List<Object?>>[
    state.domCreates,
    state.classNames,
    state.classAdds,
    state.attributes,
    state.appends,
    state.dollarCalls,
    state.listenersAdded,
    state.listenersRemoved,
    state.listenersFired,
    state.scrollSets,
    state.topQueries,
    state.reverts,
    state.marginDisposals,
    state.fontInfos,
    state.animated,
    state.lineBreakRequests,
    state.lineBreakFinals,
    state.lineSources,
    state.renderOptions,
    state.renderCalls,
    state.marginCreates,
    state.marginZoneIds,
  ]) {
    list.clear();
  }
  return current;
}

void _applyStep(
    Map<String, Object?> step, _ReplayState state, _ScenarioContext ctx) {
  void setOption(String key, _Obs<bool> observable) {
    if (step.containsKey(key)) observable.set(step[key] as bool);
  }

  setOption('setSideBySide', ctx.options.renderSideBySide as _Obs<bool>);
  setOption('setUseTrueInline',
      ctx.options.useTrueInlineDiffRendering as _Obs<bool>);
  setOption('setRenderIndicators', ctx.options.renderIndicators as _Obs<bool>);
  setOption('setRevertArrows',
      ctx.options.shouldRenderOldRevertArrows as _Obs<bool>);

  if (step.containsKey('setCanIgnore')) ctx.canIgnore = step['setCanIgnore'] as bool;
  if (step.containsKey('ignoreOrig')) {
    final Object? value = step['ignoreOrig'];
    if (value == null) {
      ctx.origIgnoreSet.clear();
    } else {
      ctx.origIgnoreSet.add(value as String);
    }
  }
  if (step.containsKey('setIgnoreMod')) {
    final Object? value = step['setIgnoreMod'];
    if (value == null) {
      ctx.modIgnoreSet.clear();
    } else {
      ctx.modIgnoreSet.add(value as String);
    }
  }
  if (step.containsKey('setZeroDeltaTops')) {
    ctx.original._tops['6'] = ctx.instance!._originalTopPadding.get();
    ctx.modified._tops['3'] = ctx.instance!._modifiedTopPadding.get();
    ctx.movedObs.set(_mkMoved(_movedTextSpec));
  }
  if (step.containsKey('setDiff')) {
    ctx.diffObs.set(_mkDiff(step['setDiff']));
  }
  if (step.containsKey('setMovedText')) {
    ctx.movedObs.set(_mkMoved(step['setMovedText']));
  }
  if (step.containsKey('setTokenization')) {
    ctx.original._model.tokenizationState = step['setTokenization'] == true ? 3 : 0;
    ctx.original._model.onDidChangeTokens.fire();
  }
  if (step.containsKey('setScrollOrig')) {
    final Map<String, Object?> spec = _mapOf(step['setScrollOrig']);
    if (spec.containsKey('scrollTop')) ctx.original._scrollTop = _intOf(spec['scrollTop'], 0);
    if (spec.containsKey('scrollLeft')) ctx.original._scrollLeft = _intOf(spec['scrollLeft'], 0);
    ctx.original.onDidScrollChange.fire(<String, Object?>{
      'scrollLeftChanged': spec['scrollLeftChanged'] == true,
      'scrollLeft': ctx.original._scrollLeft,
      'scrollTopChanged': spec['scrollTopChanged'] == true,
      'scrollTop': ctx.original._scrollTop,
    });
  }
  if (step.containsKey('setScrollMod')) {
    final Map<String, Object?> spec = _mapOf(step['setScrollMod']);
    if (spec.containsKey('scrollTop')) ctx.modified._scrollTop = _intOf(spec['scrollTop'], 0);
    if (spec.containsKey('scrollLeft')) ctx.modified._scrollLeft = _intOf(spec['scrollLeft'], 0);
    ctx.modified.onDidScrollChange.fire(<String, Object?>{
      'scrollLeftChanged': spec['scrollLeftChanged'] == true,
      'scrollLeft': ctx.modified._scrollLeft,
      'scrollTopChanged': spec['scrollTopChanged'] == true,
      'scrollTop': ctx.modified._scrollTop,
    });
  }
  if (step.containsKey('setPaddingOrig')) {
    ctx.instance!._originalTopPadding.set(_intOf(step['setPaddingOrig'], 0));
  }
  if (step.containsKey('setPaddingMod')) {
    ctx.instance!._modifiedTopPadding.set(_intOf(step['setPaddingMod'], 0));
  }
  if (step.containsKey('syncAnimated')) {
    for (final _AnimatedTargetPair target in state.animatedTargets) {
      target.animated.set(target.source.get());
    }
  }
  if (step.containsKey('setFocusModified')) {
    ctx.modified._focused = step['setFocusModified'] as bool;
  }
  if (step.containsKey('fireViewZonesOrig')) {
    ctx.original.onDidChangeViewZones.fire();
  }
  if (step.containsKey('fireViewZonesMod')) {
    ctx.modified.onDidChangeViewZones.fire();
  }
  if (step.containsKey('fireConfigOrig')) {
    final List<Object?> changed = (step['fireConfigOrig'] as List<Object?>?) ?? <Object?>[];
    ctx.original.onDidChangeConfiguration
        .fire(_ConfigEvent(changed.map((Object? o) => o as String).toSet()));
  }
  if (step.containsKey('fireConfigMod')) {
    final List<Object?> changed = (step['fireConfigMod'] as List<Object?>?) ?? <Object?>[];
    ctx.modified.onDidChangeConfiguration
        .fire(_ConfigEvent(changed.map((Object? o) => o as String).toSet()));
  }
  if (step.containsKey('setWhitespacesOrig')) {
    ctx.original._whitespaces = _whitespaces(step['setWhitespacesOrig']);
  }
  if (step.containsKey('setWhitespacesMod')) {
    ctx.modified._whitespaces = _whitespaces(step['setWhitespacesMod']);
  }
  if (step.containsKey('applyZoneIds')) {
    final List<_IObservableViewZone> zones = ctx.instance!.viewZones.get().mod;
    for (int i = 0; i < zones.length; i++) {
      final Object? setter = zones[i]['setZoneId'];
      if (setter is _ZoneIdSetter) setter('zone-$i');
    }
  }
  if (step.containsKey('readMarginZoneIds')) {
    for (final _InlineDiffDeletedCodeMargin margin in state.marginObjects) {
      margin.readZoneId();
    }
  }
  if (step.containsKey('clickArrow')) {
    for (final _ListenerRecord record in state.listeners.toList()) {
      if (record.active && record.type == 'click') {
        record.listener(<String, Object?>{});
      }
    }
  }
  if (step.containsKey('mousedownArrow')) {
    for (final _ListenerRecord record in state.listeners.toList()) {
      if (record.active && record.type == 'mousedown') {
        record.listener(<String, Object?>{});
      }
    }
  }
}

List<_Whitespace> _whitespaces(Object? value) {
  final List<Object?> raw = (value as List<Object?>?) ?? <Object?>[];
  return raw.map((Object? w) {
    final Map<String, Object?> spec = _mapOf(w);
    return _Whitespace(spec['id'] as String, _intOf(spec['afterLineNumber'], 0),
        _intOf(spec['height'], 0));
  }).toList();
}

const Map<String, Object?> _movedTextSpec = <String, Object?>{
  'changes': <Object?>[
    <String, Object?>{
      'original': <int>[6, 8],
      'modified': <int>[3, 5],
      'innerChanges': <Object?>[
        <String, Object?>{
          'originalRange': <int>[6, 1, 6, 4],
          'modifiedRange': <int>[3, 1, 3, 4],
        },
      ],
    },
  ],
  'lineRangeMapping': <String, Object?>{
    'original': <int>[6, 8],
    'modified': <int>[3, 5],
    'innerChanges': <Object?>[],
  },
};

Map<String, Object?> _runScenario(Map<String, dynamic> config) {
  _resetReactivity();
  final _ReplayState state = _ReplayState();
  _currentDom = _DomFactory(state);
  final Map<String, Object?> defaults = <String, Object?>{
    'lineHeight': _intOf(config['lineHeight'], 20),
    'lineCount': _intOf(config['lineCount'], 12),
    'wrappingColumn': _intOf(config['wrappingColumn'], -1),
  };

  final _DiffData? diff = _mkDiff(config['diff']);
  final _MovedText? moved = _mkMoved(config['movedText']);
  final _EditorView original =
      _mkEditor(state, 'original', config['originalEditor'], defaults);
  final _EditorView modified =
      _mkEditor(state, 'modified', config['modifiedEditor'], defaults);

  final DiffEditorOptions options = DiffEditorOptions(
    renderSideBySide: observableValue<bool>(null, config['sideBySide'] != false),
    useTrueInlineDiffRendering:
        observableValue<bool>(null, config['useTrueInline'] == true),
    renderIndicators:
        observableValue<bool>(null, config['renderIndicators'] != false),
    shouldRenderOldRevertArrows:
        observableValue<bool>(null, config['revertArrows'] == true),
  );
  final _Obs<_DiffData?> diffObs = _Obs<_DiffData?>(diff);
  final _Obs<_MovedText?> movedObs = _Obs<_MovedText?>(moved);
  final _Obs<DiffEditorViewModel?> modelHolder =
      _Obs<DiffEditorViewModel?>(config['noDiffModel'] == true
          ? null
          : DiffEditorViewModel(
              diffObs,
              movedObs,
              _DiffViewModel(original._model),
            ));

  final DiffEditorEditors editors = DiffEditorEditors(original, modified);
  final DiffEditorWidget widget = DiffEditorWidget(state);
  final bool canIgnore = config['canIgnore'] == true;
  final Set<String> origIgnoreSet = _stringSet(config['ignoreOrig']);
  final Set<String> modIgnoreSet = _stringSet(config['ignoreMod']);

  final _ScenarioContext ctx = _ScenarioContext(
    original: original,
    modified: modified,
    options: options,
    diffObs: diffObs,
    movedObs: movedObs,
    modelHolder: modelHolder,
    widget: widget,
    canIgnore: canIgnore,
    origIgnoreSet: origIgnoreSet,
    modIgnoreSet: modIgnoreSet,
  );

  final DiffEditorViewZones instance = DiffEditorViewZones(
    const _Labeled('targetWindow'),
    editors,
    modelHolder,
    options,
    widget,
    () => ctx.canIgnore,
    origIgnoreSet,
    modIgnoreSet,
    const _Labeled('clipboardService'),
    const _Labeled('contextMenuService'),
  );
  ctx.instance = instance;

  final List<Object?> snapshots = <Object?>[
    _snapshot(state, instance, ctx, 'init',
        <String, Object?>{'scheduled': <Object?>[], 'fires': 0, 'timerFires': 0}),
  ];
  for (final Object? rawStep in (config['steps'] as List<Object?>?) ?? <Object?>[]) {
    final Map<String, Object?> step = _mapOf(rawStep);
    _applyStep(step, state, ctx);
    snapshots.add(
        _snapshot(state, instance, ctx, step['label'] as String, _drainStep(state)));
  }

  final int registrations = instance._store.items.length;
  instance.dispose();
  return <String, Object?>{
    'snapshots': snapshots,
    'registrations': registrations,
    'disposed': instance._store.items.isEmpty,
    'marginsAfterDispose': state.marginDisposals.length,
  };
}

Set<String> _stringSet(Object? value) {
  final List<Object?> raw = (value as List<Object?>?) ?? <Object?>[];
  return raw.map((Object? v) => v as String).toSet();
}

Map<String, Object?> replayScenario(
    String category, Map<String, dynamic> config) {
  switch (category) {
    case 'meta':
      return <String, Object?>{
        'exports': <Object?>[
          'DiffEditorViewZones',
          'allowsTrueInlineDiffRendering',
          'rangeIsSingleLine',
        ],
      };
    case 'helpers':
      final List<Object?> cases =
          (config['cases'] as List<Object?>?) ?? <Object?>[];
      return <String, Object?>{
        'helpers': cases.map((Object? raw) {
          final Map<String, Object?> c = _mapOf(raw);
          final Object? rawRanges = c['ranges'];
          final List<_InnerChange> changes = rawRanges == null
              ? <_InnerChange>[]
              : (rawRanges as List<Object?>).map((Object? r) {
                  final Map<String, Object?> range = _mapOf(r);
                  return _InnerChange(
                    _rng(range['originalRange']),
                    _rng(range['modifiedRange']),
                  );
                }).toList();
          final _LineRangeMapping mapping = _LineRangeMapping(
              const LineRange(1, 9),
              const LineRange(1, 9),
              rawRanges == null ? null : changes);
          final List<Object?> singleLine = changes
              .map((_InnerChange change) =>
                  rangeIsSingleLine(change.originalRange))
              .toList();
          return <String, Object?>{
            'name': c['name'],
            'allows': allowsTrueInlineDiffRendering(mapping),
            'singleLine': singleLine,
            'equalsRange': changes.isEmpty
                ? null
                : changes.first.originalRange.equalsRange(const Range(1, 1, 1, 1)),
          };
        }).toList(),
      };
    case 'scenario':
      return _runScenario(config);
    default:
      throw StateError('unknown category $category');
  }
}
