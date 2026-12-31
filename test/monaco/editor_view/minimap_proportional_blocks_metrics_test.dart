// wave188 (a) / wave189 (a)(b) — BLOCKS colour, cell metrics and x-inset:
// the port's run map vs upstream `MinimapCharRenderer.blockRenderChar`
// (`browser/viewParts/minimap/minimapCharRenderer.ts:83-127`).
//
// Upstream reference (VS Code `bfbf12b35b9` = 1.148.0):
//   * `minimapCharSheet.ts:15-16` — `BASE_CHAR_HEIGHT = 2`,
//     `BASE_CHAR_WIDTH = 1`;
//   * `minimapCharRenderer.ts:93-94` — every cell is
//     `charWidth = Constants.BASE_CHAR_WIDTH * this.scale` wide and
//     `charHeight = Constants.BASE_CHAR_HEIGHT * this.scale` tall;
//   * `minimapCharRenderer.ts:103` — `const c = 0.5 * (foregroundAlpha /
//     255)`, the ONLY coverage factor a block ever gets;
//   * `minimapCharRenderer.ts:113,117` — `colorR = backgroundR + deltaR *
//     c` per channel and `destAlpha = Math.max(foregroundAlpha,
//     backgroundAlpha)`; the renderer reads `color.r/g/b` only (`:105-111`),
//     so neither the token's own alpha nor `useLighterFont` (a
//     `renderChar`-only input, `:66`) takes part;
//   * `minimap.ts:2189-2194,2203` — the blend base is
//     `renderBackground = background over DefaultBackground` at
//     `backgroundAlpha = background.a`;
//   * `minimap.ts:2353-2395` — `InnerMinimap._renderLine` advances `dx` by
//     `charWidth` per column and calls `blockRenderChar` per non-blank cell;
//   * `minimapCharRenderer.ts:42,93` — the same `charWidth` the TEXT
//     renderer uses, i.e. one logical pixel per column at scale 1.
//
// The port's BLOCKS strip now takes all of that on BOTH strips (see
// `minimapBlockPixel` and `MinimapPainter.paint`): wave188 closed the
// proportional colour/cell metrics, wave189 closed `fill`/`fit` (the wave146
// `kMinimapRunOpacity` 0.38 / `kMinimapCharWidth` 1.1px / `rowHeight * 0.55`
// stand-ins) and moved the run inset from the port's 2px to upstream's
// `MINIMAP_GUTTER_WIDTH` = 8 (`minimap.ts:2353`).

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
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart' show Theme;

/// Independent transcription of `blockRenderChar`'s blend
/// (`minimapCharRenderer.ts:103,115`) used to derive the expected cells:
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

/// The vs theme's `DefaultBackground` (`#fffffe`) — the resolved minimap
/// background when the theme sets no `minimap.background`
/// (`minimap.ts:158-164`, `:2189-2194`).
const int _vsBackground = 0xFFFFFE;

class _Recorder implements Canvas {
  final List<({Rect rect, Paint paint})> rects = <({Rect rect, Paint paint})>[];

  @override
  void drawRect(Rect rect, Paint paint) =>
      rects.add((rect: rect, paint: paint));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Fixture {
  _Fixture(String text) {
    document = Document.create(text);
    model = TextModel.wrap(document, languageId: 'typescript');
    model.setTokensProvider(const TypeScriptTokenizer());
    viewModel = ViewModel(model);
    registry = LanguageTokenizationRegistry();
    registry.setColorMap(
      Theme.createFromRawTheme(MonacoThemes.vs.tokenTheme).getColorMap(),
    );
    tracker = MinimapTokensColorTracker(registry);
    // The pure store read the painter paints from.
    model.getLineTokens(1);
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
  _Fixture f, {
  int scale = 1,
  MinimapSize size = MinimapSize.proportional,
  int? foregroundAlphaTheme,
}) => MinimapPainter(
  document: f.document,
  colors: SemiCodeTheme.vs.colors,
  width: 84,
  height: 200,
  versionId: f.document.getVersionId(),
  scrollTop: 0,
  maxScrollTop: 0,
  contentHeight: 0,
  viewportHeight: 200,
  lineHeight: 20,
  viewModel: f.viewModel,
  tokensColorTracker: f.tracker,
  scale: scale,
  size: size,
  themeColors: foregroundAlphaTheme == null
      ? null
      : <String, int>{'minimap.foregroundOpacity': foregroundAlphaTheme},
  // This suite pins `renderCharacters: false` (RenderMinimap.Blocks).
  renderCharacters: false,
);

/// The solid runs of one row: everything drawn at `x >= 8` (upstream
/// `MINIMAP_GUTTER_WIDTH`) that is not the full-canvas background (x = 0).
List<({Rect rect, Paint paint})> _runsAt(_Recorder recorder, double top) =>
    recorder.rects
        .where(
          (({Rect rect, Paint paint}) r) =>
              r.rect.top == top && r.rect.left >= 8,
        )
        .toList();

void main() {
  group(
    'proportional blocks colour/cell metrics '
    '(minimapCharRenderer.ts:83-127)',
    () {
    test(
      'cells advance by Constants.BASE_CHAR_WIDTH * scale '
      '(minimapCharSheet.ts:16, minimapCharRenderer.ts:83)',
      () {
        // `const x = 1;` tokenizes into `const`(0..5) ` `(skip) `x`(6..7)
        // ` `(skip) `=`(8..9) ` `(skip) `1`(10..11) `;`(11..12): five runs
        // whose cells start at `MINIMAP_GUTTER_WIDTH + column * cellWidth`
        // (`minimap.ts:2353`: `let dx = MINIMAP_GUTTER_WIDTH`).
        final _Fixture f = _Fixture('const x = 1;');
        addTearDown(f.dispose);

        for (final int scale in <int>[1, 2, 3]) {
          final double cell = kMinimapBaseCharWidth * scale.toDouble();
          final _Recorder recorder = _Recorder();
          _painter(f, scale: scale).paint(recorder, const Size(84, 200));
          final List<({Rect rect, Paint paint})> runs = _runsAt(recorder, 0);
          expect(runs.length, 5, reason: 'scale $scale');
          expect(runs[0].rect.left, closeTo(8, 1e-9), reason: 'scale $scale');
          expect(
            runs[0].rect.width,
            closeTo(5 * cell, 1e-9),
            reason: 'scale $scale',
          );
          expect(
            runs[1].rect.left,
            closeTo(8 + 6 * cell, 1e-9),
            reason: 'scale $scale',
          );
          expect(
            runs[1].rect.width,
            closeTo(cell, 1e-9),
            reason: 'scale $scale',
          );
          expect(
            runs[3].rect.left,
            closeTo(8 + 10 * cell, 1e-9),
            reason: 'scale $scale',
          );
          expect(
            runs[3].rect.width,
            closeTo(cell, 1e-9),
            reason: 'scale $scale',
          );
          // The block glyph stays `BASE_CHAR_HEIGHT * scale` tall inside the
          // `baseCharHeight * scale` row (`minimapCharRenderer.ts:84-91`).
          expect(
            runs[0].rect.height,
            closeTo(kMinimapLineHeight * scale, 1e-9),
          );
        }
      },
    );

    test(
      'cell colour is background + (token - background) * 0.5 * '
      '(foregroundAlpha / 255) (minimapCharRenderer.ts:103,115)',
      () {
        final _Fixture f = _Fixture('const x = 1;');
        addTearDown(f.dispose);
        final _Recorder recorder = _Recorder();
        _painter(f).paint(recorder, const Size(84, 200));
        final List<({Rect rect, Paint paint})> runs = _runsAt(recorder, 0);

        // vs keyword #0000FF over #fffffe, foregroundAlpha 255, background
        // alpha 255: c = 0.5 → (255,255,254) + ((0,0,255)-(255,255,254))*0.5
        // = (127.5, 127.5, 254.5) → ties-to-even → (128, 128, 254).
        expect(runs[0].paint.color.toARGB32(), 0xFF8080FE);
        expect(
          runs[0].paint.color.toARGB32(),
          _blockArgb(0x0000FF, bgRgb: _vsBackground),
        );
        // Default-coloured tokens (identifier/delimiter) over the same base:
        // (127.5, 127.5, 127.0) → (128, 128, 127).
        expect(runs[1].paint.color.toARGB32(), 0xFF80807F);
        expect(
          runs[1].paint.color.toARGB32(),
          _blockArgb(0x000000, bgRgb: _vsBackground),
        );
        // The number cell keeps the tracker colour (`#098658` in vs).
        expect(
          runs[3].paint.color.toARGB32(),
          _blockArgb(0x098658, bgRgb: _vsBackground),
        );
        // Every cell is OPAQUE: `destAlpha = max(255, 255)` (`:117`).
        for (final ({Rect rect, Paint paint}) run in runs) {
          expect(run.paint.color.a, 1.0);
        }
      },
    );

    test(
      'foregroundAlpha feeds the blend factor, not the alpha '
      '(minimapCharRenderer.ts:103,115)',
      () {
        final _Fixture f = _Fixture('const x = 1;');
        addTearDown(f.dispose);
        final _Recorder recorder = _Recorder();
        _painter(
          f,
          foregroundAlphaTheme: 0x80000000, // 128
        ).paint(recorder, const Size(84, 200));
        final List<({Rect rect, Paint paint})> runs = _runsAt(recorder, 0);
        // c = 0.5 * 128/255 = 0.250980 → keyword (255,255,254) +
        // ((0,0,255)-(255,255,254)) * c = (191.0, 191.0, 254.25) →
        // (191, 191, 254) at alpha max(128, 255) = 255.
        expect(runs[0].paint.color.toARGB32(), 0xFFBFBFFE);
        expect(
          runs[0].paint.color.toARGB32(),
          _blockArgb(
            0x0000FF,
            bgRgb: _vsBackground,
            foregroundAlpha: 128,
          ),
        );
        expect(runs[0].paint.color.a, 1.0);
      },
    );

    test(
      'the fallback foreground bar uses the same blend and cell width',
      () {
        // No view model → no tokens → the port-only foreground bar, which
        // on the proportional strip now takes the upstream cell metrics too.
        final Document document = Document.create('const x = 1;');
        addTearDown(document.dispose);
        final MinimapPainter painter = MinimapPainter(
          document: document,
          colors: SemiCodeTheme.vs.colors,
          width: 84,
          height: 200,
          versionId: document.getVersionId(),
          scrollTop: 0,
          maxScrollTop: 0,
          contentHeight: 0,
          viewportHeight: 200,
          lineHeight: 20,
          renderCharacters: false,
        );
        final _Recorder recorder = _Recorder();
        painter.paint(recorder, const Size(84, 200));
        final List<({Rect rect, Paint paint})> bars = _runsAt(recorder, 0);
        expect(bars.length, 1);
        expect(bars.single.rect.left, closeTo(8, 1e-9));
        // `content.length * Constants.BASE_CHAR_WIDTH * scale`.
        expect(bars.single.rect.width, closeTo(12, 1e-9));
        // `colors.foreground` (#000000) blended into #fffffe at c = 0.5.
        expect(bars.single.paint.color.toARGB32(), 0xFF80807F);
        expect(
          bars.single.paint.color.toARGB32(),
          _blockArgb(0x000000, bgRgb: _vsBackground),
        );
      },
    );

    test('minimapBlockPixel mirrors blockRenderChar exactly', () {
      // `minimapCharRenderer.ts:103,115` worked through by hand:
      //   token #0000FF over #ffffff, fg 255 / bg 255 → c = 0.5 →
      //   (127.5, 127.5, 255) → ties-to-even → (128, 128, 255), alpha 255.
      expect(
        minimapBlockPixel(
          background: Rgba8(255, 255, 255, 255),
          tokenColor: Rgba8(0, 0, 255, 255),
          foregroundAlpha: 255,
          backgroundAlpha: 255,
        ).argb,
        0xFF8080FF,
      );
      //   token #FF0000 over #fffffe → (255, 127.5, 127.0) →
      //   (255, 128, 127).
      expect(
        minimapBlockPixel(
          background: Rgba8(255, 255, 254, 255),
          tokenColor: Rgba8(255, 0, 0, 255),
          foregroundAlpha: 255,
          backgroundAlpha: 255,
        ).argb,
        0xFFFF807F,
      );
      //   `destAlpha = Math.max(foregroundAlpha, backgroundAlpha)` — the
      //   token's own alpha (7 here) never enters, and a translucent
      //   background cannot lower the written alpha. c = 0.5 * 64/255 =
      //   0.125490 → (255,255,255) + ((0,0,0)-(255,255,255)) * c = 223 per
      //   channel → 0x80DFDFDF.
      expect(
        minimapBlockPixel(
          background: Rgba8(255, 255, 255, 128),
          tokenColor: Rgba8(0, 0, 0, 7),
          foregroundAlpha: 64,
          backgroundAlpha: 128,
        ).argb,
        0x80DFDFDF,
      );
    });

    test(
      'fill/fit takes the upstream blockRenderChar machinery '
      '(BASE_CHAR_WIDTH * scale cells at MINIMAP_GUTTER_WIDTH, '
      'dy + innerLinePadding box, 0.5 blend)',
      () {
        // wave189 (a): `fill`/`fit` renders through the SAME `_renderLine` +
        // `blockRenderChar` as the proportional strip (`minimap.ts:2200-2214,
        // 2331-2395` — `dx = MINIMAP_GUTTER_WIDTH`, `:2353`), so the wave146
        // run stand-ins (1.1px cells, 0.38 × 25/24 alpha, `rowHeight * 0.55`
        // bar) are gone from the contained path too.
        final _Fixture f = _Fixture('const x = 1;');
        addTearDown(f.dispose);
        // Contained `fill` layout for a 1-line document in a 200px box at
        // lineHeight 20 with `scrollBeyondLastLine` (`editorOptions.ts:
        // 2909-2972`): `extraLinesBeyondLastLine = floor(200/20) - 1 = 9`,
        // `desiredRatio = (0 + 1 + 9) / 200 = 0.05`,
        // `minimapLineHeight = min(20, floor(1 / 0.05)) = 20`,
        // `minimapScale = min(2, max(1, floor(20 / 3))) = 2`, no sampling
        // (`ratio = 1/20 <= 1`).
        final MinimapLayoutInfo info = _painter(
          f,
          size: MinimapSize.fill,
        ).layoutInfoFor(const Size(84, 200));
        expect(info.minimapLineHeight, 20);
        expect(info.minimapScale, 2);
        expect(info.minimapIsSampling, isFalse);
        // `renderMinimapLineHeight = baseCharHeight * fontScale = 3 * 2 = 6`
        // and `innerLinePadding = floor((20 - 6) / 2) = 7`
        // (`minimap.ts:2184-2186`); the block box is `BASE_CHAR_HEIGHT *
        // scale` = 4px tall at `dy + innerLinePadding` (`minimapCharRenderer
        // .ts:94`). The old stand-in was 11px (= 20 * 0.55) at the row top.
        const double cell = kMinimapBaseCharWidth * 2;
        final _Recorder recorder = _Recorder();
        _painter(
          f,
          size: MinimapSize.fill,
        ).paint(recorder, const Size(84, 200));
        final List<({Rect rect, Paint paint})> runs = _runsAt(recorder, 7);
        expect(runs.length, 5);
        expect(runs[0].rect.left, closeTo(8, 1e-9));
        expect(runs[0].rect.width, closeTo(5 * cell, 1e-9));
        expect(runs[0].rect.height, closeTo(2 * 2, 1e-9));
        expect(runs[1].rect.left, closeTo(8 + 6 * cell, 1e-9));
        expect(runs[1].rect.width, closeTo(cell, 1e-9));
        // The same blend as the proportional strip: keyword #0000FF over the
        // resolved #fffffe at `c = 0.5 * (255/255)`, written at
        // `max(255, 255)` (`minimapCharRenderer.ts:103,117`).
        expect(runs[0].paint.color.toARGB32(), 0xFF8080FE);
        expect(
          runs[0].paint.color.toARGB32(),
          _blockArgb(0x0000FF, bgRgb: _vsBackground),
        );
        expect(runs[0].paint.color.a, 1.0);
        expect(runs[1].paint.color.toARGB32(), 0xFF80807F);
      },
    );
  });
}
