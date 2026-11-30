// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/codeAction/browser/codeActionController.ts @bfbf12b (484 lines). Translated 1:1. Do not refactor.
//
// Adaptations: services, editor/DOM nodes, action sets, menu items and
// observables are dynamic carriers behind injectable hooks; the module-level
// registrations are lazy (`registerCodeActionController()`), so importing this
// library has no side effects. `lightBulbWidget.dart` is a separate pending
// port, hence computeLightBulbInfo is an injected hook as well.
// ---------------------------------------------------------------------------

import 'dart:async';

import '../../../../base/browser/dom.dart' show DomElement, getDomNodePagePosition;
import '../../../../base/browser/ui/aria/aria.dart' as aria show status;
import '../../../../base/common/errors.dart' show onUnexpectedError;
import '../../../../base/common/event.dart' show eventRunAndSubscribe;
import '../../../../base/common/hierarchical_kind.dart' show HierarchicalKind;
import '../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../../nls.dart' show localize;
import '../../../../platform/theme/common/colors/editor_colors.dart'
    show editorFindMatchHighlight, editorFindMatchHighlightBorder;
import '../../../../platform/theme/common/theme.dart'
    show ColorScheme, isHighContrast;
import '../../../../platform/theme/common/theme_service.dart'
    show registerThemingParticipant;
import '../../../common/core/position.dart' show Position;
import '../../../common/editor_common.dart' show ScrollType;
import '../../../common/languages.dart' show CodeActionTriggerType;
import '../common/types.dart'
    show
      CodeActionAutoApply,
      CodeActionFilter,
      CodeActionItem,
      CodeActionKind,
      CodeActionTrigger,
      CodeActionTriggerSource;
import '../../codeAction/browser/code_action.dart'
    show
      ApplyCodeActionReason,
      applyCodeAction,
      autoFixCommandId,
      quickFixCommandId;
import '../../codeAction/browser/code_action_keybinding_resolver.dart' show CodeActionKeybindingResolver;
import '../../codeAction/browser/code_action_menu.dart' show toMenuItems;
import '../../codeAction/browser/code_action_model.dart' show CodeActionModel;

/// 1:1: `interface IActionShowOptions` (erased carrier).
class IActionShowOptions {
  IActionShowOptions({this.includeDisabledActions, this.fromLightbulb});
  final bool? includeDisabledActions;
  final bool? fromLightbulb;

  Map<String, Object?> toMap() => <String, Object?>{
        'includeDisabledActions': includeDisabledActions,
        'fromLightbulb': fromLightbulb,
      };
}

/// 1:1: `const DECORATION_CLASS_NAME`.
const String DECORATION_CLASS_NAME = 'quickfix-edit-highlight';

/// 1:1: `Lazy<LightBulbWidget | null>`; the Dart [Lazy] carrier cannot hold a
/// null resolved value, so this mirrors its state machine with a nullable slot.
class _LazyLightBulbWidget {
  _LazyLightBulbWidget(this._executor);
  final dynamic Function() _executor;
  bool _computed = false;
  dynamic _value;
  dynamic get rawValue => _value;
  dynamic get value {
    if (!_computed) {
      _computed = true;
      _value = _executor();
    }
    return _value;
  }
}

/// 1:1: `MutableDisposable<CodeActionSet>`; action sets are dynamic carriers.
class _CodeActionSetMutable implements IDisposable {
  dynamic _value;
  dynamic get value => _value;
  set value(dynamic next) {
    if (identical(next, _value)) return;
    if (_value != null) (_value as dynamic).dispose();
    _value = next;
  }

  @override
  void dispose() {
    if (_value != null) (_value as dynamic).dispose();
    _value = null;
  }
}

// ---------------------------------------------------------------------------
// Injectable seams for the TS imports whose concrete ports are services/DOM or
// pending modules. Defaults keep the 1:1 behaviour of the imported functions.
// ---------------------------------------------------------------------------

/// 1:1: `getDomNodePagePosition(node)`.
Map<String, Object?> Function(dynamic node)
    codeActionControllerGetDomNodePagePosition = (dynamic node) {
  final dynamic pos = getDomNodePagePosition(node as DomElement);
  return <String, Object?>{
    'left': pos.left,
    'top': pos.top,
  };
};

/// 1:1: `aria.status(msg)`.
void Function(String msg) codeActionControllerAriaStatus = aria.status;

/// 1:1: `onUnexpectedError(e)`.
void Function(Object e) codeActionControllerOnUnexpectedError = onUnexpectedError;

/// 1:1: `localize(key, message, args)`.
String Function(String key, String message, [List<Object?> args])
    codeActionControllerLocalize =
    (String key, String message, [List<Object?> args = const <Object?>[]]) =>
        localize(key, message, args);

/// 1:1: `ModelDecorationOptions.register({...})` (options are a carrier).
Object Function(Map<String, Object?> spec)
    codeActionControllerRegisterDecoration = (Map<String, Object?> spec) => spec;

/// 1:1: `computeLightBulbInfo(...)`; `lightBulbWidget.dart` is pending.
Object? Function(dynamic actions, dynamic trigger, String? preferredKbLabel,
        String? quickFixKbLabel)
    codeActionControllerComputeLightBulbInfo =
    (dynamic actions, dynamic trigger, String? preferredKbLabel,
            String? quickFixKbLabel) =>
        null;

/// 1:1: `toMenuItems(actionsToShow, showHeaders, resolver)`.
List<Object?> Function(dynamic actions, bool showHeaders, dynamic resolver)
    codeActionControllerToMenuItems =
    (dynamic actions, bool showHeaders, dynamic resolver) =>
        toMenuItems(actions as List<CodeActionItem>, showHeaders,
            (Object action) => (resolver as dynamic)(action) as Object?);

/// 1:1: `instantiationService.invokeFunction(applyCodeAction, ...)`.
Future<void> Function(dynamic instantiationService, dynamic action, String reason,
        Map<String, Object?> options)
    codeActionControllerApplyCodeAction =
    (dynamic instantiationService, dynamic action, String reason,
            Map<String, Object?> options) =>
        (instantiationService as dynamic).invokeFunction(
                applyCodeAction, action, reason, options) as Future<void>;

/// 1:1: `Event.runAndSubscribe(event, handler)`.
IDisposable Function(dynamic event, void Function(dynamic) handler)
    codeActionControllerRunAndSubscribe =
    (dynamic event, void Function(dynamic) handler) =>
        eventRunAndSubscribe<dynamic>(event, handler);

/// 1:1: `MessageController.get(editor)`.
dynamic Function(dynamic editor) codeActionControllerGetMessageController =
    (dynamic editor) =>
        (editor as dynamic).getContribution('editor.contrib.messageController');

/// 1:1: `new CodeActionModel(...)`.
dynamic Function(dynamic editor, dynamic registry, dynamic markerService,
        dynamic contextKeyService, dynamic progressService,
        dynamic configurationService)
    codeActionControllerCreateModel =
    (dynamic editor, dynamic registry, dynamic markerService,
            dynamic contextKeyService, dynamic progressService,
            dynamic configurationService) =>
        CodeActionModel(editor, registry, markerService, contextKeyService,
            progressService, configurationService);

/// 1:1: `observableValue(owner, initialValue)` (dynamic carrier).
abstract class CodeActionControllerObservable {
  Object? read(dynamic reader);
  void set(Object? value, dynamic transaction);
  Object? get();
}

class _SimpleObservable implements CodeActionControllerObservable {
  _SimpleObservable(this._value);
  Object? _value;
  @override
  Object? read(dynamic reader) => _value;
  @override
  void set(Object? value, dynamic transaction) {
    _value = value;
  }
  @override
  Object? get() => _value;
}

/// 1:1: `derivedOpts(options, computeFn)` (dynamic carrier).
abstract class CodeActionControllerDerived {
  Object? read(dynamic reader);
  void Function()? get onLastObserverRemoved;
}

class _SimpleDerived implements CodeActionControllerDerived {
  _SimpleDerived(this._options, this._computeFn);
  final Map<String, Object?> _options;
  final Object? Function(dynamic reader) _computeFn;
  @override
  Object? read(dynamic reader) => _computeFn(reader);
  @override
  void Function()? get onLastObserverRemoved =>
      _options['onLastObserverRemoved'] as void Function()?;
}

CodeActionControllerObservable Function(dynamic owner, Object? initial)
    codeActionControllerObservableValue = (dynamic owner, Object? initial) =>
        _SimpleObservable(initial);

Object Function(Map<String, Object?> options, Object? Function(dynamic reader) computeFn)
    codeActionControllerDerivedOpts =
    (Map<String, Object?> options, Object? Function(dynamic reader) computeFn) =>
        _SimpleDerived(options, computeFn);

/// 1:1: `isHighContrast(theme.type)`.
bool Function(dynamic type) codeActionControllerIsHighContrast =
    (dynamic type) => isHighContrast(type as ColorScheme);

/// 1:1: `registerThemingParticipant(participant)`.
void Function(void Function(dynamic theme, dynamic collector) participant)
    codeActionControllerRegisterThemingParticipant =
    (void Function(dynamic theme, dynamic collector) participant) {
  registerThemingParticipant(participant as dynamic);
};

/// 1:1: the module-level `registerThemingParticipant((theme, collector) => {...})`.
void codeActionControllerTheming(dynamic theme, dynamic collector) {
  void addBackgroundColorRule(String selector, Object? color) {
    if (color != null) {
      collector.addRule('.monaco-editor $selector { background-color: $color; }');
    }
  }

  addBackgroundColorRule(
      '.quickfix-edit-highlight', theme.getColor(editorFindMatchHighlight));
  final Object? findMatchHighlightBorder =
      theme.getColor(editorFindMatchHighlightBorder);
  if (findMatchHighlightBorder != null) {
    collector.addRule(
        '.monaco-editor .quickfix-edit-highlight { border: 1px ${codeActionControllerIsHighContrast(theme.type) ? 'dotted' : 'solid'} $findMatchHighlightBorder; box-sizing: border-box; }');
  }
}

/// Lazy stand-in for the TS module side effects. Importing this library has no
/// executable top-level statements; hosts/tests call this explicitly.
void registerCodeActionController() {
  codeActionControllerRegisterThemingParticipant(codeActionControllerTheming);
}

/// Test seam: the JS truth harness reads the private observable directly
/// (`controller._lightBulbInfoObs`). Dart privacy is library-level, so the
/// replay reads it through this narrow accessor.
Object? codeActionControllerDebugLightBulbInfo(dynamic controller) =>
    (controller as CodeActionController)._lightBulbInfoObs;

/// 1:1: `export class CodeActionController extends Disposable implements IEditorContribution`.
class CodeActionController extends Disposable {
  static const String ID = 'editor.contrib.codeActionController';

  /// 1:1: `public static get(editor)`.
  static CodeActionController? get(dynamic editor) =>
      (editor as dynamic).getContribution(ID) as CodeActionController?;

  /// 1:1: `private static readonly DECORATION`.
  static final Object DECORATION =
      codeActionControllerRegisterDecoration(<String, Object?>{
    'description': 'quickfix-highlight',
    'className': DECORATION_CLASS_NAME,
  });

  CodeActionController(
    dynamic editor,
    dynamic markerService,
    dynamic contextKeyService,
    dynamic instantiationService,
    dynamic languageFeaturesService,
    dynamic progressService,
    this._commandService,
    this._configurationService,
    this._actionWidgetService,
    this._instantiationService,
    this._progressService,
    dynamic keybindingService,
  ) : super() {
    _editor = editor;
    _lightBulbInfoObs = codeActionControllerObservableValue(this, null);
    _preferredKbLabel = codeActionControllerObservableValue(this, null);
    _quickFixKbLabel = codeActionControllerObservableValue(this, null);

    _model = register(codeActionControllerCreateModel(
      _editor,
      (languageFeaturesService as dynamic).codeActionProvider,
      markerService,
      contextKeyService,
      progressService,
      _configurationService,
    ) as dynamic);
    register((_model as dynamic).onDidChangeState((dynamic newState) =>
        update(newState as Map<String, Object?>)) as dynamic);

    register(codeActionControllerRunAndSubscribe(
      (keybindingService as dynamic).onDidUpdateKeybindings,
      (dynamic _) {
        _preferredKbLabel.set(
            (keybindingService as dynamic)
                .lookupKeybinding(autoFixCommandId)
                ?.getLabel(),
            null);
        _quickFixKbLabel.set(
            (keybindingService as dynamic)
                .lookupKeybinding(quickFixCommandId)
                ?.getLabel(),
            null);
      },
    ));

    _lightBulbWidget = _LazyLightBulbWidget(() {
      final dynamic widget =
          (_editor as dynamic).getContribution('editor.contrib.lightBulbWidget');
      if (widget != null) {
        register(widget.onClick((dynamic e) =>
            _showCodeActionsFromLightbulb(e.actions, e)) as dynamic);
        widget.onlyWithEmptySelection = _onlyLightBulbWithEmptySelection;
      }
      return widget;
    });

    _resolver = (instantiationService as dynamic)
        .createInstance(CodeActionKeybindingResolver);

    register((_editor as dynamic).onDidLayoutChange(
        () => (_actionWidgetService as dynamic).hide()) as dynamic);

    _activeCodeActions = register(_CodeActionSetMutable());
    lightBulbState = codeActionControllerDerivedOpts(
      <String, Object?>{
        'owner': this,
        'onLastObserverRemoved': () {
          _hasLightBulbStateObservers = false;
          (_model as dynamic).ignoreLightbulbOff = false;
        },
      },
      (dynamic reader) {
        if (!_hasLightBulbStateObservers) {
          _hasLightBulbStateObservers = true;
          (_model as dynamic).ignoreLightbulbOff = true;
        }
        return _lightBulbInfoObs.read(reader);
      },
    );
  }

  late final dynamic _editor;
  late final dynamic _model;
  late final _LazyLightBulbWidget _lightBulbWidget;
  late final _CodeActionSetMutable _activeCodeActions;
  bool _showDisabled = false;
  late final dynamic _resolver;
  bool _disposed = false;
  final dynamic _commandService;
  final dynamic _configurationService;
  final dynamic _actionWidgetService;
  final dynamic _instantiationService;
  final dynamic _progressService;

  /// 1:1: `set onlyLightBulbWithEmptySelection(value)`.
  set onlyLightBulbWithEmptySelection(bool value) {
    final dynamic widget = _lightBulbWidget.rawValue;
    if (widget != null) {
      widget.onlyWithEmptySelection = value;
    }
    _onlyLightBulbWithEmptySelection = value;
  }

  bool _onlyLightBulbWithEmptySelection = false;

  late final dynamic _lightBulbInfoObs;
  late final dynamic _preferredKbLabel;
  late final dynamic _quickFixKbLabel;
  bool _hasLightBulbStateObservers = false;

  /// 1:1: `public readonly lightBulbState`.
  late final dynamic lightBulbState;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// 1:1: `private async showCodeActionsFromLightbulb(actions, at)`.
  Future<void> _showCodeActionsFromLightbulb(dynamic actions, dynamic at) async {
    if ((actions as dynamic).allAIFixes == true &&
        (actions.validActions as List).length == 1) {
      final dynamic actionItem = actions.validActions[0];
      final dynamic command = actionItem.action.command;
      if (command != null && command.id == 'inlineChat.start') {
        if (command.arguments != null &&
            (command.arguments as List).length >= 1 &&
            command.arguments[0] != null) {
          command.arguments[0] = <String, Object?>{
            ...(command.arguments[0] as Map<String, Object?>),
            'autoSend': false,
          };
        }
      }
      await applyCodeAction(
          actionItem, false, false, ApplyCodeActionReason.FromAILightbulb);
      return;
    }
    await showCodeActionList(
        actions, at, IActionShowOptions(includeDisabledActions: false, fromLightbulb: true).toMap());
  }

  /// 1:1: `public showCodeActions(_trigger, actions, at)`.
  Future<void> showCodeActions(
          dynamic trigger, dynamic actions, dynamic at) =>
      showCodeActionList(
          actions, at, IActionShowOptions(includeDisabledActions: false, fromLightbulb: false).toMap());

  /// 1:1: `public hideCodeActions()`.
  void hideCodeActions() => (_actionWidgetService as dynamic).hide();

  /// 1:1: `public manualTriggerAtCurrentPosition(...)`.
  void manualTriggerAtCurrentPosition(
    String notAvailableMessage,
    String triggerAction, [
    CodeActionFilter? filter,
    String? autoApply,
  ]) {
    if (!(_editor as dynamic).hasModel()) {
      return;
    }
    codeActionControllerGetMessageController(_editor)?.closeMessage();
    final dynamic triggerPosition = (_editor as dynamic).getPosition();
    _trigger(CodeActionTrigger(
      type: CodeActionTriggerType.Invoke,
      triggerAction: triggerAction,
      filter: filter,
      autoApply: autoApply,
      context: (
        notAvailableMessage: notAvailableMessage,
        position: triggerPosition as Position,
      ),
    ));
  }

  /// 1:1: `private _trigger(trigger)`.
  dynamic _trigger(CodeActionTrigger trigger) =>
      (_model as dynamic).trigger(trigger);

  /// 1:1: `async applyCodeAction(action, retrigger, preview, actionReason)`.
  Future<void> applyCodeAction(dynamic action, bool retrigger, bool preview,
      String actionReason) async {
    final dynamic progress = (_progressService as dynamic).show(true, 500);
    try {
      await codeActionControllerApplyCodeAction(
          _instantiationService, action, actionReason, <String, Object?>{
        'preview': preview,
        'editor': _editor,
      });
    } finally {
      if (retrigger) {
        _trigger(CodeActionTrigger(
          type: CodeActionTriggerType.Auto,
          triggerAction: CodeActionTriggerSource.QuickFix,
          filter: CodeActionFilter(),
        ));
      }
      progress.done();
    }
  }

  /// 1:1: `public hideLightBulbWidget()`.
  void hideLightBulbWidget() {
    (_lightBulbWidget.rawValue as dynamic)?.hide();
    (_lightBulbWidget.rawValue as dynamic)?.gutterHide();
  }

  /// 1:1: `private async update(newState)`.
  Future<void> update(Map<String, Object?> newState) async {
    if (newState['type'] != 1) {
      hideLightBulbWidget();
      _lightBulbInfoObs.set(null, null);
      return;
    }

    dynamic actions;
    try {
      actions = (_model as dynamic).takeCodeActions(await (newState['actions'] as dynamic));
    } catch (e) {
      codeActionControllerOnUnexpectedError(e);
      return;
    }

    if (actions == null) {
      return;
    }
    if (_disposed) {
      actions.dispose();
      return;
    }

    final dynamic selection = (_editor as dynamic).getSelection();
    final dynamic position = newState['position'];
    if (selection?.startLineNumber != position.lineNumber) {
      actions.dispose();
      return;
    }

    (_lightBulbWidget.value as dynamic)?.update(
        actions, newState['trigger'], position);
    _lightBulbInfoObs.set(
        codeActionControllerComputeLightBulbInfo(
            actions,
            newState['trigger'],
            _preferredKbLabel.get(),
            _quickFixKbLabel.get()),
        null);

    final CodeActionTrigger trigger = newState['trigger'] as CodeActionTrigger;
    if (trigger.type == CodeActionTriggerType.Invoke) {
      if (trigger.filter?.include != null) {
        final dynamic validActionToApply = tryGetValidActionToApply(trigger, actions);
        if (validActionToApply != null) {
          try {
            hideLightBulbWidget();
            await applyCodeAction(validActionToApply, false, false,
                ApplyCodeActionReason.FromCodeActions);
          } finally {
            actions.dispose();
          }
          return;
        }

        if (trigger.context != null) {
          final dynamic invalidAction =
              getInvalidActionThatWouldHaveBeenApplied(trigger, actions);
          if (invalidAction != null && invalidAction.action.disabled != null) {
            codeActionControllerGetMessageController(_editor)?.showMessage(
                invalidAction.action.disabled,
                trigger.context!.position);
            actions.dispose();
            return;
          }
        }
      }

      final bool includeDisabledActions = trigger.filter?.include != null;
      if (trigger.context != null) {
        if ((actions.allActions as List).isEmpty ||
            (!includeDisabledActions && (actions.validActions as List).isEmpty)) {
          codeActionControllerGetMessageController(_editor)?.showMessage(
              trigger.context!.notAvailableMessage, trigger.context!.position);
          (_activeCodeActions.value = actions as dynamic);
          actions.dispose();
          return;
        }
      }

      (_activeCodeActions.value = actions as dynamic);
      await showCodeActionList(actions, toCoords(position as Position),
          IActionShowOptions(includeDisabledActions: includeDisabledActions, fromLightbulb: false).toMap());
    } else {
      if ((_actionWidgetService as dynamic).isVisible == true) {
        actions.dispose();
      } else {
        (_activeCodeActions.value = actions as dynamic);
      }
    }
  }

  /// 1:1: `private getInvalidActionThatWouldHaveBeenApplied(...)`.
  dynamic getInvalidActionThatWouldHaveBeenApplied(
      CodeActionTrigger trigger, dynamic actions) {
    if ((actions.allActions as List).isEmpty) {
      return null;
    }
    if ((trigger.autoApply == CodeActionAutoApply.First &&
            (actions.validActions as List).isEmpty) ||
        (trigger.autoApply == CodeActionAutoApply.IfSingle &&
            (actions.allActions as List).length == 1)) {
      for (final dynamic item in (actions.allActions as List)) {
        if (item.action.disabled != null) {
          return item;
        }
      }
      return null;
    }
    return null;
  }

  /// 1:1: `private tryGetValidActionToApply(...)`.
  dynamic tryGetValidActionToApply(CodeActionTrigger trigger, dynamic actions) {
    if ((actions.validActions as List).isEmpty) {
      return null;
    }
    if ((trigger.autoApply == CodeActionAutoApply.First &&
            (actions.validActions as List).isNotEmpty) ||
        (trigger.autoApply == CodeActionAutoApply.IfSingle &&
            (actions.validActions as List).length == 1)) {
      return actions.validActions[0];
    }
    return null;
  }

  /// 1:1: `public async showCodeActionList(actions, at, options)`.
  Future<void> showCodeActionList(
      dynamic actions, dynamic at, Map<String, Object?> options) async {
    final dynamic currentDecorations =
        (_editor as dynamic).createDecorationsCollection();

    final Object? editorDom = (_editor as dynamic).getDomNode();
    if (editorDom == null) {
      return;
    }

    final dynamic actionsToShow =
        options['includeDisabledActions'] == true &&
                (_showDisabled || (actions.validActions as List).isEmpty)
            ? actions.allActions
            : actions.validActions;
    if ((actionsToShow as List).isEmpty) {
      return;
    }

    final dynamic anchor =
        Position.isIPosition(at) ? toCoords(at as Position) : at;

    final Map<String, dynamic> delegate = <String, dynamic>{
      'onSelect': (dynamic action, [bool? preview]) {
        // 1:1: TS does not await applyCodeAction here.
        unawaited(applyCodeAction(
            action,
            true,
            preview == true,
            options['fromLightbulb'] == true
                ? ApplyCodeActionReason.FromAILightbulb
                : ApplyCodeActionReason.FromCodeActions));
        (_actionWidgetService as dynamic).hide(false);
        (currentDecorations as dynamic).clear();
      },
      'onHide': ([bool? didCancel]) {
        (_editor as dynamic).focus();
        (currentDecorations as dynamic).clear();
      },
      'onHover': (dynamic action, dynamic token) async {
        if (token.isCancellationRequested) {
          return null;
        }
        bool canPreview = false;
        final Object? actionKind = action.action.kind;
        if (actionKind != null) {
          final HierarchicalKind hierarchicalKind =
              HierarchicalKind(actionKind as String);
          final List<HierarchicalKind> refactorKinds = <HierarchicalKind>[
            CodeActionKind.RefactorExtract,
            CodeActionKind.RefactorInline,
            CodeActionKind.RefactorRewrite,
            CodeActionKind.RefactorMove,
            CodeActionKind.Source,
          ];
          canPreview = refactorKinds.any(
              (HierarchicalKind refactorKind) => refactorKind.contains(hierarchicalKind));
        }
        final dynamic edit = action.action.edit;
        final int editCount = edit == null ? 0 : (edit.edits as List?)?.length ?? 0;
        return <String, Object?>{'canPreview': canPreview || editCount > 0};
      },
      'onFocus': (dynamic action) {
        if (action != null && action.action != null) {
          final dynamic ranges = action.action.ranges;
          final dynamic diagnostics = action.action.diagnostics;
          (currentDecorations as dynamic).clear();
          if (ranges != null && (ranges as List).isNotEmpty) {
            final Iterable<Object?> decorations = (diagnostics != null &&
                    (diagnostics as List).length > 1)
                ? diagnostics.map<dynamic>((dynamic diagnostic) =>
                    <String, Object?>{'range': diagnostic, 'options': DECORATION})
                : ranges.map<dynamic>((dynamic range) =>
                    <String, Object?>{'range': range, 'options': DECORATION});
            (currentDecorations as dynamic).set(decorations.toList());
          } else if (diagnostics != null && (diagnostics as List).isNotEmpty) {
            (currentDecorations as dynamic).set(diagnostics
                .map<dynamic>((dynamic diagnostic) =>
                    <String, Object?>{'range': diagnostic, 'options': DECORATION})
                .toList());
            final dynamic diagnostic = diagnostics[0];
            if (diagnostic.startLineNumber != null &&
                diagnostic.startColumn != null) {
              final dynamic selectionText = (_editor as dynamic)
                  .getModel()
                  ?.getWordAtPosition(<String, Object?>{
                'lineNumber': diagnostic.startLineNumber,
                'column': diagnostic.startColumn,
              })?.word;
              codeActionControllerAriaStatus(codeActionControllerLocalize(
                'editingNewSelection',
                'Context: {0} at line {1} and column {2}.',
                <Object?>[
                  selectionText,
                  diagnostic.startLineNumber,
                  diagnostic.startColumn,
                ],
              ));
            }
          }
        } else {
          (currentDecorations as dynamic).clear();
        }
      },
    };

    (_actionWidgetService as dynamic).show(
      'codeActionWidget',
      true,
      codeActionControllerToMenuItems(
          actionsToShow, _shouldShowHeaders(), _resolver.getResolver()),
      delegate,
      anchor,
      editorDom,
      _getActionBarActions(actions, at, options),
    );
  }

  /// 1:1: `private toCoords(position)`.
  Map<String, Object?> toCoords(dynamic position) {
    if (!(_editor as dynamic).hasModel()) {
      return <String, Object?>{'x': 0, 'y': 0};
    }
    (_editor as dynamic).revealPosition(position, ScrollType.Immediate);
    (_editor as dynamic).render();

    final dynamic cursorCoords =
        (_editor as dynamic).getScrolledVisiblePosition(position);
    final Map<String, Object?> editorCoords =
        codeActionControllerGetDomNodePagePosition((_editor as dynamic).getDomNode());
    return <String, Object?>{
      'x': (editorCoords['left'] as num) + (cursorCoords.left as num),
      'y': (editorCoords['top'] as num) +
          (cursorCoords.top as num) +
          (cursorCoords.height as num),
    };
  }

  /// 1:1: `private _shouldShowHeaders()`.
  bool _shouldShowHeaders() {
    final dynamic model = (_editor as dynamic).getModel();
    return (_configurationService as dynamic).getValue(
        'editor.codeActionWidget.showHeaders',
        <String, Object?>{'resource': model?.uri}) as bool;
  }

  /// 1:1: `private _getActionBarActions(actions, at, options)`.
  List<Object?> _getActionBarActions(
      dynamic actions, dynamic at, Map<String, Object?> options) {
    if (options['fromLightbulb'] == true) {
      return <Object?>[];
    }

    final List<Object?> resultActions = (actions.documentation as List)
        .map<dynamic>((dynamic command) => <String, Object?>{
              'id': command.id,
              'label': command.title,
              'tooltip': command.tooltip ?? '',
              'class': null,
              'enabled': true,
              'run': () {
                final List<Object?> args =
                    (command.arguments as List<Object?>?) ?? <Object?>[];
                return (_commandService as dynamic).executeCommand(command.id, args);
              },
            })
        .toList();

    if (options['includeDisabledActions'] == true &&
        (actions.validActions as List).isNotEmpty &&
        (actions.allActions as List).length !=
            (actions.validActions as List).length) {
      resultActions.add(_showDisabled
          ? <String, Object?>{
              'id': 'hideMoreActions',
              'label': codeActionControllerLocalize('hideMoreActions', 'Hide Disabled'),
              'enabled': true,
              'tooltip': '',
              'class': null,
              'run': () {
                _showDisabled = false;
                return showCodeActionList(actions, at, options);
              },
            }
          : <String, Object?>{
              'id': 'showMoreActions',
              'label': codeActionControllerLocalize('showMoreActions', 'Show Disabled'),
              'enabled': true,
              'tooltip': '',
              'class': null,
              'run': () {
                _showDisabled = true;
                return showCodeActionList(actions, at, options);
              },
            });
    }
    return resultActions;
  }
}
