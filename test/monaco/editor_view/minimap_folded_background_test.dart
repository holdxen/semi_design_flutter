// Minimap folded background: `FoldingDecorationProvider`'s
// `foldedBackgroundMinimap` inline decoration.
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//  * `src/vs/editor/contrib/folding/browser/foldingDecorations.ts:15-17,26`:
//    `foldBackground = registerColor('editor.foldBackground',
//    transparent(editorSelectionBackground, 0.3) for light/dark, null for
//    high-contrast themes)` and
//    `foldedBackgroundMinimap = { color: themeColorFromId(foldBackground),
//    position: MinimapPosition.Inline }`.
//  * `foldingDecorations.ts:44-47,64-67,82-85`: the minimap option is attached
//    only to the collapsed *highlighted* variants, i.e. collapsed, non-hidden
//    ranges with `showFoldingHighlights` (`editor.foldingHighlight`); hidden
//    nested ranges use `HIDDEN_RANGE_DECORATION` without it.
//  * `src/vs/editor/browser/viewParts/minimap/minimap.ts:1787-1834`
//    (`_renderDecorationsLineHighlights`): an inline minimap decoration fills
//    its whole minimap line range from `MINIMAP_GUTTER_WIDTH` (8) to the right
//    edge with `decorationColor.transparent(0.5)` (alpha multiplied by 0.5),
//    painted over the minimap lines and under section headers/slider.
//
// The port's `EditorMinimap` now takes `foldedBackgroundMinimap` (already
// resolved by `SemiCodeEditor` under the same `folding && foldingHighlight`
// and theme conditions as the editor's `folded-background` strip) plus a
// `foldedLinesRevision` for `shouldRepaint`, and paints the visible collapsed
// fold heads (`ViewLine.isCollapsedFoldStart`) that way.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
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

class _MinimapSource {
  _MinimapSource(String text) {
    model = TextModel.wrap(Document.create(text));
    viewModel = ViewModel(model);
  }

  late final TextModel model;
  late final ViewModel viewModel;

  void dispose() {
    viewModel.dispose();
    model.dispose();
  }
}

Color _foldBackground() =>
    MonacoThemes.vs.semiTheme.colorOrNull('editor.foldBackground')!;

/// Folded-background rects: upstream starts at `MINIMAP_GUTTER_WIDTH` (8) and
/// fills the rest of the minimap width.
List<({Rect rect, Paint paint})> _foldedRects(_RectRecorder recorder) =>
    recorder.rects
        .where(
          (({Rect rect, Paint paint}) r) =>
              r.rect.left == 8 && r.rect.width == 76,
        )
        .toList();

MinimapPainter _painter(
  _MinimapSource source, {
  Color? foldedBackgroundMinimap,
  int foldedLinesRevision = 0,
}) => MinimapPainter(
  document: source.model.document,
  colors: MonacoThemes.vs.semiTheme.colors,
  width: 84,
  height: 100,
  versionId: source.model.getVersionId(),
  scrollTop: 0,
  maxScrollTop: 0,
  contentHeight: 100,
  viewportHeight: 100,
  lineHeight: 20,
  viewModel: source.viewModel,
  foldedBackgroundMinimap: foldedBackgroundMinimap,
  foldedLinesRevision: foldedLinesRevision,
);

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 600, height: 300, child: child),
    ),
  ),
);

EditorMinimap _minimap(WidgetTester tester) =>
    tester.widget<EditorMinimap>(find.byType(EditorMinimap));

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('MinimapPainter foldedBackgroundMinimap', () {
    test('paints the collapsed head row with editor.foldBackground at half alpha', () {
      final _MinimapSource source = _MinimapSource('a\nb\nc\nd\ne\nf');
      addTearDown(source.dispose);
      source.viewModel.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 2, endLine: 4, isCollapsed: true),
      ]);
      final Color foldBackground = _foldBackground();
      final _RectRecorder recorder = _RectRecorder();
      _painter(
        source,
        foldedBackgroundMinimap: foldBackground,
      ).paint(recorder, const Size(84, 100));

      final List<({Rect rect, Paint paint})> folded = _foldedRects(recorder);
      expect(
        folded,
        hasLength(1),
        reason:
            'one inline minimap decoration for the collapsed head; lines 3..4 '
            'are hidden and carry no second highlight',
      );
      final ({Rect rect, Paint paint}) r = folded.single;
      expect(r.rect.left, 8, reason: 'upstream MINIMAP_GUTTER_WIDTH');
      expect(r.rect.width, 76, reason: 'MINIMAP_GUTTER_WIDTH -> right edge');
      expect(r.rect.top, 2, reason: 'head view line 2 at 2px per line');
      expect(r.rect.height, 2, reason: 'minimapLineHeight 2 * scale 1');
      expect(
        r.paint.color.toARGB32(),
        foldBackground.withValues(alpha: foldBackground.a * 0.5).toARGB32(),
        reason:
            'minimap.ts:1815-1823 `decorationColor.transparent(0.5)`; '
            'editor.foldBackground is #ADD6FF at 0.3 alpha in the vs theme',
      );
    });

    test('paints nothing without a foldedBackgroundMinimap colour', () {
      final _MinimapSource source = _MinimapSource('a\nb\nc\nd\ne\nf');
      addTearDown(source.dispose);
      source.viewModel.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 2, endLine: 4, isCollapsed: true),
      ]);
      final _RectRecorder recorder = _RectRecorder();
      _painter(source).paint(recorder, const Size(84, 100));
      expect(
        _foldedRects(recorder),
        isEmpty,
        reason: 'foldingHighlight off / folding off / high-contrast theme',
      );
    });

    test('an expanded range has no folded-background row', () {
      final _MinimapSource source = _MinimapSource('a\nb\nc\nd\ne\nf');
      addTearDown(source.dispose);
      final _RectRecorder recorder = _RectRecorder();
      _painter(
        source,
        foldedBackgroundMinimap: _foldBackground(),
      ).paint(recorder, const Size(84, 100));
      expect(_foldedRects(recorder), isEmpty);
    });

    test('a hidden nested collapsed range is not highlighted separately', () {
      final _MinimapSource source = _MinimapSource('a\nb\nc\nd\ne\nf');
      addTearDown(source.dispose);
      source.viewModel.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 1, endLine: 5, isCollapsed: true),
        const FoldingRegion(startLine: 2, endLine: 3, isCollapsed: true),
      ]);
      final _RectRecorder recorder = _RectRecorder();
      _painter(
        source,
        foldedBackgroundMinimap: _foldBackground(),
      ).paint(recorder, const Size(84, 100));
      final List<({Rect rect, Paint paint})> folded = _foldedRects(recorder);
      expect(
        folded,
        hasLength(1),
        reason:
            'upstream gives the hidden inner range HIDDEN_RANGE_DECORATION '
            '(no minimap option); only the visible head row is highlighted',
      );
      expect(folded.single.rect.top, 0);
    });

    test('folded-background rows keep their own alpha in high-contrast (none)', () {
      // The high-contrast themes register `editor.foldBackground` as null; the
      // host passes no colour. This pins the painter's transparent-colour skip
      // as well: a fully transparent colour paints no rect.
      final _MinimapSource source = _MinimapSource('a\nb\nc\nd\ne\nf');
      addTearDown(source.dispose);
      source.viewModel.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 1, endLine: 2, isCollapsed: true),
      ]);
      final _RectRecorder recorder = _RectRecorder();
      _painter(
        source,
        foldedBackgroundMinimap: const Color(0x00000000),
      ).paint(recorder, const Size(84, 100));
      expect(_foldedRects(recorder), isEmpty);
    });

    test('shouldRepaint follows the folded background colour and revision', () {
      final _MinimapSource source = _MinimapSource('a\nb\nc\nd\ne\nf');
      addTearDown(source.dispose);
      final Color foldBackground = _foldBackground();
      final MinimapPainter base = _painter(source);
      expect(
        _painter(
          source,
          foldedBackgroundMinimap: foldBackground,
        ).shouldRepaint(base),
        isTrue,
        reason: 'enabling foldingHighlight must repaint the minimap',
      );
      expect(
        _painter(
          source,
          foldedBackgroundMinimap: foldBackground,
          foldedLinesRevision: 2,
        ).shouldRepaint(
          _painter(source, foldedBackgroundMinimap: foldBackground),
        ),
        isTrue,
        reason:
            'a fold-state change mutates the shared ViewModel in place, so the '
            'captured revision must force a repaint',
      );
      expect(
        _painter(
          source,
          foldedBackgroundMinimap: foldBackground,
          foldedLinesRevision: 2,
        ).shouldRepaint(
          _painter(
            source,
            foldedBackgroundMinimap: foldBackground,
            foldedLinesRevision: 2,
          ),
        ),
        isFalse,
      );
    });
  });

  group('SemiCodeEditor -> EditorMinimap foldedBackgroundMinimap wiring', () {
    const List<FoldingRegion> collapsedHead = <FoldingRegion>[
      FoldingRegion(startLine: 1, endLine: 3, isCollapsed: true),
    ];

    Future<void> pumpEditor(
      WidgetTester tester,
      MonacoEditorController controller, {
      List<FoldingRegion>? regions = collapsedHead,
      SemiCodeTheme? theme,
    }) async {
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            foldingRegions: regions,
            theme: theme,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('forwards editor.foldBackground when folding + foldingHighlight', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      addTearDown(controller.dispose);
      await pumpEditor(tester, controller);

      final EditorMinimap minimap = _minimap(tester);
      expect(
        minimap.foldedBackgroundMinimap,
        _foldBackground(),
        reason:
            'foldedBackgroundMinimap.color = themeColorFromId(foldBackground)',
      );
      expect(
        minimap.foldedLinesRevision,
        greaterThan(0),
        reason: 'the fold-state revision is captured for shouldRepaint',
      );
    });

    testWidgets('foldingHighlight false withholds the minimap decoration', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
        options: MonacoEditorOptions(foldingHighlight: false),
      );
      addTearDown(controller.dispose);
      await pumpEditor(tester, controller);
      expect(_minimap(tester).foldedBackgroundMinimap, isNull);
    });

    testWidgets('a live foldingHighlight toggle updates the minimap', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      addTearDown(controller.dispose);
      await pumpEditor(tester, controller);
      expect(_minimap(tester).foldedBackgroundMinimap, _foldBackground());

      controller.options = controller.options.copyWith(
        foldingHighlight: false,
      );
      await tester.pump();
      await tester.pump();
      expect(
        _minimap(tester).foldedBackgroundMinimap,
        isNull,
        reason: 'showFoldingHighlights false removes the minimap decoration',
      );

      controller.options = controller.options.copyWith(
        foldingHighlight: true,
      );
      await tester.pump();
      await tester.pump();
      expect(_minimap(tester).foldedBackgroundMinimap, _foldBackground());
    });

    testWidgets('editor.folding off withholds the minimap decoration', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
        options: MonacoEditorOptions(folding: false),
      );
      addTearDown(controller.dispose);
      await pumpEditor(tester, controller);
      expect(_minimap(tester).foldedBackgroundMinimap, isNull);
    });

    testWidgets('high-contrast theme (no editor.foldBackground) withholds it', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      addTearDown(controller.dispose);
      await pumpEditor(
        tester,
        controller,
        theme: MonacoThemes.hcBlack.semiTheme,
      );
      expect(_minimap(tester).foldedBackgroundMinimap, isNull);
    });

    testWidgets('a custom theme editor.foldBackground reaches the minimap', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      addTearDown(controller.dispose);
      final SemiCodeTheme theme = SemiCodeTheme(
        colors: MonacoThemes.vs.semiTheme.colors,
        themeColors: <String, int>{
          ...MonacoThemes.vs.semiTheme.themeColors,
          'editor.foldBackground': 0x33123456,
        },
      );
      await pumpEditor(tester, controller, theme: theme);
      expect(
        _minimap(tester).foldedBackgroundMinimap,
        const Color(0x33123456),
      );
    });

    testWidgets('toggling a fold advances the captured revision', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      addTearDown(controller.dispose);
      await pumpEditor(
        tester,
        controller,
        regions: const <FoldingRegion>[
          FoldingRegion(startLine: 1, endLine: 3),
        ],
      );
      final int before = _minimap(tester).foldedLinesRevision;
      await tester.tap(
        find.byKey(const ValueKey<String>('monaco-fold-toggle-1')),
      );
      await tester.pump();
      expect(
        _minimap(tester).foldedLinesRevision,
        greaterThan(before),
        reason: 'the collapsed head changed; the minimap must repaint',
      );
    });
  });
}
