// Port of vscode-textmate `src/grammar/basicScopesAttributeProvider.ts`
// @faa1ee7b (v9.4.0).
//
// Turns a scope *name* into the two pieces of metadata the tokenizer needs before
// any theme is consulted:
//
//   * the **embedded language id** — from a `{ 'source.css': 7 }` style map, so a
//     `source.css` region inside HTML can be handed to a CSS parser later;
//   * the **standard token type** — comment / string / regex, inferred from the
//     scope's own name (`comment.line`, `string.quoted`, `regexp`). That inference
//     is why grammars name their scopes the way they do.
//
// Both are cached per scope name: a line emits the same handful of scopes
// repeatedly, and this runs once per scope push.

import 'dart:core';

import 'encoded_token_attributes.dart';
import 'utils.dart';

/// 1:1: `BasicScopeAttributes`.
class BasicScopeAttributes {
  const BasicScopeAttributes(this.languageId, this.tokenType);

  final int languageId;
  final int tokenType;

  @override
  String toString() =>
      'BasicScopeAttributes(languageId: $languageId, tokenType: $tokenType)';
}

/// 1:1: `BasicScopeAttributesProvider`.
class BasicScopeAttributesProvider {
  BasicScopeAttributesProvider(
    int initialLanguageId,
    Map<String, int>? embeddedLanguages,
  )   : _defaultAttributes =
            BasicScopeAttributes(initialLanguageId, OptionalStandardTokenType.notSet),
        _embeddedLanguagesMatcher =
            _ScopeMatcher<Object?>(embeddedLanguages ?? <String, int>{});

  final BasicScopeAttributes _defaultAttributes;
  final _ScopeMatcher<Object?> _embeddedLanguagesMatcher;

  BasicScopeAttributes getDefaultAttributes() => _defaultAttributes;

  /// 1:1: `getBasicScopeAttributes`.
  BasicScopeAttributes getBasicScopeAttributes(String? scopeName) {
    if (scopeName == null) return _nullScopeMetadata;
    return _getBasicScopeAttributes.get(scopeName);
  }

  /// 1:1: `_NULL_SCOPE_METADATA`.
  static const BasicScopeAttributes _nullScopeMetadata =
      BasicScopeAttributes(0, 0);

  /// 1:1: `_getBasicScopeAttributes` — memoised.
  late final CachedFn<String, BasicScopeAttributes> _getBasicScopeAttributes =
      CachedFn<String, BasicScopeAttributes>((String scopeName) {
    final int languageId = _scopeToLanguage(scopeName);
    final int standardTokenType = _toStandardTokenType(scopeName);
    return BasicScopeAttributes(languageId, standardTokenType);
  });

  /// 1:1: `_scopeToLanguage` — the embedded language id, or 0.
  int _scopeToLanguage(String scope) =>
      (_embeddedLanguagesMatcher.match(scope) as int?) ?? 0;

  /// 1:1: `STANDARD_TOKEN_TYPE_REGEXP`.
  static final RegExp _standardTokenTypeRegExp =
      RegExp(r'\b(comment|string|regex|meta\.embedded)\b');

  /// 1:1: `_toStandardTokenType`.
  ///
  /// Note `meta.embedded` maps to *Other*: it marks a region as "not the host
  /// language" without claiming to be a comment or string. The TS version throws
  /// on an unexpected match, which cannot happen because the pattern enumerates
  /// exactly the four cases.
  int _toStandardTokenType(String scopeName) {
    final RegExpMatch? m = _standardTokenTypeRegExp.firstMatch(scopeName);
    if (m == null) return OptionalStandardTokenType.notSet;
    switch (m.group(1)) {
      case 'comment':
        return OptionalStandardTokenType.comment;
      case 'string':
        return OptionalStandardTokenType.string;
      case 'regex':
        return OptionalStandardTokenType.regEx;
      case 'meta.embedded':
        return OptionalStandardTokenType.other;
    }
    throw StateError('Unexpected match for standard token type!');
  }
}

/// 1:1: `ScopeMatcher` — longest-prefix scope → value lookup.
///
/// Built as one alternation with the escaped scope names sorted longest-first, so
/// `source.css.embedded` wins over `source.css` at the same position. The trailing
/// `($|\.)` is what stops `source.css` from matching `source.cssx`.
class _ScopeMatcher<TValue> {
  _ScopeMatcher(Map<String, TValue> values)
      : _values = values.isEmpty ? null : values,
        _scopesRegExp = _buildRegExp(values);

  final Map<String, TValue>? _values;
  final RegExp? _scopesRegExp;

  static RegExp? _buildRegExp<TValue>(Map<String, TValue> values) {
    if (values.isEmpty) return null;

    final List<String> escapedScopes = <String>[
      for (final String scopeName in values.keys)
        escapeRegExpCharacters(scopeName),
    ];
    // `escapedScopes.sort(); escapedScopes.reverse();` in TS — longest first by
    // plain string order, not by length.
    escapedScopes.sort();
    final List<String> reversed = escapedScopes.reversed.toList();

    return RegExp('^((${reversed.join(')|(')}))(\$|\\.)');
  }

  TValue? match(String scope) {
    final RegExp? re = _scopesRegExp;
    if (re == null) return null;
    final RegExpMatch? m = re.firstMatch(scope);
    if (m == null) return null;
    return _values![m.group(1)];
  }
}
