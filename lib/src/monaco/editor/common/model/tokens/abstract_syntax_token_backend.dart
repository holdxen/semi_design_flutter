// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/tokens/
// abstractSyntaxTokenBackend.ts (188 lines). Translated 1:1.
//
// Adaptations: erased IAttachedView / TextModel / LineTokens etc. are local
// carriers; observable helpers, LineRange and Emitter are reused from the
// real ports.
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart' as arrays;
import '../../../../base/common/observable_internal/observables/derived.dart'
    show DerivedOpts;
import '../../../../base/common/observable_internal/observables/observable_signal.dart'
    show IObservableSignal;
import '../../../../base/common/observable_internal/observables/observable_value_opts.dart'
    show ObservableValueOpts;
import '../../../../base/common/async.dart' show RunOnceScheduler;
import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../../base/common/observable.dart'
    show
      IObservable,
      IReader,
      ISettableObservable,
      derivedOpts,
      observableSignal,
      observableValueOpts;
import '../../../../base/common/equals.dart'
    show arrayEqualsC, equalsIfDefinedC;
import '../../core/ranges/line_range.dart' show LineRange;
import '../../core/range.dart' show IRange;

import '../../tokens/line_tokens.dart' show LineTokens;
import './tokenization_text_model_part.dart' show TokenBackendHost;

/// 1:1: erased `IAttachedView` subset.
///
/// `{ startLineNumber: number; endLineNumber: number }` is a structural type in
/// TS, so `Range` satisfies it. Dart has no structural typing, so the carrier
/// is the `IRange` interface that every producer ([Range]) implements.
abstract class IAttachedViewForSyntaxTokenBackend {
  void setVisibleLines(List<IRange> visibleLines, bool stabilized);
}

/// 1:1: `export class AttachedViews implements IDisposable`.
class AttachedViews implements IDisposable {
  AttachedViews() {
    final Emitter<({Object view, AttachedViewState? state})> emitter =
        Emitter<({Object view, AttachedViewState? state})>();
    _onDidChangeVisibleRanges = emitter;
    onDidChangeVisibleRanges = emitter.event;
    _viewsChanged = observableSignal<void>(this);
    visibleLineRanges = derivedOpts<List<LineRange>>(
      DerivedOpts<List<LineRange>>(
        owner: this,
        equalsFn: arrayEqualsC<LineRange>((LineRange a, LineRange b) => identical(a, b)),
      ),
      (IReader reader) {
        _viewsChanged.read(reader);
        final List<List<LineRange>> ranges = _views
            .map((AttachedViewImpl view) =>
                view.state.read(reader)?.visibleLineRanges ?? <LineRange>[])
            .toList();
        return LineRange.joinMany(ranges);
      },
    );
  }

  late final Emitter<({Object view, AttachedViewState? state})>
      _onDidChangeVisibleRanges;
  late final Event<({Object view, AttachedViewState? state})>
      onDidChangeVisibleRanges;

  final Set<AttachedViewImpl> _views = <AttachedViewImpl>{};
  late final IObservableSignal<void> _viewsChanged;

  late final IObservable<List<LineRange>> visibleLineRanges;

  /// 1:1: `attachView`.
  IAttachedViewForSyntaxTokenBackend attachView() {
    late final AttachedViewImpl view;
    view = AttachedViewImpl((AttachedViewState state) {
      _onDidChangeVisibleRanges.fire((view: view, state: state));
    });
    _views.add(view);
    _viewsChanged.trigger(null, null);
    return view;
  }

  /// 1:1: `detachView`.
  void detachView(IAttachedViewForSyntaxTokenBackend view) {
    _views.remove(view as AttachedViewImpl);
    _onDidChangeVisibleRanges.fire((view: view, state: null));
    _viewsChanged.trigger(null, null);
  }

  @override
  void dispose() {
    _onDidChangeVisibleRanges.dispose();
  }
}

/// 1:1: `export class AttachedViewState`.
class AttachedViewState {
  AttachedViewState(this.visibleLineRanges, this.stabilized);

  final List<LineRange> visibleLineRanges;
  final bool stabilized;

  /// 1:1: `equals`.
  bool equals(AttachedViewState other) {
    if (identical(this, other)) return true;
    if (!arrays.equals(
        visibleLineRanges, other.visibleLineRanges, (a, b) => a.equals(b))) {
      return false;
    }
    if (stabilized != other.stabilized) return false;
    return true;
  }
}

/// 1:1: `class AttachedViewImpl`.
class AttachedViewImpl implements IAttachedViewForSyntaxTokenBackend {
  AttachedViewImpl(this._handleStateChange) {
    _state = observableValueOpts<AttachedViewState?, void>(
      ObservableValueOpts<AttachedViewState?>(
        owner: this,
        equalsFn: equalsIfDefinedC<AttachedViewState>(
            (a, b) => a.equals(b)),
      ),
      null,
    );
  }

  final void Function(AttachedViewState state) _handleStateChange;
  late final ISettableObservable<AttachedViewState?, void> _state;

  IObservable<AttachedViewState?> get state => _state;

  void setVisibleLines(List<IRange> visibleLines, bool stabilized) {
    final List<LineRange> visibleLineRanges = visibleLines
        .map((IRange line) => LineRange(
            line.startLineNumber, line.endLineNumber + 1))
        .toList();
    final AttachedViewState state =
        AttachedViewState(visibleLineRanges, stabilized);
    _state.set(state, null, null);
    _handleStateChange(state);
  }
}

/// 1:1: `export class AttachedViewHandler extends Disposable`.
class AttachedViewHandler extends Disposable {
  AttachedViewHandler(this._refreshTokens) : super() {
    runner = register(
        RunOnceScheduler(() => update(), 50));
  }

  final void Function() _refreshTokens;
  late final RunOnceScheduler runner;

  List<LineRange> _computedLineRanges = <LineRange>[];
  List<LineRange> _lineRanges = <LineRange>[];
  List<LineRange> get lineRanges => _lineRanges;

  void update() {
    if (arrays.equals(
        _computedLineRanges, _lineRanges, (a, b) => a.equals(b))) {
      return;
    }
    _computedLineRanges = _lineRanges;
    _refreshTokens();
  }

  /// 1:1: `handleStateChange`.
  void handleStateChange(AttachedViewState state) {
    _lineRanges = state.visibleLineRanges;
    if (state.stabilized) {
      runner.cancel();
      update();
    } else {
      runner.schedule();
    }
  }
}

/// 1:1: `export abstract class AbstractSyntaxTokenBackend`.
abstract class AbstractSyntaxTokenBackend extends Disposable
    implements TokenBackendHost {
  AbstractSyntaxTokenBackend(this._languageIdCodec, this._textModel) : super();

  final Object _languageIdCodec;
  Object get languageIdCodec => _languageIdCodec;
  final Object _textModel;
  Object get textModel => _textModel;

  /// 1:1: `protected abstract _backgroundTokenizationState` + getter.
  int get backgroundTokenizationState;

  /// 1:1: `protected abstract _onDidChangeBackgroundTokenizationState`.
  final Emitter<void> didChangeBackgroundTokenizationStateEmitter =
      Emitter<void>();
  Event<void> get onDidChangeBackgroundTokenizationState =>
      didChangeBackgroundTokenizationStateEmitter.event;

  /// 1:1: `protected readonly _onDidChangeTokens`.
  final Emitter<Object?> didChangeTokensEmitter = Emitter<Object?>();
  Event<Object?> get onDidChangeTokens => didChangeTokensEmitter.event;

  /// 1:1: `protected readonly _onDidChangeFontTokens`.
  final Emitter<Object?> didChangeFontTokensEmitter = Emitter<Object?>();
  Event<Object?> get onDidChangeFontTokens => didChangeFontTokensEmitter.event;

  /// 1:1: `tokenizeIfCheap`.
  void tokenizeIfCheap(int lineNumber) {
    if (isCheapToTokenize(lineNumber)) {
      forceTokenization(lineNumber);
    }
  }

  void todoResetTokenization([bool fireTokenChangeEvent = true]);
  void handleDidChangeAttached();
  void handleDidChangeContent(Object e);
  void forceTokenization(int lineNumber);
  bool hasAccurateTokensForLine(int lineNumber);
  bool isCheapToTokenize(int lineNumber);
  LineTokens getLineTokens(int lineNumber);
  int getTokenTypeIfInsertingCharacter(
      int lineNumber, int column, String character);
  List<LineTokens>? tokenizeLinesAt(int lineNumber, List<String> lines);
  bool get hasTokens;
}
