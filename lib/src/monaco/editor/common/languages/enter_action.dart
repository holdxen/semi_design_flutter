// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/languages/enterAction.ts @bfbf12b
// Translated 1:1. Do not refactor.
// `ITextModel` / `ILanguageConfigurationService` are erased interfaces carried
// by minimal local contracts / the registry contract.
// ---------------------------------------------------------------------------

import '../config/editor_options.dart' show EditorAutoIndentStrategy;
import '../core/range.dart' show Range;
import './language_configuration.dart' show CompleteEnterAction, IndentAction;
import './language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        ITextModelForIndentation,
        getIndentationAtPosition;
import './supports/indentation_line_processor.dart'
    show ITextModelForIndentationProcessor, IndentationContextProcessor, ProcessedTokenContext;

/// 1:1: `export function getEnterAction`
CompleteEnterAction? getEnterAction(
  int autoIndent,
  ITextModelForIndentationProcessor model,
  Range range,
  ILanguageConfigurationServiceForRegistry languageConfigurationService,
) {
  (model.tokenization as dynamic).forceTokenization(range.startLineNumber);
  final String languageId = (model as dynamic)
      .getLanguageIdAtPosition(range.startLineNumber, range.startColumn) as String;
  final Object richEditSupport =
      languageConfigurationService.getLanguageConfiguration(languageId);
  if (richEditSupport is! Map && richEditSupport.toString().isEmpty) {
    return null;
  }

  final IndentationContextProcessor indentationContextProcessor =
      IndentationContextProcessor(model, languageConfigurationService);
  final ProcessedTokenContext processed =
      indentationContextProcessor.getProcessedTokenContextAroundRange(range);
  final String previousLineText =
      processed.previousLineProcessedTokens.getLineContent();
  final String beforeEnterText =
      processed.beforeRangeProcessedTokens.getLineContent();
  final String afterEnterText =
      processed.afterRangeProcessedTokens.getLineContent();

  final Object? enterResult = (richEditSupport as dynamic).onEnter(
      autoIndent, previousLineText, beforeEnterText, afterEnterText);
  if (enterResult == null) return null;

  final int indentAction = (enterResult as dynamic).indentAction as int;
  String appendText = ((enterResult as dynamic).appendText as String?) ?? '';
  final int removeText = ((enterResult as dynamic).removeText as int?) ?? 0;

  // Here we add `\t` to appendText first because enterAction is leveraging
  // appendText and removeText to change indentation.
  if (appendText.isEmpty) {
    if (indentAction == IndentAction.Indent ||
        indentAction == IndentAction.IndentOutdent) {
      appendText = '\t';
    } else {
      appendText = '';
    }
  } else if (indentAction == IndentAction.Indent) {
    appendText = '\t' + appendText;
  }

  String indentation = getIndentationAtPosition(
      model as ITextModelForIndentation,
      range.startLineNumber,
      range.startColumn);
  if (removeText != 0) {
    indentation = indentation.substring(0, indentation.length - removeText);
  }

  return CompleteEnterAction(
    indentAction: indentAction,
    appendText: appendText,
    removeText: removeText,
    indentation: indentation,
  );
}
