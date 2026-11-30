// 1:1 port of vscode/src/vs/editor/browser/widget/diff_editor/diffEditorWidget.ts
// File-local carriers and replay configurators mirror the truth harness seams.

import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../common/editor_common.dart' show EditorType;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;

// --- file-local base (mirrors delegatingEditorImpl.ts) ----------------------

abstract class DelegatingEditor extends _DisposableBase {
  static int idCounter = 0;
  final int _id = ++DelegatingEditor.idCounter;

  dynamic get _targetEditor;

  String getId() => '${getEditorType()}:v2:$_id';

  String getEditorType();
  void updateOptions(dynamic options);
  void onVisible();
  void onHide();
  void layout([dynamic dimension]);
  bool hasTextFocus();
  dynamic saveViewState();
  void restoreViewState(dynamic state);
  dynamic getModel();
  void setModel(dynamic model);

  dynamic getPosition() => _targetEditor.getPosition();
  void setPosition(dynamic position, [String source = 'api']) => _targetEditor.setPosition(position, source);
  dynamic getSelection() => _targetEditor.getSelection();
  List<Object?>? getSelections() => (_targetEditor.getSelections() as List<Object?>?)?.toList();
  void setSelection(dynamic something, [String source = 'api']) => _targetEditor.setSelection(something, source);
  void focus() => _targetEditor.focus();
  void trigger(String? source, String handlerId, dynamic payload) => _targetEditor.trigger(source, handlerId, payload);
  void revealRangeInCenter(dynamic range, [int scrollType = 0]) => _targetEditor.revealRangeInCenter(range, scrollType);
  void revealRange(dynamic range, [int scrollType = 0, bool vertical = false, bool horizontal = true]) => _targetEditor.revealRange(range, scrollType, vertical, horizontal);
  void revealLine(int lineNumber, [int scrollType = 0]) => _targetEditor.revealLine(lineNumber, scrollType);
  void revealLineInCenter(int lineNumber, [int scrollType = 0]) => _targetEditor.revealLineInCenter(lineNumber, scrollType);
  void revealLineInCenterIfOutsideViewport(int lineNumber, [int scrollType = 0]) => _targetEditor.revealLineInCenterIfOutsideViewport(lineNumber, scrollType);
  void revealLineNearTop(int lineNumber, [int scrollType = 0]) => _targetEditor.revealLineNearTop(lineNumber, scrollType);
  void revealPosition(dynamic position, [int scrollType = 0]) => _targetEditor.revealPosition(position, scrollType);
  void revealPositionInCenter(dynamic position, [int scrollType = 0]) => _targetEditor.revealPositionInCenter(position, scrollType);
  void revealPositionInCenterIfOutsideViewport(dynamic position, [int scrollType = 0]) => _targetEditor.revealPositionInCenterIfOutsideViewport(position, scrollType);
  void revealPositionNearTop(dynamic position, [int scrollType = 0]) => _targetEditor.revealPositionNearTop(position, scrollType);
  void setSelections(List<Object?> ranges, [String source = 'api']) => _targetEditor.setSelections(ranges, source);
  void revealLines(int start, int end, [int scrollType = 0]) => _targetEditor.revealLines(start, end, scrollType);
  void revealLinesInCenter(int start, int end, [int scrollType = 0]) => _targetEditor.revealLinesInCenter(start, end, scrollType);
  void revealLinesInCenterIfOutsideViewport(int start, int end, [int scrollType = 0]) => _targetEditor.revealLinesInCenterIfOutsideViewport(start, end, scrollType);
  void revealLinesNearTop(int start, int end, [int scrollType = 0]) => _targetEditor.revealLinesNearTop(start, end, scrollType);
  void revealRangeInCenterIfOutsideViewport(dynamic range, [int scrollType = 0]) => _targetEditor.revealRangeInCenterIfOutsideViewport(range, scrollType);
  void revealRangeNearTop(dynamic range, [int scrollType = 0]) => _targetEditor.revealRangeNearTop(range, scrollType);
  void revealRangeNearTopIfOutsideViewport(dynamic range, [int scrollType = 0]) => _targetEditor.revealRangeNearTopIfOutsideViewport(range, scrollType);
  void revealRangeAtTop(dynamic range, [int scrollType = 0]) => _targetEditor.revealRangeAtTop(range, scrollType);
  int getVisibleColumnFromPosition(dynamic position) => _targetEditor.getVisibleColumnFromPosition(position);
  int getStatusbarColumn(dynamic position) => _targetEditor.getStatusbarColumn(position);
  List<Object?> getSupportedActions() => (_targetEditor.getSupportedActions() as List<Object?>?) ?? <Object?>[];
  dynamic createDecorationsCollection([List<Object?>? decorations]) => _targetEditor.createDecorationsCollection(decorations);
  dynamic changeDecorations(dynamic callback) => _targetEditor.changeDecorations(callback);
}

// --- exported option carrier -----------------------------------------------

class IDiffCodeEditorWidgetOptions {
  IDiffCodeEditorWidgetOptions({
    this.variant,
    this.originalEditor,
    this.modifiedEditor,
    this.runWithOriginalEditorScrollAnchor,
    this.runWithModifiedEditorScrollAnchor,
  });

  Object? variant;
  Object? originalEditor;
  Object? modifiedEditor;
  void Function(int, void Function())? runWithOriginalEditorScrollAnchor;
  void Function(int, void Function())? runWithModifiedEditorScrollAnchor;
}

// --- reactive carriers -----------------------------------------------------

abstract class _DisposableBase implements IDisposable {
  final List<IDisposable> _disposables = <IDisposable>[];
  final _StoreStub _store = _StoreStub('widget');

  T register<T extends IDisposable>(T disposable) {
    _disposables.add(disposable);
    return disposable;
  }

  @override
  void dispose() {
    for (final IDisposable disposable in _disposables) {
      disposable.dispose();
    }
    _disposables.clear();
    _store.dispose();
  }
}

class _DisposableFn extends _DisposableBase {
  _DisposableFn(this.fn);
  final void Function() fn;
  @override
  void dispose() => fn();
}

_DisposableFn _toDisposable(void Function() fn) => _DisposableFn(fn);

final List<Map<String, Object?>> _events = <Map<String, Object?>>[];

void _resetEvents() => _events.clear();

Map<String, Object?> _record(String kind, [Map<String, Object?>? data]) {
  final Map<String, Object?> event = <String, Object?>{'kind': kind};
  if (data != null) event.addAll(data);
  _events.add(event);
  return event;
}

int _obsCounter = 0;
int _refCounter = 0;

class _Reader {
  final Set<Object?> deps = <Object?>{};
  Object? read(Object? observable) => observable is _Obs ? observable.get() : (observable as _Derived).get();
}

final _Reader _readerStub = _Reader();

class _Obs extends _DisposableBase {
  _Obs(this.value, [this.label]) {
    label ??= 'o${++_obsCounter}';
  }

  Object? value;
  String? label;

  Object? get() => value;

  Object? read([Object? reader]) => value;

  void set(Object? next, [Object? tx]) {
    if (identical(next, value) || next == value) return;
    value = next;
    _record('obs.set', <String, Object?>{
      'target': label ?? 'unknown',
      'value': _stable(next),
      'tx': tx != null,
    });
  }

  _Derived map(Object? ownerOrFn, [Object? Function(Object?, Object?)? maybeFn]) {
    final Object? Function(Object?, Object?) fn = maybeFn ?? ownerOrFn as Object? Function(Object?, Object?);
    return _Derived((Object? reader) => fn(read(reader), reader), '${label}.map');
  }

  _Derived flatten() => _Derived((Object? reader) => (read(reader) as _Obs).read(reader), '${label}.flatten');
}

class _Derived extends _DisposableBase {
  _Derived(this.compute, this.label);

  final Object? Function(Object? reader) compute;
  final String label;

  Object? get() => compute(_readerStub);

  Object? read([Object? reader]) => get();

  _Derived map(Object? ownerOrFn, [Object? Function(Object?, Object?)? maybeFn]) {
    final Object? Function(Object?, Object?) fn = maybeFn ?? ownerOrFn as Object? Function(Object?, Object?);
    return _Derived((Object? reader) => fn(read(reader), reader), '${label}.map');
  }

  _Derived flatten() => _Derived((Object? reader) => (read(reader) as _Obs).read(reader), '${label}.flatten');

  _Derived recomputeInitiallyAndOnChange(Object? store, [void Function(Object?)? cb]) {
    _record('derivedDisposable.init', <String, Object?>{'target': label});
    final Object? value = get();
    if (cb != null) cb(value);
    return this;
  }
}

_Obs _observableValue(Object? owner, Object? value) {
  final String name = owner == null ? 'unknown' : _ownerName(owner);
  return _Obs(value, '$name.ov${++_obsCounter}');
}

String _ownerName(Object owner) => owner is DiffEditorWidget ? 'DiffEditorWidget' : owner.runtimeType.toString();

_Derived _derived(Object? owner, Object? Function(Object? reader) compute) =>
    _Derived(compute, '${owner is DiffEditorWidget ? 'DiffEditorWidget' : _ownerName(owner ?? Object())}.derived');

_Derived _derivedDisposable(Object? owner, Object? Function(Object? reader) compute) =>
    _Derived(compute, '${owner is DiffEditorWidget ? 'DiffEditorWidget' : _ownerName(owner ?? Object())}.derivedDisposable');

_Derived _recomputeInitiallyAndOnChange(_Derived observable) => observable.recomputeInitiallyAndOnChange(null);

// --- recorded state --------------------------------------------------------

class _ReplayState {
  final List<_Listener> listeners = <_Listener>[];
  final List<_Scheduler> schedulers = <_Scheduler>[];
  int txCounter = 0;
  late List<String> contributions;
  late Map<String, Object?> config;
  late Map<String, Object?> servicesSpec;
  late Map<String, Object?> construction;
  late Map<String, Object?> widgetOptions;
  late _ModelStub originalModel;
  late _ModelStub modifiedModel;
  late Object? model;
  late _StoreStub options;
  late _EditorsStub editors;
  late _ElementStub domElement;
  late _ElementBundle elements;
  late DiffEditorWidget widget;
  late _WindowStub window;
  late List<_ViewZoneRegistration> viewZoneRegistrations;
  final List<_AutorunEntry> autoruns = <_AutorunEntry>[];
  final List<_ContextKeyEntry> contextBodies = <_ContextKeyEntry>[];
  final List<_Derived> derivedBodies = <_Derived>[];
  List<_RefCounted> refs = <_RefCounted>[];
  Object? boundarySashesValue;
}

final _ReplayState _S = _ReplayState();

class _StoreStub implements IDisposable {
  _StoreStub([this.label = 'store']);
  String label;
  final List<Object?> items = <Object?>[];

  Object? add(Object? item) {
    if (item is _KindDisposable) {
      _record('store.add', <String, Object?>{'kind': item.kind, 'value': _stable(item.value)});
    }
    items.add(item);
    return item;
  }

  void delete(Object? item) => items.remove(item);

  void clear([bool recorded = false]) {
    if (recorded) {
      for (final Object? item in items) {
        if (item is _KindDisposable) _record('store.remove', <String, Object?>{'kind': item.kind});
      }
    }
    items.clear();
  }

  @override
  void dispose() => clear(true);
}

class _KindDisposable implements IDisposable {
  _KindDisposable(this.kind, this.value);
  final String kind;
  final Object? value;
  @override
  void dispose() {}
}

class _AutorunEntry {
  _AutorunEntry(this.fn, this.store);
  final void Function(Object? reader, Object? store) fn;
  _StoreStub? store;
}

class _ContextKeyEntry {
  _ContextKeyEntry(this.key, this.fn);
  final String key;
  final Object? Function(Object? reader) fn;
}

void _recomputeAll() {
  for (final _AutorunEntry a in _S.autoruns) {
    if (a.store != null) a.store!.clear(true);
    a.fn(_readerStub, a.store);
  }
  for (final _Derived d in _S.derivedBodies) d.get();
  for (final _ContextKeyEntry c in _S.contextBodies) {
    _record('contextKey', <String, Object?>{'name': c.key, 'value': _stable(c.fn(_readerStub))});
  }
}

void _autorun(void Function(Object? reader) fn) {
  _S.autoruns.add(_AutorunEntry((Object? reader, Object? store) => fn(reader), null));
  fn(_readerStub);
}

void _autorunWithStore(void Function(Object? reader, Object? store) fn) {
  final _StoreStub store = _StoreStub('autorunStore');
  _S.autoruns.add(_AutorunEntry(fn, store));
  fn(_readerStub, store);
}

void _transaction(void Function(Object? tx) fn) {
  final Map<String, Object?> tx = <String, Object?>{'id': ++_S.txCounter};
  _record('transactionStart', <String, Object?>{'id': tx['id']});
  fn(tx);
  _record('transactionEnd', <String, Object?>{'id': tx['id']});
}

void _subtransaction(Object? outer, void Function(Object? tx) fn) {
  _record('subtransaction', <String, Object?>{'outer': outer == null ? null : (outer as Map)['id']});
  fn(outer);
}

_Obs _disposableObservableValue(Object? owner, Object? value) => _observableValue(owner, value);

// --- dom carriers ----------------------------------------------------------

class _StyleStub {
  _StyleStub(this.label);
  final String label;
  final Map<String, Object?> values = <String, Object?>{};

  void operator []=(String key, Object? value) {
    _record('style', <String, Object?>{'target': label, 'key': key, 'value': _stable(value)});
    values[key] = value;
  }

  Object? operator [](String key) => values[key];

  Map<String, Object?> snapshot() {
    final List<String> keys = values.keys.toList()..sort();
    return <String, Object?>{for (final String k in keys) k: values[k]};
  }
}

class _ClassListStub {
  _ClassListStub(this.label);
  final String label;
  final List<String> classes = <String>[];

  void toggle(String name, [bool? force]) {
    _record('classList.toggle', <String, Object?>{'target': label, 'name': name, 'force': force == null ? null : force});
    final bool on = force ?? !classes.contains(name);
    if (on && !classes.contains(name)) classes.add(name);
    if (!on) classes.removeWhere((String c) => c == name);
  }
}

class _ElementStub extends _DisposableBase {
  _ElementStub(this.label);
  final String label;
  late final _StyleStub style;
  late final _ClassListStub classList;
  final List<_ElementStub> children = <_ElementStub>[];

  void appendChild(_ElementStub child) {
    _record('appendChild', <String, Object?>{'parent': label, 'child': child.label});
    children.add(child);
  }

  void remove() => _record('remove', <String, Object?>{'target': label});
}

class _ElementBundle {
  _ElementBundle(this.root, this.original, this.modified, this.accessibleDiffViewer);
  final _ElementStub root;
  final _ElementStub original;
  final _ElementStub modified;
  final _ElementStub accessibleDiffViewer;
}

_ElementBundle _h(String spec, Map<String, Object?>? attrs, List<_ElementBundle> children) {
  String label = 'element';
  final int at = spec.indexOf('@');
  if (at >= 0) label = spec.substring(at + 1);
  else if (spec.contains('monaco-diff-editor')) label = 'root';
  else if (spec.contains('accessibleDiffViewer')) label = 'accessibleDiffViewer';
  else if (spec.contains('modified')) label = 'modified';
  else if (spec.contains('original')) label = 'original';
  _record('h', <String, Object?>{'tag': spec, 'label': label});
  final _ElementStub el = _ElementStub(label);
  el.classList = _ClassListStub(label);
  el.style = _StyleStub(label);
  final Object? style = attrs == null ? null : attrs['style'];
  if (style is Map) {
    final List<String> keys = style.keys.map((Object? k) => k.toString()).toList()..sort();
    for (final String k in keys) el.style.values[k] = style[k];
  }
  _ElementStub original = el;
  _ElementStub modified = el;
  _ElementStub accessible = el;
  for (final _ElementBundle child in children) {
    final _ElementStub element = child.root;
    el.appendChild(element);
    if (element.label == 'original') original = element;
    if (element.label == 'modified') modified = element;
    if (element.label == 'accessibleDiffViewer') accessible = element;
  }
  return _ElementBundle(el, original, modified, accessible);
}

class _WindowStub {
  final String label = 'window';
}

_WindowStub _getWindow(_ElementStub el) {
  _record('getWindow', <String, Object?>{'target': el.label});
  return _WindowStub();
}

class _Listener {
  _Listener(this.type, this.fn);
  final String type;
  final void Function(Object?) fn;
}

void _addDisposableListener(Object? target, String type, void Function(Object?) fn, [bool capture = false]) {
  _record('listener', <String, Object?>{'target': (target as _WindowStub?)?.label, 'type': type, 'capture': capture});
  _S.listeners.add(_Listener(type, fn));
}

void _fireListener(String type) {
  final List<_Listener> list = _S.listeners.where((_Listener l) => l.type == type).toList();
  _record('listener.fire', <String, Object?>{'type': type});
  for (final _Listener l in list) l.fn(<String, Object?>{'type': type});
}

class _Scheduler extends _DisposableBase {
  _Scheduler(this.callback, this.delay);
  final void Function() callback;
  final int delay;
  bool scheduled = false;

  void schedule() {
    _record('debouncer.schedule', <String, Object?>{});
    scheduled = true;
  }

  void cancel() {
    _record('debouncer.cancel', <String, Object?>{});
    scheduled = false;
  }

  void trigger() {
    if (!scheduled) return;
    scheduled = false;
    callback();
  }
}

_Scheduler _runOnceScheduler(void Function() cb, int delay) {
  final _Scheduler s = _Scheduler(cb, delay);
  _S.schedulers.add(s);
  return s;
}

// --- model / editor / view-model carriers ----------------------------------

class _Position {
  _Position(this.lineNumber, this.column);
  final Object? lineNumber;
  final Object? column;
}

class _Range {
  _Range(this.startLineNumber, this.startColumn, this.endLineNumber, this.endColumn);
  final Object? startLineNumber;
  final Object? startColumn;
  final Object? endLineNumber;
  final Object? endColumn;

  _Position getStartPosition() => _Position(startLineNumber, startColumn);
  _Position getEndPosition() => _Position(endLineNumber, endColumn);

  static _Range plusRange(_Range a, _Range b) => _Range(
        _min(a.startLineNumber, b.startLineNumber),
        _min(a.startColumn, b.startColumn),
        _max(a.endLineNumber, b.endLineNumber),
        _max(a.endColumn, b.endColumn),
      );
}

class _LineRange {
  _LineRange(this.startLineNumber, this.endLineNumberExclusive);
  final Object? startLineNumber;
  final Object? endLineNumberExclusive;

  bool get isEmpty => startLineNumber == endLineNumberExclusive;

  _Range toExclusiveRange() => _Range(startLineNumber, 1, _sub(endLineNumberExclusive, 1), 9007199254740991);

  bool contains(Object? line) => _ge(line, startLineNumber) == true && _lt(line, endLineNumberExclusive) == true;

  _LineRange? intersect(_LineRange other) {
    final Object? s = _max(startLineNumber, other.startLineNumber);
    final Object? e = _min(endLineNumberExclusive, other.endLineNumberExclusive);
    return _le(s, e) == true ? _LineRange(s, e) : null;
  }

  static _LineRange fromRange(_Range r) => _LineRange(r.startLineNumber, _add(r.endLineNumber, 1));
}

class _LineRangeMapping {
  _LineRangeMapping(this.original, this.modified, [this.innerChanges]);
  final _LineRange original;
  final _LineRange modified;
  final List<_RangeMapping>? innerChanges;

  _LineRangeMapping get lineRangeMapping => this;

  _LineRangeMapping flip() => _LineRangeMapping(modified, original, innerChanges);
}

class _RangeMapping {
  _RangeMapping(this.originalRange, this.modifiedRange);
  final _Range originalRange;
  final _Range modifiedRange;
}

class _RefCounted extends _DisposableBase {
  _RefCounted(this.object, this.id);
  final Object? object;
  final String id;

  static _RefCounted create(Object? object, [String? ownerLabel]) {
    final _RefCounted r = _RefCounted(object, 'ref${++_refCounter}');
    _record('refCounted.create', <String, Object?>{'object': _stable(object), 'owner': ownerLabel});
    return r;
  }

  _RefCounted createNewRef([Object? owner]) {
    final _RefCounted r = _RefCounted(object, 'ref${++_refCounter}');
    _record('refCounted.newRef', <String, Object?>{'object': _stable(object)});
    return r;
  }

  @override
  void dispose() => _record('refCounted.dispose', <String, Object?>{'id': id});
}

class _ModelStub extends _DisposableBase {
  _ModelStub(this.label, this.spec);
  final String label;
  final Map<String, Object?> spec;
  void Function(Object?)? willDispose;

  Object? getValueInRange(_Range range) {
    _record('getValueInRange', <String, Object?>{'side': label, 'range': _stable(range)});
    return spec['value'] ?? '${label}.text';
  }

  Object? getLineCount() => spec['lineCount'] ?? 1;

  void Function(Object?) onWillDispose(void Function(Object?) fn) {
    willDispose = fn;
    return (_) {};
  }

  void fireWillDispose() {
    _record('model.willDispose', <String, Object?>{'side': label});
    if (willDispose != null) willDispose!(<String, Object?>{});
  }
}

class _ViewModelStub extends _DisposableBase {
  _ViewModelStub(this.label, this.model);
  final String label;
  final Object? model;
  late _Obs diff;
  late _Obs isDiffUpToDate;
  late _Obs unchangedRegions;
  late _Obs movedTextToCompare;

  Object? serializeState() {
    _record('serializeState', <String, Object?>{'label': label});
    return <String, Object?>{'label': label};
  }

  void restoreSerializedState(Object? state) =>
      _record('restoreSerializedState', <String, Object?>{'label': label, 'state': _stable(state)});

  Future<void> waitForDiff() async {
    _record('waitForDiff', <String, Object?>{'label': label});
  }
}

class _EventStub {
  _EventStub(this.name);
  final String name;
  final List<void Function(Object?)> listeners = <void Function(Object?)>[];

  void Function(Object?) subscribe(void Function(Object?) fn) {
    listeners.add(fn);
    return (Object? v) {};
  }

  void fire(Object? value) {
    _record('event.fire', <String, Object?>{'name': name, 'value': _stable(value)});
    for (final void Function(Object?) fn in listeners.toList()) fn(value);
  }
}

class _CodeEditorStub extends _DisposableBase {
  _CodeEditorStub(this.label);
  final String label;
  Object? position = _Position(1, 1);
  Object? selection;
  Object? model;
  bool textFocused = false;
  bool widgetFocused = false;
  Map<String, Object?> layoutInfo = <String, Object?>{};
  late final _EventStub onDidChangeCursorPosition = _EventStub('onDidChangeCursorPosition.$label');
  late final _EventStub onDidContentSizeChange = _EventStub('onDidContentSizeChange.$label');

  void _rec(String method, [List<Object?> args = const <Object?>[]]) =>
      _record('editor', <String, Object?>{'editor': label, 'method': method, 'args': _stable(args)});

  void layout(Object? dimension, [bool force = false]) {
    _rec('layout', <Object?>[dimension, force]);
    final Map<String, Object?> map = (dimension as Map?)?.cast<String, Object?>() ?? <String, Object?>{};
    layoutInfo = <String, Object?>{
      'label': '$label.layout',
      'width': map['width'],
      'height': map['height'],
    };
  }

  Map<String, Object?> getLayoutInfo() {
    _rec('getLayoutInfo');
    return layoutInfo;
  }

  void setModel(Object? value) {
    _rec('setModel', <Object?>[value]);
    model = value;
  }

  Object? getModel() {
    _rec('getModel');
    return model;
  }

  Map<String, Object?> saveViewState() {
    _rec('saveViewState');
    return <String, Object?>{'label': '$label.viewState'};
  }

  void restoreViewState(Object? state) => _rec('restoreViewState', <Object?>[state]);
  void onVisible() => _rec('onVisible');
  void onHide() => _rec('onHide');
  void handleInitialized() => _rec('handleInitialized');

  bool hasTextFocus() {
    _rec('hasTextFocus');
    return textFocused;
  }

  bool hasWidgetFocus() {
    _rec('hasWidgetFocus');
    return widgetFocused;
  }

  Object? getPosition() {
    _rec('getPosition');
    return position;
  }

  Object? getSelection() {
    _rec('getSelection');
    return selection;
  }

  void setPosition(Object? value) {
    _rec('setPosition', <Object?>[value]);
    position = value;
  }

  void setSelection(Object? value) {
    _rec('setSelection', <Object?>[value]);
    selection = value;
  }

  void revealRangeInCenter(Object? range, [int scrollType = 0]) => _rec('revealRangeInCenter', <Object?>[range]);
  void pushUndoStop() => _rec('pushUndoStop');
  void executeEdits(Object? source, Object? edits) => _rec('executeEdits', <Object?>[source, edits]);
  void focus() => _rec('focus');
  void trigger(Object? source, Object? handlerId, Object? payload) => _rec('trigger', <Object?>[source, handlerId, payload]);
  int getContentHeight() {
    _rec('getContentHeight');
    return 100;
  }
}

class _EditorsStub extends _DisposableBase {
  _EditorsStub(this.original, this.modified) {
    originalObs = <String, Object?>{'layoutInfoDecorationsLeft': _Obs(_S.servicesSpec['layoutInfoDecorationsLeft'] ?? 5, 'editors.decorationsLeft')};
    _record('createInstance', <String, Object?>{'type': 'DiffEditorEditors'});
  }

  final _CodeEditorStub original;
  final _CodeEditorStub modified;
  late final Map<String, Object?> originalObs;
  late final _EventStub onDidContentSizeChange = _EventStub('onDidContentSizeChange');

  int getContentHeight() {
    _record('editors.getContentHeight', <String, Object?>{});
    return 100;
  }
}

class _OptionsStub extends _DisposableBase {
  _OptionsStub(Map<String, Object?> spec) {
    _Obs opt(String name, Object? value) => _Obs(value, 'options.$name');
    hideUnchangedRegions = opt('hideUnchangedRegions', spec['hideUnchangedRegions'] == true);
    hideUnchangedRegionsMinimumLineCount = opt('hideUnchangedRegionsMinimumLineCount', 3);
    hideUnchangedRegionsContextLineCount = opt('hideUnchangedRegionsContextLineCount', 3);
    diffAlgorithm = opt('diffAlgorithm', 'advanced');
    ignoreTrimWhitespace = opt('ignoreTrimWhitespace', spec['ignoreTrimWhitespace'] != false);
    maxComputationTimeMs = opt('maxComputationTimeMs', 5000);
    showMoves = opt('showMoves', spec['showMoves'] == true);
    isInEmbeddedEditor = opt('isInEmbeddedEditor', spec['isInEmbeddedEditor'] == true);
    couldShowInlineViewBecauseOfSize = opt('couldShowInlineViewBecauseOfSize', spec['couldShowInlineViewBecauseOfSize'] == true);
    renderSideBySide = opt('renderSideBySide', spec['renderSideBySide'] != false);
    temporaryInlineMode = opt('temporaryInlineMode', spec['temporaryInlineMode'] == true);
    renderSideBySideInAutomaticMode = opt('renderSideBySideInAutomaticMode', spec['renderSideBySideInAutomaticMode'] != false);
    onlyShowAccessibleDiffViewer = opt('onlyShowAccessibleDiffViewer', spec['onlyShowAccessibleDiffViewer'] == true);
    shouldRenderGutterMenu = opt('shouldRenderGutterMenu', spec['shouldRenderGutterMenu'] != false);
    renderOverviewRuler = opt('renderOverviewRuler', spec['renderOverviewRuler'] != false);
    originalEditable = opt('originalEditable', spec['originalEditable'] != false);
    readOnly = opt('readOnly', spec['readOnly'] == true);
    inlineViewHideOriginalLineNumbers = opt('inlineViewHideOriginalLineNumbers', spec['inlineViewHideOriginalLineNumbers'] == true);
    enableSplitViewResizing = opt('enableSplitViewResizing', spec['enableSplitViewResizing'] != false);
    width = opt('width', 0);
    smoothResizeStartWidth = opt('smoothResizeStartWidth', null);
  }

  late final _Obs hideUnchangedRegions;
  late final _Obs hideUnchangedRegionsMinimumLineCount;
  late final _Obs hideUnchangedRegionsContextLineCount;
  late final _Obs diffAlgorithm;
  late final _Obs ignoreTrimWhitespace;
  late final _Obs maxComputationTimeMs;
  late final _Obs showMoves;
  late final _Obs isInEmbeddedEditor;
  late final _Obs couldShowInlineViewBecauseOfSize;
  late final _Obs renderSideBySide;
  late final _Obs temporaryInlineMode;
  late final _Obs renderSideBySideInAutomaticMode;
  late final _Obs onlyShowAccessibleDiffViewer;
  late final _Obs shouldRenderGutterMenu;
  late final _Obs renderOverviewRuler;
  late final _Obs originalEditable;
  late final _Obs readOnly;
  late final _Obs inlineViewHideOriginalLineNumbers;
  late final _Obs enableSplitViewResizing;
  late final _Obs width;
  late final _Obs smoothResizeStartWidth;

  void setWidth(Object? value, Object? smooth) {
    _record('setWidth', <String, Object?>{'width': _stable(value), 'smooth': _stable(smooth)});
    width.set(value);
    smoothResizeStartWidth.set(smooth);
  }

  void setModel(Object? model) => _record('options.setModel', <String, Object?>{'model': _stable(model)});

  void updateOptions(Object? changes) {
    _record('updateOptions', <String, Object?>{'changes': _stable(changes)});
    if (changes is Map) {
      for (final Object? key in changes.keys) {
        final String name = key.toString();
        final Object? field = _optionField(name);
        if (field is _Obs) field.set(changes[key]);
      }
    }
  }

  _Obs? _optionField(String name) {
    switch (name) {
      case 'hideUnchangedRegions': return hideUnchangedRegions;
      case 'hideUnchangedRegionsMinimumLineCount': return hideUnchangedRegionsMinimumLineCount;
      case 'hideUnchangedRegionsContextLineCount': return hideUnchangedRegionsContextLineCount;
      case 'diffAlgorithm': return diffAlgorithm;
      case 'ignoreTrimWhitespace': return ignoreTrimWhitespace;
      case 'maxComputationTimeMs': return maxComputationTimeMs;
      case 'showMoves': return showMoves;
      case 'isInEmbeddedEditor': return isInEmbeddedEditor;
      case 'couldShowInlineViewBecauseOfSize': return couldShowInlineViewBecauseOfSize;
      case 'renderSideBySide': return renderSideBySide;
      case 'temporaryInlineMode': return temporaryInlineMode;
      case 'renderSideBySideInAutomaticMode': return renderSideBySideInAutomaticMode;
      case 'onlyShowAccessibleDiffViewer': return onlyShowAccessibleDiffViewer;
      case 'shouldRenderGutterMenu': return shouldRenderGutterMenu;
      case 'renderOverviewRuler': return renderOverviewRuler;
      case 'originalEditable': return originalEditable;
      case 'readOnly': return readOnly;
      case 'inlineViewHideOriginalLineNumbers': return inlineViewHideOriginalLineNumbers;
      case 'enableSplitViewResizing': return enableSplitViewResizing;
      default: return null;
    }
  }

  void resetWidthBasedLayout([Object? tx]) =>
      _record('resetWidthBasedLayout', <String, Object?>{'tx': tx == null ? null : (tx as Map)['id']});
}

class _FeatureStub extends _DisposableBase {
  _FeatureStub(this.label);
  final String label;
  Object? width;
  bool isUpdatingHiddenAreas = false;
  late _Obs viewZones;
  void Function()? close;
  void Function()? next;
  void Function()? prev;
  void Function(Object?)? layout;
}

class _SizeObserverStub extends _DisposableBase {
  _SizeObserverStub(Object? dimension) {
    final Map<String, Object?> map = (dimension as Map?)?.cast<String, Object?>() ?? <String, Object?>{};
    width = _Obs(map['width'] ?? 0, 'width');
    height = _Obs(map['height'] ?? 0, 'height');
    _record('sizeObserver.create', <String, Object?>{'dimension': _stable(dimension)});
  }

  late final _Obs width;
  late final _Obs height;
  bool automaticLayout = false;

  void setAutomaticLayout(bool value) {
    _record('setAutomaticLayout', <String, Object?>{'value': value});
    automaticLayout = value;
  }

  void observe(Object? dimension) {
    _record('observe', <String, Object?>{'dimension': _stable(dimension)});
    final Map<String, Object?> map = (dimension as Map?)?.cast<String, Object?>() ?? <String, Object?>{};
    if (map['width'] != null) width.set(map['width']);
    if (map['height'] != null) height.set(map['height']);
  }
}

class _SashLayoutStub extends _DisposableBase {
  _SashLayoutStub(Object? dimensions) {
    _record('sashLayout.create', <String, Object?>{'dimensions': _stable(dimensions)});
    sashLeft = _Obs(_S.servicesSpec['sashLeft'] ?? 40, 'sash.sashLeft');
  }
  late final _Obs sashLeft;
  void resetSash() => _record('sash.reset', <String, Object?>{});
}

class _ViewZoneRegistration {
  _ViewZoneRegistration(this.editor, this.zones, this.cb, this.ignore);
  final String editor;
  final _Derived zones;
  final void Function(bool) cb;
  final Object? ignore;
}

Object? _translatePosition(_Position position, Object? mappings) {
  _record('translatePosition', <String, Object?>{'position': _stable(position), 'mappings': _stable(mappings)});
  final List<Object?> list = (mappings as List<Object?>?) ?? <Object?>[];
  if (list.isEmpty) return _Range(position.lineNumber, position.column, position.lineNumber, position.column);
  final _LineRangeMapping m = list.first as _LineRangeMapping;
  final Object? line = _add(position.lineNumber, _sub(m.modified.startLineNumber, m.original.startLineNumber));
  return _Range(line, position.column, line, position.column);
}

class _AccessibilitySignals {
  static const String diffLineDeleted = 'diffLineDeleted';
  static const String diffLineInserted = 'diffLineInserted';
  static const String diffLineModified = 'diffLineModified';
}

// --- widget port -----------------------------------------------------------

class DiffEditorWidget extends DelegatingEditor {
  DiffEditorWidget(
    this._domElement,
    Object? options,
    IDiffCodeEditorWidgetOptions codeEditorWidgetOptions,
    this._parentContextKeyService,
    this._parentInstantiationService,
    this._codeEditorService,
    Object? accessibilitySignalService,
    Object? editorProgressService,
  ) {
    elements = _h('div.monaco-diff-editor.side-by-side', <String, Object?>{
      'style': <String, Object?>{'position': 'relative', 'height': '100%'},
    }, <_ElementBundle>[
      _h('div.editor.original@original', <String, Object?>{
        'style': <String, Object?>{'position': 'absolute', 'height': '100%'},
      }, const <_ElementBundle>[]),
      _h('div.editor.modified@modified', <String, Object?>{
        'style': <String, Object?>{'position': 'absolute', 'height': '100%'},
      }, const <_ElementBundle>[]),
      _h('div.accessibleDiffViewer@accessibleDiffViewer', <String, Object?>{
        'style': <String, Object?>{'position': 'absolute', 'height': '100%'},
      }, const <_ElementBundle>[]),
    ]);

    _diffModelSrc = register(_disposableObservableValue(this, null));
    _diffModel = _derived(this, (Object? reader) => (_diffModelSrc.read(reader) as _RefCounted?)?.object);
    allUnchangedRegionsShown = _derived(this, (Object? reader) {
      final List<Object?> regions = ((_diffModel.read(reader) as _ViewModelStub?)?.unchangedRegions.read(reader) as List<Object?>?) ?? <Object?>[];
      return regions.every((Object? r) {
        final Map<String, Object?> region = (r as Map).cast<String, Object?>();
        final Object? top = region['top'];
        final Object? bottom = region['bottom'];
        return _ge(_add(top, bottom), region['lineCount']) == true;
      });
    });
    onDidChangeModel = _EventStub('fromObservableLight');

    _contextKeyService = register(_parentContextKeyService.createScoped(_domElement));
    _instantiationService = register(_parentInstantiationService.createChild());
    _boundarySashes = _observableValue(this, null);
    _accessibleDiffViewerShouldBeVisible = _observableValue(this, false);
    _accessibleDiffViewerVisible = _derived(this, (Object? reader) {
      if (_options.onlyShowAccessibleDiffViewer.read(reader) == true) return true;
      return _accessibleDiffViewerShouldBeVisible.read(reader);
    });
    _movedBlocksLinesPart = _observableValue(this, null);
    _layoutInfo = _derived(this, (Object? reader) {
      final Object? fullWidth = _rootSizeObserver.width.read(reader);
      final Object? fullHeight = _rootSizeObserver.height.read(reader);
      if (_rootSizeObserver.automaticLayout) {
        elements.root.style['height'] = '100%';
      } else {
        elements.root.style['height'] = '${_formatNumber(fullHeight)}px';
      }
      final Object? sash = _sash.read(reader);
      final Object? gutter = _gutter.read(reader);
      final Object? gutterWidth = gutter == null ? 0 : (gutter as _FeatureStub).width is _Obs
          ? ((gutter.width as _Obs).read(reader) ?? 0)
          : 0;
      final Object? overviewRulerPartWidth = (_overviewRulerPart.read(reader) as _FeatureStub?)?.width ?? 0;

      Object? originalLeft;
      Object? originalWidth;
      Object? modifiedLeft;
      Object? modifiedWidth;
      Object? gutterLeft;
      final bool sideBySide = sash != null;
      if (sideBySide) {
        final Object? sashLeft = ((sash as _FeatureStub).width as _Obs).read(reader);
        final Object? movedBlocksWidth = (_movedBlocksLinesPart.read(reader) as _FeatureStub?)?.width is _Obs
            ? (((_movedBlocksLinesPart.read(reader) as _FeatureStub).width as _Obs).read(reader) ?? 0)
            : 0;
        originalLeft = 0;
        originalWidth = _sub(_sub(sashLeft, gutterWidth), movedBlocksWidth);
        gutterLeft = _sub(sashLeft, gutterWidth);
        modifiedLeft = sashLeft;
        modifiedWidth = _sub(_sub(fullWidth, modifiedLeft), overviewRulerPartWidth);
      } else {
        gutterLeft = 0;
        final bool hideOriginal = _options.inlineViewHideOriginalLineNumbers.read(reader) == true;
        originalLeft = gutterWidth;
        if (hideOriginal) {
          originalWidth = 0;
        } else {
          originalWidth = _max(5, (_editors.originalObs['layoutInfoDecorationsLeft'] as _Obs).read(reader));
        }
        modifiedLeft = _add(gutterWidth, originalWidth);
        modifiedWidth = _sub(_sub(fullWidth, modifiedLeft), overviewRulerPartWidth);
      }
      elements.original.style['left'] = '${_formatNumber(originalLeft)}px';
      elements.original.style['width'] = '${_formatNumber(originalWidth)}px';
      _editors.original.layout(<String, Object?>{'width': originalWidth, 'height': fullHeight}, true);
      if (gutter is _FeatureStub && gutter.layout != null) gutter.layout!(gutterLeft);
      elements.modified.style['left'] = '${_formatNumber(modifiedLeft)}px';
      elements.modified.style['width'] = '${_formatNumber(modifiedWidth)}px';
      _editors.modified.layout(<String, Object?>{'width': modifiedWidth, 'height': fullHeight}, true);
      return <String, Object?>{
        'modifiedEditor': _editors.modified.getLayoutInfo(),
        'originalEditor': _editors.original.getLayoutInfo(),
      };
    });
    onDidUpdateDiff = _EventStub('fromObservableLight');

    _codeEditorService.willCreateDiffEditor();
    _contextKeyService.createKey('isInDiffEditor', true);
    _domElement.appendChild(elements.root);
    register(_toDisposable(() => elements.root.remove()));

    _rootSizeObserver = register(_SizeObserverStub((options as Map?)?['dimension']));
    _rootSizeObserver.setAutomaticLayout((options as Map?)?['automaticLayout'] == true);
    _options = _instantiationService.createInstance('DiffEditorOptions', <Object?>[options]) as _OptionsStub;

    Object? lastWidth;
    Object? resizeStartWidth;
    int windowResizeEventCount = 0;
    bool resizeWasPointerDriven = false;
    bool pointerDown = false;
    late final _Scheduler smoothResizeScheduler;
    void finishSmoothResize() {
      if (pointerDown) {
        smoothResizeScheduler.schedule();
        return;
      }
      resizeStartWidth = null;
      windowResizeEventCount = 0;
      resizeWasPointerDriven = false;
    }

    smoothResizeScheduler = register(_runOnceScheduler(finishSmoothResize, 200));
    _WindowStub targetWindow = _getWindow(_domElement);
    _addDisposableListener(targetWindow, 'resize', (Object? _) {
      windowResizeEventCount++;
      smoothResizeScheduler.schedule();
    });
    void onPointerDown(Object? _) => pointerDown = true;
    void onPointerUp(Object? _) {
      if (!pointerDown) return;
      pointerDown = false;
      smoothResizeScheduler.cancel();
      finishSmoothResize();
    }
    _addDisposableListener(targetWindow, 'mousedown', onPointerDown, true);
    _addDisposableListener(targetWindow, 'mouseup', onPointerUp, true);
    _addDisposableListener(targetWindow, 'touchstart', onPointerDown, true);
    _addDisposableListener(targetWindow, 'touchend', onPointerUp, true);
    _addDisposableListener(targetWindow, 'touchcancel', onPointerUp, true);
    _autorun((Object? reader) {
      final Object? width = _rootSizeObserver.width.read(reader);
      Object? smoothResizeStartWidth;
      if (lastWidth != null && width != lastWidth) {
        if (resizeStartWidth == null) resizeStartWidth = lastWidth;
        resizeWasPointerDriven = resizeWasPointerDriven || pointerDown;
        if (resizeStartWidth != null && (resizeWasPointerDriven || windowResizeEventCount > 1)) {
          smoothResizeStartWidth = resizeStartWidth;
        }
        smoothResizeScheduler.schedule();
      }
      _options.setWidth(width, smoothResizeStartWidth);
      lastWidth = width;
    });

    _contextKeyService.createKey(EditorContextKeys.isEmbeddedDiffEditor.key, false);
    _bindContextKey(EditorContextKeys.isEmbeddedDiffEditor.key, (Object? reader) => _options.isInEmbeddedEditor.read(reader));
    _bindContextKey(EditorContextKeys.comparingMovedCode.key, (Object? reader) {
      final Object? vm = _diffModel.read(reader);
      if (vm == null) return false;
      return (vm as _ViewModelStub).movedTextToCompare.read(reader) != null;
    });
    _bindContextKey(EditorContextKeys.diffEditorRenderSideBySideInlineBreakpointReached.key, (Object? reader) => _options.couldShowInlineViewBecauseOfSize.read(reader));
    _bindContextKey(EditorContextKeys.diffEditorInlineMode.key, (Object? reader) => _options.renderSideBySide.read(reader) != true);
    _bindContextKey(EditorContextKeys.diffEditorTemporaryInlineMode.key, (Object? reader) => _options.temporaryInlineMode.read(reader));
    _bindContextKey(EditorContextKeys.diffEditorAutomaticRenderSideBySide.key, (Object? reader) => _options.renderSideBySideInAutomaticMode.read(reader));
    _bindContextKey(EditorContextKeys.hasChanges.key, (Object? reader) {
      final Object? vm = _diffModel.read(reader);
      if (vm == null) return false;
      final Object? diff = (vm as _ViewModelStub).diff.read(reader);
      if (diff == null) return false;
      final Map<String, Object?> map = (diff as Map).cast<String, Object?>();
      return ((map['mappings'] as List<Object?>?) ?? <Object?>[]).isNotEmpty;
    });

    _editors = register(_instantiationService.createInstance('DiffEditorEditors', <Object?>[
      elements.original,
      elements.modified,
      _options,
      codeEditorWidgetOptions,
      (Object? a, Object? b, Object? c, Object? d) => null,
    ]) as _EditorsStub);

    _bindContextKey(EditorContextKeys.diffEditorOriginalWritable.key, (Object? reader) => _options.originalEditable.read(reader));
    _bindContextKey(EditorContextKeys.diffEditorModifiedWritable.key, (Object? reader) => _options.readOnly.read(reader) != true);
    _bindContextKey(EditorContextKeys.diffEditorOriginalUri.key, (Object? reader) {
      final Object? vm = _diffModel.read(reader);
      if (vm == null) return '';
      return _uriOf((vm as _ViewModelStub).model, 'original');
    });
    _bindContextKey(EditorContextKeys.diffEditorModifiedUri.key, (Object? reader) {
      final Object? vm = _diffModel.read(reader);
      if (vm == null) return '';
      return _uriOf((vm as _ViewModelStub).model, 'modified');
    });

    _overviewRulerPart = _derivedDisposable(this, (Object? reader) {
      if (_options.renderOverviewRuler.read(reader) != true) return null;
      _record('hotReload', <String, Object?>{'name': 'OverviewRulerFeature'});
      return _instantiationService.createInstance('OverviewRulerFeature', <Object?>[
        _editors,
        elements.root,
        _diffModel,
        _rootSizeObserver.width,
        _rootSizeObserver.height,
        _layoutInfo.map((Object? i, Object? _) => (i as Map)['modifiedEditor']),
      ]);
    })..recomputeInitiallyAndOnChange(_store);

    final Map<String, Object?> dimensions = <String, Object?>{
      'height': _rootSizeObserver.height,
      'width': _rootSizeObserver.width.map((Object? w, Object? reader) => _sub(w, ((_overviewRulerPart.read(reader) as _FeatureStub?)?.width ?? 0))),
    };
    _sashLayout = _SashLayoutStub(dimensions);
    _sash = _derivedDisposable(this, (Object? reader) {
      final Object? showSash = _options.renderSideBySide.read(reader);
      final bool show = showSash == true;
      elements.root.classList.toggle('side-by-side', show);
      if (!show) return null;
      _record('sash.create', <String, Object?>{
        'enable': null,
        'sashLeft': _stable(_sashLayout.sashLeft.get()),
      });
      return _FeatureStub('DiffEditorSash')..width = _sashLayout.sashLeft;
    })..recomputeInitiallyAndOnChange(_store);

    final _Derived unchangedRangesFeature = _derivedDisposable(this, (Object? reader) {
      _record('hotReload', <String, Object?>{'name': 'HideUnchangedRegionsFeature'});
      return _instantiationService.createInstance('HideUnchangedRegionsFeature', <Object?>[
        _editors,
        _diffModel,
        _options,
        codeEditorWidgetOptions.runWithOriginalEditorScrollAnchor,
        codeEditorWidgetOptions.runWithModifiedEditorScrollAnchor,
        codeEditorWidgetOptions.variant ?? 'default',
      ]);
    })..recomputeInitiallyAndOnChange(_store);

    final _Derived decorationsFeature = _derivedDisposable(this, (Object? reader) {
      _record('hotReload', <String, Object?>{'name': 'DiffEditorDecorations'});
      return _instantiationService.createInstance('DiffEditorDecorations', <Object?>[_editors, _diffModel, _options, this]);
    })..recomputeInitiallyAndOnChange(_store);

    final Object? origViewZoneIdsToIgnore = <String>{};
    final Object? modViewZoneIdsToIgnore = <String>{};
    bool isUpdatingViewZones = false;
    final _Derived viewZoneManager = _derivedDisposable(this, (Object? reader) {
      _record('hotReload', <String, Object?>{'name': 'DiffEditorViewZones'});
      return _instantiationService.createInstance('DiffEditorViewZones', <Object?>[
        _getWindow(_domElement),
        _editors,
        _diffModel,
        _options,
        this,
        () => isUpdatingViewZones ||
            (unchangedRangesFeature.read(null) as _FeatureStub).isUpdatingHiddenAreas,
        origViewZoneIdsToIgnore,
        modViewZoneIdsToIgnore,
      ]);
    })..recomputeInitiallyAndOnChange(_store);

    final _Derived originalViewZones = _derived(this, (Object? reader) {
      final Object? zones = (viewZoneManager.read(reader) as _FeatureStub).viewZones.read(reader);
      final Map<String, Object?> map = (zones as Map).cast<String, Object?>();
      final List<Object?> orig = (map['orig'] as List<Object?>?) ?? <Object?>[];
      final Object? feature = unchangedRangesFeature.read(reader);
      final Object? otherZones = (feature is _FeatureStub ? feature.viewZones.read(reader) : null);
      final Object? orig2 = otherZones == null ? null : (otherZones as Map)['origViewZones'];
      return <Object?>[...orig, if (orig2 != null) ...(orig2 as List<Object?>), if (orig2 == null) null];
    });
    final _Derived modifiedViewZones = _derived(this, (Object? reader) {
      final Object? zones = (viewZoneManager.read(reader) as _FeatureStub).viewZones.read(reader);
      final Map<String, Object?> map = (zones as Map).cast<String, Object?>();
      final List<Object?> mod = (map['mod'] as List<Object?>?) ?? <Object?>[];
      final Object? feature = unchangedRangesFeature.read(reader);
      final Object? otherZones = feature is _FeatureStub ? feature.viewZones.read(reader) : null;
      final Object? mod2 = otherZones == null ? null : (otherZones as Map)['modViewZones'];
      return <Object?>[...mod, if (mod2 != null) ...(mod2 as List<Object?>), if (mod2 == null) null];
    });
    register(_applyViewZones(_editors.original, originalViewZones, (bool updating) {
      isUpdatingViewZones = updating;
    }, origViewZoneIdsToIgnore));
    Object? scrollState;
    register(_applyViewZones(_editors.modified, modifiedViewZones, (bool updating) {
      isUpdatingViewZones = updating;
      if (updating) {
        _record('scroll.capture', <String, Object?>{'editor': 'modified'});
        scrollState = <String, Object?>{'kind': 'scrollState'};
      } else {
        if (scrollState != null) _record('scroll.restore', <String, Object?>{'editor': 'modified'});
        scrollState = null;
      }
    }, modViewZoneIdsToIgnore));

    _accessibleDiffViewer = _derivedDisposable(this, (Object? reader) {
      _record('hotReload', <String, Object?>{'name': 'AccessibleDiffViewer'});
      _record('accessibleModel', <String, Object?>{});
      return _instantiationService.createInstance('AccessibleDiffViewer', <Object?>[
        elements.accessibleDiffViewer,
        _accessibleDiffViewerVisible,
        (Object? visible, Object? tx) => _accessibleDiffViewerShouldBeVisible.set(visible, tx),
        _options.onlyShowAccessibleDiffViewer.map((Object? v, Object? _) => v == true ? false : true),
        _rootSizeObserver.width,
        _rootSizeObserver.height,
        _diffModel.map((Object? m, Object? r) {
          if (m == null) return null;
          final Object? diff = (m as _ViewModelStub).diff.read(r);
          if (diff == null) return null;
          final List<Object?> mappings = ((diff as Map)['mappings'] as List<Object?>?) ?? <Object?>[];
          return mappings.map((Object? item) => (item as _LineRangeMapping).lineRangeMapping).toList();
        }),
        <String, Object?>{},
      ]);
    })..recomputeInitiallyAndOnChange(_store);

    final Object? visibility = _accessibleDiffViewerVisible.map((Object? v, Object? _) => v == true ? 'hidden' : 'visible');
    register(_applyStyle(elements.modified, <String, Object?>{'visibility': visibility}));
    register(_applyStyle(elements.original, <String, Object?>{'visibility': visibility}));

    _createDiffEditorContributions();

    _codeEditorService.addDiffEditor();
    register(_toDisposable(() => _codeEditorService.removeDiffEditor()));

    _gutter = _derivedDisposable(this, (Object? reader) {
      if (_options.shouldRenderGutterMenu.read(reader) != true) return null;
      _record('hotReload', <String, Object?>{'name': 'DiffEditorGutter'});
      return _instantiationService.createInstance('DiffEditorGutter', <Object?>[
        elements.root,
        _diffModel,
        _editors,
        _options,
        _sashLayout,
        _boundarySashes,
      ]);
    });

    register(_recomputeInitiallyAndOnChange(_layoutInfo));

    final _Derived movedBlocksPart = _derivedDisposable(this, (Object? reader) {
      _record('hotReload', <String, Object?>{'name': 'MovedBlocksLinesFeature'});
      return <String, Object?>{};
    })..recomputeInitiallyAndOnChange(_store, (Object? value) => _movedBlocksLinesPart.set(value));

    register(_runAndSubscribe(_editors.original.onDidChangeCursorPosition, (Object? e) => _handleCursorPositionChange(e, false)));
    register(_runAndSubscribe(_editors.modified.onDidChangeCursorPosition, (Object? e) => _handleCursorPositionChange(e, true)));

    final _Derived isInitializingDiff = _diffModel.map((Object? m, Object? _) {
      if (m == null) return null;
      final _ViewModelStub vm = m as _ViewModelStub;
      return vm.diff.read(null) == null && vm.isDiffUpToDate.read(null) != true;
    });
    _autorunWithStore((Object? reader, Object? store) {
      if (isInitializingDiff.read(reader) == true) {
        (store as _StoreStub).add(_KindDisposable('progress', null));
        _record('progress.show', <String, Object?>{'delay': 1000});
      }
    });
    _autorunWithStore((Object? reader, Object? store) {
      _record('hotReload', <String, Object?>{'name': 'RevertButtonsFeature'});
      (store as _StoreStub).add(_FeatureStub('RevertButtonsFeature'));
    });
    _autorunWithStore((Object? reader, Object? store) {
      final Object? vm = _diffModel.read(reader);
      if (vm == null) return;
      final Object? model = (vm as _ViewModelStub).model;
      final Map<String, Object?> map = (model as Map).cast<String, Object?>();
      for (final Object? textModel in <Object?>[map['original'], map['modified']]) {
        if (textModel is _ModelStub) {
          textModel.onWillDispose((Object? e) {
            _record('onUnexpectedError', <String, Object?>{'message': 'TextModel got disposed before DiffEditorWidget model got reset'});
            setModel(null);
          });
        }
      }
    });
    _autorun((Object? reader) => _options.setModel(_diffModel.read(reader)));
  }

  final _ElementStub _domElement;
  final dynamic _parentContextKeyService;
  final dynamic _parentInstantiationService;
  final dynamic _codeEditorService;

  late final _ElementBundle elements;
  late final _Obs _diffModelSrc;
  late final _Derived _diffModel;
  late final _Derived allUnchangedRegionsShown;
  late final Object? onDidChangeModel;
  late final dynamic _contextKeyService;
  late final dynamic _instantiationService;
  late final _SizeObserverStub _rootSizeObserver;
  late final _SashLayoutStub _sashLayout;
  late final _Derived _sash;
  late final _Obs _boundarySashes;
  late final _Obs _accessibleDiffViewerShouldBeVisible;
  late final _Derived _accessibleDiffViewerVisible;
  late final _Derived _accessibleDiffViewer;
  late final _OptionsStub _options;
  late final _EditorsStub _editors;
  late final _Derived _overviewRulerPart;
  late final _Obs _movedBlocksLinesPart;
  late final _Derived _gutter;
  late final _Derived _layoutInfo;
  late final Object? onDidUpdateDiff;
  final _StoreStub _deferredDiffModelRefDisposals = _StoreStub();

  bool get collapseUnchangedRegions => _options.hideUnchangedRegions.get() == true;

  Object? get onDidContentSizeChange => _editors.onDidContentSizeChange;

  @override
  dynamic get _targetEditor => _editors.modified;

  void _bindContextKey(String key, Object? Function(Object? reader) fn) {
    final _ContextKeyEntry entry = _ContextKeyEntry(key, fn);
    _S.contextBodies.add(entry);
    _record('contextKey', <String, Object?>{'name': key, 'value': _stable(fn(_readerStub))});
  }

  String _uriOf(Object? model, String side) {
    final Map<String, Object?> map = (model as Map).cast<String, Object?>();
    final Object? textModel = map[side];
    if (textModel is _ModelStub) return textModel.spec['uri']?.toString() ?? side;
    return side;
  }

  int getViewWidth() => (_rootSizeObserver.width.get() as num).toInt();

  Object? getContentHeight() => _editors.getContentHeight();

  void _createDiffEditorContributions() {
    _record('getDiffEditorContributions', <String, Object?>{'names': _stable(_S.contributions)});
    for (final String name in _S.contributions) {
      _record('createInstance', <String, Object?>{'type': name, 'args': _stable(<Object?>[this])});
    }
  }

  @override
  String getEditorType() => EditorType.IDiffEditor;

  @override
  void onVisible() {
    _editors.original.onVisible();
    _editors.modified.onVisible();
  }

  @override
  void onHide() {
    _editors.original.onHide();
    _editors.modified.onHide();
  }

  @override
  void layout([dynamic dimension]) => _rootSizeObserver.observe(dimension);

  @override
  bool hasTextFocus() => _editors.original.hasTextFocus() || _editors.modified.hasTextFocus();

  @override
  Map<String, Object?> saveViewState() => <String, Object?>{
        'original': _editors.original.saveViewState(),
        'modified': _editors.modified.saveViewState(),
        'modelState': (_diffModel.get() as _ViewModelStub?)?.serializeState(),
      };

  @override
  void restoreViewState(dynamic state) {
    if (state is Map && state['original'] != null && state['modified'] != null) {
      _editors.original.restoreViewState(state['original']);
      _editors.modified.restoreViewState(state['modified']);
      if (state['modelState'] != null) {
        (_diffModel.get() as _ViewModelStub?)?.restoreSerializedState(state['modelState']);
      }
    }
  }

  void handleInitialized() {
    _editors.original.handleInitialized();
    _editors.modified.handleInitialized();
  }

  Object? createViewModel(Object? model) {
    _record('createInstance', <String, Object?>{'type': 'DiffEditorViewModel', 'args': _stable(<Object?>[model, _options])});
    final _ViewModelStub vm = _ViewModelStub('vm-options', model);
    vm.diff = _Obs(_mkDiffState(null), 'vm.diff');
    vm.isDiffUpToDate = _Obs(true, 'vm.isDiffUpToDate');
    vm.unchangedRegions = _Obs(<Object?>[], 'vm.unchangedRegions');
    vm.movedTextToCompare = _Obs(null, 'vm.movedTextToCompare');
    return vm;
  }

  @override
  Object? getModel() => (_diffModel.get() as _ViewModelStub?)?.model;

  @override
  void setModel(dynamic model) {
    _RefCounted? vm;
    if (model == null) {
      vm = null;
    } else if (model is _ViewModelStub) {
      vm = _RefCounted.create(model).createNewRef(this);
    } else {
      vm = _RefCounted.create(createViewModel(model));
    }
    setDiffModel(vm);
  }

  void setDiffModel(_RefCounted? viewModel, [Object? tx]) {
    final Object? currentModel = _diffModel.get();
    if (viewModel == null && currentModel != null) {
      (_accessibleDiffViewer.get() as _FeatureStub).close?.call();
    }
    if (!identical(_diffModel.get(), viewModel?.object)) {
      _subtransaction(tx, (Object? subTx) {
        final Object? vm = viewModel?.object;
        final Map<String, Object?>? current = currentModel == null ? null : _map((currentModel as _ViewModelStub).model);
        final Map<String, Object?>? next = vm == null ? null : _map((vm as _ViewModelStub).model);
        if (!identical(current == null ? null : current['original'], next == null ? null : next['original'])
            || !identical(current == null ? null : current['modified'], next == null ? null : next['modified'])) {
          _options.resetWidthBasedLayout(subTx);
        }
        _record('batchEventsGlobally', <String, Object?>{});
        _editors.original.setModel(next == null ? null : next['original']);
        _editors.modified.setModel(next == null ? null : next['modified']);
        final _RefCounted? prevValueRef = (_diffModelSrc.get() as _RefCounted?)?.createNewRef(this);
        _diffModelSrc.set(viewModel == null ? null : viewModel.createNewRef(this), subTx);
        if (prevValueRef != null) {
          _deferredDiffModelRefDisposals.add(prevValueRef);
        }
      });
    }
  }

  @override
  void updateOptions(dynamic changedOptions) => _options.updateOptions(changedOptions);

  _ElementStub getDomNode() => elements.root;
  _ElementStub getContainerDomNode() => _domElement;
  Object? getOriginalEditor() => _editors.original;
  Object? getModifiedEditor() => _editors.modified;

  void setBoundarySashes(Object? sashes) => _boundarySashes.set(sashes);

  bool get ignoreTrimWhitespace => _options.ignoreTrimWhitespace.get() == true;
  int get maxComputationTime => (_options.maxComputationTimeMs.get() as num).toInt();
  bool get renderSideBySide => _options.renderSideBySide.get() == true;
  Object? get renderSideBySideInAutomaticMode => _options.renderSideBySideInAutomaticMode;
  Object? get temporaryInlineMode => _options.temporaryInlineMode;

  void resetWidthBasedLayout() => _options.resetWidthBasedLayout();

  List<Object?>? getLineChanges() {
    final Object? diffState = (_diffModel.get() as _ViewModelStub?)?.diff.get();
    if (diffState == null) return null;
    return toLineChanges(diffState);
  }

  Map<String, Object?>? getDiffComputationResult() {
    final Object? diffState = (_diffModel.get() as _ViewModelStub?)?.diff.get();
    if (diffState == null) return null;
    final Map<String, Object?> map = (diffState as Map).cast<String, Object?>();
    final List<Object?> mappings = (map['mappings'] as List<Object?>?) ?? <Object?>[];
    return <String, Object?>{
      'changes': getLineChanges(),
      'changes2': mappings.map((Object? m) => (m as _LineRangeMapping).lineRangeMapping).toList(),
      'identical': map['identical'] ?? false,
      'quitEarly': map['quitEarly'] ?? false,
    };
  }

  void revert(_LineRangeMapping diff) {
    final Object? model = _diffModel.get();
    if (model == null || (model as _ViewModelStub).isDiffUpToDate.get() != true) return;
    _editors.modified.pushUndoStop();
    final Object? vmModel = model.model;
    final Map<String, Object?> map = (vmModel as Map).cast<String, Object?>();
    final _ModelStub original = map['original'] as _ModelStub;
    _editors.modified.executeEdits('diffEditor', <Object?>[<String, Object?>{
      'range': diff.modified.toExclusiveRange(),
      'text': original.getValueInRange(diff.original.toExclusiveRange()),
    }]);
    _editors.modified.pushUndoStop();
  }

  void revertRangeMappings(List<_RangeMapping> diffs) {
    final Object? model = _diffModel.get();
    if (model == null || (model as _ViewModelStub).isDiffUpToDate.get() != true) return;
    final Map<String, Object?> map = (model.model as Map).cast<String, Object?>();
    final _ModelStub original = map['original'] as _ModelStub;
    final List<Object?> changes = diffs.map((_RangeMapping c) => <String, Object?>{
          'range': c.modifiedRange,
          'text': original.getValueInRange(c.originalRange),
        }).toList();
    _editors.modified.pushUndoStop();
    _editors.modified.executeEdits('diffEditor', changes);
    _editors.modified.pushUndoStop();
  }

  void revertFocusedRangeMappings() {
    final Object? model = _diffModel.get();
    if (model == null || (model as _ViewModelStub).isDiffUpToDate.get() != true) return;
    final Object? diff = model.diff.get();
    if (diff == null) return;
    final List<Object?> diffs = ((diff as Map)['mappings'] as List<Object?>?) ?? <Object?>[];
    if (diffs.isEmpty) return;
    final _CodeEditorStub modifiedEditor = _editors.modified;
    if (!modifiedEditor.hasTextFocus()) return;
    final Object? curLineNumber = (modifiedEditor.getPosition() as _Position?)?.lineNumber;
    final Object? selection = modifiedEditor.getSelection();
    final _LineRange selectedRange = selection is _Range
        ? _LineRange.fromRange(selection)
        : _LineRange(_Range(curLineNumber, 0, curLineNumber, 0) as Object?, 0);
    final List<_LineRangeMapping> diffsToRevert = diffs
        .map((Object? d) => (d as _LineRangeMapping))
        .where((_LineRangeMapping d) => d.modified.intersect(selectedRange) != null)
        .toList();
    final Map<String, Object?> map = (model.model as Map).cast<String, Object?>();
    final _ModelStub original = map['original'] as _ModelStub;
    modifiedEditor.pushUndoStop();
    modifiedEditor.executeEdits('diffEditor', diffsToRevert.map((_LineRangeMapping d) => <String, Object?>{
          'range': d.modified.toExclusiveRange(),
          'text': original.getValueInRange(d.original.toExclusiveRange()),
        }).toList());
    modifiedEditor.pushUndoStop();
  }

  void _goTo(_LineRangeMapping diff) {
    _editors.modified.setPosition(_Position(diff.modified.startLineNumber, 1));
    _editors.modified.revealRangeInCenter(diff.modified.toExclusiveRange());
  }

  void goToDiff(String target) {
    final Object? diff = (_diffModel.get() as _ViewModelStub?)?.diff.get();
    if (diff == null) return;
    final List<_LineRangeMapping> diffs = ((diff as Map)['mappings'] as List<Object?>?)?.map(_mappingOf).toList() ?? <_LineRangeMapping>[];
    if (diffs.isEmpty) return;
    final Object? curLineNumber = (_editors.modified.getPosition() as _Position?)?.lineNumber;
    _LineRangeMapping? chosen;
    if (target == 'next') {
      final Object? modifiedLineCount = (_editors.modified.getModel() as _ModelStub?)?.getLineCount();
      if (modifiedLineCount == curLineNumber) {
        chosen = diffs.first;
      } else {
        chosen = diffs.where((_LineRangeMapping d) => _gt(d.modified.startLineNumber, curLineNumber) == true).firstOrNull ?? diffs.first;
      }
    } else {
      final List<_LineRangeMapping> previous = diffs.where((_LineRangeMapping d) => _lt(d.modified.startLineNumber, curLineNumber) == true).toList();
      chosen = previous.isEmpty ? diffs.last : previous.last;
    }
    _goTo(chosen!);
    if (chosen.modified.isEmpty) {
      _playSignal(_AccessibilitySignals.diffLineDeleted, 'diffEditor.goToDiff');
    } else if (chosen.original.isEmpty) {
      _playSignal(_AccessibilitySignals.diffLineInserted, 'diffEditor.goToDiff');
    } else {
      _playSignal(_AccessibilitySignals.diffLineModified, 'diffEditor.goToDiff');
    }
  }

  void revealFirstDiff() {
    final Object? diffModel = _diffModel.get();
    if (diffModel == null) return;
    waitForDiff().then((Object? _) {
      final List<Object?> diffs = (((diffModel as _ViewModelStub).diff.get() as Map?)?['mappings'] as List<Object?>?) ?? <Object?>[];
      if (diffs.isNotEmpty) _goTo(_mappingOf(diffs.first));
    });
  }

  void accessibleDiffViewerNext() => (_accessibleDiffViewer.get() as _FeatureStub).next?.call();
  void accessibleDiffViewerPrev() => (_accessibleDiffViewer.get() as _FeatureStub).prev?.call();

  Future<void> waitForDiff() async {
    final Object? diffModel = _diffModel.get();
    if (diffModel == null) return;
    await (diffModel as _ViewModelStub).waitForDiff();
  }

  Map<String, Object?> mapToOtherSide() {
    final bool isModifiedFocus = _editors.modified.hasWidgetFocus();
    final _CodeEditorStub source = isModifiedFocus ? _editors.modified : _editors.original;
    final _CodeEditorStub destination = isModifiedFocus ? _editors.original : _editors.modified;
    Object? destinationSelection;
    final Object? sourceSelection = source.getSelection();
    if (sourceSelection is _Range) {
      final Object? diff = (_diffModel.get() as _ViewModelStub?)?.diff.get();
      if (diff != null) {
        final List<Object?> mappings = ((diff as Map)['mappings'] as List<Object?>?) ?? <Object?>[];
        final List<_LineRangeMapping> translated = mappings
            .map((Object? m) => isModifiedFocus ? _mappingOf(m).flip() : _mappingOf(m))
            .toList();
        final Object? newRange1 = _translatePosition(sourceSelection.getStartPosition(), translated);
        final Object? newRange2 = _translatePosition(sourceSelection.getEndPosition(), translated);
        destinationSelection = _Range.plusRange(newRange1 as _Range, newRange2 as _Range);
      }
    }
    return <String, Object?>{'destination': destination.label, 'destinationSelection': destinationSelection};
  }

  void switchSide() {
    final Map<String, Object?> result = mapToOtherSide();
    final String label = result['destination'] as String;
    final _CodeEditorStub destination = label == 'modified' ? _editors.modified : _editors.original;
    destination.focus();
    if (result['destinationSelection'] != null) destination.setSelection(result['destinationSelection']);
  }

  void exitCompareMove() {
    final Object? model = _diffModel.get();
    if (model == null) return;
    (model as _ViewModelStub).movedTextToCompare.set(null);
  }

  void collapseAllUnchangedRegions() {
    final Object? regions = (_diffModel.get() as _ViewModelStub?)?.unchangedRegions.get();
    if (regions == null) return;
    _transaction((Object? tx) {
      for (final Object? region in (regions as List<Object?>)) {
        _record('collapseAll', <String, Object?>{'region': _stable(region)});
      }
    });
  }

  void showAllUnchangedRegions() {
    final Object? regions = (_diffModel.get() as _ViewModelStub?)?.unchangedRegions.get();
    if (regions == null) return;
    _transaction((Object? tx) {
      for (final Object? region in (regions as List<Object?>)) {
        _record('showAll', <String, Object?>{'region': _stable(region)});
      }
    });
  }

  void _handleCursorPositionChange(Object? e, bool isModifiedEditor) {
    if (e is Map && e['reason'] == 1) {
      final Map<String, Object?> event = e.cast<String, Object?>();
      final Object? position = event['position'];
      final Object? lineNumber = position is _Position ? position.lineNumber : null;
      final Object? diff = (_diffModel.get() as _ViewModelStub?)?.diff.get();
      if (diff == null) return;
      final List<_LineRangeMapping> diffs = ((diff as Map)['mappings'] as List<Object?>?)?.map(_mappingOf).toList() ?? <_LineRangeMapping>[];
      _LineRangeMapping? found;
      for (final _LineRangeMapping m in diffs) {
        final _LineRange range = isModifiedEditor ? m.modified : m.original;
        if (range.contains(lineNumber)) {
          found = m;
          break;
        }
      }
      if (found == null) return;
      if (found.modified.isEmpty) {
        _playSignal(_AccessibilitySignals.diffLineDeleted, 'diffEditor.cursorPositionChanged');
      } else if (found.original.isEmpty) {
        _playSignal(_AccessibilitySignals.diffLineInserted, 'diffEditor.cursorPositionChanged');
      } else {
        _playSignal(_AccessibilitySignals.diffLineModified, 'diffEditor.cursorPositionChanged');
      }
    }
  }

  void _playSignal(String signal, String source) =>
      _record('playSignal', <String, Object?>{'signal': signal, 'options': <String, Object?>{'source': source}});
}

// --- minified service stubs used by the port --------------------------------

class _ServiceStub extends _DisposableBase {
  _ServiceStub(this.label);
  final String label;

  void Function(Object?, Object?)? _createKeyOverride;

  Object? createScoped(Object? element) {
    _record('createScoped', <String, Object?>{'target': (element as _ElementStub?)?.label});
    final _ServiceStub child = _ServiceStub('scopedContextKeyService');
    child._createKeyOverride = (Object? k, Object? v) =>
        _record('createKey', <String, Object?>{'key': k, 'value': _stable(v)});
    return child;
  }

  void createKey(Object? key, Object? value) {
    if (_createKeyOverride != null) {
      _createKeyOverride!(key, value);
      return;
    }
    _record('createKey', <String, Object?>{'key': key, 'value': _stable(value)});
  }

  Object? createChild() {
    _record('createChild', <String, Object?>{
      'entries': <Object?>[<Object?>[<String, Object?>{}, <String, Object?>{'label': 'scopedContextKeyService'}]],
    });
    return this;
  }

  Object? createInstance(String type, List<Object?> args) {
    _record('createInstance', <String, Object?>{'type': type, 'args': _stable(args)});
    switch (type) {
      case 'DiffEditorOptions':
        return _OptionsStub((_S.config['options'] as Map?)?.cast<String, Object?>() ?? <String, Object?>{});
      case 'DiffEditorEditors':
        return _EditorsStub(_CodeEditorStub('original'), _CodeEditorStub('modified'));
      case 'DiffEditorViewModel':
        return _FeatureStub('vm-options');
      case 'OverviewRulerFeature':
        return _FeatureStub('overviewRuler')..width = _S.servicesSpec['overviewRulerWidth'] ?? 0;
      case 'HideUnchangedRegionsFeature':
        return _FeatureStub('unchangedRanges')
          ..isUpdatingHiddenAreas = false
          ..viewZones = _Obs(<String, Object?>{'orig': <Object?>[], 'mod': <Object?>[]}, 'unchanged.viewZones');
      case 'DiffEditorDecorations':
        return _FeatureStub('decorations');
      case 'DiffEditorViewZones':
        return _FeatureStub('viewZones')
          ..viewZones = _Obs(<String, Object?>{'orig': <Object?>[], 'mod': <Object?>[]}, 'viewZones.viewZones');
      case 'AccessibleDiffViewer':
        return _FeatureStub('accessibleDiffViewer')
          ..close = () { _record('accessible.close', <String, Object?>{}); }
          ..next = () { _record('accessible.next', <String, Object?>{}); }
          ..prev = () { _record('accessible.prev', <String, Object?>{}); };
      case 'DiffEditorGutter':
        return _FeatureStub('gutter')
          ..width = _Obs(_S.servicesSpec['gutterWidth'] ?? 0, 'gutter.width')
          ..layout = (Object? x) { _record('gutter.layout', <String, Object?>{'x': _stable(x)}); };
      case 'RevertButtonsFeature':
        return _FeatureStub('revertButtons');
      case 'MovedBlocksLinesFeature':
        return _FeatureStub('movedBlocksLines');
      default:
        return _FeatureStub(type);
    }
  }

  void willCreateDiffEditor() => _record('willCreateDiffEditor', <String, Object?>{});
  void addDiffEditor() => _record('addDiffEditor', <String, Object?>{});
  void removeDiffEditor() => _record('removeDiffEditor', <String, Object?>{});
  void playSignal(Object? signal, Object? options) =>
      _record('playSignal', <String, Object?>{'signal': _stable(signal), 'options': _stable(options)});
  Object? show(bool immediate, int delay) {
    _record('progress.show', <String, Object?>{'delay': delay});
    return _KindDisposable('progress', null);
  }
}

_DisposableFn _applyStyle(_ElementStub element, Object? style) {
  _record('applyStyle', <String, Object?>{'target': element.label, 'style': _stable(style)});
  return _toDisposable(() {});
}

_DisposableFn _applyViewZones(_CodeEditorStub editor, _Derived zones, void Function(bool) cb, Object? ignore) {
  _record('applyViewZones', <String, Object?>{'editor': editor.label});
  _S.viewZoneRegistrations.add(_ViewZoneRegistration(editor.label, zones, cb, ignore));
  return _toDisposable(() {});
}

_DisposableFn _runAndSubscribe(_EventStub event, void Function(Object?) handler) {
  _record('runAndSubscribe', <String, Object?>{});
  handler(null);
  event.subscribe(handler);
  return _toDisposable(() {});
}

// --- toLineChanges ----------------------------------------------------------

List<Map<String, Object?>> toLineChanges(Object? state) {
  final Map<String, Object?> map = (state as Map).cast<String, Object?>();
  final List<Object?> mappings = (map['mappings'] as List<Object?>?) ?? <Object?>[];
  return mappings.map((Object? item) {
    final _LineRangeMapping m =
        (item is Map ? item['lineRangeMapping'] : item) as _LineRangeMapping;
    Object? originalStartLineNumber;
    Object? originalEndLineNumber;
    Object? modifiedStartLineNumber;
    Object? modifiedEndLineNumber;
    List<_RangeMapping>? innerChanges = m.innerChanges;

    if (m.original.isEmpty) {
      originalStartLineNumber = _sub(m.original.startLineNumber, 1);
      originalEndLineNumber = 0;
      innerChanges = null;
    } else {
      originalStartLineNumber = m.original.startLineNumber;
      originalEndLineNumber = _sub(m.original.endLineNumberExclusive, 1);
    }
    if (m.modified.isEmpty) {
      modifiedStartLineNumber = _sub(m.modified.startLineNumber, 1);
      modifiedEndLineNumber = 0;
      innerChanges = null;
    } else {
      modifiedStartLineNumber = m.modified.startLineNumber;
      modifiedEndLineNumber = _sub(m.modified.endLineNumberExclusive, 1);
    }
    return <String, Object?>{
      'originalStartLineNumber': originalStartLineNumber,
      'originalEndLineNumber': originalEndLineNumber,
      'modifiedStartLineNumber': modifiedStartLineNumber,
      'modifiedEndLineNumber': modifiedEndLineNumber,
      'charChanges': innerChanges == null
          ? null
          : innerChanges.map((_RangeMapping c) => <String, Object?>{
              'originalStartLineNumber': c.originalRange.startLineNumber,
              'originalStartColumn': c.originalRange.startColumn,
              'originalEndLineNumber': c.originalRange.endLineNumber,
              'originalEndColumn': c.originalRange.endColumn,
              'modifiedStartLineNumber': c.modifiedRange.startLineNumber,
              'modifiedStartColumn': c.modifiedRange.startColumn,
              'modifiedEndLineNumber': c.modifiedRange.endLineNumber,
              'modifiedEndColumn': c.modifiedRange.endColumn,
            }).toList(),
    };
  }).toList();
}

// --- numeric helpers -------------------------------------------------------

Object? _add(Object? a, Object? b) {
  if (a is num && b is num) return a + b;
  return null;
}

Object? _sub(Object? a, Object? b) {
  if (a is num && b is num) return a - b;
  return null;
}

Object? _min(Object? a, Object? b) {
  if (a is num && b is num) return a < b ? a : b;
  return null;
}

Object? _max(Object? a, Object? b) {
  if (a is num && b is num) return a > b ? a : b;
  return null;
}

bool? _ge(Object? a, Object? b) {
  if (a is num && b is num) return a >= b;
  return null;
}

bool? _le(Object? a, Object? b) {
  if (a is num && b is num) return a <= b;
  return null;
}

bool? _lt(Object? a, Object? b) {
  if (a is num && b is num) return a < b;
  return null;
}

bool? _gt(Object? a, Object? b) {
  if (a is num && b is num) return a > b;
  return null;
}

String _formatNumber(Object? value) {
  if (value is num) {
    if (value.isNaN || value.isInfinite) return 'NaN';
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value.toString();
  }
  return value?.toString() ?? 'null';
}

// --- stable serialization --------------------------------------------------

Object? _stable(Object? value) {
  if (value == null) return null;
  if (value is bool || value is String) return value;
  if (value is num) {
    if (value.isNaN || value.isInfinite) return null;
    if (value == value.roundToDouble()) return value.toInt();
    return value;
  }
  if (value is Function) return <String, Object?>{};
  if (value is IDiffCodeEditorWidgetOptions) return <String, Object?>{};
  if (value is _SashLayoutStub) {
    return <String, Object?>{'sashLeft': _stable(value.sashLeft)};
  }
  if (value is _Obs) return <String, Object?>{'label': value.label, 'value': _stable(value.value)};
  if (value is _Derived) return <String, Object?>{'label': value.label};
  if (value is _Position) return <Object?>[value.lineNumber, value.column];
  if (value is _Range) return <Object?>[
    value.startLineNumber, value.startColumn, value.endLineNumber, value.endColumn,
  ];
  if (value is _LineRange) return <Object?>[value.startLineNumber, value.endLineNumberExclusive];
  if (value is _RangeMapping) {
    return <String, Object?>{
      'originalRange': _stable(value.originalRange),
      'modifiedRange': _stable(value.modifiedRange),
    };
  }
  if (value is _LineRangeMapping) {
    return <String, Object?>{'original': _stable(value.original), 'modified': _stable(value.modified)};
  }
  if (value is _RefCounted) {
    return <String, Object?>{'id': value.id, 'object': _stable(value.object)};
  }
  if (value is _ElementStub) return value.label;
  if (value is _CodeEditorStub) return value.label;
  if (value is _ModelStub) return value.label;
  if (value is _ViewModelStub) return value.label;
  if (value is _FeatureStub) return value.label;
  if (value is _EditorsStub) return 'editors';
  if (value is _StoreStub) return 'store';
  if (value is _WindowStub) return <String, Object?>{'label': value.label};
  if (value is DiffEditorWidget) {
    return <String, Object?>{
      'allUnchangedRegionsShown': _stable(value.allUnchangedRegionsShown),
      'elements': _stable(value.elements.root),
    };
  }
  if (value is _OptionsStub) {
    return <String, Object?>{
      'couldShowInlineViewBecauseOfSize': _stable(value.couldShowInlineViewBecauseOfSize),
      'diffAlgorithm': _stable(value.diffAlgorithm),
      'enableSplitViewResizing': _stable(value.enableSplitViewResizing),
      'hideUnchangedRegions': _stable(value.hideUnchangedRegions),
      'hideUnchangedRegionsContextLineCount': _stable(value.hideUnchangedRegionsContextLineCount),
      'hideUnchangedRegionsMinimumLineCount': _stable(value.hideUnchangedRegionsMinimumLineCount),
      'ignoreTrimWhitespace': _stable(value.ignoreTrimWhitespace),
      'inlineViewHideOriginalLineNumbers': _stable(value.inlineViewHideOriginalLineNumbers),
      'isInEmbeddedEditor': _stable(value.isInEmbeddedEditor),
      'maxComputationTimeMs': _stable(value.maxComputationTimeMs),
      'onlyShowAccessibleDiffViewer': _stable(value.onlyShowAccessibleDiffViewer),
      'originalEditable': _stable(value.originalEditable),
      'readOnly': _stable(value.readOnly),
      'renderOverviewRuler': _stable(value.renderOverviewRuler),
      'renderSideBySide': _stable(value.renderSideBySide),
      'renderSideBySideInAutomaticMode': _stable(value.renderSideBySideInAutomaticMode),
      'shouldRenderGutterMenu': _stable(value.shouldRenderGutterMenu),
      'showMoves': _stable(value.showMoves),
      'smoothResizeStartWidth': _stable(value.smoothResizeStartWidth),
      'temporaryInlineMode': _stable(value.temporaryInlineMode),
      'width': _stable(value.width),
    };
  }
  if (value is Map) {
    final List<String> keys = value.keys.map((Object? k) => k.toString()).toList()..sort();
    final Map<String, Object?> out = <String, Object?>{};
    for (final String key in keys) {
      if (key.startsWith('_')) continue;
      final Object? item = value[key];
      if (item is Function) continue;
      out[key] = _stable(item);
    }
    return out;
  }
  if (value is List) return value.map(_stable).toList();
  if (value is Set) return value.map(_stable).toList();
  return value.toString();
}

// --- replay configurators --------------------------------------------------

Map<String, Object?> _map(Object? value) =>
    value == null ? <String, Object?>{} : (value as Map).cast<String, Object?>();

List<Object?> _list(Object? value) => (value as List).cast<Object?>();

Map<String, Object?> _snapshot(String label) {
  final Object? ctx = <String, Object?>{
    for (final _ContextKeyEntry c in _S.contextBodies)
      c.key: _stable(c.fn(_readerStub)),
  };
  final DiffEditorWidget w = _S.widget;
  final Map<String, Object?> state = <String, Object?>{
    'elements': <String, Object?>{
      'root': _elementSnapshot(_S.elements.root),
      'original': _elementSnapshot(_S.elements.original),
      'modified': _elementSnapshot(_S.elements.modified),
      'accessibleDiffViewer': _elementSnapshot(_S.elements.accessibleDiffViewer),
    },
    'contextKeys': ctx,
    'allUnchangedRegionsShown': w.allUnchangedRegionsShown.get() == true,
    'viewWidth': w.getViewWidth(),
    'editorType': w.getEditorType(),
    'modelLabel': w.getModel() == null ? null : _stable(w.getModel()),
    'boundarySashes': _stable(_S.boundarySashesValue),
  };
  final Map<String, Object?> result = <String, Object?>{
    'label': label,
    'trace': _events.map(_stable).toList(),
    'state': state,
  };
  _resetEvents();
  return result;
}

Map<String, Object?> _elementSnapshot(_ElementStub? el) {
  if (el == null) return <String, Object?>{};
  return <String, Object?>{'style': el.style.snapshot(), 'classes': el.classList.classes.toList()};
}

_ModelStub _mkModel(Object? spec) {
  final Map<String, Object?> map = spec == null ? <String, Object?>{} : _map(spec);
  return _ModelStub((map['label'] as String?) ?? 'm', map);
}

Object? _mkModelPair(Object? spec) {
  final Map<String, Object?> map = spec == null ? <String, Object?>{} : _map(spec);
  return <String, Object?>{
    'label': map['label'] ?? 'm',
    'original': _mkModel(map['original'] == null ? null : <String, Object?>{'label': 'original', ..._map(map['original'])}),
    'modified': _mkModel(map['modified'] == null ? null : <String, Object?>{'label': 'modified', ..._map(map['modified'])}),
  };
}

_LineRangeMapping _mappingOf(Object? item) =>
    (item is Map ? item['lineRangeMapping'] : item) as _LineRangeMapping;

_LineRangeMapping _mkLineRangeMapping(Object? spec) {
  final Map<String, Object?> map = _map(spec);
  final List<Object?> original = _list(map['original']).cast<Object?>();
  final List<Object?> modified = _list(map['modified']).cast<Object?>();
  List<_RangeMapping>? inner;
  final Object? rawInner = map['innerChanges'];
  if (rawInner != null) {
    inner = _list(rawInner).map((Object? c) {
      final Map<String, Object?> map2 = c is Map ? _map(c) : <String, Object?>{};
      final List<Object?> raw = c is List ? _list(c) : <Object?>[];
      final List<Object?> originalRange = map2['originalRange'] == null
          ? raw.take(4).toList()
          : _list(map2['originalRange']);
      final List<Object?> modifiedRange = map2['modifiedRange'] == null
          ? raw.skip(4).take(4).toList()
          : _list(map2['modifiedRange']);
      return _RangeMapping(
        _Range(originalRange[0], originalRange[1], originalRange[2], originalRange[3]),
        _Range(modifiedRange[0], modifiedRange[1], modifiedRange[2], modifiedRange[3]),
      );
    }).toList();
  }
  return _LineRangeMapping(_LineRange(original[0], original[1]), _LineRange(modified[0], modified[1]), inner);
}

Map<String, Object?> _mkDiffState(Object? spec) {
  final Map<String, Object?> map = spec == null ? <String, Object?>{} : _map(spec);
  final List<Object?> mappings = (map['mappings'] as List<Object?>?) ?? <Object?>[];
  return <String, Object?>{
    'mappings': mappings.map((Object? m) => <String, Object?>{'lineRangeMapping': _mkLineRangeMapping(m)}).toList(),
    'identical': map['identical'] ?? false,
    'quitEarly': map['quitEarly'] ?? false,
  };
}

_ViewModelStub _mkViewModel(Object? spec) {
  final Map<String, Object?> map = spec == null ? <String, Object?>{} : _map(spec);
  final Object? model = _mkModelPair(map['model']);
  final _ViewModelStub vm = _ViewModelStub((map['label'] as String?) ?? 'vm', model);
  vm.diff = _Obs(_mkDiffState(map['diff']), 'vm.diff');
  vm.isDiffUpToDate = _Obs(map['isDiffUpToDate'] != false, 'vm.isDiffUpToDate');
  final List<Object?> regions = (map['unchangedRegions'] as List<Object?>?) ?? <Object?>[];
  vm.unchangedRegions = _Obs(
    regions.map((Object? r) {
      final List<Object?> list = _list(r);
      return <String, Object?>{
        'top': _Obs(list.isEmpty ? 0 : list[0], 'region.top'),
        'bottom': _Obs(list.length < 2 ? 0 : list[1], 'region.bottom'),
        'lineCount': list.length < 3 ? 1 : list[2],
      };
    }).toList(),
    'vm.unchangedRegions',
  );
  vm.movedTextToCompare = _Obs(null, 'vm.movedTextToCompare');
  return vm;
}

void _applyStep(Map<String, Object?> step) {
  final DiffEditorWidget w = _S.widget;
  if (step['setWidth'] != null) _S.widget._rootSizeObserver.width.set(step['setWidth']);
  if (step['setHeight'] != null) _S.widget._rootSizeObserver.height.set(step['setHeight']);
  if (step['setAutomaticLayout'] != null) _S.widget._rootSizeObserver.setAutomaticLayout(step['setAutomaticLayout'] == true);
  if (step['recompute'] == true) _recomputeAll();
  if (step['listener'] != null) _fireListener(step['listener'] as String);
  if (step['finishResize'] == true) {
    for (final _Scheduler s in _S.schedulers) s.trigger();
  }
  if (step['setLayout'] != null) w.layout(step['setLayout']);
  if (step['onVisible'] == true) w.onVisible();
  if (step['onHide'] == true) w.onHide();
  if (step['hasTextFocus'] == true) _record('result', <String, Object?>{'value': w.hasTextFocus()});
  if (step['getContentHeight'] == true) _record('result', <String, Object?>{'value': w.getContentHeight()});
  if (step.containsKey('setBoundarySashes')) {
    w.setBoundarySashes(step['setBoundarySashes']);
    _S.boundarySashesValue = w._boundarySashes.get();
  }
  if (step['setOptions'] != null) w.updateOptions(step['setOptions']);
  if (step['resetWidthBasedLayout'] == true) w.resetWidthBasedLayout();
  if (step.containsKey('setModel')) {
    final Object? spec = step['setModel'];
    if (spec == null || spec == 'null') {
      w.setModel(null);
    } else if (spec is Map && spec['viewModel'] != null) {
      w.setModel(_mkViewModel(spec['viewModel']));
    } else {
      final Object? pair = _mkModelPair(spec);
      w.setModel(pair);
    }
  }
  if (step.containsKey('setDiffModel')) {
    final Object? spec = step['setDiffModel'];
    final _RefCounted? vm = spec == null
        ? null
        : _RefCounted.create(_mkViewModel(spec), 'scenario');
    w.setDiffModel(vm);
  }
  if (step['disposeRefs'] == true) {
    for (final _RefCounted r in _S.refs) r.dispose();
  }
  if (step['saveViewState'] == true) {
    _record('saveViewState', <String, Object?>{'state': _stable(w.saveViewState())});
  }
  if (step['restoreViewState'] != null) w.restoreViewState(step['restoreViewState']);
  if (step['handleInitialized'] == true) w.handleInitialized();
  if (step['fireModelWillDispose'] == true) _S.originalModel.fireWillDispose();
  if (step['revert'] != null) {
    final Map<String, Object?> spec = _map(step['revert']);
    w.revert(_mkLineRangeMapping(<String, Object?>{
      'original': spec['original'],
      'modified': spec['modified'],
    }));
  }
  if (step['revertRangeMappings'] != null) {
    w.revertRangeMappings(_list(step['revertRangeMappings']).map((Object? c) {
      final Map<String, Object?> map = _map(c);
      return _RangeMapping(
        _Range(_list(map['originalRange'])[0], _list(map['originalRange'])[1], _list(map['originalRange'])[2], _list(map['originalRange'])[3]),
        _Range(_list(map['modifiedRange'])[0], _list(map['modifiedRange'])[1], _list(map['modifiedRange'])[2], _list(map['modifiedRange'])[3]),
      );
    }).toList());
  }
  if (step['revertFocusedRangeMappings'] == true) w.revertFocusedRangeMappings();
  if (step['goToDiff'] != null) w.goToDiff(step['goToDiff'] as String);
  if (step['revealFirstDiff'] == true) w.revealFirstDiff();
  if (step['accessibleDiffViewerNext'] == true) w.accessibleDiffViewerNext();
  if (step['accessibleDiffViewerPrev'] == true) w.accessibleDiffViewerPrev();
  if (step['waitForDiff'] == true) w.waitForDiff();
  if (step['mapToOtherSide'] == true) {
    final Map<String, Object?> r = w.mapToOtherSide();
    _record('mapToOtherSide', <String, Object?>{
      'destination': r['destination'],
      'destinationSelection': _stable(r['destinationSelection']),
    });
  }
  if (step['switchSide'] == true) w.switchSide();
  if (step['exitCompareMove'] == true) w.exitCompareMove();
  if (step['collapseAllUnchangedRegions'] == true) w.collapseAllUnchangedRegions();
  if (step['showAllUnchangedRegions'] == true) w.showAllUnchangedRegions();
  if (step['setSelection'] != null) {
    final Map<String, Object?> spec = _map(step['setSelection']);
    final _CodeEditorStub editor = spec['side'] == 'original' ? w._editors.original : w._editors.modified;
    final List<Object?> range = _list(spec['range']);
    editor.selection = _Range(range[0], range[1], range[2], range[3]);
  }
  if (step['fireCursor'] != null) {
    final Map<String, Object?> c = _map(step['fireCursor']);
    final _CodeEditorStub editor = c['side'] == 'original' ? w._editors.original : w._editors.modified;
    final List<Object?> position = _list(c['position']);
    editor.position = _Position(position[0], position[1]);
    editor.selection = c['selection'] == null
        ? null
        : _Range(_list(c['selection'])[0], _list(c['selection'])[1], _list(c['selection'])[2], _list(c['selection'])[3]);
    editor.onDidChangeCursorPosition.fire(<String, Object?>{
      'reason': c['reason'] == 'explicit' ? 1 : 0,
      'position': editor.position,
    });
  }
  if (step['focus'] != null) {
    final _CodeEditorStub editor = step['focus'] == 'original' ? w._editors.original : w._editors.modified;
    editor.textFocused = true;
    editor.widgetFocused = true;
  }
  if (step['viewZones'] != null) {
    for (final _ViewZoneRegistration cb in _S.viewZoneRegistrations) {
      cb.cb(step['viewZones'] == 'start');
      final Object? zones = cb.zones.get();
      _record('viewZones.read', <String, Object?>{'editor': cb.editor, 'zones': _stable(zones)});
    }
  }
  if (step['dispose'] == true) {
    _record('dispose', <String, Object?>{});
    w.dispose();
  }
}

Map<String, Object?> _runScenario(Map<String, dynamic> config) {
  _resetEvents();
  _obsCounter = 0;
  _refCounter = 0;
  _S.config = config;
  _S.servicesSpec = (config['services'] as Map?)?.cast<String, Object?>() ?? <String, Object?>{};
  _S.contributions = ((config['contributions'] as List?) ?? <Object?>[]).map((Object? e) => e.toString()).toList();
  _S.autoruns.clear();
  _S.contextBodies.clear();
  _S.derivedBodies.clear();
  _S.listeners.clear();
  _S.schedulers.clear();
  _S.txCounter = 0;
  _S.viewZoneRegistrations = <_ViewZoneRegistration>[];
  _S.refs = <_RefCounted>[];

  _S.originalModel = _ModelStub('original', _map((config['model'] as Map?)?['original']));
  _S.modifiedModel = _ModelStub('modified', _map((config['model'] as Map?)?['modified']));
  _S.model = <String, Object?>{
    'label': (config['model'] as Map?)?['label'] ?? 'model',
    'original': _S.originalModel,
    'modified': _S.modifiedModel,
  };
  _S.domElement = _ElementStub('container')..classList = _ClassListStub('container');
  _S.window = _WindowStub();

  final _ServiceStub contextKeyService = _ServiceStub('parentContextKeyService');
  final _ServiceStub instantiationService = _ServiceStub('parentInstantiationService');
  final _ServiceStub codeEditorService = _ServiceStub('codeEditorService');
  final _ServiceStub accessibilityService = _ServiceStub('accessibilitySignalService');
  final _ServiceStub progressService = _ServiceStub('editorProgressService');

  final Map<String, Object?> construction = <String, Object?>{
    'dimension': <String, Object?>{'width': 100, 'height': 200},
    ...((config['construction'] as Map?)?.cast<String, Object?>() ?? <String, Object?>{}),
  };

  final DiffEditorWidget widget = DiffEditorWidget(
    _S.domElement,
    construction,
    IDiffCodeEditorWidgetOptions(),
    contextKeyService,
    instantiationService,
    codeEditorService,
    accessibilityService,
    progressService,
  );
  _S.widget = widget;
  _S.elements = widget.elements;
  _S.boundarySashesValue = widget._boundarySashes.get();

  final List<Object?> snapshots = <Object?>[_snapshot('init')];
  for (final Object? rawStep in (config['steps'] as List?) ?? <Object?>[]) {
    final Map<String, Object?> step = _map(rawStep);
    _applyStep(step);
    snapshots.add(_snapshot(step['label'] as String));
  }
  return <String, Object?>{'snapshots': snapshots};
}

Map<String, Object?> _helperResult(Object? spec) {
  final Map<String, Object?> map = _map(spec);
  return <String, Object?>{
    'name': map['name'],
    'result': _stable(toLineChanges(_mkDiffState(map['diff']))),
  };
}

Map<String, Object?> replayScenario(String category, Map<String, dynamic> config) {
  _resetEvents();
  switch (category) {
    case 'meta':
      return <String, Object?>{'exports': <Object?>['DiffEditorWidget', 'toLineChanges']};
    case 'scenario':
      return _runScenario(config);
    case 'toLineChanges':
      return <String, Object?>{
        'results': ((config['cases'] as List?) ?? <Object?>[]).map(_helperResult).toList(),
      };
    default:
      throw StateError('unknown category $category');
  }
}
