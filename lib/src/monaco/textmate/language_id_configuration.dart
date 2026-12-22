// Bridge between the standalone `LanguageIdCodec` (VS Code
// `languagesRegistry.ts:32-64`) and the 8-bit language slot of encoded token
// metadata (`encodedTokenAttributes.ts:9-12`).
//
// vscode-textmate itself never sees a language id *string*: its
// `loadGrammarWithConfiguration(scopeName, initialLanguage, config)` takes an
// already-encoded numeric id, and `embeddedLanguages` maps a scope selector to
// an encoded numeric id (`vscode-textmate/src/grammar/basicScopesAttributeProvider.ts`).
// VS Code encodes at the two consuming seams:
//
//   * `textMateTokenizationFeatureImpl.ts:300-301` — `encodedLanguageId =
//     languageIdCodec.encodeLanguageId(languageId)` before
//     `grammarFactory.createGrammar(languageId, encodedLanguageId)`
//     (`TMGrammarFactory.ts:114-150` forwards it as `initialLanguage`);
//   * `textMateTokenizationFeatureImpl.ts:153-166` —
//     `_validateGrammarDefinition` turns the
//     `contributes.grammars[].embeddedLanguages` string map into
//     `{scopeName: encodeLanguageId(language)}`, skipping targets that are not
//     registered (`isRegisteredLanguageId`).
//
// Both paths encode through the same `LanguageIdCodec`; unknown/empty language
// ids encode to `0` (`LanguageId.Null`). An encoded `0` passed to
// `EncodedTokenAttributes.set` means "leave the slot unchanged", so an unmatched
// scope keeps the host language id rather than becoming the null language.
//
// `SyncRegistry.grammarForLanguage` (`registry.dart`) is the entry point for
// this configuration. `TextMateCodeTheme` (`editor_view/textmate_code_theme.dart`)
// now calls it with a language id + `LanguageIdEncoder` (defaults: `plaintext`
// through the shared `Monaco.instance` codec, preserving the old hard-coded
// `1`; unknown/empty ids encode to `0`), forwards the grammar contribution's
// embedded-language map, and recompiles on `setLanguage`. `SyntaxHighlighter`
// reads the compiled `Grammar.initialLanguageId` for its over-long-line
// `nullTokenizeEncoded` fallback.

/// The slice of `LanguageIdCodec` the TextMate grammar load consumes.
///
/// The tear-off `codec.encodeLanguageId` (from `standalone/monaco.dart`)
/// satisfies this. Unknown and empty language ids return `0`
/// (`LanguageId.Null`), never plaintext.
typedef LanguageIdEncoder = int Function(String languageId);

/// 1:1: `_validateGrammarDefinition`'s `embeddedLanguages` loop
/// (`textMateTokenizationFeatureImpl.ts:153-166`).
///
/// Turns a grammar contribution's `{scopeName: languageId}` map into the
/// encoded `{scopeName: encodedLanguageId}` map handed to
/// `loadGrammarWithConfiguration` as `embeddedLanguages`. Entries whose target
/// language is not registered ([isRegisteredLanguageId] returns false) are
/// dropped, exactly like upstream. When [isRegisteredLanguageId] is omitted
/// every entry is assumed valid (the caller validated it).
Map<String, int> encodeTextMateEmbeddedLanguages(
  Map<String, String> embeddedLanguages, {
  required LanguageIdEncoder encodeLanguageId,
  bool Function(String languageId)? isRegisteredLanguageId,
}) {
  final Map<String, int> encoded = <String, int>{};
  for (final MapEntry<String, String> entry in embeddedLanguages.entries) {
    final String languageId = entry.value;
    if (isRegisteredLanguageId != null && !isRegisteredLanguageId(languageId)) {
      continue;
    }
    encoded[entry.key] = encodeLanguageId(languageId);
  }
  return encoded;
}
