// 1:1 port of
// vscode/src/vs/editor/browser/widget/diffEditor/components/accessibleDiffViewer.ts
//
// File-local carriers reproduce the observable/DOM/action-bar/scrollbar/theme
// boundaries; replay configurators let the harness drive those boundaries.

import '../../../../../base/common/arrays.dart'
    show forEachAdjacent, groupAdjacentBy;
import '../../../../../base/common/codicons.dart' show Codicon;
import '../../../../../base/common/keyCodes.dart' show KeyCode, KeyMod;
import '../../../../../editor/common/config/editorOptions.dart'
    show EditorFontLigatures, EditorOption;
import '../../../../../editor/common/core/ranges/lineRange.dart' show LineRange;
import '../../../../../editor/common/core/ranges/offsetRange.dart'
    show OffsetRange;
import '../../../../../editor/common/core/position.dart' show Position;
import '../../../../../editor/common/core/range.dart' show Range;
import '../../../../../editor/common/diff/rangeMapping.dart'
    show LineRangeMapping;
import '../../../../../nls.dart' show localize;

// ---------------------------------------------------------------------------
// reactive carrier (deterministic mirror of the truth harness)
// ---------------------------------------------------------------------------

abstract class _Node {
  int get version;
  Object? get rawValue;
}

class _Reader {
  _Reader(this.store);

  final Set<_Node> deps = <_Node>{};
  final _DisposableStore store;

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

final List<_Autorun> _autoruns = <_Autorun>[];
final List<_Derived<Object?>> _deriveds = <_Derived<Object?>>[];
final List<_Tx> _txStack = <_Tx>[];

void _resetReactivity() {
  _autoruns.clear();
  _deriveds.clear();
  _txStack.clear();
}

class _DisposableStore {
  final List<Object?> items = <Object?>[];

  Object? add(Object? value) {
    items.add(value);
    return value;
  }

  void clear() => items.clear();
  void dispose() => items.clear();
}

class Disposable {
  final _DisposableStore _store = _DisposableStore();

  Object? _register(Object? value) => _store.add(value);
  void dispose() => _store.dispose();
}

class _Disposable {
  _Disposable(this._fn);
  final void Function() _fn;
  void dispose() => _fn();
}

_Disposable toDisposable(void Function() fn) => _Disposable(fn);

class _Tx {
  final Set<_Node> changed = <_Node>{};
}

void _invalidateDependents(_Node node, Set<_Node> changed) {
  for (final _Derived<Object?> d in _deriveds) {
    if (d.deps.contains(node) && !dirtyOf(d)) {
      d.invalidate();
      changed.add(d);
      _invalidateDependents(d, changed);
    }
  }
}

bool dirtyOf(_Derived<Object?> d) => d.isDirty;

class _Obs<T> implements IObservable<T> {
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
  T read(_Reader reader) {
    reader.deps.add(this);
    return _value;
  }

  void set(T value, [_Tx? tx]) {
    if (value == _value) return;
    _value = value;
    _version++;
    final Set<_Node> changed = tx != null ? tx.changed : <_Node>{};
    changed.add(this);
    _invalidateDependents(this, changed);
    if (tx != null) {
      changed.forEach(tx.changed.add);
    } else {
      _flush(changed);
    }
  }

  @override
  IObservable<R> map<R>(R Function(T value, _Reader reader) fn) =>
      _Derived<R>((reader) => fn(read(reader), reader));
}

class _Derived<T> implements IObservable<T> {
  _Derived(this._compute) {
    _deriveds.add(this as _Derived<Object?>);
  }

  final T Function(_Reader reader) _compute;
  Set<_Node> deps = <_Node>{};
  int _version = 0;
  T? _cache;
  bool isDirty = true;
  _DisposableStore store = _DisposableStore();

  @override
  int get version => _version;

  @override
  Object? get rawValue => get();

  @override
  T get() {
    if (isDirty) {
      final _Reader reader = _Reader(store);
      _cache = _compute(reader);
      deps = reader.deps;
      isDirty = false;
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
    if (!isDirty) {
      isDirty = true;
      _version++;
    }
  }

  void recomputeInitiallyAndOnChange(_DisposableStore newStore) {
    store = newStore;
    get();
  }

  @override
  IObservable<R> map<R>(R Function(T value, _Reader reader) fn) =>
      _Derived<R>((reader) => fn(read(reader), reader));
}

_Observable<T> observableValue<T>(T value) => _Observable<T>(value);

class _Observable<T> extends _Obs<T> {
  _Observable(super.value);
}

_Derived<T> derived<T>(T Function(_Reader reader) compute) =>
    _Derived<T>(compute);

class _Autorun {
  _Autorun(this.fn);

  final void Function(_Reader reader, _DisposableStore store) fn;
  Set<_Node> deps = <_Node>{};
  Map<_Node, int> seen = <_Node, int>{};
  final _DisposableStore store = _DisposableStore();
  bool disposed = false;
}

void _runAutorun(_Autorun autorun) {
  final Set<_Node> deps = <_Node>{};
  final _Reader reader = _Reader(autorun.store);
  final Set<_Node> original = reader.deps;
  autorun.store.clear();
  autorun.fn(_ReaderWithDeps(reader, deps), autorun.store);
  assert(original.isEmpty);
  autorun.deps = deps;
  autorun.seen = <_Node, int>{for (final _Node d in deps) d: d.version};
}

class _ReaderWithDeps implements _Reader {
  _ReaderWithDeps(this._base, this.deps);

  final _Reader _base;
  @override
  final Set<_Node> deps;

  @override
  _DisposableStore get store => _base.store;

  @override
  T read<T>(IObservable<T> observable) {
    deps.add(observable);
    return observable.get();
  }
}

Object? autorun(void Function(_Reader reader, _DisposableStore store) fn) {
  final _Autorun autorun = _Autorun(fn);
  _autoruns.add(autorun);
  _runAutorun(autorun);
  return toDisposable(() => autorun.disposed = true);
}

Object? autorunWithStore(
  void Function(_Reader reader, _DisposableStore store) fn,
) =>
    autorun(fn);

void _flush(Set<_Node> changed) {
  for (int i = 0; i < _autoruns.length; i++) {
    final _Autorun autorun = _autoruns[i];
    if (autorun.disposed) continue;
    bool dirty = false;
    for (final _Node dep in autorun.deps) {
      dep.rawValue;
      if (dep.version > (autorun.seen[dep] ?? 0)) {
        dirty = true;
        break;
      }
    }
    if (dirty) _runAutorun(autorun);
  }
}

void transaction(void Function(_Tx tx) fn) {
  final _Tx tx = _Tx();
  _txStack.add(tx);
  try {
    fn(tx);
  } finally {
    _txStack.removeLast();
  }
  if (_txStack.isEmpty) _flush(tx.changed);
}

void subtransaction(_Tx? tx, void Function(_Tx tx) fn) {
  if (tx != null) {
    fn(tx);
  } else {
    transaction(fn);
  }
}

// ---------------------------------------------------------------------------
// DOM / UI carriers
// ---------------------------------------------------------------------------

class _El {
  _El(this.tag);

  final String tag;
  String className = '';
  final Map<String, Object?> style = <String, Object?>{};
  final Map<String, String> attrs = <String, String>{};
  final List<Object?> children = <Object?>[];
  final Map<String, List<void Function(Object?)>> listeners =
      <String, List<void Function(Object?)>>{};
  int tabIndex = 0;
  int focusCount = 0;
  String innerText = '';
  Object? ariaLevel;
  void Function(String key, Object? value)? styleSink;

  void setStyle(String key, Object? value) {
    style[key] = value;
    styleSink?.call(key, value);
  }

  void setAttribute(String key, Object value) => attrs[key] = value.toString();

  void appendChild(Object? child) => children.add(child);

  void insertAdjacentHTML(String _position, String html) =>
      children.add(<String, Object?>{'html': html});

  Object? addEventListener(String type, void Function(Object?) fn) {
    (listeners[type] ??= <void Function(Object?)>[]).add(fn);
    return toDisposable(() => listeners[type]?.remove(fn));
  }

  void focus() => focusCount++;

  void fire(String type, Object? event) {
    for (final void Function(Object?) fn in listeners[type] ??
        <void Function(Object?)>[]) {
      fn(event);
    }
  }
}

Map<String, Object?> _serializeEl(Object? node) {
  if (node == null) return <String, Object?>{};
  if (node is Map) {
    if (node.containsKey('text') || node.containsKey('html')) {
      return node.cast<String, Object?>();
    }
  }
  if (node is String) return <String, Object?>{'text': node};
  final _El el = node as _El;
  final Map<String, Object?> out = <String, Object?>{'tag': el.tag};
  if (el.className.isNotEmpty) out['className'] = el.className;
  if (el.style.isNotEmpty) out['style'] = _stableMap(el.style);
  if (el.attrs.isNotEmpty) out['attrs'] = _stableMap(el.attrs);
  if (el.tabIndex != 0) out['tabIndex'] = el.tabIndex;
  if (el.focusCount != 0) out['focus'] = el.focusCount;
  if (el.innerText.isNotEmpty) out['innerText'] = el.innerText;
  if (el.ariaLevel != null) out['ariaLevel'] = el.ariaLevel;
  if (el.children.isNotEmpty) {
    out['children'] = el.children.map(_serializeEl).toList();
  }
  return out;
}

Map<String, Object?> _stableMap(Map<Object?, Object?> input) {
  final List<String> keys = input.keys.map((Object? k) => k.toString()).toList()
    ..sort();
  return <String, Object?>{
    for (final String k in keys) k: input[k],
  };
}

void reset(_El node, [List<Object?> children = const <Object?>[]]) {
  node.children
    ..clear()
    ..addAll(children);
}

class _ActionBar {
  _ActionBar(this.container);

  final _El container;
  final List<Map<String, Object?>> actions = <Map<String, Object?>>[];

  void clear() => actions.clear();

  void push(Map<String, Object?> action, Map<String, Object?> opts) {
    actions.add(<String, Object?>{
      'id': action['id'],
      'label': action['label'],
      'cls': action['class'],
      'opts': _stableMap(opts),
      'run': action['run'],
    });
  }
}

class _Scrollable {
  _Scrollable(this.content) {
    domNode.appendChild(content);
  }

  final _El content;
  final _El domNode = _El('div');
  int scans = 0;

  _El getDomNode() => domNode;
  void scanDomNode() => scans++;
}

void _applyStyle(_El el, IObservable<Object?> width, IObservable<Object?> height) {
  el.style['width'] = width.get();
  el.style['height'] = height.get();
}

void _applyFontInfo(_El el, Object? fontInfo) {
  el.style['fontFamily'] = (fontInfo as dynamic).fontFamily;
}

class _KeyEvent {
  _KeyEvent(this.code, this.mods);

  final int code;
  final int mods;
  bool prevented = false;

  bool equals(int value) => value == (mods | code);
  void preventDefault() => prevented = true;
}

Object? addDisposableListener(_El el, String type, void Function(Object?) fn) =>
    el.addEventListener(type, fn);

Object? addStandardDisposableListener(
  _El el,
  String type,
  void Function(Object?) fn,
) =>
    el.addEventListener(type, fn);

// ---------------------------------------------------------------------------
// icons / themables / localize carriers
// ---------------------------------------------------------------------------

class _ThemeIcon {
  _ThemeIcon(this.id) : className = 'codicon-$id';

  final String id;
  final String className;
}

final List<List<Object?>> iconCalls = <List<Object?>>[];
final List<List<Object?>> iconLocalizeCalls = <List<Object?>>[];

_ThemeIcon _registerIcon(String id, _ThemeIcon defaults, String description) {
  iconCalls.add(<Object?>[id, defaults.id, description]);
  return _ThemeIcon(id);
}

String _localize(Object key, String message, [List<Object?> args = const <Object?>[]]) =>
    localize(key, message, args);

String _localizeIcon(Object key, String message) {
  iconLocalizeCalls.add(<Object?>[key, message]);
  return _localize(key, message);
}

final _ThemeIcon accessibleDiffViewerInsertIcon = _registerIcon(
  'diff-review-insert',
  _ThemeIcon((Codicon['add'] as dynamic).id as String),
  _localizeIcon('accessibleDiffViewerInsertIcon',
      "Icon for 'Insert' in accessible diff viewer."),
);

final _ThemeIcon accessibleDiffViewerRemoveIcon = _registerIcon(
  'diff-review-remove',
  _ThemeIcon((Codicon['remove'] as dynamic).id as String),
  _localizeIcon('accessibleDiffViewerRemoveIcon',
      "Icon for 'Remove' in accessible diff viewer."),
);

final _ThemeIcon accessibleDiffViewerCloseIcon = _registerIcon(
  'diff-review-close',
  _ThemeIcon((Codicon['close'] as dynamic).id as String),
  _localizeIcon('accessibleDiffViewerCloseIcon',
      "Icon for 'Close' in accessible diff viewer."),
);

final List<_ThemeIcon> _declaredIcons = <_ThemeIcon>[
  accessibleDiffViewerInsertIcon,
  accessibleDiffViewerRemoveIcon,
  accessibleDiffViewerCloseIcon,
];

// ---------------------------------------------------------------------------
// model / viewer interfaces and view elements
// ---------------------------------------------------------------------------

abstract class IAccessibleDiffViewerModel {
  Object getOriginalModel();
  Object getOriginalOptions();
  void originalReveal(Range range);
  Object getModifiedModel();
  Object getModifiedOptions();
  void modifiedReveal([Range? range]);
  void modifiedSetSelection(Range range);
  void modifiedFocus();
  Position? getModifiedPosition();
}

class LineType {
  static const int Header = 0;
  static const int Unchanged = 1;
  static const int Deleted = 2;
  static const int Added = 3;

  static String name(int type) => <String>['Header', 'Unchanged', 'Deleted', 'Added'][type];
}

class ViewElementGroup {
  ViewElementGroup(this.range, this.lines);

  final LineRangeMapping range;
  final List<ViewElement> lines;
}

typedef ViewElement = Object;

class HeaderViewElement {
  final int type = LineType.Header;
  Object? get originalLineNumber => null;
  Object? get modifiedLineNumber => null;
}

class DeletedLineViewElement {
  DeletedLineViewElement(this.diff, this.originalLineNumber);

  final int type = LineType.Deleted;
  final Object? modifiedLineNumber = null;
  final Object diff;
  final int originalLineNumber;
}

class AddedLineViewElement {
  AddedLineViewElement(this.diff, this.modifiedLineNumber);

  final int type = LineType.Added;
  final Object? originalLineNumber = null;
  final Object diff;
  final int modifiedLineNumber;
}

class UnchangedLineViewElement {
  UnchangedLineViewElement(this.originalLineNumber, this.modifiedLineNumber);

  final int type = LineType.Unchanged;
  final int originalLineNumber;
  final int modifiedLineNumber;
}

const int viewElementGroupLineMargin = 3;

List<ViewElementGroup> computeViewElementGroups(
  List<Object?> diffs,
  int originalLineCount,
  int modifiedLineCount,
) {
  final List<ViewElementGroup> result = <ViewElementGroup>[];

  for (final List<Object?> g in groupAdjacentBy<Object?>(diffs, (a, b) {
    final Object ad = (a as dynamic).modified as Object;
    final Object bd = (b as dynamic).modified as Object;
    return (bd as dynamic).startLineNumber -
            (ad as dynamic).endLineNumberExclusive <
        2 * viewElementGroupLineMargin;
  })) {
    final List<ViewElement> viewElements = <ViewElement>[];
    viewElements.add(HeaderViewElement());

    final Object g0o = (g.first as dynamic).original as Object;
    final Object g0m = (g.first as dynamic).modified as Object;
    final Object gln = (g.last as dynamic).original as Object;
    final Object glm = (g.last as dynamic).modified as Object;
    final LineRange origFullRange = LineRange(
      max1(1, ((g0o as dynamic).startLineNumber as int) - viewElementGroupLineMargin),
      min(
        ((gln as dynamic).endLineNumberExclusive as int) +
            viewElementGroupLineMargin,
        originalLineCount + 1,
      ),
    );
    final LineRange modifiedFullRange = LineRange(
      max1(1, ((g0m as dynamic).startLineNumber as int) - viewElementGroupLineMargin),
      min(
        ((glm as dynamic).endLineNumberExclusive as int) +
            viewElementGroupLineMargin,
        modifiedLineCount + 1,
      ),
    );

    forEachAdjacent<Object?>(g, (Object? a, Object? b) {
      final LineRange origRange = LineRange(
        a != null
            ? (a as dynamic).original.endLineNumberExclusive as int
            : origFullRange.startLineNumber,
        b != null
            ? (b as dynamic).original.startLineNumber as int
            : origFullRange.endLineNumberExclusive,
      );
      final LineRange modifiedRange = LineRange(
        a != null
            ? (a as dynamic).modified.endLineNumberExclusive as int
            : modifiedFullRange.startLineNumber,
        b != null
            ? (b as dynamic).modified.startLineNumber as int
            : modifiedFullRange.endLineNumberExclusive,
      );

      origRange.forEach((int origLineNumber) {
        viewElements.add(UnchangedLineViewElement(
          origLineNumber,
          modifiedRange.startLineNumber + (origLineNumber - origRange.startLineNumber),
        ));
      });

      if (b != null) {
        final LineRange bOrig = (b as dynamic).original as LineRange;
        final LineRange bMod = (b as dynamic).modified as LineRange;
        bOrig.forEach((int origLineNumber) {
          viewElements.add(DeletedLineViewElement(b, origLineNumber));
        });
        bMod.forEach((int modifiedLineNumber) {
          viewElements.add(AddedLineViewElement(b, modifiedLineNumber));
        });
      }
    });

    final LineRange modifiedRange = (g0m as dynamic)
        .join(glm) as LineRange;
    final LineRange originalRange = (g0o as dynamic)
        .join(gln) as LineRange;

    result.add(ViewElementGroup(
      LineRangeMapping(modifiedRange, originalRange),
      viewElements,
    ));
  }
  return result;
}

int max1(int a, int b) => a > b ? a : b;
int min(int a, int b) => a < b ? a : b;

// ---------------------------------------------------------------------------
// ViewModel
// ---------------------------------------------------------------------------

typedef SetVisibleFn = void Function(bool visible, _Tx? tx);

class ViewModel extends Disposable {
  ViewModel(
    this._diffs,
    this._models,
    this._setVisible,
    this.canClose, [
    Object? accessibilitySignalService,
  ]) : _accessibilitySignalService = accessibilitySignalService {
    _register(autorun((reader, store) {
      final List<Object?>? diffs = _diffs.read(reader);
      if (diffs == null) {
        _groups.set(<ViewElementGroup>[], null);
        return;
      }
      final List<ViewElementGroup> groups = computeViewElementGroups(
        diffs,
        (_models.getOriginalModel() as dynamic).getLineCount() as int,
        (_models.getModifiedModel() as dynamic).getLineCount() as int,
      );
      transaction((tx) {
        final Position? p = _models.getModifiedPosition();
        if (p != null) {
          final int nextGroup = groups.indexWhere(
            (ViewElementGroup g) =>
                p.lineNumber < g.range.modified.endLineNumberExclusive,
          );
          if (nextGroup != -1) {
            _currentGroupIdx.set(nextGroup, tx);
          }
        }
        _groups.set(groups, tx);
      });
    }));

    _register(autorun((reader, store) {
      final ViewElement? currentViewItem = currentElement.read(reader);
      if (currentViewItem is DeletedLineViewElement) {
        _playSignal('diffLineDeleted');
      } else if (currentViewItem is AddedLineViewElement) {
        _playSignal('diffLineInserted');
      }
    }));

    _register(autorun((reader, store) {
      final ViewElement? currentViewItem = currentElement.read(reader);
      if (currentViewItem != null && currentViewItem is! HeaderViewElement) {
        int lineNumber;
        if (currentViewItem is UnchangedLineViewElement) {
          lineNumber = currentViewItem.modifiedLineNumber;
        } else if (currentViewItem is AddedLineViewElement) {
          lineNumber = currentViewItem.modifiedLineNumber;
        } else {
          lineNumber =
              ((currentViewItem as DeletedLineViewElement).diff as dynamic)
                  .modified.startLineNumber as int;
        }
        _models.modifiedSetSelection(
          Range.fromPositions(Position(lineNumber, 1)),
        );
      }
    }));
  }

  final IObservable<List<Object?>?> _diffs;
  final IAccessibleDiffViewerModel _models;
  final SetVisibleFn _setVisible;
  final IObservable<bool> canClose;
  final Object? _accessibilitySignalService;

  final _Obs<List<ViewElementGroup>> _groups =
      observableValue<List<ViewElementGroup>>(<ViewElementGroup>[]);
  final _Obs<int> _currentGroupIdx = observableValue<int>(0);
  final _Obs<int> _currentElementIdx = observableValue<int>(0);

  IObservable<List<ViewElementGroup>> get groups => _groups;
  late final IObservable<ViewElementGroup?> currentGroup =
      _currentGroupIdx.map<ViewElementGroup?>((int idx, _Reader r) {
    final List<ViewElementGroup> groups = _groups.read(r);
    if (idx < 0 || idx >= groups.length) return null;
    return groups[idx];
  });
  IObservable<int> get currentGroupIndex => _currentGroupIdx;
  late final IObservable<ViewElement?> currentElement =
      _currentElementIdx.map<ViewElement?>((int idx, _Reader r) {
    final ViewElementGroup? group = currentGroup.read(r);
    if (group == null || idx < 0 || idx >= group.lines.length) return null;
    return group.lines[idx];
  });

  void _playSignal(String name) {
    (_accessibilitySignalService as dynamic)?.playSignal(
      _SignalByName(name),
      <String, Object?>{'source': 'accessibleDiffViewer.currentElementChanged'},
    );
  }

  void _goToGroupDelta(int delta, [_Tx? tx]) {
    final List<ViewElementGroup> groups = this.groups.get();
    if (groups.length <= 1) return;
    subtransaction(tx, (_Tx tx) {
      _currentGroupIdx.set(
        OffsetRange.ofLength(groups.length)
            .clipCyclic(_currentGroupIdx.get() + delta),
        tx,
      );
      _currentElementIdx.set(0, tx);
    });
  }

  void nextGroup([_Tx? tx]) => _goToGroupDelta(1, tx);
  void previousGroup([_Tx? tx]) => _goToGroupDelta(-1, tx);

  void _goToLineDelta(int delta) {
    final ViewElementGroup? group = currentGroup.get();
    if (group == null || group.lines.length <= 1) return;
    transaction((_Tx tx) {
      _currentElementIdx.set(
        OffsetRange.ofLength(group.lines.length)
            .clip(_currentElementIdx.get() + delta),
        tx,
      );
    });
  }

  void Function()? onGoToNextLineForReplay;
  void Function()? onGoToPreviousLineForReplay;
  void Function()? onCloseForReplay;
  void Function()? onRevealForReplay;
  void Function(ViewElement)? onGoToLineForReplay;

  void goToNextLine() {
    onGoToNextLineForReplay?.call();
    _goToLineDelta(1);
  }

  void goToPreviousLine() {
    onGoToPreviousLineForReplay?.call();
    _goToLineDelta(-1);
  }

  void goToLine(ViewElement line) {
    onGoToLineForReplay?.call(line);
    final ViewElementGroup? group = currentGroup.get();
    if (group == null) return;
    final int idx = group.lines.indexOf(line);
    if (idx == -1) return;
    transaction((_Tx tx) => _currentElementIdx.set(idx, tx));
  }

  void revealCurrentElementInEditor() {
    onRevealForReplay?.call();
    if (!canClose.get()) return;
    _setVisible(false, null);
    final ViewElement? curElem = currentElement.get();
    if (curElem == null) return;
    if (curElem is DeletedLineViewElement) {
      _models.originalReveal(
        Range.fromPositions(
            Position(curElem.originalLineNumber, 1)),
      );
    } else {
      final int? modifiedLineNumber = switch (curElem) {
        UnchangedLineViewElement() => curElem.modifiedLineNumber,
        AddedLineViewElement() => curElem.modifiedLineNumber,
        _ => null,
      };
      _models.modifiedReveal(modifiedLineNumber == null
          ? null
          : Range.fromPositions(Position(modifiedLineNumber, 1)));
    }
  }

  void close() {
    onCloseForReplay?.call();
    if (!canClose.get()) return;
    _setVisible(false, null);
    _models.modifiedFocus();
  }

  void setCurrentElementIndexForReplay(int index) =>
      _currentElementIdx.set(index, null);
}

class _SignalByName {
  const _SignalByName(this.name);
  final String name;
}

// ---------------------------------------------------------------------------
// AccessibleDiffViewer
// ---------------------------------------------------------------------------

abstract class IInstantiationServiceForReplay {
  Object createInstance(Object ctor, List<Object?> args);
}

class AccessibleDiffViewer extends Disposable {
  AccessibleDiffViewer(
    this._parentNode,
    this._visible,
    this._setVisible,
    this._canClose,
    this._width,
    this._height,
    this._diffs,
    this._models,
    this._instantiationService,
  ) : super();

  final _El _parentNode;
  final IObservable<bool> _visible;
  final SetVisibleFn _setVisible;
  final IObservable<bool> _canClose;
  final IObservable<Object?> _width;
  final IObservable<Object?> _height;
  final IObservable<List<Object?>?> _diffs;
  final IAccessibleDiffViewerModel _models;
  final IInstantiationServiceForReplay _instantiationService;

  late final IObservable<Map<String, Object?>?> _state =
      derived<Map<String, Object?>?>((reader) {
    final bool visible = _visible.read(reader);
    _parentNode.setStyle('visibility', visible ? 'visible' : 'hidden');
    if (!visible) return null;
    final Object model = reader.store.add(_instantiationService.createInstance(
      'ViewModel',
      <Object?>[_diffs, _models, _setVisible, _canClose],
    ))!;
    final Object view = reader.store.add(_instantiationService.createInstance(
      'View',
      <Object?>[_parentNode, model, _width, _height, _models],
    ))!;
    return <String, Object?>{'model': model, 'view': view};
  })..recomputeInitiallyAndOnChange(_store);

  Map<String, Object?>? get stateForReplay => _state.get();

  void next() {
    transaction((_Tx tx) {
      final bool isVisible = _visible.get();
      _setVisible(true, tx);
      if (isVisible) {
        (_state.get()!['model'] as dynamic).nextGroup(tx);
      }
    });
  }

  void prev() {
    transaction((_Tx tx) {
      _setVisible(true, tx);
      (_state.get()!['model'] as dynamic).previousGroup(tx);
    });
  }

  void close() {
    transaction((_Tx tx) => _setVisible(false, tx));
  }
}

// ---------------------------------------------------------------------------
// View
// ---------------------------------------------------------------------------

class View extends Disposable {
  View(
    this._element,
    this._model,
    this._width,
    this._height,
    this._models, [
    Object? languageService,
  ]) {
    domNode = _element;
    domNode.className = 'monaco-component diff-review monaco-editor-background';

    final _El actionBarContainer = _El('div')
      ..className = 'diff-review-actions';
    _actionBar = _register(_ActionBar(actionBarContainer)) as _ActionBar;
    _register(autorun((reader, store) {
      _actionBar.clear();
      if (_model.canClose.read(reader)) {
        _actionBar.push(<String, Object?>{
          'id': 'diffreview.close',
          'label': _localize('label.close', 'Close'),
          'class': 'close-diff-review ${_asClassName(accessibleDiffViewerCloseIcon)}',
          'enabled': true,
          'run': () => _model.close(),
        }, <String, Object?>{'label': false, 'icon': true});
      }
    }));

    _content = _El('div')
      ..className = 'diff-review-content'
      ..setAttribute('role', 'code');
    _scrollbar = _register(_Scrollable(_content)) as _Scrollable;
    reset(domNode, <Object?>[_scrollbar.getDomNode(), actionBarContainer]);

    _register(autorun((reader, store) {
      _height.read(reader);
      _width.read(reader);
      _scrollbar.scanDomNode();
    }));

    _register(toDisposable(() => reset(domNode)));

    _applyStyle(domNode, _width, _height);
    _applyStyle(_content, _width, _height);

    _register(autorunWithStore((reader, store) {
      _model.currentGroup.read(reader);
      _render(store);
    }));

    _register(addStandardDisposableListener(
      domNode,
      'keydown',
      (Object? event) {
        final _KeyEvent e = event as _KeyEvent;
        final int down = KeyCode.DownArrow;
        final int up = KeyCode.UpArrow;
        final int escape = KeyCode.Escape;
        if (e.equals(down) ||
            e.equals(KeyMod.CtrlCmd | down) ||
            e.equals(KeyMod.Alt | down)) {
          e.preventDefault();
          _model.goToNextLine();
        }
        if (e.equals(up) ||
            e.equals(KeyMod.CtrlCmd | up) ||
            e.equals(KeyMod.Alt | up)) {
          e.preventDefault();
          _model.goToPreviousLine();
        }
        if (e.equals(escape) ||
            e.equals(KeyMod.CtrlCmd | escape) ||
            e.equals(KeyMod.Alt | escape) ||
            e.equals(KeyMod.Shift | escape)) {
          e.preventDefault();
          _model.close();
        }
        if (e.equals(KeyCode.Space) || e.equals(KeyCode.Enter)) {
          e.preventDefault();
          _model.revealCurrentElementInEditor();
        }
      },
    ) as Object);
  }

  final _El _element;
  final ViewModel _model;
  final IObservable<Object?> _width;
  final IObservable<Object?> _height;
  final IAccessibleDiffViewerModel _models;

  late final _El domNode;
  late final _El _content;
  late final _Scrollable _scrollbar;
  late final _ActionBar _actionBar;

  void _render(_DisposableStore store) {
    final Object originalOptions = _models.getOriginalOptions();
    final Object modifiedOptions = _models.getModifiedOptions();

    final _El container = _El('div')
      ..className = 'diff-review-table'
      ..setAttribute('role', 'list')
      ..setAttribute(
          'aria-label',
          _localize(
            'ariaLabel',
            'Accessible Diff Viewer. Use arrow up and down to navigate.',
          ));
    _applyFontInfo(container, (modifiedOptions as dynamic).get(EditorOption.fontInfo));
    reset(_content, <Object?>[container]);

    final Object originalModel = _models.getOriginalModel();
    final Object modifiedModel = _models.getModifiedModel();

    final Object originalModelOpts = (originalModel as dynamic).getOptions();
    final Object modifiedModelOpts = (modifiedModel as dynamic).getOptions();

    final int lineHeight =
        (modifiedOptions as dynamic).get(EditorOption.lineHeight) as int;
    final ViewElementGroup? group = _model.currentGroup.get();
    for (final ViewElement viewItem in group?.lines ?? <ViewElement>[]) {
      late final _El row;
      if (viewItem is HeaderViewElement) {
        final _El header = _El('div')
          ..className = 'diff-review-row'
          ..setAttribute('role', 'listitem');
        final LineRangeMapping r = group!.range;
        final int diffIndex = _model.currentGroupIndex.get();
        final int diffsLength = _model.groups.get().length;
        String getAriaLines(int lines) => lines == 0
            ? _localize('no_lines_changed', 'no lines changed')
            : lines == 1
                ? _localize('one_line_changed', '1 line changed')
                : _localize('more_lines_changed', '{0} lines changed', <Object?>[lines]);
        final String originalChangedLinesCntAria =
            getAriaLines(r.original.length);
        final String modifiedChangedLinesCntAria =
            getAriaLines(r.modified.length);
        header.setAttribute(
          'aria-label',
          _localize(
            <String, Object?>{
              'key': 'header',
              'comment': <Object?>[
                'This is the ARIA label for a git diff header.',
                'A git diff header looks like this: @@ -154,12 +159,39 @@.',
                'That encodes that at original line 154 (which is now line 159), 12 lines were removed/changed with 39 lines.',
                'Variables 0 and 1 refer to the diff index out of total number of diffs.',
                'Variables 2 and 4 will be numbers (a line number).',
                'Variables 3 and 5 will be "no lines changed", "1 line changed" or "X lines changed", localized separately.'
              ],
            },
            'Difference {0} of {1}: original line {2}, {3}, modified line {4}, {5}',
            <Object?>[
              diffIndex + 1,
              diffsLength,
              r.original.startLineNumber,
              originalChangedLinesCntAria,
              r.modified.startLineNumber,
              modifiedChangedLinesCntAria,
            ],
          ),
        );
        final _El cell = _El('div')
          ..className = 'diff-review-cell diff-review-summary';
        cell.appendChild(
          '${diffIndex + 1}/$diffsLength: @@ -${r.original.startLineNumber},${r.original.length} '
          '+${r.modified.startLineNumber},${r.modified.length} @@',
        );
        header.appendChild(cell);
        row = header;
      } else {
        row = _createRow(
          viewItem,
          lineHeight,
          (_width.get() as num).toInt(),
          originalOptions,
          originalModel,
          originalModelOpts,
          modifiedOptions,
          modifiedModel,
          modifiedModelOpts,
        );
      }
      container.appendChild(row);

      final IObservable<bool> isSelectedObs =
          derived<bool>((reader) => identical(_model.currentElement.read(reader), viewItem));
      store.add(autorun((reader, innerStore) {
        final bool isSelected = isSelectedObs.read(reader);
        row.tabIndex = isSelected ? 0 : -1;
        if (isSelected) row.focus();
      }));
      store.add(addDisposableListener(row, 'focus', (Object? _) {
        _model.goToLine(viewItem);
      }) as Object);
    }
    _scrollbar.scanDomNode();
  }

  _El _createRow(
    ViewElement item,
    int lineHeight,
    int width,
    Object originalOptions,
    Object originalModel,
    Object originalModelOpts,
    Object modifiedOptions,
    Object modifiedModel,
    Object modifiedModelOpts,
  ) {
    final Object originalLayoutInfo =
        (originalOptions as dynamic).get(EditorOption.layoutInfo);
    final int originalLineNumbersWidth =
        ((originalLayoutInfo as dynamic).glyphMarginWidth as int) +
            ((originalLayoutInfo as dynamic).lineNumbersWidth as int);
    final Object modifiedLayoutInfo =
        (modifiedOptions as dynamic).get(EditorOption.layoutInfo);
    final int modifiedLineNumbersWidth =
        10 +
            ((modifiedLayoutInfo as dynamic).glyphMarginWidth as int) +
            ((modifiedLayoutInfo as dynamic).lineNumbersWidth as int);

    String rowClassName = 'diff-review-row';
    String lineNumbersExtraClassName = '';
    const String spacerClassName = 'diff-review-spacer';
    _ThemeIcon? spacerIcon;
    if (item is AddedLineViewElement) {
      rowClassName = 'diff-review-row line-insert';
      lineNumbersExtraClassName = ' char-insert';
      spacerIcon = accessibleDiffViewerInsertIcon;
    } else if (item is DeletedLineViewElement) {
      rowClassName = 'diff-review-row line-delete';
      lineNumbersExtraClassName = ' char-delete';
      spacerIcon = accessibleDiffViewerRemoveIcon;
    }

    final _El row = _El('div')
      ..style['minWidth'] = '${width}px'
      ..className = rowClassName
      ..setAttribute('role', 'listitem');
    row.ariaLevel = '';

    final _El cell = _El('div')
      ..className = 'diff-review-cell'
      ..style['height'] = '${lineHeight}px';
    row.appendChild(cell);

    final _El originalLineNumber = _El('span')
      ..style['width'] = '${originalLineNumbersWidth}px'
      ..style['minWidth'] = '${originalLineNumbersWidth}px'
      ..className = 'diff-review-line-number$lineNumbersExtraClassName';
    final int? originalNumber = switch (item) {
      DeletedLineViewElement() => item.originalLineNumber,
      UnchangedLineViewElement() => item.originalLineNumber,
      _ => null,
    };
    if (originalNumber != null) {
      originalLineNumber.appendChild(originalNumber.toString());
    } else {
      originalLineNumber.innerText = '\u00a0';
    }
    cell.appendChild(originalLineNumber);

    final _El modifiedLineNumber = _El('span')
      ..style['width'] = '${modifiedLineNumbersWidth}px'
      ..style['minWidth'] = '${modifiedLineNumbersWidth}px'
      ..style['paddingRight'] = '10px'
      ..className = 'diff-review-line-number$lineNumbersExtraClassName';
    final int? modifiedNumber = switch (item) {
      AddedLineViewElement() => item.modifiedLineNumber,
      UnchangedLineViewElement() => item.modifiedLineNumber,
      _ => null,
    };
    if (modifiedNumber != null) {
      modifiedLineNumber.appendChild(modifiedNumber.toString());
    } else {
      modifiedLineNumber.innerText = '\u00a0';
    }
    cell.appendChild(modifiedLineNumber);

    final _El spacer = _El('span')
      ..className = spacerClassName;
    if (spacerIcon != null) {
      final _El spacerCodicon = _El('span')
        ..className = _asClassName(spacerIcon)
        ..innerText = '\u00a0\u00a0';
      spacer.appendChild(spacerCodicon);
    } else {
      spacer.innerText = '\u00a0\u00a0';
    }
    cell.appendChild(spacer);

    late final String lineContent;
    if (modifiedNumber != null) {
      cell.insertAdjacentHTML(
          'beforeend',
          _getLineHtml(
            modifiedModel,
            modifiedOptions,
            (modifiedModelOpts as dynamic).tabSize as int,
            modifiedNumber,
          ));
      lineContent = (modifiedModel as dynamic).getLineContent(modifiedNumber) as String;
    } else {
      cell.insertAdjacentHTML(
          'beforeend',
          _getLineHtml(
            originalModel,
            originalOptions,
            (originalModelOpts as dynamic).tabSize as int,
            originalNumber!,
          ));
      lineContent = (originalModel as dynamic).getLineContent(originalNumber) as String;
    }
    final String effectiveLineContent =
        lineContent.isEmpty ? _localize('blankLine', 'blank') : lineContent;

    String ariaLabel = '';
    if (item is UnchangedLineViewElement) {
      if (item.originalLineNumber == item.modifiedLineNumber) {
        ariaLabel = _localize(
          <String, Object?>{
            'key': 'unchangedLine',
            'comment': <Object?>[
              'The placeholders are contents of the line and should not be translated.'
            ],
          },
          '{0} unchanged line {1}',
          <Object?>[effectiveLineContent, item.originalLineNumber],
        );
      } else {
        ariaLabel = _localize(
          'equalLine',
          '{0} original line {1} modified line {2}',
          <Object?>[
            effectiveLineContent,
            item.originalLineNumber,
            item.modifiedLineNumber
          ],
        );
      }
    } else if (item is AddedLineViewElement) {
      ariaLabel = _localize(
        'insertLine',
        '+ {0} modified line {1}',
        <Object?>[effectiveLineContent, item.modifiedLineNumber],
      );
    } else if (item is DeletedLineViewElement) {
      ariaLabel = _localize(
        'deleteLine',
        '- {0} original line {1}',
        <Object?>[effectiveLineContent, item.originalLineNumber],
      );
    }
    row.setAttribute('aria-label', ariaLabel);
    return row;
  }

  String _getLineHtml(
    Object model,
    Object options,
    int tabSize,
    int lineNumber,
  ) {
    final String lineContent =
        (model as dynamic).getLineContent(lineNumber) as String;
    final Object fontInfo = (options as dynamic).get(EditorOption.fontInfo);
    final Object scrollbar = (options as dynamic).get(EditorOption.scrollbar);
    final int verticalScrollbarSize =
        (scrollbar as dynamic).verticalScrollbarSize as int;
    final bool isMonospace = (fontInfo as dynamic).isMonospace as bool;
    final bool disableMonospaceOptimizations =
        (options as dynamic).get(EditorOption.disableMonospaceOptimizations) as bool;
    final Object? ligatures = (options as dynamic).get(EditorOption.fontLigatures);
    return _renderViewLine(<Object?>[
      isMonospace && !disableMonospaceOptimizations,
      (fontInfo as dynamic).canUseHalfwidthRightwardsArrow,
      lineContent,
      false,
      _isBasicASCII(lineContent),
      false,
      0,
      lineContent,
      <Object?>[],
      tabSize,
      0,
      (fontInfo as dynamic).spaceWidth,
      (fontInfo as dynamic).middotWidth,
      (fontInfo as dynamic).wsmiddotWidth,
      (options as dynamic).get(EditorOption.stopRenderingLineAfter),
      (options as dynamic).get(EditorOption.renderWhitespace),
      (options as dynamic).get(EditorOption.renderControlCharacters),
      ligatures != EditorFontLigatures.OFF,
      null,
      null,
      verticalScrollbarSize,
    ]);
  }
}

String _asClassName(_ThemeIcon icon) => icon.className;

bool _isBasicASCII(String content) =>
    content.codeUnits.every((int unit) => unit < 128);

String _renderViewLine(List<Object?> input) =>
    '<span>${input[2] as String}</span>';

// ---------------------------------------------------------------------------
// AccessibleDiffViewerModelFromEditors
// ---------------------------------------------------------------------------

class AccessibleDiffViewerModelFromEditors implements IAccessibleDiffViewerModel {
  AccessibleDiffViewerModelFromEditors(this.editors);

  final Object editors;

  Object get _original => (editors as dynamic).original as Object;
  Object get _modified => (editors as dynamic).modified as Object;

  @override
  Object getOriginalModel() => (_original as dynamic).getModel() as Object;

  @override
  Object getOriginalOptions() => (_original as dynamic).getOptions() as Object;

  @override
  void originalReveal(Range range) {
    (_original as dynamic).revealRange(range);
    (_original as dynamic).setSelection(range);
    (_original as dynamic).focus();
  }

  @override
  Object getModifiedModel() => (_modified as dynamic).getModel() as Object;

  @override
  Object getModifiedOptions() => (_modified as dynamic).getOptions() as Object;

  @override
  void modifiedReveal([Range? range]) {
    if (range != null) {
      (_modified as dynamic).revealRange(range);
      (_modified as dynamic).setSelection(range);
    }
    (_modified as dynamic).focus();
  }

  @override
  void modifiedSetSelection(Range range) =>
      (_modified as dynamic).setSelection(range);

  @override
  void modifiedFocus() => (_modified as dynamic).focus();

  @override
  Position? getModifiedPosition() =>
      (_modified as dynamic).getPosition() as Position?;
}

// ---------------------------------------------------------------------------
// replay driver
// ---------------------------------------------------------------------------

final Map<String, List<Object?>> _keyNames = <String, List<Object?>>{
  'down': <Object?>[18, 0],
  'ctrlDown': <Object?>[18, 2048],
  'altDown': <Object?>[18, 512],
  'up': <Object?>[16, 0],
  'ctrlUp': <Object?>[16, 2048],
  'altUp': <Object?>[16, 512],
  'escape': <Object?>[9, 0],
  'ctrlEscape': <Object?>[9, 2048],
  'altEscape': <Object?>[9, 512],
  'shiftEscape': <Object?>[9, 1024],
  'space': <Object?>[10, 0],
  'enter': <Object?>[3, 0],
  'other': <Object?>[20, 0],
};

class _TraceState {
  final List<Object?> signalCalls = <Object?>[];
  final List<Object?> selectCalls = <Object?>[];
  final List<Object?> setVisibleCalls = <Object?>[];
  final List<Object?> revealCalls = <Object?>[];
  final List<Object?> focusCalls = <Object?>[];
  final List<Object?> keyCalls = <Object?>[];
  final List<Object?> styleWrites = <Object?>[];
}

class _StubResolvedOptions {
  const _StubResolvedOptions();
  int get tabSize => 4;
}

class _StubTextModel {
  _StubTextModel(this.config, this.side);

  final Map<String, dynamic> config;
  final String side;

  int getLineCount() => config['${side}LineCount'] as int? ?? 30;

  String getLineContent(int lineNumber) =>
      (config['${side}Content'] as Map?)?[lineNumber] as String? ?? 'line-$lineNumber';

  _StubResolvedOptions getOptions() => const _StubResolvedOptions();

  bool mightContainNonBasicASCII() => false;
  bool mightContainRTL() => false;
}

class _StubFontInfo {
  const _StubFontInfo();
  String get fontFamily => 'monospace';
  bool get isMonospace => true;
  bool get canUseHalfwidthRightwardsArrow => false;
  int get spaceWidth => 8;
  int get middotWidth => 4;
  int get wsmiddotWidth => 5;
}

class _StubLayoutInfo {
  const _StubLayoutInfo();
  int get glyphMarginWidth => 20;
  int get lineNumbersWidth => 40;
}

class _StubScrollbar {
  const _StubScrollbar();
  int get verticalScrollbarSize => 10;
}

class _StubEditorOptions {
  Object? get(int id) {
    switch (id) {
      case 59:
        return const _StubFontInfo();
      case 75:
        return 19;
      case 169:
        return const _StubLayoutInfo();
      case 119:
        return const _StubScrollbar();
      case 136:
        return 1000;
      case 115:
        return 'none';
      case 110:
        return false;
      case 60:
        return EditorFontLigatures.OFF;
      case 40:
        return false;
      default:
        return null;
    }
  }
}

class _StubModels implements IAccessibleDiffViewerModel {
  _StubModels(this.state, this.config)
      : _originalModel = _StubTextModel(config, 'original'),
        _modifiedModel = _StubTextModel(config, 'modified');

  final _TraceState state;
  final Map<String, dynamic> config;
  final _StubTextModel _originalModel;
  final _StubTextModel _modifiedModel;
  final _StubEditorOptions _options = _StubEditorOptions();

  @override
  Object getOriginalModel() => _originalModel;

  @override
  Object getOriginalOptions() => _options;

  @override
  void originalReveal(Range range) =>
      state.revealCalls.add(<Object?>['original', range.startLineNumber]);

  @override
  Object getModifiedModel() => _modifiedModel;

  @override
  Object getModifiedOptions() => _options;

  @override
  void modifiedReveal([Range? range]) => state.revealCalls
      .add(<Object?>['modified', range?.startLineNumber]);

  @override
  void modifiedSetSelection(Range range) =>
      state.selectCalls.add(range.startLineNumber);

  @override
  void modifiedFocus() => state.focusCalls.add('modified');

  @override
  Position? getModifiedPosition() {
    final Object? p = config['modifiedPosition'];
    if (p == null) return null;
    final List<Object?> list = p as List<Object?>;
    return Position(list[0] as int, list[1] as int);
  }
}

class _StubSignalService {
  _StubSignalService(this.state);
  final _TraceState state;

  void playSignal(Object signal, [Map<String, Object?>? opts]) {
    state.signalCalls
        .add(<Object?>[(signal as dynamic).name, _stableMap(opts ?? <String, Object?>{})]);
  }
}

List<Object?> _makeDiffs(Map<String, dynamic> config) =>
    (config['diffs'] as List<Object?>? ?? <Object?>[]).map((Object? t) {
      final List<Object?> tuple = t as List<Object?>;
      return LineRangeMapping(
        LineRange(tuple[0] as int, tuple[1] as int),
        LineRange(tuple[2] as int, tuple[3] as int),
      );
    }).toList();

Map<String, Object?> _snapshotViewModel(ViewModel vm) {
  final List<ViewElementGroup> groups = vm.groups.get();
  return <String, Object?>{
    'groups': groups.map((ViewElementGroup g) {
      return <String, Object?>{
        'range': <String, Object?>{
          'o': <Object?>[
            g.range.original.startLineNumber,
            g.range.original.endLineNumberExclusive
          ],
          'm': <Object?>[
            g.range.modified.startLineNumber,
            g.range.modified.endLineNumberExclusive
          ],
        },
        'lines': g.lines.map((ViewElement l) {
          final Map<String, Object?> e = <String, Object?>{
            'type': LineType.name((l as dynamic).type as int),
          };
          final Object? o = (l as dynamic).originalLineNumber;
          final Object? m = (l as dynamic).modifiedLineNumber;
          if (o != null) e['o'] = o;
          if (m != null) e['m'] = m;
          return e;
        }).toList(),
      };
    }).toList(),
    'currentGroupIndex': vm.currentGroupIndex.get(),
    'currentElement': _snapshotElement(vm.currentElement.get()),
  };
}

Map<String, Object?>? _snapshotElement(ViewElement? element) {
  if (element == null) return null;
  return <String, Object?>{
    'type': LineType.name((element as dynamic).type as int),
    'o': (element as dynamic).originalLineNumber,
    'm': (element as dynamic).modifiedLineNumber,
  };
}

List<Object?> _take(List<Object?> list) {
  final List<Object?> copy = List<Object?>.from(list);
  list.clear();
  return copy;
}

Map<String, Object?> replayScenario(String category, Map<String, dynamic> config) {
  _resetReactivity();
  switch (category) {
    case 'icons':
      if (_declaredIcons.isEmpty) throw StateError('icons not initialized');
      return <String, Object?>{
        'exports': <Object?>['AccessibleDiffViewer', 'AccessibleDiffViewerModelFromEditors'],
        'icons': iconCalls.map((List<Object?> c) => c.toList()).toList(),
        'iconsLocalize': iconLocalizeCalls.map((List<Object?> c) => c.toList()).toList(),
      };
    case 'viewModel':
      return _replayViewModel(config);
    case 'viewer':
      return _replayViewer(config);
    case 'view':
      return _replayView(config);
    case 'fromEditors':
      return _replayFromEditors();
    default:
      throw StateError('unknown category $category');
  }
}

Map<String, Object?> _replayViewModel(Map<String, dynamic> config) {
  final _TraceState state = _TraceState();
  final _Obs<List<Object?>?> diffsObs =
      observableValue<List<Object?>?>(_makeDiffs(config));
  final SetVisibleFn setVisible = (bool v, _Tx? tx) =>
      state.setVisibleCalls.add(<Object?>[v, tx != null]);
  final _Obs<bool> canClose = observableValue<bool>(config['canClose'] as bool);
  final _StubModels models = _StubModels(state, config);
  final ViewModel vm = ViewModel(
    diffsObs,
    models,
    setVisible,
    canClose,
    _StubSignalService(state),
  );
  final int initialIndex = config['initialElementIndex'] as int? ?? 0;
  if (initialIndex != 0) vm.setCurrentElementIndexForReplay(initialIndex);

  final List<Object?> trace = <Object?>[];
  trace.add(<Object?>[
    'init',
    <Object?>['signal', ..._take(state.signalCalls)],
    <Object?>['select', ..._take(state.selectCalls)],
    <Object?>['snapshot', _snapshotViewModel(vm)],
  ]);
  final List<Object?> ops = (config['ops'] as List<Object?>?) ?? <Object?>[];
  for (final Object? op in ops) {
    switch (op as String) {
      case 'nextGroup':
        vm.nextGroup();
      case 'previousGroup':
        vm.previousGroup();
      case 'nextLine':
        vm.goToNextLine();
      case 'previousLine':
        vm.goToPreviousLine();
      case 'goToLine':
        final ViewElement? cur = vm.currentElement.get();
        if (cur != null) vm.goToLine(cur);
      case 'goToHeader':
        final ViewElementGroup? group = vm.currentGroup.get();
        if (group != null) vm.goToLine(group.lines.first);
      case 'reveal':
        vm.revealCurrentElementInEditor();
      case 'close':
        vm.close();
    }
    trace.add(<Object?>[
      op,
      <Object?>['signal', ..._take(state.signalCalls)],
      <Object?>['select', ..._take(state.selectCalls)],
      <Object?>['setVisible', ..._take(state.setVisibleCalls)],
      <Object?>['reveal', ..._take(state.revealCalls)],
      <Object?>['focus', ..._take(state.focusCalls)],
    ]);
  }
  return <String, Object?>{'trace': trace, 'snapshot': _snapshotViewModel(vm)};
}

class _StubViewProxy {
  final String name = 'View';
}

class _StubModelProxy {
  _StubModelProxy(this.state);
  final _TraceState state;

  void nextGroup(Object? tx) =>
      state.keyCalls.add(<Object?>['model.nextGroup', tx != null]);

  void previousGroup(Object? tx) =>
      state.keyCalls.add(<Object?>['model.previousGroup', tx != null]);
}

class _StubInstantiationService implements IInstantiationServiceForReplay {
  _StubInstantiationService(this.state);

  final _TraceState state;
  final List<Object?> instances = <Object?>[];

  @override
  Object createInstance(Object ctor, List<Object?> args) {
    instances.add(<Object?>[ctor.toString(), args.length]);
    if (ctor.toString() == 'ViewModel') return _StubModelProxy(state);
    return _StubViewProxy();
  }
}

Map<String, Object?> _replayViewer(Map<String, dynamic> config) {
  final _TraceState state = _TraceState();
  final _El parent = _El('div')
    ..styleSink = (String key, Object? value) => state.styleWrites.add(value);
  final _Obs<bool> visible = observableValue<bool>(config['visible'] as bool);
  final SetVisibleFn setVisible = (bool v, _Tx? tx) {
    state.setVisibleCalls.add(<Object?>[v, tx != null]);
    visible.set(v, tx);
  };
  final _Obs<bool> canClose = observableValue<bool>(config['canClose'] as bool);
  final _Obs<Object?> width = observableValue<Object?>(800);
  final _Obs<Object?> height = observableValue<Object?>(600);
  final _Obs<List<Object?>?> diffs =
      observableValue<List<Object?>?>(<Object?>[]);
  final _StubModels models = _StubModels(state, config);
  final _StubInstantiationService inst = _StubInstantiationService(state);

  final AccessibleDiffViewer viewer = AccessibleDiffViewer(
    parent,
    visible,
    setVisible,
    canClose,
    width,
    height,
    diffs,
    models,
    inst,
  );
  viewer.stateForReplay;

  final List<Object?> trace = <Object?>[];
  trace.add(<Object?>[
    'ctor',
    List<Object?>.from(state.styleWrites),
    inst.instances.map((Object? i) {
      final List<Object?> entry = i as List<Object?>;
      return <Object?>[entry[0], entry[1]];
    }).toList(),
    _take(state.setVisibleCalls),
  ]);
  for (final Object? op in (config['ops'] as List<Object?>?) ?? <Object?>[]) {
    switch (op as String) {
      case 'next':
        viewer.next();
      case 'prev':
        viewer.prev();
      case 'close':
        viewer.close();
    }
    trace.add(<Object?>[
      op,
      _take(state.styleWrites),
      _take(state.setVisibleCalls),
      _take(state.keyCalls),
    ]);
  }
  return <String, Object?>{'trace': trace};
}

Map<String, Object?> _replayView(Map<String, dynamic> config) {
  final _TraceState state = _TraceState();
  final _Obs<List<Object?>?> diffsObs =
      observableValue<List<Object?>?>(_makeDiffs(config));
  final _Obs<bool> canClose = observableValue<bool>(config['canClose'] as bool);
  final _Obs<int> width = observableValue<int>(800);
  final _Obs<int> height = observableValue<int>(600);
  final _StubModels models = _StubModels(state, config);
  final ViewModel vm = ViewModel(
    diffsObs,
    models,
    (bool v, _Tx? tx) {},
    canClose,
    _StubSignalService(state),
  );
  void recordCall(String name) => state.keyCalls.add(<Object?>[name]);
  vm.onGoToNextLineForReplay = () => recordCall('goToNextLine');
  vm.onGoToPreviousLineForReplay = () => recordCall('goToPreviousLine');
  vm.onCloseForReplay = () => recordCall('close');
  vm.onRevealForReplay = () => recordCall('revealCurrentElementInEditor');
  vm.onGoToLineForReplay = (ViewElement line) =>
      state.keyCalls.add(<Object?>[
        'goToLine',
        LineType.name((line as dynamic).type as int),
      ]);

  final _El element = _El('div');
  final View view = View(element, vm, width, height, models, <String, Object?>{
    'languageIdCodec': <String, Object?>{'decode': (Object? id) => id},
  });

  final Map<String, Object?> domSnapshot = _serializeEl(element);
  final Map<String, Object?> contentSnapshot = _serializeEl(view._content);
  final List<Map<String, Object?>> actionSnapshot = view._actionBar.actions
      .map((Map<String, Object?> a) => <String, Object?>{
            'id': a['id'],
            'label': a['label'],
            'cls': a['cls'],
            'opts': a['opts'],
          })
      .toList();

  final List<Object?> keyTrace = <Object?>[];
  for (final Object? key in (config['keys'] as List<Object?>?) ?? <Object?>[]) {
    final String name = key as String;
    final List<Object?> spec = _keyNames[name]!;
    final _KeyEvent event = _KeyEvent(spec[0] as int, spec[1] as int);
    element.fire('keydown', event);
    keyTrace.add(<Object?>[name, event.prevented, _take(state.keyCalls)]);
  }

  return <String, Object?>{
    'dom': domSnapshot,
    'content': contentSnapshot,
    'actions': actionSnapshot,
    'keyTrace': keyTrace,
  };
}

class _StubEditors {
  _StubEditors(this.original, this.modified);

  final Object original;
  final Object modified;
}

class _StubEditor {
  _StubEditor(this.label, this.record);

  final String label;
  final void Function(String method, [Object? arg]) record;

  Object getModel() {
    record('getModel');
    return <String, Object?>{'label': '$label Model'};
  }

  Object getOptions() {
    record('getOptions');
    return <String, Object?>{'label': '$label Options'};
  }

  void revealRange(Range range) => record('revealRange', range);
  void setSelection(Range range) => record('setSelection', range);
  void focus() => record('focus');

  Position? getPosition() {
    record('getPosition');
    return label == 'modified' ? Position(12, 3) : null;
  }
}

Map<String, Object?> _replayFromEditors() {
  final List<Object?> calls = <Object?>[];
  Object? position;
  _StubEditor makeEditor(String label) {
    void record(String method, [Object? arg]) {
      if (arg == null) {
        calls.add(<Object?>[label, method]);
      } else if (arg is Range) {
        calls.add(<Object?>[
          label,
          method,
          <Object?>[arg.startLineNumber, arg.startColumn],
        ]);
      } else {
        calls.add(<Object?>[label, method, arg]);
      }
    }
    return _StubEditor(label, record);
  }

  final Object editors = _StubEditors(
    makeEditor('original'),
    makeEditor('modified'),
  );
  final AccessibleDiffViewerModelFromEditors model =
      AccessibleDiffViewerModelFromEditors(editors);
  final Range range = Range(7, 2, 7, 9);
  model.getOriginalModel();
  model.getOriginalOptions();
  model.originalReveal(range);
  model.getModifiedModel();
  model.getModifiedOptions();
  model.modifiedReveal(range);
  model.modifiedReveal();
  model.modifiedSetSelection(range);
  model.modifiedFocus();
  position = model.getModifiedPosition();
  return <String, Object?>{
    'calls': calls,
    'position': position == null
        ? null
        : <Object?>[
            (position as Position).lineNumber,
            position.column,
          ],
  };
}
