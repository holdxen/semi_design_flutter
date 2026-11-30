// Port of vscode/src/vs/editor/browser/widget/multi_diff_editor/virtualizedItemManager.ts @bfbf12b (296 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `errors`, `event`, `lifecycle`, `observable`, `offsetRange` and the
//     compressed-scroll-view interfaces are erased carriers / injectable
//     hooks, so the manager can be replayed headlessly against the TS truth
//     harness. The default hooks reproduce the real observable / disposable
//     semantics; the replay test injects recording fakes.
//   - TS numeric `number` is carried as `dynamic`/`num` and normalized to
//     double in the replay test (`toDouble()`), so integer and floating-point
//     decodings compare equal.
//   - TS private members are public where the replay test needs to observe
//     them; Dart cannot reach another library's `_`-prefixed members.
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// Replay counters (mirroring the harness `env` counters).
// ---------------------------------------------------------------------------
int _disposableCounter = 0;
int _storeCounter = 0;
int _emitterCounter = 0;
int _obsCounter = 0;
int _derivedCounter = 0;
int _autorunCounter = 0;
int _autorunRuns = 0;
int _toDisposableCounter = 0;
int _txCounter = 0;
int _mappedCounter = 0;

int get replayAutorunRuns => _autorunRuns;

// ---------------------------------------------------------------------------
// Injected hooks.
// ---------------------------------------------------------------------------
typedef StoreAddHook = void Function(String storeId, Object? disposable);
typedef ReadHook = void Function(String storeId, String observableName);
typedef SetHook = void Function(String name, Object? value, Object? tx);
typedef AutorunRunHook = void Function(String id);
typedef RegisterHook = void Function(Object? value);
typedef ToDisposableHook = Object Function(void Function() fn);
typedef TransactionHook = void Function(String name);
typedef EmitterFireHook = void Function(String name, Object? value);
typedef EmitterDisposeHook = void Function(String name);
typedef EventRegisterHook = void Function(String name, int count);
typedef MappedRegisterHook = void Function(String name);
typedef ErrorHook = void Function(String kind, Object? error);
typedef EventRegistration = Object Function(void Function(dynamic) listener);

StoreAddHook storeAddHook = (String id, Object? d) {};
ReadHook readHook = (String id, String name) {};
SetHook setHook = (String name, Object? value, Object? tx) {};
AutorunRunHook autorunRunHook = (String id) {};
RegisterHook registerHook = (Object? value) {};
ToDisposableHook toDisposableHook = (void Function() fn) =>
    ReplayDisposable('toDisposable${++_toDisposableCounter}', fn);
TransactionHook transactionHook = (String name) {};
EmitterFireHook emitterFireHook = (String name, Object? value) {};
EmitterDisposeHook emitterDisposeHook = (String name) {};
EventRegisterHook eventRegisterHook = (String name, int count) {};
MappedRegisterHook mappedRegisterHook = (String name) {};
ErrorHook errorHook = (String kind, Object? error) {};

/// 1:1: `reset()` at the start of each truth case.
void resetReplayState() {
  _disposableCounter = 0;
  _storeCounter = 0;
  _emitterCounter = 0;
  _obsCounter = 0;
  _derivedCounter = 0;
  _autorunCounter = 0;
  _autorunRuns = 0;
  _toDisposableCounter = 0;
  _txCounter = 0;
  _mappedCounter = 0;
  Derived.resetRegistry();
  _autoruns.clear();
}

// ---------------------------------------------------------------------------
// Erased carriers.
// ---------------------------------------------------------------------------

/// 1:1: a named carrier whose `name` is the replay identity.
class NamedCarrier {
  NamedCarrier(this.name);

  final String name;
}

/// 1:1: `{ name, dispose }` (toDisposable / autorun / event listener).
class ReplayDisposable {
  ReplayDisposable(this.name, [this._action]);

  final String name;
  final void Function()? _action;
  bool _disposed = false;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _action?.call();
  }
}

/// 1:1: object reference returned by a template pool.
class ReplayReference<T> {
  ReplayReference(this.object, [this._release]);

  final T object;
  final void Function()? _release;

  void dispose() => _release?.call();
}

void _disposeValue(dynamic value) {
  if (value == null) return;
  try {
    value.dispose();
  } on NoSuchMethodError {
    // Carriers without `dispose` are inert; real errors still propagate.
  }
}

/// 1:1: `BugIndicatingError` (name carries the message for replay).
class BugIndicatingError implements Exception {
  BugIndicatingError(this.message) : name = 'BugIndicatingError($message)';

  final String message;
  final String name;

  @override
  String toString() => name;
}

/// 1:1: `onUnexpectedError`.
void onUnexpectedError(Object? error) => errorHook('unexpected', error);

// ---------------------------------------------------------------------------
// Observable carriers.
// ---------------------------------------------------------------------------

/// 1:1: `IObservable<T>` read by both `get()` and `read(reader)`.
abstract class IObservableLike {
  dynamic get();

  dynamic read(dynamic reader);
}

/// 1:1: `reader.store` — collects disposables installed during a derivation.
class ReplayStore {
  ReplayStore(this.id);

  final String id;
  String get name => id;
  final List<dynamic> _items = <dynamic>[];
  bool isDisposed = false;

  dynamic add(dynamic disposable) {
    storeAddHook(id, disposable);
    _items.add(disposable);
    return disposable;
  }

  void clear() {
    for (final dynamic item in _items.reversed.toList()) {
      _disposeValue(item);
    }
    _items.clear();
  }

  void dispose() {
    if (isDisposed) return;
    isDisposed = true;
    clear();
  }
}

/// 1:1: reader/store pair handed to `derived` and `autorun` computations.
class ReplayReader {
  ReplayReader(this.store);

  final ReplayStore store;

  dynamic read(IObservableLike observable) => observable.get();
}

final ReplayReader _getReader = ReplayReader(ReplayStore('getStore'));

void _runAutoruns() {
  for (final _Autorun run in _autoruns.toList()) {
    _runAutorun(run);
  }
}

/// 1:1: `observableValue(owner, initial)` / injected settable source.
class ObservableValue<T> implements IObservableLike {
  ObservableValue(this._value) : name = 'obs${++_obsCounter}';

  final String name;
  T _value;
  final List<void Function()> _listeners = <void Function()>[];

  @override
  T get() => _value;

  @override
  T read(dynamic reader) {
    final String storeId = reader is ReplayReader ? reader.store.id : 'none';
    readHook(storeId, name);
    return _value;
  }

  /// 1:1: `observable.set(value, transaction)`.
  void set(T value, [Object? tx]) {
    setHook(name, value, tx);
    _value = value;
    for (final void Function() listener in _listeners.toList()) {
      listener();
    }
    Derived.invalidateAll();
    _runAutoruns();
  }

  void listen(void Function() fn) => _listeners.add(fn);
}

/// 1:1: `derived(owner, computeFn)` — cached until a source observable is set.
class Derived<T> implements IObservableLike {
  factory Derived(T Function(dynamic reader) fn) {
    final Derived<T> value = Derived<T>._(fn);
    _allDeriveds.add(value as Derived<dynamic>);
    return value;
  }

  Derived._(this._fn) : name = 'derived${++_derivedCounter}';

  static final List<Derived<dynamic>> _allDeriveds = <Derived<dynamic>>[];

  final String name;
  final T Function(dynamic reader) _fn;
  T? _value;
  bool _valid = false;

  static void invalidateAll() {
    for (final Derived<dynamic> value in _allDeriveds) {
      value._valid = false;
    }
  }

  static void resetRegistry() => _allDeriveds.clear();

  T _compute(dynamic reader) {
    if (!_valid) {
      _value = _fn(reader);
      _valid = true;
    }
    return _value as T;
  }

  @override
  T get() => _compute(_getReader);

  @override
  T read(dynamic reader) => _compute(reader ?? _getReader);
}

/// 1:1: `derived(owner, computeFn)`.
Derived<T> derived<T>(dynamic owner, T Function(dynamic reader) fn) =>
    Derived<T>(fn);

class _Autorun {
  _Autorun(this.fn) : id = 'autorun${++_autorunCounter}';

  final void Function(dynamic reader) fn;
  final String id;
  ReplayStore? store;
}

final List<_Autorun> _autoruns = <_Autorun>[];

void _runAutorun(_Autorun run) {
  if (run.store != null) run.store!.dispose();
  final ReplayStore store = ReplayStore(run.id);
  run.store = store;
  _autorunRuns++;
  autorunRunHook(run.id);
  run.fn(ReplayReader(store));
}

/// 1:1: `autorun(fn)` — eager first run, re-run on every observable set.
Object autorun(void Function(dynamic reader) fn) {
  final _Autorun run = _Autorun(fn);
  _autoruns.add(run);
  _runAutorun(run);
  return ReplayDisposable('autorunDisposable:${run.id}');
}

/// 1:1: `transaction(fn)`.
Object? transaction(void Function(dynamic tx) fn) {
  final ReplayDisposable tx =
      ReplayDisposable('tx${++_txCounter}');
  transactionHook(tx.name);
  fn(tx);
  return tx;
}

/// 1:1: `mapObservableArrayCached(this, items, factory, getId)` with
/// `.recomputeInitiallyAndOnChange(store)`.
class MappedArray<T> implements IObservableLike {
  MappedArray(this.items, this.factory, this.getId)
      : name = 'mapped${++_mappedCounter}';

  final IObservableLike items;
  final dynamic Function(T item, DisposableStore store) factory;
  final Object? Function(T item) getId;
  final String name;

  List<dynamic> _items = <dynamic>[];
  final List<DisposableStore> _stores = <DisposableStore>[];

  @override
  List<dynamic> get() => List<dynamic>.from(_items);

  @override
  List<dynamic> read(dynamic reader) {
    final String storeId = reader is ReplayReader ? reader.store.id : 'none';
    readHook(storeId, name);
    return List<dynamic>.from(_items);
  }

  MappedArray<T> recomputeInitiallyAndOnChange(DisposableStore store) {
    mappedRegisterHook(name);
    store.add(NamedCarrier('mappedObservable:$name'));

    void recompute() {
      for (final DisposableStore s in _stores) {
        s.dispose();
      }
      _stores.clear();
      _items = <dynamic>[];
      final List<dynamic> arr =
          (items.get() as List<dynamic>?) ?? <dynamic>[];
      for (final dynamic item in arr) {
        final DisposableStore s =
            DisposableStore('mappedStore:$name');
        final dynamic created = factory(item as T, s);
        _items.add(created);
        _stores.add(s);
      }
    }

    recompute();
    (items as dynamic).listen(recompute);
    return this;
  }
}

/// 1:1: `mapObservableArrayCached(...)`.
MappedArray<T> mapObservableArrayCached<T>(
  dynamic owner,
  IObservableLike items,
  dynamic Function(T item, DisposableStore store) factory,
  Object? Function(T item) getId,
) =>
    MappedArray<T>(items, factory, getId);

// ---------------------------------------------------------------------------
// Event / lifecycle carriers.
// ---------------------------------------------------------------------------

/// 1:1: `Emitter<void>`.
class ReplayEmitter {
  ReplayEmitter() : name = 'emitter${++_emitterCounter}';

  final String name;
  final List<void Function(dynamic)> _listeners =
      <void Function(dynamic)>[];

  EventRegistration get event =>
      (void Function(dynamic) listener) {
        eventRegisterHook(name, _listeners.length);
        _listeners.add(listener);
        return ReplayDisposable('listener:$name');
      };

  void fire(dynamic value) {
    emitterFireHook(name, value);
    for (final void Function(dynamic) listener in _listeners.toList()) {
      listener(value);
    }
  }

  void dispose() => emitterDisposeHook(name);
}

/// 1:1: `Event.once`.
class EventCarrier {
  static EventRegistration once(EventRegistration event) {
    return (void Function(dynamic) listener) {
      bool fired = false;
      return event((dynamic value) {
        if (fired) return;
        fired = true;
        listener(value);
      });
    };
  }
}

/// 1:1: `IDisposable`.
abstract class IDisposableLike {
  void dispose();
}

/// 1:1: `toDisposable(fn)`.
Object toDisposable(void Function() fn) => toDisposableHook(fn);

/// 1:1: `DisposableStore`.
class DisposableStore {
  DisposableStore([String? id]) : id = id ?? 'store${++_storeCounter}';

  final String id;
  String get name => id;
  final List<dynamic> _items = <dynamic>[];
  bool isDisposed = false;

  dynamic add(dynamic disposable) {
    storeAddHook(id, disposable);
    _items.add(disposable);
    return disposable;
  }

  void clear() {
    for (final dynamic item in _items.reversed.toList()) {
      _disposeValue(item);
    }
    _items.clear();
  }

  void dispose() {
    if (isDisposed) return;
    isDisposed = true;
    clear();
  }
}

/// 1:1: `Disposable`.
abstract class Disposable implements IDisposableLike {
  Disposable() : name = 'disposable${++_disposableCounter}' {
    _store = DisposableStore();
  }

  String name;
  late final DisposableStore _store;

  DisposableStore get store => _store;

  /// 1:1: `this._register(x)`.
  dynamic register(dynamic value) {
    registerHook(value);
    _store.add(value);
    return value;
  }

  @override
  void dispose() => _store.dispose();
}

// ---------------------------------------------------------------------------
// 1:1 interfaces.
// ---------------------------------------------------------------------------

/// 1:1: `IVirtualizedItemBindingContext`.
abstract class IVirtualizedItemBindingContext {
  num get initialSize;

  void runWithScrollAnchor(
    num Function() getItemOffset,
    void Function(dynamic tx) update,
  );
}

/// 1:1: `IVirtualizedItemBinding<TItem>`.
abstract class IVirtualizedItemBinding<TItem> implements IDisposableLike {
  TItem get item;
  IObservableLike get size;
  IObservableLike get maxScroll;
  IObservableLike get shouldKeepAlive;
  EventRegistration get onDidDispose;

  void render(dynamic renderedRange, num scrollOffset, num width,
      dynamic renderedViewport);
  void hide();
}

/// 1:1: `IVirtualizedItemTemplate<TItem, TBinding>`.
abstract class IVirtualizedItemTemplate<TItem, TBinding>
    implements IDisposableLike {
  IObservableLike get currentBinding;

  TBinding bind(TItem item, IVirtualizedItemBindingContext context);
}

/// 1:1: `IVirtualizedItemDelegate<TItem, TBinding, TTemplate>`.
abstract class IVirtualizedItemDelegate<TItem, TBinding, TTemplate> {
  Object? getId(TItem item);
  String getTemplateId(TItem item);
  IObservableLike getUnboundSize(TItem item);
  TTemplate createTemplate(String templateId, dynamic context);

  void onDidBind(TBinding binding, dynamic tx) {}
  void onWillUnbind(TBinding binding, dynamic tx) {}
}

// ---------------------------------------------------------------------------
// 1:1: `VirtualizedItemBinding<TItem>`.
// ---------------------------------------------------------------------------
abstract class VirtualizedItemBinding<TItem> extends Disposable
    implements IVirtualizedItemBinding<TItem> {
  VirtualizedItemBinding(this.item) : super() {
    _onDidDispose = register(ReplayEmitter()) as ReplayEmitter;
    onDidDispose = _onDidDispose.event;
  }

  @override
  final TItem item;

  late final ReplayEmitter _onDidDispose;

  @override
  late final EventRegistration onDidDispose;

  @override
  IObservableLike get size;
  @override
  IObservableLike get maxScroll;
  @override
  IObservableLike get shouldKeepAlive;

  @override
  void render(dynamic renderedRange, num scrollOffset, num width,
      dynamic renderedViewport);

  @override
  void hide();

  @override
  void dispose() {
    if (_store.isDisposed) {
      return;
    }
    _onDidDispose.fire(null);
    super.dispose();
  }
}

// ---------------------------------------------------------------------------
// 1:1: `VirtualizedItemTemplate<TItem, TBinding>`.
// ---------------------------------------------------------------------------
abstract class VirtualizedItemTemplate<TItem, TBinding extends IVirtualizedItemBinding<TItem>>
    extends Disposable implements IVirtualizedItemTemplate<TItem, TBinding> {
  VirtualizedItemTemplate() : super() {
    _currentBinding = ObservableValue<dynamic>(null);
    currentBinding = _currentBinding;
    _bindingStore = register(DisposableStore()) as DisposableStore;
  }

  late final ObservableValue<dynamic> _currentBinding;

  @override
  late final IObservableLike currentBinding;

  late final DisposableStore _bindingStore;

  @override
  TBinding bind(TItem item, IVirtualizedItemBindingContext context) {
    if (_currentBinding.get() != null) {
      throw BugIndicatingError(
          'Cannot rebind a virtualized template before disposing its current binding');
    }
    final TBinding binding = createBinding(item, context);
    _bindingStore.clear();
    _bindingStore.add(EventCarrier.once(binding.onDidDispose)((dynamic _) {
      if (_currentBinding.get() != binding) {
        throw BugIndicatingError(
            'Disposed binding does not own its virtualized template');
      }
      _bindingStore.clear();
      _currentBinding.set(null, null);
    }));
    _currentBinding.set(binding, null);
    return binding;
  }

  TBinding createBinding(TItem item, IVirtualizedItemBindingContext context);

  @override
  void dispose() {
    (currentBinding.get() as dynamic)?.dispose();
    super.dispose();
  }
}

// ---------------------------------------------------------------------------
// 1:1: `VirtualizedItemManager<TItem, TBinding, TTemplate>`.
// ---------------------------------------------------------------------------
class VirtualizedItemManager<
        TItem,
        TBinding extends IVirtualizedItemBinding<TItem>,
        TTemplate extends IVirtualizedItemTemplate<TItem, TBinding>>
    extends Disposable {
  VirtualizedItemManager(
    this._items,
    this._context,
    this._delegate,
  ) : super() {
    virtualizedItems = mapObservableArrayCached<dynamic>(
      this,
      _items,
      (dynamic item, DisposableStore store) => store.add(
          ManagedVirtualizedItem<TItem, TBinding, TTemplate>(
              item as TItem, this, _delegate)),
      (dynamic item) => _delegate.getId(item as TItem),
    ).recomputeInitiallyAndOnChange(store);
    register(toDisposable(() {
      for (final VirtualizedTemplatePool<TItem, TBinding, TTemplate> pool
          in _pools.values) {
        pool.dispose();
      }
      _pools.clear();
    }));
  }

  final IObservableLike _items;
  final dynamic _context;
  final IVirtualizedItemDelegate<TItem, TBinding, TTemplate> _delegate;

  final Map<String, VirtualizedTemplatePool<TItem, TBinding, TTemplate>> _pools =
      <String, VirtualizedTemplatePool<TItem, TBinding, TTemplate>>{};

  late final IObservableLike virtualizedItems;

  /// 1:1: `acquire(item)`.
  ReplayReference<TTemplate> acquire(TItem item) {
    final String templateId = _delegate.getTemplateId(item);
    VirtualizedTemplatePool<TItem, TBinding, TTemplate>? pool =
        _pools[templateId];
    if (pool == null) {
      pool = VirtualizedTemplatePool<TItem, TBinding, TTemplate>(
          () => _delegate.createTemplate(templateId, _context));
      _pools[templateId] = pool;
    }
    return pool.acquire();
  }
}

// ---------------------------------------------------------------------------
// 1:1: `ManagedVirtualizedItem<TItem, TBinding, TTemplate>`.
// ---------------------------------------------------------------------------
class ManagedVirtualizedItem<
        TItem,
        TBinding extends IVirtualizedItemBinding<TItem>,
        TTemplate extends IVirtualizedItemTemplate<TItem, TBinding>>
    extends Disposable {
  ManagedVirtualizedItem(this.item, this._manager, this._delegate) : super() {
    _templateReference = ObservableValue<dynamic>(null);
    _isHidden = ObservableValue<bool>(false);
    _didRenderFail = false;
    template = derived(this, (dynamic reader) =>
        (_templateReference.read(reader) as dynamic)?.object);
    binding = derived(this, (dynamic reader) =>
        (template.read(reader) as dynamic)?.currentBinding.read(reader));
    final IObservableLike unboundSize = _delegate.getUnboundSize(item);
    size = derived(this, (dynamic reader) =>
        (binding.read(reader) as dynamic)?.size.read(reader) ??
        unboundSize.read(reader));
    maxScroll = derived(this, (dynamic reader) =>
        (binding.read(reader) as dynamic)?.maxScroll.read(reader) ??
        <String, dynamic>{'maxScroll': 0});
    register(autorun((dynamic reader) {
      final dynamic currentBinding = binding.read(reader);
      if (currentBinding == null ||
          !_isHidden.read(reader) ||
          (currentBinding.shouldKeepAlive.read(reader) as bool)) {
        return;
      }
      _clearBinding();
    }));
  }

  final TItem item;
  final VirtualizedItemManager<TItem, TBinding, TTemplate> _manager;
  final IVirtualizedItemDelegate<TItem, TBinding, TTemplate> _delegate;

  late final ObservableValue<dynamic> _templateReference;
  late final ObservableValue<bool> _isHidden;
  dynamic _lastRender;
  bool _didRenderFail = false;

  late final IObservableLike template;
  late final IObservableLike binding;
  late final IObservableLike size;
  late final IObservableLike maxScroll;

  /// 1:1: `render(renderedRange, scrollOffset, width, renderedViewport, context?)`.
  void render(
    dynamic renderedRange,
    num scrollOffset,
    num width,
    dynamic renderedViewport, [
    dynamic context,
  ]) {
    _lastRender = <dynamic>[
      renderedRange,
      scrollOffset,
      width,
      renderedViewport,
      context,
    ];
    _isHidden.set(false, null);
    if (_didRenderFail) {
      return;
    }
    try {
      _render(renderedRange, scrollOffset, width, renderedViewport, context);
    } catch (error) {
      _didRenderFail = true;
      onUnexpectedError(error);
    }
  }

  void _render(
    dynamic renderedRange,
    num scrollOffset,
    num width,
    dynamic renderedViewport,
    dynamic context,
  ) {
    dynamic currentBinding = binding.get();
    if (currentBinding == null) {
      final ReplayReference<TTemplate> templateReference =
          _manager.acquire(item);
      final TTemplate templateObject = templateReference.object;
      if ((templateObject as dynamic).currentBinding.get() != null) {
        templateReference.dispose();
        throw BugIndicatingError(
            'Virtualized template pool returned a bound template');
      }
      TBinding? newBinding;
      try {
        newBinding = (templateObject as dynamic).bind(item,
            _BindingContext(
              size.get() as num,
              (dynamic Function() getItemOffset, void Function(dynamic tx) update) {
                if (context == null) {
                  throw BugIndicatingError(
                      'Cannot preserve a virtualized item scroll anchor without a render context');
                }
                (context as dynamic).runWithScrollAnchor(getItemOffset, update);
              },
            )) as TBinding;
        if (newBinding.item != item ||
            (templateObject as dynamic).currentBinding.get() != newBinding) {
          throw BugIndicatingError(
              'Virtualized template returned a binding for a different item');
        }
        final TBinding validatedBinding = newBinding;
        transaction((dynamic tx) {
          _delegate.onDidBind(validatedBinding, tx);
          _templateReference.set(templateReference, tx);
        });
      } catch (error) {
        (((templateObject as dynamic).currentBinding.get() ?? newBinding)
                as dynamic)
            ?.dispose();
        templateReference.dispose();
        rethrow;
      }
      currentBinding = newBinding;
    }
    (currentBinding as dynamic)
        .render(renderedRange, scrollOffset, width, renderedViewport);
  }

  /// 1:1: `hide()`.
  void hide() {
    _isHidden.set(true, null);
    (binding.get() as dynamic)?.hide();
  }

  /// 1:1: `rebind()`.
  void rebind() {
    if (binding.get() == null || _lastRender == null) {
      return;
    }
    final List<dynamic> lastRender = _lastRender as List<dynamic>;
    _clearBinding();
    _didRenderFail = false;
    render(
      lastRender[0],
      lastRender[1] as num,
      lastRender[2] as num,
      lastRender[3],
      lastRender[4],
    );
  }

  /// 1:1: `_clearBinding()`.
  void _clearBinding() {
    final ReplayReference<TTemplate>? templateReference =
        _templateReference.get() as ReplayReference<TTemplate>?;
    final dynamic currentBinding =
        templateReference?.object != null
            ? (templateReference!.object as dynamic).currentBinding.get()
            : null;
    if (templateReference == null || currentBinding == null) {
      return;
    }
    transaction((dynamic tx) {
      _delegate.onWillUnbind(currentBinding as TBinding, tx);
    });
    (currentBinding as dynamic).hide();
    (currentBinding as dynamic).dispose();
    if ((templateReference.object as dynamic).currentBinding.get() != null) {
      throw BugIndicatingError(
          'Virtualized binding did not release its template when disposed');
    }
    transaction((dynamic tx) {
      _templateReference.set(null, tx);
    });
    templateReference.dispose();
  }

  @override
  void dispose() {
    _clearBinding();
    super.dispose();
  }
}

/// 1:1: `IVirtualizedItemBindingContext` carrier handed to `template.bind`.
class _BindingContext implements IVirtualizedItemBindingContext {
  _BindingContext(this.initialSize, this._run);

  @override
  final num initialSize;

  final void Function(
    num Function() getItemOffset,
    void Function(dynamic tx) update,
  ) _run;

  @override
  void runWithScrollAnchor(
    num Function() getItemOffset,
    void Function(dynamic tx) update,
  ) => _run(getItemOffset, update);
}

// ---------------------------------------------------------------------------
// 1:1: `VirtualizedTemplatePool<TItem, TBinding, TTemplate>`.
// ---------------------------------------------------------------------------
class VirtualizedTemplatePool<
    TItem,
    TBinding extends IVirtualizedItemBinding<TItem>,
    TTemplate extends IVirtualizedItemTemplate<TItem, TBinding>> {
  VirtualizedTemplatePool(this._create);

  final TTemplate Function() _create;
  final Set<TTemplate> _unused = <TTemplate>{};
  final Set<TTemplate> _used = <TTemplate>{};

  /// 1:1: `acquire()`.
  ReplayReference<TTemplate> acquire() {
    final TTemplate template =
        _unused.isEmpty ? _create() : _unused.first;
    _unused.remove(template);
    if ((template as dynamic).currentBinding.get() != null) {
      throw BugIndicatingError('Cannot acquire a bound virtualized template');
    }
    _used.add(template);
    bool disposed = false;
    return ReplayReference<TTemplate>(template, () {
      if (disposed) {
        return;
      }
      disposed = true;
      if ((template as dynamic).currentBinding.get() != null) {
        throw BugIndicatingError(
            'Cannot pool a virtualized template with a current binding');
      }
      _used.remove(template);
      if (_unused.length >= 5) {
        (template as dynamic).dispose();
      } else {
        _unused.add(template);
      }
    });
  }

  /// 1:1: `dispose()`.
  void dispose() {
    for (final TTemplate template in _used.toList()) {
      (template as dynamic).dispose();
    }
    for (final TTemplate template in _unused.toList()) {
      (template as dynamic).dispose();
    }
    _used.clear();
    _unused.clear();
  }
}
