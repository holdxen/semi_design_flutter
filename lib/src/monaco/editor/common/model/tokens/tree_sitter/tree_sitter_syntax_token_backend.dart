// Port of vscode/src/vs/editor/common/model/tokens/tree_sitter/treeSitterSyntaxTokenBackend.ts @bfbf12b (197 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `ITreeSitterLibraryService`, `IInstantiationService`, `TextModel`,
//     `TreeSitterTree`, `TreeSitterTokenizationImpl`, `IObservable` and the
//     observable factories are erased carriers / injectable hooks so the
//     backend can be replayed headlessly against the TS truth harness.
//   - Observable carriers recompute lazily and cache until an injected source
//     observable is set (matching the harness fakes); `autorun` re-runs on the
//     same triggers. The default hooks use the real observable/Emitter ports.
//   - TS private members are public where the replay test needs to observe
//     them; Dart cannot reach another library's `_`-prefixed members.
// ---------------------------------------------------------------------------

import '../../../../../base/common/event.dart' show Emitter, Event;
import '../../../../../base/common/lifecycle.dart'
    show IDisposable, toDisposable;
import '../../../encoded_token_attributes.dart' show StandardTokenType;
import '../../../tokenization_text_model_part.dart'
    show BackgroundTokenizationState;
import '../../../tokens/line_tokens.dart' show ILanguageIdCodec, LineTokens;
import '../abstract_syntax_token_backend.dart' show AbstractSyntaxTokenBackend;

// ---------------------------------------------------------------------------
// 1:1: erased carrier classes used as constructor tokens by `createInstance`.
// ---------------------------------------------------------------------------

/// 1:1: `TreeSitterTree` (imported class reference, used as a token).
class TreeSitterTree {}

/// 1:1: `TreeSitterTokenizationImpl` (imported class reference, used as a token).
class TreeSitterTokenizationImpl {}

// ---------------------------------------------------------------------------
// Observable carriers and replay hooks (mirroring the truth harness fakes).
// ---------------------------------------------------------------------------

/// 1:1: `IObservable<T>` carrier read by both `get()` and `read(reader)`.
abstract class IObservableLike {
  dynamic get();

  dynamic read(dynamic reader);
}

/// 1:1: reader/store pair handed to `derived` and `autorun` computations.
class ReplayReader {
  ReplayReader(this.store);

  final ReplayStore store;

  dynamic read(IObservableLike observable) => observable.get();
}

/// 1:1: `reader.store` — collects disposables installed during a derivation.
class ReplayStore {
  ReplayStore(this.id);

  final String id;
  final List<dynamic> _items = <dynamic>[];

  dynamic add(dynamic disposable) {
    storeAddHook(id, disposable);
    _items.add(disposable);
    return disposable;
  }

  void dispose() {
    for (final dynamic item in _items.reversed) {
      if (item is IDisposable) {
        item.dispose();
      } else if (item is void Function()) {
        item();
      }
    }
    _items.clear();
  }
}

typedef StoreAddHook = void Function(String storeId, Object? disposable);
typedef ReadHook = void Function(String storeId, String observableName);
typedef SetHook = void Function(String name, Object? value, Object? tx);
typedef AutorunRunHook = void Function(String storeId);
typedef RegisterHook = void Function(String label);
typedef ToDisposableHook = Object Function(void Function() fn);
typedef PromiseFactory = ObservablePromise<dynamic> Function(Object promise);

StoreAddHook storeAddHook = (String storeId, Object? disposable) {};
ReadHook readHook = (String storeId, String observableName) {};
SetHook setHook = (String name, Object? value, Object? tx) {};
AutorunRunHook autorunRunHook = (String storeId) {};
RegisterHook registerHook = (String label) {};
ToDisposableHook toDisposableHook = (void Function() fn) => toDisposable(fn);

/// 1:1: `observableValue(owner, initial)` / injected settable source.
class ObservableValue<T> implements IObservableLike {
  ObservableValue(this.name, this._value);

  final String name;
  T _value;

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
    Derived.invalidateAll();
    runAutoruns();
  }
}

/// 1:1: `derived(owner, computeFn)` — cached until a source observable is set.
class Derived<T> implements IObservableLike {
  factory Derived(String name, T Function(dynamic reader) fn) {
    final Derived<T> value = Derived._(name, fn);
    _all.add(value as Derived<dynamic>);
    return value;
  }

  Derived._(this.name, this._fn);

  static final List<Derived<dynamic>> _all = <Derived<dynamic>>[];

  final String name;
  final T Function(dynamic reader) _fn;
  T? _value;
  bool _valid = false;

  static void invalidateAll() {
    for (final Derived<dynamic> d in _all) {
      d._valid = false;
    }
  }

  static void resetRegistry() => _all.clear();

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

final ReplayReader _getReader = ReplayReader(ReplayStore('getStore'));

/// 1:1: `derived(owner, computeFn)`.
Derived<T> derived<T>(String name, T Function(dynamic reader) fn) =>
    Derived<T>(name, fn);

/// 1:1: `PromiseResult<T>` used by `ObservablePromise.promiseResult`.
class PromiseResultLike {
  PromiseResultLike(this.data);

  final dynamic data;
  final String name = 'promiseResult:resolved';

  dynamic getDataOrThrow() => data;
}

/// 1:1: `ObservablePromise<T>` — the promise is carried but resolution is
/// driven explicitly by the replay harness through [resolveForReplay].
class ObservablePromise<T> implements IObservableLike {
  ObservablePromise(this.promise) {
    promiseResult = ObservableValue<dynamic>('promiseResult', null);
  }

  final Object promise;

  late final IObservableLike promiseResult;

  void resolveForReplay(dynamic value) =>
      (promiseResult as ObservableValue<dynamic>).set(
        PromiseResultLike(value),
        null,
      );

  @override
  dynamic get() => promiseResult.get();

  @override
  dynamic read(dynamic reader) => promiseResult.read(reader);
}

/// 1:1: `ObservablePromise` factory (injectable for replay).
PromiseFactory observablePromiseFactory = (Object promise) =>
    ObservablePromise<dynamic>(promise);

// ---------------------------------------------------------------------------
// Autorun carrier (re-runs when an injected source observable is set).
// ---------------------------------------------------------------------------

class _AutorunRecord {
  _AutorunRecord(this.fn);

  final void Function(dynamic reader) fn;
  ReplayStore? store;

  void run() {
    store?.dispose();
    final ReplayReader reader = ReplayReader(ReplayStore(
      'autorun${++_autorunRunCounter}',
    ));
    store = reader.store;
    autorunRunHook(reader.store.id);
    fn(reader);
  }
}

int _autorunRunCounter = 0;
final List<_AutorunRecord> _autoruns = <_AutorunRecord>[];

/// 1:1: `autorun(fn)`.
IDisposable autorun(void Function(dynamic reader) fn) {
  final _AutorunRecord record = _AutorunRecord(fn);
  _autoruns.add(record);
  record.run();
  return toDisposable(() {});
}

/// 1:1: autorun re-run used by observable setters.
void runAutoruns() {
  for (final _AutorunRecord record in _autoruns) {
    record.run();
  }
}

/// 1:1: replay bookkeeping reset (called once per truth case).
void resetReplayState() {
  Derived.resetRegistry();
  _autoruns.clear();
  _autorunRunCounter = 0;
}

// ---------------------------------------------------------------------------
// 1:1: `export class TreeSitterSyntaxTokenBackend extends
//      AbstractSyntaxTokenBackend`.
// ---------------------------------------------------------------------------

class TreeSitterSyntaxTokenBackend extends AbstractSyntaxTokenBackend {
  TreeSitterSyntaxTokenBackend(
    this._languageIdObs,
    Object languageIdCodec,
    Object textModel,
    this._visibleLineRanges,
    this._treeSitterLibraryService,
    this._instantiationService,
  ) : super(languageIdCodec, textModel) {
    // 1:1: field initializers (executed before the constructor body).
    _backgroundTokenizationState = BackgroundTokenizationState.InProgress;
    _onDidChangeBackgroundTokenizationState =
        _registerLogged<Emitter<void>>(Emitter<void>(), 'emitter1');
    languageIdCodecCarrier = languageIdCodec;
    textModelCarrier = textModel;

    // 1:1: constructor body.
    final ObservablePromise<dynamic> parserClassPromise =
        observablePromiseFactory(
      (_treeSitterLibraryService as dynamic).getParserClass() as Object,
    );

    late final IObservableLike parserClassObs;
    parserClassObs = derived<dynamic>('derived1', (dynamic reader) {
      final dynamic result = parserClassPromise.promiseResult.read(reader);
      if (result == null) {
        return null;
      }
      return result.getDataOrThrow();
    });

    this._tree = derived<dynamic>('derived2', (dynamic reader) {
      final dynamic parserClass = parserClassObs.read(reader);
      if (parserClass == null) {
        return null;
      }

      final dynamic currentLanguage = _languageIdObs.read(reader);
      final dynamic treeSitterLang = (_treeSitterLibraryService as dynamic)
          .getLanguage(currentLanguage, false, reader);
      if (treeSitterLang == null) {
        return null;
      }

      final dynamic parser = parserClass();
      reader.store.add(toDisposableHook(() {
        (parser as dynamic).delete();
      }));
      (parser as dynamic).setLanguage(treeSitterLang);

      final dynamic queries = (_treeSitterLibraryService as dynamic)
          .getInjectionQueries(currentLanguage, reader);
      if (queries == null) {
        return null;
      }

      return reader.store.add(
            (_instantiationService as dynamic).createInstance(
              TreeSitterTree,
              currentLanguage,
              null,
              parser,
              parserClass,
              textModelCarrier,
            ),
          );
    });

    this._tokenizationImpl = derived<dynamic>('derived3', (dynamic reader) {
      final dynamic treeModel = _tree.read(reader);
      if (treeModel == null) {
        return null;
      }

      final dynamic queries = (_treeSitterLibraryService as dynamic)
          .getHighlightingQueries(
            (treeModel as dynamic).languageId,
            reader,
          );
      if (queries == null) {
        return null;
      }

      return reader.store.add(
            (_instantiationService as dynamic).createInstance(
              TreeSitterTokenizationImpl,
              treeModel,
              queries,
              languageIdCodecCarrier,
              _visibleLineRanges,
            ),
          );
    });

    _registerLogged<IDisposable>(autorun((dynamic reader) {
      final dynamic tokModel = _tokenizationImpl.read(reader);
      if (tokModel == null) {
        return;
      }
      reader.store.add((tokModel as dynamic)
          .onDidChangeTokens((dynamic e) {
        didChangeTokensEmitter.fire((e as dynamic).changes);
      }));
      reader.store.add((tokModel as dynamic)
          .onDidChangeBackgroundTokenization((dynamic e) {
        _backgroundTokenizationState = BackgroundTokenizationState.Completed;
        _onDidChangeBackgroundTokenizationState.fire(null);
      }));
    }), 'autorunDisposable');
  }

  T _registerLogged<T extends IDisposable>(T value, String label) {
    registerHook(label);
    return register(value);
  }

  @override
  int get backgroundTokenizationState => _backgroundTokenizationState;

  late int _backgroundTokenizationState;

  late final Emitter<void> _onDidChangeBackgroundTokenizationState;

  /// 1:1: redeclared getter (the TS source shadows the abstract base field).
  @override
  Event<void> get onDidChangeBackgroundTokenizationState =>
      _onDidChangeBackgroundTokenizationState.event;

  final IObservableLike _languageIdObs;
  final IObservableLike _visibleLineRanges;
  final Object _treeSitterLibraryService;
  final Object _instantiationService;

  /// Replay carriers for the base class's library-private fields.
  late final Object languageIdCodecCarrier;
  late final Object textModelCarrier;

  late final IObservableLike _tree;

  late final IObservableLike _tokenizationImpl;

  /// 1:1: `get tree()`.
  IObservableLike get tree => _tree;

  /// 1:1: `get tokenizationImpl()`.
  IObservableLike get tokenizationImpl => _tokenizationImpl;

  /// 1:1: `getLineTokens(lineNumber)`.
  @override
  LineTokens getLineTokens(int lineNumber) {
    final dynamic model = _tokenizationImpl.get();
    if (model == null) {
      final String content =
          (textModelCarrier as dynamic).getLineContent(lineNumber) as String;
      return LineTokens.createEmpty(content, languageIdCodecCarrier as ILanguageIdCodec);
    }
    return model.getLineTokens(lineNumber) as LineTokens;
  }

  /// 1:1: `todo_resetTokenization(fireTokenChangeEvent = true)`.
  @override
  void todoResetTokenization([bool fireTokenChangeEvent = true]) {
    if (fireTokenChangeEvent) {
      didChangeTokensEmitter.fire(<String, Object?>{
        'semanticTokensApplied': false,
        'ranges': <Object?>[
          <String, Object?>{
            'fromLineNumber': 1,
            'toLineNumber': (textModelCarrier as dynamic).getLineCount(),
          },
        ],
      });
    }
  }

  /// 1:1: `handleDidChangeAttached()` (TODO in source: no-op).
  @override
  void handleDidChangeAttached() {}

  /// 1:1: `handleDidChangeContent(e)`.
  @override
  void handleDidChangeContent(Object e) {
    final dynamic event = e;
    if (event.isFlush == true) {
      // Don't fire the event, as the view might not have got the text change
      // event yet.
      todoResetTokenization(false);
    } else {
      final dynamic model = _tokenizationImpl.get();
      model?.handleContentChanged(e);
    }

    final dynamic treeModel = _tree.get();
    treeModel?.handleContentChange(e);
  }

  /// 1:1: `forceTokenization(lineNumber)`.
  @override
  void forceTokenization(int lineNumber) {
    final dynamic model = _tokenizationImpl.get();
    if (model == null) {
      return;
    }
    if (!model.hasAccurateTokensForLine(lineNumber)) {
      model.tokenizeEncoded(lineNumber);
    }
  }

  /// 1:1: `hasAccurateTokensForLine(lineNumber)`.
  @override
  bool hasAccurateTokensForLine(int lineNumber) {
    final dynamic model = _tokenizationImpl.get();
    if (model == null) {
      return false;
    }
    return model.hasAccurateTokensForLine(lineNumber) as bool;
  }

  /// 1:1: `isCheapToTokenize(lineNumber)` (TODO in source: always true).
  @override
  bool isCheapToTokenize(int lineNumber) => true;

  /// 1:1: `getTokenTypeIfInsertingCharacter(...)` (TODO in source: Other).
  @override
  int getTokenTypeIfInsertingCharacter(
          int lineNumber, int column, String character) =>
      StandardTokenType.other;

  /// 1:1: `tokenizeLinesAt(lineNumber, lines)`.
  @override
  List<LineTokens>? tokenizeLinesAt(int lineNumber, List<String> lines) {
    final dynamic model = _tokenizationImpl.get();
    if (model == null) {
      return null;
    }
    return (model.tokenizeLinesAt(lineNumber, lines) as List?)
        ?.cast<LineTokens>();
  }

  /// 1:1: `get hasTokens()`.
  @override
  bool get hasTokens {
    final dynamic model = _tokenizationImpl.get();
    if (model == null) {
      return false;
    }
    return model.hasTokens() as bool;
  }
}
