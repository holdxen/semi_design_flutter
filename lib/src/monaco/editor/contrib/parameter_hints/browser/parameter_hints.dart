// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/parameterHints/browser/parameterHints.ts
// (142 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../base/common/lazy.dart' show Lazy;
import '../../../../nls.dart' show localize2;
import '../../../../platform/contextkey/common/contextkey.dart'
    show ContextKeyExpr, ContextKeyExpression;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show IKeybindingsPlatform, KeybindingWeight;
import '../../../browser/editor_extensions.dart'
    show
        EditorAction,
        EditorCommand,
        EditorContributionInstantiation,
        IActionOptions,
        ICommandKeybindingsOptions,
        ServicesAccessor,
        registerEditorAction,
        registerEditorCommand,
        registerEditorContribution;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../common/languages.dart' show SignatureHelpTriggerKind;
import '../../parameterHints/browser/parameter_hints_model.dart'
    show ParameterHintsModel, TriggerContext;
import '../../parameterHints/browser/provide_signature_help.dart' show Context, provideSignatureHelp;

/// 1:1: `export class ParameterHintsController`.
class ParameterHintsController {
  ParameterHintsController(
    this.editor,
    Object instantiationService,
    Object languageFeaturesService, [
    Object? modelOverride,
  ]) {
    model = modelOverride != null
        ? modelOverride
        : register(ParameterHintsModel(
      editor as dynamic,
      (languageFeaturesService as dynamic).signatureHelpProvider,
      ParameterHintsModel.DEFAULT_DELAY,
      provideSignatureHelp as dynamic,
    ));
    register(model.onChangedHints((Object? newParameterHints) {
      if (newParameterHints != null) {
        (widget.value as dynamic).show();
        (widget.value as dynamic).render(newParameterHints);
      } else {
        (widget.rawValue as dynamic)?.hide();
      }
    }));
    widget = Lazy<dynamic>(() => register((instantiationService as dynamic)
        .createInstance('ParameterHintsWidget', editor, model)));
  }

  static const String ID = 'editor.controller.parameterHints';

  static ParameterHintsController? get(Object editor) =>
      (editor as dynamic).getContribution(ID) as ParameterHintsController?;

  final Object editor;
  late final dynamic model;
  late final Lazy<dynamic> widget;

  Object register(Object disposable) {
    (editor as dynamic).addContribution(disposable);
    return disposable;
  }

  void cancel() => model.cancel();

  void previous() => (widget.rawValue as dynamic)?.previous();

  void next() => (widget.rawValue as dynamic)?.next();

  void trigger(TriggerContext context) => model.trigger(context, 0);
}

/// 1:1: `export class TriggerParameterHintsAction`.
class TriggerParameterHintsAction extends EditorAction {
  TriggerParameterHintsAction()
      : super(IActionOptions(
          id: 'editor.action.triggerParameterHints',
          precondition: null,
          label: localize2('parameterHints.trigger.label', 'Trigger Parameter Hints'),
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyMod.CtrlCmd | KeyMod.Shift | KeyCode.Space,
            weight: KeybindingWeight.EditorContrib,
          ),
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    ParameterHintsController.get(editor)?.trigger(
          TriggerContext(SignatureHelpTriggerKind.Invoke),
        );
  }
}

class _ParameterHintsCommand extends EditorCommand {
  _ParameterHintsCommand(
    String id,
    ContextKeyExpression? precondition,
    void Function(ParameterHintsController) handler, [
    ICommandKeybindingsOptions? kbOpts,
  ]) : super(IActionOptions(
          id: id,
          precondition: precondition,
          label: '',
          kbOpts: kbOpts,
        )) {
    _handler = handler;
  }

  late final void Function(ParameterHintsController) _handler;

  @override
  Object? runEditorCommand(ServicesAccessor accessor, Object editor, Object? args) {
    final ParameterHintsController? c = ParameterHintsController.get(editor);
    if (c != null) _handler(c);
    return null;
  }
}

/// 1:1: module-level registrations.
void registerParameterHints() {
  registerEditorContribution(ParameterHintsController.ID,
      ParameterHintsController, EditorContributionInstantiation.BeforeFirstInteraction);
  registerEditorAction(() => TriggerParameterHintsAction());

  const int weight = KeybindingWeight.EditorContrib + 75;
  registerEditorCommand(_ParameterHintsCommand(
        'closeParameterHints',
        Context.Visible,
        (ParameterHintsController c) => c.cancel(),
        ICommandKeybindingsOptions(
          weight: weight,
          kbExpr: EditorContextKeys.focus,
          primary: KeyCode.Escape,
          secondary: <int>[KeyMod.Shift | KeyCode.Escape],
        ),
      ));
  final ContextKeyExpression? visibleAndMultiple = ContextKeyExpr.and(<ContextKeyExpression?>[
    Context.Visible as dynamic,
    Context.MultipleSignatures as dynamic,
  ]);
  registerEditorCommand(_ParameterHintsCommand(
        'showPrevParameterHint',
        visibleAndMultiple,
        (ParameterHintsController c) => c.previous(),
        ICommandKeybindingsOptions(
          weight: weight,
          kbExpr: EditorContextKeys.focus,
          primary: KeyCode.UpArrow,
          secondary: <int>[KeyMod.Alt | KeyCode.UpArrow],
          mac: IKeybindingsPlatform(
            primary: KeyCode.UpArrow,
            secondary: <int>[
              KeyMod.Alt | KeyCode.UpArrow,
              KeyMod.WinCtrl | KeyCode.KeyP,
            ],
          ),
        ),
      ));
  registerEditorCommand(_ParameterHintsCommand(
        'showNextParameterHint',
        visibleAndMultiple,
        (ParameterHintsController c) => c.next(),
        ICommandKeybindingsOptions(
          weight: weight,
          kbExpr: EditorContextKeys.focus,
          primary: KeyCode.DownArrow,
          secondary: <int>[KeyMod.Alt | KeyCode.DownArrow],
          mac: IKeybindingsPlatform(
            primary: KeyCode.DownArrow,
            secondary: <int>[
              KeyMod.Alt | KeyCode.DownArrow,
              KeyMod.WinCtrl | KeyCode.KeyN,
            ],
          ),
        ),
      ));
}
