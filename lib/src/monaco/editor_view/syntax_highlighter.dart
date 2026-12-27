// Syntax highlighting: the bridge between `textmate` and the render layer.
//
// The renderer needs, for each visible line, a list of `(start, end, colour)` runs.
// Producing that involves three things the renderer must not do itself:
//
//   * **tokenizing**, which is stateful across lines (a block comment opened on line 3
//     is still open on line 40) and therefore must run in document order;
//   * **resolving colours**, which needs the theme's colour table;
//   * **caching**, because tokenization is far too slow to repeat per frame.
//
// This file owns all three. The border it draws is deliberate:
//
//   line number in  →  List<SyntaxSpan>  (both plain data, no Flutter types)
//
// `SyntaxSpan` uses `int` colours rather than `Color` so this file can be tested
// without a rendering binding, and so the tokenizer layer never learns about Flutter.
// The additional per-span typography / CSS-box fields below are plain data for
// the same reason: they are what `EditorViewport` maps from an inlay hint's
// resolved `InlayHintCssProperties` (font size/family/fallback, underline,
// cursor, `editor.inlayHints.padding` box + corner radii) and what
// `editor_line.dart` turns into a `TextStyle`, placeholder advance and painted
// rounded box. `InlayHintCssProperties.verticalAlign` / `unicodeBidi` are not
// represented here: Flutter has no per-span baseline-shift or bidi-isolate
// switch, so they remain metadata on the resolved CSS object (see
// `editor_viewport.dart` `_injectedSyntaxSpan`).
//
// ## Why invalidation keeps the old states
//
// Tokenization is sequential: line N's starting state is line N-1's ending state. An
// edit on line 5 invalidates every line after it — but only *potentially*. Editing
// `x = 1` to `x = 2` leaves the rule stack unchanged, so lines 6..N would tokenize
// identically.
//
// So invalidation marks a line stale instead of deleting it, and forward tokenization
// compares each freshly computed ending state with the stale one. The first line whose
// state is unchanged means everything below it is still valid, and the walk stops.
//
// This is the "stop at the first unchanged state" rule from Monaco's
// `TokenizationTextModelPart`, and it is what makes typing cheap in a large file:
// without it, every keystroke at the top of a 10k-line file would retokenize all 10k
// lines. A `StateStackImpl` comparison walks the stack, so it is O(depth), not O(lines).
//
// The comparison is `StateStackImpl.equals`, which includes resolved scope metadata —
// so a theme change also fails the comparison, which is correct: colours would differ.

import '../language/tokenization/line_limit.dart';
import '../language/tokenization/null_tokenize.dart';
import '../textmate/textmate.dart';

import 'package:flutter/foundation.dart' show Listenable, listEquals;

/// One coloured run of a line, in code-unit offsets.
///
/// Offsets are `[start, end)` and index into the *line text without* its terminator,
/// which is what the renderer's `TextSpan` needs.
class SyntaxSpan {
  const SyntaxSpan({
    required this.start,
    required this.end,
    required this.foreground,
    this.background,
    this.fontStyle = 0,
    this.fontSize,
    this.fontFamily,
    this.fontFamilyFallback,
    this.fontWeight,
    this.textDecoration,
    this.cursor,
    this.paddingTop = 0,
    this.paddingRight = 0,
    this.paddingBottom = 0,
    this.paddingLeft = 0,
    this.borderRadiusTopLeft = 0,
    this.borderRadiusTopRight = 0,
    this.borderRadiusBottomRight = 0,
    this.borderRadiusBottomLeft = 0,
    this.borderColor,
    this.borderWidth = 0,
  });

  final int start;
  final int end;

  /// Premultiplied ARGB, `0xAARRGGBB`.
  final int foreground;

  /// Null when the theme sets none (the overwhelmingly common case).
  final int? background;

  /// 1:1: `FontStyle` mask — 1 italic, 2 bold, 4 underline, 8 strikethrough.
  final int fontStyle;

  bool get isItalic => fontStyle & 1 != 0;
  bool get isBold => fontStyle & 2 != 0;
  bool get isUnderline => fontStyle & 4 != 0;
  bool get isStrikethrough => fontStyle & 8 != 0;

  /// Per-span font size in CSS pixels (inlay hint `fontSize: '${n}px'`).
  ///
  /// Null inherits the row's base style. This is the value
  /// `InlayHintCssProperties.fontSize` carries; the renderer maps it into the
  /// span's `TextStyle`.
  final double? fontSize;

  /// Per-span font family (upstream `--code-editorInlayHintsFontFamily`).
  final String? fontFamily;

  /// CSS fallback list appended after [fontFamily] (`EDITOR_FONT_DEFAULTS`).
  final List<String>? fontFamilyFallback;

  /// Per-span CSS numeric font weight (100..900), or null to derive it from
  /// [fontStyle]'s bold bit / inherit the base style.
  final int? fontWeight;

  /// Per-span CSS `text-decoration` value (e.g. `'underline'`), additive to
  /// the [fontStyle] bits. Upstream sets `'underline'` on the active inlay hint
  /// link part.
  final String? textDecoration;

  /// CSS `cursor` hint (`'pointer'` on an active link with the trigger
  /// modifier, `'default'` for hints with text edits). The renderer cannot
  /// change the pointer shape from a text span; the value is carried so a host
  /// hover/cursor hook can read it.
  final String? cursor;

  /// `editor.inlayHints.padding` box, in CSS pixels (resolved from the CSS
  /// shorthand). Non-zero padding is laid out as placeholder advance and
  /// painted as a background box; see `editor_line.dart`.
  final double paddingTop;
  final double paddingRight;
  final double paddingBottom;
  final double paddingLeft;

  /// Per-corner `border-radius` in CSS pixels, in CSS order.
  final double borderRadiusTopLeft;
  final double borderRadiusTopRight;
  final double borderRadiusBottomRight;
  final double borderRadiusBottomLeft;

  /// CSS `border: <width> solid <color>`, painted as a rounded outline inside
  /// the span box. Upstream `.mtkoverflow` sets `border-width: 1px;
  /// border-style: solid; border-color: var(--vscode-contrastBorder)`
  /// (`viewLines.css:37-39`); null means no border.
  final int? borderColor;
  final double borderWidth;

  /// Whether this span asks for a CSS padding/border-radius box
  /// (`editor.inlayHints.padding`, `.mtkoverflow`).
  bool get hasPaddingBox =>
      paddingTop != 0 ||
      paddingRight != 0 ||
      paddingBottom != 0 ||
      paddingLeft != 0 ||
      borderRadiusTopLeft != 0 ||
      borderRadiusTopRight != 0 ||
      borderRadiusBottomRight != 0 ||
      borderRadiusBottomLeft != 0 ||
      borderWidth > 0;

  /// Returns a copy with the same styling and new [start]/[end] offsets.
  ///
  /// Every styling field is preserved: a viewport transform (tab expansion,
  /// truncation, injected-text splitting) that only rewrites offsets must not
  /// silently drop an inlay hint's CSS styling.
  SyntaxSpan withOffsets(int newStart, int newEnd) => SyntaxSpan(
    start: newStart,
    end: newEnd,
    foreground: foreground,
    background: background,
    fontStyle: fontStyle,
    fontSize: fontSize,
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontWeight: fontWeight,
    textDecoration: textDecoration,
    cursor: cursor,
    paddingTop: paddingTop,
    paddingRight: paddingRight,
    paddingBottom: paddingBottom,
    paddingLeft: paddingLeft,
    borderRadiusTopLeft: borderRadiusTopLeft,
    borderRadiusTopRight: borderRadiusTopRight,
    borderRadiusBottomRight: borderRadiusBottomRight,
    borderRadiusBottomLeft: borderRadiusBottomLeft,
    borderColor: borderColor,
    borderWidth: borderWidth,
  );

  /// Returns a copy with a different [foreground] and the same styling.
  SyntaxSpan withForeground(int newForeground) => SyntaxSpan(
    start: start,
    end: end,
    foreground: newForeground,
    background: background,
    fontStyle: fontStyle,
    fontSize: fontSize,
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontWeight: fontWeight,
    textDecoration: textDecoration,
    cursor: cursor,
    paddingTop: paddingTop,
    paddingRight: paddingRight,
    paddingBottom: paddingBottom,
    paddingLeft: paddingLeft,
    borderRadiusTopLeft: borderRadiusTopLeft,
    borderRadiusTopRight: borderRadiusTopRight,
    borderRadiusBottomRight: borderRadiusBottomRight,
    borderRadiusBottomLeft: borderRadiusBottomLeft,
    borderColor: borderColor,
    borderWidth: borderWidth,
  );

  /// Returns a copy with the token colour fields replaced and every CSS-facing
  /// styling field preserved.
  ///
  /// A semantic-token merge (or any other colour transform) only changes
  /// foreground/background/font-style — upstream's token metadata merge never
  /// touches the decoration's CSS font/padding box — so the span fields the
  /// renderer consumes for an inlay hint must survive it.
  SyntaxSpan withTokenStyle({
    required int foreground,
    required int? background,
    required int fontStyle,
  }) => SyntaxSpan(
    start: start,
    end: end,
    foreground: foreground,
    background: background,
    fontStyle: fontStyle,
    fontSize: fontSize,
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    fontWeight: fontWeight,
    textDecoration: textDecoration,
    cursor: cursor,
    paddingTop: paddingTop,
    paddingRight: paddingRight,
    paddingBottom: paddingBottom,
    paddingLeft: paddingLeft,
    borderRadiusTopLeft: borderRadiusTopLeft,
    borderRadiusTopRight: borderRadiusTopRight,
    borderRadiusBottomRight: borderRadiusBottomRight,
    borderRadiusBottomLeft: borderRadiusBottomLeft,
    borderColor: borderColor,
    borderWidth: borderWidth,
  );

  /// Whether [other] has the same styling (everything but the offsets), i.e.
  /// two adjacent cells can be merged into one span.
  bool sameStyle(SyntaxSpan other) =>
      foreground == other.foreground &&
      background == other.background &&
      fontStyle == other.fontStyle &&
      fontSize == other.fontSize &&
      fontFamily == other.fontFamily &&
      listEquals(fontFamilyFallback, other.fontFamilyFallback) &&
      fontWeight == other.fontWeight &&
      textDecoration == other.textDecoration &&
      cursor == other.cursor &&
      paddingTop == other.paddingTop &&
      paddingRight == other.paddingRight &&
      paddingBottom == other.paddingBottom &&
      paddingLeft == other.paddingLeft &&
      borderRadiusTopLeft == other.borderRadiusTopLeft &&
      borderRadiusTopRight == other.borderRadiusTopRight &&
      borderRadiusBottomRight == other.borderRadiusBottomRight &&
      borderRadiusBottomLeft == other.borderRadiusBottomLeft &&
      borderColor == other.borderColor &&
      borderWidth == other.borderWidth;

  @override
  bool operator ==(Object other) =>
      other is SyntaxSpan &&
      other.start == start &&
      other.end == end &&
      sameStyle(other);

  @override
  int get hashCode => Object.hashAll(<Object?>[
    start,
    end,
    foreground,
    background,
    fontStyle,
    fontSize,
    fontFamily,
    fontFamilyFallback == null ? null : Object.hashAll(fontFamilyFallback!),
    fontWeight,
    textDecoration,
    cursor,
    paddingTop,
    paddingRight,
    paddingBottom,
    paddingLeft,
    borderRadiusTopLeft,
    borderRadiusTopRight,
    borderRadiusBottomRight,
    borderRadiusBottomLeft,
    borderColor,
    borderWidth,
  ]);

  @override
  String toString() =>
      'SyntaxSpan($start-$end, #${foreground.toRadixString(16)})';
}

/// Optional capability: a highlighter that tracks the standalone-global
/// colour-map override ([MonacoThemeService.colorMapOverride] /
/// `monaco.languages.setColorMap`) lazily, even while no editor or viewer is
/// mounted on it.
///
/// The port's `SyntaxHighlighter` resolves colours against its own table, so a
/// mounted view copies the global override into a layer on it. When the editor
/// is disposed that copy would go stale if the global override is cleared
/// while detached (the highlighter has no listener of its own). Following a
/// provider — the standalone theme service's current override — makes the
/// effective table, [colorMapOverride] and cached spans reflect the clear the
/// next time any of them is read, with no editor attached, instead of waiting
/// for a remount to overwrite the layer.
///
/// The provider closure reads standalone-global state and captures no view, so
/// it is safe to leave installed on a shared highlighter after the view is
/// disposed: upstream's override is global state that outlives any editor.
abstract interface class StandaloneColorMapOverrideFollower {
  /// Starts following [provider] (the current standalone-global override), or
  /// stops following with `null` (the explicit layer from
  /// [SyntaxHighlighter.setColorMapOverride] stays installed).
  void followStandaloneColorMapOverride(
    List<String?>? Function()? provider,
  );
}

/// Turns lines of text into [SyntaxSpan]s using a TextMate grammar.
///
/// One instance per open document. Not a `ChangeNotifier`: the viewport asks for the
/// spans of the lines it is about to build, which happens during `build` — notifying
/// from inside the tokenizer would schedule a rebuild while one is in progress.
/// Invalidation is explicit instead: [invalidateFrom] after an edit, and the caller
/// rebuilds.
class SyntaxHighlighter implements StandaloneColorMapOverrideFollower {
  /// Creates a highlighter for [grammar].
  ///
  /// [colorMap] is the theme's colour table, index 0 being the "unset" sentinel. It
  /// must come from the same theme the grammar was compiled against.
  SyntaxHighlighter({
    required Grammar grammar,
    required List<String?> colorMap,
    int defaultForeground = 0xFF000000,
    int maxTokenizationLineLength = kDefaultMaxTokenizationLineLength,
  }) : _grammar = grammar,
       _colorMap = colorMap,
       _defaultForeground = defaultForeground,
       _maxTokenizationLineLength = maxTokenizationLineLength;

  Grammar _grammar;
  List<String?> _colorMap;
  List<String?>? _colorMapOverride;
  List<String?>? Function()? _colorMapOverrideProvider;
  int _defaultForeground;
  int _maxTokenizationLineLength;

  /// The token colour table the spans are resolved against: the active
  /// [colorMapOverride] when one is installed, otherwise the theme table set by
  /// the constructor or [retheme] — `Theme.getColorMap()` of the TextMate theme
  /// (`textmate/theme.dart`; upstream `TokenTheme.getColorMap()` is the same
  /// `Color[]` table that `standaloneThemeService.ts:404` /
  /// `textMateTokenizationFeatureImpl.ts:357` hand to
  /// `TokenizationRegistry.setColorMap`).
  ///
  /// The view mirrors this table into the `Monaco` tokenization registry
  /// (`SemiCodeEditor._syncHighlighterTokenColorMap`) so the registry's
  /// `getColorMap()` / `getDefaultBackground()` describe the table the code is
  /// actually painted with, including after a [retheme].
  List<String?> get colorMap => colorMapOverride ?? _colorMap;

  /// The highlighter's own theme colour table, without the override layer
  /// installed by [setColorMapOverride].
  ///
  /// [retheme] replaces this; clearing the override returns [colorMap] to it.
  List<String?> get themeColorMap => _colorMap;

  /// The compiled token theme the highlighter's grammar matches scopes
  /// against (`Grammar.themeProvider`, a [IThemeProvider]).
  ///
  /// The editor's minimap resolves token scopes with this provider so a custom
  /// `TextMateCodeTheme`'s rules are used, not only the global theme's
  /// (`minimap_token_colors.dart`). [retheme] swaps the grammar (and therefore
  /// this provider); an active colour-map override does not change the token
  /// ids, only the table the minimap's tracker indexes.
  IThemeProvider get tokenThemeProvider => _grammar.themeProvider;

  /// The active colour-map override layer, or null when [themeColorMap] is
  /// used. Mirrors upstream `StandaloneThemeService._colorMapOverride`
  /// (`standaloneThemeService.ts:237`).
  ///
  /// When this highlighter follows the standalone-global override
  /// ([followStandaloneColorMapOverride]) the provider is authoritative: the
  /// getter returns its current value, so a clear performed while the editor
  /// is detached is visible immediately. The paths that resolve spans also
  /// re-sync the layer and drop stale caches through
  /// [_refreshColorMapOverrideFromProvider].
  List<String?>? get colorMapOverride {
    final List<String?>? Function()? provider = _colorMapOverrideProvider;
    return provider == null ? _colorMapOverride : provider();
  }

  /// `editor.maxTokenizationLineLength` for the TextMate path.
  ///
  /// Upstream `TokenizationSupportWithLineLimit`
  /// (`tokenizationSupportWithLineLimit.ts:40`) returns
  /// `nullTokenizeEncoded(encodedLanguageId, state)` when
  /// `line.length >= maxTokenizationLineLength`: the line gets one default
  /// (`Other`, no font style) token at offset 0 whose metadata is
  /// `0x02008000 | encodedLanguageId` — the grammar's encoded language slot,
  /// not the old `[0, 0]` placeholder — and the *incoming* rule stack is kept,
  /// so the next line resumes from the state before the skipped line.
  /// `textMateTokenizationFeatureImpl.ts:305-331` reads the limit from
  /// `editor.maxTokenizationLineLength` (default 20000,
  /// `editorConfigurationSchema.ts:94`).
  ///
  /// Changing the value drops the cached spans/states so the next `spansFor`
  /// tokenizes the document again under the new limit.
  int get maxTokenizationLineLength => _maxTokenizationLineLength;
  set maxTokenizationLineLength(int value) {
    if (value == _maxTokenizationLineLength) return;
    _maxTokenizationLineLength = value;
    _themeRevision++;
    invalidateAll();
  }

  /// Optional notifier fired when the owning theme has rethemed this instance.
  Listenable? themeListenable;

  /// Swaps the compiled grammar and colour table in place, then drops spans.
  ///
  /// An active [colorMapOverride] survives the retheme: upstream's
  /// `_updateThemeOrColorMap` prefers `this._colorMapOverride` over the theme's
  /// new table (`standaloneThemeService.ts:404`), so a theme switch (or a
  /// highlighter owner calling [retheme]) must not drop an override. The new
  /// own table takes effect only once the override is cleared.
  void retheme({
    required Grammar grammar,
    required List<String?> colorMap,
    required int defaultForeground,
  }) {
    _grammar = grammar;
    _colorMap = colorMap;
    _defaultForeground = defaultForeground;
    _themeRevision++;
    invalidateAll();
  }

  /// Installs (or clears with `null`) a token colour-map override layer on top
  /// of [themeColorMap], and drops the cached spans when the effective table
  /// changes.
  ///
  /// This is the render-side counterpart of upstream's
  /// `StandaloneThemeService._colorMapOverride`: `_updateThemeOrColorMap` picks
  /// `this._colorMapOverride || this._theme.tokenTheme.getColorMap()`
  /// (`standaloneThemeService.ts:404`) and feeds it to
  /// `TokenizationRegistry.setColorMap` (`:415`), from which the CSS classes
  /// the renderer paints are generated (`:407-410`
  /// `generateTokensCSSForColorMap(colorMap)`). The port's renderer resolves
  /// colour ids itself ([_resolveColor]), so the override has to reach this
  /// table too — `monaco.languages.setColorMap` (`standaloneLanguages.ts:370-386`)
  /// only updates the registry.
  ///
  /// The override does not touch the grammar: upstream keeps the colour ids the
  /// token theme assigned and looks them up in the override table, exactly like
  /// [_resolveColor]. It also does not touch [themeColorMap], so clearing the
  /// override restores the highlighter's own table (including one swapped in by
  /// [retheme] while the override was active).
  ///
  /// Re-applying the same table is a no-op (values are compared first, like the
  /// editor's other colour-map syncs): a theme switch that re-asserts the active
  /// override does not drop the cache a second time. A clear, or a new table,
  /// bumps [themeRevision] and invalidates all cached spans/states. Returns
  /// whether the effective table changed.
  ///
  /// While [followStandaloneColorMapOverride] is active, an explicit table that
  /// differs from the provider's current value takes precedence and stops the
  /// following; re-asserting the provider's value (a mounted view applying the
  /// global override) leaves following active.
  bool setColorMapOverride(List<String?>? colorMap) {
    final List<String?>? Function()? provider = _colorMapOverrideProvider;
    final List<String?>? previous = provider == null
        ? _colorMapOverride
        : provider();
    final bool same = colorMap == null
        ? previous == null
        : previous != null && listEquals(previous, colorMap);
    if (same) {
      // Keep the stored snapshot in step with the followed table (a no-op
      // when it already agrees) without dropping the cache.
      if (provider != null) {
        _colorMapOverride = colorMap == null
            ? null
            : List<String?>.unmodifiable(colorMap);
      }
      return false;
    }
    // An explicit override that differs from the followed global table is the
    // caller's deliberate layer: stop following so it is observable.
    _colorMapOverrideProvider = null;
    _colorMapOverride = colorMap == null
        ? null
        : List<String?>.unmodifiable(colorMap);
    _themeRevision++;
    invalidateAll();
    return true;
  }

  @override
  void followStandaloneColorMapOverride(
    List<String?>? Function()? provider,
  ) {
    if (identical(_colorMapOverrideProvider, provider)) {
      _refreshColorMapOverrideFromProvider();
      return;
    }
    _colorMapOverrideProvider = provider;
    if (provider == null) return;
    // Adopt the provider's current table through the same invalidation path a
    // mounted editor's setColorMapOverride would take. The provider stays
    // authoritative: the view is not required to re-assert it on dispose.
    _refreshColorMapOverrideFromProvider();
  }

  /// Pulls the followed provider's current table into the stored override
  /// snapshot, bumping [themeRevision] and dropping cached spans/states when it
  /// changed. Returns whether the effective table changed.
  ///
  /// Called lazily by the span/read paths so a clear performed while no editor
  /// is attached is observed on the next use (upstream's registry table is
  /// read on every tokenization, so it cannot go stale). A no-op when this
  /// highlighter is not following a provider.
  bool _refreshColorMapOverrideFromProvider() {
    final List<String?>? Function()? provider = _colorMapOverrideProvider;
    if (provider == null) return false;
    final List<String?>? table = provider();
    final bool same = table == null
        ? _colorMapOverride == null
        : _colorMapOverride != null && listEquals(_colorMapOverride, table);
    if (same) return false;
    _colorMapOverride = table == null
        ? null
        : List<String?>.unmodifiable(table);
    _themeRevision++;
    invalidateAll();
    return true;
  }

  /// Bumped whenever the grammar, effective colour table or line limit
  /// represented by this highlighter changes (a [retheme], a [setColorMapOverride]
  /// that changes the effective table, a followed standalone-global override
  /// change, or a new [maxTokenizationLineLength]).
  ///
  /// The per-document cache is dropped by those operations itself; callers that
  /// cache the result of [spansForText] outside the highlighter compare this
  /// revision to know when their own cache is stale.
  int get themeRevision {
    _refreshColorMapOverrideFromProvider();
    return _themeRevision;
  }
  int _themeRevision = 0;

  /// The ending state of each line that has been tokenized, 1-based.
  final List<StateStackImpl?> _lineStacks = <StateStackImpl?>[null];

  /// Cached spans per line, 1-based.
  final List<List<SyntaxSpan>?> _lineSpans = <List<SyntaxSpan>?>[null];

  /// First line whose cache is stale, or null when everything is valid.
  ///
  /// A stale line keeps its old state and spans so that re-tokenization can compare
  /// against them and stop early.
  ///
  /// Starts at 1: before the first request nothing is tokenized, and the retokenize
  /// path is also the tokenize path.
  int? _staleFrom = 1;

  /// How many lines have been tokenized at least once.
  int get tokenizedLineCount => _lineStacks.length - 1;

  /// Number of lines retokenized since construction, for tests and diagnostics.
  int get retokenizedLineCount => _retokenizedLineCount;
  int _retokenizedLineCount = 0;

  /// Number of lines tokenized by [spansForText] since construction, for tests
  /// and diagnostics. Unlike [retokenizedLineCount] this counts standalone
  /// text tokenization that never touches the per-document line cache.
  int get textTokenizedLineCount => _textTokenizedLineCount;
  int _textTokenizedLineCount = 0;

  /// Whether [lineNumber] has cached spans that are still trustworthy.
  bool hasLine(int lineNumber) {
    _refreshColorMapOverrideFromProvider();
    return lineNumber >= 1 &&
        lineNumber < _lineSpans.length &&
        _lineSpans[lineNumber] != null &&
        !_isStale(lineNumber);
  }

  bool _isStale(int lineNumber) {
    final int? from = _staleFrom;
    return from != null && lineNumber >= from;
  }

  /// Spans for [lineNumber], tokenizing forward from the last known state if needed.
  ///
  /// [lineText] is the line's text *without* a terminator. [totalLines] bounds how far
  /// forward tokenization may run; passing a smaller value than the document's real
  /// line count is how a caller highlights only a prefix.
  List<SyntaxSpan> spansFor(
    int lineNumber,
    String Function(int line) lineText, {
    required int totalLines,
  }) {
    // A followed standalone-global override may have been cleared while no
    // editor was attached; adopt the new table before reading cached spans.
    _refreshColorMapOverrideFromProvider();
    final int target = lineNumber < 1
        ? 1
        : (lineNumber > totalLines ? totalLines : lineNumber);

    // Ensure the cached list is long enough to index.
    while (_lineStacks.length <= target) {
      _lineStacks.add(null);
      _lineSpans.add(null);
    }

    if (_isStale(target)) {
      _retokenizeFromFirstStale(lineText, target);
    } else if (_lineStacks[target] == null) {
      // The cache is valid up to some point but this line was never reached (the
      // caller jumped ahead). Treat it as stale from the first unknown line.
      _staleFrom = _firstUnknownLineAtOrBefore(target);
      _retokenizeFromFirstStale(lineText, target);
    }

    final List<SyntaxSpan>? spans = _lineSpans[target];
    return spans ?? const <SyntaxSpan>[];
  }

  /// Tokenizes [text] as a standalone document and returns one span list per
  /// line, without reading or writing the per-document line cache.
  ///
  /// The reference peek needs theme-coloured tokens for text that is not part
  /// of the editor's document (a `FilePreview.preview(range)` value for the
  /// previewed reference). Upstream renders that in an embedded editor whose
  /// model tokenizes with the theme's colour table; [spansFor] cannot be used
  /// for it because its cache is keyed by document line number and is shared
  /// with the editor's own rows (feeding it preview text would replace the
  /// document's cached spans). This method runs the same TextMate grammar /
  /// colour table / line limit against [text] alone, starting from the
  /// initial rule stack, so a new block comment opened inside the text keeps
  /// colouring the following text lines.
  ///
  /// Lines are split on `\n`; a trailing `\r` is not tokenized (a model line
  /// excludes its terminator, and `Document` value ranges can produce CRLF).
  /// A line whose length is at or above [maxTokenizationLineLength] yields the
  /// upstream null-tokenization fallback: one default-foreground span covering
  /// the line, with the incoming rule stack kept for the next line (identical
  /// to what [spansFor] does for an over-long document line).
  ///
  /// The current grammar and colour table are used, so a [retheme] is
  /// reflected on the next call; callers caching these spans must include
  /// [themeRevision] (or clear their cache) on retheme. Spans use line-relative
  /// code-unit offsets like [spansFor].
  List<List<SyntaxSpan>> spansForText(String text) {
    _refreshColorMapOverrideFromProvider();
    final List<String> rawLines = text.split('\n');
    final List<List<SyntaxSpan>> result = <List<SyntaxSpan>>[];
    StateStackImpl? stack;
    for (final String rawLine in rawLines) {
      final String line = rawLine.endsWith('\r') && rawLine.isNotEmpty
          ? rawLine.substring(0, rawLine.length - 1)
          : rawLine;
      final ({List<int> tokens, StateStackImpl endState}) encoded =
          _tokenizeLineEncoded(line, stack);
      result.add(_spansFromBinary(encoded.tokens, line.length));
      _textTokenizedLineCount++;
      stack = encoded.endState;
    }
    return result;
  }

  /// Tokenizes one [line] exactly as [spansFor]/[spansForText] do.
  ///
  /// The public encoded-metadata seam is
  /// `SyntaxHighlighterEncodedTokens.tokenizeLineEncoded` (an extension, so
  /// `implements SyntaxHighlighter` test fakes stay source-compatible).
  ({List<int> tokens, StateStackImpl endState}) _tokenizeLineEncoded(
    String line,
    StateStackImpl? state,
  ) {
    if (isTokenizationLineTooLong(line, _maxTokenizationLineLength)) {
      // Upstream `TokenizationSupportWithLineLimit.tokenizeEncoded`:
      // `nullTokenizeEncoded(this._encodedLanguageId, state)`.
      return (
        tokens: nullTokenizeEncoded(_grammar.initialLanguageId, null).tokens,
        endState: state ?? StateStackImpl.nullState,
      );
    }
    final ITokenizeLineResult2 result = _grammar.tokenizeLine2(line, state);
    return (tokens: result.tokens, endState: result.ruleStack);
  }

  /// The first line at or before [target] whose state is unknown.
  int _firstUnknownLineAtOrBefore(int target) {
    int line = target;
    while (line >= 1) {
      if (_lineStacks[line] != null) return line + 1;
      line--;
    }
    return 1;
  }

  /// Retokenizes forward from the first stale line, stopping at the first line whose
  /// new ending state matches the one it had before the edit.
  ///
  /// Stops no later than [target]: callers only need visibility up to the line they
  /// asked for, and pushing further would tokenize text nobody is looking at.
  void _retokenizeFromFirstStale(
    String Function(int line) lineText,
    int target,
  ) {
    int line = _staleFrom!;
    if (line < 1) line = 1;

    while (line <= target) {
      final String text = lineText(line);
      final StateStackImpl? prevStack = line > 1 ? _lineStacks[line - 1] : null;
      final StateStackImpl? previousEndState = _lineStacks[line];

      final ({List<int> tokens, StateStackImpl endState}) encoded =
          _tokenizeLineEncoded(text, prevStack);
      _lineStacks[line] = encoded.endState;
      _lineSpans[line] = _spansFromBinary(encoded.tokens, text.length);
      _retokenizedLineCount++;

      // The ending state is unchanged, so every later line still starts from the same
      // state and its cache is still valid.
      //
      // This is only sound when the *text* of later lines is unchanged too, which is
      // the caller's contract: [invalidateFrom] is called with the first changed line,
      // and an edit that changes line N's text marks N as that line.
      if (previousEndState != null &&
          encoded.endState.equals(previousEndState)) {
        _staleFrom = null;
        return;
      }
      line++;
    }

    // Reached the requested line without converging: lines below `line - 1` are
    // re-validated, the rest stay stale until asked for.
    _staleFrom = line <= _lineStacks.length ? line : null;
  }

  /// Discards cached data from [lineNumber] onward.
  ///
  /// Call after an edit. Everything below is invalid because tokenization is
  /// sequential; everything above is still valid because its ending state is
  /// unchanged by an edit *below* it… except that an edit on line N changes N's own
  /// text, so N is the first invalid line.
  void invalidateFrom(int lineNumber) {
    final int from = lineNumber < 1 ? 1 : lineNumber;
    if (from >= _lineStacks.length) return;
    // Mark rather than delete: the old states are the early-stop signal.
    final int? current = _staleFrom;
    _staleFrom = current == null || from < current ? from : current;
  }

  /// Discards everything.
  void invalidateAll() {
    _lineStacks
      ..clear()
      ..add(null);
    _lineSpans
      ..clear()
      ..add(null);
    _staleFrom = null;
  }

  /// Trims the cache to the first [lineCount] lines, e.g. after a deletion.
  void truncateTo(int lineCount) {
    final int keep = lineCount + 1;
    if (_lineStacks.length > keep) {
      _lineStacks.removeRange(keep, _lineStacks.length);
      _lineSpans.removeRange(keep, _lineSpans.length);
    }
    final int? from = _staleFrom;
    if (from != null && from >= keep) _staleFrom = null;
  }

  /// Converts the flat `[start, metadata, …]` list into spans, dropping the token
  /// that covers the synthetic trailing newline.
  List<SyntaxSpan> _spansFromBinary(List<int> tokens, int lineLength) {
    final List<SyntaxSpan> spans = <SyntaxSpan>[];
    for (int i = 0; i < tokens.length; i += 2) {
      final int start = tokens[i];
      final int metadata = tokens[i + 1];
      final int end = i + 2 < tokens.length ? tokens[i + 2] : lineLength;

      // The tokenizer appends a newline; its token starts at or past the line's end
      // and has no text to colour.
      if (start >= lineLength) continue;

      final int clampedEnd = end > lineLength ? lineLength : end;
      if (clampedEnd <= start) continue;

      final int colorId = EncodedTokenAttributes.getForeground(metadata);
      final int colour = _resolveColor(colorId);

      spans.add(
        SyntaxSpan(
          start: start,
          end: clampedEnd,
          foreground: colour,
          fontStyle: EncodedTokenAttributes.getFontStyle(metadata),
        ),
      );
    }

    // Merge adjacent spans that ended up with identical styling. The tokenizer emits
    // a boundary per scope change even when the resulting colour is the same, and
    // one `TextSpan` per visual run is cheaper to paint.
    if (spans.length < 2) return spans;
    final List<SyntaxSpan> merged = <SyntaxSpan>[spans.first];
    for (int i = 1; i < spans.length; i++) {
      final SyntaxSpan previous = merged.last;
      final SyntaxSpan current = spans[i];
      if (previous.end == current.start &&
          previous.foreground == current.foreground &&
          previous.background == current.background &&
          previous.fontStyle == current.fontStyle) {
        merged[merged.length - 1] = SyntaxSpan(
          start: previous.start,
          end: current.end,
          foreground: previous.foreground,
          background: previous.background,
          fontStyle: previous.fontStyle,
        );
      } else {
        merged.add(current);
      }
    }
    return merged;
  }

  /// The fallback foreground for tokens without a colour (id 0, out of the
  /// table's range, or a null table slot).
  ///
  /// While an override is active its `ColorId.DefaultForeground` entry (index
  /// 1, `encodedTokenAttributes.ts:31`) is the default foreground when present
  /// and parseable — upstream's `.mtk1` colour also comes from the override
  /// table (`standaloneThemeService.ts:407-410`). Otherwise the theme's default
  /// foreground passed to the constructor / [retheme] is used.
  int get _effectiveDefaultForeground {
    final List<String?>? override = _colorMapOverride;
    if (override != null && override.length > 1) {
      final String? hex = override[1];
      if (hex != null) {
        final int? parsed = _parseHexColor(hex);
        if (parsed != null) return parsed;
      }
    }
    return _defaultForeground;
  }

  /// 1:1: `colorMap[id]` — id 0 means "no colour", so the caller's default is used.
  int _resolveColor(int colorId) {
    final List<String?> table = colorMap;
    if (colorId <= 0 || colorId >= table.length) {
      return _effectiveDefaultForeground;
    }
    final String? hex = table[colorId];
    if (hex == null) return _effectiveDefaultForeground;
    return _parseHexColor(hex) ?? _effectiveDefaultForeground;
  }

  /// Parses a theme colour string (`#rgb`, `#rgba`, `#rrggbb`, `#rrggbbaa`) into
  /// premultiplied ARGB, the way painted tokens resolve their colour ids.
  ///
  /// Public alias of the parser [_resolveColor] uses, for callers that resolve
  /// `TokenizationRegistry.getColorMap()` entries themselves — e.g. the
  /// editor's rich-text clipboard context, which needs
  /// `colorMap[ColorId.DefaultForeground]` / `[ColorId.DefaultBackground]`
  /// (`viewModelImpl.ts:1103-1104,1144`). Returns null for an unsupported or
  /// malformed value (the caller falls back), never throws.
  static int? parseHexColor(String hex) => _parseHexColor(hex);

  /// Parses `#rgb`, `#rgba`, `#rrggbb`, `#rrggbbaa` into ARGB.
  ///
  /// The theme layer only accepts those four forms (see `isValidHexColor`), so this
  /// stays small. A malformed value returns null rather than throwing: a broken theme
  /// should degrade to the default colour, not break rendering.
  static int? _parseHexColor(String hex) {
    if (hex.isEmpty || hex.codeUnitAt(0) != 0x23 /* # */ ) return null;
    final String body = hex.substring(1);
    switch (body.length) {
      case 3: // #rgb
        final int r = _hexDigit(body, 0);
        final int g = _hexDigit(body, 1);
        final int b = _hexDigit(body, 2);
        if (r < 0 || g < 0 || b < 0) return null;
        return 0xFF000000 |
            (r << 20) |
            (r << 16) |
            (g << 12) |
            (g << 8) |
            (b << 4) |
            b;
      case 4: // #rgba
        final int r = _hexDigit(body, 0);
        final int g = _hexDigit(body, 1);
        final int b = _hexDigit(body, 2);
        final int a = _hexDigit(body, 3);
        if (r < 0 || g < 0 || b < 0 || a < 0) return null;
        return (a << 28) |
            (a << 24) |
            (r << 20) |
            (r << 16) |
            (g << 12) |
            (g << 8) |
            (b << 4) |
            b;
      case 6: // #rrggbb
        final int rgb = int.tryParse(body, radix: 16) ?? -1;
        return rgb < 0 ? null : 0xFF000000 | rgb;
      case 8: // #rrggbbaa
        // The alpha pair is the *last* two hex digits of the string but the *highest*
        // byte of ARGB. `int.parse` would put it in the low byte instead, which is
        // why the halves are swapped rather than copied.
        final int rgb = int.tryParse(body.substring(0, 6), radix: 16) ?? -1;
        final int a = int.tryParse(body.substring(6), radix: 16) ?? -1;
        if (rgb < 0 || a < 0) return null;
        return (a << 24) | rgb;
      default:
        return null;
    }
  }

  /// One hex digit's value, or -1.
  static int _hexDigit(String s, int index) {
    final int c = s.codeUnitAt(index);
    if (c >= 0x30 && c <= 0x39) return c - 0x30; // 0-9
    if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10; // a-f
    if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10; // A-F
    return -1;
  }
}

/// The encoded-metadata seam on the real [SyntaxHighlighter].
///
/// These members live in an extension (same library, so they can read the
/// highlighter's private state) rather than on the class: `SyntaxHighlighter`
/// is `implements`-ed by span-only test fakes that only need the render
/// contract, and the encoded stream is an observability seam for tests and
/// hosts, not part of what the renderer consumes.
extension SyntaxHighlighterEncodedTokens on SyntaxHighlighter {
  /// The compiled grammar the highlighter tokenizes with.
  ///
  /// Its `initialLanguageId` is the encoded language slot written into every
  /// token's metadata (and into [tokenizeLineEncoded]'s over-long-line
  /// fallback). [retheme] swaps it for the theme's recompiled grammar;
  /// `TextMateCodeTheme.setLanguage` swaps it on a language switch.
  Grammar get grammar => _grammar;

  /// Tokenizes one [line] exactly as [spansFor]/[spansForText] do and returns
  /// the encoded `[startIndex, metadata, ...]` stream and ending state.
  ///
  /// This is the port's counterpart of upstream
  /// `TokenizationSupportWithLineLimit.tokenizeEncoded`
  /// (`tokenizationSupportWithLineLimit.ts:36-43`): a line at or above
  /// [maxTokenizationLineLength] is not handed to the grammar; it gets
  /// `nullTokenizeEncoded(_grammar.initialLanguageId, null)` — one token at
  /// offset 0 whose metadata is `0x02008000 | encodedLanguageId` (`Other`,
  /// `FontStyle.None`, default foreground/background, and the 8-bit language
  /// slot) — while the incoming [state] is kept, so the next line resumes
  /// from the state before the skipped line (`StateStackImpl.nullState` for a
  /// first line). The language slot therefore follows the grammar's
  /// `initialLanguageId` (`encodeLanguageId(languageId)`; `0` for an unknown
  /// language, `1` for plaintext), including dynamic ids and embedded scope
  /// overrides. For a line under the limit this is `Grammar.tokenizeLine2`'s
  /// result.
  ///
  /// The raw TextMate stream keeps its trailing newline token; the renderer's
  /// span conversion drops it. Callers can read the language slot with
  /// `EncodedTokenAttributes.getLanguageId(tokens[1])`.
  ({List<int> tokens, StateStackImpl endState}) tokenizeLineEncoded(
    String line,
    StateStackImpl? state,
  ) => _tokenizeLineEncoded(line, state);
}
