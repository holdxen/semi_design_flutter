// wave189 (a) — CONTAINED (`fill`/`fit`) blocks rendering fidelity: the
// wave146 run stand-ins (cell width 1.1px `kMinimapCharWidth`, run opacity
// `kMinimapRunOpacity` 0.38 × lighter 25/24, bar height `rowHeight * 0.55`,
// x-inset 2px) are replaced by the upstream `MinimapCharRenderer
// .blockRenderChar` machinery that `fill`/`fit` SHARES with the proportional
// strip.
//
// Upstream reference (VS Code `bfbf12b35b9` = 1.148.0):
//   * `minimap.ts:2200-2214` — `renderLines` feeds EVERY size mode through
//     the same `InnerMinimap._renderLine`; `editor.minimap.size` only changes
//     the LAYOUT (`editorOptions.ts:2903-2972`), never the renderer, so the
//     contained cells/box/colour are the proportional ones;
//   * `minimap.ts:2353` — `let dx = MINIMAP_GUTTER_WIDTH` (8) for both
//     strips, and `:2362-2390` advances `dx` by `charWidth` per column while
//     spaces/tabs only advance it;
//   * `minimap.ts:2184-2186` — `baseCharHeight = (Text ? 2 : 3)`,
//     `renderMinimapLineHeight = baseCharHeight * fontScale`,
//     `innerLinePadding = floor((minimapLineHeight - renderMinimapLineHeight)
//     / 2)`; `:2185` `force1pxHeight = (minimapLineHeight === 1)`;
//     `:2203-2212` `dy` starts at `topPaddingLineCount * minimapLineHeight`
//     and advances by `minimapLineHeight` per row; `:2384` every cell is
//     drawn at `dy + innerLinePadding`;
//   * `minimapCharRenderer.ts:93-94` — `charWidth = BASE_CHAR_WIDTH *
//     scale`, `charHeight = BASE_CHAR_HEIGHT * scale`, `:95` `renderHeight =
//     force1pxHeight ? 1 : charHeight` (`minimapCharSheet.ts:15-16`);
//   * `minimapCharRenderer.ts:103,109-117` — `c = 0.5 * (foregroundAlpha /
//     255)`, `color* = background + (tokenColor - background) * c`,
//     `destAlpha = Math.max(foregroundAlpha, backgroundAlpha)`;
//     `blockRenderChar` takes no `useLighterFont` (`:83-92`) and reads
//     `color.r/g/b` only (`:105-111`), so neither the lighter-font 25/24
//     ratio nor the token's own alpha takes part;
//   * `minimap.ts:2189-2194,2203` — the blend base is `renderBackground`
//     (the resolved background over `DefaultBackground`) at `backgroundAlpha
//     = background.a`;
//   * `editorOptions.ts:2915-2924` — the contained `ratio > 1` branch pins
//     `minimapScale = 1` / `minimapLineHeight = 1` (the sampled 1px rows).

import 'package:flutter/material.dart' hide Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/minimap_tokens_color_tracker.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization.dart';
import 'package:semi_design_flutter/src/monaco/languages/script_tokenizer.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart'
    show RawTheme, Theme;

/// Independent transcription of `MinimapCharRenderer.blockRenderChar`
/// (`minimapCharRenderer.ts:93-94,103,109-117`) for one BLOCKS cell:
/// `c = 0.5 * (foregroundAlpha / 255)`, `cell = background + (tokenColor -
/// background) * c`, written at `max(foregroundAlpha, backgroundAlpha)`.
/// Channels round like upstream's `Uint8ClampedArray` (ties to even).
int _blockArgb(
  int tokenRgb, {
  required int bgRgb,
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

int _rgbOf(Rgba8 color) => (color.r << 16) | (color.g << 8) | color.b;

class _Recorder implements Canvas {
  final List<({Rect rect, Paint paint})> rects = <({Rect rect, Paint paint})>[];

  @override
  void drawRect(Rect rect, Paint paint) =>
      rects.add((rect: rect, paint: paint));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The solid runs of one row: everything drawn from upstream's
/// `MINIMAP_GUTTER_WIDTH` (8, `minimap.ts:2353`) on — never the canvas
/// background (x = 0), the slider (x = 0) or a section-header fill.
List<({Rect rect, Paint paint})> _runsAt(_Recorder recorder, double top) =>
    recorder.rects
        .where(
          (({Rect rect, Paint paint}) r) =>
              r.rect.top == top && r.rect.left >= 8 && r.rect.height != 13.5,
        )
        .toList();

class _Fixture {
  _Fixture(
    String text, {
    RawTheme? tokenTheme,
    List<String?>? colorMap,
    int tokenizeThroughLine = 0,
  }) {
    document = Document.create(text);
    model = TextModel.wrap(document, languageId: 'typescript');
    model.setTokensProvider(const TypeScriptTokenizer());
    viewModel = ViewModel(model);
    registry = LanguageTokenizationRegistry();
    final RawTheme theme = tokenTheme ?? MonacoThemes.vs.tokenTheme;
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
  _Fixture fixture, {
  MinimapSize size = MinimapSize.fill,
  double height = 200,
  double lineHeight = 20,
  bool scrollBeyondLastLine = true,
  bool withViewModel = true,
  RawTheme? tokenTheme,
}) => MinimapPainter(
  document: fixture.document,
  colors: SemiCodeTheme.vs.colors,
  width: 84,
  height: height,
  size: size,
  versionId: fixture.document.getVersionId(),
  scrollTop: 0,
  maxScrollTop: 0,
  contentHeight: 0,
  viewportHeight: 200,
  lineHeight: lineHeight,
  scrollBeyondLastLine: scrollBeyondLastLine,
  viewModel: withViewModel ? fixture.viewModel : null,
  tokensColorTracker: fixture.tracker,
  tokenTheme: tokenTheme,
  // This suite pins `renderCharacters: false` (RenderMinimap.Blocks).
  renderCharacters: false,
);

String _lines(int count) =>
    List<String>.generate(count, (int i) => 'line $i').join('\n');

void main() {
  group('contained (fill/fit) blocks rendering — minimap.ts:2184-2214,2353 '
      '+ minimapCharRenderer.ts:83-133', () {
    test(
      'fill draws BASE_CHAR_WIDTH * scale cells from MINIMAP_GUTTER_WIDTH',
      () {
        final _Fixture f = _Fixture('const x = 1;', tokenizeThroughLine: 1);
        addTearDown(f.dispose);
        final MinimapPainter painter = _painter(f, size: MinimapSize.fill);
        // Contained `fill` inputs for a 1-line document in a 200px box at
        // lineHeight 20 with `scrollBeyondLastLine` (`editorOptions.ts:
        // 2909-2972`): `extraLinesBeyondLastLine = floor(200/20) - 1 = 9`,
        // `desiredRatio = (0 + 1 + 9) / 200 = 0.05`,
        // `minimapLineHeight = min(20, floor(1 / 0.05)) = 20`,
        // `minimapScale = min(2, max(1, floor(20 / 3))) = 2`,
        // `ratio = 1 / 20 <= 1` so this is not the sampled branch.
        final MinimapLayoutInfo info = painter.layoutInfoFor(
          const Size(84, 200),
        );
        expect(info.minimapLineHeight, 20);
        expect(info.minimapScale, 2);
        expect(info.minimapIsSampling, isFalse);
        expect(info.topPaddingLineCount, 0);

        // `renderMinimapLineHeight = baseCharHeight(Blocks) * fontScale =
        // 3 * 2 = 6` and `innerLinePadding = floor((20 - 6) / 2) = 7`
        // (`minimap.ts:2185-2186`); the cell box is `BASE_CHAR_HEIGHT *
        // scale` = 4px tall at `dy + innerLinePadding` (`:2384`,
        // `minimapCharRenderer.ts:94`). The wave146 stand-in was an 11px
        // bar (20 * 0.55) at the row top, 1.1px cells and a 2px inset.
        const double cell = kMinimapBaseCharWidth * 2;
        final _Recorder recorder = _Recorder();
        painter.paint(recorder, const Size(84, 200));
        final List<({Rect rect, Paint paint})> runs = _runsAt(recorder, 7);
        expect(runs.length, 5);
        expect(runs[0].rect.left, closeTo(8, 1e-9));
        expect(runs[0].rect.width, closeTo(5 * cell, 1e-9));
        expect(runs[0].rect.height, closeTo(kMinimapLineHeight * 2, 1e-9));
        expect(runs[1].rect.left, closeTo(8 + 6 * cell, 1e-9));
        expect(runs[1].rect.width, closeTo(cell, 1e-9));
        expect(runs[2].rect.left, closeTo(8 + 8 * cell, 1e-9));
        expect(runs[3].rect.left, closeTo(8 + 10 * cell, 1e-9));
        expect(runs[4].rect.left, closeTo(8 + 11 * cell, 1e-9));
        // The wave146 stand-ins are gone, exactly.
        expect(runs[0].rect.width, isNot(closeTo(5 * 1.1, 1e-9)));
        expect(runs[0].rect.height, isNot(closeTo(20 * 0.55, 1e-9)));
      },
    );

    test(
      'fill cell colour is blockRenderChar\'s 0.5 blend — opaque, no '
      'useLighterFont, no run opacity (minimapCharRenderer.ts:103-117)',
      () {
        final _Fixture f = _Fixture('const x = 1;', tokenizeThroughLine: 1);
        addTearDown(f.dispose);
        final Rgba8 background = f.tracker.getColor(
          ColorId.defaultBackground,
        );
        final int bgRgb = _rgbOf(background);
        final _Recorder recorder = _Recorder();
        _painter(f, size: MinimapSize.fill).paint(
          recorder,
          const Size(84, 200),
        );
        final List<({Rect rect, Paint paint})> runs = _runsAt(recorder, 7);
        expect(runs.length, 5);
        // vs keyword #0000FF over the resolved DefaultBackground at
        // `c = 0.5 * (255 / 255)`, written at `max(255, 255)`.
        expect(
          runs[0].paint.color.toARGB32(),
          _blockArgb(0x0000FF, bgRgb: bgRgb),
        );
        expect(runs[0].paint.color.a, 1.0);
        // The wave146 translucent run (0.38 × the lighter-font 25/24 ratio)
        // is gone: `blockRenderChar` takes no `useLighterFont` and writes
        // `destAlpha = max(foregroundAlpha, backgroundAlpha)`.
        expect(
          runs[0].paint.color.a,
          isNot(closeTo(0.38 * 25 / 24, 0.002)),
        );
        // Default-coloured tokens follow the same blend.
        expect(
          runs[1].paint.color.toARGB32(),
          _blockArgb(0x000000, bgRgb: bgRgb),
        );
      },
    );

    test(
      'fill ignores the token colour alpha and never skips a transparent '
      'token (minimapCharRenderer.ts:105-111 reads r/g/b only)',
      () {
        // The base (non-keyword) foreground is fully transparent; upstream
        // still blends its r/g/b into the background and writes
        // `max(foregroundAlpha, backgroundAlpha)` — an opaque cell.
        final _Fixture f = _Fixture(
          'const x = 1;',
          tokenTheme: _customTheme,
          colorMap: <String?>[
            null,
            '#00000000',
            '#FFFFFF',
            '#FF0000',
          ],
          tokenizeThroughLine: 1,
        );
        addTearDown(f.dispose);
        expect(f.tracker.getColor(ColorId.defaultForeground).a, 0);
        final _Recorder recorder = _Recorder();
        _painter(f, size: MinimapSize.fill, tokenTheme: _customTheme).paint(
          recorder,
          const Size(84, 200),
        );
        final List<({Rect rect, Paint paint})> runs = _runsAt(recorder, 7);
        // Five tokens: `const`(keyword) `x` `=` `1` `;` — the wave146
        // `contained && color.a == 0` skip dropped four of them.
        expect(runs.length, 5);
        expect(
          runs[0].paint.color.toARGB32(),
          _blockArgb(0xFF0000, bgRgb: 0xFFFFFF),
        );
        expect(runs[0].paint.color.a, 1.0);
        expect(
          runs[1].paint.color.toARGB32(),
          _blockArgb(0x000000, bgRgb: 0xFFFFFF),
        );
        expect(runs[1].paint.color.a, 1.0);
      },
    );

    test(
      'fit that stays fit keeps a BASE_CHAR_HEIGHT * scale block at the row '
      'top (innerLinePadding 0)',
      () {
        // 10 lines of 20px in a 400px box: `desiredRatio = (0 + 10 + 19) /
        // 400 = 0.0725`, `ceil(29 * 3) = 87 <= 400` so `fit` stays fit at
        // `minimapLineHeight = baseCharHeight * scale = 3` and scale 1
        // (`editorOptions.ts:2932-2945,2969-2971`).
        final _Fixture f = _Fixture(
          'const x = 1;\n${_lines(9)}',
          tokenizeThroughLine: 1,
        );
        addTearDown(f.dispose);
        final MinimapPainter painter = _painter(
          f,
          size: MinimapSize.fit,
          height: 400,
        );
        final MinimapLayoutInfo info = painter.layoutInfoFor(
          const Size(84, 400),
        );
        expect(info.minimapHeightIsEditorHeight, isFalse);
        expect(info.minimapLineHeight, 3);
        expect(info.minimapScale, 1);
        // `renderMinimapLineHeight = 3 * 1 = 3` == the row, so
        // `innerLinePadding = 0` and the block is 2px at the row top.
        final _Recorder recorder = _Recorder();
        painter.paint(recorder, const Size(84, 400));
        final List<({Rect rect, Paint paint})> line1 = _runsAt(recorder, 0);
        expect(line1.length, 5);
        expect(line1[0].rect.left, closeTo(8, 1e-9));
        expect(line1[0].rect.width, closeTo(5, 1e-9));
        expect(line1[0].rect.height, closeTo(2, 1e-9));
        expect(
          line1[0].paint.color.toARGB32(),
          _blockArgb(0x0000FF, bgRgb: _rgbOf(
            f.tracker.getColor(ColorId.defaultBackground),
          )),
        );
        // Row 2 keeps the 3px pitch; its line is not tokenized yet, so it
        // falls back to the port-only foreground bar — also at x = 8.
        final List<({Rect rect, Paint paint})> line2 = _runsAt(recorder, 3);
        expect(line2.length, 1);
        expect(line2[0].rect.left, closeTo(8, 1e-9));
        expect(line2[0].rect.height, closeTo(2, 1e-9));
      },
    );

    test(
      'fit that becomes fill at 1px rows forces a 1px block '
      '(force1pxHeight, minimap.ts:2185)',
      () {
        // 120 lines of 20px in a 200px box without `scrollBeyondLastLine`:
        // `desiredRatio = 120 / 200 = 0.6` (ratio 0.6, not sampling), the
        // `fit` height `ceil(120 * 3) = 360 > 200` turns it into `fill` and
        // `minimapLineHeight = min(20, floor(1 / 0.6)) = 1`,
        // `minimapScale = min(2, max(1, floor(1 / 3))) = 1`
        // (`editorOptions.ts:2932-2963`).
        final _Fixture f = _Fixture(_lines(120), tokenizeThroughLine: 1);
        addTearDown(f.dispose);
        final MinimapPainter painter = _painter(
          f,
          size: MinimapSize.fit,
          scrollBeyondLastLine: false,
        );
        final MinimapLayoutInfo info = painter.layoutInfoFor(
          const Size(84, 200),
        );
        expect(info.minimapIsSampling, isFalse);
        expect(info.minimapLineHeight, 1);
        expect(info.minimapScale, 1);
        // `minimapLineHeight === 1` → `force1pxHeight` → `renderHeight = 1`
        // (`minimapCharRenderer.ts:95`), whatever `charHeight` is.
        final _Recorder recorder = _Recorder();
        painter.paint(recorder, const Size(84, 200));
        final List<({Rect rect, Paint paint})> line1 = _runsAt(recorder, 0);
        expect(line1, isNotEmpty);
        expect(line1[0].rect.left, closeTo(8, 1e-9));
        // Line 1 here is `line 0`: the identifier `line` is the first
        // (and widest) token run — 4 cells at `BASE_CHAR_WIDTH * scale` = 1.
        expect(line1[0].rect.height, closeTo(1, 1e-9));
        expect(line1[0].rect.width, closeTo(4, 1e-9));
        final List<({Rect rect, Paint paint})> line2 = _runsAt(recorder, 1);
        expect(line2.length, 1);
        expect(line2[0].rect.height, closeTo(1, 1e-9));
      },
    );

    test(
      'fill sampling paints one 1px block per sampled row at the row pitch',
      () {
        // 1000 lines of 20px in a 200px box: `desiredRatio = 1000 / 200 = 5`
        // > 1 → `minimapScale = 1`, `minimapLineHeight = 1`,
        // `minimapLineCount = 200` (`editorOptions.ts:2915-2924`).
        final _Fixture f = _Fixture(_lines(1000));
        addTearDown(f.dispose);
        final MinimapPainter painter = _painter(
          f,
          size: MinimapSize.fill,
          scrollBeyondLastLine: false,
        );
        final MinimapLayoutInfo info = painter.layoutInfoFor(
          const Size(84, 200),
        );
        expect(info.minimapIsSampling, isTrue);
        expect(info.minimapLineHeight, 1);
        expect(info.samplingLineCount, 200);
        final _Recorder recorder = _Recorder();
        painter.paint(recorder, const Size(84, 200));
        final List<({Rect rect, Paint paint})> bars = recorder.rects
            .where((({Rect rect, Paint paint}) r) => r.rect.left >= 8)
            .toList();
        expect(bars.length, 200);
        expect(bars.first.rect.top, closeTo(0, 1e-9));
        expect(bars.last.rect.top, closeTo(199, 1e-9));
        for (final ({Rect rect, Paint paint}) bar in bars) {
          expect(bar.rect.height, closeTo(1, 1e-9));
        }
      },
    );

    test(
      'the contained fallback foreground bar starts at MINIMAP_GUTTER_WIDTH '
      'with the upstream cell width',
      () {
        // No view model → no tokens → the port-only foreground bar
        // (upstream always has at least one token, so it always walks
        // `blockRenderChar`).
        // Its colour and cell width are upstream's on both strips now.
        final _Fixture f = _Fixture('const x = 1;');
        addTearDown(f.dispose);
        final Rgba8 background = f.tracker.getColor(
          ColorId.defaultBackground,
        );
        final _Recorder recorder = _Recorder();
        _painter(f, size: MinimapSize.fill, withViewModel: false).paint(
          recorder,
          const Size(84, 200),
        );
        final List<({Rect rect, Paint paint})> bars = _runsAt(recorder, 7);
        expect(bars.length, 1);
        expect(bars[0].rect.left, closeTo(8, 1e-9));
        // `content.length * BASE_CHAR_WIDTH * scale` = 12 * 2.
        expect(bars[0].rect.width, closeTo(12 * 2, 1e-9));
        expect(bars[0].rect.height, closeTo(2 * 2, 1e-9));
        expect(
          bars[0].paint.color.toARGB32(),
          _blockArgb(0x000000, bgRgb: _rgbOf(background)),
        );
        expect(bars[0].paint.color.a, 1.0);
      },
    );
  });
}

/// The token theme of `minimap_token_glyphs_test`'s changedColorMap test:
/// base foreground #000000 (resolved through the registry's colour table)
/// and `keyword` → #FF0000.
const RawTheme _customTheme = <String, Object?>{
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
