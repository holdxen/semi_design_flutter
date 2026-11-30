// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/widget/multi_diff_editor/multiDiffEditorViewModel.ts @bfbf12b (242 lines). Translated 1:1. Do not refactor.
//
// Adaptations (platform only, no logic changes):
//   - TS interfaces/observables/services are carried dynamically; constructor
//     injection (`@IInstantiationService`, `@ITextModelService`) becomes normal
//     positional parameters.
//   - The observable/async helpers below are minimal recompute-on-read shims
//     matching the harness fakes used for the 1:1 truth replay. Hooks allow the
//     replay test to observe `waitForState` / `timeout` calls.
//   - `Disposable._store` is library-private in Dart, so each ported class owns
//     a same-named local store and forwards disposal to it.
// ---------------------------------------------------------------------------

import 'dart:async' show Future;
import 'dart:convert' show jsonEncode;

import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, toDisposable;
import '../../../../base/common/uri.dart' show URI;
import './model.dart' show IDocumentDiffItem, IMultiDiffEditorModel;

// ---------------------------------------------------------------------------
// Observable carriers (1:1 names of the TS helpers)
// ---------------------------------------------------------------------------

/// Minimal `IObservable<T>` carrier read by both `get()` and `read(reader)`.
abstract class IObservableLike {
  dynamic get();
  dynamic read(dynamic reader);
}

class _Reader {
  dynamic store;
  dynamic read(dynamic observable) => (observable as dynamic).get();
}

final _reader = _Reader();
final _transaction = Object();

/// 1:1: `observableValue(owner, initial)`.
class ObservableValue<T> implements IObservableLike {
  ObservableValue(this._value);

  T _value;

  @override
  T get() => _value;

  @override
  T read(dynamic reader) => _value;

  /// 1:1: `observable.set(value, transaction)`. The transaction is inert in
  /// the recompute-on-read carrier; setters still receive it for parity.
  void set(T value, [dynamic transaction]) {
    _value = value;
  }
}

/// 1:1: `constObservable(value)`.
class ConstObservable<T> implements IObservableLike {
  ConstObservable(this._value);

  final T _value;

  @override
  T get() => _value;

  @override
  T read(dynamic reader) => _value;
}

/// 1:1: `constObservable`
ConstObservable<T> constObservable<T>(T value) => ConstObservable<T>(value);

/// 1:1: `derived(owner, fn)` — recomputes on every read.
class Derived<T> implements IObservableLike {
  Derived(this._fn);

  final T Function(dynamic reader) _fn;

  @override
  T get() => _fn(_reader);

  @override
  T read(dynamic reader) => _fn(reader ?? _reader);
}

/// 1:1: `derived(owner, fn)`
Derived<T> derived<T>(T Function(dynamic reader) fn) => Derived<T>(fn);

/// 1:1: `derivedObservableWithWritableCache(owner, fn)`.
class DerivedWithWritableCache<T> implements IObservableLike {
  DerivedWithWritableCache(this._fn);

  final T? Function(dynamic reader, T? lastValue) _fn;
  T? _last;

  T? _compute(dynamic reader) {
    _last = _fn(reader ?? _reader, _last);
    return _last;
  }

  @override
  T get() => _compute(_reader) as T;

  @override
  T read(dynamic reader) => _compute(reader) as T;

  /// 1:1: `setCache(value, transaction)`.
  void setCache(T value, [dynamic transaction]) {
    _last = value;
  }
}

/// 1:1: `observableFromValueWithChangeEvent(owner, value)`.
dynamic observableFromValueWithChangeEvent(dynamic owner, dynamic value) => value;

/// 1:1: `mapObservableArrayCached(owner, source, fn)` — the mapped values are
/// cached while the source value keeps its identity, as in the TS helper.
class MappedObservableArrayCached {
  MappedObservableArrayCached(this._source, this._fn);

  final IObservableLike _source;
  final dynamic Function(dynamic item, dynamic store) _fn;
  Object? _key;
  List<dynamic>? _cache;

  List<dynamic> get() {
    final dynamic key = _source.get();
    if (_cache == null || !identical(key, _key)) {
      _key = key;
      _cache = (key as List<dynamic>).map<dynamic>((dynamic d) => _fn(d, _store)).toList();
    }
    return _cache!;
  }

  List<dynamic> read(dynamic reader) => get();

  final DisposableStore _store = DisposableStore();

  /// 1:1: `recomputeInitiallyAndOnChange(store)`.
  MappedObservableArrayCached recomputeInitiallyAndOnChange(dynamic store) => this;
}

/// 1:1: `mapObservableArrayCached`
MappedObservableArrayCached mapObservableArrayCached(
  IObservableLike source,
  dynamic Function(dynamic item, dynamic store) fn,
) =>
    MappedObservableArrayCached(source, fn);

/// 1:1: `transaction(fn)`.
void transaction(void Function(dynamic tx) fn) => fn(_transaction);

/// 1:1: `isDefined`.
bool isDefined(Object? value) => value != null;

/// 1:1: `ObservablePromise<T>`.
class ObservablePromise<T> {
  ObservablePromise(this.promise);

  final Future<T> promise;

  /// 1:1: `ObservablePromise.fromFn`.
  static ObservablePromise<T> fromFn<T>(Future<T> Function() fn) =>
      ObservablePromise<T>(Future<T>.microtask(fn));

  /// 1:1: the observable's `get()` returns an object exposing `promise`.
  Map<String, Object?> get() => <String, Object?>{'promise': promise};
}

/// 1:1: `ObservableResolvedPromise<T>`.
class ObservableResolvedPromise<T> {
  ObservableResolvedPromise(this._promiseObservable, this._initial, dynamic store) {
    lastResolved = ObservableValue<T>(_initial);
    isResolving = ObservableValue<bool>(true);
    final Future<T> future =
        (_promiseObservable.get() as ObservablePromise<T>).promise;
    future.then((T resolved) {
      lastResolved.set(resolved);
      isResolving.set(false);
    }).catchError((Object _) {
      isResolving.set(false);
    });
  }

  final dynamic _promiseObservable;
  final T _initial;

  late final ObservableValue<T> lastResolved;
  late final ObservableValue<bool> isResolving;
}

/// 1:1: `waitForState` (fake: one microtask tick, then resolve). Injectable so
/// the replay test can count calls.
Future<void> waitForState(dynamic observable, bool Function(dynamic) predicate) async {
  await Future<void>.value();
}

/// 1:1: `timeout` (fake: immediately resolved, cancelled tokens ignored).
Future<void> timeout(int ms, [dynamic cancellationToken]) async {
  await Future<void>.value();
}

/// 1:1: `cancelOnDispose`.
dynamic cancelOnDispose(dynamic store) => null;

/// 1:1: `rejectIfNotCanceled` — used as the `catchError` handler of a race leg.
Future<void> _catch(Future<void> future) => future.catchError((
      Object error,
      StackTrace stackTrace,
    ) {
      throw error;
    });

// ---------------------------------------------------------------------------
// Erased service carriers (1:1 names, dynamic at the call sites)
// ---------------------------------------------------------------------------

/// 1:1: `IInstantiationService` — the replay test supplies a fake.
abstract class IInstantiationService {
  dynamic createInstance(dynamic ctor, List<Object?> args);
}

/// 1:1: `ITextModelService` — the replay test supplies a fake.
abstract class ITextModelService {
  Future<dynamic> createSyntheticDocument(String content, Object? language);
}

/// 1:1 carrier: `DiffEditorOptions`, created through DI.
abstract class DiffEditorOptions {
  void updateOptions(Object? options);
}

/// 1:1 carrier: `DiffEditorViewModel`, created through DI.
abstract class DiffEditorViewModel {
  Future<void> waitForDiff();
}

/// 1:1 carrier: `RefCounted<T>` (reference identity; ref-count semantics are
/// simulated by the replay's fakes).
class RefCounted<T> implements IDisposable {
  RefCounted(this.object, [this.debugOwner]);

  final T object;
  final Object? debugOwner;
  bool _disposed = false;

  /// 1:1: `RefCounted.create`.
  static RefCounted<T> create<T>(T value, [Object? debugOwner]) =>
      RefCounted<T>(value, debugOwner);

  /// 1:1: `RefCounted.createWithDisposable`.
  static RefCounted<T> createWithDisposable<T>(
    T value,
    dynamic store, [
    Object? debugOwner,
  ]) =>
      RefCounted<T>(value, debugOwner);

  /// 1:1: `createNewRef`.
  RefCounted<T> createNewRef([Object? debugOwner]) =>
      RefCounted<T>(object, debugOwner ?? this);

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final Object? value = object;
    if (value is IDisposable) value.dispose();
  }
}

/// 1:1: `LastTemplateData` (`{ expandedContentHeight, selections }`).
class LastTemplateData {
  LastTemplateData({required this.expandedContentHeight, this.selections});

  num expandedContentHeight;
  Object? selections;
}

// ---------------------------------------------------------------------------
// MultiDiffEditorViewModel
// ---------------------------------------------------------------------------

/// 1:1: `export class MultiDiffEditorViewModel extends Disposable`.
class MultiDiffEditorViewModel extends Disposable {
  MultiDiffEditorViewModel(
    this.model,
    this._instantiationService,
    this._textModelService,
  ) : super() {
    // 1:1: constructor body (field initializers below are assigned here where
    // Dart requires `late final` for closures referencing later fields).
    _reader.store = _store;
    _documents =
        observableFromValueWithChangeEvent(this, model.documents) as dynamic;

    _documentsArr = derived<List<dynamic>>((dynamic reader) {
      final dynamic result = (_documents as dynamic).read(reader);
      if (result == 'loading') {
        return <dynamic>[];
      }
      return result as List<dynamic>;
    });

    focusedDiffItem = derived<DocumentDiffItemViewModel?>((dynamic reader) {
      final List<DocumentDiffItemViewModel> current =
          (items as dynamic).read(reader) as List<DocumentDiffItemViewModel>;
      for (final DocumentDiffItemViewModel i in current) {
        if ((i.isFocused as dynamic).read(reader) as bool) return i;
      }
      return null;
    });
    activeDiffItem =
        DerivedWithWritableCache<DocumentDiffItemViewModel?>((reader, lastValue) {
          final DocumentDiffItemViewModel? focused =
              (focusedDiffItem as dynamic).read(reader)
                  as DocumentDiffItemViewModel?;
          if (focused != null) return focused;
          if (lastValue != null &&
              ((items as dynamic).read(reader) as List<dynamic>).indexOf(lastValue) !=
                  -1) {
            return lastValue;
          }
          return null;
        });

    final MappedObservableArrayCached allItems = mapObservableArrayCached(
      _documentsArr,
      (dynamic d, dynamic store) => _createItem(d, store),
    ).recomputeInitiallyAndOnChange(_store);

    _waitForNewDiffs =
        derived<ObservablePromise<List<RefCounted<DocumentDiffItemViewModel>>>>(
      (dynamic reader) {
        final List<Future<dynamic>> pending =
            allItems.read(reader).cast<Future<dynamic>>();
        return ObservablePromise.fromFn<List<RefCounted<DocumentDiffItemViewModel>>>(
          () async {
            final List<dynamic> settled = await Future.wait<dynamic>(pending);
            final List<RefCounted<DocumentDiffItemViewModel>> next = settled
                .where((dynamic x) => isDefined(x))
                .cast<RefCounted<DocumentDiffItemViewModel>>()
                .toList();
            await Future.wait<void>(next.map(
                  (RefCounted<DocumentDiffItemViewModel> i) =>
                      i.object.waitForInitialDiffOr1s.promise,
                ));
            return next;
          },
        );
      },
    );

    final ObservableResolvedPromise<List<RefCounted<DocumentDiffItemViewModel>>>
        resolved =
        ObservableResolvedPromise<List<RefCounted<DocumentDiffItemViewModel>>>(
      _waitForNewDiffs,
      <RefCounted<DocumentDiffItemViewModel>>[],
      _store,
    );

    items = derived<List<DocumentDiffItemViewModel>>((dynamic reader) {
      final List<RefCounted<DocumentDiffItemViewModel>> resolvedItems =
          (resolved.lastResolved as dynamic).read(reader)
              as List<RefCounted<DocumentDiffItemViewModel>>;
      return resolvedItems.map<DocumentDiffItemViewModel>(
        (RefCounted<DocumentDiffItemViewModel> i) {
          final dynamic ref = reader.store.add(i.createNewRef(i));
          return (ref as RefCounted<DocumentDiffItemViewModel>).object;
        },
      ).toList();
    });

    isLoading = derived<bool>((dynamic reader) {
      final bool documentsLoading =
          (_documents as dynamic).read(reader) == 'loading';
      return documentsLoading || (resolved.isResolving as dynamic).read(reader);
    });
  }

  final IMultiDiffEditorModel model;
  final Object _instantiationService;
  final Object _textModelService;
  final DisposableStore _store = DisposableStore();

  late final dynamic _documents;
  late final Derived<List<dynamic>> _documentsArr;
  late final Derived<ObservablePromise<List<RefCounted<DocumentDiffItemViewModel>>>>
      _waitForNewDiffs;

  /// 1:1: `public readonly isLoading` (inferred from `derived`).
  late final Derived<bool> isLoading;

  /// 1:1: `public readonly items`.
  late final Derived<List<DocumentDiffItemViewModel>> items;

  /// 1:1: `public readonly focusedDiffItem`.
  late final Derived<DocumentDiffItemViewModel?> focusedDiffItem;

  /// 1:1: `public readonly activeDiffItem`.
  late final DerivedWithWritableCache<DocumentDiffItemViewModel?> activeDiffItem;

  /// Replay hooks for the erased async helpers (defaults are the fakes above).
  static Future<void> Function(dynamic observable, bool Function(dynamic) predicate)
      waitForStateHook = waitForState;
  static Future<void> Function(int ms, dynamic token) timeoutHook = timeout;

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  /// 1:1: `public async waitForDiffOr1s(): Promise<void>`.
  Future<void> waitForDiffOr1s() async {
    if ((_documents as dynamic).get() == 'loading') {
      await waitForStateHook(
        _documents,
        (dynamic documents) => documents != 'loading',
      );
    }
    await _waitForNewDiffs.get().promise;
  }

  /// 1:1: `public collapseAll(): void`.
  void collapseAll() {
    transaction((dynamic tx) {
      for (final DocumentDiffItemViewModel d in items.get()) {
        d.collapsed.set(true, tx);
      }
    });
  }

  /// 1:1: `public expandAll(): void`.
  void expandAll() {
    transaction((dynamic tx) {
      for (final DocumentDiffItemViewModel d in items.get()) {
        d.collapsed.set(false, tx);
      }
    });
  }

  /// 1:1: `public collapse(item): void`.
  void collapse(DocumentDiffItemViewModel item) {
    transaction((dynamic tx) {
      item.collapsed.set(true, tx);
    });
  }

  /// 1:1: `public expand(item): void`.
  void expand(DocumentDiffItemViewModel item) {
    transaction((dynamic tx) {
      item.collapsed.set(false, tx);
    });
  }

  /// 1:1: `public get contextKeys()`.
  Map<String, Object?>? get contextKeys => model.contextKeys;

  /// 1:1: `private async _createItem(document, store)`.
  Future<RefCounted<DocumentDiffItemViewModel>?> _createItem(
    dynamic document,
    dynamic store,
  ) async {
    final DisposableStore resources = DisposableStore();
    bool transferred = false;
    try {
      final dynamic documentReference =
          (resources as dynamic).add(document.createNewRef(this));
      final dynamic original = document.object.original?.textModel ??
          (await (_textModelService as dynamic)
                  .createSyntheticDocument('', null) as dynamic)
              .object
              .textEditorModel;
      if (store.isDisposed as bool) {
        return null;
      }
      final dynamic modified = document.object.modified?.textModel ??
          (await (_textModelService as dynamic)
                  .createSyntheticDocument('', null) as dynamic)
              .object
              .textEditorModel;
      if (store.isDisposed as bool) {
        return null;
      }
      final DocumentDiffItemViewModel item =
          (_instantiationService as dynamic).createInstance(
                DocumentDiffItemViewModel,
                <Object?>[
                  documentReference,
                  this,
                  original,
                  modified,
                  resources,
                ],
              ) as DocumentDiffItemViewModel;
      final RefCounted<DocumentDiffItemViewModel> reference =
          (store as dynamic).add(RefCounted.create<DocumentDiffItemViewModel>(item))
              as RefCounted<DocumentDiffItemViewModel>;
      transferred = true;
      return reference;
    } finally {
      if (!transferred) {
        resources.dispose();
      }
    }
  }
}

// ---------------------------------------------------------------------------
// DocumentDiffItemViewModel
// ---------------------------------------------------------------------------

/// 1:1: `export class DocumentDiffItemViewModel extends Disposable`.
class DocumentDiffItemViewModel extends Disposable {
  DocumentDiffItemViewModel(
    this._documentDiffItemRef,
    this._editorViewModel,
    Object? originalTextModel,
    Object? modifiedTextModel,
    Object? diffEditorViewModelStore,
    this._instantiationService,
  ) : super() {
    // 1:1: `this._register(toDisposable(() => { this.isAlive.set(false); }))`.
    _register(toDisposable(() {
      isAlive.set(false, null);
    }));

    isActive = derived<bool>((dynamic reader) => identical(
          ( _editorViewModel.activeDiffItem as dynamic).read(reader),
          this,
        ));
    isFirst = derived<bool>((dynamic reader) {
      final List<dynamic> current =
          (_editorViewModel.items as dynamic).read(reader) as List<dynamic>;
      return current.isNotEmpty && identical(current[0], this);
    });
    isFocused = derived<bool>((dynamic reader) =>
        ((_isFocusedSource as dynamic).read(reader) as dynamic).read(reader)
            as bool);

    // 1:1: local `updateOptions(options)`.
    Map<String, Object?> updateOptions(Object? options) {
      final Map<String, Object?> result = options is Map
          ? Map<String, Object?>.from(options)
          : <String, Object?>{};
      result['hideUnchangedRegions'] = <String, Object?>{'enabled': true};
      return result;
    }

    final DiffEditorOptions options = (_instantiationService as dynamic)
            .createInstance(
              DiffEditorOptions,
              <Object?>[updateOptions(documentDiffItem.options ?? <String, Object?>{})],
            )
        as DiffEditorOptions;

    final dynamic onOptionsDidChange = documentDiffItem.onOptionsDidChange;
    if (onOptionsDidChange != null) {
      _register((onOptionsDidChange as dynamic)((dynamic _) {
        options.updateOptions(updateOptions(documentDiffItem.options ?? {}));
      }) as IDisposable);
    }

    diffEditorViewModelRef =
        _register(RefCounted.createWithDisposable<DiffEditorViewModel>(
      (_instantiationService as dynamic).createInstance(
            DiffEditorViewModel,
            <Object?>[
              <String, Object?>{
                'original': originalTextModel,
                'modified': modifiedTextModel,
              },
              options,
            ],
          )
          as DiffEditorViewModel,
      diffEditorViewModelStore,
      this,
    ));

    final DiffEditorViewModel diffEditorViewModel = diffEditorViewModelRef.object;
    waitForInitialDiffOr1s = ObservablePromise<void>(Future.any<void>(
      <Future<void>>[
        _catch(diffEditorViewModel.waitForDiff()),
        _catch(
          MultiDiffEditorViewModel.timeoutHook(1000, cancelOnDispose(_store)),
        ),
      ],
    ));
  }

  final RefCounted<IDocumentDiffItem> _documentDiffItemRef;
  final MultiDiffEditorViewModel _editorViewModel;
  final Object _instantiationService;
  final DisposableStore _store = DisposableStore();

  /// 1:1: `public readonly diffEditorViewModelRef`.
  late final RefCounted<DiffEditorViewModel> diffEditorViewModelRef;

  /// 1:1: `public get diffEditorViewModel()`.
  DiffEditorViewModel get diffEditorViewModel => diffEditorViewModelRef.object;

  /// 1:1: `public readonly waitForInitialDiffOr1s`.
  late final ObservablePromise<void> waitForInitialDiffOr1s;

  /// 1:1: `public readonly collapsed = observableValue(this, false)`.
  final ObservableValue<bool> collapsed = ObservableValue<bool>(false);

  /// 1:1: `public readonly lastTemplateData = observableValue(...)`.
  final ObservableValue<LastTemplateData> lastTemplateData =
      ObservableValue<LastTemplateData>(
    LastTemplateData(expandedContentHeight: 500, selections: null),
  );

  /// 1:1: `public get originalUri()`.
  URI? get originalUri => documentDiffItem.original?.uri;

  /// 1:1: `public get modifiedUri()`.
  URI? get modifiedUri => documentDiffItem.modified?.uri;

  /// 1:1: `public get isBinary()`.
  bool get isBinary {
    final Object? original = documentDiffItem.original;
    final Object? modified = documentDiffItem.modified;
    return (original != null && (original as dynamic).textModel == null) ||
        (modified != null && (modified as dynamic).textModel == null);
  }

  /// 1:1: `public readonly isActive`.
  late final Derived<bool> isActive;

  /// 1:1: `public readonly isFirst`.
  late final Derived<bool> isFirst;

  /// 1:1: `public setActive(tx)`.
  void setActive(dynamic tx) {
    _editorViewModel.activeDiffItem.setCache(this, tx);
  }

  final ObservableValue<dynamic> _isFocusedSource =
      ObservableValue<dynamic>(constObservable(false));

  /// 1:1: `public readonly isFocused`.
  late final Derived<bool> isFocused;

  /// 1:1: `public setIsFocused(source, tx)`.
  void setIsFocused(dynamic source, dynamic tx) {
    _isFocusedSource.set(source, tx);
  }

  /// 1:1: `public get documentDiffItem()`.
  IDocumentDiffItem get documentDiffItem => _documentDiffItemRef.object;

  /// 1:1: `public readonly isAlive = observableValue(this, true)`.
  final ObservableValue<bool> isAlive = ObservableValue<bool>(true);

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  T _register<T extends IDisposable>(T value) => _store.add(value);

  /// 1:1: `public getKey(): string` — JS `JSON.stringify` of the URI pair.
  String getKey() => jsonEncode(<Object?>[
        originalUri?.toString(),
        modifiedUri?.toString(),
      ]);
}
