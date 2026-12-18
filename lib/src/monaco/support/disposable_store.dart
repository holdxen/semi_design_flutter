/// 1:1 port of upstream `Disposable` / `DisposableStore`.
///
/// Upstream source: `monaco-lsp-client/src/utils.ts` (HEAD `85549d05`):
///
/// ```ts
/// export interface IDisposable { dispose(): void; }
///
/// export class Disposable implements IDisposable {
///     static None = Object.freeze<IDisposable>({ dispose() { } });
///     private _store = new DisposableStore();
///     protected _register<T extends IDisposable>(t: T): T { ... }
/// }
///
/// export class DisposableStore implements IDisposable {
///     static DISABLE_DISPOSED_WARNING = false;
///     ...
/// }
/// ```
///
/// Behaviour that the Dart port preserves exactly (verified field-by-field against
/// upstream at runtime — see `test/monaco/diff/reference/audit-support/`):
///
/// * `add` keeps insertion order (upstream `Set`), and adds the **same instance**
///   only once;
/// * `dispose` disposes registered items in insertion order, then clears, and is
///   idempotent (a second `dispose` is a no-op);
/// * `clear` releases items but keeps the store usable — it does not mark the
///   store as disposed (upstream `_isDisposed` stays `false`), so `add` after
///   `clear` still registers;
/// * `add` on an **already disposed** store only emits a warning (upstream
///   `console.warn`) and does not register — the added object leaks, matching
///   upstream. Dart has no `console`, so [disposableStoreWarn] is a replaceable
///   hook; when it is not set the warning is dropped (never thrown), which is
///   the closest non-throwing analogue;
/// * registering the store on itself throws `'Cannot register a disposable on
///   itself!'` (upstream `Error`);
/// * `Disposable._register` throws the same message when the disposable is the
///   instance itself.
library;

/// Upstream `IDisposable`.
abstract class DisposableLike {
  void dispose();
}

/// Upstream `DisposableStore.DISABLE_DISPOSED_WARNING` hook.
///
/// Upstream `console.warn`s when something is added to an already disposed
/// store. Dart has no global console that a library should write to, so the host
/// (or a test) may install a sink here. Leaving it `null` silently drops the
/// warning — behaviour remains non-throwing, like upstream.
void Function(String message)? disposableStoreWarn;

/// Upstream `DisposableStore`.
///
/// ```dart
/// final store = DisposableStore();
/// store.add(listener);
/// store.dispose(); // disposes everything, idempotent
/// ```
class DisposableStore implements DisposableLike {
  DisposableStore();

  /// Upstream `DisposableStore.DISABLE_DISPOSED_WARNING` (default `false`).
  ///
  /// When `true`, adding to an already disposed store does not warn (and the
  /// added disposable is still dropped, matching upstream).
  static bool disableDisposedWarning = false;

  /// Upstream `_toDispose`: a `Set` so the same instance is registered once and
  /// iteration keeps insertion order.
  final Set<DisposableLike> _toDispose = <DisposableLike>{};
  bool _isDisposed = false;

  /// Whether [dispose] has been called. Upstream `_isDisposed`.
  ///
  /// Not part of upstream's public surface; exposed for tests and diagnostics.
  bool get isDisposed => _isDisposed;

  /// Number of currently registered disposables. Upstream `_toDispose.size`.
  ///
  /// Not part of upstream's public surface; exposed for tests and diagnostics.
  int get size => _toDispose.length;

  /// Upstream `dispose()`: no-op when already disposed, otherwise dispose
  /// registered items (insertion order) and clear.
  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    clear();
  }

  /// Upstream `clear()`: dispose registered items without marking the store
  /// disposed. Items added before are released even when one of them throws
  /// (upstream `try/finally { this._toDispose.clear(); }`).
  void clear() {
    if (_toDispose.isEmpty) return;
    try {
      for (final DisposableLike item in _toDispose.toList(growable: false)) {
        item.dispose();
      }
    } finally {
      _toDispose.clear();
    }
  }

  /// Upstream `add(t)`: registers [t] and returns it for chaining.
  ///
  /// * `null` is not modelled (Dart is null-safe); upstream's `if (!t) return t`
  ///   has no reachable equivalent.
  /// * Throws `StateError('Cannot register a disposable on itself!')` when
  ///   [t] is this store.
  /// * After [dispose], warns through [disposableStoreWarn] unless
  ///   [disableDisposedWarning] and **does not register** [t] (it leaks), which
  ///   mirrors upstream.
  T add<T extends DisposableLike>(T t) {
    if (identical(t, this)) {
      throw StateError('Cannot register a disposable on itself!');
    }
    if (_isDisposed) {
      if (!disableDisposedWarning) {
        disposableStoreWarn?.call(
          // 上游 `console.warn(new Error(...))` 打印的是 `Error: <message>`。
          // Dart 没有 console，所以由这里补上前缀，使宿主/测试看到的文本与上游
          // 运行时逐字一致（见 test/monaco/diff/reference/audit-support/）。
          'Error: Trying to add a disposable to a DisposableStore that has '
          'already been disposed of. The added object will be leaked!',
        );
      }
    } else {
      _toDispose.add(t);
    }
    return t;
  }
}

/// Upstream `Disposable`: a base class owning one [DisposableStore].
///
/// Subclasses register children with [register] (upstream
/// `protected _register`); [dispose] releases them, idempotently.
class Disposable implements DisposableLike {
  Disposable();

  /// Upstream `Disposable.None`: a frozen, no-op disposable.
  static final DisposableLike none = _NoneDisposable();

  final DisposableStore _store = DisposableStore();

  @override
  void dispose() {
    _store.dispose();
  }

  /// Upstream `protected _register(t)`: registers [t] on this instance's store
  /// and returns it.
  ///
  /// Throws `StateError('Cannot register a disposable on itself!')` when [t]
  /// is this instance.
  ///
  /// Dart has no `protected`, so this is public with the upstream contract in
  /// its name: call it from the owner instance only. (Making it private would
  /// prevent cross-library subclassing, which upstream supports.)
  T register<T extends DisposableLike>(T t) {
    if (identical(t, this)) {
      throw StateError('Cannot register a disposable on itself!');
    }
    return _store.add(t);
  }
}

final class _NoneDisposable implements DisposableLike {
  @override
  void dispose() {}
}
