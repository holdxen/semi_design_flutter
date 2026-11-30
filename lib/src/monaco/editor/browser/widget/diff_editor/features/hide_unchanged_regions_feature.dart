// 1:1 port of
// vscode/src/vs/editor/browser/widget/diff_editor/features/hideUnchangedRegionsFeature.ts
//
// File-local carriers/replay configurators mirror the truth harness seams:
// DOM/h/$/reset/listeners/hover/icons/MarkdownString/Codicon/ThemeIcon/localize,
// observables, editors/models/options, outline source factory, view zones,
// overlay widgets/decorations/utils, symbols/kinds and region/line ranges.

// ---------------------------------------------------------------------------
// reactive carrier
// ---------------------------------------------------------------------------

class _Reader {
  _DisposableStore? store;

  final Set<Object> deps = <Object>{};

  T read<T>(IObservable<T> observable) {
    deps.add(observable);
    return observable.get();
  }
}

abstract class IObservable<T> {
  int get version;
  T get();
  T read(_Reader? reader);
  IObservable<R> map<R>(R Function(T value, _Reader? reader) fn, [Object? owner]);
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
  _DisposableStore? _store;

  @override
  int get version => _version;

  bool get isDirty => _dirty;

  @override
  T get() {
    if (_dirty) {
      if (_store != null) _store!.dispose();
      final _Reader reader = _Reader()..store = _DisposableStore();
      _cache = _compute(reader);
      deps
        ..clear()
        ..addAll(reader.deps);
      _store = reader.store;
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

final List<Object?> _events = <Object?>[];
int _registrations = 0;

void _emit(String kind, [Map<String, Object?>? data]) {
  _events.add(<String, Object?>{...?data, 'kind': kind});
}

class _Event {
  _Event(this.label);

  final String label;
  final List<void Function(Object?)> _listeners = <void Function(Object?)>[];

  _IDisposable listen(void Function(Object?) listener) {
    _listeners.add(listener);
    _emit('event.listen', <String, Object?>{'target': label});
    return _Disposable(() => _listeners.remove(listener));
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
  _DisposableStore? _store;
  bool disposed = false;

  @override
  void dispose() {
    disposed = true;
    if (_store != null) _store!.dispose();
  }

  void run() {
    if (disposed) return;
    _emit('autorun.run', <String, Object?>{'id': id});
    if (_store != null) _store!.dispose();
    final _Reader reader = _Reader()..store = _DisposableStore();
    fn(reader);
    _store = reader.store;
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
      if (dep is IObservable && dep.version > (a.seen[dep] ?? 0)) {
        dirty = true;
        break;
      }
    }
    if (dirty) a.run();
  }
}

ISettableObservable<T> observableValue<T>(Object? owner, T value) =>
    _Obs<T>(value);

IObservable<T> derived<T>(Object? owner, T Function(_Reader reader) compute) =>
    _Derived<T>(compute);

Object? transaction(Object? Function(Object? tx) fn) => fn(null);

String? _sourceTag(Object? value) {
  if (value is IDiffEditorBreadcrumbsSource) return value.tag;
  return null;
}

class _DerivedDisposable<T> {
  _DerivedDisposable(this._derived);

  final _Derived<T> _derived;
  Object? _current;
  bool _initialized = false;

  T read(_Reader? reader) {
    final T next = _derived.read(reader);
    _track(next);
    return next;
  }

  T get() {
    final T next = _derived.get();
    _track(next);
    return next;
  }

  void _track(Object? next) {
    if (!_initialized) {
      _initialized = true;
      _current = next;
      if (next != null) {
        _emit('outline.create', <String, Object?>{'tag': _sourceTag(next)});
      }
      return;
    }
    if (identical(_current, next)) return;
    final Object? previous = _current;
    if (previous is IDiffEditorBreadcrumbsSource) {
      previous.dispose();
      _emit('outline.dispose', <String, Object?>{'tag': previous.tag});
    }
    _current = next;
    _emit('outline.create', <String, Object?>{'tag': _sourceTag(next)});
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
// DOM / icons / localize / utils carrier
// ---------------------------------------------------------------------------

class EventType {
  static const String CLICK = 'click';
  static const String KEY_DOWN = 'keydown';
  static const String DBLCLICK = 'dblclick';
}

class EditorOption {
  static const String lineHeight = 'lineHeight';
}

class CursorChangeReason {
  static const int NotKnown = 0;
  static const int ContentFlush = 1;
}

class SymbolKind {
  static const int File = 0;
  static const int Module = 1;
  static const int Namespace = 2;
  static const int Package = 3;
  static const int Class = 4;
  static const int Method = 5;
  static const int Property = 6;
  static const int Field = 7;
  static const int Constructor = 8;
  static const int Enum = 9;
  static const int Interface = 10;
  static const int Function = 11;
  static const int Variable = 12;
  static const int Constant = 13;
  static const int String = 14;
}

class _Icon {
  const _Icon(this.id);

  final String id;

  Object toStable() => id;
}

class Codicon {
  static const _Icon fold = _Icon('fold');
  static const _Icon unfold = _Icon('unfold');
  static const _Icon chevronRight = _Icon('chevronRight');
}

class ThemeIcon {
  static String asClassName(_Icon icon) {
    _emit('themeIcon.asClassName', <String, Object?>{'icon': icon.id});
    return 'codicon-${icon.id}';
  }
}

class SymbolKinds {
  static _Icon toIcon(int kind) {
    final String id = (kind == SymbolKind.Function || kind == SymbolKind.Method)
        ? 'symbolMethod'
        : kind == SymbolKind.Class
            ? 'symbolClass'
            : (kind == SymbolKind.Variable || kind == SymbolKind.Constant)
                ? 'symbolVariable'
                : 'symbolProperty';
    _emit('symbolKind.toIcon', <String, Object?>{'kind': kind, 'icon': id});
    return _Icon(id);
  }
}

class MarkdownString {
  MarkdownString(this.value, this.options) {
    _emit('markdown.create', <String, Object?>{
      'value': _stable(value),
      'options': _stable(options),
    });
  }

  Object? value;
  Map<String, Object?>? options;

  MarkdownString appendMarkdown(String text) {
    _emit('markdown.append', <String, Object?>{'text': text});
    value = ((value as String?) ?? '') + text;
    return this;
  }

  Map<String, Object?> toStable() => <String, Object?>{
        'value': value,
        'options': _stable(options),
      };
}

String localize(String key, String message, [List<Object?>? args]) {
  final List<Object?> values = args ?? const <Object?>[];
  _emit('localize', <String, Object?>{
    'key': key,
    'message': message,
    'args': _stable(values),
  });
  return message.replaceAllMapped(RegExp(r'\{(\d+)\}'), (Match m) {
    final int index = int.parse(m.group(1)!);
    return index < values.length ? values[index].toString() : m.group(0)!;
  });
}

_ElementStub renderIcon(_Icon icon) {
  _emit('renderIcon', <String, Object?>{'icon': icon.id});
  return _ElementStub('icon:${icon.id}');
}

List<_ElementStub> renderLabelWithIcons(String text) {
  _emit('renderLabelWithIcons', <String, Object?>{'text': text});
  return <_ElementStub>[_ElementStub('label:$text')];
}

class _StyleStub {
  _StyleStub(this.label, [Map<String, Object?>? initial]) {
    if (initial != null) _data.addAll(initial);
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
      'value': _stable(value),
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
      : style = _StyleStub(label, style) {
    classList = _ClassListStub(label);
  }

  final String label;
  final _StyleStub style;
  late final _ClassListStub classList;
  final List<Object> children = <Object>[];
  final List<_Listener> _listeners = <_Listener>[];
  final Map<String, Object?> _attributes = <String, Object?>{};
  String textContent = '';
  int? _tabIndex;
  String? _innerText;

  int? get tabIndex => _tabIndex;
  set tabIndex(int? value) {
    _tabIndex = value;
    _emit('setProperty', <String, Object?>{
      'target': label,
      'key': 'tabIndex',
      'value': _stable(value),
    });
  }

  String? get innerText => _innerText;
  set innerText(String? value) {
    _innerText = value;
    _emit('setProperty', <String, Object?>{
      'target': label,
      'key': 'innerText',
      'value': _stable(value),
    });
  }

  void setAttribute(String name, Object? value) {
    _attributes[name] = value;
    _emit('setAttribute', <String, Object?>{
      'target': label,
      'name': name,
      'value': _stable(value),
    });
  }

  Object? getAttribute(String name) {
    _emit('getAttribute', <String, Object?>{'target': label, 'name': name});
    return _attributes[name];
  }

  void appendChild(_ElementStub child) {
    _emit('appendChild', <String, Object?>{
      'parent': label,
      'child': child.label,
    });
    children.add(child);
  }

  void replaceChildren() {
    _emit('replaceChildren', <String, Object?>{'target': label});
    children.clear();
  }

  void addEventListener(String type, void Function(Object?) listener,
      [Map<String, Object?>? options]) {
    _listeners.add(_Listener(type, listener, options));
  }

  Object toStable() => label;
}

class _Listener {
  const _Listener(this.type, this.listener, this.options);

  final String type;
  final void Function(Object?) listener;
  final Map<String, Object?>? options;
}

class _TextChild {
  const _TextChild(this.text);

  final String text;
}

class _HChild {
  const _HChild(this.root, this.text);

  final Object root;
  final String? text;
}

class _ElementBundle {
  _ElementBundle(this.root, this._refs);

  final _ElementStub root;
  final Map<String, Object?> _refs;

  Object? operator [](String key) => _refs[key];
}

String _childText(Object child) => child is _ElementStub
    ? child.textContent
    : child is _ElementBundle
        ? child.root.textContent
        : child is _TextChild
            ? child.text
            : '';

String _childLabel(Object child) => child is _ElementStub
    ? child.label
    : child is _ElementBundle
        ? child.root.label
        : child is _TextChild
            ? child.text
            : child.toString();

_ElementBundle h(Object? attrsOrChildren, [List<Object?>? children]) {
  Map<String, Object?> attrs = const <String, Object?>{};
  if (attrsOrChildren is List) {
    children = attrsOrChildren;
  } else if (attrsOrChildren is Map) {
    attrs = attrsOrChildren.cast<String, Object?>();
  }
  final List<_HChild> built = (children ?? const <Object?>[]).map((Object? c) {
    if (c is _ElementBundle) return _HChild(c, null);
    if (c is String) return _HChild(_TextChild(c), c);
    if (c is _ElementStub) return _HChild(c, null);
    return _HChild(c!, null);
  }).toList();

  final String tag = attrs['__tag'] as String? ?? '';
  final Map<String, Object?> style =
      (attrs['style'] as Map?)?.cast<String, Object?>() ??
          <String, Object?>{};
  final _ElementStub el = _ElementStub(tag, style);
  el.textContent = built
      .map((_HChild c) => c.text ?? _childText(c.root))
      .join();
  final Map<String, Object?> refs = <String, Object?>{'root': el};
  final List<String> parts = tag.split('@');
  if (parts.length > 1) refs[parts[1]] = el;
  for (final String key in attrs.keys) {
    if (key != 'style' && key != '__tag') refs[key] = attrs[key];
  }
  for (final _HChild child in built) {
    if (child.text != null) refs['text'] = child.text;
    if (child.root is _ElementBundle) {
      final _ElementBundle bundle = child.root as _ElementBundle;
      for (final MapEntry<String, Object?> entry in bundle._refs.entries) {
        if (entry.key != 'root') refs[entry.key] = entry.value;
      }
    }
  }
  el.children.addAll(built.map((_HChild c) => c.root is _ElementBundle
      ? (c.root as _ElementBundle).root
      : c.root));
  final List<String> refNames = refs.keys.toList()..sort();
  _emit('h.create', <String, Object?>{
    'tag': tag,
    'style': _stable(style),
    'refs': refNames,
    'children': built.map((_HChild c) => _childLabel(c.root)).toList(),
  });
  if (tag == 'div.breadcrumb-item') _allBreadcrumbs.add(el);
  return _ElementBundle(el, refs);
}

_ElementBundle _h(String tag, Object? attrsOrChildren,
    [List<Object?>? children]) {
  if (attrsOrChildren is List) children = attrsOrChildren;
  return h(<String, Object?>{'__tag': tag, ...?_asMap(attrsOrChildren)},
      children);
}

Map<String, Object?>? _asMap(Object? value) {
  if (value is Map) return value.cast<String, Object?>();
  return null;
}

_ElementBundle _widgetRoot() =>
    _h('div.diff-hidden-lines-widget', const <Object?>[], const <Object?>[]);

_ElementStub $(String tag, Map<String, Object?>? attrs, List<Object?> children) {
  final _ElementStub el = _ElementStub(tag);
  el.textContent = children
      .whereType<String>()
      .join();
  _emit('\$.create', <String, Object?>{
    'tag': tag,
    'attrs': _stable(attrs ?? const <String, Object?>{}),
    'children': _stable(children),
  });
  if (tag == 'span') _allSpans.add(el);
  return el;
}

void reset(_ElementStub node, [List<Object?> children = const <Object?>[]]) {
  _emit('reset', <String, Object?>{'target': node.label, 'children': _stable(children)});
  node.children
    ..clear()
    ..addAll(children.whereType<_ElementStub>());
}

_IDisposable addDisposableListener(
  _ElementStub target,
  String type,
  void Function(Object?) listener, [
  Map<String, Object?>? options,
]) {
  final Object? passive = options == null ? null : options['passive'];
  _emit('listener.add', <String, Object?>{
    'target': target.label,
    'type': type,
    'passive': passive,
  });
  target.addEventListener(type, listener, options);
  return _Disposable(() {});
}

final Map<String, _ElementStub> _windows = <String, _ElementStub>{};
final List<_ElementStub> _allSpans = <_ElementStub>[];
final List<_ElementStub> _allBreadcrumbs = <_ElementStub>[];

_ElementStub getWindow(_ElementStub node) {
  _emit('getWindow', <String, Object?>{'target': node.label});
  return _windows.putIfAbsent(node.label, () => _ElementStub('window'));
}

String _kebab(String key) => key.replaceAllMapped(
    RegExp(r'[A-Z]'), (Match m) => '-${m.group(0)!.toLowerCase()}');

_IDisposable applyStyle(
    _ElementStub domNode, Map<String, Object?> style) {
  return autorun((_Reader reader) {
    final Map<String, Object?> out = <String, Object?>{};
    for (final MapEntry<String, Object?> entry in style.entries) {
      Object? val = entry.value;
      if (val is IObservable) val = val.read(reader);
      if (val is num) val = '${_numString(val)}px';
      out[_kebab(entry.key)] = val;
    }
    _emit('applyStyle', <String, Object?>{
      'target': domNode.label,
      'style': _stable(out),
    });
    domNode.style.setSilently(out);
  });
}

_IDisposable applyObservableDecorations(
    _EditorStub editor, IObservable<List<Object?>> decorations) {
  return autorun((_Reader reader) {
    _emit('decorations.set', <String, Object?>{
      'editor': editor.label,
      'decorations': _stable(decorations.read(reader)),
    });
  });
}

// ---------------------------------------------------------------------------
// ranges / positions / stable carrier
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

  static _Range fromPositions(Position a, [Position? b]) =>
      _Range(a.lineNumber, a.column, (b ?? a).lineNumber, (b ?? a).column);

  List<Object?> toStable() => <Object?>[
        startLineNumber,
        startColumn,
        endLineNumber,
        endColumn,
      ];
}

class Position {
  const Position(this.lineNumber, [this.column = 1]);

  final int lineNumber;
  final int column;

  Object toStable() => <String, Object?>{'lineNumber': lineNumber};
}

class Range {
  static _Range fromPositions(Position a, [Position? b]) =>
      _Range.fromPositions(a, b);
}

class LineRange {
  const LineRange(this.startLineNumber, this.endLineNumberExclusive);

  final num startLineNumber;
  final num endLineNumberExclusive;

  static LineRange ofLength(num startLineNumber, num length) =>
      LineRange(startLineNumber, startLineNumber + length);

  num get length => endLineNumberExclusive - startLineNumber;

  bool contains(num lineNumber) =>
      startLineNumber <= lineNumber && lineNumber < endLineNumberExclusive;

  _Range toInclusiveRange() =>
      _Range(startLineNumber as int, 1, (endLineNumberExclusive - 1) as int, 9007199254740991);

  List<Object?> toStable() => <Object?>[startLineNumber, endLineNumberExclusive];
}

num _jsRound(num value) => (value + 0.5).floor();

Object? _stable(Object? value) {
  if (value == null) return null;
  if (value is num || value is String || value is bool) return value;
  if (value is Function) return '[Function]';
  if (value is List) {
    return <Object?>[for (final Object? item in value) _stable(item)];
  }
  if (value is Map) {
    final List<String> keys = value.keys.map((Object? k) => k.toString()).toList()
      ..sort();
    return <String, Object?>{
      for (final String key in keys)
        if (value[key] is! Function) key: _stable(value[key]),
    };
  }
  if (value is IObservable) return _stable(value.get());
  if (value is _ElementStub) return value.toStable();
  if (value is _Icon) return value.toStable();
  if (value is _Range) return value.toStable();
  if (value is LineRange) return value.toStable();
  if (value is Position) return value.toStable();
  if (value is MarkdownString) return value.toStable();
  if (value is _PlaceholderViewZone) return value.toStable();
  if (value is _BreadcrumbItem) return value.toStable();
  if (value is _BreadcrumbsSource) return value.toStable();
  if (value is _UnchangedRegionStub) return value.toStable();
  if (value is _DiffModelStub) return value.toStable();
  if (value is _EditorStub) return value.toStable();
  if (value is _OptionsStub) return value.toStable();
  if (value is _TextModel) return value.toStable();
  final Object? converted = switch (value) {
    _WithStable() => value.toStable(),
    _ => null,
  };
  return converted == null ? value : _stable(converted);
}

mixin _WithStable {
  Object? toStable();
}

// ---------------------------------------------------------------------------
// view zones / overlay widgets / hover / instantiation carrier
// ---------------------------------------------------------------------------

class _PlaceholderViewZone {
  _PlaceholderViewZone(this.afterLineNumber, this.height) {
    _emit('viewZone.create', <String, Object?>{
      'afterLineNumber': _stable(afterLineNumber),
      'height': height,
    });
  }

  final IObservable<num> afterLineNumber;
  final num height;

  Map<String, Object?> toStable() => <String, Object?>{
        'afterLineNumber': _stable(afterLineNumber),
        'height': height,
      };
}

final List<_ViewZoneOverlayWidget> _allWidgets = <_ViewZoneOverlayWidget>[];

class _ViewZoneOverlayWidget extends Disposable {
  _ViewZoneOverlayWidget(this.editor, this.viewZone, _ElementStub domNode) {
    final String kind = this is CollapsedCodeOverlayWidget
        ? 'collapsed'
        : this is CompactCollapsedCodeOverlayWidget
            ? 'compact'
            : 'unknown';
    _emit('overlayWidget.create', <String, Object?>{
      'kind': kind,
      'editor': _stable(editor),
      'viewZone': _stable(viewZone),
      'root': domNode.label,
    });
    _allWidgets.add(this);
  }

  final _EditorStub editor;
  final _PlaceholderViewZone viewZone;
  String get kind => this is CollapsedCodeOverlayWidget
      ? 'collapsed'
      : this is CompactCollapsedCodeOverlayWidget
          ? 'compact'
          : 'unknown';
  bool? get hideFlag => switch (this) {
        CollapsedCodeOverlayWidget w => w._hide,
        CompactCollapsedCodeOverlayWidget w => w._hide,
        _ => null,
      };
  bool? get compactControlFlag => switch (this) {
        CollapsedCodeOverlayWidget w => w._compactControl,
        _ => null,
      };
}

class _HoverService {
  _IDisposable setupDelayedHover(_ElementStub node, Object? options) {
    final Object? content = options is Map ? options['content'] : null;
    _emit('hover.setup', <String, Object?>{
      'target': node.label,
      'content': _stable(content),
    });
    return _Disposable(() {});
  }
}

final _HoverService _hoverService = _HoverService();

class _InstantiationService {
  Object createInstance(String className, List<Object?> args) {
    if (className == 'CollapsedCodeOverlayWidget') {
      args = <Object?>[...args, _hoverService];
    }
    final List<Object?> traceArgs = <Object?>[
      for (final Object? arg in args) _traceArg(arg),
    ];
    _emit('instantiation.createInstance', <String, Object?>{
      'class': className,
      'args': _stable(traceArgs),
    });
    switch (className) {
      case 'CollapsedCodeOverlayWidget':
        return CollapsedCodeOverlayWidget(
          _widgetRoot(),
          args[0] as _EditorStub,
          args[1] as _PlaceholderViewZone,
          args[2] as _UnchangedRegionStub,
          args[3] as LineRange,
          args[4] as bool,
          args[5] as IDiffEditorBreadcrumbsSource,
          args[6] as void Function(num),
          args[7] as _OptionsStub,
          args[8] as void Function(num, void Function())?,
          args[9] as bool,
        );
      default:
        throw StateError('unknown instance $className');
    }
  }
}

Object? _traceArg(Object? value) {
  if (identical(value, _hoverService)) return '<hoverService>';
  if (value is _InstantiationService) return '<instantiationService>';
  return value;
}

class _BreadcrumbItem {
  const _BreadcrumbItem(this.name, this.kind, this.startLineNumber);

  final String name;
  final int kind;
  final int startLineNumber;

  Map<String, Object?> toStable() => <String, Object?>{
        'name': name,
        'kind': kind,
        'startLineNumber': startLineNumber,
      };
}

abstract class IDiffEditorBreadcrumbsSource implements _IDisposable {
  String get tag;
  List<_BreadcrumbItem> getBreadcrumbItems(LineRange startRange, _Reader? reader);
  List<_BreadcrumbItem> getAt(num lineNumber, _Reader? reader);
  @override
  void dispose();
}

class _BreadcrumbsSource implements IDiffEditorBreadcrumbsSource {
  _BreadcrumbsSource(this.tag, this._items);

  @override
  final String tag;
  final List<_BreadcrumbItem> _items;

  @override
  void dispose() {}

  @override
  List<_BreadcrumbItem> getBreadcrumbItems(LineRange startRange, _Reader? reader) {
    final List<_BreadcrumbItem> result = _items
        .where((_BreadcrumbItem i) => startRange.contains(i.startLineNumber))
        .toList();
    _emit('breadcrumb.getItems', <String, Object?>{
      'tag': tag,
      'range': _stable(startRange),
      'count': result.length,
    });
    return result;
  }

  @override
  List<_BreadcrumbItem> getAt(num lineNumber, _Reader? reader) {
    final List<_BreadcrumbItem> result = _items
        .where((_BreadcrumbItem i) => i.startLineNumber == lineNumber)
        .toList();
    _emit('breadcrumb.getAt', <String, Object?>{
      'tag': tag,
      'lineNumber': lineNumber,
      'count': result.length,
    });
    return result;
  }

  Map<String, Object?> toStable() => <String, Object?>{'tag': tag};
}

typedef _BreadcrumbsFactory = IDiffEditorBreadcrumbsSource Function(
    _TextModel? model);

List<_BreadcrumbItem> _currentBreadcrumbItems = <_BreadcrumbItem>[];

_BreadcrumbsFactory _makeFactory(String tag) {
  return (_TextModel? model) {
    _emit('breadcrumbs.factory', <String, Object?>{
      'tag': tag,
      'model': _stable(model),
    });
    return _BreadcrumbsSource(tag, _currentBreadcrumbItems.toList());
  };
}

final _BreadcrumbsFactory _defaultFactory = (_TextModel? model) {
  _emit('breadcrumbs.factory', <String, Object?>{
    'tag': 'default',
    'model': _stable(model),
  });
  return _BreadcrumbsSource('default', const <_BreadcrumbItem>[]);
};

// ---------------------------------------------------------------------------
// editors / options / regions / diff model carrier
// ---------------------------------------------------------------------------

class _SelectionSpec {
  const _SelectionSpec(this.startLineNumber, this.startColumn,
      this.endLineNumber, this.endColumn);

  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;

  Position getStartPosition() => Position(startLineNumber, startColumn);
  Position getEndPosition() => Position(endLineNumber, endColumn);
}

class _TextModel {
  _TextModel(this.label, this._lineCount);

  final String label;
  final num Function() _lineCount;

  num getLineCount() => _lineCount();

  Object toStable() => label;
}

class _EditorStub {
  _EditorStub(this.label, this._cursorEmitter, this._mouseUpEmitter,
      this._config, this._hiddenAreas, this._scrollTop, this._selections,
      this._textModel);

  final String label;
  final _Event _cursorEmitter;
  final _Event _mouseUpEmitter;
  final Map<String, Object?> _config;
  final Map<String, List<Object?>> _hiddenAreas;
  final Map<String, num> _scrollTop;
  final Map<String, List<_SelectionSpec>> _selections;
  final _TextModel _textModel;
  late final _ElementStub domNode = _ElementStub('$label.domNode');

  _Event get onDidChangeCursorPosition => _cursorEmitter;
  _Event get onMouseUp => _mouseUpEmitter;

  List<_SelectionSpec> getSelections() => _selections[label] ?? const <_SelectionSpec>[];

  void setHiddenAreas(List<_Range?> areas) {
    _emit('setHiddenAreas', <String, Object?>{
      'editor': label,
      'areas': _stable(areas),
    });
    _hiddenAreas[label] = areas.map((_Range? a) => a?.toStable()).toList();
  }

  Object getOption(String option) {
    _emit('editor.getOption', <String, Object?>{'option': option});
    return _config['lineHeight'] ?? 20;
  }

  _ElementStub getDomNode() {
    _emit('editor.getDomNode', <String, Object?>{'editor': label});
    return domNode;
  }

  num getScrollTop() => _scrollTop[label] ?? 0;

  void setScrollTop(num value) {
    _emit('setScrollTop', <String, Object?>{
      'editor': label,
      'value': _stable(value),
    });
    _scrollTop[label] = value;
  }

  _TextModel getModel() => _textModel;

  num getTopForLineNumber(num lineNumber) {
    _emit('getTopForLineNumber', <String, Object?>{'lineNumber': lineNumber});
    return lineNumber * 20;
  }

  num getContentHeight() {
    _emit('getContentHeight');
    return (_config['contentHeight'] as num?) ?? 600;
  }

  Object toStable() => label;
}

class _OptionsStub {
  _OptionsStub(Map<String, Object?> config)
      : renderSideBySide = observableValue<bool>(
            null, config['renderSideBySide'] != false),
        compactMode = observableValue<bool>(null, config['compactMode'] == true),
        hideUnchangedRegionsRevealLineCount = observableValue<num>(null,
            (config['revealLineCount'] as num?) ?? 10);

  final ISettableObservable<bool> renderSideBySide;
  final ISettableObservable<bool> compactMode;
  final ISettableObservable<num> hideUnchangedRegionsRevealLineCount;

  Map<String, Object?> toStable() => <String, Object?>{
        'compactMode': compactMode.get(),
        'hideUnchangedRegionsRevealLineCount':
            hideUnchangedRegionsRevealLineCount.get(),
        'renderSideBySide': renderSideBySide.get(),
      };
}

class _RegionObs extends _Obs<Object?> {
  _RegionObs(Object? value, this.region, this.key) : super(value);

  final _UnchangedRegionStub region;
  final String key;

  @override
  void set(Object? value, [Object? tx]) {
    _emit('region.set', <String, Object?>{
      'key': key,
      'region': _stable(region),
      'value': _stable(value),
    });
    super.set(value, tx);
  }
}

class _UnchangedRegionStub {
  _UnchangedRegionStub(Map<String, Object?> spec, this.index)
      : originalLineNumber = (spec['original'] as num?) ?? 0,
        modifiedLineNumber = (spec['modified'] as num?) ?? 0,
        lineCount = (spec['count'] as num?) ?? 0 {
    visibleLineCountTop =
        _RegionObs((spec['top'] as num?) ?? 0, this, 'visibleLineCountTop');
    visibleLineCountBottom =
        _RegionObs((spec['bottom'] as num?) ?? 0, this, 'visibleLineCountBottom');
    isDragged = _RegionObs(spec['dragged'], this, 'isDragged');
    _shouldHideControls = derived<bool>(null, (_Reader reader) =>
        (visibleLineCountTop.read(reader) as num) +
                (visibleLineCountBottom.read(reader) as num) ==
            lineCount &&
        isDragged.read(reader) == null);
  }

  final int index;
  final num originalLineNumber;
  final num modifiedLineNumber;
  final num lineCount;
  late final _RegionObs visibleLineCountTop;
  late final _RegionObs visibleLineCountBottom;
  late final _RegionObs isDragged;
  late final IObservable<bool> _shouldHideControls;
  bool draggedEnded = false;

  LineRange get originalUnchangedRange =>
      LineRange.ofLength(originalLineNumber, lineCount);
  LineRange get modifiedUnchangedRange =>
      LineRange.ofLength(modifiedLineNumber, lineCount);

  bool shouldHideControls(_Reader? reader) => _shouldHideControls.read(reader);

  LineRange getHiddenOriginalRange(_Reader? reader) {
    final num top = visibleLineCountTop.read(reader) as num;
    final num bottom = visibleLineCountBottom.read(reader) as num;
    return LineRange.ofLength(
        originalLineNumber + top, lineCount - top - bottom);
  }

  LineRange getHiddenModifiedRange(_Reader? reader) {
    final num top = visibleLineCountTop.read(reader) as num;
    final num bottom = visibleLineCountBottom.read(reader) as num;
    return LineRange.ofLength(
        modifiedLineNumber + top, lineCount - top - bottom);
  }

  num getMaxVisibleLineCountTop() =>
      lineCount - (visibleLineCountBottom.get() as num);
  num getMaxVisibleLineCountBottom() =>
      lineCount - (visibleLineCountTop.get() as num);

  void _setState(num top, num bottom) {
    visibleLineCountTop.set(top);
    visibleLineCountBottom.set(bottom);
  }

  void setState(num top, num bottom) {
    _emit('region.setState', <String, Object?>{
      'region': _stable(this),
      'top': top,
      'bottom': bottom,
    });
    _setState(top, bottom);
  }

  void collapseAll([Object? tx]) {
    _emit('region.collapseAll', <String, Object?>{'region': _stable(this)});
    _setState(0, 0);
  }

  void showAll([Object? tx]) {
    _emit('region.showAll', <String, Object?>{'region': _stable(this)});
    visibleLineCountBottom.set(
        lineCount - (visibleLineCountTop.get() as num), tx);
  }

  void showMoreAbove([num count = 10, Object? tx]) {
    _emit('region.showMoreAbove', <String, Object?>{
      'region': _stable(this),
      'count': count,
    });
    final num top = (visibleLineCountTop.get() as num) + count;
    final num max = getMaxVisibleLineCountTop();
    visibleLineCountTop.set(top > max ? max : top, tx);
  }

  void showMoreBelow([num count = 10, Object? tx]) {
    _emit('region.showMoreBelow', <String, Object?>{
      'region': _stable(this),
      'count': count,
    });
    final num bottom = (visibleLineCountBottom.get() as num) + count;
    final num max = getMaxVisibleLineCountBottom();
    visibleLineCountBottom.set(bottom > max ? max : bottom, tx);
  }

  Map<String, Object?> toStable() => <String, Object?>{
        'index': index,
        'originalLineNumber': originalLineNumber,
        'modifiedLineNumber': modifiedLineNumber,
        'lineCount': lineCount,
        'visibleLineCountTop': visibleLineCountTop.get(),
        'visibleLineCountBottom': visibleLineCountBottom.get(),
        'isDragged': isDragged.get(),
      };
}

class _DiffModelStub {
  _DiffModelStub(this.unchangedRegions);

  final IObservable<List<_UnchangedRegionStub>> unchangedRegions;

  void ensureOriginalLineIsVisible(num line, int preference, [Object? tx]) {
    _emit('ensureLine', <String, Object?>{
      'editor': 'original',
      'line': line,
      'preference': preference,
    });
  }

  void ensureModifiedLineIsVisible(num line, int preference, [Object? tx]) {
    _emit('ensureLine', <String, Object?>{
      'editor': 'modified',
      'line': line,
      'preference': preference,
    });
  }

  Object toStable() => 'diffModel';
}

// ---------------------------------------------------------------------------
// ported classes
// ---------------------------------------------------------------------------

/// 1:1: `export class HideUnchangedRegionsFeature extends Disposable`.
class HideUnchangedRegionsFeature extends Disposable {
  static final ISettableObservable<_BreadcrumbsFactory>
      _breadcrumbsSourceFactory = observableValue<_BreadcrumbsFactory>(
          HideUnchangedRegionsFeature, _defaultFactory);

  /// 1:1: `public static setBreadcrumbsSourceFactory(factory)`.
  static void setBreadcrumbsSourceFactory(_BreadcrumbsFactory factory,
      [Object? tx]) {
    _breadcrumbsSourceFactory.set(factory, tx);
  }

  HideUnchangedRegionsFeature(
    this._editors,
    this._diffModel,
    this._options,
    this._runWithOriginalEditorScrollAnchor,
    this._runWithModifiedEditorScrollAnchor,
    this._variant,
    this._instantiationService,
  ) {
    _register(_editors.original.onDidChangeCursorPosition.listen((Object? e) {
      final Map<String, Object?> event = _map(e);
      if (event['reason'] == CursorChangeReason.ContentFlush) return;
      final _DiffModelStub? m = _diffModel.get();
      transaction((Object? tx) {
        for (final _SelectionSpec s in _editors.original.getSelections()) {
          m?.ensureOriginalLineIsVisible(
              s.getStartPosition().lineNumber, RevealPreference.FromCloserSide, tx);
          m?.ensureOriginalLineIsVisible(
              s.getEndPosition().lineNumber, RevealPreference.FromCloserSide, tx);
        }
        return null;
      });
    }));

    _register(_editors.modified.onDidChangeCursorPosition.listen((Object? e) {
      final Map<String, Object?> event = _map(e);
      if (event['reason'] == CursorChangeReason.ContentFlush) return;
      final _DiffModelStub? m = _diffModel.get();
      transaction((Object? tx) {
        for (final _SelectionSpec s in _editors.modified.getSelections()) {
          m?.ensureModifiedLineIsVisible(
              s.getStartPosition().lineNumber, RevealPreference.FromCloserSide, tx);
          m?.ensureModifiedLineIsVisible(
              s.getEndPosition().lineNumber, RevealPreference.FromCloserSide, tx);
        }
        return null;
      });
    }));

    final IObservable<List<_UnchangedRegionStub>> unchangedRegions =
        derived<List<_UnchangedRegionStub>>(this, (_Reader reader) {
      final List<_UnchangedRegionStub> regions =
          _diffModel.read(reader)?.unchangedRegions.read(reader) ??
              const <_UnchangedRegionStub>[];
      if (regions.length == 1 &&
          regions[0].modifiedLineNumber == 1 &&
          regions[0].lineCount ==
              _editors.modifiedModel.read(reader)?.getLineCount()) {
        return const <_UnchangedRegionStub>[];
      }
      return regions;
    });

    viewZones = derived<Map<String, Object?>>(this, (_Reader reader) {
      final IDiffEditorBreadcrumbsSource? modifiedOutlineSource =
          _modifiedOutlineSource.read(reader);
      if (modifiedOutlineSource == null) {
        return <String, Object?>{
          'origViewZones': <Object?>[],
          'modViewZones': <Object?>[],
        };
      }

      final List<_PlaceholderViewZone> origViewZones =
          <_PlaceholderViewZone>[];
      final List<_PlaceholderViewZone> modViewZones =
          <_PlaceholderViewZone>[];
      final bool sideBySide = reader.read(_options.renderSideBySide);

      final bool compactControl = _variant == 'compact';
      final bool compactMode =
          !compactControl && reader.read(_options.compactMode);

      final List<_UnchangedRegionStub> regions = unchangedRegions.read(reader);
      for (int i = 0; i < regions.length; i++) {
        final _UnchangedRegionStub r = regions[i];
        if (!compactControl && r.shouldHideControls(reader)) continue;
        if (compactMode && (i == 0 || i == regions.length - 1)) continue;

        if (compactMode) {
          {
            final IObservable<num> d = derived<num>(this, (_Reader reader) =>
                r.getHiddenOriginalRange(reader).startLineNumber - 1);
            final _PlaceholderViewZone origVz = _PlaceholderViewZone(d, 12);
            origViewZones.add(origVz);
            reader.store!.add(CompactCollapsedCodeOverlayWidget(
              _widgetRoot(),
              _editors.original,
              origVz,
              r,
              !sideBySide,
            ));
          }
          {
            final IObservable<num> d = derived<num>(this, (_Reader reader) =>
                r.getHiddenModifiedRange(reader).startLineNumber - 1);
            final _PlaceholderViewZone modViewZone = _PlaceholderViewZone(d, 12);
            modViewZones.add(modViewZone);
            reader.store!.add(CompactCollapsedCodeOverlayWidget(
              _widgetRoot(),
              _editors.modified,
              modViewZone,
              r,
            ));
          }
        } else {
          {
            final IObservable<num> d = derived<num>(this, (_Reader reader) =>
                r.getHiddenOriginalRange(reader).startLineNumber - 1);
            final _PlaceholderViewZone origVz =
                _PlaceholderViewZone(d, compactControl ? 40 : 24);
            origViewZones.add(origVz);
            reader.store!.add(_instantiationService.createInstance(
              'CollapsedCodeOverlayWidget',
              <Object?>[
                _editors.original,
                origVz,
                r,
                r.originalUnchangedRange,
                !sideBySide,
                modifiedOutlineSource,
                (num l) => _diffModel
                    .get()!
                    .ensureModifiedLineIsVisible(l, RevealPreference.FromBottom),
                _options,
                _runWithOriginalEditorScrollAnchor,
                compactControl,
              ],
            ) as _IDisposable);
          }
          {
            final IObservable<num> d = derived<num>(this, (_Reader reader) =>
                r.getHiddenModifiedRange(reader).startLineNumber - 1);
            final _PlaceholderViewZone modViewZone =
                _PlaceholderViewZone(d, compactControl ? 40 : 24);
            modViewZones.add(modViewZone);
            reader.store!.add(_instantiationService.createInstance(
              'CollapsedCodeOverlayWidget',
              <Object?>[
                _editors.modified,
                modViewZone,
                r,
                r.modifiedUnchangedRange,
                false,
                modifiedOutlineSource,
                (num l) => _diffModel
                    .get()!
                    .ensureModifiedLineIsVisible(l, RevealPreference.FromBottom),
                _options,
                _runWithModifiedEditorScrollAnchor,
                compactControl,
              ],
            ) as _IDisposable);
          }
        }
      }
      return <String, Object?>{
        'origViewZones': origViewZones,
        'modViewZones': modViewZones,
      };
    });

    final Map<String, Object?> unchangedLinesDecoration = <String, Object?>{
      'description': 'unchanged lines',
      'className': 'diff-unchanged-lines',
      'isWholeLine': true,
    };
    final MarkdownString foldHover = MarkdownString(null, <String, Object?>{
      'isTrusted': true,
      'supportThemeIcons': true,
    })..appendMarkdown(localize('foldUnchanged', 'Fold Unchanged Region'));
    final Map<String, Object?> unchangedLinesDecorationShow = <String, Object?>{
      'description': 'Fold Unchanged',
      'glyphMarginHoverMessage': foldHover,
      'glyphMarginClassName':
          'fold-unchanged ${ThemeIcon.asClassName(Codicon.fold)}',
      'zIndex': 10001,
    };

    _register(applyObservableDecorations(
      _editors.original,
      derived<List<Object?>>(this, (_Reader reader) {
        final List<_UnchangedRegionStub> regions = unchangedRegions.read(reader);
        final List<Object?> result = <Object?>[
          for (final _UnchangedRegionStub r in regions)
            <String, Object?>{
              'range': r.originalUnchangedRange.toInclusiveRange().toStable(),
              'options': unchangedLinesDecoration,
            },
        ];
        for (final _UnchangedRegionStub r in regions) {
          if (_variant != 'compact' && r.shouldHideControls(reader)) {
            result.add(<String, Object?>{
              'range': Range.fromPositions(
                      Position(r.originalLineNumber as int, 1))
                  .toStable(),
              'options': unchangedLinesDecorationShow,
            });
          }
        }
        return result;
      }),
    ));

    _register(applyObservableDecorations(
      _editors.modified,
      derived<List<Object?>>(this, (_Reader reader) {
        final List<_UnchangedRegionStub> regions = unchangedRegions.read(reader);
        final List<Object?> result = <Object?>[
          for (final _UnchangedRegionStub r in regions)
            <String, Object?>{
              'range': r.modifiedUnchangedRange.toInclusiveRange().toStable(),
              'options': unchangedLinesDecoration,
            },
        ];
        for (final _UnchangedRegionStub r in regions) {
          if (_variant != 'compact' && r.shouldHideControls(reader)) {
            result.add(<String, Object?>{
              'range': LineRange.ofLength(r.modifiedLineNumber, 1)
                  .toInclusiveRange()
                  .toStable(),
              'options': unchangedLinesDecorationShow,
            });
          }
        }
        return result;
      }),
    ));

    _register(autorun((_Reader reader) {
      final List<_UnchangedRegionStub> regions = unchangedRegions.read(reader);
      _isUpdatingHiddenAreas = true;
      try {
        _editors.original.setHiddenAreas(<_Range?>[
          for (final _UnchangedRegionStub r in regions)
            r.getHiddenOriginalRange(reader).toInclusiveRange(),
        ]);
        _editors.modified.setHiddenAreas(<_Range?>[
          for (final _UnchangedRegionStub r in regions)
            r.getHiddenModifiedRange(reader).toInclusiveRange(),
        ]);
      } finally {
        _isUpdatingHiddenAreas = false;
      }
    }));

    for (final _EditorStub editor in <_EditorStub>[
      _editors.modified,
      _editors.original,
    ]) {
      final bool modified = identical(editor, _editors.modified);
      _register(editor.onMouseUp.listen((Object? e) {
        final Map<String, Object?> event = _map(e);
        final Map<String, Object?> raw = _map(event['event']);
        final Map<String, Object?> target = _map(event['target']);
        if (raw['rightButton'] == true) return;
        final Object? position = target['position'];
        final Object? element = target['element'];
        final String className =
            element == null ? '' : _map(element)['className'].toString();
        if (position == null || !className.contains('fold-unchanged')) return;
        final int line = (_map(position)['lineNumber'] as num?)?.toInt() ?? 0;
        final _DiffModelStub? model = _diffModel.get();
        if (model == null) return;
        final List<_UnchangedRegionStub> regions =
            model.unchangedRegions.get();
        _UnchangedRegionStub? region;
        for (final _UnchangedRegionStub r in regions) {
          final LineRange candidate =
              modified ? r.modifiedUnchangedRange : r.originalUnchangedRange;
          if (candidate.contains(line)) {
            region = r;
            break;
          }
        }
        if (region == null) return;
        region.collapseAll(null);
        (raw['stopPropagation'] as void Function())();
        (raw['preventDefault'] as void Function())();
      }));
    }
  }

  final _EditorsStub _editors;
  final IObservable<_DiffModelStub?> _diffModel;
  final _OptionsStub _options;
  final void Function(num anchorLineNumber, void Function() update)?
      _runWithOriginalEditorScrollAnchor;
  final void Function(num anchorLineNumber, void Function() update)?
      _runWithModifiedEditorScrollAnchor;
  final String _variant;
  final _InstantiationService _instantiationService;

  bool _isUpdatingHiddenAreas = false;
  bool get isUpdatingHiddenAreas => _isUpdatingHiddenAreas;

  late final _DerivedDisposable<IDiffEditorBreadcrumbsSource?>
      _modifiedOutlineSource = derivedDisposable<
          IDiffEditorBreadcrumbsSource?>(this, (_Reader reader) {
    final _TextModel? m = reader.read(_editors.modifiedModel);
    final _BreadcrumbsFactory? factory =
        reader.read(_breadcrumbsSourceFactory);
    if (m == null || factory == null) return null;
    return factory(m);
  });

  late final IObservable<Map<String, Object?>> viewZones;
}

/// 1:1: `class CompactCollapsedCodeOverlayWidget extends ViewZoneOverlayWidget`.
class CompactCollapsedCodeOverlayWidget extends _ViewZoneOverlayWidget {
  CompactCollapsedCodeOverlayWidget(
    this._root,
    _EditorStub editor,
    _PlaceholderViewZone viewZone,
    this._unchangedRegion, [
    this._hide = false,
  ])   : super(editor, viewZone, _root.root) {
    _nodes = _h('div.diff-hidden-lines-compact', <Object?>[
      _h('div.line-left', const <Object?>[], const <Object?>[]),
      _h('div.text@text', const <Object?>[], const <Object?>[]),
      _h('div.line-right', const <Object?>[], const <Object?>[]),
    ]);
    _root.root.appendChild(_nodes.root);
    if (_hide) _nodes.root.replaceChildren();
    _register(autorun((_Reader reader) {
      if (!_hide) {
        final num lineCount =
            _unchangedRegion.getHiddenModifiedRange(reader).length;
        final String linesHiddenText =
            localize('hiddenLines', '{0} hidden lines', <Object?>[lineCount]);
        (_nodes['text'] as _ElementStub).innerText = linesHiddenText;
      }
    }));
  }

  final _ElementBundle _root;
  late final _ElementBundle _nodes;
  final _UnchangedRegionStub _unchangedRegion;
  final bool _hide;
}

/// 1:1: `class CollapsedCodeOverlayWidget extends ViewZoneOverlayWidget`.
class CollapsedCodeOverlayWidget extends _ViewZoneOverlayWidget {
  CollapsedCodeOverlayWidget(
    this._root,
    this._editor,
    _PlaceholderViewZone viewZone,
    this._unchangedRegion,
    this._unchangedRegionRange,
    this._hide,
    this._modifiedOutlineSource,
    this._revealModifiedHiddenLine,
    this._options,
    this._runWithScrollAnchor,
    this._compactControl,
  )   : super(_editor, viewZone, _root.root) {
    _nodes = _h('div.diff-hidden-lines', <Object?>[
      _h('div.top@top', <String, Object?>{
        'title': localize(
            'diff.hiddenLines.top', 'Click or drag to show more above'),
      }),
      _h('div.center@content', <String, Object?>{
        'style': <String, Object?>{'display': 'flex'},
      }, <Object?>[
        _h('div.disclosure-toggle@toggle', const <Object?>[],
            const <Object?>[]),
        _h('div.first@first', <String, Object?>{
          'style': <String, Object?>{
            'display': 'flex',
            'alignItems': 'center',
            'flexShrink': '0',
          },
        }, <Object?>[
          _h('span.line-number-control@lineNumberControl', <String, Object?>{
            'aria-hidden': 'true',
          }),
          $(
            'a.default-control',
            <String, Object?>{
              'title': localize('showUnchangedRegion', 'Show Unchanged Region'),
              'role': 'button',
              'onclick': () => _unchangedRegion.showAll(null),
            },
            renderLabelWithIcons('\$(unfold)'),
          ),
        ]),
        _h('div.content-row@others', <String, Object?>{
          'style': <String, Object?>{
            'display': 'flex',
            'justifyContent': 'center',
            'alignItems': 'center',
          },
        }),
      ]),
      _h('div.bottom@bottom', <String, Object?>{
        'title': localize('diff.bottom', 'Click or drag to show more below'),
        'role': 'button',
      }),
    ]);
    _root.root.appendChild(_nodes.root);
    _nodes.root.classList.toggle(
        'diff-hidden-lines-disclosure', force: _compactControl);

    if (!_hide) {
      final _ObservableCodeEditorStub editorLayout =
          _observableCodeEditorImpl(_editor);
      _register(applyStyle(_nodes['first'] as _ElementStub,
          <String, Object?>{'width': editorLayout.layoutInfoContentLeft}));
      if (_compactControl) {
        _register(autorun((_Reader reader) {
          final Map<String, Object?> layoutInfo =
              editorLayout.layoutInfo.read(reader);
          (_nodes['lineNumberControl'] as _ElementStub).style.setStyle(
              'left', '${layoutInfo['lineNumbersLeft']}px');
          (_nodes['lineNumberControl'] as _ElementStub).style.setStyle(
              'width', '${layoutInfo['lineNumbersWidth']}px');
        }));
      }
    } else {
      reset(_nodes['first'] as _ElementStub);
    }

    if (_compactControl && !_hide) {
      (_nodes['toggle'] as _ElementStub).tabIndex = 0;
      (_nodes['toggle'] as _ElementStub)
          .setAttribute('role', 'button');
      _register(_hoverService.setupDelayedHover(
          _nodes['toggle'] as _ElementStub,
          () => <String, Object?>{
                'content': (_nodes['toggle'] as _ElementStub)
                    .getAttribute('aria-label'),
              }));
      _register(addDisposableListener(
          _nodes['toggle'] as _ElementStub, EventType.CLICK, (_) {
        _toggleAll();
      }));
      _register(addDisposableListener(
          _nodes['toggle'] as _ElementStub, EventType.KEY_DOWN, (Object? e) {
        final Map<String, Object?> event = _map(e);
        if (event['key'] == 'Enter' || event['key'] == ' ') {
          (event['preventDefault'] as void Function())();
          (event['stopPropagation'] as void Function())();
          if (event['repeat'] != true) _toggleAll();
        }
      }));
    }

    _register(autorun((_Reader reader) {
      final bool isFullyRevealed = _isFullyRevealed(reader);
      if (_compactControl && !_hide) {
        final String actionLabel = isFullyRevealed
            ? localize('diff.hiddenLines.collapse', 'Collapse unchanged lines')
            : localize('diff.hiddenLines.expand', 'Show {0} hidden lines',
                <Object?>[_unchangedRegion.getHiddenModifiedRange(reader).length]);
        (_nodes['toggle'] as _ElementStub)
            .setAttribute('aria-expanded', isFullyRevealed.toString());
        (_nodes['toggle'] as _ElementStub)
            .setAttribute('aria-label', actionLabel);
        reset(
          _nodes['lineNumberControl'] as _ElementStub,
          renderLabelWithIcons(isFullyRevealed ? '\$(fold)' : '\$(unfold)'),
        );
      }
      (_nodes['bottom'] as _ElementStub)
          .classList.toggle('canMoveTop', force: !isFullyRevealed);
      (_nodes['bottom'] as _ElementStub)
          .classList.toggle('canMoveBottom',
              force: (_unchangedRegion.visibleLineCountBottom.read(reader) as num) > 0);
      (_nodes['top'] as _ElementStub)
          .classList.toggle('canMoveTop',
              force: (_unchangedRegion.visibleLineCountTop.read(reader) as num) > 0);
      (_nodes['top'] as _ElementStub)
          .classList.toggle('canMoveBottom', force: !isFullyRevealed);
      final Object? isDragged = _unchangedRegion.isDragged.read(reader);
      final _ElementStub domNode = _editor.getDomNode();
      domNode.classList.toggle('draggingUnchangedRegion', force: isDragged != null);
      if (isDragged == 'top') {
        domNode.classList.toggle('canMoveTop',
            force: (_unchangedRegion.visibleLineCountTop.read(reader) as num) > 0);
        domNode.classList.toggle('canMoveBottom', force: !isFullyRevealed);
      } else if (isDragged == 'bottom') {
        domNode.classList.toggle('canMoveTop', force: !isFullyRevealed);
        domNode.classList.toggle('canMoveBottom',
            force: (_unchangedRegion.visibleLineCountBottom.read(reader) as num) > 0);
      } else {
        domNode.classList.toggle('canMoveTop', force: false);
        domNode.classList.toggle('canMoveBottom', force: false);
      }
    }));

    _register(addDisposableListener(
        _nodes['top'] as _ElementStub, 'mousedown', (Object? e) {
      final Map<String, Object?> event = _map(e);
      if (event['button'] != 0) return;
      (_nodes['top'] as _ElementStub).classList.toggle('dragging', force: true);
      _nodes.root.classList.toggle('dragging', force: true);
      (event['preventDefault'] as void Function())();
      final num startTop = event['clientY'] as num;
      bool didMove = false;
      final num cur = _unchangedRegion.visibleLineCountTop.get() as num;
      _unchangedRegion.isDragged.set('top');
      final _ElementStub window = getWindow(_nodes['top'] as _ElementStub);
      late final _IDisposable mouseMoveListener;
      late final _IDisposable mouseUpListener;
      mouseMoveListener = addDisposableListener(window, 'mousemove', (Object? e) {
        final Map<String, Object?> move = _map(e);
        final num delta = (move['clientY'] as num) - startTop;
        didMove = didMove || delta.abs() > 2;
        final num lineDelta =
            _jsRound(delta / (_editor.getOption(EditorOption.lineHeight) as num));
        num newVal = cur + lineDelta;
        final num max = _unchangedRegion.getMaxVisibleLineCountTop();
        if (newVal > max) newVal = max;
        if (newVal < 0) newVal = 0;
        _unchangedRegion.visibleLineCountTop.set(newVal);
      });
      mouseUpListener = addDisposableListener(window, 'mouseup', (_) {
        if (!didMove) {
          if (_compactControl && _isFullyRevealed()) {
            _unchangedRegion.collapseAll(null);
          } else {
            _unchangedRegion.showMoreAbove(
                _options.hideUnchangedRegionsRevealLineCount.get(), null);
          }
        }
        (_nodes['top'] as _ElementStub).classList.toggle('dragging', force: false);
        _nodes.root.classList.toggle('dragging', force: false);
        _unchangedRegion.isDragged.set(null);
        _unchangedRegion.draggedEnded = true;
        mouseMoveListener.dispose();
        mouseUpListener.dispose();
      });
    }));

    _register(addDisposableListener(
        _nodes['bottom'] as _ElementStub, 'mousedown', (Object? e) {
      final Map<String, Object?> event = _map(e);
      if (event['button'] != 0) return;
      (_nodes['bottom'] as _ElementStub)
          .classList.toggle('dragging', force: true);
      _nodes.root.classList.toggle('dragging', force: true);
      (event['preventDefault'] as void Function())();
      final num startTop = event['clientY'] as num;
      bool didMove = false;
      final num cur = _unchangedRegion.visibleLineCountBottom.get() as num;
      _unchangedRegion.isDragged.set('bottom');
      final _ElementStub window = getWindow(_nodes['bottom'] as _ElementStub);
      late final _IDisposable mouseMoveListener;
      late final _IDisposable mouseUpListener;
      mouseMoveListener = addDisposableListener(window, 'mousemove', (Object? e) {
        final Map<String, Object?> move = _map(e);
        final num delta = (move['clientY'] as num) - startTop;
        didMove = didMove || delta.abs() > 2;
        final num lineDelta =
            _jsRound(delta / (_editor.getOption(EditorOption.lineHeight) as num));
        num newVal = cur - lineDelta;
        final num max = _unchangedRegion.getMaxVisibleLineCountBottom();
        if (newVal > max) newVal = max;
        if (newVal < 0) newVal = 0;
        if (newVal == _unchangedRegion.visibleLineCountBottom.get()) return;
        _runWithLowerScrollAnchor(() {
          _unchangedRegion.visibleLineCountBottom.set(newVal);
        });
      });
      mouseUpListener = addDisposableListener(window, 'mouseup', (_) {
        _unchangedRegion.isDragged.set(null);
        _unchangedRegion.draggedEnded = true;
        if (!didMove) {
          if (_compactControl && _isFullyRevealed()) {
            _unchangedRegion.collapseAll(null);
          } else {
            _runWithLowerScrollAnchor(() {
              _unchangedRegion.showMoreBelow(
                  _options.hideUnchangedRegionsRevealLineCount.get(), null);
            });
          }
        }
        (_nodes['bottom'] as _ElementStub)
            .classList.toggle('dragging', force: false);
        _nodes.root.classList.toggle('dragging', force: false);
        mouseMoveListener.dispose();
        mouseUpListener.dispose();
      });
    }));

    _register(autorun((_Reader reader) {
      final List<Object> children = <Object>[];
      if (!_hide) {
        final bool isFullyRevealed = _isFullyRevealed(reader);
        final num lineCount =
            _unchangedRegion.getHiddenModifiedRange(reader).length;
        final String linesHiddenText =
            localize('hiddenLines', '{0} hidden lines', <Object?>[lineCount]);
        final _ElementStub span = $(
          'span',
          _compactControl
              ? null
              : <String, Object?>{
                  'title': localize(
                      'diff.hiddenLines.expandAll', 'Double click to unfold'),
                },
          <Object?>[
            _compactControl && isFullyRevealed
                ? localize(
                    'diff.hiddenLines.collapse', 'Collapse unchanged lines')
                : linesHiddenText,
          ],
        );
        if (!_compactControl) {
          reader.store!.add(addDisposableListener(
              span, EventType.DBLCLICK, (Object? e) {
            final Map<String, Object?> event = _map(e);
            if (event['button'] != 0) return;
            (event['preventDefault'] as void Function())();
            _unchangedRegion.showAll(null);
          }));
        }
        children.add(span);

        final LineRange range = _unchangedRegion.getHiddenModifiedRange(reader);
        final List<_BreadcrumbItem> items = isFullyRevealed
            ? const <_BreadcrumbItem>[]
            : _modifiedOutlineSource.getBreadcrumbItems(range, reader);

        if (items.isNotEmpty) {
          children.add($(
            'span',
            null,
            <Object?>[
              _compactControl ? '\u00a0\u00b7\u00a0' : '\u00a0\u00a0|\u00a0\u00a0',
            ],
          ));
          for (int i = 0; i < items.length; i++) {
            final _BreadcrumbItem item = items[i];
            final _Icon icon = SymbolKinds.toIcon(item.kind);
            final _ElementStub divItem = _h('div.breadcrumb-item',
                <String, Object?>{
              'style': <String, Object?>{
                'display': 'flex',
                'alignItems': 'center',
              },
            }, <Object?>[
              renderIcon(icon),
              '\u00a0',
              _h('span.breadcrumb-label', <Object?>[item.name])
                  .root,
              if (i != items.length - 1)
                renderIcon(Codicon.chevronRight),
            ]).root;
            children.add(divItem);
            void revealBreadcrumb(Object? event) {
              final Map<String, Object?> map = _map(event);
              (map['stopPropagation'] as void Function())();
              _revealModifiedHiddenLine(item.startLineNumber);
            }

            reader.store!.add(addDisposableListener(
                divItem, EventType.CLICK, revealBreadcrumb));
            if (_compactControl) {
              final String label = localize(
                  'diff.hiddenLines.breadcrumb', 'Go to {0}', <Object?>[item.name]);
              divItem.tabIndex = 0;
              divItem.setAttribute('role', 'button');
              divItem.setAttribute('aria-label', label);
              reader.store!.add(_hoverService.setupDelayedHover(
                  divItem, <String, Object?>{'content': label}));
              reader.store!.add(addDisposableListener(
                  divItem, EventType.KEY_DOWN, (Object? e) {
                final Map<String, Object?> event = _map(e);
                if (event['key'] == 'Enter' || event['key'] == ' ') {
                  (event['preventDefault'] as void Function())();
                  revealBreadcrumb(event);
                }
              }));
            }
          }
        }
      }

      if (_compactControl && children.isNotEmpty) {
        final _ElementStub content =
            _h('div.disclosure-content', children).root;
        reader.store!.add(_hoverService.setupDelayedHover(
            content, <String, Object?>{'content': content.textContent}));
        reset(
          _nodes['others'] as _ElementStub,
          <Object?>[
            _h('div.line-left', const <Object?>[], const <Object?>[]).root,
            content,
            _h('div.line-right', const <Object?>[], const <Object?>[]).root,
          ],
        );
      } else {
        reset(_nodes['others'] as _ElementStub, children);
      }
    }));
  }

  final _ElementBundle _root;
  late final _ElementBundle _nodes;
  final _EditorStub _editor;
  final _UnchangedRegionStub _unchangedRegion;
  final LineRange _unchangedRegionRange;
  final bool _hide;
  final IDiffEditorBreadcrumbsSource _modifiedOutlineSource;
  final void Function(num lineNumber) _revealModifiedHiddenLine;
  final _OptionsStub _options;
  final void Function(num anchorLineNumber, void Function() update)?
      _runWithScrollAnchor;
  final bool _compactControl;

  void _toggleAll() {
    if (_isFullyRevealed()) {
      _unchangedRegion.collapseAll(null);
    } else {
      _unchangedRegion.showAll(null);
    }
  }

  bool _isFullyRevealed([_Reader? reader]) {
    return (_unchangedRegion.visibleLineCountTop.read(reader) as num) +
            (_unchangedRegion.visibleLineCountBottom.read(reader) as num) ==
        _unchangedRegion.lineCount;
  }

  void _runWithLowerScrollAnchor(void Function() update) {
    final num anchorLineNumber = _unchangedRegionRange.endLineNumberExclusive;
    if (_runWithScrollAnchor != null) {
      _runWithScrollAnchor(anchorLineNumber, update);
      return;
    }

    final num scrollTop = _editor.getScrollTop();
    final num top = _getTopForLineNumber(anchorLineNumber);
    update();
    _editor.setScrollTop(
        scrollTop + _getTopForLineNumber(anchorLineNumber) - top);
  }

  num _getTopForLineNumber(num lineNumber) {
    return lineNumber > _editor.getModel().getLineCount()
        ? _editor.getContentHeight()
        : _editor.getTopForLineNumber(lineNumber);
  }
}

class RevealPreference {
  static const int FromCloserSide = 0;
  static const int FromTop = 1;
  static const int FromBottom = 2;
}

// ---------------------------------------------------------------------------
// replay configurators
// ---------------------------------------------------------------------------

class _ObservableCodeEditorStub {
  _ObservableCodeEditorStub(this.layoutInfo, this.layoutInfoContentLeft);

  final IObservable<Map<String, Object?>> layoutInfo;
  final IObservable<num> layoutInfoContentLeft;
}

_ObservableCodeEditorStub _observableCodeEditorImpl(_EditorStub editor) {
  _emit('observableCodeEditor.create', <String, Object?>{'editor': _stable(editor)});
  return _currentContext!.observableCodeEditors[editor.label]!;
}

Map<String, Object?> _map(Object? value) =>
    value is Map ? value.cast<String, Object?>() : <String, Object?>{};

class _Context {
  late final Map<String, Object?> config;
  late final _TextModel textModel;
  late final _Obs<_TextModel?> modifiedModelObs;
  late final _EditorStub original;
  late final _EditorStub modified;
  late final _EditorsStub editors;
  late final _OptionsStub options;
  late final IObservable<Map<String, Object?>> layoutInfo;
  late final IObservable<num> contentLeft;
  late final _DiffModelState diffModelState;
  late final Map<String, _ObservableCodeEditorStub> observableCodeEditors;
  late final void Function(num, void Function())? anchorOriginal;
  late final void Function(num, void Function())? anchorModified;
  late final HideUnchangedRegionsFeature widget;
  late List<_UnchangedRegionStub> regions;
  late final Map<String, List<_SelectionSpec>> selections;
  late final Map<String, List<Object?>> hiddenAreas;
  late final Map<String, num> scrollTop;
  late num modelLineCount;
}

_Context? _currentContext;

class _EditorsStub {
  _EditorsStub(this.original, this.modified, this.modifiedModel);

  final _EditorStub original;
  final _EditorStub modified;
  final IObservable<_TextModel?> modifiedModel;
}

class _DiffModelState {
  _DiffModelState(this.observable);

  final _Obs<_DiffModelStub?> observable;
}

_DiffModelStub _makeModel(List<_UnchangedRegionStub> regions) {
  return _DiffModelStub(observableValue<List<_UnchangedRegionStub>>(null, regions));
}

_Context _makeContext(Map<String, Object?> config) {
  _deriveds.clear();
  _autoruns.clear();
  _allWidgets.clear();
  _allSpans.clear();
  _allBreadcrumbs.clear();
  _windows.clear();
  _autorunCounter = 0;
  _registrations = 0;
  _events.clear();
  _currentBreadcrumbItems = (config['breadcrumbItems'] as List?)
          ?.map((Object? i) {
            final Map<String, Object?> item = _map(i);
            return _BreadcrumbItem(
              item['name'].toString(),
              (item['kind'] as num?)?.toInt() ?? 0,
              (item['startLineNumber'] as num?)?.toInt() ?? 0,
            );
          })
          .toList() ??
      <_BreadcrumbItem>[];
  _breadcrumbsFactoryTag = config['factory'] == 'custom' ? 'custom' : 'default';
  _breadcrumbsFactory = _breadcrumbsFactoryTag == 'custom'
      ? _makeFactory('custom')
      : _defaultFactory;

  final _Context ctx = _Context()
    ..config = config
    ..modelLineCount = (config['modelLineCount'] as num?) ?? 20
    ..selections = <String, List<_SelectionSpec>>{
      'originalEditor': ((config['selections'] as Map?)?['original'] as List?)
              ?.map((Object? s) => _makeSelection(s as List<Object?>))
              .toList() ??
          <_SelectionSpec>[],
      'modifiedEditor': ((config['selections'] as Map?)?['modified'] as List?)
              ?.map((Object? s) => _makeSelection(s as List<Object?>))
              .toList() ??
          <_SelectionSpec>[],
    }
    ..hiddenAreas = <String, List<Object?>>{
      'originalEditor': <Object?>[],
      'modifiedEditor': <Object?>[],
    }
    ..scrollTop = <String, num>{
      'originalEditor': 0,
      'modifiedEditor': 0,
    };
  ctx.textModel = _TextModel('modifiedModel', () => ctx.modelLineCount);
  ctx.regions = (config['regions'] as List?)
          ?.map((Object? r) =>
              _UnchangedRegionStub(_map(r), (config['regions'] as List).indexOf(r)))
          .toList() ??
      <_UnchangedRegionStub>[];

  final _Event originalCursor = _Event('originalEditor.onDidChangeCursorPosition');
  final _Event modifiedCursor = _Event('modifiedEditor.onDidChangeCursorPosition');
  final _Event originalMouseUp = _Event('originalEditor.onMouseUp');
  final _Event modifiedMouseUp = _Event('modifiedEditor.onMouseUp');
  ctx.original = _EditorStub('originalEditor', originalCursor, originalMouseUp,
      config, ctx.hiddenAreas, ctx.scrollTop, ctx.selections, ctx.textModel);
  ctx.modified = _EditorStub('modifiedEditor', modifiedCursor, modifiedMouseUp,
      config, ctx.hiddenAreas, ctx.scrollTop, ctx.selections, ctx.textModel);
  ctx.modifiedModelObs = _Obs<_TextModel?>(ctx.textModel);
  ctx.editors = _EditorsStub(ctx.original, ctx.modified, ctx.modifiedModelObs);
  ctx.options = _OptionsStub(config);
  ctx.layoutInfo = observableValue<Map<String, Object?>>(
      null,
      <String, Object?>{
        'contentLeft': (config['layoutInfo'] as Map?)?['contentLeft'] ?? 60,
        'lineNumbersLeft': (config['layoutInfo'] as Map?)?['lineNumbersLeft'] ?? 10,
        'lineNumbersWidth': (config['layoutInfo'] as Map?)?['lineNumbersWidth'] ?? 30,
      });
  ctx.contentLeft = ctx.layoutInfo.map(
      (Map<String, Object?> info, _Reader? reader) => info['contentLeft'] as num);
  ctx.diffModelState = _DiffModelState(_Obs<_DiffModelStub?>(
      config.containsKey('diffModel') && config['diffModel'] == null
          ? null
          : _makeModel(ctx.regions)));
  ctx.observableCodeEditors = <String, _ObservableCodeEditorStub>{
    'originalEditor': _ObservableCodeEditorStub(ctx.layoutInfo, ctx.contentLeft),
    'modifiedEditor': _ObservableCodeEditorStub(ctx.layoutInfo, ctx.contentLeft),
  };
  final bool anchorEnabled = config['scrollAnchor'] != false;
  ctx.anchorOriginal = anchorEnabled
      ? (num anchorLineNumber, void Function() update) {
          _emit('runWithScrollAnchor', <String, Object?>{
            'editor': 'original',
            'anchorLineNumber': anchorLineNumber,
          });
          update();
        }
      : null;
  ctx.anchorModified = anchorEnabled
      ? (num anchorLineNumber, void Function() update) {
          _emit('runWithScrollAnchor', <String, Object?>{
            'editor': 'modified',
            'anchorLineNumber': anchorLineNumber,
          });
          update();
        }
      : null;

  HideUnchangedRegionsFeature.setBreadcrumbsSourceFactory(_breadcrumbsFactory);
  _currentContext = ctx;
  ctx.widget = HideUnchangedRegionsFeature(
    ctx.editors,
    ctx.diffModelState.observable,
    ctx.options,
    ctx.anchorOriginal,
    ctx.anchorModified,
    config['variant'] == 'compact' ? 'compact' : 'default',
    _InstantiationService(),
  );
  return ctx;
}

_BreadcrumbsFactory _breadcrumbsFactory = _defaultFactory;
String _breadcrumbsFactoryTag = 'default';

_SelectionSpec _makeSelection(List<Object?> spec) => _SelectionSpec(
      (spec[0] as num).toInt(),
      (spec[1] as num).toInt(),
      (spec[2] as num).toInt(),
      (spec[3] as num).toInt(),
    );

Map<String, Object?> _snapshot(String label, _Context ctx) {
  final Map<String, Object?> vz = ctx.widget.viewZones.get();
  List<Object?> zones(Object? value) => (value as List<Object?>)
      .map((Object? z) => (z as _PlaceholderViewZone).toStable())
      .toList();
  final Map<String, Object?> state = <String, Object?>{
    'label': label,
    'isUpdatingHiddenAreas': ctx.widget.isUpdatingHiddenAreas,
    'factoryTag': _breadcrumbsFactoryTag,
    'outline': _sourceTag(ctx.widget._modifiedOutlineSource.get()),
    'viewZones': <String, Object?>{
      'orig': zones(vz['origViewZones']),
      'mod': zones(vz['modViewZones']),
    },
    'widgets': <Object?>[
      for (final _ViewZoneOverlayWidget w in _allWidgets)
        <String, Object?>{
          'kind': w.kind,
          'editor': w.editor.label,
          'hide': w.hideFlag,
          'compactControl': w.compactControlFlag,
        },
    ],
    'hiddenAreas': <String, Object?>{
      'original': ctx.hiddenAreas['originalEditor'],
      'modified': ctx.hiddenAreas['modifiedEditor'],
    },
    'regions': <Object?>[
      for (final _UnchangedRegionStub r in ctx.regions)
        () {
          final Map<String, Object?> region = r.toStable();
          if (r.draggedEnded) region.remove('isDragged');
          return region;
        }(),
    ],
    'scrollTop': <String, Object?>{
      'original': ctx.scrollTop['originalEditor'],
      'modified': ctx.scrollTop['modifiedEditor'],
    },
    'registrations': _registrations,
  };
  final List<Object?> trace = List<Object?>.from(_events);
  _events.clear();
  return <String, Object?>{'label': label, 'trace': trace, 'state': state};
}

Map<String, Object?> _mouseEvent(Map<String, Object?> spec) {
  return <String, Object?>{
    'event': <String, Object?>{
      'rightButton': spec['rightButton'] == true,
      'stopPropagation': () => _emit('stopPropagation'),
      'preventDefault': () => _emit('preventDefault'),
    },
    'target': <String, Object?>{
      'position': spec['line'] == null
          ? null
          : <String, Object?>{'lineNumber': spec['line']},
      'element': spec['className'] == null
          ? null
          : <String, Object?>{'className': spec['className']},
    },
  };
}

Map<String, Object?> _uiEvent(Map<String, Object?> spec) {
  return <String, Object?>{
    'button': spec['button'] ?? 0,
    'clientY': spec['clientY'] ?? 0,
    'key': spec['key'] ?? 'Enter',
    'repeat': spec['repeat'] == true,
    'preventDefault': () => _emit('preventDefault'),
    'stopPropagation': () => _emit('stopPropagation'),
  };
}

void _fireOn(_ElementStub node, String type, Object? event) {
  for (final _Listener l in node._listeners.toList()) {
    if (l.type == type) l.listener(event);
  }
}

List<void Function(Object?)> _findListeners(_ElementStub node, String type) {
  return <void Function(Object?)>[
    for (final _Listener l in node._listeners)
      if (l.type == type) l.listener,
  ];
}

void _applyStep(Map<String, Object?> step, _Context ctx) {
  if (step.containsKey('breadcrumbItems')) {
    _currentBreadcrumbItems = ((step['breadcrumbItems'] as List?) ?? const <Object?>[])
        .map((Object? i) {
      final Map<String, Object?> item = _map(i);
      return _BreadcrumbItem(
        item['name'].toString(),
        (item['kind'] as num?)?.toInt() ?? 0,
        (item['startLineNumber'] as num?)?.toInt() ?? 0,
      );
    }).toList();
    _emit('setItems', <String, Object?>{'count': _currentBreadcrumbItems.length});
  }
  if (step.containsKey('setFactory')) {
    _breadcrumbsFactoryTag = step['setFactory'].toString();
    _breadcrumbsFactory = _makeFactory(_breadcrumbsFactoryTag);
    HideUnchangedRegionsFeature.setBreadcrumbsSourceFactory(_breadcrumbsFactory);
    _emit('setFactory', <String, Object?>{'tag': step['setFactory']});
  }
  if (step.containsKey('getItems')) {
    final List<Object?> range = step['getItems'] as List<Object?>;
    final IDiffEditorBreadcrumbsSource source =
        ctx.widget._modifiedOutlineSource.get()!;
    source.getBreadcrumbItems(
        LineRange.ofLength(range[0] as num, (range[1] as num) - (range[0] as num)),
        null);
  }
  if (step.containsKey('getAt')) {
    ctx.widget._modifiedOutlineSource.get()!.getAt(step['getAt'] as num, null);
  }
  if (step.containsKey('modifiedModel')) {
    ctx.modifiedModelObs.set(
        step['modifiedModel'] == null ? null : ctx.textModel);
    _emit('setModifiedModel', <String, Object?>{
      'null': step['modifiedModel'] == null,
    });
  }
  if (step.containsKey('diffModel')) {
    ctx.diffModelState.observable.set(
        step['diffModel'] == null ? null : _makeModel(ctx.regions));
    _emit('setDiffModel', <String, Object?>{
      'null': step['diffModel'] == null,
    });
  }
  if (step.containsKey('compactMode')) {
    (ctx.options.compactMode as _Obs<bool>).set(step['compactMode'] as bool);
    _emit('setOption', <String, Object?>{
      'name': 'compactMode',
      'value': step['compactMode'],
    });
  }
  if (step.containsKey('renderSideBySide')) {
    (ctx.options.renderSideBySide as _Obs<bool>)
        .set(step['renderSideBySide'] as bool);
    _emit('setOption', <String, Object?>{
      'name': 'renderSideBySide',
      'value': step['renderSideBySide'],
    });
  }
  if (step.containsKey('revealLineCount')) {
    ctx.options.hideUnchangedRegionsRevealLineCount
        .set(step['revealLineCount'] as num);
    _emit('setOption', <String, Object?>{
      'name': 'hideUnchangedRegionsRevealLineCount',
      'value': step['revealLineCount'],
    });
  }
  if (step.containsKey('lineHeight')) {
    ctx.config['lineHeight'] = step['lineHeight'];
    _emit('setLineHeight', <String, Object?>{'value': step['lineHeight']});
  }
  if (step.containsKey('contentHeight')) {
    ctx.config['contentHeight'] = step['contentHeight'];
    _emit('setContentHeight', <String, Object?>{'value': step['contentHeight']});
  }
  if (step.containsKey('modelLineCount')) {
    ctx.modelLineCount = step['modelLineCount'] as num;
    _emit('setModelLineCount', <String, Object?>{'value': step['modelLineCount']});
  }
  if (step.containsKey('layoutInfo')) {
    final Map<String, Object?> info = _map(step['layoutInfo']);
    (ctx.layoutInfo as _Obs<Map<String, Object?>>).set(<String, Object?>{
      'contentLeft': info['contentLeft'],
      'lineNumbersLeft': info['lineNumbersLeft'],
      'lineNumbersWidth': info['lineNumbersWidth'],
    });
    _emit('setLayoutInfo', <String, Object?>{'value': _stable(info)});
  }
  if (step.containsKey('regions')) {
    final List<Object?> specs = step['regions'] as List<Object?>;
    ctx.regions = <_UnchangedRegionStub>[
      for (int i = 0; i < specs.length; i++)
        _UnchangedRegionStub(_map(specs[i]), i),
    ];
    final _DiffModelStub? model = ctx.diffModelState.observable.get();
    if (model != null) {
      (model.unchangedRegions as _Obs<List<_UnchangedRegionStub>>)
          .set(ctx.regions);
      _emit('setRegions', <String, Object?>{'count': ctx.regions.length});
    }
  }
  if (step.containsKey('setVisible')) {
    final Map<String, Object?> spec = _map(step['setVisible']);
    ctx.regions[spec['index'] as int].setState(
        spec['top'] as num, spec['bottom'] as num);
  }
  if (step.containsKey('setDragged')) {
    final Map<String, Object?> spec = _map(step['setDragged']);
    ctx.regions[spec['index'] as int].isDragged.set(spec['value']);
  }
  if (step.containsKey('cursor')) {
    final Map<String, Object?> spec = _map(step['cursor']);
    final _EditorStub editor =
        spec['editor'] == 'original' ? ctx.original : ctx.modified;
    ctx.selections[editor.label] = ((spec['selections'] as List?) ?? const <Object?>[])
        .map((Object? s) => _makeSelection(s as List<Object?>))
        .toList();
    _emit('setSelections', <String, Object?>{
      'editor': editor.label,
      'selections': _stable(spec['selections'] ?? const <Object?>[]),
    });
    editor._cursorEmitter.fire(<String, Object?>{
      'reason': spec['reason'] == 'ContentFlush'
          ? CursorChangeReason.ContentFlush
          : CursorChangeReason.NotKnown,
    });
  }
  if (step.containsKey('mouseUp')) {
    final Map<String, Object?> spec = _map(step['mouseUp']);
    final _EditorStub editor =
        spec['editor'] == 'original' ? ctx.original : ctx.modified;
    _emit('mouseUp', <String, Object?>{
      'editor': editor.label,
      'rightButton': spec['rightButton'] == true,
      'line': spec['line'],
      'className': spec['className'],
    });
    editor._mouseUpEmitter.fire(_mouseEvent(spec));
  }
  if (step.containsKey('click')) {
    final Map<String, Object?> spec = _map(step['click']);
    final _ViewZoneOverlayWidget widget = _allWidgets[spec['widget'] as int];
    final String nodeName = spec['node'].toString();
    late final _ElementStub node;
    if (nodeName == 'toggle') node = (widget as CollapsedCodeOverlayWidget)._nodes['toggle'] as _ElementStub;
    if (nodeName == 'span') node = _allSpans[(spec['span'] as int?) ?? 0];
    if (nodeName == 'breadcrumb') {
      node = _allBreadcrumbs[(spec['index'] as int?) ?? 0];
    }
    if (nodeName == 'top') node = (widget as CollapsedCodeOverlayWidget)._nodes['top'] as _ElementStub;
    if (nodeName == 'bottom') {
      node = (widget as CollapsedCodeOverlayWidget)._nodes['bottom'] as _ElementStub;
    }
    final String type = spec['type']?.toString() ??
        (nodeName == 'toggle'
            ? (spec['key'] == null ? EventType.CLICK : EventType.KEY_DOWN)
            : nodeName == 'span'
                ? EventType.DBLCLICK
                : nodeName == 'breadcrumb' && spec['key'] != null
                    ? EventType.KEY_DOWN
                    : EventType.CLICK);
    _emit('click', <String, Object?>{
      'widget': spec['widget'],
      'node': spec['node'],
      'type': type,
    });
    _fireOn(node, type, _uiEvent(spec));
  }
  if (step.containsKey('drag')) {
    final Map<String, Object?> spec = _map(step['drag']);
    final _ViewZoneOverlayWidget widget = _allWidgets[spec['widget'] as int];
    final _CollapsedWidgetAccessor w = _asCollapsed(widget);
    final _ElementStub node =
        spec['side'] == 'top' ? w.top : w.bottom;
    _emit('drag', <String, Object?>{
      'widget': spec['widget'],
      'side': spec['side'],
      'startY': spec['startY'],
    });
    _fireOn(
        node,
        'mousedown',
        _uiEvent(<String, Object?>{
          'button': spec['button'] ?? 0,
          'clientY': spec['startY'],
        }));
    final _ElementStub window = _windows[node.label]!;
    for (final Object? move in (spec['moves'] as List?) ?? const <Object?>[]) {
      _emit('drag.move', <String, Object?>{'clientY': move});
      for (final void Function(Object?) l in _findListeners(window, 'mousemove')) {
        l(_uiEvent(<String, Object?>{'clientY': move}));
      }
    }
    if (spec['up'] != false) {
      _emit('drag.up');
      for (final void Function(Object?) l in _findListeners(window, 'mouseup')) {
        l(_uiEvent(const <String, Object?>{}));
      }
    }
  }
  if (step.containsKey('disposeWidget')) {
    _allWidgets[step['disposeWidget'] as int].dispose();
    _emit('disposeWidget', <String, Object?>{'index': step['disposeWidget']});
  }
}

class _CollapsedWidgetAccessor {
  _CollapsedWidgetAccessor(this.top, this.bottom);

  final _ElementStub top;
  final _ElementStub bottom;
}

_CollapsedWidgetAccessor _asCollapsed(_ViewZoneOverlayWidget widget) {
  final _ElementBundle nodes = (widget as CollapsedCodeOverlayWidget)._nodes;
  return _CollapsedWidgetAccessor(
      nodes['top'] as _ElementStub, nodes['bottom'] as _ElementStub);
}

Map<String, Object?> _runScenario(Map<String, Object?> config) {
  final _Context ctx = _makeContext(config);
  final List<Object?> snapshots = <Object?>[_snapshot('init', ctx)];
  for (final Object? rawStep in (config['steps'] as List?) ?? const <Object?>[]) {
    final Map<String, Object?> step = _map(rawStep);
    _applyStep(step, ctx);
    snapshots.add(_snapshot(step['label'] as String, ctx));
  }
  return <String, Object?>{'snapshots': snapshots};
}

/// Replays the truth harness boundaries for `category`/`config`.
Map<String, Object?> replayScenario(
    String category, Map<String, dynamic> config) {
  switch (category) {
    case 'meta':
      return <String, Object?>{
        'exports': <Object?>['HideUnchangedRegionsFeature'],
      };
    case 'scenario':
      return _runScenario(config);
    default:
      throw StateError('unknown category $category');
  }
}
