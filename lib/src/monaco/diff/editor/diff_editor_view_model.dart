// Port of VSCode `src/vs/editor/browser/widget/diffEditor/diffEditorViewModel.ts`
// (`bfbf12b35b9`), scoped to the async diff computation the facade exposes.
//
// Upstream `DiffEditorViewModel` owns the `IDocumentDiffProvider`, listens to
// both models' content changes through a 200 ms `RunOnceScheduler`, computes the
// diff asynchronously, publishes `diff` / `isDiffUpToDate` and is recreated by
// `DiffEditorWidget.setModel`:
//
// ```ts
// this._register(autorun(async (reader) => {
//   // So that they get recomputed when these settings change
//   this._options.hideUnchangedRegionsMinimumLineCount.read(reader);
//   this._options.hideUnchangedRegionsContextLineCount.read(reader);
//   debouncer.cancel();
//   contentChangedSignal.read(reader);
//   const documentDiffProvider = this._diffProvider.read(reader);
//   documentDiffProvider.onChangeSignal.read(reader);
//   this._isDiffUpToDate.set(false, undefined);
//   let result = await documentDiffProvider.diffProvider.computeDiff(
//     model.original, model.modified, {
//       ignoreTrimWhitespace: this._options.ignoreTrimWhitespace.read(reader),
//       maxComputationTimeMs: this._options.maxComputationTimeMs.read(reader),
//       computeMoves: this._options.showMoves.read(reader),
//     }, this._cancellationTokenSource.token).catch(rejectIfNotCanceled);
//   ...
//   transaction(tx => {
//     this._lastDiff = result;
//     this._diff.set(DiffState.fromDiffResult(result), tx);
//     this._isDiffUpToDate.set(true, tx);
//   });
// }));
// ```
//
// The port reproduces that with a `Timer` debouncer (configurable so tests can
// run with `Duration.zero`) and a `Completer`-based `waitForDiff`
// (`waitForState(this.isDiffUpToDate, s => s, ...)` upstream). Deviations:
//
//   * the port commits the whole provider result instead of applying the
//     incremental `applyOriginalEdits` / `applyModifiedEdits` fast paths — the
//     provider computation is synchronous anyway, so the incremental path only
//     saved worker round trips;
//   * unchanged-region discovery (`UnchangedRegion.fromDiffs`,
//     `serializeState` / `restoreSerializedState`, moved-text tracking) stays in
//     the port's render model (`diff_view_model.dart` / `SemiDiffEditor`), which
//     recomputes from the documents the same way.
import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier, Listenable;

import '../../language/language_features.dart' show CancellationTokenSource;
import '../../textbuffer/document.dart' show DocumentContentChangedEvent;
import '../document_diff_provider.dart'
    show
        DocumentDiff,
        DiffTextModel,
        IDocumentDiffProvider,
        IDocumentDiffProviderOptions;
import '../lines_diff_computer.dart' show MovedText;
import '../range_mapping.dart' show DetailedLineRangeMapping;
import 'diff_editor_options.dart' show DiffEditorOptions;

/// Port of upstream `IDiffEditorModel`: the pair of text models the view model
/// diffs (`{ original: ITextModel; modified: ITextModel }`).
class DiffEditorModel {
  const DiffEditorModel({required this.original, required this.modified});

  final DiffTextModel original;
  final DiffTextModel modified;
}

/// Port of upstream `DiffState` (the committed diff result the widget reads).
class DiffState {
  const DiffState({
    required this.mappings,
    required this.movedTexts,
    required this.identical,
    required this.quitEarly,
  });

  /// Upstream `DiffState.mappings`; the port's facade only needs the line range
  /// mappings (`mappings.map(m => m.lineRangeMapping)` upstream).
  final List<DetailedLineRangeMapping> mappings;

  /// Upstream `DiffState.movedTexts`.
  final List<MovedText> movedTexts;

  /// `IDocumentDiff.identical` (byte-wise identity, not "no changes").
  final bool identical;

  /// `IDocumentDiff.quitEarly` (the diff computer hit `maxComputationTime`).
  final bool quitEarly;

  /// `mappings.map(m => m.lineRangeMapping)` — the modern change list.
  List<DetailedLineRangeMapping> get changes => mappings;

  /// 1:1: `DiffState.fromDiffResult(result)`.
  factory DiffState.fromDiffResult(DocumentDiff result) => DiffState(
    mappings: result.changes,
    movedTexts: result.moves,
    identical: result.identical,
    quitEarly: result.quitEarly,
  );

  @override
  String toString() =>
      'DiffState(mappings: ${mappings.length}, moves: ${movedTexts.length}, '
      'identical: $identical, quitEarly: $quitEarly)';
}

/// The async diff model behind a `MonacoDiffEditor`.
///
/// 1:1: `DiffEditorViewModel`. Owns the provider and the two models, recomputes
/// after content changes (debounced) and after relevant option changes, and
/// publishes:
///
///   * [isDiffUpToDate] — `_isDiffUpToDate`;
///   * [diff] — `_diff` (`DiffState.fromDiffResult(result)`);
///   * [onDidUpdateDiff] — the observable `diff` the widget turns into
///     `onDidUpdateDiff` (`Event.fromObservableLight(this._diffValue)`);
///   * [waitForDiff] — `waitForState(this.isDiffUpToDate, s => s, ...)`.
class DiffEditorViewModel {
  DiffEditorViewModel({
    required this.model,
    required IDocumentDiffProvider diffProvider,
    required DiffEditorOptions options,
    bool? computeMoves,
    Duration debounce = Duration.zero,
  }) : _diffProvider = diffProvider,
       _options = options,
       _computeMoves =
           computeMoves ?? (options.experimental.showMoves && options.renderSideBySide),
       _debounce = debounce {
    model.original.document.addContentListener(_handleContentChanged);
    model.modified.document.addContentListener(_handleContentChanged);
    _diffProvider.onDidChange.addListener(_handleProviderChanged);
    // Upstream's autorun computes once at construction (the `autorun` body runs
    // immediately); the initial computation is not debounced.
    _schedule(immediate: true);
  }

  /// Upstream `public readonly model: IDiffEditorModel`.
  final DiffEditorModel model;

  final IDocumentDiffProvider _diffProvider;

  /// Upstream `private readonly _options: DiffEditorOptions`.
  DiffEditorOptions _options;

  /// `computeMoves`: upstream `this._options.showMoves.read(reader)`
  /// (`experimental.showMoves && renderSideBySide`).
  bool _computeMoves;

  /// The `RunOnceScheduler(() => contentChangedSignal.trigger(...), 200)`
  /// debounce. Upstream hard-codes 200 ms; the port's default is
  /// `Duration.zero` (one microtask coalescing) because the provider is synchronous
  /// and needs no timer — see `MonacoDiffEditor.diffDebounce`.
  final Duration _debounce;

  /// `private readonly _diff = observableValue<DiffState | undefined>`.
  DiffState? _diff;

  /// `private _lastDiff: IDocumentDiff | undefined`.
  DocumentDiff? _lastDiff;

  /// `private readonly _isDiffUpToDate = observableValue<boolean>(this, false)`.
  bool _isDiffUpToDate = false;

  /// The `waitForState` waiter for `isDiffUpToDate == true`; recreated when the
  /// diff becomes stale, completed when a computation commits.
  Completer<void>? _upToDate;

  /// The `contentChangedSignal` debouncer.
  Timer? _debounceTimer;

  /// `private readonly _cancellationTokenSource = new CancellationTokenSource()`.
  CancellationTokenSource? _cancellationTokenSource;

  /// Guards against stale commits: a computation started before a newer
  /// schedule is ignored (`rejectIfNotCanceled` + the token upstream).
  int _generation = 0;

  /// Coalesces immediate schedules into one microtask computation.
  bool _computeScheduled = false;

  /// The last provider failure, reported through [waitForDiff] (upstream
  /// rethrows it into the autorun, which reports it as an unexpected error).
  Object? _lastError;
  StackTrace? _lastStackTrace;

  bool _disposed = false;

  final _EmitNotifier _onDidUpdateDiff = _EmitNotifier();

  /// `diff` observable: fired whenever a new `DiffState` is committed.
  Listenable get onDidUpdateDiff => _onDidUpdateDiff;

  /// `public readonly isDiffUpToDate: IObservable<boolean>`.
  bool get isDiffUpToDate => _isDiffUpToDate;

  /// `public readonly diff: IObservable<DiffState | undefined>`.
  DiffState? get diff => _diff;

  /// `private _lastDiff` (the full `IDocumentDiff` result).
  DocumentDiff? get lastDiff => _lastDiff;

  /// The effective diff options the model computes with.
  DiffEditorOptions get options => _options;

  /// `public async waitForDiff()`: resolves once the diff is up to date.
  ///
  /// 1:1: `waitForState(this.isDiffUpToDate, s => s, undefined,
  /// this._cancellationTokenSource.token).catch(rejectIfNotCanceled)`. A stale
  /// view model waits for the next commit (including one triggered while this
  /// future is pending); a provider failure is surfaced as the future's error.
  Future<void> waitForDiff() {
    if (_disposed) return Future<void>.value();
    if (_isDiffUpToDate) return Future<void>.value();
    final Object? error = _lastError;
    if (error != null) {
      return Future<void>.error(error, _lastStackTrace);
    }
    return _ensureUpToDateCompleter().future;
  }

  /// Upstream re-reads these options in the compute autorun; the port
  /// invalidates the diff only when a field the computation depends on changed
  /// (`ignoreTrimWhitespace`, `maxComputationTimeMs`, `showMoves`). Layout-only
  /// options (`renderSideBySide`, `hideUnchangedRegions.enabled`, ...) re-render
  /// without recomputing.
  void updateOptions({required DiffEditorOptions options, bool? computeMoves}) {
    if (_disposed) return;
    final bool nextComputeMoves = computeMoves ??
        (options.experimental.showMoves && options.renderSideBySide);
    final bool changed =
        _options.ignoreTrimWhitespace != options.ignoreTrimWhitespace ||
        _options.maxComputationTime != options.maxComputationTime ||
        _computeMoves != nextComputeMoves;
    _options = options;
    _computeMoves = nextComputeMoves;
    if (changed) _schedule(immediate: true);
  }

  Completer<void> _ensureUpToDateCompleter() {
    final Completer<void>? existing = _upToDate;
    if (existing != null) return existing;
    final Completer<void> completer = Completer<void>();
    // A provider failure completes the waiter with an error; `ignore()` keeps
    // an unobserved failure from reaching the zone's unhandled-error handler
    // while still delivering the error to `waitForDiff` callers.
    completer.future.ignore();
    _upToDate = completer;
    return completer;
  }

  void _handleContentChanged(DocumentContentChangedEvent event) =>
      _schedule();

  void _handleProviderChanged() => _schedule(immediate: true);

  /// Marks the diff stale and schedules a computation. Content changes are
  /// debounced by [_debounce] (`RunOnceScheduler(200)` upstream); option and
  /// provider changes recompute immediately.
  void _schedule({bool immediate = false}) {
    if (_disposed) return;
    _isDiffUpToDate = false;
    _ensureUpToDateCompleter();
    _debounceTimer?.cancel();
    _debounceTimer = null;
    if (immediate || _debounce == Duration.zero) {
      _scheduleMicrotaskCompute();
    } else {
      _debounceTimer = Timer(_debounce, () {
        _debounceTimer = null;
        _scheduleMicrotaskCompute();
      });
    }
  }

  void _scheduleMicrotaskCompute() {
    if (_computeScheduled) return;
    _computeScheduled = true;
    scheduleMicrotask(() {
      _computeScheduled = false;
      _compute();
    });
  }

  Future<void> _compute() async {
    if (_disposed) return;
    final int generation = ++_generation;
    _cancellationTokenSource?.dispose();
    final CancellationTokenSource source = _cancellationTokenSource =
        CancellationTokenSource();
    _lastError = null;
    _lastStackTrace = null;
    final IDocumentDiffProviderOptions providerOptions = _providerOptions();
    try {
      final DocumentDiff result = await _diffProvider.computeDiff(
        model.original,
        model.modified,
        providerOptions,
        source.token,
      );
      if (_disposed || generation != _generation || source.isCancelled) return;
      _lastDiff = result;
      _diff = DiffState.fromDiffResult(result);
      _isDiffUpToDate = true;
      _onDidUpdateDiff.emit();
      final Completer<void>? completer = _upToDate;
      _upToDate = null;
      completer?.complete();
    } catch (error, stackTrace) {
      if (_disposed || generation != _generation) return;
      _lastError = error;
      _lastStackTrace = stackTrace;
      final Completer<void>? completer = _upToDate;
      _upToDate = null;
      completer?.completeError(error, stackTrace);
    }
  }

  IDocumentDiffProviderOptions _providerOptions() =>
      IDocumentDiffProviderOptions(
        ignoreTrimWhitespace: _options.ignoreTrimWhitespace,
        maxComputationTimeMs: _options.maxComputationTime,
        computeMoves: _computeMoves,
      );

  /// `IDisposable.dispose`: cancels the in-flight computation (upstream
  /// `toDisposable(() => cancellationTokenSource.cancel())`) and drops both
  /// content listeners.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _cancellationTokenSource?.cancel();
    _cancellationTokenSource?.dispose();
    _cancellationTokenSource = null;
    model.original.document.removeContentListener(_handleContentChanged);
    model.modified.document.removeContentListener(_handleContentChanged);
    _diffProvider.onDidChange.removeListener(_handleProviderChanged);
    final Completer<void>? completer = _upToDate;
    _upToDate = null;
    completer?.complete();
    _onDidUpdateDiff.dispose();
  }
}

/// `Emitter<void>` (`Event<void>`): a payload-less change notifier.
class _EmitNotifier extends ChangeNotifier {
  void emit() => notifyListeners();
}
