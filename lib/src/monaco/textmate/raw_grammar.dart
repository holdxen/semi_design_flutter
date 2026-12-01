// Port of vscode-textmate `src/rawGrammar.ts` @faa1ee7b (v9.4.0).
//
// The shapes a grammar file deserialises into. In TS these are structural
// interfaces, so a `JSON.parse` result *is* an `IRawGrammar` with no conversion
// step. Dart has no structural typing, so the raw form is kept as a
// `Map<String, Object?>` (the same object `jsonDecode` produces) and this file
// supplies typed accessors over it.
//
// The alternative — a class tree with a JSON mapper — would add a build step and a
// place for the two representations to drift. Reading keys on demand keeps exactly
// one representation: the map. Grammar loading is not hot; tokenization is.

/// 1:1: `IRawGrammar` (and `ILocatable`, whose `$vscodeTextmateLocation` key
/// survives in the map when the debug parser ran).
typedef RawGrammar = Map<String, Object?>;

/// 1:1: `IRawRule`.
typedef RawRule = Map<String, Object?>;

/// 1:1: `IRawRepository`.
typedef RawRepository = Map<String, Object?>;

/// 1:1: `IRawCaptures` — a map from capture index (`'0'`, `'1'`, …) to rule.
typedef RawCaptures = Map<String, Object?>;

// -----------------------------------------------------------------------------
// Typed reads over the raw maps.
//
// Each mirrors one property of the TS interfaces. `rule['x'] as T?` is the whole
// implementation; the helpers exist so call sites say `rawString(rule, 'name')`
// instead of repeating casts and so a malformed grammar (a number where a string
// belongs) produces null rather than a TypeError.
// -----------------------------------------------------------------------------

/// Reads a string property, or null.
String? rawString(Map<String, Object?> map, String key) {
  final Object? value = map[key];
  return value is String ? value : null;
}

/// Reads a boolean property, or null.
///
/// TS grammars write `applyEndPatternLast` as a boolean; a few hand-written ones use
/// `1`/`0`, which `== true` would reject, so numbers are honoured too.
bool? rawBool(Map<String, Object?> map, String key) {
  final Object? value = map[key];
  if (value is bool) return value;
  if (value is num) return value != 0;
  return null;
}

/// Reads a list of rules, or null.
List<RawRule>? rawRules(Map<String, Object?> map, String key) {
  final Object? value = map[key];
  if (value is! List) return null;
  return <RawRule>[
    for (final Object? item in value)
      if (item is Map<String, Object?>) item,
  ];
}

/// Reads a nested rule, or null.
RawRule? rawRule(Map<String, Object?> map, String key) {
  final Object? value = map[key];
  return value is Map<String, Object?> ? value : null;
}

/// Reads a captures map, or null.
RawCaptures? rawCaptures(Map<String, Object?> map, String key) {
  final Object? value = map[key];
  return value is Map<String, Object?> ? value : null;
}

/// Reads a repository, or null.
RawRepository? rawRepository(Map<String, Object?> map, String key) {
  final Object? value = map[key];
  return value is Map<String, Object?> ? value : null;
}

/// Reads a list of strings, or null.
List<String>? rawStrings(Map<String, Object?> map, String key) {
  final Object? value = map[key];
  if (value is! List) return null;
  return <String>[
    for (final Object? item in value)
      if (item is String) item,
  ];
}

/// 1:1: `IRawGrammar.scopeName`, which is required. A grammar without one is not
/// loadable, so this throws rather than returning null.
String rawScopeName(RawGrammar grammar) {
  final String? scope = rawString(grammar, 'scopeName');
  if (scope == null) {
    throw StateError('Grammar has no scopeName: ${grammar.keys.take(8).toList()}');
  }
  return scope;
}
