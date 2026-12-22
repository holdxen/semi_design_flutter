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
import '../textmate/textmate.dart';

import 'package:flutter/foundation.dart' show Listenable;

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

  @override
  bool operator ==(Object other) =>
      other is SyntaxSpan &&
      other.start == start &&
      other.end == end &&
      other.foreground == foreground &&
      other.background == background &&
      other.fontStyle == fontStyle;

  @override
  int get hashCode =>
      Object.hash(start, end, foreground, background, fontStyle);

  @override
  String toString() =>
      'SyntaxSpan($start-$end, #${foreground.toRadixString(16)})';
}

/// Turns lines of text into [SyntaxSpan]s using a TextMate grammar.
///
/// One instance per open document. Not a `ChangeNotifier`: the viewport asks for the
/// spans of the lines it is about to build, which happens during `build` — notifying
/// from inside the tokenizer would schedule a rebuild while one is in progress.
/// Invalidation is explicit instead: [invalidateFrom] after an edit, and the caller
/// rebuilds.
class SyntaxHighlighter {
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
  int _defaultForeground;
  int _maxTokenizationLineLength;

  /// The token colour table the spans are resolved against, as set by the
  /// constructor or [retheme] — `Theme.getColorMap()` of the TextMate theme
  /// (`textmate/theme.dart`; upstream `TokenTheme.getColorMap()` is the same
  /// `Color[]` table that `standaloneThemeService.ts:404` /
  /// `textMateTokenizationFeatureImpl.ts:357` hand to
  /// `TokenizationRegistry.setColorMap`).
  ///
  /// The view mirrors this table into the `Monaco` tokenization registry
  /// (`SemiCodeEditor._syncHighlighterTokenColorMap`) so the registry's
  /// `getColorMap()` / `getDefaultBackground()` describe the table the code is
  /// actually painted with, including after a [retheme].
  List<String?> get colorMap => _colorMap;

  /// `editor.maxTokenizationLineLength` for the TextMate path.
  ///
  /// Upstream `TokenizationSupportWithLineLimit`
  /// (`tokenizationSupportWithLineLimit.ts:40`) returns
  /// `nullTokenizeEncoded(encodedLanguageId, state)` when
  /// `line.length >= maxTokenizationLineLength`: the line gets one default
  /// (`Other`, no font style) token covering it and the *incoming* rule stack
  /// is kept, so the next line resumes from the state before the skipped line.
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

  /// Bumped whenever the grammar, colour table or line limit represented by
  /// this highlighter changes (a [retheme] or a new [maxTokenizationLineLength]).
  ///
  /// The per-document cache is dropped by those operations itself; callers that
  /// cache the result of [spansForText] outside the highlighter compare this
  /// revision to know when their own cache is stale.
  int get themeRevision => _themeRevision;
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
  bool hasLine(int lineNumber) =>
      lineNumber >= 1 &&
      lineNumber < _lineSpans.length &&
      _lineSpans[lineNumber] != null &&
      !_isStale(lineNumber);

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
    final List<String> rawLines = text.split('\n');
    final List<List<SyntaxSpan>> result = <List<SyntaxSpan>>[];
    StateStackImpl? stack;
    for (final String rawLine in rawLines) {
      final String line = rawLine.endsWith('\r') && rawLine.isNotEmpty
          ? rawLine.substring(0, rawLine.length - 1)
          : rawLine;
      final StateStackImpl endStack;
      final List<int> binaryTokens;
      if (isTokenizationLineTooLong(line, _maxTokenizationLineLength)) {
        endStack = stack ?? StateStackImpl.nullState;
        binaryTokens = const <int>[0, 0];
      } else {
        final ITokenizeLineResult2 lineResult = _grammar.tokenizeLine2(
          line,
          stack,
        );
        endStack = lineResult.ruleStack;
        binaryTokens = lineResult.tokens;
      }
      result.add(_spansFromBinary(binaryTokens, line.length));
      _textTokenizedLineCount++;
      stack = endStack;
    }
    return result;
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

      final StateStackImpl endStack;
      final List<int> binaryTokens;
      if (isTokenizationLineTooLong(text, _maxTokenizationLineLength)) {
        // Upstream `TokenizationSupportWithLineLimit.tokenizeEncoded`:
        // `nullTokenizeEncoded(encodedLanguageId, state)` is one default-styled
        // token at offset 0 (`[0, 0]`: no language/type/font style, default
        // foreground/background) with the incoming state unchanged. For the
        // first line the incoming state is TextMate's `INITIAL`, which this
        // port spells `StateStackImpl.nullState` (the sentinel `Grammar`
        // recognizes as "start from the root rule").
        endStack = prevStack ?? StateStackImpl.nullState;
        binaryTokens = const <int>[0, 0];
      } else {
        final ITokenizeLineResult2 result = _grammar.tokenizeLine2(
          text,
          prevStack,
        );
        endStack = result.ruleStack;
        binaryTokens = result.tokens;
      }
      _lineStacks[line] = endStack;
      _lineSpans[line] = _spansFromBinary(binaryTokens, text.length);
      _retokenizedLineCount++;

      // The ending state is unchanged, so every later line still starts from the same
      // state and its cache is still valid.
      //
      // This is only sound when the *text* of later lines is unchanged too, which is
      // the caller's contract: [invalidateFrom] is called with the first changed line,
      // and an edit that changes line N's text marks N as that line.
      if (previousEndState != null &&
          endStack.equals(previousEndState)) {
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

  /// 1:1: `colorMap[id]` — id 0 means "no colour", so the caller's default is used.
  int _resolveColor(int colorId) {
    if (colorId <= 0 || colorId >= _colorMap.length) return _defaultForeground;
    final String? hex = _colorMap[colorId];
    if (hex == null) return _defaultForeground;
    return _parseHexColor(hex) ?? _defaultForeground;
  }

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
