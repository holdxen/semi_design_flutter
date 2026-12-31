// Minimap per-token glyph colours and the `minimap.background` override
// (MON-F-59).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `browser/viewParts/minimap/minimap.ts:150-153,158-164` —
//       `MinimapOptions._getMinimapBackground(theme, defaultBackgroundColor)`:
//       the theme's `minimap.background` when set, else the tracker's
//       `ColorId.DefaultBackground`;
//   * `minimap.ts:1545-1550` (`_applyLayout`) — the DOM node background is
//       painted only when the resolved colour is opaque (`background.a === 255`);
//       a translucent `minimap.background` is left translucent so the code
//       underneath shows through;
//   * `minimap.ts:2178` — `useLighterFont = tokensColorTracker.backgroundIsLight()`;
//   * `minimap.ts:2332-2395` (`InnerMinimap._renderLine`) — every token of
//       `ViewLineData.tokens` is painted with
//       `colorTracker.getColor(tokens.getForeground(tokenIndex))`; spaces and
//       tabs only advance `dx`, and the line stops at the minimap edge;
//   * `minimap.ts:2011-2012` — the section-header fill is the resolved
//       minimap background at 70% alpha;
//   * `browser/viewParts/minimap/minimapCharRenderer.ts:22-24,50` — the
//       light-background ("lighter font") glyph bitmap softens by `50/60`
//       instead of `12/15`;
//   * `common/viewModel/viewModelImpl.ts:933-940` -> `viewModelLines.ts:768-771,
//       1243-1255` — `ViewLineData.tokens = lineTokens.inflate()` from
//       `model.tokenization.getLineTokens(lineNumber)`.
//
// Port adaptation: the minimap has no glyph atlas, so a token is one solid run
// at the port's existing bar opacity (`0.38`), coloured by
// `MinimapTokensColorTracker.getColor(colorId)`. The colour id comes from
// `MinimapTokenColorResolver` (scope -> token-theme foreground id -> tracker
// table slot), because the port's `TokenizedToken` has no packed foreground id.
// The tracker table is the registry colour map (theme table or override); ids
// stay the same under an override, so the lookup follows the override. Runs only
// cover tokens for lines whose model token store entry is accurate; everything
// else keeps the pre-existing `colors.foreground` bar.

import 'package:flutter/material.dart' hide Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/background_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/minimap_token_colors.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/minimap_tokens_color_tracker.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/section_headers.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization.dart';
import 'package:semi_design_flutter/src/monaco/languages/script_tokenizer.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart'
    show RawTheme, Theme;

/// Upstream `MinimapCharRenderer.blockRenderChar` output for one BLOCKS cell
/// of either strip (`minimapCharRenderer.ts:103,115`): `c = 0.5 *
/// (foregroundAlpha / 255)`, `cell = background + (tokenColor - background)
/// * c`, written at `max(foregroundAlpha, backgroundAlpha)`. The channels
/// round like upstream's `Uint8ClampedArray` (ties to even), and neither
/// `useLighterFont` nor the token's own alpha takes part (the blocks
/// renderer reads `color.r/g/b` only).
///
/// [bgRgb] is the resolved minimap background: the tracker's
/// `DefaultBackground` when the theme sets no `minimap.background`
/// (`minimap.ts:158-164` + `:2187-2193`) — `#fffffe` for vs, `#1e1e1e`
/// for vs-dark.
int _blockArgb(
  int tokenRgb, {
  int bgRgb = 0xFFFFFE,
  int foregroundAlpha = 255,
  int backgroundAlpha = 255,
}) {
  final double c = 0.5 * (foregroundAlpha / 255);
  int channel(int token, int bg) {
    final double v = bg + (token - bg) * c;
    if (v <= 0) return 0;
    if (v >= 255) return 255;
    final int floorV = v.floor();
    final double diff = v - floorV;
    if (diff < 0.5) return floorV;
    if (diff > 0.5) return floorV + 1;
    return floorV.isEven ? floorV : floorV + 1;
  }

  final int alpha = foregroundAlpha > backgroundAlpha
      ? foregroundAlpha
      : backgroundAlpha;
  return (alpha << 24) |
      (channel((tokenRgb >> 16) & 0xFF, (bgRgb >> 16) & 0xFF) << 16) |
      (channel((tokenRgb >> 8) & 0xFF, (bgRgb >> 8) & 0xFF) << 8) |
      channel(tokenRgb & 0xFF, bgRgb & 0xFF);
}

int _bgRgbOf(Color color) => color.toARGB32() & 0xFFFFFF;

class _RectRecorder implements Canvas {
  final List<({Rect rect, Paint paint})> rects = <({Rect rect, Paint paint})>[];

  @override
  void drawRect(Rect rect, Paint paint) =>
      rects.add((rect: rect, paint: paint));

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The solid line/token runs of row [top]: everything that is not the full
/// canvas background (x = 0), the slider (x = 0) or a section-header fill
/// (x = 0).
List<({Rect rect, Paint paint})> _runsAt(_RectRecorder recorder, double top) =>
    recorder.rects
        .where(
          (({Rect rect, Paint paint}) r) =>
              r.rect.top == top && r.rect.left >= 2 && r.rect.height != 13.5,
        )
        .toList();

class _TokenFixture {
  _TokenFixture(
    String text, {
    RawTheme? tokenTheme,
    List<String?>? colorMap,
    bool installSupport = true,
    int tokenizeThroughLine = 0,
    bool light = true,
    int wrapAt = 0,
  }) {
    document = Document.create(text);
    model = TextModel.wrap(document, languageId: 'typescript');
    if (installSupport) {
      model.setTokensProvider(const TypeScriptTokenizer());
    }
    viewModel = ViewModel(model);
    if (wrapAt > 0) viewModel.setWrapColumn(wrapAt);
    registry = LanguageTokenizationRegistry();
    final RawTheme theme =
        tokenTheme ??
        (light ? MonacoThemes.vs.tokenTheme : MonacoThemes.vsDark.tokenTheme);
    registry.setColorMap(
      colorMap ?? Theme.createFromRawTheme(theme).getColorMap(),
    );
    tracker = MinimapTokensColorTracker(registry);
    if (tokenizeThroughLine > 0) {
      model.getLineTokens(tokenizeThroughLine);
    }
  }

  late final Document document;
  late final TextModel model;
  late final ViewModel viewModel;
  late final LanguageTokenizationRegistry registry;
  late final MinimapTokensColorTracker tracker;

  void dispose() {
    tracker.dispose();
    viewModel.dispose();
    model.dispose();
    document.dispose();
  }
}

MinimapPainter _painter(
  _TokenFixture fixture, {
  EditorLayerColors? colors,
  MinimapTokensColorTracker? tracker,
  bool withTracker = true,
  bool withViewModel = true,
  RawTheme? tokenTheme,
  List<SectionHeader> sectionHeaders = const <SectionHeader>[],
  double lineHeight = 20,
  bool renderCharacters = false,
  MinimapSize size = MinimapSize.proportional,
}) => MinimapPainter(
  document: fixture.document,
  colors: colors ?? SemiCodeTheme.vs.colors,
  width: 84,
  height: 200,
  size: size,
  versionId: fixture.document.getVersionId(),
  scrollTop: 0,
  maxScrollTop: 0,
  contentHeight: 0,
  viewportHeight: 200,
  lineHeight: lineHeight,
  viewModel: withViewModel ? fixture.viewModel : null,
  sectionHeaders: sectionHeaders,
  tokensColorTracker: withTracker ? (tracker ?? fixture.tracker) : null,
  tokenTheme: tokenTheme,
  // This suite pins the port's pre-existing solid-run renderer (the
  // `renderCharacters: false` / Blocks path); `renderCharacters: true` glyph
  // rendering is covered by `minimap_character_rendering_test.dart`.
  renderCharacters: renderCharacters,
);

const EditorLayerColors _colorsWithOverride = EditorLayerColors(
  background: Color(0xFFFFFFFF),
  foreground: Color(0xFF000000),
  selection: Color(0xFF0000FF),
  currentLine: Color(0xFFEEEEEE),
  minimapBackground: Color(0xFF102030),
);

const EditorLayerColors _colorsWithTranslucentOverride = EditorLayerColors(
  background: Color(0xFFFFFFFF),
  foreground: Color(0xFF000000),
  selection: Color(0xFF0000FF),
  currentLine: Color(0xFFEEEEEE),
  minimapBackground: Color(0x80102030),
);

MinimapTokensColorTracker _tracker(List<String?>? colorMap) {
  final LanguageTokenizationRegistry registry = LanguageTokenizationRegistry()
    ..setColorMap(colorMap);
  final MinimapTokensColorTracker tracker = MinimapTokensColorTracker(registry);
  addTearDown(tracker.dispose);
  return tracker;
}

Color _colorOf(WidgetTester tester) => tester
    .widget<ColoredBox>(
      find.descendant(
        of: find.byType(EditorMinimap),
        matching: find.byType(ColoredBox),
      ),
    )
    .color;

MinimapPainter _widgetPainter(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(
              find.byKey(const ValueKey<String>('monaco-minimap')),
            )
            .painter!
        as MinimapPainter;

Future<void> _pumpMinimap(
  WidgetTester tester, {
  EditorLayerColors? colors,
  MinimapTokensColorTracker? tracker,
}) async {
  final Document document = Document.create('alpha\nbeta');
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(document.dispose);
  addTearDown(scroll.dispose);
  scroll.applyMetrics(
    contentWidth: 500,
    contentHeight: 2000,
    viewportWidth: 500,
    viewportHeight: 200,
  );
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 84,
          height: 200,
          child: EditorMinimap(
            document: document,
            scroll: scroll,
            colors: colors ?? SemiCodeTheme.vs.colors,
            tokensColorTracker: tracker,
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('MinimapTokenColorResolver', () {
    test('maps a token scope through the vs token theme to the tracker id', () {
      final Theme theme = Theme.createFromRawTheme(MonacoThemes.vs.tokenTheme);
      final List<String?> vsMap = theme.getColorMap();
      final MinimapTokensColorTracker tracker = MinimapTokensColorTracker(
        LanguageTokenizationRegistry()..setColorMap(vsMap),
      );
      addTearDown(tracker.dispose);
      final MinimapTokenColorResolver resolver = MinimapTokenColorResolver(
        theme: theme,
        colorMap: tracker.colorMap,
      );

      int idOf(String hex) => vsMap.indexOf(hex);
      int tokenId(String type, String scope) => resolver.colorIdForToken(
        TokenizedToken(startIndex: 0, endIndex: 1, type: type, scope: scope),
      );

      expect(tokenId('keyword', 'keyword.ts'), idOf('#0000FF'));
      expect(tokenId('string.key', 'string.key.json'), idOf('#A31515'));
      expect(tokenId('number', 'number.ts'), idOf('#098658'));
      expect(tokenId('comment', 'comment.ts'), idOf('#008000'));
      expect(tokenId('delimiter', 'delimiter.ts'), idOf('#000000'));
      expect(tokenId('type', 'type.identifier.ts'), idOf('#008080'));
      // Unscoped text resolves through the theme defaults (`match(null)`),
      // like the initial (empty) scope stack upstream; unknown scopes inherit
      // those defaults too.
      expect(tokenId('text', ''), idOf('#000000'));
      expect(tokenId('some.unknown', 'some.unknown.ts'), idOf('#000000'));
      // A token built with only `type` falls back to the type as scope.
      expect(tokenId('keyword', ''), idOf('#0000FF'));
      // Each resolved id points at the expected colour in the tracker table.
      expect(
        tracker.getColor(tokenId('keyword', 'keyword.ts')),
        Rgba8.fromHexColor('#0000FF'),
      );
    });

    test('uses the theme colour id when a differing table has that slot and '
        'falls back by hex / DefaultForeground when it does not', () {
      const RawTheme raw = <String, Object?>{
        'settings': <Object?>[
          <String, Object?>{
            'settings': <String, Object?>{'foreground': '#000000'},
          },
          <String, Object?>{
            'scope': 'keyword',
            'settings': <String, Object?>{'foreground': '#FF0000'},
          },
        ],
      };
      final Theme theme = Theme.createFromRawTheme(raw);
      final List<String?> map = <String?>[null, '#00FF00', '#FF0000'];
      final MinimapTokenColorResolver present = MinimapTokenColorResolver(
        theme: theme,
        colorMap: map,
      );
      final TokenizedToken keyword = const TokenizedToken(
        startIndex: 0,
        endIndex: 5,
        type: 'keyword',
        scope: 'keyword.ts',
      );
      // `#FF0000` sits at id 2 here, not at the theme's own id.
      expect(present.colorIdForToken(keyword), 2);
      expect(
        present.colorIdForToken(
          const TokenizedToken(startIndex: 0, endIndex: 1, type: 'text'),
        ),
        1,
      );

      final MinimapTokenColorResolver absent = MinimapTokenColorResolver(
        theme: theme,
        colorMap: <String?>[null, '#00FF00'],
      );
      expect(absent.colorIdForToken(keyword), ColorId.defaultForeground);
    });

    test('caches the parsed theme per RawTheme identity', () {
      expect(
        identical(
          MinimapTokenColorResolver.themeFor(MonacoThemes.vs.tokenTheme),
          MinimapTokenColorResolver.themeFor(MonacoThemes.vs.tokenTheme),
        ),
        isTrue,
      );
      expect(
        identical(
          MinimapTokenColorResolver.themeFor(MonacoThemes.vs.tokenTheme),
          MinimapTokenColorResolver.themeFor(MonacoThemes.vsDark.tokenTheme),
        ),
        isFalse,
      );
    });

    test('the tracker exposes its registry colour table', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..setColorMap(<String?>[null, '#FF0000', '#123456']);
      final MinimapTokensColorTracker tracker = MinimapTokensColorTracker(
        registry,
      );
      addTearDown(tracker.dispose);
      expect(tracker.colorMap, <String?>[null, '#FF0000', '#123456']);
      registry.setColorMap(null);
      expect(tracker.colorMap, isNull);
    });
  });

  group('MinimapPainter — per-token runs', () {
    test('paints each non-whitespace token as a run in the tracker colour '
        '(vs, light -> useLighterFont)', () {
      final _TokenFixture f = _TokenFixture(
        'const x = 1;\n// comment\nlet y = 2;',
        tokenizeThroughLine: 3,
      );
      addTearDown(f.dispose);
      expect(f.tracker.backgroundIsLight(), isTrue);

      final _RectRecorder recorder = _RectRecorder();
      _painter(f).paint(recorder, const Size(84, 200));

      // Resolved background = tracker DefaultBackground (`#fffffe`).
      expect(recorder.rects.first.rect, Offset.zero & const Size(84, 200));
      expect(recorder.rects.first.paint.color.toARGB32(), 0xFFFFFFFE);

      // Line 1 `const x = 1;`: `const` keyword, `x` identifier, `=` delimiter,
      // `1` number, `;` delimiter — the three space runs are invisible
      // upstream (`charCode === CharCode.Space` only advances `dx`).
      final List<({Rect rect, Paint paint})> line1 = _runsAt(recorder, 0);
      expect(line1.length, 5);

      expect(line1[0].rect.left, closeTo(8, 0.001));
      expect(line1[0].rect.width, closeTo(5 * 1, 0.001));
      expect(line1[0].rect.top, closeTo(0, 0.001));
      // Proportional BLOCKS rows: upstream's 2px block glyph
      // (`Constants.BASE_CHAR_HEIGHT * scale`, `minimapCharRenderer.ts:86-91`)
      // inside a 3px row (`editorOptions.ts:2890`), not the legacy
      // `rowHeight * 0.55` bar.
      expect(line1[0].rect.height, closeTo(2, 0.001));
      expect(line1[0].paint.color.toARGB32(), _blockArgb(0x0000FF));

      expect(line1[1].rect.left, closeTo(8 + 6 * 1, 0.001));
      expect(line1[1].rect.width, closeTo(1, 0.001));
      expect(line1[1].paint.color.toARGB32(), _blockArgb(0x000000));

      expect(line1[2].rect.left, closeTo(8 + 8 * 1, 0.001));
      expect(line1[2].paint.color.toARGB32(), _blockArgb(0x000000));

      expect(line1[3].rect.left, closeTo(8 + 10 * 1, 0.001));
      expect(line1[3].rect.width, closeTo(1, 0.001));
      expect(line1[3].paint.color.toARGB32(), _blockArgb(0x098658));

      expect(line1[4].rect.left, closeTo(8 + 11 * 1, 0.001));
      expect(line1[4].paint.color.toARGB32(), _blockArgb(0x000000));

      // Line 2 `// comment`: one whole-token run in the comment colour.
      final List<({Rect rect, Paint paint})> line2 = _runsAt(recorder, 3);
      expect(line2.length, 1);
      expect(line2.single.rect.left, closeTo(8, 0.001));
      expect(line2.single.rect.width, closeTo(10 * 1, 0.001));
      expect(
        line2.single.paint.color.toARGB32(),
        _blockArgb(0x008000),
      );

      // Line 3 `let y = 2;`: keyword + number on their own row.
      final List<({Rect rect, Paint paint})> line3 = _runsAt(recorder, 6);
      expect(line3.length, 5);
      expect(
        line3.first.paint.color.toARGB32(),
        _blockArgb(0x0000FF),
      );
      expect(line3.first.rect.width, closeTo(3 * 1, 0.001));
      expect(
        line3.where(
          (({Rect rect, Paint paint}) r) =>
              r.paint.color.toARGB32() == _blockArgb(0x098658) &&
              (r.rect.left - (8 + 8 * 1)).abs() < 0.001,
        ),
        isNotEmpty,
      );
    });

    test('block cells ignore backgroundIsLight — blockRenderChar has no '
        'useLighterFont (minimapCharRenderer.ts:86-127)', () {
      final _TokenFixture f0 = _TokenFixture(
        'const x = 1;',
        light: true,
        tokenizeThroughLine: 1,
      );
      addTearDown(f0.dispose);
      Color keywordColor(String text, {required bool light}) {
        final _TokenFixture f = _TokenFixture(
          text,
          light: light,
          tokenizeThroughLine: 1,
        );
        addTearDown(f.dispose);
        expect(f.tracker.backgroundIsLight(), light);
        final _RectRecorder recorder = _RectRecorder();
        _painter(
          f,
          tokenTheme: light
              ? MonacoThemes.vs.tokenTheme
              : MonacoThemes.vsDark.tokenTheme,
        ).paint(recorder, const Size(84, 200));
        return _runsAt(recorder, 0).first.paint.color;
      }

      final Color lightKeyword = keywordColor('const x = 1;', light: true);
      final Color darkKeyword = keywordColor('const x = 1;', light: false);

      // vs: keyword #0000FF on the light #fffffe background.
      expect(lightKeyword.toARGB32(), _blockArgb(0x0000FF));
      // vs-dark: keyword #569CD6 on the dark #1E1E1E background.
      expect(darkKeyword.toARGB32(), _blockArgb(0x569CD6, bgRgb: 0x1E1E1E));
      expect(darkKeyword.toARGB32(), isNot(lightKeyword.toARGB32()));

      // Both cells are opaque at the default `foregroundAlpha` (255): the
      // blocks renderer reads `color.r/g/b` only and never picks
      // `charDataLight`, so the lighter-font coverage ratio does NOT apply
      // here (`minimapCharRenderer.ts:100-115` takes no `useLighterFont`).
      expect(lightKeyword.a, 1.0);
      expect(darkKeyword.a, 1.0);
      expect(lightKeyword.a / darkKeyword.a, closeTo(1, 0.000001));

      // wave189: `fill`/`fit` renders through the SAME `blockRenderChar`
      // machinery, so the contained cell is opaque and the lighter-font
      // coverage ratio is gone from both strips (`blockRenderChar` takes no
      // `useLighterFont` — `minimapCharRenderer.ts:83-93`; the blend base is
      // `renderBackground` at `backgroundAlpha`, `minimap.ts:2189-2194,2203`).
      final MinimapPainter contained = _painter(
        f0,
        tokenTheme: MonacoThemes.vs.tokenTheme,
        size: MinimapSize.fill,
      );
      final _RectRecorder containedRecorder = _RectRecorder();
      contained.paint(containedRecorder, const Size(84, 200));
      // Contained `fill` for this 1-line fixture: `desiredRatio = (0 + 1 + 9)
      // / 200 = 0.05` → `minimapLineHeight = min(20, floor(1 / 0.05)) = 20`
      // and `minimapScale = min(2, floor(20 / 3)) = 2`
      // (`editorOptions.ts:2942,2959`), so the block box sits at
      // `innerLinePadding = floor((20 - 3 * 2) / 2) = 7`
      // (`minimap.ts:2185-2186`) and is `BASE_CHAR_HEIGHT * scale` = 4px tall
      // (`minimapCharRenderer.ts:94`).
      final List<({Rect rect, Paint paint})> containedRuns = _runsAt(
        containedRecorder,
        7,
      );
      expect(containedRuns, hasLength(5));
      expect(containedRuns.first.rect.left, closeTo(8, 0.001));
      expect(containedRuns.first.rect.width, closeTo(5 * 2, 0.001));
      expect(containedRuns.first.rect.height, closeTo(2 * 2, 0.001));
      final Color containedKeyword = containedRuns.first.paint.color;
      expect(containedKeyword.toARGB32(), _blockArgb(0x0000FF));
      expect(containedKeyword.a, 1.0);
      expect(containedKeyword.a, isNot(closeTo(0.38 * 25 / 24, 0.002)));
    });

    test('lines without accurate tokens keep the foreground bar; tokenized '
        'lines use token colours', () {
      final _TokenFixture f = _TokenFixture(
        'const x = 1;\nconst y = 2;',
        tokenizeThroughLine: 1,
      );
      addTearDown(f.dispose);
      expect(f.model.tokenization.hasAccurateTokensForLine(1), isTrue);
      expect(f.model.tokenization.hasAccurateTokensForLine(2), isFalse);

      final _RectRecorder recorder = _RectRecorder();
      _painter(f).paint(recorder, const Size(84, 200));

      // Line 1: token runs (keyword is blue).
      final List<({Rect rect, Paint paint})> line1 = _runsAt(recorder, 0);
      expect(line1.length, 5);
      expect(
        line1.first.paint.color.toARGB32(),
        _blockArgb(0x0000FF),
      );

      // Line 2: one unchanged foreground bar: x=8 (upstream
      // `MINIMAP_GUTTER_WIDTH`, `minimap.ts:2353`), width = 12 * 1, the
      // foreground blended into the resolved background.
      final List<({Rect rect, Paint paint})> line2 = _runsAt(recorder, 3);
      expect(line2.length, 1);
      expect(line2.single.rect.left, closeTo(8, 0.001));
      expect(line2.single.rect.width, closeTo(12 * 1, 0.001));
      expect(
        line2.single.paint.color.toARGB32(),
        _blockArgb(
          0x000000,
          bgRgb: _bgRgbOf(SemiCodeTheme.vs.colors.background),
        ),
      );
    });

    test(
      'without a tokenization support the bars stay foreground-coloured',
      () {
        final _TokenFixture f = _TokenFixture(
          'const x = 1;\nconst y = 2;',
          installSupport: false,
        );
        addTearDown(f.dispose);
        expect(f.model.tokenization.tokenizationSupport, isNull);

        final _RectRecorder recorder = _RectRecorder();
        _painter(f).paint(recorder, const Size(84, 200));

        for (final double top in <double>[0, 3]) {
          final List<({Rect rect, Paint paint})> runs = _runsAt(recorder, top);
          expect(runs.length, 1);
          expect(runs.single.rect.left, closeTo(8, 0.001));
          expect(runs.single.rect.width, closeTo(12 * 1, 0.001));
          expect(
            runs.single.paint.color.toARGB32(),
            _blockArgb(
          0x000000,
          bgRgb: _bgRgbOf(SemiCodeTheme.vs.colors.background),
        ),
          );
        }
      },
    );

    test('without a tracker the tokenized model still uses the foreground bar '
        'and no background rect', () {
      final _TokenFixture f = _TokenFixture(
        'const x = 1;',
        tokenizeThroughLine: 1,
      );
      addTearDown(f.dispose);
      final _RectRecorder recorder = _RectRecorder();
      _painter(f, withTracker: false).paint(recorder, const Size(84, 200));

      expect(
        recorder.rects.where(
          (({Rect rect, Paint paint}) r) => r.rect.left == 0,
        ),
        isEmpty,
      );
      expect(recorder.rects.length, 1);
      expect(recorder.rects.single.rect.left, closeTo(8, 0.001));
      expect(recorder.rects.single.rect.width, closeTo(12 * 1, 0.001));
      expect(
        recorder.rects.single.paint.color.toARGB32(),
        _blockArgb(
          0x000000,
          bgRgb: _bgRgbOf(SemiCodeTheme.vs.colors.background),
        ),
      );
    });

    test('a null tracker colour map falls back to the foreground bar', () {
      final _TokenFixture f = _TokenFixture(
        'const x = 1;',
        tokenizeThroughLine: 1,
      );
      addTearDown(f.dispose);
      f.registry.setColorMap(null);
      expect(f.tracker.colorMap, isNull);

      final _RectRecorder recorder = _RectRecorder();
      _painter(f).paint(recorder, const Size(84, 200));
      // Background falls back to colors.background (no tracker colour).
      expect(
        recorder.rects.first.paint.color.toARGB32(),
        SemiCodeTheme.vs.colors.background.toARGB32(),
      );
      final List<({Rect rect, Paint paint})> runs = _runsAt(recorder, 0);
      expect(runs.length, 1);
      expect(runs.single.rect.left, closeTo(8, 0.001));
      expect(
        runs.single.paint.color.toARGB32(),
        _blockArgb(
          0x000000,
          bgRgb: _bgRgbOf(SemiCodeTheme.vs.colors.background),
        ),
      );
    });

    test('wrapped view lines clip token runs to their model slice', () {
      final _TokenFixture f = _TokenFixture(
        'const x = 1;',
        tokenizeThroughLine: 1,
        wrapAt: 5,
      );
      addTearDown(f.dispose);
      expect(f.viewModel.getLineCount(), 3);
      expect(f.viewModel.getLine(1).content, 'const');
      expect(f.viewModel.getLine(2).content, ' x = ');
      expect(f.viewModel.getLine(3).content, '1;');

      final _RectRecorder recorder = _RectRecorder();
      _painter(f).paint(recorder, const Size(84, 200));

      // Row 1: `const` (model offsets 0..5).
      final List<({Rect rect, Paint paint})> row1 = _runsAt(recorder, 0);
      expect(row1.length, 1);
      expect(row1.single.rect.left, closeTo(8, 0.001));
      expect(row1.single.rect.width, closeTo(5 * 1, 0.001));
      expect(
        row1.single.paint.color.toARGB32(),
        _blockArgb(0x0000FF),
      );

      // Row 2: ` x = ` -> identifier at local 1..2, `=` at local 3..4; the
      // spaces are skipped; no keyword remainder bleeds past local 0.
      final List<({Rect rect, Paint paint})> row2 = _runsAt(recorder, 3);
      expect(row2.length, 2);
      expect(row2[0].rect.left, closeTo(8 + 1 * 1, 0.001));
      expect(row2[0].rect.width, closeTo(1, 0.001));
      expect(row2[0].paint.color.toARGB32(), _blockArgb(0x000000));
      expect(row2[1].rect.left, closeTo(8 + 3 * 1, 0.001));
      expect(row2[1].paint.color.toARGB32(), _blockArgb(0x000000));

      // Row 3: `1;` -> number at local 0..1, `;` at local 1..2.
      final List<({Rect rect, Paint paint})> row3 = _runsAt(recorder, 6);
      expect(row3.length, 2);
      expect(row3[0].rect.left, closeTo(8, 0.001));
      expect(row3[0].rect.width, closeTo(1, 0.001));
      expect(row3[0].paint.color.toARGB32(), _blockArgb(0x098658));
      expect(row3[1].rect.left, closeTo(8 + 1 * 1, 0.001));
      expect(row3[1].paint.color.toARGB32(), _blockArgb(0x000000));
    });

    test('a changedColorMap rebuild repaints token runs at the same colour ids '
        'and shouldRepaint sees it', () {
      const RawTheme customTheme = <String, Object?>{
        'settings': <Object?>[
          <String, Object?>{
            'settings': <String, Object?>{'foreground': '#000000'},
          },
          <String, Object?>{
            'scope': 'keyword',
            'settings': <String, Object?>{'foreground': '#FF0000'},
          },
        ],
      };
      final _TokenFixture f = _TokenFixture(
        'const x = 1;',
        tokenTheme: customTheme,
        colorMap: <String?>[null, '#000000', '#FFFFFF', '#FF0000'],
        tokenizeThroughLine: 1,
      );
      addTearDown(f.dispose);
      // The palette's own background is white, so the tracker reads light.
      expect(f.tracker.backgroundIsLight(), isTrue);

      final MinimapPainter before = _painter(f, tokenTheme: customTheme);
      final _RectRecorder first = _RectRecorder();
      before.paint(first, const Size(84, 200));
      expect(
        _runsAt(first, 0).first.paint.color.toARGB32(),
        _blockArgb(0xFF0000, bgRgb: 0xFFFFFF),
      );

      // Rebuild the table (the registry-level equivalent of an override). The
      // keyword's token-theme colour id is 3, and the rebuilt table is indexed
      // by the same ids, like upstream `TokenizationRegistry.setColorMap` +
      // `colorTracker.getColor(tokens.getForeground(tokenIndex))`
      // (`minimap.ts:2359-2360`): id 3 now paints #00FF00, and the default
      // foreground id 1 paints #0000FF.
      f.registry.setColorMap(<String?>[null, '#0000FF', '#FFFFFF', '#00FF00']);
      final MinimapPainter after = _painter(f, tokenTheme: customTheme);
      expect(after.shouldRepaint(before), isTrue);
      expect(after.tokensRevision, before.tokensRevision! + 1);

      final _RectRecorder second = _RectRecorder();
      after.paint(second, const Size(84, 200));
      final List<({Rect rect, Paint paint})> runs = _runsAt(second, 0);
      expect(
        runs.first.paint.color.toARGB32(),
        _blockArgb(0x00FF00, bgRgb: 0xFFFFFF),
      );
      // Default-coloured tokens (identifier/delimiter) also follow the table.
      expect(
        runs[1].paint.color.toARGB32(),
        _blockArgb(0x0000FF, bgRgb: 0xFFFFFF),
      );
    });
  });

  group('MinimapPainter — minimap.background override', () {
    test(
      'theme minimap.background wins over the tracker DefaultBackground',
      () {
        final _TokenFixture f = _TokenFixture('alpha\nbeta');
        addTearDown(f.dispose);
        f.registry.setColorMap(<String?>[null, '#FF0000', '#123456']);
        expect(f.tracker.getColor(ColorId.defaultBackground).argb, 0xFF123456);

        final _RectRecorder recorder = _RectRecorder();
        _painter(
          f,
          colors: _colorsWithOverride,
        ).paint(recorder, const Size(84, 200));
        expect(recorder.rects.first.rect, Offset.zero & const Size(84, 200));
        expect(recorder.rects.first.paint.color.toARGB32(), 0xFF102030);
      },
    );

    test('without a tracker the override still paints the background', () {
      final _TokenFixture f = _TokenFixture('alpha\nbeta');
      addTearDown(f.dispose);
      final _RectRecorder recorder = _RectRecorder();
      _painter(
        f,
        colors: _colorsWithOverride,
        withTracker: false,
      ).paint(recorder, const Size(84, 200));
      expect(recorder.rects.first.rect, Offset.zero & const Size(84, 200));
      expect(recorder.rects.first.paint.color.toARGB32(), 0xFF102030);
    });

    test('a translucent override keeps its alpha in the canvas fill', () {
      final _TokenFixture f = _TokenFixture('alpha\nbeta');
      addTearDown(f.dispose);
      f.registry.setColorMap(<String?>[null, '#FF0000', '#123456']);
      final _RectRecorder recorder = _RectRecorder();
      _painter(
        f,
        colors: _colorsWithTranslucentOverride,
      ).paint(recorder, const Size(84, 200));
      expect(recorder.rects.first.rect, Offset.zero & const Size(84, 200));
      expect(recorder.rects.first.paint.color.toARGB32(), 0x80102030);
    });

    test('section-header fill uses the resolved override background at 70% '
        'alpha (section header rendering unchanged)', () {
      final _TokenFixture f = _TokenFixture('alpha\nbeta');
      addTearDown(f.dispose);
      f.registry.setColorMap(<String?>[null, '#FF0000', '#123456']);
      final _RectRecorder recorder = _RectRecorder();
      _painter(
        f,
        colors: _colorsWithOverride,
        sectionHeaders: <SectionHeader>[
          SectionHeader(
            range: Range(1, 1, 1, 6),
            text: 'alpha',
            hasSeparatorLine: false,
            shouldBeInComments: false,
          ),
        ],
      ).paint(recorder, const Size(84, 200));

      // Upstream `minimap.ts:2011-2012`: `rgb(bg.r bg.g bg.b / .7)`.
      final List<({Rect rect, Paint paint})> fills = recorder.rects
          .where(
            (({Rect rect, Paint paint}) r) =>
                r.rect.left == 0 && r.rect.height == 9 * 1.5,
          )
          .toList();
      expect(fills.length, 1);
      expect(fills.single.rect.width, closeTo(84, 0.001));
      expect(fills.single.paint.color.toARGB32() & 0xFFFFFF, 0x102030);
      expect(fills.single.paint.color.a, closeTo(0.7, 0.01));
    });

    test('shouldRepaint notices an override change', () {
      final _TokenFixture f = _TokenFixture('alpha\nbeta');
      addTearDown(f.dispose);
      final MinimapPainter plain = _painter(f);
      final MinimapPainter overridden = _painter(
        f,
        colors: _colorsWithOverride,
      );
      expect(overridden.shouldRepaint(plain), isTrue);
      expect(plain.shouldRepaint(plain), isFalse);
    });
  });

  group('EditorMinimap widget — token-change notifications', () {
    testWidgets('a model token change rebuilds the minimap from the fallback '
        'bar to token-coloured runs', (WidgetTester tester) async {
      final Document document = Document.create('const x = 1;');
      final TextModel model = TextModel.wrap(
        document,
        languageId: 'typescript',
      );
      model.setTokensProvider(const TypeScriptTokenizer());
      final ViewModel viewModel = ViewModel(model);
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..setColorMap(
            Theme.createFromRawTheme(MonacoThemes.vs.tokenTheme).getColorMap(),
          );
      final MinimapTokensColorTracker tracker = MinimapTokensColorTracker(
        registry,
      );
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(() {
        tracker.dispose();
        scroll.dispose();
        viewModel.dispose();
        model.dispose();
        document.dispose();
      });
      scroll.applyMetrics(
        contentWidth: 500,
        contentHeight: 20,
        viewportWidth: 500,
        viewportHeight: 200,
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 84,
              height: 200,
              child: EditorMinimap(
                document: document,
                scroll: scroll,
                colors: SemiCodeTheme.vs.colors,
                viewModel: viewModel,
                tokensColorTracker: tracker,
                tokenTheme: MonacoThemes.vs.tokenTheme,
                // Pin the solid-run renderer for this bar -> token-runs test.
                renderCharacters: false,
              ),
            ),
          ),
        ),
      );

      // No token store entry yet -> the fallback foreground bar.
      final _RectRecorder before = _RectRecorder();
      _widgetPainter(tester).paint(before, const Size(84, 200));
      expect(before.rects.first.rect, Offset.zero & const Size(84, 200));
      expect(before.rects.first.paint.color.toARGB32(), 0xFFFFFFFE);
      final List<({Rect rect, Paint paint})> beforeRuns = _runsAt(before, 0);
      expect(beforeRuns.length, 1);
      expect(
        beforeRuns.single.paint.color.toARGB32(),
        _blockArgb(
          0x000000,
          bgRgb: _bgRgbOf(SemiCodeTheme.vs.colors.background),
        ),
      );

      // `setTokens` notifies the tokenization ChangeNotifier, which the
      // minimap listens to (upstream `Minimap.onTokensChanged`).
      model.getLineTokens(1);
      model.setTokensForTesting(1, model.getLineTokens(1).tokens);
      await tester.pump();

      final _RectRecorder after = _RectRecorder();
      _widgetPainter(tester).paint(after, const Size(84, 200));
      final List<({Rect rect, Paint paint})> afterRuns = _runsAt(after, 0);
      expect(afterRuns.length, 5);
      expect(
        afterRuns.first.paint.color.toARGB32(),
        _blockArgb(0x0000FF),
      );
    });
  });

  group('EditorMinimap widget — minimap.background override', () {
    testWidgets('an opaque override is the ColoredBox background and beats the '
        'tracker DefaultBackground', (WidgetTester tester) async {
      final MinimapTokensColorTracker tracker = _tracker(<String?>[
        null,
        '#FF0000',
        '#123456',
      ]);
      await _pumpMinimap(tester, tracker: tracker, colors: _colorsWithOverride);
      expect(_colorOf(tester), const Color(0xFF102030));
      expect(
        _widgetPainter(tester).colors.minimapBackground,
        const Color(0xFF102030),
      );
    });

    testWidgets('an opaque override with a null-map tracker still wins', (
      WidgetTester tester,
    ) async {
      final MinimapTokensColorTracker tracker = _tracker(null);
      await _pumpMinimap(tester, tracker: tracker, colors: _colorsWithOverride);
      expect(_colorOf(tester), const Color(0xFF102030));
    });

    testWidgets('without a tracker an opaque override is used', (
      WidgetTester tester,
    ) async {
      await _pumpMinimap(tester, colors: _colorsWithOverride);
      expect(_colorOf(tester), const Color(0xFF102030));
    });

    testWidgets('a translucent override is painted by the canvas, not by a '
        'double-blended ColoredBox', (WidgetTester tester) async {
      final MinimapTokensColorTracker tracker = _tracker(<String?>[
        null,
        '#FF0000',
        '#123456',
      ]);
      await _pumpMinimap(
        tester,
        tracker: tracker,
        colors: _colorsWithTranslucentOverride,
      );
      expect(
        find.descendant(
          of: find.byType(EditorMinimap),
          matching: find.byType(ColoredBox),
        ),
        findsNothing,
      );
      final _RectRecorder recorder = _RectRecorder();
      _widgetPainter(tester).paint(recorder, const Size(84, 200));
      expect(recorder.rects.first.rect, Offset.zero & const Size(84, 200));
      expect(recorder.rects.first.paint.color.toARGB32(), 0x80102030);
    });

    testWidgets('a theme override is picked up by the next widget build', (
      WidgetTester tester,
    ) async {
      final Document document = Document.create('alpha\nbeta');
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(document.dispose);
      addTearDown(scroll.dispose);
      scroll.applyMetrics(
        contentWidth: 500,
        contentHeight: 2000,
        viewportWidth: 500,
        viewportHeight: 200,
      );
      Widget build(EditorLayerColors colors) => Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 84,
            height: 200,
            child: EditorMinimap(
              document: document,
              scroll: scroll,
              colors: colors,
            ),
          ),
        ),
      );
      await tester.pumpWidget(build(SemiCodeTheme.vs.colors));
      expect(_colorOf(tester), SemiCodeTheme.vs.colors.background);
      await tester.pumpWidget(build(_colorsWithOverride));
      expect(_colorOf(tester), const Color(0xFF102030));
    });
  });
}
