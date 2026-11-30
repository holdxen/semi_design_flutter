// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/widget/multiDiffEditor/multiDiffEditorWidget.ts @bfbf12b (285 lines). Translated 1:1. Do not refactor.
//
// Adaptations (platform only, no logic changes):
//   - Erased editor / model / service interfaces and DOM elements are carried
//     as `Object` / `dynamic`; the pending `multiDiffEditorWidgetImpl.ts` is a
//     dynamic carrier (constructor tokens are the 1:1 class references).
//   - Observable helpers are minimal recompute-on-read carriers (matching the
//     harness fakes). `autorun`, `readHotReloadableExport`,
//     `Event.fromObservableLight`, variant configuration and mutable-disposable
//     bookkeeping are injectable hooks so replay tests can drive the widget
//     without a browser or a hot-reload runtime.
//   - TS private members are public where the replay test needs to observe
//     them; Dart cannot reach another library's `_`-prefixed members.
//   - `Disposable._store` is library-private in Dart, so the class owns a
//     same-named local store and forwards disposal to it.
// ---------------------------------------------------------------------------

import '../../../../base/common/hot_reload_helpers.dart' as hotReload;
import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, toDisposable;
import '../multiDiffEditor/multi_diff_editor_options.dart' as options
    show getMultiDiffEditorVariantConfiguration;

// ---------------------------------------------------------------------------
// Constructor tokens (1:1: class references imported by the TS source).
// ---------------------------------------------------------------------------

class _Ctor {
  const _Ctor(this.name);

  final String name;

  @override
  String toString() => name;
}

/// 1:1: `DiffEditorItemTemplate` (used by `readHotReloadableExport`).
final Object DiffEditorItemTemplate = const _Ctor('DiffEditorItemTemplate');

/// 1:1: `MultiDiffEditorViewModel` (passed to `createInstance`).
final Object MultiDiffEditorViewModel =
    const _Ctor('MultiDiffEditorViewModel');

/// 1:1: `MultiDiffEditorWidgetImpl` (the hot-reloadable implementation class).
final Object MultiDiffEditorWidgetImpl =
    const _Ctor('MultiDiffEditorWidgetImpl');

// ---------------------------------------------------------------------------
// Observable carriers and replay hooks
// ---------------------------------------------------------------------------

/// 1:1: `IObservable<T>` carrier read by both `get()` and `read(reader)`.
abstract class IObservableLike {
  dynamic get();
  dynamic read(dynamic reader);
}

class _Reader {
  dynamic store;

  dynamic read(dynamic observable) => (observable as dynamic).get();
}

final _Reader _reader = _Reader();

/// 1:1: `observableValue(owner, initial)`.
class ObservableValue<T> implements IObservableLike {
  ObservableValue(this.name, this._value);

  /// Replay label (TS fakes name observables in creation order).
  final String name;
  T _value;

  @override
  T get() => _value;

  @override
  T read(dynamic reader) => _value;

  /// 1:1: `observable.set(value, transaction)`.
  void set(T value, [dynamic transaction]) {
    observableSetHook(name, value, transaction);
    _value = value;
  }
}

/// 1:1: `derived(owner, fn)` — recomputes on every read.
class Derived<T> implements IObservableLike {
  factory Derived(T Function(dynamic reader) fn) {
    final Derived<T> value = Derived._(fn);
    value.name = 'derived${++_derivedCounter}';
    return value;
  }

  Derived._(this._fn);

  static int _derivedCounter = 0;

  late final String name;
  final T Function(dynamic reader) _fn;

  static void resetCounter() => _derivedCounter = 0;

  @override
  T get() => _fn(_reader);

  @override
  T read(dynamic reader) => _fn(reader ?? _reader);
}

/// 1:1: `derived(owner, fn)`.
Derived<T> derived<T>(T Function(dynamic reader) fn) => Derived<T>(fn);

final Object _transaction = const _Ctor('tx');

typedef TransactionHook = void Function(void Function(dynamic tx) fn);

/// 1:1: `transaction(fn)`.
void transaction(void Function(dynamic tx) fn) => transactionHook(fn);
TransactionHook transactionHook = (void Function(dynamic tx) fn) =>
    fn(_transaction);

/// 1:1: `MutableDisposable<T>` (with replay hooks for its bookkeeping).
class MutableDisposableLike<T extends IDisposable> implements IDisposable {
  T? _value;
  bool _isDisposed = false;

  T? get value => _isDisposed ? null : _value;

  set value(T? value) {
    if (identical(value, _value)) return;
    _value?.dispose();
    mutableDisposableSetHook(value);
    _value = value;
  }

  void clear() {
    mutableDisposableClearHook();
    value = null;
  }

  @override
  void dispose() {
    _isDisposed = true;
    clear();
    mutableDisposableDisposeHook();
  }
}

typedef ObservableSetHook = void Function(String name, Object? value, Object? tx);
typedef MutableValueHook = void Function(Object? value);
typedef MutableVoidHook = void Function();
typedef AutorunHook = IDisposable Function(void Function(dynamic reader) fn);
typedef HotReloadHook = Object? Function(Object? value, dynamic reader);
typedef EventHook = dynamic Function(dynamic observable);
typedef VariantConfigHook = Object Function(dynamic variant);

ObservableSetHook observableSetHook = (String name, Object? value, Object? tx) {};
MutableValueHook mutableDisposableSetHook = (Object? value) {};
MutableVoidHook mutableDisposableClearHook = () {};
MutableVoidHook mutableDisposableDisposeHook = () {};

/// 1:1: `autorun(fn)`.
IDisposable autorun(void Function(dynamic reader) fn) => autorunHook(fn);
AutorunHook autorunHook = (void Function(dynamic reader) fn) {
  fn(_reader);
  return toDisposable(() {});
};

/// 1:1: `readHotReloadableExport(value, reader)`.
Object? readHotReloadableExport(Object? value, dynamic reader) =>
    hotReloadableExportHook(value, reader);
HotReloadHook hotReloadableExportHook = (Object? value, dynamic reader) =>
    hotReload.readHotReloadableExport(value, reader);

/// 1:1: `Event.fromObservableLight(observable)`.
dynamic eventFromObservableLight(dynamic observable) =>
    eventFromObservableLightHook(observable);
EventHook eventFromObservableLightHook = (dynamic observable) {
  return (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
      toDisposable(() {});
};

/// 1:1: `getMultiDiffEditorVariantConfiguration(variant)`.
Object getMultiDiffEditorVariantConfiguration(dynamic variant) =>
    variantConfigurationHook(variant);
VariantConfigHook variantConfigurationHook = (dynamic variant) =>
    options.getMultiDiffEditorVariantConfiguration(variant as String);

// ---------------------------------------------------------------------------
// 1:1: `export class MultiDiffEditorWidget extends Disposable`
// ---------------------------------------------------------------------------

class MultiDiffEditorWidget extends Disposable {
  MultiDiffEditorWidget(
    this._element,
    this._workbenchUIElementFactory,
    this._options,
    this._instantiationService,
  ) : super() {
    // 1:1: field initializers (`_activeControl`, `visibleDiffItems`,
    // `onDidChangeActiveControl`) run before the constructor body.
    activeControlDerived = derived<dynamic>((dynamic reader) =>
        (widgetImpl.read(reader) as dynamic).activeControl.read(reader));
    visibleDiffItems = derived<dynamic>((dynamic reader) =>
        (widgetImpl.read(reader) as dynamic).visibleDiffItems.read(reader));
    onDidChangeActiveControl = eventFromObservableLight(activeControlDerived);
    _register(widgetImplDisposable);

    // 1:1: constructor body. `late final` fields must be assigned here.
    variant = (_options as dynamic).variant as String;
    final Object initialWidgetImpl =
        _createWidgetImpl(MultiDiffEditorWidgetImpl);
    widgetImplDisposable.value = initialWidgetImpl as IDisposable;
    widgetImplValue = ObservableValue<Object>(
      'widgetImplValue',
      initialWidgetImpl,
    );
    widgetImpl = widgetImplValue;

    bool isInitialHotReloadRun = true;
    _register(autorun((dynamic reader) {
      readHotReloadableExport(DiffEditorItemTemplate, reader);
      final Object widgetImpl = readHotReloadableExport(
            MultiDiffEditorWidgetImpl,
            reader,
          ) as Object;
      if (isInitialHotReloadRun) {
        isInitialHotReloadRun = false;
        return;
      }
      _replaceWidgetImpl(widgetImpl);
    }));
  }

  final Object _element;
  final Object _workbenchUIElementFactory;
  final Object _options;
  final Object _instantiationService;
  final DisposableStore _store = DisposableStore();

  bool _isDisposed = false;

  /// 1:1: private `_dimension`.
  final ObservableValue<dynamic> dimension =
      ObservableValue<dynamic>('dimension', null);

  /// 1:1: private `_viewModel` / public `viewModel`.
  final ObservableValue<dynamic> viewModel =
      ObservableValue<dynamic>('viewModel', null);

  /// 1:1: private `_diffLayoutOptions`.
  final ObservableValue<dynamic> diffLayoutOptions =
      ObservableValue<dynamic>('diffLayoutOptions', null);

  /// 1:1: private `_paddingBottomPx`.
  final ObservableValue<num> paddingBottomPx =
      ObservableValue<num>('paddingBottomPx', 0);

  /// 1:1: private `_variant`.
  late String variant;

  /// 1:1: private `_widgetImplValue`.
  late final ObservableValue<Object> widgetImplValue;

  /// 1:1: private `_widgetImpl`.
  late final IObservableLike widgetImpl;

  /// 1:1: private `_widgetImplDisposable`.
  final MutableDisposableLike<IDisposable> widgetImplDisposable =
      MutableDisposableLike<IDisposable>();

  Object _createWidgetImpl(Object widgetImpl) {
    final dynamic service = _instantiationService;
    return service.createInstance(
      widgetImpl,
      _element,
      dimension,
      viewModel,
      _workbenchUIElementFactory,
      getMultiDiffEditorVariantConfiguration(variant),
      diffLayoutOptions,
      (_options as dynamic).diffEditorOptions,
      paddingBottomPx,
    ) as Object;
  }

  void _replaceWidgetImpl(Object widgetImpl) {
    final dynamic previousImpl = widgetImplValue.get();
    final Object viewState = previousImpl.getViewState() as Object;
    final dynamic viewModelValue = viewModel.get();
    final dynamic previousControl =
        (previousImpl.activeControl as dynamic).get();
    String? focusedEditor;
    if (previousControl != null &&
        (previousControl.getOriginalEditor() as dynamic).hasTextFocus() ==
            true) {
      focusedEditor = 'original';
    } else if (previousControl != null &&
        (previousControl.getModifiedEditor() as dynamic).hasTextFocus() ==
            true) {
      focusedEditor = 'modified';
    }

    viewModel.set(null, null);
    widgetImplDisposable.clear();
    final Object newImpl = _createWidgetImpl(widgetImpl);
    widgetImplDisposable.value = newImpl as IDisposable;
    (newImpl as dynamic).setPreserveFocusOnLoad(true);
    transaction((dynamic tx) {
      viewModel.set(viewModelValue, tx);
      (newImpl as dynamic).setViewState(viewState, tx);
    });
    if (focusedEditor == 'original') {
      (newImpl as dynamic).activeControl.get()?.getOriginalEditor().focus();
    } else if (focusedEditor == 'modified') {
      (newImpl as dynamic).activeControl.get()?.getModifiedEditor().focus();
    }
    (newImpl as dynamic).setPreserveFocusOnLoad(false);
    widgetImplValue.set(newImpl, null);
  }

  /// 1:1: `public setVariant(variant)`.
  void setVariant(String variant) {
    if (this.variant == variant) {
      return;
    }
    this.variant = variant;
    _replaceWidgetImpl(MultiDiffEditorWidgetImpl);
  }

  /// 1:1: `public reveal(resource, options?)`.
  void reveal(Object resource, [Object? options]) {
    (widgetImpl.get() as dynamic).reveal(resource, options);
  }

  /// 1:1: `public createViewModel(model)`.
  Object createViewModel(Object model) {
    final dynamic service = _instantiationService;
    return service.createInstance(MultiDiffEditorViewModel, model) as Object;
  }

  /// 1:1: `public setViewModel(viewModel, options?)`.
  void setViewModel(dynamic viewModelValue, [Object? options]) {
    // 1:1: disposed-widget bail-out (`this._store.isDisposed`).
    if (_isDisposed) {
      return;
    }
    final dynamic opts = options;
    (widgetImpl.get() as dynamic).setPreserveFocusOnLoad(
      opts == null ? false : (opts.preserveFocus == true),
    );
    transaction((dynamic tx) {
      viewModel.set(viewModelValue, tx);
      final dynamic viewState = opts == null ? null : opts.viewState;
      if (viewState != null) {
        (widgetImpl.get() as dynamic).setViewState(viewState, tx);
      } else {
        (widgetImpl.get() as dynamic).clearPendingRestorationState();
      }
    });
  }

  /// 1:1: `public layout(dimension)`.
  void layout(Object dimension) {
    this.dimension.set(dimension, null);
  }

  /// 1:1: `public setRenderSideBySide(renderSideBySide, options?)`.
  void setRenderSideBySide(bool renderSideBySide, [Object? options]) {
    final dynamic opts = options;
    final dynamic inlineOpt =
        opts == null ? null : opts.useInlineViewWhenSpaceIsLimited;
    _updateDiffLayoutOptions(<String, Object?>{
      'renderSideBySide': renderSideBySide,
      'useInlineViewWhenSpaceIsLimited': inlineOpt ?? false,
    });
  }

  /// 1:1: `public setViewMode(mode)`.
  void setViewMode(String mode) {
    setDiffLayoutOptions(mode);
  }

  /// 1:1: `public setDiffLayoutOptions(mode, diffWordWrap?)`.
  void setDiffLayoutOptions(String mode, [String? diffWordWrap]) {
    final dynamic currentOptions = diffLayoutOptions.get();
    final bool wasAutomatic = currentOptions != null &&
        currentOptions['renderSideBySide'] == true &&
        currentOptions['useInlineViewWhenSpaceIsLimited'] == true;
    final Map<String, Object?> next = <String, Object?>{
      'renderSideBySide': mode != 'inline',
      'useInlineViewWhenSpaceIsLimited': mode == 'automatic',
    };
    if (diffWordWrap != null) {
      next['diffWordWrap'] = diffWordWrap;
    }
    _updateDiffLayoutOptions(next);
    if (mode == 'automatic' && !wasAutomatic) {
      resetWidthBasedLayout();
    }
  }

  /// 1:1: `public toggleRenderSideBySide()`.
  void toggleRenderSideBySide() {
    final dynamic current = diffLayoutOptions.get();
    final bool sideBySide = current == null
        ? true
        : (current['renderSideBySide'] as bool? ?? true);
    setRenderSideBySide(!sideBySide);
  }

  /// 1:1: `public setDiffWordWrap(diffWordWrap)`.
  void setDiffWordWrap(String diffWordWrap) {
    _updateDiffLayoutOptions(<String, Object?>{
      'diffWordWrap': diffWordWrap,
    });
  }

  void _updateDiffLayoutOptions(Map<String, Object?> options) {
    final dynamic currentOptions = diffLayoutOptions.get();
    final Map<String, Object?> updatedOptions = <String, Object?>{};
    if (currentOptions is Map) {
      currentOptions.forEach((dynamic k, dynamic v) {
        updatedOptions['$k'] = v;
      });
    }
    options.forEach((String k, Object? v) => updatedOptions[k] = v);
    if (currentOptions != null &&
        currentOptions['renderSideBySide'] ==
            updatedOptions['renderSideBySide'] &&
        currentOptions['useInlineViewWhenSpaceIsLimited'] ==
            updatedOptions['useInlineViewWhenSpaceIsLimited'] &&
        currentOptions['diffWordWrap'] == updatedOptions['diffWordWrap']) {
      return;
    }
    diffLayoutOptions.set(updatedOptions, null);
  }

  /// 1:1: `public setPaddingBottom(px)`.
  void setPaddingBottom(num px) {
    paddingBottomPx.set(px, null);
  }

  /// 1:1: private `_activeControl`.
  late final IObservableLike activeControlDerived;

  /// 1:1: private `_viewModel` exposed as public `viewModel` (above).

  /// 1:1: `public readonly visibleDiffItems`.
  late final IObservableLike visibleDiffItems;

  /// 1:1: `public getActiveControl()`.
  Object? getActiveControl() => activeControlDerived.get();

  /// 1:1: `public readonly onDidChangeActiveControl`.
  late final dynamic onDidChangeActiveControl;

  /// 1:1: `public focus()`.
  bool focus() => (widgetImpl.get() as dynamic).focus() as bool;

  /// 1:1: `public getViewState()`.
  Object getViewState() => (widgetImpl.get() as dynamic).getViewState() as Object;

  /// 1:1: `public getLayoutDebugState()`.
  dynamic getLayoutDebugState() => (widgetImpl.get() as dynamic).layoutDebugState;

  /// 1:1: `public setViewState(viewState)`.
  void setViewState(Object viewState) {
    (widgetImpl.get() as dynamic).setViewState(viewState);
  }

  /// 1:1: `public tryGetCodeEditor(resource)`.
  Object? tryGetCodeEditor(Object resource) =>
      (widgetImpl.get() as dynamic).tryGetCodeEditor(resource) as Object?;

  /// 1:1: `public getRootElement()`.
  Object getRootElement() => (widgetImpl.get() as dynamic).getRootElement() as Object;

  /// 1:1: `public getContextKeyService()`.
  Object getContextKeyService() =>
      (widgetImpl.get() as dynamic).getContextKeyService() as Object;

  /// 1:1: `public getScopedInstantiationService()`.
  Object getScopedInstantiationService() =>
      (widgetImpl.get() as dynamic).getScopedInstantiationService() as Object;

  /// 1:1: `public resetWidthBasedLayout()`.
  void resetWidthBasedLayout() {
    (widgetImpl.get() as dynamic).resetWidthBasedLayout();
  }

  /// 1:1: `public findDocumentDiffItem(resource)`.
  Object? findDocumentDiffItem(Object resource) =>
      (widgetImpl.get() as dynamic).findDocumentDiffItem(resource) as Object?;

  /// 1:1: `public goToNextChange()`.
  void goToNextChange() {
    (widgetImpl.get() as dynamic).goToNextChange();
  }

  /// 1:1: `public goToPreviousChange()`.
  void goToPreviousChange() {
    (widgetImpl.get() as dynamic).goToPreviousChange();
  }

  T _register<T extends IDisposable>(T value) => _store.add(value);

  @override
  void dispose() {
    _isDisposed = true;
    _store.dispose();
    super.dispose();
  }
}