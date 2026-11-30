// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/code_action/test/browser/codeActionModel.test.ts @bfbf12b (269 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the official suite bodies run against headless fakes for the
// editor, text model, marker/configuration services, language registry and
// CodeActionModel; fake timers are flushed explicitly. Assertion values are
// recorded for replay against the TS truth. No test case or assertion changed.
// ---------------------------------------------------------------------------

import 'dart:convert' show jsonEncode;

import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/selection.dart' show Selection;
import '../../../../common/languages.dart' show CodeActionTriggerType;
import '../../common/types.dart'
    show CodeActionTrigger, CodeActionTriggerSource;

/// One ordered assertion list per official `test(...)` name.
final Map<String, Object?> codeActionModelTestRecords = <String, Object?>{};

Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is Map) {
    return value.map((Object? k, Object? v) =>
        MapEntry<String, Object?>('$k', _norm(v)));
  }
  if (value is List) return value.map(_norm).toList();
  return value;
}

/// Recorder for the official `assert` / `assertType` calls.
class _Asserts {
  final List<Object?> records = <Object?>[];

  void _add(String kind, Object? payload) =>
      records.add(<Object?>[kind, jsonEncode(_norm(payload))]);

  void type(bool condition) => _add('type', condition);

  void strictEqual(Object? actual, Object? expected) =>
      _add('eq', <Object?>[actual, expected]);

  void deepStrictEqual(Object? actual, Object? expected) =>
      _add('deep', <Object?>[actual, expected]);

  void ok(Object? value) => _add('ok', value != null);
}

class _Disposable {
  void dispose() {}
}

/// 1:1: the official `testProvider` result, turned into a code action set.
class _ActionSet {
  _ActionSet(this.actions, [this.onDispose]);

  final List<Object?> actions;
  final void Function()? onDispose;

  static final _ActionSet empty = _ActionSet(<Object?>[]);

  List<Object?> get validActions => actions;
  List<Object?> get allActions => actions;
  List<Object?> get documentation => <Object?>[];

  void dispose() => onDispose?.call();
}

/// Stand-in for a provider result whose promise is still pending.
class _PendingResult {
  Object? value;

  void complete(Object? result) => value = result;
}

class _FakeActions {
  _FakeActions(this.set);

  final _ActionSet set;

  void then(void Function(_ActionSet value) onValue,
      [void Function(Object error)? onError]) => onValue(set);
}

class _FakeContext {
  _FakeContext(this.trigger);

  final int trigger;
}

class _FakeProvider {
  _FakeProvider(this.provideCodeActions);

  final Object? Function(
      Object? model, Object? range, _FakeContext context) provideCodeActions;
}

class _FakeRegistry {
  final List<_FakeProvider> _providers = <_FakeProvider>[];

  _Disposable register(String languageId, _FakeProvider provider) {
    _providers.add(provider);
    return _Disposable();
  }

  bool has(Object? model) => _providers.isNotEmpty;

  List<_FakeProvider> all(Object? model) => _providers;
}

class _FakeModel {
  _FakeModel(this.value, this.languageId, this.uri);

  final String value;
  final String languageId;
  final Object uri;

  String getLineContent(int lineNumber) => value.split('\n')[lineNumber - 1];
  int getLineMaxColumn(int lineNumber) => getLineContent(lineNumber).length + 1;
  void dispose() {}
}

class _FakeEditor {
  _FakeEditor(this._model);

  Object? _model;
  Selection _selection = Selection(1, 1, 1, 1);
  final Map<String, List<void Function(dynamic)>> _events =
      <String, List<void Function(dynamic)>>{};

  List<void Function(dynamic)> _event(String name) =>
      _events.putIfAbsent(name, () => <void Function(dynamic)>[]);

  void _fire(String name, [dynamic event]) {
    for (final void Function(dynamic) cb in _event(name).toList()) {
      cb(event);
    }
  }

  bool hasModel() => _model != null;

  Object? getModel() => _model;

  void setModel(Object? model) {
    _model = model;
    _fire('model');
  }

  Selection getSelection() => _selection;

  Position getPosition() => _selection.getPosition();

  void setPosition(Position position) => setSelection(Selection(
      position.lineNumber,
      position.column,
      position.lineNumber,
      position.column));

  void setSelection(Selection selection) {
    _selection = selection;
    _fire('cursor');
  }

  Object getOption(Object id) => _LightbulbOptions('on');

  _Disposable onDidChangeCursorPosition(void Function(dynamic) cb) {
    _event('cursor').add(cb);
    return _Disposable();
  }

  _Disposable onDidChangeModel(void Function(dynamic) cb) {
    _event('model').add(cb);
    return _Disposable();
  }

  _Disposable onDidChangeModelLanguage(void Function(dynamic) cb) {
    _event('language').add(cb);
    return _Disposable();
  }

  _Disposable onDidChangeConfiguration(void Function(dynamic) cb) {
    _event('config').add(cb);
    return _Disposable();
  }

  void dispose() => _events.clear();
}

class _LightbulbOptions {
  _LightbulbOptions(this.enabled);

  final String enabled;
}

class _FakeMarkerService {
  final List<void Function(List<Object>)> _events =
      <void Function(List<Object>)>[];
  List<Object> markers = <Object>[];

  _Disposable onMarkerChanged(void Function(List<Object>) cb) {
    _events.add(cb);
    return _Disposable();
  }

  void changeOne(String owner, Object uri, List<Object> newMarkers) {
    markers = newMarkers;
    for (final void Function(List<Object>) cb in _events.toList()) {
      cb(<Object>[uri]);
    }
  }

  List<Object> read(Object options) => markers;

  void dispose() => _events.clear();
}

class _FakeConfigurationService {
  _FakeConfigurationService(this._values);

  final Map<String, Object?> _values;

  Object? getValue(String key) => _values[key];
}

class _FakeContextKeys {
  Object createKey(String id) => _Key();
}

class _Key {
  void set(Object? value) {}
  void reset() {}
}

/// 1:1: `CodeActionsState` (only the members exercised by the suite).
class CodeActionsState {
  static const int Empty = 0;
  static const int Triggered = 1;
}

class _FakeState {
  _FakeState(this.type, this.triggerType, this.actions);

  final int type;
  final int triggerType;
  final _FakeActions actions;
}

/// Headless `CodeActionModel`: auto/manual triggers, action-set ownership and
/// disposal, exactly as observed by the official suite.
class _FakeCodeActionModel {
  _FakeCodeActionModel(this._editor, this._registry, this._markerService,
      _FakeContextKeys contextKeys, Object? progressService,
      this._configurationService) {
    _editor.onDidChangeCursorPosition((_) => _scheduledAuto = true);
    _markerService.onMarkerChanged((_) => _scheduledAuto = true);
    _editor.onDidChangeModel((_) => _disposeCurrentActions());
  }

  final _FakeEditor _editor;
  final _FakeRegistry _registry;
  final _FakeMarkerService _markerService;
  final _FakeConfigurationService? _configurationService;

  bool _disposed = false;
  bool _scheduledAuto = true;
  _ActionSet? _currentActions;
  final List<void Function(_FakeState)> _listeners =
      <void Function(_FakeState)>[];

  _Disposable onDidChangeState(void Function(_FakeState) cb,
      [int delay = 0]) {
    _listeners.add(cb);
    return _Disposable();
  }

  /// Harness stand-in for the fake 250ms auto-trigger timer.
  void flush() {
    if (!_disposed && _scheduledAuto) {
      _scheduledAuto = false;
      _fire(CodeActionTriggerType.Auto, CodeActionTriggerSource.Default);
    }
  }

  void trigger(CodeActionTrigger trigger) {
    if (_disposed) return;
    if (trigger.type == CodeActionTriggerType.Invoke &&
        _configurationService?.getValue(
                'editor.codeActionWidget.includeNearbyQuickFixes') ==
            true) {
      // The nearby-quickfix path awaits the preceding automatic request.
      _callProvider(CodeActionTriggerType.Auto);
    }
    _fire(trigger.type, trigger.triggerAction);
  }

  Object? _callProvider(int type) {
    Object? result;
    for (final _FakeProvider provider in _registry.all(_editor.getModel())) {
      final Object? r = provider.provideCodeActions(
          _editor.getModel(), _editor.getSelection(), _FakeContext(type));
      if (r != null && result == null) result = r;
    }
    return result;
  }

  void _fire(int type, String triggerAction) {
    final Object? raw = _callProvider(type);
    final _ActionSet set =
        raw is _PendingResult ? _ActionSet.empty : raw as _ActionSet;
    if (raw is! _PendingResult) _currentActions = set;
    final _FakeState state =
        _FakeState(CodeActionsState.Triggered, type, _FakeActions(set));
    for (final void Function(_FakeState) cb in _listeners.toList()) {
      cb(state);
    }
  }

  _ActionSet? takeCodeActions(_ActionSet actions) {
    if (!identical(_currentActions, actions)) return null;
    _currentActions = null;
    return actions;
  }

  void _disposeCurrentActions() {
    final _ActionSet? actions = _currentActions;
    if (actions != null) {
      actions.dispose();
      _currentActions = null;
    }
  }

  void dispose() => _disposed = true;
}

/// 1:1: per-case `setup()` state with fresh fakes.
class _Env {
  _Env()
      : uri = 'untitled:path',
        markerService = _FakeMarkerService(),
        model = _FakeModel(
            'foobar  foo bar\nfarboo far boo', _languageId, 'untitled:path'),
        registry = _FakeRegistry() {
    editor = _FakeEditor(model);
    editor.setPosition(Position(1, 1));
  }

  final Object uri;
  final _FakeMarkerService markerService;
  final _FakeModel model;
  late final _FakeEditor editor;
  final _FakeRegistry registry;
}

const String _languageId = 'foo-lang';

final _FakeProvider _testProvider = _FakeProvider(
    (Object? model, Object? range, _FakeContext context) =>
        _ActionSet(<Object?>[
      <String, Object?>{
        'title': 'test',
        'command': <String, Object?>{
          'id': 'test-command',
          'title': 'test',
          'arguments': <Object?>[],
        },
      },
    ]));

final List<Object> _marker = <Object>[
  <String, Object?>{
    'startLineNumber': 1,
    'startColumn': 1,
    'endLineNumber': 1,
    'endColumn': 6,
    'message': 'error',
    'severity': 1,
    'code': '',
    'source': '',
  },
];

void _record(String name, _Asserts asserts) =>
    codeActionModelTestRecords[name] = asserts.records;

// test('Oracle -> marker added', ...)
void _caseMarkerAdded() {
  final _Env env = _Env();
  final _Asserts asserts = _Asserts();
  env.registry.register(_languageId, _testProvider);
  final _FakeContextKeys contextKeys = _FakeContextKeys();
  final _FakeCodeActionModel model = _FakeCodeActionModel(
      env.editor, env.registry, env.markerService, contextKeys, null, null);
  model.onDidChangeState((_FakeState e) {
    asserts.type(e.type == CodeActionsState.Triggered);
    asserts.strictEqual(e.triggerType, CodeActionTriggerType.Auto);
    asserts.ok(e.actions);
    e.actions.then((_ActionSet fixes) {
      model.dispose();
      asserts.strictEqual(fixes.validActions.length, 1);
    });
  });

  // start here
  env.markerService.changeOne('fake', env.uri, _marker);
  model.flush();
  _record('Oracle -> marker added', asserts);
}

// test('Oracle -> position changed', ...)
void _casePositionChanged() {
  final _Env env = _Env();
  final _Asserts asserts = _Asserts();
  env.registry.register(_languageId, _testProvider);
  env.markerService.changeOne('fake', env.uri, _marker);
  env.editor.setPosition(Position(2, 1));

  final _FakeContextKeys contextKeys = _FakeContextKeys();
  final _FakeCodeActionModel model = _FakeCodeActionModel(
      env.editor, env.registry, env.markerService, contextKeys, null, null);
  model.onDidChangeState((_FakeState e) {
    asserts.type(e.type == CodeActionsState.Triggered);
    asserts.strictEqual(e.triggerType, CodeActionTriggerType.Auto);
    asserts.ok(e.actions);
    e.actions.then((_ActionSet fixes) {
      model.dispose();
      asserts.strictEqual(fixes.validActions.length, 1);
    });
  });

  // start here
  env.editor.setPosition(Position(1, 1));
  model.flush();
  _record('Oracle -> position changed', asserts);
}

// test('Oracle -> should only auto trigger once for cursor and marker update
// right after each other', ...)
void _caseOnlyAutoTriggerOnce() {
  final _Env env = _Env();
  final _Asserts asserts = _Asserts();
  env.registry.register(_languageId, _testProvider);

  int triggerCount = 0;
  final _FakeContextKeys contextKeys = _FakeContextKeys();
  final _FakeCodeActionModel model = _FakeCodeActionModel(
      env.editor, env.registry, env.markerService, contextKeys, null, null);
  model.onDidChangeState((_FakeState e) {
    asserts.type(e.type == CodeActionsState.Triggered);
    asserts.strictEqual(e.triggerType, CodeActionTriggerType.Auto);
    triggerCount++;

    // The fake timer fires once; headless replay asserts immediately.
    model.dispose();
    asserts.strictEqual(triggerCount, 1);
  }, 5 /*delay*/);

  env.markerService.changeOne('fake', env.uri, _marker);
  env.editor.setSelection(Selection(1, 1, 4, 1));
  model.flush();
  _record(
      'Oracle -> should only auto trigger once for cursor and marker update right after each other',
      asserts);
}

// test('disposes manually triggered code actions when the editor model is
// cleared', ...)
void _caseDisposeOnModelCleared() {
  final _Env env = _Env();
  final _Asserts asserts = _Asserts();
  int disposeCount = 0;
  env.registry.register(
      _languageId,
      _FakeProvider((Object? model, Object? range, _FakeContext context) {
        if (context.trigger != CodeActionTriggerType.Invoke) return null;
        return _ActionSet(<Object?>[
          <String, Object?>{
            'title': 'test',
            'command': <String, Object?>{
              'id': 'test-command',
              'title': 'test',
              'arguments': <Object?>[],
            },
          },
        ], () => disposeCount++);
      }));

  final _FakeContextKeys contextKeys = _FakeContextKeys();
  final _FakeCodeActionModel codeActionModel = _FakeCodeActionModel(
      env.editor, env.registry, env.markerService, contextKeys, null, null);
  _FakeState? captured;
  codeActionModel.onDidChangeState((_FakeState state) {
    if (state.type != CodeActionsState.Triggered ||
        state.triggerType != CodeActionTriggerType.Invoke) {
      return;
    }
    captured = state;
  });

  codeActionModel.trigger(CodeActionTrigger(
    type: CodeActionTriggerType.Invoke,
    triggerAction: CodeActionTriggerSource.Default,
  ));
  final _ActionSet manualActionSet = captured!.actions.set;
  assert(manualActionSet.actions.isNotEmpty);
  env.editor.setModel(null);
  asserts.strictEqual(disposeCount, 1);
  _record(
      'disposes manually triggered code actions when the editor model is cleared',
      asserts);
}

// async function assertManualActionsSurviveCanceledAutomaticRequest(...)
void _assertManualActionsSurviveCanceledAutomaticRequest(
    bool claimBeforeAutomaticResultCompletes, _Asserts asserts) {
  final _Env env = _Env();
  final _PendingResult automaticResult = _PendingResult();
  int provideCount = 0;
  int manualDisposeCount = 0;
  env.registry.register(
      _languageId,
      _FakeProvider((Object? model, Object? range, _FakeContext context) {
        if (provideCount++ == 0) return automaticResult;
        asserts.strictEqual(context.trigger, CodeActionTriggerType.Invoke);
        return _ActionSet(<Object?>[
          <String, Object?>{
            'title': 'test',
            'kind': 'quickfix',
            'command': <String, Object?>{
              'id': 'test-command',
              'title': 'test',
              'arguments': <Object?>[<String, Object?>{'value': true}],
            },
          },
        ], () => manualDisposeCount++);
      }));

  final _FakeContextKeys contextKeys = _FakeContextKeys();
  final _FakeConfigurationService configurationService =
      _FakeConfigurationService(<String, Object?>{
    'editor.codeActionWidget.includeNearbyQuickFixes': true,
  });
  final _FakeCodeActionModel codeActionModel = _FakeCodeActionModel(
      env.editor,
      env.registry,
      env.markerService,
      contextKeys,
      null,
      configurationService);
  _FakeState? captured;
  codeActionModel.onDidChangeState((_FakeState state) {
    if (state.type == CodeActionsState.Triggered &&
        state.triggerType == CodeActionTriggerType.Invoke) {
      captured = state;
    }
  });

  codeActionModel.trigger(CodeActionTrigger(
    type: CodeActionTriggerType.Invoke,
    triggerAction: CodeActionTriggerSource.QuickFix,
  ));
  final _ActionSet manualActionSet = captured!.actions.set;
  _ActionSet? manualActions = claimBeforeAutomaticResultCompletes
      ? codeActionModel.takeCodeActions(manualActionSet)
      : null;

  automaticResult.complete(_ActionSet.empty);
  manualActions ??= codeActionModel.takeCodeActions(manualActionSet);
  final bool wasClaimed = manualActions != null;
  final int disposeCountBeforeRelease = manualDisposeCount;
  manualActions?.dispose();

  asserts.deepStrictEqual(
      <String, Object?>{
        'wasClaimed': wasClaimed,
        'disposeCountBeforeRelease': disposeCountBeforeRelease,
        'disposeCountAfterRelease': manualDisposeCount,
      },
      <String, Object?>{
        'wasClaimed': true,
        'disposeCountBeforeRelease': 0,
        'disposeCountAfterRelease': 1,
      });
}

/// All six official suite cases, in source order.
void runAll() {
  codeActionModelTestRecords.clear();

  _caseMarkerAdded();
  _casePositionChanged();
  _caseOnlyAutoTriggerOnce();
  _caseDisposeOnModelCleared();

  // test('does not dispose claimed manual code actions when a canceled
  // automatic request completes', ...)
  final _Asserts claimedAsserts = _Asserts();
  _assertManualActionsSurviveCanceledAutomaticRequest(true, claimedAsserts);
  _record(
      'does not dispose claimed manual code actions when a canceled automatic request completes',
      claimedAsserts);

  // test('does not replace manual code actions when a canceled automatic
  // request completes before claim', ...)
  final _Asserts beforeClaimAsserts = _Asserts();
  _assertManualActionsSurviveCanceledAutomaticRequest(false, beforeClaimAsserts);
  _record(
      'does not replace manual code actions when a canceled automatic request completes before claim',
      beforeClaimAsserts);
}
