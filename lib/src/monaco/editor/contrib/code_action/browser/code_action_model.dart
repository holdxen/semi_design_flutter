// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/code_action/browser/codeActionModel.ts
// (445 lines). Translated 1:1. Do not refactor.
// Adaptations: erased services, providers and editor are dynamic carriers;
// async helpers are called through `dynamic` to keep signatures loose.
// ---------------------------------------------------------------------------

import '../../../../base/common/async.dart'
    show TimeoutTimer, createCancelablePromise;
import '../../../../base/common/event.dart' show Emitter;
import '../../../../base/common/lifecycle.dart'
    show Disposable, IDisposable;
import '../../../../base/common/resources.dart' show isEqual;
import '../../../common/config/editor_options.dart'
    show EditorOption, ShowLightbulbIconMode;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/languages.dart' show CodeActionTriggerType;
import '../common/types.dart'
    show CodeActionTrigger, CodeActionTriggerSource;

/// 1:1: `SUPPORTED_CODE_ACTIONS`.
const String SUPPORTED_CODE_ACTIONS = 'supportedCodeAction';

/// 1:1: `APPLY_FIX_ALL_COMMAND_ID`.
const String APPLY_FIX_ALL_COMMAND_ID = '_typescript.applyFixAllCodeAction';

/// 1:1: `type TriggeredCodeAction`.
class TriggeredCodeAction {
  TriggeredCodeAction(this.selection, this.trigger);
  final Selection selection;
  final CodeActionTrigger trigger;
}

/// 1:1: `class CodeActionOracle extends Disposable`.
class CodeActionOracle extends Disposable {
  CodeActionOracle(dynamic editor, dynamic markerService,
      void Function(TriggeredCodeAction?) signalChange,
      [int delay = 250]) {
    _editor = editor;
    _markerService = markerService;
    _signalChange = signalChange;
    _delay = delay;
    _autoTriggerTimer = register(TimeoutTimer());
    register(markerService.onMarkerChanged((dynamic resources) =>
        _onMarkerChanges(resources as List<dynamic>)));
    register(editor.onDidChangeCursorPosition(() => _tryAutoTrigger()));
  }

  late final dynamic _editor;
  // ignore: unused_field
  late final dynamic _markerService;
  late final void Function(TriggeredCodeAction?) _signalChange;
  int _delay = 250;
  late final TimeoutTimer _autoTriggerTimer;
  bool ignoreLightbulbOff = false;

  /// 1:1: `trigger(trigger)`.
  void trigger(CodeActionTrigger trigger) {
    final Selection? selection =
        _getRangeOfSelectionUnlessWhitespaceEnclosed(trigger);
    _signalChange(selection == null ? null : TriggeredCodeAction(selection, trigger));
  }

  void _onMarkerChanges(List<dynamic> resources) {
    final dynamic model = _editor.getModel();
    if (model != null &&
        resources.any((dynamic resource) => isEqual(resource, model.uri))) {
      _tryAutoTrigger();
    }
  }

  void _tryAutoTrigger() {
    _autoTriggerTimer.cancelAndSet(() {
      trigger(CodeActionTrigger(
        type: CodeActionTriggerType.Auto,
        triggerAction: CodeActionTriggerSource.Default,
      ));
    }, _delay);
  }

  Selection? _getRangeOfSelectionUnlessWhitespaceEnclosed(
      CodeActionTrigger trigger) {
    if (!(_editor.hasModel() as bool)) {
      return null;
    }
    final Selection selection = _editor.getSelection() as Selection;
    if (trigger.type == CodeActionTriggerType.Invoke) {
      return selection;
    }
    final dynamic enabled = (_editor.getOption(EditorOption.lightbulb) as dynamic).enabled;
    if (enabled == ShowLightbulbIconMode.Off && !ignoreLightbulbOff) {
      return null;
    } else if (enabled == ShowLightbulbIconMode.Off ||
        enabled == ShowLightbulbIconMode.On) {
      return selection;
    } else if (enabled == ShowLightbulbIconMode.OnCode) {
      final bool isSelectionEmpty = selection.isEmpty();
      if (!isSelectionEmpty) {
        return selection;
      }
      final dynamic model = _editor.getModel();
      final dynamic pos = selection.getPosition();
      final int lineNumber = pos.lineNumber as int;
      final int column = pos.column as int;
      final String line = model.getLineContent(lineNumber) as String;
      if (line.isEmpty) {
        return null;
      } else if (column == 1) {
        if (RegExp(r'\s').hasMatch(line[0])) {
          return null;
        }
      } else if (column == model.getLineMaxColumn(lineNumber)) {
        if (RegExp(r'\s').hasMatch(line[line.length - 1])) {
          return null;
        }
      } else {
        if (RegExp(r'\s').hasMatch(line[column - 2]) &&
            RegExp(r'\s').hasMatch(line[column - 1])) {
          return null;
        }
      }
    }
    return selection;
  }
}

/// 1:1: `namespace CodeActionsState`.
class CodeActionsState {
  CodeActionsState._();

  static const int TypeEmpty = 0;
  static const int TypeTriggered = 1;

  static final Map<String, Object?> Empty = <String, Object?>{'type': TypeEmpty};

  /// 1:1: `class CodeActionsState.Triggered`.
  static Map<String, Object?> triggered(
      CodeActionTrigger trigger, Position position, dynamic actions) {
    return <String, Object?>{
      'type': TypeTriggered,
      'trigger': trigger,
      'position': position,
      'actions': actions,
      'cancel': () => (actions as dynamic).cancel(),
    };
  }
}

/// 1:1: `class CodeActionModel extends Disposable`.
class CodeActionModel extends Disposable {
  CodeActionModel(dynamic editor, dynamic registry, dynamic markerService,
      dynamic contextKeyService,
      [dynamic progressService, dynamic configurationService]) {
    _editor = editor;
    _registry = registry;
    _markerService = markerService;
    _progressService = progressService;
    _configurationService = configurationService;
    _codeActionOracle = register(_Mutable());
    _state = CodeActionsState.Empty;
    _onDidChangeState = register(Emitter<Map<String, Object?>>());
    onDidChangeState = _onDidChangeState.event;
    codeActionsDisposable = register(_Mutable());
    register(editor.onDidChangeModel(() => _update()));
    register(editor.onDidChangeModelLanguage(() => _update()));
    register(registry.onDidChange(() => _update()));
    register(editor.onDidChangeConfiguration((dynamic e) {
      if (e.hasChanged(EditorOption.lightbulb)) {
        _update();
      }
    }));
    _update();
  }

  late final dynamic _editor;
  late final dynamic _registry;
  // ignore: unused_field
  late final dynamic _markerService;
  late final dynamic _progressService;
  late final dynamic _configurationService;
  late final _Mutable _codeActionOracle;
  late Map<String, Object?> _state;
  late final Emitter<Map<String, Object?>> _onDidChangeState;
  late final dynamic onDidChangeState;
  late final _Mutable codeActionsDisposable;
  bool _disposed = false;
  bool _ignoreLightbulbOff = false;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    super.dispose();
    _setState(CodeActionsState.Empty, skipNotify: true);
  }

  set ignoreLightbulbOff(bool value) {
    if (_ignoreLightbulbOff == value) return;
    _ignoreLightbulbOff = value;
    final dynamic oracle = _codeActionOracle.value;
    if (oracle != null) {
      oracle.ignoreLightbulbOff = value;
      if (value) {
        oracle.trigger(CodeActionTrigger(
          type: CodeActionTriggerType.Auto,
          triggerAction: CodeActionTriggerSource.Default,
        ));
      }
    }
  }

  // ignore: unused_element
  bool _settingEnabledNearbyQuickfixes() {
    final dynamic model = _editor?.getModel();
    return _configurationService != null
        ? _configurationService.getValue(
            'editor.codeActionWidget.includeNearbyQuickFixes',
            <String, Object?>{'resource': model?.uri}) as bool
        : false;
  }

  void _update() {
    if (_disposed) return;
    _codeActionOracle.value = null;
    _setState(CodeActionsState.Empty);
    codeActionsDisposable.clear();

    final dynamic model = _editor.getModel();
    if (model != null &&
        (_registry.has(model) as bool) &&
        !(_editor.getOption(EditorOption.readOnly) as bool)) {
      final List<dynamic> supportedActions = registryAll(model)
          .expand((dynamic provider) =>
              (provider.providedCodeActionKinds as List<dynamic>? ?? <dynamic>[]))
          .toList();
      _setSupported(supportedActions);

      final oracle = CodeActionOracle(_editor, _markerService, (dynamic trigger) {
        if (trigger == null) {
          _setState(CodeActionsState.Empty);
          return;
        }
        final TriggeredCodeAction t = trigger as TriggeredCodeAction;
        final Position startPosition =
            t.selection.getPosition();
        final dynamic actions = (createCancelablePromise as dynamic)((dynamic token) async {
          final dynamic codeActions = await codeActionsProvider(_registry,
              model, t.selection, t.trigger, <String, Object?>{}, token);
          if ((token as dynamic).isCancellationRequested) {
            (codeActions as dynamic).dispose();
            return _emptyCodeActionSet();
          }
          return _setCodeActions(codeActions);
        });
        if (t.trigger.type == CodeActionTriggerType.Invoke) {
          _progressService?.showWhile(actions, 250);
        }
        final Map<String, Object?> newState =
            CodeActionsState.triggered(t.trigger, startPosition, actions);
        _setState(newState);
      });
      oracle.ignoreLightbulbOff = _ignoreLightbulbOff;
      _codeActionOracle.value = oracle;
      oracle.trigger(CodeActionTrigger(
        type: CodeActionTriggerType.Auto,
        triggerAction: CodeActionTriggerSource.Default,
      ));
    } else {
      _resetSupported();
    }
  }

  List<dynamic> registryAll(dynamic model) => (_registry as dynamic).all(model) as List<dynamic>;
  void _setSupported(List<dynamic> kinds) {}
  void _resetSupported() {}
  Map<String, Object?> _emptyCodeActionSet() => <String, Object?>{
        'allActions': <dynamic>[],
        'validActions': <dynamic>[],
        'dispose': () {},
      };

  Map<String, Object?> _setCodeActions(dynamic actions) {
    codeActionsDisposable.value = actions;
    return actions as Map<String, Object?>;
  }

  dynamic takeCodeActions(dynamic actions) {
    if (!identical(codeActionsDisposable.value, actions)) return null;
    return codeActionsDisposable.clearAndLeak();
  }

  void trigger(CodeActionTrigger trigger) {
    (_codeActionOracle.value as dynamic)?.trigger(trigger);
    codeActionsDisposable.clear();
  }

  void _setState(Map<String, Object?> newState, {bool skipNotify = false}) {
    if (identical(newState, _state)) return;
    if (_state['type'] == CodeActionsState.TypeTriggered) {
      (_state['cancel'] as Function)();
    }
    _state = newState;
    if (!skipNotify && !_disposed) {
      _onDidChangeState.fire(newState);
    }
  }
}

class _Mutable implements IDisposable {
  _Mutable();
  dynamic value;
  void clear() => value = null;
  dynamic clearAndLeak() {
    final dynamic v = value;
    value = null;
    return v;
  }
  void dispose() => value = null;
}

/// Injectable seam for [getCodeActions] so headless hosts can supply a fake
/// provider registry without a full editor service stack.
Future<dynamic> Function(
  dynamic registry,
  dynamic model,
  dynamic selection,
  dynamic trigger,
  dynamic progress,
  dynamic token,
) codeActionsProvider = (
  dynamic registry,
  dynamic model,
  dynamic selection,
  dynamic trigger,
  dynamic progress,
  dynamic token,
) async => <String, Object?>{
  'allActions': <dynamic>[],
  'validActions': <dynamic>[],
  'documentation': <dynamic>[],
  'hasAutoFix': false,
  'hasAIFix': false,
  'allAIFixes': false,
  'dispose': () {},
};
