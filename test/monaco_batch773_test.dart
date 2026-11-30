// 1:1 replay of editor/browser/widget/diff_editor/features/movedBlocksLinesFeature.ts
// (377 lines) against truth produced by tool/ts2dart/_batch773_truth.cjs
// (real TS + fake DOM / observable / editor / diff model / view zones / actions).
// Each case starts from a fresh _State; numbers are normalized with `toDouble()`
// recursively so JS numbers compare equal to Dart ints/doubles.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/features/moved_blocks_lines_feature.dart'
    as target;

final Map<String, Object?> _truth =
    (jsonDecode(File('tool/ts2dart/batch773_truth.json').readAsStringSync())
            as Map)
        .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) =>
          MapEntry<String, Object?>(key.toString(), _norm(v)),
    );
  }
  return value;
}

bool _same(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is num && b is num) return a == b;
  if (a is String && b is String) return a == b;
  if (a is bool && b is bool) return a == b;
  return false;
}

Object? _jarg(Object? value) {
  if (value == null) return null;
  if (value is _Move) return value.id;
  if (value is _Position) {
    return <String, Object?>{
      'lineNumber': value.lineNumber,
      'column': _Position.column,
    };
  }
  if (value is List) return value.map(_jarg).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? k, Object? v) =>
          MapEntry<String, Object?>(k.toString(), _jarg(v)),
    );
  }
  return value;
}

// ---------------------------------------------------------------------------
// Recorded fakes.
// ---------------------------------------------------------------------------
class _Undefined {
  const _Undefined();
}

class _LayoutInfo {
  _LayoutInfo(
    this.width,
    this.height,
    this.verticalScrollbarWidth,
    this.contentLeft,
    this.glyphMarginWidth,
    this.lineNumbersWidth,
  );

  final num width;
  final num height;
  final num verticalScrollbarWidth;
  final num contentLeft;
  final num glyphMarginWidth;
  final num lineNumbersWidth;
}

_LayoutInfo _layoutInfo(Map<String, Object?> source) => _LayoutInfo(
      source['width'] as num,
      source['height'] as num,
      source['verticalScrollbarWidth'] as num,
      source['contentLeft'] as num,
      source['glyphMarginWidth'] as num,
      source['lineNumbersWidth'] as num,
    );

class _State {
  final List<Object?> journal = <Object?>[];
  int _counter = 0;
  final List<_Reaction> reactions = <_Reaction>[];
  final List<_Signal> signals = <_Signal>[];
  bool notifying = false;
  final Map<String, List<Function>> listeners = <String, List<Function>>{};
  final Map<String, Object?> layouts = <String, Object?>{
    'original': _layoutInfo(<String, Object?>{
      'width': 1000,
      'height': 600,
      'verticalScrollbarWidth': 14,
      'contentLeft': 70,
      'glyphMarginWidth': 20,
      'lineNumbersWidth': 40,
    }),
    'modified': _layoutInfo(<String, Object?>{
      'width': 1000,
      'height': 600,
      'verticalScrollbarWidth': 14,
      'contentLeft': 70,
      'glyphMarginWidth': 20,
      'lineNumbersWidth': 40,
    }),
  };
  final Map<String, Object?> scroll = <String, Object?>{
    'original': 100,
    'modified': 200,
  };
  final Map<String, Map<int, Object?>> tops = <String, Map<int, Object?>>{
    'original': <int, Object?>{},
    'modified': <int, Object?>{},
  };
  _DomNode? svg;
  final List<List<Object?>> appliedZones = <List<Object?>>[];
  final List<_Overlay> overlays = <_Overlay>[];
  final List<_Action> actions = <_Action>[];
  final List<_ActionBar> actionBars = <_ActionBar>[];
  Object? editors;
  final List<void Function()> pendingTimers = <void Function()>[];

  String nextId(String prefix) {
    _counter++;
    return '$prefix:$_counter';
  }

  void j(Object? a,
      [Object? b = _unused,
      Object? c = _unused,
      Object? d = _unused,
      Object? e = _unused]) {
    final List<Object?> entry = <Object?>[_jarg(a)];
    if (!identical(b, _unused)) entry.add(_jarg(b));
    if (!identical(c, _unused)) entry.add(_jarg(c));
    if (!identical(d, _unused)) entry.add(_jarg(d));
    if (!identical(e, _unused)) entry.add(_jarg(e));
    journal.add(entry);
  }

  void notify() {
    if (notifying) return;
    notifying = true;
    try {
      for (final _Reaction r in reactions.toList()) {
        if (!r.disposed) r.run();
      }
    } finally {
      notifying = false;
    }
  }

  Function makeEvent(String name) => (dynamic cb) {
        (listeners[name] ??= <Function>[]).add(cb as Function);
        j('listen', name);
        return _FuncDisposable(() {});
      };

  void fire(String name) {
    for (final Function cb in (listeners[name] ?? <Function>[]).toList()) {
      cb();
    }
  }

  Object topFor(String editorId, int lineNumber) =>
      tops[editorId]![lineNumber] ?? lineNumber * 20;
}

const Object _unused = Object();


class _ChangeContext {
  _ChangeContext(this.changed);

  final Map<_Signal, bool> changed;

  bool didChange(Object? signal) => changed[signal] ?? false;
}

class _Reaction {
  _Reaction(this.kind, this.run);

  final String kind;
  final void Function() run;
  bool disposed = false;
}

class _ReactionDisposable implements IDisposable {
  _ReactionDisposable(this.kind, this._reaction, [this._cleanup]);

  final String kind;
  final _Reaction _reaction;
  final void Function()? _cleanup;

  void dispose() {
    _reaction.disposed = true;
    _cleanup?.call();
  }
}

class _FuncDisposable implements IDisposable {
  _FuncDisposable(this._fn);

  final void Function() _fn;
  String? kind;

  void dispose() => _fn();
}

class _FakeStore {
  _FakeStore(this.state);

  final _State state;
  final List<Object?> items = <Object?>[];

  Object add(Object o) {
    items.add(o);
    final String kind = o is _ReactionDisposable ? o.kind : 'object';
    state.j('storeAdd', kind);
    return o;
  }

  void dispose() {
    for (final Object? o in items) {
      if (o != null) (o as dynamic).dispose();
    }
    items.clear();
  }
}

class _Reader {
  _Reader(this.store);

  final _FakeStore? store;

  void read(Object? observable) {}
}

class _ObsValue {
  _ObsValue(this.state, this.value, [this.name]);

  final _State state;
  Object? value;
  String? name;

  Object? read([dynamic reader]) => value;

  Object? get() => value;

  void set(Object? newValue, [Object? tx]) {
    if (_same(value, newValue)) return;
    value = newValue;
    if (name != null) state.j('set', name, newValue);
    state.notify();
  }

  Object map(Function fn) => _DerivedMap(state, this, fn);
}

class _DerivedMap {
  _DerivedMap(this.state, this.source, this.fn);

  final _State state;
  final Object source;
  final Function fn;

  Object? read([dynamic reader]) =>
      Function.apply(fn, <Object?>[(source as dynamic).read(reader)]) as Object?;

  Object? get() => read(null);
}

class _Derived {
  _Derived(this.state, this.compute);

  final _State state;
  final Object? Function(dynamic reader) compute;
  _FakeStore? store;
  Object? value;

  void _recompute() {
    store?.dispose();
    final _FakeStore next = _FakeStore(state);
    store = next;
    value = compute(_Reader(next));
  }

  Object? read([dynamic reader]) {
    _recompute();
    return value;
  }

  Object? get() {
    _recompute();
    return value;
  }

  Object map(Function fn) => _DerivedMap(state, this, fn);
}

class _FromEventObservable {
  _FromEventObservable(this.state, this.getValue, Function event) {
    value = getValue() as Object?;
    event(([dynamic e]) {
      value = getValue() as Object?;
      state.notify();
    });
  }

  final _State state;
  final Function getValue;
  Object? value;

  Object? read([dynamic reader]) => value;

  Object? get() => value;

  Object map(Function fn) => _DerivedMap(state, this, fn);
}

class _Signal {
  _Signal(this.state, this.name, Function event) {
    state.signals.add(this);
    event(([dynamic e]) {
      version++;
      state.notify();
    });
  }

  final _State state;
  final String name;
  int version = 0;

  void read([dynamic reader]) {}
}

class _ConstObservable {
  _ConstObservable(this.value);

  final Object? value;

  Object? read([dynamic reader]) => value;

  Object? get() => value;

  Object? map(Function fn) => Function.apply(fn, <Object?>[value]) as Object?;
}

class _ClassList {
  _ClassList(this.node);

  final _DomNode node;

  void add(String className) {
    node.classes.add(className);
    node.state.j('classAdd', node.id, className);
  }

  void toggle(String className, bool force) {
    if (force) node.classes.add(className);
    else node.classes.remove(className);
    node.state.j('classToggle', node.id, className, force);
  }
}

class _StyleProxy {
  _StyleProxy(this.node);

  final _DomNode node;

  set left(Object? value) => node.setStyle('left', value);
  Object? get left => node.styleValues['left'];

  set height(Object? value) => node.setStyle('height', value);
  Object? get height => node.styleValues['height'];

  set width(Object? value) => node.setStyle('width', value);
  Object? get width => node.styleValues['width'];

  void setProperty(String key, Object? value) => node.setStyle(key, value);
}

class _DomNode {
  _DomNode(this.state, this.tag, this.ns, [this.recordCreate = true]) {
    style = _StyleProxy(this);
    classList = _ClassList(this);
    id = state.nextId(tag);
    if (recordCreate) state.j('createElementNS', id, ns, tag);
    if (ns == 'http://www.w3.org/2000/svg' && tag == 'svg') state.svg = this;
  }

  final _State state;
  final String tag;
  final String ns;
  final bool recordCreate;
  late final String id;
  late final _StyleProxy style;
  late final _ClassList classList;
  final Map<String, Object?> attrs = <String, Object?>{};
  final Set<String> classes = <String>{};
  final Map<String, Object?> styleValues = <String, Object?>{};
  final List<_DomNode> children = <_DomNode>[];
  bool removed = false;

  void setStyle(String key, Object? value) {
    styleValues[key] = value;
    state.j('styleSet', id, key, value);
  }

  void setAttribute(String key, Object? value) {
    attrs[key] = value.toString();
    state.j('setAttribute', id, key, value.toString());
  }

  void appendChild(Object child) {
    final _DomNode node = child as _DomNode;
    children.add(node);
    state.j('appendChild', id, node.id);
  }

  void replaceChildren() {
    children.clear();
    state.j('replaceChildren', id);
  }

  void remove() {
    removed = true;
    state.j('remove', id);
  }
}

class _HResult {
  _HResult(this.root);

  final _DomNode root;
  _DomNode? textContent;
  _DomNode? actionBar;
}

class _ViewZone {
  _ViewZone(this.state, Object afterLineNumber, this.heightInPx) {
    final Object? after = afterLineNumber is _ConstObservable
        ? afterLineNumber.get()
        : afterLineNumber;
    id = state.nextId('zone');
    state.j('viewZone', id, after, heightInPx);
    actualTop = _ObsValue(state, null, 'top');
    actualHeight = _ObsValue(state, null, 'height');
  }

  final _State state;
  late final String id;
  final int heightInPx;
  late final _ObsValue actualTop;
  late final _ObsValue actualHeight;

  void setZoneId(String zoneId) {}
}

class _Overlay implements IDisposable {
  _Overlay(this.state, this.editorId, this.zoneId, this.id);

  final _State state;
  final String editorId;
  final String zoneId;
  final String id;
  final List<Object?> items = <Object?>[];

  void add(Object o) => items.add(o);

  void dispose() {
    state.j('overlayWidgetRemove', editorId);
    for (final Object? o in items) {
      if (o != null) (o as dynamic).dispose();
    }
  }
}

class _ActionBar implements IDisposable {
  _ActionBar(this.state, this.id, this.containerId, this.highlightToggledItems) {
    state.actionBars.add(this);
    state.j('actionBarCreate', containerId, highlightToggledItems);
  }

  final _State state;
  final String id;
  final String containerId;
  final Object? highlightToggledItems;

  void push(Object action, Map<String, Object?> options) {
    final _Action a = action as _Action;
    state.j('actionPush', a.id, a.label, options['icon'], options['label']);
  }

  void dispose() {}
}

class _Action implements IDisposable {
  _Action(
    this.state,
    String id,
    this.label,
    this.cssClass,
    this.enabled,
    this.run,
  ) : id = id.isEmpty ? state.nextId('action') : id {
    state.actions.add(this);
    state.j('actionCreate', this.id, label, cssClass, enabled);
  }

  final _State state;
  final String id;
  final String label;
  final String cssClass;
  final bool enabled;
  final void Function()? run;
  bool _checked = false;

  bool get checked => _checked;

  set checked(bool value) {
    _checked = value;
    state.j('actionChecked', id, value);
  }

  void fire() {
    state.j('actionRun', id);
    run?.call();
  }

  void dispose() {}
}

class _Position {
  _Position(this.lineNumber);

  static const int column = 1;

  final int lineNumber;
}

class _LineRange {
  _LineRange(this.startLineNumber, this.endLineNumberExclusive);

  final int startLineNumber;
  final int endLineNumberExclusive;

  bool contains(int lineNumber) =>
      lineNumber >= startLineNumber && lineNumber < endLineNumberExclusive;
}

class _LineRangeMapping {
  _LineRangeMapping(this.original, this.modified);

  final _LineRange original;
  final _LineRange modified;
}

class _Move {
  _Move(this.id, List<int> original, List<int> modified, int changeCount)
      : changes = List<Object?>.filled(changeCount, Object()),
        lineRangeMapping = _LineRangeMapping(
          _LineRange(original[0], original[1]),
          _LineRange(modified[0], modified[1]),
        );

  final String id;
  final List<Object?> changes;
  final _LineRangeMapping lineRangeMapping;
}

class _Diff {
  _Diff(this.movedTexts);

  final List<Object?> movedTexts;
}

class _Model {
  _Model(this.state, List<Object?> moves, Object? active, Object? compare,
      [bool hasDiff = true])
      : diff = _ObsValue(state,
            hasDiff ? _Diff(moves) : null, 'diff'),
        activeMovedText = _ObsValue(state, active, 'activeMovedText'),
        movedTextToCompare = _ObsValue(
            state, compare ?? const _Undefined(), 'movedTextToCompare');

  final _State state;
  final _ObsValue diff;
  final _ObsValue activeMovedText;
  final _ObsValue movedTextToCompare;

  void setActiveMovedText(Object? move) {
    state.j('setActiveMovedText', move);
    activeMovedText.value = move;
    state.notify();
  }
}

class _Editor {
  _Editor(this.state, this.id)
      : onDidScrollChange = state.makeEvent('$id.onDidScrollChange'),
        onDidChangeViewZones = state.makeEvent('$id.onDidChangeViewZones'),
        onDidLayoutChange = state.makeEvent('$id.onDidLayoutChange'),
        onDidFocusEditorWidget =
            state.makeEvent('$id.onDidFocusEditorWidget');

  final _State state;
  final String id;
  final Function onDidScrollChange;
  final Function onDidChangeViewZones;
  final Function onDidLayoutChange;
  final Function onDidFocusEditorWidget;

  Object getScrollTop() => state.scroll[id] as Object;

  Object getTopForLineNumber(int lineNumber, bool includeViewZones) {
    final Object value = state.topFor(id, lineNumber);
    state.j('getTopForLineNumber', id, lineNumber, includeViewZones, value);
    return value;
  }

  Object getLayoutInfo() => state.layouts[id] as Object;

  void addOverlayWidget(Object widget) => state.j('addOverlayWidget', id);

  void removeOverlayWidget(Object widget) =>
      state.j('removeOverlayWidget', id);

  void focus() => state.j('focusEditor', id);
}

class _Editors {
  _Editors(this.original, this.modified, this.originalCursor,
      this.modifiedCursor);

  final _Editor original;
  final _Editor modified;
  final _ObsValue originalCursor;
  final _ObsValue modifiedCursor;

  _ObsValue cursor(String which) =>
      which == 'original' ? originalCursor : modifiedCursor;
}

// ---------------------------------------------------------------------------
// Environment injection / helpers.
// ---------------------------------------------------------------------------
String _camelToKebab(String key) =>
    key.replaceAllMapped(RegExp(r'[A-Z]'),
        (Match m) => '-${m.group(0)!.toLowerCase()}');

Object _createElementNS(_State state, String ns, String tag) =>
    _DomNode(state, tag, ns);

_HResult _h(_State state, String spec, [Map<String, Object?>? attrs,
    List<Object?>? children]) {
  final RegExpMatch match =
      RegExp(r'^([a-z]+)(?:\.([\w-]+))?(?:@(\w+))?$').firstMatch(spec)!;
  final _DomNode node = _DomNode(state, match.group(1)!, 'html', false);
  state.j('hCreate', node.id, spec);
  if (match.group(2) != null) node.classList.add(match.group(2)!);
  final _HResult result = _HResult(node);
  if (match.group(3) == 'textContent') result.textContent = node;
  if (match.group(3) == 'actionBar') result.actionBar = node;
  final Object? style = attrs?['style'];
  if (style is Map) {
    for (final Object? key in style.keys) {
      node.setStyle(_camelToKebab(key.toString()), style[key]);
    }
  }
  if (children != null) {
    for (final Object? child in children) {
      final _DomNode childNode = (child as _HResult).root;
      node.appendChild(childNode);
      if (child.textContent != null) result.textContent = child.textContent;
      if (child.actionBar != null) result.actionBar = child.actionBar;
    }
  }
  return result;
}

_FromEventObservable _fromEventObservable(
  _State state,
  Function event,
  Function getValue,
) =>
    _FromEventObservable(state, getValue, event);

_Derived _derived(_State state, Object a, [Object? b]) {
  final dynamic compute = b ?? a;
  return _Derived(state, (dynamic reader) => compute(reader));
}

_ReactionDisposable _autorun(_State state, void Function(dynamic reader) fn) {
  final _Reaction reaction = _Reaction('autorun', () => fn(_Reader(null)));
  state.reactions.add(reaction);
  reaction.run();
  return _ReactionDisposable('autorun', reaction);
}

_ReactionDisposable _autorunWithStore(
  _State state,
  void Function(dynamic reader, dynamic store) fn,
) {
  _FakeStore? store;
  final _Reaction reaction = _Reaction('autorunWithStore', () {
    store?.dispose();
    store = _FakeStore(state);
    fn(_Reader(null), store);
  });
  state.reactions.add(reaction);
  reaction.run();
  return _ReactionDisposable(
      'autorunWithStore', reaction, () => store?.dispose());
}

_ReactionDisposable _autorunHandleChanges(
  _State state,
  Object options,
  void Function(dynamic reader) fn,
) {
  final Map<dynamic, dynamic> tracker =
      (options as Map<dynamic, dynamic>)['changeTracker'] as Map<dynamic, dynamic>;
  final Function createSummary = tracker['createChangeSummary'] as Function;
  final Function handleChange = tracker['handleChange'] as Function;
  final Map<_Signal, int> previous = <_Signal, int>{
    for (final _Signal s in state.signals) s: s.version,
  };
  final _Reaction reaction = _Reaction('autorunHandleChanges', () {
    final Map<_Signal, bool> changed = <_Signal, bool>{
      for (final _Signal s in state.signals)
        s: previous[s] != null && s.version != previous[s],
    };
    final Object? summary = createSummary();
    final bool shouldRun = handleChange(
      _ChangeContext(changed),
      summary,
    ) as bool;
    for (final _Signal s in state.signals) previous[s] = s.version;
    if (shouldRun) fn(_Reader(null));
  });
  state.reactions.add(reaction);
  reaction.run();
  return _ReactionDisposable('autorunHandleChanges', reaction);
}

_ReactionDisposable _applyStyle(
  _State state,
  Object node,
  Map<String, Object?> style,
) {
  return _autorun(state, (dynamic reader) {
    for (final MapEntry<String, Object?> entry in style.entries) {
      Object? value = entry.value;
      final dynamic raw = value;
      if (raw is _ObsValue ||
          raw is _ConstObservable ||
          raw is _FromEventObservable ||
          raw is _Derived ||
          raw is _DerivedMap) {
        value = raw.read(reader);
      }
      if (value is num) value = '${value}px';
      (node as _DomNode).setStyle(_camelToKebab(entry.key), value);
    }
  });
}

_ReactionDisposable _applyViewZones(
  _State state,
  Object editor,
  Object viewZones,
) {
  return _autorun(state, (dynamic reader) {
    final List<Object?> zones = (viewZones as dynamic).read(reader) as List<Object?>;
    final List<Object?> ids = zones
        .map((Object? z) => (z as _ViewZone).id)
        .toList();
    final String editorId = (editor as _Editor).id;
    state.appliedZones.add(<Object?>[editorId, ids]);
    state.j('applyViewZones', editorId, ids);
    for (final Object? z in zones) {
      (z as _ViewZone).setZoneId(state.nextId('zoneId'));
    }
  });
}

void _createViewZoneOverlayWidget(
  _State state,
  Object widget,
  Object editor,
  Object viewZone,
  Object htmlElement,
) {
  final _Overlay overlay = _Overlay(
    state,
    (editor as _Editor).id,
    (viewZone as _ViewZone).id,
    (htmlElement as _DomNode).id,
  );
  state.overlays.add(overlay);
  (widget as dynamic).register(overlay);
  state.j('overlayCreate', overlay.editorId, overlay.zoneId, overlay.id);
  state.j('overlayWidgetAdd', overlay.editorId, overlay.id);
  overlay.add(_applyStyle(state, htmlElement, <String, Object?>{
    'height': viewZone.actualHeight,
    'top': viewZone.actualTop,
  }));
}

_ViewZone _placeholderViewZone(
  _State state,
  Object afterLineNumber,
  int height,
) =>
    _ViewZone(state, afterLineNumber, height);

_ActionBar _createActionBar(
  _State state,
  Object container,
  Map<String, Object?> options,
) =>
    _ActionBar(state, state.nextId('actionBar'), (container as _DomNode).id,
        options['highlightToggledItems']);

_Action _createAction(
  _State state,
  String id,
  String label,
  String cssClass,
  bool enabled, [
  void Function()? run,
]) =>
    _Action(state, id, label, cssClass, enabled, run);

String _localize(
  _State state,
  String key,
  String message,
  List<Object?> args,
) {
  state.j('localize', key, message, args);
  String text = message;
  for (int i = 0; i < args.length; i++) {
    text = text.replaceAll('{$i}', '${args[i]}');
  }
  return text;
}

target.MovedBlocksLinesFeatureEnvironment _install(_State state) =>
    target.MovedBlocksLinesFeatureEnvironment(
      createElementNS: (String ns, String tag) =>
          _createElementNS(state, ns, tag),
      h: (String spec, [Map<String, Object?>? attrs, List<Object?>? children]) =>
          _h(state, spec, attrs, children),
      observableFromEvent: (Object a, Object b, [Object? c]) => c != null
          ? _FromEventObservable(state, c as Function, b as Function)
          : _FromEventObservable(state, b as Function, a as Function),
      observableSignalFromEvent: (String name, Object event) =>
          _Signal(state, name, event as Function),
      observableValue: (Object? owner, Object? initial) =>
          _ObsValue(state, initial),
      derived: (Object a, [Object? b]) => _derived(state, a, b),
      autorun: (void Function(dynamic reader) fn) => _autorun(state, fn),
      autorunWithStore:
          (void Function(dynamic reader, dynamic store) fn) =>
              _autorunWithStore(state, fn),
      autorunHandleChanges: (Object options, void Function(dynamic reader) fn) =>
          _autorunHandleChanges(state, options, fn),
      recomputeInitiallyAndOnChange: (Object observable) =>
          _autorun(state, (dynamic reader) {
        (observable as dynamic).read(reader);
      }),
      constObservable: (Object? value) => _ConstObservable(value),
      toDisposable: (void Function() fn) => _FuncDisposable(fn),
      applyViewZones: (Object editor, Object zones) =>
          _applyViewZones(state, editor, zones),
      applyStyle: (Object node, Map<String, Object?> style) =>
          _applyStyle(state, node, style),
      createViewZoneOverlayWidget: (Object widget, Object editor,
              Object zone, Object htmlElement) =>
          _createViewZoneOverlayWidget(state, widget, editor, zone, htmlElement),
      createPlaceholderViewZone: (Object afterLineNumber, int height) =>
          _placeholderViewZone(state, afterLineNumber, height),
      createActionBar: (Object container, Map<String, Object?> options) =>
          _createActionBar(state, container, options),
      createAction: (String id, String label, String cssClass, bool enabled,
              [void Function()? run]) =>
          _createAction(state, id, label, cssClass, enabled, run),
      localize: (String key, String message, List<Object?> args) =>
          _localize(state, key, message, args),
      themeIconAsClassName: (String iconId) => 'codicon-$iconId',
      setTimeout: (void Function() cb) {
        state.pendingTimers.add(cb);
      },
    );

class _Setup {
  _Setup(this.root, this.model, this.editors, this.feature);

  final _DomNode root;
  final _Model model;
  final _Editors editors;
  final target.MovedBlocksLinesFeature feature;
}

_Setup _setup(
  _State state, {
  List<Object?> moves = const <Object?>[],
  Object? active,
  Object? compare,
  bool hasDiff = true,
  Map<String, Object?>? layoutOriginal,
  Map<String, Object?>? layoutModified,
  bool nullOriginalLayout = false,
  bool nullModifiedLayout = false,
  Map<String, Object?>? scroll,
  Map<int, Object?>? originalTops,
  Map<int, Object?>? modifiedTops,
  Object? originalCursor,
  Object? modifiedCursor,
}) {
  if (layoutOriginal != null) state.layouts['original'] = _layoutInfo(layoutOriginal);
  if (layoutModified != null) state.layouts['modified'] = _layoutInfo(layoutModified);
  if (scroll != null) state.scroll.addAll(scroll);
  if (originalTops != null) state.tops['original']!.addAll(originalTops);
  if (modifiedTops != null) state.tops['modified']!.addAll(modifiedTops);

  final _DomNode root = _DomNode(state, 'div', 'html', false);
  final _Model model = _Model(state, moves, active, compare, hasDiff);
  final _Editor original = _Editor(state, 'original');
  final _Editor modified = _Editor(state, 'modified');
  final Object diffModel = _ObsValue(state, model, 'diffModel');
  final Object originalLayout = nullOriginalLayout
      ? _ConstObservable(null)
      : _fromEventObservable(state, original.onDidLayoutChange,
          () => state.layouts['original'] as Object);
  final Object modifiedLayout = nullModifiedLayout
      ? _ConstObservable(null)
      : _fromEventObservable(state, modified.onDidLayoutChange,
          () => state.layouts['modified'] as Object);
  final _Editors editors = _Editors(
    original,
    modified,
    _ObsValue(state, originalCursor, 'originalCursor'),
    _ObsValue(state, modifiedCursor, 'modifiedCursor'),
  );
  final target.MovedBlocksLinesFeature feature =
      target.MovedBlocksLinesFeature(
    root,
    diffModel,
    originalLayout,
    modifiedLayout,
    editors,
  );
  (feature.width as dynamic).name = 'width';
  state.editors = editors;
  return _Setup(root, model, editors, feature);
}

_Move _move(String id, List<int> original, List<int> modified,
        [int changes = 0]) =>
    _Move(id, original, modified, changes);

Map<String, Object?> _describe(_Setup s) {
  final _State state = (s.root as dynamic).state as _State;
  final Object? active = (s.model.activeMovedText as dynamic).get();
  final Object? compare = (s.model.movedTextToCompare as dynamic).get();
  return <String, Object?>{
    'padding': target.MovedBlocksLinesFeature.movedCodeBlockPadding,
    'width': (s.feature.width as dynamic).get(),
    'dom': state.svg == null ? null : _descNode(state.svg!),
    'active': _jarg(active),
    'compare': _jarg(compare),
    'zones': state.appliedZones
        .map((List<Object?> z) => z.map(_jarg).toList())
        .toList(),
    'overlays': state.overlays
        .map((_Overlay o) => <String, Object?>{
              'editor': o.editorId,
              'zone': o.zoneId,
              'root': o.id,
            })
        .toList(),
    'actions': state.actions
        .map((_Action a) => <String, Object?>{
              'actionId': a.id,
              'label': a.label,
              'cssClass': a.cssClass,
              'enabled': a.enabled,
              'checked': a.checked,
            })
        .toList(),
  };
}

Map<String, Object?> _sortedMap(Map<String, Object?> input) {
  final List<String> keys = input.keys.toList()..sort();
  return <String, Object?>{
    for (final String key in keys) key: _jarg(input[key]),
  };
}

Map<String, Object?> _descNode(_DomNode node) => <String, Object?>{
      'nodeId': node.id,
      'tag': node.tag,
      'ns': node.ns,
      'removed': node.removed,
      'classes': node.classes.toList()..sort(),
      'attrs': _sortedMap(node.attrs),
      'style': _sortedMap(node.styleValues),
      'children': node.children.map(_descNode).toList(),
    };

void _setScroll(_State state, String which, Object value) {
  state.scroll[which] = value;
  state.fire('$which.onDidScrollChange');
}

void _setLayout(_State state, String which, Map<String, Object?> layout) {
  state.layouts[which] = _layoutInfo(layout);
  state.fire('$which.onDidLayoutChange');
}

void _setCursor(_State state, String which, _Position position) {
  (state.editors as _Editors).cursor(which).set(position, null);
}
void _focus(_State state, String which) =>
    state.fire('$which.onDidFocusEditorWidget');

// ---------------------------------------------------------------------------
// Case runner.
// ---------------------------------------------------------------------------
Map<String, Object?> _runCase(String name, _State state) {
  Map<String, Object?> result;
  switch (name) {
    case 'no_diff':
      result = _describe(_setup(state, hasDiff: false));
      break;

    case 'empty_moves':
      result = _describe(_setup(state));
      break;

    case 'single_move_no_changes':
      result = _describe(_setup(state, moves: <Object?>[
        _move('move:A', <int>[10, 15], <int>[20, 25]),
      ]));
      break;

    case 'single_move_with_changes':
      result = _describe(_setup(state, moves: <Object?>[
        _move('move:A', <int>[10, 15], <int>[20, 25], 2),
      ]));
      break;

    case 'scroll_offsets':
      result = _describe(_setup(
        state,
        moves: <Object?>[
          _move('move:A', <int>[10, 15], <int>[30, 35]),
        ],
        scroll: <String, Object?>{'original': 137, 'modified': 245},
        originalTops: <int, Object?>{10: 200, 15: 260},
        modifiedTops: <int, Object?>{30: 620, 35: 680},
      ));
      break;

    case 'two_moves_non_overlap':
      result = _describe(_setup(state, moves: <Object?>[
        _move('move:A', <int>[10, 15], <int>[20, 25]),
        _move('move:B', <int>[30, 35], <int>[40, 45]),
      ]));
      break;

    case 'two_moves_overlap':
      result = _describe(_setup(state, moves: <Object?>[
        _move('move:A', <int>[10, 25], <int>[20, 35]),
        _move('move:B', <int>[15, 30], <int>[25, 40]),
      ]));
      break;

    case 'sort_by_direction':
      result = _describe(_setup(state, moves: <Object?>[
        _move('move:down', <int>[40, 45], <int>[10, 15]),
        _move('move:up', <int>[10, 15], <int>[40, 45]),
      ]));
      break;

    case 'sort_tie_break':
      result = _describe(_setup(state, moves: <Object?>[
        _move('move:far', <int>[50, 55], <int>[60, 65]),
        _move('move:near', <int>[10, 15], <int>[20, 25]),
        _move('move:mid', <int>[30, 35], <int>[40, 45]),
      ]));
      break;

    case 'six_tracks_overflow':
      result = _describe(_setup(state, moves: <Object?>[
        for (int i = 0; i < 8; i++)
          _move('move:$i', <int>[10 + i, 40 - i], <int>[50 + i, 80 - i]),
      ]));
      break;

    case 'touching_ranges':
      result = _describe(_setup(
        state,
        moves: <Object?>[
          _move('move:A', <int>[10, 20], <int>[30, 40]),
          _move('move:B', <int>[20, 30], <int>[40, 50]),
        ],
        originalTops: <int, Object?>{10: 200, 15: 300, 20: 400, 30: 600},
        modifiedTops: <int, Object?>{30: 600, 40: 800, 50: 1000},
      ));
      break;

    case 'missing_original_layout':
      result = _describe(_setup(
        state,
        moves: <Object?>[
          _move('move:A', <int>[10, 15], <int>[20, 25]),
        ],
        nullOriginalLayout: true,
      ));
      break;

    case 'missing_modified_layout':
      result = _describe(_setup(
        state,
        moves: <Object?>[
          _move('move:A', <int>[10, 15], <int>[20, 25]),
        ],
        nullModifiedLayout: true,
      ));
      break;

    case 'view_zone_change_recompute':
      final _Setup s = _setup(state, moves: <Object?>[
        _move('move:A', <int>[10, 15], <int>[20, 25]),
      ]);
      final Map<String, Object?> before = _describe(s);
      state.fire('modified.onDidChangeViewZones');
      result = <String, Object?>{
        'before': before,
        'after': _describe(s),
      };
      break;

    case 'scroll_change_recompute':
      final _Setup s = _setup(state, moves: <Object?>[
        _move('move:A', <int>[10, 15], <int>[20, 25]),
      ]);
      _setScroll(state, 'original', 300);
      result = _describe(s);
      break;

    case 'active_moved_text_toggle':
      final List<Object?> moves = <Object?>[
        _move('move:A', <int>[10, 15], <int>[20, 25]),
        _move('move:B', <int>[30, 35], <int>[40, 45]),
      ];
      final _Setup s =
          _setup(state, moves: moves, active: moves[0]);
      final Map<String, Object?> before = _describe(s);
      (s.model.activeMovedText as dynamic).set(moves[1], null);
      result = <String, Object?>{
        'before': before,
        'after': _describe(s),
      };
      break;

    case 'focus_original_selects_move':
      final List<Object?> moves = <Object?>[
        _move('move:A', <int>[10, 15], <int>[20, 25]),
        _move('move:B', <int>[30, 35], <int>[40, 45]),
      ];
      final _Setup s =
          _setup(state, moves: moves, compare: moves[0]);
      _setCursor(state, 'original', _Position(32));
      _focus(state, 'modified');
      _focus(state, 'original');
      result = _describe(s);
      break;

    case 'focus_modified_selects_move':
      final List<Object?> moves = <Object?>[
        _move('move:A', <int>[10, 15], <int>[20, 25]),
        _move('move:B', <int>[30, 35], <int>[40, 45]),
      ];
      final _Setup s =
          _setup(state, moves: moves, compare: moves[1]);
      _setCursor(state, 'modified', _Position(42));
      _focus(state, 'original');
      _focus(state, 'modified');
      result = _describe(s);
      break;

    case 'focus_no_cursor_clears':
      final List<Object?> moves = <Object?>[
        _move('move:A', <int>[10, 15], <int>[20, 25]),
      ];
      final _Setup s =
          _setup(state, moves: moves, active: moves[0]);
      _focus(state, 'modified');
      result = _describe(s);
      break;

    case 'compare_action_toggle':
      final _Setup s = _setup(state, moves: <Object?>[
        _move('move:A', <int>[10, 15], <int>[20, 25]),
      ]);
      final _State st = (s.root as dynamic).state as _State;
      final _Action compareAction =
          st.actions.firstWhere((_Action a) => a.label == 'Compare');
      compareAction.fire();
      final Map<String, Object?> afterFirst = _describe(s);
      compareAction.fire();
      result = <String, Object?>{
        'afterFirst': afterFirst,
        'afterSecond': _describe(s),
      };
      break;

    case 'layout_change_positioning':
      final _Setup s = _setup(state, moves: <Object?>[
        _move('move:A', <int>[10, 15], <int>[20, 25]),
      ]);
      final Map<String, Object?> before = _describe(s);
      _setLayout(state, 'original', <String, Object?>{
        'width': 1500,
        'height': 900,
        'verticalScrollbarWidth': 20,
        'contentLeft': 90,
        'glyphMarginWidth': 30,
        'lineNumbersWidth': 50,
      });
      result = <String, Object?>{
        'before': before,
        'after': _describe(s),
      };
      break;

    case 'custom_layout_formula':
      result = _describe(_setup(
        state,
        moves: <Object?>[
          _move('move:A', <int>[10, 15], <int>[20, 25]),
        ],
        layoutOriginal: <String, Object?>{
          'width': 800,
          'height': 500,
          'verticalScrollbarWidth': 9,
          'contentLeft': 60,
          'glyphMarginWidth': 12,
          'lineNumbersWidth': 24,
        },
        layoutModified: <String, Object?>{
          'width': 800,
          'height': 500,
          'verticalScrollbarWidth': 11,
          'contentLeft': 80,
          'glyphMarginWidth': 16,
          'lineNumbersWidth': 32,
        },
      ));
      break;

    case 'dispose_feature':
      final _Setup s = _setup(state, moves: <Object?>[
        _move('move:A', <int>[10, 15], <int>[20, 25]),
      ]);
      s.feature.dispose();
      result = _describe(s);
      break;

    case 'move_with_fractional_midpoints':
      result = _describe(_setup(
        state,
        moves: <Object?>[
          _move('move:A', <int>[11, 14], <int>[21, 24]),
        ],
        originalTops: <int, Object?>{11: 201, 14: 262},
        modifiedTops: <int, Object?>{21: 401, 24: 462},
      ));
      break;

    default:
      throw StateError('unknown truth case: $name');
  }

  return <String, Object?>{
    'journal': state.journal,
    'result': result,
  };
}

void main() {
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    expected[entry[0] as String] = _norm(entry[1]);
  }

  for (final String name in expected.keys) {
    test('case: $name', () {
      final _State state = _State();
      target.movedBlocksLinesFeatureEnvironment = _install(state);
      final Object? actual = _norm(_runCase(name, state));
      expect(actual, equals(expected[name]), reason: name);
    });
  }
}
