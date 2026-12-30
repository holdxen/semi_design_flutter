/// 1:1 port of upstream `Delayer<T>` — the trailing-debounce scheduler the
/// sticky-scroll model provider owns.
///
/// Upstream source: `src/vs/base/common/async.ts:422-492` (VS Code `bfbf12b35b9`,
/// v1.148.0), with the two `IScheduledLater` factories it is built from
/// (`async.ts:369-382` `timeoutDeferred`, `async.ts:384-397` `microtaskDeferred`).
///
/// ```ts
/// export class Delayer<T> implements IDisposable {
///   constructor(public defaultDelay: number | typeof MicrotaskDelay) { ... }
///   trigger(task: ITask<T | Promise<T>>, delay = this.defaultDelay): Promise<T> { ... }
///   isTriggered(): boolean { return !!this.deferred?.isTriggered(); }
///   cancel(): void { this.cancelTimeout(); this.task = null;
///     if (this.completionPromise) { this.doReject?.(new CancellationError());
///       this.completionPromise = null; } }
///   dispose(): void { this.cancel(); }
/// }
/// ```
///
/// Behaviour preserved exactly (each pinned to its upstream line in the
/// members below):
///
///  * `trigger` is a **trailing** debounce: the task runs `delay` ms after the
///    *last* `trigger` (`async.ts:438-468`), never once per call;
///  * a second `trigger` before the delay elapses only replaces `task` and
///    re-arms the timer — one execution, with the **latest** task, and every
///    caller of either `trigger` gets the same completion future, so all of
///    them observe the latest task's value (`async.ts:442-467`);
///  * `cancel()` drops the pending task and rejects the outstanding future
///    with `CancellationError` (`async.ts:474-482`); `dispose()` is exactly
///    `cancel()` (`async.ts:489-491`);
///  * a task that throws (or rejects) makes the returned future fail with that
///    error, because the completion future *is* `task()`'s result
///    (`async.ts:443-456`);
///  * `delay === MicrotaskDelay` schedules a microtask instead of a timeout
///    (`async.ts:465`), exposed here as [Delayer.microtaskDelay].
///
/// The port's consumer is `SemiCodeEditor`'s sticky model refresh: upstream
/// `stickyScrollModelProvider.ts:49` owns
///
/// ```ts
/// private _updateScheduler: Delayer<StickyModel | null> =
///     this._register(new Delayer<StickyModel | null>(300));
/// ```
///
/// cancelled at `stickyScrollModelProvider.ts:93` (inside `update()`, through
/// `_updateOperation`'s dispose hook) and disposed with the provider at
/// `stickyScrollModelProvider.ts:73-78`.
library;

import 'dart:async';

import '../language/language_features.dart' show CancellationError;
import 'disposable_store.dart' show DisposableLike;

/// Upstream `ITask<T>` (`async.ts:196-198`): a zero-argument producer.
typedef DelayerTask<T> = FutureOr<T> Function();

/// Upstream `IScheduledLater` (`async.ts:365-367`): a scheduled callback that
/// knows whether it is still armed and can drop itself.
class _ScheduledLater {
  _ScheduledLater({required this.isTriggered, required this.dispose});

  final bool Function() isTriggered;
  final void Function() dispose;
}

/// Upstream `timeoutDeferred(timeout, fn)` (`async.ts:369-382`).
///
/// `isTriggered()` stays `true` until the timeout actually fires (or the
/// deferred is disposed); `dispose()` clears the timer *and* flips the flag,
/// so a disposed deferred never calls `fn`.
_ScheduledLater _timeoutDeferred(int timeout, void Function() fn) {
  bool scheduled = true;
  final Timer timer = Timer(Duration(milliseconds: timeout), () {
    scheduled = false;
    fn();
  });
  return _ScheduledLater(
    isTriggered: () => scheduled,
    dispose: () {
      timer.cancel();
      scheduled = false;
    },
  );
}

/// Upstream `microtaskDeferred(fn)` (`async.ts:384-397`).
///
/// Unlike `_timeoutDeferred` the microtask cannot be unscheduled, so
/// `dispose()` only clears the flag and the queued microtask becomes a no-op.
_ScheduledLater _microtaskDeferred(void Function() fn) {
  bool scheduled = true;
  scheduleMicrotask(() {
    if (scheduled) {
      scheduled = false;
      fn();
    }
  });
  return _ScheduledLater(
    isTriggered: () => scheduled,
    dispose: () {
      scheduled = false;
    },
  );
}

/// Upstream `Delayer<T>` (`async.ts:422-492`).
///
/// ```dart
/// final Delayer<String> delayer = Delayer<String>(300);
/// final Future<String> first = delayer.trigger(() => 'a');
/// final Future<String> second = delayer.trigger(() => 'b'); // replaces 'a'
/// // ~300 ms later both futures resolve with 'b', exactly once.
/// ```
class Delayer<T> implements DisposableLike {
  Delayer(this.defaultDelay);

  /// Upstream `defaultDelay: number | typeof MicrotaskDelay` — a delay in
  /// milliseconds (`async.ts:430`) or [microtaskDelay].
  final Object defaultDelay;

  /// Upstream `MicrotaskDelay` (a `Symbol` from `base/common/symbols.ts`,
  /// compared at `async.ts:465`): pass it as a delay to fire on the next
  /// microtask instead of after a timeout.
  static const Object microtaskDelay = Object();

  /// Upstream `deferred: IScheduledLater | null` (`async.ts:424`).
  _ScheduledLater? _deferred;

  /// Upstream `completionPromise: Promise<any> | null` (`async.ts:425`).
  ///
  /// Held as the outer `Future<T>` returned by [trigger]; the inner
  /// completer below is the promise `doResolve` / `doReject` act on.
  Future<T>? _completion;

  /// The inner promise (`async.ts:426-427`): completing it runs the task.
  Completer<void>? _deferredCompleter;

  /// Upstream `task: ITask<T | Promise<T>> | null` (`async.ts:428`).
  DelayerTask<T>? _task;

  /// Upstream `trigger(task, delay = this.defaultDelay)` (`async.ts:438-468`).
  ///
  /// Returns the completion future. On the first `trigger` of a burst that
  /// future is built as `promise.then(() => task())`, so it settles with the
  /// *latest* task's value (`async.ts:443-456`); later `trigger`s of the same
  /// burst reuse it (`async.ts:442`) and only swap `_task` and re-arm the
  /// timer (`async.ts:439-440,465`).
  Future<T> trigger(DelayerTask<T> task, [Object? delay]) {
    // `this.task = task; this.cancelTimeout();` (`async.ts:439-440`).
    _task = task;
    _cancelTimeout();

    if (_completion == null) {
      // `new Promise((resolve, reject) => { this.doResolve = resolve;
      // this.doReject = reject; }).then(() => {...})` (`async.ts:443-456`).
      final Completer<void> deferredCompleter = Completer<void>();
      final Future<T> completion = deferredCompleter.future.then((_) {
        if (!identical(_deferredCompleter, deferredCompleter)) {
          // `async.ts:447-450`: "canceled after the delay elapsed, possibly
          // followed by a new trigger" — the captured promise is no longer the
          // live one, so the queued run is discarded as a cancellation.
          throw const CancellationError();
        }
        // `async.ts:451-455`: clear the burst, hand the latest task over and
        // run it; its result (or throw) *is* this future's result.
        _completion = null;
        _deferredCompleter = null;
        final DelayerTask<T> run = _task!;
        _task = null;
        return run();
      });
      _deferredCompleter = deferredCompleter;
      _completion = completion;
    }

    // `this.deferred = delay === MicrotaskDelay ? microtaskDeferred(fn) :
    // timeoutDeferred(delay, fn)` with `fn = () => { this.deferred = null;
    // this.doResolve?.(null); }` (`async.ts:460-465`).
    final Object effectiveDelay = delay ?? defaultDelay;
    _deferred = identical(effectiveDelay, microtaskDelay)
        ? _microtaskDeferred(_fire)
        : _timeoutDeferred(effectiveDelay as int, _fire);
    return _completion!;
  }

  /// The upstream `fn` (`async.ts:460-463`): drop the fired deferred and
  /// resolve the inner promise, which runs the task in a microtask.
  void _fire() {
    _deferred = null;
    final Completer<void>? completer = _deferredCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  /// Upstream `isTriggered(): boolean` (`async.ts:470-472`).
  bool isTriggered() => _deferred?.isTriggered() ?? false;

  /// Upstream `cancel()` (`async.ts:474-482`): drop the pending delay, forget
  /// the queued task and reject the outstanding completion future with
  /// `CancellationError` so no caller waits forever.
  void cancel() {
    _cancelTimeout();
    _task = null;
    final Future<T>? completion = _completion;
    if (completion != null) {
      _completion = null;
      final Completer<void>? completer = _deferredCompleter;
      _deferredCompleter = null;
      if (completer != null && !completer.isCompleted) {
        completer.completeError(const CancellationError());
      }
    }
  }

  /// Upstream `private cancelTimeout()` (`async.ts:484-487`):
  /// `this.deferred?.dispose(); this.deferred = null;`.
  void _cancelTimeout() {
    _deferred?.dispose();
    _deferred = null;
  }

  /// Upstream `dispose(): void { this.cancel(); }` (`async.ts:489-491`).
  @override
  void dispose() => cancel();
}
