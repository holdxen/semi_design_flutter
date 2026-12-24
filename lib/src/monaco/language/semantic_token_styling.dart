// Semantic-token styling: legend/modifier resolution, theme selectors and the
// packed metadata the render layer merges with TextMate tokens.
//
// 1:1 reference: VS Code `bfbf12b35b9`
//  * `src/vs/editor/common/services/semanticTokensProviderStyling.ts` —
//    `SemanticTokensProviderStyling.getMetadata(tokenTypeIndex, tokenModifierSet,
//    languageId)` (legend lookup, modifier bit mask expansion, `NO_STYLING`),
//    the `HashTable` metadata cache and `toMultilineTokens2`'s validation
//    (overlapping / invalid-length / invalid-edit warnings);
//  * `src/vs/editor/common/encodedTokenAttributes.ts` — `MetadataConsts`
//    (the `SEMANTIC_USE_*` control bits plus `FONT_STYLE_OFFSET`,
//    `FOREGROUND_OFFSET`) and `TokenMetadata`;
//  * `src/vs/platform/theme/common/tokenClassificationRegistry.ts` —
//    `parseClassifierString`, `parseTokenSelector`'s scoring
//    (`language` +10, `type` hierarchy `100 - level`, each modifier +100) and
//    the default token-type/modifier registrations;
//  * `src/vs/workbench/services/themes/common/colorThemeData.ts` —
//    `getTokenStyle` (highest score wins per property, then the default
//    scope-probing rules fill the properties no rule defined).
//
// Deliberate port differences, stated once:
//  * upstream returns a packed `number` and decodes it in the renderer; the port
//    keeps the same packed layout ([SemanticTokenMetadata]) because the merge
//    rule in `SparseTokensStore.addSparseTokens` is defined in terms of those
//    bits, so porting it literally is the point.
//  * colours are plain `0xAARRGGBB` ints (the port's `SyntaxSpan` contract)
//    instead of `Color` objects, so this file stays testable without a
//    rendering binding.
//  * the theme is injected as a rule list plus an optional scope resolver
//    instead of an `IThemeService`; the lookup order is unchanged.

import '../textmate/encoded_token_attributes.dart' show FontStyle;
import 'semantic_tokens.dart'
    show SemanticTokens, SemanticTokensLegend, encodeSemanticTokens;

/// 1:1: `MetadataConsts`' semantic bits and offsets
/// (`encodedTokenAttributes.ts:80-97`).
///
/// Semantic tokens cannot set the language id, so the low 8 bits carry the
/// "this property was set by the semantic token" control bits.
abstract final class SemanticTokenMetadata {
  /// 1:1: `SEMANTIC_USE_ITALIC`.
  static const int useItalic = 0x01;

  /// 1:1: `SEMANTIC_USE_BOLD`.
  static const int useBold = 0x02;

  /// 1:1: `SEMANTIC_USE_UNDERLINE`.
  static const int useUnderline = 0x04;

  /// 1:1: `SEMANTIC_USE_STRIKETHROUGH`.
  static const int useStrikethrough = 0x08;

  /// 1:1: `SEMANTIC_USE_FOREGROUND`.
  static const int useForeground = 0x10;

  /// 1:1: `SEMANTIC_USE_BACKGROUND`.
  static const int useBackground = 0x20;

  /// 1:1: `FONT_STYLE_OFFSET`.
  static const int fontStyleOffset = 11;

  /// 1:1: `FOREGROUND_OFFSET`.
  static const int foregroundOffset = 15;

  /// 1:1: `BACKGROUND_OFFSET`.
  static const int backgroundOffset = 24;

  /// 1:1: `FONT_STYLE_MASK` (`0b0000_0000_0000_0000_0111_1000_0000_0000`).
  static const int fontStyleMask = 0x00007800;

  /// 1:1: `ITALIC_MASK` (`0b0000_0000_0000_0000_0000_1000_0000_0000`).
  static const int italicMask = FontStyle.italic << fontStyleOffset;

  /// 1:1: `BOLD_MASK`.
  static const int boldMask = FontStyle.bold << fontStyleOffset;

  /// 1:1: `UNDERLINE_MASK`.
  static const int underlineMask = FontStyle.underline << fontStyleOffset;

  /// 1:1: `STRIKETHROUGH_MASK`.
  static const int strikethroughMask = FontStyle.strikethrough << fontStyleOffset;

  /// 1:1: `FOREGROUND_MASK` (9 bits).
  static const int foregroundMask = 0x1FF << foregroundOffset;

  /// 1:1: `BACKGROUND_MASK` (8 bits).
  static const int backgroundMask = 0xFF << backgroundOffset;

  /// 1:1: `SemanticTokensProviderStylingConstants.NO_STYLING` — every semantic
  /// control bit set, i.e. "the semantic token overrides nothing".
  static const int noStyling = 0x7FFFFFFF;

  /// Packs one resolved [SemanticTokenStyle] the way
  /// `SemanticTokensProviderStyling.getMetadata` does.
  ///
  /// A property the style leaves `null` contributes no `SEMANTIC_USE_*` bit, so
  /// the TextMate token underneath keeps showing through. A style that sets
  /// nothing resolves to [noStyling] (upstream: `if (metadata === 0) metadata =
  /// NO_STYLING`).
  static int encode(SemanticTokenStyle style) {
    int metadata = 0;
    final bool? italic = style.italic;
    if (italic != null) {
      metadata |=
          ((italic ? FontStyle.italic : 0) << fontStyleOffset) | useItalic;
    }
    final bool? bold = style.bold;
    if (bold != null) {
      metadata |= ((bold ? FontStyle.bold : 0) << fontStyleOffset) | useBold;
    }
    final bool? underline = style.underline;
    if (underline != null) {
      metadata |= ((underline ? FontStyle.underline : 0) << fontStyleOffset) |
          useUnderline;
    }
    final bool? strikethrough = style.strikethrough;
    if (strikethrough != null) {
      metadata |=
          ((strikethrough ? FontStyle.strikethrough : 0) << fontStyleOffset) |
          useStrikethrough;
    }
    final int? foreground = style.foreground;
    if (foreground != null) {
      // Upstream stores a *color id*; the port stores the ARGB value. The render
      // layer only cares that the bits are present and consistent.
      metadata |= useForeground;
    }
    if (style.background != null) metadata |= useBackground;
    return metadata == 0 ? noStyling : metadata;
  }
}

/// 1:1: `ITokenStyle` (`themeService.ts:66`) — every property is optional so a
/// rule can set only the foreground, only bold, etc.
class SemanticTokenStyle {
  const SemanticTokenStyle({
    this.foreground,
    this.background,
    this.bold,
    this.italic,
    this.underline,
    this.strikethrough,
  });

  /// `0xAARRGGBB`, or null when the rule/theme did not set one.
  final int? foreground;

  /// `0xAARRGGBB`, or null when the rule/theme did not set one.
  ///
  /// Upstream's `ITokenStyle` (`themeService.ts:66`) has no `background`, but
  /// `MetadataConsts.SEMANTIC_USE_BACKGROUND` exists and `addSparseTokens`
  /// honours it, so the field is kept and stays null unless a rule sets it.
  final int? background;

  final bool? bold;
  final bool? italic;
  final bool? underline;
  final bool? strikethrough;

  /// Whether this style sets no property at all (upstream's `TokenStyle` with
  /// five `undefined` fields).
  bool get isEmpty =>
      foreground == null &&
      background == null &&
      bold == null &&
      italic == null &&
      underline == null &&
      strikethrough == null;

  @override
  String toString() => 'SemanticTokenStyle(foreground: $foreground, '
      'background: $background, bold: $bold, italic: $italic, '
      'underline: $underline, '
      'strikethrough: $strikethrough)';
}

/// 1:1: `parseClassifierString` (`tokenClassificationRegistry.ts:496`).
///
/// Splits `type(.modifier)*(:language)?` from the **right**, so a modifier or
/// language segment may not itself contain `.`/`:`. [defaultLanguage] is kept
/// when the string carries no language suffix.
({String type, List<String> modifiers, String? language})
parseSemanticTokenSelector(String selector, {String? defaultLanguage}) {
  int end = selector.length;
  String? language = defaultLanguage;
  final List<String> modifiers = <String>[];
  for (int i = selector.length - 1; i >= 0; i--) {
    final String character = selector[i];
    if (character == ':' || character == '.') {
      final String segment = selector.substring(i + 1, end);
      end = i;
      if (character == ':') {
        language = segment;
      } else {
        modifiers.add(segment);
      }
    }
  }
  return (type: selector.substring(0, end), modifiers: modifiers, language: language);
}

/// 1:1: `TOKEN_TYPE_WILDCARD`.
const String semanticTokenTypeWildcard = '*';

/// 1:1: `TokenSelector` — a parsed selector that can score a token.
class SemanticTokenSelector {
  const SemanticTokenSelector({
    required this.type,
    required this.modifiers,
    this.language,
    required this.id,
  });

  /// Parses [selector] with `parseTokenSelector`'s invalid-selector rule: an
  /// empty type yields a selector that never matches.
  factory SemanticTokenSelector.parse(String selector, {String? language}) {
    final ({String type, List<String> modifiers, String? language}) parsed =
        parseSemanticTokenSelector(selector, defaultLanguage: language);
    final List<String> sortedModifiers = <String>[...parsed.modifiers]..sort();
    return SemanticTokenSelector(
      type: parsed.type,
      modifiers: parsed.modifiers,
      language: parsed.language,
      id: '${<String>[parsed.type, ...sortedModifiers].join('.')}'
          '${parsed.language != null ? ':${parsed.language}' : ''}',
    );
  }

  final String type;
  final List<String> modifiers;
  final String? language;

  /// 1:1: `TokenSelector.id`.
  final String id;

  /// 1:1: `parseTokenSelector(...).match`.
  ///
  /// Returns the score (`-1` = no match). A language selector adds 10, the type
  /// hierarchy position adds `100 - level`, and each required modifier adds 100
  /// — so `type.modifier` always beats a bare `type`.
  int match(
    String tokenType,
    List<String> tokenModifiers,
    String tokenLanguage, {
    Map<String, String> superTypes = defaultSemanticTokenSuperTypes,
  }) {
    if (type.isEmpty) return -1;
    int score = 0;
    final String? selectorLanguage = language;
    if (selectorLanguage != null) {
      if (selectorLanguage != tokenLanguage) return -1;
      score += 10;
    }
    if (type != semanticTokenTypeWildcard) {
      final List<String> hierarchy = semanticTokenTypeHierarchy(
        tokenType,
        superTypes,
      );
      final int level = hierarchy.indexOf(type);
      if (level == -1) return -1;
      score += 100 - level;
    }
    for (final String selectorModifier in modifiers) {
      if (!tokenModifiers.contains(selectorModifier)) return -1;
    }
    return score + modifiers.length * 100;
  }

  @override
  String toString() => 'SemanticTokenSelector($id)';
}

/// 1:1: `TokenClassificationRegistry.getTypeHierarchy` — the type followed by
/// its super types, nearest first.
List<String> semanticTokenTypeHierarchy(
  String type, [
  Map<String, String> superTypes = defaultSemanticTokenSuperTypes,
]) {
  final List<String> hierarchy = <String>[type];
  String? current = superTypes[type];
  // A malformed (cyclic) super-type chain must not hang the editor.
  final Set<String> seen = <String>{type};
  while (current != null && seen.add(current)) {
    hierarchy.add(current);
    current = superTypes[current];
  }
  return hierarchy;
}

/// The super-type links among upstream's default token types.
///
/// `createDefaultTokenClassificationRegistry` registers `member` with
/// `superType: 'method'` and everything else without a super type
/// (`tokenClassificationRegistry.ts:545-573`).
const Map<String, String> defaultSemanticTokenSuperTypes = <String, String>{
  'member': 'method',
};

/// One theme rule: `selector` plus the style it contributes.
class SemanticTokenStyleRule {
  const SemanticTokenStyleRule({required this.selector, required this.style});

  final SemanticTokenSelector selector;
  final SemanticTokenStyle style;

  /// Builds a rule from a `semanticTokenColors` map entry (`'type.modifier'` or
  /// `'type.modifier:language'` → `0xAARRGGBB`).
  factory SemanticTokenStyleRule.fromColorEntry(String key, int argb) =>
      SemanticTokenStyleRule(
        selector: SemanticTokenSelector.parse(key),
        style: SemanticTokenStyle(foreground: argb),
      );

  @override
  String toString() => 'SemanticTokenStyleRule(${selector.id}, $style)';
}

/// Resolves a TextMate theme's style for a set of probe scopes.
///
/// 1:1: `ColorThemeData.resolveScopes` (`colorThemeData.ts:341`), narrowed to
/// the part semantic-token styling needs: the first probe scope with a matching
/// TextMate rule supplies the foreground and/or font style. Returns null when no
/// probe scope matches.
typedef SemanticTokenScopeResolver = SemanticTokenStyle? Function(
  List<String> scopesToProbe,
);

/// 1:1: `registerTokenStyleDefault` (`tokenClassificationRegistry.ts:568-586`).
///
/// When a theme defines no `semanticTokenColors` rule for a property, upstream
/// probes the TextMate theme with these scopes, which is why semantic tokens
/// pick up sensible colours "for free". Order matters: the first matching
/// default rule with a higher score wins.
class SemanticTokenDefaultRule {
  const SemanticTokenDefaultRule({
    required this.selector,
    required this.scopesToProbe,
  });

  final SemanticTokenSelector selector;
  final List<String> scopesToProbe;
}

/// 1:1: the `registerTokenStyleDefault` calls at the end of
/// `createDefaultTokenClassificationRegistry`.
const List<SemanticTokenDefaultRule> defaultSemanticTokenStyleDefaults =
    <SemanticTokenDefaultRule>[
  SemanticTokenDefaultRule(
    selector: SemanticTokenSelector(
      type: 'variable',
      modifiers: <String>['readonly'],
      id: 'variable.readonly',
    ),
    scopesToProbe: <String>['variable.other.constant'],
  ),
  SemanticTokenDefaultRule(
    selector: SemanticTokenSelector(
      type: 'property',
      modifiers: <String>['readonly'],
      id: 'property.readonly',
    ),
    scopesToProbe: <String>['variable.other.constant.property'],
  ),
  SemanticTokenDefaultRule(
    selector: SemanticTokenSelector(
      type: 'type',
      modifiers: <String>['defaultLibrary'],
      id: 'type.defaultLibrary',
    ),
    scopesToProbe: <String>['support.type'],
  ),
  SemanticTokenDefaultRule(
    selector: SemanticTokenSelector(
      type: 'class',
      modifiers: <String>['defaultLibrary'],
      id: 'class.defaultLibrary',
    ),
    scopesToProbe: <String>['support.class'],
  ),
  SemanticTokenDefaultRule(
    selector: SemanticTokenSelector(
      type: 'interface',
      modifiers: <String>['defaultLibrary'],
      id: 'interface.defaultLibrary',
    ),
    scopesToProbe: <String>['support.class'],
  ),
  SemanticTokenDefaultRule(
    selector: SemanticTokenSelector(
      type: 'variable',
      modifiers: <String>['defaultLibrary'],
      id: 'variable.defaultLibrary',
    ),
    scopesToProbe: <String>['support.variable', 'support.other.variable'],
  ),
  SemanticTokenDefaultRule(
    selector: SemanticTokenSelector(
      type: 'variable',
      modifiers: <String>['defaultLibrary', 'readonly'],
      id: 'variable.defaultLibrary.readonly',
    ),
    scopesToProbe: <String>['support.constant'],
  ),
  SemanticTokenDefaultRule(
    selector: SemanticTokenSelector(
      type: 'property',
      modifiers: <String>['defaultLibrary'],
      id: 'property.defaultLibrary',
    ),
    scopesToProbe: <String>['support.variable.property'],
  ),
  SemanticTokenDefaultRule(
    selector: SemanticTokenSelector(
      type: 'property',
      modifiers: <String>['defaultLibrary', 'readonly'],
      id: 'property.defaultLibrary.readonly',
    ),
    scopesToProbe: <String>['support.constant.property'],
  ),
  SemanticTokenDefaultRule(
    selector: SemanticTokenSelector(
      type: 'function',
      modifiers: <String>['defaultLibrary'],
      id: 'function.defaultLibrary',
    ),
    scopesToProbe: <String>['support.function'],
  ),
  SemanticTokenDefaultRule(
    selector: SemanticTokenSelector(
      type: 'member',
      modifiers: <String>['defaultLibrary'],
      id: 'member.defaultLibrary',
    ),
    scopesToProbe: <String>['support.function'],
  ),
];

/// 1:1: `ColorThemeData.getTokenStyle` (`colorThemeData.ts:173-251`).
///
/// Every property is resolved independently: a rule only replaces a property
/// when its match score is at least the score that set it before, so more
/// specific selectors win and a later rule breaks a tie. Properties no rule
/// defined fall back to [scopeResolver]'s probe-scope result — upstream's
/// "set the resolved scores to MAX_VALUE, then only fill what is still
/// undefined" step.
SemanticTokenStyle resolveSemanticTokenStyle({
  required String tokenType,
  required List<String> tokenModifiers,
  required String language,
  List<SemanticTokenStyleRule> rules = const <SemanticTokenStyleRule>[],
  SemanticTokenScopeResolver? scopeResolver,
  List<SemanticTokenDefaultRule> defaults = defaultSemanticTokenStyleDefaults,
  Map<String, String> superTypes = defaultSemanticTokenSuperTypes,
}) {
  int? foreground;
  bool? bold;
  bool? underline;
  bool? strikethrough;
  bool? italic;
  int foregroundScore = -1;
  int boldScore = -1;
  int underlineScore = -1;
  int strikethroughScore = -1;
  int italicScore = -1;

  void processStyle(int matchScore, SemanticTokenStyle style) {
    final int? styleForeground = style.foreground;
    if (styleForeground != null && foregroundScore <= matchScore) {
      foregroundScore = matchScore;
      foreground = styleForeground;
    }
    final bool? styleBold = style.bold;
    if (styleBold != null && boldScore <= matchScore) {
      boldScore = matchScore;
      bold = styleBold;
    }
    final bool? styleUnderline = style.underline;
    if (styleUnderline != null && underlineScore <= matchScore) {
      underlineScore = matchScore;
      underline = styleUnderline;
    }
    final bool? styleStrikethrough = style.strikethrough;
    if (styleStrikethrough != null && strikethroughScore <= matchScore) {
      strikethroughScore = matchScore;
      strikethrough = styleStrikethrough;
    }
    final bool? styleItalic = style.italic;
    if (styleItalic != null && italicScore <= matchScore) {
      italicScore = matchScore;
      italic = styleItalic;
    }
  }

  for (final SemanticTokenStyleRule rule in rules) {
    final int score = rule.selector.match(
      tokenType,
      tokenModifiers,
      language,
      superTypes: superTypes,
    );
    if (score >= 0) processStyle(score, rule.style);
  }

  final bool hasUndefinedProperty = foregroundScore == -1 ||
      boldScore == -1 ||
      underlineScore == -1 ||
      strikethroughScore == -1 ||
      italicScore == -1;
  final SemanticTokenScopeResolver? resolver = scopeResolver;
  if (hasUndefinedProperty && resolver != null) {
    // Upstream pins the already-resolved scores to MAX_VALUE first, so the
    // defaults below cannot overwrite them.
    foregroundScore = foreground == null ? foregroundScore : 0x7FFFFFFF;
    boldScore = bold == null ? boldScore : 0x7FFFFFFF;
    underlineScore = underline == null ? underlineScore : 0x7FFFFFFF;
    strikethroughScore = strikethrough == null ? strikethroughScore : 0x7FFFFFFF;
    italicScore = italic == null ? italicScore : 0x7FFFFFFF;
    for (final SemanticTokenDefaultRule rule in defaults) {
      final int score = rule.selector.match(
        tokenType,
        tokenModifiers,
        language,
        superTypes: superTypes,
      );
      if (score < 0) continue;
      final SemanticTokenStyle? probed = resolver(rule.scopesToProbe);
      if (probed != null) processStyle(score, probed);
    }
  }

  return SemanticTokenStyle(
    foreground: foreground,
    bold: bold,
    underline: underline,
    strikethrough: strikethrough,
    italic: italic,
  );
}

/// 1:1: `SemanticTokensProviderStyling`.
///
/// Maps `(tokenTypeIndex, tokenModifierSet, languageId)` to packed metadata,
/// expanding the legend's modifier bit mask into modifier names and caching the
/// result — upstream's `HashTable` keyed on the same triple. An unknown token
/// type index or a style that sets nothing yields
/// [SemanticTokenMetadata.noStyling].
class SemanticTokenStyling {
  SemanticTokenStyling({
    required this.legend,
    this.rules = const <SemanticTokenStyleRule>[],
    this.scopeResolver,
    this.defaults = defaultSemanticTokenStyleDefaults,
    this.superTypes = defaultSemanticTokenSuperTypes,
  });

  final SemanticTokensLegend legend;
  final SemanticTokenScopeResolver? scopeResolver;
  final List<SemanticTokenDefaultRule> defaults;
  final Map<String, String> superTypes;
  final List<SemanticTokenStyleRule> rules;

  /// 1:1: the `HashTable` metadata cache. Keyed by the same triple upstream
  /// hashes so a cache hit is semantically identical.
  final Map<String, int> _cache = <String, int>{};

  /// Resolved styles, keyed like [_cache]. Upstream only stores the packed
  /// metadata because its colour ids live inside it; the port's colours are
  /// ARGB ints, so the style object is kept alongside for the merge step.
  final Map<String, SemanticTokenStyle> _styleCache =
      <String, SemanticTokenStyle>{};

  /// The same theme rules bound to [legend] — upstream
  /// `SemanticTokensStylingService.getStyling(provider)` builds one styling
  /// per provider from `provider.getLegend()` while the theme rules are
  /// shared. The metadata caches are legend-bound, so the derived styling
  /// starts with empty caches.
  ///
  /// Returns `this` when [legend] already equals [this.legend] (same token
  /// types/modifiers in order), so callers can use it unconditionally.
  SemanticTokenStyling withLegend(SemanticTokensLegend legend) {
    if (_sameLegend(legend, this.legend)) return this;
    return SemanticTokenStyling(
      legend: legend,
      rules: rules,
      scopeResolver: scopeResolver,
      defaults: defaults,
      superTypes: superTypes,
    );
  }

  static bool _sameLegend(SemanticTokensLegend a, SemanticTokensLegend b) {
    if (identical(a, b)) return true;
    if (a.tokenTypes.length != b.tokenTypes.length ||
        a.tokenModifiers.length != b.tokenModifiers.length) {
      return false;
    }
    for (int i = 0; i < a.tokenTypes.length; i++) {
      if (a.tokenTypes[i] != b.tokenTypes[i]) return false;
    }
    for (int i = 0; i < a.tokenModifiers.length; i++) {
      if (a.tokenModifiers[i] != b.tokenModifiers[i]) return false;
    }
    return true;
  }

  /// 1:1: `getMetadata(tokenTypeIndex, tokenModifierSet, languageId)`.
  int getMetadata(
    int tokenTypeIndex,
    int tokenModifierSet,
    String languageId,
  ) {
    final String cacheKey = '$tokenTypeIndex/$tokenModifierSet/$languageId';
    final int? cached = _cache[cacheKey];
    if (cached != null) return cached;

    final SemanticTokenStyle style = getStyle(
      tokenTypeIndex,
      tokenModifierSet,
      languageId,
    );
    final int metadata = style.isEmpty
        // 1:1: "unknown token type index" and "nothing set" both resolve to
        // NO_STYLING, cached under the offending key so repeated bad data costs
        // one lookup.
        ? SemanticTokenMetadata.noStyling
        : SemanticTokenMetadata.encode(style);
    _cache[cacheKey] = metadata;
    return metadata;
  }

  /// The resolved style for a legend triple.
  ///
  /// An unknown token type index or a legend modifier bit outside the legend
  /// resolves to an empty style, which [getMetadata] reports as
  /// [SemanticTokenMetadata.noStyling] — the token then shows the TextMate
  /// styling unchanged.
  SemanticTokenStyle getStyle(
    int tokenTypeIndex,
    int tokenModifierSet,
    String languageId,
  ) {
    final String cacheKey = '$tokenTypeIndex/$tokenModifierSet/$languageId';
    final SemanticTokenStyle? cached = _styleCache[cacheKey];
    if (cached != null) return cached;

    final String tokenType = tokenTypeIndex >= 0 &&
            tokenTypeIndex < legend.tokenTypes.length
        ? legend.tokenTypes[tokenTypeIndex]
        : '';
    SemanticTokenStyle style;
    if (tokenType.isNotEmpty) {
      final List<String> tokenModifiers = <String>[];
      int modifierSet = tokenModifierSet;
      for (int modifierIndex = 0;
          modifierSet > 0 && modifierIndex < legend.tokenModifiers.length;
          modifierIndex++) {
        if ((modifierSet & 1) != 0) {
          tokenModifiers.add(legend.tokenModifiers[modifierIndex]);
        }
        modifierSet = modifierSet >> 1;
      }
      // Bits beyond the legend are ignored (upstream only traces them).
      style = resolveSemanticTokenStyle(
        tokenType: tokenType,
        tokenModifiers: tokenModifiers,
        language: languageId,
        rules: rules,
        scopeResolver: scopeResolver,
        defaults: defaults,
        superTypes: superTypes,
      );
    } else {
      style = const SemanticTokenStyle();
    }
    _styleCache[cacheKey] = style;
    return style;
  }

  /// Drops the metadata cache (a theme change invalidates every entry).
  void clearCache() {
    _cache.clear();
    _styleCache.clear();
  }

  /// Number of cached entries (diagnostics/tests).
  int get cacheSize => _cache.length;
}

/// 1:1: one `SparseLineTokens` entry — a half-open `[startCharacter,
/// endCharacter)` range plus its packed metadata (`sparseMultilineTokens.ts`).
class SemanticTokenLineSpan {
  const SemanticTokenLineSpan({
    required this.startCharacter,
    required this.endCharacter,
    required this.metadata,
    this.style = const SemanticTokenStyle(),
  });

  /// 0-based start offset within the line.
  final int startCharacter;

  /// 0-based *exclusive* end offset within the line (upstream's `endCharacter`).
  final int endCharacter;

  /// Packed [SemanticTokenMetadata].
  final int metadata;

  /// The resolved style the metadata was packed from. Upstream recovers the
  /// colour from the packed bits (a 9-bit colour id); the port keeps the ARGB
  /// values here because they do not fit the packed layout.
  final SemanticTokenStyle style;

  int get length => endCharacter - startCharacter;

  @override
  String toString() =>
      'SemanticTokenLineSpan($startCharacter..$endCharacter, $metadata, $style)';
}

/// 1:1: the tokens of one line (`SparseMultilineTokens.getLineTokens`).
class SemanticTokenLine {
  const SemanticTokenLine({required this.lineNumber, required this.spans});

  /// 1-based line number.
  final int lineNumber;
  final List<SemanticTokenLineSpan> spans;

  @override
  String toString() => 'SemanticTokenLine($lineNumber, $spans)';
}

/// One-shot diagnostics, 1:1 with `SemanticTokensProviderStyling`'s
/// `_hasWarned*` flags: upstream logs each class of malformed data at most once
/// per styling instance so a broken provider cannot flood the log.
class SemanticTokenDiagnostics {
  /// 1:1: `warnOverlappingSemanticTokens` messages, in first-occurrence order.
  final List<String> warnings = <String>[];

  bool _hasWarnedOverlappingTokens = false;
  bool _hasWarnedInvalidLengthTokens = false;
  bool _hasWarnedInvalidEditStart = false;
  bool _hasWarnedInvalidEditDeleteCount = false;

  /// 1:1: `warnOverlappingSemanticTokens(lineNumber, startColumn)`.
  void warnOverlappingSemanticTokens(int lineNumber, int startColumn) {
    if (_hasWarnedOverlappingTokens) return;
    _hasWarnedOverlappingTokens = true;
    warnings.add(
      'Overlapping semantic tokens detected at lineNumber $lineNumber, '
      'column $startColumn',
    );
  }

  /// 1:1: `warnInvalidLengthSemanticTokens(lineNumber, startColumn)`.
  void warnInvalidLengthSemanticTokens(int lineNumber, int startColumn) {
    if (_hasWarnedInvalidLengthTokens) return;
    _hasWarnedInvalidLengthTokens = true;
    warnings.add(
      'Semantic token with invalid length detected at lineNumber '
      '$lineNumber, column $startColumn',
    );
  }

  /// 1:1: `warnInvalidEditStart(...)`.
  void warnInvalidEditStart(
    String? previousResultId,
    String? resultId,
    int editIndex,
    int editStart,
    int maxExpectedStart,
  ) {
    if (_hasWarnedInvalidEditStart) return;
    _hasWarnedInvalidEditStart = true;
    warnings.add(
      'Invalid semantic tokens edit detected (previousResultId: '
      '$previousResultId, resultId: $resultId) at edit #$editIndex: The '
      'provided start offset $editStart is outside the previous data '
      '(length $maxExpectedStart).',
    );
  }

  /// 1:1: `warnInvalidEditDeleteCount(...)`.
  void warnInvalidEditDeleteCount(
    String? previousResultId,
    String? resultId,
    int srcLength,
    int deltaLength,
  ) {
    if (_hasWarnedInvalidEditDeleteCount) return;
    _hasWarnedInvalidEditDeleteCount = true;
    warnings.add(
      'Invalid semantic tokens edit detected (previousResultId: '
      '$previousResultId, resultId: $resultId): The edits delete more tokens '
      'than the previous data contains (previous length $srcLength, computed '
      'length ${srcLength + deltaLength}).',
    );
  }
}

/// 1:1: `toMultilineTokens2` (`semanticTokensProviderStyling.ts:152`).
///
/// Walks the flat 5-integer-per-token array, accumulating `deltaLine` /
/// `deltaStart` into absolute `(lineNumber, startCharacter)` (1-based line,
/// 0-based character — the upstream representation), resolves each token's
/// metadata through [styling] and keeps only the tokens that actually override
/// something.
///
/// Two classes of malformed data are dropped exactly like upstream:
///  * `endCharacter <= startCharacter` (most likely a negative length cast to
///    uint32) → `warnInvalidLengthSemanticTokens`, token skipped;
///  * a token overlapping the previous token on the same line →
///    `warnOverlappingSemanticTokens`, token skipped.
///
/// Upstream splits the result into ~400-token `SparseMultilineTokens` areas to
/// bound per-area memory; the port returns one flat per-line list because it has
/// no piece table over token areas, and the observable per-line result is the
/// same.
List<SemanticTokenLine> toSemanticTokenLines(
  SemanticTokens tokens,
  SemanticTokenStyling styling,
  String languageId, {
  SemanticTokenDiagnostics? diagnostics,
}) {
  // Providers that only hand over decoded tokens (the LSP adapter, the built-in
  // providers) leave `rawData` empty; re-encode them so both shapes go through
  // the same upstream algorithm.
  final List<int> data = tokens.rawData.isNotEmpty
      ? tokens.rawData
      : encodeSemanticTokens(tokens.data, styling.legend);
  final int tokenCount = data.length ~/ 5;
  final Map<int, List<SemanticTokenLineSpan>> byLine =
      <int, List<SemanticTokenLineSpan>>{};

  int lastLineNumber = 1;
  int lastStartCharacter = 0;
  int prevLineNumber = 0;
  int prevEndCharacter = 0;

  for (int tokenIndex = 0; tokenIndex < tokenCount; tokenIndex++) {
    final int srcOffset = 5 * tokenIndex;
    // Upstream reads a `Uint32Array` and casts the sums with `| 0`, i.e. into
    // int32. Dart's int is 64-bit, so the wrapping has to be applied explicitly,
    // otherwise a negative length stored as 4294967292 would stay a huge
    // positive length instead of becoming -4 and being rejected below.
    final int deltaLine = _uint32(data[srcOffset]);
    final int deltaCharacter = _uint32(data[srcOffset + 1]);
    final int lineNumber = _int32(lastLineNumber + deltaLine);
    final int startCharacter = deltaLine == 0
        ? _int32(lastStartCharacter + deltaCharacter)
        : _int32(deltaCharacter);
    final int length = _int32(_uint32(data[srcOffset + 2]));
    final int endCharacter = _int32(startCharacter + length);
    final int tokenTypeIndex = data[srcOffset + 3];
    final int tokenModifierSet = data[srcOffset + 4];

    if (lineNumber < 1 || startCharacter < 0 || endCharacter <= startCharacter) {
      diagnostics?.warnInvalidLengthSemanticTokens(
        lineNumber,
        startCharacter + 1,
      );
    } else if (prevLineNumber == lineNumber && prevEndCharacter > startCharacter) {
      diagnostics?.warnOverlappingSemanticTokens(
        lineNumber,
        startCharacter + 1,
      );
    } else {
      final SemanticTokenStyle style = styling.getStyle(
        tokenTypeIndex,
        tokenModifierSet,
        languageId,
      );
      final int metadata = style.isEmpty
          ? SemanticTokenMetadata.noStyling
          : SemanticTokenMetadata.encode(style);
      if (metadata != SemanticTokenMetadata.noStyling) {
        (byLine[lineNumber] ??= <SemanticTokenLineSpan>[]).add(
          SemanticTokenLineSpan(
            startCharacter: startCharacter,
            endCharacter: endCharacter,
            metadata: metadata,
            style: style,
          ),
        );
        prevLineNumber = lineNumber;
        prevEndCharacter = endCharacter;
      }
    }

    lastLineNumber = lineNumber;
    lastStartCharacter = startCharacter;
  }

  final List<int> lineNumbers = byLine.keys.toList()..sort();
  return <SemanticTokenLine>[
    for (final int lineNumber in lineNumbers)
      SemanticTokenLine(lineNumber: lineNumber, spans: byLine[lineNumber]!),
  ];
}

/// 1:1: a `Uint32Array` read — the raw `data` entries are unsigned 32-bit.
int _uint32(int value) => value & 0xFFFFFFFF;

/// 1:1: a `| 0` cast — `Uint32Array` arithmetic in upstream wraps to int32.
int _int32(int value) {
  final int unsigned = value & 0xFFFFFFFF;
  return unsigned >= 0x80000000 ? unsigned - 0x100000000 : unsigned;
}
