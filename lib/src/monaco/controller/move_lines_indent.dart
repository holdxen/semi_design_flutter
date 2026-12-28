// Auto-indentation support for `editor.action.moveLinesUpAction` /
// `editor.action.moveLinesDownAction`.
//
// Port of the indentation half of Upstream
// `src/vs/editor/contrib/linesOperations/browser/moveLinesCommand.ts`
// together with the helpers it calls:
//  * `common/languages/autoIndent.ts` (`getGoodIndentForLine`,
//    `getInheritIndentForLine`)
//  * `common/languages/enterAction.ts` (`getEnterAction`)
//  * `common/languages/supports/onEnter.ts` (`OnEnterSupport`)
//  * `common/languages/supports/indentRules.ts` (`IndentRulesSupport`)
//  * `contrib/indentation/common/indentUtils.ts` (`getSpaceCnt`,
//    `generateIndent`)
//  * `common/commands/shiftCommand.ts` (`shiftIndent`, `unshiftIndent`)
//
// Port notes / deliberate scope:
//  * Upstream runs the indentation rules against tokenized text (so that
//    brackets inside comments/strings are ignored) and per-language scopes.
//    This port has no tokenization in the move-lines path, so raw line content
//    is used, like the other controller indentation helpers.
//  * `isCheapToTokenize` and mixed-language checks from
//    `MoveLinesCommand.shouldAutoIndent` collapse into "autoIndent is full and
//    the language has `indentationRules`" (wave166: verified 1:1 against
//    VS Code HEAD bfbf12b35b9 — `moveLinesCommand.ts:367-383` returns false at
//    line 368 when `_autoIndent < EditorAutoIndentStrategy.Full`, so `advanced`
//    never reaches `matchEnterRule` / `getGoodIndentForLine`; the
//    `getInheritIndentForLine` / `getGoodIndentForLine` early returns
//    (`autoIndent.ts:82,227`) and the `OnEnterSupport` thresholds
//    `>= Advanced` for onEnterRules (`onEnter.ts:54`) and `>= Brackets` for
//    the bracket branches (`onEnter.ts:82,95`) match the port's checks:
//    `enabled` (line 102), onEnterRules (line 452), bracket branches (line 485),
//    `_getInheritIndentForLine` (line 647) and `_getGoodIndentForLine`
//    (line 729)).
//  * `autoIndent` default difference (recorded, not changed): VS Code desktop
//    registers `autoIndent` with default `'full'` (`editorOptions.ts:6272-6274`
//    → `EditorAutoIndentStrategy.Full`); the port keeps
//    `MonacoAutoIndent.advanced` (3) to follow the captured Monaco standalone
//    value (`docs/monaco_parity/reference/defaults.json` → 3;
//    `options_registry.dart` `autoIndent` note). With the default the
//    move-lines auto-indentation path is off until a caller selects `full`;
//    `test/monaco/controller/move_lines_auto_indent_levels_test.dart` pins
//    every level.
//  * The upstream tests use the language configuration `indentationRules`,
//    `brackets` and `onEnterRules`; all three are read from the registered
//    [LanguageConfiguration].
//  * Upstream `ResolvedLanguageConfiguration.onEnter` returns null when the
//    language has none of `brackets` / `indentationRules` / `onEnterRules`
//    (`languageConfigurationRegistry.ts:373-378,425-434`, `_onEnterSupport`
//    null). `MoveLinesIndentSupport.resolvedOnEnter` ports that boundary and
//    is called by `_getEnterAction` (`enterAction.ts:31-34`),
//    `_getGoodIndentForLine` (`autoIndent.ts:256`) and the controller's
//    `goodIndentForLine` (`monaco_editor_controller.dart` `_PasteIndentContext`).
//    JS truthiness is preserved (`[]` is truthy, so explicit `brackets: []` or
//    `onEnterRules: []` still construct `OnEnterSupport`). Direct
//    `onEnterSupport` calls model the `OnEnterSupport` class method itself
//    (non-null once constructed) and therefore do not apply the gate; its
//    `opts.brackets = opts.brackets || [defaults]` also follows JS truthiness
//    so only an undeclared (`null`) brackets list falls back to the defaults.
import '../language/language_configuration.dart';
import 'reindent_operations.dart';
import 'editor_options.dart';

/// 1:1 port of `moveLinesCommand.ts`'s indentation helpers for one move
/// operation. The caller supplies the original document's line accessor; the
/// "virtual model" used by the upstream indentation search is reproduced with
/// line-mapping closures.
class MoveLinesIndentSupport {
  MoveLinesIndentSupport({
    required this.configuration,
    required this.autoIndent,
    required this.tabSize,
    required this.insertSpaces,
    required this.lineCount,
    required this.lineContent,
    this.lineTokens,
  });

  final LanguageConfiguration? configuration;
  final MonacoAutoIndent autoIndent;
  final int tabSize;
  final bool insertSpaces;
  final int lineCount;
  final String Function(int lineNumber) lineContent;

  /// `ITextModel.tokenization.getLineTokens` for the lines enter rules are
  /// evaluated against, or null when the language has no tokenizer. Upstream
  /// `MoveLinesCommand` wraps the model so `getEnterAction` reads tokens
  /// (`moveLinesCommand.ts:49-50`) and `IndentationContextProcessor`
  /// strips the language's brackets from string/comment/regex regions
  /// (`indentationLineProcessor.ts:202-227`) before `onEnter` matching.
  final List<ReindentLineToken>? Function(int lineNumber)? lineTokens;

  IndentationRules? get _rules => configuration?.indentationRules;

  /// `MoveLinesCommand.shouldAutoIndent`: only `autoIndent: full` honours
  /// indentation / onEnter rules, and only when the language defines
  /// `indentationRules` (upstream `indentRulesSupport !== null`).
  ///
  /// Upstream `moveLinesCommand.ts:367-383`: the first check is
  /// `this._autoIndent < EditorAutoIndentStrategy.Full` (line 368), i.e.
  /// `advanced` and below skip the whole move-lines indentation path even
  /// though `OnEnterSupport` would honour `onEnterRules` at `advanced`
  /// (`onEnter.ts:54`). The port's `== full` is equivalent for the five-value
  /// enum (`MonacoAutoIndent.index` mirrors `EditorAutoIndentStrategy`,
  /// `editorOptions.ts:42-48`).
  bool get enabled =>
      autoIndent == MonacoAutoIndent.full && _rules != null;

  /// Applies [offset] spaces to every line of a moving block. Returns the new
  /// line contents and whether the upstream `_moveEndLineSelectionShrink`
  /// adjustment applies.
  ({List<String> lines, bool shrink}) adjustBlock({
    required int startLine,
    required int endLine,
    required int endColumn,
    int offset = 0,
  }) {
    final List<String> lines = <String>[];
    bool shrink = false;
    for (int i = startLine; i <= endLine; i++) {
      final String content = lineContent(i);
      final String originalIndent = _leadingWhitespace(content);
      final String newIndent = _generateIndent(
        _spaceCnt(originalIndent) + offset,
      );
      lines.add(newIndent + content.substring(originalIndent.length));
      if (newIndent != originalIndent &&
          i == endLine &&
          endColumn <= originalIndent.length + 1 &&
          newIndent.isEmpty) {
        shrink = true;
      }
    }
    return (lines: lines, shrink: shrink);
  }

  /// Moving the block down one line (`isMovingDown` branch of
  /// `MoveLinesCommand.getEditOperations`). Returns the text to insert before
  /// the block (the moved line with its possibly adjusted indentation) and the
  /// space-count offset to apply to the block itself.
  ({String insertingText, int blockOffset}) moveDown({
    required int startLine,
    required int endLine,
    required String movingLineText,
  }) {
    if (!enabled) {
      return (insertingText: movingLineText, blockOffset: 0);
    }
    final int movingLineNumber = endLine + 1;
    String insertingText = movingLineText;
    int blockOffset = 0;

    final int? movingLineMatch = _matchEnterRule(
      line: movingLineNumber,
      oneLineAbove: startLine - 1,
    );
    if (movingLineMatch != null) {
      // If `s.startLineNumber - 1` matches an onEnter rule, honor it.
      final String oldIndentation = _leadingWhitespace(
        lineContent(movingLineNumber),
      );
      final int newSpaceCnt = movingLineMatch + _spaceCnt(oldIndentation);
      final String newIndentation = _generateIndent(newSpaceCnt);
      insertingText = newIndentation + _trimStart(movingLineText);
    } else {
      // No enter rule matches; check the language's indentation rules.
      String virtualContent(int lineNumber) => lineNumber == startLine
          ? lineContent(movingLineNumber)
          : lineContent(lineNumber);
      final String? indentOfMovingLine = _getGoodIndentForLine(
        virtualContent,
        startLine,
      );
      if (indentOfMovingLine != null) {
        final String oldIndentation = _leadingWhitespace(
          lineContent(movingLineNumber),
        );
        final int newSpaceCnt = _spaceCnt(indentOfMovingLine);
        final int oldSpaceCnt = _spaceCnt(oldIndentation);
        if (newSpaceCnt != oldSpaceCnt) {
          insertingText =
              _generateIndent(newSpaceCnt) + _trimStart(movingLineText);
        }
      }
    }

    final int? ret = _matchEnterRuleMovingDown(
      line: startLine,
      futureAboveLineNumber: movingLineNumber,
      futureAboveLineText: insertingText,
    );
    if (ret != null) {
      if (ret != 0) blockOffset = ret;
    } else {
      // It doesn't match onEnter rules; check indentation rules for the block.
      int mapLine(int lineNumber) {
        if (lineNumber == startLine) return movingLineNumber;
        if (lineNumber >= startLine + 1 && lineNumber <= endLine + 1) {
          return lineNumber - 1;
        }
        return lineNumber;
      }

      String virtualContent(int lineNumber) => lineNumber == startLine
          ? insertingText
          : lineContent(mapLine(lineNumber));
      final String? newIndentOfMovingBlock = _getGoodIndentForLine(
        virtualContent,
        startLine + 1,
      );
      if (newIndentOfMovingBlock != null) {
        final String oldIndentation = _leadingWhitespace(
          lineContent(startLine),
        );
        final int newSpaceCnt = _spaceCnt(newIndentOfMovingBlock);
        final int oldSpaceCnt = _spaceCnt(oldIndentation);
        if (newSpaceCnt != oldSpaceCnt) {
          blockOffset = newSpaceCnt - oldSpaceCnt;
        }
      }
    }
    return (insertingText: insertingText, blockOffset: blockOffset);
  }

  /// Moving the block up one line (`!isMovingDown` branch). Only the moving
  /// block is re-indented; the line moving below it keeps its indentation.
  int moveUpBlockOffset({required int startLine, required int endLine}) {
    if (!enabled) return 0;
    final int movingLineNumber = startLine - 1;
    final int? ret = _matchEnterRule(
      line: startLine,
      oneLineAbove: startLine - 2,
    );
    if (ret != null) return ret;
    String virtualContent(int lineNumber) => lineNumber == movingLineNumber
        ? lineContent(startLine)
        : lineContent(lineNumber);
    final String? indentOfFirstLine = _getGoodIndentForLine(
      virtualContent,
      movingLineNumber,
    );
    if (indentOfFirstLine != null) {
      final String oldIndentation = _leadingWhitespace(lineContent(startLine));
      final int newSpaceCnt = _spaceCnt(indentOfFirstLine);
      final int oldSpaceCnt = _spaceCnt(oldIndentation);
      if (newSpaceCnt != oldSpaceCnt) return newSpaceCnt - oldSpaceCnt;
    }
    return 0;
  }

  // -------------------------------------------------------------------------
  // `MoveLinesCommand.parseEnterResult` / `matchEnterRule` /
  // `matchEnterRuleMovingDown`
  // -------------------------------------------------------------------------

  int? _matchEnterRule({required int line, required int oneLineAbove}) {
    int validPrecedingLine = oneLineAbove;
    while (validPrecedingLine >= 1) {
      final String content = lineContent(validPrecedingLine);
      if (_lastNonWhitespaceIndex(content) >= 0) break;
      validPrecedingLine--;
    }
    if (validPrecedingLine < 1 || line > lineCount) return null;
    final ({OnEnterAction action, String appendText, int removeText, String indentation})?
        enter = _getEnterAction(
      lineNumber: validPrecedingLine,
      column: lineContent(validPrecedingLine).length + 1,
    );
    return _parseEnterResult(line: line, enter: enter);
  }

  int? _matchEnterRuleMovingDown({
    required int line,
    required int futureAboveLineNumber,
    required String futureAboveLineText,
  }) {
    if (_lastNonWhitespaceIndex(futureAboveLineText) >= 0) {
      final int maxColumn = lineContent(futureAboveLineNumber).length + 1;
      final ({OnEnterAction action, String appendText, int removeText, String indentation})?
          enter = _getEnterAction(
        lineNumber: futureAboveLineNumber,
        column: maxColumn,
      );
      return _parseEnterResult(line: line, enter: enter);
    }
    int validPrecedingLine = line - 1;
    while (validPrecedingLine >= 1) {
      final String lineText = lineContent(validPrecedingLine);
      if (_lastNonWhitespaceIndex(lineText) >= 0) break;
      validPrecedingLine--;
    }
    if (validPrecedingLine < 1 || line > lineCount) return null;
    final ({OnEnterAction action, String appendText, int removeText, String indentation})?
        enter = _getEnterAction(
      lineNumber: validPrecedingLine,
      column: lineContent(validPrecedingLine).length + 1,
    );
    return _parseEnterResult(line: line, enter: enter);
  }

  int? _parseEnterResult({
    required int line,
    required ({OnEnterAction action, String appendText, int removeText, String indentation})?
        enter,
  }) {
    if (enter == null) return null;
    String enterPrefix = enter.indentation;
    switch (enter.action) {
      case OnEnterAction.none:
      case OnEnterAction.indent:
        enterPrefix = enter.indentation + enter.appendText;
      case OnEnterAction.indentOutdent:
        enterPrefix = enter.indentation;
      case OnEnterAction.outdent:
        enterPrefix = _unshiftIndent(enter.indentation) + enter.appendText;
    }
    final String movingLineText = lineContent(line);
    if (_trimStart(movingLineText).contains(_trimStart(enterPrefix))) {
      final String oldIndentation = _leadingWhitespace(lineContent(line));
      String newIndentation = _leadingWhitespace(enterPrefix);
      if (_shouldDecrease(lineContent(line))) {
        newIndentation = _unshiftIndent(newIndentation);
      }
      final int newSpaceCnt = _spaceCnt(newIndentation);
      final int oldSpaceCnt = _spaceCnt(oldIndentation);
      return newSpaceCnt - oldSpaceCnt;
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // `enterAction.ts` / `supports/onEnter.ts`
  // -------------------------------------------------------------------------

  /// `IndentationLineProcessor.getProcessedTokens` applied to one line: the
  /// language's bracket pairs are removed from string/comment/regex spans so
  /// bracket matching and enter-rule patterns see the "logical" text
  /// (`indentationLineProcessor.ts:202-227`). Returns the raw text when the
  /// language has no tokenizer.
  ///
  /// [column] splits the line into the before/after halves upstream passes to
  /// `onEnter` (`enterAction.ts:29-31`); the split is on the *raw* coordinates
  /// because stripping only removes characters inside those spans.
  String _processedText(int lineNumber, int column, {bool after = false}) {
    final String content = lineContent(lineNumber);
    final List<ReindentLineToken>? tokens = lineTokens?.call(lineNumber);
    if (tokens == null) {
      return after ? content.substring(column - 1) : content.substring(0, column - 1);
    }
    // `bracketsNew.getBracketRegExp` matches either side of every pair.
    final List<String> bracketChars = <String>[];
    for (final CharacterPair pair in configuration?.brackets ?? const <CharacterPair>[]) {
      bracketChars.add(pair.open);
      bracketChars.add(pair.close);
    }
    final List<bool> keep = List<bool>.filled(content.length, true);
    for (int i = 0; i < tokens.length; i++) {
      final ReindentLineToken token = tokens[i];
      if (token.tokenType != ReindentTokenType.comment &&
          token.tokenType != ReindentTokenType.string &&
          token.tokenType != ReindentTokenType.regex) {
        continue;
      }
      // Runs extend while the type matches (upstream token streams are
      // run-length encoded the same way).
      int end = i + 1 < tokens.length && tokens[i + 1].tokenType == token.tokenType
          ? tokens[i + 1].startIndex
          : content.length;
      for (int j = token.startIndex; j < end && j < content.length; j++) {
        if (bracketChars.contains(content[j])) keep[j] = false;
      }
    }
    final StringBuffer out = StringBuffer();
    for (int i = after ? column - 1 : 0;
        i < content.length && (after || i < column - 1);
        i++) {
      if (keep[i]) out.write(content[i]);
    }
    return out.toString();
  }

  ({OnEnterAction action, String appendText, int removeText, String indentation})?
      _getEnterAction({
    required int lineNumber,
    required int column,
  }) {
    // Upstream `getEnterAction` (`enterAction.ts:24-33`) evaluates the enter
    // rules against `IndentationContextProcessor.getProcessedTokenContextAroundRange`
    // output: string/comment/regex regions have the language's brackets
    // stripped (`indentationLineProcessor.ts:202-227`). Without a tokenizer the
    // port keeps the raw text (documented deviation: upstream would use
    // `nullTokenize`'s whole-line `Other` token, which strips nothing).
    final String content = lineContent(lineNumber);
    final String previousLineText = lineNumber > 1
        ? _processedText(lineNumber - 1, lineContent(lineNumber - 1).length + 1)
        : '';
    final String beforeEnterText =
        _processedText(lineNumber, column);
    final String afterEnterText =
        _processedText(lineNumber, column, after: true);
    final ({OnEnterAction action, String? appendText, int? removeText})? result =
        resolvedOnEnter(
      previousLineText: previousLineText,
      beforeEnterText: beforeEnterText,
      afterEnterText: afterEnterText,
    );
    if (result == null) return null;

    final OnEnterAction indentAction = result.action;
    String appendText = result.appendText ?? '';
    final int removeText = result.removeText ?? 0;
    if (appendText.isEmpty) {
      if (indentAction == OnEnterAction.indent ||
          indentAction == OnEnterAction.indentOutdent) {
        appendText = '\t';
      } else {
        appendText = '';
      }
    } else if (indentAction == OnEnterAction.indent) {
      appendText = '\t$appendText';
    }

    String indentation = _leadingWhitespace(content);
    if (indentation.length > column - 1) {
      indentation = indentation.substring(0, column - 1);
    }
    if (removeText > 0) {
      final int end = indentation.length - removeText;
      indentation = end <= 0 ? '' : indentation.substring(0, end);
    }
    return (
      action: indentAction,
      appendText: appendText,
      removeText: removeText,
      indentation: indentation,
    );
  }

  /// Port of `ResolvedLanguageConfiguration.onEnter`
  /// (`languageConfigurationRegistry.ts:425-434`): returns `null` without
  /// evaluating `OnEnterSupport` when upstream's `_onEnterSupport` would be
  /// null (`:373-378`), i.e. when [configuration] is `null` (unregistered /
  /// plaintext language whose upstream `underlyingConfig` is `{}`) or when
  /// none of `brackets` / `indentationRules` / `onEnterRules` is declared.
  ///
  /// Gate truthiness matches JavaScript: explicit `brackets: []` or
  /// `onEnterRules: []` is truthy and still runs [onEnterSupport]. Upstream
  /// callers (`getEnterAction` `enterAction.ts:33-34`, `EnterOperation._enter`
  /// `cursorTypeEditOperations.ts:598-666`, `getGoodIndentForLine`
  /// `autoIndent.ts:256-285`) handle that `null` by falling back to their
  /// non-enter-rule indentation path.
  ({OnEnterAction action, String? appendText, int? removeText})?
      resolvedOnEnter({
    required String previousLineText,
    required String beforeEnterText,
    required String afterEnterText,
  }) {
    final LanguageConfiguration? config = configuration;
    if (config == null || !config.hasOnEnterSupportSource) return null;
    return onEnterSupport(
      previousLineText: previousLineText,
      beforeEnterText: beforeEnterText,
      afterEnterText: afterEnterText,
    );
  }

  /// Upstream `OnEnterSupport.onEnter(autoIndent, previousLineText,
  /// beforeEnterText, afterEnterText)`.
  ///
  /// Extracted from the private helper so the upstream `onEnter.test.ts`
  /// evidence can call the port's `OnEnterSupport` equivalent directly (the
  /// caller `_getEnterAction` passes the same named arguments).
  ///
  /// [brackets] is upstream's `opts.brackets` (null = not supplied, so the
  /// defaults apply); [configuration] supplies `onEnterRules` and, when
  /// [brackets] is null, the language's `brackets`.
  ({OnEnterAction action, String? appendText, int? removeText})?
      onEnterSupport({
    required String previousLineText,
    required String beforeEnterText,
    required String afterEnterText,
    List<CharacterPair>? brackets,
  }) {
    // (1) onEnterRules, only at autoIndent >= advanced.
    if (autoIndent.index >= MonacoAutoIndent.advanced.index) {
      for (final OnEnterRule rule
          in configuration?.onEnterRules ?? const <OnEnterRule>[]) {
        if (!matchesRulePattern(
          rule.afterPattern,
          beforeEnterText,
          rule.afterPatternFlags,
        )) {
          continue;
        }
        if (!matchesRulePattern(
          rule.beforePattern,
          afterEnterText,
          rule.beforePatternFlags,
        )) {
          continue;
        }
        if (!matchesRulePattern(
          rule.previousLineText,
          previousLineText,
          rule.previousLineFlags,
        )) {
          continue;
        }
        return (
          action: rule.action,
          appendText: rule.appendText,
          removeText: rule.removeText,
        );
      }
    }
    // (2) Special indent-outdent, and (4) open-bracket logic, both gated on
    // autoIndent >= brackets.
    if (autoIndent.index >= MonacoAutoIndent.brackets.index) {
      // Upstream `opts.brackets = opts.brackets || [['(',')'],['{','}'],['[',']']]`
      // (`onEnter.ts:28-34`). JS `||` falls back only for `undefined`/`null`;
      // an explicit empty list `[]` is truthy and leaves `_brackets` empty.
      final List<CharacterPair> effectiveBrackets = brackets ??
          configuration?.declaredBrackets ??
          const <CharacterPair>[
            CharacterPair('(', ')'),
            CharacterPair('{', '}'),
            CharacterPair('[', ']'),
          ];
      final List<({String open, String close, RegExp openRe, RegExp closeRe})>
          processed = <({String open, String close, RegExp openRe, RegExp closeRe})>[];
      for (final CharacterPair pair in effectiveBrackets) {
        if (pair.open.isEmpty || pair.close.isEmpty) continue;
        final RegExp? openRe = createOpenBracketRegExp(pair.open);
        final RegExp? closeRe = createCloseBracketRegExp(pair.close);
        if (openRe == null || closeRe == null) continue;
        processed.add((
          open: pair.open,
          close: pair.close,
          openRe: openRe,
          closeRe: closeRe,
        ));
      }
      if (beforeEnterText.isNotEmpty && afterEnterText.isNotEmpty) {
        for (final ({String open, String close, RegExp openRe, RegExp closeRe})
            bracket in processed) {
          if (bracket.openRe.hasMatch(beforeEnterText) &&
              bracket.closeRe.hasMatch(afterEnterText)) {
            return (action: OnEnterAction.indentOutdent, appendText: null, removeText: null);
          }
        }
      }
      if (beforeEnterText.isNotEmpty) {
        for (final ({String open, String close, RegExp openRe, RegExp closeRe})
            bracket in processed) {
          if (bracket.openRe.hasMatch(beforeEnterText)) {
            return (action: OnEnterAction.indent, appendText: null, removeText: null);
          }
        }
      }
    }
    return null;
  }

  static String escapeRegExpCharacters(String value) {
    return value.replaceAllMapped(
      RegExp(r'[\\\{\}\*\+\?\|\^\$\.\[\]\(\)]'),
      (Match match) => '\\${match[0]}',
    );
  }

  static bool isWordCharCode(int code) =>
      (code >= 0x30 && code <= 0x39) ||
      (code >= 0x41 && code <= 0x5A) ||
      (code >= 0x61 && code <= 0x7A) ||
      code == 0x5F;

  static RegExp? createOpenBracketRegExp(String bracket) {
    String str = escapeRegExpCharacters(bracket);
    if (str.isNotEmpty && !isWordCharCode(str.codeUnitAt(0))) {
      // `/\B/.test(firstChar)` is true for non-word characters; only word
      // characters get a leading word boundary.
    } else {
      str = '\\b$str';
    }
    str += r'\s*$';
    try {
      return RegExp(str);
    } on FormatException {
      return null;
    }
  }

  static RegExp? createCloseBracketRegExp(String bracket) {
    String str = escapeRegExpCharacters(bracket);
    if (str.isEmpty || isWordCharCode(str.codeUnitAt(str.length - 1))) {
      str = '$str\\b';
    }
    str = '^\\s*$str';
    try {
      return RegExp(str);
    } on FormatException {
      return null;
    }
  }

  // -------------------------------------------------------------------------
  // `autoIndent.ts` (`getInheritIndentForLine`, `getGoodIndentForLine`) and
  // `supports/indentRules.ts`
  // -------------------------------------------------------------------------

  bool _shouldIncrease(String text) => _matches(
    _rules?.increaseIndentPattern,
    text,
    _rules?.increaseIndentFlags ?? '',
  );

  bool _shouldDecrease(String text) => _matches(
    _rules?.decreaseIndentPattern,
    text,
    _rules?.decreaseIndentFlags ?? '',
  );

  bool _shouldIndentNextLine(String text) => _matches(
    _rules?.indentNextLinePattern,
    text,
    _rules?.indentNextLineFlags ?? '',
  );

  bool _shouldIgnore(String text) => _matches(
    _rules?.unIndentedLinePattern,
    text,
    _rules?.unIndentedLineFlags ?? '',
  );

  int _getIndentMetadata(String text) {
    int ret = 0;
    if (_shouldIncrease(text)) ret += _indentIncreaseMask;
    if (_shouldDecrease(text)) ret += _indentDecreaseMask;
    if (_shouldIndentNextLine(text)) ret += _indentNextLineMask;
    if (_shouldIgnore(text)) ret += _indentUnindentMask;
    return ret;
  }

  static const int _indentIncreaseMask = 0x1;
  static const int _indentDecreaseMask = 0x2;
  static const int _indentNextLineMask = 0x4;
  static const int _indentUnindentMask = 0x8;

  int _getPrecedingValidLine(
    String Function(int lineNumber) content,
    int lineNumber,
  ) {
    int resultLineNumber = -1;
    for (int lastLineNumber = lineNumber - 1;
        lastLineNumber >= 1;
        lastLineNumber--) {
      final String text = content(lastLineNumber);
      if (_shouldIgnore(text) ||
          RegExp(r'^\s+$').hasMatch(text) ||
          text.isEmpty) {
        resultLineNumber = lastLineNumber;
        continue;
      }
      return lastLineNumber;
    }
    // Upstream returns -1 here; `resultLineNumber` only documents the last
    // skipped line and is not observable.
    assert(resultLineNumber <= lineNumber);
    return -1;
  }

  ({String indentation, OnEnterAction? action, int? line})?
      _getInheritIndentForLine(
    String Function(int lineNumber) content,
    int lineNumber,
  ) {
    if (autoIndent.index < MonacoAutoIndent.full.index) return null;
    if (_rules == null) return null;
    if (lineNumber <= 1) {
      return (indentation: '', action: null, line: null);
    }
    // Use no indent if this is the first non-blank line.
    for (int priorLineNumber = lineNumber - 1;
        priorLineNumber > 0;
        priorLineNumber--) {
      if (content(priorLineNumber).isNotEmpty) break;
      if (priorLineNumber == 1) {
        return (indentation: '', action: null, line: null);
      }
    }

    final int precedingUnIgnoredLine = _getPrecedingValidLine(
      content,
      lineNumber,
    );
    if (precedingUnIgnoredLine < 0) {
      return null;
    }
    if (precedingUnIgnoredLine < 1) {
      return (indentation: '', action: null, line: null);
    }

    final String precedingContent = content(precedingUnIgnoredLine);
    final String precedingIndent = _leadingWhitespace(precedingContent);
    if (_shouldIncrease(precedingContent) ||
        _shouldIndentNextLine(precedingContent)) {
      return (
        indentation: precedingIndent,
        action: OnEnterAction.indent,
        line: precedingUnIgnoredLine,
      );
    }
    if (_shouldDecrease(precedingContent)) {
      return (
        indentation: precedingIndent,
        action: null,
        line: precedingUnIgnoredLine,
      );
    }
    if (precedingUnIgnoredLine == 1) {
      return (
        indentation: precedingIndent,
        action: null,
        line: precedingUnIgnoredLine,
      );
    }

    final int previousLine = precedingUnIgnoredLine - 1;
    final int previousLineIndentMetadata = _getIndentMetadata(
      content(previousLine),
    );
    if ((previousLineIndentMetadata &
                (_indentIncreaseMask | _indentDecreaseMask)) ==
            0 &&
        (previousLineIndentMetadata & _indentNextLineMask) != 0) {
      int stopLine = 0;
      for (int i = previousLine - 1; i > 0; i--) {
        if (_shouldIndentNextLine(content(i))) continue;
        stopLine = i;
        break;
      }
      return (
        indentation: _leadingWhitespace(content(stopLine + 1)),
        action: null,
        line: stopLine + 1,
      );
    }
    return (
      indentation: precedingIndent,
      action: null,
      line: precedingUnIgnoredLine,
    );
  }

  String? _getGoodIndentForLine(
    String Function(int lineNumber) content,
    int lineNumber,
  ) {
    if (autoIndent.index < MonacoAutoIndent.full.index) return null;
    if (_rules == null) return null;

    final ({String indentation, OnEnterAction? action, int? line})? indent =
        _getInheritIndentForLine(content, lineNumber);
    if (indent == null) return null;

    final int? inheritLine = indent.line;
    if (inheritLine != null) {
      // Apply the enter action as long as there are only whitespace lines
      // between the inherited line and this line.
      bool shouldApplyEnterRules = true;
      for (int inBetweenLine = inheritLine;
          inBetweenLine < lineNumber - 1;
          inBetweenLine++) {
        if (!RegExp(r'^\s*$').hasMatch(content(inBetweenLine))) {
          shouldApplyEnterRules = false;
          break;
        }
      }
      if (shouldApplyEnterRules) {
        final ({OnEnterAction action, String? appendText, int? removeText})?
            enterResult = resolvedOnEnter(
          previousLineText: '',
          beforeEnterText: content(inheritLine),
          afterEnterText: '',
        );
        if (enterResult != null) {
          String indentation = _leadingWhitespace(content(inheritLine));
          final int removeText = enterResult.removeText ?? 0;
          if (removeText > 0) {
            final int end = indentation.length - removeText;
            indentation = end <= 0 ? '' : indentation.substring(0, end);
          }
          if (enterResult.action == OnEnterAction.indent ||
              enterResult.action == OnEnterAction.indentOutdent) {
            indentation = _shiftIndent(indentation);
          } else if (enterResult.action == OnEnterAction.outdent) {
            indentation = _unshiftIndent(indentation);
          }
          if (_shouldDecrease(content(lineNumber))) {
            indentation = _unshiftIndent(indentation);
          }
          final String appendText = enterResult.appendText ?? '';
          if (appendText.isNotEmpty) indentation += appendText;
          return _leadingWhitespace(indentation);
        }
      }
    }

    if (_shouldDecrease(content(lineNumber))) {
      return indent.action == OnEnterAction.indent
          ? indent.indentation
          : _unshiftIndent(indent.indentation);
    }
    return indent.action == OnEnterAction.indent
        ? _shiftIndent(indent.indentation)
        : indent.indentation;
  }

  // -------------------------------------------------------------------------
  // Low-level string / indentation helpers
  // -------------------------------------------------------------------------

  bool _matches(String? pattern, String text, [String flags = '']) {
    if (pattern == null || pattern.isEmpty) return false;
    return languageRegexHasMatch(pattern, text, flags);
  }

  /// OnEnterRule patterns are optional upstream; an unset/empty pattern
  /// matches everything.
  bool matchesRulePattern(String? pattern, String text, [String flags = '']) {
    if (pattern == null || pattern.isEmpty) return true;
    return _matches(pattern, text, flags);
  }

  static int _lastNonWhitespaceIndex(String value) {
    for (int i = value.length - 1; i >= 0; i--) {
      final int c = value.codeUnitAt(i);
      if (c != 0x20 && c != 0x09) return i;
    }
    return -1;
  }

  static String _leadingWhitespace(String content) {
    int end = 0;
    while (end < content.length &&
        (content.codeUnitAt(end) == 0x20 || content.codeUnitAt(end) == 0x09)) {
      end++;
    }
    return content.substring(0, end);
  }

  static String _trimStart(String value) =>
      value.replaceFirst(RegExp(r'^\s+'), '');

  int _spaceCnt(String value) {
    int spacesCnt = 0;
    for (int i = 0; i < value.length; i++) {
      spacesCnt += value.codeUnitAt(i) == 0x09 ? tabSize : 1;
    }
    return spacesCnt;
  }

  String _generateIndent(int spacesCnt) {
    int count = spacesCnt < 0 ? 0 : spacesCnt;
    final StringBuffer result = StringBuffer();
    if (!insertSpaces) {
      final int tabsCnt = count ~/ tabSize;
      count = count % tabSize;
      for (int i = 0; i < tabsCnt; i++) {
        result.write('\t');
      }
    }
    for (int i = 0; i < count; i++) {
      result.write(' ');
    }
    return result.toString();
  }

  int _visibleColumn(String value) {
    int result = 0;
    for (int i = 0; i < value.length; i++) {
      if (value.codeUnitAt(i) == 0x09) {
        result = result + tabSize - result % tabSize;
      } else {
        result++;
      }
    }
    return result;
  }

  int _nextIndentTabStop(int visibleColumn, int indentSize) =>
      visibleColumn + indentSize - visibleColumn % indentSize;

  int _prevIndentTabStop(int column, int indentSize) {
    final int value = column - 1 - (column - 1) % indentSize;
    return value < 0 ? 0 : value;
  }

  String _shiftIndent(String indentation) {
    final int contentStartVisibleColumn = _visibleColumn(indentation);
    final int desiredTabStop = _nextIndentTabStop(
      contentStartVisibleColumn,
      tabSize,
    );
    final int indentCount = desiredTabStop ~/ tabSize;
    return insertSpaces ? ' ' * desiredTabStop : '\t' * indentCount;
  }

  String _unshiftIndent(String indentation) {
    final int contentStartVisibleColumn = _visibleColumn(indentation);
    final int desiredTabStop = _prevIndentTabStop(
      contentStartVisibleColumn,
      tabSize,
    );
    final int indentCount = desiredTabStop ~/ tabSize;
    return insertSpaces ? ' ' * desiredTabStop : '\t' * indentCount;
  }
}
