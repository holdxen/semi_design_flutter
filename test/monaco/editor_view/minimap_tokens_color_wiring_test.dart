// Minimap wiring for `MinimapTokensColorTracker` (MON-F-59).
//
// Upstream `browser/viewParts/minimap/minimap.ts`:
//   * `Minimap` constructor :933 —
//       `this.tokensColorTracker = MinimapTokensColorTracker.getInstance()`;
//   * `MinimapOptions` constructor :153 —
//       `this.defaultBackgroundColor = tokensColorTracker.getColor(
//        ColorId.DefaultBackground)`;
//   * `MinimapOptions._getMinimapBackground` :158-164 — theme
//       `minimap.background` if set, else the tracker's default background;
//   * `minimap.ts:2011-2012` — the section header fill uses the resolved
//       minimap background at 70% alpha;
//   * `minimap.ts:2178` — `useLighterFont = tokensColorTracker.backgroundIsLight()`;
//   * `minimap.ts:2358-2385` — token glyphs are painted with
//       `colorTracker.getColor(tokens.getForeground(tokenIndex))`.
//
// The port's minimap is still a bar map (`editor_minimap.dart` paints one
// `colors.foreground` bar per sampled line), so it cannot consume per-token
// colour ids yet. What it can consume — and what these tests pin — is the
// resolved background: with an optional tracker the widget/painter read
// `ColorId.DefaultBackground` (falling back to `colors.background` when the
// table has no colour), listen to the tracker's `onDidChange`, and repaint when
// a `changedColorMap` event rebuilds the table.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/minimap_tokens_color_tracker.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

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

MinimapPainter _painter(
  Document document, {
  MinimapTokensColorTracker? tracker,
}) => MinimapPainter(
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
  tokensColorTracker: tracker,
  // These tests pin the solid token-run / foreground-bar renderer; the glyph
  // renderer (`renderCharacters: true`, the upstream default) is covered by
  // `minimap_character_rendering_test.dart`.
  renderCharacters: false,
);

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

Color _colorOf(WidgetTester tester) => tester
    .widget<ColoredBox>(
      find.descendant(
        of: find.byType(EditorMinimap),
        matching: find.byType(ColoredBox),
      ),
    )
    .color;

Future<void> _pumpMinimap(
  WidgetTester tester, {
  MinimapTokensColorTracker? tracker,
}) async {
  final Document document = Document.create(
    List<String>.generate(100, (int i) => 'line $i').join('\n'),
  );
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
            colors: SemiCodeTheme.vs.colors,
            tokensColorTracker: tracker,
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('MinimapPainter with a MinimapTokensColorTracker', () {
    test('paints the tracker DefaultBackground and keeps the line bars', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      registry.setColorMap(<String?>[null, '#FF0000', '#123456']);
      final MinimapTokensColorTracker tracker = MinimapTokensColorTracker(
        registry,
      );
      addTearDown(tracker.dispose);
      final Document document = Document.create('alpha\nbeta');
      addTearDown(document.dispose);

      final _RectRecorder recorder = _RectRecorder();
      _painter(document, tracker: tracker).paint(recorder, const Size(84, 200));

      // Upstream minimap canvas background = tracker's DefaultBackground when
      // the theme sets no `minimap.background` (`minimap.ts:158-164`).
      expect(recorder.rects.first.rect, const Rect.fromLTWH(0, 0, 84, 200));
      expect(recorder.rects.first.paint.color.toARGB32(), 0xFF123456);

      // Upstream `_renderLine` starts `dx` at `MINIMAP_GUTTER_WIDTH` (8)
      // (`minimap.ts:2353`), so every solid run starts there.
      final List<({Rect rect, Paint paint})> bars = recorder.rects
          .where((({Rect rect, Paint paint}) r) => r.rect.left == 8)
          .toList();
      expect(bars, isNotEmpty);
      // The bar is the foreground blended `0.5 * (foregroundAlpha / 255)`
      // into that resolved background (`minimapCharRenderer.ts:103`).
      expect(
        bars.first.paint.color.toARGB32(),
        _blockArgb(
          SemiCodeTheme.vs.colors.foreground.toARGB32() & 0xFFFFFF,
          bgRgb: 0x123456,
        ),
      );
    });

    test('falls back to colors.background when the tracker has no default '
        'background (no map / short map)', () {
      for (final List<String?>? map in <List<String?>?>[
        null,
        <String?>[null],
        <String?>[null, '#FF0000'],
      ]) {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry();
        registry.setColorMap(map);
        final MinimapTokensColorTracker tracker = MinimapTokensColorTracker(
          registry,
        );
        addTearDown(tracker.dispose);
        final Document document = Document.create('alpha\nbeta');
        addTearDown(document.dispose);

        final _RectRecorder recorder = _RectRecorder();
        _painter(
          document,
          tracker: tracker,
        ).paint(recorder, const Size(84, 200));

        // With a tracker the painter always fills its background; when the
        // table has no default background it falls back to colors.background
        // (upstream `MinimapOptions._getMinimapBackground`'s default).
        expect(recorder.rects.first.rect, const Rect.fromLTWH(0, 0, 84, 200));
        expect(
          recorder.rects.first.paint.color.toARGB32(),
          SemiCodeTheme.vs.colors.background.toARGB32(),
        );
        expect(
          recorder.rects.where(
            (({Rect rect, Paint paint}) r) =>
                r.rect.left == 8 && r.rect.top == 0,
          ),
          isNotEmpty,
        );
      }
    });

    test('without a tracker the painter is unchanged (no background rect)', () {
      final Document document = Document.create('alpha\nbeta');
      addTearDown(document.dispose);
      final _RectRecorder recorder = _RectRecorder();

      _painter(document).paint(recorder, const Size(84, 200));

      expect(
        recorder.rects.where(
          (({Rect rect, Paint paint}) r) => r.rect.left == 0,
        ),
        isEmpty,
      );
      // No tracker → no background fill, so the first rect is the fallback
      // foreground bar, at upstream's `MINIMAP_GUTTER_WIDTH` (`:2353`).
      expect(recorder.rects.first.rect.left, 8);
    });

    test('shouldRepaint sees an in-place tracker colour-map rebuild', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      registry.setColorMap(<String?>[null, '#FF0000', '#FFFFFF']);
      final MinimapTokensColorTracker tracker = MinimapTokensColorTracker(
        registry,
      );
      addTearDown(tracker.dispose);
      final Document document = Document.create('alpha\nbeta');
      addTearDown(document.dispose);

      final MinimapPainter before = _painter(document, tracker: tracker);
      final MinimapPainter same = _painter(document, tracker: tracker);
      expect(same.shouldRepaint(before), isFalse);
      expect(before.tokensRevision, isNotNull);

      registry.setColorMap(<String?>[null, '#FF0000', '#000000']);
      final MinimapPainter after = _painter(document, tracker: tracker);

      expect(after.shouldRepaint(before), isTrue);
      expect(after.tokensRevision, tracker.revision);
      expect(tracker.revision, before.tokensRevision! + 1);
    });
  });

  group('EditorMinimap widget wiring', () {
    testWidgets('background follows the tracker DefaultBackground and rebuilds '
        'on changedColorMap', (WidgetTester tester) async {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      registry.setColorMap(<String?>[null, '#FF0000', '#123456']);
      final MinimapTokensColorTracker tracker = MinimapTokensColorTracker(
        registry,
      );
      addTearDown(tracker.dispose);

      await _pumpMinimap(tester, tracker: tracker);

      expect(_colorOf(tester), const Color(0xFF123456));
      MinimapPainter painter() =>
          tester
                  .widget<CustomPaint>(
                    find.byKey(const ValueKey<String>('monaco-minimap')),
                  )
                  .painter!
              as MinimapPainter;
      expect(painter().tokensColorTracker, same(tracker));
      expect(painter().tokensRevision, tracker.revision);

      // `LanguageTokenizationRegistry.setColorMap` -> `changedColorMap` ->
      // tracker `onDidChange` -> ListenableBuilder rebuild -> new background.
      registry.setColorMap(<String?>[null, '#FF0000', '#000000']);
      await tester.pump();

      expect(tracker.revision, 2);
      expect(_colorOf(tester), const Color(0xFF000000));
      expect(painter().tokensRevision, 2);

      // A changedLanguages-only event (register) leaves both untouched.
      int rebuilds = 0;
      registry.addChangeListener((TokenizationSupportChangedEvent event) {
        if (event.changedColorMap) rebuilds++;
      });
      registry.handleChange(<String>['json']);
      await tester.pump();
      expect(_colorOf(tester), const Color(0xFF000000));
      expect(tracker.revision, 2);
      expect(rebuilds, 0);
    });

    testWidgets('with a tracker whose map is null the background falls back '
        'to colors.background', (WidgetTester tester) async {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      final MinimapTokensColorTracker tracker = MinimapTokensColorTracker(
        registry,
      );
      addTearDown(tracker.dispose);

      await _pumpMinimap(tester, tracker: tracker);

      expect(_colorOf(tester), SemiCodeTheme.vs.colors.background);
    });

    testWidgets('without a tracker the background is colors.background '
        '(pre-existing behaviour)', (WidgetTester tester) async {
      await _pumpMinimap(tester);

      expect(_colorOf(tester), SemiCodeTheme.vs.colors.background);
      final CustomPaint paint = tester.widget<CustomPaint>(
        find.byKey(const ValueKey<String>('monaco-minimap')),
      );
      final MinimapPainter painter = paint.painter! as MinimapPainter;
      expect(painter.tokensColorTracker, isNull);
      expect(painter.tokensRevision, isNull);
    });

    testWidgets('setColorMap(null) resets the table without notifying, so the '
        'minimap only picks up the reset on its next rebuild', (
      WidgetTester tester,
    ) async {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      registry.setColorMap(<String?>[null, '#FF0000', '#123456']);
      final MinimapTokensColorTracker tracker = MinimapTokensColorTracker(
        registry,
      );
      addTearDown(tracker.dispose);
      final Document document = Document.create('line 1\nline 2');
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
                colors: SemiCodeTheme.vs.colors,
                tokensColorTracker: tracker,
              ),
            ),
          ),
        ),
      );
      expect(_colorOf(tester), const Color(0xFF123456));

      // Upstream `_updateColorMap`'s null branch returns before firing
      // onDidChange: the table resets (revision bumps) but nothing is notified.
      registry.setColorMap(null);
      await tester.pump();
      expect(tracker.revision, 2);
      expect(tracker.getColor(ColorId.defaultBackground), Rgba8.empty);
      expect(_colorOf(tester), const Color(0xFF123456)); // stale, not rebuilt

      // The next rebuild that does happen (a scroll notification) rebuilds the
      // painter from the reset table: it repaints the background fallback
      // `colors.background`. (`ColoredBox` itself is only rebuilt by a tracker
      // notification, so the painter's full-size background is what covers it.)
      scroll.setScrollPosition(top: 10);
      await tester.pump();
      final MinimapPainter resetPainter =
          tester
                  .widget<CustomPaint>(
                    find.byKey(const ValueKey<String>('monaco-minimap')),
                  )
                  .painter!
              as MinimapPainter;
      expect(resetPainter.tokensRevision, 2);
      final _RectRecorder recorder = _RectRecorder();
      resetPainter.paint(recorder, const Size(84, 200));
      expect(
        recorder.rects.first.paint.color.toARGB32(),
        SemiCodeTheme.vs.colors.background.toARGB32(),
      );
    });
  });
}
