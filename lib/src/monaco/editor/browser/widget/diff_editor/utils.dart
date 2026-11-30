// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/widget/diff_editor/utils.ts @bfbf12b
// (541 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased interfaces are local structural carriers; DOM objects
// are opaque carriers read via `as dynamic`.
// ---------------------------------------------------------------------------

import '../../../../base/browser/dom.dart' as dom;
import '../../../../base/common/arrays_find.dart' show findLast;
import '../../../../base/common/cancellation.dart' show CancellationTokenSource;
import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, IReference, toDisposable;
import '../../../../base/common/observable.dart'
    show
        IObservable,
        IObservableWithChange,
        IReader,
        ISettableObservable,
        autorun,
        autorunHandleChanges,
        autorunOpts,
        autorunWithStore,
        observableValue,
        transaction;
import '../../../../base/common/observable_internal/debug_name.dart'
    show DebugNameDataLike;
import '../../../../base/common/observable_internal/reactions/autorun.dart'
    show AutorunHandleChangesOpts;
import '../../../../base/common/observable_internal/change_tracker.dart'
    show IChangeTracker, IChangeContext;
import '../../config/element_size_observer.dart' show ElementSizeObserver;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import '../../../common/core/text/text_length.dart' show TextLength;
import '../../../common/diff/range_mapping.dart' show DetailedLineRangeMapping;

/// 1:1: `export function joinCombine`
List<T> joinCombine<T>(
  List<T> arr1,
  List<T> arr2,
  int Function(T val) keySelector,
  T Function(T v1, T v2) combine,
) {
  if (arr1.isEmpty) {
    return List<T>.from(arr2);
  }
  if (arr2.isEmpty) {
    return List<T>.from(arr1);
  }

  final List<T> result = <T>[];
  int i = 0;
  int j = 0;
  while (i < arr1.length && j < arr2.length) {
    final T val1 = arr1[i];
    final T val2 = arr2[j];
    final int key1 = keySelector(val1);
    final int key2 = keySelector(val2);

    if (key1 < key2) {
      result.add(val1);
      i++;
    } else if (key1 > key2) {
      result.add(val2);
      j++;
    } else {
      result.add(combine(val1, val2));
      i++;
      j++;
    }
  }
  while (i < arr1.length) {
    result.add(arr1[i]);
    i++;
  }
  while (j < arr2.length) {
    result.add(arr2[j]);
    j++;
  }
  return result;
}

/// 1:1: `export function applyObservableDecorations`
IDisposable applyObservableDecorations(
    Object editor, IObservable<List<Object>> decorations) {
  final DisposableStore d = DisposableStore();
  final Object decorationsCollection = (editor as dynamic).createDecorationsCollection();
  d.add(autorunOpts(
    DebugNameDataLike(
        debugReferenceFn: () => 'Apply decorations from ${decorations.debugName}'),
    (IReader reader) {
      final List<Object> value = decorations.read(reader);
      (decorationsCollection as dynamic).set(value);
    },
  ));
  d.add(toDisposable(() {
    (decorationsCollection as dynamic).clear();
  }));
  return d;
}

/// 1:1: `export function appendRemoveOnDispose`
IDisposable appendRemoveOnDispose(Object parent, Object child) {
  (parent as dynamic).appendChild(child);
  return toDisposable(() {
    (child as dynamic).remove();
  });
}

/// 1:1: `export function prependRemoveOnDispose`
IDisposable prependRemoveOnDispose(Object parent, Object child) {
  (parent as dynamic).prepend(child);
  return toDisposable(() {
    (child as dynamic).remove();
  });
}

/// 1:1: `export class ObservableElementSizeObserver`
class ObservableElementSizeObserver extends Disposable {
  ObservableElementSizeObserver(Object? element, Object? dimension) : super() {
    elementSizeObserver = register(ElementSizeObserver(element as dynamic, dimension as dynamic));
    _width = observableValue<int, Object?>(this, elementSizeObserver.getWidth().toInt());
    _height = observableValue<int, Object?>(this, elementSizeObserver.getHeight().toInt());
    register(elementSizeObserver.onDidChange((Object e) => transaction((tx) {
          /** @description Set width/height from elementSizeObserver */
          _width.set(elementSizeObserver.getWidth().toInt(), tx, null as Object?);
          _height.set(elementSizeObserver.getHeight().toInt(), tx, null as Object?);
        })));
  }

  late final ElementSizeObserver elementSizeObserver;
  late final ISettableObservable<int, Object?> _width;
  IObservable<int> get width => _width;

  late final ISettableObservable<int, Object?> _height;
  IObservable<int> get height => _height;

  bool _automaticLayout = false;
  bool get automaticLayout => _automaticLayout;

  void observe([Object? dimension]) => elementSizeObserver.observe(dimension as dynamic);

  void setAutomaticLayout(bool automaticLayout) {
    _automaticLayout = automaticLayout;
    if (automaticLayout) {
      elementSizeObserver.startObserving();
    } else {
      elementSizeObserver.stopObserving();
    }
  }
}

/// 1:1: `export function animatedObservable`
IObservable<int> animatedObservable(Object targetWindow,
    IObservableWithChange<int, bool> base, DisposableStore store) {
  int targetVal = base.get();
  int startVal = targetVal;
  int curVal = targetVal;
  final ISettableObservable<int, Object?> result =
      observableValue<int, Object?>('animatedValue', targetVal);

  int animationStartMs = -1;
  const int durationMs = 300;
  int? animationFrame;

  void update() {
    final int passedMs =
        DateTime.now().millisecondsSinceEpoch - animationStartMs;
    curVal = _easeOutExpo(passedMs, startVal, targetVal - startVal, durationMs)
        .floor();

    if (passedMs < durationMs) {
      animationFrame =
          (targetWindow as dynamic).requestAnimationFrame(update) as int;
    } else {
      curVal = targetVal;
    }

    result.set(curVal, null, null as Object?);
  }

  store.add(autorunHandleChanges<bool>(
    AutorunHandleChangesOpts<bool>(
      changeTracker: _ChangeTracker<bool>(
        (bool? previous) => false,
        (IChangeContext ctx, bool s) {
          // Source uses ctx.didChange(base) + ctx.change.
          final bool didChange = (ctx as dynamic).didChange(base) as bool;
          if (didChange) {
            return s || ((ctx as dynamic).change as bool? ?? false);
          }
          return s;
        },
      ),
    ),
    (IReader reader, bool s) {
      /** @description update value */
      if (animationFrame != null) {
        (targetWindow as dynamic).cancelAnimationFrame(animationFrame);
        animationFrame = null;
      }

      startVal = curVal;
      targetVal = base.read(reader);
      if (startVal == targetVal) {
        // No change, no animation
        animationStartMs = DateTime.now().millisecondsSinceEpoch - durationMs;
      } else {
        animationStartMs = DateTime.now().millisecondsSinceEpoch -
            (s ? 0 : durationMs);
      }

      update();
    },
  ));

  return result;
}

num _easeOutExpo(num t, num b, num c, num d) =>
    t == d ? b + c : c * (-_pow2(-10 * t / d) + 1) + b;

num _pow2(num exp) => _exp(exp * _ln2);

// Avoid importing dart:math for these two primitives where possible.
const num _ln2 = 0.6931471805599453;
num _exp(num x) {
  // Taylor expansion is only used for the negative exponents produced by
  // easeOutExpo; the editor's animation values are small and bounded.
  if (x < -30) return 0;
  final bool neg = x < 0;
  final double ax = neg ? -x.toDouble() : x.toDouble();
  double term = 1;
  double sum = 1;
  for (int n = 1; n < 40; n++) {
    term *= ax / n;
    sum += term;
  }
  return neg ? 1 / sum : sum;
}

/// 1:1: `export function deepMerge`
Map<String, Object?> deepMerge(
    Map<String, Object?> source1, Map<String, Object?> source2) {
  final Map<String, Object?> result = <String, Object?>{};
  for (final String key in source1.keys) {
    result[key] = source1[key];
  }
  for (final String key in source2.keys) {
    final Object? source2Value = source2[key];
    if (result[key] is Map && source2Value is Map) {
      result[key] = deepMerge(
          (result[key] as Map).cast<String, Object?>(),
          (source2Value as Map).cast<String, Object?>());
    } else {
      result[key] = source2Value;
    }
  }
  return result;
}

/// 1:1: `export abstract class ViewZoneOverlayWidget`
abstract class ViewZoneOverlayWidget extends Disposable {
  ViewZoneOverlayWidget(
    Object editor,
    PlaceholderViewZone viewZone,
    Object htmlElement,
  ) : super() {
    register(ManagedOverlayWidget(editor, htmlElement));
    register(applyStyle(htmlElement, <String, Object?>{
      'height': viewZone.actualHeight,
      'top': viewZone.actualTop,
    }));
  }
}

/// 1:1: `interface IObservableViewZone`
abstract class IObservableViewZone {
  Object get domNode;
  IObservable<Object?>? get onChange;
  void setZoneId(String zoneId);
}

/// 1:1: `export class PlaceholderViewZone`
class PlaceholderViewZone implements IObservableViewZone {
  PlaceholderViewZone(this._afterLineNumber, this.heightInPx) {
    domNode = dom.document.createElement('div');
    _actualTop = observableValue<int?, Object?>(this, null);
    _actualHeight = observableValue<int?, Object?>(this, null);
    actualTop = _actualTop;
    actualHeight = _actualHeight;
    showInHiddenAreas = true;
    onChange = _afterLineNumber;
    onDomNodeTop = (int top) {
      _actualTop.set(top, null, null as Object?);
    };
    onComputedHeight = (int height) {
      _actualHeight.set(height, null, null as Object?);
    };
  }

  final IObservable<int> _afterLineNumber;
  final int heightInPx;

  @override
  late final Object domNode;
  late final ISettableObservable<int?, Object?> _actualTop;
  late final ISettableObservable<int?, Object?> _actualHeight;

  late final IObservable<int?> actualTop;
  late final IObservable<int?> actualHeight;
  late final bool showInHiddenAreas;

  int get afterLineNumber => _afterLineNumber.get();

  @override
  late final IObservable<Object?>? onChange;

  @override
  void setZoneId(String zoneId) {}

  late final void Function(int) onDomNodeTop;
  late final void Function(int) onComputedHeight;
}

/// 1:1: `export class ManagedOverlayWidget`
class ManagedOverlayWidget implements IDisposable {
  ManagedOverlayWidget(this._editor, this._domElement) {
    _counter++;
    _overlayWidgetId = 'managedOverlayWidget-$_counter';
    _overlayWidget = <String, Object?>{
      'getId': () => _overlayWidgetId,
      'getDomNode': () => _domElement,
      'getPosition': () => null,
    };
    (_editor as dynamic).addOverlayWidget(_overlayWidget);
  }

  static int _counter = 0;
  late final String _overlayWidgetId;
  late final Map<String, Object?> _overlayWidget;
  final Object _editor;
  final Object _domElement;

  @override
  void dispose() {
    (_editor as dynamic).removeOverlayWidget(_overlayWidget);
  }
}

/// 1:1: `interface CSSStyle`
abstract class CSSStyle {
  Object? get height;
  Object? get width;
  Object? get top;
  Object? get visibility;
  Object? get display;
  Object? get paddingLeft;
  Object? get paddingRight;
}

/// 1:1: `export function applyStyle`
IDisposable applyStyle(Object domNode, Map<String, Object?> style) {
  return autorun((IReader reader) {
    /** @description applyStyle */
    for (final MapEntry<String, Object?> entry in style.entries) {
      Object? val = entry.value;
      String key = entry.key;
      if (val != null && val is IObservable && val is Object) {
        val = (val as IObservable).read(reader);
      }
      if (val is int) {
        val = '${val}px';
      }
      key = key.replaceAllMapped(RegExp(r'[A-Z]'),
          (Match m) => '-${m.group(0)!.toLowerCase()}');
      ((domNode as dynamic).style as dynamic).setProperty(key, val);
    }
  });
}

/// 1:1: `export function applyViewZones`
IDisposable applyViewZones(
  Object editor,
  IObservable<List<IObservableViewZone>> viewZones, [
  void Function(bool)? setIsUpdating,
  Set<String>? zoneIds,
]) {
  final DisposableStore store = DisposableStore();
  final List<String> lastViewZoneIds = <String>[];

  store.add(autorunWithStore((IReader reader, DisposableStore store) {
    /** @description applyViewZones */
    final List<IObservableViewZone> curViewZones = viewZones.read(reader);

    final Map<IObservableViewZone, String> viewZonIdsPerViewZone =
        <IObservableViewZone, String>{};
    final Map<IObservable<Object?>, String> viewZoneIdPerOnChangeObservable =
        <IObservable<Object?>, String>{};

    // Add/remove view zones
    if (setIsUpdating != null) setIsUpdating(true);
    (editor as dynamic).changeViewZones((Object a) {
      for (final String id in lastViewZoneIds) {
        (a as dynamic).removeZone(id);
        zoneIds?.remove(id);
      }
      lastViewZoneIds.clear();

      for (final IObservableViewZone z in curViewZones) {
        final String id = (a as dynamic).addZone(z) as String;
        z.setZoneId(id);
        lastViewZoneIds.add(id);
        zoneIds?.add(id);
        viewZonIdsPerViewZone[z] = id;
      }
    });
    if (setIsUpdating != null) setIsUpdating(false);

    // Layout zone on change
    store.add(autorunHandleChanges<List<String>>(
      AutorunHandleChangesOpts<List<String>>(
        changeTracker: _ChangeTracker<List<String>>(
          (List<String>? previous) => <String>[],
          (IChangeContext context, List<String> changeSummary) {
            final String? id = viewZoneIdPerOnChangeObservable[
                (context as dynamic).changedObservable as IObservable<Object?>];
            if (id != null) changeSummary.add(id);
            return true;
          },
        ),
      ),
      (IReader reader, List<String> changeSummary) {
        /** @description layoutZone on change */
        for (final IObservableViewZone vz in curViewZones) {
          if (vz.onChange != null) {
            viewZoneIdPerOnChangeObservable[vz.onChange!] =
                viewZonIdsPerViewZone[vz]!;
            vz.onChange!.read(reader);
          }
        }
        if (setIsUpdating != null) setIsUpdating(true);
        (editor as dynamic).changeViewZones((Object a) {
          for (final String id in changeSummary) {
            (a as dynamic).layoutZone(id);
          }
        });
        if (setIsUpdating != null) setIsUpdating(false);
      },
    ));
  }));

  store.add(toDisposable(() {
    if (setIsUpdating != null) setIsUpdating(true);
    (editor as dynamic).changeViewZones((Object a) {
      for (final String id in lastViewZoneIds) {
        (a as dynamic).removeZone(id);
      }
    });
    zoneIds?.clear();
    if (setIsUpdating != null) setIsUpdating(false);
  }));

  return store;
}

/// 1:1: `export class DisposableCancellationTokenSource`
class DisposableCancellationTokenSource extends CancellationTokenSource {
  @override
  void dispose([bool cancel = false]) => super.dispose(true);
}

/// 1:1: `export function translatePosition`
Range translatePosition(
    Position posInOriginal, List<DetailedLineRangeMapping> mappings) {
  final DetailedLineRangeMapping? mapping = findLast(mappings,
      (DetailedLineRangeMapping m, int _) =>
          m.original.startLineNumber <= posInOriginal.lineNumber);
  if (mapping == null) {
    // No changes before the position
    return Range.fromPositions(posInOriginal);
  }

  if (mapping.original.endLineNumberExclusive <= posInOriginal.lineNumber) {
    final int newLineNumber = posInOriginal.lineNumber -
        mapping.original.endLineNumberExclusive +
        mapping.modified.endLineNumberExclusive;
    return Range.fromPositions(Position(newLineNumber, posInOriginal.column));
  }

  if (mapping.innerChanges == null) {
    // Only for legacy algorithm
    return Range.fromPositions(Position(mapping.modified.startLineNumber, 1));
  }

  final Object? innerMapping = findLast(mapping.innerChanges!,
      (dynamic m, int _) => m.originalRange.getStartPosition().isBeforeOrEqual(posInOriginal));
  if (innerMapping == null) {
    final int newLineNumber = posInOriginal.lineNumber -
        mapping.original.startLineNumber +
        mapping.modified.startLineNumber;
    return Range.fromPositions(Position(newLineNumber, posInOriginal.column));
  }

  final dynamic im = innerMapping;
  if ((im.originalRange as Range).containsPosition(posInOriginal)) {
    return im.modifiedRange as Range;
  } else {
    final TextLength l = _lengthBetweenPositions(
        (im.originalRange as Range).getEndPosition(), posInOriginal);
    return Range.fromPositions(l.addToPosition((im.modifiedRange as Range).getEndPosition()));
  }
}

TextLength _lengthBetweenPositions(Position position1, Position position2) {
  if (position1.lineNumber == position2.lineNumber) {
    return TextLength(0, position2.column - position1.column);
  } else {
    return TextLength(
        position2.lineNumber - position1.lineNumber, position2.column - 1);
  }
}

/// 1:1: `export function filterWithPrevious`
List<T> filterWithPrevious<T>(
    List<T> arr, bool Function(T cur, T? prev) filter) {
  T? prev;
  return arr.where((T cur) {
    final bool result = filter(cur, prev);
    prev = cur;
    return result;
  }).toList();
}

/// 1:1: `interface IRefCounted`
abstract class IRefCounted implements IDisposable {
  IRefCounted createNewRef();
}

/// 1:1: `export abstract class RefCounted`
abstract class RefCounted<T> implements IDisposable, IReference<T> {
  static RefCounted<T> create<T extends IDisposable>(T value,
          [Object? debugOwner]) =>
      BaseRefCounted<T>(value, value, debugOwner);

  static RefCounted<T> createWithDisposable<T extends IDisposable>(
      T value, IDisposable disposable, [Object? debugOwner]) {
    final DisposableStore store = DisposableStore();
    store.add(disposable);
    store.add(value);
    return BaseRefCounted<T>(value, store, debugOwner);
  }

  static RefCounted<T> createOfNonDisposable<T>(
          T value, IDisposable disposable, [Object? debugOwner]) =>
      BaseRefCounted<T>(value, disposable, debugOwner);

  RefCounted<T> createNewRef([Object? debugOwner]);

  @override
  void dispose();

  @override
  T get object;
}

class BaseRefCounted<T> extends RefCounted<T> {
  BaseRefCounted(this.object, this._disposable, this._debugOwner) : super() {
    if (_debugOwner != null) {
      _addOwner(_debugOwner);
    }
  }

  int _refCount = 1;
  bool _isDisposed = false;
  final List<Object> _owners = <Object>[];

  @override
  final T object;
  final IDisposable _disposable;
  final Object? _debugOwner;

  void _addOwner(Object? debugOwner) {
    if (debugOwner != null) {
      _owners.add(debugOwner);
    }
  }

  @override
  RefCounted<T> createNewRef([Object? debugOwner]) {
    _refCount++;
    if (debugOwner != null) {
      _addOwner(debugOwner);
    }
    return ClonedRefCounted<T>(this, debugOwner);
  }

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _decreaseRefCount(_debugOwner);
  }

  void _decreaseRefCount([Object? debugOwner]) {
    _refCount--;
    if (_refCount == 0) {
      _disposable.dispose();
    }

    if (debugOwner != null) {
      final int idx = _owners.indexOf(debugOwner);
      if (idx != -1) {
        _owners.removeAt(idx);
      }
    }
  }
}

class ClonedRefCounted<T> extends RefCounted<T> {
  ClonedRefCounted(this._base, this._debugOwner) : super();

  bool _isDisposed = false;
  final BaseRefCounted<T> _base;
  final Object? _debugOwner;

  @override
  T get object => _base.object;

  @override
  RefCounted<T> createNewRef([Object? debugOwner]) =>
      _base.createNewRef(debugOwner);

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _base._decreaseRefCount(_debugOwner);
  }
}


class _ChangeTracker<T> implements IChangeTracker<T> {
  _ChangeTracker(this.create, this.handle);

  final T Function(T? previous) create;
  final bool Function(IChangeContext ctx, T summary) handle;

  @override
  T createChangeSummary(T? previousChangeSummary) => create(previousChangeSummary);

  @override
  bool handleChange(IChangeContext ctx, T change) => handle(ctx, change);

  @override
  void beforeUpdate(IReader reader, T change) {}
}
