// TypeScript / JavaScript tokenizer.
//
// Mirrors the Monarch definitions shipped by Monaco 0.57:
//   * `src/languages/definitions/typescript/typescript.ts`
//   * `src/languages/definitions/javascript/javascript.ts`
//     (JavaScript reuses the TypeScript tokenizer with its own keyword set and
//      `.js` postfix)
//
// Covered constructs:
//   * keywords (`const`, `var`, `function`, `return`, `if`, `number`,
//     `undefined`, ...), identifiers, class/type names (`type.identifier`);
//   * line comments, block comments, JSDoc comments (`comment.doc`), with
//     multi-line comment state carried between lines;
//   * single/double quoted strings (`string`, with `string.escape` /
//     `string.escape.invalid` subcategories), unterminated ones
//     (`string.invalid`, matching Monarch's `([^"\\]|\\.)*$` rule), template
//     literals (`string` + `delimiter.bracket` for `${`/`}`, multi-line);
//   * numbers (`number`, `number.float`, `number.hex`, `number.binary`,
//     `number.octal`);
//   * bracket/operator tokens: `{`/`}` -> `delimiter.bracket`, `(`/`)` ->
//     `delimiter.parenthesis`, `[`/`]` -> `delimiter.square`, bare `<`/`>` ->
//     `delimiter.angle`, operators from Monarch's operator list -> `delimiter`,
//     `;`/`,`/`.` -> `delimiter`.
//   * regex literals detected with Monarch's lookahead heuristic and split
//     into `regexp`, `regexp.escape`, `regexp.escape.control`,
//     `regexp.invalid` and `keyword.other` (flags) tokens.
//
// Deliberate approximations relative to a full Monarch interpreter (none of
// them are exercised by the captured tokenization reference):
//   * a nested template literal inside a `${...}` expression is consumed as a
//     string without tracking its own interpolation;
//   * inside a regex character class, a few Monarch control-flow edge cases
//     (for example an unterminated `[` range) fall back to plain `regexp`
//     characters.

import '../language/tokenization/tokenization_types.dart';

/// Tokenizer modes carried across line boundaries.
enum ScriptMode {
  /// Normal code.
  normal,

  /// Inside a `/* ... */` or `/** ... */` comment.
  blockComment,

  /// Inside a template literal (between `` ` `` and `` ` ``).
  template,

  /// Inside the `${ ... }` expression of a template literal.
  templateExpression,
}

/// Immutable state carried between TypeScript/JavaScript lines.
class ScriptTokenizerState extends TokenizerState {
  const ScriptTokenizerState({
    this.mode = ScriptMode.normal,
    this.commentToken = 'comment',
    this.expressionBraceDepth = 0,
  });

  final ScriptMode mode;

  /// `comment` or `comment.doc` while [mode] is [ScriptMode.blockComment].
  final String commentToken;

  /// Open `{` count inside a `${ ... }` template expression.
  final int expressionBraceDepth;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is ScriptTokenizerState &&
      other.mode == mode &&
      other.commentToken == commentToken &&
      other.expressionBraceDepth == expressionBraceDepth;

  @override
  bool operator ==(Object other) =>
      other is ScriptTokenizerState && equals(other);

  @override
  int get hashCode => Object.hash(mode, commentToken, expressionBraceDepth);

  @override
  String toString() =>
      'ScriptTokenizerState(mode: ${mode.name}, commentToken: $commentToken, '
      'expressionBraceDepth: $expressionBraceDepth)';
}

/// Tokenizer for a TypeScript-like language: keywords, comments, strings,
/// numbers, bracket subcategories and operators.
class ScriptTokenizer
    extends StatefulTokenizationSupport<ScriptTokenizerState> {
  const ScriptTokenizer({
    required this.languageId,
    required this.tokenPostfix,
    required this.keywords,
  });

  @override
  final String languageId;

  @override
  final String tokenPostfix;

  /// Language keywords; identifiers in this set become `keyword` tokens.
  final Set<String> keywords;

  @override
  ScriptTokenizerState get initialState => const ScriptTokenizerState();

  // Monarch operators list from typescript.ts (`language.operators`).
  static const Set<String> _operators = <String>{
    '<=',
    '>=',
    '==',
    '!=',
    '===',
    '!==',
    '=>',
    '+',
    '-',
    '**',
    '*',
    '/',
    '%',
    '++',
    '--',
    '<<',
    '</',
    '>>',
    '>>>',
    '&',
    '|',
    '^',
    '!',
    '~',
    '&&',
    '||',
    '??',
    '?',
    ':',
    '=',
    '+=',
    '-=',
    '*=',
    '**=',
    '/=',
    '%=',
    '<<=',
    '>>=',
    '>>>=',
    '&=',
    '|=',
    '^=',
    '@',
  };

  // Monarch `symbols: /[=><!~?:&|+\-*\/\^%]+/`.
  static const String _symbolChars = '=><!~?:&|+-*/^%';

  static final RegExp _hexNumber = RegExp(
    r'0[xX][0-9a-fA-F](?:_*[0-9a-fA-F])*n?',
  );
  static final RegExp _binaryNumber = RegExp(r'0[bB][01](?:_*[01])*n?');
  static final RegExp _octalNumber = RegExp(r'0[oO]?[0-7](?:_*[0-7])*n?');
  static final RegExp _floatExponent = RegExp(
    r'[0-9](?:_*[0-9])*[eE][+-]?[0-9](?:_*[0-9])*',
  );
  static final RegExp _floatDecimal = RegExp(
    r'[0-9](?:_*[0-9])*\.[0-9](?:_*[0-9])*(?:[eE][+-]?[0-9](?:_*[0-9])*)?',
  );
  static final RegExp _integerNumber = RegExp(r'[0-9](?:_*[0-9])*n?');

  /// Monarch `escapes`: `\\(?:[abfnrtv\\"']|x[0-9A-Fa-f]{1,4}|u[0-9A-Fa-f]{4}|U[0-9A-Fa-f]{8})`.
  static final RegExp _escapePattern = RegExp(
    r'''\\(?:[abfnrtv\\"']|x[0-9A-Fa-f]{1,4}|u[0-9A-Fa-f]{4}|U[0-9A-Fa-f]{8})''',
  );

  /// Monarch `regexpesc`:
  /// `\\(?:[bBdDfnrstvwWn0\\\/]|@regexpctl|c[A-Z]|x[0-9a-fA-F]{2}|u[0-9a-fA-F]{4})`
  /// with `@regexpctl` = `[(){}\[\]\$\^|\-*+?\.]`.
  static final RegExp _regexpEscapePattern = RegExp(
    r'''\\(?:[bBdDfnrstvwWn0\\/]|[(){}\[\]\$\^|\-*+?\.]|c[A-Z]|x[0-9a-fA-F]{2}|u[0-9a-fA-F]{4})''',
  );

  /// Monarch `regexpctl` characters.
  static const String _regexpControlChars = '(){}[]\$^|-*+?.';

  /// Monarch's `(\{)(\d+(?:,\d*)?)(\})` quantifier rule.
  static final RegExp _regexpQuantifier = RegExp(r'\{[0-9]+(?:,[0-9]*)?\}');

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    ScriptTokenizerState state,
  ) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: tokenPostfix,
    );
    final int length = line.length;
    int i = 0;
    ScriptMode mode = state.mode;
    String commentToken = state.commentToken;
    int braceDepth = state.expressionBraceDepth;

    while (i < length) {
      // Continue a block/JSDoc comment from a previous line.
      if (mode == ScriptMode.blockComment) {
        final int close = line.indexOf('*/', i);
        if (close < 0) {
          builder.add(i, length, commentToken);
          i = length;
          break;
        }
        builder.add(i, close + 2, commentToken);
        i = close + 2;
        mode = ScriptMode.normal;
        commentToken = 'comment';
        continue;
      }

      // Continue a template literal from a previous line (or right after a
      // closing `}` of a `${...}` expression).
      if (mode == ScriptMode.template) {
        final ({int next, ScriptMode mode}) scan = _scanTemplate(
          line,
          i,
          builder,
        );
        i = scan.next;
        mode = scan.mode;
        if (mode == ScriptMode.templateExpression) braceDepth = 0;
        continue;
      }

      final String char = line[i];

      // `{` / `}` inside a template expression also track the expression's
      // own brace nesting; outside expressions they are plain brackets.
      if (char == '{') {
        builder.add(i, i + 1, 'delimiter.bracket');
        if (mode == ScriptMode.templateExpression) braceDepth++;
        i++;
        continue;
      }
      if (char == '}') {
        builder.add(i, i + 1, 'delimiter.bracket');
        i++;
        if (mode == ScriptMode.templateExpression) {
          if (braceDepth == 0) {
            mode = ScriptMode.template;
          } else {
            braceDepth--;
          }
        }
        continue;
      }

      // Whitespace is unscoped.
      if (char == ' ' ||
          char == '\t' ||
          char == '\r' ||
          char == '\n' ||
          char == '\f') {
        i++;
        continue;
      }

      // Comments and regex literals.
      if (char == '/' && i + 1 < length) {
        final String next = line[i + 1];
        if (next == '/') {
          builder.add(i, length, 'comment');
          i = length;
          break;
        }
        if (next == '*') {
          final bool isDoc =
              line.startsWith('/**', i) && !line.startsWith('/**/', i);
          final String type = isDoc ? 'comment.doc' : 'comment';
          final int close = line.indexOf('*/', i + 2);
          if (close < 0) {
            builder.add(i, length, type);
            mode = ScriptMode.blockComment;
            commentToken = type;
            i = length;
            break;
          }
          builder.add(i, close + 2, type);
          i = close + 2;
          continue;
        }
        if (_looksLikeRegex(line, i)) {
          // Monarch's lookahead only decides whether the `/` opens a regexp;
          // the `regexp`/`regexrange` states then find the real closing `/`
          // (so a `/` inside `[...]` does not end the literal). If no closing
          // slash exists, the regexp state consumes to the end of the line.
          final ({int closeSlash, int flagsStart, int end})? scanned =
              _findRegexClose(line, i);
          final int closeSlash = scanned?.closeSlash ?? length;
          final int flagsStart = scanned?.flagsStart ?? length;
          final int end = scanned?.end ?? length;
          _tokenizeRegex(line, i, closeSlash, flagsStart, end, builder);
          i = end;
          continue;
        }
      }

      // Strings.
      if (char == '"' || char == "'") {
        final int end = _tokenizeQuoted(line, i, char, builder);
        if (end < 0) {
          // Unterminated single/double quoted string: Monarch emits
          // `string.invalid` for the rest of the line and does not enter a
          // multi-line string state.
          builder.add(i, length, 'string.invalid');
          i = length;
          break;
        }
        i = end;
        continue;
      }

      if (char == '`') {
        if (mode == ScriptMode.templateExpression) {
          // Nested template literal inside an expression: consume as a
          // string without tracking its interpolation.
          final int end = _scanNestedTemplate(line, i);
          builder.add(i, end, 'string');
          i = end;
          continue;
        }
        final ({int next, ScriptMode mode}) scan = _scanTemplate(
          line,
          i,
          builder,
          openingBacktick: true,
        );
        i = scan.next;
        mode = scan.mode;
        if (mode == ScriptMode.templateExpression) braceDepth = 0;
        continue;
      }

      // Bracket subcategories (root's `{`/`}` handled above; `@brackets`
      // resolves `()` and `[]` from Monarch's default bracket table).
      if (char == '(' || char == ')') {
        builder.add(i, i + 1, 'delimiter.parenthesis');
        i++;
        continue;
      }
      if (char == '[' || char == ']') {
        builder.add(i, i + 1, 'delimiter.square');
        i++;
        continue;
      }
      if (char == '<' || char == '>') {
        final bool followedBySymbol =
            i + 1 < length && _symbolChars.contains(line[i + 1]);
        if (!followedBySymbol) {
          builder.add(i, i + 1, 'delimiter.angle');
          i++;
          continue;
        }
      }

      // Numbers.
      if (_isDigit(char)) {
        final int end = _scanNumber(line, i, builder);
        i = end;
        continue;
      }

      // Identifiers, keywords and type/class names.
      if (_isIdentifierStart(char) ||
          (char == '#' &&
              i + 1 < length &&
              _isLowerIdentifierStart(line[i + 1]))) {
        int end = char == '#' ? i + 2 : i + 1;
        while (end < length && _isIdentifierPart(line[end])) {
          end++;
        }
        final String word = line.substring(i, end);
        final String first = char == '#' ? word[1] : word[0];
        if (_isUpper(first)) {
          builder.add(i, end, 'type.identifier');
        } else if (keywords.contains(word)) {
          builder.add(i, end, 'keyword');
        } else {
          builder.add(i, end, 'identifier');
        }
        i = end;
        continue;
      }

      // `;`, `,`, `.` are plain delimiters.
      if (char == ';' || char == ',' || char == '.') {
        builder.add(i, i + 1, 'delimiter');
        i++;
        continue;
      }

      // Operator runs: `@symbols` + `@operators` cases in Monarch.
      if (_symbolChars.contains(char)) {
        int end = i + 1;
        while (end < length && _symbolChars.contains(line[end])) {
          end++;
        }
        final String run = line.substring(i, end);
        if (_operators.contains(run)) {
          builder.add(i, end, 'delimiter');
        }
        i = end;
        continue;
      }

      // No Monarch rule matched this character; Monarch emits its
      // `defaultToken`, which is `invalid` for TypeScript/JavaScript.
      builder.add(i, i + 1, 'invalid');
      i++;
    }

    final ScriptTokenizerState endState = ScriptTokenizerState(
      mode: mode,
      commentToken: mode == ScriptMode.blockComment ? commentToken : 'comment',
      expressionBraceDepth: mode == ScriptMode.templateExpression
          ? braceDepth
          : 0,
    );
    return TokenizationLineResult(tokens: builder.build(), endState: endState);
  }

  /// Scans a template literal chunk starting at [start].
  ///
  /// [start] is either an opening backtick in normal mode ([openingBacktick]
  /// true) or the first character of a template continuation (false). Emits
  /// `string` chunks and, for `${`, a `delimiter.bracket` token. Returns the
  /// next index and the mode after the chunk.
  ({int next, ScriptMode mode}) _scanTemplate(
    String line,
    int start,
    TokenLineBuilder builder, {
    bool openingBacktick = false,
  }) {
    final int length = line.length;
    // When called on an opening backtick, `start` is the opening delimiter
    // itself and scanning starts after it; a continuation chunk starts at
    // `start` and may begin with the closing backtick.
    int i = openingBacktick ? start + 1 : start;
    int chunkStart = start;
    while (i < length) {
      final String char = line[i];
      if (char == '\\') {
        // Monarch string_backtick: `@escapes` -> string.escape, `\\.` ->
        // string.escape.invalid.
        if (i > chunkStart) builder.add(chunkStart, i, 'string');
        final Match? escape = _escapePattern.matchAsPrefix(line, i);
        if (escape != null) {
          builder.add(i, escape.end, 'string.escape');
          i = escape.end;
        } else if (i + 1 >= length) {
          // A trailing backslash matches no rule; Monarch emits defaultToken.
          builder.add(i, length, 'invalid');
          i = length;
        } else {
          builder.add(i, i + 2, 'string.escape.invalid');
          i += 2;
        }
        chunkStart = i;
        continue;
      }
      if (char == '`') {
        builder.add(chunkStart, i + 1, 'string');
        return (next: i + 1, mode: ScriptMode.normal);
      }
      if (char == r'$') {
        if (i + 1 < length && line[i + 1] == '{') {
          builder.add(chunkStart, i, 'string');
          builder.add(i, i + 2, 'delimiter.bracket');
          return (next: i + 2, mode: ScriptMode.templateExpression);
        }
        // Monarch's string_backtick rules have no match for a lone `$`
        // (`[^\\`$]+` excludes it), so the lexer emits its `defaultToken`,
        // which is `invalid` for TypeScript/JavaScript.
        builder.add(chunkStart, i, 'string');
        builder.add(i, i + 1, 'invalid');
        i++;
        chunkStart = i;
        continue;
      }
      i++;
    }
    builder.add(chunkStart, length, 'string');
    return (next: length, mode: ScriptMode.template);
  }

  /// Consumes a nested template literal inside a `${...}` expression without
  /// tracking its own `${...}`; returns the index after its closing backtick
  /// (or the line end).
  int _scanNestedTemplate(String line, int start) {
    final int length = line.length;
    int i = start + 1;
    while (i < length) {
      final String char = line[i];
      if (char == '\\') {
        i += 2;
        continue;
      }
      if (char == '`') return i + 1;
      i++;
    }
    return length;
  }

  /// Tokenizes a `"` or `'` string starting at [start] (the opening quote).
  ///
  /// Mirrors Monarch's `string_double`/`string_single` states: quote and plain
  /// runs are `string`, valid escapes are `string.escape`, other backslash
  /// sequences are `string.escape.invalid`. Returns the index after the
  /// closing quote, or -1 when the string is not terminated on this line
  /// (the caller then emits `string.invalid` for the rest of the line).
  int _tokenizeQuoted(
    String line,
    int start,
    String quote,
    TokenLineBuilder builder,
  ) {
    final int length = line.length;
    int i = start + 1;
    int closeQuote = -1;
    while (i < length) {
      final String char = line[i];
      if (char == '\\') {
        i += 2;
        continue;
      }
      if (char == quote) {
        closeQuote = i;
        break;
      }
      i++;
    }
    if (closeQuote < 0) return -1;
    final int end = closeQuote + 1;
    builder.add(start, start + 1, 'string');
    i = start + 1;
    int chunkStart = i;
    while (i < closeQuote) {
      if (line[i] == '\\') {
        if (i > chunkStart) builder.add(chunkStart, i, 'string');
        final Match? escape = _escapePattern.matchAsPrefix(line, i);
        int escapeEnd = escape != null ? escape.end : i + 2;
        if (escapeEnd > closeQuote) escapeEnd = closeQuote;
        builder.add(
          i,
          escapeEnd,
          escape != null ? 'string.escape' : 'string.escape.invalid',
        );
        i = escapeEnd;
        chunkStart = i;
        continue;
      }
      i++;
    }
    if (i > chunkStart) builder.add(chunkStart, i, 'string');
    builder.add(closeQuote, end, 'string');
    return end;
  }

  /// Tokenizes a regex literal `/<body>/<flags>` with Monarch's `regexp` and
  /// `regexrange` states.
  ///
  /// [closeSlash] is the index of the closing `/`, [flagsStart] is the first
  /// flag character (just past the closing slash) and [end] is the end of the
  /// flags.
  void _tokenizeRegex(
    String line,
    int start,
    int closeSlash,
    int flagsStart,
    int end,
    TokenLineBuilder builder,
  ) {
    // Opening `/` (token `regexp`, bracket open).
    builder.add(start, start + 1, 'regexp');
    int i = start + 1;
    bool inRange = false;
    while (i < closeSlash) {
      final String char = line[i];
      if (inRange) {
        // Monarch `regexrange`: `-` control, `^` invalid, @regexpesc escape,
        // `[^\]]` regexp, `\]` control + pop.
        if (char == ']') {
          builder.add(i, i + 1, 'regexp.escape.control');
          inRange = false;
          i++;
          continue;
        }
        if (char == '-') {
          builder.add(i, i + 1, 'regexp.escape.control');
          i++;
          continue;
        }
        if (char == '^') {
          builder.add(i, i + 1, 'regexp.invalid');
          i++;
          continue;
        }
        if (char == '\\') {
          final Match? escape = _regexpEscapePattern.matchAsPrefix(line, i);
          if (escape != null && escape.end <= closeSlash) {
            builder.add(i, escape.end, 'regexp.escape');
            i = escape.end;
            continue;
          }
          // Unrecognized escape in a range: `[^\]]` consumes the backslash.
          builder.add(i, i + 1, 'regexp');
          i++;
          continue;
        }
        builder.add(i, i + 1, 'regexp');
        i++;
        continue;
      }

      // Monarch `regexp` state.
      if (char == '\\') {
        final Match? escape = _regexpEscapePattern.matchAsPrefix(line, i);
        if (escape != null && escape.end <= closeSlash) {
          builder.add(i, escape.end, 'regexp.escape');
          i = escape.end;
          continue;
        }
        // `\\\.` -> regexp.invalid; any other unrecognized `\x` falls to
        // `\\.` -> regexp.invalid.
        final int invalidEnd = i + 2 <= closeSlash ? i + 2 : closeSlash;
        builder.add(i, invalidEnd, 'regexp.invalid');
        i = invalidEnd;
        continue;
      }
      if (char == '[') {
        // `(\[)(\^?)(?=(?:[^\]\\\/]|\\.)+)` -> control token(s), then
        // `regexrange`. The lookahead requires at least one range character
        // (not `]`, `\` or `/`, or an escaped pair) after `[` / `[^`.
        int j = i + 1;
        if (j < closeSlash && line[j] == '^') j++;
        if (_regexRangeLookahead(line, j)) {
          // `[` and optional `^` are adjacent control tokens and merge.
          builder.add(i, j, 'regexp.escape.control');
          i = j;
          inRange = true;
          continue;
        }
        builder.add(i, i + 1, 'regexp.escape.control');
        i++;
        continue;
      }
      if (char == '{') {
        final Match? quantifier = _regexpQuantifier.matchAsPrefix(line, i);
        if (quantifier != null && quantifier.end <= closeSlash) {
          // Three adjacent control tokens (`{`, digits, `}`) merge upstream.
          builder.add(i, quantifier.end, 'regexp.escape.control');
          i = quantifier.end;
          continue;
        }
        builder.add(i, i + 1, 'regexp.escape.control');
        i++;
        continue;
      }
      if (char == '(' &&
          i + 2 < closeSlash &&
          line[i + 1] == '?' &&
          (line[i + 2] == ':' || line[i + 2] == '=' || line[i + 2] == '!')) {
        // `(\()(\?:|\?=|\?!)`: two adjacent control tokens, merged upstream.
        builder.add(i, i + 3, 'regexp.escape.control');
        i += 3;
        continue;
      }
      if (_regexpControlChars.contains(char)) {
        builder.add(i, i + 1, 'regexp.escape.control');
        i++;
        continue;
      }
      builder.add(i, i + 1, 'regexp');
      i++;
    }
    // Closing `/` is a `regexp` token; flags are `keyword.other`.
    builder.add(closeSlash, flagsStart, 'regexp');
    if (end > flagsStart) {
      builder.add(flagsStart, end, 'keyword.other');
    }
  }

  /// Scans a number at [start] and emits its token; returns the next index.
  int _scanNumber(String line, int start, TokenLineBuilder builder) {
    Match? match = _hexNumber.matchAsPrefix(line, start);
    if (match != null) {
      builder.add(start, match.end, 'number.hex');
      return match.end;
    }
    match = _binaryNumber.matchAsPrefix(line, start);
    if (match != null) {
      builder.add(start, match.end, 'number.binary');
      return match.end;
    }
    // Octal rule in Monarch is `0[oO]?(@octaldigits)n?`: a leading `0` followed
    // by at least one octal digit, so a lone `0` is a plain number.
    match = _octalNumber.matchAsPrefix(line, start);
    if (match != null) {
      builder.add(start, match.end, 'number.octal');
      return match.end;
    }
    match = _floatExponent.matchAsPrefix(line, start);
    if (match != null) {
      builder.add(start, match.end, 'number.float');
      return match.end;
    }
    match = _floatDecimal.matchAsPrefix(line, start);
    if (match != null) {
      builder.add(start, match.end, 'number.float');
      return match.end;
    }
    match = _integerNumber.matchAsPrefix(line, start);
    if (match != null) {
      builder.add(start, match.end, 'number');
      return match.end;
    }
    // Should not happen for a digit start; treat as a one-character text gap.
    return start + 1;
  }

  /// Finds the real closing `/` of a regex literal starting at [start],
  /// respecting escapes and `[...]` character classes (the regexp state's
  /// `regexrange` behavior). Returns null when the literal is not closed on
  /// this line.
  ({int closeSlash, int flagsStart, int end})? _findRegexClose(
    String line,
    int start,
  ) {
    final int length = line.length;
    int i = start + 1;
    bool inRange = false;
    while (i < length) {
      final String char = line[i];
      if (char == '\\') {
        i += 2;
        continue;
      }
      if (inRange) {
        if (char == ']') inRange = false;
        i++;
        continue;
      }
      if (char == '[') {
        int j = i + 1;
        if (j < length && line[j] == '^') j++;
        if (_regexRangeLookahead(line, j)) inRange = true;
        i++;
        continue;
      }
      if (char == '/') {
        int flagsEnd = i + 1;
        while (flagsEnd < length && 'dgimsuy'.contains(line[flagsEnd])) {
          flagsEnd++;
        }
        return (closeSlash: i, flagsStart: i + 1, end: flagsEnd);
      }
      i++;
    }
    return null;
  }

  /// Monarch's regexrange-start lookahead: `(?=(?:[^\]\\\/]|\\.)+)`.
  ///
  /// [index] points just after `[` (or after `[^`). The lookahead passes when
  /// the next item is an escaped pair or a character other than `]`, `\`, `/`.
  static bool _regexRangeLookahead(String line, int index) {
    if (index >= line.length) return false;
    final String char = line[index];
    if (char == '\\') return index + 1 < line.length;
    return char != ']' && char != '/';
  }

  /// Monarch regex-literal lookahead:
  /// `\/(?=([^\\\/]|\\.)+\/([dgimsuy]*)(\s*)(\.|;|,|\)|\]|\}|$))`.
  ///
  /// Returns whether the `/` at [start] opens a regex literal. The closing
  /// slash used for tokenization is found separately by [_findRegexClose].
  bool _looksLikeRegex(String line, int start) {
    final int length = line.length;
    int i = start + 1;
    bool hasContent = false;
    while (i < length) {
      final String char = line[i];
      if (char == '\\') {
        i += 2;
        hasContent = true;
        continue;
      }
      if (char == '/') {
        if (!hasContent) return false;
        int flagsEnd = i + 1;
        while (flagsEnd < length && 'dgimsuy'.contains(line[flagsEnd])) {
          flagsEnd++;
        }
        int after = flagsEnd;
        while (after < length && (line[after] == ' ' || line[after] == '\t')) {
          after++;
        }
        final bool terminated =
            after >= length || '.;,)]}'.contains(line[after]);
        return terminated;
      }
      i++;
      hasContent = true;
    }
    return false;
  }

  static bool _isDigit(String char) {
    final int code = char.codeUnitAt(0);
    return code >= 0x30 && code <= 0x39;
  }

  static bool _isLowerIdentifierStart(String char) {
    final int code = char.codeUnitAt(0);
    return (code >= 0x61 && code <= 0x7A) || code == 0x5F || code == 0x24;
  }

  static bool _isIdentifierStart(String char) {
    final int code = char.codeUnitAt(0);
    return _isLowerIdentifierStart(char) || (code >= 0x41 && code <= 0x5A);
  }

  static bool _isUpper(String char) {
    final int code = char.codeUnitAt(0);
    return code >= 0x41 && code <= 0x5A;
  }

  static bool _isIdentifierPart(String char) {
    return _isIdentifierStart(char) || _isDigit(char);
  }
}

/// TypeScript tokenizer (`keyword.ts`, `delimiter.parenthesis.ts`, ...).
class TypeScriptTokenizer extends ScriptTokenizer {
  const TypeScriptTokenizer()
    : super(
        languageId: 'typescript',
        tokenPostfix: 'ts',
        keywords: _typescriptKeywords,
      );
}

/// JavaScript tokenizer (`keyword.js`, `delimiter.parenthesis.js`, ...).
class JavaScriptTokenizer extends ScriptTokenizer {
  const JavaScriptTokenizer()
    : super(
        languageId: 'javascript',
        tokenPostfix: 'js',
        keywords: _javascriptKeywords,
      );
}

// Keywords from `src/languages/definitions/typescript/typescript.ts`.
const Set<String> _typescriptKeywords = <String>{
  'abstract',
  'any',
  'as',
  'asserts',
  'bigint',
  'boolean',
  'break',
  'case',
  'catch',
  'class',
  'continue',
  'const',
  'constructor',
  'debugger',
  'declare',
  'default',
  'delete',
  'do',
  'else',
  'enum',
  'export',
  'extends',
  'false',
  'finally',
  'for',
  'from',
  'function',
  'get',
  'if',
  'implements',
  'import',
  'in',
  'infer',
  'instanceof',
  'interface',
  'is',
  'keyof',
  'let',
  'module',
  'namespace',
  'never',
  'new',
  'null',
  'number',
  'object',
  'out',
  'package',
  'private',
  'protected',
  'public',
  'override',
  'readonly',
  'require',
  'global',
  'return',
  'satisfies',
  'set',
  'static',
  'string',
  'super',
  'switch',
  'symbol',
  'this',
  'throw',
  'true',
  'try',
  'type',
  'typeof',
  'undefined',
  'unique',
  'unknown',
  'var',
  'void',
  'while',
  'with',
  'yield',
  'async',
  'await',
  'of',
};

// Keywords from `src/languages/definitions/javascript/javascript.ts`.
const Set<String> _javascriptKeywords = <String>{
  'break',
  'case',
  'catch',
  'class',
  'continue',
  'const',
  'constructor',
  'debugger',
  'default',
  'delete',
  'do',
  'else',
  'export',
  'extends',
  'false',
  'finally',
  'for',
  'from',
  'function',
  'get',
  'if',
  'import',
  'in',
  'instanceof',
  'let',
  'new',
  'null',
  'return',
  'set',
  'static',
  'super',
  'switch',
  'symbol',
  'this',
  'throw',
  'true',
  'try',
  'typeof',
  'undefined',
  'var',
  'void',
  'while',
  'with',
  'yield',
  'async',
  'await',
  'of',
};
