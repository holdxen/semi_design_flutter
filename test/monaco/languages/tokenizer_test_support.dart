// Shared helpers for the language tokenizer unit tests.
//
// Tests assert the exact token boundaries and canonical types; scopes and
// language postfixes are covered separately by the behavior reference tests
// and by dedicated scope assertions.

import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';

/// Canonical `(startIndex, endIndex, type)` triple for concise expectations.
typedef TokenTriple = (int start, int end, String type);

/// Converts tokens to `(start, end, type)` triples.
List<TokenTriple> triples(List<TokenizedToken> tokens) => <TokenTriple>[
  for (final TokenizedToken token in tokens)
    (token.startIndex, token.endIndex, token.type),
];

/// Tokenizes a single line with [support] from its initial state.
List<TokenizedToken> tokensFor(TokenizationSupport support, String line) =>
    support.tokenizeLine(line, support.initialState).tokens;

/// Tokenizes a single line and returns `(start, end, type)` triples.
List<TokenTriple> triplesFor(TokenizationSupport support, String line) =>
    triples(tokensFor(support, line));

/// Tokenizes a whole document with [support], carrying state across `\n`.
///
/// Returns one token list per input line (the document is split on `\n`,
/// exactly like upstream `monaco.editor.tokenize` and the behavior reference).
List<List<TokenizedToken>> documentTokens(
  TokenizationSupport support,
  String text,
) {
  final List<String> lines = text.split('\n');
  final List<List<TokenizedToken>> result = <List<TokenizedToken>>[];
  TokenizerState state = support.initialState;
  for (final String line in lines) {
    final TokenizationLineResult lineResult = support.tokenizeLine(line, state);
    result.add(lineResult.tokens);
    state = lineResult.endState;
  }
  return result;
}

/// Tokenizes a document and returns per-line `(start, end, type)` triples.
List<List<TokenTriple>> documentTriples(
  TokenizationSupport support,
  String text,
) => <List<TokenTriple>>[
  for (final List<TokenizedToken> line in documentTokens(support, text))
    triples(line),
];

/// Returns the substring covered by [token] in [line].
String tokenText(String line, TokenizedToken token) =>
    line.substring(token.startIndex, token.endIndex);

/// Returns `(type, text)` rows for a single line, useful for vocabulary tests
/// that do not need to spell out every boundary.
List<(String, String)> typedTokens(TokenizationSupport support, String line) =>
    <(String, String)>[
      for (final TokenizedToken token in tokensFor(support, line))
        (token.type, tokenText(line, token)),
    ];

/// Returns `(start, end, type, scope, language)` rows for scope assertions.
List<(int, int, String, String, String)> tokenScopes(
  List<TokenizedToken> tokens,
) => <(int, int, String, String, String)>[
  for (final TokenizedToken token in tokens)
    (token.startIndex, token.endIndex, token.type, token.scope, token.language),
];
