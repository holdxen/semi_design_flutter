// Minimap token colours follow the tokenization registry colour map — the
// theme table or the standalone colour-map override (MON-F-59 residual:
// "minimap token colors follow registry not asserted").
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `editor/standalone/browser/standaloneThemeService.ts:237,260,337-340`:
//     `_colorMapOverride` is standalone-global state; `setColorMapOverride`
//     stores it and calls `_updateThemeOrColorMap`.
//   * `standaloneThemeService.ts:404,415`:
//       `const colorMap = this._colorMapOverride || this._theme.tokenTheme.getColorMap();`
//       `TokenizationRegistry.setColorMap(colorMap);`
//     An override replaces the table at the *same colour ids*; it does not
//     renumber tokens. A theme switch keeps it; clearing restores the current
//     theme's table.
//   * `editor/standalone/browser/standaloneLanguages.ts:370-386` /
//     `monaco.d.ts:6788`: `monaco.languages.setColorMap(string[] | null)`
//     converts with `Color.fromHex` and calls `setColorMapOverride`; `null`
//     clears it.
//   * `editor/common/tokenizationRegistry.ts:95-101`: `setColorMap` stores the
//     table and fires `{ changedLanguages, changedColorMap: true }`
//     unconditionally.
//   * `editor/common/viewModel/minimapTokensColorTracker.ts:28-36,38-57,59-70`:
//     subscribes to `TokenizationRegistry.onDidChange`, rebuilds only on
//     `changedColorMap`, converts the table to `RGBA8`, and `getColor(id)`
//     resolves through that rebuilt table.
//   * `editor/browser/viewParts/minimap/minimap.ts:150-153,158-164,2178`:
//     default minimap background = `getColor(ColorId.DefaultBackground)`;
//     `useLighterFont = backgroundIsLight()`.
//   * `minimap.ts:2359-2360` (`_renderLine`):
//       `const tokenColorId = tokens.getForeground(tokenIndex);`
//       `const tokenColor = colorTracker.getColor(tokenColorId);`
//     so the minimap paints `override[id]` for the token's id while an
//     override is active.
//
// Port specific: `TokenizedToken` has no packed foreground id, so
// `MinimapTokenColorResolver` derives it from the token scope through the
// token theme (`theme.match(scope).foregroundId` — the same id the TextMate
// tokenizer packs into metadata). An override replaces the registry table at
// those ids, so the resolver must return the theme's id and let
// `tracker.getColor(id)` index the effective table; matching the *theme's
// colour hex* against the table would miss every overridden colour.

import 'package:flutter/material.dart' hide Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/minimap_token_colors.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/minimap_tokens_color_tracker.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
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

List<String?> _vsMap() =>
    Theme.createFromRawTheme(MonacoThemes.vs.tokenTheme).getColorMap();

/// The `vs` token table with three entries replaced at their original ids:
/// DefaultForeground (1), DefaultBackground (2) and the keyword colour.
/// `#0A0B0C`, `#00FF00` and `#101010` are absent from the `vs` table, so the
/// override cannot be confused with the theme's own colours.
List<String?> _overrideVsMap() {
  final List<String?> map = List<String?>.of(_vsMap());
  map[1] = '#0A0B0C';
  map[2] = '#101010';
  final int keywordId = map.indexOf('#0000FF');
  expect(keywordId, greaterThan(2), reason: 'keyword colour id in vs map');
  map[keywordId] = '#00FF00';
  return map;
}

int _keywordId() => _vsMap().indexOf('#0000FF');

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
/// (x = 0, height 13.5).
List<({Rect rect, Paint paint})> _runsAt(_RectRecorder recorder, double top) =>
    recorder.rects
        .where(
          (({Rect rect, Paint paint}) r) =>
              r.rect.top == top && r.rect.left >= 2 && r.rect.height != 13.5,
        )
        .toList();

/// The 1×1 glyph pixels of line 1 (`y = 0`, x >= gutter 8) for the default
/// `renderCharacters: true` painters; the first is column 0 pixel row 0 of `c`
/// at (8, 0).
List<({Rect rect, Paint paint})> _glyphPixels(_RectRecorder recorder) =>
    recorder.rects
        .where(
          (({Rect rect, Paint paint}) r) =>
              r.rect.top == 0 &&
              r.rect.left >= 8 &&
              r.rect.width == 1 &&
              r.rect.height == 1,
        )
        .toList();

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

class _Fixture {
  _Fixture(String text) {
    document = Document.create(text);
    model = TextModel.wrap(document, languageId: 'typescript');
    model.setTokensProvider(const TypeScriptTokenizer());
    viewModel = ViewModel(model);
    monaco = Monaco();
    tracker = MinimapTokensColorTracker.forRegistry(monaco.tokenizers);
    model.getLineTokens(1);
    model.setTokensForTesting(1, model.getLineTokens(1).tokens);
  }

  late final Document document;
  late final TextModel model;
  late final ViewModel viewModel;
  late final Monaco monaco;
  late final MinimapTokensColorTracker tracker;

  void dispose() {
    tracker.dispose();
    viewModel.dispose();
    model.dispose();
    document.dispose();
    monaco.dispose();
  }
}

MinimapPainter _painter(_Fixture f, {bool withViewModel = true}) =>
    MinimapPainter(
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
      viewModel: withViewModel ? f.viewModel : null,
      tokensColorTracker: f.tracker,
      // These tests pin the solid-run renderer; glyph rendering is covered in
      // `minimap_character_rendering_test.dart`.
      renderCharacters: false,
    );

MinimapPainter _widgetPainter(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(
              find.byKey(const ValueKey<String>('monaco-minimap')),
            )
            .painter!
        as MinimapPainter;

Color _minimapBackgroundColor(WidgetTester tester) => tester
    .widget<ColoredBox>(
      find.descendant(
        of: find.byType(EditorMinimap),
        matching: find.byType(ColoredBox),
      ),
    )
    .color;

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

Future<void> _pumpMinimapWidget(WidgetTester tester, _Fixture f) async {
  final EditorScrollState scroll = EditorScrollState();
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
            document: f.document,
            scroll: scroll,
            colors: SemiCodeTheme.vs.colors,
            viewModel: f.viewModel,
            tokensColorTracker: f.tracker,
            renderCharacters: false,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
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

  group('MinimapTokensColorTracker follows the registry override', () {
    test('monaco.languages.setColorMap rebuilds the tracker and clear restores '
        'the theme table', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MinimapTokensColorTracker tracker =
          MinimapTokensColorTracker.forRegistry(monaco.tokenizers);
      addTearDown(tracker.dispose);

      final List<String?> vsMap = _vsMap();
      final List<String?> override = _overrideVsMap();
      final int keywordId = _keywordId();
      expect(tracker.colorMap, vsMap);
      expect(tracker.getColor(keywordId), Rgba8.fromHexColor('#0000FF'));
      expect(tracker.backgroundIsLight(), isTrue);

      final List<int> notifications = <int>[];
      tracker.addListener(() => notifications.add(tracker.revision));
      final int revision = tracker.revision;

      monaco.languages.setColorMap(override);

      // The facade installed the override on its registry, the registry fired
      // `changedColorMap: true`, and the tracker rebuilt its table from it.
      expect(monaco.tokenizers.getColorMap(), override);
      expect(tracker.colorMap, override);
      expect(tracker.revision, revision + 1);
      expect(notifications, <int>[revision + 1]);
      expect(tracker.getColor(1), Rgba8.fromHexColor('#0A0B0C'));
      expect(tracker.getColor(keywordId), Rgba8.fromHexColor('#00FF00'));
      expect(
        tracker.getColor(ColorId.defaultBackground),
        Rgba8.fromHexColor('#101010'),
      );
      // `backgroundIsLight` is recomputed from the override's
      // `ColorId.DefaultBackground` luminance (`#101010` is dark).
      expect(tracker.backgroundIsLight(), isFalse);

      // Clearing the override re-installs the current theme's table
      // (`standaloneThemeService.ts:404,415`), so the tracker rebuilds again
      // and the theme colours come back.
      monaco.languages.setColorMap(null);
      expect(monaco.tokenizers.getColorMap(), vsMap);
      expect(tracker.colorMap, vsMap);
      expect(tracker.revision, revision + 2);
      expect(notifications, <int>[revision + 1, revision + 2]);
      expect(tracker.getColor(1), Rgba8.fromHexColor(vsMap[1]!));
      expect(tracker.getColor(keywordId), Rgba8.fromHexColor('#0000FF'));
      expect(
        tracker.getColor(ColorId.defaultBackground),
        Rgba8.fromHexColor(vsMap[2]!),
      );
      expect(tracker.backgroundIsLight(), isTrue);
    });

    test('MonacoThemeService.setColorMapOverride (service-level) rebuilds the '
        'tracker and clear restores the theme table', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MinimapTokensColorTracker tracker =
          MinimapTokensColorTracker.forRegistry(monaco.tokenizers);
      addTearDown(tracker.dispose);

      final List<String?> vsMap = _vsMap();
      final List<String?> override = _overrideVsMap();
      final int keywordId = _keywordId();
      int notifications = 0;
      tracker.addListener(() => notifications++);

      MonacoThemeService.setColorMapOverride(override);
      expect(tracker.colorMap, override);
      expect(tracker.getColor(keywordId), Rgba8.fromHexColor('#00FF00'));
      expect(tracker.backgroundIsLight(), isFalse);
      expect(notifications, 1);

      MonacoThemeService.setColorMapOverride(null);
      expect(tracker.colorMap, vsMap);
      expect(tracker.getColor(keywordId), Rgba8.fromHexColor('#0000FF'));
      expect(tracker.backgroundIsLight(), isTrue);
      expect(notifications, 2);
    });

    test('tracker silently resets when the registry colour map is removed '
        '(changedColorMap event, no tracker notification)', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MinimapTokensColorTracker tracker =
          MinimapTokensColorTracker.forRegistry(monaco.tokenizers);
      addTearDown(tracker.dispose);
      final int keywordId = _keywordId();
      int notifications = 0;
      tracker.addListener(() => notifications++);

      monaco.tokenizers.setColorMap(null);
      expect(tracker.colorMap, isNull);
      expect(tracker.getColor(keywordId), Rgba8.empty);
      expect(tracker.backgroundIsLight(), isTrue);
      expect(notifications, 0);
    });
  });

  group('MinimapTokenColorResolver indexes the tracker table by token colour '
      'id under an override', () {
    test('theme ids are returned unchanged and resolve through the override '
        'table', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MinimapTokensColorTracker tracker =
          MinimapTokensColorTracker.forRegistry(monaco.tokenizers);
      addTearDown(tracker.dispose);
      final List<String?> vsMap = _vsMap();
      final List<String?> override = _overrideVsMap();
      final int keywordId = _keywordId();
      monaco.languages.setColorMap(override);

      final MinimapTokenColorResolver resolver =
          MinimapTokenColorResolver.forTracker(tracker);
      final TokenizedToken keyword = const TokenizedToken(
        startIndex: 0,
        endIndex: 5,
        type: 'keyword',
        scope: 'keyword.ts',
      );
      final TokenizedToken text = const TokenizedToken(
        startIndex: 6,
        endIndex: 7,
        type: 'text',
      );
      // The ids stay the theme's: an override replaces the table slots, it
      // does not renumber them (upstream token metadata carries the id).
      expect(resolver.colorIdForToken(keyword), keywordId);
      expect(resolver.colorIdForToken(text), 1);
      expect(resolver.colorIdForToken(keyword), vsMap.indexOf('#0000FF'));

      // ... so `tracker.getColor(id)` paints the overridden colours, not the
      // theme colours and not DefaultForeground.
      expect(
        tracker.getColor(resolver.colorIdForToken(keyword)),
        Rgba8.fromHexColor('#00FF00'),
      );
      expect(
        tracker.getColor(resolver.colorIdForToken(text)),
        Rgba8.fromHexColor('#0A0B0C'),
      );

      // Clearing restores the theme's colour at the same id.
      monaco.languages.setColorMap(null);
      expect(resolver.colorIdForToken(keyword), keywordId);
      expect(
        tracker.getColor(resolver.colorIdForToken(keyword)),
        Rgba8.fromHexColor('#0000FF'),
      );
    });

    test('a palette whose colour hex is absent from the override still maps '
        'by id (the upstream token id, not a hex match)', () {
      // A theme whose keyword slot is #FF0000 over a tracker table that has a
      // different colour at that id and no #FF0000 anywhere. Upstream packs
      // the theme's token id into metadata and `getColor(id)` returns the
      // override's slot at that id, so the resolver must return the theme id
      // rather than falling back to a hex match or DefaultForeground.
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
      final List<String?> themeMap = theme.getColorMap();
      final int keywordId = themeMap.indexOf('#FF0000');
      expect(keywordId, greaterThan(1));
      final List<String?> table = List<String?>.filled(
        keywordId + 1,
        '#FFFFFF',
      );
      table[0] = null;
      table[1] = '#0A0B0C';
      table[keywordId] = '#00FF00';
      final MinimapTokenColorResolver resolver = MinimapTokenColorResolver(
        theme: theme,
        colorMap: table,
      );
      expect(
        resolver.colorIdForToken(
          const TokenizedToken(
            startIndex: 0,
            endIndex: 5,
            type: 'keyword',
            scope: 'keyword.ts',
          ),
        ),
        keywordId,
      );
      expect(
        resolver.colorIdForToken(
          const TokenizedToken(startIndex: 6, endIndex: 7, type: 'text'),
        ),
        1,
      );
    });
  });

  group('MinimapPainter token runs follow the registry override', () {
    test('override colours paint at the same ids, the painter repaints and '
        'clear restores the theme colours', () {
      final _Fixture f = _Fixture('const x = 1;');
      addTearDown(f.dispose);
      final List<String?> override = _overrideVsMap();
      final List<String?> vsMap = _vsMap();
      final int keywordId = _keywordId();
      String hexOf(int id) => override[id]!.substring(1);
      final int keywordRgb = int.parse(hexOf(keywordId), radix: 16);

      final MinimapPainter before = _painter(f);
      final _RectRecorder first = _RectRecorder();
      before.paint(first, const Size(84, 200));

      // Theme table: the cell is the token colour blended 50% into the
      // light `#fffffe` DefaultBackground (`minimapCharRenderer.ts:103`).
      expect(first.rects.first.paint.color.toARGB32(), 0xFFFFFFFE);
      expect(
        _runsAt(first, 0).first.paint.color.toARGB32(),
        _blockArgb(0x0000FF),
      );
      expect(
        _runsAt(first, 0)[1].paint.color.toARGB32(),
        _blockArgb(0x000000),
      );

      f.monaco.languages.setColorMap(override);
      expect(f.tracker.colorMap, override);

      final MinimapPainter after = _painter(f);
      expect(after.shouldRepaint(before), isTrue);
      expect(after.tokensRevision, before.tokensRevision! + 1);
      expect(f.tracker.backgroundIsLight(), isFalse);

      final _RectRecorder second = _RectRecorder();
      after.paint(second, const Size(84, 200));

      // Canvas background = override DefaultBackground (`#101010`).
      expect(second.rects.first.rect, Offset.zero & const Size(84, 200));
      expect(second.rects.first.paint.color.toARGB32(), 0xFF101010);

      final List<({Rect rect, Paint paint})> runs = _runsAt(second, 0);
      expect(runs.length, 5);
      // Keyword: id from the theme table, colour from the override table.
      expect(
        runs.first.paint.color.toARGB32(),
        _blockArgb(keywordRgb, bgRgb: 0x101010),
      );
      expect(
        runs.first.paint.color.toARGB32(),
        _blockArgb(0x00FF00, bgRgb: 0x101010),
      );
      // Default-coloured tokens use the override's DefaultForeground id 1.
      expect(
        runs[1].paint.color.toARGB32(),
        _blockArgb(0x0A0B0C, bgRgb: 0x101010),
      );
      // An id the override did not change still reads the override table
      // (`#098658` number at the same id).
      expect(
        runs[3].paint.color.toARGB32(),
        _blockArgb(0x098658, bgRgb: 0x101010),
      );

      f.monaco.languages.setColorMap(null);
      expect(f.tracker.colorMap, vsMap);

      final MinimapPainter cleared = _painter(f);
      expect(cleared.shouldRepaint(after), isTrue);
      expect(cleared.tokensRevision, after.tokensRevision! + 1);
      final _RectRecorder third = _RectRecorder();
      cleared.paint(third, const Size(84, 200));
      expect(third.rects.first.paint.color.toARGB32(), 0xFFFFFFFE);
      final List<({Rect rect, Paint paint})> restored = _runsAt(third, 0);
      expect(
        restored.first.paint.color.toARGB32(),
        _blockArgb(0x0000FF),
      );
      expect(
        restored[1].paint.color.toARGB32(),
        _blockArgb(0x000000),
      );
      expect(f.tracker.backgroundIsLight(), isTrue);
    });
  });

  group('EditorMinimap widget follows the registry override', () {
    testWidgets('a mounted minimap repaints on setColorMap and on clear, '
        'including its DefaultBackground', (WidgetTester tester) async {
      final _Fixture f = _Fixture('const x = 1;');
      addTearDown(f.dispose);
      final List<String?> override = _overrideVsMap();
      final List<String?> vsMap = _vsMap();

      await _pumpMinimapWidget(tester, f);

      final MinimapPainter before = _widgetPainter(tester);
      final _RectRecorder first = _RectRecorder();
      before.paint(first, const Size(84, 200));
      expect(
        _runsAt(first, 0).first.paint.color.toARGB32(),
        _blockArgb(0x0000FF),
      );
      expect(_minimapBackgroundColor(tester).toARGB32(), 0xFFFFFFFE);

      // `monaco.languages.setColorMap` -> facade registry event -> tracker
      // rebuild/notify -> EditorMinimap's ListenableBuilder rebuilds with a
      // fresh painter (new tokensRevision) and background.
      f.monaco.languages.setColorMap(override);
      await tester.pump();

      final MinimapPainter after = _widgetPainter(tester);
      expect(after.shouldRepaint(before), isTrue);
      expect(after.tokensRevision, before.tokensRevision! + 1);
      expect(after.tokensRevision, f.tracker.revision);
      expect(_minimapBackgroundColor(tester).toARGB32(), 0xFF101010);
      final _RectRecorder second = _RectRecorder();
      after.paint(second, const Size(84, 200));
      expect(second.rects.first.paint.color.toARGB32(), 0xFF101010);
      expect(
        _runsAt(second, 0).first.paint.color.toARGB32(),
        _blockArgb(0x00FF00, bgRgb: 0x101010),
      );

      // `MonacoThemeService.setColorMapOverride(null)` (what
      // `monaco.languages.setColorMap(null)` calls) restores the theme table;
      // the widget rebuilds and paints the theme colours again.
      MonacoThemeService.setColorMapOverride(null);
      await tester.pump();

      final MinimapPainter cleared = _widgetPainter(tester);
      expect(cleared.shouldRepaint(after), isTrue);
      expect(cleared.tokensRevision, f.tracker.revision);
      expect(f.tracker.colorMap, vsMap);
      expect(_minimapBackgroundColor(tester).toARGB32(), 0xFFFFFFFE);
      final _RectRecorder third = _RectRecorder();
      cleared.paint(third, const Size(84, 200));
      expect(
        _runsAt(third, 0).first.paint.color.toARGB32(),
        _blockArgb(0x0000FF),
      );

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('forRegistry tracker created after an override is active '
        'starts from the override and follows the clear', (
      WidgetTester tester,
    ) async {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final List<String?> override = _overrideVsMap();
      final List<String?> vsMap = _vsMap();
      monaco.languages.setColorMap(override);

      final MinimapTokensColorTracker tracker =
          MinimapTokensColorTracker.forRegistry(monaco.tokenizers);
      addTearDown(tracker.dispose);
      expect(tracker.colorMap, override);
      expect(tracker.getColor(_keywordId()), Rgba8.fromHexColor('#00FF00'));

      monaco.languages.setColorMap(null);
      expect(tracker.colorMap, vsMap);
      expect(tracker.getColor(_keywordId()), Rgba8.fromHexColor('#0000FF'));
    });
  });

  group('SemiCodeEditor minimap end-to-end override wiring', () {
    testWidgets('the minimap tracker passed by SemiCodeEditor is the facade '
        'registry tracker, so an override repaints the open editor minimap '
        'and a clear restores theme colours after re-tokenization', (
      WidgetTester tester,
    ) async {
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

      // The editor binds model tokenization to its facade registry; tokenize
      // line 1 so the minimap takes the per-token run path
      // (`hasAccurateTokensForLine`).
      final TextModelTokenization tokenization = tester
          .state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor))
          .textModelForTest
          .tokenization;
      tokenization.getLineTokens(1);
      expect(tokenization.hasAccurateTokensForLine(1), isTrue);
      await tester.pump();

      final List<String?> override = _overrideVsMap();
      final List<String?> vsMap = _vsMap();

      final MinimapPainter before = _widgetPainter(tester);
      final _RectRecorder first = _RectRecorder();
      before.paint(first, const Size(84, 200));
      final List<({Rect rect, Paint paint})> beforePixels = _glyphPixels(first);
      expect(beforePixels, isNotEmpty);
      expect(beforePixels.first.rect, const Rect.fromLTWH(8, 0, 1, 1));
      expect(
        beforePixels.first.paint.color.toARGB32(),
        _firstGlyphArgb(before, Rgba8.fromHexColor('#0000FF')),
      );

      // `monaco.languages.setColorMap` -> facade registry override -> the
      // model token store flushes (`changedLanguages` includes typescript) and
      // the minimap's tracker rebuilds from the override table.
      monaco.languages.setColorMap(override);
      await tester.pump();
      expect(tokenization.hasAccurateTokensForLine(1), isFalse);

      // Re-tokenize under the override; the token ids stay the theme's, and
      // the minimap paints them through the override table.
      tokenization.getLineTokens(1);
      expect(tokenization.hasAccurateTokensForLine(1), isTrue);
      await tester.pump();

      final MinimapPainter after = _widgetPainter(tester);
      expect(after.shouldRepaint(before), isTrue);
      expect(after.tokensRevision, greaterThan(before.tokensRevision!));
      final _RectRecorder second = _RectRecorder();
      after.paint(second, const Size(84, 200));
      final List<({Rect rect, Paint paint})> overridePixels = _glyphPixels(
        second,
      );
      expect(overridePixels, isNotEmpty);
      expect(
        overridePixels.first.paint.color.toARGB32(),
        _firstGlyphArgb(after, Rgba8.fromHexColor('#00FF00')),
      );
      expect(
        overridePixels.first.paint.color.toARGB32(),
        isNot(_firstGlyphArgb(after, Rgba8.fromHexColor('#0000FF'))),
      );

      // Clear: the registry returns to the vs table; flush + re-tokenize and
      // the minimap paints theme colours again.
      monaco.languages.setColorMap(null);
      await tester.pump();
      tokenization.getLineTokens(1);
      await tester.pump();

      final MinimapPainter cleared = _widgetPainter(tester);
      expect(cleared.shouldRepaint(after), isTrue);
      expect(cleared.tokensRevision, greaterThan(after.tokensRevision!));
      final _RectRecorder third = _RectRecorder();
      cleared.paint(third, const Size(84, 200));
      final List<({Rect rect, Paint paint})> clearedPixels = _glyphPixels(
        third,
      );
      expect(clearedPixels, isNotEmpty);
      expect(
        clearedPixels.first.paint.color.toARGB32(),
        _firstGlyphArgb(cleared, Rgba8.fromHexColor('#0000FF')),
      );
      expect(monaco.tokenizers.getColorMap(), vsMap);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
