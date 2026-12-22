// Minimap token colours follow the *custom* TextMate theme the code is painted
// with (MON-F-59 residual: "minimap custom tokenTheme").
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `browser/viewParts/minimap/minimap.ts:2358-2385`: every token glyph of a
//     line is painted with `colorTracker.getColor(tokens.getForeground(
//     tokenIndex))`; the token's foreground id is the one the active token
//     theme packed into the token metadata. There is no separate "minimap
//     theme": the minimap paints the same token ids the editor does.
//   * `common/viewModel/viewModelImpl.ts:933-940` / `viewModelLines.ts:768-771,
//     1243-1255`: `ViewLineData.tokens = lineTokens.inflate()`.
//   * `editor/standalone/browser/standaloneThemeService.ts:404,415`: the
//     tracker table is `override || theme.tokenTheme.getColorMap()`.
//
// Port specifics: `TokenizedToken` carries a textual `scope`/`type` instead of
// packed metadata, so `MinimapTokenColorResolver` derives the token theme's
// foreground id by matching that scope against a token theme. `EditorMinimap`
// only knew a `RawTheme? tokenTheme` (defaulting to the *global*
// `MonacoThemes.currentTheme.tokenTheme`), and `SemiCodeEditor` passed none —
// so for a custom `TextMateCodeTheme` the minimap matched scopes against the
// global `vs`/`vs-dark` rules while its tracker table was the custom theme's
// colour table. The custom theme's keyword id (`#FF00AA`, one of four table
// entries) therefore could not be recovered: the global theme's keyword id
// (14) does not index that table and the global hex is absent from it, so the
// keyword painted as DefaultForeground.
//
// `SemiCodeEditor` now passes the highlighter's compiled token theme through
// `EditorMinimap.tokenThemeProvider` / `tokenThemeColorMap`
// (`MinimapTokenColorResolver.forThemeProvider`); a highlighter-less editor
// keeps the global `MonacoThemes.currentTheme.tokenTheme` fallback.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/minimap_token_colors.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/minimap_tokens_color_tracker.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/textmate_code_theme.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart'
    show parseRawGrammar;

const String _grammarJson = r'''
{
  "scopeName": "source.minimap-custom-theme-test",
  "patterns": [
    {"match": "\\b(const|let|var)\\b", "name": "keyword.other.minimap-custom-theme-test"},
    {"match": "\"[^\"]*\"", "name": "string.quoted.double.minimap-custom-theme-test"}
  ]
}
''';

/// A custom theme whose keyword colour `#FF00AA` is its own table slot (id 3):
/// the global `vs` theme has its keyword `#0000FF` at id 14, so the two are
/// distinguishable only by using the *custom* token theme for scope matching.
TextMateCodeTheme _customTheme() => TextMateCodeTheme.fromGrammar(
  rawGrammar: parseRawGrammar(_grammarJson, 'minimap-custom-theme-test.json'),
  rawTheme: <String, Object?>{
    'settings': <Object?>[
      <String, Object?>{
        'settings': <String, Object?>{
          'foreground': '#111111',
          'background': '#ffffff',
        },
      },
      <String, Object?>{
        'scope': 'keyword',
        'settings': <String, Object?>{'foreground': '#FF00AA'},
      },
      <String, Object?>{
        'scope': 'string',
        'settings': <String, Object?>{'foreground': '#00AAFF'},
      },
    ],
  },
);

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 200, child: child),
    ),
  ),
);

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

MinimapPainter _widgetPainter(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(
              find.byKey(const ValueKey<String>('monaco-minimap')),
            )
            .painter!
        as MinimapPainter;

/// The minimap's 1×1 glyph pixels of line 1 (`y = 0`, x >= gutter 8), in draw
/// order. Since the editor's default is `renderCharacters: true`, the first
/// glyph pixel is column 0 pixel row 0 of `c` at (8, 0).
List<({Rect rect, Paint paint})> _paintMinimap(MinimapPainter painter) {
  final _RectRecorder recorder = _RectRecorder();
  painter.paint(recorder, const Size(84, 200));
  return recorder.rects
      .where(
        (({Rect rect, Paint paint}) r) =>
            r.rect.top == 0 &&
            r.rect.left >= 8 &&
            r.rect.width == 1 &&
            r.rect.height == 1,
      )
      .toList();
}

/// Expected upstream `renderChar` output for the first glyph pixel (column 0,
/// pixel row 0 of `c`): the ported atlas coverage blended over the tracker's
/// `DefaultBackground` at `painter.foregroundAlpha`.
int _firstGlyphArgb(MinimapPainter painter, Rgba8 tokenColor) {
  final MinimapTokensColorTracker? tracker = painter.tokensColorTracker;
  Rgba8 background = tracker != null
      ? tracker.getColor(ColorId.defaultBackground)
      : Rgba8.empty;
  if (background.isEmpty) {
    final int argb = painter.colors.background.toARGB32();
    background = Rgba8(
      (argb >> 16) & 0xFF,
      (argb >> 8) & 0xFF,
      argb & 0xFF,
      (argb >> 24) & 0xFF,
    );
  }
  final bool lighter = tracker != null && tracker.backgroundIsLight();
  final int coverage = MinimapCharRenderer.forScale(1)
      .coverageAt(0x63 /* c */, 0, 0, useLighterFont: lighter);
  return minimapGlyphPixel(
    background: background,
    tokenColor: tokenColor,
    coverage: coverage,
    foregroundAlpha: painter.foregroundAlpha,
    backgroundAlpha: 255,
  ).argb;
}

void main() {
  setUp(() {
    clearFontMeasurementCache();
    MonacoThemes.resetForTesting();
    MonacoThemeService.resetForTesting();
  });
  tearDown(() {
    MonacoThemeService.resetForTesting();
    MonacoThemes.resetForTesting();
    clearFontMeasurementCache();
  });

  testWidgets('a custom TextMateCodeTheme drives minimap scope matching and colours '
      '(not the global vs theme); a registry colour-map override recolours the '
      'same custom-theme token id', (WidgetTester tester) async {
    final TextMateCodeTheme tm = _customTheme();
    addTearDown(tm.dispose);
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);
    final MonacoEditorController controller = MonacoEditorController(
      text: 'const x = 1;',
      languageId: 'typescript',
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          monaco: monaco,
          theme: tm.semiTheme,
          highlighter: tm.highlighter,
        ),
      ),
    );
    await tester.pump();

    // The model tokenization is bound to the facade registry; tokenize line 1
    // so the minimap takes the per-token run path (`hasAccurateTokensForLine`).
    final TextModelTokenization tokenization = tester
        .state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor))
        .textModelForTest
        .tokenization;
    tokenization.getLineTokens(1);
    expect(tokenization.hasAccurateTokensForLine(1), isTrue);
    await tester.pump();

    // The registry mirrors the highlighter's custom-theme table, so tracker
    // ids are the custom theme's ids (keyword `#FF00AA` at a low id).
    expect(monaco.tokenizers.getColorMap(), tm.colorMap);
    expect(tm.colorMap.indexOf('#FF00AA'), greaterThan(1));

    final MinimapPainter painter = _widgetPainter(tester);
    expect(painter.tokenThemeProvider, isNotNull);
    expect(
      identical(painter.tokenThemeProvider, tm.highlighter.tokenThemeProvider),
      isTrue,
    );
    expect(painter.tokenThemeColorMap, tm.highlighter.themeColorMap);

    // The first glyph pixel is column 0 of the `const` keyword at (8, 0).
    // With the custom token theme it blends toward `#FF00AA`; the global `vs`
    // rules would have resolved the keyword id (14) outside this four-entry
    // table and painted DefaultForeground (`#111111`).
    final List<({Rect rect, Paint paint})> pixels = _paintMinimap(painter);
    expect(pixels, isNotEmpty);
    expect(pixels.first.rect, const Rect.fromLTWH(8, 0, 1, 1));
    expect(
      pixels.first.paint.color.toARGB32(),
      _firstGlyphArgb(painter, Rgba8.fromHexColor('#FF00AA')),
    );
    expect(
      pixels.first.paint.color.toARGB32(),
      isNot(_firstGlyphArgb(painter, Rgba8.fromHexColor('#111111'))),
    );

    // The same provider-fed resolver maps the keyword token to the custom
    // theme's own id, which indexes the tracker table directly.
    final MinimapTokensColorTracker tracker = painter.tokensColorTracker!;
    final MinimapTokenColorResolver resolver =
        MinimapTokenColorResolver.forTracker(
          tracker,
          tokenThemeProvider: painter.tokenThemeProvider,
          themeColorMap: painter.tokenThemeColorMap,
        );
    const TokenizedToken keyword = TokenizedToken(
      startIndex: 0,
      endIndex: 5,
      type: 'keyword',
      scope: 'keyword.ts',
    );
    final int keywordId = resolver.colorIdForToken(keyword);
    expect(keywordId, tm.colorMap.indexOf('#FF00AA'));
    expect(tracker.getColor(keywordId), Rgba8.fromHexColor('#FF00AA'));
    // Without the provider the resolver would match the *global* vs rules:
    // its keyword id (14) is outside the custom table and `#0000FF` is not in
    // it either, so the keyword would degrade to DefaultForeground.
    final MinimapTokenColorResolver globalOnly =
        MinimapTokenColorResolver.forTracker(tracker);
    expect(globalOnly.colorIdForToken(keyword), ColorId.defaultForeground);
    expect(
      tracker.getColor(globalOnly.colorIdForToken(keyword)),
      isNot(Rgba8.fromHexColor('#FF00AA')),
    );

    // A standalone-global colour-map override replaces the table at the same
    // custom-theme ids: the minimap still resolves through the custom theme
    // provider (id 3), while the tracker paints the override colour. The
    // override's DefaultBackground is dark, so the light-font scale becomes
    // the normal one.
    final List<String?> override = List<String?>.of(tm.colorMap);
    override[1] = '#0A0B0C';
    override[2] = '#101010';
    override[tm.colorMap.indexOf('#FF00AA')] = '#00CC00';
    monaco.languages.setColorMap(override);
    await tester.pump();
    // The registry change flushes the model token store; re-tokenize.
    tokenization.getLineTokens(1);
    await tester.pump();

    final MinimapPainter overridden = _widgetPainter(tester);
    expect(
      identical(overridden.tokenThemeProvider, painter.tokenThemeProvider),
      isTrue,
    );
    final List<({Rect rect, Paint paint})> overridePixels = _paintMinimap(
      overridden,
    );
    expect(overridePixels, isNotEmpty);
    expect(
      overridePixels.first.paint.color.toARGB32(),
      _firstGlyphArgb(overridden, Rgba8.fromHexColor('#00CC00')),
    );
    expect(
      overridePixels.first.paint.color.toARGB32(),
      isNot(_firstGlyphArgb(overridden, Rgba8.fromHexColor('#FF00AA'))),
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'a highlighter-less editor keeps the global token theme fallback, and the '
    'minimap follows a global theme switch',
    (WidgetTester tester) async {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'const x = 1;',
        languageId: 'typescript',
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, monaco: monaco)),
      );
      await tester.pump();

      final TextModelTokenization tokenization = tester
          .state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor))
          .textModelForTest
          .tokenization;
      tokenization.getLineTokens(1);
      await tester.pump();

      final MinimapPainter vs = _widgetPainter(tester);
      expect(vs.tokenThemeProvider, isNull);
      expect(vs.tokenThemeColorMap, isNull);
      expect(identical(vs.tokenTheme, MonacoThemes.vs.tokenTheme), isTrue);

      // `vs` keyword `#0000FF` (id 14) on its light `#fffffe` background.
      final List<({Rect rect, Paint paint})> vsPixels = _paintMinimap(vs);
      expect(vsPixels, isNotEmpty);
      expect(vsPixels.first.rect, const Rect.fromLTWH(8, 0, 1, 1));
      expect(
        vsPixels.first.paint.color.toARGB32(),
        _firstGlyphArgb(vs, Rgba8.fromHexColor('#0000FF')),
      );
      expect(
        vsPixels.first.paint.color.toARGB32(),
        isNot(_firstGlyphArgb(vs, Rgba8.fromHexColor('#569CD6'))),
      );

      // Switch the global theme: no custom highlighter/provider, so the
      // minimap keeps its `MonacoThemes.currentTheme.tokenTheme` fallback and
      // tracks `vs-dark` (`keyword` `#569CD6`, default background `#1E1E1E`).
      MonacoThemes.setTheme('vs-dark');
      await tester.pump();
      tokenization.getLineTokens(1);
      await tester.pump();

      final MinimapPainter dark = _widgetPainter(tester);
      expect(dark.tokenThemeProvider, isNull);
      expect(dark.tokenThemeColorMap, isNull);
      expect(
        identical(dark.tokenTheme, MonacoThemes.vsDark.tokenTheme),
        isTrue,
      );
      expect(dark.tokensColorTracker!.backgroundIsLight(), isFalse);
      final List<({Rect rect, Paint paint})> darkPixels = _paintMinimap(dark);
      expect(darkPixels, isNotEmpty);
      expect(darkPixels.first.rect, const Rect.fromLTWH(8, 0, 1, 1));
      expect(
        darkPixels.first.paint.color.toARGB32(),
        _firstGlyphArgb(dark, Rgba8.fromHexColor('#569CD6')),
      );
      expect(
        darkPixels.first.paint.color.toARGB32(),
        isNot(_firstGlyphArgb(dark, Rgba8.fromHexColor('#0000FF'))),
      );

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
