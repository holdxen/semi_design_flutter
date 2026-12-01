// Port of vscode-textmate `src/matcher.ts` @faa1ee7b (v9.4.0).
//
// A scope selector parser: turns `"R:source.js L:meta.x -string"` into a list of
// matchers with priorities. Used by both theme rules and injection selectors, so
// it must reproduce the tokenizer's precedence rules exactly:
//
//   * `A B`  conjunction — all must match
//   * `A, B` / `A | B`  disjunction
//   * `-A`  negation (applies to one operand, not the whole expression)
//   * `L:` / `R:`  priority -1 / +1 on the *following* conjunction
//   * `( )`  grouping
//
// The tokenizer regex below decides what counts as an identifier; it accepts dots
// and colons, which is why `source.js` is one token.

/// 1:1: `MatcherWithPriority`.
class MatcherWithPriority<T> {
  const MatcherWithPriority(this.matcher, this.priority);

  final bool Function(T matcherInput) matcher;

  /// -1 (`L:`), 0 (unprefixed), or 1 (`R:`).
  final int priority;
}

/// 1:1: `newTokenizer`'s pattern.
final RegExp _selectorToken =
    RegExp(r'([LR]:|[\w\.:][\w\.:\-]*|[\,\|\-\(\)])');

/// 1:1: `isIdentifier`'s pattern. A *search*, not an anchored match.
final RegExp _identifierPattern = RegExp(r'[\w\.:]+');

/// 1:1: `createMatchers`.
///
/// `matchesName` receives the dot-separated identifier chain (e.g.
/// `['source', 'js']`) and decides whether the input matches it; the parser leaves
/// that lookup to the caller because themes and injections answer it differently.
///
/// TS implements the three grammar productions as nested closures over a mutable
/// `token` cursor. Dart forbids forward references between local functions, so the
/// same shape lives in a short-lived [_SelectorParser] instance — the productions
/// and their mutual recursion are unchanged.
List<MatcherWithPriority<T>> createMatchers<T>(
  String selector,
  bool Function(List<String> names, T matcherInput) matchesName,
) =>
    _SelectorParser<T>(selector, matchesName).parse();

class _SelectorParser<T> {
  _SelectorParser(this.selector, this._matchesName);

  final String selector;
  final bool Function(List<String> names, T matcherInput) _matchesName;

  late final List<String> _tokens = <String>[
    for (final RegExpMatch m in _selectorToken.allMatches(selector))
      m.group(0)!,
  ];

  int _cursor = 0;
  String? token;

  /// 1:1: `createMatchers`'s body.
  List<MatcherWithPriority<T>> parse() {
    final List<MatcherWithPriority<T>> results = <MatcherWithPriority<T>>[];

    token = _next();

    while (token != null) {
      int priority = 0;
      if (token!.length == 2 && token!.codeUnitAt(1) == 0x3A /* : */) {
        switch (token!.codeUnitAt(0)) {
          case 0x52 /* R */:
            priority = 1;
            break;
          case 0x4C /* L */:
            priority = -1;
            break;
          default:
            // 1:1: the TS code logs `Unknown priority ...` and continues.
            break;
        }
        token = _next();
      }
      final bool Function(T) matcher = _parseConjunction();
      results.add(MatcherWithPriority<T>(matcher, priority));
      if (token != ',') break;
      token = _next();
    }

    return results;
  }

  /// 1:1: `tokenizer.next()`.
  String? _next() => _cursor < _tokens.length ? _tokens[_cursor++] : null;

  /// 1:1: `parseOperand`. Null means "no operand here", which is how the
  /// conjunction loop terminates.
  bool Function(T)? _parseOperand() {
    if (token == '-') {
      token = _next();
      final bool Function(T)? expressionToNegate = _parseOperand();
      return (T matcherInput) =>
          expressionToNegate != null && !expressionToNegate(matcherInput);
    }
    if (token == '(') {
      token = _next();
      final bool Function(T) expressionInParents = _parseInnerExpression();
      if (token == ')') {
        token = _next();
      }
      return expressionInParents;
    }
    if (_isIdentifier(token)) {
      final List<String> identifiers = <String>[];
      do {
        identifiers.add(token!);
        token = _next();
      } while (_isIdentifier(token));
      return (T matcherInput) => _matchesName(identifiers, matcherInput);
    }
    return null;
  }

  /// 1:1: `parseConjunction`.
  ///
  /// Never returns null: with no operand at all it yields a matcher over an empty
  /// list, and `every` on an empty list is true. That matters for degenerate input
  /// such as `'A |'`, where the trailing empty operand must still match.
  bool Function(T) _parseConjunction() {
    final List<bool Function(T)> matchers = <bool Function(T)>[];
    bool Function(T)? matcher = _parseOperand();
    while (matcher != null) {
      matchers.add(matcher);
      matcher = _parseOperand();
    }
    return (T matcherInput) =>
        matchers.every((bool Function(T) m) => m(matcherInput));
  }

  /// 1:1: `parseInnerExpression`.
  bool Function(T) _parseInnerExpression() {
    final List<bool Function(T)> matchers = <bool Function(T)>[];
    bool Function(T) matcher = _parseConjunction();
    while (true) {
      matchers.add(matcher);
      if (token == '|' || token == ',') {
        do {
          token = _next();
        } while (token == '|' || token == ','); // ignore subsequent separators
      } else {
        break;
      }
      matcher = _parseConjunction();
    }
    return (T matcherInput) =>
        matchers.any((bool Function(T) m) => m(matcherInput));
  }
}

/// 1:1: `isIdentifier`.
///
/// The TS version does `!!token.match(/[\w\.:]+/)` — a search, so any token
/// containing at least one identifier character qualifies. Since the tokenizer only
/// emits identifier-shaped tokens or single punctuation marks, the two readings
/// coincide, and the search form is kept.
bool _isIdentifier(String? token) =>
    token != null && _identifierPattern.hasMatch(token);
