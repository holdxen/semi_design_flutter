// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/codelens/browser/codelensController.ts @bfbf12b (541 lines). Translated 1:1. Do not refactor.
//
// Adaptations: services, editor/DOM nodes, observables and widget objects are
// dynamic carriers behind injectable hooks; the module-level registrations are
// lazy (`registerCodelensController()`), so importing this library has no side
// effects. `codelensWidget.dart` is a separate pending port, hence the widget
// and helper constructors are injected hooks as well.
// ---------------------------------------------------------------------------

import 'dart:async';

import './codelens.dart' show getCodeLensModel;

// ---------------------------------------------------------------------------
// Injectable seams for the TS imports whose concrete ports are services, DOM
// or pending modules. Defaults keep the 1:1 behaviour of the imported code.
// ---------------------------------------------------------------------------

/// 1:1: `EditorOption` (numeric enum ids are opaque; names keep identity).
class EditorOption {
  static const String lineHeight = 'lineHeight';
  static const String fontSize = 'fontSize';
  static const String codeLensFontSize = 'codeLensFontSize';
  static const String codeLensFontFamily = 'codeLensFontFamily';
  static const String fontInfo = 'fontInfo';
  static const String codeLens = 'codeLens';
}

/// 1:1: `MouseTargetType`.
class MouseTargetType {
  static const int CONTENT_WIDGET = 9;
}

/// 1:1: `EditorContributionInstantiation.AfterFirstRender`.
const int codelensControllerAfterFirstRender = 1;

/// 1:1: `EDITOR_FONT_DEFAULTS.fontFamily`.
const String codelensControllerDefaultFontFamily =
    '-apple-system, BlinkMacSystemFont, Segoe UI, Roboto, Helvetica, Arial, sans-serif';

/// 1:1: `EditorContextKeys.hasCodeLensProvider`.
const String codelensControllerHasCodeLensProvider = 'hasCodeLensProvider';

/// 1:1: service identifiers (opaque carriers, compared by identity).
final Object codelensControllerQuickInputService = Object();
final Object codelensControllerCommandService = Object();
final Object codelensControllerNotificationService = Object();

/// 1:1: `CancelablePromise<T>`; fakes expose `promise` and `then`.
abstract class CodelensCancelablePromise {
  Future<dynamic> get promise;
  bool get isCancellationRequested;
  void then(void Function(dynamic value) onOk, void Function(Object error) onError);
  void cancel();
}

class _CancellationToken {
  _CancellationToken(this._source);
  final CodelensCancelablePromise _source;
  bool get isCancellationRequested => _source.isCancellationRequested;
}

class _CancelablePromise implements CodelensCancelablePromise {
  _CancelablePromise(this._executor) {
    _token = _CancellationToken(this);
    promise = Future.sync(() => _executor(_token));
  }

  final Future<dynamic> Function(dynamic token) _executor;
  late final _CancellationToken _token;
  bool _cancelled = false;

  @override
  late final Future<dynamic> promise;

  @override
  bool get isCancellationRequested => _cancelled;

  @override
  void then(void Function(dynamic value) onOk,
          void Function(Object error) onError) =>
      promise.then(onOk, onError: onError);

  @override
  void cancel() {
    _cancelled = true;
  }
}

/// 1:1: `createCancelablePromise(fn)`.
CodelensCancelablePromise Function(Future<dynamic> Function(dynamic token) fn)
    codelensControllerCreateCancelablePromise =
    (Future<dynamic> Function(dynamic token) fn) => _CancelablePromise(fn);

/// 1:1: `RunOnceScheduler(fn, delay)` (dynamic carrier).
dynamic Function(void Function() fn, Object delay)
    codelensControllerCreateScheduler =
    (void Function() fn, Object delay) => _RunOnceScheduler(fn, delay);

class _RunOnceScheduler {
  _RunOnceScheduler(this._fn, this.delay);
  final void Function() _fn;
  Object delay;
  bool _disposed = false;

  void schedule() {
    if (!_disposed) Timer.run(_fn);
  }

  void cancel() {}

  void dispose() {
    _disposed = true;
  }
}

/// 1:1: `disposableTimeout(fn, ms, store)`.
void Function(void Function() fn, int ms, dynamic store)
    codelensControllerDisposableTimeout =
    (void Function() fn, int ms, dynamic store) {
  final Timer timer = Timer(Duration(milliseconds: ms), fn);
  store.add(_Disposable.from(() => timer.cancel()));
};

/// 1:1: module-level `registerEditorContribution(...)`.
void Function(String id, dynamic ctor, Object instantiation)
    codelensControllerRegisterEditorContribution =
    (String id, dynamic ctor, Object instantiation) {};

/// 1:1: module-level `registerEditorAction(ctor)`.
void Function(dynamic ctor) codelensControllerRegisterEditorAction =
    (dynamic ctor) {};

/// 1:1: `onUnexpectedError(e)`.
void Function(Object e) codelensControllerOnUnexpectedError = (Object e) {};

/// 1:1: `onUnexpectedExternalError(e)`.
void Function(Object e) codelensControllerOnUnexpectedExternalError =
    (Object e) {};

/// 1:1: `StableEditorScrollState.capture(editor)`.
dynamic Function(dynamic editor) codelensControllerCaptureScrollState =
    (dynamic editor) => _ScrollState();

/// 1:1: `getCodeLensModel(registry, model, token)`.
Future<dynamic> Function(dynamic registry, dynamic model, dynamic token)
    codelensControllerGetCodeLensModel =
    (dynamic registry, dynamic model, dynamic token) =>
        getCodeLensModel(registry, model, token);

/// 1:1: `new CodeLensHelper()` (pending codelensWidget.dart).
dynamic Function() codelensControllerCreateCodeLensHelper =
    () => _CodeLensHelper();

/// 1:1: `new CodeLensWidget(...)` (pending codelensWidget.dart).
dynamic Function(List<dynamic> symbols, dynamic editor, dynamic helper,
        dynamic viewZoneAccessor, Object codeLensHeight, void Function() onChanged)
    codelensControllerCreateCodeLensWidget =
    (List<dynamic> symbols, dynamic editor, dynamic helper,
            dynamic viewZoneAccessor, Object codeLensHeight,
            void Function() onChanged) =>
        _CodeLensWidget();

/// 1:1: `localize(key, message, args)`.
String Function(String key, String message, [List<Object?> args])
    codelensControllerLocalize =
    (String key, String message, [List<Object?> args = const <Object?>[]]) =>
        message;

/// 1:1: `localize2(key, message)`.
Object Function(String key, String message) codelensControllerLocalize2 =
    (String key, String message) => <String, Object?>{
        'key': key,
        'value': message,
      };

/// 1:1: `debounceService.for(registry, name, opts)` (`for` is a Dart keyword).
dynamic Function(dynamic service, dynamic registry, String name,
        Map<String, Object?> opts)
    codelensControllerDebounceFor =
    (dynamic service, dynamic registry, String name, Map<String, Object?> opts) =>
        (service as dynamic).for_(registry, name, opts);

/// 1:1: `featureDebounceInformation.default()` (`default` is a Dart keyword).
Object Function(dynamic info) codelensControllerDebounceDefault =
    (dynamic info) => (info as dynamic).defaultValue();

/// 1:1: awaiting a `CancelablePromise` in `getModel()`.
Future<void> Function(dynamic promise) codelensControllerAwaitPromise =
    (dynamic promise) async {
  if (promise is CodelensCancelablePromise) {
    await promise.promise;
  } else {
    await (promise as dynamic).promise as Future<dynamic>;
  }
};

/// 1:1: reading `editorFontInfo.fontFeatureSettings` (carrier accessor).
Object? Function(dynamic fontInfo) codelensControllerFontFeatureSettings =
    (dynamic fontInfo) => (fontInfo as dynamic).fontFeatureSettings;

/// 1:1: `Date.now()`.
int Function() codelensControllerNow =
    () => DateTime.now().millisecondsSinceEpoch;

class _ScrollState {
  void restore(dynamic editor) {}
}

class _CodeLensHelper {
  void commit(dynamic accessor) {}
}

class _CodeLensWidget {
  int getLineNumber() => 0;
  void updateHeight(Object height, dynamic accessor) {}
  void update(dynamic accessor) {}
  void updateCodeLensSymbols(List<dynamic> symbols, dynamic helper) {}
  dynamic computeIfNecessary(dynamic model) => null;
  bool isDisposed() => false;
  dynamic getCommand(dynamic target) => null;
  void updateCommands(List<dynamic> symbols) {}
  void dispose(dynamic helper, dynamic accessor) {}
}

// ---------------------------------------------------------------------------
// 1:1: `DisposableStore` (reflective items; no tracker side effects).
// ---------------------------------------------------------------------------
class _Disposable {
  _Disposable(this._fn);
  final void Function() _fn;
  static final _Disposable none = _Disposable(() {});
  void dispose() => _fn();
  factory _Disposable.from(void Function() fn) = _Disposable;
}

class _DisposableStore {
  final List<dynamic> _items = <dynamic>[];
  bool _isDisposed = false;

  dynamic add(dynamic item) {
    if (identical(item, _Disposable.none)) return item;
    if (_isDisposed) {
      if (item != null && (item as dynamic).dispose != null) {
        (item as dynamic).dispose();
      }
    } else {
      _items.add(item);
    }
    return item;
  }

  void clear() {
    final List<dynamic> items = _items.toList();
    _items.clear();
    for (final dynamic item in items) {
      if (item != null && (item as dynamic).dispose != null) {
        (item as dynamic).dispose();
      }
    }
  }

  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    clear();
  }
}

/// 1:1: `export class CodeLensContribution implements IEditorContribution`.
class CodeLensContribution {
  static const String ID = 'css.editor.codeLens';

  final _DisposableStore _disposables = _DisposableStore();
  final _DisposableStore _localToDispose = _DisposableStore();
  final List<dynamic> _lenses = <dynamic>[];

  late final dynamic _provideCodeLensDebounce;
  late final dynamic _resolveCodeLensesDebounce;
  late final dynamic _resolveCodeLensesScheduler;

  dynamic _getCodeLensModelPromise;
  final _DisposableStore _oldCodeLensModels = _DisposableStore();
  dynamic _currentCodeLensModel;
  dynamic _resolveCodeLensesPromise;

  final dynamic _editor;
  final dynamic _languageFeaturesService;
  final dynamic _commandService;
  final dynamic _notificationService;
  final dynamic _codeLensCache;

  CodeLensContribution(
    this._editor,
    this._languageFeaturesService,
    dynamic debounceService,
    this._commandService,
    this._notificationService,
    this._codeLensCache,
  ) {
    _provideCodeLensDebounce = codelensControllerDebounceFor(
        debounceService,
        _languageFeaturesService.codeLensProvider,
        'CodeLensProvide',
        <String, Object?>{'min': 250});
    _resolveCodeLensesDebounce = codelensControllerDebounceFor(
        debounceService,
        _languageFeaturesService.codeLensProvider,
        'CodeLensResolve',
        <String, Object?>{'min': 250, 'salt': 'resolve'});
    _resolveCodeLensesScheduler = codelensControllerCreateScheduler(
        () => _resolveCodeLensesInViewport(),
        codelensControllerDebounceDefault(_resolveCodeLensesDebounce));

    _disposables.add((_editor as dynamic)
        .onDidChangeModel(() => _onModelChange()));
    _disposables.add((_editor as dynamic)
        .onDidChangeModelLanguage(() => _onModelChange()));
    _disposables.add((_editor as dynamic).onDidChangeConfiguration((dynamic e) {
      if ((e as dynamic).hasChanged(EditorOption.fontInfo) ||
          e.hasChanged(EditorOption.codeLensFontSize) ||
          e.hasChanged(EditorOption.codeLensFontFamily)) {
        _updateLensStyle();
      }
      if (e.hasChanged(EditorOption.codeLens)) {
        _onModelChange();
      }
    }));
    _disposables.add(_languageFeaturesService.codeLensProvider
        .onDidChange(() => _onModelChange()));
    _onModelChange();

    _updateLensStyle();
  }

  void dispose() {
    _localDispose();
    _localToDispose.dispose();
    _disposables.dispose();
    (_resolveCodeLensesScheduler as dynamic).dispose();
    _oldCodeLensModels.dispose();
    if (_currentCodeLensModel != null) {
      (_currentCodeLensModel as dynamic).dispose();
    }
  }

  /// 1:1: `private _getLayoutInfo()`.
  Map<String, Object?> _getLayoutInfo() {
    final num lineHeightFactor = mathMax(
        1.3,
        (_editor as dynamic).getOption(EditorOption.lineHeight) /
            (_editor as dynamic).getOption(EditorOption.fontSize));
    num fontSize = (_editor as dynamic).getOption(EditorOption.codeLensFontSize);
    if (fontSize == 0 || fontSize < 5) {
      fontSize = (((_editor as dynamic).getOption(EditorOption.fontSize) * .9) as num)
          .toInt();
    }
    return <String, Object?>{
      'fontSize': fontSize,
      'codeLensHeight': (fontSize * lineHeightFactor).toInt(),
    };
  }

  /// 1:1: `private _updateLensStyle()`.
  void _updateLensStyle() {
    final Map<String, Object?> layout = _getLayoutInfo();
    final Object codeLensHeight = layout['codeLensHeight'] as Object;
    final Object fontSize = layout['fontSize'] as Object;
    final Object? fontFamily =
        (_editor as dynamic).getOption(EditorOption.codeLensFontFamily);
    final dynamic editorFontInfo =
        (_editor as dynamic).getOption(EditorOption.fontInfo);
    final dynamic style = (_editor as dynamic).getContainerDomNode().style;

    style.setProperty(
        '--vscode-editorCodeLens-lineHeight', '${codeLensHeight}px');
    style.setProperty('--vscode-editorCodeLens-fontSize', '${fontSize}px');
    style.setProperty('--vscode-editorCodeLens-fontFeatureSettings',
        codelensControllerFontFeatureSettings(editorFontInfo));

    if (fontFamily != null && fontFamily != '') {
      style.setProperty('--vscode-editorCodeLens-fontFamily', fontFamily);
      style.setProperty('--vscode-editorCodeLens-fontFamilyDefault',
          codelensControllerDefaultFontFamily);
    }

    (_editor as dynamic).changeViewZones((dynamic accessor) {
      for (final dynamic lens in _lenses) {
        lens.updateHeight(codeLensHeight, accessor);
      }
    });
  }

  /// 1:1: `private _localDispose()`.
  void _localDispose() {
    if (_getCodeLensModelPromise != null) {
      (_getCodeLensModelPromise as dynamic).cancel();
      _getCodeLensModelPromise = null;
    }
    if (_resolveCodeLensesPromise != null) {
      (_resolveCodeLensesPromise as dynamic).cancel();
      _resolveCodeLensesPromise = null;
    }
    _localToDispose.clear();
    _oldCodeLensModels.clear();
    if (_currentCodeLensModel != null) {
      (_currentCodeLensModel as dynamic).dispose();
    }
  }

  /// 1:1: `private _onModelChange()`.
  void _onModelChange() {
    _localDispose();

    final dynamic model = (_editor as dynamic).getModel();
    if (model == null) {
      return;
    }
    if ((_editor as dynamic).getOption(EditorOption.codeLens) == false ||
        (model as dynamic).isTooLargeForTokenization() == true) {
      return;
    }

    final dynamic cachedLenses = _codeLensCache.get(model);
    if (cachedLenses != null) {
      _renderCodeLensSymbols(cachedLenses);
    }

    if (!(_languageFeaturesService.codeLensProvider.has(model) as bool)) {
      if (cachedLenses != null) {
        codelensControllerDisposableTimeout(() {
          final dynamic cachedLensesNow = _codeLensCache.get(model);
          if (identical(cachedLenses, cachedLensesNow)) {
            _codeLensCache.delete(model);
            _onModelChange();
          }
        }, 30 * 1000, _localToDispose);
      }
      return;
    }

    dynamic scheduler;
    for (final dynamic provider
        in (_languageFeaturesService.codeLensProvider.all(model) as List)) {
      if ((provider as dynamic).onDidChange != null) {
        final dynamic registration =
            provider.onDidChange(() => (scheduler as dynamic).schedule());
        _localToDispose.add(registration);
      }
    }

    scheduler = codelensControllerCreateScheduler(() {
      final int t1 = codelensControllerNow();

      if (_getCodeLensModelPromise != null) {
        (_getCodeLensModelPromise as dynamic).cancel();
      }
      _getCodeLensModelPromise = codelensControllerCreateCancelablePromise(
          (dynamic token) => codelensControllerGetCodeLensModel(
              _languageFeaturesService.codeLensProvider, model, token));
      (_getCodeLensModelPromise as dynamic).then((dynamic result) {
        if (_currentCodeLensModel != null) {
          _oldCodeLensModels.add(_currentCodeLensModel);
        }
        _currentCodeLensModel = result;

        _codeLensCache.put(model, result);

        final Object newDelay = (_provideCodeLensDebounce as dynamic)
            .update(model, codelensControllerNow() - t1);
        scheduler.delay = newDelay;

        _renderCodeLensSymbols(result);
        _resolveCodeLensesInViewportSoon();
      }, codelensControllerOnUnexpectedError);
    }, (_provideCodeLensDebounce as dynamic).get(model));

    _localToDispose.add(scheduler);
    _localToDispose.add(_Disposable.from(
        () => (_resolveCodeLensesScheduler as dynamic).cancel()));
    _localToDispose.add((_editor as dynamic).onDidChangeModelContent((dynamic _) {
      (_editor as dynamic).changeDecorations((dynamic decorationsAccessor) {
        (_editor as dynamic).changeViewZones((dynamic viewZonesAccessor) {
          final List<dynamic> toDispose = <dynamic>[];
          int lastLensLineNumber = -1;

          for (final dynamic lens in _lenses) {
            if (lens.isValid() == false ||
                lastLensLineNumber == lens.getLineNumber()) {
              toDispose.add(lens);
            } else {
              lens.update(viewZonesAccessor);
              lastLensLineNumber = lens.getLineNumber();
            }
          }

          final dynamic helper = codelensControllerCreateCodeLensHelper();
          for (final dynamic lens in toDispose) {
            lens.dispose(helper, viewZonesAccessor);
            _lenses.removeAt(_lenses.indexOf(lens));
          }
          helper.commit(decorationsAccessor);
        });
      });

      scheduler.schedule();

      (_resolveCodeLensesScheduler as dynamic).cancel();
      if (_resolveCodeLensesPromise != null) {
        (_resolveCodeLensesPromise as dynamic).cancel();
        _resolveCodeLensesPromise = null;
      }
    }));
    _localToDispose.add((_editor as dynamic)
        .onDidFocusEditorText((dynamic _) => scheduler.schedule()));
    _localToDispose.add((_editor as dynamic)
        .onDidBlurEditorText((dynamic _) => scheduler.cancel()));
    _localToDispose.add((_editor as dynamic).onDidScrollChange((dynamic e) {
      if (e.scrollTopChanged == true && _lenses.isNotEmpty) {
        _resolveCodeLensesInViewportSoon();
      }
    }));
    _localToDispose.add((_editor as dynamic)
        .onDidLayoutChange((dynamic _) => _resolveCodeLensesInViewportSoon()));
    _localToDispose.add(_Disposable.from(() {
      final dynamic modelNow = (_editor as dynamic).getModel();
      if (modelNow != null) {
        final dynamic scrollState =
            codelensControllerCaptureScrollState(_editor);
        (_editor as dynamic).changeDecorations((dynamic decorationsAccessor) {
          (_editor as dynamic).changeViewZones((dynamic viewZonesAccessor) {
            _disposeAllLenses(decorationsAccessor, viewZonesAccessor);
          });
        });
        scrollState.restore(_editor);
      } else {
        _disposeAllLenses(null, null);
      }
    }));
    _localToDispose.add((_editor as dynamic).onMouseDown((dynamic e) {
      if (e.target.type != MouseTargetType.CONTENT_WIDGET) {
        return;
      }
      dynamic target = e.target.element;
      if (target != null && target.tagName == 'SPAN') {
        target = target.parentElement;
      }
      if (target != null && target.tagName == 'A') {
        for (final dynamic lens in _lenses) {
          final dynamic command = lens.getCommand(target);
          if (command != null) {
            (_commandService as dynamic)
                .executeCommand(
                    command.id, (command.arguments as List<Object?>?) ?? <Object?>[])
                .catchError((Object err) =>
                    (_notificationService as dynamic).error(err));
            break;
          }
        }
      }
    }));
    scheduler.schedule();
  }

  /// 1:1: `private _disposeAllLenses(...)`.
  void _disposeAllLenses(dynamic decChangeAccessor, dynamic viewZoneChangeAccessor) {
    final dynamic helper = codelensControllerCreateCodeLensHelper();
    for (final dynamic lens in _lenses) {
      lens.dispose(helper, viewZoneChangeAccessor);
    }
    if (decChangeAccessor != null) {
      helper.commit(decChangeAccessor);
    }
    _lenses.clear();
  }

  /// 1:1: `private _renderCodeLensSymbols(symbols)`.
  void _renderCodeLensSymbols(dynamic symbols) {
    if (!(_editor as dynamic).hasModel()) {
      return;
    }

    final int maxLineNumber = (_editor as dynamic).getModel().getLineCount();
    final List<List<dynamic>> groups = <List<dynamic>>[];
    List<dynamic>? lastGroup;

    for (final dynamic symbol in symbols.lenses) {
      final int line = symbol.symbol.range.startLineNumber;
      if (line < 1 || line > maxLineNumber) {
        continue;
      } else if (lastGroup != null &&
          lastGroup[lastGroup.length - 1].symbol.range.startLineNumber == line) {
        lastGroup.add(symbol);
      } else {
        lastGroup = <dynamic>[symbol];
        groups.add(lastGroup);
      }
    }

    if (groups.isEmpty && _lenses.isEmpty) {
      return;
    }

    final dynamic scrollState = codelensControllerCaptureScrollState(_editor);
    final Map<String, Object?> layoutInfo = _getLayoutInfo();

    (_editor as dynamic).changeDecorations((dynamic decorationsAccessor) {
      (_editor as dynamic).changeViewZones((dynamic viewZoneAccessor) {
        final dynamic helper = codelensControllerCreateCodeLensHelper();
        int codeLensIndex = 0;
        int groupsIndex = 0;

        while (groupsIndex < groups.length && codeLensIndex < _lenses.length) {
          final int symbolsLineNumber =
              groups[groupsIndex][0].symbol.range.startLineNumber;
          final int codeLensLineNumber =
              _lenses[codeLensIndex].getLineNumber();

          if (codeLensLineNumber < symbolsLineNumber) {
            _lenses[codeLensIndex].dispose(helper, viewZoneAccessor);
            _lenses.removeAt(codeLensIndex);
          } else if (codeLensLineNumber == symbolsLineNumber) {
            _lenses[codeLensIndex]
                .updateCodeLensSymbols(groups[groupsIndex], helper);
            groupsIndex++;
            codeLensIndex++;
          } else {
            _lenses.insert(
                codeLensIndex,
                codelensControllerCreateCodeLensWidget(
                    groups[groupsIndex],
                    _editor,
                    helper,
                    viewZoneAccessor,
                    layoutInfo['codeLensHeight'] as Object,
                    () => _resolveCodeLensesInViewportSoon()));
            codeLensIndex++;
            groupsIndex++;
          }
        }

        while (codeLensIndex < _lenses.length) {
          _lenses[codeLensIndex].dispose(helper, viewZoneAccessor);
          _lenses.removeAt(codeLensIndex);
        }

        while (groupsIndex < groups.length) {
          _lenses.add(codelensControllerCreateCodeLensWidget(
              groups[groupsIndex],
              _editor,
              helper,
              viewZoneAccessor,
              layoutInfo['codeLensHeight'] as Object,
              () => _resolveCodeLensesInViewportSoon()));
          groupsIndex++;
        }

        helper.commit(decorationsAccessor);
      });
    });

    scrollState.restore(_editor);
  }

  /// 1:1: `private _resolveCodeLensesInViewportSoon()`.
  void _resolveCodeLensesInViewportSoon() {
    final dynamic model = (_editor as dynamic).getModel();
    if (model != null) {
      (_resolveCodeLensesScheduler as dynamic).schedule();
    }
  }

  /// 1:1: `private _resolveCodeLensesInViewport()`.
  void _resolveCodeLensesInViewport() {
    if (_resolveCodeLensesPromise != null) {
      (_resolveCodeLensesPromise as dynamic).cancel();
      _resolveCodeLensesPromise = null;
    }

    final dynamic model = (_editor as dynamic).getModel();
    if (model == null) {
      return;
    }

    final List<dynamic> toResolve = <dynamic>[];
    final List<dynamic> lenses = <dynamic>[];
    for (final dynamic lens in _lenses) {
      final dynamic request = lens.computeIfNecessary(model);
      if (request != null) {
        toResolve.add(request);
        lenses.add(lens);
      }
    }

    if (toResolve.isEmpty) {
      _oldCodeLensModels.clear();
      return;
    }

    final int t1 = codelensControllerNow();

    final dynamic resolvePromise = codelensControllerCreateCancelablePromise(
        (dynamic token) async {
      final List<Future<void>> promises = <Future<void>>[];

      for (int i = 0; i < toResolve.length; i++) {
        final List<dynamic> request = toResolve[i] as List<dynamic>;
        final List<dynamic> resolvedSymbols =
            List<dynamic>.filled(request.length, null);
        final List<Future<void>> inner = <Future<void>>[];

        for (int j = 0; j < request.length; j++) {
          final dynamic item = request[j];
          if ((item.symbol as dynamic).command == null &&
              (item.provider as dynamic).resolveCodeLens != null) {
            final Completer<dynamic> resolved = Completer<dynamic>();
            Future.sync(
                    () => item.provider.resolveCodeLens(model, item.symbol, token))
                .then((dynamic symbol) {
              resolvedSymbols[j] = symbol;
              Future<void>.microtask(() => resolved.complete(symbol));
            }, onError: (Object e, StackTrace s) {
              codelensControllerOnUnexpectedExternalError(e);
              Future<void>.microtask(() => resolved.completeError(e));
            });
            inner.add(resolved.future);
          } else {
            resolvedSymbols[j] = item.symbol;
            final Completer<void> resolved = Completer<void>();
            Future<void>.microtask(() => resolved.complete());
            inner.add(resolved.future);
          }
        }

        promises.add(Future.wait(inner).then((dynamic _) {
          if (!token.isCancellationRequested && !lenses[i].isDisposed()) {
            lenses[i].updateCommands(resolvedSymbols);
          }
        }));
      }

      return Future.wait(promises);
    });
    _resolveCodeLensesPromise = resolvePromise;

    (resolvePromise as dynamic).then((dynamic _) {
      final Object newDelay = (_resolveCodeLensesDebounce as dynamic)
          .update(model, codelensControllerNow() - t1);
      (_resolveCodeLensesScheduler as dynamic).delay = newDelay;

      if (_currentCodeLensModel != null) {
        _codeLensCache.put(model, _currentCodeLensModel);
      }
      _oldCodeLensModels.clear();
      if (identical(resolvePromise, _resolveCodeLensesPromise)) {
        _resolveCodeLensesPromise = null;
      }
    }, (Object err) {
      codelensControllerOnUnexpectedError(err);
      if (identical(resolvePromise, _resolveCodeLensesPromise)) {
        _resolveCodeLensesPromise = null;
      }
    });
  }

  /// 1:1: `async getModel(): Promise<CodeLensModel | undefined>`.
  Future<dynamic> getModel() async {
    if (_getCodeLensModelPromise != null) {
      await codelensControllerAwaitPromise(_getCodeLensModelPromise);
    }
    if (_resolveCodeLensesPromise != null) {
      await codelensControllerAwaitPromise(_resolveCodeLensesPromise);
    }
    return _currentCodeLensModel != null &&
            (_currentCodeLensModel as dynamic).isDisposed == true
        ? null
        : _currentCodeLensModel;
  }
}

double mathMax(double a, double b) => a > b ? a : b;

/// 1:1: `registerEditorAction(class ShowLensesInCurrentLine extends EditorAction {...})`.
class ShowLensesInCurrentLine {
  ShowLensesInCurrentLine()
      : _opts = <String, Object?>{
          'id': 'codelens.showLensesInCurrentLine',
          'precondition': codelensControllerHasCodeLensProvider,
          'label': codelensControllerLocalize2(
              'showLensOnLine', 'Show CodeLens Commands for Current Line'),
        };

  final Map<String, Object?> _opts;

  /// 1:1: the `EditorAction` constructor options.
  Map<String, Object?> get opts => _opts;

  /// 1:1: `async run(accessor, editor)`.
  Future<void> run(dynamic accessor, dynamic editor) async {
    if (!editor.hasModel()) {
      return;
    }

    final dynamic quickInputService =
        accessor.get(codelensControllerQuickInputService);
    final dynamic commandService =
        accessor.get(codelensControllerCommandService);
    final dynamic notificationService =
        accessor.get(codelensControllerNotificationService);

    final int lineNumber = editor.getSelection().positionLineNumber;
    final dynamic codelensController =
        editor.getContribution(CodeLensContribution.ID);
    if (codelensController == null) {
      return;
    }

    final dynamic model = await codelensController.getModel();
    if (model == null) {
      return;
    }

    final List<Map<String, Object?>> items = <Map<String, Object?>>[];
    for (final dynamic lens in model.lenses) {
      if (lens.symbol.command != null &&
          lens.symbol.range.startLineNumber == lineNumber) {
        items.add(<String, Object?>{
          'label': lens.symbol.command.title,
          'command': lens.symbol.command,
        });
      }
    }

    if (items.isEmpty) {
      return;
    }

    final dynamic item = await quickInputService.pick(items, <String, Object?>{
      'canPickMany': false,
      'placeHolder':
          codelensControllerLocalize('placeHolder', 'Select a command'),
    });
    if (item == null) {
      return;
    }

    dynamic command = item['command'];

    if (model.isDisposed == true) {
      final dynamic newModel = await codelensController.getModel();
      dynamic newLens;
      if (newModel != null) {
        for (final dynamic candidate in newModel.lenses) {
          if (candidate.symbol.range.startLineNumber == lineNumber &&
              candidate.symbol.command?.title == command.title) {
            newLens = candidate;
            break;
          }
        }
      }
      if (newLens == null || newLens.symbol.command == null) {
        return;
      }
      command = newLens.symbol.command;
    }

    try {
      await commandService.executeCommand(
          command.id, (command.arguments as List<Object?>?) ?? <Object?>[]);
    } catch (err) {
      notificationService.error(err);
    }
  }
}

/// 1:1: the TS module side effects. Importing this library has no executable
/// top-level statements; hosts/tests call this explicitly.
void registerCodelensController() {
  codelensControllerRegisterEditorContribution(
      CodeLensContribution.ID,
      CodeLensContribution,
      codelensControllerAfterFirstRender);
  codelensControllerRegisterEditorAction(ShowLensesInCurrentLine);
}
