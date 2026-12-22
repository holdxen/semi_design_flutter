// A Dart port of microsoft/vscode-textmate (v9.4.0, @faa1ee7b).
//
// The library turns a TextMate grammar plus a theme into per-token scopes and styles.
// It is the syntax-highlighting half of the editor: the tokenizer says "this range is
// `keyword.control.flow.js`", the theme resolves that to a colour, and a renderer
// draws it.
//
// Layers, bottom to top:
//
//   onigLib                 the regex engine seam — no implementation here
//   oniguruma_dart_onig_lib the engine, backed by `oniguruma_dart`
//   plist / parseRawGrammar grammar file → raw map
//   encodedTokenAttributes  a token's style packed into one int
//   theme                   scope path → style
//   matcher                 scope *selectors* (`L:source.js -string`) → predicates
//   rule                    compiled rules and their scanner patterns
//   attributedScopeStack    a scope stack with styles already resolved
//   stateStack              the between-lines tokenizer state
//   tokenizeString          the tokenizer loop
//   grammar                 the hub: registry, injections, `tokenizeLine`
//   registry                grammars + theme for one editor
//
// The port keeps the upstream file boundaries and names so a reader can diff against
// the TypeScript. Deliberate divergences are documented at their definitions; the
// notable ones are the omitted `json.ts` (Dart's `jsonDecode` does the job) and the
// use of plain `int` for the branded `RuleId`.

export 'attributed_scope_stack.dart';
export 'basic_scopes_attribute_provider.dart';
export 'debug.dart';
export 'encoded_token_attributes.dart';
export 'grammar.dart';
export 'grammar_dependencies.dart';
export 'language_id_configuration.dart';
export 'line_tokens.dart';
export 'matcher.dart';
export 'onig_lib.dart';
export 'oniguruma_dart_onig_lib.dart';
export 'parse_raw_grammar.dart';
export 'plist.dart';
export 'raw_grammar.dart';
export 'registry.dart';
export 'rule.dart';
export 'state_stack.dart';
export 'theme.dart';
export 'tokenize_string.dart';
export 'utils.dart';
