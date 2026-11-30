// 1:1 replay of editor/contrib/codelens/browser/codelensController.ts (541 lines)
// against truth produced by tool/ts2dart/_batch754_truth.cjs (real TS + fake
// async / errors / lifecycle / editor / DOM / services / widgets modules).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/codelens/browser/codelens_controller.dart'
    as p;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch754_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) =>
          MapEntry<String, Object?>(key.toString(), _norm(v)),
    );
  }
  return value;
}

Object? _idOf(Object? o) => (o as dynamic).id;

String _errText(Object? e) {
  if (e is Map && e['message'] != null) return e['message'].toString();
  if (e is String) return e;
  if (e == null) return 'null';
  // Fake errors are plain maps with a `message` key.
  try {
    final dynamic message = (e as dynamic).message;
    if (message != null) return message.toString();
  } catch (_) {}
  return e.toString();
}

// ---------------------------------------------------------------------------
// Resettable fake environment
// ---------------------------------------------------------------------------
class _Env {
  late List<Object?> log;
  late List<dynamic> providers;
  late List<_Scheduler> schedulers;
  late List<_Promise> promises;
  late List<_Timeout> timeouts;
  late List<_Widget> widgets;
  late List<_LensModel> lensModels;
  late List<dynamic> errors;
  late Map<String, Object?> editorOptions;
  late List<dynamic> invalidLines;
  late Map<int, List<dynamic>> widgetRequests;
  late Map<int, dynamic> widgetCommands;
  late List<dynamic> providerRegistryHandlers;
  late List<dynamic> nextLenses;
  Object? model;
  Object? cached;
  Object? providerChangeHandler;
  Object? commandError;
  Object? pickResult;
  Object? quickInput;
  Object? command;
  Object? notification;
  Object? contribution;
  int lineNumber = 2;

  void reset() {
    log = <Object?>[];
    providers = <dynamic>[];
    schedulers = <_Scheduler>[];
    promises = <_Promise>[];
    timeouts = <_Timeout>[];
    widgets = <_Widget>[];
    lensModels = <_LensModel>[];
    errors = <dynamic>[];
    editorOptions = <String, Object?>{
      'lineHeight': 19,
      'fontSize': 14,
      'codeLensFontSize': 0,
      'codeLensFontFamily': '',
      'fontInfo': <String, Object?>{'fontFeatureSettings': '"kern" 1'},
      'codeLens': true,
    };
    invalidLines = <dynamic>[];
    widgetRequests = <int, List<dynamic>>{};
    widgetCommands = <int, dynamic>{};
    providerRegistryHandlers = <dynamic>[];
    nextLenses = <dynamic>[];
    model = null;
    cached = null;
    providerChangeHandler = null;
    commandError = null;
    pickResult = null;
    quickInput = null;
    command = null;
    notification = null;
    contribution = null;
    lineNumber = 2;
  }

  void add(String kind, Object? payload) => log.add(<Object?>[kind, payload]);

  _Scheduler newScheduler(void Function() fn, Object delay) {
    final _Scheduler scheduler =
        _Scheduler('sched${schedulers.length}', fn, delay, this);
    schedulers.add(scheduler);
    add('schedCreate', <Object?>[scheduler.id, delay]);
    return scheduler;
  }

  _Promise newPromise(Future<dynamic> Function(dynamic token) executor) {
    final String id = 'promise${promises.length}';
    add('cancelableCreate', <Object?>[id]);
    final _Promise promise = _Promise(id, executor, this);
    promises.add(promise);
    return promise;
  }

  Map<String, Object?> state() => <String, Object?>{
        'log': log,
        'widgets': widgets
            .map((_Widget w) => <Object?>[w.line, w.height, w.disposed])
            .toList(),
        'schedulers': schedulers
            .map((_Scheduler s) =>
                <Object?>[s.id, s.delayValue, s.disposed])
            .toList(),
        'lensModels': lensModels
            .map((_LensModel m) => <Object?>[
                  m.lenses
                      .map((dynamic l) =>
                          (l as dynamic).symbol.range.startLineNumber)
                      .toList(),
                  m.isDisposed,
                ])
            .toList(),
        'cachedLenses': cached == null
            ? null
            : (cached as dynamic).lenses
                .map((dynamic l) =>
                    (l as dynamic).symbol.range.startLineNumber)
                .toList(),
        'pendingPromises': promises
            .map((_Promise pr) => <Object?>[pr.id, pr.cancelled])
            .toList(),
      };
}

class _Disposable {
  _Disposable(this._fn);
  final void Function() _fn;
  void dispose() => _fn();
}

class _Scheduler {
  _Scheduler(this.id, this.fn, Object delay, this.env) : delayValue = delay;
  final String id;
  final void Function() fn;
  final _Env env;
  Object delayValue;
  bool disposed = false;

  set delay(Object value) {
    delayValue = value;
    env.add('schedDelay', <Object?>[id, value]);
  }

  void schedule() => env.add('schedSchedule', <Object?>[id]);
  void cancel() => env.add('schedCancel', <Object?>[id]);
  void dispose() {
    disposed = true;
    env.add('schedDispose', <Object?>[id]);
  }

  void fire() {
    env.add('schedFire', <Object?>[id]);
    if (!disposed) fn();
  }
}

class _Token {
  _Token(this.promise);
  final _Promise promise;
  bool get isCancellationRequested => promise.cancelled;
}

class _Promise implements p.CodelensCancelablePromise {
  _Promise(this.id, Future<dynamic> Function(dynamic token) executor, this.env) {
    _token = _Token(this);
    _future = Future.sync(() => executor(_token));
  }

  final String id;
  final _Env env;
  bool cancelled = false;
  late final _Token _token;
  late final Future<dynamic> _future;

  @override
  Future<dynamic> get promise => _future;

  @override
  bool get isCancellationRequested => cancelled;

  @override
  void then(void Function(dynamic value) onOk,
          void Function(Object error) onError) =>
      _future.then(onOk, onError: onError);

  @override
  void cancel() {
    cancelled = true;
    env.add('cancelPromise', <Object?>[id]);
  }
}

class _Timeout {
  _Timeout(this.id, this.fn);
  final String id;
  final void Function() fn;
}

class _LensModel {
  _LensModel(this.lenses, this.env);
  final List<dynamic> lenses;
  final _Env env;
  bool isDisposed = false;

  void dispose() {
    isDisposed = true;
    env.add('lensModelDispose', <Object?>[
      lenses.map((dynamic l) => (l as dynamic).symbol.range.startLineNumber).toList(),
    ]);
  }
}

class _Helper {
  _Helper(this.env);
  final _Env env;
  void commit(dynamic accessor) => env.add('helperCommit', <Object?>[]);
}

class _Widget {
  _Widget(this.env, this.symbols, this.height) {
    line = (symbols[0] as dynamic).symbol.range.startLineNumber as int;
    valid = !env.invalidLines.contains(line);
    env.widgets.add(this);
    env.add('widgetCreate', <Object?>[
      symbols
          .map((dynamic s) => (s as dynamic).symbol.range.startLineNumber)
          .toList(),
      height,
    ]);
  }

  final _Env env;
  final List<dynamic> symbols;
  final Object height;
  late final int line;
  late final bool valid;
  bool disposed = false;

  int getLineNumber() => line;
  void updateHeight(Object height, dynamic accessor) =>
      env.add('widgetUpdateHeight', <Object?>[line, height]);
  void update(dynamic accessor) => env.add('widgetUpdate', <Object?>[line]);
  void updateCodeLensSymbols(List<dynamic> symbols, dynamic helper) =>
      env.add('widgetUpdateSymbols', <Object?>[
        line,
        symbols
            .map((dynamic s) => (s as dynamic).symbol.range.startLineNumber)
            .toList(),
      ]);
  dynamic computeIfNecessary(dynamic model) {
    env.add('widgetCompute', <Object?>[line]);
    return env.widgetRequests[line];
  }

  bool isDisposed() => disposed;
  bool isValid() => valid;
  dynamic getCommand(dynamic target) {
    env.add('widgetGetCommand', <Object?>[line, (target as dynamic).tagName]);
    return env.widgetCommands[line];
  }

  void updateCommands(List<dynamic> resolvedSymbols) =>
      env.add('widgetUpdateCommands', <Object?>[
        line,
        resolvedSymbols
            .map((dynamic s) => s == null || (s as dynamic).command == null
                ? null
                : (s as dynamic).command.id)
            .toList(),
      ]);
  void dispose(dynamic helper, dynamic accessor) {
    disposed = true;
    env.add('widgetDispose', <Object?>[line]);
  }
}

class _ScrollState {
  _ScrollState(this.env);
  final _Env env;
  void restore(dynamic editor) => env.add('scrollRestore', <Object?>[]);
}

class _DebounceInfo {
  _DebounceInfo(this.env, this.name, this.kind, this.opts, this.delays);
  final _Env env;
  final String name;
  final String kind;
  final Map<String, Object?> opts;
  final Map<String, int> delays;

  Object defaultValue() {
    env.add('debounceDefault', <Object?>[name]);
    return delays[kind] as int;
  }

  Object get(dynamic model) {
    env.add('debounceGet', <Object?>[name, _idOf(model)]);
    return delays[kind] as int;
  }

  Object update(dynamic model, Object elapsed) {
    env.add('debounceUpdate', <Object?>[name, _idOf(model), elapsed]);
    delays[kind] = (opts['min'] as int) + (kind == 'resolve' ? 50 : 0);
    return delays[kind] as int;
  }
}

class _DebounceService {
  _DebounceService(this.env);
  final _Env env;
  final Map<String, int> delays = <String, int>{'provide': 250, 'resolve': 300};

  dynamic for_(dynamic registry, String name, Map<String, Object?> opts) {
    env.add('debounceFor', <Object?>[name, opts]);
    final String kind =
        name == 'CodeLensProvide' ? 'provide' : 'resolve';
    return _DebounceInfo(env, name, kind, opts, delays);
  }
}

// ---------------------------------------------------------------------------
// Per-case fixtures (all close over the freshly reset `env`)
// ---------------------------------------------------------------------------
_Editor _createEnv(_Env e, Map<String, Object?> setup) {
  e.model = setup['noModel'] == true
      ? null
      : _Model(setup['modelId'] as String? ?? 'model1',
          setup['tooLarge'] == true,
          (setup['lineCount'] as int?) ?? 100);
  e.nextLenses = (setup['lenses'] as List<dynamic>?) ?? <dynamic>[];
  e.invalidLines = (setup['invalidLines'] as List<dynamic>?) ?? <dynamic>[];
  e.widgetRequests =
      (setup['widgetRequests'] as Map<int, List<dynamic>>?) ?? <int, List<dynamic>>{};
  e.widgetCommands =
      (setup['widgetCommands'] as Map<int, dynamic>?) ?? <int, dynamic>{};
  e.cached = setup['cached'];
  if (setup['noProvider'] == true) {
    e.providers = <dynamic>[];
  } else {
    final List<dynamic> configured = (setup['providers'] as List<dynamic>?)
        ?? <dynamic>[
          _Provider('p1', setup['providerNoChange'] != true, e),
        ];
    e.providers = configured;
  }
  if (setup['codeLens'] == false) e.editorOptions['codeLens'] = false;
  if (setup['codeLensFontFamily'] != null) {
    e.editorOptions['codeLensFontFamily'] = setup['codeLensFontFamily'];
  }
  if (setup['codeLensFontSize'] != null) {
    e.editorOptions['codeLensFontSize'] = setup['codeLensFontSize'];
  }
  e.commandError = setup['commandError'];
  e.pickResult = setup['pickResult'];
  e.lineNumber = (setup['lineNumber'] as int?) ?? 2;

  final _Editor editor = _Editor(e);
  final _Registry registry = _Registry(e);
  final _DebounceService debounceService = _DebounceService(e);
  final _CommandService commandService = _CommandService(e);
  final _NotificationService notificationService = _NotificationService(e);
  final _QuickInputService quickInputService = _QuickInputService(e);
  final _Cache cache = _Cache(e);
  e.quickInput = quickInputService;
  e.command = commandService;
  e.notification = notificationService;

  final p.CodeLensContribution controller = p.CodeLensContribution(
    editor,
    _LanguageFeatures(registry),
    debounceService,
    commandService,
    notificationService,
    cache,
  );
  e.contribution = controller;
  return editor;
}

class _Model {
  _Model(this.id, this.tooLarge, this.lineCount);
  final String id;
  final bool tooLarge;
  final int lineCount;
  bool isTooLargeForTokenization() => tooLarge;
  int getLineCount() => lineCount;
}

class _Provider {
  _Provider(this.id, this.hasChange, this.env);
  final String id;
  final bool hasChange;
  final _Env env;
  dynamic onDidChange(void Function() handler) {
    env.add('providerOnDidChange', <Object?>[]);
    env.providerChangeHandler = handler;
    return _Disposable(
        () => env.add('providerOnDidChangeDispose', <Object?>[]));
  }
}

class _Registry {
  _Registry(this.env);
  final _Env env;
  bool has(dynamic model) {
    env.add('providerHas', <Object?>[_idOf(model), env.providers.length]);
    return env.providers.isNotEmpty;
  }

  List<dynamic> all(dynamic model) {
    env.add('providerAll', <Object?>[
      _idOf(model),
      env.providers.map((dynamic p) => (p as dynamic).id).toList(),
    ]);
    return env.providers;
  }

  dynamic onDidChange(void Function() handler, [dynamic thisArg]) {
    env.add('providerRegistryOnDidChange', <Object?>[]);
    env.providerRegistryHandlers.add(handler);
    return _Disposable(
        () => env.add('providerRegistryUnlisten', <Object?>[]));
  }
}

class _LanguageFeatures {
  _LanguageFeatures(this.codeLensProvider);
  final dynamic codeLensProvider;
}

class _CommandService {
  _CommandService(this.env);
  final _Env env;
  Future<Object?> executeCommand(String id, List<Object?> args) {
    env.add('executeCommand', <Object?>[id, args]);
    if (env.commandError != null) {
      return Future<Object?>.error(env.commandError as Object);
    }
    return Future<Object?>.value('ok');
  }
}

class _NotificationService {
  _NotificationService(this.env);
  final _Env env;
  void error(Object? e) => env.add('notifyError', <Object?>[_errText(e)]);
}

class _QuickInputService {
  _QuickInputService(this.env);
  final _Env env;
  Future<dynamic> pick(List<dynamic> items, Map<String, Object?> opts) {
    env.add('pick', <Object?>[
      items
          .map((dynamic item) => (item as Map<String, Object?>)['label'])
          .toList(),
      opts,
    ]);
    return Future<dynamic>.value(env.pickResult ?? items[0]);
  }
}

class _Cache {
  _Cache(this.env);
  final _Env env;
  dynamic get(dynamic model) {
    env.add('cacheGet', <Object?>[_idOf(model)]);
    return env.cached;
  }

  void put(dynamic model, dynamic result) {
    env.add('cachePut', <Object?>[
      _idOf(model),
      (result as dynamic).lenses
          .map((dynamic l) => (l as dynamic).symbol.range.startLineNumber)
          .toList(),
    ]);
    env.cached = result;
  }

  void delete(dynamic model) {
    env.add('cacheDelete', <Object?>[_idOf(model)]);
    env.cached = null;
  }
}

class _Style {
  _Style(this.env);
  final _Env env;
  void setProperty(String key, Object? value) =>
      env.add('style', <Object?>[key, value]);
}

class _DomNode {
  _DomNode(this.env) : style = _Style(env);
  final _Env env;
  final _Style style;
}

class _Editor {
  _Editor(this.env) : _styleHolder = _DomNode(env);

  final _Env env;
  final Map<String, List<dynamic>> handlers = <String, List<dynamic>>{};
  late final _DomNode _styleHolder;

  dynamic event(String name) => (dynamic handler) {
        (handlers[name] ??= <dynamic>[]).add(handler);
        env.add('listen', <Object?>[name]);
        return _Disposable(() => env.add('unlisten', <Object?>[name]));
      };

  dynamic getContainerDomNode() => _styleHolder;

  void fire(String name, [dynamic arg]) {
    final Object? logged = arg is _MouseEventFake
        ? arg.toJson()
        : arg is _ConfigChangeFake
            ? arg.toJson()
            : arg is _ScrollChangeFake
                ? arg.toJson()
                : arg;
    env.add('fire', <Object?>[name, logged]);
    for (final dynamic handler in handlers[name] ?? <dynamic>[]) {
      (handler as dynamic)(arg);
    }
  }

  dynamic getOption(Object option) {
    final Object? value = env.editorOptions[option as String];
    env.add('getOption', <Object?>[option, value]);
    return value;
  }

  dynamic onDidChangeModel(dynamic h) => event('onDidChangeModel')(h);
  dynamic onDidChangeModelLanguage(dynamic h) =>
      event('onDidChangeModelLanguage')(h);
  dynamic onDidChangeConfiguration(dynamic h) =>
      event('onDidChangeConfiguration')(h);
  dynamic onDidChangeModelContent(dynamic h) =>
      event('onDidChangeModelContent')(h);
  dynamic onDidFocusEditorText(dynamic h) => event('onDidFocusEditorText')(h);
  dynamic onDidBlurEditorText(dynamic h) => event('onDidBlurEditorText')(h);
  dynamic onDidScrollChange(dynamic h) => event('onDidScrollChange')(h);
  dynamic onDidLayoutChange(dynamic h) => event('onDidLayoutChange')(h);
  dynamic onMouseDown(dynamic h) => event('onMouseDown')(h);

  dynamic getModel() => env.model;
  bool hasModel() => env.model != null;

  void changeViewZones(void Function(dynamic accessor) fn) {
    env.add('changeViewZones', <Object?>[]);
    fn(<String, Object?>{'id': 'viewZones'});
  }

  void changeDecorations(void Function(dynamic accessor) fn) {
    env.add('changeDecorations', <Object?>[]);
    fn(<String, Object?>{'id': 'decorations'});
  }

  dynamic getSelection() => _SelectionFake(env.lineNumber);
  dynamic getContribution(String id) => env.contribution;
}

// ---------------------------------------------------------------------------
// Hooks: bind the port's injectable seams to the fakes above.
// ---------------------------------------------------------------------------
void _installHooks(_Env e) {
  p.codelensControllerRegisterEditorContribution =
      (String id, dynamic ctor, Object instantiation) {
    e.add('registerContribution', <Object?>[
      id,
      identical(ctor, p.CodeLensContribution) ? 'CodeLensContribution' : '$ctor',
      instantiation,
    ]);
  };
  p.codelensControllerRegisterEditorAction = (dynamic ctor) {
    e.add('registerAction', <Object?>[
      identical(ctor, p.ShowLensesInCurrentLine)
          ? 'ShowLensesInCurrentLine'
          : '$ctor',
      'run',
    ]);
  };
  p.codelensControllerCreateScheduler =
      (void Function() fn, Object delay) => e.newScheduler(fn, delay);
  p.codelensControllerCreateCancelablePromise =
      (Future<dynamic> Function(dynamic token) fn) => e.newPromise(fn);
  p.codelensControllerAwaitPromise = (dynamic promise) async =>
      await (promise as p.CodelensCancelablePromise).promise;
  p.codelensControllerDisposableTimeout =
      (void Function() fn, int ms, dynamic store) {
    final String id = 'timeout${e.timeouts.length}';
    e.timeouts.add(_Timeout(id, fn));
    e.add('timeout', <Object?>[id, ms]);
    store.add(_Disposable(() => e.add('timeoutDispose', <Object?>[id])));
  };
  p.codelensControllerOnUnexpectedError = (Object err) {
    e.add('unexpectedError', <Object?>[_errText(err)]);
    e.errors.add(_errText(err));
  };
  p.codelensControllerOnUnexpectedExternalError = (Object err) {
    e.add('unexpectedExternalError', <Object?>[_errText(err)]);
    e.errors.add(_errText(err));
  };
  p.codelensControllerCaptureScrollState = (dynamic editor) {
    e.add('scrollCapture', <Object?>[]);
    return _ScrollState(e);
  };
  p.codelensControllerGetCodeLensModel =
      (dynamic registry, dynamic model, dynamic token) async {
    e.add('getCodeLensModel', <Object?>[
      _idOf(model),
      (token as dynamic).isCancellationRequested,
    ]);
    final _LensModel lensModel = _LensModel(e.nextLenses, e);
    e.lensModels.add(lensModel);
    return lensModel;
  };
  p.codelensControllerCreateCodeLensHelper = () => _Helper(e);
  p.codelensControllerCreateCodeLensWidget =
      (List<dynamic> symbols, dynamic editor, dynamic helper,
              dynamic viewZoneAccessor, Object codeLensHeight,
              void Function() onChanged) =>
          _Widget(e, symbols, codeLensHeight);
  p.codelensControllerFontFeatureSettings = (dynamic fontInfo) =>
      (fontInfo as Map<String, Object?>)['fontFeatureSettings'];
  p.codelensControllerNow = () => 1000;
}

_CommandFake? _commandOf(Map<String, Object?>? spec) {
  if (spec == null) return null;
  return _CommandFake(
    spec['id'] as String,
    (spec['arguments'] as List<Object?>?) ?? <Object?>[],
    spec['title'] as String?,
  );
}

_LensFake _lens(int line, {Map<String, Object?>? command, bool resolve = true,
    Map<String, Object?>? resolvedCommand}) {
  final _RangeFake range = _RangeFake(line);
  final _SymbolFake symbol = _SymbolFake(range, _commandOf(command));
  final dynamic Function(dynamic, dynamic, dynamic)? resolveFn = resolve
      ? (dynamic model, dynamic sym, dynamic token) {
          final _Env e = _currentEnv!;
          final _SymbolFake fakeSymbol = sym as _SymbolFake;
          e.add('resolveCodeLens', <Object?>[
            _idOf(model),
            fakeSymbol.range.startLineNumber,
            (token as dynamic).isCancellationRequested,
          ]);
          return _SymbolFake(
            fakeSymbol.range,
            _commandOf(resolvedCommand) ??
                _CommandFake('resolved.cmd', <Object?>['r']),
          );
        }
      : null;
  return _LensFake(symbol, _ProviderFake(resolveFn));
}

_Env? _currentEnv;

class _CommandFake {
  _CommandFake(this.id, this.arguments, [this.title]);
  final String id;
  final List<Object?> arguments;
  final String? title;
}

class _RangeFake {
  _RangeFake(this.startLineNumber);
  final int startLineNumber;
}

class _SymbolFake {
  _SymbolFake(this.range, this.command);
  final _RangeFake range;
  final _CommandFake? command;
}

class _ProviderFake {
  _ProviderFake(this.resolveCodeLens);
  final dynamic Function(dynamic model, dynamic symbol, dynamic token)?
      resolveCodeLens;
}

class _LensFake {
  _LensFake(this.symbol, this.provider);
  final _SymbolFake symbol;
  final _ProviderFake provider;
  void dispose() {}
}

class _MouseTargetFake {
  _MouseTargetFake(this.type, this.element);
  final int type;
  final dynamic element;
}

class _SelectionFake {
  _SelectionFake(this.positionLineNumber);
  final int positionLineNumber;
}

class _AccessorFake {
  _AccessorFake(this.services);
  final Map<Object, dynamic> services;
  dynamic get(Object? id) => services[id];
}

class _ConfigChangeFake {
  _ConfigChangeFake(this._changed);
  final Set<Object?> _changed;
  bool hasChanged(Object? option) => _changed.contains(option);
  Map<String, Object?> toJson() => <String, Object?>{};
}

class _ScrollChangeFake {
  _ScrollChangeFake(this.scrollTopChanged);
  final bool scrollTopChanged;
  Map<String, Object?> toJson() => <String, Object?>{
        'scrollTopChanged': scrollTopChanged,
      };
}

class _MouseEventFake {
  _MouseEventFake(this.target);
  final _MouseTargetFake target;
  Map<String, Object?> toJson() => <String, Object?>{
        'target': <String, Object?>{
          'type': target.type,
          'element': target.element is _ElementFake
              ? (target.element as _ElementFake).toJson()
              : target.element,
        },
      };
}

class _ElementFake {
  _ElementFake(this.tagName, [this.parentElement]);
  final String tagName;
  final _ElementFake? parentElement;
  Map<String, Object?> toJson() => <String, Object?>{
        'tagName': tagName,
        if (parentElement != null) 'parentElement': parentElement!.toJson(),
      };
}

class _CachedLensModel {
  _CachedLensModel(this.lenses);
  final List<dynamic> lenses;
  bool isDisposed = false;
  void dispose() {}
}

_CachedLensModel _lensModel(List<dynamic> lenses) => _CachedLensModel(lenses);

Future<void> _settle() async {
  for (int i = 0; i < 8; i++) await Future<void>.value();
  await Future<void>.delayed(Duration.zero);
  for (int i = 0; i < 4; i++) await Future<void>.value();
}

void _fire(_Env e, int index) => e.schedulers[index].fire();

void main() {
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    expected[entry[0] as String] = entry[1];
  }

  test('all replay cases match TS truth', () async {
    for (final String name in expected.keys) {
      final Map<String, Object?> actual = await _case(name);
      final String encoded = (((expected[name] as Map<String, Object?>)['asserts']
              as List<Object?>)[0] as List<Object?>)[1] as String;
      expect(_norm(actual), equals(_norm(jsonDecode(encoded))), reason: name);
    }
  });
}

// Case bodies: each returns the final observed state.
const Set<String> _getModelNames = <String>{'noModel', 'getModelAfterProvide'};

Future<Object?> _getModelResult(_Env e) async {
  final dynamic model = await (e.contribution as p.CodeLensContribution).getModel();
  if (model == null) return null;
  if (model is List) return model;
  final dynamic lenses = model.lenses;
  return (lenses as List)
      .map((dynamic l) => (l as dynamic).symbol.range.startLineNumber)
      .toList();
}

Future<Map<String, Object?>> _case(String name) async {
  final _Env e = _Env()..reset();
  _currentEnv = e;
  _installHooks(e);
  p.registerCodelensController();
  late final _Editor editor;

  switch (name) {
    case 'noModel':
      editor = _createEnv(e, <String, Object?>{'noModel': true});
      _fire(e, 0);
      await _settle();
      break;
    case 'modelWithoutProvider':
      editor = _createEnv(e, <String, Object?>{
        'cached': _lensModel(<dynamic>[_lens(3)]),
      });
      await _settle();
      break;
    case 'modelWithProvider':
      editor = _createEnv(e, <String, Object?>{
        'lenses': <dynamic>[_lens(1)],
      });
      await _settle();
      if (e.providerChangeHandler != null) {
        (e.providerChangeHandler as dynamic)();
      }
      break;
    case 'provideAndRender':
      editor = _createEnv(e, <String, Object?>{
        'lenses': <dynamic>[
          _lens(2, command: <String, Object?>{'id': 'cmd.a', 'arguments': <Object?>[]}),
          _lens(2, command: <String, Object?>{'id': 'cmd.b', 'arguments': <Object?>[]}),
          _lens(5),
          _lens(999),
        ],
      });
      await _settle();
      _fire(e, 1);
      await _settle();
      break;
    case 'resolveCommands':
      editor = _createEnv(e, <String, Object?>{
        'lenses': <dynamic>[_lens(2), _lens(5)],
        'widgetRequests': <int, List<dynamic>>{
          2: <dynamic>[
            _lens(2),
            _lens(2, resolvedCommand: <String, Object?>{'id': 'cmd.second', 'arguments': <Object?>[]}),
          ],
          5: <dynamic>[_lens(5, resolve: false)],
        },
      });
      await _settle();
      _fire(e, 1);
      await _settle();
      _fire(e, 0);
      await _settle();
      break;
    case 'contentChange':
      editor = _createEnv(e, <String, Object?>{
        'lenses': <dynamic>[_lens(2), _lens(4)],
        'invalidLines': <dynamic>[2],
        'widgetRequests': <int, List<dynamic>>{4: <dynamic>[_lens(4)]},
      });
      await _settle();
      _fire(e, 1);
      await _settle();
      editor.fire('onDidChangeModelContent', null);
      await _settle();
      break;
    case 'mouseDownExecute':
      editor = _createEnv(e, <String, Object?>{
        'lenses': <dynamic>[_lens(2)],
        'widgetCommands': <int, dynamic>{
          2: _CommandFake('cmd.click', <Object?>[1, 'x']),
        },
      });
      await _settle();
      _fire(e, 1);
      await _settle();
      editor.fire('onMouseDown',
          _MouseEventFake(_MouseTargetFake(9, _ElementFake('A'))));
      await _settle();
      break;
    case 'mouseDownExecuteError':
      editor = _createEnv(e, <String, Object?>{
        'lenses': <dynamic>[_lens(2)],
        'widgetCommands': <int, dynamic>{
          2: _CommandFake('cmd.bad', <Object?>[]),
        },
        'commandError': <String, Object?>{'message': 'boom'},
      });
      await _settle();
      _fire(e, 1);
      await _settle();
      editor.fire('onMouseDown', _MouseEventFake(_MouseTargetFake(
          9, _ElementFake('SPAN', _ElementFake('A')))));
      await _settle();
      break;
    case 'configurationChange':
      editor = _createEnv(e, <String, Object?>{
        'lenses': <dynamic>[_lens(7)],
        'codeLensFontFamily': 'Menlo',
        'codeLensFontSize': 18,
      });
      await _settle();
      editor.fire('onDidChangeConfiguration',
          _ConfigChangeFake(<Object?>{'codeLens', 'fontInfo'}));
      await _settle();
      break;
    case 'focusBlurScrollLayout':
      editor = _createEnv(e, <String, Object?>{
        'lenses': <dynamic>[_lens(2)],
      });
      await _settle();
      editor.fire('onDidFocusEditorText', null);
      editor.fire('onDidBlurEditorText', null);
      editor.fire('onDidScrollChange', _ScrollChangeFake(true));
      editor.fire('onDidScrollChange', _ScrollChangeFake(false));
      editor.fire('onDidLayoutChange', null);
      break;
    case 'getModelAfterProvide':
      editor = _createEnv(e, <String, Object?>{
        'lenses': <dynamic>[_lens(2)],
      });
      await _settle();
      _fire(e, 1);
      await _settle();
      break;
    case 'dispose':
      editor = _createEnv(e, <String, Object?>{
        'lenses': <dynamic>[_lens(2), _lens(4)],
      });
      await _settle();
      _fire(e, 1);
      await _settle();
      (e.contribution as p.CodeLensContribution).dispose();
      break;
    case 'showLensesAction':
      editor = _createEnv(e, <String, Object?>{
        'lenses': <dynamic>[
          _lens(2, command: <String, Object?>{'id': 'cmd.line2', 'arguments': <Object?>['a']}),
        ],
      });
      await _settle();
      _fire(e, 1);
      await _settle();
      final p.ShowLensesInCurrentLine action = p.ShowLensesInCurrentLine();
      final Map<Object, dynamic> services = <Object, dynamic>{
        p.codelensControllerQuickInputService: e.quickInput,
        p.codelensControllerCommandService: e.command,
        p.codelensControllerNotificationService: e.notification,
      };
      await action.run(_AccessorFake(services), editor);
      break;
    default:
      throw StateError('unknown case: $name');
  }

  final Map<String, Object?> state = e.state();
  if (_getModelNames.contains(name)) {
    state['getModelResult'] = await _getModelResult(e);
  }
  return state;
}
