// 1:1 port of
// vscode/src/vs/editor/browser/widget/diff_editor/features/gutterFeature.ts
//
// File-local carriers/replay configurators mirror the truth harness seams:
// DOM/h/listeners/EventType, mouse wheel, toolbar/menu/hover/action-runner
// services, observables, editors/options, models/ranges/mappings/text edits,
// sash, diff-editor utils and EditorGutter.

// ---------------------------------------------------------------------------
// reactive carrier
// ---------------------------------------------------------------------------

class _Reader {
  final Set<Object> deps = <Object>{};

  T read<T>(IObservable<T> observable) {
    deps.add(observable);
    return observable.get();
  }
}

abstract class IObservable<T> {
  int get version;
  Object? get rawValue;
  T get();
  T read(_Reader? reader);
  IObservable<R> map<R>(R Function(T value, _Reader? reader) fn,
      [Object? owner]);
}

abstract class ISettableObservable<T> implements IObservable<T> {
  void set(T value, [Object? tx]);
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

  @override
  int get version => _version;

  @override
  Object? get rawValue => _value;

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
    _version++;
    _invalidateDependents(this);
    _flush();
  }

  @override
  IObservable<R> map<R>(R Function(T value, _Reader? reader) fn,
          [Object? owner]) =>
      _Derived<R>((reader) => fn(read(reader), reader));
}

class _Derived<T> implements IObservable<T> {
  _Derived(this._compute) {
    _deriveds.add(this);
  }

  final T Function(_Reader reader) _compute;
  final Set<Object> deps = <Object>{};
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
      _cache = next;
      deps
        ..clear()
        ..addAll(reader.deps);
      _dirty = false;
      _version++;
    }
    return _cache as T;
  }

  @override
  T read(_Reader? reader) {
    if (reader != null) reader.deps.add(this);
    return get();
  }

  void invalidate() {
    if (!_dirty) {
      _dirty = true;
      _version++;
    }
  }

  @override
  IObservable<R> map<R>(R Function(T value, _Reader? reader) fn,
          [Object? owner]) =>
      _Derived<R>((reader) => fn(read(reader), reader));
}

class _DerivedSettable<T> extends _Derived<T> implements ISettableObservable<T> {
  _DerivedSettable(super.compute, this._setter);

  final void Function(T value, Object? tx) _setter;

  @override
  void set(T value, [Object? tx]) => _setter(value, tx);
}

final List<_Derived<dynamic>> _deriveds = <_Derived<dynamic>>[];
final List<_Autorun> _autoruns = <_Autorun>[];
int _autorunCounter = 0;

void _invalidateDependents(Object node) {
  for (final _Derived<dynamic> d in _deriveds) {
    if (d.deps.contains(node) && !d.isDirty) {
      d.invalidate();
      _invalidateDependents(d);
    }
  }
}

ISettableObservable<T> observableValue<T>(Object? owner, T value) =>
    _Obs<T>(value);

IObservable<T> derived<T>(Object? owner, T Function(_Reader reader) compute) =>
    _Derived<T>(compute);

ISettableObservable<T> derivedWithSetter<T>(
  Object? owner,
  T Function(_Reader reader) compute,
  void Function(T value, Object? tx) setter,
) =>
    _DerivedSettable<T>(compute, setter);

// ---------------------------------------------------------------------------
// event / emitter / disposable / autorun carrier
// ---------------------------------------------------------------------------

final List<Object?> _events = <Object?>[];
int _registrations = 0;

void _emit(String kind, [Map<String, Object?>? data]) {
  _events.add(<String, Object?>{'kind': kind, ...?data});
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

class _DisposableStore implements _IDisposable {
  final List<_IDisposable> items = <_IDisposable>[];

  T add<T extends _IDisposable>(T value) {
    items.add(value);
    return value;
  }

  @override
  void dispose() {
    for (final _IDisposable item in items) {
      item.dispose();
    }
    items.clear();
  }
}

class Disposable implements _IDisposable {
  final _DisposableStore _store = _DisposableStore();

  T _register<T extends _IDisposable>(T value) {
    _registrations++;
    return _store.add(value);
  }

  @override
  void dispose() => _store.dispose();
}

class _Event {
  _Event(this.label);

  final String label;
  final List<void Function(Object?)> _listeners =
      <void Function(Object?)>[];

  _IDisposable listen(void Function(Object?) listener) {
    _listeners.add(listener);
    _emit('event.listen', <String, Object?>{'target': label});
    return _Disposable(() {
      _listeners.remove(listener);
    });
  }

  void fire([Object? event]) {
    _emit('event.fire', <String, Object?>{'target': label});
    for (final void Function(Object?) listener in _listeners.toList()) {
      listener(event);
    }
  }
}

class _Autorun implements _IDisposable {
  _Autorun(this.fn, this.id) {
    _autoruns.add(this);
  }

  final void Function(_Reader reader) fn;
  final int id;
  final Set<Object> deps = <Object>{};
  final Map<Object, int> seen = <Object, int>{};
  bool disposed = false;

  @override
  void dispose() => disposed = true;

  void run() {
    if (disposed) return;
    _emit('autorun.run', <String, Object?>{'id': id});
    final _Reader reader = _Reader();
    fn(reader);
    deps
      ..clear()
      ..addAll(reader.deps);
    seen.clear();
    for (final Object dep in deps) {
      if (dep is IObservable) seen[dep] = dep.version;
    }
  }
}

_Autorun autorun(void Function(_Reader reader) fn) {
  final _Autorun a = _Autorun(fn, ++_autorunCounter);
  a.run();
  return a;
}

void _flush() {
  for (final _Autorun a in _autoruns.toList()) {
    if (a.disposed) continue;
    bool dirty = false;
    for (final Object dep in a.deps) {
      a.seen[dep];
      if (dep is IObservable && dep.version > (a.seen[dep] ?? 0)) {
        dirty = true;
        break;
      }
    }
    if (dirty) a.run();
  }
}

_Autorun autorunWithStore(
    void Function(_Reader reader, _DisposableStore store) fn) {
  _DisposableStore store = _DisposableStore();
  return autorun((reader) {
    store.dispose();
    store = _DisposableStore();
    fn(reader, store);
  });
}

ISettableObservable<T> observableFromEvent<T>(
  Object? owner,
  _Event event,
  T Function() getValue,
) {
  final _Obs<T> result = _Obs<T>(getValue());
  event.listen((_) => result.set(getValue()));
  _emit('observableFromEvent.listen');
  return result;
}

class _DerivedDisposable<T> {
  _DerivedDisposable(this._derived);

  final _Derived<T> _derived;

  void recomputeInitiallyAndOnChange(_DisposableStore store) {
    Object? current;
    final _Autorun handle = autorun((reader) {
      final Object? next = reader.read(_derived);
      if (identical(next, current)) return;
      final Object? previous = current;
      if (previous is _IDisposable) previous.dispose();
      current = next;
      if (current != null) store.add(current as _IDisposable);
      _emit('derivedDisposable.change', <String, Object?>{
        'created': current != null,
      });
    });
    store.add(handle);
  }
}

_DerivedDisposable<T> derivedDisposable<T>(
  Object? owner,
  T Function(_Reader reader) compute,
) =>
    _DerivedDisposable<T>(_Derived<T>(compute));

String _numString(num value) {
  if (value == value.truncate()) return value.truncate().toString();
  return value.toString();
}

// ---------------------------------------------------------------------------
// DOM / utils carrier
// ---------------------------------------------------------------------------

class EventType {
  static const String MOUSE_WHEEL = 'wheel';
  static const String CLICK = 'click';
}

class ActionsOrientation {
  static const int HORIZONTAL = 0;
  static const int VERTICAL = 1;
}

class HoverPosition {
  static const int LEFT = 0;
  static const int RIGHT = 1;
  static const int BELOW = 2;
  static const int ABOVE = 3;
}

class HiddenItemStrategy {
  static const int NoHide = -1;
  static const int Ignore = 0;
  static const int RenderInSecondaryGroup = 1;
}

class MenuId {
  static const String DiffEditorHunkToolbar = 'DiffEditorHunkToolbar';
  static const String DiffEditorSelectionToolbar =
      'DiffEditorSelectionToolbar';
}

class EditorOption {
  static const String scrollbar = 'scrollbar';
}

int _buttonHeight = 20;

class _StyleStub {
  _StyleStub(this.label, Map<String, Object?> initial) {
    _data.addAll(initial);
  }

  final String label;
  final Map<String, Object?> _data = <String, Object?>{};

  Object? operator [](String key) => _data[key];

  void setSilently(Map<String, Object?> values) => _data.addAll(values);

  void setStyle(String key, Object? value) {
    _data[key] = value;
    _emit('style.set', <String, Object?>{
      'target': label,
      'key': key,
      'value': value,
    });
  }
}

class _ClassListStub {
  _ClassListStub(this.label);

  final String label;
  final List<String> classes = <String>[];

  void toggle(String name, {bool? force}) {
    _emit('classList.toggle', <String, Object?>{
      'target': label,
      'name': name,
      'force': force,
    });
    final bool on = force ?? !classes.contains(name);
    if (on && !classes.contains(name)) classes.add(name);
    if (!on) classes.removeWhere((String c) => c == name);
  }
}

class _ElementStub {
  _ElementStub(this.label, [Map<String, Object?>? style])
      : style = _StyleStub(label, style ?? <String, Object?>{}) {
    classList = _ClassListStub(label);
  }

  final String label;
  final _StyleStub style;
  late final _ClassListStub classList;
  final List<_ElementStub> children = <_ElementStub>[];
  final List<_Listener> _listeners = <_Listener>[];

  int get clientHeight => _buttonHeight;

  void appendChild(_ElementStub child) {
    _emit('appendChild', <String, Object?>{
      'parent': label,
      'child': child.label,
    });
    children.add(child);
  }

  void prepend(_ElementStub child) {
    _emit('prepend', <String, Object?>{
      'parent': label,
      'child': child.label,
    });
    children.insert(0, child);
  }

  void replaceChildren() {
    _emit('replaceChildren', <String, Object?>{'target': label});
    children.clear();
  }

  void remove() {
    _emit('remove', <String, Object?>{'target': label});
  }

  void addEventListener(String type, void Function(Object?) listener,
      [Map<String, Object?>? options]) {
    _listeners.add(_Listener(type, listener, options));
  }

  void focus() {
    _emit('focus', <String, Object?>{'target': label});
  }

  Object toStable() => label;
}

class _Listener {
  const _Listener(this.type, this.listener, this.options);

  final String type;
  final void Function(Object?) listener;
  final Map<String, Object?>? options;
}

class _ElementBundle {
  _ElementBundle(this.root);

  final _ElementStub root;
  _ElementStub? gutter;
  _ElementStub? background;
  _ElementStub? buttons;
}

_ElementBundle h(
  String tag,
  Map<String, Object?> attrs,
  List<Object?> children,
) {
  final List<_ElementBundle> builtChildren = children
      .map((Object? c) => c is _ElementBundle
          ? c
          : _ElementBundle(c as _ElementStub))
      .toList();
  final Map<String, Object?> style =
      (attrs['style'] as Map?)?.cast<String, Object?>() ??
          <String, Object?>{};
  final _ElementBundle refs = _ElementBundle(_ElementStub(tag, style));
  final List<String> parts = tag.split('@');
  if (parts.length > 1) {
    _setRef(refs, parts[1], refs.root);
  }
  for (final String key in attrs.keys) {
    if (key != 'style') _setRef(refs, key, attrs[key]!);
  }
  for (final _ElementBundle child in builtChildren) {
    if (child.gutter != null) refs.gutter = child.gutter;
    if (child.background != null) refs.background = child.background;
    if (child.buttons != null) refs.buttons = child.buttons;
  }
  refs.root.children
      .addAll(builtChildren.map((_ElementBundle c) => c.root));
  final List<String> refNames = <String>['root'];
  if (refs.gutter != null) refNames.add('gutter');
  if (refs.background != null) refNames.add('background');
  if (refs.buttons != null) refNames.add('buttons');
  refNames.sort();
  _emit('h.create', <String, Object?>{
    'tag': tag,
    'style': style,
    'refs': refNames,
    'children':
        builtChildren.map((_ElementBundle c) => c.root.label).toList(),
  });
  return refs;
}

void _setRef(_ElementBundle bundle, String name, Object? value) {
  if (value is! _ElementStub) return;
  if (name == 'gutter') bundle.gutter = value;
  if (name == 'background') bundle.background = value;
  if (name == 'buttons') bundle.buttons = value;
}

_IDisposable addDisposableListener(
  _ElementStub target,
  String type,
  void Function(Object?) listener, {
  bool? passive,
}) {
  _emit('listener.add', <String, Object?>{
    'target': target.label,
    'type': type,
    'passive': passive,
  });
  target.addEventListener(type, listener, passive == null ? null : <String, Object?>{'passive': passive});
  return _Disposable(() {});
}

_IDisposable appendRemoveOnDispose(_ElementStub parent, _ElementStub child) {
  parent.appendChild(child);
  _emit('append', <String, Object?>{
    'parent': parent.label,
    'child': child.label,
  });
  return _Disposable(() {});
}

_IDisposable prependRemoveOnDispose(_ElementStub parent, _ElementStub child) {
  parent.prepend(child);
  _emit('prepend', <String, Object?>{
    'parent': parent.label,
    'child': child.label,
  });
  return _Disposable(() {});
}

String _kebab(String key) =>
    key.replaceAllMapped(RegExp(r'[A-Z]'), (Match m) => '-${m[0]!.toLowerCase()}');

_IDisposable applyStyle(
    _ElementStub domNode, Map<String, Object?> style) {
  return autorun((reader) {
    final Map<String, Object?> out = <String, Object>{};
    for (final MapEntry<String, Object?> entry in style.entries) {
      Object? val = entry.value;
      if (val is IObservable) val = val.read(reader);
      if (val is num) val = '${_numString(val)}px';
      out[_kebab(entry.key)] = val;
    }
    _emit('applyStyle', <String, Object?>{
      'target': domNode.label,
      'style': out,
    });
    domNode.style.setSilently(out);
  });
}

// ---------------------------------------------------------------------------
// ranges / mappings / text carriers
// ---------------------------------------------------------------------------

class _Range {
  const _Range(
    this.startLineNumber,
    this.startColumn,
    this.endLineNumber,
    this.endColumn,
  );

  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;

  bool get isEmpty =>
      startLineNumber == endLineNumber && startColumn == endColumn;

  static bool areIntersecting(_Range a, _Range b) {
    if (a.endLineNumber < b.startLineNumber ||
        b.endLineNumber < a.startLineNumber) {
      return false;
    }
    if (a.endLineNumber == b.startLineNumber &&
        a.endColumn < b.startColumn) {
      return false;
    }
    if (b.endLineNumber == a.startLineNumber &&
        b.endColumn < a.startColumn) {
      return false;
    }
    if (a.endLineNumber == b.endLineNumber &&
        a.endColumn == b.startColumn) {
      return false;
    }
    if (b.endLineNumber == a.endLineNumber &&
        b.endColumn == a.startColumn) {
      return false;
    }
    return true;
  }

  List<Object?> toStable() =>
      <Object?>[startLineNumber, startColumn, endLineNumber, endColumn];
}

class LineRange {
  const LineRange(this.startLineNumber, this.endLineNumberExclusive);

  final int startLineNumber;
  final int endLineNumberExclusive;

  int get length => endLineNumberExclusive - startLineNumber;
  bool get isEmpty => startLineNumber == endLineNumberExclusive;

  bool contains(int lineNumber) =>
      startLineNumber <= lineNumber && lineNumber < endLineNumberExclusive;

  bool intersects(LineRange other) =>
      startLineNumber < other.endLineNumberExclusive &&
      other.startLineNumber < endLineNumberExclusive;

  @override
  String toString() => '[$startLineNumber,$endLineNumberExclusive)';

  List<Object?> toStable() =>
      <Object?>[startLineNumber, endLineNumberExclusive];

  static LineRange fromRangeInclusive(_Range range) =>
      LineRange(range.startLineNumber, range.endLineNumber + 1);

  static LineRange join(List<LineRange> ranges) {
    int start = ranges[0].startLineNumber;
    int end = ranges[0].endLineNumberExclusive;
    for (int i = 1; i < ranges.length; i++) {
      start = start < ranges[i].startLineNumber ? start : ranges[i].startLineNumber;
      end = end > ranges[i].endLineNumberExclusive
          ? end
          : ranges[i].endLineNumberExclusive;
    }
    return LineRange(start, end);
  }
}

class LineRangeSet {
  LineRangeSet(this.ranges);

  final List<LineRange> ranges;

  bool intersects(LineRange lineRange) =>
      ranges.any((LineRange r) => r.intersects(lineRange));
}

class OffsetRange {
  const OffsetRange(this.start, this.endExclusive);

  final num start;
  final num endExclusive;

  num get length => endExclusive - start;

  num clip(num value) =>
      value < start ? start : (value > endExclusive ? endExclusive : value);

  List<Object?> toStable() => <Object?>[start, endExclusive];

  static OffsetRange? tryCreate(num start, num endExclusive) =>
      start <= endExclusive ? OffsetRange(start, endExclusive) : null;
}

class RangeMapping {
  const RangeMapping(this.originalRange, this.modifiedRange);

  final _Range originalRange;
  final _Range modifiedRange;

  _TextReplacement toTextEdit(TextModelText modified) =>
      _TextReplacement(originalRange, modified.getValueOfRange(modifiedRange));

  Map<String, Object?> toStable() => <String, Object?>{
        'originalRange': originalRange.toStable(),
        'modifiedRange': modifiedRange.toStable(),
      };
}

class DetailedLineRangeMapping {
  DetailedLineRangeMapping(this.original, this.modified, this.innerChanges);

  final LineRange original;
  final LineRange modified;
  final List<RangeMapping>? innerChanges;

  Map<String, Object?> toStable() => <String, Object?>{
        'original': original.toStable(),
        'modified': modified.toStable(),
        'innerChanges': innerChanges == null
            ? null
            : innerChanges!.map((RangeMapping c) => c.toStable()).toList(),
      };

  DetailedLineRangeMapping withInnerChangesFromLineRanges() {
    const int max = 9007199254740991;
    late final _Range r;
    late final _Range m;
    if (!original.isEmpty && !modified.isEmpty) {
      r = _Range(original.startLineNumber, 1,
          original.endLineNumberExclusive - 1, max);
      m = _Range(modified.startLineNumber, 1,
          modified.endLineNumberExclusive - 1, max);
    } else if (original.startLineNumber == 1 ||
        modified.startLineNumber == 1) {
      r = _Range(original.startLineNumber, 1,
          original.endLineNumberExclusive, 1);
      m = _Range(modified.startLineNumber, 1,
          modified.endLineNumberExclusive, 1);
    } else {
      r = _Range(original.startLineNumber - 1, max,
          original.endLineNumberExclusive - 1, max);
      m = _Range(modified.startLineNumber - 1, max,
          modified.endLineNumberExclusive - 1, max);
    }
    return DetailedLineRangeMapping(
        original, modified, <RangeMapping>[RangeMapping(r, m)]);
  }

  static DetailedLineRangeMapping fromRangeMappings(
      List<RangeMapping> changes) {
    final LineRange originalRange = LineRange.join(changes
        .map((RangeMapping c) => LineRange.fromRangeInclusive(c.originalRange))
        .toList());
    final LineRange modifiedRange = LineRange.join(changes
        .map((RangeMapping c) => LineRange.fromRangeInclusive(c.modifiedRange))
        .toList());
    return DetailedLineRangeMapping(originalRange, modifiedRange, changes);
  }
}

class _Mapping {
  _Mapping(this.spec)
      : lineRangeMapping = DetailedLineRangeMapping(
          LineRange((spec['original'] as List)[0] as int,
              (spec['original'] as List)[1] as int),
          LineRange((spec['modified'] as List)[0] as int,
              (spec['modified'] as List)[1] as int),
          ((spec['inner'] as List?) ?? const <Object?>[])
              .map((Object? i) {
            final List<Object?> inner = i as List<Object?>;
            return RangeMapping(
              _mkRange(inner[0] as List<Object?>),
              _mkRange(inner[1] as List<Object?>),
            );
          }).toList(),
        );

  final Map<String, Object?> spec;
  final DetailedLineRangeMapping lineRangeMapping;

  Map<String, Object?> toStable() => <String, Object?>{
        'lineRangeMapping': lineRangeMapping.toStable(),
      };
}

_Range _mkRange(List<Object?> spec) => _Range(
      spec[0] as int,
      spec[1] as int,
      spec[2] as int,
      spec[3] as int,
    );

List<int> _lineOffsets(List<String> lines) {
  final List<int> offsets = <int>[0];
  for (final String line in lines) {
    offsets.add(offsets[offsets.length - 1] + line.length + 1);
  }
  return offsets;
}

int _offsetAt(List<String> lines, int lineNumber, int column) {
  if (lineNumber < 1 || lineNumber > lines.length) return 0;
  final List<int> offsets = _lineOffsets(lines);
  final String line = lineNumber >= 1 && lineNumber <= lines.length
      ? lines[lineNumber - 1]
      : '';
  final int col = column < 1 ? 1 : (column > line.length + 1 ? line.length + 1 : column);
  return offsets[lineNumber - 1] + (col - 1);
}

String _valueOfRange(List<String> lines, _Range r) {
  final int start = _offsetAt(lines, r.startLineNumber, r.startColumn);
  final int end = _offsetAt(lines, r.endLineNumber, r.endColumn);
  return lines.join('\n').substring(start, end);
}

_Range _endPosition(List<String> lines) => _Range(
      lines.length,
      lines.isEmpty ? 1 : lines.last.length + 1,
      lines.length,
      lines.isEmpty ? 1 : lines.last.length + 1,
    );

class _TextModel {
  _TextModel(this.label, List<String> lines)
      : lines = List<String>.from(lines);

  final String label;
  final List<String> lines;

  String getValue() => lines.join('\n');
  int getLineCount() => lines.length;
  List<String> getLinesContent() => List<String>.from(lines);

  Object toStable() => label;
}

class TextModelText {
  TextModelText(this.model);

  final _TextModel model;

  String getValueOfRange(_Range r) => _valueOfRange(model.lines, r);

  _Range get endPositionExclusive => _endPosition(model.lines);
}

class _TextReplacement {
  const _TextReplacement(this.range, this.text);

  final _Range range;
  final String text;
}

class TextEdit {
  const TextEdit(this.replacements);

  final List<_TextReplacement> replacements;

  String apply(TextModelText text) {
    final StringBuffer result = StringBuffer();
    _Range last = const _Range(1, 1, 1, 1);
    for (final _TextReplacement replacement in replacements) {
      final _Range start = _Range(replacement.range.startLineNumber,
          replacement.range.startColumn, replacement.range.startLineNumber,
          replacement.range.startColumn);
      final _Range gap = _Range(last.startLineNumber, last.startColumn,
          start.startLineNumber, start.startColumn);
      if (!gap.isEmpty) result.write(text.getValueOfRange(gap));
      result.write(replacement.text);
      last = _Range(replacement.range.endLineNumber,
          replacement.range.endColumn, replacement.range.endLineNumber,
          replacement.range.endColumn);
    }
    final _Range end = text.endPositionExclusive;
    final _Range tail = _Range(last.startLineNumber, last.startColumn,
        end.startLineNumber, end.startColumn);
    if (!tail.isEmpty) result.write(text.getValueOfRange(tail));
    return result.toString();
  }
}

class URI {
  const URI(this.value);

  final String value;

  @override
  String toString() => value;

  Object toStable() => value;
}

// ---------------------------------------------------------------------------
// service / editor / toolbar / sash carrier
// ---------------------------------------------------------------------------

List<String> _initialMenuActions = <String>[];

class _Menu implements _IDisposable {
  _Menu(this.menuId, List<String> actions) : actions = List<String>.from(actions);

  final String menuId;
  List<String> actions;
  final _Event _emitter = _Event('menu.onDidChange');

  _Event get onDidChange => _emitter;

  List<Object?> getActions() => <Object?>[
        for (final String id in actions) <String, Object?>{'id': id},
      ];

  void setActions(List<String> actions) {
    this.actions = List<String>.from(actions);
  }

  void fireChange() => _emitter.fire(<String, Object?>{});

  @override
  void dispose() {}
}

class _MenuServiceStub {
  _Menu createMenu(String menuId, Object? contextKeyService) {
    _emit('menu.create', <String, Object?>{
      'menuId': menuId,
      'contextKeyService': contextKeyService,
    });
    return _Menu(menuId, _initialMenuActions);
  }
}

final _MenuServiceStub _menuService = _MenuServiceStub();

class _HoverDelegate implements _IDisposable {
  _HoverDelegate(String hoverKind, Map<String, Object?> options,
      Map<String, Object?> config) {
    _emit('hover.create', <String, Object?>{
      'hoverKind': hoverKind,
      'options': options,
      'config': config,
    });
  }

  @override
  void dispose() {}
}

class _ToolbarStub extends Disposable {
  _ToolbarStub(this.container, this.menuId, this.options) {
    _emit('toolbar.create', <String, Object?>{
      'container': container.label,
      'menuId': menuId,
      'options': options,
    });
    _allToolbars.add(this);
  }

  final _ElementStub container;
  final String menuId;
  final Map<String, Object?> options;
  final _Event _onDidChangeMenuItems =
      _Event('toolbar.onDidChangeMenuItems');

  _Event get onDidChangeMenuItems => _onDidChangeMenuItems;

  void fireMenuItemsChanged() => _onDidChangeMenuItems.fire(<String, Object?>{});

  @override
  void dispose() {
    _emit('toolbar.dispose');
    super.dispose();
  }
}

final List<_ToolbarStub> _allToolbars = <_ToolbarStub>[];

class _ActionRunnerStub extends Disposable {
  _ActionRunnerStub(this.getContext) {
    _emit('actionRunner.create');
    _allActionRunners.add(this);
  }

  final Map<String, Object?> Function() getContext;

  void runAction() {
    final Map<String, Object?> context = getContext();
    _emit('actionRunner.context', <String, Object?>{'context': context});
  }
}

final List<_ActionRunnerStub> _allActionRunners = <_ActionRunnerStub>[];

Map<String, Object?> _stableItem(DiffGutterItem item, {bool full = false}) {
  if (full) {
    return <String, Object?>{
      'mapping': item.mapping.toStable(),
      'showAlways': item.showAlways,
      'menuId': item.menuId,
      'rangeOverride': item.rangeOverride?.toStable(),
      'originalUri': item.originalUri.toStable(),
      'modifiedUri': item.modifiedUri.toStable(),
    };
  }
  return <String, Object?>{
    'id': item.id,
    'range': item.range.toStable(),
    'showAlways': item.showAlways,
    'menuId': item.menuId,
    'originalUri': item.originalUri.toStable(),
    'modifiedUri': item.modifiedUri.toStable(),
  };
}

Object? _traceArg(Object? value) {
  if (value == null) return null;
  if (value is _InstantiationServiceStub) return '<instantiationService>';
  if (value is DiffEditorGutter) return 'DiffEditorGutter';
  if (value is IObservable) {
    return _stableItem(value.get() as DiffGutterItem, full: true);
  }
  if (value is _ElementStub) return value.toStable();
  return value;
}

class _InstantiationServiceStub {
  Object createInstance(String className, List<Object?> args) {
    final List<Object?> traceArgs = <Object?>[
      for (final Object? arg in args)
        if (className == 'DiffToolBar')
          _traceArg(arg)
        else
          _traceArg(arg),
    ];
    if (className == 'DiffToolBar') {
      traceArgs.add('<instantiationService>');
    }
    _emit('instantiation.createInstance', <String, Object?>{
      'class': className,
      'args': traceArgs,
    });
    switch (className) {
      case 'DiffToolBar':
        return DiffToolBar(
          args[0] as IObservable<DiffGutterItem>,
          args[1] as _ElementStub,
          args[2] as DiffEditorGutter,
          this,
        );
      case 'WorkbenchHoverDelegate':
        return _HoverDelegate(
          args[0] as String,
          (args[1] as Map).cast<String, Object?>(),
          (args[2] as Map).cast<String, Object?>(),
        );
      case 'MenuWorkbenchToolBar':
        return _ToolbarStub(
          args[0] as _ElementStub,
          args[1] as String,
          (args[2] as Map).cast<String, Object?>(),
        );
      default:
        throw StateError('unknown instance $className');
    }
  }
}

final _InstantiationServiceStub _instantiationService =
    _InstantiationServiceStub();

class _EditorGutterStub extends Disposable {
  _EditorGutterStub(
    this.editor,
    this.root,
    this._getItems,
    this._createView,
  ) {
    _emit('gutter.create', <String, Object?>{
      'editor': editor.toStable(),
      'root': root.label,
    });
  }

  final _ModifiedEditorStub editor;
  final _ElementStub root;
  final List<DiffGutterItem> Function() _getItems;
  final _ViewProvider _createView;

  List<DiffGutterItem> peekItems() => _getItems();

  DiffToolBar createView(DiffGutterItem item) {
    final _ElementStub target = _ElementStub('target');
    _emit('gutterView.create', <String, Object?>{
      'item': _stableItem(item, full: true),
      'target': target.label,
    });
    return _createView(_Obs<DiffGutterItem>(item), target);
  }
}

typedef _ViewProvider = DiffToolBar Function(
    IObservable<DiffGutterItem> item, _ElementStub target);

class _Dimensions {
  _Dimensions({required this.height, required this.width});

  final IObservable<num> height;
  final IObservable<num> width;
}

class SashLayout {
  SashLayout({
    required num sashLeftValue,
    required num height,
    required num width,
  })  : _sashLeft = _Obs<num>(sashLeftValue),
        _initial = sashLeftValue,
        dimensions = _Dimensions(
            height: observableValue<num>(null, height),
            width: observableValue<num>(null, width)) {
    sashLeft = derivedWithSetter<num>(
      this,
      (_Reader reader) => reader.read(_sashLeft),
      (num value, Object? tx) => _sashLeft.set(value),
    );
  }

  final _Obs<num> _sashLeft;
  final num _initial;
  final _Dimensions dimensions;
  late final ISettableObservable<num> sashLeft;

  void resetSash() => _sashLeft.set(_initial);
}

class DiffEditorSash extends Disposable {
  DiffEditorSash(
    this._domNode,
    this._dimensions,
    this._enabled,
    this._boundarySashes,
    this.sashLeft,
    void Function() resetSash,
  ) {
    _emit('sash.create', <String, Object?>{
      'domNode': _domNode.label,
      'dimensions': <Object?>[
        _dimensions.height.get(),
        _dimensions.width.get(),
      ],
      'enabled': _enabled.get(),
      'boundarySashes': _boundarySashes.get(),
      'sashLeft': sashLeft.get(),
    });
    _register(autorun((reader) {
      _emit('sash.layout', <String, Object?>{'left': reader.read(sashLeft)});
    }));
  }

  final _ElementStub _domNode;
  final _Dimensions _dimensions;
  final IObservable<bool> _enabled;
  final IObservable<Object?> _boundarySashes;
  final ISettableObservable<num> sashLeft;

  @override
  void dispose() {
    _emit('sash.dispose');
    super.dispose();
  }
}

// ---------------------------------------------------------------------------
// editors / options / model replay carriers
// ---------------------------------------------------------------------------

class _Position {
  const _Position(this.lineNumber);

  final int lineNumber;

  Map<String, Object?> toStable() => <String, Object?>{'lineNumber': lineNumber};
}

class _ModifiedEditorStub {
  _ModifiedEditorStub(bool handleMouseWheel)
      : _scrollbar = _Obs<Map<String, Object?>>(<String, Object?>{
          'handleMouseWheel': handleMouseWheel,
        });

  final _Obs<Map<String, Object?>> _scrollbar;

  void focus() {
    _emit('focus', <String, Object?>{'target': 'modifiedEditor'});
  }

  Object getOption(String option) {
    _emit('editor.getOption', <String, Object?>{'option': option});
    return _scrollbar.get();
  }

  void delegateScrollFromMouseWheelEvent(Object? event) {
    _emit('delegateScroll', <String, Object?>{'event': event});
  }

  void setHandleMouseWheel(bool value) {
    _scrollbar.set(<String, Object?>{'handleMouseWheel': value});
  }

  Object toStable() => 'modifiedEditor';
}

class _EditorsStub {
  _EditorsStub(Map<String, Object?> config)
      : modified = _ModifiedEditorStub(config['handleMouseWheel'] != false),
        modifiedCursor = _Obs<_Position?>(config['cursor'] == null
            ? null
            : _Position(config['cursor'] as int)),
        modifiedSelections = _Obs<List<_Range>>([
          for (final Object? s in (config['selections'] as List?) ??
              const <Object?>[])
            _mkRange(s as List<Object?>),
        ]),
        modifiedModel = _TextModel('modifiedModel',
            (config['modifiedLines'] as List?)?.cast<String>() ??
                <String>['alpha', 'beta', 'gamma', 'delta']),
        originalModel = _TextModel('originalModel',
            (config['originalLines'] as List?)?.cast<String>() ??
                <String>['alpha', 'BETA', 'gamma', 'delta']);

  final _ModifiedEditorStub modified;
  final _Obs<_Position?> modifiedCursor;
  final _Obs<List<_Range>> modifiedSelections;
  final _TextModel modifiedModel;
  final _TextModel originalModel;

  IObservable<_TextModel> get modifiedModelObservable =>
      observableValue<_TextModel>(null, modifiedModel);

  _TextModel getModel() => originalModel;
}

class _OptionsStub {
  _OptionsStub(Map<String, Object?> config)
      : renderSideBySide =
            observableValue<bool>(null, config['renderSideBySide'] != false),
        enableSplitViewResizing = observableValue<bool>(
            null, config['enableSplitViewResizing'] != false);

  final IObservable<bool> renderSideBySide;
  final IObservable<bool> enableSplitViewResizing;
}

class _ModelCarrier {
  const _ModelCarrier(this.originalUri, this.modifiedUri);

  final URI originalUri;
  final URI modifiedUri;
}

class _DiffModelCarrier {
  _DiffModelCarrier(this.diff, this.model);

  final IObservable<Map<String, Object?>?> diff;
  final _ModelCarrier model;
}

class _DiffModelState {
  _DiffModelState(Map<String, Object?> config)
      : diff = _Obs<Map<String, Object?>?>(<String, Object?>{
          'mappings': [
            for (final Object? m in (config['mappings'] as List?) ??
                const <Object?>[])
              _Mapping((m as Map).cast<String, Object?>()),
          ],
        }),
        mappings = <_Mapping>[
          for (final Object? m in (config['mappings'] as List?) ??
              const <Object?>[])
            _Mapping((m as Map).cast<String, Object?>()),
        ] {
    observable = _Obs<_DiffModelCarrier?>(
        config.containsKey('diff') && config['diff'] == null
            ? null
            : _DiffModelCarrier(
            diff,
            _ModelCarrier(
              URI(config['originalUri'] as String? ?? 'file:///original'),
              URI(config['modifiedUri'] as String? ?? 'file:///modified'),
            ),
          ));
  }

  late final _Obs<_DiffModelCarrier?> observable;
  final _Obs<Map<String, Object?>?> diff;
  List<_Mapping> mappings;
}

class _SelectedDiff {
  const _SelectedDiff(this.mapping, this.rangeMappings);

  final _Mapping mapping;
  final List<RangeMapping> rangeMappings;

  Map<String, Object?> toStable() => <String, Object?>{
        'mapping': mapping.toStable(),
        'rangeMappings':
            rangeMappings.map((RangeMapping r) => r.toStable()).toList(),
      };
}

const List<Object?> emptyArr = <Object?>[];
const int gutterWidth = 35;

// ---------------------------------------------------------------------------
// ported classes
// ---------------------------------------------------------------------------

/// 1:1: `export class DiffEditorGutter extends Disposable`.
class DiffEditorGutter extends Disposable {
  DiffEditorGutter(
    this._diffEditorRoot,
    this._diffModel,
    this._editors,
    this._options,
    this._sashLayout,
    this._boundarySashes,
    this._instantiationService,
    this._contextKeyService,
    this._menuService,
  ) {
    _menu = _register(_menuService.createMenu(
        MenuId.DiffEditorHunkToolbar, _contextKeyService));
    _actions = observableFromEvent<Object?>(
        this, _menu.onDidChange, () => _menu.getActions());
    _hasActions = _actions.map((a, _) => (a as List).isNotEmpty);
    _showSash = derived<bool>(this, (reader) =>
        reader.read(_options.renderSideBySide) && reader.read(_hasActions));
    this.width = derived<num>(
        this, (reader) => reader.read(_hasActions) ? gutterWidth : 0);

    elements = h('div.gutter@gutter', <String, Object?>{
      'style': <String, Object?>{
        'position': 'absolute',
        'height': '100%',
        'width': '${gutterWidth}px',
      },
    }, const <Object?>[]);

    _currentDiff = derived<_Mapping?>(this, (reader) {
      final _DiffModelCarrier? model = reader.read(_diffModel);
      if (model == null) return null;
      final Map<String, Object?>? diff = reader.read(model.diff);
      final List<_Mapping>? mappings =
          diff == null ? null : diff['mappings'] as List<_Mapping>;
      final _Position? cursorPosition = reader.read(_editors.modifiedCursor);
      if (cursorPosition == null) return null;
      if (mappings == null) return null;
      for (final _Mapping m in mappings) {
        if (m.lineRangeMapping.modified.contains(cursorPosition.lineNumber)) {
          return m;
        }
      }
      return null;
    });

    _selectedDiffs = derived<List<Object?>>(this, (reader) {
      final _DiffModelCarrier? model = reader.read(_diffModel);
      if (model == null) return emptyArr;
      final Map<String, Object?>? diff = reader.read(model.diff);
      if (diff == null) return emptyArr;
      final List<_Range> selections = reader.read(_editors.modifiedSelections);
      if (selections.every((_Range s) => s.isEmpty)) return emptyArr;
      final LineRangeSet selectedLineNumbers = LineRangeSet(
          selections.map(LineRange.fromRangeInclusive).toList());
      final List<_Mapping> selectedMappings =
          (diff['mappings'] as List<_Mapping>).where((_Mapping m) {
        return m.lineRangeMapping.innerChanges != null &&
            selectedLineNumbers.intersects(m.lineRangeMapping.modified);
      }).toList();
      final List<_SelectedDiff> result = <_SelectedDiff>[];
      for (final _Mapping mapping in selectedMappings) {
        final List<RangeMapping> rangeMappings = mapping
            .lineRangeMapping.innerChanges!
            .where((RangeMapping c) => selections.any(
                (_Range s) => _Range.areIntersecting(c.modifiedRange, s)))
            .toList();
        result.add(_SelectedDiff(mapping, rangeMappings));
      }
      if (result.isEmpty ||
          result.every((_SelectedDiff r) => r.rangeMappings.isEmpty)) {
        return emptyArr;
      }
      return result;
    });

    _register(prependRemoveOnDispose(_diffEditorRoot, elements.root));

    _register(addDisposableListener(
        elements.root, EventType.CLICK, (_) => _editors.modified.focus()));

    _register(applyStyle(elements.root, <String, Object?>{
      'display': _hasActions.map((bool a, _) => a ? 'block' : 'none'),
    }));

    derivedDisposable<Object?>(this, (reader) {
      final bool showSash = reader.read(_showSash);
      if (!showSash) return null;
      return DiffEditorSash(
        _diffEditorRoot,
        _sashLayout.dimensions,
        _options.enableSplitViewResizing,
        _boundarySashes,
        derivedWithSetter<num>(
          this,
          (r) => r.read(_sashLayout.sashLeft) - gutterWidth,
          (num v, Object? tx) => _sashLayout.sashLeft.set(v + gutterWidth, tx),
        ),
        _sashLayout.resetSash,
      );
    }).recomputeInitiallyAndOnChange(_store);

    final IObservable<List<DiffGutterItem>> gutterItems =
        derived<List<DiffGutterItem>>(this, (reader) {
      final _DiffModelCarrier? model = reader.read(_diffModel);
      if (model == null) return <DiffGutterItem>[];
      final Map<String, Object?>? diffs = reader.read(model.diff);
      if (diffs == null) return <DiffGutterItem>[];

      final List<Object?> selection = reader.read(_selectedDiffs);
      if (selection.isNotEmpty) {
        final List<RangeMapping> changes = <RangeMapping>[];
        for (final Object? s in selection) {
          changes.addAll((s as _SelectedDiff).rangeMappings);
        }
        final DetailedLineRangeMapping m =
            DetailedLineRangeMapping.fromRangeMappings(changes);
        return <DiffGutterItem>[
          DiffGutterItem(
            m,
            true,
            MenuId.DiffEditorSelectionToolbar,
            null,
            model.model.originalUri,
            model.model.modifiedUri,
          ),
        ];
      }

      final _Mapping? currentDiff = reader.read(_currentDiff);
      return (diffs['mappings'] as List<_Mapping>).map((_Mapping m) {
        return DiffGutterItem(
          m.lineRangeMapping.withInnerChangesFromLineRanges(),
          identical(m.lineRangeMapping, currentDiff?.lineRangeMapping),
          MenuId.DiffEditorHunkToolbar,
          null,
          model.model.originalUri,
          model.model.modifiedUri,
        );
      }).toList();
    });

    _register(_EditorGutterStub(
      _editors.modified,
      elements.root,
      () => gutterItems.get(),
      (IObservable<DiffGutterItem> item, _ElementStub target) =>
          _instantiationService.createInstance(
              'DiffToolBar', <Object?>[item, target, this]) as DiffToolBar,
    ));

    _register(addDisposableListener(
      elements.gutter!,
      EventType.MOUSE_WHEEL,
      (Object? e) {
        final Map<String, Object?> scrollbar =
            _editors.modified.getOption(EditorOption.scrollbar)
                as Map<String, Object?>;
        if (scrollbar['handleMouseWheel'] == true) {
          _editors.modified.delegateScrollFromMouseWheelEvent(e);
        }
      },
      passive: false,
    ));
  }

  final _ElementStub _diffEditorRoot;
  final ISettableObservable<_DiffModelCarrier?> _diffModel;
  final _EditorsStub _editors;
  final _OptionsStub _options;
  final SashLayout _sashLayout;
  final IObservable<Object?> _boundarySashes;
  final _InstantiationServiceStub _instantiationService;
  final Object _contextKeyService;
  final _MenuServiceStub _menuService;

  late final _Menu _menu;
  late final IObservable<Object?> _actions;
  late final IObservable<bool> _hasActions;
  late final IObservable<bool> _showSash;
  late final IObservable<num> width;
  late final _ElementBundle elements;
  late final IObservable<_Mapping?> _currentDiff;
  late final IObservable<List<Object?>> _selectedDiffs;

  /// 1:1: `public computeStagedValue(mapping: DetailedLineRangeMapping): string`.
  String computeStagedValue(DetailedLineRangeMapping mapping) {
    final List<RangeMapping> changes = mapping.innerChanges ?? <RangeMapping>[];
    final TextModelText modified = TextModelText(_editors.modifiedModel);
    final TextModelText original = TextModelText(_editors.originalModel);
    final TextEdit edit = TextEdit(<_TextReplacement>[
      for (final RangeMapping c in changes) c.toTextEdit(modified),
    ]);
    return edit.apply(original);
  }

  /// 1:1: `layout(left: number)`.
  void layout(num left) {
    elements.gutter!.style.setStyle('left', '${_numString(left)}px');
  }
}

/// 1:1: `class DiffGutterItem implements IGutterItemInfo`.
class DiffGutterItem {
  const DiffGutterItem(
    this.mapping,
    this.showAlways,
    this.menuId,
    this.rangeOverride,
    this.originalUri,
    this.modifiedUri,
  );

  final DetailedLineRangeMapping mapping;
  final bool showAlways;
  final String menuId;
  final LineRange? rangeOverride;
  final URI originalUri;
  final URI modifiedUri;

  String get id => mapping.modified.toString();

  LineRange get range => rangeOverride ?? mapping.modified;
}

/// 1:1: `class DiffToolBar extends Disposable implements IGutterItemView`.
class DiffToolBar extends Disposable {
  DiffToolBar(
    this._item,
    _ElementStub target,
    DiffEditorGutter gutter,
    _InstantiationServiceStub instantiationService,
  ) {
    _elements = h('div.gutterItem', <String, Object?>{
      'style': <String, Object?>{'height': '20px', 'width': '34px'},
    }, <Object?>[
      h('div.background@background', const <String, Object?>{},
          const <Object?>[]),
      h('div.buttons@buttons', const <String, Object?>{}, const <Object?>[]),
    ]);
    _showAlways = _item.map((DiffGutterItem item, _) => item.showAlways);
    _menuId = _item.map((DiffGutterItem item, _) => item.menuId);
    _isSmall = observableValue<bool>(this, false);

    _register(
      instantiationService.createInstance('WorkbenchHoverDelegate', <Object?>[
        'element',
        <String, Object?>{'instantHover': true},
        <String, Object?>{
          'position': <String, Object?>{'hoverPosition': HoverPosition.RIGHT},
        },
      ]) as _HoverDelegate,
    );

    _register(appendRemoveOnDispose(target, _elements.root));

    _register(autorun((reader) {
      _elements.root.classList.toggle('noTransition', force: true);
      _elements.root.classList
          .toggle('showAlways', force: reader.read(_showAlways));
      _setTimeout(() {
        _elements.root.classList.toggle('noTransition', force: false);
      });
    }));

    _register(autorunWithStore((reader, store) {
      _elements.buttons!.replaceChildren();
      final _ActionRunnerStub runner = _ActionRunnerStub(() {
        final DiffGutterItem item = _item.read(null);
        return <String, Object?>{
          'mapping': item.mapping.toStable(),
          'originalWithModifiedChanges': gutter.computeStagedValue(item.mapping),
          'originalUri': item.originalUri.toStable(),
          'modifiedUri': item.modifiedUri.toStable(),
        };
      });
      store.add(runner);
      final _ToolbarStub toolbar = instantiationService.createInstance(
          'MenuWorkbenchToolBar', <Object?>[
        _elements.buttons!,
        reader.read(_menuId),
        <String, Object?>{
          'orientation': ActionsOrientation.VERTICAL,
          'hoverDelegate': <String, Object?>{},
          'toolbarOptions': <String, Object?>{},
          'overflowBehavior': <String, Object?>{
            'maxItems': reader.read(_isSmall) ? 1 : 3,
          },
          'hiddenItemStrategy': HiddenItemStrategy.Ignore,
          'actionRunner': <String, Object?>{},
          'menuOptions': <String, Object?>{'shouldForwardArgs': true},
        },
      ]) as _ToolbarStub;
      store.add(toolbar);
      store.add(toolbar.onDidChangeMenuItems.listen((_) {
        final OffsetRange? lastItemRange = _lastItemRange;
        if (lastItemRange != null) {
          layout(lastItemRange, _lastViewRange!);
        }
      }));
    }));
  }

  late final _ElementBundle _elements;
  final IObservable<DiffGutterItem> _item;
  late final IObservable<bool> _showAlways;
  late final IObservable<String> _menuId;
  late final ISettableObservable<bool> _isSmall;
  OffsetRange? _lastItemRange;
  OffsetRange? _lastViewRange;

  void _setTimeout(void Function() fn) {
    _emit('setTimeout', <String, Object?>{'delay': 0});
    fn();
  }

  void layout(OffsetRange itemRange, OffsetRange viewRange) {
    _lastItemRange = itemRange;
    _lastViewRange = viewRange;

    num itemHeight = _elements.buttons!.clientHeight;
    _isSmall.set(
        _item.get().mapping.original.startLineNumber == 1 &&
            itemRange.length < 30,
        null);
    itemHeight = _elements.buttons!.clientHeight;

    final num middleHeight = itemRange.length / 2 - itemHeight / 2;
    final num margin = itemHeight;
    num effectiveCheckboxTop = itemRange.start + middleHeight;

    final OffsetRange? preferredViewPortRange = OffsetRange.tryCreate(
        margin, viewRange.endExclusive - margin - itemHeight);
    final OffsetRange? preferredParentRange = OffsetRange.tryCreate(
        itemRange.start + margin,
        itemRange.endExclusive - itemHeight - margin);

    if (preferredParentRange != null &&
        preferredViewPortRange != null &&
        preferredParentRange.start < preferredParentRange.endExclusive) {
      effectiveCheckboxTop = preferredViewPortRange.clip(effectiveCheckboxTop);
      effectiveCheckboxTop = preferredParentRange.clip(effectiveCheckboxTop);
    }

    _elements.buttons!.style.setStyle(
        'top', '${_numString(effectiveCheckboxTop - itemRange.start)}px');
  }
}

/// 1:1: `export interface DiffEditorSelectionHunkToolbarContext`.
class DiffEditorSelectionHunkToolbarContext {
  const DiffEditorSelectionHunkToolbarContext(
    this.mapping,
    this.originalWithModifiedChanges,
    this.modifiedUri,
    this.originalUri,
  );

  final DetailedLineRangeMapping mapping;
  final String originalWithModifiedChanges;
  final URI modifiedUri;
  final URI originalUri;
}

// ---------------------------------------------------------------------------
// replay configurators
// ---------------------------------------------------------------------------

class _Context {
  late final DiffEditorGutter widget;
  late final _Menu menu;
  late final _EditorsStub editors;
  late final _OptionsStub options;
  late final SashLayout sashLayout;
  late final _EditorGutterStub gutter;
  late final _DiffModelState diffModelState;
  List<DiffToolBar> views = <DiffToolBar>[];
  Object? buttonTop;
  Object? isSmall;
}

Map<String, Object?> _map(Object? value) {
  if (value is! Map) return <String, Object?>{};
  return value.cast<String, Object?>();
}

_Context _makeContext(Map<String, Object?> config) {
  _deriveds.clear();
  _autoruns.clear();
  _autorunCounter = 0;
  _registrations = 0;
  _events.clear();
  _allToolbars.clear();
  _allActionRunners.clear();
  _buttonHeight = config['buttonHeight'] as int? ?? 20;
  _initialMenuActions = ((config['actions'] as List?) ?? const <Object?>[])
      .map((Object? a) => a.toString())
      .toList();

  final _ElementStub root = _ElementStub('diffEditorRoot');
  const String contextKey = 'contextKey';
  final _EditorsStub editors = _EditorsStub(config);
  final _DiffModelState diffModelState = _DiffModelState(config);
  final _OptionsStub options = _OptionsStub(config);
  final SashLayout sashLayout = SashLayout(
    sashLeftValue: config['sashLeft'] as num? ?? 150,
    height: config['height'] as num? ?? 400,
    width: config['width'] as num? ?? 300,
  );
  final _Obs<Object?> boundarySashes = _Obs<Object?>(config['boundarySashes']);

  final DiffEditorGutter widget = DiffEditorGutter(
    root,
    diffModelState.observable,
    editors,
    options,
    sashLayout,
    boundarySashes,
    _instantiationService,
    contextKey,
    _menuService,
  );

  final _Context ctx = _Context()
    ..widget = widget
    ..menu = widget._menu
    ..editors = editors
    ..options = options
    ..sashLayout = sashLayout
    ..diffModelState = diffModelState;
  ctx.gutter = widget._store.items
      .whereType<_EditorGutterStub>()
      .first;
  return ctx;
}

Map<String, Object?> _snapshot(String label, _Context ctx) {
  final DiffEditorGutter w = ctx.widget;
  final List<DiffGutterItem> items = ctx.gutter.peekItems();
  final Map<String, Object?> state = <String, Object?>{
    'label': label,
    'actions': ctx.menu.getActions(),
    'hasActions': w._hasActions.get(),
    'showSash': w._showSash.get(),
    'width': w.width.get(),
    'currentDiff': w._currentDiff.get()?.toStable(),
    'selectedDiffs': [
      for (final Object? s in w._selectedDiffs.get())
        (s as _SelectedDiff).toStable(),
    ],
    'gutterItems': [
      for (final DiffGutterItem item in items) _stableItem(item),
    ],
    'staged': [
      for (final _Mapping m in ctx.diffModelState.mappings)
        w.computeStagedValue(m.lineRangeMapping),
    ],
    'sashLeft': ctx.sashLayout.sashLeft.get(),
    'registrations': _registrations,
    'buttonTop': ctx.buttonTop,
    'isSmall': ctx.isSmall,
  };
  final List<Object?> trace = List<Object?>.from(_events);
  _events.clear();
  return <String, Object?>{
    'label': label,
    'trace': trace,
    'state': state,
  };
}

void _applyStep(Map<String, Object?> step, _Context ctx) {
  if (step.containsKey('actions')) {
    ctx.menu.setActions(
        (step['actions'] as List).map((Object? a) => a.toString()).toList());
    _emit('setActions', <String, Object?>{'actions': step['actions']});
  }
  if (step['fireMenu'] == true) ctx.menu.fireChange();
  if (step.containsKey('renderSideBySide')) {
    (ctx.options.renderSideBySide as _Obs<bool>)
        .set(step['renderSideBySide'] as bool);
  }
  if (step.containsKey('enableSplitViewResizing')) {
    (ctx.options.enableSplitViewResizing as _Obs<bool>)
        .set(step['enableSplitViewResizing'] as bool);
  }
  if (step.containsKey('sashLeft')) {
    ctx.sashLayout.sashLeft.set(step['sashLeft'] as num);
  }
  if (step['resetSash'] == true) ctx.sashLayout.resetSash();
  if (step.containsKey('cursor')) {
    ctx.editors.modifiedCursor.set(step['cursor'] == null
        ? null
        : _Position(step['cursor'] as int));
  }
  if (step.containsKey('selections')) {
    ctx.editors.modifiedSelections.set((step['selections'] as List)
        .map((Object? s) => _mkRange(s as List<Object?>))
        .toList());
  }
  if (step.containsKey('diff') && step['diff'] == null) {
    ctx.diffModelState.diff.set(null);
    _emit('setDiff', <String, Object?>{'diff': null});
  }
  if (step.containsKey('mappings')) {
    final List<_Mapping> mappings = (step['mappings'] as List)
        .map((Object? m) => _Mapping(_map(m)))
        .toList();
    ctx.diffModelState.mappings = mappings;
    ctx.diffModelState.diff.set(<String, Object?>{'mappings': mappings});
    _emit('setDiff', <String, Object?>{
      'mappings': [
        for (final _Mapping m in mappings) m.toStable(),
      ],
    });
  }
  if (step['noModel'] == true) {
    ctx.widget._diffModel.set(null);
    _emit('setModel', <String, Object?>{'model': null});
  }
  if (step.containsKey('buttonHeight')) {
    _buttonHeight = step['buttonHeight'] as int;
  }
  if (step.containsKey('handleMouseWheel')) {
    ctx.editors.modified.setHandleMouseWheel(step['handleMouseWheel'] as bool);
  }
  if (step['click'] == true) {
    for (final _Listener l in ctx.widget.elements.root._listeners) {
      if (l.type == EventType.CLICK) l.listener(<String, Object?>{});
    }
  }
  if (step.containsKey('wheel')) {
    for (final _Listener l in ctx.widget.elements.gutter!._listeners) {
      if (l.type == EventType.MOUSE_WHEEL) {
        l.listener(<String, Object?>{
          'deltaY': _map(step['wheel'])['deltaY'],
        });
      }
    }
  }
  if (step['fireMenuItems'] == true) {
    for (final _ToolbarStub toolbar in _allToolbars) {
      toolbar.fireMenuItemsChanged();
    }
  }
  if (step['createViews'] == true) {
    ctx.views = <DiffToolBar>[];
    final List<DiffGutterItem> items = ctx.gutter.peekItems();
    for (final DiffGutterItem item in items) {
      ctx.views.add(ctx.gutter.createView(item));
    }
  }
  if (step['actionRunner'] == true) {
    for (final _ActionRunnerStub runner in _allActionRunners) {
      runner.runAction();
    }
  }
  if (step.containsKey('layout')) {
    final Map<String, Object?> spec = _map(step['layout']);
    for (final DiffToolBar view in ctx.views) {
      view.layout(
        OffsetRange((spec['item'] as List<Object?>)[0] as num,
            (spec['item'] as List<Object?>)[1] as num),
        OffsetRange((spec['view'] as List<Object?>)[0] as num,
            (spec['view'] as List<Object?>)[1] as num),
      );
      ctx.buttonTop = view._elements.buttons!.style['top'];
      ctx.isSmall = view._isSmall.get();
    }
  }
}

Map<String, Object?> _runScenario(Map<String, dynamic> config) {
  final _Context ctx = _makeContext(config);
  final List<Object?> snapshots = <Object?>[_snapshot('init', ctx)];
  for (final Object? rawStep in (config['steps'] as List?) ?? const <Object?>[]) {
    final Map<String, Object?> step = _map(rawStep);
    _applyStep(step, ctx);
    snapshots.add(_snapshot(step['label'] as String, ctx));
  }
  return <String, Object?>{'snapshots': snapshots};
}

Map<String, Object?> replayScenario(
    String category, Map<String, dynamic> config) {
  switch (category) {
    case 'meta':
      return <String, Object?>{
        'exports': <Object?>['DiffEditorGutter'],
      };
    case 'scenario':
      return _runScenario(config);
    default:
      throw StateError('unknown category $category');
  }
}
