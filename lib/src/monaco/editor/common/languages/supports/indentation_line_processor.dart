// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/languages/supports/indentationLineProcessor.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations:
//   - `IVirtualModel` (source: ../autoIndent.ts) is declared here as a local
//     structural contract to break the autoIndent <-> this file import cycle;
//     autoIndent.dart imports it from here.
//   - `ITextModel` / `ILanguageConfigurationService` / `IViewLineTokens` are
//     erased interfaces carried by minimal local contracts / ported types.
//   - `LineTokens` is the ported token carrier.
// ---------------------------------------------------------------------------

import '../../../../base/common/strings.dart' as strings;
import '../../core/range.dart' show Range;
import '../../core/position.dart' show Position;
import '../../encoded_token_attributes.dart' show StandardTokenType;
import '../../tokens/line_tokens.dart'
    show IViewLineTokens, LineTokens;
import '../language_configuration_registry.dart'
    show ILanguageConfigurationServiceForRegistry;
import '../supports.dart'
    show ScopedLineTokens, createScopedLineTokens;
import './indent_rules.dart' show IndentRulesSupport;

/// 1:1: `interface IVirtualModel` (source: ../autoIndent.ts, cycle broken here).
abstract class IVirtualModel {
  dynamic get tokenization;
  String getLineContent(int lineNumber);
  int getLineMaxColumn(int lineNumber);
  /// Extended surface used by autoIndent.ts (cycle-broken shared contract).
  String getLanguageId();
  String getLanguageIdAtPosition(int lineNumber, int column);
}

/// 1:1: `ITextModel` surface used here (tokenization + line access).
abstract class ITextModelForIndentationProcessor {
  dynamic get tokenization;
  int getLineMaxColumn(int lineNumber);
}

/// Minimal tokenization surface read by this file.
abstract class ITokenizationForIndentation {
  void forceTokenization(int lineNumber);
  LineTokens getLineTokens(int lineNumber);
}

/// 1:1: `class ProcessedIndentRulesSupport`
class ProcessedIndentRulesSupport {
  ProcessedIndentRulesSupport(
    IVirtualModel model,
    this._indentRulesSupport,
    ILanguageConfigurationServiceForRegistry languageConfigurationService,
  ) : _indentationLineProcessor =
            IndentationLineProcessor(model, languageConfigurationService);

  final IndentRulesSupport _indentRulesSupport;
  final IndentationLineProcessor _indentationLineProcessor;

  bool shouldIncrease(int lineNumber, [String? newIndentation]) {
    final String processedLine = _indentationLineProcessor.getProcessedLine(
        lineNumber, newIndentation);
    return _indentRulesSupport.shouldIncrease(processedLine);
  }

  bool shouldDecrease(int lineNumber, [String? newIndentation]) {
    final String processedLine = _indentationLineProcessor.getProcessedLine(
        lineNumber, newIndentation);
    return _indentRulesSupport.shouldDecrease(processedLine);
  }

  bool shouldIgnore(int lineNumber, [String? newIndentation]) {
    final String processedLine = _indentationLineProcessor.getProcessedLine(
        lineNumber, newIndentation);
    return _indentRulesSupport.shouldIgnore(processedLine);
  }

  bool shouldIndentNextLine(int lineNumber, [String? newIndentation]) {
    final String processedLine = _indentationLineProcessor.getProcessedLine(
        lineNumber, newIndentation);
    return _indentRulesSupport.shouldIndentNextLine(processedLine);
  }
}

/// 1:1: context result carrier (source: inline object).
class ProcessedTokenContext {
  ProcessedTokenContext(this.beforeRangeProcessedTokens,
      this.afterRangeProcessedTokens, this.previousLineProcessedTokens);
  final IViewLineTokens beforeRangeProcessedTokens;
  final IViewLineTokens afterRangeProcessedTokens;
  final IViewLineTokens previousLineProcessedTokens;
}

/// 1:1: `class IndentationContextProcessor`
class IndentationContextProcessor {
  IndentationContextProcessor(
    this._model,
    ILanguageConfigurationServiceForRegistry languageConfigurationService,
  ) : _indentationLineProcessor =
            IndentationLineProcessor(_model as dynamic, languageConfigurationService);

  final ITextModelForIndentationProcessor _model;
  final IndentationLineProcessor _indentationLineProcessor;

  /// 1:1: `getProcessedTokenContextAroundRange(range)`
  ProcessedTokenContext getProcessedTokenContextAroundRange(Range range) {
    final IViewLineTokens beforeRangeProcessedTokens =
        _getProcessedTokensBeforeRange(range);
    final IViewLineTokens afterRangeProcessedTokens =
        _getProcessedTokensAfterRange(range);
    final IViewLineTokens previousLineProcessedTokens =
        _getProcessedPreviousLineTokens(range);
    return ProcessedTokenContext(beforeRangeProcessedTokens,
        afterRangeProcessedTokens, previousLineProcessedTokens);
  }

  IViewLineTokens _getProcessedTokensBeforeRange(Range range) {
    final ITokenizationForIndentation tok = _model.tokenization as ITokenizationForIndentation;
    tok.forceTokenization(range.startLineNumber);
    final LineTokens lineTokens = tok.getLineTokens(range.startLineNumber);
    final ScopedLineTokens scopedLineTokens =
        createScopedLineTokens(lineTokens, range.startColumn - 1);
    late final IViewLineTokens slicedTokens;
    if (isLanguageDifferentFromLineStart(_model, range.getStartPosition())) {
      final int columnIndexWithinScope =
          (range.startColumn - 1) - scopedLineTokens.firstCharOffset;
      final int firstCharacterOffset = scopedLineTokens.firstCharOffset;
      final int lastCharacterOffset =
          firstCharacterOffset + columnIndexWithinScope;
      slicedTokens = lineTokens.sliceAndInflate(
          firstCharacterOffset, lastCharacterOffset, 0);
    } else {
      final int columnWithinLine = range.startColumn - 1;
      slicedTokens = lineTokens.sliceAndInflate(0, columnWithinLine, 0);
    }
    return _indentationLineProcessor.getProcessedTokens(slicedTokens);
  }

  IViewLineTokens _getProcessedTokensAfterRange(Range range) {
    final Position position =
        range.isEmpty() ? range.getStartPosition() : range.getEndPosition();
    final ITokenizationForIndentation tok = _model.tokenization as ITokenizationForIndentation;
    tok.forceTokenization(position.lineNumber);
    final LineTokens lineTokens = tok.getLineTokens(position.lineNumber);
    final ScopedLineTokens scopedLineTokens =
        createScopedLineTokens(lineTokens, position.column - 1);
    final int columnIndexWithinScope =
        position.column - 1 - scopedLineTokens.firstCharOffset;
    final int firstCharacterOffset =
        scopedLineTokens.firstCharOffset + columnIndexWithinScope;
    final int lastCharacterOffset =
        scopedLineTokens.firstCharOffset + scopedLineTokens.getLineLength();
    final IViewLineTokens slicedTokens = lineTokens.sliceAndInflate(
        firstCharacterOffset, lastCharacterOffset, 0);
    return _indentationLineProcessor.getProcessedTokens(slicedTokens);
  }

  IViewLineTokens _getProcessedPreviousLineTokens(Range range) {
    ScopedLineTokens _scopedAtEnd(int lineNumber) {
      final ITokenizationForIndentation tok = _model.tokenization as ITokenizationForIndentation;
      tok.forceTokenization(lineNumber);
      final LineTokens lineTokens = tok.getLineTokens(lineNumber);
      final int endColumnOfLine = _model.getLineMaxColumn(lineNumber) - 1;
      return createScopedLineTokens(lineTokens, endColumnOfLine);
    }

    final ITokenizationForIndentation tok = _model.tokenization as ITokenizationForIndentation;
    tok.forceTokenization(range.startLineNumber);
    final LineTokens lineTokens = tok.getLineTokens(range.startLineNumber);
    final ScopedLineTokens scopedLineTokens =
        createScopedLineTokens(lineTokens, range.startColumn - 1);
    final IViewLineTokens emptyTokens = LineTokens.createEmpty(
        '', scopedLineTokens.languageIdCodec);
    final int previousLineNumber = range.startLineNumber - 1;
    final bool isFirstLine = previousLineNumber == 0;
    if (isFirstLine) return emptyTokens;

    final bool canScopeExtendOnPreviousLine =
        scopedLineTokens.firstCharOffset == 0;
    if (!canScopeExtendOnPreviousLine) return emptyTokens;

    final ScopedLineTokens scopedAtEnd =
        _scopedAtEnd(previousLineNumber);
    final bool doesLanguageContinueOnPreviousLine =
        scopedLineTokens.languageId == scopedAtEnd.languageId;
    if (!doesLanguageContinueOnPreviousLine) return emptyTokens;

    final IViewLineTokens previousSlicedLineTokens =
        scopedAtEnd.toIViewLineTokens();
    return _indentationLineProcessor
        .getProcessedTokens(previousSlicedLineTokens);
  }
}

/// 1:1: `class IndentationLineProcessor`
class IndentationLineProcessor {
  IndentationLineProcessor(
    this._model,
    this._languageConfigurationService,
  );

  final IVirtualModel _model;
  final ILanguageConfigurationServiceForRegistry _languageConfigurationService;

  /// 1:1: `getProcessedLine(lineNumber, newIndentation?)`
  String getProcessedLine(int lineNumber, [String? newIndentation]) {
    String replaceIndentation(String line, String newIndentation) {
      final String currentIndentation = strings.getLeadingWhitespace(line);
      return newIndentation + line.substring(currentIndentation.length);
    }

    final dynamic tok = _model.tokenization;
    if (tok is ITokenizationForIndentation) {
      tok.forceTokenization(lineNumber);
    } else {
      (tok as dynamic).forceTokenization?.call(lineNumber);
    }
    final LineTokens tokens =
        (tok as dynamic).getLineTokens(lineNumber) as LineTokens;
    String processedLine = getProcessedTokens(tokens).getLineContent();
    if (newIndentation != null) {
      processedLine = replaceIndentation(processedLine, newIndentation);
    }
    return processedLine;
  }

  /// 1:1: `getProcessedTokens(tokens)`
  IViewLineTokens getProcessedTokens(IViewLineTokens tokens) {
    bool shouldRemoveBracketsFromTokenType(int tokenType) =>
        tokenType == StandardTokenType.string ||
        tokenType == StandardTokenType.regEx ||
        tokenType == StandardTokenType.comment;

    final String languageId = tokens.getLanguageId(0);
    final Object bracketsNew = _languageConfigurationService
        .getLanguageConfiguration(languageId)
        .bracketsNew;
    // 1:1: `getBracketRegExp({ global: true })` — the ported signature takes
    // `strings.RegExpOptions`, not a bare map literal.
    final RegExp bracketsRegExp = (bracketsNew as dynamic)
        .getBracketRegExp(strings.RegExpOptions(global: true)) as RegExp;
    final List<({int metadata, String text})> textAndMetadata =
        <({int metadata, String text})>[];
    tokens.forEach((int tokenIndex) {
      final int tokenType = tokens.getStandardTokenType(tokenIndex);
      String text = tokens.getTokenText(tokenIndex);
      if (shouldRemoveBracketsFromTokenType(tokenType)) {
        text = text.replaceAll(bracketsRegExp, '');
      }
      final int metadata = tokens.getMetadata(tokenIndex);
      textAndMetadata.add((text: text, metadata: metadata));
    });
    return LineTokens.createFromTextAndMetadata(
        textAndMetadata, tokens.languageIdCodec);
  }
}

/// 1:1: `isLanguageDifferentFromLineStart(model, position)`
bool isLanguageDifferentFromLineStart(Object model, Position position) {
  final dynamic tok = (model as dynamic).tokenization;
  tok.forceTokenization(position.lineNumber);
  final LineTokens lineTokens = tok.getLineTokens(position.lineNumber) as LineTokens;
  final ScopedLineTokens scopedLineTokens =
      createScopedLineTokens(lineTokens, position.column - 1);
  final bool doesScopeStartAtOffsetZero = scopedLineTokens.firstCharOffset == 0;
  final bool isScopedLanguageEqualToFirstLanguageOnLine =
      lineTokens.getLanguageId(0) == scopedLineTokens.languageId;
  return !doesScopeStartAtOffsetZero &&
      !isScopedLanguageEqualToFirstLanguageOnLine;
}
