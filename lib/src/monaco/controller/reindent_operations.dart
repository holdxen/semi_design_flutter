// Reindent lines / selected lines (`editor.action.reindentlines` and
// `editor.action.reindentselectedlines`).
//
// 1:1 port of three upstream pieces that work together:
//
//   * `src/vs/editor/contrib/indentation/common/indentation.ts`
//     — `getReindentEditOperations`, the walk over the selected lines that
//       derives the ideal indentation from the language's
//       `indentationRules` and emits one replacement per line whose leading
//       whitespace differs.
//   * `src/vs/editor/common/languages/supports/indentRules.ts`
//     — `IndentRulesSupport`, the four regex tests
//       (`shouldIncrease`/`shouldDecrease`/`shouldIndentNextLine`/`shouldIgnore`).
//   * `src/vs/editor/common/languages/supports/indentationLineProcessor.ts`
//     — `ProcessedIndentRulesSupport` / `IndentationLineProcessor`, which
//       remove the language-configuration brackets from string, regex and
//       comment tokens before the regex tests run. Without that step a `{`
//       inside a string literal (`const foo = \`{\`;`) would wrongly increase
//       the indentation of the next line.
//
// The Dart port keeps the model dependency structural: the caller passes the
// document (`Document`), the language's [IndentationRules], the tab options and
// an optional per-line token provider. With no token provider every character
// is `Other` — the equivalent of upstream's `nullTokenize` fallback — so the
// plain (non-string) behaviour still matches upstream exactly.
//
// Upstream tests this is derived from:
//   * `src/vs/workbench/contrib/codeEditor/test/node/autoindent.test.ts`
//     suite "Auto-Reindentation - TypeScript/JavaScript"
//     (issues #25437, #86176, #141816, #29886, #209859).
//   * `src/vs/editor/contrib/indentation/test/browser/indentationLineProcessor.test.ts`
//     ("Processed Indent Rules Support - TypeScript/JavaScript").

import '../language/language_configuration.dart';
import '../textbuffer/document.dart';
import '../textbuffer/indentation.dart' show normalizeIndentation;
import '../textbuffer/model_types.dart' show getLeadingWhitespace;

/// 1:1: `IndentConsts` (only the masks reindent reads).
abstract final class IndentConsts {
  static const int increaseMask = 1;
  static const int decreaseMask = 2;
  static const int indentNextLineMask = 4;
  static const int unindentMask = 8;
}

/// The `StandardTokenType` subset that has brackets stripped before an
/// indentation regex sees the line (`StandardTokenType.Other/Comment/String/RegEx`).
abstract final class ReindentTokenType {
  static const int other = 0;
  static const int comment = 1;
  static const int string = 2;
  static const int regex = 3;
}

/// One token on a line, in the shape `IViewLineTokens` exposes to reindent.
class ReindentLineToken {
  const ReindentLineToken(this.startIndex, this.tokenType);

  /// 0-based UTF-16 offset into the line where this token starts.
  final int startIndex;

  /// One of [ReindentTokenType].
  final int tokenType;
}

/// `ITextModel.tokenization.getLineTokens(lineNumber)` for the lines reindent
/// reads; null means "no tokenizer" (all characters are `Other`).
typedef ReindentLineTokensProvider = List<ReindentLineToken>? Function(
  int lineNumber,
);

/// One replacement edit: `[startColumn, endColumn)` on [lineNumber] becomes
/// [text]. Mirrors upstream `ISingleEditOperation` + `EditOperation.replaceMove`.
class ReindentEdit {
  const ReindentEdit({
    required this.lineNumber,
    required this.startColumn,
    required this.endColumn,
    required this.text,
  });

  final int lineNumber;

  /// 1-based inclusive start column (always 1: the leading whitespace run
  /// starts at the beginning of the line).
  final int startColumn;

  /// 1-based exclusive end column (`oldIndentation.length + 1`).
  final int endColumn;

  final String text;

  @override
  bool operator ==(Object other) =>
      other is ReindentEdit &&
      other.lineNumber == lineNumber &&
      other.startColumn == startColumn &&
      other.endColumn == endColumn &&
      other.text == text;

  @override
  int get hashCode => Object.hash(lineNumber, startColumn, endColumn, text);

  @override
  String toString() =>
      'ReindentEdit($lineNumber, $startColumn, $endColumn, ${text.isEmpty ? "''" : "'$text'"})';
}

/// 1:1: `IndentRulesSupport` (`supports/indentRules.ts`).
///
/// The four patterns are compiled once when the support is built, like the
/// language configuration compiles its regexes upstream.
///
/// A pattern Dart refuses to compile is treated as "never matches" instead of
/// throwing, mirroring the other indentation consumers in this port
/// (`_matchesPattern` in the controller and `_matches` in
/// `move_lines_indent.dart`). Upstream patterns are JavaScript regexes; this
/// keeps a malformed language configuration from crashing an editing command.
///
/// Each pattern is compiled with its JavaScript flags
/// (`IndentationRules.*Flags`) through the shared [compileLanguageRegex]
/// mapping; sticky `y` requires the match at index 0.
class IndentRulesSupport {
  IndentRulesSupport(IndentationRules rules)
    : _increaseIndentPattern = _compileOrNull(
        rules.increaseIndentPattern,
        rules.increaseIndentFlags,
      ),
      _decreaseIndentPattern = _compileOrNull(
        rules.decreaseIndentPattern,
        rules.decreaseIndentFlags,
      ),
      _indentNextLinePattern = _compileOrNull(
        rules.indentNextLinePattern,
        rules.indentNextLineFlags,
      ),
      _unIndentedLinePattern = _compileOrNull(
        rules.unIndentedLinePattern,
        rules.unIndentedLineFlags,
      );

  static ({RegExp regex, bool sticky})? _compileOrNull(
    String? pattern,
    String flags,
  ) {
    if (pattern == null || pattern.isEmpty) return null;
    final RegExp? regex = compileLanguageRegex(pattern, flags);
    if (regex == null) return null;
    return (regex: regex, sticky: flags.contains('y'));
  }

  final ({RegExp regex, bool sticky})? _increaseIndentPattern;
  final ({RegExp regex, bool sticky})? _decreaseIndentPattern;
  final ({RegExp regex, bool sticky})? _indentNextLinePattern;
  final ({RegExp regex, bool sticky})? _unIndentedLinePattern;

  static bool _hasMatch(({RegExp regex, bool sticky})? pattern, String text) {
    if (pattern == null) return false;
    final RegExpMatch? match = pattern.regex.firstMatch(text);
    if (match == null) return false;
    return !pattern.sticky || match.start == 0;
  }

  /// 1:1: `shouldIncrease(text)`.
  bool shouldIncrease(String text) => _hasMatch(_increaseIndentPattern, text);

  /// 1:1: `shouldDecrease(text)`.
  bool shouldDecrease(String text) => _hasMatch(_decreaseIndentPattern, text);

  /// 1:1: `shouldIndentNextLine(text)`.
  bool shouldIndentNextLine(String text) =>
      _hasMatch(_indentNextLinePattern, text);

  /// 1:1: `shouldIgnore(text)` — the line matches `unIndentedLinePattern`.
  bool shouldIgnore(String text) => _hasMatch(_unIndentedLinePattern, text);

  /// 1:1: `getIndentMetadata(text)`.
  int getIndentMetadata(String text) {
    int ret = 0;
    if (shouldIncrease(text)) ret += IndentConsts.increaseMask;
    if (shouldDecrease(text)) ret += IndentConsts.decreaseMask;
    if (shouldIndentNextLine(text)) ret += IndentConsts.indentNextLineMask;
    if (shouldIgnore(text)) ret += IndentConsts.unindentMask;
    return ret;
  }
}

/// Characters stripped from string/regex/comment tokens before the indentation
/// regexes run.
///
/// Upstream derives this list from the language's `brackets` configuration
/// (`LanguageBracketsConfiguration.getBracketRegExp`); the order matters
/// because the resulting alternation tries the first bracket first (`${` before
/// `{` in the TypeScript configuration).
List<String> bracketsOf(LanguageConfiguration? configuration) {
  if (configuration == null) return const <String>[];
  final List<String> brackets = <String>[];
  for (final CharacterPair pair in configuration.brackets) {
    if (pair.open.isNotEmpty && !brackets.contains(pair.open)) {
      brackets.add(pair.open);
    }
    if (pair.close.isNotEmpty && !brackets.contains(pair.close)) {
      brackets.add(pair.close);
    }
  }
  return brackets;
}

/// 1:1: `ProcessedIndentRulesSupport` (`supports/indentationLineProcessor.ts`).
///
/// Runs the indentation rules against the line with the configured brackets
/// removed from string/regex/comment tokens, optionally after replacing the
/// line's leading whitespace with [newIndentation] (upstream passes the
/// candidate indentation to `shouldDecrease`/`shouldIndentNextLine`/`shouldIncrease`).
class ProcessedIndentRulesSupport {
  ProcessedIndentRulesSupport(
    this._model,
    this._indentRulesSupport, {
    required this.brackets,
    this.lineTokens,
  });

  final Document _model;
  final IndentRulesSupport _indentRulesSupport;
  final List<String> brackets;
  final ReindentLineTokensProvider? lineTokens;

  /// 1:1: `getProcessedLine(lineNumber, newIndentation?)`.
  String getProcessedLine(int lineNumber, [String? newIndentation]) {
    final String line = _model.getLineContent(lineNumber);
    final String processedLine = _processTokens(
      line,
      lineTokens?.call(lineNumber),
    );
    if (newIndentation == null) return processedLine;
    final int currentIndentation = getLeadingWhitespace(processedLine).length;
    return newIndentation + processedLine.substring(currentIndentation);
  }

  /// 1:1: `shouldIncrease(lineNumber, newIndentation?)`.
  bool shouldIncrease(int lineNumber, [String? newIndentation]) =>
      _indentRulesSupport.shouldIncrease(
        getProcessedLine(lineNumber, newIndentation),
      );

  /// 1:1: `shouldDecrease(lineNumber, newIndentation?)`.
  bool shouldDecrease(int lineNumber, [String? newIndentation]) =>
      _indentRulesSupport.shouldDecrease(
        getProcessedLine(lineNumber, newIndentation),
      );

  /// 1:1: `shouldIgnore(lineNumber, newIndentation?)`.
  bool shouldIgnore(int lineNumber, [String? newIndentation]) =>
      _indentRulesSupport.shouldIgnore(
        getProcessedLine(lineNumber, newIndentation),
      );

  /// 1:1: `shouldIndentNextLine(lineNumber, newIndentation?)`.
  bool shouldIndentNextLine(int lineNumber, [String? newIndentation]) =>
      _indentRulesSupport.shouldIndentNextLine(
        getProcessedLine(lineNumber, newIndentation),
      );

  String _processTokens(String line, List<ReindentLineToken>? tokens) {
    if (tokens == null || tokens.isEmpty) return line;
    final StringBuffer result = StringBuffer();
    int index = 0;
    while (index < line.length) {
      final int tokenType = tokenTypeAt(tokens, index);
      int end = index + 1;
      while (end < line.length && tokenTypeAt(tokens, end) == tokenType) {
        end++;
      }
      final String tokenText = line.substring(index, end);
      result.write(
        _shouldRemoveBrackets(tokenType)
            ? stripBrackets(tokenText, brackets)
            : tokenText,
      );
      index = end;
    }
    return result.toString();
  }
}

/// The standard token type covering [charIndex] (0-based), defaulting to
/// `Other`. Tokens are expected in ascending [ReindentLineToken.startIndex]
/// order, like the upstream line token array.
int tokenTypeAt(List<ReindentLineToken> tokens, int charIndex) {
  int type = ReindentTokenType.other;
  for (final ReindentLineToken token in tokens) {
    if (token.startIndex > charIndex) break;
    type = token.tokenType;
  }
  return type;
}

/// 1:1: `getProcessedTokens`' bracket removal (`text.replace(bracketsRegExp, '')`).
String stripBrackets(String text, List<String> brackets) {
  if (brackets.isEmpty) return text;
  final StringBuffer result = StringBuffer();
  int index = 0;
  while (index < text.length) {
    bool matched = false;
    for (final String bracket in brackets) {
      if (bracket.isNotEmpty && text.startsWith(bracket, index)) {
        index += bracket.length;
        matched = true;
        break;
      }
    }
    if (!matched) {
      result.write(text[index]);
      index++;
    }
  }
  return result.toString();
}

bool _shouldRemoveBrackets(int tokenType) =>
    tokenType == ReindentTokenType.string ||
    tokenType == ReindentTokenType.regex ||
    tokenType == ReindentTokenType.comment;

/// 1:1: `ShiftCommand.shiftIndent(line, column, tabSize, indentSize,
/// insertSpaces)` for the reindent use (`column = indentation.length + count`).
String shiftIndent(
  String indentation, {
  required int tabSize,
  required int indentSize,
  required bool insertSpaces,
  int count = 1,
}) {
  final int visibleColumn = _visibleColumn(indentation, tabSize, count);
  if (insertSpaces) {
    final int desiredTabStop = nextIndentTabStop(visibleColumn, indentSize);
    return ' ' * desiredTabStop;
  }
  final int desiredTabStop = nextRenderTabStop(visibleColumn, tabSize);
  return '\t' * (desiredTabStop ~/ tabSize);
}

/// 1:1: `ShiftCommand.unshiftIndent(...)`.
String unshiftIndent(
  String indentation, {
  required int tabSize,
  required int indentSize,
  required bool insertSpaces,
  int count = 1,
}) {
  final int visibleColumn = _visibleColumn(indentation, tabSize, count);
  if (insertSpaces) {
    final int desiredTabStop = prevIndentTabStop(visibleColumn, indentSize);
    return ' ' * desiredTabStop;
  }
  final int desiredTabStop = prevRenderTabStop(visibleColumn, tabSize);
  return '\t' * (desiredTabStop ~/ tabSize);
}

/// 1:1: `CursorColumns.nextRenderTabStop` (0-based visible columns).
int nextRenderTabStop(int visibleColumn, int tabSize) =>
    visibleColumn + tabSize - visibleColumn % tabSize;

/// 1:1: `CursorColumns.nextIndentTabStop`.
int nextIndentTabStop(int visibleColumn, int indentSize) =>
    nextRenderTabStop(visibleColumn, indentSize);

/// 1:1: `CursorColumns.prevRenderTabStop`.
int prevRenderTabStop(int column, int tabSize) =>
    column - 1 - (column - 1) % tabSize < 0
    ? 0
    : column - 1 - (column - 1) % tabSize;

/// 1:1: `CursorColumns.prevIndentTabStop`.
int prevIndentTabStop(int column, int indentSize) =>
    prevRenderTabStop(column, indentSize);

/// 1:1: `CursorColumns.visibleColumnFromColumn(indentation, length + count,
/// tabSize)`: the visible width of [indentation], with the extra [count]
/// columns counted as one visible column each.
int _visibleColumn(String indentation, int tabSize, int count) {
  int result = 0;
  for (int i = 0; i < indentation.length; i++) {
    if (indentation.codeUnitAt(i) == 0x09 /* tab */ ) {
      result = nextRenderTabStop(result, tabSize);
    } else {
      result++;
    }
  }
  return result + (count - 1);
}

/// 1:1: `doesLineStartWithString(model, lineNumber)`.
///
/// Lines that start inside a string token keep their indentation untouched
/// (issue #209859): reindenting the inside of a multi-line string would corrupt
/// its contents.
bool doesLineStartWithString(List<ReindentLineToken>? tokens) {
  if (tokens == null) return false;
  return tokenTypeAt(tokens, 0) == ReindentTokenType.string;
}

/// 1:1: `getReindentEditOperations` (`contrib/indentation/common/indentation.ts`).
///
/// Returns one [ReindentEdit] per line in `[startLineNumber, endLineNumber]`
/// whose leading whitespace differs from the indentation derived from the
/// language's indentation rules; an empty list means "already reindented".
List<ReindentEdit> getReindentEditOperations(
  Document model, {
  required IndentationRules? indentationRules,
  required int tabSize,
  required bool insertSpaces,
  List<String> brackets = const <String>[],
  ReindentLineTokensProvider? lineTokens,
  int startLineNumber = 1,
  int? endLineNumber,
}) {
  if (indentationRules == null) return const <ReindentEdit>[];
  if (model.getLineCount() == 1 && model.getLineMaxColumn(1) == 1) {
    // Model is empty.
    return const <ReindentEdit>[];
  }

  final IndentRulesSupport indentRulesSupport = IndentRulesSupport(
    indentationRules,
  );
  final ProcessedIndentRulesSupport processed = ProcessedIndentRulesSupport(
    model,
    indentRulesSupport,
    brackets: brackets,
    lineTokens: lineTokens,
  );
  final int indentSize = tabSize;
  int start = startLineNumber;
  int end = endLineNumber ?? model.getLineCount();
  if (end > model.getLineCount()) end = model.getLineCount();

  // Skip `unIndentedLinePattern` lines.
  while (start <= end) {
    if (!processed.shouldIgnore(start)) break;
    start++;
  }
  if (start > end - 1) return const <ReindentEdit>[];

  // Indentation being passed to lines below.
  //
  // Calculate indentation for the first line. If there is no passed-in
  // indentation, we use the indentation of the first line as base.
  final String currentLineText = model.getLineContent(start);
  String globalIndent = getLeadingWhitespace(currentLineText);
  // `idealIndentForNextLine` doesn't equal `globalIndent` when there is a line
  // matching `indentNextLinePattern`.
  String idealIndentForNextLine = globalIndent;

  if (processed.shouldIncrease(start)) {
    idealIndentForNextLine = shiftIndent(
      idealIndentForNextLine,
      tabSize: tabSize,
      indentSize: indentSize,
      insertSpaces: insertSpaces,
    );
    globalIndent = shiftIndent(
      globalIndent,
      tabSize: tabSize,
      indentSize: indentSize,
      insertSpaces: insertSpaces,
    );
  } else if (processed.shouldIndentNextLine(start)) {
    idealIndentForNextLine = shiftIndent(
      idealIndentForNextLine,
      tabSize: tabSize,
      indentSize: indentSize,
      insertSpaces: insertSpaces,
    );
  }

  start++;

  final List<ReindentEdit> indentEdits = <ReindentEdit>[];
  // Calculate indentation adjustment for all following lines.
  for (int lineNumber = start; lineNumber <= end; lineNumber++) {
    if (doesLineStartWithString(lineTokens?.call(lineNumber))) {
      continue;
    }
    final String text = model.getLineContent(lineNumber);
    final String oldIndentation = getLeadingWhitespace(text);
    final String currentIdealIndent = idealIndentForNextLine;

    if (processed.shouldDecrease(lineNumber, currentIdealIndent)) {
      idealIndentForNextLine = unshiftIndent(
        idealIndentForNextLine,
        tabSize: tabSize,
        indentSize: indentSize,
        insertSpaces: insertSpaces,
      );
      globalIndent = unshiftIndent(
        globalIndent,
        tabSize: tabSize,
        indentSize: indentSize,
        insertSpaces: insertSpaces,
      );
    }

    if (oldIndentation != idealIndentForNextLine) {
      indentEdits.add(
        ReindentEdit(
          lineNumber: lineNumber,
          startColumn: 1,
          endColumn: oldIndentation.length + 1,
          text: normalizeIndentation(
            idealIndentForNextLine,
            indentSize,
            insertSpaces,
          ),
        ),
      );
    }

    // Calculate idealIndentForNextLine.
    if (processed.shouldIgnore(lineNumber)) {
      // In reindent phase, if the line matches `unIndentedLinePattern` we
      // inherit indentation from above lines but don't change globalIndent
      // and idealIndentForNextLine.
      continue;
    } else if (processed.shouldIncrease(lineNumber, currentIdealIndent)) {
      globalIndent = shiftIndent(
        globalIndent,
        tabSize: tabSize,
        indentSize: indentSize,
        insertSpaces: insertSpaces,
      );
      idealIndentForNextLine = globalIndent;
    } else if (processed.shouldIndentNextLine(lineNumber, currentIdealIndent)) {
      idealIndentForNextLine = shiftIndent(
        idealIndentForNextLine,
        tabSize: tabSize,
        indentSize: indentSize,
        insertSpaces: insertSpaces,
      );
    } else {
      idealIndentForNextLine = globalIndent;
    }
  }

  return indentEdits;
}
