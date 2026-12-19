// Built-in language tokenizers for the standalone Monaco port (MON-CORE-09).
//
// These are real, language-specific tokenizers registered into
// `Monaco.tokenizers` (a `LanguageTokenizationRegistry`). Only languages with
// a support here are tokenized by a language tokenizer; every other language
// id runs through `Monaco`'s upstream null tokenization
// (`getSafeTokenizationSupport` -> `nullTokenize`), whose tokens are marked
// `MonacoToken.isFallback == true` and whose result source is
// `MonacoTokenizationSource.nullTokenization`. The fallback is never registered
// here and never masquerades as a language tokenizer.
//
// Implemented languages:
//   * `json` (and `jsonc` alias): JSON/JSONC tokenizer with comments;
//   * `plaintext`: no scopes, matching upstream `nullTokenize`;
//   * `typescript`, `javascript`: Monarch-equivalent script tokenizers;
//   * `css`: selector/declaration/state-stack CSS tokenizer;
//   * `html`: tags/attributes/comments/doctype plus embedded CSS/JS/JSON.

import '../language/tokenization/tokenization_registry.dart';
import 'css_tokenizer.dart';
import 'html_tokenizer.dart';
import 'json_tokenizer.dart';
import 'plaintext_tokenizer.dart';
import 'script_tokenizer.dart';

export 'css_tokenizer.dart';
export 'html_tokenizer.dart';
export 'json_tokenizer.dart';
export 'plaintext_tokenizer.dart';
export 'script_tokenizer.dart';

/// Language ids with a built-in real tokenizer, in registration order.
const List<String> builtinTokenizerLanguages = <String>[
  'json',
  'jsonc',
  'plaintext',
  'typescript',
  'javascript',
  'css',
  'html',
];

/// Registers all built-in language tokenizers into [registry].
///
/// Re-registering replaces a previously registered support for the same id.
/// `Monaco` calls this from its constructor, so every `Monaco` instance starts
/// with the built-ins available; a caller can still override or unregister
/// them through `Monaco.tokenizers` / `Monaco.registerTokenizer`.
void registerBuiltinTokenizers(LanguageTokenizationRegistry registry) {
  registry.register('json', const JsonTokenizer());
  registry.register('jsonc', const JsonTokenizer(languageId: 'jsonc'));
  registry.register('plaintext', const PlaintextTokenizer());
  registry.register('typescript', const TypeScriptTokenizer());
  registry.register('javascript', const JavaScriptTokenizer());
  registry.register('css', const CssTokenizer());
  registry.register('html', const HtmlTokenizer());
}
