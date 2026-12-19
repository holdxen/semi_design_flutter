// Plaintext tokenizer (upstream `nullTokenize`).
//
// Plaintext has no tokenizer in Monaco: `monaco.editor.tokenize` falls back to
// `nullTokenize`, which returns a single unscoped token at offset 0 for every
// non-empty line. The canonical form records that token as `text`.
//
// This is a real, registered support (not the upstream null tokenization): it
// deliberately emits no scoped tokens, so a line like `const x = 1;` stays
// one `text` token instead of being split into keyword/identifier/number.

import '../language/tokenization/tokenization_types.dart';

/// Immutable state of the plaintext tokenizer (no cross-line state).
class PlaintextTokenizerState extends TokenizerState {
  const PlaintextTokenizerState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is PlaintextTokenizerState;

  @override
  bool operator ==(Object other) => other is PlaintextTokenizerState;

  @override
  int get hashCode => (PlaintextTokenizerState).hashCode;

  @override
  String toString() => 'PlaintextTokenizerState()';
}

/// Tokenizer with no scopes, matching upstream plaintext/null tokenization.
class PlaintextTokenizer
    extends StatefulTokenizationSupport<PlaintextTokenizerState> {
  const PlaintextTokenizer();

  @override
  String get languageId => 'plaintext';

  @override
  String get tokenPostfix => '';

  @override
  PlaintextTokenizerState get initialState => const PlaintextTokenizerState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    PlaintextTokenizerState state,
  ) {
    // No scoped tokens: TokenLineBuilder turns the whole line into one
    // unscoped `text` token (and an empty line into no tokens).
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: '',
    );
    return TokenizationLineResult(tokens: builder.build(), endState: state);
  }
}
