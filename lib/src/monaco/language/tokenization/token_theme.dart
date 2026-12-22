// Editor token theme (`TokenTheme`) — the theme matcher `_toBinaryTokens` uses
// to turn classic token scopes into encoded metadata (MON-CORE-01, wave140).
//
// Upstream reference (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/common/languages/supports/tokenization.ts:24-37`
//       `ITokenThemeRule { token; foreground?; background?; fontStyle? }`;
//   * `:39-55` `ParsedTokenThemeRule`;
//   * `:59-101` `parseTokenTheme` — string `fontStyle` ('italic bold ...') ->
//       `FontStyle` bits, missing fontStyle stays `FontStyle.NotSet (-1)`;
//   * `:103-153` `resolveParsedTokenThemeRules` — sort by token then index,
//       consume the leading empty-token rules as defaults (last wins per
//       field), then intern the default foreground / background colours and
//       every rule's colours, inserting rules into the trie;
//   * `:155-190` `ColorMap` (port: [TokenColorMap]) — 0 is "unset"; `null` ->
//       0; colour hex is `#?RRGGBB(AA)?`, upper-cased; ids are handed out in
//       first-use order, with `customTokenColors` before the defaults;
//   * `:192-240` `TokenTheme.createFromRawTokenTheme` /
//       `createFromParsedTokenTheme` / `getColorMap` / `getThemeTrieElement` /
//       `_match` / `match`: `match(languageId, token)` adds the standard token
//       type bits (from `toStandardTokenType(token)`) and the language id bits
//       to the rule metadata, caching the language-independent part by
//       `token`;
//   * `:242-257` `toStandardTokenType`: `/\b(comment|string|regex|regexp)\b/`
//       over the scope string, else `StandardTokenType.Other`;
//   * `:270-370` `ThemeTrieElementRule` / `ExternalThemeTrieElement` /
//       `ThemeTrieElement`: dot-separated prefix trie over the token string;
//       `match` walks as far as the token's segments exist and returns the
//       deepest existing element's main rule (a rule for `keyword` therefore
//       applies to `keyword.ts`, `keyword.flow.ts`, ...; a rule for
//       `constant.numeric` applies to `constant.numeric.hex.baz`);
//   * `src/vs/editor/standalone/browser/standaloneLanguages.ts:209-238`
//       `TokenizationSupportAdapter._toBinaryTokens`:
//       `metadata = tokenTheme.match(languageId, t.scopes) |
//       MetadataConsts.BALANCED_BRACKETS_MASK`, adjacent tokens with equal
//       metadata collapsed, first start forced to 0, later starts forced to be
//       non-decreasing (see `classic_encoded_adapter.dart`).
//
// Name note: the editor `TokenTheme` is a different class from the
// vscode-textmate `Theme` (`textmate/theme.dart`). The textmate theme matches
// full scope *stacks* and supports parent scopes and font families; the editor
// token theme matches one scope string (`keyword.ts`, `string.key.json`) by
// dot-separated prefix and only knows fontStyle/foreground/background. The
// port prefixes the editor helper types (`TokenColorMap`,
// `TokenThemeTrieElementRule`, `TokenThemeTrieElement`) so both files can be
// imported without aliasing; `TokenTheme`, `ParsedTokenThemeRule` and
// `TokenThemeRule` keep the upstream names.
//
// `TokenTheme.fromRawTheme` is the port bridge from the TextMate-shaped
// `MonacoTheme.tokenTheme` (`RawTheme`) to the editor token theme. It parses
// the raw theme with the port's TextMate `parseTheme`, sorts like the TextMate
// resolver (`scope`, `parentScopes`, `index`) and seeds [TokenColorMap] with
// the theme's TextMate colour table, so the colour ids carried by the encoded
// metadata equal the ids `MonacoThemeService.themeColorMapFor` installs on the
// tokenization registry (`Theme.getColorMap()`): `_toBinaryTokens` metadata
// ids and the registry colour table agree, which is the upstream invariant
// (`TokenTheme.getColorMap()` is what `TokenizationRegistry.setColorMap`
// receives). Rules with parent scopes are inserted into the simple token trie
// without their parent selector (the editor `ITokenThemeRule` has no parent
// scope concept); the built-in Monaco themes and plain `RawTheme` token rules
// have none.

import '../../textmate/encoded_token_attributes.dart';
import '../../textmate/theme.dart'
    show ParsedThemeRule, RawTheme, Theme, parseTheme;
import '../../textmate/utils.dart' show strArrCmp, strcmp;

/// 1:1: upstream `ITokenThemeRule` (`tokenization.ts:24-37`): one raw theme
/// rule. `token` is the dot-separated token selector (`''` is the default
/// rule); colours are hex strings (`#RRGGBB` or `RRGGBB[AA]`); [fontStyle] is
/// the space-separated string form (`'italic bold underline'`).
class TokenThemeRule {
  const TokenThemeRule({
    this.token = '',
    this.foreground,
    this.background,
    this.fontStyle,
  });

  final String token;
  final String? foreground;
  final String? background;
  final String? fontStyle;

  @override
  String toString() =>
      'TokenThemeRule(token: $token, foreground: $foreground, '
      'background: $background, fontStyle: $fontStyle)';
}

/// 1:1: upstream `ParsedTokenThemeRule` (`tokenization.ts:39-55`).
///
/// [fontStyle] is `FontStyle.notSet` when the raw rule had
/// no fontStyle string, or an OR-mask of [FontStyle] otherwise; [foreground]
/// / [background] are the raw strings (possibly without `#`) or null.
class ParsedTokenThemeRule {
  const ParsedTokenThemeRule(
    this.token,
    this.index,
    this.fontStyle,
    this.foreground,
    this.background,
  );

  final String token;

  /// Position of the rule in the source list (used for stable tie-breaking
  /// when two rules select the same token; later index wins).
  final int index;

  /// `-1` ([FontStyle.notSet]) if not set; an OR-mask of [FontStyle]
  /// otherwise.
  final int fontStyle;
  final String? foreground;
  final String? background;

  @override
  bool operator ==(Object other) =>
      other is ParsedTokenThemeRule &&
      other.token == token &&
      other.index == index &&
      other.fontStyle == fontStyle &&
      other.foreground == foreground &&
      other.background == background;

  @override
  int get hashCode =>
      Object.hash(token, index, fontStyle, foreground, background);

  @override
  String toString() =>
      'ParsedTokenThemeRule($token, $index, $fontStyle, $foreground, '
      '$background)';
}

/// 1:1: upstream `parseTokenTheme(source)` (`tokenization.ts:59-101`): turns
/// raw rules into [ParsedTokenThemeRule]s. A string fontStyle starts from
/// [FontStyle.none] and ORs the `'italic'`, `'bold'`, `'underline'`,
/// `'strikethrough'` segments (`''` therefore becomes `FontStyle.none`); a
/// missing / non-string fontStyle stays [FontStyle.notSet]. Foreground and
/// background are kept verbatim when they are strings.
List<ParsedTokenThemeRule> parseTokenTheme(List<TokenThemeRule> source) {
  final List<ParsedTokenThemeRule> result = <ParsedTokenThemeRule>[];
  for (int i = 0, len = source.length; i < len; i++) {
    final TokenThemeRule entry = source[i];

    int fontStyle = FontStyle.notSet;
    final String? fontStyleString = entry.fontStyle;
    if (fontStyleString != null) {
      fontStyle = FontStyle.none;

      final List<String> segments = fontStyleString.split(' ');
      for (int j = 0, lenJ = segments.length; j < lenJ; j++) {
        final String segment = segments[j];
        switch (segment) {
          case 'italic':
            fontStyle = fontStyle | FontStyle.italic;
          case 'bold':
            fontStyle = fontStyle | FontStyle.bold;
          case 'underline':
            fontStyle = fontStyle | FontStyle.underline;
          case 'strikethrough':
            fontStyle = fontStyle | FontStyle.strikethrough;
        }
      }
    }

    final String? foreground = entry.foreground is String
        ? entry.foreground
        : null;
    final String? background = entry.background is String
        ? entry.background
        : null;

    result.add(
      ParsedTokenThemeRule(entry.token, i, fontStyle, foreground, background),
    );
  }
  return result;
}

/// 1:1: upstream `strcmp` (`tokenization.ts:267-277`): UTF-16 lexicographic
/// compare returning -1 / 0 / 1 (Dart strings compare by code unit too).
///
/// Named `tokenThemeStandardTokenType` here because
/// `language/unicode_highlighter.dart` already exports a `toStandardTokenType`
/// with the Unicode-highlighting token type enum (semi_code_editor imports
/// both libraries).
///
/// Named `tokenThemeStrcmp` here because `textmate/utils.dart` already
/// exports a `strcmp` with the same contract.
int tokenThemeStrcmp(String a, String b) {
  if (a.compareTo(b) < 0) return -1;
  if (a.compareTo(b) > 0) return 1;
  return 0;
}

/// The one operation `_toBinaryTokens` needs from the editor token theme
/// (`TokenTheme.match(languageId, token)` upstream).
///
/// [TokenTheme] implements it; the adapter accepts this interface so tests
/// can supply a mock resolver (upstream's `MockTokenTheme extends TokenTheme`)
/// without constructing a full trie.
abstract interface class TokenThemeResolver {
  /// Returns the metadata word for [token] in the language whose encoded id
  /// is [languageId]: fontStyle / foreground / background ids, standard token
  /// type bits and language-id bits (no balanced-brackets bit — the binary
  /// token adapter ORs that in).
  int match(int languageId, String token);
}

/// 1:1: editor `ColorMap` (`tokenization.ts:155-190`), port representation.
///
/// Color ids are 1-based (`0` is the "unset" sentinel and `null` maps to 0);
/// ids are handed out in first-use order. The port stores the table as
/// `List<String?>` (index 0 null) in `#RRGGBB[AA]` uppercase form, the same
/// shape `TokenizationRegistry.getColorMap()` exposes and
/// [EncodedLineTokens.getInlineStyle] indexes.
///
/// Upstream's regex is `^#?([0-9A-Fa-f]{6})([0-9A-Fa-f]{2})?$` (an illegal
/// value throws `Illegal value for token color: ...`). Because this map is
/// also seeded from the port's TextMate colour table (`TokenTheme.fromRawTheme`),
/// whose hex validator also accepts `#RGB` / `#RGBA`, the canonicaliser
/// expands those shorthand forms to `#RRGGBB` / `#RRGGBBAA` as a port tolerance
/// (RawTheme colours always have `#`). For the long forms and for
/// `createFromRawTokenTheme` this is exactly upstream's normalisation.
class TokenColorMap {
  /// Creates an empty map, or one seeded with [preexistingColorMap] (the
  /// port bridge for [TokenTheme.fromRawTheme]: entries keep their index /
  /// id and their canonical uppercase form; further colours append after the
  /// last seeded id).
  TokenColorMap([List<String?>? preexistingColorMap]) {
    if (preexistingColorMap != null) {
      _id2color.addAll(List<String?>.filled(preexistingColorMap.length, null));
      for (int i = 0; i < preexistingColorMap.length; i++) {
        final String? entry = preexistingColorMap[i];
        if (entry == null) continue;
        final String key = _canonicalKey(entry);
        _id2color[i] = key;
        _color2id[key] = i;
      }
      _lastColorId = preexistingColorMap.length - 1;
      if (_lastColorId < 0) _lastColorId = 0;
    } else {
      _id2color.add(null); // slot 0 is the "no colour" sentinel
    }
  }

  static final RegExp _longColor = RegExp(
    r'^#?([0-9A-Fa-f]{6})([0-9A-Fa-f]{2})?$',
  );
  static final RegExp _shortColor = RegExp(
    r'^#?([0-9A-Fa-f]{3})([0-9A-Fa-f])?$',
  );

  static String _canonicalKey(String color) {
    final RegExpMatch? longMatch = _longColor.firstMatch(color);
    if (longMatch != null) {
      final String hex = longMatch.group(1)!.toUpperCase();
      final String? alpha = longMatch.group(2);
      return '#$hex${alpha == null ? '' : alpha.toUpperCase()}';
    }
    final RegExpMatch? shortMatch = _shortColor.firstMatch(color);
    if (shortMatch != null) {
      final String rgb = shortMatch
          .group(1)!
          .split('')
          .map((String c) => '$c$c')
          .join()
          .toUpperCase();
      final String? alpha = shortMatch.group(2);
      return '#$rgb${alpha == null ? '' : '$alpha$alpha'.toUpperCase()}';
    }
    throw ArgumentError('Illegal value for token color: $color');
  }

  int _lastColorId = 0;

  /// Index 0 is null: colour id 0 means "unset".
  final List<String?> _id2color = <String?>[];
  final Map<String, int> _color2id = <String, int>{};

  /// 1:1: `ColorMap.getId(color)` — interns [color] and returns its id.
  /// `null` returns 0; illegal colours throw [ArgumentError] with upstream's
  /// message.
  int getId(String? color) {
    if (color == null) return 0;
    final String key = _canonicalKey(color);
    final int? existing = _color2id[key];
    if (existing != null) return existing;
    final int value = ++_lastColorId;
    _color2id[key] = value;
    while (_id2color.length <= value) {
      _id2color.add(null);
    }
    _id2color[value] = key;
    return value;
  }

  /// 1:1: `ColorMap.getColorMap()` — a copy, so callers cannot mutate the
  /// intern table.
  List<String?> getColorMap() => List<String?>.of(_id2color);
}

/// 1:1: editor `ThemeTrieElementRule` (`tokenization.ts:283-326`), renamed so
/// it does not clash with the TextMate `ThemeTrieElementRule`.
///
/// Holds the resolved font style and colour ids, and the packed [metadata]
/// word `(fontStyle << FONT_STYLE_OFFSET) | (foreground << FOREGROUND_OFFSET) |
/// (background << BACKGROUND_OFFSET)`. [acceptOverwrite] leaves a field
/// untouched for the sentinel values (`fontStyle == FontStyle.notSet`,
/// foreground/background `0` i.e. `ColorId.None`).
class TokenThemeTrieElementRule {
  TokenThemeTrieElementRule(int fontStyle, int foreground, int background)
    : _fontStyle = fontStyle,
      _foreground = foreground,
      _background = background {
    _updateMetadata();
  }

  int _fontStyle;
  int _foreground;
  int _background;

  /// The packed metadata word (no language-id / token-type bits).
  late int metadata;

  int get fontStyle => _fontStyle;
  int get foreground => _foreground;
  int get background => _background;

  TokenThemeTrieElementRule clone() =>
      TokenThemeTrieElementRule(_fontStyle, _foreground, _background);

  void acceptOverwrite(int fontStyle, int foreground, int background) {
    if (fontStyle != FontStyle.notSet) {
      _fontStyle = fontStyle;
    }
    if (foreground != 0) {
      _foreground = foreground;
    }
    if (background != 0) {
      _background = background;
    }
    _updateMetadata();
  }

  void _updateMetadata() {
    metadata =
        ((_fontStyle << EncodedTokenAttributes.fontStyleOffset) |
            (_foreground << EncodedTokenAttributes.foregroundOffset) |
            (_background << EncodedTokenAttributes.backgroundOffset)) &
        0xFFFFFFFF;
  }

  @override
  bool operator ==(Object other) =>
      other is TokenThemeTrieElementRule &&
      other._fontStyle == _fontStyle &&
      other._foreground == _foreground &&
      other._background == _background &&
      other.metadata == metadata;

  @override
  int get hashCode =>
      Object.hash(_fontStyle, _foreground, _background, metadata);

  @override
  String toString() =>
      'TokenThemeTrieElementRule(fontStyle: $_fontStyle, '
      'foreground: $_foreground, background: $_background, '
      'metadata: $metadata)';
}

/// 1:1: upstream `ExternalThemeTrieElement` (`tokenization.ts:328-348`): the
/// immutable snapshot of the trie returned by
/// [TokenTheme.getThemeTrieElement] for tests/inspection.
class ExternalTokenThemeTrieElement {
  ExternalTokenThemeTrieElement(
    this.mainRule, [
    Map<String, ExternalTokenThemeTrieElement>? children,
  ]) : children = children ?? <String, ExternalTokenThemeTrieElement>{};

  final TokenThemeTrieElementRule mainRule;
  final Map<String, ExternalTokenThemeTrieElement> children;

  @override
  bool operator ==(Object other) {
    if (other is! ExternalTokenThemeTrieElement) return false;
    if (other.mainRule != mainRule) return false;
    if (other.children.length != children.length) return false;
    for (final MapEntry<String, ExternalTokenThemeTrieElement> entry
        in children.entries) {
      final ExternalTokenThemeTrieElement? otherChild =
          other.children[entry.key];
      if (otherChild == null || otherChild != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    mainRule,
    Object.hashAllUnordered(
      children.entries.map(
        (MapEntry<String, ExternalTokenThemeTrieElement> e) =>
            Object.hash(e.key, e.value),
      ),
    ),
  );

  @override
  String toString() =>
      'ExternalTokenThemeTrieElement(mainRule: $mainRule, '
      'children: ${children.keys.toList()})';
}

/// 1:1: editor `ThemeTrieElement` (`tokenization.ts:350-403`), renamed to
/// avoid the TextMate `ThemeTrieElement`.
class TokenThemeTrieElement {
  TokenThemeTrieElement(this._mainRule);

  final TokenThemeTrieElementRule _mainRule;
  final Map<String, TokenThemeTrieElement> _children =
      <String, TokenThemeTrieElement>{};

  /// 1:1: `toExternalThemeTrieElement`.
  ExternalTokenThemeTrieElement toExternalThemeTrieElement() {
    final Map<String, ExternalTokenThemeTrieElement> children =
        <String, ExternalTokenThemeTrieElement>{};
    _children.forEach((String head, TokenThemeTrieElement element) {
      children[head] = element.toExternalThemeTrieElement();
    });
    return ExternalTokenThemeTrieElement(_mainRule, children);
  }

  /// 1:1: `ThemeTrieElement.match(token)`: walks the token's dot-separated
  /// prefix while matching children exist; the deepest existing node's main
  /// rule wins (`''` returns this node's rule; a missing child ends the walk
  /// at the current node's rule).
  TokenThemeTrieElementRule match(String token) {
    if (token.isEmpty) {
      return _mainRule;
    }

    final int dotIndex = token.indexOf('.');
    final String head;
    final String tail;
    if (dotIndex == -1) {
      head = token;
      tail = '';
    } else {
      head = token.substring(0, dotIndex);
      tail = token.substring(dotIndex + 1);
    }

    final TokenThemeTrieElement? child = _children[head];
    if (child != null) {
      return child.match(tail);
    }

    return _mainRule;
  }

  /// 1:1: `ThemeTrieElement.insert(token, fontStyle, foreground, background)`:
  /// an empty token merges into this node's main rule; otherwise the dot
  /// prefix is created (a new child inherits a clone of this rule) and the
  /// insertion recurses.
  void insert(String token, int fontStyle, int foreground, int background) {
    if (token.isEmpty) {
      // Merge into the main rule.
      _mainRule.acceptOverwrite(fontStyle, foreground, background);
      return;
    }

    final int dotIndex = token.indexOf('.');
    final String head;
    final String tail;
    if (dotIndex == -1) {
      head = token;
      tail = '';
    } else {
      head = token.substring(0, dotIndex);
      tail = token.substring(dotIndex + 1);
    }

    TokenThemeTrieElement? child = _children[head];
    if (child == null) {
      child = TokenThemeTrieElement(_mainRule.clone());
      _children[head] = child;
    }

    child.insert(tail, fontStyle, foreground, background);
  }
}

/// 1:1: editor `TokenTheme` (`tokenization.ts:192-240`).
///
/// Constructed through [createFromRawTokenTheme],
/// [createFromParsedTokenTheme] (upstream factories) or [fromRawTheme] (the
/// port bridge from `MonacoTheme.tokenTheme`, a TextMate [RawTheme]).
/// [match] is the `TokenTheme.match(languageId, token)` upstream
/// `_toBinaryTokens` calls: it caches the language-independent metadata
/// (rule metadata | standard token type bits) per token and ORs the encoded
/// language id into bits 0-7 on every call.
class TokenTheme implements TokenThemeResolver {
  TokenTheme._(this._colorMap, this._root);

  /// Port bridge: builds an editor token theme from the port's TextMate-shaped
  /// theme data (`MonacoTheme.tokenTheme`, a [RawTheme]).
  ///
  /// Parses the raw theme with the TextMate `parseTheme`, sorts/consumes
  /// defaults like the TextMate resolver and seeds [TokenColorMap] from
  /// `Theme.createFromRawTheme(rawTheme).getColorMap()` so the colour ids
  /// agree with the table `MonacoThemeService.themeColorMapFor` installs on
  /// the tokenization registry. The result is memoized per [RawTheme] identity
  /// (themed maps are treated as immutable, as the port's `MonacoThemes`
  /// docs state).
  factory TokenTheme.fromRawTheme(RawTheme rawTheme) {
    final TokenTheme? cached = _fromRawThemeCache[rawTheme];
    if (cached != null) return cached;
    final TokenTheme theme = _resolveRawTheme(rawTheme);
    _fromRawThemeCache[rawTheme] = theme;
    return theme;
  }

  static final Expando<TokenTheme> _fromRawThemeCache = Expando<TokenTheme>(
    'TokenTheme.fromRawTheme',
  );

  static TokenTheme _resolveRawTheme(RawTheme rawTheme) {
    final List<ParsedThemeRule> parsed = parseTheme(rawTheme);
    // Same order as the TextMate resolver (`_resolveParsedThemeRules`): scope,
    // parentScopes (null sorts first), then source index.
    parsed.sort((ParsedThemeRule a, ParsedThemeRule b) {
      int r = strcmp(a.scope, b.scope);
      if (r != 0) return r;
      r = strArrCmp(a.parentScopes, b.parentScopes);
      if (r != 0) return r;
      return a.index - b.index;
    });

    int defaultFontStyle = FontStyle.none;
    String defaultForeground = '#000000';
    String defaultBackground = '#ffffff';
    int consumed = 0;
    while (consumed < parsed.length && parsed[consumed].scope == '') {
      final ParsedThemeRule incomingDefaults = parsed[consumed];
      if (incomingDefaults.fontStyle != FontStyle.notSet) {
        defaultFontStyle = incomingDefaults.fontStyle;
      }
      if (incomingDefaults.foreground != null) {
        defaultForeground = incomingDefaults.foreground!;
      }
      if (incomingDefaults.background != null) {
        defaultBackground = incomingDefaults.background!;
      }
      consumed++;
    }

    // Seed with the exact colour table the TextMate theme compiles (the port's
    // `TokenizationRegistry` table), so ids line up even for raw themes with
    // shorthand colours or parent-scope selectors.
    final List<String?> textMateColorMap = Theme.createFromRawTheme(rawTheme)
        .getColorMap();
    final TokenColorMap colorMap = TokenColorMap(textMateColorMap);
    final int foregroundColorId = colorMap.getId(defaultForeground);
    final int backgroundColorId = colorMap.getId(defaultBackground);

    final TokenThemeTrieElement root = TokenThemeTrieElement(
      TokenThemeTrieElementRule(
        defaultFontStyle,
        foregroundColorId,
        backgroundColorId,
      ),
    );
    for (int i = consumed; i < parsed.length; i++) {
      final ParsedThemeRule rule = parsed[i];
      root.insert(
        rule.scope,
        rule.fontStyle,
        colorMap.getId(rule.foreground),
        colorMap.getId(rule.background),
      );
    }

    return TokenTheme._(colorMap, root);
  }

  /// 1:1: `TokenTheme.createFromRawTokenTheme(source, customTokenColors)`.
  static TokenTheme createFromRawTokenTheme(
    List<TokenThemeRule> source,
    List<String> customTokenColors,
  ) => createFromParsedTokenTheme(parseTokenTheme(source), customTokenColors);

  /// 1:1: `TokenTheme.createFromParsedTokenTheme(source, customTokenColors)`:
  /// sorts the parsed rules by token then index, consumes the leading
  /// empty-token rules as defaults (last wins per field), interns
  /// [customTokenColors] first, then the default foreground / background, then
  /// every remaining rule's foreground / background in sorted order, and
  /// inserts the rules into the trie.
  static TokenTheme createFromParsedTokenTheme(
    List<ParsedTokenThemeRule> source,
    List<String> customTokenColors,
  ) {
    // Upstream mutates its input array (`shift()`); copy so callers keep
    // their list.
    final List<ParsedTokenThemeRule> parsedThemeRules =
        List<ParsedTokenThemeRule>.of(source);

    parsedThemeRules.sort((ParsedTokenThemeRule a, ParsedTokenThemeRule b) {
      final int r = tokenThemeStrcmp(a.token, b.token);
      if (r != 0) return r;
      return a.index - b.index;
    });

    int defaultFontStyle = FontStyle.none;
    String defaultForeground = '#000000';
    String defaultBackground = '#ffffff';
    int consumed = 0;
    while (consumed < parsedThemeRules.length &&
        parsedThemeRules[consumed].token == '') {
      final ParsedTokenThemeRule incomingDefaults = parsedThemeRules[consumed];
      if (incomingDefaults.fontStyle != FontStyle.notSet) {
        defaultFontStyle = incomingDefaults.fontStyle;
      }
      if (incomingDefaults.foreground != null) {
        defaultForeground = incomingDefaults.foreground!;
      }
      if (incomingDefaults.background != null) {
        defaultBackground = incomingDefaults.background!;
      }
      consumed++;
    }

    final TokenColorMap colorMap = TokenColorMap();
    for (final String color in customTokenColors) {
      colorMap.getId(color);
    }

    final int foregroundColorId = colorMap.getId(defaultForeground);
    final int backgroundColorId = colorMap.getId(defaultBackground);

    final TokenThemeTrieElement root = TokenThemeTrieElement(
      TokenThemeTrieElementRule(
        defaultFontStyle,
        foregroundColorId,
        backgroundColorId,
      ),
    );
    for (int i = consumed; i < parsedThemeRules.length; i++) {
      final ParsedTokenThemeRule rule = parsedThemeRules[i];
      root.insert(
        rule.token,
        rule.fontStyle,
        colorMap.getId(rule.foreground),
        colorMap.getId(rule.background),
      );
    }

    return TokenTheme._(colorMap, root);
  }

  final TokenColorMap _colorMap;
  final TokenThemeTrieElement _root;
  final Map<String, int> _cache = <String, int>{};

  /// 1:1: `TokenTheme.getColorMap()`: the colour table indexed by the ids
  /// packed into metadata (`List<String?>` in the port, index 0 null).
  List<String?> getColorMap() => _colorMap.getColorMap();

  /// 1:1: `TokenTheme.getThemeTrieElement()` (used by the upstream resolving
  /// tests).
  ExternalTokenThemeTrieElement getThemeTrieElement() =>
      _root.toExternalThemeTrieElement();

  /// 1:1: `TokenTheme._match(token)`: the resolved trie rule (no token-type,
  /// language or bracket bits).
  TokenThemeTrieElementRule matchRule(String token) => _root.match(token);

  /// 1:1: `TokenTheme.match(languageId, token)`.
  ///
  /// The cached part is the rule metadata with the standard token type bits
  /// (`tokenThemeStandardTokenType(token) << TOKEN_TYPE_OFFSET`); the language id is
  /// ORed into bits 0-7 on each call. The balanced-brackets bit is NOT set
  /// here — the binary token adapter ORs `BALANCED_BRACKETS_MASK` in.
  @override
  int match(int languageId, String token) {
    int? result = _cache[token];
    if (result == null) {
      final TokenThemeTrieElementRule rule = matchRule(token);
      final int standardToken = tokenThemeStandardTokenType(token);
      result =
          (rule.metadata |
              (standardToken << EncodedTokenAttributes.tokenTypeOffset)) &
          0xFFFFFFFF;
      _cache[token] = result;
    }

    return (result | (languageId << EncodedTokenAttributes.languageIdOffset)) &
        0xFFFFFFFF;
  }
}

final RegExp _standardTokenTypeRegExp = RegExp(
  r'\b(comment|string|regex|regexp)\b',
);

/// 1:1: upstream `toStandardTokenType(tokenType)` (`tokenization.ts:242-260`):
/// `/\b(comment|string|regex|regexp)\b/` over the token scope string; the
/// first word-boundary match selects `Comment`, `String` or `RegEx` (both
/// `regex` and `regexp`), otherwise `StandardTokenType.Other`.
int tokenThemeStandardTokenType(String tokenType) {
  final RegExpMatch? m = _standardTokenTypeRegExp.firstMatch(tokenType);
  if (m == null) {
    return StandardTokenType.other;
  }
  switch (m.group(1)) {
    case 'comment':
      return StandardTokenType.comment;
    case 'string':
      return StandardTokenType.string;
    case 'regex':
    case 'regexp':
      return StandardTokenType.regEx;
  }
  throw StateError('Unexpected match for standard token type!');
}
