// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/cursor/cursorDeleteOperations.ts @bfbf12b
// Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../base/common/strings.dart' as strings;
import '../commands/command_interfaces.dart' show ICommand;
import '../commands/replace_command.dart' show ReplaceCommand;
import '../config/editor_options.dart'
    show EditorAutoClosingEditStrategy, EditorAutoClosingStrategy;
import '../core/cursor_columns.dart' show CursorColumns;
import '../core/position.dart' show Position;
import '../core/range.dart' show Range;
import '../core/selection.dart' show Selection;
import '../cursor_common.dart'
    show
        CursorConfiguration,
        EditOperationResult,
        EditOperationType,
        ICursorSimpleModel,
        isQuote;
import '../languages/language_configuration.dart'
    show StandardAutoClosingPairConditional;
import './cursor_move_operations.dart' show CursorPosition, MoveOperations;

/// 1:1: `export class DeleteOperations`
class DeleteOperations {
  /// 1:1: `deleteRight`
  static List<Object?> deleteRight(
    int prevEditOperationType,
    CursorConfiguration config,
    ICursorSimpleModel model,
    List<Selection> selections,
  ) {
    final List<Object?> commands = <Object?>[];
    bool shouldPushStackElementBefore =
        prevEditOperationType != EditOperationType.DeletingRight;
    for (int i = 0; i < selections.length; i++) {
      final Selection selection = selections[i];
      final Range deleteSelection =
          _getDeleteRightRange(selection, model, config);
      if (deleteSelection.isEmpty()) {
        commands.add(null); // probably at end of file => ignore
        continue;
      }
      if (deleteSelection.startLineNumber != deleteSelection.endLineNumber) {
        shouldPushStackElementBefore = true;
      }
      commands.add(ReplaceCommand(deleteSelection, ''));
    }
    return <Object?>[shouldPushStackElementBefore, commands];
  }

  static Range _getDeleteRightRange(
      Selection selection, ICursorSimpleModel model, CursorConfiguration config) {
    if (!selection.isEmpty()) return selection;
    final Position position = selection.getPosition();
    final CursorPosition rightOfPosition =
        MoveOperations.right(config, model, position);
    final Position rightPos = Position(rightOfPosition.lineNumber, rightOfPosition.column);

    if (config.trimWhitespaceOnDelete &&
        rightPos.lineNumber != position.lineNumber) {
      final bool currentLineHasContent = model.getLineFirstNonWhitespaceColumn(
              position.lineNumber) >
          0;
      final int firstNonWhitespaceColumn =
          model.getLineFirstNonWhitespaceColumn(rightPos.lineNumber);
      if (currentLineHasContent && firstNonWhitespaceColumn > 0) {
        return Range(
          rightPos.lineNumber,
          firstNonWhitespaceColumn,
          position.lineNumber,
          position.column,
        );
      }
    }
    return Range(
      rightPos.lineNumber,
      rightPos.column,
      position.lineNumber,
      position.column,
    );
  }

  /// 1:1: `isAutoClosingPairDelete`
  static bool isAutoClosingPairDelete(
    String autoClosingDelete,
    String autoClosingBrackets,
    String autoClosingQuotes,
    Map<String, List<StandardAutoClosingPairConditional>> autoClosingPairsOpen,
    ICursorSimpleModel model,
    List<Selection> selections,
    List<Range> autoClosedCharacters,
  ) {
    if (autoClosingBrackets == 'never' && autoClosingQuotes == 'never') {
      return false;
    }
    if (autoClosingDelete == 'never') return false;

    for (final Selection selection in selections) {
      final Position position = selection.getPosition();
      if (!selection.isEmpty()) return false;

      final String lineText = model.getLineContent(position.lineNumber);
      if (position.column < 2 || position.column >= lineText.length + 1) {
        return false;
      }
      final String character = lineText.substring(position.column - 2, position.column - 1);
      final List<StandardAutoClosingPairConditional>? candidates =
          autoClosingPairsOpen[character];
      if (candidates == null) return false;

      if (isQuote(character)) {
        if (autoClosingQuotes == 'never') return false;
      } else {
        if (autoClosingBrackets == 'never') return false;
      }

      final String afterCharacter =
          lineText.substring(position.column - 1, position.column);
      bool foundAutoClosingPair = false;
      for (final StandardAutoClosingPairConditional c in candidates) {
        if (c.open == character && c.close == afterCharacter) {
          foundAutoClosingPair = true;
        }
      }
      if (!foundAutoClosingPair) return false;

      // Must delete the pair only if it was automatically inserted by the editor
      if (autoClosingDelete == 'auto') {
        bool found = false;
        for (final Range autoClosed in autoClosedCharacters) {
          if (position.lineNumber == autoClosed.startLineNumber &&
              position.column == autoClosed.startColumn) {
            found = true;
            break;
          }
        }
        if (!found) return false;
      }
    }
    return true;
  }

  static List<Object?> _runAutoClosingPairDelete(
      CursorConfiguration config,
      ICursorSimpleModel model,
      List<Selection> selections) {
    final List<Object?> commands = <Object?>[];
    for (final Selection selection in selections) {
      final Position position = selection.getPosition();
      final Range deleteSelection = Range(
        position.lineNumber,
        position.column - 1,
        position.lineNumber,
        position.column + 1,
      );
      commands.add(ReplaceCommand(deleteSelection, ''));
    }
    return <Object?>[true, commands];
  }

  /// 1:1: `deleteLeft`
  static List<Object?> deleteLeft(
    int prevEditOperationType,
    CursorConfiguration config,
    ICursorSimpleModel model,
    List<Selection> selections,
    List<Range> autoClosedCharacters,
  ) {
    if (isAutoClosingPairDelete(
        config.autoClosingDelete,
        config.autoClosingBrackets,
        config.autoClosingQuotes,
        config.autoClosingPairs.autoClosingPairsOpenByEnd,
        model,
        selections,
        autoClosedCharacters)) {
      return _runAutoClosingPairDelete(config, model, selections);
    }

    final List<Object?> commands = <Object?>[];
    bool shouldPushStackElementBefore =
        prevEditOperationType != EditOperationType.DeletingLeft;
    for (int i = 0; i < selections.length; i++) {
      final Range deleteRange =
          _getDeleteLeftRange(selections[i], model, config);
      if (deleteRange.isEmpty()) {
        commands.add(null);
        continue;
      }
      if (deleteRange.startLineNumber != deleteRange.endLineNumber) {
        shouldPushStackElementBefore = true;
      }
      commands.add(ReplaceCommand(deleteRange, ''));
    }
    return <Object?>[shouldPushStackElementBefore, commands];
  }

  static Range _getDeleteLeftRange(
      Selection selection, ICursorSimpleModel model, CursorConfiguration config) {
    if (!selection.isEmpty()) return selection;
    final Position position = selection.getPosition();

    // Unintend when using tab stops and cursor is within indentation
    if (config.useTabStops && position.column > 1) {
      final String lineContent = model.getLineContent(position.lineNumber);
      final int firstNonWhitespaceIndex =
          strings.firstNonWhitespaceIndex(lineContent);
      final int lastIndentationColumn = firstNonWhitespaceIndex == -1
          ? lineContent.length + 1
          : firstNonWhitespaceIndex + 1;
      if (position.column <= lastIndentationColumn) {
        final int fromVisibleColumn =
            config.visibleColumnFromColumn(model, position);
        final int toVisibleColumn = CursorColumns.prevIndentTabStop(
            fromVisibleColumn, config.indentSize.toInt());
        final int toColumn = config.columnFromVisibleColumn(
            model, position.lineNumber, toVisibleColumn);
        return Range(position.lineNumber, toColumn, position.lineNumber,
            position.column);
      }
    }
    return Range.fromPositions(
        _getPositionAfterDeleteLeft(position, model), end: position);
  }

  static Position _getPositionAfterDeleteLeft(
      Position position, ICursorSimpleModel model) {
    if (position.column > 1) {
      final int idx = strings.getLeftDeleteOffset(
          position.column - 1, model.getLineContent(position.lineNumber));
      return position.withPos(newColumn: idx + 1);
    } else if (position.lineNumber > 1) {
      final int newLine = position.lineNumber - 1;
      return Position(newLine, model.getLineMaxColumn(newLine));
    }
    return position;
  }

  /// 1:1: `cut`
  static EditOperationResult cut(CursorConfiguration config,
      ICursorSimpleModel model, List<Selection> selections) {
    final List<Object?> commands = <Object?>[];
    Range? lastCutRange;
    selections.sort((Selection a, Selection b) => Position.compare(
        a.getStartPosition(), b.getEndPosition()));
    for (int i = 0; i < selections.length; i++) {
      final Selection selection = selections[i];
      if (selection.isEmpty()) {
        if (config.emptySelectionClipboard) {
          final Position position = selection.getPosition();
          late final int startLineNumber, startColumn, endLineNumber, endColumn;
          if (position.lineNumber < model.getLineCount()) {
            startLineNumber = position.lineNumber;
            startColumn = 1;
            endLineNumber = position.lineNumber + 1;
            endColumn = 1;
          } else if (position.lineNumber > 1 &&
              lastCutRange?.endLineNumber != position.lineNumber) {
            startLineNumber = position.lineNumber - 1;
            startColumn = model.getLineMaxColumn(position.lineNumber - 1);
            endLineNumber = position.lineNumber;
            endColumn = model.getLineMaxColumn(position.lineNumber);
          } else {
            startLineNumber = position.lineNumber;
            startColumn = 1;
            endLineNumber = position.lineNumber;
            endColumn = model.getLineMaxColumn(position.lineNumber);
          }
          final Range deleteSelection = Range(
              startLineNumber, startColumn, endLineNumber, endColumn);
          lastCutRange = deleteSelection;
          if (!deleteSelection.isEmpty()) {
            commands.add(ReplaceCommand(deleteSelection, ''));
          } else {
            commands.add(null);
          }
        } else {
          commands.add(null); // cannot cut empty selection
        }
      } else {
        commands.add(ReplaceCommand(selection, ''));
      }
    }
    return EditOperationResult(
      EditOperationType.Other,
      commands,
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: true,
    );
  }
}

