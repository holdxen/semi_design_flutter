// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/word_part_operations/browser/
// wordPartOperations.ts @bfbf12b (157 lines). Translated 1:1. Do not refactor.
//
// Adaptations: base commands come from wordOperationsContracts.dart carrier;
// registration from editorExtensionsContracts.dart.
// ---------------------------------------------------------------------------

import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../browser/editor_extensions_contracts.dart'
    show registerCommandAlias, registerEditorCommand;
import '../../../common/core/word_character_classifier.dart'
    show WordCharacterClassifier;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import '../../../common/cursor_common.dart' show ICursorSimpleModel;
import '../../../common/cursor/cursor_word_operations.dart'
    show DeleteWordContext, WordNavigationType, WordPartOperations;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;
import '../../word_operations/browser/word_operations.dart'
    show
        DeleteWordCommand,
        DeleteWordOptions,
        MoveWordCommand,
        MoveWordOptions;

/// 1:1: `export class DeleteWordPartLeft`
class DeleteWordPartLeft extends DeleteWordCommand {
  DeleteWordPartLeft()
      : super(DeleteWordOptions(
          whitespaceHeuristics: true,
          wordNavigationType: WordNavigationType.WordStart,
          id: 'deleteWordPartLeft',
          precondition: EditorContextKeys.writable,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.textInputFocus,
            'primary': 0,
            'mac': <String, Object?>{
              'primary': KeyMod.WinCtrl | KeyMod.Alt | KeyCode.Backspace,
            },
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  Range delete(DeleteWordContext ctx, int wordNavigationType) {
    final Range? r = WordPartOperations.deleteWordPartLeft(ctx);
    if (r != null) {
      return r;
    }
    return Range(1, 1, 1, 1);
  }
}

/// 1:1: `export class DeleteWordPartRight`
class DeleteWordPartRight extends DeleteWordCommand {
  DeleteWordPartRight()
      : super(DeleteWordOptions(
          whitespaceHeuristics: true,
          wordNavigationType: WordNavigationType.WordEnd,
          id: 'deleteWordPartRight',
          precondition: EditorContextKeys.writable,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.textInputFocus,
            'primary': 0,
            'mac': <String, Object?>{
              'primary': KeyMod.WinCtrl | KeyMod.Alt | KeyCode.Delete,
            },
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  Range delete(DeleteWordContext ctx, int wordNavigationType) {
    final Range? r = WordPartOperations.deleteWordPartRight(ctx);
    if (r != null) {
      return r;
    }
    final int lineCount = ctx.model.getLineCount();
    final int maxColumn = ctx.model.getLineMaxColumn(lineCount);
    return Range(lineCount, maxColumn, lineCount, maxColumn);
  }
}

/// 1:1: `export class WordPartLeftCommand`
abstract class WordPartLeftCommand extends MoveWordCommand {
  WordPartLeftCommand(MoveWordOptions options) : super(options);

  @override
  Position move(
    Object wordSeparators,
    Object model,
    Position position,
    int wordNavigationType,
    bool hasMulticursor,
  ) =>
      WordPartOperations.moveWordPartLeft(
          wordSeparators as WordCharacterClassifier,
          model as ICursorSimpleModel,
          position,
          hasMulticursor);
}

/// 1:1: `export class CursorWordPartLeft`
class CursorWordPartLeft extends WordPartLeftCommand {
  CursorWordPartLeft()
      : super(MoveWordOptions(
          inSelectionMode: false,
          wordNavigationType: WordNavigationType.WordStart,
          id: 'cursorWordPartLeft',
          precondition: null,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.textInputFocus,
            'primary': 0,
            'mac': <String, Object?>{
              'primary': KeyMod.WinCtrl | KeyMod.Alt | KeyCode.LeftArrow,
            },
            'weight': KeybindingWeight.EditorContrib,
          },
        ));
}

/// 1:1: `export class CursorWordPartLeftSelect`
class CursorWordPartLeftSelect extends WordPartLeftCommand {
  CursorWordPartLeftSelect()
      : super(MoveWordOptions(
          inSelectionMode: true,
          wordNavigationType: WordNavigationType.WordStart,
          id: 'cursorWordPartLeftSelect',
          precondition: null,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.textInputFocus,
            'primary': 0,
            'mac': <String, Object?>{
              'primary': KeyMod.WinCtrl |
                  KeyMod.Alt |
                  KeyMod.Shift |
                  KeyCode.LeftArrow,
            },
            'weight': KeybindingWeight.EditorContrib,
          },
        ));
}

/// 1:1: `export class WordPartRightCommand`
abstract class WordPartRightCommand extends MoveWordCommand {
  WordPartRightCommand(MoveWordOptions options) : super(options);

  @override
  Position move(
    Object wordSeparators,
    Object model,
    Position position,
    int wordNavigationType,
    bool hasMulticursor,
  ) =>
      WordPartOperations.moveWordPartRight(
          wordSeparators as WordCharacterClassifier,
          model as ICursorSimpleModel,
          position);
}

/// 1:1: `export class CursorWordPartRight`
class CursorWordPartRight extends WordPartRightCommand {
  CursorWordPartRight()
      : super(MoveWordOptions(
          inSelectionMode: false,
          wordNavigationType: WordNavigationType.WordEnd,
          id: 'cursorWordPartRight',
          precondition: null,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.textInputFocus,
            'primary': 0,
            'mac': <String, Object?>{
              'primary': KeyMod.WinCtrl | KeyMod.Alt | KeyCode.RightArrow,
            },
            'weight': KeybindingWeight.EditorContrib,
          },
        ));
}

/// 1:1: `export class CursorWordPartRightSelect`
class CursorWordPartRightSelect extends WordPartRightCommand {
  CursorWordPartRightSelect()
      : super(MoveWordOptions(
          inSelectionMode: true,
          wordNavigationType: WordNavigationType.WordEnd,
          id: 'cursorWordPartRightSelect',
          precondition: null,
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.textInputFocus,
            'primary': 0,
            'mac': <String, Object?>{
              'primary': KeyMod.WinCtrl |
                  KeyMod.Alt |
                  KeyMod.Shift |
                  KeyCode.RightArrow,
            },
            'weight': KeybindingWeight.EditorContrib,
          },
        ));
}

/// 1:1: module-level registrations (exposed as a function in Dart).
void registerWordPartOperations() {
  // Register previous id for compatibility purposes
  registerCommandAlias('cursorWordPartStartLeft', 'cursorWordPartLeft');
  registerCommandAlias(
      'cursorWordPartStartLeftSelect', 'cursorWordPartLeftSelect');

  registerEditorCommand(DeleteWordPartLeft());
  registerEditorCommand(DeleteWordPartRight());
  registerEditorCommand(CursorWordPartLeft());
  registerEditorCommand(CursorWordPartLeftSelect());
  registerEditorCommand(CursorWordPartRight());
  registerEditorCommand(CursorWordPartRightSelect());
}
