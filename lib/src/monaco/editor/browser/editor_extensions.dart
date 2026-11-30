// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/editorExtensions.ts @bfbf12b (726 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations: erased interfaces are local carriers; DOM/editor services are
// opaque carriers read via `as dynamic`.
// ---------------------------------------------------------------------------

import '../../nls.dart' show localize;
import '../../base/browser/dom.dart' show getActiveElement;
import '../../base/common/lifecycle.dart' show IDisposable, toDisposable;
import '../../base/common/themables.dart' show ThemeIcon;
import '../../base/common/types.dart' show assertType;
import '../../base/common/uri.dart' show URI;
import '../../platform/actions/common/actions.dart'
    show Action2, IAction2Options, MenuId, MenuRegistry;
import '../../platform/commands/common/commands.dart'
    show CommandsRegistry, ICommand, ICommandMetadata;
import '../../platform/contextkey/common/contextkey.dart'
    show ContextKeyExpr, ContextKeyExpression, IContextKeyService;
import '../../platform/instantiation/common/instantiation.dart' as inst
    show ServicesAccessor;
import '../../platform/keybinding/common/keybindings_registry.dart'
    show IKeybindingsPlatform, IKeybindingRule, KeybindingsRegistry, KeybindingWeight;
import '../../platform/log/common/log.dart' show ILogService;
import '../../platform/registry/common/platform.dart' show Registry;
import '../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../common/core/position.dart' show Position;
import '../common/editor_common.dart' show IEditorContribution;
import './services/code_editor_service.dart' show ICodeEditorService;
import '../../platform/telemetry/common/telemetry.dart' show ITelemetryService;
import './trigger_inline_edit_commands_registry.dart'
    show TriggerInlineEditCommandsRegistry;

/// 1:1: `type ServicesAccessor`
typedef ServicesAccessor = inst.ServicesAccessor;

/// 1:1: `export const enum EditorContributionInstantiation`
class EditorContributionInstantiation {
  const EditorContributionInstantiation._();
  static const int Eager = 0;
  static const int AfterFirstRender = 1;
  static const int BeforeFirstInteraction = 2;
  static const int Eventually = 3;
  static const int Lazy = 4;
}

/// 1:1: `interface IEditorContributionDescription`
class IEditorContributionDescription {
  IEditorContributionDescription({
    required this.id,
    required this.ctor,
    required this.instantiation,
  });

  final String id;
  final Object ctor;
  final int instantiation;
}

/// 1:1: `interface IDiffEditorContributionDescription`
class IDiffEditorContributionDescription {
  IDiffEditorContributionDescription({required this.id, required this.ctor});

  final String id;
  final Object ctor;
}

/// 1:1: `interface ICommandKeybindingsOptions`
class ICommandKeybindingsOptions {
  ICommandKeybindingsOptions({
    required this.weight,
    this.kbExpr,
    this.primary,
    this.secondary,
    this.win,
    this.linux,
    this.mac,
    this.args,
  });

  final int weight;
  final ContextKeyExpression? kbExpr;
  final int? primary;
  final Object? secondary;
  final IKeybindingsPlatform? win;
  final IKeybindingsPlatform? linux;
  final IKeybindingsPlatform? mac;
  final Object? args;
}

/// 1:1: `interface ICommandMenuOptions`
class ICommandMenuOptions {
  ICommandMenuOptions({
    required this.menuId,
    required this.group,
    required this.order,
    required this.title,
    this.when,
    this.icon,
  });

  final Object menuId;
  final String group;
  final int order;
  final Object title;
  final ContextKeyExpression? when;
  final ThemeIcon? icon;
}

/// 1:1: `interface ICommandOptions`
class ICommandOptions {
  ICommandOptions({
    required this.id,
    required this.precondition,
    this.kbOpts,
    this.metadata,
    this.menuOpts,
    this.canTriggerInlineEdits,
  });

  final String id;
  final ContextKeyExpression? precondition;
  final Object? kbOpts; // ICommandKeybindingsOptions or List thereof
  final ICommandMetadata? metadata;
  final Object? menuOpts; // ICommandMenuOptions or List thereof
  final bool? canTriggerInlineEdits;
}

/// 1:1: `export abstract class Command`
abstract class Command {
  Command(this.options)
      : id = options.id,
        precondition = options.precondition,
        metadata = options.metadata,
        canTriggerInlineEdits = options.canTriggerInlineEdits;

  final ICommandOptions options;
  final String id;
  final ContextKeyExpression? precondition;
  final ICommandMetadata? metadata;
  final bool? canTriggerInlineEdits;

  void register() {
    final Object? menuOpts = options.menuOpts;
    if (menuOpts is List) {
      for (final Object item in menuOpts) {
        _registerMenuItem(item as ICommandMenuOptions);
      }
    } else if (menuOpts != null) {
      _registerMenuItem(menuOpts as ICommandMenuOptions);
    }

    final Object? kbOpts = options.kbOpts;
    if (kbOpts != null) {
      final List<Object> kbOptsArr =
          kbOpts is List ? kbOpts.cast<Object>() : <Object>[kbOpts];
      for (final Object opt in kbOptsArr) {
        final ICommandKeybindingsOptions kb = opt as ICommandKeybindingsOptions;
        ContextKeyExpression? kbWhen = kb.kbExpr;
        if (precondition != null) {
          kbWhen = kbWhen != null
              ? ContextKeyExpr.and(<ContextKeyExpression?>[kbWhen, precondition!])
              : precondition;
        }

        final IKeybindingRule desc = IKeybindingRule(
          id: id,
          weight: kb.weight,
          args: kb.args,
          when: kbWhen,
          primary: kb.primary,
          secondary: kb.secondary as List<int>?,
          win: kb.win,
          linux: kb.linux,
          mac: kb.mac,
        );

        KeybindingsRegistry.registerKeybindingRule(desc);
      }
    }

    CommandsRegistry.registerCommand(ICommand(
      id: id,
      handler: (Object accessor, List<Object?> args) =>
          runCommand(accessor as ServicesAccessor, args.isNotEmpty ? args.first : null),
      metadata: metadata,
    ));

    if (canTriggerInlineEdits == true) {
      TriggerInlineEditCommandsRegistry.registerCommand(id);
    }
  }

  void _registerMenuItem(ICommandMenuOptions item) {
    MenuRegistry.appendMenuItem(item.menuId as dynamic, <String, Object?>{
      'group': item.group,
      'command': <String, Object?>{
        'id': id,
        'title': item.title,
        'icon': item.icon,
        'precondition': precondition,
      },
      'when': item.when,
      'order': item.order,
    });
  }

  Object? runCommand(ServicesAccessor accessor, Object? args);
}

/// 1:1: `type CommandImplementation`
typedef CommandImplementation = Object? Function(
    ServicesAccessor accessor, Object? args);

/// 1:1: `interface ICommandImplementationRegistration`
class ICommandImplementationRegistration {
  ICommandImplementationRegistration({
    required this.priority,
    required this.name,
    required this.implementation,
    this.when,
  });

  int priority;
  final String name;
  final CommandImplementation implementation;
  final ContextKeyExpression? when;
}

/// 1:1: `export class MultiCommand`
class MultiCommand extends Command {
  MultiCommand(ICommandOptions opts) : super(opts);

  final List<ICommandImplementationRegistration> _implementations =
      <ICommandImplementationRegistration>[];

  /// A higher priority gets to be looked at first
  IDisposable addImplementation(int priority, String name,
      CommandImplementation implementation, [ContextKeyExpression? when]) {
    final ICommandImplementationRegistration reg =
        ICommandImplementationRegistration(
            priority: priority,
            name: name,
            implementation: implementation,
            when: when);
    _implementations.add(reg);
    _implementations.sort((a, b) => b.priority - a.priority);
    return toDisposable(() {
      for (int i = 0; i < _implementations.length; i++) {
        if (identical(_implementations[i].implementation, implementation)) {
          _implementations.removeAt(i);
          return;
        }
      }
    });
  }

  @override
  Object? runCommand(ServicesAccessor accessor, Object? args) {
    final Object logService = accessor.get(ILogService) as Object;
    final Object contextKeyService = accessor.get(IContextKeyService) as Object;
    (logService as dynamic).trace(
        "Executing Command '$id' which has ${_implementations.length} bound.");
    for (final ICommandImplementationRegistration impl in _implementations) {
      if (impl.when != null) {
        final Object? context = (contextKeyService as dynamic)
            .getContext(getActiveElement());
        final bool value = (impl.when as dynamic).evaluate(context) as bool;
        if (!value) {
          continue;
        }
      }
      final Object? result = impl.implementation(accessor, args);
      if (result != null && result != false) {
        (logService as dynamic)
            .trace("Command '$id' was handled by '${impl.name}'.");
        if (result is bool) {
          return null;
        }
        return result;
      }
    }
    (logService as dynamic)
        .trace("The Command '$id' was not handled by any implementation.");
    return null;
  }
}

/// 1:1: `export class ProxyCommand`
class ProxyCommand extends Command {
  ProxyCommand(this.command, ICommandOptions opts) : super(opts);

  final Command command;

  @override
  Object? runCommand(ServicesAccessor accessor, Object? args) =>
      command.runCommand(accessor, args);
}

/// 1:1: `export abstract class EditorCommand`
abstract class EditorCommand extends Command {
  EditorCommand(ICommandOptions opts) : super(opts);

  Object? runEditorCommand(
      ServicesAccessor accessor, Object editor, Object? args);

  @override
  Object? runCommand(ServicesAccessor accessor, Object? args) =>
      _runEditorCommand(accessor, args, precondition,
          (ServicesAccessor a, Object e, Object? args2) =>
              runEditorCommand(a, e, args2));

  /// 1:1: `EditorCommand.runEditorCommand` static
  static Object? _runEditorCommand(
    ServicesAccessor accessor,
    Object? args,
    ContextKeyExpression? precondition,
    Object? Function(ServicesAccessor, Object, Object?) runner,
  ) {
    final Object codeEditorService = accessor.get(ICodeEditorService) as Object;
    Object? editor = (codeEditorService as dynamic).getFocusedCodeEditor() ??
        (codeEditorService as dynamic).getActiveCodeEditor();
    if (editor == null) {
      // well, at least we tried...
      return null;
    }

    return (editor as dynamic).invokeWithinContext((Object editorAccessor) {
      final Object kbService = (editorAccessor as ServicesAccessor).get(IContextKeyService) as Object;
      if (!((kbService as dynamic)
          .contextMatchesRules(precondition ?? null) as bool)) {
        // precondition does not hold
        return null;
      }

      return runner(editorAccessor as ServicesAccessor, editor, args);
    });
  }
}

/// 1:1: `interface IEditorActionContextMenuOptions`
class IEditorActionContextMenuOptions {
  IEditorActionContextMenuOptions({
    required this.group,
    required this.order,
    this.when,
    this.menuId,
  });

  final String group;
  final int order;
  final ContextKeyExpression? when;
  final Object? menuId;
}

/// 1:1: `type IActionOptions`
class IActionOptions extends ICommandOptions {
  IActionOptions({
    required String id,
    required ContextKeyExpression? precondition,
    required this.label,
    this.alias,
    this.contextMenuOpts,
    Object? kbOpts,
    ICommandMetadata? metadata,
    Object? menuOpts,
    bool? canTriggerInlineEdits,
  }) : super(
          id: id,
          precondition: precondition,
          kbOpts: kbOpts,
          metadata: metadata,
          menuOpts: menuOpts,
          canTriggerInlineEdits: canTriggerInlineEdits,
        );

  final Object label; // String or ILocalizedString
  final String? alias;
  final Object? contextMenuOpts;

  static ICommandOptions convertOptions(IActionOptions opts) {
    List<ICommandMenuOptions> menuOpts;
    final Object? rawMenuOpts = opts.menuOpts;
    if (rawMenuOpts is List) {
      menuOpts = rawMenuOpts.cast<ICommandMenuOptions>();
    } else if (rawMenuOpts != null) {
      menuOpts = <ICommandMenuOptions>[rawMenuOpts as ICommandMenuOptions];
    } else {
      menuOpts = <ICommandMenuOptions>[];
    }

    ICommandMenuOptions withDefaults(ICommandMenuOptions item) {
      final Object menuId = item.menuId;
      final Object title = item.title;
      final ContextKeyExpression? when = item.when;
      return ICommandMenuOptions(
        menuId: menuId,
        group: item.group,
        order: item.order,
        title: title,
        icon: item.icon,
        when: ContextKeyExpr.and(<ContextKeyExpression?>[
          opts.precondition,
          when,
        ]),
      );
    }

    final Object? ctxMenu = opts.contextMenuOpts;
    if (ctxMenu is List) {
      menuOpts.addAll(ctxMenu
          .map((dynamic e) => withDefaults(e as ICommandMenuOptions)));
    } else if (ctxMenu != null) {
      menuOpts.add(withDefaults(ctxMenu as ICommandMenuOptions));
    }

    return ICommandOptions(
      id: opts.id,
      precondition: opts.precondition,
      kbOpts: opts.kbOpts,
      metadata: opts.metadata,
      menuOpts: menuOpts,
      canTriggerInlineEdits: opts.canTriggerInlineEdits,
    );
  }
}

/// 1:1: `export abstract class EditorAction`
abstract class EditorAction extends EditorCommand {
  EditorAction(IActionOptions opts) : super(IActionOptions.convertOptions(opts)) {
    final Object label = opts.label;
    if (label is String) {
      this.label = label;
      alias = opts.alias ?? label;
    } else {
      this.label = (label as dynamic).value as String;
      alias = opts.alias ?? (label as dynamic).original as String;
    }
  }

  late final String label;
  late final String alias;

  @override
  Object? runEditorCommand(
          ServicesAccessor accessor, Object editor, Object? args) =>
      run(accessor, editor, args ?? <Object, Object?>{});

  /// 1:1: `reportTelemetry` (telemetry logging)
  void reportTelemetry(ServicesAccessor accessor, Object editor) {
    final Object telemetryService = accessor.get(ITelemetryService) as Object;
    (telemetryService as dynamic).publicLog2('editorActionInvoked', <String, Object?>{
      'name': label,
      'id': id,
    });
  }

  Object? run(ServicesAccessor accessor, Object editor, Object? args);
}

/// 1:1: `type EditorActionImplementation`
typedef EditorActionImplementation = Object? Function(
    ServicesAccessor accessor, Object editor, Object? args);

/// 1:1: `export class MultiEditorAction`
class MultiEditorAction extends EditorAction {
  MultiEditorAction(IActionOptions opts) : super(opts);

  final List<List<Object>> _implementations = <List<Object>>[];

  /// A higher priority gets to be looked at first
  IDisposable addImplementation(
      int priority, EditorActionImplementation implementation) {
    _implementations.add(<Object>[priority, implementation]);
    _implementations.sort((a, b) => (b[0] as int) - (a[0] as int));
    return toDisposable(() {
      for (int i = 0; i < _implementations.length; i++) {
        if (identical(_implementations[i][1], implementation)) {
          _implementations.removeAt(i);
          return;
        }
      }
    });
  }

  @override
  Object? run(ServicesAccessor accessor, Object editor, Object? args) {
    for (final List<Object> impl in _implementations) {
      final Object? result =
          (impl[1] as EditorActionImplementation)(accessor, editor, args);
      if (result != null && result != false) {
        if (result is bool) {
          return null;
        }
        return result;
      }
    }
    return null;
  }
}

/// 1:1: `export abstract class EditorAction2`
abstract class EditorAction2 extends Action2 {
  EditorAction2(IAction2Options desc) : super(desc);

  @override
  void run(ServicesAccessor accessor, [List<Object?> args = const <Object?>[]]) {
    // Find the editor with text focus or active
    final Object codeEditorService = accessor.get(ICodeEditorService) as Object;
    Object? editor = (codeEditorService as dynamic).getFocusedCodeEditor() ??
        (codeEditorService as dynamic).getActiveCodeEditor();
    if (editor == null) {
      // well, at least we tried...
      return null;
    }
    // precondition does hold
    return (editor as dynamic).invokeWithinContext((Object editorAccessor) {
      final Object kbService = (editorAccessor as ServicesAccessor).get(IContextKeyService) as Object;
      final Object logService = (editorAccessor as ServicesAccessor).get(ILogService) as Object;
      final bool enabled = (kbService as dynamic).contextMatchesRules(null) as bool;
      if (!enabled) {
        (logService as dynamic).debug(
            '[EditorAction2] NOT running command because its precondition is FALSE',
            '');
        return null;
      }
      return runEditorCommand(editorAccessor as ServicesAccessor, editor, args);
    });
  }

  Object? runEditorCommand(
      ServicesAccessor accessor, Object editor, List<Object?> args);
}

/// 1:1: `class EditorContributionRegistry`
class EditorContributionRegistry {
  EditorContributionRegistry._();

  static final EditorContributionRegistry INSTANCE =
      EditorContributionRegistry._();

  final List<IEditorContributionDescription> editorContributions =
      <IEditorContributionDescription>[];
  final List<IDiffEditorContributionDescription> diffEditorContributions =
      <IDiffEditorContributionDescription>[];
  final List<EditorAction> editorActions = <EditorAction>[];
  final Map<String, EditorCommand> editorCommands = <String, EditorCommand>{};

  void registerEditorContribution(
      String id, Object ctor, int instantiation) {
    editorContributions.add(IEditorContributionDescription(
        id: id, ctor: ctor, instantiation: instantiation));
  }

  List<IEditorContributionDescription> getEditorContributions() =>
      List<IEditorContributionDescription>.from(editorContributions);

  void registerDiffEditorContribution(String id, Object ctor) {
    diffEditorContributions.add(
        IDiffEditorContributionDescription(id: id, ctor: ctor));
  }

  List<IDiffEditorContributionDescription> getDiffEditorContributions() =>
      List<IDiffEditorContributionDescription>.from(diffEditorContributions);

  void registerEditorAction(EditorAction action) {
    action.register();
    editorActions.add(action);
  }

  Iterable<EditorAction> getEditorActions() => editorActions;

  void registerEditorCommand(EditorCommand editorCommand) {
    editorCommand.register();
    editorCommands[editorCommand.id] = editorCommand;
  }

  EditorCommand? getEditorCommand(String commandId) => editorCommands[commandId];
}

/// 1:1: `namespace EditorExtensionsRegistry`
class EditorExtensionsRegistry {
  static EditorCommand? getEditorCommand(String commandId) =>
      EditorContributionRegistry.INSTANCE.getEditorCommand(commandId);

  static Iterable<EditorAction> getEditorActions() =>
      EditorContributionRegistry.INSTANCE.getEditorActions();

  static List<IEditorContributionDescription> getEditorContributions() =>
      EditorContributionRegistry.INSTANCE.getEditorContributions();

  static List<IEditorContributionDescription> getSomeEditorContributions(
          List<String> ids) =>
      EditorContributionRegistry.INSTANCE
          .getEditorContributions()
          .where((IEditorContributionDescription c) => ids.contains(c.id))
          .toList();

  static List<IDiffEditorContributionDescription>
      getDiffEditorContributions() =>
          EditorContributionRegistry.INSTANCE.getDiffEditorContributions();
}

/// 1:1: module-level registry registration.
void registerEditorExtensionsRegistry() {
  Registry.add('editor.contributions', EditorContributionRegistry.INSTANCE);
}

T registerCommand<T extends Command>(T command) {
  command.register();
  return command;
}

/// 1:1: registration helpers
/// 1:1: `registerModelAndPositionCommand`
void registerModelAndPositionCommand(
  String id,
  Object? Function(ServicesAccessor accessor, Object model, Position position,
          [List<Object?> args])
      handler,
) {
  CommandsRegistry.registerCommand(ICommand(
    id: id,
    handler: (Object accessor, List<Object?> args) {
      final Object model = args.isNotEmpty ? args[0] as Object : Object();
      final Position position =
          args.length > 1 ? args[1] as Position : Position(1, 1);
      return handler(
          accessor as ServicesAccessor, model, position, args.sublist(2));
    },
  ));
}

T registerEditorCommand<T extends EditorCommand>(T editorCommand) {
  EditorContributionRegistry.INSTANCE.registerEditorCommand(editorCommand);
  return editorCommand;
}

T registerEditorAction<T extends EditorAction>(T Function() ctor) {
  final T action = ctor();
  EditorContributionRegistry.INSTANCE.registerEditorAction(action);
  return action;
}

T registerMultiEditorAction<T extends MultiEditorAction>(T action) {
  EditorContributionRegistry.INSTANCE.registerEditorAction(action);
  return action;
}

void registerInstantiatedEditorAction(EditorAction editorAction) {
  EditorContributionRegistry.INSTANCE.registerEditorAction(editorAction);
}

void registerEditorContribution(
    String id, Object ctor, int instantiation) {
  EditorContributionRegistry.INSTANCE.registerEditorContribution(
      id, ctor, instantiation);
}

void registerDiffEditorContribution(String id, Object ctor) {
  EditorContributionRegistry.INSTANCE.registerDiffEditorContribution(id, ctor);
}

/// Built-in commands, registered at module load in the source.
late final MultiCommand UndoCommand = registerCommand(MultiCommand(ICommandOptions(
  id: 'undo',
  precondition: null,
  kbOpts: ICommandKeybindingsOptions(
    weight: KeybindingWeight.EditorCore,
    primary: KeyMod.CtrlCmd | KeyCode.KeyZ,
  ),
  menuOpts: <ICommandMenuOptions>[
    ICommandMenuOptions(
        menuId: MenuId.MenubarEditMenu,
        group: '1_do',
        title: localize(<String, Object?>{
          'key': 'miUndo',
          'comment': <String>['&& denotes a mnemonic'],
        }, '&&Undo'),
        order: 1),
    ICommandMenuOptions(
        menuId: MenuId.CommandPalette,
        group: '',
        title: localize('undo', 'Undo'),
        order: 1),
    ICommandMenuOptions(
        menuId: MenuId.SimpleEditorContext,
        group: '1_do',
        title: localize('undo', 'Undo'),
        order: 1),
  ],
)));

late final MultiCommand RedoCommand = registerCommand(MultiCommand(ICommandOptions(
  id: 'redo',
  precondition: null,
  kbOpts: ICommandKeybindingsOptions(
    weight: KeybindingWeight.EditorCore,
    primary: KeyMod.CtrlCmd | KeyCode.KeyY,
    secondary: <int>[KeyMod.CtrlCmd | KeyMod.Shift | KeyCode.KeyZ],
    mac: IKeybindingsPlatform(
      primary: KeyMod.CtrlCmd | KeyMod.Shift | KeyCode.KeyZ,
    ),
  ),
  menuOpts: <ICommandMenuOptions>[
    ICommandMenuOptions(
        menuId: MenuId.MenubarEditMenu,
        group: '1_do',
        title: localize(<String, Object?>{
          'key': 'miRedo',
          'comment': <String>['&& denotes a mnemonic'],
        }, '&&Redo'),
        order: 2),
    ICommandMenuOptions(
        menuId: MenuId.CommandPalette,
        group: '',
        title: localize('redo', 'Redo'),
        order: 1),
    ICommandMenuOptions(
        menuId: MenuId.SimpleEditorContext,
        group: '1_do',
        title: localize('redo', 'Redo'),
        order: 2),
  ],
)));

late final MultiCommand SelectAllCommand =
    registerCommand(MultiCommand(ICommandOptions(
  id: 'editor.action.selectAll',
  precondition: null,
  kbOpts: ICommandKeybindingsOptions(
    weight: KeybindingWeight.EditorCore,
    kbExpr: ContextKeyExpr.and(<ContextKeyExpression?>[]),
    primary: KeyMod.CtrlCmd | KeyCode.KeyA,
  ),
  menuOpts: <ICommandMenuOptions>[
    ICommandMenuOptions(
        menuId: MenuId.MenubarSelectionMenu,
        group: '1_basic',
        title: localize(<String, Object?>{
          'key': 'miSelectAll',
          'comment': <String>['&& denotes a mnemonic'],
        }, '&&Select All'),
        order: 1),
    ICommandMenuOptions(
        menuId: MenuId.CommandPalette,
        group: '',
        title: localize('selectAll', 'Select All'),
        order: 1),
    ICommandMenuOptions(
        menuId: MenuId.SimpleEditorContext,
        group: '9_select',
        title: localize('selectAll', 'Select All'),
        order: 1),
  ],
)));

/// Dart has no top-level statements; call this to install the built-in
/// commands and registry registration (source does so at module load).
void registerEditorExtensions() {
  registerEditorExtensionsRegistry();
  UndoCommand; // lazy init registers the command
  registerCommand(ProxyCommand(UndoCommand,
      ICommandOptions(id: 'default:undo', precondition: null)));
  RedoCommand; // lazy init registers the command
  registerCommand(ProxyCommand(RedoCommand,
      ICommandOptions(id: 'default:redo', precondition: null)));
  SelectAllCommand; // lazy init registers the command
}
