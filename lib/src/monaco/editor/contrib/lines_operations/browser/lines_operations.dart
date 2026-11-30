// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/linesOperations/browser/linesOperations.ts
// @bfbf12b (1416 lines). Translated 1:1. Do not refactor.
//
// Adaptations (erased upstream interfaces, no behaviour change):
//   - `ICodeEditor` / `IActiveCodeEditor` are erased in this port; `editor` is
//     an opaque `Object` read through `as dynamic` (same convention as the
//     other contrib ports, e.g. comment.dart).
//   - `_TextModelAdapter` bridges the real `TextModel` to the nominal
//     `ITextModelForCommand` / `ICursorSimpleModel` contracts where the TS
//     source simply passes `editor.getModel()` (structural typing upstream).
//   - `CoreEditingCommands.Outdent` lives in editor/browser/coreCommands.ts
//     (not ported yet); its delegated `runEditorCommand` body is replicated
//     verbatim in `_OutdentEditorCommand`.
//   - JS `String.replace(regexp, '$1_$2')` is expressed with
//     `replaceAllMapped` (Dart's replaceAll is already global; `$n` is not a
//     substitution syntax there).
//   - The module-level `registerEditorAction` calls (including the trailing
//     `isSupported()` conditional registrations) are exposed as
//     `registerLinesOperations()`, matching the established repo convention.
// ---------------------------------------------------------------------------

import 'dart:math' as math;
import 'dart:typed_data' show Uint32List;

import '../../../../base/common/key_codes.dart'
    show KeyChord, KeyCode, KeyMod;
import '../../../../nls.dart' show localize, localize2;
import '../../../../platform/actions/common/actions.dart' show MenuId;
import '../../../../platform/configuration/common/configuration.dart'
    show IConfigurationService;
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
import '../../../common/commands/command_interfaces.dart'
    show
        ICommand,
        ILineTokensForCommand,
        ITokenizationForCommand,
        ITextModelForCommand;
import '../../../common/commands/replace_command.dart'
    show
        ReplaceCommand,
        ReplaceCommandThatPreservesSelection,
        ReplaceCommandThatSelectsText;
import '../../../common/commands/trim_trailing_whitespace_command.dart'
    show TrimTrailingWhitespaceCommand;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/edit_operation.dart'
    show EditOperation, ISingleEditOperation;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/cursor/cursor_type_edit_operations.dart'
    show EnterOperation;
import '../../../common/cursor/cursor_type_operations.dart' show TypeOperations;
import '../../../common/cursor_common.dart'
    show CursorConfiguration, CursorState, ICursorSimpleModel;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../common/languages/auto_indent.dart'
    show ITextModelForAutoIndent;
import '../../../common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationService,
        ILanguageConfigurationServiceForRegistry,
        ITextModelForIndentation;
import '../../../common/languages/supports/indentation_line_processor.dart'
    show
        ITextModelForIndentationProcessor,
        ITokenizationForIndentation,
        IVirtualModel;
import '../../../common/model/text_model.dart' show TextModel;
import '../../../common/tokens/line_tokens.dart'
    show ILanguageIdCodec, LineTokens;
import '../../linesOperations/browser/copy_lines_command.dart' show CopyLinesCommand;
import '../../linesOperations/browser/move_lines_command.dart' show MoveLinesCommand;
import '../../linesOperations/browser/sort_lines_command.dart' show SortLinesCommand;

// copy lines

abstract class AbstractCopyLinesAction extends EditorAction {
  AbstractCopyLinesAction(this.down, IActionOptions opts) : super(opts);

  final bool down;

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    if (!((editor as dynamic).hasModel() as bool)) {
      return;
    }

    final List<_CopySelection> selections = <_CopySelection>[];
    final List<Selection> editorSelections =
        (editor as dynamic).getSelections() as List<Selection>;
    for (int index = 0; index < editorSelections.length; index++) {
      selections.add(_CopySelection(
        selection: editorSelections[index],
        index: index,
        ignore: false,
      ));
    }
    selections.sort(
        (a, b) => Range.compareRangesUsingStarts(a.selection, b.selection));

    // Remove selections that would result in copying the same line
    _CopySelection prev = selections[0];
    for (int i = 1; i < selections.length; i++) {
      final _CopySelection curr = selections[i];
      if (prev.selection.endLineNumber == curr.selection.startLineNumber) {
        // these two selections would copy the same line
        if (prev.index < curr.index) {
          // prev wins
          curr.ignore = true;
        } else {
          // curr wins
          prev.ignore = true;
          prev = curr;
        }
      }
    }

    final List<ICommand> commands = <ICommand>[];
    for (final _CopySelection selection in selections) {
      commands.add(CopyLinesCommand(
          selection.selection, down, selection.ignore));
    }

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(id, commands);
    (editor as dynamic).pushUndoStop();
  }
}

class _CopySelection {
  _CopySelection({
    required this.selection,
    required this.index,
    required this.ignore,
  });

  final Selection selection;
  final int index;
  bool ignore;
}

class CopyLinesUpAction extends AbstractCopyLinesAction {
  CopyLinesUpAction()
      : super(
            false,
            IActionOptions(
              id: 'editor.action.copyLinesUpAction',
              label: localize2('lines.copyUp', "Copy Line Up"),
              precondition: EditorContextKeys.writable,
              kbOpts: ICommandKeybindingsOptions(
                kbExpr: EditorContextKeys.editorTextFocus,
                primary: KeyMod.Alt | KeyMod.Shift | KeyCode.UpArrow,
                linux: IKeybindingsPlatform(
                  primary: KeyMod.CtrlCmd |
                      KeyMod.Alt |
                      KeyMod.Shift |
                      KeyCode.UpArrow,
                ),
                weight: KeybindingWeight.EditorContrib,
              ),
              menuOpts: ICommandMenuOptions(
                menuId: MenuId.MenubarSelectionMenu,
                group: '2_line',
                title: localize(
                  <String, Object>{
                    'key': 'miCopyLinesUp',
                    'comment': <String>['&& denotes a mnemonic'],
                  },
                  "&&Copy Line Up",
                ),
                order: 1,
              ),
              canTriggerInlineEdits: true,
            ));
}

class CopyLinesDownAction extends AbstractCopyLinesAction {
  CopyLinesDownAction()
      : super(
            true,
            IActionOptions(
              id: 'editor.action.copyLinesDownAction',
              label: localize2('lines.copyDown', "Copy Line Down"),
              precondition: EditorContextKeys.writable,
              kbOpts: ICommandKeybindingsOptions(
                kbExpr: EditorContextKeys.editorTextFocus,
                primary: KeyMod.Alt | KeyMod.Shift | KeyCode.DownArrow,
                linux: IKeybindingsPlatform(
                  primary: KeyMod.CtrlCmd |
                      KeyMod.Alt |
                      KeyMod.Shift |
                      KeyCode.DownArrow,
                ),
                weight: KeybindingWeight.EditorContrib,
              ),
              menuOpts: ICommandMenuOptions(
                menuId: MenuId.MenubarSelectionMenu,
                group: '2_line',
                title: localize(
                  <String, Object>{
                    'key': 'miCopyLinesDown',
                    'comment': <String>['&& denotes a mnemonic'],
                  },
                  "Co&&py Line Down",
                ),
                order: 2,
              ),
              canTriggerInlineEdits: true,
            ));
}

class DuplicateSelectionAction extends EditorAction {
  DuplicateSelectionAction()
      : super(IActionOptions(
          id: 'editor.action.duplicateSelection',
          label: localize2('duplicateSelection', "Duplicate Selection"),
          precondition: EditorContextKeys.writable,
          menuOpts: ICommandMenuOptions(
            menuId: MenuId.MenubarSelectionMenu,
            group: '2_line',
            title: localize(
              <String, Object>{
                'key': 'miDuplicateSelection',
                'comment': <String>['&& denotes a mnemonic'],
              },
              "&&Duplicate Selection",
            ),
            order: 5,
          ),
          canTriggerInlineEdits: true,
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    if (!((editor as dynamic).hasModel() as bool)) {
      return;
    }

    final List<ICommand> commands = <ICommand>[];
    final List<Selection> selections =
        (editor as dynamic).getSelections() as List<Selection>;
    final TextModel model = (editor as dynamic).getModel() as TextModel;

    for (final Selection selection in selections) {
      if (selection.isEmpty()) {
        commands.add(CopyLinesCommand(selection, true));
      } else {
        final Selection insertSelection = Selection(
            selection.endLineNumber,
            selection.endColumn,
            selection.endLineNumber,
            selection.endColumn);
        commands.add(ReplaceCommandThatSelectsText(
            insertSelection, model.getValueInRange(selection)));
      }
    }

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(id, commands);
    (editor as dynamic).pushUndoStop();
  }
}

// move lines

abstract class AbstractMoveLinesAction extends EditorAction {
  AbstractMoveLinesAction(this.down, IActionOptions opts) : super(opts);

  final bool down;

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final ILanguageConfigurationServiceForRegistry languageConfigurationService =
        (accessor as dynamic).get(ILanguageConfigurationService)
            as ILanguageConfigurationServiceForRegistry;

    final List<Object> commands = <Object>[];
    final List<Selection> selections =
        ((editor as dynamic).getSelections() as List<Selection>?) ??
            <Selection>[];
    final int autoIndent =
        (editor as dynamic).getOption(EditorOption.autoIndent) as int;

    for (final Selection selection in selections) {
      commands.add(MoveLinesCommand(
          selection, down, autoIndent, languageConfigurationService));
    }

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(id, commands);
    (editor as dynamic).pushUndoStop();
  }
}

class MoveLinesUpAction extends AbstractMoveLinesAction {
  MoveLinesUpAction()
      : super(
            false,
            IActionOptions(
              id: 'editor.action.moveLinesUpAction',
              label: localize2('lines.moveUp', "Move Line Up"),
              precondition: EditorContextKeys.writable,
              kbOpts: ICommandKeybindingsOptions(
                kbExpr: EditorContextKeys.editorTextFocus,
                primary: KeyMod.Alt | KeyCode.UpArrow,
                linux: IKeybindingsPlatform(
                  primary: KeyMod.Alt | KeyCode.UpArrow,
                ),
                weight: KeybindingWeight.EditorContrib,
              ),
              menuOpts: ICommandMenuOptions(
                menuId: MenuId.MenubarSelectionMenu,
                group: '2_line',
                title: localize(
                  <String, Object>{
                    'key': 'miMoveLinesUp',
                    'comment': <String>['&& denotes a mnemonic'],
                  },
                  "Mo&&ve Line Up",
                ),
                order: 3,
              ),
              canTriggerInlineEdits: true,
            ));
}

class MoveLinesDownAction extends AbstractMoveLinesAction {
  MoveLinesDownAction()
      : super(
            true,
            IActionOptions(
              id: 'editor.action.moveLinesDownAction',
              label: localize2('lines.moveDown', "Move Line Down"),
              precondition: EditorContextKeys.writable,
              kbOpts: ICommandKeybindingsOptions(
                kbExpr: EditorContextKeys.editorTextFocus,
                primary: KeyMod.Alt | KeyCode.DownArrow,
                linux: IKeybindingsPlatform(
                  primary: KeyMod.Alt | KeyCode.DownArrow,
                ),
                weight: KeybindingWeight.EditorContrib,
              ),
              menuOpts: ICommandMenuOptions(
                menuId: MenuId.MenubarSelectionMenu,
                group: '2_line',
                title: localize(
                  <String, Object>{
                    'key': 'miMoveLinesDown',
                    'comment': <String>['&& denotes a mnemonic'],
                  },
                  "Move &&Line Down",
                ),
                order: 4,
              ),
              canTriggerInlineEdits: true,
            ));
}

abstract class AbstractSortLinesAction extends EditorAction {
  AbstractSortLinesAction(this.descending, IActionOptions opts)
      : super(opts);

  final bool descending;

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    if (!((editor as dynamic).hasModel() as bool)) {
      return;
    }

    final TextModel model = (editor as dynamic).getModel() as TextModel;
    List<Selection> selections =
        (editor as dynamic).getSelections() as List<Selection>;
    if (selections.length == 1 && selections[0].isSingleLine()) {
      // Apply to whole document.
      selections = <Selection>[
        Selection(1, 1, model.getLineCount(),
            model.getLineMaxColumn(model.getLineCount()))
      ];
    }

    for (final Selection selection in selections) {
      if (!SortLinesCommand.canRun(
          _TextModelAdapter(model), selection, descending)) {
        return;
      }
    }

    final List<ICommand> commands = <ICommand>[];
    for (int i = 0, len = selections.length; i < len; i++) {
      commands.add(SortLinesCommand(selections[i], descending));
    }

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(id, commands);
    (editor as dynamic).pushUndoStop();
  }
}

class SortLinesAscendingAction extends AbstractSortLinesAction {
  SortLinesAscendingAction()
      : super(
            false,
            IActionOptions(
              id: 'editor.action.sortLinesAscending',
              label: localize2('lines.sortAscending', "Sort Lines Ascending"),
              precondition: EditorContextKeys.writable,
              canTriggerInlineEdits: true,
            ));
}

class SortLinesDescendingAction extends AbstractSortLinesAction {
  SortLinesDescendingAction()
      : super(
            true,
            IActionOptions(
              id: 'editor.action.sortLinesDescending',
              label: localize2('lines.sortDescending', "Sort Lines Descending"),
              precondition: EditorContextKeys.writable,
              canTriggerInlineEdits: true,
            ));
}

class DeleteDuplicateLinesAction extends EditorAction {
  DeleteDuplicateLinesAction()
      : super(IActionOptions(
          id: 'editor.action.removeDuplicateLines',
          label: localize2('lines.deleteDuplicates', "Delete Duplicate Lines"),
          precondition: EditorContextKeys.writable,
          canTriggerInlineEdits: true,
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    if (!((editor as dynamic).hasModel() as bool)) {
      return;
    }

    final TextModel model = (editor as dynamic).getModel() as TextModel;
    if (model.getLineCount() == 1 && model.getLineMaxColumn(1) == 1) {
      return;
    }

    final List<ISingleEditOperation> edits = <ISingleEditOperation>[];
    final List<Selection> endCursorState = <Selection>[];

    int linesDeleted = 0;
    bool updateSelection = true;

    List<Selection> selections =
        (editor as dynamic).getSelections() as List<Selection>;
    if (selections.length == 1 && selections[0].isSingleLine()) {
      // Apply to whole document.
      selections = <Selection>[
        Selection(1, 1, model.getLineCount(),
            model.getLineMaxColumn(model.getLineCount()))
      ];
      updateSelection = false;
    }

    for (final Selection selection in selections) {
      final Set<String> uniqueLines = <String>{};
      final List<String> lines = <String>[];

      for (int i = selection.startLineNumber;
          i <= selection.endLineNumber;
          i++) {
        final String line = model.getLineContent(i);

        if (uniqueLines.contains(line)) {
          continue;
        }

        lines.add(line);
        uniqueLines.add(line);
      }

      final Selection selectionToReplace = Selection(
        selection.startLineNumber,
        1,
        selection.endLineNumber,
        model.getLineMaxColumn(selection.endLineNumber),
      );

      final int adjustedSelectionStart =
          selection.startLineNumber - linesDeleted;
      final Selection finalSelection = Selection(
        adjustedSelectionStart,
        1,
        adjustedSelectionStart + lines.length - 1,
        lines[lines.length - 1].length + 1,
      );

      edits.add(EditOperation.replace(selectionToReplace, lines.join('\n')));
      endCursorState.add(finalSelection);

      linesDeleted += (selection.endLineNumber - selection.startLineNumber + 1) -
          lines.length;
    }

    (editor as dynamic).pushUndoStop();
    (editor as dynamic)
        .executeEdits(id, edits, updateSelection ? endCursorState : null);
    (editor as dynamic).pushUndoStop();
  }
}

class ReverseLinesAction extends EditorAction {
  ReverseLinesAction()
      : super(IActionOptions(
          id: 'editor.action.reverseLines',
          label: localize2('lines.reverseLines', "Reverse lines"),
          precondition: EditorContextKeys.writable,
          canTriggerInlineEdits: true,
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    if (!((editor as dynamic).hasModel() as bool)) {
      return;
    }

    final TextModel model = (editor as dynamic).getModel() as TextModel;
    final List<Selection> originalSelections =
        (editor as dynamic).getSelections() as List<Selection>;
    List<Selection> selections = originalSelections;
    if (selections.length == 1 && selections[0].isSingleLine()) {
      // Apply to whole document.
      selections = <Selection>[
        Selection(1, 1, model.getLineCount(),
            model.getLineMaxColumn(model.getLineCount()))
      ];
    }

    final List<ISingleEditOperation> edits = <ISingleEditOperation>[];
    final List<Selection> resultingSelections = <Selection>[];

    for (int i = 0; i < selections.length; i++) {
      final Selection selection = selections[i];
      final Selection originalSelection = originalSelections[i];
      int endLineNumber = selection.endLineNumber;
      if (selection.startLineNumber < selection.endLineNumber &&
          selection.endColumn == 1) {
        endLineNumber--;
      }

      Range range = Range(selection.startLineNumber, 1, endLineNumber,
          model.getLineMaxColumn(endLineNumber));

      // Exclude last line if empty and we're at the end of the document
      if (endLineNumber == model.getLineCount() &&
          model.getLineContent(range.endLineNumber) == '') {
        range = range.setEndPosition(range.endLineNumber - 1,
            model.getLineMaxColumn(range.endLineNumber - 1));
      }

      final List<String> lines = <String>[];
      for (int i = range.endLineNumber; i >= range.startLineNumber; i--) {
        lines.add(model.getLineContent(i));
      }
      final ISingleEditOperation edit =
          EditOperation.replace(range, lines.join('\n'));
      edits.add(edit);

      int updateLineNumber(int lineNumber) {
        return lineNumber <= range.endLineNumber
            ? range.endLineNumber - lineNumber + range.startLineNumber
            : lineNumber;
      }

      Selection updateSelection(Selection sel) {
        if (sel.isEmpty()) {
          // keep just the cursor
          return Selection(
              updateLineNumber(sel.positionLineNumber),
              sel.positionColumn,
              updateLineNumber(sel.positionLineNumber),
              sel.positionColumn);
        } else {
          // keep selection - maintain direction by creating backward selection
          final int newSelectionStart =
              updateLineNumber(sel.selectionStartLineNumber);
          final int newPosition = updateLineNumber(sel.positionLineNumber);
          final int newSelectionStartColumn = sel.selectionStartColumn;
          final int newPositionColumn = sel.positionColumn;

          // Create selection: from (newSelectionStart, newSelectionStartColumn) to (newPosition, newPositionColumn)
          // After reversal: from (3, 2) to (1, 3)
          return Selection(newSelectionStart, newSelectionStartColumn,
              newPosition, newPositionColumn);
        }
      }

      resultingSelections.add(updateSelection(originalSelection));
    }

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeEdits(id, edits, resultingSelections);
    (editor as dynamic).pushUndoStop();
  }
}

class TrimTrailingWhitespaceArgs {
  String? reason;
}

/// TS reads the private `editor._getViewModel()`; a Dart private member cannot
/// be invoked dynamically across libraries, so this tries it first and falls
/// back to the public `getViewModel()` bridge (same convention as
/// linkedEditing.dart / wordOperations.dart).
Object? _getViewModelOf(Object editor) {
  try {
    return (editor as dynamic)._getViewModel() as Object?;
  } on NoSuchMethodError {
    return (editor as dynamic).getViewModel() as Object?;
  }
}

class TrimTrailingWhitespaceAction extends EditorAction {
  static const String ID = 'editor.action.trimTrailingWhitespace';

  TrimTrailingWhitespaceAction()
      : super(IActionOptions(
          id: TrimTrailingWhitespaceAction.ID,
          label: localize2(
              'lines.trimTrailingWhitespace', "Trim Trailing Whitespace"),
          precondition: EditorContextKeys.writable,
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyChord(KeyMod.CtrlCmd | KeyCode.KeyK,
                KeyMod.CtrlCmd | KeyCode.KeyX),
            weight: KeybindingWeight.EditorContrib,
          ),
        ));

  @override
  void run(ServicesAccessor accessor, Object editor,
      covariant TrimTrailingWhitespaceArgs args) {
    List<Position> cursors = <Position>[];
    if (args.reason == 'auto-save') {
      // See https://github.com/editorconfig/editorconfig-vscode/issues/47
      // It is very convenient for the editor config extension to invoke this action.
      // So, if we get a reason:'auto-save' passed in, let's preserve cursor positions.
      cursors = (((editor as dynamic).getSelections() as List<Selection>?) ??
              <Selection>[])
          .map((s) => Position(s.positionLineNumber, s.positionColumn))
          .toList();
    }

    final Selection? selection =
        (editor as dynamic).getSelection() as Selection?;
    if (selection == null) {
      return;
    }

    final Object config = accessor.get(IConfigurationService) as Object;
    final TextModel? model = (editor as dynamic).getModel() as TextModel?;
    final bool? trimInRegexAndStrings = (config as dynamic).getValue(
      'files.trimTrailingWhitespaceInRegexAndStrings',
      <String, Object?>{
        'overrideIdentifier': model?.getLanguageId(),
        'resource': model?.uri,
      },
    ) as bool?;

    final TrimTrailingWhitespaceCommand command = TrimTrailingWhitespaceCommand(
        selection, cursors, trimInRegexAndStrings ?? false);

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(id, <ICommand>[command]);
    (editor as dynamic).pushUndoStop();
  }
}

// delete lines

class _DeleteLinesOperation {
  _DeleteLinesOperation({
    required this.startLineNumber,
    required this.selectionStartColumn,
    required this.endLineNumber,
    required this.positionColumn,
  });

  int startLineNumber;
  final int selectionStartColumn;
  int endLineNumber;
  final int positionColumn;
}

class DeleteLinesAction extends EditorAction {
  DeleteLinesAction()
      : super(IActionOptions(
          id: 'editor.action.deleteLines',
          label: localize2('lines.delete', "Delete Line"),
          precondition: EditorContextKeys.writable,
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.textInputFocus,
            primary: KeyMod.CtrlCmd | KeyMod.Shift | KeyCode.KeyK,
            weight: KeybindingWeight.EditorContrib,
          ),
          canTriggerInlineEdits: true,
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    if (!((editor as dynamic).hasModel() as bool)) {
      return;
    }

    final List<_DeleteLinesOperation> ops = _getLinesToRemove(editor);

    final TextModel model = (editor as dynamic).getModel() as TextModel;
    if (model.getLineCount() == 1 && model.getLineMaxColumn(1) == 1) {
      // Model is empty
      return;
    }

    int linesDeleted = 0;
    final List<ISingleEditOperation> edits = <ISingleEditOperation>[];
    final List<Selection> cursorState = <Selection>[];
    for (int i = 0, len = ops.length; i < len; i++) {
      final _DeleteLinesOperation op = ops[i];

      int startLineNumber = op.startLineNumber;
      int endLineNumber = op.endLineNumber;

      int startColumn = 1;
      int endColumn = model.getLineMaxColumn(endLineNumber);
      if (endLineNumber < model.getLineCount()) {
        endLineNumber += 1;
        endColumn = 1;
      } else if (startLineNumber > 1) {
        startLineNumber -= 1;
        startColumn = model.getLineMaxColumn(startLineNumber);
      }

      edits.add(EditOperation.replace(
          Selection(startLineNumber, startColumn, endLineNumber, endColumn),
          ''));
      cursorState.add(Selection(startLineNumber - linesDeleted, op.positionColumn,
          startLineNumber - linesDeleted, op.positionColumn));
      linesDeleted += (op.endLineNumber - op.startLineNumber + 1);
    }

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeEdits(id, edits, cursorState);
    (editor as dynamic).revealAllCursors(true);
    (editor as dynamic).pushUndoStop();
  }

  List<_DeleteLinesOperation> _getLinesToRemove(Object editor) {
    // Construct delete operations
    final List<_DeleteLinesOperation> operations = <_DeleteLinesOperation>[];
    for (final Selection s
        in (editor as dynamic).getSelections() as List<Selection>) {
      int endLineNumber = s.endLineNumber;
      if (s.startLineNumber < s.endLineNumber && s.endColumn == 1) {
        endLineNumber -= 1;
      }

      operations.add(_DeleteLinesOperation(
        startLineNumber: s.startLineNumber,
        selectionStartColumn: s.selectionStartColumn,
        endLineNumber: endLineNumber,
        positionColumn: s.positionColumn,
      ));
    }

    // Sort delete operations
    operations.sort((a, b) {
      if (a.startLineNumber == b.startLineNumber) {
        return a.endLineNumber - b.endLineNumber;
      }
      return a.startLineNumber - b.startLineNumber;
    });

    // Merge delete operations which are adjacent or overlapping
    final List<_DeleteLinesOperation> mergedOperations =
        <_DeleteLinesOperation>[];
    _DeleteLinesOperation previousOperation = operations[0];
    for (int i = 1; i < operations.length; i++) {
      if (previousOperation.endLineNumber + 1 >=
          operations[i].startLineNumber) {
        // Merge current operations into the previous one
        previousOperation.endLineNumber = operations[i].endLineNumber;
      } else {
        // Push previous operation
        mergedOperations.add(previousOperation);
        previousOperation = operations[i];
      }
    }
    // Push the last operation
    mergedOperations.add(previousOperation);

    return mergedOperations;
  }
}

class IndentLinesAction extends EditorAction {
  IndentLinesAction()
      : super(IActionOptions(
          id: 'editor.action.indentLines',
          label: localize2('lines.indent', "Indent Line"),
          precondition: EditorContextKeys.writable,
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyMod.CtrlCmd | KeyCode.BracketRight,
            weight: KeybindingWeight.EditorContrib,
          ),
          canTriggerInlineEdits: true,
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final Object? viewModel = _getViewModelOf(editor);
    if (viewModel == null) {
      return;
    }
    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(
        id,
        TypeOperations.indent(
          (viewModel as dynamic).cursorConfig as CursorConfiguration,
          _TextModelAdapter((editor as dynamic).getModel() as TextModel),
          (editor as dynamic).getSelections() as List<Selection>,
        ));
    (editor as dynamic).pushUndoStop();
  }
}

class OutdentLinesAction extends EditorAction {
  OutdentLinesAction()
      : super(IActionOptions(
          id: 'editor.action.outdentLines',
          label: localize2('lines.outdent', "Outdent Line"),
          precondition: EditorContextKeys.writable,
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyMod.CtrlCmd | KeyCode.BracketLeft,
            weight: KeybindingWeight.EditorContrib,
          ),
          canTriggerInlineEdits: true,
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    _OutdentEditorCommand.runEditorCommand(accessor, editor, null);
  }
}

/// 1:1: `CoreEditingCommands.Outdent.runEditorCommand` body
/// (editor/browser/coreCommands.ts, not ported yet): `CoreEditingCommand.
/// runEditorCommand` + `Outdent.runCoreEditingCommand`.
class _OutdentEditorCommand {
  static void runEditorCommand(
      ServicesAccessor? accessor, Object editor, Object? args) {
    final Object? viewModel = _getViewModelOf(editor);
    if (viewModel == null) {
      // the editor has no view => has no cursors
      return;
    }
    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(
        'outdent',
        TypeOperations.outdent(
          (viewModel as dynamic).cursorConfig as CursorConfiguration,
          _TextModelAdapter((viewModel as dynamic).model as TextModel),
          ((viewModel as dynamic).getCursorStates() as List<CursorState>)
              .map((s) => s.modelState.selection)
              .toList(),
        ));
    (editor as dynamic).pushUndoStop();
  }
}

class InsertLineBeforeAction extends EditorAction {
  static const String ID = 'editor.action.insertLineBefore';

  InsertLineBeforeAction()
      : super(IActionOptions(
          id: InsertLineBeforeAction.ID,
          label: localize2('lines.insertBefore', "Insert Line Above"),
          precondition: EditorContextKeys.writable,
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyMod.CtrlCmd | KeyMod.Shift | KeyCode.Enter,
            weight: KeybindingWeight.EditorContrib,
          ),
          canTriggerInlineEdits: true,
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final Object? viewModel = _getViewModelOf(editor);
    if (viewModel == null) {
      return;
    }
    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(
        id,
        EnterOperation.lineInsertBefore(
          (viewModel as dynamic).cursorConfig as CursorConfiguration,
          _TextModelAdapter((editor as dynamic).getModel() as TextModel),
          (editor as dynamic).getSelections() as List<Selection>,
        ));
  }
}

class InsertLineAfterAction extends EditorAction {
  static const String ID = 'editor.action.insertLineAfter';

  InsertLineAfterAction()
      : super(IActionOptions(
          id: InsertLineAfterAction.ID,
          label: localize2('lines.insertAfter', "Insert Line Below"),
          precondition: EditorContextKeys.writable,
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyMod.CtrlCmd | KeyCode.Enter,
            weight: KeybindingWeight.EditorContrib,
          ),
          canTriggerInlineEdits: true,
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final Object? viewModel = _getViewModelOf(editor);
    if (viewModel == null) {
      return;
    }
    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(
        id,
        EnterOperation.lineInsertAfter(
          (viewModel as dynamic).cursorConfig as CursorConfiguration,
          _TextModelAdapter((editor as dynamic).getModel() as TextModel),
          (editor as dynamic).getSelections() as List<Selection>,
        ));
  }
}

abstract class AbstractDeleteAllToBoundaryAction extends EditorAction {
  AbstractDeleteAllToBoundaryAction(IActionOptions opts) : super(opts);

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    if (!((editor as dynamic).hasModel() as bool)) {
      return;
    }
    final Range primaryCursor = (editor as dynamic).getSelection() as Range;

    final List<Range> rangesToDelete = _getRangesToDelete(editor);
    // merge overlapping selections
    final List<Range> effectiveRanges = <Range>[];

    for (int i = 0, count = rangesToDelete.length - 1; i < count; i++) {
      final Range range = rangesToDelete[i];
      final Range nextRange = rangesToDelete[i + 1];

      if (range.intersectRanges(nextRange) == null) {
        effectiveRanges.add(range);
      } else {
        rangesToDelete[i + 1] = range.plusRange(nextRange);
      }
    }

    effectiveRanges.add(rangesToDelete[rangesToDelete.length - 1]);

    final List<Selection> endCursorState =
        _getEndCursorState(primaryCursor, effectiveRanges);

    final List<ISingleEditOperation> edits = effectiveRanges
        .map((range) => EditOperation.replace(range, ''))
        .toList();

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeEdits(id, edits, endCursorState);
    (editor as dynamic).pushUndoStop();
  }

  /// Compute the cursor state after the edit operations were applied.
  List<Selection> _getEndCursorState(
      Range primaryCursor, List<Range> rangesToDelete);

  List<Range> _getRangesToDelete(Object editor);
}

class DeleteAllLeftAction extends AbstractDeleteAllToBoundaryAction {
  DeleteAllLeftAction()
      : super(IActionOptions(
          id: 'deleteAllLeft',
          label: localize2('lines.deleteAllLeft', "Delete All Left"),
          precondition: EditorContextKeys.writable,
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.textInputFocus,
            primary: 0,
            mac: IKeybindingsPlatform(
              primary: KeyMod.CtrlCmd | KeyCode.Backspace,
            ),
            weight: KeybindingWeight.EditorContrib,
          ),
          canTriggerInlineEdits: true,
        ));

  @override
  List<Selection> _getEndCursorState(
      Range primaryCursor, List<Range> rangesToDelete) {
    Selection? endPrimaryCursor;
    final List<Selection> endCursorState = <Selection>[];
    int deletedLines = 0;

    for (final Range range in rangesToDelete) {
      Selection endCursor;
      if (range.endColumn == 1 && deletedLines > 0) {
        final int newStartLine = range.startLineNumber - deletedLines;
        endCursor = Selection(newStartLine, range.startColumn, newStartLine,
            range.startColumn);
      } else {
        endCursor = Selection(range.startLineNumber, range.startColumn,
            range.startLineNumber, range.startColumn);
      }

      deletedLines += range.endLineNumber - range.startLineNumber;

      if (range.intersectRanges(primaryCursor) != null) {
        endPrimaryCursor = endCursor;
      } else {
        endCursorState.add(endCursor);
      }
    }

    if (endPrimaryCursor != null) {
      endCursorState.insert(0, endPrimaryCursor);
    }

    return endCursorState;
  }

  @override
  List<Range> _getRangesToDelete(Object editor) {
    final List<Selection>? selections =
        (editor as dynamic).getSelections() as List<Selection>?;
    if (selections == null) {
      return <Range>[];
    }

    List<Range> rangesToDelete = List<Range>.from(selections);
    final TextModel? model = (editor as dynamic).getModel() as TextModel?;

    if (model == null) {
      return <Range>[];
    }

    rangesToDelete.sort(Range.compareRangesUsingStarts);
    rangesToDelete = rangesToDelete.map((selection) {
      if (selection.isEmpty()) {
        if (selection.startColumn == 1) {
          final int deleteFromLine =
              math.max(1, selection.startLineNumber - 1);
          final int deleteFromColumn = selection.startLineNumber == 1
              ? 1
              : model.getLineLength(deleteFromLine) + 1;
          return Range(deleteFromLine, deleteFromColumn,
              selection.startLineNumber, 1);
        } else {
          return Range(selection.startLineNumber, 1,
              selection.startLineNumber, selection.startColumn);
        }
      } else {
        return Range(selection.startLineNumber, 1, selection.endLineNumber,
            selection.endColumn);
      }
    }).toList();

    return rangesToDelete;
  }
}

class DeleteAllRightAction extends AbstractDeleteAllToBoundaryAction {
  DeleteAllRightAction()
      : super(IActionOptions(
          id: 'deleteAllRight',
          label: localize2('lines.deleteAllRight', "Delete All Right"),
          precondition: EditorContextKeys.writable,
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.textInputFocus,
            primary: 0,
            mac: IKeybindingsPlatform(
              primary: KeyMod.WinCtrl | KeyCode.KeyK,
              secondary: <int>[KeyMod.CtrlCmd | KeyCode.Delete],
            ),
            weight: KeybindingWeight.EditorContrib,
          ),
          canTriggerInlineEdits: true,
        ));

  @override
  List<Selection> _getEndCursorState(
      Range primaryCursor, List<Range> rangesToDelete) {
    Selection? endPrimaryCursor;
    final List<Selection> endCursorState = <Selection>[];
    for (int i = 0, len = rangesToDelete.length, offset = 0;
        i < len;
        i++) {
      final Range range = rangesToDelete[i];
      final Selection endCursor = Selection(range.startLineNumber - offset,
          range.startColumn, range.startLineNumber - offset,
          range.startColumn);

      if (range.intersectRanges(primaryCursor) != null) {
        endPrimaryCursor = endCursor;
      } else {
        endCursorState.add(endCursor);
      }
    }

    if (endPrimaryCursor != null) {
      endCursorState.insert(0, endPrimaryCursor);
    }

    return endCursorState;
  }

  @override
  List<Range> _getRangesToDelete(Object editor) {
    final TextModel? model = (editor as dynamic).getModel() as TextModel?;
    if (model == null) {
      return <Range>[];
    }

    final List<Selection>? selections =
        (editor as dynamic).getSelections() as List<Selection>?;

    if (selections == null) {
      return <Range>[];
    }

    final List<Range> rangesToDelete = selections.map((sel) {
      if (sel.isEmpty()) {
        final int maxColumn = model.getLineMaxColumn(sel.startLineNumber);

        if (sel.startColumn == maxColumn) {
          return Range(sel.startLineNumber, sel.startColumn,
              sel.startLineNumber + 1, 1);
        } else {
          return Range(sel.startLineNumber, sel.startColumn,
              sel.startLineNumber, maxColumn);
        }
      }
      return sel;
    }).toList();

    rangesToDelete.sort(Range.compareRangesUsingStarts);
    return rangesToDelete;
  }
}

class JoinLinesAction extends EditorAction {
  JoinLinesAction()
      : super(IActionOptions(
          id: 'editor.action.joinLines',
          label: localize2('lines.joinLines', "Join Lines"),
          precondition: EditorContextKeys.writable,
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: 0,
            mac: IKeybindingsPlatform(
              primary: KeyMod.WinCtrl | KeyCode.KeyJ,
            ),
            weight: KeybindingWeight.EditorContrib,
          ),
          canTriggerInlineEdits: true,
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final List<Selection>? selections =
        (editor as dynamic).getSelections() as List<Selection>?;
    if (selections == null) {
      return;
    }

    Selection? primaryCursor =
        (editor as dynamic).getSelection() as Selection?;
    if (primaryCursor == null) {
      return;
    }

    selections.sort(Range.compareRangesUsingStarts);
    final List<Selection> reducedSelections = <Selection>[];

    final Selection lastSelection =
        selections.skip(1).fold(selections.first, (previousValue, currentValue) {
      if (previousValue.isEmpty()) {
        if (previousValue.endLineNumber == currentValue.startLineNumber) {
          if (primaryCursor!.equalsSelection(previousValue)) {
            primaryCursor = currentValue;
          }
          return currentValue;
        }

        if (currentValue.startLineNumber > previousValue.endLineNumber + 1) {
          reducedSelections.add(previousValue);
          return currentValue;
        } else {
          return Selection(
              previousValue.startLineNumber,
              previousValue.startColumn,
              currentValue.endLineNumber,
              currentValue.endColumn);
        }
      } else {
        if (currentValue.startLineNumber > previousValue.endLineNumber) {
          reducedSelections.add(previousValue);
          return currentValue;
        } else {
          return Selection(
              previousValue.startLineNumber,
              previousValue.startColumn,
              currentValue.endLineNumber,
              currentValue.endColumn);
        }
      }
    });

    reducedSelections.add(lastSelection);

    final TextModel? model = (editor as dynamic).getModel() as TextModel?;
    if (model == null) {
      return;
    }

    final List<ISingleEditOperation> edits = <ISingleEditOperation>[];
    final List<Selection> endCursorState = <Selection>[];
    Selection? endPrimaryCursor = primaryCursor;
    int lineOffset = 0;

    for (int i = 0, len = reducedSelections.length; i < len; i++) {
      final Selection selection = reducedSelections[i];
      final int startLineNumber = selection.startLineNumber;
      const int startColumn = 1;
      int columnDeltaOffset = 0;
      int endLineNumber;
      int endColumn;

      final int selectionEndPositionOffset =
          model.getLineLength(selection.endLineNumber) - selection.endColumn;

      if (selection.isEmpty() ||
          selection.startLineNumber == selection.endLineNumber) {
        final Position position = selection.getStartPosition();
        if (position.lineNumber < model.getLineCount()) {
          endLineNumber = startLineNumber + 1;
          endColumn = model.getLineMaxColumn(endLineNumber);
        } else {
          endLineNumber = position.lineNumber;
          endColumn = model.getLineMaxColumn(position.lineNumber);
        }
      } else {
        endLineNumber = selection.endLineNumber;
        endColumn = model.getLineMaxColumn(endLineNumber);
      }

      String trimmedLinesContent = model.getLineContent(startLineNumber);

      for (int i = startLineNumber + 1; i <= endLineNumber; i++) {
        final String lineText = model.getLineContent(i);
        final int firstNonWhitespaceIdx =
            model.getLineFirstNonWhitespaceColumn(i);

        if (firstNonWhitespaceIdx >= 1) {
          bool insertSpace = true;
          if (trimmedLinesContent == '') {
            insertSpace = false;
          }

          if (insertSpace &&
              (trimmedLinesContent
                          .substring(trimmedLinesContent.length - 1) ==
                      ' ' ||
                  trimmedLinesContent
                          .substring(trimmedLinesContent.length - 1) ==
                      '\t')) {
            insertSpace = false;
            trimmedLinesContent = trimmedLinesContent
                .replaceAll(RegExp(r'[\s\uFEFF\xA0]+$'), ' ');
          }

          final String lineTextWithoutIndent =
              lineText.substring(firstNonWhitespaceIdx - 1);

          trimmedLinesContent +=
              (insertSpace ? ' ' : '') + lineTextWithoutIndent;

          if (insertSpace) {
            columnDeltaOffset = lineTextWithoutIndent.length + 1;
          } else {
            columnDeltaOffset = lineTextWithoutIndent.length;
          }
        } else {
          columnDeltaOffset = 0;
        }
      }

      final Range deleteSelection =
          Range(startLineNumber, startColumn, endLineNumber, endColumn);

      if (!deleteSelection.isEmpty()) {
        Selection resultSelection;

        if (selection.isEmpty()) {
          edits.add(
              EditOperation.replace(deleteSelection, trimmedLinesContent));
          resultSelection = Selection(
              deleteSelection.startLineNumber - lineOffset,
              trimmedLinesContent.length - columnDeltaOffset + 1,
              startLineNumber - lineOffset,
              trimmedLinesContent.length - columnDeltaOffset + 1);
        } else {
          if (selection.startLineNumber == selection.endLineNumber) {
            edits.add(
                EditOperation.replace(deleteSelection, trimmedLinesContent));
            resultSelection = Selection(
                selection.startLineNumber - lineOffset,
                selection.startColumn,
                selection.endLineNumber - lineOffset,
                selection.endColumn);
          } else {
            edits.add(
                EditOperation.replace(deleteSelection, trimmedLinesContent));
            resultSelection = Selection(
                selection.startLineNumber - lineOffset,
                selection.startColumn,
                selection.startLineNumber - lineOffset,
                trimmedLinesContent.length - selectionEndPositionOffset);
          }
        }

        if (Range.intersectRangesStatic(deleteSelection, primaryCursor!) !=
            null) {
          endPrimaryCursor = resultSelection;
        } else {
          endCursorState.add(resultSelection);
        }
      }

      lineOffset += deleteSelection.endLineNumber -
          deleteSelection.startLineNumber;
    }

    endCursorState.insert(0, endPrimaryCursor!);
    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeEdits(id, edits, endCursorState);
    (editor as dynamic).pushUndoStop();
  }
}

class TransposeAction extends EditorAction {
  TransposeAction()
      : super(IActionOptions(
          id: 'editor.action.transpose',
          label: localize2(
              'editor.transpose', "Transpose Characters around the Cursor"),
          precondition: EditorContextKeys.writable,
          canTriggerInlineEdits: true,
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final List<Selection>? selections =
        (editor as dynamic).getSelections() as List<Selection>?;
    if (selections == null) {
      return;
    }

    final TextModel? model = (editor as dynamic).getModel() as TextModel?;
    if (model == null) {
      return;
    }

    final List<ICommand> commands = <ICommand>[];

    for (int i = 0, len = selections.length; i < len; i++) {
      final Selection selection = selections[i];

      if (!selection.isEmpty()) {
        continue;
      }

      final Position cursor = selection.getStartPosition();
      final int maxColumn = model.getLineMaxColumn(cursor.lineNumber);

      if (cursor.column >= maxColumn) {
        if (cursor.lineNumber == model.getLineCount()) {
          continue;
        }

        // The cursor is at the end of current line and current line is not empty
        // then we transpose the character before the cursor and the line break if there is any following line.
        final Range deleteSelection = Range(
            cursor.lineNumber,
            math.max(1, cursor.column - 1),
            cursor.lineNumber + 1,
            1);
        final String chars = model
            .getValueInRange(deleteSelection)
            .split('')
            .reversed
            .join('');

        commands.add(ReplaceCommand(
            Selection(
                cursor.lineNumber,
                math.max(1, cursor.column - 1),
                cursor.lineNumber + 1,
                1),
            chars));
      } else {
        final Range deleteSelection = Range(cursor.lineNumber,
            math.max(1, cursor.column - 1), cursor.lineNumber,
            cursor.column + 1);
        final String chars = model
            .getValueInRange(deleteSelection)
            .split('')
            .reversed
            .join('');
        commands.add(ReplaceCommandThatPreservesSelection(
            deleteSelection,
            chars,
            Selection(cursor.lineNumber, cursor.column + 1,
                cursor.lineNumber, cursor.column + 1)));
      }
    }

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(id, commands);
    (editor as dynamic).pushUndoStop();
  }
}

abstract class AbstractCaseAction extends EditorAction {
  AbstractCaseAction(IActionOptions opts) : super(opts);

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    final List<Selection>? selections =
        (editor as dynamic).getSelections() as List<Selection>?;
    if (selections == null) {
      return;
    }

    final TextModel? model = (editor as dynamic).getModel() as TextModel?;
    if (model == null) {
      return;
    }

    final String wordSeparators =
        (editor as dynamic).getOption(EditorOption.wordSeparators) as String;
    final List<ISingleEditOperation> textEdits = <ISingleEditOperation>[];

    for (final Selection selection in selections) {
      if (selection.isEmpty()) {
        final Position cursor = selection.getStartPosition();
        final Object? word =
            (editor as dynamic).getConfiguredWordAtPosition(cursor) as Object?;

        if (word == null) {
          continue;
        }

        final int startColumn = (word as dynamic).startColumn as int;
        final int endColumn = (word as dynamic).endColumn as int;
        final Range wordRange =
            Range(cursor.lineNumber, startColumn, cursor.lineNumber, endColumn);
        final String text = model.getValueInRange(wordRange);
        textEdits.add(EditOperation.replace(
            wordRange, _modifyText(text, wordSeparators)));
      } else {
        final String text = model.getValueInRange(selection);
        textEdits.add(EditOperation.replace(
            selection, _modifyText(text, wordSeparators)));
      }
    }

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeEdits(id, textEdits);
    (editor as dynamic).pushUndoStop();
  }

  String _modifyText(String text, String wordSeparators);
}

class UpperCaseAction extends AbstractCaseAction {
  UpperCaseAction()
      : super(IActionOptions(
          id: 'editor.action.transformToUppercase',
          label: localize2(
              'editor.transformToUppercase', "Transform to Uppercase"),
          precondition: EditorContextKeys.writable,
          canTriggerInlineEdits: true,
        ));

  @override
  String _modifyText(String text, String wordSeparators) {
    return text.toUpperCase();
  }
}

class LowerCaseAction extends AbstractCaseAction {
  LowerCaseAction()
      : super(IActionOptions(
          id: 'editor.action.transformToLowercase',
          label: localize2(
              'editor.transformToLowercase', "Transform to Lowercase"),
          precondition: EditorContextKeys.writable,
          canTriggerInlineEdits: true,
        ));

  @override
  String _modifyText(String text, String wordSeparators) {
    return text.toLowerCase();
  }
}

/// 1:1: `class BackwardsCompatibleRegExp`.
class BackwardsCompatibleRegExp {
  BackwardsCompatibleRegExp(this._pattern, this._flags);

  final String _pattern;
  final String _flags;
  RegExp? _actual;
  bool _evaluated = false;

  RegExp? get() {
    if (!_evaluated) {
      _evaluated = true;
      try {
        _actual = RegExp(
          _pattern,
          caseSensitive: !_flags.contains('i'),
          multiLine: _flags.contains('m'),
          unicode: _flags.contains('u'),
          dotAll: _flags.contains('s'),
        );
      } catch (err) {
        // this browser does not support this regular expression
      }
    }
    return _actual;
  }

  bool isSupported() {
    return (get() != null);
  }
}

class TitleCaseAction extends AbstractCaseAction {
  static final BackwardsCompatibleRegExp titleBoundary =
      BackwardsCompatibleRegExp(
          r"(^|[^\p{L}\p{N}']|((^|\P{L})'))\p{L}", 'gmu');

  TitleCaseAction()
      : super(IActionOptions(
          id: 'editor.action.transformToTitlecase',
          label: localize2(
              'editor.transformToTitlecase', "Transform to Title Case"),
          precondition: EditorContextKeys.writable,
          canTriggerInlineEdits: true,
        ));

  @override
  String _modifyText(String text, String wordSeparators) {
    final RegExp? titleBoundary = TitleCaseAction.titleBoundary.get();
    if (titleBoundary == null) {
      // cannot support this
      return text;
    }
    return text.toLowerCase().replaceAllMapped(
        titleBoundary, (Match b) => b[0]!.toUpperCase());
  }
}

class SnakeCaseAction extends AbstractCaseAction {
  static final BackwardsCompatibleRegExp caseBoundary =
      BackwardsCompatibleRegExp(r'(\p{Ll})(\p{Lu})', 'gmu');
  static final BackwardsCompatibleRegExp singleLetters =
      BackwardsCompatibleRegExp(r'(\p{Lu}|\p{N})(\p{Lu})(\p{Ll})', 'gmu');

  SnakeCaseAction()
      : super(IActionOptions(
          id: 'editor.action.transformToSnakecase',
          label: localize2(
              'editor.transformToSnakecase', "Transform to Snake Case"),
          precondition: EditorContextKeys.writable,
          canTriggerInlineEdits: true,
        ));

  @override
  String _modifyText(String text, String wordSeparators) {
    final RegExp? caseBoundary = SnakeCaseAction.caseBoundary.get();
    final RegExp? singleLetters = SnakeCaseAction.singleLetters.get();
    if (caseBoundary == null || singleLetters == null) {
      // cannot support this
      return text;
    }
    return (text
        .replaceAllMapped(caseBoundary, (Match m) => '${m[1]}_${m[2]}')
        .replaceAllMapped(
            singleLetters, (Match m) => '${m[1]}_${m[2]}${m[3]}')
        .toLowerCase());
  }
}

class CamelCaseAction extends AbstractCaseAction {
  static final BackwardsCompatibleRegExp singleLineWordBoundary =
      BackwardsCompatibleRegExp(r'[_\s-]+', 'gm');
  static final BackwardsCompatibleRegExp multiLineWordBoundary =
      BackwardsCompatibleRegExp(r'[_-]+', 'gm');
  static final BackwardsCompatibleRegExp validWordStart =
      BackwardsCompatibleRegExp(r'^(\p{Lu}[^\p{Lu}])', 'gmu');

  CamelCaseAction()
      : super(IActionOptions(
          id: 'editor.action.transformToCamelcase',
          label: localize2(
              'editor.transformToCamelcase', "Transform to Camel Case"),
          precondition: EditorContextKeys.writable,
          canTriggerInlineEdits: true,
        ));

  @override
  String _modifyText(String text, String wordSeparators) {
    final RegExp? wordBoundary = RegExp(r'\r\n|\r|\n').hasMatch(text)
        ? CamelCaseAction.multiLineWordBoundary.get()
        : CamelCaseAction.singleLineWordBoundary.get();
    final RegExp? validWordStart = CamelCaseAction.validWordStart.get();
    if (wordBoundary == null || validWordStart == null) {
      // cannot support this
      return text;
    }
    final List<String> words = text.split(wordBoundary);
    final String firstWord = words
        .removeAt(0)
        .replaceAllMapped(validWordStart, (Match start) => start[0]!.toLowerCase());
    return firstWord +
        words
            .map((String word) =>
                word.substring(0, 1).toUpperCase() + word.substring(1))
            .join('');
  }
}

class PascalCaseAction extends AbstractCaseAction {
  static final BackwardsCompatibleRegExp wordBoundary =
      BackwardsCompatibleRegExp(r'[_ \t-]', 'gm');
  static final BackwardsCompatibleRegExp wordBoundaryToMaintain =
      BackwardsCompatibleRegExp(r'(?<=\.)', 'gm');
  static final BackwardsCompatibleRegExp upperCaseWordMatcher =
      BackwardsCompatibleRegExp(r'^\p{Lu}+$', 'mu');

  PascalCaseAction()
      : super(IActionOptions(
          id: 'editor.action.transformToPascalcase',
          label: localize2(
              'editor.transformToPascalcase', "Transform to Pascal Case"),
          precondition: EditorContextKeys.writable,
          canTriggerInlineEdits: true,
        ));

  @override
  String _modifyText(String text, String wordSeparators) {
    final RegExp? wordBoundary = PascalCaseAction.wordBoundary.get();
    final RegExp? wordBoundaryToMaintain =
        PascalCaseAction.wordBoundaryToMaintain.get();
    final RegExp? upperCaseWordMatcher =
        PascalCaseAction.upperCaseWordMatcher.get();

    if (wordBoundary == null ||
        wordBoundaryToMaintain == null ||
        upperCaseWordMatcher == null) {
      // cannot support this
      return text;
    }

    final List<String> wordsWithMaintainBoundaries =
        text.split(wordBoundaryToMaintain);
    final List<String> words = wordsWithMaintainBoundaries
        .expand((word) => word.split(wordBoundary))
        .toList();

    return words.map((word) {
      final String normalizedWord =
          word.substring(0, 1).toUpperCase() + word.substring(1);
      final bool isAllCaps =
          normalizedWord.length > 1 && upperCaseWordMatcher.hasMatch(normalizedWord);
      if (isAllCaps) {
        return normalizedWord.substring(0, 1) +
            normalizedWord.substring(1).toLowerCase();
      }
      return normalizedWord;
    }).join('');
  }
}

class KebabCaseAction extends AbstractCaseAction {
  static bool isSupported() {
    final bool areAllRegexpsSupported = <BackwardsCompatibleRegExp>[
      KebabCaseAction.caseBoundary,
      KebabCaseAction.singleLetters,
      KebabCaseAction.underscoreBoundary,
    ].every((regexp) => regexp.isSupported());

    return areAllRegexpsSupported;
  }

  static final BackwardsCompatibleRegExp caseBoundary =
      BackwardsCompatibleRegExp(r'(\p{Ll})(\p{Lu})', 'gmu');
  static final BackwardsCompatibleRegExp singleLetters =
      BackwardsCompatibleRegExp(r'(\p{Lu}|\p{N})(\p{Lu}\p{Ll})', 'gmu');
  static final BackwardsCompatibleRegExp underscoreBoundary =
      BackwardsCompatibleRegExp(r'(\S)(_)(\S)', 'gm');

  KebabCaseAction()
      : super(IActionOptions(
          id: 'editor.action.transformToKebabcase',
          label: localize2(
              'editor.transformToKebabcase', 'Transform to Kebab Case'),
          precondition: EditorContextKeys.writable,
          canTriggerInlineEdits: true,
        ));

  @override
  String _modifyText(String text, String wordSeparators) {
    final RegExp? caseBoundary = KebabCaseAction.caseBoundary.get();
    final RegExp? singleLetters = KebabCaseAction.singleLetters.get();
    final RegExp? underscoreBoundary =
        KebabCaseAction.underscoreBoundary.get();

    if (caseBoundary == null ||
        singleLetters == null ||
        underscoreBoundary == null) {
      // one or more regexps aren't supported
      return text;
    }

    return text
        .replaceAllMapped(underscoreBoundary, (Match m) => '${m[1]}-${m[3]}')
        .replaceAllMapped(caseBoundary, (Match m) => '${m[1]}-${m[2]}')
        .replaceAllMapped(singleLetters, (Match m) => '${m[1]}-${m[2]}')
        .toLowerCase();
  }
}

/// Bridge from the real [TextModel] to the nominal command/cursor contracts.
/// Upstream the same instance satisfies them structurally; Dart interfaces are
/// nominal, so this adapter forwards every member the source reads.
class _TextModelAdapter
    implements
        ITextModelForCommand,
        ICursorSimpleModel,
        ITextModelForAutoIndent,
        IVirtualModel,
        ITextModelForIndentationProcessor,
        ITextModelForIndentation {
  _TextModelAdapter(this._model);

  final TextModel _model;

  @override
  int getLineCount() => _model.getLineCount();

  @override
  String getLineContent(int lineNumber) => _model.getLineContent(lineNumber);

  @override
  int getLineMaxColumn(int lineNumber) =>
      _model.getLineMaxColumn(lineNumber);

  @override
  String getEOL() => _model.getEOL();

  @override
  String getValueInRange(IRange range) => _model.getValueInRange(range);

  @override
  ITokenizationForCommand get tokenization =>
      _TokenizationAdapter(_model.tokenization as Object);

  @override
  int getLineMinColumn(int lineNumber) =>
      _model.getLineMinColumn(lineNumber);

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) =>
      _model.getLineFirstNonWhitespaceColumn(lineNumber);

  @override
  int getLineLastNonWhitespaceColumn(int lineNumber) =>
      _model.getLineLastNonWhitespaceColumn(lineNumber);

  @override
  Position normalizePosition(Position position, int affinity) =>
      _model.normalizePosition(position, affinity);

  @override
  int getLineIndentColumn(int lineNumber) =>
      _model.getLineIndentColumn(lineNumber);

  String getLanguageId() => _model.getLanguageId();

  String getLanguageIdAtPosition(int lineNumber, int column) =>
      _model.getLanguageIdAtPosition(lineNumber, column);
}

/// One tokenization bridge that satisfies both nominal erasings
/// (`ITokenizationForCommand` and `ITokenizationForIndentation`). The real
/// `LineTokens` value is returned (dynamic return type), so indentation code
/// that casts to `ITokenizationForIndentation`/`LineTokens` keeps working.
class _TokenizationAdapter
    implements ITokenizationForCommand, ITokenizationForIndentation {
  _TokenizationAdapter(this._inner);

  final Object _inner;

  @override
  bool hasAccurateTokensForLine(int lineNumber) =>
      (_inner as dynamic).hasAccurateTokensForLine(lineNumber) as bool;

  @override
  _TwinLineTokens getLineTokens(int lineNumber) => _TwinLineTokens.fromReal(
      (_inner as dynamic).getLineTokens(lineNumber) as LineTokens);

  bool isCheapToTokenize(int lineNumber) =>
      (_inner as dynamic).isCheapToTokenize(lineNumber) as bool;

  @override
  void forceTokenization(int lineNumber) =>
      (_inner as dynamic).forceTokenization(lineNumber);
}

/// A real [LineTokens] rebuilt as a nominal [ILineTokensForCommand] too, so
/// the single tokenization bridge can serve both erased contracts.
class _TwinLineTokens extends LineTokens implements ILineTokensForCommand {
  _TwinLineTokens(Uint32List tokens, String text, ILanguageIdCodec decoder)
      : super(tokens, text, decoder);

  factory _TwinLineTokens.fromReal(LineTokens real) {
    final List<int> data = <int>[];
    real.forEach((int i) {
      data.add(real.getEndOffset(i));
      data.add(real.getMetadata(i));
    });
    return _TwinLineTokens(
        Uint32List.fromList(data), real.getLineContent(), real.languageIdCodec);
  }
}

/// 1:1: module-level registrations.
void registerLinesOperations() {
  registerEditorAction(() => CopyLinesUpAction());
  registerEditorAction(() => CopyLinesDownAction());
  registerEditorAction(() => DuplicateSelectionAction());
  registerEditorAction(() => MoveLinesUpAction());
  registerEditorAction(() => MoveLinesDownAction());
  registerEditorAction(() => SortLinesAscendingAction());
  registerEditorAction(() => SortLinesDescendingAction());
  registerEditorAction(() => DeleteDuplicateLinesAction());
  registerEditorAction(() => TrimTrailingWhitespaceAction());
  registerEditorAction(() => DeleteLinesAction());
  registerEditorAction(() => IndentLinesAction());
  registerEditorAction(() => OutdentLinesAction());
  registerEditorAction(() => InsertLineBeforeAction());
  registerEditorAction(() => InsertLineAfterAction());
  registerEditorAction(() => DeleteAllLeftAction());
  registerEditorAction(() => DeleteAllRightAction());
  registerEditorAction(() => JoinLinesAction());
  registerEditorAction(() => TransposeAction());
  registerEditorAction(() => UpperCaseAction());
  registerEditorAction(() => LowerCaseAction());
  registerEditorAction(() => ReverseLinesAction());

  if (SnakeCaseAction.caseBoundary.isSupported() &&
      SnakeCaseAction.singleLetters.isSupported()) {
    registerEditorAction(() => SnakeCaseAction());
  }
  if (CamelCaseAction.singleLineWordBoundary.isSupported() &&
      CamelCaseAction.multiLineWordBoundary.isSupported()) {
    registerEditorAction(() => CamelCaseAction());
  }
  if (PascalCaseAction.wordBoundary.isSupported()) {
    registerEditorAction(() => PascalCaseAction());
  }
  if (TitleCaseAction.titleBoundary.isSupported()) {
    registerEditorAction(() => TitleCaseAction());
  }

  if (KebabCaseAction.isSupported()) {
    registerEditorAction(() => KebabCaseAction());
  }
}
