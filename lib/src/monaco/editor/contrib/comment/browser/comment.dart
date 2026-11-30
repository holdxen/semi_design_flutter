// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/comment/browser/comment.ts
// (182 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/key_codes.dart' show KeyChord, KeyCode, KeyMod;
import '../../../../nls.dart' show localize, localize2;
import '../../../../platform/actions/common/actions.dart' show MenuId;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show IKeybindingsPlatform, KeybindingWeight;
import '../../../browser/editor_extensions.dart'
    show
        EditorAction,
        IActionOptions,
        ICommandKeybindingsOptions,
        ICommandMenuOptions,
        ServicesAccessor,
        registerEditorAction;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/range.dart' show Range;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../common/languages/language_configuration_registry.dart'
    show ILanguageConfigurationService, ILanguageConfigurationServiceForRegistry;
import './block_comment_command.dart'
    show BlockCommentCommand, ILanguageConfigurationServiceForBlockComment;
import './line_comment_command.dart' show LineCommentCommand, Type;

/// 1:1: `abstract class CommentLineAction extends EditorAction`.
abstract class CommentLineAction extends EditorAction {
  CommentLineAction(this._type, IActionOptions opts) : super(opts);

  final int _type;

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final ILanguageConfigurationServiceForRegistry languageConfigurationService =
        (accessor as dynamic).get(ILanguageConfigurationService)
            as ILanguageConfigurationServiceForRegistry;

    if (!(editor as dynamic).hasModel()) {
      return;
    }

    final Object model = (editor as dynamic).getModel() as Object;
    final List<Object> commands = <Object>[];
    final Object modelOptions = (model as dynamic).getOptions() as Object;
    final Object commentsOptions =
        (editor as dynamic).getOption(EditorOption.comments) as Object;

    final List<Map<String, Object>> selections =
        ((editor as dynamic).getSelections() as List<dynamic>)
            .map((dynamic selection) => <String, Object>{
                  'selection': selection,
                  'index': commands.length,
                  'ignoreFirstLine': false,
                })
            .toList();
    selections.sort((Map<String, Object> a, Map<String, Object> b) =>
        Range.compareRangesUsingStarts(
            a['selection'] as Range, b['selection'] as Range));

    // Remove selections that would result in copying the same line
    Map<String, Object> prev = selections[0];
    for (int i = 1; i < selections.length; i++) {
      final Map<String, Object> curr = selections[i];
      if ((prev['selection'] as Range).endLineNumber ==
          (curr['selection'] as Range).startLineNumber) {
        if ((prev['index'] as int) < (curr['index'] as int)) {
          curr['ignoreFirstLine'] = true;
        } else {
          prev['ignoreFirstLine'] = true;
          prev = curr;
        }
      }
    }

    for (final Map<String, Object> selection in selections) {
      commands.add(LineCommentCommand(
        languageConfigurationService,
        selection['selection'] as dynamic,
        (modelOptions as dynamic).indentSize as int,
        _type,
        (commentsOptions as dynamic).insertSpace as bool,
        (commentsOptions as dynamic).ignoreEmptyLines as bool,
        selection['ignoreFirstLine'] as bool,
      ));
    }

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(id, commands);
    (editor as dynamic).pushUndoStop();
  }
}

class ToggleCommentLineAction extends CommentLineAction {
  ToggleCommentLineAction()
      : super(Type.Toggle, IActionOptions(
          id: 'editor.action.commentLine',
          precondition: EditorContextKeys.writable,
          label: localize2('comment.line', 'Toggle Line Comment'),
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyMod.CtrlCmd | KeyCode.Slash,
            weight: KeybindingWeight.EditorContrib,
          ),
          menuOpts: ICommandMenuOptions(
            menuId: MenuId.MenubarEditMenu,
            group: '5_insert',
            title: localize(
              <String, Object>{
                'key': 'miToggleLineComment',
                'comment': <String>['&& denotes a mnemonic'],
              },
              '&&Toggle Line Comment',
            ),
            order: 1,
          ),
          canTriggerInlineEdits: true,
        ));
}

class AddLineCommentAction extends CommentLineAction {
  AddLineCommentAction()
      : super(Type.ForceAdd, IActionOptions(
          id: 'editor.action.addCommentLine',
          precondition: EditorContextKeys.writable,
          label: localize2('comment.line.add', 'Add Line Comment'),
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyChord(
                KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyCode.KeyC),
            weight: KeybindingWeight.EditorContrib,
          ),
          canTriggerInlineEdits: true,
        ));
}

class RemoveLineCommentAction extends CommentLineAction {
  RemoveLineCommentAction()
      : super(Type.ForceRemove, IActionOptions(
          id: 'editor.action.removeCommentLine',
          precondition: EditorContextKeys.writable,
          label: localize2('comment.line.remove', 'Remove Line Comment'),
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyChord(
                KeyMod.CtrlCmd | KeyCode.KeyK, KeyMod.CtrlCmd | KeyCode.KeyU),
            weight: KeybindingWeight.EditorContrib,
          ),
          canTriggerInlineEdits: true,
        ));
}

class BlockCommentAction extends EditorAction {
  BlockCommentAction()
      : super(IActionOptions(
          id: 'editor.action.blockComment',
          precondition: EditorContextKeys.writable,
          label: localize2('comment.block', 'Toggle Block Comment'),
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyMod.Shift | KeyMod.Alt | KeyCode.KeyA,
            linux: IKeybindingsPlatform(
              primary: KeyMod.CtrlCmd | KeyMod.Shift | KeyCode.KeyA,
            ),
            weight: KeybindingWeight.EditorContrib,
          ),
          menuOpts: ICommandMenuOptions(
            menuId: MenuId.MenubarEditMenu,
            group: '5_insert',
            title: localize(
              <String, Object>{
                'key': 'miToggleBlockComment',
                'comment': <String>['&& denotes a mnemonic'],
              },
              'Toggle &&Block Comment',
            ),
            order: 2,
          ),
          canTriggerInlineEdits: true,
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final ILanguageConfigurationServiceForRegistry languageConfigurationService =
        (accessor as dynamic).get(ILanguageConfigurationService)
            as ILanguageConfigurationServiceForRegistry;

    if (!(editor as dynamic).hasModel()) {
      return;
    }

    final Object commentsOptions =
        (editor as dynamic).getOption(EditorOption.comments) as Object;
    final List<Object> commands = <Object>[];
    final List<dynamic> selections =
        ((editor as dynamic).getSelections() as List<dynamic>);
    for (final dynamic selection in selections) {
      commands.add(BlockCommentCommand(
        selection as dynamic,
        (commentsOptions as dynamic).insertSpace as bool,
        _BlockConfigService(languageConfigurationService),
      ));
    }

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(id, commands);
    (editor as dynamic).pushUndoStop();
  }
}

/// Adapter from the registry service contract to the block-comment contract.
class _BlockConfigService implements ILanguageConfigurationServiceForBlockComment {
  _BlockConfigService(this._inner);

  final ILanguageConfigurationServiceForRegistry _inner;

  @override
  Object getLanguageConfiguration(String languageId) =>
      _inner.getLanguageConfiguration(languageId);
}

/// 1:1: module-level registrations.
void registerComments() {
  registerEditorAction(() => ToggleCommentLineAction());
  registerEditorAction(() => AddLineCommentAction());
  registerEditorAction(() => RemoveLineCommentAction());
  registerEditorAction(() => BlockCommentAction());
}
