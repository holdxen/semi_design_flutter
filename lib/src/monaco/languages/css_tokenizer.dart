// CSS tokenizer.
//
// Mirrors Monaco 0.57's CSS Monarch definition
// (`src/languages/definitions/css/css.ts`): a state-stack tokenizer whose
// states are selector / selectorBody / ruleValue / selectorAttribute /
// urlDeclaration / declarationBody / keyframeDeclaration / keyframeBody /
// functionArguments plus comment and string states that can span lines.
//
// Token vocabulary follows that definition:
//   * selectors are `tag` (`.a`, `#id`, `div`, `:hover`, `*`, ...);
//   * punctuation `{`, `}`, `[`, `]` is `delimiter.bracket`; `>`, `+`, `,`
//     and value operators are `delimiter`;
//   * a property definition is one `attribute.name` token including its colon
//     (`color:` -> `attribute.name`, matching the upstream regex
//     `[*_]?@identifier@ws:`);
//   * values are `attribute.value` (names/strings), `attribute.value.number`
//     + `attribute.value.unit` (numbers with units), `attribute.value.hex`
//     (`#fff`) and `attribute.value` for function invocations (`rgb(`);
//   * `!important` and at-rules (`@keyframes`, `@media`-style listed rules,
//     `@import`, ...) are `keyword`;
//   * `/* ... */` and `// ...` are `comment`; strings are `string`.
//
// The state stack is carried across lines, so multi-line comments, strings,
// selectors and declaration blocks work without restarting.
//
// Deliberate approximation: CSS nesting inside a declaration block is not
// tokenized as a nested selector (the upstream definition's `selectorbody`
// does not include `@selector` either); unknown characters become unscoped
// text.

import '../language/tokenization/tokenization_types.dart';

/// CSS tokenizer states on the state stack.
enum CssContext {
  selector,
  selectorBody,
  ruleValue,
  selectorAttribute,
  urlDeclaration,
  declarationBody,
  keyframeDeclaration,
  keyframeBody,
  functionArguments,
  comment,
  stringDouble,
  stringSingle,
}

/// Immutable state of the CSS tokenizer: the Monarch state stack.
class CssTokenizerState extends TokenizerState {
  const CssTokenizerState({
    this.stack = const <CssContext>[CssContext.selector],
  });

  /// State stack, outermost first; the last element is the current state.
  final List<CssContext> stack;

  CssContext get current => stack.isEmpty ? CssContext.selector : stack.last;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) {
    if (other is! CssTokenizerState) return false;
    if (other.stack.length != stack.length) return false;
    for (int i = 0; i < stack.length; i++) {
      if (other.stack[i] != stack[i]) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) => other is CssTokenizerState && equals(other);

  @override
  int get hashCode => Object.hashAll(stack);

  @override
  String toString() =>
      'CssTokenizerState(${stack.map((CssContext c) => c.name).join(' > ')})';
}

/// CSS tokenizer matching Monaco's CSS Monarch definition.
class CssTokenizer extends StatefulTokenizationSupport<CssTokenizerState> {
  const CssTokenizer();

  @override
  String get languageId => 'css';

  @override
  String get tokenPostfix => 'css';

  @override
  CssTokenizerState get initialState => const CssTokenizerState();

  static const String _ws = ' \t\r\n\f';

  // css.ts `language.identifier`.
  static final RegExp _identifier = RegExp(
    r'-{0,2}(?:[a-zA-Z_]|\\(?:[0-9a-fA-F]{1,6}\s?|[^0-9a-fA-F]))'
    r'(?:[\w-]|\\(?:[0-9a-fA-F]{1,6}\s?|[^0-9a-fA-F]))*',
  );

  // css.ts `selectorname`: `(\.|#(?=[^{])|%|(@identifier)|:)+`.
  static final RegExp _selectorName = RegExp(
    '(?:\\.|#(?=[^{])|%|${_identifier.pattern}|:)+',
  );

  static final RegExp _number = RegExp(
    r'-?(?:[0-9]*\.)?[0-9]+(?:[eE][+-]?[0-9]+)?',
  );

  static final RegExp _unit = RegExp(
    r'em|ex|ch|rem|fr|vmin|vmax|vw|vh|vm|cm|mm|in|px|pt|pc|deg|grad|rad|turn|s|ms|Hz|kHz|%',
  );

  static final RegExp _hexColor = RegExp(r'#[0-9a-fA-F_]+');

  static final RegExp _functionInvocation = RegExp(
    '(${_identifier.pattern})\\(',
  );

  static final RegExp _functionArgumentName = RegExp(
    r'\$'
    '${_identifier.pattern}'
    r'[ \t\r\n\f]*:',
  );

  static const Set<String> _valueDelimiters = <String>{
    '<',
    '>',
    '=',
    '+',
    '-',
    '*',
    '/',
    '^',
    '|',
    '~',
    ',',
  };

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    CssTokenizerState state,
  ) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: tokenPostfix,
    );
    final int length = line.length;
    final List<CssContext> stack = List<CssContext>.of(
      state.stack.isEmpty
          ? const <CssContext>[CssContext.selector]
          : state.stack,
    );
    int i = 0;

    void push(CssContext context) => stack.add(context);
    void pop() {
      if (stack.length > 1) stack.removeLast();
    }

    while (i < length) {
      final CssContext context = stack.last;

      // Continue a comment from a previous line.
      if (context == CssContext.comment) {
        final int close = line.indexOf('*/', i);
        if (close < 0) {
          builder.add(i, length, 'comment');
          i = length;
          break;
        }
        builder.add(i, close + 2, 'comment');
        i = close + 2;
        pop();
        continue;
      }

      // Continue a string from a previous line.
      if (context == CssContext.stringDouble ||
          context == CssContext.stringSingle) {
        final String quote = context == CssContext.stringDouble ? '"' : "'";
        final ({int end, bool closed}) scan = _scanString(
          line,
          i,
          quote,
          openQuotePending: false,
        );
        builder.add(i, scan.end, 'string');
        i = scan.end;
        if (scan.closed) pop();
        continue;
      }

      // Comments (`//` is not a comment inside an unquoted url(...)).
      if (context != CssContext.urlDeclaration) {
        if (line.startsWith('/*', i)) {
          final int close = line.indexOf('*/', i + 2);
          if (close < 0) {
            builder.add(i, length, 'comment');
            push(CssContext.comment);
            i = length;
            break;
          }
          builder.add(i, close + 2, 'comment');
          i = close + 2;
          continue;
        }
        if (line.startsWith('//', i)) {
          builder.add(i, length, 'comment');
          i = length;
          break;
        }
      }

      // Strings (including the optional `~` prefix in term rules).
      final bool atString =
          line[i] == '"' ||
          line[i] == "'" ||
          ((line[i] == '~') &&
              i + 1 < length &&
              (line[i + 1] == '"' || line[i + 1] == "'"));
      if (atString) {
        final int quoteIndex = line[i] == '~' ? i + 1 : i;
        final String quote = line[quoteIndex];
        final int start = i;
        final ({int end, bool closed}) scan = _scanString(
          line,
          quoteIndex,
          quote,
          openQuotePending: true,
        );
        builder.add(start, scan.end, 'string');
        i = scan.end;
        if (!scan.closed) {
          push(
            quote == '"' ? CssContext.stringDouble : CssContext.stringSingle,
          );
        }
        continue;
      }

      switch (context) {
        case CssContext.selector:
          i = _scanSelector(line, i, builder, push);
          continue;
        case CssContext.selectorBody:
          final int? definition = _matchRuleDefinition(line, i);
          if (definition != null) {
            builder.add(i, definition, 'attribute.name');
            push(CssContext.ruleValue);
            i = definition;
            continue;
          }
          if (line[i] == '}') {
            builder.add(i, i + 1, 'delimiter.bracket');
            pop();
            i++;
            continue;
          }
          i++;
          continue;
        case CssContext.ruleValue:
          if (line.startsWith('!important', i)) {
            builder.add(i, i + 10, 'keyword');
            i += 10;
            continue;
          }
          if (line[i] == ';') {
            builder.add(i, i + 1, 'delimiter');
            pop();
            i++;
            continue;
          }
          if (line[i] == '}') {
            pop();
            continue;
          }
          i = _scanTerm(line, i, builder, push);
          continue;
        case CssContext.selectorAttribute:
          if (line[i] == ']') {
            builder.add(i, i + 1, 'delimiter.bracket');
            pop();
            i++;
            continue;
          }
          i = _scanTerm(line, i, builder, push);
          continue;
        case CssContext.urlDeclaration:
          if (line[i] == ')') {
            builder.add(i, i + 1, 'delimiter.parenthesis');
            pop();
            i++;
            continue;
          }
          // `[^)\r\n]+` -> string.
          int end = i;
          while (end < length &&
              line[end] != ')' &&
              line[end] != '\r' &&
              line[end] != '\n') {
            end++;
          }
          if (end > i) {
            builder.add(i, end, 'string');
            i = end;
          } else {
            i++;
          }
          continue;
        case CssContext.declarationBody:
          if (line[i] == ';') {
            builder.add(i, i + 1, 'delimiter');
            pop();
            i++;
            continue;
          }
          if (line[i] == '}') {
            pop();
            continue;
          }
          i = _scanTerm(line, i, builder, push);
          continue;
        case CssContext.keyframeDeclaration:
          final Match? identifier = _identifier.matchAsPrefix(line, i);
          if (identifier != null) {
            builder.add(i, identifier.end, 'attribute.value');
            i = identifier.end;
            continue;
          }
          if (line[i] == '{') {
            builder.add(i, i + 1, 'delimiter.bracket');
            stack[stack.length - 1] = CssContext.keyframeBody;
            i++;
            continue;
          }
          i++;
          continue;
        case CssContext.keyframeBody:
          if (line[i] == '{') {
            builder.add(i, i + 1, 'delimiter.bracket');
            push(CssContext.selectorBody);
            i++;
            continue;
          }
          if (line[i] == '}') {
            builder.add(i, i + 1, 'delimiter.bracket');
            pop();
            i++;
            continue;
          }
          i = _scanTerm(line, i, builder, push);
          continue;
        case CssContext.functionArguments:
          final Match? argumentName = _functionArgumentName.matchAsPrefix(
            line,
            i,
          );
          if (argumentName != null) {
            builder.add(i, argumentName.end, 'attribute.name');
            i = argumentName.end;
            continue;
          }
          if (line[i] == ',') {
            builder.add(i, i + 1, 'delimiter');
            i++;
            continue;
          }
          if (line[i] == ')') {
            builder.add(i, i + 1, 'attribute.value');
            pop();
            i++;
            continue;
          }
          i = _scanTerm(line, i, builder, push);
          continue;
        case CssContext.comment:
        case CssContext.stringDouble:
        case CssContext.stringSingle:
          // Handled at the top of the loop.
          i++;
          continue;
      }
    }

    final CssTokenizerState endState = CssTokenizerState(
      stack: List<CssContext>.unmodifiable(stack),
    );
    return TokenizationLineResult(tokens: builder.build(), endState: endState);
  }

  /// Scans one selector position in `selector` state.
  int _scanSelector(
    String line,
    int i,
    TokenLineBuilder builder,
    void Function(CssContext) push,
  ) {
    final String char = line[i];
    if (char == '{') {
      builder.add(i, i + 1, 'delimiter.bracket');
      push(CssContext.selectorBody);
      return i + 1;
    }
    if (char == '[') {
      builder.add(i, i + 1, 'delimiter.bracket');
      push(CssContext.selectorAttribute);
      return i + 1;
    }
    if (char == '>' || char == '+' || char == ',') {
      builder.add(i, i + 1, 'delimiter');
      return i + 1;
    }
    if (char == '*') {
      builder.add(i, i + 1, 'tag');
      return i + 1;
    }
    if (char == '@') {
      // At-rules in the upstream `selector` state. Order follows the
      // definition; the longer `-webkit-keyframes` forms are checked first.
      const List<String> keyframeRules = <String>[
        '@-webkit-keyframes',
        '@-moz-keyframes',
        '@-o-keyframes',
        '@keyframes',
      ];
      for (final String rule in keyframeRules) {
        if (line.startsWith(rule, i)) {
          builder.add(i, i + rule.length, 'keyword');
          push(CssContext.keyframeDeclaration);
          return i + rule.length;
        }
      }
      for (final String rule in const <String>[
        '@font-face',
        '@-moz-document',
        '@page',
        '@content',
      ]) {
        if (line.startsWith(rule, i)) {
          builder.add(i, i + rule.length, 'keyword');
          return i + rule.length;
        }
      }
      for (final String rule in const <String>[
        '@charset',
        '@namespace',
        '@import',
      ]) {
        if (line.startsWith(rule, i)) {
          builder.add(i, i + rule.length, 'keyword');
          push(CssContext.declarationBody);
          return i + rule.length;
        }
      }
    }
    // `url-prefix(` / `url(`.
    if (line.startsWith('url-prefix(', i)) {
      builder.add(i, i + 10, 'attribute.value');
      builder.add(i + 10, i + 11, 'delimiter.parenthesis');
      push(CssContext.urlDeclaration);
      return i + 11;
    }
    if (line.startsWith('url(', i)) {
      builder.add(i, i + 3, 'attribute.value');
      builder.add(i + 3, i + 4, 'delimiter.parenthesis');
      push(CssContext.urlDeclaration);
      return i + 4;
    }
    final Match? selector = _selectorName.matchAsPrefix(line, i);
    if (selector != null) {
      builder.add(i, selector.end, 'tag');
      return selector.end;
    }
    return i + 1;
  }

  /// Scans one `term` position (values, attribute selectors, function
  /// arguments, keyframe steps) and emits value tokens.
  int _scanTerm(
    String line,
    int i,
    TokenLineBuilder builder,
    void Function(CssContext) push,
  ) {
    if (line.startsWith('url-prefix(', i)) {
      builder.add(i, i + 10, 'attribute.value');
      builder.add(i + 10, i + 11, 'delimiter.parenthesis');
      push(CssContext.urlDeclaration);
      return i + 11;
    }
    if (line.startsWith('url(', i)) {
      builder.add(i, i + 3, 'attribute.value');
      builder.add(i + 3, i + 4, 'delimiter.parenthesis');
      push(CssContext.urlDeclaration);
      return i + 4;
    }
    final Match? function = _functionInvocation.matchAsPrefix(line, i);
    if (function != null) {
      // `@identifier\(` is one `attribute.value` token including `(`.
      builder.add(i, function.end, 'attribute.value');
      push(CssContext.functionArguments);
      return function.end;
    }
    final Match? number = _number.matchAsPrefix(line, i);
    if (number != null) {
      builder.add(i, number.end, 'attribute.value.number');
      final Match? unit = _unit.matchAsPrefix(line, number.end);
      if (unit != null) {
        builder.add(number.end, unit.end, 'attribute.value.unit');
        return unit.end;
      }
      return number.end;
    }
    if (line[i] == '#') {
      final Match? hex = _hexColor.matchAsPrefix(line, i);
      if (hex != null) {
        final bool followedByWord =
            hex.end < line.length && RegExp(r'\w').hasMatch(line[hex.end]);
        if (!followedByWord) {
          builder.add(i, hex.end, 'attribute.value.hex');
          return hex.end;
        }
      }
    }
    final Match? identifier = _identifier.matchAsPrefix(line, i);
    if (identifier != null) {
      builder.add(i, identifier.end, 'attribute.value');
      return identifier.end;
    }
    if (_valueDelimiters.contains(line[i])) {
      builder.add(i, i + 1, 'delimiter');
      return i + 1;
    }
    return i + 1;
  }

  /// Matches the upstream rule-definition regex
  /// `[*_]?@identifier@ws:(?=(\s|\d|[^{;}]*[;}]))`.
  ///
  /// Returns the end of the matched `attribute.name` token (just past the
  /// colon), or null when this position is not a property definition.
  int? _matchRuleDefinition(String line, int start) {
    final int length = line.length;
    int i = start;
    if (i < length && (line[i] == '*' || line[i] == '_')) i++;
    final Match? identifier = _identifier.matchAsPrefix(line, i);
    if (identifier == null) return null;
    i = identifier.end;
    while (i < length && _ws.contains(line[i])) {
      i++;
    }
    if (i >= length || line[i] != ':') return null;
    final int colonEnd = i + 1;
    if (colonEnd >= length) return null;
    final String next = line[colonEnd];
    if (_ws.contains(next) || _isDigit(next)) return colonEnd;
    int j = colonEnd;
    while (j < length) {
      final String char = line[j];
      if (char == ';' || char == '}') return colonEnd;
      if (char == '{') return null;
      j++;
    }
    return null;
  }

  /// Scans a string starting at [start]; [openQuotePending] is true when
  /// `line[start]` is the opening quote (a `~` prefix may precede it), false
  /// when continuing from a previous line.
  static ({int end, bool closed}) _scanString(
    String line,
    int start,
    String quote, {
    required bool openQuotePending,
  }) {
    final int length = line.length;
    int i = openQuotePending ? start + 1 : start;
    while (i < length) {
      final String char = line[i];
      if (char == '\\') {
        i += 2;
        continue;
      }
      if (char == quote) return (end: i + 1, closed: true);
      i++;
    }
    return (end: length, closed: false);
  }

  static bool _isDigit(String char) {
    final int code = char.codeUnitAt(0);
    return code >= 0x30 && code <= 0x39;
  }
}
