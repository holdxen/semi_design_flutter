// Convenience: grammar + theme → `SyntaxHighlighter`, in one call.
//
// `textmate` needs a grammar, a theme, and a regex engine, and assembling those by
// hand is four objects and a colour map. This file is the one-stop entry point the
// rest of the app uses, so a caller writes:
//
// ```dart
// final TextMateCodeTheme tm = await TextMateCodeTheme.load(language: 'dart');
// SemiCodeView(text: code, highlighter: tm.highlighter, theme: tm.semiTheme)
// ```
//
// What it deliberately does not do: fetch grammars from the network or ship a
// registry of them. Grammar files are ~100KB each and which ones an app wants is its
// decision; `TextMateCodeTheme.fromGrammar` takes the already-parsed map.

import 'dart:convert';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../standalone/monaco.dart' show LanguageIdCodec, Monaco;
import '../textmate/textmate.dart';
import 'monaco_builtin_themes.dart' show MonacoTheme, MonacoThemes;
import 'semi_code_view.dart';
import 'syntax_highlighter.dart';

/// A grammar, a theme, and the highlighter that joins them.
///
/// Instances are immutable except for the highlighter's internal cache, which is why
/// [dispose] exists: the grammar holds compiled scanners that wrap native-ish
/// resources in a real engine.
class TextMateCodeTheme extends ChangeNotifier {
  TextMateCodeTheme._({
    required Grammar grammar,
    required SyncRegistry registry,
    required Theme theme,
    required this.semiTheme,
    required this.colorMap,
    required this.rawGrammar,
    required String scopeName,
    required String languageId,
    required LanguageIdEncoder encodeLanguageId,
    required Map<String, String> embeddedLanguages,
    required bool Function(String languageId)? isRegisteredLanguageId,
    required this.onigLib,
    required bool followGlobalTheme,
  }) : _grammar = grammar,
       _registry = registry,
       _theme = theme,
       _scopeName = scopeName,
       _languageId = languageId,
       _encodeLanguageId = encodeLanguageId,
       _embeddedLanguages = Map<String, String>.unmodifiable(embeddedLanguages),
       _isRegisteredLanguageId = isRegisteredLanguageId,
       _followGlobalTheme = followGlobalTheme {
    highlighter = SyntaxHighlighter(
      grammar: grammar,
      colorMap: registry.getColorMap(),
      defaultForeground: _argbOf(
        registry.getDefaults().foregroundId,
        registry.getColorMap(),
        _fallbackForeground,
      ),
    );
    highlighter.themeListenable = this;
    if (followGlobalTheme) {
      MonacoThemes.current.addListener(_onGlobalThemeChanged);
    }
  }

  /// Builds a theme from an already-parsed grammar and theme.
  ///
  /// [rawGrammar] comes from `parseRawGrammar`; [rawTheme] from `jsonDecode` or
  /// `parseRawGrammar` (a `.tmTheme` plist works, since it is just a dictionary).
  ///
  /// [languageId] and [encodeLanguageId] are the TextMate language-id
  /// configuration: the grammar's initial language slot becomes
  /// `encodeLanguageId(languageId)` — upstream
  /// `textMateTokenizationFeatureImpl.ts:300-301`
  /// (`encodedLanguageId = languageIdCodec.encodeLanguageId(languageId)` before
  /// `grammarFactory.createGrammar(languageId, encodedLanguageId)`), which
  /// then lands in every host token's 8-bit language slot
  /// (`EncodedTokenAttributes.getLanguageId` of the encoded metadata).
  ///
  /// * [languageId] defaults to `'plaintext'`; the default encoder is the
  ///   shared [Monaco.instance] registry's codec, so the defaults reproduce
  ///   the historical hard-coded `initialLanguage = 1`
  ///   (`LanguageId.PlainText`) exactly and keep existing callers safe.
  /// * An unknown or empty [languageId] encodes to `0` (`LanguageId.Null`),
  ///   never to plaintext. Register dynamic languages on [Monaco.instance]
  ///   (or pass `monaco.languages.getEncodedLanguageId` /
  ///   `monaco.languages.languageIdCodec.encodeLanguageId` from your own
  ///   facade) for them to receive a non-zero id.
  /// * [embeddedLanguages] is the grammar contribution's
  ///   `{scopeName: languageId}` map; the same encoder turns each target into
  ///   its numeric id. When [isRegisteredLanguageId] is given, targets it
  ///   rejects are dropped, matching upstream
  ///   `_validateGrammarDefinition` (`textMateTokenizationFeatureImpl.ts:153-166`);
  ///   without a filter every target is encoded (an unregistered target
  ///   becomes `0`, which leaves the host language id unchanged).
  ///
  /// [semiTheme] supplies the editor chrome colours (background, gutter, selection).
  /// When omitted, a palette is derived from the TextMate theme's own default
  /// foreground/background, so the editor frame matches the code.
  factory TextMateCodeTheme.fromGrammar({
    required RawGrammar rawGrammar,
    required RawTheme rawTheme,
    String? scopeName,
    String languageId = LanguageIdCodec.plaintextLanguageId,
    LanguageIdEncoder? encodeLanguageId,
    Map<String, String> embeddedLanguages = const <String, String>{},
    bool Function(String languageId)? isRegisteredLanguageId,
    SemiCodeTheme? semiTheme,
    IOnigLib? onigLib,
    bool followGlobalTheme = false,
  }) {
    final String scope = scopeName ?? rawScopeName(rawGrammar);
    final IOnigLib lib = onigLib ?? const OnigurumaDartOnigLib();
    final Theme theme = Theme.createFromRawTheme(rawTheme);
    final LanguageIdEncoder encoder = encodeLanguageId ?? _encodeWithMonaco;

    final SyncRegistry registry = SyncRegistry(theme, lib);
    registry.addGrammar(rawGrammar);

    final Grammar? grammar = registry.grammarForLanguage(
      scopeName: scope,
      languageId: languageId,
      encodeLanguageId: encoder,
      embeddedLanguages: embeddedLanguages,
      isRegisteredLanguageId: isRegisteredLanguageId,
    );
    if (grammar == null) {
      throw StateError('Grammar for scope "$scope" could not be compiled');
    }

    final List<String?> colorMap = registry.getColorMap();
    final ThemeStyleAttributes defaults = theme.getDefaults();
    final int background = _argbOf(defaults.backgroundId, colorMap, 0xFFFFFFFF);
    final int foreground = _argbOf(defaults.foregroundId, colorMap, 0xFF000000);

    return TextMateCodeTheme._(
      grammar: grammar,
      registry: registry,
      theme: theme,
      semiTheme: semiTheme ?? SemiCodeTheme.fromColors(background, foreground),
      colorMap: colorMap,
      rawGrammar: rawGrammar,
      scopeName: scope,
      languageId: languageId,
      encodeLanguageId: encoder,
      embeddedLanguages: embeddedLanguages,
      isRegisteredLanguageId: isRegisteredLanguageId,
      onigLib: lib,
      followGlobalTheme: followGlobalTheme,
    );
  }

  /// Builds a theme from grammar and theme *files*.
  ///
  /// [grammarPath] decides the parser by extension (`.json` vs plist); [themePath]
  /// likewise. Both are read synchronously — this runs once at startup, and making it
  /// async would push an `await` into every caller for no benefit.
  factory TextMateCodeTheme.fromFiles({
    required String grammarText,
    required String grammarPath,
    required String themeText,
    required String themePath,
    String? scopeName,
    String languageId = LanguageIdCodec.plaintextLanguageId,
    LanguageIdEncoder? encodeLanguageId,
    Map<String, String> embeddedLanguages = const <String, String>{},
    bool Function(String languageId)? isRegisteredLanguageId,
    SemiCodeTheme? semiTheme,
    IOnigLib? onigLib,
  }) => TextMateCodeTheme.fromGrammar(
    rawGrammar: parseRawGrammar(grammarText, grammarPath),
    rawTheme: parseRawGrammar(themeText, themePath),
    scopeName: scopeName,
    languageId: languageId,
    encodeLanguageId: encodeLanguageId,
    embeddedLanguages: embeddedLanguages,
    isRegisteredLanguageId: isRegisteredLanguageId,
    semiTheme: semiTheme,
    onigLib: onigLib,
  );

  /// Builds a theme from a JSON grammar and JSON theme.
  factory TextMateCodeTheme.fromJson({
    required String grammarJson,
    required String themeJson,
    String? scopeName,
    String languageId = LanguageIdCodec.plaintextLanguageId,
    LanguageIdEncoder? encodeLanguageId,
    Map<String, String> embeddedLanguages = const <String, String>{},
    bool Function(String languageId)? isRegisteredLanguageId,
    SemiCodeTheme? semiTheme,
    IOnigLib? onigLib,
  }) => TextMateCodeTheme.fromGrammar(
    rawGrammar: parseRawGrammar(grammarJson, 'grammar.json'),
    rawTheme: jsonDecode(themeJson) as RawTheme,
    scopeName: scopeName,
    languageId: languageId,
    encodeLanguageId: encodeLanguageId,
    embeddedLanguages: embeddedLanguages,
    isRegisteredLanguageId: isRegisteredLanguageId,
    semiTheme: semiTheme,
    onigLib: onigLib,
  );

  Grammar _grammar;
  SyncRegistry _registry;
  Theme _theme;
  final RawGrammar rawGrammar;
  final IOnigLib onigLib;
  final String _scopeName;
  String _languageId;
  LanguageIdEncoder _encodeLanguageId;
  Map<String, String> _embeddedLanguages;
  bool Function(String languageId)? _isRegisteredLanguageId;
  final bool _followGlobalTheme;

  /// The highlighter to pass to `SemiCodeView.highlighter`.
  late final SyntaxHighlighter highlighter;

  /// The editor chrome palette matching this grammar theme.
  ///
  /// Theme-side: derived from the TextMate theme's own default
  /// foreground/background in [fromGrammar] (or supplied by the host), and
  /// replaced only when the theme itself changes. It is *not* touched by the
  /// standalone colour-map override (`MonacoThemeService.colorMapOverride` /
  /// `monaco.languages.setColorMap`): upstream `_updateThemeOrColorMap`
  /// computes the `.monaco-editor` chrome CSS variables from
  /// `this._theme.getColor(item.id, true)` and uses `_colorMapOverride` only
  /// for the token CSS rules and `TokenizationRegistry.setColorMap`
  /// (`standaloneThemeService.ts:396-415`). `getColorTheme()` likewise returns
  /// the unchanged `_theme` (`:333-335`).
  SemiCodeTheme semiTheme;

  /// The theme's own colour table, index 0 being the "no colour" sentinel.
  ///
  /// This is `Theme.getColorMap()` of the theme the grammar was compiled
  /// against — upstream `this._theme.tokenTheme.getColorMap()`
  /// (`standaloneThemeService.ts:404`), which an override does not mutate.
  /// The table the code is actually painted with is
  /// `highlighter.colorMap`: the active override when one is installed,
  /// otherwise this table (see [SyntaxHighlighter.themeColorMap]).
  List<String?> colorMap;

  /// The scope name this theme highlights.
  String get scopeName => _scopeName;

  /// The current language whose encoded number seeds the grammar's token
  /// metadata. Defaults to `'plaintext'`.
  String get languageId => _languageId;

  /// The encoder used for [languageId] and [embeddedLanguages].
  ///
  /// Defaults to [Monaco.instance]'s `languages.getEncodedLanguageId`
  /// (the shared `LanguageIdCodec`).
  LanguageIdEncoder get encodeLanguageId => _encodeLanguageId;

  /// The encoded numeric language id currently stored in the grammar's 8-bit
  /// metadata slot (`grammar.initialLanguageId`): `encodeLanguageId(languageId)`.
  ///
  /// `0` is `LanguageId.Null` (unknown/empty language id); `1` is plaintext.
  int get encodedLanguageId => _grammar.initialLanguageId;

  /// The compiled grammar, for callers that need the encoded token stream
  /// (`grammar.tokenizeLine2(...)` → `[start, metadata, ...]`).
  Grammar get grammar => _grammar;

  /// The grammar contribution's embedded-language map (`{scopeName: languageId}`),
  /// encoded through [encodeLanguageId] when the grammar is compiled.
  Map<String, String> get embeddedLanguages => _embeddedLanguages;

  /// The optional `isRegisteredLanguageId` filter applied to [embeddedLanguages].
  bool Function(String languageId)? get isRegisteredLanguageId =>
      _isRegisteredLanguageId;

  /// Switches [languageId] in place, recompiling the grammar with the current
  /// encoder and swapping it into [highlighter].
  ///
  /// A no-op when the language id is unchanged. See [setLanguage] for the
  /// language-switch contract (cache invalidation, colour-map override kept,
  /// listeners notified).
  set languageId(String value) {
    if (value == _languageId) return;
    setLanguage(languageId: value);
  }

  /// Replaces the language-id encoder and recompiles the grammar for the
  /// current [languageId] and [embeddedLanguages].
  ///
  /// A no-op when the exact same encoder is already installed.
  set encodeLanguageId(LanguageIdEncoder value) {
    if (identical(value, _encodeLanguageId)) return;
    setLanguage(languageId: _languageId, encodeLanguageId: value);
  }

  /// Switches the language whose encoded id seeds [grammar]'s metadata.
  ///
  /// Upstream `TextMateTokenizationFeature._createTokenizationSupport`
  /// (`textMateTokenizationFeatureImpl.ts:300-301`) compiles one grammar per
  /// language with `encodedLanguageId = languageIdCodec.encodeLanguageId(languageId)`.
  /// The port owns one theme/highlighter per document state, so a language
  /// switch recompiles [rawGrammar] under the current theme with the new
  /// language id, [encodeLanguageId] (default: the current encoder) and
  /// [embeddedLanguages], then swaps the grammar into [highlighter] via
  /// `retheme`. Every cached span is invalidated because the metadata
  /// language slot changes for every token; an installed colour-map override
  /// is kept by `retheme`; listeners are notified so the editor repaints.
  ///
  /// [languageId] is encoded through the current encoder when no
  /// [encodeLanguageId] is supplied. Unknown or empty ids encode to `0`
  /// (`LanguageId.Null`), never to plaintext. Passing [embeddedLanguages] or
  /// [isRegisteredLanguageId] replaces the corresponding setting; omitting
  /// them keeps the current one. Returns false, leaving the previous grammar
  /// and settings in place, when the scope cannot be compiled.
  bool setLanguage({
    required String languageId,
    LanguageIdEncoder? encodeLanguageId,
    Map<String, String>? embeddedLanguages,
    bool Function(String languageId)? isRegisteredLanguageId,
  }) {
    final LanguageIdEncoder nextEncoder = encodeLanguageId ?? _encodeLanguageId;
    final Map<String, String> nextEmbedded = embeddedLanguages == null
        ? _embeddedLanguages
        : Map<String, String>.unmodifiable(embeddedLanguages);
    final bool Function(String languageId)? nextFilter =
        isRegisteredLanguageId ?? _isRegisteredLanguageId;

    final SyncRegistry nextRegistry = SyncRegistry(_theme, onigLib);
    nextRegistry.addGrammar(rawGrammar);
    final Grammar? nextGrammar = nextRegistry.grammarForLanguage(
      scopeName: _scopeName,
      languageId: languageId,
      encodeLanguageId: nextEncoder,
      embeddedLanguages: nextEmbedded,
      isRegisteredLanguageId: nextFilter,
    );
    if (nextGrammar == null) {
      nextRegistry.dispose();
      return false;
    }

    final SyncRegistry oldRegistry = _registry;
    _registry = nextRegistry;
    _grammar = nextGrammar;
    _languageId = languageId;
    _encodeLanguageId = nextEncoder;
    _embeddedLanguages = nextEmbedded;
    _isRegisteredLanguageId = nextFilter;
    colorMap = nextRegistry.getColorMap();
    final int foreground = _argbOf(
      _theme.getDefaults().foregroundId,
      colorMap,
      _fallbackForeground,
    );
    highlighter.retheme(
      grammar: nextGrammar,
      colorMap: colorMap,
      defaultForeground: foreground,
    );
    oldRegistry.dispose();
    notifyListeners();
    return true;
  }

  /// Compiles [rawGrammar] for the current language-id configuration.
  Grammar? _compileGrammar(SyncRegistry registry) =>
      registry.grammarForLanguage(
        scopeName: _scopeName,
        languageId: _languageId,
        encodeLanguageId: _encodeLanguageId,
        embeddedLanguages: _embeddedLanguages,
        isRegisteredLanguageId: _isRegisteredLanguageId,
      );

  /// Default encoder: the shared [Monaco.instance] registry's
  /// `monaco.languages.getEncodedLanguageId` (its `LanguageIdCodec`).
  ///
  /// Built-ins get their stable ids (`plaintext=1`, `json=2`, `jsonc=3`,
  /// `javascript=4`, `typescript=5`, `css=6`, `html=7`) and a dynamic
  /// registration on that facade keeps its allocated number. Callers that use
  /// their own [Monaco] facade should pass its `getEncodedLanguageId` /
  /// `languageIdCodec.encodeLanguageId` so registrations on that facade are
  /// visible; an id absent from the encoder maps to `0`.
  static int _encodeWithMonaco(String languageId) =>
      Monaco.instance.languages.getEncodedLanguageId(languageId);

  void _onGlobalThemeChanged() => _applyMonacoTheme(MonacoThemes.currentTheme);

  void _applyMonacoTheme(MonacoTheme theme) {
    final Theme parsed = Theme.createFromRawTheme(theme.tokenTheme);
    final SyncRegistry nextRegistry = SyncRegistry(parsed, onigLib);
    nextRegistry.addGrammar(rawGrammar);
    final Grammar? nextGrammar = _compileGrammar(nextRegistry);
    if (nextGrammar == null) {
      nextRegistry.dispose();
      return;
    }
    final List<String?> nextColorMap = nextRegistry.getColorMap();
    final int foreground = _argbOf(
      parsed.getDefaults().foregroundId,
      nextColorMap,
      _fallbackForeground,
    );
    final SyncRegistry oldRegistry = _registry;
    _registry = nextRegistry;
    _grammar = nextGrammar;
    _theme = parsed;
    colorMap = nextColorMap;
    semiTheme = theme.semiTheme;
    highlighter.retheme(
      grammar: nextGrammar,
      colorMap: nextColorMap,
      defaultForeground: foreground,
    );
    oldRegistry.dispose();
    notifyListeners();
  }

  /// Releases compiled scanners.
  @override
  void dispose() {
    if (_followGlobalTheme) {
      MonacoThemes.current.removeListener(_onGlobalThemeChanged);
    }
    _registry.dispose();
    super.dispose();
  }

  /// The foreground colour the theme assigns to [scopePath], or null.
  ///
  /// This is the theme-side recipe: `themeMatch(scopePath)` gives the token
  /// theme's foreground colour id, and that id is resolved through the
  /// theme's own colour table ([colorMap]). Upstream `getColorTheme()` returns
  /// `_theme` (`standaloneThemeService.ts:333-335`), whose token theme and
  /// colour table are untouched by `setColorMapOverride` (`:337-340`); the
  /// override only selects the table used for token CSS and
  /// `TokenizationRegistry.setColorMap` (`:404-415`). So an active colour-map
  /// override does **not** change this result — it stays the colour the
  /// TextMate theme assigns to the scope.
  ///
  /// A convenience for callers that want the theme's own foreground for a
  /// scope (for example a gutter or overlay matching the theme's token
  /// colours). For the colour a rendered token is actually painted with, read
  /// the highlighter's spans (`highlighter.spansFor` / `spansForText`), which
  /// resolve ids through `highlighter.colorMap` (the active override when one
  /// is installed). Builds the scope stack itself.
  Color? colorForScope(List<String> scopePath) {
    final ScopeStack? stack = _stackOf(scopePath);
    if (stack == null) return null;
    final ThemeStyleAttributes? attributes = _grammar.themeProvider.themeMatch(
      stack,
    );
    if (attributes == null) return null;

    final int id = attributes.foregroundId;
    if (id <= 0 || id >= colorMap.length) return null;
    final String? hex = colorMap[id];
    if (hex == null) return null;
    return Color(_argbOf(id, colorMap, _fallbackForeground));
  }

  static ScopeStack? _stackOf(List<String> scopePath) {
    ScopeStack? stack;
    for (final String scope in scopePath) {
      stack = stack == null ? ScopeStack(null, scope) : stack.push(scope);
    }
    return stack;
  }

  static const int _fallbackForeground = 0xFF000000;

  /// Resolves a colour id to ARGB, falling back when the id is unset.
  ///
  /// Colour id 0 is the "no colour" sentinel and the table's index 0 is null, so the
  /// fallback covers both the sentinel and a malformed theme.
  static int _argbOf(int colorId, List<String?> colorMap, int fallback) {
    if (colorId <= 0 || colorId >= colorMap.length) return fallback;
    final String? hex = colorMap[colorId];
    if (hex == null) return fallback;
    return _parseHex(hex) ?? fallback;
  }

  /// `#rgb` / `#rgba` / `#rrggbb` / `#rrggbbaa` to ARGB.
  static int? _parseHex(String hex) {
    if (hex.isEmpty || hex.codeUnitAt(0) != 0x23) return null;
    final String body = hex.substring(1);
    int digit(int i) {
      final int c = body.codeUnitAt(i);
      if (c >= 0x30 && c <= 0x39) return c - 0x30;
      if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
      if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
      return -1;
    }

    switch (body.length) {
      case 3:
        final int r = digit(0), g = digit(1), b = digit(2);
        if (r < 0 || g < 0 || b < 0) return null;
        return 0xFF000000 |
            (r << 20) |
            (r << 16) |
            (g << 12) |
            (g << 8) |
            (b << 4) |
            b;
      case 4:
        final int r = digit(0), g = digit(1), b = digit(2), a = digit(3);
        if (r < 0 || g < 0 || b < 0 || a < 0) return null;
        return (a << 28) |
            (a << 24) |
            (r << 20) |
            (r << 16) |
            (g << 12) |
            (g << 8) |
            (b << 4) |
            b;
      case 6:
        final int rgb = int.tryParse(body, radix: 16) ?? -1;
        return rgb < 0 ? null : 0xFF000000 | rgb;
      case 8: // #rrggbbaa — alpha is the low pair in the string, the high byte in ARGB.
        final int rgb = int.tryParse(body.substring(0, 6), radix: 16) ?? -1;
        final int a = int.tryParse(body.substring(6), radix: 16) ?? -1;
        if (rgb < 0 || a < 0) return null;
        return (a << 24) | rgb;
      default:
        return null;
    }
  }
}
