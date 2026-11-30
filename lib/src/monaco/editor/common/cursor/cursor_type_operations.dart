// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/cursor/cursorTypeOperations.ts @bfbf12b
// Translated 1:1. Do not refactor.
// `CompositionOutcome` is declared in cursorTypeEditOperations.dart (local
// carrier) and re-exported here, keeping a single definition for both files.
// ---------------------------------------------------------------------------

import '../commands/command_interfaces.dart' show ICommand;
import '../commands/shift_command.dart' show IShiftCommandOpts, ShiftCommand;
import '../commands/surround_selection_command.dart'
    show CompositionSurroundSelectionCommand;
import '../core/position.dart' show Position;
import '../core/range.dart' show Range;
import '../core/selection.dart' show Selection;
import '../cursor_common.dart'
    show CursorConfiguration, EditOperationResult, EditOperationType, ICursorSimpleModel, isQuote;
import './cursor_type_edit_operations.dart'
    show
        AutoClosingOpenCharTypeOperation,
        AutoClosingOvertypeOperation,
        AutoClosingOvertypeWithInterceptorsOperation,
        AutoIndentOperation,
        CompositionEndOvertypeOperation,
        CompositionOperation,
        CompositionOutcome,
        EnterOperation,
        InterceptorElectricCharOperation,
        PasteOperation,
        SimpleCharacterTypeOperation,
        SurroundSelectionOperation,
        TabOperation,
        TypeWithoutInterceptorsOperation,
        shiftIndentFn,
        shouldSurroundChar,
        unshiftIndentFn;

export './cursor_type_edit_operations.dart' show CompositionOutcome;

/// 1:1: `export class TypeOperations`
class TypeOperations {
  static List<ICommand> indent(CursorConfiguration config,
          ICursorSimpleModel? model, List<Selection>? selections) =>
      _shift(config, model, selections, false);

  static List<ICommand> outdent(CursorConfiguration config,
          ICursorSimpleModel model, List<Selection> selections) =>
      _shift(config, model, selections, true);

  static List<ICommand> _shift(CursorConfiguration config,
      ICursorSimpleModel? model, List<Selection>? selections, bool isUnshift) {
    if (model == null || selections == null) return <ICommand>[];
    final List<ICommand> commands = <ICommand>[];
    for (int i = 0; i < selections.length; i++) {
      commands.add(ShiftCommand(
        selections[i],
        IShiftCommandOpts(
          isUnshift: isUnshift,
          tabSize: config.tabSize.toInt(),
          indentSize: config.indentSize.toInt(),
          insertSpaces: config.insertSpaces,
          useTabStops: config.useTabStops,
          autoIndent: config.autoIndent,
        ),
        config.languageConfigurationService,
      ));
    }
    return commands;
  }

  static String shiftIndent(CursorConfiguration config, String indentation,
          [int? count]) =>
      shiftIndentFn(config, indentation, count);

  static String unshiftIndent(CursorConfiguration config, String indentation,
          [int? count]) =>
      unshiftIndentFn(config, indentation, count);

  static EditOperationResult paste(
      CursorConfiguration config,
      ICursorSimpleModel model,
      List<Selection> selections,
      String text,
      bool pasteOnNewLine,
      List<String> multicursorText, [
      bool isBlock = false]) =>
      PasteOperation.getEdits(config, model, selections, text, pasteOnNewLine,
          multicursorText, isBlock);

  static List<ICommand> tab(CursorConfiguration config, Object model,
          List<Selection> selections) =>
      TabOperation.getCommands(config, model as dynamic, selections);

  static EditOperationResult compositionType(
          int prevEditOperationType,
          CursorConfiguration config,
          Object model,
          List<Selection> selections,
          String text,
          int replacePrevCharCnt,
          int replaceNextCharCnt,
          int positionDelta) =>
      CompositionOperation.getEdits(prevEditOperationType, config,
          model as dynamic, selections, text, replacePrevCharCnt,
          replaceNextCharCnt, positionDelta);

  /// This is very similar with typing, but the character is already in the text buffer!
  static EditOperationResult? compositionEndWithInterceptors(
      int prevEditOperationType,
      CursorConfiguration config,
      Object model,
      List<CompositionOutcome>? compositions,
      List<Selection> selections,
      List<Range> autoClosedCharacters) {
    if (compositions == null) {
      // could not deduce what the composition did
      return null;
    }

    String? insertedText;
    for (final CompositionOutcome composition in compositions) {
      if (insertedText == null) {
        insertedText = composition.insertedText;
      } else if (insertedText != composition.insertedText) {
        // not all selections agree on what was typed
        return null;
      }
    }

    if (insertedText == null || insertedText.length != 1) {
      // we're only interested in the case where a single character was inserted
      return CompositionEndOvertypeOperation.getEdits(config, compositions);
    }
    final String ch = insertedText;

    bool hasDeletion = false;
    for (final CompositionOutcome composition in compositions) {
      if (composition.deletedText.isNotEmpty) {
        hasDeletion = true;
        break;
      }
    }

    if (hasDeletion) {
      // Check if this could have been a surround selection
      if (!shouldSurroundChar(config, ch) ||
          !config.surroundingPairs.containsKey(ch)) {
        return null;
      }
      final bool isTypingAQuoteCharacter = isQuote(ch);
      for (final CompositionOutcome composition in compositions) {
        if (composition.deletedSelectionStart != 0 ||
            composition.deletedSelectionEnd != composition.deletedText.length) {
          return null; // more text was deleted than was selected
        }
        if (RegExp(r'^[ \t]+$').hasMatch(composition.deletedText)) {
          return null; // deleted text was only whitespace
        }
        if (isTypingAQuoteCharacter && isQuote(composition.deletedText)) {
          return null; // deleted text was a quote
        }
      }

      final List<Position> positions = <Position>[];
      for (final Selection selection in selections) {
        if (!selection.isEmpty()) return null;
        positions.add(selection.getPosition());
      }
      if (positions.length != compositions.length) return null;

      final List<ICommand> commands = <ICommand>[];
      for (int i = 0; i < positions.length; i++) {
        commands.add(CompositionSurroundSelectionCommand(positions[i],
            compositions[i].deletedText, config.surroundingPairs[ch]!));
      }
      return EditOperationResult(
        EditOperationType.TypingOther,
        commands,
        shouldPushStackElementBefore: true,
        shouldPushStackElementAfter: false,
      );
    }

    final EditOperationResult? autoClosingOvertypeEdits =
        AutoClosingOvertypeWithInterceptorsOperation.getEdits(
            config, model as dynamic, selections, autoClosedCharacters, ch);
    if (autoClosingOvertypeEdits != null) return autoClosingOvertypeEdits;

    final EditOperationResult? autoClosingOpenCharEdits =
        AutoClosingOpenCharTypeOperation.getEdits(
            config, model as dynamic, selections, ch, true, false);
    if (autoClosingOpenCharEdits != null) return autoClosingOpenCharEdits;

    return CompositionEndOvertypeOperation.getEdits(config, compositions);
  }

  static EditOperationResult typeWithInterceptors(
      bool isDoingComposition,
      int prevEditOperationType,
      CursorConfiguration config,
      Object model,
      List<Selection> selections,
      List<Range> autoClosedCharacters,
      String ch) {
    final EditOperationResult? enterEdits = EnterOperation.getEdits(
        config, model as dynamic, selections, ch, isDoingComposition);
    if (enterEdits != null) return enterEdits;

    final EditOperationResult? autoIndentEdits = AutoIndentOperation.getEdits(
        config, model as dynamic, selections, ch, isDoingComposition);
    if (autoIndentEdits != null) return autoIndentEdits;

    final EditOperationResult? autoClosingOverTypeEdits =
        AutoClosingOvertypeOperation.getEdits(prevEditOperationType, config,
            model as dynamic, selections, autoClosedCharacters, ch);
    if (autoClosingOverTypeEdits != null) return autoClosingOverTypeEdits;

    final EditOperationResult? autoClosingOpenCharEdits =
        AutoClosingOpenCharTypeOperation.getEdits(
            config, model as dynamic, selections, ch, false, isDoingComposition);
    if (autoClosingOpenCharEdits != null) return autoClosingOpenCharEdits;

    final EditOperationResult? surroundSelectionEdits =
        SurroundSelectionOperation.getEdits(
            config, model as dynamic, selections, ch, isDoingComposition);
    if (surroundSelectionEdits != null) return surroundSelectionEdits;

    final EditOperationResult? interceptorElectricCharOperation =
        InterceptorElectricCharOperation.getEdits(prevEditOperationType, config,
            model as dynamic, selections, ch, isDoingComposition);
    if (interceptorElectricCharOperation != null) {
      return interceptorElectricCharOperation;
    }

    return SimpleCharacterTypeOperation.getEdits(
        config, prevEditOperationType, selections, ch, isDoingComposition);
  }

  static EditOperationResult typeWithoutInterceptors(
          int prevEditOperationType,
          CursorConfiguration config,
          Object model,
          List<Selection> selections,
          String str) =>
      TypeWithoutInterceptorsOperation.getEdits(
          prevEditOperationType, selections, str);
}
