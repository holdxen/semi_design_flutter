// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/standalone/browser/quick_access/standaloneCommandsQuickAccess.ts
// (86 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType, ServicesAccessor;
import '../../../../platform/keybinding/common/keybinding.dart'
    show IKeybindingServiceType;
import '../../../../platform/commands/common/commands.dart'
    show ICommandServiceType;
import '../../../../platform/telemetry/common/telemetry.dart'
    show ITelemetryServiceType;
import '../../../../platform/dialogs/common/dialogs.dart'
    show IDialogServiceType;
import '../../../../platform/actions/common/actions.dart' show MenuId;
import '../../../../platform/quickinput/browser/commands_quick_access.dart'
    show ICommandQuickPick, ICommandsQuickAccessOptions;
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
    show EditorAction, IActionOptions, ICommandKeybindingsOptions,
    ICommandMenuOptions, registerEditorAction;
import '../../../browser/services/code_editor_service.dart' show ICodeEditorServiceType;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../common/standalone_strings.dart' show QuickCommandNLS;
import '../../../contrib/quick_access/browser/commands_quick_access.dart'
    show AbstractEditorCommandsQuickAccessProvider;
import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/key_codes.dart' show KeyCode;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;

/// 1:1: `export class StandaloneCommandsQuickAccessProvider`.
class StandaloneCommandsQuickAccessProvider
    extends AbstractEditorCommandsQuickAccessProvider {
  StandaloneCommandsQuickAccessProvider(
    IInstantiationServiceType instantiationService,
    this.codeEditorService,
    IKeybindingServiceType keybindingService,
    ICommandServiceType commandService,
    ITelemetryServiceType telemetryService,
    IDialogServiceType dialogService,
  ) : super(
          ICommandsQuickAccessOptions(showAlias: false),
          instantiationService,
          keybindingService,
          commandService,
          telemetryService,
          dialogService,
        );

  static const String PREFIX = ':';

  final ICodeEditorServiceType codeEditorService;

  @override
  Object? get activeTextEditorControl =>
      (codeEditorService as dynamic).getFocusedCodeEditor();

  @override
  Future<List<ICommandQuickPick>> getCommandPicks(
          CancellationToken token) async =>
      getCodeEditorCommandPicks();

  @override
  bool hasAdditionalCommandPicks(String prefix, CancellationToken token) => false;

  @override
  Future<List<Object>> getAdditionalCommandPicks(
    List<ICommandQuickPick> existingPicks,
    List<ICommandQuickPick> additionalPicks,
    String prefix,
    CancellationToken token,
  ) async => <Object>[];
}

/// 1:1: `export class GotoLineAction extends EditorAction`.
class GotoLineAction extends EditorAction {
  GotoLineAction()
      : super(IActionOptions(
          id: ID,
          precondition: null,
          label: QuickCommandNLS.quickCommandActionLabel,
          alias: 'Command Palette',
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.focus,
            primary: KeyCode.F1,
            weight: KeybindingWeight.EditorContrib,
          ),
          // The ported `IActionOptions.convertOptions` casts
          // `contextMenuOpts` to `ICommandMenuOptions`; use that carrier so
          // construction preserves the TS group/order values.
          contextMenuOpts: ICommandMenuOptions(
            menuId: MenuId.EditorContext,
            group: 'z_commands',
            order: 1,
            title: '',
          ),
        ));

  static const String ID = 'editor.action.quickCommand';

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    (accessor.get(IQuickInputService) as dynamic)
        .quickAccess
        .show(StandaloneCommandsQuickAccessProvider.PREFIX);
  }
}

/// 1:1: module-level registrations.
void registerStandaloneCommandsQuickAccess() {
  registerEditorAction(() => GotoLineAction());
  (Registry.as(Extensions.Quickaccess) as IQuickAccessRegistry)
      .registerQuickAccessProvider(IQuickAccessProviderDescriptor(
    ctor: StandaloneCommandsQuickAccessProvider,
    prefix: StandaloneCommandsQuickAccessProvider.PREFIX,
    helpEntries: <IQuickAccessProviderHelp>[
      IQuickAccessProviderHelp(
        description: QuickCommandNLS.quickCommandHelp,
        commandId: GotoLineAction.ID,
      ),
    ],
  ));
}
