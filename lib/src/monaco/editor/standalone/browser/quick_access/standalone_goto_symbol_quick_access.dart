// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/standalone/browser/quick_access/standaloneGotoSymbolQuickAccess.ts
// (76 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the abstract provider / registries are local carriers so the
// registration and action behavior can be replayed.
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart' show Event;
import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../platform/quickinput/common/quick_input.dart'
    show IQuickInputService;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;
import '../../../browser/editor_extensions.dart'
    show
        EditorAction,
        IActionOptions,
        ICommandMenuOptions,
        ICommandKeybindingsOptions,
        ServicesAccessor;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../common/standalone_strings.dart' show QuickOutlineNLS;

/// 1:1: `AbstractGotoSymbolQuickAccessProvider` subset (provider not ported yet).
class AbstractGotoSymbolQuickAccessProvider {
  AbstractGotoSymbolQuickAccessProvider(this.languageFeaturesService,
      this.outlineModelService);
  static const String PREFIX = '@';
  static const String PREFIX_BY_CATEGORY = '@:';

  final Object languageFeaturesService;
  final Object outlineModelService;
}

/// 1:1: registration seam.
class StandaloneGotoSymbolQuickAccessEnvironment {
  StandaloneGotoSymbolQuickAccessEnvironment({
    required this.registerAction,
    required this.registerQuickAccessProvider,
  });
  final void Function(String id) registerAction;
  final void Function(Map<String, Object?> provider) registerQuickAccessProvider;
}

/// 1:1: `StandaloneGotoSymbolQuickAccessProvider`.
class StandaloneGotoSymbolQuickAccessProvider
    extends AbstractGotoSymbolQuickAccessProvider {
  StandaloneGotoSymbolQuickAccessProvider(
    this.editorService,
    Object languageFeaturesService,
    Object outlineModelService,
  ) : super(languageFeaturesService, outlineModelService);

  final Object editorService;

  final Event<Object> onDidActiveTextEditorControlChange =
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
          _noDisposable;

  static const _NoDisposable _noDisposable = _NoDisposable();

  Object? get activeTextEditorControl =>
      (editorService as dynamic).getFocusedCodeEditor();
}

class _NoDisposable implements IDisposable {
  const _NoDisposable();
  @override
  void dispose() {}
}

/// 1:1: `GotoSymbolAction`.
class GotoSymbolAction extends EditorAction {
  GotoSymbolAction() : _actionOptions = _options, super(_options);

  static final IActionOptions _options = IActionOptions(
          id: ID,
          label: QuickOutlineNLS.quickOutlineActionLabel,
          alias: 'Go to Symbol...',
          precondition: EditorContextKeys.hasDocumentSymbolProvider,
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.focus,
            primary: KeyMod.CtrlCmd | KeyMod.Shift | KeyCode.KeyO,
            weight: KeybindingWeight.EditorContrib,
          ),
          contextMenuOpts: ICommandMenuOptions(
            menuId: Object(),
            group: 'navigation',
            order: 3,
            title: '',
          ),
        );

  final IActionOptions _actionOptions;
  IActionOptions get actionOptions => _actionOptions;

  static const String ID = 'editor.action.quickOutline';

  @override
  void run(ServicesAccessor accessor, Object editor, [Object? args]) {
    (accessor as dynamic).get(IQuickInputService).quickAccess.show(
        AbstractGotoSymbolQuickAccessProvider.PREFIX,
        <String, Object?>{'itemActivation': 0});
  }
}

/// 1:1: side-effect registrations.
void registerStandaloneGotoSymbolQuickAccess(
    StandaloneGotoSymbolQuickAccessEnvironment env) {
  env.registerAction(GotoSymbolAction.ID);
  env.registerQuickAccessProvider(<String, Object?>{
    'prefix': AbstractGotoSymbolQuickAccessProvider.PREFIX,
    'helpEntries': <Object>[
      <String, Object?>{
        'description': QuickOutlineNLS.quickOutlineActionLabel,
        'prefix': AbstractGotoSymbolQuickAccessProvider.PREFIX,
        'commandId': GotoSymbolAction.ID,
      },
      <String, Object?>{
        'description': QuickOutlineNLS.quickOutlineByCategoryActionLabel,
        'prefix': AbstractGotoSymbolQuickAccessProvider.PREFIX_BY_CATEGORY,
      },
    ],
  });
}
