// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/cursor/cursorTypeEditOperations.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
// Erased interfaces (ITextModel/IEditOperationBuilder/ICursorStateComputerData)
// are carried by commandInterfaces.dart; tokenization/bracketPairs calls are
// dynamic. CompositionOutcome is a local structural carrier.
// ---------------------------------------------------------------------------

import '../../../base/common/char_code.dart' show CharCode;
import '../../../base/common/errors.dart' show onUnexpectedError;
import '../../../base/common/strings.dart' as strings;
import '../commands/command_interfaces.dart'
    show
        ICommand,
        ICursorStateComputerData,
        IEditOperationBuilder,
        ITextModelForCommand;
import '../commands/column_selection_paste_command.dart'
    show ColumnSelectionPasteCommand;
import '../commands/replace_command.dart'
    show
        ReplaceCommand,
        ReplaceCommandThatPreservesSelection,
        ReplaceCommandWithoutChangingPosition,
        ReplaceCommandWithOffsetCursorState,
        ReplaceOvertypeCommand,
        ReplaceOvertypeCommandOnCompositionEnd;
import '../commands/shift_command.dart' show IShiftCommandOpts, ShiftCommand;
import '../commands/surround_selection_command.dart' show SurroundSelectionCommand;
import '../config/editor_options.dart'
    show EditorAutoClosingStrategy, EditorAutoIndentStrategy;
import '../core/position.dart' show Position;
import '../core/range.dart' show Range;
import '../core/selection.dart' show Selection;
import '../core/word_character_classifier.dart'
    show WordCharacterClass, getMapForWordSeparators;
import '../cursor_common.dart'
    show
        CursorConfiguration,
        EditOperationResult,
        EditOperationType,
        ICursorSimpleModel,
        isQuote;
import '../languages/language_configuration.dart'
    show EnterAction, IndentAction, StandardAutoClosingPairConditional;
import '../languages/language_configuration_registry.dart'
    show getIndentationAtPosition;
import '../languages/supports/electric_character.dart' show IElectricAction;
import '../languages/supports.dart' show createScopedLineTokens;
import '../languages/auto_indent.dart'
    show
        IIndentConverter,
        getIndentActionForType,
        getIndentForEnter,
        getInheritIndentForLine;
import '../languages/enter_action.dart' show getEnterAction;
import './cursor_move_operations.dart' show CursorPosition, MoveOperations;

/// Local structural carrier of `CompositionOutcome` (source: cursorTypeOperations.ts).
class CompositionOutcome {
  CompositionOutcome(
    this.deletedText,
    this.deletedSelectionStart,
    this.deletedSelectionEnd,
    this.insertedText,
    this.insertedSelectionStart,
    this.insertedSelectionEnd,
    this.insertedTextRange,
  );

  final String deletedText;
  final int deletedSelectionStart;
  final int deletedSelectionEnd;
  final String insertedText;
  final int insertedSelectionStart;
  final int insertedSelectionEnd;
  final Range insertedTextRange;
}

/// 1:1: `class AutoIndentOperation`
class AutoIndentOperation {
  static EditOperationResult? getEdits(CursorConfiguration config,
      ITextModelForCommand model, List<Selection> selections, String ch,
      bool isDoingComposition) {
    if (!isDoingComposition && _isAutoIndentType(config, model, selections)) {
      final List<IndentEntry> indentationForSelections = <IndentEntry>[];
      for (final Selection selection in selections) {
        final String? indentation =
            _findActualIndentationForSelection(config, model, selection, ch);
        if (indentation == null) return null; // auto indentation failed
        indentationForSelections.add(IndentEntry(selection, indentation));
      }
      final AutoClosePair? autoClosingPair = AutoClosingOpenCharTypeOperation
          .getAutoClosingPair(config, model, selections, ch, false);
      return _getIndentationAndAutoClosingPairEdits(config, model,
          indentationForSelections, ch, autoClosingPair);
    }
    return null;
  }

  static bool _isAutoIndentType(CursorConfiguration config,
      ITextModelForCommand model, List<Selection> selections) {
    if (config.autoIndent < EditorAutoIndentStrategy.full) return false;
    for (final Selection s in selections) {
      if (!(model.tokenization as dynamic)
          .isCheapToTokenize(s.getEndPosition().lineNumber) as bool) {
        return false;
      }
    }
    return true;
  }

  static String? _findActualIndentationForSelection(CursorConfiguration config,
      ITextModelForCommand model, Selection selection, String ch) {
    final String? actualIndentation = getIndentActionForType(
      config as dynamic,
      model as dynamic,
      selection,
      ch,
      _Converter(config),
      config.languageConfigurationService,
    );
    if (actualIndentation == null) return null;
    final String currentIndentation = getIndentationAtPosition(
        model as dynamic, selection.startLineNumber, selection.startColumn);
    if (actualIndentation == config.normalizeIndentationStr(currentIndentation)) {
      return null;
    }
    return actualIndentation;
  }

  static EditOperationResult _getIndentationAndAutoClosingPairEdits(
      CursorConfiguration config,
      ITextModelForCommand model,
      List<IndentEntry> indentationForSelections,
      String ch,
      AutoClosePair? autoClosingPair) {
    final bool autoCloseWithUndoStop = autoClosingPair != null &&
        autoClosingPair.open.length > ch.length;
    final List<ICommand> commands = indentationForSelections
        .map((IndentEntry e) {
      if (autoClosingPair != null && !autoCloseWithUndoStop) {
        final EditEntry indentationEdit = _getEditFromIndentationAndSelection(
            config, model, e.indentation, e.selection, ch, false);
        return TypeWithIndentationAndAutoClosingCommand(
            indentationEdit, e.selection, autoClosingPair.open, autoClosingPair.close);
      }
      final EditEntry indentationEdit = _getEditFromIndentationAndSelection(
          config, model, e.indentation, e.selection, ch, true);
      return typeCommand(indentationEdit.range, indentationEdit.text, false);
    }).toList();
    if (autoClosingPair != null && autoCloseWithUndoStop) {
      return AutoClosingOpenCharTypeOperation.typeAndAutoCloseWithUndoStop(
          model, commands, ch, autoClosingPair.close);
    }
    return EditOperationResult(
      EditOperationType.TypingOther,
      commands,
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: false,
    );
  }

  static EditEntry _getEditFromIndentationAndSelection(
      CursorConfiguration config,
      ITextModelForCommand model,
      String indentation,
      Selection selection,
      String ch, [
      bool includeChInEdit = true]) {
    final int startLineNumber = selection.startLineNumber;
    final int firstNonWhitespaceColumn =
        (model as dynamic).getLineFirstNonWhitespaceColumn(startLineNumber);
    String text = config.normalizeIndentationStr(indentation);
    if (firstNonWhitespaceColumn != 0) {
      final String startLine = model.getLineContent(startLineNumber);
      text += startLine.substring(
          firstNonWhitespaceColumn - 1, selection.startColumn - 1);
    }
    if (includeChInEdit) text += ch;
    return EditEntry(
        Range(startLineNumber, 1, selection.endLineNumber, selection.endColumn),
        text);
  }
}

class IndentEntry {
  IndentEntry(this.selection, this.indentation);
  final Selection selection;
  final String indentation;
}

class EditEntry {
  EditEntry(this.range, this.text);
  final Range range;
  final String text;
}

class AutoClosePair {
  AutoClosePair(this.open, this.close);
  final String open;
  final String close;
}

/// 1:1: `IIndentConverter` bridge for config-based shift/unshift/normalize.
class _Converter implements IIndentConverter {
  _Converter(this._config);
  final CursorConfiguration _config;
  @override
  String shiftIndent(String indentation) =>
      shiftIndentFn(_config, indentation);
  @override
  String unshiftIndent(String indentation) =>
      unshiftIndentFn(_config, indentation);
  @override
  String normalizeIndentation(String indentation) =>
      _config.normalizeIndentationStr(indentation);
}

abstract class _ConverterContract {
  String shiftIndent(String indentation);
  String unshiftIndent(String indentation);
  String normalizeIndentation(String indentation);
}

/// 1:1: `class AutoClosingOvertypeOperation`
class AutoClosingOvertypeOperation {
  static EditOperationResult? getEdits(
      int prevEditOperationType,
      CursorConfiguration config,
      ITextModelForCommand model,
      List<Selection> selections,
      List<Range> autoClosedCharacters,
      String ch) {
    if (isAutoClosingOvertype(
        config, model, selections, autoClosedCharacters, ch)) {
      return _runAutoClosingOvertype(prevEditOperationType, selections, ch);
    }
    return null;
  }

  static EditOperationResult _runAutoClosingOvertype(
      int prevEditOperationType, List<Selection> selections, String ch) {
    final List<ICommand> commands = <ICommand>[];
    for (final Selection selection in selections) {
      final Position position = selection.getPosition();
      commands.add(ReplaceCommand(
          Range(position.lineNumber, position.column, position.lineNumber,
              position.column + 1),
          ch));
    }
    return EditOperationResult(
      EditOperationType.TypingOther,
      commands,
      shouldPushStackElementBefore: shouldPushStackElementBetween(
          prevEditOperationType, EditOperationType.TypingOther),
      shouldPushStackElementAfter: false,
    );
  }
}

/// 1:1: `class AutoClosingOvertypeWithInterceptorsOperation`
class AutoClosingOvertypeWithInterceptorsOperation {
  static EditOperationResult? getEdits(
      CursorConfiguration config,
      ITextModelForCommand model,
      List<Selection> selections,
      List<Range> autoClosedCharacters,
      String ch) {
    if (isAutoClosingOvertype(
        config, model, selections, autoClosedCharacters, ch)) {
      // Unfortunately, the close character is at this point "doubled", so we need to delete it...
      final List<ICommand> commands = selections
          .map((Selection s) => ReplaceCommand(
              Range(s.positionLineNumber, s.positionColumn,
                  s.positionLineNumber, s.positionColumn + 1),
              ''))
          .toList();
      return EditOperationResult(
        EditOperationType.TypingOther,
        commands,
        shouldPushStackElementBefore: true,
        shouldPushStackElementAfter: false,
      );
    }
    return null;
  }
}

/// 1:1: `class AutoClosingOpenCharTypeOperation`
class AutoClosingOpenCharTypeOperation {
  static EditOperationResult? getEdits(
      CursorConfiguration config,
      ITextModelForCommand model,
      List<Selection> selections,
      String ch,
      bool chIsAlreadyTyped,
      bool isDoingComposition) {
    if (!isDoingComposition) {
      final AutoClosePair? pair = getAutoClosingPair(
          config, model, selections, ch, chIsAlreadyTyped);
      if (pair != null) {
        return _runAutoClosingOpenCharType(
            model, selections, ch, chIsAlreadyTyped, pair);
      }
    }
    return null;
  }

  static EditOperationResult _runAutoClosingOpenCharType(
      ITextModelForCommand model,
      List<Selection> selections,
      String ch,
      bool chIsAlreadyTyped,
      AutoClosePair pair) {
    if (!chIsAlreadyTyped && pair.open.length > ch.length) {
      return typeAndAutoCloseWithUndoStop(
          model,
          selections.map((Selection s) => typeCommand(s, ch, false)).toList(),
          ch,
          pair.close);
    }
    final List<ICommand> commands = <ICommand>[];
    for (final Selection selection in selections) {
      commands.add(TypeWithAutoClosingCommand(
          selection, pair.open, !chIsAlreadyTyped, pair.close));
    }
    return EditOperationResult(
      EditOperationType.TypingOther,
      commands,
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: false,
    );
  }

  /// Executes `typeCommands` which type `ch`, then inserts `autoClosingPairClose` with an undo stop in between.
  static EditOperationResult typeAndAutoCloseWithUndoStop(
      ITextModelForCommand model,
      List<ICommand> typeCommands,
      String ch,
      String autoClosingPairClose) {
    final int expectedVersionId = (model as dynamic).getVersionId() + 1;
    return EditOperationResult(
      EditOperationType.TypingOther,
      typeCommands,
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: true,
      followUp: (List<Selection> selections) {
        final bool canAutoClose = (model as dynamic).getVersionId() ==
                expectedVersionId &&
            selections.length == typeCommands.length &&
            selections.every((Selection s) =>
                s.isEmpty() &&
                s.positionColumn > ch.length &&
                (model as dynamic).getValueInRange(Range(
                        s.positionLineNumber,
                        s.positionColumn - ch.length,
                        s.positionLineNumber,
                        s.positionColumn)) ==
                    ch);
        if (!canAutoClose) return null;
        return EditOperationResult(
          EditOperationType.TypingOther,
          selections
              .map((Selection s) => TypeWithAutoClosingCommand(
                  s, ch, false, autoClosingPairClose))
              .toList(),
          shouldPushStackElementBefore: false,
          shouldPushStackElementAfter: false,
        );
      },
    );
  }

  /// Returns the auto-closing pair whose opening ends with `ch`.
  static AutoClosePair? getAutoClosingPair(CursorConfiguration config,
      ITextModelForCommand model, List<Selection> selections, String ch,
      bool chIsAlreadyTyped) {
    for (final Selection s in selections) {
      if (!s.isEmpty()) return null;
    }
    final List<PairPosition> positions = selections.map((Selection s) {
      final Position position = s.getPosition();
      return chIsAlreadyTyped
          ? PairPosition(position.lineNumber, position.column - ch.length,
              position.column)
          : PairPosition(position.lineNumber, position.column, position.column);
    }).toList();
    final StandardAutoClosingPairConditional? pair = _findAutoClosingPairOpen(
        config,
        model,
        positions
            .map((PairPosition p) => Position(p.lineNumber, p.beforeColumn))
            .toList(),
        ch);
    if (pair == null) return null;

    late final String autoCloseConfig;
    late final bool Function(String ch) shouldAutoCloseBefore;
    bool shouldCheckBracketBalance = false;
    final bool chIsQuote = isQuote(ch);
    if (chIsQuote) {
      autoCloseConfig = config.autoClosingQuotes;
      shouldAutoCloseBefore = config.shouldAutoCloseBefore.quote;
    } else {
      final bool pairIsForComments = config.blockCommentStartToken != null &&
          pair.open.contains(config.blockCommentStartToken!);
      if (pairIsForComments) {
        autoCloseConfig = config.autoClosingComments;
        shouldAutoCloseBefore = config.shouldAutoCloseBefore.comment;
      } else {
        autoCloseConfig = config.autoClosingBrackets;
        shouldAutoCloseBefore = config.shouldAutoCloseBefore.bracket;
        shouldCheckBracketBalance = true;
      }
    }
    if (autoCloseConfig == 'never') return null;

    final StandardAutoClosingPairConditional? containedPair =
        _findContainedAutoClosingPair(config, pair);
    final String containedPairClose = containedPair?.close ?? '';
    bool isContainedPairPresent = true;

    for (final PairPosition position in positions) {
      final String lineText = model.getLineContent(position.lineNumber);
      final String lineBefore = lineText.substring(0, position.beforeColumn - 1);
      final String lineAfter = lineText.substring(position.afterColumn - 1);
      if (!lineAfter.startsWith(containedPairClose)) {
        isContainedPairPresent = false;
      }
      if (lineAfter.isNotEmpty) {
        final String characterAfter = lineAfter.substring(0, 1);
        final bool isBeforeCloseBrace = _isBeforeClosingBrace(config, lineAfter);
        if (!isBeforeCloseBrace && !shouldAutoCloseBefore(characterAfter)) {
          return null;
        }
      }
      if (shouldCheckBracketBalance &&
          autoCloseConfig != 'always' &&
          !chIsAlreadyTyped &&
          ((model as dynamic).bracketPairs).hasUnmatchedClosingBracketAfter(
              Position(position.lineNumber, position.beforeColumn), pair.open) as bool) {
        return null;
      }
      if (pair.open.length == 1 &&
          (ch == "'" || ch == '"') &&
          autoCloseConfig != 'always') {
        final classifier =
            getMapForWordSeparators(config.wordSeparators, <String>[]);
        if (lineBefore.isNotEmpty) {
          final int characterBefore = lineBefore.codeUnitAt(lineBefore.length - 1);
          if (classifier.get(characterBefore) == WordCharacterClass.Regular) {
            return null;
          }
        }
      }
      if (!(model.tokenization as dynamic)
          .isCheapToTokenize(position.lineNumber) as bool) {
        return null; // do not force tokenization
      }
      (model.tokenization as dynamic).forceTokenization(position.lineNumber);
      final Object lineTokens =
          (model.tokenization as dynamic).getLineTokens(position.lineNumber);
      final Object scopedLineTokens = createScopedLineTokens(
          lineTokens as dynamic, position.beforeColumn - 1);
      if (!pair.shouldAutoClose(
          scopedLineTokens as dynamic,
          position.beforeColumn -
              (scopedLineTokens as dynamic).firstCharOffset as int)) {
        return null;
      }
      final String? neutralCharacter = pair.findNeutralCharacter();
      if (neutralCharacter != null) {
        final int tokenType = (model.tokenization as dynamic)
            .getTokenTypeIfInsertingCharacter(
                position.lineNumber, position.beforeColumn, neutralCharacter) as int;
        if (!pair.isOK(tokenType)) return null;
      }
    }
    if (isContainedPairPresent) {
      return AutoClosePair(
          pair.open, pair.close.substring(0, pair.close.length - containedPairClose.length));
    }
    return AutoClosePair(pair.open, pair.close);
  }

  static StandardAutoClosingPairConditional? _findContainedAutoClosingPair(
      CursorConfiguration config, StandardAutoClosingPairConditional pair) {
    if (pair.open.length <= 1) return null;
    final String lastChar = pair.close.substring(pair.close.length - 1);
    final List<StandardAutoClosingPairConditional> candidates =
        config.autoClosingPairs.autoClosingPairsCloseByEnd[lastChar] ??
            <StandardAutoClosingPairConditional>[];
    StandardAutoClosingPairConditional? result;
    for (final StandardAutoClosingPairConditional c in candidates) {
      if (c.open != pair.open &&
          pair.open.contains(c.open) &&
          pair.close.endsWith(c.close)) {
        if (result == null || c.open.length > result.open.length) result = c;
      }
    }
    return result;
  }

  static StandardAutoClosingPairConditional? _findAutoClosingPairOpen(
      CursorConfiguration config,
      ITextModelForCommand model,
      List<Position> positions,
      String ch) {
    final List<StandardAutoClosingPairConditional>? candidates =
        config.autoClosingPairs.autoClosingPairsOpenByEnd[ch];
    if (candidates == null) return null;
    StandardAutoClosingPairConditional? result;
    for (final StandardAutoClosingPairConditional candidate in candidates) {
      if (result == null || candidate.open.length > result.open.length) {
        bool candidateIsMatch = true;
        for (final Position position in positions) {
          final String relevantText = (model as dynamic).getValueInRange(Range(
              position.lineNumber,
              position.column - candidate.open.length + 1,
              position.lineNumber,
              position.column)) as String;
          if (relevantText + ch != candidate.open) {
            candidateIsMatch = false;
            break;
          }
          if (candidate.beforeText != null) {
            final String prefix = (model as dynamic).getValueInRange(Range(
                position.lineNumber, 1, position.lineNumber, position.column)) as String;
            if (!candidate.shouldAutoCloseBefore(prefix + ch)) {
              candidateIsMatch = false;
              break;
            }
          }
        }
        if (candidateIsMatch) result = candidate;
      }
    }
    return result;
  }

  static bool _isBeforeClosingBrace(
      CursorConfiguration config, String lineAfter) {
    final String nextChar = lineAfter.substring(0, 1);
    final List<StandardAutoClosingPairConditional> potentialStartingBraces =
        config.autoClosingPairs.autoClosingPairsOpenByStart[nextChar] ??
            <StandardAutoClosingPairConditional>[];
    final List<StandardAutoClosingPairConditional> potentialClosingBraces =
        config.autoClosingPairs.autoClosingPairsCloseByStart[nextChar] ??
            <StandardAutoClosingPairConditional>[];
    final bool isBeforeStartingBrace =
        potentialStartingBraces.any((x) => lineAfter.startsWith(x.open));
    final bool isBeforeClosingBrace =
        potentialClosingBraces.any((x) => lineAfter.startsWith(x.close));
    return !isBeforeStartingBrace && isBeforeClosingBrace;
  }
}

class PairPosition {
  PairPosition(this.lineNumber, this.beforeColumn, this.afterColumn);
  final int lineNumber;
  final int beforeColumn;
  final int afterColumn;
}

/// 1:1: `class CompositionEndOvertypeOperation`
class CompositionEndOvertypeOperation {
  static EditOperationResult? getEdits(CursorConfiguration config,
      List<CompositionOutcome> compositions) {
    final bool isOvertypeMode = config.inputMode == 'overtype';
    if (!isOvertypeMode) return null;
    final List<ICommand> commands = compositions
        .map((CompositionOutcome c) =>
            ReplaceOvertypeCommandOnCompositionEnd(c.insertedTextRange))
        .toList();
    return EditOperationResult(
      EditOperationType.TypingOther,
      commands,
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: false,
    );
  }
}

/// 1:1: `class SurroundSelectionOperation`
class SurroundSelectionOperation {
  static EditOperationResult? getEdits(CursorConfiguration config,
      ITextModelForCommand model, List<Selection> selections, String ch,
      bool isDoingComposition) {
    if (!isDoingComposition &&
        _isSurroundSelectionType(config, model, selections, ch)) {
      return _runSurroundSelectionType(config, selections, ch);
    }
    return null;
  }

  static EditOperationResult _runSurroundSelectionType(
      CursorConfiguration config, List<Selection> selections, String ch) {
    final List<ICommand> commands = <ICommand>[];
    final String closeCharacter = config.surroundingPairs[ch]!;
    for (final Selection selection in selections) {
      commands.add(SurroundSelectionCommand(selection, ch, closeCharacter));
    }
    return EditOperationResult(
      EditOperationType.Other,
      commands,
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: true,
    );
  }

  static bool _isSurroundSelectionType(CursorConfiguration config,
      ITextModelForCommand model, List<Selection> selections, String ch) {
    if (!shouldSurroundChar(config, ch) ||
        !config.surroundingPairs.containsKey(ch)) {
      return false;
    }
    final bool isTypingAQuoteCharacter = isQuote(ch);
    for (final Selection selection in selections) {
      if (selection.isEmpty()) return false;
      bool selectionContainsOnlyWhitespace = true;
      for (int lineNumber = selection.startLineNumber;
          lineNumber <= selection.endLineNumber;
          lineNumber++) {
        final String lineText = model.getLineContent(lineNumber);
        final int startIndex = lineNumber == selection.startLineNumber
            ? selection.startColumn - 1
            : 0;
        final int endIndex = lineNumber == selection.endLineNumber
            ? selection.endColumn - 1
            : lineText.length;
        final String selectedText =
            lineText.substring(startIndex, endIndex);
        if (RegExp(r'[^ \t]').hasMatch(selectedText)) {
          selectionContainsOnlyWhitespace = false;
          break;
        }
      }
      if (selectionContainsOnlyWhitespace) return false;
      if (isTypingAQuoteCharacter &&
          selection.startLineNumber == selection.endLineNumber &&
          selection.startColumn + 1 == selection.endColumn) {
        final String selectionText = (model as dynamic).getValueInRange(selection) as String;
        if (isQuote(selectionText)) return false;
      }
    }
    return true;
  }
}

/// 1:1: `class InterceptorElectricCharOperation`
class InterceptorElectricCharOperation {
  static EditOperationResult? getEdits(
      int prevEditOperationType,
      CursorConfiguration config,
      ITextModelForCommand model,
      List<Selection> selections,
      String ch,
      bool isDoingComposition) {
    if (!isDoingComposition && _isTypeInterceptorElectricChar(config, model, selections)) {
      return _typeInterceptorElectricChar(
          prevEditOperationType, config, model, selections.first, ch);
    }
    return null;
  }

  static bool _isTypeInterceptorElectricChar(CursorConfiguration config,
      ITextModelForCommand model, List<Selection> selections) {
    return selections.length == 1 &&
        (model.tokenization as dynamic)
            .isCheapToTokenize(selections.first.getEndPosition().lineNumber) as bool;
  }

  static EditOperationResult? _typeInterceptorElectricChar(
      int prevEditOperationType,
      CursorConfiguration config,
      ITextModelForCommand model,
      Selection selection,
      String ch) {
    if (!config.electricChars.containsKey(ch) || !selection.isEmpty()) {
      return null;
    }
    final Position position = selection.getPosition();
    (model.tokenization as dynamic).forceTokenization(position.lineNumber);
    final Object lineTokens =
        (model.tokenization as dynamic).getLineTokens(position.lineNumber);
    IElectricAction? electricAction;
    try {
      electricAction = config.onElectricCharacter(
          ch, lineTokens as dynamic, position.column);
    } catch (e) {
      onUnexpectedError(e);
      return null;
    }
    if (electricAction == null) return null;
    if (electricAction.matchOpenBracket.isNotEmpty) {
      // 1:1: `(lineTokens.getLineContent() + ch).lastIndexOf(matchOpenBracket) + 1`
      final int matchColumn = ((lineTokens as dynamic).getLineContent().toString() +
              ch)
          .lastIndexOf(electricAction.matchOpenBracket) +
          1;
      final Object? match = ((model as dynamic).bracketPairs).findMatchingBracketUp(
          electricAction.matchOpenBracket,
          <String, int>{'lineNumber': position.lineNumber, 'column': matchColumn},
          500 /* at most 500ms */);
      if (match != null) {
        final int matchLineNumber = (match as dynamic).startLineNumber as int;
        if (matchLineNumber == position.lineNumber) {
          return null; // matched something on the same line => no change in indentation
        }
        final String matchLine = model.getLineContent(matchLineNumber);
        final String matchLineIndentation = strings.getLeadingWhitespace(matchLine);
        final String newIndentation =
            config.normalizeIndentationStr(matchLineIndentation);
        final String lineText = model.getLineContent(position.lineNumber);
        final int lineFirstNonBlankColumn =
            (model as dynamic).getLineFirstNonWhitespaceColumn(position.lineNumber) == 0
                ? position.column
                : (model as dynamic).getLineFirstNonWhitespaceColumn(position.lineNumber);
        final String prefix =
            lineText.substring(lineFirstNonBlankColumn - 1, position.column - 1);
        final String typeText = newIndentation + prefix + ch;
        final Range typeSelection =
            Range(position.lineNumber, 1, position.lineNumber, position.column);
        final ICommand command = ReplaceCommand(typeSelection, typeText);
        return EditOperationResult(
          getTypingOperation(typeText, prevEditOperationType),
          <ICommand>[command],
          shouldPushStackElementBefore: false,
          shouldPushStackElementAfter: true,
        );
      }
    }
    return null;
  }
}

/// 1:1: `class SimpleCharacterTypeOperation`
class SimpleCharacterTypeOperation {
  static EditOperationResult getEdits(CursorConfiguration config,
      int prevEditOperationType, List<Selection> selections, String ch,
      bool isDoingComposition) {
    final List<ICommand> commands = <ICommand>[];
    for (final Selection selection in selections) {
      if (config.inputMode == 'overtype' && !isDoingComposition) {
        commands.add(ReplaceOvertypeCommand(selection, ch));
      } else {
        commands.add(ReplaceCommand(selection, ch));
      }
    }
    final int opType = getTypingOperation(ch, prevEditOperationType);
    return EditOperationResult(
      opType,
      commands,
      shouldPushStackElementBefore:
          shouldPushStackElementBetween(prevEditOperationType, opType),
      shouldPushStackElementAfter: false,
    );
  }
}

/// 1:1: `class EnterOperation`
class EnterOperation {
  static EditOperationResult? getEdits(CursorConfiguration config,
      ITextModelForCommand model, List<Selection> selections, String ch,
      bool isDoingComposition) {
    if (!isDoingComposition && ch == '\n') {
      final List<ICommand> commands = <ICommand>[];
      for (final Selection selection in selections) {
        commands.add(_enter(config, model, false, selection));
      }
      return EditOperationResult(
        EditOperationType.TypingOther,
        commands,
        shouldPushStackElementBefore: true,
        shouldPushStackElementAfter: false,
      );
    }
    return null;
  }

  static ICommand _enter(CursorConfiguration config, ITextModelForCommand model,
      bool keepPosition, Range range) {
    if (config.autoIndent == EditorAutoIndentStrategy.none) {
      return typeCommand(range, '\n', keepPosition);
    }
    if (!(model.tokenization as dynamic)
            .isCheapToTokenize(range.getStartPosition().lineNumber) as bool ||
        config.autoIndent == EditorAutoIndentStrategy.keep) {
      final String lineText = model.getLineContent(range.startLineNumber);
      // JS `substring` clamps `end` to the string length; Dart throws instead.
      final String leadingWhitespace = strings.getLeadingWhitespace(lineText);
      final int leadingEnd = range.startColumn - 1;
      final String indentation = leadingWhitespace.substring(
          0, leadingEnd < leadingWhitespace.length
              ? leadingEnd
              : leadingWhitespace.length);
      return typeCommand(
          range, '\n' + config.normalizeIndentationStr(indentation), keepPosition);
    }
    final Object? r = getEnterAction(
        config.autoIndent,
        model as dynamic,
        range,
        config.languageConfigurationService);
    if (r != null) {
      final int indentAction = (r as dynamic).indentAction as int;
      final String appendText = (r as dynamic).appendText as String? ?? '';
      final String indentation = (r as dynamic).indentation as String;
      if (indentAction == IndentAction.None) {
        return typeCommand(
            range,
            '\n' + config.normalizeIndentationStr(indentation + appendText),
            keepPosition);
      } else if (indentAction == IndentAction.Indent) {
        return typeCommand(
            range,
            '\n' + config.normalizeIndentationStr(indentation + appendText),
            keepPosition);
      } else if (indentAction == IndentAction.IndentOutdent) {
        final String normalIndent = config.normalizeIndentationStr(indentation);
        final String increasedIndent =
            config.normalizeIndentationStr(indentation + appendText);
        final String typeText = '\n' + increasedIndent + '\n' + normalIndent;
        if (keepPosition) {
          return ReplaceCommandWithoutChangingPosition(range, typeText, true);
        }
        return ReplaceCommandWithOffsetCursorState(
            range, typeText, -1, increasedIndent.length - normalIndent.length, true);
      } else if (indentAction == IndentAction.Outdent) {
        final String actualIndentation = unshiftIndentFn(config, indentation);
        return typeCommand(
            range,
            '\n' + config.normalizeIndentationStr(actualIndentation + appendText),
            keepPosition);
      }
    }

    String lineText = model.getLineContent(range.startLineNumber);
    // JS `substring` clamps `end` to the string length; Dart throws instead.
    final String leadingWhitespace = strings.getLeadingWhitespace(lineText);
    final int leadingEnd = range.startColumn - 1;
    String indentation = leadingWhitespace.substring(
        0, leadingEnd < leadingWhitespace.length
            ? leadingEnd
            : leadingWhitespace.length);
    if (config.autoIndent >= EditorAutoIndentStrategy.full) {
      final Object? ir = getIndentForEnter(
          config.autoIndent,
          model as dynamic,
          range,
          _IndentConverter(config) as dynamic,
          config.languageConfigurationService);
      if (ir != null) {
        int oldEndViewColumn =
            config.visibleColumnFromColumn(model as dynamic, range.getEndPosition());
        final int oldEndColumn = range.endColumn;
        final String newLineContent = model.getLineContent(range.endLineNumber);
        final int firstNonWhitespace =
            strings.firstNonWhitespaceIndex(newLineContent);
        if (firstNonWhitespace >= 0) {
          final int ec = range.endColumn > firstNonWhitespace + 1
              ? range.endColumn
              : firstNonWhitespace + 1;
          range = range.setEndPosition(range.endLineNumber, ec);
        } else {
          range = range.setEndPosition(
              range.endLineNumber, model.getLineMaxColumn(range.endLineNumber));
        }
        final String afterEnter = (ir as dynamic).afterEnter as String;
        if (keepPosition) {
          return ReplaceCommandWithoutChangingPosition(
              range, '\n' + config.normalizeIndentationStr(afterEnter), true);
        }
        int offset = 0;
        if (oldEndColumn <= firstNonWhitespace + 1) {
          if (!config.insertSpaces) {
            oldEndViewColumn = (oldEndViewColumn / config.indentSize).ceil();
          }
          final int v = oldEndViewColumn + 1 -
                  config.normalizeIndentationStr(afterEnter).length -
                  1;
          offset = v > 0 ? 0 : v; // Math.min(..., 0)
        }
        return ReplaceCommandWithOffsetCursorState(
            range, '\n' + config.normalizeIndentationStr(afterEnter), 0, offset, true);
      }
    }
    return typeCommand(
        range, '\n' + config.normalizeIndentationStr(indentation), keepPosition);
  }

  static List<ICommand> lineInsertBefore(CursorConfiguration config,
      ITextModelForCommand? model, List<Selection>? selections) {
    if (model == null || selections == null) return <ICommand>[];
    final List<ICommand> commands = <ICommand>[];
    for (final Selection selection in selections) {
      int lineNumber = selection.positionLineNumber;
      if (lineNumber == 1) {
        commands.add(ReplaceCommandWithoutChangingPosition(
            Range(1, 1, 1, 1), '\n'));
      } else {
        lineNumber--;
        final int column = model.getLineMaxColumn(lineNumber);
        commands.add(_enter(
            config, model, false, Range(lineNumber, column, lineNumber, column)));
      }
    }
    return commands;
  }

  static List<ICommand> lineInsertAfter(CursorConfiguration config,
      ITextModelForCommand? model, List<Selection>? selections) {
    if (model == null || selections == null) return <ICommand>[];
    final List<ICommand> commands = <ICommand>[];
    for (final Selection selection in selections) {
      final int lineNumber = selection.positionLineNumber;
      final int column = model.getLineMaxColumn(lineNumber);
      commands.add(_enter(
          config, model, false, Range(lineNumber, column, lineNumber, column)));
    }
    return commands;
  }

  static List<ICommand> lineBreakInsert(CursorConfiguration config,
      ITextModelForCommand model, List<Selection> selections) =>
      selections
          .map((Selection s) => _enter(config, model, true, s))
          .toList();
}

class _IndentConverter implements IIndentConverter {
  _IndentConverter(this._config);
  final CursorConfiguration _config;
  @override
  String shiftIndent(String indentation) => shiftIndentFn(_config, indentation);
  @override
  String unshiftIndent(String indentation) =>
      unshiftIndentFn(_config, indentation);
  @override
  String normalizeIndentation(String indentation) =>
      _config.normalizeIndentationStr(indentation);
}

/// 1:1: `class PasteOperation`
class PasteOperation {
  static EditOperationResult getEdits(
      CursorConfiguration config,
      ICursorSimpleModel model,
      List<Selection> selections,
      String text,
      bool pasteOnNewLine,
      List<String> multicursorText, [
      bool isBlock = false]) {
    final bool distributeBlockToCursor =
        isBlock && config.multiCursorPaste == 'spread' && selections.length == 1;
    if (distributeBlockToCursor) {
      return _blockPaste(config, selections.first, text);
    }
    final List<String>? distributedPaste = _distributePasteToCursors(
        config, selections, text, pasteOnNewLine, multicursorText);
    if (distributedPaste != null) {
      final List<Selection> sorted =
          List<Selection>.from(selections)
            ..sort(Range.compareRangesUsingStarts);
      return _distributedPaste(config, model, sorted, distributedPaste);
    }
    return _simplePaste(config, model, selections, text, pasteOnNewLine);
  }

  static EditOperationResult _blockPaste(
      CursorConfiguration config, Selection selection, String text) {
    final List<String> lines = strings.splitLines(text);
    final bool shouldOvertypeOnPaste =
        config.overtypeOnPaste && config.inputMode == 'overtype';
    final ICommand command = ColumnSelectionPasteCommand(
        selection, lines, config.tabSize.toInt(), shouldOvertypeOnPaste);
    return EditOperationResult(
      EditOperationType.Other,
      <ICommand>[command],
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: true,
    );
  }

  static List<String>? _distributePasteToCursors(
      CursorConfiguration config,
      List<Selection> selections,
      String text,
      bool pasteOnNewLine,
      List<String> multicursorText) {
    if (selections.length == 1) return null;
    if (multicursorText.isNotEmpty &&
        multicursorText.length == selections.length) {
      return multicursorText;
    }
    if (pasteOnNewLine) return null;
    if (config.multiCursorPaste == 'spread') {
      if (text.isNotEmpty && text.codeUnitAt(text.length - 1) == CharCode.LineFeed) {
        text = text.substring(0, text.length - 1);
      }
      if (text.isNotEmpty &&
          text.codeUnitAt(text.length - 1) == CharCode.CarriageReturn) {
        text = text.substring(0, text.length - 1);
      }
      final List<String> lines = strings.splitLines(text);
      if (lines.length == selections.length) return lines;
    }
    return null;
  }

  static EditOperationResult _distributedPaste(CursorConfiguration config,
      ICursorSimpleModel model, List<Selection> selections, List<String> text) {
    final List<ICommand> commands = <ICommand>[];
    for (int i = 0; i < selections.length; i++) {
      final bool shouldOvertypeOnPaste =
          config.overtypeOnPaste && config.inputMode == 'overtype';
      if (shouldOvertypeOnPaste) {
        commands.add(ReplaceOvertypeCommand(selections[i], text[i]));
      } else {
        commands.add(ReplaceCommand(selections[i], text[i]));
      }
    }
    return EditOperationResult(
      EditOperationType.Other,
      commands,
      shouldPushStackElementBefore: true,
      shouldPushStackElementAfter: true,
    );
  }

  static EditOperationResult _simplePaste(CursorConfiguration config,
      ICursorSimpleModel model, List<Selection> selections, String text,
      bool pasteOnNewLine) {
    final List<ICommand> commands = <ICommand>[];
    for (int i = 0; i < selections.length; i++) {
      final Selection selection = selections[i];
      final Position position = selection.getPosition();
      bool effectivePasteOnNewLine = pasteOnNewLine;
      if (effectivePasteOnNewLine && !selection.isEmpty()) {
        effectivePasteOnNewLine = false;
      }
      if (effectivePasteOnNewLine &&
          text.indexOf('\n') != text.length - 1) {
        effectivePasteOnNewLine = false;
      }
      if (effectivePasteOnNewLine) {
        final Range typeSelection =
            Range(position.lineNumber, 1, position.lineNumber, 1);
        commands.add(ReplaceCommandThatPreservesSelection(
            typeSelection, text, selection, true));
      } else {
        final bool shouldOvertypeOnPaste =
            config.overtypeOnPaste && config.inputMode == 'overtype';
        if (shouldOvertypeOnPaste) {
          commands.add(ReplaceOvertypeCommand(selection, text));
        } else {
          commands.add(ReplaceCommand(selection, text));
        }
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

/// 1:1: `class CompositionOperation`
class CompositionOperation {
  static EditOperationResult getEdits(
      int prevEditOperationType,
      CursorConfiguration config,
      ITextModelForCommand model,
      List<Selection> selections,
      String text,
      int replacePrevCharCnt,
      int replaceNextCharCnt,
      int positionDelta) {
    final List<ICommand> commands = selections
        .map((Selection s) => _compositionType(
            model, s, text, replacePrevCharCnt, replaceNextCharCnt, positionDelta))
        .whereType<ICommand>()
        .toList();
    return EditOperationResult(
      EditOperationType.TypingOther,
      commands,
      shouldPushStackElementBefore: shouldPushStackElementBetween(
          prevEditOperationType, EditOperationType.TypingOther),
      shouldPushStackElementAfter: false,
    );
  }

  static ICommand? _compositionType(
      ITextModelForCommand model,
      Selection selection,
      String text,
      int replacePrevCharCnt,
      int replaceNextCharCnt,
      int positionDelta) {
    if (!selection.isEmpty()) {
      // looks like https://github.com/microsoft/vscode/issues/2773
      return null;
    }
    final Position pos = selection.getPosition();
    final int startColumn =
        pos.column - replacePrevCharCnt > 1 ? pos.column - replacePrevCharCnt : 1;
    final int maxCol = model.getLineMaxColumn(pos.lineNumber);
    final int endColumn =
        pos.column + replaceNextCharCnt < maxCol ? pos.column + replaceNextCharCnt : maxCol;
    final Range range =
        Range(pos.lineNumber, startColumn, pos.lineNumber, endColumn);
    return ReplaceCommandWithOffsetCursorState(
        range, text, 0, positionDelta);
  }
}

/// 1:1: `class TypeWithoutInterceptorsOperation`
class TypeWithoutInterceptorsOperation {
  static EditOperationResult getEdits(int prevEditOperationType,
      List<Selection> selections, String str) {
    final List<ICommand> commands = <ICommand>[];
    for (final Selection selection in selections) {
      commands.add(ReplaceCommand(selection, str));
    }
    final int opType = getTypingOperation(str, prevEditOperationType);
    return EditOperationResult(
      opType,
      commands,
      shouldPushStackElementBefore:
          shouldPushStackElementBetween(prevEditOperationType, opType),
      shouldPushStackElementAfter: false,
    );
  }
}

/// 1:1: `class TabOperation`
class TabOperation {
  static List<ICommand> getCommands(CursorConfiguration config,
      ITextModelForCommand model, List<Selection> selections) {
    final List<ICommand> commands = <ICommand>[];
    for (int i = 0; i < selections.length; i++) {
      final Selection selection = selections[i];
      if (selection.isEmpty()) {
        final String lineText = model.getLineContent(selection.startLineNumber);
        if (RegExp(r'^\s*$').hasMatch(lineText) &&
            (model.tokenization as dynamic)
                .isCheapToTokenize(selection.startLineNumber) as bool) {
          String goodIndent =
              _goodIndentForLine(config, model, selection.startLineNumber) ?? '\t';
          final String possibleTypeText =
              config.normalizeIndentationStr(goodIndent);
          if (!lineText.startsWith(possibleTypeText)) {
            commands.add(ReplaceCommand(
                Range(selection.startLineNumber, 1, selection.startLineNumber,
                    lineText.length + 1),
                possibleTypeText,
                true));
            continue;
          }
        }
        commands.add(_replaceJumpToNextIndent(config, model as dynamic, selection, true));
      } else {
        if (selection.startLineNumber == selection.endLineNumber) {
          final int lineMaxColumn =
              model.getLineMaxColumn(selection.startLineNumber);
          if (selection.startColumn != 1 || selection.endColumn != lineMaxColumn) {
            commands.add(
                _replaceJumpToNextIndent(config, model as dynamic, selection, false));
            continue;
          }
        }
        commands.add(ShiftCommand(
          selection,
          IShiftCommandOpts(
            isUnshift: false,
            tabSize: config.tabSize.toInt(),
            indentSize: config.indentSize.toInt(),
            insertSpaces: config.insertSpaces,
            useTabStops: config.useTabStops,
            autoIndent: config.autoIndent,
          ),
          config.languageConfigurationService,
        ));
      }
    }
    return commands;
  }

  static String? _goodIndentForLine(CursorConfiguration config,
      ITextModelForCommand model, int lineNumber) {
    Object? action; // IndentAction | EnterAction | null
    String indentation = '';
    final Object? expectedIndentAction = getInheritIndentForLine(
        config.autoIndent,
        model as dynamic,
        lineNumber,
        honorIntentialIndent: false,
        languageConfigurationService: config.languageConfigurationService);
    if (expectedIndentAction != null) {
      action = (expectedIndentAction as dynamic).action;
      indentation = (expectedIndentAction as dynamic).indentation as String;
    } else if (lineNumber > 1) {
      int lastLineNumber = lineNumber - 1;
      for (; lastLineNumber >= 1; lastLineNumber--) {
        final String lineText = model.getLineContent(lastLineNumber);
        if (strings.lastNonWhitespaceIndex(lineText) >= 0) break;
      }
      if (lastLineNumber < 1) return null; // no previous line with content
      final int maxColumn = model.getLineMaxColumn(lastLineNumber);
      final Object? expectedEnterAction = getEnterAction(
          config.autoIndent,
          model as dynamic,
          Range(lastLineNumber, maxColumn, lastLineNumber, maxColumn),
          config.languageConfigurationService);
      if (expectedEnterAction != null) {
        indentation = ((expectedEnterAction as dynamic).indentation as String) +
            ((expectedEnterAction as dynamic).appendText as String? ?? '');
      }
    }
    if (action != null) {
      if (action == IndentAction.Indent) {
        indentation = shiftIndentFn(config, indentation);
      }
      if (action == IndentAction.Outdent) {
        indentation = unshiftIndentFn(config, indentation);
      }
      indentation = config.normalizeIndentationStr(indentation);
    }
    if (indentation.isEmpty) return null;
    return indentation;
  }

  static ReplaceCommand _replaceJumpToNextIndent(CursorConfiguration config,
      ICursorSimpleModel model, Selection selection,
      bool insertsAutoWhitespace) {
    String typeText = '';
    final Position position = selection.getStartPosition();
    if (config.insertSpaces) {
      final int visibleColumnFromColumn =
          config.visibleColumnFromColumn(model as dynamic, position);
      final int indentSize = config.indentSize.toInt();
      final int spacesCnt = indentSize - (visibleColumnFromColumn % indentSize);
      typeText = ' ' * spacesCnt;
    } else {
      typeText = '\t';
    }
    return ReplaceCommand(selection, typeText, insertsAutoWhitespace);
  }
}

/// 1:1: `class BaseTypeWithAutoClosingCommand extends ReplaceCommandWithOffsetCursorState`
class BaseTypeWithAutoClosingCommand
    extends ReplaceCommandWithOffsetCursorState {
  BaseTypeWithAutoClosingCommand(
    Selection selection,
    String text,
    int lineNumberDeltaOffset,
    int columnDeltaOffset,
    this._openCharacter,
    this._closeCharacter,
  )   : closeCharacterRange = null,
        enclosingRange = null,
        super(selection, text, lineNumberDeltaOffset, columnDeltaOffset);

  final String _openCharacter;
  final String _closeCharacter;
  Range? closeCharacterRange;
  Range? enclosingRange;

  Selection computeCursorStateWithRange(
      ITextModelForCommand model, Range range, ICursorStateComputerData helper) {
    closeCharacterRange = Range(
        range.startLineNumber,
        range.endColumn - _closeCharacter.length,
        range.endLineNumber,
        range.endColumn);
    enclosingRange = Range(
        range.startLineNumber,
        range.endColumn - _openCharacter.length - _closeCharacter.length,
        range.endLineNumber,
        range.endColumn);
    return super.computeCursorState(model, helper);
  }
}

/// 1:1: `class TypeWithAutoClosingCommand`
class TypeWithAutoClosingCommand extends BaseTypeWithAutoClosingCommand {
  TypeWithAutoClosingCommand(Selection selection, String openCharacter,
      bool insertOpenCharacter, String closeCharacter)
      : super(
            selection,
            (insertOpenCharacter ? openCharacter : '') + closeCharacter,
            0,
            -closeCharacter.length,
            openCharacter,
            closeCharacter);

  @override
  Selection computeCursorState(
      ITextModelForCommand model, ICursorStateComputerData helper) {
    final List<Object?> inverseEditOperations = helper.getInverseEditOperations();
    final Range range = (inverseEditOperations.first as dynamic).range as Range;
    return computeCursorStateWithRange(model, range, helper);
  }
}

/// 1:1: `class TypeWithIndentationAndAutoClosingCommand`
class TypeWithIndentationAndAutoClosingCommand
    extends BaseTypeWithAutoClosingCommand {
  TypeWithIndentationAndAutoClosingCommand(
      this._autoIndentationEdit,
      Selection selection,
      String openCharacter,
      String closeCharacter)
      : _autoClosingEdit = EditEntry(selection, openCharacter + closeCharacter),
        super(
            selection,
            openCharacter + closeCharacter,
            0,
            openCharacter.length,
            openCharacter,
            closeCharacter);

  final EditEntry _autoIndentationEdit;
  final EditEntry _autoClosingEdit;

  @override
  void getEditOperations(
      ITextModelForCommand model, IEditOperationBuilder builder) {
    builder.addTrackedEditOperation(
        _autoIndentationEdit.range, _autoIndentationEdit.text);
    builder.addTrackedEditOperation(
        _autoClosingEdit.range, _autoClosingEdit.text);
  }

  @override
  Selection computeCursorState(
      ITextModelForCommand model, ICursorStateComputerData helper) {
    final List<Object?> inverseEditOperations = helper.getInverseEditOperations();
    if (inverseEditOperations.length != 2) {
      throw StateError('There should be two inverse edit operations!');
    }
    final Range range1 = (inverseEditOperations[0] as dynamic).range as Range;
    final Range range2 = (inverseEditOperations[1] as dynamic).range as Range;
    final Range range = range1.plusRange(range2);
    return computeCursorStateWithRange(model, range, helper);
  }
}

// ---------------------------------------------------------------------------
// Free functions
// ---------------------------------------------------------------------------

/// 1:1: `getTypingOperation`
int getTypingOperation(String typedText, int previousTypingOperation) {
  if (typedText == ' ') {
    return previousTypingOperation == EditOperationType.TypingFirstSpace ||
            previousTypingOperation == EditOperationType.TypingConsecutiveSpace
        ? EditOperationType.TypingConsecutiveSpace
        : EditOperationType.TypingFirstSpace;
  }
  return EditOperationType.TypingOther;
}

/// 1:1: `shouldPushStackElementBetween`
bool shouldPushStackElementBetween(
    int previousTypingOperation, int typingOperation) {
  if (isTypingOperation(previousTypingOperation) &&
      !isTypingOperation(typingOperation)) {
    return true; // always set an undo stop before non-type operations
  }
  if (previousTypingOperation == EditOperationType.TypingFirstSpace) {
    return false;
  }
  return normalizeOperationType(previousTypingOperation) !=
      normalizeOperationType(typingOperation);
}

/// 1:1: `normalizeOperationType`
Object normalizeOperationType(int type) =>
    type == EditOperationType.TypingConsecutiveSpace ||
            type == EditOperationType.TypingFirstSpace
        ? 'space'
        : type;

/// 1:1: `isTypingOperation`
bool isTypingOperation(int type) =>
    type == EditOperationType.TypingOther ||
    type == EditOperationType.TypingFirstSpace ||
    type == EditOperationType.TypingConsecutiveSpace;

/// 1:1: `isAutoClosingOvertype`
bool isAutoClosingOvertype(
    CursorConfiguration config,
    ITextModelForCommand model,
    List<Selection> selections,
    List<Range> autoClosedCharacters,
    String ch) {
  if (config.autoClosingOvertype == 'never') return false;
  if (!config.autoClosingPairs.autoClosingPairsCloseSingleChar.containsKey(ch)) {
    return false;
  }
  for (final Selection selection in selections) {
    if (!selection.isEmpty()) return false;
    final Position position = selection.getPosition();
    final String lineText = model.getLineContent(position.lineNumber);
    final String afterCharacter =
        position.column - 1 < lineText.length ? lineText.substring(position.column - 1, position.column) : '';
    if (afterCharacter != ch) return false;
    final bool chIsQuote = isQuote(ch);
    final int beforeCharacter = position.column > 2
        ? lineText.codeUnitAt(position.column - 2)
        : CharCode.Null;
    if (beforeCharacter == CharCode.Backslash && chIsQuote) return false;
    if (config.autoClosingOvertype == 'auto') {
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

/// 1:1: `typeCommand`
ICommand typeCommand(Range range, String text, bool keepPosition) {
  if (keepPosition) {
    return ReplaceCommandWithoutChangingPosition(range, text, true);
  }
  return ReplaceCommand(range, text, true);
}

/// 1:1: `shiftIndent`
String shiftIndentFn(CursorConfiguration config, String indentation, [int? count]) {
  final int effectiveCount = count ?? 1;
  return ShiftCommand.shiftIndent(
      indentation,
      indentation.length + effectiveCount,
      config.tabSize.toInt(),
      config.indentSize.toInt(),
      config.insertSpaces);
}

/// 1:1: `unshiftIndent`
String unshiftIndentFn(
    CursorConfiguration config, String indentation, [int? count]) {
  final int effectiveCount = count ?? 1;
  return ShiftCommand.unshiftIndent(
      indentation,
      indentation.length + effectiveCount,
      config.tabSize.toInt(),
      config.indentSize.toInt(),
      config.insertSpaces);
}

/// 1:1: `shouldSurroundChar`
bool shouldSurroundChar(CursorConfiguration config, String ch) {
  if (isQuote(ch)) {
    return config.autoSurround == 'quotes' ||
        config.autoSurround == 'languageDefined';
  }
  return config.autoSurround == 'brackets' ||
      config.autoSurround == 'languageDefined';
}
