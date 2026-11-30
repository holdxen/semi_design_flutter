// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/common/observable_internal/index.ts (1:1).
// This is the observable implementation facade: a single re-export surface.
// Each `show` list mirrors one TS `export { ... } from '...'` statement, so
// the exact public names (58 in observable.ts) are preserved. Module-load side
// effects from index.ts (logger/graph registration) are already performed by
// the individual ported modules via idempotent guards.
// ---------------------------------------------------------------------------

export './base.dart'
    show
        IObservable,
        IObservableWithChange,
        IObserver,
        IReader,
        ISettable,
        IReaderWithStore,
        ISettableObservable,
        ITransaction;
export 'observables/observable_value_opts.dart' show observableValueOpts;
export './reactions/autorun.dart'
    show
        autorun,
        autorunDelta,
        autorunHandleChanges,
        autorunOpts,
        autorunWithStore,
        autorunWithStoreHandleChanges,
        autorunIterableDelta,
        autorunPerKeyedItem,
        autorunSelfDisposable,
        registerAutorunSelfDisposable;
export 'observables/observable_value.dart'
    show disposableObservableValue, observableValue;
export './observables/derived.dart'
    show
        derived,
        derivedDisposable,
        derivedHandleChanges,
        derivedOpts,
        derivedWithSetter,
        derivedWithStore;
export 'observables/derived_impl.dart' show IDerivedReader;
export './utils/promise.dart'
    show
        ObservableLazy,
        ObservableLazyPromise,
        ObservablePromise,
        ObservableResolvedPromise,
        PromiseResult;
export 'utils/utils_cancellation.dart'
    show derivedWithCancellationToken, waitForState;
export './utils/utils.dart'
    show
        debouncedObservable,
        debouncedObservable2,
        derivedObservableWithCache,
        derivedObservableWithWritableCache,
        keepObserved,
        mapObservableArrayCached,
        observableFromPromise,
        recomputeInitiallyAndOnChange,
        signalFromObservable,
        throttledObservable,
        wasEventTriggeredRecently,
        isObservable;
export 'debug_name.dart' show DebugOwner;
export 'change_tracker.dart'
    show IChangeContext, IChangeTracker, recordChanges, recordChangesLazy;
export 'observables/const_observable.dart' show constObservable;
export 'observables/observable_signal.dart'
    show IObservableSignal, observableSignal;
export 'observables/observable_from_event.dart'
    show observableFromEventOpts, observableFromEvent;
export 'observables/observable_signal_from_event.dart'
    show observableSignalFromEvent;
export './transaction.dart'
    show
        asyncTransaction,
        globalTransaction,
        subtransaction,
        transaction,
        TransactionImpl;
export 'utils/value_with_change_event.dart'
    show observableFromValueWithChangeEvent, ValueWithChangeEventFromObservable;
export 'utils/run_on_change.dart'
    show
        runOnChange,
        runOnChangeWithCancellationToken,
        runOnChangeWithStore,
        RemoveUndefined;
export './experimental/utils.dart'
    show derivedConstOnceDefined, latestChangedValue;
export './set.dart' show ObservableSet;
export './map.dart' show ObservableMap;
export 'debug_location.dart' show DebugLocation;
