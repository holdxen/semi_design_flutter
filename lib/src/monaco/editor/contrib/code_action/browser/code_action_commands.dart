// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/codeAction/browser/codeActionCommands.ts
// (303 lines). Translated 1:1. Do not refactor.
// Adaptations: action descriptors are erased maps; controller lookup is a seam.
// ---------------------------------------------------------------------------

import '../../../../base/common/hierarchical_kind.dart' show HierarchicalKind;
import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../base/common/strings.dart' show escapeRegExpCharacters;
import '../common/types.dart'
    show
        CodeActionAutoApply,
        CodeActionCommandArgs,
        CodeActionFilter,
        CodeActionKind,
        CodeActionTriggerSource;
import '../../codeAction/browser/code_action.dart'
    show
        autoFixCommandId,
        codeActionCommandId,
        fixAllCommandId,
        organizeImportsCommandId,
        quickFixCommandId,
        refactorCommandId,
        sourceActionCommandId;
import '../../codeAction/browser/code_action_model.dart' show SUPPORTED_CODE_ACTIONS;

/// Injectable controller lookup.
dynamic Function(Object editor) getCodeActionController = (Object editor) => null;

String _contextKeyForSupportedActions(HierarchicalKind kind) =>
    'regex:$SUPPORTED_CODE_ACTIONS:(\\s|^)${escapeRegExpCharacters(kind.value)}\\b';

final Map<String, Object?> argsSchema = <String, Object?>{
  'type': 'object',
  'defaultSnippets': <Object?>[<String, Object?>{'body': <String, Object?>{'kind': ''}}],
  'properties': <String, Object?>{
    'kind': <String, Object?>{'type': 'string', 'description': 'Kind of the code action to run.'},
    'apply': <String, Object?>{
      'type': 'string',
      'description': 'Controls when the returned actions are applied.',
      'default': CodeActionAutoApply.IfSingle,
      'enum': <Object?>[
        CodeActionAutoApply.First,
        CodeActionAutoApply.IfSingle,
        CodeActionAutoApply.Never,
      ],
    },
    'preferred': <String, Object?>{
      'type': 'boolean',
      'default': false,
      'description': 'Controls if only preferred code actions should be returned.',
    },
  },
};

void _triggerCodeActionsForEditorSelection(
  Object editor,
  String notAvailableMessage,
  CodeActionFilter? filter,
  String? autoApply, [
  String triggerAction = CodeActionTriggerSource.Default,
]) {
  final dynamic controller = getCodeActionController(editor);
  controller?.manualTriggerAtCurrentPosition(
      notAvailableMessage, triggerAction, filter, autoApply);
}

/// Common erased descriptor surface.
abstract class CodeActionCommandLike {
  Map<String, Object?> get desc;
}

class QuickFixAction implements CodeActionCommandLike {
  @override
  final Map<String, Object?> desc = <String, Object?>{
    'id': quickFixCommandId,
    'title': 'Quick Fix...',
    'precondition': 'and:writable|hasProvider',
    'icon': 'lightbulb',
    'f1': true,
    'keybinding': <String, Object?>{
      'when': 'textFocus',
      'primary': KeyMod.CtrlCmd | KeyCode.Period,
      'weight': 45,
    },
    'menu': <String, Object?>{
      'id': 'inlineChat',
      'group': '1_quickfix',
      'order': 0,
      'when': 'and:writable|hasProvider',
    },
  };

  void runEditorCommand(Object accessor, Object editor, [Object? args]) =>
      _triggerCodeActionsForEditorSelection(
        editor,
        'No code actions available',
        null,
        null,
        CodeActionTriggerSource.QuickFix,
      );
}

class CodeActionCommand implements CodeActionCommandLike {
  @override
  final Map<String, Object?> desc = <String, Object?>{
    'id': codeActionCommandId,
    'precondition': 'and:writable|hasProvider',
    'metadata': <String, Object?>{
      'description': 'Trigger a code action',
      'args': <Object?>[
        <String, Object?>{'name': 'args', 'schema': argsSchema},
      ],
    },
  };

  void runEditorCommand(Object accessor, Object editor, [Object? userArgs]) {
    final CodeActionCommandArgs args = CodeActionCommandArgs.fromUser(
      userArgs,
      kind: HierarchicalKind.Empty,
      apply: CodeActionAutoApply.IfSingle,
    );
    final Object? kind = userArgs is Map ? userArgs['kind'] : null;
    final String message = kind is String
        ? (args.preferred
            ? "No preferred code actions for '{0}' available"
            : "No code actions for '{0}' available")
        : (args.preferred
            ? 'No preferred code actions available'
            : 'No code actions available');
    _triggerCodeActionsForEditorSelection(
      editor,
      message,
      CodeActionFilter(
        include: args.kind,
        includeSourceActions: true,
        onlyIncludePreferredActions: args.preferred,
      ),
      args.apply,
    );
  }
}

class RefactorAction implements CodeActionCommandLike {
  @override
  final Map<String, Object?> desc = <String, Object?>{
    'id': refactorCommandId,
    'label': 'Refactor...',
    'precondition':
        'and:writable|${_contextKeyForSupportedActions(CodeActionKind.Refactor)}',
    'metadata': <String, Object?>{
      'description': 'Refactor',
      'args': <Object?>[
        <String, Object?>{'name': 'args', 'schema': argsSchema},
      ],
    },
    'f1': true,
    'keybinding': <String, Object?>{
      'when': 'textFocus',
      'primary': KeyMod.CtrlCmd | KeyCode.KeyR,
      'weight': 45,
    },
  };

  void run(Object accessor, Object editor, [Object? userArgs]) {
    final CodeActionCommandArgs args = CodeActionCommandArgs.fromUser(
      userArgs,
      kind: HierarchicalKind.Empty,
      apply: CodeActionAutoApply.Never,
    );
    final Object? kind = userArgs is Map ? userArgs['kind'] : null;
    final String message = kind is String
        ? (args.preferred
            ? "No preferred refactorings for '{0}' available"
            : "No refactorings for '{0}' available")
        : (args.preferred
            ? 'No preferred refactorings available'
            : 'No refactorings available');
    _triggerCodeActionsForEditorSelection(
      editor,
      message,
      CodeActionFilter(
        include: args.kind.value.startsWith('refactor')
            ? args.kind
            : HierarchicalKind.None,
        onlyIncludePreferredActions: args.preferred,
      ),
      args.apply,
      CodeActionTriggerSource.Refactor,
    );
  }
}

class SourceAction implements CodeActionCommandLike {
  @override
  final Map<String, Object?> desc = <String, Object?>{
    'id': sourceActionCommandId,
    'label': 'Source Action...',
    'precondition':
        'and:writable|${_contextKeyForSupportedActions(CodeActionKind.Source)}',
    'metadata': <String, Object?>{
      'description': 'Source Actions',
      'args': <Object?>[
        <String, Object?>{'name': 'args', 'schema': argsSchema},
      ],
    },
    'f1': true,
  };

  void run(Object accessor, Object editor, [Object? userArgs]) {
    final CodeActionCommandArgs args = CodeActionCommandArgs.fromUser(
      userArgs,
      kind: HierarchicalKind.Empty,
      apply: CodeActionAutoApply.Never,
    );
    final Object? kind = userArgs is Map ? userArgs['kind'] : null;
    final String message = kind is String
        ? (args.preferred
            ? "No preferred source actions for '{0}' available"
            : "No source actions for '{0}' available")
        : (args.preferred
            ? 'No preferred source actions available'
            : 'No source actions available');
    _triggerCodeActionsForEditorSelection(
      editor,
      message,
      CodeActionFilter(
        include: args.kind.value.startsWith('source')
            ? args.kind
            : HierarchicalKind.None,
        includeSourceActions: true,
        onlyIncludePreferredActions: args.preferred,
      ),
      args.apply,
      CodeActionTriggerSource.SourceAction,
    );
  }
}

class OrganizeImportsAction implements CodeActionCommandLike {
  @override
  final Map<String, Object?> desc = <String, Object?>{
    'id': organizeImportsCommandId,
    'label': 'Organize Imports',
    'precondition':
        'and:writable|${_contextKeyForSupportedActions(CodeActionKind.SourceOrganizeImports)}',
  };

  void run(Object accessor, Object editor) =>
      _triggerCodeActionsForEditorSelection(
        editor,
        'No organize imports action available',
        CodeActionFilter(
          include: CodeActionKind.SourceOrganizeImports,
          includeSourceActions: true,
        ),
        CodeActionAutoApply.IfSingle,
        CodeActionTriggerSource.OrganizeImports,
      );
}

class FixAllAction implements CodeActionCommandLike {
  @override
  final Map<String, Object?> desc = <String, Object?>{
    'id': fixAllCommandId,
    'label': 'Fix All',
    'precondition':
        'and:writable|${_contextKeyForSupportedActions(CodeActionKind.SourceFixAll)}',
  };

  void run(Object accessor, Object editor) =>
      _triggerCodeActionsForEditorSelection(
        editor,
        'No fix all action available',
        CodeActionFilter(
          include: CodeActionKind.SourceFixAll,
          includeSourceActions: true,
        ),
        CodeActionAutoApply.IfSingle,
        CodeActionTriggerSource.FixAll,
      );
}

class AutoFixAction implements CodeActionCommandLike {
  @override
  final Map<String, Object?> desc = <String, Object?>{
    'id': autoFixCommandId,
    'label': 'Auto Fix...',
    'precondition':
        'and:writable|${_contextKeyForSupportedActions(CodeActionKind.QuickFix)}',
    'kbOpts': <String, Object?>{
      'kbExpr': 'textFocus',
      'primary': KeyMod.Alt | KeyMod.Shift | KeyCode.Period,
      'weight': 45,
    },
  };

  void run(Object accessor, Object editor) =>
      _triggerCodeActionsForEditorSelection(
        editor,
        'No auto fixes available',
        CodeActionFilter(
          include: CodeActionKind.QuickFix,
          onlyIncludePreferredActions: true,
        ),
        CodeActionAutoApply.IfSingle,
        CodeActionTriggerSource.AutoFix,
      );
}
