// Registry that maps language ids to real language tokenizers.
//
// The registry is deliberately independent of the standalone `Monaco` facade
// and of the generic regex fallback: a language id is either registered with
// a [TokenizationSupport] (a real tokenizer for that language) or it is not.
// When it is not, callers such as `Monaco.tokenize` must surface that fact
// instead of pretending the generic regex is the language tokenizer.

import 'tokenization_types.dart';

/// Mutable registry of language tokenizers (`languageId -> support`).
///
/// Registering an id that already exists replaces the previous support; use
/// [unregister] to remove one. Built-in tokenizers (JSON, plaintext,
/// TypeScript, JavaScript, CSS, HTML) are registered by
/// `registerBuiltinTokenizers` in `lib/src/monaco/languages/`.
class LanguageTokenizationRegistry {
  LanguageTokenizationRegistry();

  final Map<String, TokenizationSupport> _supports =
      <String, TokenizationSupport>{};

  /// Registers [support] under [languageId].
  ///
  /// [languageId] is the key callers pass to `Monaco.tokenize`; it may be an
  /// alias of `support.languageId` (for example `jsonc` pointing at the JSON
  /// support). Throws [ArgumentError] for an empty id.
  void register(String languageId, TokenizationSupport support) {
    if (languageId.isEmpty) {
      throw ArgumentError.value(languageId, 'languageId', 'must not be empty');
    }
    _supports[languageId] = support;
  }

  /// Removes the support registered under [languageId].
  ///
  /// Returns the removed support, or null when nothing was registered.
  TokenizationSupport? unregister(String languageId) =>
      _supports.remove(languageId);

  /// Whether a real tokenizer is registered for [languageId].
  bool isRegistered(String languageId) => _supports.containsKey(languageId);

  /// The support registered for [languageId], or null.
  TokenizationSupport? supportFor(String languageId) => _supports[languageId];

  /// Snapshot of all registered language ids.
  Set<String> get registeredLanguageIds =>
      unmodifiableLanguageIds(_supports.keys.toSet());

  /// Tokenizes a single line with the support registered for [languageId].
  ///
  /// Returns null when [languageId] has no registered tokenizer. [state] is
  /// the state at the start of the line; when omitted the support's
  /// [TokenizationSupport.initialState] is used.
  TokenizationLineResult? tokenizeLine(
    String line, {
    required String languageId,
    TokenizerState? state,
  }) {
    final TokenizationSupport? support = _supports[languageId];
    if (support == null) return null;
    return support.tokenizeLine(line, state ?? support.initialState);
  }

  /// Tokenizes a whole document line by line, carrying state across `\n`.
  ///
  /// The document is split on `\n` exactly like upstream's
  /// `monaco.editor.tokenize` and the behavior reference capture. Returns
  /// null when [languageId] has no registered tokenizer.
  TokenizedDocument? tokenize(String text, {required String languageId}) {
    final TokenizationSupport? support = _supports[languageId];
    if (support == null) return null;
    final List<String> lines = text.split('\n');
    final List<TokenizedLine> tokenized = <TokenizedLine>[];
    TokenizerState state = support.initialState;
    int startOffset = 0;
    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i];
      final TokenizationLineResult result = support.tokenizeLine(line, state);
      tokenized.add(
        TokenizedLine(
          lineNumber: i + 1,
          startOffset: startOffset,
          text: line,
          tokens: result.tokens,
          endState: result.endState,
        ),
      );
      state = result.endState;
      startOffset += line.length + 1;
    }
    return TokenizedDocument(languageId: languageId, lines: tokenized);
  }
}
