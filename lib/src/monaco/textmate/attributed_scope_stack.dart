// Port of `AttributedScopeStack` from vscode-textmate `src/grammar/grammar.ts`
// @faa1ee7b (v9.4.0).
//
// A scope stack where every level has already been resolved against the theme. This
// is the data structure the tokenizer emits: `TokenHandler.handle(scopes, endIndex)`
// receives one of these and reads its packed `tokenAttributes` directly, which is
// why tokenization never re-runs the theme matcher per emitted token.
//
// The invariant from upstream, preserved:
//
//     if (parent != null && !scopePath.extendsStack(parent.scopePath)) throw
//
// i.e. a child's path always has its parent's path as a prefix.
//
// The design point worth stating: `scopePath` is shared and immutable, but
// `tokenAttributes` is *resolved* — a level's metadata is `parent's metadata + this
// scope's own contribution`, so reading the top of the stack gives the full style
// with no walk. `pushAttributed` is therefore where theme matching happens, and it
// is called once per scope, per push, per line.

import 'encoded_token_attributes.dart';
import 'theme.dart';
import 'basic_scopes_attribute_provider.dart';

/// A host interface for the two things [AttributedScopeStack] needs from a grammar.
///
/// TS takes a concrete `Grammar` and calls `getMetadataForScope` /
/// `themeProvider.themeMatch`. Depending on the interface instead keeps this file
/// free of a cycle with the grammar (which imports this file).
abstract class IScopeMetadataProvider {
  /// 1:1: `Grammar.getMetadataForScope`.
  BasicScopeAttributes getMetadataForScope(String scope);

  /// 1:1: `Grammar.themeProvider.themeMatch`.
  ThemeStyleAttributes? themeMatch(ScopeStack scopePath);

  /// 1:1: `Grammar.themeProvider.getDefaults`.
  ThemeStyleAttributes getDefaults();
}

/// 1:1: `AttributedScopeStackFrame`.
class AttributedScopeStackFrame {
  const AttributedScopeStackFrame({
    required this.encodedTokenAttributes,
    required this.scopeNames,
  });

  final int encodedTokenAttributes;
  final List<String> scopeNames;
}

/// 1:1: `AttributedScopeStack`.
class AttributedScopeStack {
  const AttributedScopeStack({
    required this.parent,
    required this.scopePath,
    required this.tokenAttributes,
    required this.fontAttributes,
    required this.styleAttributes,
  });

  /// 1:1: `AttributedScopeStack.fromExtension` — rebuilds a stack from frames.
  static AttributedScopeStack? fromExtension(
    AttributedScopeStack? namesScopeList,
    List<AttributedScopeStackFrame> contentNameScopesList,
  ) {
    AttributedScopeStack? current = namesScopeList;
    ScopeStack? scopeNames = namesScopeList?.scopePath;
    for (final AttributedScopeStackFrame frame in contentNameScopesList) {
      scopeNames = ScopeStack.pushList(scopeNames, frame.scopeNames);
      current = AttributedScopeStack(
        parent: current,
        scopePath: scopeNames!,
        tokenAttributes: frame.encodedTokenAttributes,
        fontAttributes: null,
        styleAttributes: null,
      );
    }
    return current;
  }

  /// 1:1: `AttributedScopeStack.createRoot`.
  static AttributedScopeStack createRoot(
    String scopeName,
    int tokenAttributes,
    FontAttribute? fontAttribute,
  ) =>
      AttributedScopeStack(
        parent: null,
        scopePath: ScopeStack(null, scopeName),
        tokenAttributes: tokenAttributes,
        fontAttributes: fontAttribute,
        styleAttributes: null,
      );

  /// 1:1: `AttributedScopeStack.createRootAndLookUpScopeName`.
  static AttributedScopeStack createRootAndLookUpScopeName(
    String scopeName,
    int tokenAttributes,
    FontAttribute? fontAttribute,
    IScopeMetadataProvider grammar,
  ) {
    final BasicScopeAttributes rawRootMetadata =
        grammar.getMetadataForScope(scopeName);
    final ScopeStack scopePath = ScopeStack(null, scopeName);
    final ThemeStyleAttributes? rootStyle = grammar.themeMatch(scopePath);

    final int resolvedTokenAttributes =
        mergeAttributes(tokenAttributes, rawRootMetadata, rootStyle);
    final FontAttribute? resolvedFontAttributes = fontAttribute?.withStyleAttributes(
      rootStyle?.fontFamily,
      rootStyle?.fontSize,
      rootStyle?.lineHeight,
    );

    return AttributedScopeStack(
      parent: null,
      scopePath: scopePath,
      tokenAttributes: resolvedTokenAttributes,
      fontAttributes: resolvedFontAttributes,
      styleAttributes: rootStyle,
    );
  }

  final AttributedScopeStack? parent;
  final ScopeStack scopePath;

  /// The packed `EncodedTokenAttributes` for this scope and everything below it.
  final int tokenAttributes;

  /// Nullable because `fromExtension` restores frames without font info.
  final FontAttribute? fontAttributes;

  /// The theme rule that matched at this level, kept so `getExtensionIfDefined`
  /// consumers can inspect it. Null when this level added no theme rule.
  final ThemeStyleAttributes? styleAttributes;

  String get scopeName => scopePath.scopeName;

  @override
  String toString() => getScopeNames().join(' ');

  bool equals(AttributedScopeStack other) => equalsStack(this, other);

  /// 1:1: `AttributedScopeStack.equals` — compares scope names and metadata, walking
  /// parents. Two stacks with the same scopes but different colours are unequal.
  static bool equalsStack(AttributedScopeStack? a, AttributedScopeStack? b) {
    while (true) {
      if (identical(a, b)) return true;
      if (a == null && b == null) return true;
      if (a == null || b == null) return false;

      if (a.scopeName != b.scopeName ||
          a.tokenAttributes != b.tokenAttributes) {
        return false;
      }

      a = a.parent;
      b = b.parent;
    }
  }

  /// 1:1: `mergeAttributes` — this scope's metadata on top of `existing`.
  ///
  /// `FontStyle.notSet` / colour 0 mean "inherit what is already there", which is
  /// exactly the sentinel behaviour [EncodedTokenAttributes.set] implements.
  static int mergeAttributes(
    int existingTokenAttributes,
    BasicScopeAttributes basicScopeAttributes,
    ThemeStyleAttributes? styleAttributes,
  ) {
    int fontStyle = FontStyle.notSet;
    int foreground = 0;
    int background = 0;

    if (styleAttributes != null) {
      fontStyle = styleAttributes.fontStyle;
      foreground = styleAttributes.foregroundId;
      background = styleAttributes.backgroundId;
    }

    return EncodedTokenAttributes.set(
      existingTokenAttributes,
      languageId: basicScopeAttributes.languageId,
      tokenType: basicScopeAttributes.tokenType,
      fontStyle: fontStyle,
      foreground: foreground,
      background: background,
    );
  }

  /// 1:1: `pushAttributed`.
  ///
  /// A scope path may hold several space-separated scopes (a rule's `name` can be
  /// `"meta.foo entity.name.bar"`); each becomes its own stack level.
  AttributedScopeStack pushAttributed(
    String? scopePath,
    IScopeMetadataProvider grammar,
  ) {
    if (scopePath == null) return this;

    if (!scopePath.contains(' ')) {
      // The common case, and much faster: one lookup, no split.
      return _pushAttributed(this, scopePath, grammar);
    }

    AttributedScopeStack result = this;
    for (final String scope in scopePath.split(' ')) {
      result = _pushAttributed(result, scope, grammar);
    }
    return result;
  }

  static AttributedScopeStack _pushAttributed(
    AttributedScopeStack target,
    String scopeName,
    IScopeMetadataProvider grammar,
  ) {
    final BasicScopeAttributes rawMetadata =
        grammar.getMetadataForScope(scopeName);

    final ScopeStack newPath = target.scopePath.push(scopeName);
    final ThemeStyleAttributes? scopeThemeMatchResult =
        grammar.themeMatch(newPath);
    final int metadata = mergeAttributes(
      target.tokenAttributes,
      rawMetadata,
      scopeThemeMatchResult,
    );
    final FontAttribute? fontAttributes =
        target.fontAttributes?.withStyleAttributes(
      scopeThemeMatchResult?.fontFamily,
      scopeThemeMatchResult?.fontSize,
      scopeThemeMatchResult?.lineHeight,
    );

    return AttributedScopeStack(
      parent: target,
      scopePath: newPath,
      tokenAttributes: metadata,
      fontAttributes: fontAttributes,
      styleAttributes: scopeThemeMatchResult,
    );
  }

  /// 1:1: `getScopeNames`.
  List<String> getScopeNames() => scopePath.getSegments();

  /// 1:1: `getExtensionIfDefined` — the levels above [base], outermost first.
  ///
  /// Returns null when [base] is not an ancestor, which is how the state-stack diff
  /// detects a mismatch.
  List<AttributedScopeStackFrame>? getExtensionIfDefined(
    AttributedScopeStack? base,
  ) {
    final List<AttributedScopeStackFrame> result =
        <AttributedScopeStackFrame>[];
    AttributedScopeStack? self = this;

    while (self != null && !identical(self, base)) {
      result.add(AttributedScopeStackFrame(
        encodedTokenAttributes: self.tokenAttributes,
        scopeNames:
            self.scopePath.getExtensionIfDefined(self.parent?.scopePath) ?? const <String>[],
      ));
      self = self.parent;
    }
    return identical(self, base) ? result.reversed.toList() : null;
  }
}
