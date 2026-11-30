// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/standalone/browser/quick_access/standaloneGotoLineQuickAccess.ts
// (93 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart' show Event;
import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show IKeybindingsPlatform, KeybindingWeight;
import '../../../../platform/quickinput/common/quick_access.dart'
    show
        Extensions,
        IQuickAccessProviderDescriptor,
        IQuickAccessProviderHelp,
        IQuickAccessRegistry;
import '../../../../platform/quickinput/common/quick_input.dart'
    show IQuickInputService;
import '../../../../platform/registry/common/platform.dart' show Registry;
import '../../../browser/editor_extensions.dart'
    show
        EditorAction,
        IActionOptions,
        ICommandKeybindingsOptions,
        registerEditorAction;
import '../../../browser/services/code_editor_service.dart'
    show ICodeEditorServiceType;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../common/standalone_strings.dart' show GoToLineNLS;
import '../../../contrib/quick_access/browser/goto_line_quick_access.dart'
    show AbstractGotoLineQuickAccessProvider;

/// 1:1: `export class StandaloneGotoLineQuickAccessProvider`.
class StandaloneGotoLineQuickAccessProvider
    extends AbstractGotoLineQuickAccessProvider {
  StandaloneGotoLineQuickAccessProvider(
    this.editorService,
    this.storageService,
  ) : super();

  static const String GO_TO_LINE_PREFIX = ':';
  static const String GO_TO_OFFSET_PREFIX = '::';

  final ICodeEditorServiceType editorService;

  @override
  final Object storageService;

  @override
  Event<void> get onDidActiveTextEditorControlChange =>
      (dynamic listener, [dynamic a, dynamic b]) => const _NoopDisposable();

  @override
  Object? get activeTextEditorControl =>
      (editorService as dynamic).getFocusedCodeEditor();
}

/// 1:1: `export class GotoLineAction`.
class GotoLineAction extends EditorAction {
  GotoLineAction()
      : super(IActionOptions(
          id: ID,
          precondition: null,
          label: GoToLineNLS.gotoLineActionLabel,
          alias: 'Go to Line/Column...',
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.focus,
            primary: KeyMod.CtrlCmd | KeyCode.KeyG,
            mac: IKeybindingsPlatform(primary: KeyMod.WinCtrl | KeyCode.KeyG),
            weight: KeybindingWeight.EditorContrib,
          ),
        ));

  static const String ID = 'editor.action.gotoLine';

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    (accessor.get(IQuickInputService) as dynamic).quickAccess.show(
        StandaloneGotoLineQuickAccessProvider.GO_TO_LINE_PREFIX);
  }
}

/// 1:1: `class GotoOffsetAction`.
class GotoOffsetAction extends EditorAction {
  GotoOffsetAction()
      : super(IActionOptions(
          id: ID,
          precondition: null,
          label: GoToLineNLS.gotoOffsetActionLabel,
          alias: 'Go to Offset...',
        ));

  static const String ID = 'editor.action.gotoOffset';

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    (accessor.get(IQuickInputService) as dynamic).quickAccess.show(
        StandaloneGotoLineQuickAccessProvider.GO_TO_OFFSET_PREFIX);
  }
}

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

/// 1:1: module-level registrations.
void registerStandaloneGotoLineQuickAccess() {
  final IQuickAccessRegistry registry =
      Registry.as(Extensions.Quickaccess) as IQuickAccessRegistry;
  registerEditorAction(() => GotoLineAction());
  registry.registerQuickAccessProvider(IQuickAccessProviderDescriptor(
    ctor: StandaloneGotoLineQuickAccessProvider,
    prefix: StandaloneGotoLineQuickAccessProvider.GO_TO_LINE_PREFIX,
    helpEntries: <IQuickAccessProviderHelp>[
      IQuickAccessProviderHelp(
        description: GoToLineNLS.gotoLineActionLabel,
        commandId: GotoLineAction.ID,
      ),
    ],
  ));
  registerEditorAction(() => GotoOffsetAction());
  registry.registerQuickAccessProvider(IQuickAccessProviderDescriptor(
    ctor: StandaloneGotoLineQuickAccessProvider,
    prefix: StandaloneGotoLineQuickAccessProvider.GO_TO_OFFSET_PREFIX,
    helpEntries: <IQuickAccessProviderHelp>[
      IQuickAccessProviderHelp(
        description: GoToLineNLS.gotoOffsetActionLabel,
        commandId: GotoOffsetAction.ID,
      ),
    ],
  ));
}
