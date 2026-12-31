// Host strip-width allocation (`SemiCodeEditor._minimapWidth`) vs upstream
// `_computeMinimapLayout`'s `minimapCharWidth` math (MON-F-59 residual).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `common/config/editorOptions.ts:2899-2906` — the base advance:
//     `minimapCharWidth = minimapScale / pixelRatio`, `minimapWidthMultiplier
//     = 1`; `minimapScale` starts at `_computeMinimapScale(configuredScale,
//     pixelRatio)` (`:2833-2838`, `pixelRatio == 1` in the port).
//   * `common/config/editorOptions.ts:2908-2976` — the `fill`/`fit` branch:
//     `ratio > 1` samples the document and forces `minimapScale = 1`,
//     `minimapLineHeight = 1`, `minimapCharWidth = minimapScale / pixelRatio`
//     (`:2922-2927`); otherwise `fill` (or a `fit` that outgrows the editor)
//     recomputes `minimapLineHeight = min(lineHeight * pixelRatio, max(1,
//     floor(1 / desiredRatio)))`, `minimapScale = min(configured + 1, max(1,
//     floor(minimapLineHeight / baseCharHeight)))`, and only then
//     `minimapWidthMultiplier = min(2, minimapScale / configuredMinimapScale)`
//     (`:2960-2961`) with `minimapCharWidth = minimapScale / pixelRatio /
//     minimapWidthMultiplier` (`:2963`). The advance therefore depends on the
//     editor height and the view line count — the inputs the host has only in
//     `build`.
//   * `common/config/editorOptions.ts:2978-2992` — the width equation (all
//     modes, no lower floor):
//     `minimapMaxWidth = floor(minimapMaxColumn * minimapCharWidth)`;
//     `minimapWidth = min(minimapMaxWidth, max(0, floor(((remainingWidth -
//     verticalScrollbarWidth - 2) * minimapCharWidth) /
//     (typicalHalfwidthCharacterWidth + minimapCharWidth))) +
//     MINIMAP_GUTTER_WIDTH)`.
//   * `common/config/editorOptions.ts:3071` — `remainingWidth = outerWidth -
//     glyphMarginWidth - lineNumbersWidth - lineDecorationsWidth`, i.e. the
//     editor width minus the glyph margin and the gutter the Row reserves.
//   * `common/config/editorOptions.ts:3110-3113` — `contentWidth =
//     remainingWidth - minimapLayout.minimapWidth`, so the text view, the
//     find-bar inset and the sticky overlays all consume the same number.
//
// These tests pin:
//   * the default `proportional` path stays byte-identical (`minimapCharWidth`
//     = configured scale, the equation above, no `viewportColumn` shortcut);
//   * `fill`/`fit` allocate the strip with the layout's recomputed advance
//     (scale drop, sampling at 1px, `widthMultiplier` bump), not with the
//     configured `editor.minimap.scale`;
//   * the widget's painter layout (`MinimapPainter.layoutInfoFor`) and the
//     host's Row slot cannot disagree;
//   * `side` left/right, the find-bar inset and the text-view width consume
//     the one strip width;
//   * upstream has no 40px floor (`editorOptions.ts:2992`), so a narrow editor
//     keeps the exact (sub-40) equation result;
//   * `minimapLeft` (`editorOptions.ts:2999`) is reported in the **editor's**
//     space on both sides — `0` on the left, `outerWidth - minimapWidth -
//     verticalScrollbarWidth` on the right, over `env.outerWidth` (`:3017`) —
//     not over the one-strip Row slot the widget is laid out in;
//   * with the Find view zone reserved (`find.addExtraSpaceOnTop`, upstream
//     default `true`) the layout still uses `layout.height` = the editor
//     height (`minimap.ts:131`, `editorOptions.ts:3126`), so the host's
//     strip allocation and the painter's `fill`/`fit` advance cannot flip
//     against each other;
//   * the strip itself behaves like upstream's absolutely positioned
//     sibling of the view zones (`view.ts:279` band inside `_linesContent`
//     vs `view.ts:290` node in the overflow guard, `minimap.ts:1322` +
//     `:1537-1539`): with the band open it stays at the editor's top and
//     full `layout.height` (no `band`-px shift, no `band`-px clip of the
//     fill/fit rows), on both sides, while the text view, the find-bar
//     inset, `getLayoutInfo().minimap` and the strip's own hit area keep
//     the one strip width;
//   * `scrollbar.verticalScrollbarSize` (the OPTION, `editorOptions.ts:
//     3042`, upstream default 14 `:4317`) feeds the width equation's
//     `remainingWidth - verticalScrollbarWidth - 2` (`:2991-2992`),
//     `minimapLeft` (`:2999`) and the find bar's `maxRight = 2 *
//     verticalScrollbarWidth + minimapWidth` (`overlayWidgets.ts:183`):
//     a non-default value moves the strip, the default stays
//     byte-identical.
//
// Upstream reference for the Find band (`contrib/find/browser/findWidget.ts`
// + `browser/viewParts/minimap/minimap.ts`): the band is a
// `FindWidgetViewZone(0)` inside the scrollable lines content
// (`findWidget.ts:219-227`, added to `_linesContent` at `view.ts:276`), while
// the minimap DOM node is a sibling of the scrollable element in the overflow
// guard (`view.ts:290`) and `_applyLayout` only ever sets its `left`, `width`
// and `height` (`minimap.ts:1536-1539`) from `MinimapOptions`:
// `minimapHeight = layoutInfo.height` (`minimap.ts:131`), i.e.
// `env.outerHeight` (`editorOptions.ts:3126`). The band therefore never
// changes the minimap's height.

import 'dart:math' as math;

import 'package:flutter/material.dart' hide Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';

const ValueKey<String> _minimapKey = ValueKey<String>('monaco-minimap');

EditorMinimap _minimap(WidgetTester tester) =>
    tester.widget<EditorMinimap>(find.byType(EditorMinimap));

MinimapPainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byKey(_minimapKey)).painter!
        as MinimapPainter;

Widget _host(Widget child, {double width = 500, double height = 240}) =>
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, height: height, child: child),
          ),
        ),
      ),
    );

String _lines(int count) =>
    List<String>.generate(count, (int i) => 'line $i').join('\n');

/// The Row's gutter column: `EditorLineNumberGutter.width` is the host's
/// `_gutterWidth()` while line numbers render, the
/// `monaco-line-decorations-margin` column carries it when they do not.
double _gutterWidth(WidgetTester tester) {
  final Finder gutter = find.byType(EditorLineNumberGutter);
  if (gutter.evaluate().isNotEmpty) {
    return tester.widget<EditorLineNumberGutter>(gutter).width;
  }
  return tester
      .getSize(
        find.byKey(const ValueKey<String>('monaco-line-decorations-margin')),
      )
      .width;
}

/// The painter's own upstream layout for the box the widget actually got —
/// the widget side of the host/painter agreement.
MinimapLayoutInfo _painterLayout(WidgetTester tester) =>
    _painter(tester).layoutInfoFor(tester.getSize(find.byKey(_minimapKey)));

/// `editorOptions.ts:2991-2992` restated from measured host inputs:
/// `min(min(floor(maxColumn * minimapCharWidth), max(0, floor(((remainingWidth
/// - verticalScrollbarWidth - 2) * minimapCharWidth) /
/// (typicalHalfwidthCharacterWidth + minimapCharWidth))) +
/// MINIMAP_GUTTER_WIDTH))`, with `remainingWidth = outerWidth -
/// glyphMarginWidth - lineNumbersWidth - lineDecorationsWidth`
/// (`editorOptions.ts:3071`) and `verticalScrollbarWidth =
/// scrollbar.verticalScrollbarSize` (`editorOptions.ts:3042`, default 14
/// `:4317`). No floor: upstream has none.
double _expectedWidth(
  WidgetTester tester, {
  required double minimapCharWidth,
  int maxColumn = kMinimapMaxColumn,
  bool glyphMargin = false,
  double verticalScrollbarWidth = 14,
}) {
  final double totalWidth = tester.getSize(find.byType(SemiCodeEditor)).width;
  final double gutterWidth = _gutterWidth(tester);
  final double glyphWidth = glyphMargin
      ? tester
            .widget<EditorMinimap>(find.byType(EditorMinimap))
            .metrics!
            .lineHeight
      : 0;
  final double charWidth = _painter(tester).metrics!.charWidth;
  final double remaining =
      totalWidth - gutterWidth - glyphWidth - verticalScrollbarWidth - 2;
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
  String? text,
  MonacoEditorOptions? options,
  double width = 500,
  double height = 240,
  EditorScrollState? scrollState,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text ?? 'const x = 1;',
    options: options ?? MonacoEditorOptions(fontSize: 14, lineHeight: 20),
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(controller: controller, scrollState: scrollState),
      width: width,
      height: height,
    ),
  );
  await tester.pump();
  return controller;
}

/// A nested `editor.minimap` override (`extraOptions['minimap']`), the shape
/// upstream's `editor.minimap` table has.
MonacoEditorOptions _minimapOptions(
  Map<String, Object?> minimap, {
  bool scrollBeyondLastLine = true,
}) => MonacoEditorOptions(
  fontSize: 14,
  lineHeight: 20,
  scrollBeyondLastLine: scrollBeyondLastLine,
  extraOptions: <String, Object?>{
    'minimap': <String, Object?>{...minimap},
  },
);

/// `editor.scrollbar.verticalScrollbarSize` as a nested `extraOptions`
/// override — the upstream-shaped `editor.scrollbar` table
/// (`editorOptions.ts:4349-4352`), read by `SemiCodeEditor._scrollbarSize`
/// (`_scrollbarOption` override first, `editorOptions.ts:4379` clamp).
MonacoEditorOptions _verticalScrollbarOptions(
  double verticalScrollbarSize, {
  Map<String, Object?>? minimap,
}) => MonacoEditorOptions(
  fontSize: 14,
  lineHeight: 20,
  extraOptions: <String, Object?>{
    if (minimap != null) 'minimap': <String, Object?>{...minimap},
    'scrollbar': <String, Object?>{
      'verticalScrollbarSize': verticalScrollbarSize,
    },
  },
);

/// Opens the Find widget with upstream's default `find.addExtraSpaceOnTop`
/// (`findWidget.ts:284-286`), which reserves the band above the viewpart
/// (`findWidget.ts:217-227,649-653`).
Future<void> showFind(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  expect(
    controller.executeCommand('editor.actions.findWithArgs', <String, Object?>{
      'searchString': 'line',
    }),
    isTrue,
  );
  await tester.pump();
  await tester.pump();
  expect(
    find.byKey(const ValueKey<String>('monaco-find-search')),
    findsOneWidget,
  );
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

  group('host strip width follows _computeMinimapLayout minimapCharWidth', () {
    testWidgets(
      'proportional (default): minimapCharWidth = configured scale and the '
      'upstream equation is unchanged',
      (WidgetTester tester) async {
        await _pumpEditor(tester);

        final MinimapLayoutInfo layout = _painterLayout(tester);
        expect(layout.size, MinimapSize.proportional);
        expect(layout.minimapScale, kMinimapDefaultScale);
        // `editorOptions.ts:2905`: proportional never divides by a multiplier.
        expect(layout.minimapCharWidth, kMinimapDefaultScale.toDouble());
        expect(layout.minimapWidthMultiplier, 1);

        final EditorMinimap minimap = _minimap(tester);
        expect(
          minimap.width,
          _expectedWidth(tester, minimapCharWidth: layout.minimapCharWidth),
        );
        // Byte-identical default: `remainingWidth = 500 - 96 - 14 - 2 = 388`,
        // the test font advances 14px per character, so upstream's equation
        // gives `floor(388 / (14 + 1)) + 8 = 33` (capped at 120). Before
        // wave181 the port's 40px floor masked it at 40.
        expect(minimap.width, 33);
        expect(minimap.width, lessThanOrEqualTo(kMinimapMaxColumn));
        expect(_painter(tester).width, minimap.width);
      },
    );

    testWidgets(
      'fill: the layout drops the scale below the configured one, so the Row '
      'slot is allocated with that smaller advance',
      (WidgetTester tester) async {
        // 100 lines in a 240px editor: `desiredRatio = (100 + extraAfter) /
        // 240 > 1/6`, so `minimapLineHeight = floor(1 / desiredRatio) < 2 *
        // configured` and `minimapScale` falls below the configured 3
        // (`editorOptions.ts:2950-2959`) — `minimapCharWidth` follows the
        // layout (`:2963`), not `editor.minimap.scale`.
        await _pumpEditor(
          tester,
          text: _lines(100),
          options: _minimapOptions(<String, Object?>{
            'size': 'fill',
            'scale': 3,
          }),
        );

        final MinimapLayoutInfo layout = _painterLayout(tester);
        expect(layout.size, MinimapSize.fill);
        expect(layout.minimapHeightIsEditorHeight, isTrue);
        expect(layout.minimapIsSampling, isFalse);
        expect(layout.minimapScale, 1);
        expect(layout.minimapCharWidth, 1);

        final EditorMinimap minimap = _minimap(tester);
        expect(minimap.scale, 3, reason: 'the configured option is unchanged');
        final double expected = _expectedWidth(
          tester,
          minimapCharWidth: layout.minimapCharWidth,
        );
        expect(minimap.width, expected);
        // The old approximation advanced by the configured scale (3) and is
        // strictly wider — the gap this suite closes.
        expect(
          minimap.width,
          lessThan(_expectedWidth(tester, minimapCharWidth: 3.toDouble())),
        );
      },
    );

    testWidgets(
      'fill sampling: minimapCharWidth is 1 whatever the configured scale is',
      (WidgetTester tester) async {
        // 400 lines do not fit even at 1px rows: `ratio > 1` samples the
        // document and upstream forces `minimapScale = 1`,
        // `minimapCharWidth = minimapScale / pixelRatio` (`:2922-2927`).
        await _pumpEditor(
          tester,
          text: _lines(400),
          options: _minimapOptions(<String, Object?>{
            'size': 'fill',
            'scale': 3,
          }),
        );

        final MinimapLayoutInfo layout = _painterLayout(tester);
        expect(layout.minimapIsSampling, isTrue);
        expect(layout.minimapScale, 1);
        expect(layout.minimapCharWidth, 1);

        final EditorMinimap minimap = _minimap(tester);
        expect(
          minimap.width,
          _expectedWidth(tester, minimapCharWidth: layout.minimapCharWidth),
        );
        expect(
          minimap.width,
          lessThan(_expectedWidth(tester, minimapCharWidth: 3.toDouble())),
        );
      },
    );

    testWidgets(
      "fill's widthMultiplier bump still advances by the configured scale",
      (WidgetTester tester) async {
        // 40 lines: `minimapLineHeight = floor(1 / desiredRatio) = 4`, so the
        // layout bumps `minimapScale` 1 → 2 and `minimapWidthMultiplier =
        // min(2, 2 / 1) = 2` (`editorOptions.ts:2959-2961`); the advance stays
        // `minimapScale / minimapWidthMultiplier = 1` (`:2963`).
        await _pumpEditor(
          tester,
          text: _lines(40),
          options: _minimapOptions(<String, Object?>{'size': 'fill'}),
        );

        final MinimapLayoutInfo layout = _painterLayout(tester);
        expect(layout.minimapIsSampling, isFalse);
        expect(layout.minimapScale, 2);
        expect(layout.minimapWidthMultiplier, 2);
        expect(layout.minimapCharWidth, 1);

        final EditorMinimap minimap = _minimap(tester);
        expect(
          minimap.width,
          _expectedWidth(tester, minimapCharWidth: layout.minimapCharWidth),
        );
      },
    );

    testWidgets('fit that stays fit keeps the configured scale advance', (
      WidgetTester tester,
    ) async {
      // 3 lines at `baseCharHeight * configured scale` = 6px per row fit in
      // the 240px editor, so `fit` does not become `fill`
      // (`editorOptions.ts:2932-2945`) and `minimapCharWidth` stays
      // `minimapScale / pixelRatio` (`:2905`).
      await _pumpEditor(
        tester,
        text: _lines(3),
        options: _minimapOptions(<String, Object?>{'size': 'fit', 'scale': 3}),
      );

      final MinimapLayoutInfo layout = _painterLayout(tester);
      expect(layout.size, MinimapSize.fit);
      expect(layout.minimapHeightIsEditorHeight, isFalse);
      expect(layout.minimapScale, 3);
      expect(layout.minimapCharWidth, 3);

      final EditorMinimap minimap = _minimap(tester);
      expect(
        minimap.width,
        _expectedWidth(tester, minimapCharWidth: layout.minimapCharWidth),
      );
    });

    testWidgets(
      'maxColumn caps the strip at floor(maxColumn * layout advance)',
      (WidgetTester tester) async {
        // The scale-dropping fill above, with a 24-column cap: the cap is
        // `24 * minimapCharWidth` (`editorOptions.ts:2991`) — 24 with the
        // layout advance of 1, 72 with the configured scale the host used.
        await _pumpEditor(
          tester,
          text: _lines(100),
          options: _minimapOptions(<String, Object?>{
            'size': 'fill',
            'scale': 3,
            'maxColumn': 24,
          }),
        );

        final MinimapLayoutInfo layout = _painterLayout(tester);
        expect(layout.minimapCharWidth, 1);

        final EditorMinimap minimap = _minimap(tester);
        expect(minimap.maxColumn, 24);
        expect(
          minimap.width,
          _expectedWidth(
            tester,
            minimapCharWidth: layout.minimapCharWidth,
            maxColumn: 24,
          ),
        );
        expect(minimap.width, 24);
      },
    );
  });

  group('painter layout and the host Row slot cannot disagree', () {
    for (final Map<String, Object?> minimap in <Map<String, Object?>>[
      <String, Object?>{},
      <String, Object?>{'size': 'fill', 'scale': 3},
      <String, Object?>{'size': 'fit', 'scale': 2},
    ]) {
      for (final String side in <String>['right', 'left']) {
        testWidgets('size/side $minimap side=$side', (
          WidgetTester tester,
        ) async {
          await _pumpEditor(
            tester,
            text: _lines(100),
            options: _minimapOptions(<String, Object?>{
              ...minimap,
              'side': side,
            }),
          );

          final EditorMinimap minimapWidget = _minimap(tester);
          final MinimapLayoutInfo layout = _painterLayout(tester);
          // The painter resolved the layout from the box it got; the host
          // allocated the Row slot from the same inputs.
          expect(layout.minimapWidth, minimapWidget.width);
          expect(
            minimapWidget.width,
            _expectedWidth(
              tester,
              minimapCharWidth: layout.minimapCharWidth,
              maxColumn: minimapWidget.maxColumn,
            ),
          );
          // The strip sits at `minimapLeft` (`editorOptions.ts:2999`) and
          // overlays the text view's right end; the view itself runs to the
          // editor edge like upstream's scrollable element
          // (`editorScrollbar.ts:104-117`).
          final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
          final Rect stripRect = tester.getRect(find.byKey(_minimapKey));
          expect(stripRect.width, closeTo(minimapWidget.width, 0.01));
          expect(
            stripRect.left,
            closeTo(
              side == 'left'
                  ? editorRect.left
                  : editorRect.right - 14 - minimapWidget.width,
              0.01,
            ),
          );
          expect(
            tester.getSize(find.byType(MonacoEditorView)).width,
            closeTo(
              editorRect.width -
                  _gutterWidth(tester) -
                  (side == 'left' ? minimapWidget.width : 0),
              0.01,
            ),
          );
          // `minimapLeft` mirrors upstream's placement (`:2999`) in the
          // editor's space on **both** sides: `0` on the left,
          // `outerWidth - minimapWidth - verticalScrollbarWidth` on the right
          // (`outerWidth` = `env.outerWidth`, `:3017`).
          expect(
            layout.minimapLeft,
            closeTo(
              side == 'left' ? 0 : editorRect.width - minimapWidget.width - 14,
              0.01,
            ),
          );
        });
      }
    }
  });

  group('consumers keep one strip width', () {
    testWidgets(
      'the Find bar inset and the side-left shifts use the fill strip width',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          // 100 lines so the `fill` layout drops the scale (see above) and the
          // strip width carries the fill advance, not the configured one.
          text: 'foo bar\n${_lines(99)}',
          options: _minimapOptions(<String, Object?>{
            'size': 'fill',
            'scale': 3,
            'side': 'left',
          }),
        );

        final EditorMinimap minimap = _minimap(tester);
        final MinimapLayoutInfo layout = _painterLayout(tester);
        expect(layout.minimapCharWidth, 1);
        expect(
          minimap.width,
          _expectedWidth(tester, minimapCharWidth: layout.minimapCharWidth),
        );

        final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
        final Rect stripRect = tester.getRect(find.byKey(_minimapKey));
        expect(stripRect.left, closeTo(editorRect.left, 0.01));
        // The gutter and the text view start after the leading strip.
        final double gutterWidth = _gutterWidth(tester);
        expect(
          tester.getTopLeft(find.byType(EditorLineNumberGutter)).dx,
          closeTo(editorRect.left + minimap.width, 0.01),
        );
        expect(
          tester.getSize(find.byType(MonacoEditorView)).width,
          closeTo(editorRect.width - gutterWidth - minimap.width, 0.01),
        );

        // `OverlayWidgets._renderWidget`: `maxRight = 2 *
        // verticalScrollbarWidth + minimapWidth` (`overlayWidgets.ts:183-196`),
        // independent of `side`.
        expect(
          controller.executeCommand(
            'editor.actions.findWithArgs',
            <String, Object?>{'searchString': 'foo'},
          ),
          isTrue,
        );
        await tester.pump();
        await tester.pump();
        final Finder search = find.byKey(
          const ValueKey<String>('monaco-find-search'),
        );
        expect(search, findsOneWidget);
        final Rect bar = tester.getRect(
          find.ancestor(of: search, matching: find.byType(Material)).last,
        );
        expect(
          bar.right,
          closeTo(editorRect.right - 2 * 14 - minimap.width, 0.01),
        );
      },
    );
  });

  group('no 40px floor (upstream editorOptions.ts:2992 has none)', () {
    testWidgets('a narrow editor keeps the exact sub-40 equation result', (
      WidgetTester tester,
    ) async {
      // 150px wide: `remainingWidth - 14 - 2` is small enough that the
      // equation lands below 40px; upstream clamps only against
      // `minimapMaxWidth`, never against a floor.
      await _pumpEditor(tester, width: 150);

      final MinimapLayoutInfo layout = _painterLayout(tester);
      expect(layout.minimapCharWidth, kMinimapDefaultScale.toDouble());

      final EditorMinimap minimap = _minimap(tester);
      final double expected = _expectedWidth(
        tester,
        minimapCharWidth: layout.minimapCharWidth,
      );
      expect(expected, lessThan(40));
      expect(minimap.width, expected);
      expect(_painter(tester).width, minimap.width);
      // The strip still fits before the gutter and leaves the text view a
      // positive width.
      expect(
        tester.getSize(find.byType(MonacoEditorView)).width,
        greaterThan(0),
      );
    });
  });

  group('minimapLeft is editor space (editorOptions.ts:2999)', () {
    for (final String side in <String>['right', 'left']) {
      testWidgets('side=$side: minimapLeft uses the editor outer width', (
        WidgetTester tester,
      ) async {
        await _pumpEditor(
          tester,
          text: _lines(100),
          options: _minimapOptions(<String, Object?>{
            'size': 'fill',
            'scale': 3,
            'side': side,
          }),
        );

        final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
        final EditorMinimap minimapWidget = _minimap(tester);
        final MinimapLayoutInfo layout = _painterLayout(tester);

        // `editorOptions.ts:2999`:
        // `minimapLeft = minimapSide === 'left' ? 0 : outerWidth -
        // minimapWidth - verticalScrollbarWidth`, over the *editor's*
        // `outerWidth` (`:3017` `const outerWidth = env.outerWidth | 0`).
        // The widget is laid out in a one-strip-wide Row slot, so before this
        // gap the right side evaluated `strip - strip - 14` and reported -14.
        expect(
          layout.minimapLeft,
          closeTo(
            side == 'left' ? 0 : editorRect.width - minimapWidget.width - 14,
            0.01,
          ),
        );
        // On the right the editor-space invariant any consumer of
        // `minimapLeft` relies on holds: the strip's right edge is the
        // vertical scrollbar's left edge (`minimapLeft + minimapWidth + 14 ==
        // outerWidth`). On the left the strip starts at the editor's left
        // edge, so `minimapLeft` is 0 instead.
        if (side == 'right') {
          expect(
            layout.minimapLeft + layout.minimapWidth + 14,
            closeTo(editorRect.width, 0.01),
          );
        } else {
          expect(layout.minimapLeft, 0);
        }
        // The painter now carries the editor's outer width rather than the
        // Row slot (`minimap.ts:131` reads `layoutInfo`, whose `minimapLeft`
        // comes from `EditorLayoutInfo.minimap`).
        expect(_painter(tester).outerWidth, editorRect.width);
        // ... while the strip keeps its one-strip width at `minimapLeft`
        // (`editorOptions.ts:2999`), one scrollbar width short of the
        // editor's edge.
        final Rect stripRect = tester.getRect(find.byKey(_minimapKey));
        expect(stripRect.width, closeTo(minimapWidget.width, 0.01));
        expect(
          stripRect.left,
          closeTo(
            side == 'left'
                ? editorRect.left
                : editorRect.right - 14 - minimapWidget.width,
            0.01,
          ),
        );
      });
    }

    testWidgets(
      'a strip press still scrolls: the pointer path is unaffected by the '
      'editor-space outer size',
      (WidgetTester tester) async {
        // `_handlePointerDown` resolves the line under the press from the
        // mapping the same `layoutInfo` feeds (`editor_minimap.dart:2048`,
        // the `viewLineAtY` call at `:2120`), so plumbing the editor outer
        // width/height into the layout must not move it.
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        await _pumpEditor(tester, text: _lines(200), scrollState: scroll);
        final Rect stripRect = tester.getRect(find.byKey(_minimapKey));
        expect(scroll.scrollTop, 0);
        // Near the bottom of the strip, outside the slider thumb: the plain
        // "centre the line under the pointer" path.
        await tester.tapAt(Offset(stripRect.center.dx, stripRect.bottom - 20));
        await tester.pump();
        expect(scroll.scrollTop, greaterThan(0));
      },
    );
  });

  group('find band open: the layout keeps layout.height (minimap.ts:131)', () {
    testWidgets(
      'the painter resolves the height the host allocated the strip with',
      (WidgetTester tester) async {
        // 45 lines, `fill` + `scale: 2` in the 500x240 harness: at the full
        // editor height `floor(1 / desiredRatio) = 4` → `minimapScale = 2`
        // → advance 2 (`editorOptions.ts:2950-2963`); at the band-shortened
        // box (240 - 46) it is 3 → scale 1 → advance 1. The host allocates
        // from the editor height, so the painter must resolve the same.
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          text: _lines(45),
          options: _minimapOptions(<String, Object?>{
            'size': 'fill',
            'scale': 2,
          }),
        );
        final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
        await showFind(tester, controller);

        // The band really is reserved here, so the case is not vacuous: the
        // first row starts below the Find bar (the strip itself can no
        // longer prove it — as upstream's absolute sibling, `view.ts:290`,
        // it stays at full `layout.height` whatever zone is reserved).
        final double rowTop = tester
            .getTopLeft(find.byType(EditorLineNumberGutter))
            .dy;
        expect(rowTop, greaterThan(editorRect.top));
        // `minimap.ts:131` + `:1322`: the node keeps `layout.height` at the
        // editor's top — no `band`-px shift, no `band`-px clip.
        final Rect stripRect = tester.getRect(find.byKey(_minimapKey));
        expect(stripRect.top, closeTo(editorRect.top, 0.01));
        expect(stripRect.height, closeTo(editorRect.height, 0.01));

        final MinimapLayoutInfo layout = _painterLayout(tester);
        // `minimap.ts:131` `this.minimapHeight = layoutInfo.height`, i.e.
        // `env.outerHeight` (`editorOptions.ts:3126` `height: outerHeight`):
        // the Find view zone lives inside the scrollable lines content
        // (`findWidget.ts:219-227`, `view.ts:276`) while the minimap node is
        // its sibling in the overflow guard (`view.ts:290`) and `_applyLayout`
        // only sets its left/width/height (`minimap.ts:1536-1539`).
        expect(layout.minimapHeight, closeTo(editorRect.height, 0.01));
        expect(
          layout.minimapCharWidth,
          2,
          reason: 'the advance the host allocated the strip with',
        );
        expect(
          _minimap(tester).width,
          _expectedWidth(tester, minimapCharWidth: layout.minimapCharWidth),
        );
      },
    );

    testWidgets(
      'no line count in the fill scale-flip window disagrees with the host',
      (WidgetTester tester) async {
        // `floor(1 / desiredRatio)` — and with it `minimapScale`/
        // `minimapCharWidth` (`editorOptions.ts:2950-2963`) — steps at
        // different heights for `240` and for `240 - band`, so for some line
        // counts the painter resolved advance 1 while the host allocated the
        // strip with 2 (n = 42..48 in this harness). The wave181 host/painter
        // `computeMinimapLayout` agreement must survive the band.
        for (int n = 40; n <= 50; n++) {
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
          final MonacoEditorController controller = await _pumpEditor(
            tester,
            text: _lines(n),
            options: _minimapOptions(<String, Object?>{
              'size': 'fill',
              'scale': 2,
              'side': n.isEven ? 'right' : 'left',
            }),
          );
          await showFind(tester, controller);

          final MinimapLayoutInfo layout = _painterLayout(tester);
          expect(
            _minimap(tester).width,
            _expectedWidth(tester, minimapCharWidth: layout.minimapCharWidth),
            reason: 'fill scale flip at $n lines with the find band open',
          );
        }
      },
    );
  });

  group('find band open: the strip is an absolute sibling (view.ts:290)', () {
    // Upstream keeps the Find band inside the scrollable lines content
    // (`view.ts:279`) and the minimap node a sibling of the scrollable
    // element in the overflow guard (`view.ts:290`), absolutely positioned
    // (`minimap.ts:1322`) with only `left`/`width`/`height` ever written
    // (`minimap.ts:1537-1539`): the band's shift and height never reach the
    // strip. The port's strip used to live inside `_findBandHost`'s
    // band-shifted Row, so with `find.addExtraSpaceOnTop` it was `band` px
    // lower and `band` px shorter than the editor.
    for (final String side in <String>['right', 'left']) {
      testWidgets(
        'side=$side: strip top == editor top and height == layout.height',
        (WidgetTester tester) async {
          final MonacoEditorController controller = await _pumpEditor(
            tester,
            text: _lines(45),
            options: _minimapOptions(<String, Object?>{
              'size': 'fill',
              'scale': 2,
              'side': side,
            }),
          );
          final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
          await showFind(tester, controller);

          // The band really is reserved (otherwise the case would be
          // vacuous): the first row starts below the Find bar.
          final double rowTop = tester
              .getTopLeft(find.byType(EditorLineNumberGutter))
              .dy;
          expect(rowTop, greaterThan(editorRect.top));

          final Rect stripRect = tester.getRect(find.byKey(_minimapKey));
          expect(stripRect.top, closeTo(editorRect.top, 0.01));
          expect(stripRect.height, closeTo(editorRect.height, 0.01));
          expect(stripRect.bottom, closeTo(editorRect.bottom, 0.01));
          // The strip's x is `minimapLeft` on both sides
          // (`editorOptions.ts:2999`).
          final double stripWidth = _minimap(tester).width;
          expect(stripRect.width, closeTo(stripWidth, 0.01));
          expect(
            stripRect.left,
            closeTo(
              side == 'left'
                  ? editorRect.left
                  : editorRect.right - 14 - stripWidth,
              0.01,
            ),
          );
          // The text view reaches the editor edge with the band open or not
          // (`editorScrollbar.ts:104-117`); on the left the leading slot
          // still shifts it.
          expect(
            tester.getSize(find.byType(MonacoEditorView)).width,
            closeTo(
              editorRect.width -
                  _gutterWidth(tester) -
                  (side == 'left' ? stripWidth : 0),
              0.01,
            ),
          );
        },
      );
    }

    for (final String size in <String>['fill', 'fit']) {
      testWidgets('$size content fits the strip box (no band clip)', (
        WidgetTester tester,
      ) async {
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          text: _lines(45),
          options: _minimapOptions(<String, Object?>{'size': size, 'scale': 2}),
        );
        final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
        await showFind(tester, controller);

        final Rect stripRect = tester.getRect(find.byKey(_minimapKey));
        final MinimapLayoutInfo layout = _painterLayout(tester);
        // The rows are laid out for `layout.height` (`minimap.ts:131`) …
        expect(layout.minimapHeight, closeTo(editorRect.height, 0.01));
        // … and the painter draws them from the strip's top: while the strip
        // was band-shifted they ran past its band-shortened box (`fit`: 240
        // rows-px vs a 194px box here; `fill`: 224 vs 194) and the bottom
        // `band` px of fill/fit content was clipped.
        expect(layout.minimapCanvasInnerHeight, greaterThan(0));
        expect(
          layout.minimapCanvasInnerHeight,
          lessThanOrEqualTo(stripRect.height + 0.01),
        );
        expect(stripRect.bottom, closeTo(editorRect.bottom, 0.01));
      });
    }

    for (final String side in <String>['right', 'left']) {
      testWidgets('find closed: side=$side strip spans the editor', (
        WidgetTester tester,
      ) async {
        await _pumpEditor(
          tester,
          options: _minimapOptions(<String, Object?>{'side': side}),
        );
        final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
        final Rect stripRect = tester.getRect(find.byKey(_minimapKey));
        expect(stripRect.top, closeTo(editorRect.top, 0.01));
        expect(stripRect.height, closeTo(editorRect.height, 0.01));
      });
    }

    testWidgets(
      'getLayoutInfo().minimap, the find-bar inset and a strip press stay '
      'consistent with the band open',
      (WidgetTester tester) async {
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          text: _lines(200),
          scrollState: scroll,
        );
        final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
        final double stripWidth = _minimap(tester).width;
        await showFind(tester, controller);

        // `getLayoutInfo()` keeps reporting the pre-band editor geometry
        // (`editorOptions.ts:3126-3129`), whatever the zone reserves.
        final info = tester
            .state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor))
            .getLayoutInfo();
        expect(info.height, closeTo(editorRect.height, 0.01));
        expect(info.minimap.minimapWidth, closeTo(stripWidth, 0.01));
        expect(
          info.minimap.minimapLeft,
          closeTo(editorRect.width - stripWidth - 14, 0.01),
        );

        // `OverlayWidgets._renderWidget`: `maxRight = 2 *
        // verticalScrollbarWidth + minimapWidth` (`overlayWidgets.ts:183`),
        // one scrollbar width left of the strip on the right.
        final Rect bar = tester.getRect(
          find
              .ancestor(
                of: find.byKey(const ValueKey<String>('monaco-find-search')),
                matching: find.byType(Material),
              )
              .last,
        );
        expect(
          bar.right,
          closeTo(editorRect.right - 2 * 14 - stripWidth, 0.01),
        );

        // The strip's own hit area still reaches its bottom edge with the
        // band open: a press near the bottom scrolls (`_handlePointerDown`).
        final Rect stripRect = tester.getRect(find.byKey(_minimapKey));
        expect(stripRect.top, closeTo(editorRect.top, 0.01));
        await tester.tapAt(Offset(stripRect.center.dx, stripRect.bottom - 20));
        await tester.pump();
        expect(scroll.scrollTop, greaterThan(0));
      },
    );
  });

  group('verticalScrollbarSize feeds the width equation (editorOptions.ts:'
      '3042)', () {
    // Upstream reads the OPTION wherever the layout needs the vertical
    // scrollbar's width: `const verticalScrollbarWidth =
    // scrollbar.verticalScrollbarSize` (`editorOptions.ts:3042`) feeds the
    // width equation's `remainingWidth - verticalScrollbarWidth - 2`
    // (`:2991-2992`), `minimapLeft` (`:2999`) and — through
    // `layoutInfo.verticalScrollbarWidth` (`:3071,3139`) — the find bar's
    // `maxRight = 2 * verticalScrollbarWidth + minimapWidth`
    // (`overlayWidgets.ts:183,54`). The upstream default is 14
    // (`editorOptions.ts:4317`), so every default value stays
    // byte-identical; a non-default `editor.scrollbar.verticalScrollbarSize`
    // must move all three.

    testWidgets('a non-default verticalScrollbarSize moves the strip width', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(tester, options: _verticalScrollbarOptions(100));
      final MinimapLayoutInfo layout = _painterLayout(tester);
      expect(layout.minimapCharWidth, kMinimapDefaultScale.toDouble());

      final EditorMinimap minimap = _minimap(tester);
      // `remainingWidth - verticalScrollbarWidth - 2` with the OPTION (100):
      // `500 - 96 - 100 - 2 = 302` → `floor(302 / (14 + 1)) + 8 = 28`.
      final double expected = _expectedWidth(
        tester,
        minimapCharWidth: layout.minimapCharWidth,
        verticalScrollbarWidth: 100,
      );
      expect(expected, 28);
      expect(minimap.width, expected);
      // The literal-14 equation ignores the option and reports 33 — the
      // gap this test closes.
      expect(
        _expectedWidth(tester, minimapCharWidth: layout.minimapCharWidth),
        33,
      );
      expect(_painter(tester).width, minimap.width);
    });

    testWidgets('the default (14) stays byte-identical', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(tester);
      final EditorMinimap minimap = _minimap(tester);
      expect(minimap.width, 33);
      expect(
        minimap.width,
        _expectedWidth(
          tester,
          minimapCharWidth: kMinimapDefaultScale.toDouble(),
        ),
      );
      final MinimapLayoutInfo layout = _painterLayout(tester);
      expect(layout.minimapLeft, closeTo(500 - 33 - 14, 0.01));
      expect(_painter(tester).width, minimap.width);
    });

    testWidgets(
      'painter minimapLeft and getLayoutInfo().minimap read the option',
      (WidgetTester tester) async {
        await _pumpEditor(tester, options: _verticalScrollbarOptions(100));
        final info = tester
            .state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor))
            .getLayoutInfo();
        final MinimapLayoutInfo layout = _painterLayout(tester);

        // `editorOptions.ts:2999` over the option's width, on both sides of
        // the host/painter agreement: the port's own
        // `EditorLayoutInfoComputer` already reads the option
        // (`editor_layout_info.dart:806,752`).
        expect(layout.minimapWidth, closeTo(info.minimap.minimapWidth, 0.01));
        expect(layout.minimapLeft, closeTo(info.minimap.minimapLeft, 0.01));
        expect(
          layout.minimapLeft,
          closeTo(500 - layout.minimapWidth - 100, 0.01),
        );
      },
    );

    testWidgets('the find-bar inset reads the option (overlayWidgets.ts:183)', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: 'foo bar\nfoo',
        options: _verticalScrollbarOptions(
          100,
          minimap: <String, Object?>{'size': 'proportional'},
        ),
      );
      final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
      final double stripWidth = _minimap(tester).width;
      await showFind(tester, controller);

      final Rect bar = tester.getRect(
        find
            .ancestor(
              of: find.byKey(const ValueKey<String>('monaco-find-search')),
              matching: find.byType(Material),
            )
            .last,
      );
      expect(bar.right, closeTo(editorRect.right - 2 * 100 - stripWidth, 0.01));
    });
  });
}
