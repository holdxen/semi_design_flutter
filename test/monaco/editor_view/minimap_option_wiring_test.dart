// Minimap option wiring in `SemiCodeEditor` (MON-F-59 residuals).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `common/config/editorOptions.ts:3560-3597,3638-3654,3707-3709` —
//     `EditorMinimap` defaults `renderCharacters: true`, `maxColumn: 120`,
//     `scale: 1` and its validator (`boolean(...)`, `clampedInt(scale, 1, 1, 3)`,
//     `clampedInt(maxColumn, 120, 1, 10000)`).
//   * `common/config/editorOptions.ts:2889-2905,2991-2992` —
//     `EditorLayoutInfoComputer._computeMinimapLayout`:
//     `minimapWidth = min(floor(maxColumn * minimapCharWidth), max(0,
//     floor(((remainingWidth - verticalScrollbarWidth - 2) * minimapCharWidth) /
//     (typicalHalfwidthCharacterWidth + minimapCharWidth))) +
//     MINIMAP_GUTTER_WIDTH)`; `minimapCharWidth = minimapScale / pixelRatio`
//     where `_computeMinimapScale` doubles the configured scale on hi-DPI
//     screens, so the configured `scale` is the logical glyph advance.
//   * `browser/viewParts/minimap/minimap.ts:2173` — the minimap expands tabs
//     with `this._model.getOptions().tabSize` (the editor/model tab size, i.e.
//     `editor.tabSize` unless `detectIndentation` changed it).
//   * `browser/viewParts/minimap/minimap.ts:153-171` — `MinimapOptions` reads
//     the *active* theme's `minimap.foregroundOpacity` / `minimap.background`
//     and derives `foregroundAlpha`; a host-supplied per-editor theme must win
//     over the global theme.
//
// The `EditorMinimap` widget and painter already accept `renderCharacters`,
// `maxColumn`, `scale`, `tabSize` and `themeColors` (wave142); these tests
// prove `SemiCodeEditor` reads the nested `editor.minimap` options (typed /
// `extraOptions['minimap']` override layer + upstream defaults), forwards the
// editor tab size and the per-editor `SemiCodeTheme.themeColors`, and widens
// the minimap (and shrinks the text layout by the same amount) when `scale`
// or `maxColumn` grow.

import 'dart:math' as math;

import 'package:flutter/material.dart' hide Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/minimap_tokens_color_tracker.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/theme/minimap_colors.dart';

import 'upstream_feature_support.dart';

const ValueKey<String> _minimapKey = ValueKey<String>('monaco-minimap');

EditorMinimap _minimap(WidgetTester tester) =>
    tester.widget<EditorMinimap>(find.byType(EditorMinimap));

MinimapPainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byKey(_minimapKey)).painter!
        as MinimapPainter;

class _RectRecorder implements Canvas {
  final List<({Rect rect, Paint paint})> rects = <({Rect rect, Paint paint})>[];

  @override
  void drawRect(Rect rect, Paint paint) =>
      rects.add((rect: rect, paint: paint));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The 1×1 glyph pixels the painter draws on the first minimap row (`y = 0`,
/// x at/after the 8px minimap gutter), in draw order.
List<({Rect rect, Paint paint})> _topGlyphPixels(MinimapPainter painter) {
  final _RectRecorder recorder = _RectRecorder();
  painter.paint(recorder, Size(painter.width, 200));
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

/// `MinimapPainter`'s width computation restated from upstream
/// (`editorOptions.ts:2991-2992`) using the widget's actual gutter/char
/// metrics. `glyphMargin` is off in these tests. Upstream has no lower floor
/// (`editorOptions.ts:2992`), so the equation result is returned as-is — the
/// port's former 40px floor was removed in wave181.
double _expectedMinimapWidth(
  WidgetTester tester, {
  int maxColumn = kMinimapMaxColumn,
  int scale = kMinimapDefaultScale,
}) {
  final double totalWidth = tester.getSize(find.byType(SemiCodeEditor)).width;
  final double gutterWidth = tester
      .widget<EditorLineNumberGutter>(find.byType(EditorLineNumberGutter))
      .width;
  final double charWidth = _painter(tester).metrics!.charWidth;
  const double verticalScrollbarWidth = 14;
  final double remaining =
      totalWidth - gutterWidth - verticalScrollbarWidth - 2;
  final double minimapCharWidth = scale.toDouble();
  final double maxWidth = maxColumn * minimapCharWidth;
  return math.min(
    maxWidth,
    math.max(
          0,
          ((remaining * minimapCharWidth) / (charWidth + minimapCharWidth))
              .floorToDouble(),
        ) +
        8,
  );
}

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  String text = 'const x = 1;',
  MonacoEditorOptions? options,
  SemiCodeTheme? theme,
}) async {
  final Monaco monaco = Monaco();
  addTearDown(monaco.dispose);
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    featureHost(
      SemiCodeEditor(controller: controller, monaco: monaco, theme: theme),
    ),
  );
  await tester.pump();
  return controller;
}

/// `getLayoutInfo().contentWidth` (`editorOptions.ts:3110`): the width the
/// text gets after the strip's slot, independent of the view's box.
double _contentWidth(WidgetTester tester) => tester
    .state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor))
    .getLayoutInfo()
    .contentWidth;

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

  testWidgets(
    'nested extraOptions editor.minimap renderCharacters/maxColumn/scale reach '
    'the EditorMinimap, the MinimapPainter and the layout width',
    (WidgetTester tester) async {
      await _pumpEditor(
        tester,
        options: MonacoEditorOptions(
          extraOptions: <String, Object?>{
            'minimap': <String, Object?>{
              'renderCharacters': false,
              'maxColumn': 24,
              'scale': 2,
            },
          },
        ),
      );

      final EditorMinimap minimap = _minimap(tester);
      expect(minimap.renderCharacters, isFalse);
      expect(minimap.maxColumn, 24);
      expect(minimap.scale, 2);

      final MinimapPainter painter = _painter(tester);
      expect(painter.renderCharacters, isFalse);
      expect(painter.maxColumn, 24);
      expect(painter.scale, 2);

      // Width = `maxColumn * minimapCharWidth` when that cap binds: 24 * 2 = 48.
      // (With `scale` ignored the cap would be 24; both the scale and maxColumn
      // are read.) The text layout gives up exactly those pixels.
      expect(minimap.width, 48);
      expect(_expectedMinimapWidth(tester, maxColumn: 24, scale: 2), 48);
      final Rect minimapRect = tester.getRect(find.byKey(_minimapKey));
      expect(minimapRect.width, 48);
      expect(painter.width, 48);

      // `renderCharacters: false` takes the solid bar map: no 1×1 glyph pixels.
      expect(_topGlyphPixels(painter), isEmpty);
      final _RectRecorder recorder = _RectRecorder();
      painter.paint(recorder, Size(painter.width, 200));
      expect(recorder.rects, isNotEmpty);
    },
  );

  testWidgets(
    'editor.tabSize is forwarded to EditorMinimap/MinimapPainter and expands '
    'tabs at that size',
    (WidgetTester tester) async {
      // `\tc`: default `tabSize: 4` puts the `c` glyph at dx = 8 + 4 = 12.
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: '\tc',
      );
      expect(_minimap(tester).tabSize, kMinimapDefaultTabSize);
      expect(_painter(tester).tabSize, kMinimapDefaultTabSize);
      final List<({Rect rect, Paint paint})> defaultPixels = _topGlyphPixels(
        _painter(tester),
      );
      expect(defaultPixels, isNotEmpty);
      expect(defaultPixels.first.rect, const Rect.fromLTWH(12, 0, 1, 1));

      // `editor.tabSize: 8` (with detection off, as a host may configure):
      // tab 0 advances 8 columns, so the `c` glyph is at 8 + 8 = 16.
      controller.options = controller.options.copyWith(
        tabSize: 8,
        detectIndentation: false,
      );
      await tester.pump();

      final EditorMinimap minimap = _minimap(tester);
      expect(controller.tabSize, 8);
      expect(minimap.tabSize, 8);
      final MinimapPainter painter = _painter(tester);
      expect(painter.tabSize, 8);
      final List<({Rect rect, Paint paint})> pixels = _topGlyphPixels(painter);
      expect(pixels, isNotEmpty);
      expect(pixels.first.rect, const Rect.fromLTWH(16, 0, 1, 1));
      expect(pixels.any((r) => r.rect.left == 12), isFalse);
    },
  );

  testWidgets('default minimap options and layout width are unchanged', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);

    final EditorMinimap minimap = _minimap(tester);
    final MinimapPainter painter = _painter(tester);
    expect(minimap.renderCharacters, isTrue);
    expect(minimap.maxColumn, kMinimapMaxColumn);
    expect(minimap.scale, kMinimapDefaultScale);
    expect(minimap.tabSize, kMinimapDefaultTabSize);
    expect(painter.renderCharacters, isTrue);
    expect(painter.maxColumn, kMinimapMaxColumn);
    expect(painter.scale, kMinimapDefaultScale);
    expect(painter.tabSize, kMinimapDefaultTabSize);
    expect(painter.foregroundAlpha, kMinimapForegroundOpacityDefault);

    // The default width is upstream's equation: 1px/column (the configured
    // `scale`), maxColumn 120, over the actual gutter/char metrics — with no
    // 40px floor (`editorOptions.ts:2992`; the port's floor was removed in
    // wave181), so the equation result itself is the width: 33 here.
    expect(minimap.width, closeTo(_expectedMinimapWidth(tester), 1e-9));
    expect(minimap.width, 33);
    expect(minimap.width, lessThanOrEqualTo(120));
    expect(painter.width, minimap.width);

    // A theme-following editor reads the global semiTheme's colour table
    // (`MonacoThemes.currentTheme.semiTheme.themeColors`), unchanged.
    expect(
      minimap.themeColors,
      MonacoThemes.currentTheme.semiTheme.themeColors,
    );
    expect(
      painter.themeColors,
      MonacoThemes.currentTheme.semiTheme.themeColors,
    );
  });

  testWidgets(
    'scale > 1 auto-widens the minimap, maps the painter at that scale and '
    'narrows the text layout by the same delta',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pumpEditor(tester);

      final double defaultWidth = _minimap(tester).width;
      final double defaultContentWidth = _contentWidth(tester);
      final Rect defaultMinimapRect = tester.getRect(find.byKey(_minimapKey));
      final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
      // The strip ends one scrollbar width short of the editor's edge
      // (`minimapLeft`, `editorOptions.ts:2999`).
      expect(defaultMinimapRect.right, closeTo(editorRect.right - 14, 0.01));

      controller.options = controller.options.copyWith(
        extraOptions: <String, Object?>{
          'minimap': <String, Object?>{'scale': 2},
        },
      );
      await tester.pump();

      final EditorMinimap minimap = _minimap(tester);
      final MinimapPainter painter = _painter(tester);
      expect(minimap.scale, 2);
      expect(painter.scale, 2);
      expect(minimap.maxColumn, kMinimapMaxColumn);
      expect(painter.maxColumn, kMinimapMaxColumn);

      final double expected = _expectedMinimapWidth(tester, scale: 2);
      expect(minimap.width, closeTo(expected, 1e-9));
      expect(minimap.width, greaterThan(defaultWidth));
      // 2px per column: `remaining * 2 / (charWidth + 2) + 8` is below the
      // 120-column cap (240), and above the old 1px-per-column width.
      expect(minimap.width, lessThan(240));
      expect(painter.width, minimap.width);

      // The layout gave the extra width to the minimap: its painted box is
      // the computed width at `minimapLeft` (`editorOptions.ts:2999`), and
      // the content width the text gets shrinks by exactly the delta
      // (`contentWidth = remainingWidth - minimapWidth`, `:3110`). The
      // view's *box* keeps reaching the editor edge on both sides
      // (`editorScrollbar.ts:104-117`), so it is the logical width that
      // moves.
      final Rect minimapRect = tester.getRect(find.byKey(_minimapKey));
      expect(minimapRect.width, closeTo(expected, 0.01));
      expect(minimapRect.right, closeTo(editorRect.right - 14, 0.01));
      expect(minimapRect.left, lessThan(defaultMinimapRect.left));
      final double contentWidth = _contentWidth(tester);
      expect(
        contentWidth,
        closeTo(defaultContentWidth - (expected - defaultWidth), 0.01),
      );
    },
  );

  testWidgets(
    'a custom per-editor SemiCodeTheme carries its minimap.foregroundOpacity '
    'and minimap.background to the minimap even when `theme:` differs from the '
    'global theme, and the opacity affects painted pixels',
    (WidgetTester tester) async {
      Map<String, int> customThemeColors(int foregroundOpacity) =>
          <String, int>{
            'editor.background': 0xFF102030,
            'editor.foreground': 0xFFD4D4D4,
            'minimap.background': 0xFF102030,
            'minimap.foregroundOpacity': foregroundOpacity,
          };

      final SemiCodeTheme low = SemiCodeTheme.fromThemeColors(
        customThemeColors(0x33FFFFFF),
      );
      final SemiCodeTheme opaque = SemiCodeTheme.fromThemeColors(
        customThemeColors(0xFFFFFFFF),
      );

      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'const x = 1;',
      );
      addTearDown(controller.dispose);

      // The global theme's table stays untouched (`vs`: opaque 255).
      final Map<String, int> globalColors =
          MonacoThemes.currentTheme.semiTheme.themeColors;
      expect(globalColors[kMinimapForegroundOpacityColorId], 0xFF000000);

      Future<void> pumpTheme(SemiCodeTheme theme) async {
        await tester.pumpWidget(
          featureHost(
            SemiCodeEditor(
              controller: controller,
              monaco: monaco,
              theme: theme,
            ),
          ),
        );
        await tester.pump();
      }

      await pumpTheme(low);

      EditorMinimap minimap = _minimap(tester);
      MinimapPainter painter = _painter(tester);
      // The explicit theme's own table (not the global one) is what the
      // minimap resolves `minimap.foregroundOpacity` against.
      expect(minimap.themeColors, low.themeColors);
      expect(painter.themeColors, low.themeColors);
      expect(
        identical(painter.themeColors, globalColors),
        isFalse,
        reason: 'the custom theme table must not fall back to the global one',
      );
      expect(painter.foregroundAlpha, 0x33);
      // `minimap.background` comes through the theme palette
      // (`SemiCodeTheme.fromThemeColors` → `EditorLayerColors.minimapBackground`).
      expect(minimap.colors.minimapBackground, const Color(0xFF102030));
      expect(painter.colors.minimapBackground, const Color(0xFF102030));

      final List<({Rect rect, Paint paint})> lowPixels = _topGlyphPixels(
        painter,
      );
      expect(lowPixels, isNotEmpty);
      // First glyph pixel: column 0 pixel row 0 of `c` at (8, 0).
      expect(lowPixels.first.rect, const Rect.fromLTWH(8, 0, 1, 1));
      final MinimapTokensColorTracker tracker = painter.tokensColorTracker!;
      final int coverage = MinimapCharRenderer.forScale(1).coverageAt(
        0x63 /* c */,
        0,
        0,
        useLighterFont: tracker.backgroundIsLight(),
      );
      expect(
        lowPixels.first.paint.color.toARGB32(),
        minimapGlyphPixel(
          background: Rgba8(0x10, 0x20, 0x30, 255),
          tokenColor: Rgba8.fromHexColor('#D4D4D4'),
          coverage: coverage,
          foregroundAlpha: 0x33,
          backgroundAlpha: 255,
        ).argb,
      );
      // Same glyph, opaque 255: the low-opacity pixel is visibly lighter than
      // the opaque one (blended less towards the foreground).
      expect(
        lowPixels.first.paint.color.toARGB32(),
        isNot(
          minimapGlyphPixel(
            background: Rgba8(0x10, 0x20, 0x30, 255),
            tokenColor: Rgba8.fromHexColor('#D4D4D4'),
            coverage: coverage,
            foregroundAlpha: 0xFF,
            backgroundAlpha: 255,
          ).argb,
        ),
      );

      await pumpTheme(opaque);
      minimap = _minimap(tester);
      painter = _painter(tester);
      expect(minimap.themeColors, opaque.themeColors);
      expect(painter.themeColors, opaque.themeColors);
      expect(painter.foregroundAlpha, 0xFF);
      final List<({Rect rect, Paint paint})> opaquePixels = _topGlyphPixels(
        painter,
      );
      expect(opaquePixels, isNotEmpty);
      expect(
        opaquePixels.first.paint.color.toARGB32(),
        isNot(lowPixels.first.paint.color.toARGB32()),
      );
      expect(
        opaquePixels.first.paint.color.toARGB32(),
        minimapGlyphPixel(
          background: Rgba8(0x10, 0x20, 0x30, 255),
          tokenColor: Rgba8.fromHexColor('#D4D4D4'),
          coverage: coverage,
          foregroundAlpha: 0xFF,
          backgroundAlpha: 255,
        ).argb,
      );
    },
  );

  testWidgets('a theme-following editor keeps the global theme flow: switching '
      'MonacoThemes updates the minimap themeColors and foregroundAlpha', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);

    EditorMinimap minimap = _minimap(tester);
    MinimapPainter painter = _painter(tester);
    expect(
      minimap.themeColors,
      MonacoThemes.currentTheme.semiTheme.themeColors,
    );
    expect(
      painter.themeColors,
      MonacoThemes.currentTheme.semiTheme.themeColors,
    );
    expect(painter.foregroundAlpha, 255);

    MonacoThemes.setTheme('vs-dark');
    await tester.pump();

    minimap = _minimap(tester);
    painter = _painter(tester);
    expect(minimap.themeColors, MonacoThemes.vsDark.semiTheme.themeColors);
    expect(painter.themeColors, MonacoThemes.vsDark.semiTheme.themeColors);
    expect(minimap.themeColors, isNot(MonacoThemes.vs.semiTheme.themeColors));
    expect(painter.foregroundAlpha, 255);
  });
}
