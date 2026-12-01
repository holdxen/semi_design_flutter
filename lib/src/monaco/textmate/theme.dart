// Port of vscode-textmate `src/theme.ts` @faa1ee7b (v9.4.0).
//
// Resolves a TextMate theme into a trie that can answer "what style applies to
// this scope path" in time proportional to the scope's depth.
//
// The pipeline is:
//
//   raw JSON theme
//     → parseTheme        flatten `settings[]` into ParsedThemeRule[]
//     → resolveParsedThemeRules
//         → ColorMap      intern `#rrggbb` strings to ints
//         → ThemeTrieElement tree, one node per dot-separated scope segment
//     → Theme.match(scopePath) → ThemeStyleAttributes
//
// Name clash, stated once: upstream declares `StyleAttributes` twice — here with
// six fields (font style + colours + font), and in `encodedTokenAttributes.ts` with
// three (font only). TS keeps them apart by module scope; Dart needs distinct names
// because both are imported together by the tokenizer. The theme-side one is
// [ThemeStyleAttributes], the token-attribute one stays `StyleAttributes`.
//
// `FontStyle` is *not* duplicated: this file imports the one in
// `encoded_token_attributes.dart`, which has identical values.

import 'encoded_token_attributes.dart' show FontStyle;
import 'utils.dart';
import '../../logging/semi_logger.dart';

/// 1:1: `theme.ts`'s `StyleAttributes` — see the file header on the rename.
class ThemeStyleAttributes {
  const ThemeStyleAttributes({
    required this.fontStyle,
    required this.foregroundId,
    required this.backgroundId,
    required this.fontFamily,
    required this.fontSize,
    required this.lineHeight,
  });

  /// An `OrMask<FontStyle>`.
  final int fontStyle;
  final int foregroundId;
  final int backgroundId;
  final String fontFamily;
  final int fontSize;
  final int lineHeight;

  @override
  String toString() => 'ThemeStyleAttributes(fontStyle: '
      '${fontStyleToString(fontStyle)}, fg: $foregroundId, bg: $backgroundId)';
}

/// 1:1: `fontStyleToString`.
String fontStyleToString(int fontStyle) {
  if (fontStyle == FontStyle.notSet) return 'not set';

  String style = '';
  if (fontStyle & FontStyle.italic != 0) style += 'italic ';
  if (fontStyle & FontStyle.bold != 0) style += 'bold ';
  if (fontStyle & FontStyle.underline != 0) style += 'underline ';
  if (fontStyle & FontStyle.strikethrough != 0) style += 'strikethrough ';
  if (style.isEmpty) style = 'none';
  return style.trim();
}

/// 1:1: `ScopeStack` — an immutable linked list of scope names.
///
/// The stack grows downward from the innermost scope to `source.js`; `parent`
/// walks outwards. Tokenization pushes one node per `name` in a rule, so this is
/// the hottest allocation in the tokenizer and stays a bare two-field class.
class ScopeStack {
  const ScopeStack(this.parent, this.scopeName);

  final ScopeStack? parent;
  final String scopeName;

  /// 1:1: `ScopeStack.push` (the *static* overload).
  ///
  /// Renamed because Dart cannot have a static and an instance member of the same
  /// name, and the instance form is the one `tokenizeString` calls in a hot loop.
  static ScopeStack? pushList(ScopeStack? path, List<String> scopeNames) {
    for (final String name in scopeNames) {
      path = ScopeStack(path, name);
    }
    return path;
  }

  /// 1:1: `ScopeStack.from` — builds a stack from segments, first segment
  /// outermost. TS has two overloads; the one taking `first` separately exists
  /// only to tell the type checker the result is non-null, so a single Dart
  /// signature covers both.
  static ScopeStack? from(List<String> segments) {
    ScopeStack? result;
    for (int i = 0; i < segments.length; i++) {
      result = ScopeStack(result, segments[i]);
    }
    return result;
  }

  ScopeStack push(String scopeName) => ScopeStack(this, scopeName);

  /// 1:1: `getSegments` — innermost-last order.
  List<String> getSegments() {
    ScopeStack? item = this;
    final List<String> result = <String>[];
    while (item != null) {
      result.add(item.scopeName);
      item = item.parent;
    }
    return result.reversed.toList();
  }

  @override
  String toString() => getSegments().join(' ');

  /// 1:1: `extends` — whether [other] is an ancestor of (or identical to) this.
  ///
  /// `extends` is a Dart keyword, hence the rename.
  bool extendsStack(ScopeStack other) {
    if (identical(this, other)) return true;
    final ScopeStack? p = parent;
    if (p == null) return false;
    return p.extendsStack(other);
  }

  /// 1:1: `getExtensionIfDefined` — the segments added on top of [base], or null
  /// when [base] is not an ancestor.
  List<String>? getExtensionIfDefined(ScopeStack? base) {
    final List<String> result = <String>[];
    ScopeStack? item = this;
    while (item != null && !identical(item, base)) {
      result.add(item.scopeName);
      item = item.parent;
    }
    return identical(item, base) ? result.reversed.toList() : null;
  }
}

/// 1:1: `_scopePathMatchesParentScopes`.
///
/// Parent scopes are stored deepest-first. A `'>'` entry means "the next entry must
/// match the *immediate* parent", not any ancestor.
bool _scopePathMatchesParentScopes(
  ScopeStack? scopePath,
  List<String> parentScopes,
) {
  if (parentScopes.isEmpty) return true;

  for (int index = 0; index < parentScopes.length; index++) {
    String scopePattern = parentScopes[index];
    bool scopeMustMatch = false;

    // Check for a child combinator (a parent-child relationship).
    if (scopePattern == '>') {
      if (index == parentScopes.length - 1) {
        // Invalid use of child combinator.
        return false;
      }
      index++;
      scopePattern = parentScopes[index];
      scopeMustMatch = true;
    }

    while (scopePath != null) {
      if (_matchesScope(scopePath.scopeName, scopePattern)) {
        break;
      }
      if (scopeMustMatch) {
        // A child combinator was used, so the parent scope must match.
        return false;
      }
      scopePath = scopePath.parent;
    }

    if (scopePath == null) {
      // No more potential matches.
      return false;
    }
    scopePath = scopePath.parent;
  }

  // All parent scopes were matched.
  return true;
}

/// 1:1: `_matchesScope`.
///
/// `meta.foo` matches `meta.foo` and `meta.foo.bar`, but not `meta.foobar` — hence
/// the explicit dot check after the prefix.
bool _matchesScope(String scopeName, String scopePattern) =>
    scopePattern == scopeName ||
    (scopeName.startsWith(scopePattern) &&
        scopeName.length > scopePattern.length &&
        scopeName.codeUnitAt(scopePattern.length) == 0x2E /* . */);

/// 1:1: `IRawTheme` — a theme is also a plain map after `jsonDecode`.
typedef RawTheme = Map<String, Object?>;

/// 1:1: `IRawThemeSetting`.
typedef RawThemeSetting = Map<String, Object?>;

/// 1:1: `ParsedThemeRule`.
class ParsedThemeRule {
  ParsedThemeRule({
    required this.scope,
    required this.parentScopes,
    required this.index,
    required this.fontStyle,
    required this.foreground,
    required this.background,
    required this.fontFamily,
    required this.fontSize,
    required this.lineHeight,
  });

  final String scope;

  /// Deepest-first, or null when the selector had one segment.
  final List<String>? parentScopes;

  /// Position in the theme's `settings` list; later rules win ties.
  final int index;

  final int fontStyle;
  final String? foreground;
  final String? background;
  final String fontFamily;
  final int fontSize;
  final int lineHeight;

  @override
  String toString() => 'ParsedThemeRule($scope'
      '${parentScopes == null ? '' : ' <- $parentScopes'}, idx: $index)';
}

/// 1:1: `parseTheme` — flattens `settings[]` into one rule per (scope, selector).
///
/// A setting with `scope: 'a.b, c.d'` produces two rules; a setting with no scope
/// produces one with an empty scope, which `resolveParsedThemeRules` reads as the
/// defaults.
List<ParsedThemeRule> parseTheme(RawTheme? source) {
  if (source == null) return <ParsedThemeRule>[];
  final Object? settingsRaw = source['settings'];
  if (settingsRaw is! List) return <ParsedThemeRule>[];

  final List<Object?> settings = settingsRaw;
  final List<ParsedThemeRule> result = <ParsedThemeRule>[];

  for (int i = 0; i < settings.length; i++) {
    final Object? entryRaw = settings[i];
    if (entryRaw is! Map<String, Object?>) continue;
    final Map<String, Object?> entry = entryRaw;

    final Object? entrySettings = entry['settings'];
    if (entrySettings is! Map<String, Object?>) continue;

    // Resolve the selector list.
    final List<String> scopes;
    final Object? scopeValue = entry['scope'];
    if (scopeValue is String) {
      // Commas at either end would produce empty selectors; TS strips them.
      String s = scopeValue.replaceFirst(RegExp(r'^[,]+'), '');
      s = s.replaceFirst(RegExp(r'[,]+$'), '');
      scopes = s.split(',');
    } else if (scopeValue is List) {
      scopes = <String>[
        for (final Object? item in scopeValue)
          if (item is String) item,
      ];
    } else {
      scopes = <String>[''];
    }

    int fontStyle = FontStyle.notSet;
    final Object? fontStyleValue = entrySettings['fontStyle'];
    if (fontStyleValue is String) {
      fontStyle = FontStyle.none;
      for (final String segment in fontStyleValue.split(' ')) {
        switch (segment) {
          case 'italic':
            fontStyle = fontStyle | FontStyle.italic;
            break;
          case 'bold':
            fontStyle = fontStyle | FontStyle.bold;
            break;
          case 'underline':
            fontStyle = fontStyle | FontStyle.underline;
            break;
          case 'strikethrough':
            fontStyle = fontStyle | FontStyle.strikethrough;
            break;
        }
      }
    }

    final Object? foregroundValue = entrySettings['foreground'];
    final String? foreground = foregroundValue is String &&
            isValidHexColor(foregroundValue)
        ? foregroundValue
        : null;

    final Object? backgroundValue = entrySettings['background'];
    final String? background = backgroundValue is String &&
            isValidHexColor(backgroundValue)
        ? backgroundValue
        : null;

    final Object? fontFamilyValue = entrySettings['fontFamily'];
    final String fontFamily =
        fontFamilyValue is String ? fontFamilyValue : '';

    final Object? fontSizeValue = entrySettings['fontSize'];
    final int fontSize = fontSizeValue is num ? fontSizeValue.toInt() : 0;

    final Object? lineHeightValue = entrySettings['lineHeight'];
    final int lineHeight =
        lineHeightValue is num ? lineHeightValue.toInt() : 0;

    for (final String rawScope in scopes) {
      final String trimmed = rawScope.trim();
      final List<String> segments = trimmed.split(' ');

      final String scope = segments[segments.length - 1];
      List<String>? parentScopes;
      if (segments.length > 1) {
        parentScopes =
            segments.sublist(0, segments.length - 1).reversed.toList();
      }

      result.add(ParsedThemeRule(
        scope: scope,
        parentScopes: parentScopes,
        index: i,
        fontStyle: fontStyle,
        foreground: foreground,
        background: background,
        fontFamily: fontFamily,
        fontSize: fontSize,
        lineHeight: lineHeight,
      ));
    }
  }

  return result;
}

/// 1:1: `ColorMap` — interns colour strings to small ints.
///
/// The `if (value)` in TS is a *truthiness* check, and colour id 0 is falsy, so a
/// colour sitting at index 0 of a frozen map is treated as "not found" and throws.
/// That is an upstream bug; it is reproduced deliberately, because changing it would
/// make the port resolve themes that VS Code rejects, and the golden tests are
/// generated from the behaviour that ships.
class ColorMap {
  ColorMap([List<String>? preexistingColorMap]) {
    if (preexistingColorMap != null) {
      _isFrozen = true;
      // `_id2color` is a *sparse* array in TS whose index 0 is never written, so
      // the returned colour map has a hole at 0 (JSON shows it as `null`). Dart
      // lists have no holes, so index 0 is an explicit null and the list is sized
      // to the source length before assignment.
      _id2color.addAll(
        List<String?>.filled(preexistingColorMap.length, null),
      );
      for (int i = 0; i < preexistingColorMap.length; i++) {
        _color2id[preexistingColorMap[i]] = i;
        _id2color[i] = preexistingColorMap[i];
      }
    } else {
      _isFrozen = false;
      _id2color.add(null); // slot 0 is the "no colour" sentinel
    }
  }

  int _lastColorId = 0;

  /// Index 0 is null: colour id 0 means "unset", exactly as in TS.
  final List<String?> _id2color = <String?>[];
  final Map<String, int> _color2id = <String, int>{};
  late final bool _isFrozen;

  /// 1:1: `getId` — interns [color], uppercasing first.
  int getId(String? color) {
    if (color == null) return 0;
    final String upper = color.toUpperCase();
    final int? existing = _color2id[upper];
    // `if (value)` — 0 is falsy. See the class comment.
    if (existing != null && existing != 0) return existing;
    if (_isFrozen) {
      throw StateError('Missing color in color map - $upper');
    }
    final int value = ++_lastColorId;
    _color2id[upper] = value;
    // Only reachable on the non-frozen path, where index 0 exists.
    _id2color.add(upper);
    return value;
  }

  /// 1:1: `getColorMap` — a copy, so callers cannot mutate the intern table.
  ///
  /// The returned list is `List<String?>` because index 0 is the null sentinel.
  List<String?> getColorMap() => List<String?>.of(_id2color);
}

/// 1:1: `emptyParentScopes`.
const List<String> _emptyParentScopes = <String>[];

/// 1:1: `ThemeTrieElementRule`.
class ThemeTrieElementRule {
  ThemeTrieElementRule({
    required this.scopeDepth,
    required List<String>? parentScopes,
    required this.fontStyle,
    required this.foreground,
    required this.background,
    required this.fontFamily,
    required this.fontSize,
    required this.lineHeight,
  }) : parentScopes = parentScopes ?? _emptyParentScopes;

  int scopeDepth;
  final List<String> parentScopes;
  int fontStyle;
  int foreground;
  int background;
  String fontFamily;
  int fontSize;
  int lineHeight;

  ThemeTrieElementRule clone() => ThemeTrieElementRule(
        scopeDepth: scopeDepth,
        parentScopes: parentScopes,
        fontStyle: fontStyle,
        foreground: foreground,
        background: background,
        fontFamily: fontFamily,
        fontSize: fontSize,
        lineHeight: lineHeight,
      );

  static List<ThemeTrieElementRule> cloneArr(List<ThemeTrieElementRule> arr) =>
      <ThemeTrieElementRule>[
        for (final ThemeTrieElementRule r in arr) r.clone(),
      ];

  /// 1:1: `acceptOverwrite` — applies a more specific rule on top of this one.
  ///
  /// Sentinels (`FontStyle.notSet`, colour 0, empty string, 0) mean "leave alone".
  void acceptOverwrite({
    required int scopeDepth,
    required int fontStyle,
    required int foreground,
    required int background,
    required String fontFamily,
    required int fontSize,
    required int lineHeight,
  }) {
    if (this.scopeDepth > scopeDepth) {
      // 1:1: TS logs 'how did this happen?'. Not reachable for well-formed themes.
      if (DebugFlagsForTheme.inDebugMode) {
        SemiLogger.w(
            'theme: acceptOverwrite with a shallower scope (how did this happen?)');
      }
    } else {
      this.scopeDepth = scopeDepth;
    }
    if (fontStyle != FontStyle.notSet) this.fontStyle = fontStyle;
    if (foreground != 0) this.foreground = foreground;
    if (background != 0) this.background = background;
    if (fontFamily != '') this.fontFamily = fontFamily;
    if (fontSize != 0) this.fontSize = fontSize;
    if (lineHeight != 0) this.lineHeight = lineHeight;
  }
}

/// Indirection so `theme.dart` does not import `debug.dart` just for one flag.
class DebugFlagsForTheme {
  const DebugFlagsForTheme._();
  static const bool inDebugMode = bool.fromEnvironment('VSCODE_TEXTMATE_DEBUG');
}

/// 1:1: `ThemeTrieElement` — one node per dot-separated scope segment.
class ThemeTrieElement {
  ThemeTrieElement(
    this._mainRule, [
    List<ThemeTrieElementRule>? rulesWithParentScopes,
    Map<String, ThemeTrieElement>? children,
  ])  : _rulesWithParentScopes =
            rulesWithParentScopes ?? <ThemeTrieElementRule>[],
        _children = children ?? <String, ThemeTrieElement>{};

  final ThemeTrieElementRule _mainRule;
  final List<ThemeTrieElementRule> _rulesWithParentScopes;
  final Map<String, ThemeTrieElement> _children;

  /// 1:1: `_cmpBySpecificity`.
  ///
  /// The ordering IS the theming semantics: deeper scope first, then deeper parent
  /// chain, then longer parent scope, then more parent scopes. Swap two of these and
  /// a theme's colours change.
  static int _cmpBySpecificity(
    ThemeTrieElementRule a,
    ThemeTrieElementRule b,
  ) {
    if (a.scopeDepth != b.scopeDepth) {
      return b.scopeDepth - a.scopeDepth;
    }

    int aParentIndex = 0;
    int bParentIndex = 0;

    while (true) {
      // Child combinators don't affect specificity.
      if (aParentIndex < a.parentScopes.length &&
          a.parentScopes[aParentIndex] == '>') {
        aParentIndex++;
      }
      if (bParentIndex < b.parentScopes.length &&
          b.parentScopes[bParentIndex] == '>') {
        bParentIndex++;
      }

      if (aParentIndex >= a.parentScopes.length ||
          bParentIndex >= b.parentScopes.length) {
        break;
      }

      final int parentScopeLengthDiff =
          b.parentScopes[bParentIndex].length -
              a.parentScopes[aParentIndex].length;
      if (parentScopeLengthDiff != 0) return parentScopeLengthDiff;

      aParentIndex++;
      bParentIndex++;
    }

    return b.parentScopes.length - a.parentScopes.length;
  }

  /// 1:1: `match` — every rule that applies to [scope], most specific first.
  ///
  /// Walks down the trie one dot-segment at a time, then returns this node's rules
  /// (they apply to every descendant) sorted by specificity.
  List<ThemeTrieElementRule> match(String scope) {
    if (scope != '') {
      final int dotIndex = scope.indexOf('.');
      final String head;
      final String tail;
      if (dotIndex == -1) {
        head = scope;
        tail = '';
      } else {
        head = scope.substring(0, dotIndex);
        tail = scope.substring(dotIndex + 1);
      }

      final ThemeTrieElement? child = _children[head];
      if (child != null) return child.match(tail);
    }

    final List<ThemeTrieElementRule> rules =
        <ThemeTrieElementRule>[..._rulesWithParentScopes, _mainRule];
    rules.sort(_cmpBySpecificity);
    return rules;
  }

  /// 1:1: `insert`.
  void insert({
    required int scopeDepth,
    required String scope,
    required List<String>? parentScopes,
    required int fontStyle,
    required int foreground,
    required int background,
    required String fontFamily,
    required int fontSize,
    required int lineHeight,
  }) {
    if (scope == '') {
      _doInsertHere(
        scopeDepth: scopeDepth,
        parentScopes: parentScopes,
        fontStyle: fontStyle,
        foreground: foreground,
        background: background,
        fontFamily: fontFamily,
        fontSize: fontSize,
        lineHeight: lineHeight,
      );
      return;
    }

    final int dotIndex = scope.indexOf('.');
    final String head;
    final String tail;
    if (dotIndex == -1) {
      head = scope;
      tail = '';
    } else {
      head = scope.substring(0, dotIndex);
      tail = scope.substring(dotIndex + 1);
    }

    ThemeTrieElement? child = _children[head];
    if (child == null) {
      // A new child inherits the parent's rules, so `meta.foo` styling applies to
      // `meta.foo.bar` without being inserted there too.
      child = ThemeTrieElement(
        _mainRule.clone(),
        ThemeTrieElementRule.cloneArr(_rulesWithParentScopes),
      );
      _children[head] = child;
    }

    child.insert(
      scopeDepth: scopeDepth + 1,
      scope: tail,
      parentScopes: parentScopes,
      fontStyle: fontStyle,
      foreground: foreground,
      background: background,
      fontFamily: fontFamily,
      fontSize: fontSize,
      lineHeight: lineHeight,
    );
  }

  /// 1:1: `_doInsertHere`.
  void _doInsertHere({
    required int scopeDepth,
    required List<String>? parentScopes,
    required int fontStyle,
    required int foreground,
    required int background,
    required String fontFamily,
    required int fontSize,
    required int lineHeight,
  }) {
    if (parentScopes == null) {
      _mainRule.acceptOverwrite(
        scopeDepth: scopeDepth,
        fontStyle: fontStyle,
        foreground: foreground,
        background: background,
        fontFamily: fontFamily,
        fontSize: fontSize,
        lineHeight: lineHeight,
      );
      return;
    }

    for (final ThemeTrieElementRule rule in _rulesWithParentScopes) {
      if (strArrCmp(rule.parentScopes, parentScopes) == 0) {
        rule.acceptOverwrite(
          scopeDepth: scopeDepth,
          fontStyle: fontStyle,
          foreground: foreground,
          background: background,
          fontFamily: fontFamily,
          fontSize: fontSize,
          lineHeight: lineHeight,
        );
        return;
      }
    }

    // A new rule inherits whatever the main rule already resolved.
    _rulesWithParentScopes.add(ThemeTrieElementRule(
      scopeDepth: scopeDepth,
      parentScopes: parentScopes,
      fontStyle: fontStyle == FontStyle.notSet ? _mainRule.fontStyle : fontStyle,
      foreground: foreground == 0 ? _mainRule.foreground : foreground,
      background: background == 0 ? _mainRule.background : background,
      fontFamily: fontFamily == '' ? _mainRule.fontFamily : fontFamily,
      fontSize: fontSize == 0 ? _mainRule.fontSize : fontSize,
      lineHeight: lineHeight == 0 ? _mainRule.lineHeight : lineHeight,
    ));
  }
}

/// 1:1: `resolveParsedThemeRules` — sorts, extracts defaults, builds the trie.
Theme _resolveParsedThemeRules(
  List<ParsedThemeRule> parsedThemeRules,
  List<String>? colorMapOverride,
) {
  // Sort lexicographically, then by source index so later settings win.
  parsedThemeRules.sort((ParsedThemeRule a, ParsedThemeRule b) {
    int r = strcmp(a.scope, b.scope);
    if (r != 0) return r;
    r = strArrCmp(a.parentScopes, b.parentScopes);
    if (r != 0) return r;
    return a.index - b.index;
  });

  int defaultFontStyle = FontStyle.none;
  String defaultForeground = '#000000';
  String defaultBackground = '#ffffff';
  String defaultFontFamily = '';
  int defaultFontSize = 0;
  int defaultLineHeight = 0;

  // The sorted order puts all empty scopes first, so defaults are a prefix.
  int consumed = 0;
  while (consumed < parsedThemeRules.length &&
      parsedThemeRules[consumed].scope == '') {
    final ParsedThemeRule incomingDefaults = parsedThemeRules[consumed];
    if (incomingDefaults.fontStyle != FontStyle.notSet) {
      defaultFontStyle = incomingDefaults.fontStyle;
    }
    if (incomingDefaults.foreground != null) {
      defaultForeground = incomingDefaults.foreground!;
    }
    if (incomingDefaults.background != null) {
      defaultBackground = incomingDefaults.background!;
    }
    // 1:1: TS checks `!== null` on a field typed `string`, which is always true.
    // The Dart field is also non-null, so the assignment is unconditional.
    defaultFontFamily = incomingDefaults.fontFamily;
    defaultFontSize = incomingDefaults.fontSize;
    defaultLineHeight = incomingDefaults.lineHeight;
    consumed++;
  }

  final ColorMap colorMap = ColorMap(colorMapOverride);
  final ThemeStyleAttributes defaults = ThemeStyleAttributes(
    fontStyle: defaultFontStyle,
    foregroundId: colorMap.getId(defaultForeground),
    backgroundId: colorMap.getId(defaultBackground),
    fontFamily: defaultFontFamily,
    fontSize: defaultFontSize,
    lineHeight: defaultLineHeight,
  );

  final ThemeTrieElement root = ThemeTrieElement(
    ThemeTrieElementRule(
      scopeDepth: 0,
      parentScopes: null,
      fontStyle: FontStyle.notSet,
      foreground: 0,
      background: 0,
      fontFamily: defaultFontFamily,
      fontSize: defaultFontSize,
      lineHeight: defaultLineHeight,
    ),
  );

  for (int i = consumed; i < parsedThemeRules.length; i++) {
    final ParsedThemeRule rule = parsedThemeRules[i];
    root.insert(
      scopeDepth: 0,
      scope: rule.scope,
      parentScopes: rule.parentScopes,
      fontStyle: rule.fontStyle,
      foreground: colorMap.getId(rule.foreground),
      background: colorMap.getId(rule.background),
      fontFamily: rule.fontFamily,
      fontSize: rule.fontSize,
      lineHeight: rule.lineHeight,
    );
  }

  return Theme(
    colorMap: colorMap,
    defaults: defaults,
    root: root,
  );
}

/// 1:1: `Theme`.
class Theme {
  Theme({
    required ColorMap colorMap,
    required ThemeStyleAttributes defaults,
    required ThemeTrieElement root,
  })  : _colorMap = colorMap,
        _defaults = defaults,
        _root = root {
    _cachedMatchRoot = CachedFn<String, List<ThemeTrieElementRule>>(
      (String scopeName) => _root.match(scopeName),
    );
  }

  /// 1:1: `Theme.createFromRawTheme`.
  factory Theme.createFromRawTheme(RawTheme? source, [List<String>? colorMap]) =>
      _resolveParsedThemeRules(parseTheme(source), colorMap);

  /// 1:1: `Theme.createFromParsedTheme`.
  factory Theme.createFromParsedTheme(
    List<ParsedThemeRule> source, [
    List<String>? colorMap,
  ]) =>
      _resolveParsedThemeRules(source, colorMap);

  final ColorMap _colorMap;
  final ThemeStyleAttributes _defaults;
  final ThemeTrieElement _root;

  /// 1:1: `_cachedMatchRoot` — memoised trie lookup, since the same scope path
  /// is matched for every token of its line.
  late final CachedFn<String, List<ThemeTrieElementRule>> _cachedMatchRoot;

  List<String?> getColorMap() => _colorMap.getColorMap();

  ThemeStyleAttributes getDefaults() => _defaults;

  /// 1:1: `match`.
  ///
  /// A null scope path means "no scopes", which resolves to the theme defaults
  /// rather than to no style at all.
  ThemeStyleAttributes? match(ScopeStack? scopePath) {
    if (scopePath == null) return _defaults;

    final String scopeName = scopePath.scopeName;
    final List<ThemeTrieElementRule> matchingTrieElements =
        _cachedMatchRoot.get(scopeName);

    ThemeTrieElementRule? effectiveRule;
    for (final ThemeTrieElementRule rule in matchingTrieElements) {
      if (_scopePathMatchesParentScopes(scopePath.parent, rule.parentScopes)) {
        effectiveRule = rule;
        break;
      }
    }
    if (effectiveRule == null) return null;

    return ThemeStyleAttributes(
      fontStyle: effectiveRule.fontStyle,
      foregroundId: effectiveRule.foreground,
      backgroundId: effectiveRule.background,
      fontFamily: effectiveRule.fontFamily,
      fontSize: effectiveRule.fontSize,
      lineHeight: effectiveRule.lineHeight,
    );
  }
}
