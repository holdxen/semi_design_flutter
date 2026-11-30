// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/indentation/common/indentation.ts
// @bfbf12b (115 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - `ITextModel` (erased) is a local structural contract; `tokenization` is
//     read via `as dynamic` (mirrors the source's structural typing).
// ---------------------------------------------------------------------------

import '../../../../base/common/strings.dart' as strings;
import '../../../common/commands/shift_command.dart' show ShiftCommand;
import '../../../common/core/edit_operation.dart'
    show EditOperation, ISingleEditOperation;
import '../../../common/core/misc/indentation.dart' show normalizeIndentation;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/encoded_token_attributes.dart' show StandardTokenType;
import '../../../common/languages/language_configuration_registry.dart'
    show ILanguageConfigurationServiceForRegistry;
import '../../../common/languages/supports/indentation_line_processor.dart'
    show ProcessedIndentRulesSupport;
import '../../../common/model.dart' show TextModelResolvedOptions;

/// Minimal `ITextModel` surface used here (erased in model.dart).
abstract class ITextModelForIndentation {
  int getLineCount();
  int getLineMaxColumn(int lineNumber);
  String getLanguageId();
  String getLineContent(int lineNumber);
  TextModelResolvedOptions getOptions();
  Object get tokenization;
}

/// 1:1: `export function getReindentEditOperations`
List<ISingleEditOperation> getReindentEditOperations(
  ITextModelForIndentation model,
  ILanguageConfigurationServiceForRegistry languageConfigurationService,
  int startLineNumber,
  int endLineNumber,
) {
  if (model.getLineCount() == 1 && model.getLineMaxColumn(1) == 1) {
    // Model is empty
    return <ISingleEditOperation>[];
  }

  final Object? indentationRulesSupport = languageConfigurationService
      .getLanguageConfiguration(model.getLanguageId())
      .indentRulesSupport;
  if (indentationRulesSupport == null) {
    return <ISingleEditOperation>[];
  }

  final ProcessedIndentRulesSupport processedIndentRulesSupport =
      ProcessedIndentRulesSupport(
          model as dynamic, indentationRulesSupport as dynamic,
          languageConfigurationService);
  endLineNumber = _minI(endLineNumber, model.getLineCount());

  // Skip `unIndentedLinePattern` lines
  while (startLineNumber <= endLineNumber) {
    if (!processedIndentRulesSupport.shouldIgnore(startLineNumber)) {
      break;
    }

    startLineNumber++;
  }

  if (startLineNumber > endLineNumber - 1) {
    return <ISingleEditOperation>[];
  }

  final TextModelResolvedOptions options = model.getOptions();
  final int tabSize = options.tabSize.toInt();
  final int indentSize = options.indentSize.toInt();
  final bool insertSpaces = options.insertSpaces;
  String shiftIndent(String indentation, [int count = 1]) {
    count = count == 0 ? 1 : count;
    return ShiftCommand.shiftIndent(
        indentation, indentation.length + count, tabSize, indentSize, insertSpaces);
  }

  String unshiftIndent(String indentation, [int count = 1]) {
    count = count == 0 ? 1 : count;
    return ShiftCommand.unshiftIndent(
        indentation, indentation.length + count, tabSize, indentSize, insertSpaces);
  }

  final List<ISingleEditOperation> indentEdits = <ISingleEditOperation>[];

  // Calculate indentation for the first line
  // If there is no passed-in indentation, we use the indentation of the first
  // line as base.
  final String currentLineText = model.getLineContent(startLineNumber);
  String globalIndent = strings.getLeadingWhitespace(currentLineText);
  // idealIndentForNextLine doesn't equal globalIndent when there is a line
  // matching `indentNextLinePattern`.
  String idealIndentForNextLine = globalIndent;

  if (processedIndentRulesSupport.shouldIncrease(startLineNumber)) {
    idealIndentForNextLine = shiftIndent(idealIndentForNextLine);
    globalIndent = shiftIndent(globalIndent);
  } else if (processedIndentRulesSupport.shouldIndentNextLine(startLineNumber)) {
    idealIndentForNextLine = shiftIndent(idealIndentForNextLine);
  }

  startLineNumber++;

  // Calculate indentation adjustment for all following lines
  for (int lineNumber = startLineNumber;
      lineNumber <= endLineNumber;
      lineNumber++) {
    if (_doesLineStartWithString(model, lineNumber)) {
      continue;
    }
    final String text = model.getLineContent(lineNumber);
    final String oldIndentation = strings.getLeadingWhitespace(text);
    final String currentIdealIndent = idealIndentForNextLine;

    if (processedIndentRulesSupport.shouldDecrease(
        lineNumber, currentIdealIndent)) {
      idealIndentForNextLine = unshiftIndent(idealIndentForNextLine);
      globalIndent = unshiftIndent(globalIndent);
    }

    if (oldIndentation != idealIndentForNextLine) {
      indentEdits.add(EditOperation.replaceMove(
        Selection(lineNumber, 1, lineNumber, oldIndentation.length + 1),
        normalizeIndentation(idealIndentForNextLine, indentSize, insertSpaces),
      ));
    }

    // calculate idealIndentForNextLine
    if (processedIndentRulesSupport.shouldIgnore(lineNumber)) {
      // In reindent phase, if the line matches `unIndentedLinePattern` we
      // inherit indentation from above lines but don't change globalIndent
      // and idealIndentForNextLine.
      continue;
    } else if (processedIndentRulesSupport.shouldIncrease(
        lineNumber, currentIdealIndent)) {
      globalIndent = shiftIndent(globalIndent);
      idealIndentForNextLine = globalIndent;
    } else if (processedIndentRulesSupport.shouldIndentNextLine(
        lineNumber, currentIdealIndent)) {
      idealIndentForNextLine = shiftIndent(idealIndentForNextLine);
    } else {
      idealIndentForNextLine = globalIndent;
    }
  }

  return indentEdits;
}

int _minI(int a, int b) => a < b ? a : b;

bool _doesLineStartWithString(ITextModelForIndentation model, int lineNumber) {
  final dynamic tok = model.tokenization;
  if (!tok.isCheapToTokenize(lineNumber) as bool) {
    return false;
  }
  final Object lineTokens = tok.getLineTokens(lineNumber) as Object;
  return (lineTokens as dynamic).getStandardTokenType(0) ==
      StandardTokenType.string;
}
