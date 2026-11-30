// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/lines_operations/browser/
// moveLinesCommand.ts @bfbf12b (423 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - Erased `ITextModel` / `IEditOperationBuilder` / `ICursorStateComputerData`
//     / `ILanguageConfigurationService` are local structural contracts.
//   - `createVirtualModel` returns a local `IVirtualModel` implementation.
// ---------------------------------------------------------------------------

import '../../../../base/common/strings.dart' as strings;
import '../../../common/commands/shift_command.dart' show ShiftCommand;
import '../../../common/config/editor_options.dart' show EditorAutoIndentStrategy;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/languages/auto_indent.dart'
    show
    IIndentConverter,
    ITextModelForAutoIndent,
    IVirtualModel,
    getGoodIndentForLine,
    getIndentMetadata;
import '../../../common/languages/enter_action.dart' show getEnterAction;
import '../../../common/languages/language_configuration.dart'
    show CompleteEnterAction, IndentAction;
import '../../../common/languages/language_configuration_registry.dart'
    show ILanguageConfigurationServiceForRegistry;
import '../../../common/languages/supports/indent_rules.dart' show IndentConsts;
import '../../../common/model.dart' show TextModelResolvedOptions;
import '../../indentation/common/indent_utils.dart'
    as indentUtils;

/// Minimal `ITextModel` surface used here (erased in model.dart).
abstract class ITextModelForMoveLines implements ITextModelForAutoIndent {
  int getLineCount();
  String getLineContent(int lineNumber);
  int getLineMaxColumn(int lineNumber);
  TextModelResolvedOptions getOptions();
  Object get tokenization;
  String getLanguageId();
  String getLanguageIdAtPosition(int lineNumber, int column);
}

/// Minimal `IEditOperationBuilder` surface used here.
abstract class IEditOperationBuilderForMoveLines {
  void addEditOperation(IRange range, String? text);
  String trackSelection(Selection selection);
}

/// Minimal `ICursorStateComputerData` surface used here.
abstract class ICursorStateComputerDataForMoveLines {
  Selection getTrackedSelection(String id);
}

/// 1:1: `export class MoveLinesCommand`
class MoveLinesCommand {
  MoveLinesCommand(
    this._selection,
    this._isMovingDown,
    this._autoIndent,
    this._languageConfigurationService,
  )   : _selectionId = null,
        _moveEndLineSelectionShrink = false;

  final Selection _selection;
  final bool _isMovingDown;
  final int _autoIndent;
  final ILanguageConfigurationServiceForRegistry _languageConfigurationService;

  String? _selectionId;
  bool? _moveEndPositionDown;
  bool _moveEndLineSelectionShrink;

  IVirtualModel createVirtualModel(
    ITextModelForMoveLines model,
    int Function(int) lineNumberMapper, [
    String? Function(int)? contentOverride,
  ]) {
    return _VirtualModel(
      tokenization: _VirtualTokenization(
        model: model,
        lineNumberMapper: lineNumberMapper,
      ),
      getLineContent: (int lineNumber) {
        final String? customContent = contentOverride?.call(lineNumber);
        if (customContent != null) {
          return customContent;
        }
        return model.getLineContent(lineNumberMapper(lineNumber));
      },
      getLineMaxColumn: (int lineNumber) =>
          model.getLineMaxColumn(lineNumberMapper(lineNumber)),
      getLanguageId: () => model.getLanguageId(),
      getLanguageIdAtPosition: (int lineNumber, int column) =>
          model.getLanguageIdAtPosition(lineNumber, column),
    );
  }

  void getEditOperations(Object model, Object builder) {
    final ITextModelForMoveLines m = model as ITextModelForMoveLines;
    final IEditOperationBuilderForMoveLines b =
        builder as IEditOperationBuilderForMoveLines;
    final int modelLineCount = m.getLineCount();

    if (_isMovingDown && _selection.endLineNumber == modelLineCount) {
      _selectionId = b.trackSelection(_selection);
      return;
    }
    if (!_isMovingDown && _selection.startLineNumber == 1) {
      _selectionId = b.trackSelection(_selection);
      return;
    }

    _moveEndPositionDown = false;
    Selection s = _selection;

    if (s.startLineNumber < s.endLineNumber && s.endColumn == 1) {
      _moveEndPositionDown = true;
      s = s.setEndPosition(
          s.endLineNumber - 1, m.getLineMaxColumn(s.endLineNumber - 1));
    }

    final TextModelResolvedOptions options = m.getOptions();
    final int tabSize = options.tabSize.toInt();
    final int indentSize = options.indentSize.toInt();
    final bool insertSpaces = options.insertSpaces;
    final IIndentConverter indentConverter =
        buildIndentConverter(tabSize, indentSize, insertSpaces);

    if (s.startLineNumber == s.endLineNumber &&
        m.getLineMaxColumn(s.startLineNumber) == 1) {
      // Current line is empty
      final int lineNumber = s.startLineNumber;
      final int otherLineNumber =
          (_isMovingDown ? lineNumber + 1 : lineNumber - 1);

      if (m.getLineMaxColumn(otherLineNumber) == 1) {
        // Other line number is empty too, so no editing is needed
        // Add a no-op to force running by the model
        b.addEditOperation(Range(1, 1, 1, 1), null);
      } else {
        // Type content from other line number on line number
        b.addEditOperation(
            Range(lineNumber, 1, lineNumber, 1),
            m.getLineContent(otherLineNumber));

        // Remove content from other line number
        b.addEditOperation(
            Range(otherLineNumber, 1, otherLineNumber,
                m.getLineMaxColumn(otherLineNumber)),
            null);
      }
      // Track selection at the other line number
      s = Selection(otherLineNumber, 1, otherLineNumber, 1);
    } else {
      late final int movingLineNumber;
      late final String movingLineText;

      if (_isMovingDown) {
        movingLineNumber = s.endLineNumber + 1;
        movingLineText = m.getLineContent(movingLineNumber);
        // Delete line that needs to be moved
        b.addEditOperation(
            Range(movingLineNumber - 1, m.getLineMaxColumn(movingLineNumber - 1),
                movingLineNumber, m.getLineMaxColumn(movingLineNumber)),
            null);

        String insertingText = movingLineText;

        if (shouldAutoIndent(m, s)) {
          final int? movingLineMatchResult = matchEnterRule(
              m, indentConverter, tabSize, movingLineNumber, s.startLineNumber - 1);
          // if s.startLineNumber - 1 matches onEnter rule, we still honor that.
          if (movingLineMatchResult != null) {
            final String oldIndentation =
                strings.getLeadingWhitespace(m.getLineContent(movingLineNumber));
            final int newSpaceCnt = movingLineMatchResult +
                indentUtils.getSpaceCnt(oldIndentation, tabSize);
            final String newIndentation =
                indentUtils.generateIndent(newSpaceCnt, tabSize, insertSpaces);
            insertingText = newIndentation + trimStart(movingLineText);
          } else {
            // no enter rule matches, let's check indentation rules then.
            final IVirtualModel virtualModel = createVirtualModel(
              m,
              (int lineNumber) =>
                  lineNumber == s.startLineNumber ? movingLineNumber : lineNumber,
            );
            final String? indentOfMovingLine = getGoodIndentForLine(
              _autoIndent,
              virtualModel,
              m.getLanguageIdAtPosition(movingLineNumber, 1),
              s.startLineNumber,
              indentConverter,
              _languageConfigurationService,
            );
            if (indentOfMovingLine != null) {
              final String oldIndentation =
                  strings.getLeadingWhitespace(m.getLineContent(movingLineNumber));
              final int newSpaceCnt =
                  indentUtils.getSpaceCnt(indentOfMovingLine, tabSize);
              final int oldSpaceCnt =
                  indentUtils.getSpaceCnt(oldIndentation, tabSize);
              if (newSpaceCnt != oldSpaceCnt) {
                final String newIndentation =
                    indentUtils.generateIndent(newSpaceCnt, tabSize, insertSpaces);
                insertingText = newIndentation + trimStart(movingLineText);
              }
            }
          }

          // add edit operations for moving line first to make sure it's
          // executed after we make indentation change to s.startLineNumber
          b.addEditOperation(
              Range(s.startLineNumber, 1, s.startLineNumber, 1),
              insertingText + '\n');

          final int? ret = matchEnterRuleMovingDown(
              m, indentConverter, tabSize, s.startLineNumber, movingLineNumber,
              insertingText);

          // check if the line being moved before matches onEnter rules, if so
          // let's adjust the indentation by onEnter rules.
          if (ret != null) {
            if (ret != 0) {
              getIndentEditsOfMovingBlock(
                  m, b, s, tabSize, insertSpaces, ret);
            }
          } else {
            // it doesn't match onEnter rules, let's check indentation rules then.
            final IVirtualModel virtualModel = createVirtualModel(
              m,
              (int lineNumber) {
                if (lineNumber == s.startLineNumber) {
                  return movingLineNumber;
                } else if (lineNumber >= s.startLineNumber + 1 &&
                    lineNumber <= s.endLineNumber + 1) {
                  return lineNumber - 1;
                } else {
                  return lineNumber;
                }
              },
              (int lineNumber) => lineNumber == s.startLineNumber
                  ? insertingText
                  : null,
            );

            final String? newIndentationOfMovingBlock = getGoodIndentForLine(
              _autoIndent,
              virtualModel,
              m.getLanguageIdAtPosition(movingLineNumber, 1),
              s.startLineNumber + 1,
              indentConverter,
              _languageConfigurationService,
            );

            if (newIndentationOfMovingBlock != null) {
              final String oldIndentation =
                  strings.getLeadingWhitespace(m.getLineContent(s.startLineNumber));
              final int newSpaceCnt =
                  indentUtils.getSpaceCnt(newIndentationOfMovingBlock, tabSize);
              final int oldSpaceCnt =
                  indentUtils.getSpaceCnt(oldIndentation, tabSize);
              if (newSpaceCnt != oldSpaceCnt) {
                final int spaceCntOffset = newSpaceCnt - oldSpaceCnt;

                getIndentEditsOfMovingBlock(
                    m, b, s, tabSize, insertSpaces, spaceCntOffset);
              }
            }
          }
        } else {
          // Insert line that needs to be moved before
          b.addEditOperation(
              Range(s.startLineNumber, 1, s.startLineNumber, 1),
              insertingText + '\n');
        }
      } else {
        movingLineNumber = s.startLineNumber - 1;
        movingLineText = m.getLineContent(movingLineNumber);

        // Delete line that needs to be moved
        b.addEditOperation(
            Range(movingLineNumber, 1, movingLineNumber + 1, 1), null);

        // Insert line that needs to be moved after
        b.addEditOperation(
            Range(
                s.endLineNumber,
                m.getLineMaxColumn(s.endLineNumber),
                s.endLineNumber,
                m.getLineMaxColumn(s.endLineNumber)),
            '\n' + movingLineText);

        if (shouldAutoIndent(m, s)) {
          final IVirtualModel virtualModel = createVirtualModel(
            m,
            (int lineNumber) => lineNumber == movingLineNumber
                ? s.startLineNumber
                : lineNumber,
          );

          final int? ret = matchEnterRule(
              m, indentConverter, tabSize, s.startLineNumber, s.startLineNumber - 2);
          // check if s.startLineNumber - 2 matches onEnter rules, if so adjust
          // the moving block by onEnter rules.
          if (ret != null) {
            if (ret != 0) {
              getIndentEditsOfMovingBlock(
                  m, b, s, tabSize, insertSpaces, ret);
            }
          } else {
            // it doesn't match any onEnter rule, let's check indentation rules then.
            final String? indentOfFirstLine = getGoodIndentForLine(
              _autoIndent,
              virtualModel,
              m.getLanguageIdAtPosition(s.startLineNumber, 1),
              movingLineNumber,
              indentConverter,
              _languageConfigurationService,
            );
            if (indentOfFirstLine != null) {
              // adjust the indentation of the moving block
              final String oldIndent =
                  strings.getLeadingWhitespace(m.getLineContent(s.startLineNumber));
              final int newSpaceCnt =
                  indentUtils.getSpaceCnt(indentOfFirstLine, tabSize);
              final int oldSpaceCnt = indentUtils.getSpaceCnt(oldIndent, tabSize);
              if (newSpaceCnt != oldSpaceCnt) {
                final int spaceCntOffset = newSpaceCnt - oldSpaceCnt;

                getIndentEditsOfMovingBlock(
                    m, b, s, tabSize, insertSpaces, spaceCntOffset);
              }
            }
          }
        }
      }
    }

    _selectionId = b.trackSelection(s);
  }

  IIndentConverter buildIndentConverter(
      int tabSize, int indentSize, bool insertSpaces) {
    return _IndentConverter(
      shiftIndent: (String indentation) => ShiftCommand.shiftIndent(
          indentation, indentation.length + 1, tabSize, indentSize, insertSpaces),
      unshiftIndent: (String indentation) => ShiftCommand.unshiftIndent(
          indentation, indentation.length + 1, tabSize, indentSize, insertSpaces),
    );
  }

  int? parseEnterResult(
    ITextModelForMoveLines model,
    IIndentConverter indentConverter,
    int tabSize,
    int line,
    CompleteEnterAction? enter,
  ) {
    if (enter != null) {
      String enterPrefix = enter.indentation;

      if (enter.indentAction == IndentAction.None) {
        enterPrefix = enter.indentation + enter.appendText;
      } else if (enter.indentAction == IndentAction.Indent) {
        enterPrefix = enter.indentation + enter.appendText;
      } else if (enter.indentAction == IndentAction.IndentOutdent) {
        enterPrefix = enter.indentation;
      } else if (enter.indentAction == IndentAction.Outdent) {
        enterPrefix =
            indentConverter.unshiftIndent(enter.indentation) + enter.appendText;
      }
      final String movingLineText = model.getLineContent(line);
      if (trimStart(movingLineText).indexOf(trimStart(enterPrefix)) >= 0) {
        final String oldIndentation =
            strings.getLeadingWhitespace(model.getLineContent(line));
        String newIndentation = strings.getLeadingWhitespace(enterPrefix);
        final int? indentMetadataOfMovingLine =
            getIndentMetadata(model, line, _languageConfigurationService);
        if (indentMetadataOfMovingLine != null &&
            (indentMetadataOfMovingLine & IndentConsts.DECREASE_MASK) != 0) {
          newIndentation = indentConverter.unshiftIndent(newIndentation);
        }
        final int newSpaceCnt =
            indentUtils.getSpaceCnt(newIndentation, tabSize);
        final int oldSpaceCnt =
            indentUtils.getSpaceCnt(oldIndentation, tabSize);
        return newSpaceCnt - oldSpaceCnt;
      }
    }

    return null;
  }

  /// @param line the line moving down
  /// @param futureAboveLineNumber the line which will be at the `line` position
  int? matchEnterRuleMovingDown(
    ITextModelForMoveLines model,
    IIndentConverter indentConverter,
    int tabSize,
    int line,
    int futureAboveLineNumber,
    String futureAboveLineText,
  ) {
    if (strings.lastNonWhitespaceIndex(futureAboveLineText) >= 0) {
      // break
      final int maxColumn = model.getLineMaxColumn(futureAboveLineNumber);
      final CompleteEnterAction? enter = getEnterAction(
        _autoIndent,
        model as dynamic,
        Range(futureAboveLineNumber, maxColumn, futureAboveLineNumber, maxColumn),
        _languageConfigurationService,
      ) as CompleteEnterAction?;
      return parseEnterResult(
          model, indentConverter, tabSize, line, enter);
    } else {
      // go upwards, starting from `line - 1`
      int validPrecedingLine = line - 1;
      while (validPrecedingLine >= 1) {
        final String lineContent = model.getLineContent(validPrecedingLine);
        final int nonWhitespaceIdx =
            strings.lastNonWhitespaceIndex(lineContent);

        if (nonWhitespaceIdx >= 0) {
          break;
        }

        validPrecedingLine--;
      }

      if (validPrecedingLine < 1 || line > model.getLineCount()) {
        return null;
      }

      final int maxColumn = model.getLineMaxColumn(validPrecedingLine);
      final CompleteEnterAction? enter = getEnterAction(
        _autoIndent,
        model as dynamic,
        Range(validPrecedingLine, maxColumn, validPrecedingLine, maxColumn),
        _languageConfigurationService,
      ) as CompleteEnterAction?;
      return parseEnterResult(
          model, indentConverter, tabSize, line, enter);
    }
  }

  int? matchEnterRule(
    ITextModelForMoveLines model,
    IIndentConverter indentConverter,
    int tabSize,
    int line,
    int oneLineAbove, [
    String? previousLineText,
  ]) {
    int validPrecedingLine = oneLineAbove;
    while (validPrecedingLine >= 1) {
      // ship empty lines as empty lines just inherit indentation
      late final String lineContent;
      if (validPrecedingLine == oneLineAbove && previousLineText != null) {
        lineContent = previousLineText;
      } else {
        lineContent = model.getLineContent(validPrecedingLine);
      }

      final int nonWhitespaceIdx = strings.lastNonWhitespaceIndex(lineContent);
      if (nonWhitespaceIdx >= 0) {
        break;
      }
      validPrecedingLine--;
    }

    if (validPrecedingLine < 1 || line > model.getLineCount()) {
      return null;
    }

    final int maxColumn = model.getLineMaxColumn(validPrecedingLine);
    final CompleteEnterAction? enter = getEnterAction(
      _autoIndent,
      model as dynamic,
      Range(validPrecedingLine, maxColumn, validPrecedingLine, maxColumn),
      _languageConfigurationService,
    ) as CompleteEnterAction?;
    return parseEnterResult(model, indentConverter, tabSize, line, enter);
  }

  String trimStart(String str) => str.replaceFirst(RegExp(r'^\s+'), '');

  bool shouldAutoIndent(ITextModelForMoveLines model, Selection selection) {
    if (_autoIndent < EditorAutoIndentStrategy.Full) {
      return false;
    }
    // if it's not easy to tokenize, we stop auto indent.
    if (!(model.tokenization as dynamic)
        .isCheapToTokenize(selection.startLineNumber) as bool) {
      return false;
    }
    final String languageAtSelectionStart = model.getLanguageIdAtPosition(
        selection.startLineNumber, 1);
    final String languageAtSelectionEnd =
        model.getLanguageIdAtPosition(selection.endLineNumber, 1);

    if (languageAtSelectionStart != languageAtSelectionEnd) {
      return false;
    }

    if ((_languageConfigurationService
            .getLanguageConfiguration(languageAtSelectionStart) as dynamic)
        .indentRulesSupport == null) {
      return false;
    }

    return true;
  }

  void getIndentEditsOfMovingBlock(
    ITextModelForMoveLines model,
    IEditOperationBuilderForMoveLines builder,
    Selection s,
    int tabSize,
    bool insertSpaces,
    int offset,
  ) {
    for (int i = s.startLineNumber; i <= s.endLineNumber; i++) {
      final String lineContent = model.getLineContent(i);
      final String originalIndent = strings.getLeadingWhitespace(lineContent);
      final int originalSpacesCnt =
          indentUtils.getSpaceCnt(originalIndent, tabSize);
      final int newSpacesCnt = originalSpacesCnt + offset;
      final String newIndent =
          indentUtils.generateIndent(newSpacesCnt, tabSize, insertSpaces);

      if (newIndent != originalIndent) {
        builder.addEditOperation(
            Range(i, 1, i, originalIndent.length + 1), newIndent);

        if (i == s.endLineNumber &&
            s.endColumn <= originalIndent.length + 1 &&
            newIndent.isEmpty) {
          // as users select part of the original indent white spaces
          // when we adjust the indentation of endLine, we should adjust the
          // cursor position as well.
          _moveEndLineSelectionShrink = true;
        }
      }
    }
  }

  Selection computeCursorState(Object model, Object helper) {
    Selection result = (helper as ICursorStateComputerDataForMoveLines)
        .getTrackedSelection(_selectionId!);

    if (_moveEndPositionDown == true) {
      result = result.setEndPosition(result.endLineNumber + 1, 1);
    }

    if (_moveEndLineSelectionShrink &&
        result.startLineNumber < result.endLineNumber) {
      result = result.setEndPosition(result.endLineNumber, 2);
    }

    return result;
  }
}

class _IndentConverter implements IIndentConverter {
  _IndentConverter({required String Function(String) shiftIndent,
      required String Function(String) unshiftIndent})
      : _shiftIndent = shiftIndent,
        _unshiftIndent = unshiftIndent;

  final String Function(String indentation) _shiftIndent;
  final String Function(String indentation) _unshiftIndent;

  @override
  String shiftIndent(String indentation) => _shiftIndent(indentation);

  @override
  String unshiftIndent(String indentation) => _unshiftIndent(indentation);

  @override
  String normalizeIndentation(String indentation) => indentation;
}

class _VirtualTokenization {
  _VirtualTokenization({
    required this.model,
    required this.lineNumberMapper,
  });

  final ITextModelForMoveLines model;
  final int Function(int) lineNumberMapper;

  Object getLineTokens(int lineNumber) =>
      (model.tokenization as dynamic).getLineTokens(lineNumberMapper(lineNumber));

  String getLanguageId() => model.getLanguageId();

  String getLanguageIdAtPosition(int lineNumber, int column) =>
      model.getLanguageIdAtPosition(lineNumber, column);
}

class _VirtualModel implements IVirtualModel {
  _VirtualModel({
    required dynamic tokenization,
    required String Function(int) getLineContent,
    required int Function(int) getLineMaxColumn,
    required String Function() getLanguageId,
    required String Function(int, int) getLanguageIdAtPosition,
  })  : _tokenization = tokenization,
        _getLineContent = getLineContent,
        _getLineMaxColumn = getLineMaxColumn,
        _getLanguageId = getLanguageId,
        _getLanguageIdAtPosition = getLanguageIdAtPosition;

  final dynamic _tokenization;
  final String Function(int) _getLineContent;
  final int Function(int) _getLineMaxColumn;
  final String Function() _getLanguageId;
  final String Function(int, int) _getLanguageIdAtPosition;

  @override
  dynamic get tokenization => _tokenization;

  @override
  String getLineContent(int lineNumber) => _getLineContent(lineNumber);

  @override
  int getLineMaxColumn(int lineNumber) => _getLineMaxColumn(lineNumber);

  @override
  String getLanguageId() => _getLanguageId();

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) =>
      _getLanguageIdAtPosition(lineNumber, column);
}
