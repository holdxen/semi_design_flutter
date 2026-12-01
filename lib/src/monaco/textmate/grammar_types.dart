// Shared type aliases for the grammar layer.
//
// These exist so `line_tokens.dart` and `grammar.dart` can name their inputs without
// importing each other: the grammar owns the tokenizer, the tokenizer produces
// tokens, and a direct import in both directions would be a cycle.

/// 1:1: `ITokenTypeMap` — selector → `StandardTokenType`.
typedef TokenTypeMap = Map<String, int>;

/// 1:1: `IEmbeddedLanguagesMap` — scope name → language id.
typedef EmbeddedLanguagesMap = Map<String, int>;
