// Minimap character rendering: glyph atlas, `renderCharacters`, `maxColumn`,
// `scale`, `useLighterFont`, `foregroundOpacity` (MON-F-59).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `browser/viewParts/minimap/minimapCharSheet.ts` — 96-code atlas
//     (ASCII 32..126 + unknown), base cell `1 x 2`;
//   * `browser/viewParts/minimap/minimapPreBaked.ts` — prebaked coverage
//     bitmaps at scales 1 (`1x2` per glyph) and 2 (`2x4` per glyph);
//   * `browser/viewParts/minimap/minimapCharRenderer.ts:22-24,50,68-100` —
//     `charDataNormal` softened `12/15`, `charDataLight` softened `50/60`;
//     `renderChar` blends `c = (coverage/255) * (foregroundAlpha/255)` of the
//     token colour over the background and writes
//     `alpha = max(foregroundAlpha, backgroundAlpha)`;
//   * `browser/viewParts/minimap/minimap.ts:166-171` —
//     `_getMinimapForegroundOpacity(theme)` = `round(255 * alpha)` of the
//     theme's `minimap.foregroundOpacity` colour (default `255`);
//   * `minimap.ts:2176-2214,2331-2395` — `_renderLines` / `_renderLine`:
//     `renderCharacters` selects `RenderMinimap.Text` (glyphs) vs `Blocks`;
//     `useLighterFont = tokensColorTracker.backgroundIsLight()`;
//     `maxDx = target.width - charWidth`; spaces/tabs advance `dx` only;
//     full-width characters render twice; `foregroundAlpha` scales the blend;
//   * `common/config/editorOptions.ts:3582-3597,3638-3654,3707-3709` — defaults
//     `renderCharacters: true`, `maxColumn: 120`, `scale: 1` (clamped 1..3);
//   * `platform/theme/common/colors/minimapColors.ts:45-47` —
//     `Color.fromHex('#000f')` is `#RGBA` with alpha nibble `f` duplicated to
//     `ff` → opaque (`foregroundAlpha == 255`).
//
// The expected pixel values below are computed from the upstream prebaked
// byte tables (see the `minimapCharRenderer` oracle in
// `test/monaco/theme/minimap_colors_test.dart` for the alpha/theme half).

import 'package:flutter/material.dart' hide Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/background_layer.dart';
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

/// Upstream `MinimapCharRenderer.blockRenderChar` output for one PROPORTIONAL
/// block cell (`minimapCharRenderer.ts:103,115`): `c = 0.5 *
/// (foregroundAlpha / 255)`, `cell = background + (tokenColor - background)
/// * c`, written at `max(foregroundAlpha, backgroundAlpha)`. Channels round
/// like upstream's `Uint8ClampedArray` (ties to even); neither `useLighterFont`
/// nor the token's own alpha takes part (the blocks renderer reads
/// `color.r/g/b` only, `:100-115`).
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

class _Recorder implements Canvas {
  final List<({Rect rect, Paint paint})> rects = <({Rect rect, Paint paint})>[];

  @override
  void drawRect(Rect rect, Paint paint) =>
      rects.add((rect: rect, paint: paint));

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The 1×1 glyph pixels (`renderCharacters: true`) at or below [minTop].
List<({Rect rect, Paint paint})> _glyphPixels(
  _Recorder recorder, {
  double minTop = 0,
}) => recorder.rects
    .where(
      (({Rect rect, Paint paint}) r) =>
          r.rect.width == 1 &&
          r.rect.height == 1 &&
          r.rect.left >= 8 &&
          r.rect.top >= minTop,
    )
    .toList();

({Rect rect, Paint paint})? _pixelAt(_Recorder recorder, double x, double y) {
  for (final ({Rect rect, Paint paint}) r in recorder.rects) {
    if (r.rect.left == x &&
        r.rect.top == y &&
        r.rect.width == 1 &&
        r.rect.height == 1) {
      return r;
    }
  }
  return null;
}

Color _colorAt(_Recorder recorder, double x, double y) {
  final ({Rect rect, Paint paint})? pixel = _pixelAt(recorder, x, y);
  expect(pixel, isNotNull, reason: 'no glyph pixel at ($x, $y)');
  return pixel!.paint.color;
}

/// The solid token runs / foreground bars of `renderCharacters: false`: what
/// is not the full canvas background (x = 0), the slider (x = 0) or a section
/// header fill (x = 0, height 13.5).
List<({Rect rect, Paint paint})> _runsAt(_Recorder recorder, double top) =>
    recorder.rects
        .where(
          (({Rect rect, Paint paint}) r) =>
              r.rect.top == top && r.rect.left >= 2 && r.rect.height != 13.5,
        )
        .toList();

class _Fixture {
  _Fixture(
    String text, {
    bool light = true,
    bool installSupport = true,
    int tokenizeThroughLine = 0,
  }) {
    document = Document.create(text);
    model = TextModel.wrap(document, languageId: 'typescript');
    if (installSupport) {
      model.setTokensProvider(const TypeScriptTokenizer());
    }
    viewModel = ViewModel(model);
    registry = LanguageTokenizationRegistry();
    rawTheme = light
        ? MonacoThemes.vs.tokenTheme
        : MonacoThemes.vsDark.tokenTheme;
    registry.setColorMap(Theme.createFromRawTheme(rawTheme).getColorMap());
    tracker = MinimapTokensColorTracker(registry);
    if (tokenizeThroughLine > 0) {
      model.getLineTokens(tokenizeThroughLine);
    }
  }

  late final Document document;
  late final TextModel model;
  late final ViewModel viewModel;
  late final LanguageTokenizationRegistry registry;
  late final RawTheme rawTheme;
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
  EditorLayerColors? colors,
  MinimapTokensColorTracker? tracker,
  bool withTracker = true,
  bool withViewModel = true,
  bool renderCharacters = true,
  int maxColumn = kMinimapMaxColumn,
  int scale = kMinimapDefaultScale,
  int tabSize = kMinimapDefaultTabSize,
  Map<String, int>? themeColors,
  RawTheme? tokenTheme,
}) => MinimapPainter(
  document: fixture.document,
  colors: colors ?? SemiCodeTheme.vs.colors,
  width: 84,
  height: 200,
  versionId: fixture.document.getVersionId(),
  scrollTop: 0,
  maxScrollTop: 0,
  contentHeight: 0,
  viewportHeight: 200,
  lineHeight: 20,
  viewModel: withViewModel ? fixture.viewModel : null,
  tokensColorTracker: withTracker ? (tracker ?? fixture.tracker) : null,
  tokenTheme: tokenTheme ?? fixture.rawTheme,
  renderCharacters: renderCharacters,
  maxColumn: maxColumn,
  scale: scale,
  tabSize: tabSize,
  themeColors: themeColors,
);

const EditorLayerColors _translucentColors = EditorLayerColors(
  background: Color(0xFFFFFFFF),
  foreground: Color(0xFF000000),
  selection: Color(0xFF0000FF),
  currentLine: Color(0xFFEEEEEE),
  minimapBackground: Color(0x80102030),
);

void main() {
  group('MinimapCharRenderer — upstream prebaked glyph atlas', () {
    test('scale 1: 96 glyphs, 1×2 cells, upstream soften 12/15 and 50/60', () {
      final MinimapCharRenderer renderer = MinimapCharRenderer.forScale(1);
      expect(renderer.scale, 1);
      expect(renderer.charWidth, 1);
      expect(renderer.charHeight, 2);
      expect(kMinimapCharCount, 96);
      expect(kMinimapCharStartCode, 32);
      expect(kMinimapCharEndCode, 126);

      // `c`: raw [94, 83] → normal [75, 66], light [78, 69]
      // (toUint8(v * ratio) = (v * ratio) | 0, truncating).
      expect(
        <int>[for (int y = 0; y < 2; y++) renderer.coverageAt(0x63, 0, y)],
        <int>[75, 66],
      );
      expect(
        <int>[
          for (int y = 0; y < 2; y++)
            renderer.coverageAt(0x63, 0, y, useLighterFont: true),
        ],
        <int>[78, 69],
      );

      // `!` (code 33, atlas index 1): raw [81, 29] → normal [64, 23],
      // light [67, 24].
      expect(
        <int>[renderer.coverageAt(0x21, 0, 0), renderer.coverageAt(0x21, 0, 1)],
        <int>[64, 23],
      );
      expect(
        <int>[
          renderer.coverageAt(0x21, 0, 0, useLighterFont: true),
          renderer.coverageAt(0x21, 0, 1, useLighterFont: true),
        ],
        <int>[67, 24],
      );

      // Space is the first atlas entry and stays fully transparent.
      expect(renderer.coverageAt(0x20, 0, 0), 0);
      expect(renderer.coverageAt(0x20, 0, 1), 0);
      // Out-of-cell reads are 0.
      expect(renderer.coverageAt(0x63, 1, 0), 0);
      expect(renderer.coverageAt(0x63, 0, 2), 0);
      expect(renderer.coverageAt(0x63, -1, 0), 0);

      // `getCharIndex`: ASCII 32..126 map to 0..94, unknown to 95 at scale 3.
      expect(renderer.charIndexFor(0x20), 0);
      expect(renderer.charIndexFor(0x7E), 94);
      expect(renderer.charIndexFor(0x41), 33);
      // For scales <= 2 an out-of-atlas code wraps modulo 96.
      expect(renderer.charIndexFor(0x4E2D /* 中 */), 13);
      expect(renderer.charIndexFor(65533), 29);
      expect(minimapCharIndex(65533, 3), 95);
      expect(minimapCharIndex(0x4E2D, 3), 95);
    });

    test('scale 2: prebaked 2×4 cells with upstream soften', () {
      final MinimapCharRenderer renderer = MinimapCharRenderer.forScale(2);
      expect(renderer.charWidth, 2);
      expect(renderer.charHeight, 4);
      // `c` raw [26,45,176,76,166,112,1,8].
      expect(
        <int>[
          for (int y = 0; y < 4; y++)
            for (int x = 0; x < 2; x++) renderer.coverageAt(0x63, x, y),
        ],
        <int>[20, 36, 140, 60, 132, 89, 0, 6],
      );
      expect(
        <int>[
          for (int y = 0; y < 4; y++)
            for (int x = 0; x < 2; x++)
              renderer.coverageAt(0x63, x, y, useLighterFont: true),
        ],
        <int>[21, 37, 146, 63, 138, 93, 0, 6],
      );
      // Scale 2 is a distinct prebaked bitmap, not a resample of scale 1:
      // `=` raw [0,0,175,157,123,110,0,0] → light [0,0,145,130,102,91,0,0].
      expect(
        <int>[
          for (int y = 0; y < 4; y++)
            for (int x = 0; x < 2; x++)
              renderer.coverageAt(0x3D, x, y, useLighterFont: true),
        ],
        <int>[0, 0, 145, 130, 102, 91, 0, 0],
      );
    });

    test('scale 3: 3×6 cells resampled from the prebaked scale-2 atlas', () {
      final MinimapCharRenderer renderer = MinimapCharRenderer.forScale(3);
      expect(renderer.charWidth, 3);
      expect(renderer.charHeight, 6);
      // Nearest-neighbour from 2×4: x → [0,0,1], y → [0,0,1,2,2,3].
      expect(
        <int>[
          for (int y = 0; y < 6; y++)
            for (int x = 0; x < 3; x++)
              renderer.coverageAt(0x63, x, y, useLighterFont: true),
        ],
        <int>[
          21,
          21,
          37,
          21,
          21,
          37,
          146,
          146,
          63,
          138,
          138,
          93,
          138,
          138,
          93,
          0,
          0,
          6,
        ],
      );
      expect(renderer.charIndexFor(0x4E2D /* 中 */), 95); // unknown
      expect(MinimapCharRenderer.forScale(9).scale, 3); // clamped 1..3
      expect(MinimapCharRenderer.forScale(0).scale, 1);
    });

    test('isFullWidthCharacter mirrors the upstream ranges', () {
      expect(minimapIsFullWidthCharacter(0x4E2D), isTrue); // 中
      expect(minimapIsFullWidthCharacter(0x2E80), isTrue);
      expect(minimapIsFullWidthCharacter(0xD7AF), isTrue);
      expect(minimapIsFullWidthCharacter(0xD7B0), isFalse);
      expect(minimapIsFullWidthCharacter(0xF900), isTrue);
      expect(minimapIsFullWidthCharacter(0xFF01), isTrue);
      expect(minimapIsFullWidthCharacter(0xFF5E), isTrue);
      expect(minimapIsFullWidthCharacter(0xFF61), isFalse);
      expect(minimapIsFullWidthCharacter(0xFFE0), isTrue);
      expect(minimapIsFullWidthCharacter(0xFFE6), isTrue);
      expect(minimapIsFullWidthCharacter(0xFFE7), isFalse);
      expect(minimapIsFullWidthCharacter(0x41), isFalse);
    });
  });

  group('minimapGlyphPixel — upstream renderChar pixel math', () {
    final Rgba8 lightBackground = Rgba8(255, 254, 254, 255);
    final Rgba8 blue = Rgba8(0, 0, 255, 255);

    test('blends the token colour by coverage * foregroundAlpha / 255', () {
      // `c` top pixel on the vs `#fffffe` background, keyword `#0000FF`:
      // light-atlas coverage 78 → 0xFFB1B0FE, bottom 69 → 0xFFBAB9FE.
      expect(
        minimapGlyphPixel(
          background: lightBackground,
          tokenColor: blue,
          coverage: 78,
          foregroundAlpha: 255,
          backgroundAlpha: 255,
        ).argb,
        0xFFB1B0FE,
      );
      expect(
        minimapGlyphPixel(
          background: lightBackground,
          tokenColor: blue,
          coverage: 69,
          foregroundAlpha: 255,
          backgroundAlpha: 255,
        ).argb,
        0xFFBAB9FE,
      );
      // foregroundOpacity alpha 128 / 15 scale the blend toward the background.
      expect(
        minimapGlyphPixel(
          background: lightBackground,
          tokenColor: blue,
          coverage: 78,
          foregroundAlpha: 128,
          backgroundAlpha: 255,
        ).argb,
        0xFFD8D7FE,
      );
      expect(
        minimapGlyphPixel(
          background: lightBackground,
          tokenColor: blue,
          coverage: 78,
          foregroundAlpha: 15,
          backgroundAlpha: 255,
        ).argb,
        0xFFFAF9FE,
      );
    });

    test('dark background uses the normal-atlas coverage; pixel alpha is '
        'max(foregroundAlpha, backgroundAlpha)', () {
      // vs-dark `#1E1E1E` background, keyword `#569CD6`, normal coverage 75
      // (light coverage 78 would give 0xFF2F4556).
      expect(
        minimapGlyphPixel(
          background: Rgba8(0x1E, 0x1E, 0x1E, 255),
          tokenColor: Rgba8(0x56, 0x9C, 0xD6, 255),
          coverage: 75,
          foregroundAlpha: 255,
          backgroundAlpha: 255,
        ).argb,
        0xFF2E4354,
      );
      expect(
        minimapGlyphPixel(
          background: Rgba8(0x1E, 0x1E, 0x1E, 255),
          tokenColor: Rgba8(0x56, 0x9C, 0xD6, 255),
          coverage: 78,
          foregroundAlpha: 255,
          backgroundAlpha: 255,
        ).argb,
        0xFF2F4556,
      );
      // destAlpha = max(foregroundAlpha, backgroundAlpha).
      expect(
        minimapGlyphPixel(
          background: lightBackground,
          tokenColor: blue,
          coverage: 78,
          foregroundAlpha: 64,
          backgroundAlpha: 128,
        ).argb,
        0x80EBEBFE,
      );
      expect(
        minimapGlyphPixel(
          background: lightBackground,
          tokenColor: blue,
          coverage: 78,
          foregroundAlpha: 255,
          backgroundAlpha: 128,
        ).argb,
        0xFFB1B0FE,
      );
    });

    test('a fully transparent coverage leaves the background untouched and '
        "ignores tokenColor's own alpha", () {
      final Rgba8 zero = minimapGlyphPixel(
        background: lightBackground,
        tokenColor: blue,
        coverage: 0,
        foregroundAlpha: 255,
        backgroundAlpha: 255,
      );
      expect(zero.argb, lightBackground.argb);
      // renderChar only reads color.r/g/b, so an alpha-0 token colour yields
      // the same pixel as the opaque one.
      final Rgba8 transparentBlue = Rgba8(0, 0, 255, 0);
      expect(
        minimapGlyphPixel(
          background: lightBackground,
          tokenColor: transparentBlue,
          coverage: 78,
          foregroundAlpha: 255,
          backgroundAlpha: 255,
        ).argb,
        0xFFB1B0FE,
      );
    });
  });

  group(
    'MinimapPainter — renderCharacters: true glyph rendering (default)',
    () {
      test('default painter paints the ported atlas at the gutter and token '
          'colours (vs, light → charDataLight)', () {
        final _Fixture f = _Fixture('const x = 1;', tokenizeThroughLine: 1);
        addTearDown(f.dispose);
        expect(f.tracker.backgroundIsLight(), isTrue);

        final _Recorder recorder = _Recorder();
        _painter(f).paint(recorder, const Size(84, 200));

        // Resolved background = tracker DefaultBackground (`#fffffe`).
        expect(recorder.rects.first.rect, Offset.zero & const Size(84, 200));
        expect(recorder.rects.first.paint.color.toARGB32(), 0xFFFFFFFE);

        // `const x = 1;` = 9 non-space characters, every one has two non-zero
        // light-atlas rows at scale 1 → 18 1×1 glyph pixels.
        final List<({Rect rect, Paint paint})> pixels = _glyphPixels(recorder);
        expect(pixels.length, 18);
        expect(
          pixels.every(
            (({Rect rect, Paint paint}) p) =>
                p.rect.top == 0 || p.rect.top == 1,
          ),
          isTrue,
        );

        // `c` at column 0 → x = gutter 8: coverage [78, 69] over `#fffffe`
        // with keyword `#0000FF`.
        expect(_colorAt(recorder, 8, 0).toARGB32(), 0xFFB1B1FE);
        expect(_colorAt(recorder, 8, 1).toARGB32(), 0xFFBABAFE);
        // `o` at column 1 → x = 9: light coverage [102, 85].
        expect(_colorAt(recorder, 9, 0).toARGB32(), 0xFF9999FE);
        // `=` at column 8 → x = 16: delimiter `#000000`, light coverage
        // [80, 56] → 0xFFAFAFAE (the blue-token blend would be 0xFFAFAFFE).
        expect(_colorAt(recorder, 16, 0).toARGB32(), 0xFFAFAFAE);
        // `;` at column 11 → x = 19 (light coverage [35, 52]).
        expect(_pixelAt(recorder, 19, 0), isNotNull);
        expect(_pixelAt(recorder, 19, 1), isNotNull);

        // Spaces (columns 5, 7, 9 → x 13, 15, 17) only advance `dx`: no glyph
        // pixel is drawn in those columns.
        for (final double x in <double>[13, 15, 17]) {
          expect(_pixelAt(recorder, x, 0), isNull);
          expect(_pixelAt(recorder, x, 1), isNull);
        }
      });

      test(
        'a second line starts at y = 2 (2px row pitch) and is painted in its '
        'own token colours',
        () {
          final _Fixture f = _Fixture(
            'const x = 1;\nconst y = 2;',
            tokenizeThroughLine: 2,
          );
          addTearDown(f.dispose);
          final _Recorder recorder = _Recorder();
          _painter(f).paint(recorder, const Size(84, 200));

          expect(_colorAt(recorder, 8, 0).toARGB32(), 0xFFB1B1FE);
          expect(_colorAt(recorder, 8, 2).toARGB32(), 0xFFB1B1FE);
          expect(_colorAt(recorder, 8, 3).toARGB32(), 0xFFBABAFE);
          // Nothing between the two glyph rows.
          expect(_pixelAt(recorder, 8, 1.5), isNull);
        },
      );

      test('lines whose tokens are not accurate yet render in the fallback '
          'foreground colour (light atlas), not token-coloured', () {
        final _Fixture f = _Fixture(
          'const x = 1;\nconst y = 2;',
          tokenizeThroughLine: 1,
        );
        addTearDown(f.dispose);
        expect(f.model.tokenization.hasAccurateTokensForLine(1), isTrue);
        expect(f.model.tokenization.hasAccurateTokensForLine(2), isFalse);

        final _Recorder recorder = _Recorder();
        _painter(f).paint(recorder, const Size(84, 200));

        // Line 1 is keyword blue.
        expect(_colorAt(recorder, 8, 0).toARGB32(), 0xFFB1B1FE);
        // Line 2 fallback: `colors.foreground` `#000000` at light coverage 78
        // over `#fffffe` → 0xFFB1B1B0 (not blue).
        expect(_colorAt(recorder, 8, 2).toARGB32(), 0xFFB1B1B0);
        expect(
          _colorAt(recorder, 8, 2).toARGB32(),
          isNot(_colorAt(recorder, 8, 0).toARGB32()),
        );
      });

      test('without a tracker the glyphs use colors.foreground with the normal '
          'atlas and no canvas background rect', () {
        final _Fixture f = _Fixture('const x = 1;', tokenizeThroughLine: 1);
        addTearDown(f.dispose);
        final _Recorder recorder = _Recorder();
        _painter(f, withTracker: false).paint(recorder, const Size(84, 200));

        // Without a tracker and without a minimap.background override the
        // pre-existing painter does not fill the background.
        expect(
          recorder.rects.where(
            (({Rect rect, Paint paint}) r) =>
                r.rect.left == 0 && r.rect.width >= 84,
          ),
          isEmpty,
        );
        final List<({Rect rect, Paint paint})> pixels = _glyphPixels(recorder);
        expect(pixels.length, 18);
        // useLighterFont is false without a tracker → normal coverage 75;
        // fallback foreground `#000000` over `#fffffe` → 0xFFB4B4B3.
        expect(_colorAt(recorder, 8, 0).toARGB32(), 0xFFB4B4B3);
      });

      test('useLighterFont follows backgroundIsLight: dark themes use '
          'charDataNormal', () {
        final _Fixture light = _Fixture('const x = 1;', tokenizeThroughLine: 1);
        final _Fixture dark = _Fixture(
          'const x = 1;',
          light: false,
          tokenizeThroughLine: 1,
        );
        addTearDown(light.dispose);
        addTearDown(dark.dispose);
        expect(light.tracker.backgroundIsLight(), isTrue);
        expect(dark.tracker.backgroundIsLight(), isFalse);

        final _Recorder lightRecorder = _Recorder();
        _painter(light).paint(lightRecorder, const Size(84, 200));
        final _Recorder darkRecorder = _Recorder();
        _painter(
          dark,
          colors: SemiCodeTheme.vsDark.colors,
        ).paint(darkRecorder, const Size(84, 200));

        // vs: light coverage 78 → 0xFFB1B1FE.
        expect(_colorAt(lightRecorder, 8, 0).toARGB32(), 0xFFB1B1FE);
        // vs-dark: keyword `#569CD6` over `#1E1E1E`, normal coverage 75 →
        // 0xFF2E4354 (the light-atlas 78 would be 0xFF2F4556).
        expect(darkRecorder.rects.first.paint.color.toARGB32(), 0xFF1E1E1E);
        expect(_colorAt(darkRecorder, 8, 0).toARGB32(), 0xFF2E4354);
        expect(_colorAt(darkRecorder, 8, 0).toARGB32(), isNot(0xFF2F4556));
      });

      test('renderCharacters: false keeps the port’s solid token runs (Blocks '
          'stand-in)', () {
        final _Fixture f = _Fixture('const x = 1;', tokenizeThroughLine: 1);
        addTearDown(f.dispose);
        final _Recorder recorder = _Recorder();
        _painter(
          f,
          renderCharacters: false,
        ).paint(recorder, const Size(84, 200));

        final List<({Rect rect, Paint paint})> runs = _runsAt(recorder, 0);
        expect(runs.length, 5);
        // wave189 (b): `dx` starts at `MINIMAP_GUTTER_WIDTH` (8),
        // `minimap.ts:2353`.
        expect(runs.first.rect.left, closeTo(8, 0.001));
        expect(runs.first.rect.width, closeTo(5, 0.001));
        // Proportional rows take upstream's block glyph box: the row is
        // `baseCharHeight * scale` = 3px (`editorOptions.ts:2890`) with the
        // `Constants.BASE_CHAR_HEIGHT * scale` = 2px block at its top
        // (`minimap.ts:2184-2186`, `minimapCharRenderer.ts:83-95`), not the
        // legacy `rowHeight * 0.55` bar.
        expect(runs.first.rect.height, closeTo(2, 0.001));
        // Upstream `blockRenderChar`: the cell is the token colour blended
        // `0.5 * (foregroundAlpha / 255)` into the resolved background
        // (`minimapCharRenderer.ts:103`) — opaque at the default 255, and
        // the lighter-font coverage (`50/60 : 12/15`) never applies.
        expect(runs.first.paint.color.toARGB32(), _blockArgb(0x0000FF));
        // No 1×1 glyph pixels in the blocks path.
        expect(_glyphPixels(recorder), isEmpty);
      });
    },
  );

  group('MinimapPainter — maxColumn / scale / tabs / full-width chars', () {
    test('maxColumn truncates the drawn glyph columns', () {
      final _Fixture f = _Fixture('const x = 1;', tokenizeThroughLine: 1);
      addTearDown(f.dispose);

      final _Recorder three = _Recorder();
      _painter(f, maxColumn: 3).paint(three, const Size(84, 200));
      // Only `c`, `o`, `n` (columns 0..2) are drawn: x 8, 9, 10.
      expect(_glyphPixels(three).map((p) => p.rect.left).toSet(), <double>{
        8,
        9,
        10,
      });
      expect(_pixelAt(three, 11, 0), isNull);

      final _Recorder one = _Recorder();
      _painter(f, maxColumn: 1).paint(one, const Size(84, 200));
      expect(_glyphPixels(one).map((p) => p.rect.left).toSet(), <double>{8});
    });

    test('the glyph edge stops at the rightmost column the canvas allows '
        '(76 columns in an 84px-wide minimap at scale 1)', () {
      final _Fixture f = _Fixture('a' * 100, installSupport: false);
      addTearDown(f.dispose);
      final _Recorder recorder = _Recorder();
      _painter(f, withViewModel: false).paint(recorder, const Size(84, 200));

      // `maxDx = min(84, 120 * 1 + 8) - 1 = 83` → glyphs at dx 8..83.
      final Set<double> columns = _glyphPixels(recorder)
          .map((p) => p.rect.left)
          .toSet();
      expect(columns.length, 76);
      expect(columns.reduce((a, b) => a < b ? a : b), 8);
      expect(columns.reduce((a, b) => a > b ? a : b), 83);
      expect(
        recorder.rects.where((p) => p.rect.left >= 84 && p.rect.height == 1),
        isEmpty,
      );
    });

    test('scale: 2 draws 2×4 glyph cells at a 2px column pitch and 4px row '
        'pitch', () {
      final _Fixture f = _Fixture(
        'const x = 1;\nlet y = 2;',
        tokenizeThroughLine: 2,
      );
      addTearDown(f.dispose);
      final _Recorder recorder = _Recorder();
      _painter(f, scale: 2).paint(recorder, const Size(84, 200));

      // `c` occupies x 8..9, y 0..3; light scale-2 coverage:
      // (0,0)=21, (1,0)=37, (0,1)=146, (1,1)=63, (0,2)=138, (1,2)=93,
      // (0,3)=0, (1,3)=6.
      expect(_colorAt(recorder, 8, 0).toARGB32(), 0xFFEAEAFE);
      expect(_colorAt(recorder, 9, 0).toARGB32(), 0xFFDADAFE);
      expect(_colorAt(recorder, 8, 1).toARGB32(), 0xFF6D6DFF);
      expect(_colorAt(recorder, 9, 1).toARGB32(), 0xFFC0C0FE);
      expect(_pixelAt(recorder, 8, 2), isNotNull);
      expect(_pixelAt(recorder, 8, 3), isNull); // coverage 0
      expect(_pixelAt(recorder, 9, 3), isNotNull); // coverage 6

      // Line 2 is at y = 4 (rowHeight = 2 * scale).
      expect(_pixelAt(recorder, 8, 4), isNotNull);
      expect(_pixelAt(recorder, 8, 3), isNull);

      // `x` is column 6 → x = 8 + 6 * 2 = 20..21.
      expect(_pixelAt(recorder, 20, 0), isNotNull);
      expect(_pixelAt(recorder, 21, 0), isNotNull);
      expect(_pixelAt(recorder, 19, 0), isNull);
    });

    test('MinimapVerticalMapping scales row height, scroll offset, hit '
        'testing and drag delta with fontScale', () {
      final MinimapVerticalMapping base = MinimapVerticalMapping.resolve(
        lineHeight: 20,
        scrollTop: 100,
        viewportHeight: 100,
        documentLineCount: 100,
      );
      final MinimapVerticalMapping scaled = MinimapVerticalMapping.resolve(
        lineHeight: 20,
        scrollTop: 100,
        viewportHeight: 100,
        documentLineCount: 100,
        fontScale: 2,
      );
      expect(base.rowHeight, 2);
      expect(base.scale, closeTo(0.1, 0.0000001));
      expect(base.yForViewLine(11), closeTo(10, 0.0000001));
      expect(scaled.rowHeight, 4);
      expect(scaled.scale, closeTo(0.2, 0.0000001));
      expect(scaled.scrollOffset, closeTo(20, 0.0000001));
      expect(scaled.yForViewLine(1), closeTo(-20, 0.0000001));
      expect(scaled.yForViewLine(6), closeTo(0, 0.0000001));
      expect(scaled.viewLineAtY(0), 6);
      expect(scaled.editorDeltaForMinimapDelta(4), closeTo(20, 0.0000001));
      expect(base.editorDeltaForMinimapDelta(2), closeTo(20, 0.0000001));
      // Upstream's validator clamps `minimap.scale` to 1..3.
      final MinimapVerticalMapping clamped = MinimapVerticalMapping.resolve(
        lineHeight: 20,
        scrollTop: 0,
        viewportHeight: 100,
        documentLineCount: 100,
        fontScale: 9,
      );
      expect(clamped.fontScale, 3);
      expect(clamped.rowHeight, 6);
    });

    test('dynamic mapping (custom heights / view zones) also honours '
        'fontScale', () {
      final Document document = Document.create('a\nb\nc');
      final TextModel model = TextModel.wrap(document);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
        document.dispose();
      });
      const EditorLineMetrics metrics = EditorLineMetrics(
        fontSize: 14,
        lineHeight: 20,
        charWidth: 8,
        letterSpacing: 0,
      );
      final MinimapVerticalMapping mapping = MinimapVerticalMapping.resolve(
        lineHeight: 20,
        scrollTop: 0,
        viewportHeight: 100,
        documentLineCount: 3,
        metrics: metrics,
        viewModel: viewModel,
        fontScale: 2,
      );
      expect(mapping.rowHeight, 4);
      expect(mapping.scale, closeTo(0.2, 0.0000001));
      expect(mapping.yForViewLine(2), closeTo(4, 0.0000001));
      expect(mapping.rowHeightForViewLine(1), closeTo(4, 0.0000001));
      expect(mapping.viewLineAtY(4), 2);
    });

    test('tabs advance tabSize - (charIndex + tabsCharDelta) % tabSize columns '
        'and draw nothing', () {
      final _Fixture f = _Fixture('\tx\tx', installSupport: false);
      addTearDown(f.dispose);

      final _Recorder tab4 = _Recorder();
      _painter(f, tabSize: 4).paint(tab4, const Size(84, 200));
      // Tab 0: 4 columns (8..11), `x` at 12; tab 1: 3 columns (13..15), `x`
      // at 16 — upstream `minimap.ts:2362-2367`.
      expect(_pixelAt(tab4, 12, 0), isNotNull);
      expect(_pixelAt(tab4, 16, 0), isNotNull);
      for (final double x in <double>[8, 9, 10, 11, 13, 14, 15, 17]) {
        expect(_pixelAt(tab4, x, 0), isNull);
      }

      final _Recorder tab2 = _Recorder();
      _painter(f, tabSize: 2).paint(tab2, const Size(84, 200));
      // Tab 0: 2 columns (8..9), `x` at 10; tab 1: `(2 + 1) % 2 = 1` → 1
      // column (11), `x` at 12.
      expect(_pixelAt(tab2, 10, 0), isNotNull);
      expect(_pixelAt(tab2, 12, 0), isNotNull);
      expect(_pixelAt(tab2, 8, 0), isNull);
      expect(_pixelAt(tab2, 11, 0), isNull);
    });

    test('a full-width character renders twice (two cells), followed by the '
        'next character', () {
      final _Fixture f = _Fixture('中a', installSupport: false);
      addTearDown(f.dispose);
      final _Recorder recorder = _Recorder();
      _painter(f).paint(recorder, const Size(84, 200));

      // At fontScale 1, `中` wraps to atlas index 13 (`-`, light coverage
      // [57, 20]) and is drawn at x=8 and x=9; `a` follows at x=10.
      expect(_pixelAt(recorder, 8, 0), isNotNull);
      expect(_pixelAt(recorder, 9, 0), isNotNull);
      expect(
        _colorAt(recorder, 8, 0).toARGB32(),
        _colorAt(recorder, 9, 0).toARGB32(),
      );
      expect(_pixelAt(recorder, 10, 0), isNotNull);
      expect(
        _colorAt(recorder, 10, 0).toARGB32(),
        isNot(_colorAt(recorder, 8, 0).toARGB32()),
      );
    });
  });

  group('MinimapPainter — minimap.foregroundOpacity / foregroundAlpha', () {
    test('default resolves to 255; built-in theme tables carry opaque '
        '`#000f`', () {
      final _Fixture f = _Fixture('const x = 1;', tokenizeThroughLine: 1);
      addTearDown(f.dispose);
      expect(_painter(f).foregroundAlpha, 255);
      expect(
        _painter(f, themeColors: SemiCodeTheme.vs.themeColors).foregroundAlpha,
        255,
      );
      expect(
        _painter(
          f,
          themeColors: SemiCodeTheme.vsDark.themeColors,
        ).foregroundAlpha,
        255,
      );
      // A legacy palette without a theme colour table falls back to 255.
      expect(
        _painter(f, themeColors: const <String, int>{}).foregroundAlpha,
        255,
      );
    });

    test('the theme colour alpha scales glyph coverage blending', () {
      final _Fixture f = _Fixture('const x = 1;', tokenizeThroughLine: 1);
      addTearDown(f.dispose);

      final _Recorder full = _Recorder();
      _painter(f).paint(full, const Size(84, 200));
      expect(_colorAt(full, 8, 0).toARGB32(), 0xFFB1B1FE);

      final MinimapPainter half = _painter(
        f,
        themeColors: const <String, int>{
          'minimap.foregroundOpacity': 0x80000000,
        },
      );
      expect(half.foregroundAlpha, 128);
      final _Recorder halfRecorder = _Recorder();
      half.paint(halfRecorder, const Size(84, 200));
      // Coverage 78, foregroundAlpha 128 → 0xFFD8D8FE (closer to background).
      expect(_colorAt(halfRecorder, 8, 0).toARGB32(), 0xFFD8D8FE);
      expect(
        _colorAt(halfRecorder, 8, 0).toARGB32(),
        isNot(_colorAt(full, 8, 0).toARGB32()),
      );

      final MinimapPainter low = _painter(
        f,
        themeColors: const <String, int>{
          'minimap.foregroundOpacity': 0x0F000000,
        },
      );
      expect(low.foregroundAlpha, 15);
      final _Recorder lowRecorder = _Recorder();
      low.paint(lowRecorder, const Size(84, 200));
      expect(_colorAt(lowRecorder, 8, 0).toARGB32(), 0xFFFAFAFE);
    });

    test('a translucent minimap.background gives pixel alpha '
        'max(foregroundAlpha, backgroundAlpha)', () {
      final _Fixture f = _Fixture('const x = 1;', tokenizeThroughLine: 1);
      addTearDown(f.dispose);

      // Theme opacity 0x40 → 64 < background alpha 128 → pixel alpha 128.
      final MinimapPainter low = _painter(
        f,
        colors: _translucentColors,
        themeColors: const <String, int>{
          'minimap.foregroundOpacity': 0x40000000,
        },
      );
      expect(low.foregroundAlpha, 64);
      final _Recorder lowRecorder = _Recorder();
      low.paint(lowRecorder, const Size(84, 200));
      expect((_colorAt(lowRecorder, 8, 0).toARGB32() >> 24) & 0xFF, 128);

      // Default foregroundAlpha 255 beats the translucent background.
      final _Recorder fullRecorder = _Recorder();
      _painter(
        f,
        colors: _translucentColors,
      ).paint(fullRecorder, const Size(84, 200));
      expect((_colorAt(fullRecorder, 8, 0).toARGB32() >> 24) & 0xFF, 255);
    });

    test('foregroundAlpha also scales the solid runs/fallback bars in the '
        'blocks path', () {
      final _Fixture f = _Fixture('const x = 1;', tokenizeThroughLine: 1);
      addTearDown(f.dispose);

      final MinimapPainter painter = _painter(
        f,
        renderCharacters: false,
        themeColors: const <String, int>{
          'minimap.foregroundOpacity': 0x80000000,
        },
      );
      expect(painter.foregroundAlpha, 128);
      final _Recorder recorder = _Recorder();
      painter.paint(recorder, const Size(84, 200));
      final List<({Rect rect, Paint paint})> runs = _runsAt(recorder, 0);
      expect(runs.length, 5);
      // `foregroundAlpha` now feeds the BLEND factor
      // (`c = 0.5 * 128 / 255`, `minimapCharRenderer.ts:103`); the cell stays
      // opaque because `destAlpha = max(128, 255)` (`:115`).
      expect(
        runs.first.paint.color.toARGB32(),
        _blockArgb(0x0000FF, foregroundAlpha: 128),
      );

      // Fallback bar (no viewModel → not tokenized): foreground blended with
      // the same `foregroundAlpha`.
      final _Recorder fallback = _Recorder();
      _painter(
        f,
        renderCharacters: false,
        withViewModel: false,
        themeColors: const <String, int>{
          'minimap.foregroundOpacity': 0x80000000,
        },
      ).paint(fallback, const Size(84, 200));
      final List<({Rect rect, Paint paint})> bars = _runsAt(fallback, 0);
      expect(bars.length, 1);
      expect(
        bars.single.paint.color.toARGB32(),
        _blockArgb(0x000000, foregroundAlpha: 128),
      );
    });
  });

  group('MinimapPainter.shouldRepaint — new render inputs', () {
    test('detects renderCharacters / maxColumn / scale / tabSize / '
        'foregroundAlpha changes', () {
      final _Fixture f = _Fixture('const x = 1;', tokenizeThroughLine: 1);
      addTearDown(f.dispose);
      MinimapPainter make({
        bool renderCharacters = true,
        int maxColumn = kMinimapMaxColumn,
        int scale = kMinimapDefaultScale,
        int tabSize = kMinimapDefaultTabSize,
        Map<String, int>? themeColors,
      }) => _painter(
        f,
        renderCharacters: renderCharacters,
        maxColumn: maxColumn,
        scale: scale,
        tabSize: tabSize,
        themeColors: themeColors,
      );

      final MinimapPainter base = make();
      expect(make().shouldRepaint(base), isFalse);
      expect(make(renderCharacters: false).shouldRepaint(base), isTrue);
      expect(make(maxColumn: 10).shouldRepaint(base), isTrue);
      expect(make(scale: 2).shouldRepaint(base), isTrue);
      expect(make(tabSize: 2).shouldRepaint(base), isTrue);
      expect(
        make(
          themeColors: const <String, int>{
            'minimap.foregroundOpacity': 0x80000000,
          },
        ).shouldRepaint(base),
        isTrue,
      );
      // A theme table that resolves to the same 255 alpha does not repaint.
      expect(
        make(themeColors: SemiCodeTheme.vs.themeColors).shouldRepaint(base),
        isFalse,
      );
    });
  });

  group('EditorMinimap widget — render option forwarding', () {
    testWidgets('defaults match upstream (renderCharacters true, maxColumn '
        '120, scale 1, tabSize 4, foregroundAlpha 255) and explicit values '
        'reach the painter', (WidgetTester tester) async {
      final Document document = Document.create('const x = 1;');
      final EditorScrollState scroll = EditorScrollState();
      final EditorLineMetrics metrics = EditorLineMetrics(
        fontSize: 14,
        lineHeight: 20,
        charWidth: 8,
        letterSpacing: 0,
      );
      addTearDown(document.dispose);
      addTearDown(scroll.dispose);
      scroll.applyMetrics(
        contentWidth: 500,
        contentHeight: 100,
        viewportWidth: 500,
        viewportHeight: 200,
      );
      Widget host(Widget child) => Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 84, height: 200, child: child),
        ),
      );
      MinimapPainter painter() =>
          tester
                  .widget<CustomPaint>(
                    find.byKey(const ValueKey<String>('monaco-minimap')),
                  )
                  .painter!
              as MinimapPainter;

      await tester.pumpWidget(
        host(
          EditorMinimap(
            document: document,
            scroll: scroll,
            colors: SemiCodeTheme.vs.colors,
            metrics: metrics,
            lineHeight: metrics.lineHeight,
          ),
        ),
      );
      expect(painter().renderCharacters, isTrue);
      expect(painter().maxColumn, 120);
      expect(painter().scale, 1);
      expect(painter().tabSize, 4);
      expect(painter().foregroundAlpha, 255);
      expect(painter().themeColors, SemiCodeTheme.vs.themeColors);

      await tester.pumpWidget(
        host(
          EditorMinimap(
            document: document,
            scroll: scroll,
            colors: SemiCodeTheme.vs.colors,
            metrics: metrics,
            lineHeight: metrics.lineHeight,
            renderCharacters: false,
            maxColumn: 10,
            scale: 2,
            tabSize: 2,
            themeColors: const <String, int>{
              'minimap.foregroundOpacity': 0x80000000,
            },
          ),
        ),
      );
      expect(painter().renderCharacters, isFalse);
      expect(painter().maxColumn, 10);
      expect(painter().scale, 2);
      expect(painter().tabSize, 2);
      expect(painter().foregroundAlpha, 128);
    });
  });
}
