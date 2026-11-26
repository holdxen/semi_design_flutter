// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/languages/autoIndent.ts @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations:
//   - `IVirtualModel` re-exported from supports/indentationLineProcessor.dart
//     (cycle broken there).
//   - `ITextModel`/`CursorConfiguration`/`IIndentConverter` are erased
//     interfaces carried by minimal local contracts.
//   - `EditorAutoIndentStrategy` is an int const enum in the port.
//   - Inline result objects -> local value classes.
// ---------------------------------------------------------------------------

import '../../../base/common/strings.dart' as strings;
import '../core/range.dart' show Range;
import '../config/editorOptions.dart' show EditorAutoIndentStrategy;
import '../languages/languageConfiguration.dart' show IndentAction;
import '../languages/languageConfigurationRegistry.dart'
    show ILanguageConfigurationServiceForRegistry;
import '../languages/supports/indentRules.dart' show IndentConsts;
import '../tokens/lineTokens.dart' show IViewLineTokens;
import 'supports/indentationLineProcessor.dart'
    show
        IndentationContextProcessor,
        IVirtualModel,
        ProcessedIndentRulesSupport,
        ProcessedTokenContext,
        isLanguageDifferentFromLineStart;

export 'supports/indentationLineProcessor.dart' show IVirtualModel;

/// 1:1: `interface IIndentConverter`
abstract class IIndentConverter {
  String shiftIndent(String indentation);
  String unshiftIndent(String indentation);
  String normalizeIndentation(String indentation) => indentation;
}

/// Minimal `CursorConfiguration` surface (cursorCommon.ts pending).
abstract class CursorConfigurationForAutoIndent {
  int get autoIndent;
  dynamic get autoClosingPairs;
}

/// Minimal `ITextModel` surface used by autoIndent functions.
abstract class ITextModelForAutoIndent {
  dynamic get tokenization;
  String getLineContent(int lineNumber);
  int getLineCount();
  String getLanguageId();
  String getLanguageIdAtPosition(int lineNumber, int column);
}

/// 1:1: result carrier `getInheritIndentForLine`
class InheritedIndent {
  InheritedIndent(this.indentation, this.action, [this.line]);
  final String indentation;
  final int? action; // IndentAction | null
  final int? line;
}

/// 1:1: result carrier `getIndentForEnter`
class EnterIndentation {
  EnterIndentation(this.beforeEnter, this.afterEnter);
  final String beforeEnter;
  final String afterEnter;
}

/// 1:1: `getPrecedingValidLine(model, lineNumber, processedIndentRulesSupport)`
int _getPrecedingValidLine(IVirtualModel model, int lineNumber,
    ProcessedIndentRulesSupport processedIndentRulesSupport) {
  final String languageId = model.getLanguageIdAtPosition(lineNumber, 0);
  if (lineNumber > 1) {
    int resultLineNumber = -1;
    for (int lastLineNumber = lineNumber - 1;
        lastLineNumber >= 1;
        lastLineNumber--) {
      if (model.getLanguageIdAtPosition(lastLineNumber, 0) != languageId) {
        return resultLineNumber;
      }
      final String text = model.getLineContent(lastLineNumber);
      if (processedIndentRulesSupport.shouldIgnore(lastLineNumber) ||
          RegExp(r'^\s+$').hasMatch(text) ||
          text == '') {
        resultLineNumber = lastLineNumber;
        continue;
      }
      return lastLineNumber;
    }
  }
  return -1;
}

/// 1:1: `getInheritIndentForLine`
InheritedIndent? getInheritIndentForLine(
  int autoIndent,
  IVirtualModel model,
  int lineNumber, {
  bool honorIntentialIndent = true,
  required ILanguageConfigurationServiceForRegistry languageConfigurationService,
}) {
  if (autoIndent < EditorAutoIndentStrategy.full) {
    return null;
  }

  final Object? indentRulesSupport = languageConfigurationService
      .getLanguageConfiguration(model.getLanguageId())
      .indentRulesSupport;
  if (indentRulesSupport == null) {
    return null;
  }
  final ProcessedIndentRulesSupport processed =
      ProcessedIndentRulesSupport(
          model, indentRulesSupport as dynamic, languageConfigurationService);

  if (lineNumber <= 1) {
    return InheritedIndent('', null);
  }

  // Use no indent if this is the first non-blank line
  for (int priorLineNumber = lineNumber - 1; priorLineNumber > 0; priorLineNumber--) {
    if (model.getLineContent(priorLineNumber) != '') break;
    if (priorLineNumber == 1) return InheritedIndent('', null);
  }

  final int precedingUnIgnoredLine =
      _getPrecedingValidLine(model, lineNumber, processed);
  if (precedingUnIgnoredLine < 0) {
    return null;
  } else if (precedingUnIgnoredLine < 1) {
    return InheritedIndent('', null);
  }

  if (processed.shouldIncrease(precedingUnIgnoredLine) ||
      processed.shouldIndentNextLine(precedingUnIgnoredLine)) {
    return InheritedIndent(
      strings.getLeadingWhitespace(
          model.getLineContent(precedingUnIgnoredLine)),
      IndentAction.Indent,
      precedingUnIgnoredLine,
    );
  } else if (processed.shouldDecrease(precedingUnIgnoredLine)) {
    return InheritedIndent(
      strings.getLeadingWhitespace(
          model.getLineContent(precedingUnIgnoredLine)),
      null,
      precedingUnIgnoredLine,
    );
  } else {
    if (precedingUnIgnoredLine == 1) {
      return InheritedIndent(
        strings.getLeadingWhitespace(model.getLineContent(1)),
        null,
        1,
      );
    }

    final int previousLine = precedingUnIgnoredLine - 1;
    final int previousLineIndentMetadata =
        (indentRulesSupport as dynamic).getIndentMetadata(
            model.getLineContent(previousLine)) as int;
    if ((previousLineIndentMetadata &
                (IndentConsts.INCREASE_MASK | IndentConsts.DECREASE_MASK)) ==
            0 &&
        (previousLineIndentMetadata & IndentConsts.INDENT_NEXTLINE_MASK) != 0) {
      int stopLine = 0;
      for (int i = previousLine - 1; i > 0; i--) {
        if (processed.shouldIndentNextLine(i)) continue;
        stopLine = i;
        break;
      }
      return InheritedIndent(
        strings.getLeadingWhitespace(model.getLineContent(stopLine + 1)),
        null,
        stopLine + 1,
      );
    }

    if (honorIntentialIndent) {
      return InheritedIndent(
        strings.getLeadingWhitespace(
            model.getLineContent(precedingUnIgnoredLine)),
        null,
        precedingUnIgnoredLine,
      );
    } else {
      for (int i = precedingUnIgnoredLine; i > 0; i--) {
        if (processed.shouldIncrease(i)) {
          return InheritedIndent(
            strings.getLeadingWhitespace(model.getLineContent(i)),
            IndentAction.Indent,
            i,
          );
        } else if (processed.shouldIndentNextLine(i)) {
          int stopLine = 0;
          for (int j = i - 1; j > 0; j--) {
            // 1:1: source checks `shouldIndentNextLine(i)` (not `j`) — preserved.
            if (processed.shouldIndentNextLine(i)) continue;
            stopLine = j;
            break;
          }
          return InheritedIndent(
            strings.getLeadingWhitespace(model.getLineContent(stopLine + 1)),
            null,
            stopLine + 1,
          );
        } else if (processed.shouldDecrease(i)) {
          return InheritedIndent(
            strings.getLeadingWhitespace(model.getLineContent(i)),
            null,
            i,
          );
        }
      }
      return InheritedIndent(
        strings.getLeadingWhitespace(model.getLineContent(1)),
        null,
        1,
      );
    }
  }
}

/// 1:1: `getGoodIndentForLine`
String? getGoodIndentForLine(
  int autoIndent,
  IVirtualModel virtualModel,
  String languageId,
  int lineNumber,
  IIndentConverter indentConverter,
  ILanguageConfigurationServiceForRegistry languageConfigurationService,
) {
  if (autoIndent < EditorAutoIndentStrategy.full) return null;

  final Object richEditSupport =
      languageConfigurationService.getLanguageConfiguration(languageId);
  final Object? indentRulesSupport =
      (richEditSupport as dynamic).indentRulesSupport;
  if (indentRulesSupport == null) return null;

  final ProcessedIndentRulesSupport processed = ProcessedIndentRulesSupport(
      virtualModel, indentRulesSupport as dynamic, languageConfigurationService);
  final InheritedIndent? indent = getInheritIndentForLine(
    autoIndent,
    virtualModel,
    lineNumber,
    honorIntentialIndent: false,
    languageConfigurationService: languageConfigurationService,
  );

  if (indent != null) {
    final int? inheritLine = indent.line;
    if (inheritLine != null) {
      bool shouldApplyEnterRules = true;
      for (int inBetweenLine = inheritLine;
          inBetweenLine < lineNumber - 1;
          inBetweenLine++) {
        if (!RegExp(r'^\s*$')
            .hasMatch(virtualModel.getLineContent(inBetweenLine))) {
          shouldApplyEnterRules = false;
          break;
        }
      }
      if (shouldApplyEnterRules) {
        final Object? enterResult = (richEditSupport as dynamic).onEnter(
            autoIndent, '', virtualModel.getLineContent(inheritLine), '');
        if (enterResult != null) {
          String indentation = strings
              .getLeadingWhitespace(virtualModel.getLineContent(inheritLine));
          final int removeText = (enterResult as dynamic).removeText ?? 0;
          if (removeText != 0) {
            indentation = indentation.substring(0, indentation.length - removeText);
          }
          final int action = (enterResult as dynamic).indentAction as int;
          if (action == IndentAction.Indent ||
              action == IndentAction.IndentOutdent) {
            indentation = indentConverter.shiftIndent(indentation);
          } else if (action == IndentAction.Outdent) {
            indentation = indentConverter.unshiftIndent(indentation);
          }
          if (processed.shouldDecrease(lineNumber)) {
            indentation = indentConverter.unshiftIndent(indentation);
          }
          final String? appendText = (enterResult as dynamic).appendText as String?;
          if (appendText != null) indentation += appendText;
          return strings.getLeadingWhitespace(indentation);
        }
      }
    }

    if (processed.shouldDecrease(lineNumber)) {
      if (indent.action == IndentAction.Indent) return indent.indentation;
      return indentConverter.unshiftIndent(indent.indentation);
    } else {
      if (indent.action == IndentAction.Indent) {
        return indentConverter.shiftIndent(indent.indentation);
      }
      return indent.indentation;
    }
  }
  return null;
}

/// 1:1: `getIndentForEnter`
EnterIndentation? getIndentForEnter(
  int autoIndent,
  ITextModelForAutoIndent model,
  Range range,
  IIndentConverter indentConverter,
  ILanguageConfigurationServiceForRegistry languageConfigurationService,
) {
  if (autoIndent < EditorAutoIndentStrategy.full) return null;
  final String languageId =
      model.getLanguageIdAtPosition(range.startLineNumber, range.startColumn);
  final Object? indentRulesSupport = languageConfigurationService
      .getLanguageConfiguration(languageId)
      .indentRulesSupport;
  if (indentRulesSupport == null) return null;

  (model.tokenization as dynamic).forceTokenization(range.startLineNumber);
  final ProcessedTokenContext processed = IndentationContextProcessor(
          model as dynamic, languageConfigurationService)
      .getProcessedTokenContextAroundRange(range);
  final IViewLineTokens afterEnterProcessedTokens =
      processed.afterRangeProcessedTokens;
  final IViewLineTokens beforeEnterProcessedTokens =
      processed.beforeRangeProcessedTokens;
  final String beforeEnterIndent =
      strings.getLeadingWhitespace(beforeEnterProcessedTokens.getLineContent());

  final IVirtualModel virtualModel = _createVirtualModelWithModifiedTokensAtLine(
      model, range.startLineNumber, beforeEnterProcessedTokens);
  final bool langDifferent =
      isLanguageDifferentFromLineStart(model, range.getStartPosition());
  final String currentLine = model.getLineContent(range.startLineNumber);
  final String currentLineIndent = strings.getLeadingWhitespace(currentLine);
  final InheritedIndent? afterEnterAction = getInheritIndentForLine(
    autoIndent,
    virtualModel,
    range.startLineNumber + 1,
    honorIntentialIndent: false,
    languageConfigurationService: languageConfigurationService,
  );
  if (afterEnterAction == null) {
    final String beforeEnter =
        langDifferent ? currentLineIndent : beforeEnterIndent;
    return EnterIndentation(beforeEnter, beforeEnter);
  }

  String afterEnterIndent =
      langDifferent ? currentLineIndent : afterEnterAction.indentation;
  if (afterEnterAction.action == IndentAction.Indent) {
    afterEnterIndent = indentConverter.shiftIndent(afterEnterIndent);
  }
  if ((indentRulesSupport as dynamic)
      .shouldDecrease(afterEnterProcessedTokens.getLineContent())) {
    afterEnterIndent = indentConverter.unshiftIndent(afterEnterIndent);
  }
  return EnterIndentation(
    langDifferent ? currentLineIndent : beforeEnterIndent,
    afterEnterIndent,
  );
}

/// 1:1: `getIndentActionForType`
String? getIndentActionForType(
  CursorConfigurationForAutoIndent cursorConfig,
  ITextModelForAutoIndent model,
  Range range,
  String ch,
  IIndentConverter indentConverter,
  ILanguageConfigurationServiceForRegistry languageConfigurationService,
) {
  final int autoIndent = cursorConfig.autoIndent;
  if (autoIndent < EditorAutoIndentStrategy.full) return null;
  if (isLanguageDifferentFromLineStart(model, range.getStartPosition())) {
    return null;
  }

  final String languageId =
      model.getLanguageIdAtPosition(range.startLineNumber, range.startColumn);
  final Object? indentRulesSupport = languageConfigurationService
      .getLanguageConfiguration(languageId)
      .indentRulesSupport;
  if (indentRulesSupport == null) return null;

  final ProcessedTokenContext processed = IndentationContextProcessor(
          model as dynamic, languageConfigurationService)
      .getProcessedTokenContextAroundRange(range);
  final String beforeRangeText =
      processed.beforeRangeProcessedTokens.getLineContent();
  final String afterRangeText =
      processed.afterRangeProcessedTokens.getLineContent();
  final String textAroundRange = beforeRangeText + afterRangeText;
  final String textAroundRangeWithCharacter = beforeRangeText + ch + afterRangeText;

  if (!(indentRulesSupport as dynamic).shouldDecrease(textAroundRange) &&
      (indentRulesSupport as dynamic).shouldDecrease(textAroundRangeWithCharacter)) {
    final InheritedIndent? r = getInheritIndentForLine(
      autoIndent,
      model as dynamic,
      range.startLineNumber,

      honorIntentialIndent: false,
      languageConfigurationService: languageConfigurationService,
    );
    if (r == null) return null;
    String indentation = r.indentation;
    if (r.action != IndentAction.Indent) {
      indentation = indentConverter.unshiftIndent(indentation);
    }
    return indentation;
  }

  final int previousLineNumber = range.startLineNumber - 1;
  if (range.isEmpty() && previousLineNumber > 0) {
    final String previousLine = model.getLineContent(previousLineNumber);
    if ((indentRulesSupport as dynamic).shouldIndentNextLine(previousLine) &&
        (indentRulesSupport as dynamic).shouldIncrease(textAroundRangeWithCharacter)) {
      final InheritedIndent? inherited = getInheritIndentForLine(
        autoIndent,
        model as dynamic,
        range.startLineNumber,

        honorIntentialIndent: false,
        languageConfigurationService: languageConfigurationService,
      );
      final String? inheritedIndentation = inherited?.indentation;
      if (inheritedIndentation != null) {
        final String currentLine = model.getLineContent(range.startLineNumber);
        final String actualCurrentIndentation =
            strings.getLeadingWhitespace(currentLine);
        final String inferredCurrentIndentation =
            indentConverter.shiftIndent(inheritedIndentation);
        final bool inferredEqualsActual =
            inferredCurrentIndentation == actualCurrentIndentation;
        final bool onlyWhitespace = RegExp(r'^\s*$').hasMatch(textAroundRange);
        final Object? pairs = cursorConfig.autoClosingPairs is Map
            ? (cursorConfig.autoClosingPairs as dynamic)[ch]
            : (cursorConfig.autoClosingPairs as dynamic).autoClosingPairsOpenByEnd is Map
                ? (cursorConfig.autoClosingPairs as dynamic).autoClosingPairsOpenByEnd[ch]
                : null;
        final bool autoClosingPairExists = pairs is List && pairs.isNotEmpty;
        final bool isFirstNonWsInPair =
            autoClosingPairExists && onlyWhitespace;
        if (inferredEqualsActual && isFirstNonWsInPair) {
          return inheritedIndentation;
        }
      }
    }
  }
  return null;
}

/// 1:1: `getIndentMetadata`
int? getIndentMetadata(
  ITextModelForAutoIndent model,
  int lineNumber,
  ILanguageConfigurationServiceForRegistry languageConfigurationService,
) {
  final Object? indentRulesSupport = languageConfigurationService
      .getLanguageConfiguration(model.getLanguageId())
      .indentRulesSupport;
  if (indentRulesSupport == null) return null;
  if (lineNumber < 1 || lineNumber > model.getLineCount()) return null;
  return (indentRulesSupport as dynamic)
      .getIndentMetadata(model.getLineContent(lineNumber)) as int;
}

/// 1:1: `createVirtualModelWithModifiedTokensAtLine`
IVirtualModel _createVirtualModelWithModifiedTokensAtLine(
  ITextModelForAutoIndent model,
  int modifiedLineNumber,
  IViewLineTokens modifiedTokens,
) {
  // Structural adapter implementing the cycle-broken IVirtualModel contract.
  return _VirtualModelImpl(model, modifiedLineNumber, modifiedTokens);
}

class _VirtualModelImpl implements IVirtualModel {
  _VirtualModelImpl(this._model, this._modifiedLineNumber, this._modifiedTokens);

  final ITextModelForAutoIndent _model;
  final int _modifiedLineNumber;
  final IViewLineTokens _modifiedTokens;

  @override
  dynamic get tokenization => _TokenizationImpl(this);

  @override
  String getLineContent(int lineNumber) => lineNumber == _modifiedLineNumber
      ? _modifiedTokens.getLineContent()
      : _model.getLineContent(lineNumber);

  @override
  int getLineMaxColumn(int lineNumber) => getLineContent(lineNumber).length + 1;

  @override
  String getLanguageId() => _model.getLanguageId();

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) =>
      _model.getLanguageIdAtPosition(lineNumber, column);
}

class _TokenizationImpl {
  _TokenizationImpl(this._vm);
  final _VirtualModelImpl _vm;

  IViewLineTokens getLineTokens(int lineNumber) =>
      lineNumber == _vm._modifiedLineNumber
          ? _vm._modifiedTokens
          : (_vm._model.tokenization as dynamic).getLineTokens(lineNumber) as IViewLineTokens;
  String getLanguageId() => _vm.getLanguageId();
  String getLanguageIdAtPosition(int lineNumber, int column) =>
      _vm.getLanguageIdAtPosition(lineNumber, column);
  void forceTokenization(int lineNumber) =>
      (_vm._model.tokenization as dynamic).forceTokenization?.call(lineNumber);
}
