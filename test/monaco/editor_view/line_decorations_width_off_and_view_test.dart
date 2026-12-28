// `lineDecorationsWidth` residual consumers (MON-CORE-05):
//  1. `SemiCodeEditor` with `lineNumbers: off` (`MON-F-24` / `MON-CORE-05`).
//  2. Read-only `SemiCodeView` gutter trailing column / `showLineNumbers: false`.
//
// Upstream evidence (`src/vs/editor/common/config/editorOptions.ts`):
//  * `3035`: `showLineNumbers = (options.get(EditorOption.lineNumbers).renderType !== RenderLineNumbersType.Off)`
//  * `3047-3053`:
//    `folding = options.get(EditorOption.folding)`;
//    `showFoldingDecoration = options.get(EditorOption.showFoldingControls) !== 'never'`;
//    `lineDecorationsWidth = options.get(EditorOption.lineDecorationsWidth)`;
//    `if (folding && showFoldingDecoration) lineDecorationsWidth += 16;`
//  * `3055-3059`: `lineNumbersWidth` is 0 when `!showLineNumbers` (else
//    `Math.round(max(lineNumbersDigitCount, lineNumbersMinChars) * maxDigitWidth)`).
//  * `3061-3069`:
//    `glyphMarginWidth = showGlyphMargin ? lineHeight * laneCount : 0`;
//    `lineNumbersLeft = glyphMarginLeft + glyphMarginWidth`;
//    `decorationsLeft = lineNumbersLeft + lineNumbersWidth`;
//    `contentLeft = decorationsLeft + lineDecorationsWidth`.
//  * `3139`: `layoutInfo.decorationsWidth = lineDecorationsWidth`.
//  * `src/vs/editor/browser/viewParts/linesDecorations/linesDecorations.ts:96-98`:
//    margin decoration divs are laid out at `left: decorationsLeft`,
//    `width: decorationsWidth` regardless of `lineNumbers` renderType; fold
//    icons are `firstLineDecorationClassName` inside those divs
//    (`foldingDecorations.ts:39` etc., `folding.css:5-16`).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_glyph_margin.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/font_family.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child, {double width = 600, double height = 300}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

const List<FoldingRegion> _folds = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 3),
];

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required MonacoEditorOptions options,
  String text = 'abcdefgh\nsecond\nthird\nfourth',
  List<FoldingRegion>? foldingRegions,
  EditorScrollState? scrollState,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        foldingRegions: foldingRegions,
        scrollState: scrollState,
      ),
    ),
  );
  await tester.pump();
  return controller;
}

/// Editor-root `contentLeft` measured on the `MonacoEditorView` widget: the
/// port's `MonacoEditorView` owns no gutter and sets `contentLeft: 0` in its
/// local layer geometry (`monaco_editor_view.dart:3886, 3946-3950`), so its
/// left edge is the host's content origin.
double _editorContentLeft(WidgetTester tester) {
  final double editorLeft = tester.getTopLeft(find.byType(SemiCodeEditor)).dx;
  final double viewLeft = tester.getTopLeft(find.byType(MonacoEditorView)).dx;
  return viewLeft - editorLeft;
}

double _viewLeftInSemiCodeView(WidgetTester tester) {
  final double outerLeft = tester.getTopLeft(find.byType(SemiCodeView)).dx;
  final double viewLeft = tester.getTopLeft(find.byType(MonacoEditorView)).dx;
  return viewLeft - outerLeft;
}

EditorLineNumberGutter _viewGutter(WidgetTester tester) =>
    tester.widget<EditorLineNumberGutter>(find.byType(EditorLineNumberGutter));

double _digitWidth({double fontSize = 14}) {
  final ({String family, List<String> fallback}) resolved =
      resolveMonacoFontFamily('monospace');
  return measureDigitWidth(
    fontSize: fontSize,
    fontFamily: resolved.family,
    fontFamilyFallback: resolved.fallback.isEmpty ? null : resolved.fallback,
  );
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('SemiCodeEditor lineNumbers: off contentLeft', () {
    testWidgets(
      'glyphMargin off, folding false reserves exact lineDecorationsWidth '
      'and tracks live changes',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          options: MonacoEditorOptions(
            fontSize: 14,
            fontFamily: 'monospace',
            lineNumbers: MonacoLineNumbers.off,
            glyphMargin: false,
            folding: false,
            minimap: false,
            lineDecorationsWidth: 20,
          ),
        );
        expect(find.byType(EditorLineNumberGutter), findsNothing);
        expect(controller.options.lineNumbersEnabled, isFalse);
        expect(_editorContentLeft(tester), closeTo(20, 1e-6));

        controller.options = controller.options.copyWith(
          lineDecorationsWidth: 40,
        );
        await tester.pump();
        expect(_editorContentLeft(tester), closeTo(40, 1e-6));

        // `'Nch'` resolves against live typicalHalfwidthCharacterWidth
        // (`editorOptions.ts:3446-3470`) through `_lineDecorationsWidth`.
        controller.options = controller.options.copyWith(
          lineDecorationsWidth: '2ch',
        );
        await tester.pump();
        final double measuredCh =
            MonacoEditorOptions.resolveLineDecorationsWidth(
              '2ch',
              typicalHalfwidthCharacterWidth: _editorCharWidth(),
            ).toDouble();
        expect(_editorContentLeft(tester), closeTo(measuredCh, 1e-6));
      },
    );

    testWidgets(
      'glyphMargin on reserves glyphMarginWidth + lineDecorationsWidth',
      (WidgetTester tester) async {
        await _pumpEditor(
          tester,
          options: MonacoEditorOptions(
            lineNumbers: MonacoLineNumbers.off,
            glyphMargin: true,
            folding: false,
            minimap: false,
            lineDecorationsWidth: 30,
          ),
        );
        final double glyphMarginWidth = tester
            .getSize(find.byType(EditorGlyphMargin))
            .width;
        expect(glyphMarginWidth, greaterThan(0));
        expect(
          _editorContentLeft(tester),
          closeTo(glyphMarginWidth + 30, 1e-6),
        );
      },
    );

    testWidgets(
      'folding lane +16 is reserved for always and default mouseover, '
      'omitted for never, and fold icons sit inside that lane',
      (WidgetTester tester) async {
        for (final (MonacoShowFoldingControls mode, double expectedBase)
            in <(MonacoShowFoldingControls, double)>[
              (MonacoShowFoldingControls.always, 20 + 16),
              (MonacoShowFoldingControls.mouseover, 20 + 16),
              (MonacoShowFoldingControls.never, 20),
            ]) {
          await _pumpEditor(
            tester,
            options: MonacoEditorOptions(
              lineNumbers: MonacoLineNumbers.off,
              glyphMargin: false,
              folding: true,
              showFoldingControls: mode,
              minimap: false,
              lineDecorationsWidth: 20,
            ),
            foldingRegions: _folds,
          );
          expect(
            _editorContentLeft(tester),
            closeTo(expectedBase, 1e-6),
            reason: 'showFoldingControls=$mode',
          );

          final Finder iconBox = find.byKey(
            const ValueKey<String>('monaco-fold-toggle-visible-1'),
          );
          final double editorLeft = tester
              .getTopLeft(find.byType(SemiCodeEditor))
              .dx;
          if (mode == MonacoShowFoldingControls.never) {
            // Upstream `showFoldingControls: 'never'` renders no fold icons.
            expect(iconBox, findsNothing);
          } else {
            expect(
              iconBox,
              findsOneWidget,
              reason: 'showFoldingControls=$mode',
            );
            final Rect iconRect = tester.getRect(iconBox);
            // Fold icon occupies the rightmost 16px of `lineDecorationsWidth`
            // (`decorationsLeft = glyphMarginWidth = 0`), flush with `contentLeft`.
            expect(iconRect.left - editorLeft, closeTo(20, 1e-6));
            expect(iconRect.right - editorLeft, closeTo(36, 1e-6));
            expect(
              iconRect.right,
              closeTo(
                tester.getTopLeft(find.byType(MonacoEditorView)).dx,
                1e-6,
              ),
            );
          }
        }
      },
    );

    testWidgets(
      'lineNumbers on still reserves lineNumbersWidth + lineDecorationsWidth '
      'with numbers right-aligned to lineNumbersLeft + lineNumbersWidth',
      (WidgetTester tester) async {
        await _pumpEditor(
          tester,
          options: MonacoEditorOptions(
            lineNumbers: MonacoLineNumbers.on,
            glyphMargin: false,
            folding: false,
            minimap: false,
            lineDecorationsWidth: 20,
          ),
        );
        EditorLineNumberGutter gutter = _viewGutter(tester);
        expect(gutter.padding, closeTo(20, 1e-6));
        expect(_editorContentLeft(tester), closeTo(gutter.width, 1e-6));
        expect(
          _editorContentLeft(tester),
          closeTo((5 * _digitWidth()).roundToDouble() + 20, 1e-6),
        );

        await _pumpEditor(
          tester,
          options: MonacoEditorOptions(
            lineNumbers: MonacoLineNumbers.on,
            glyphMargin: false,
            folding: false,
            minimap: false,
            lineDecorationsWidth: 40,
          ),
        );
        gutter = _viewGutter(tester);
        expect(gutter.padding, closeTo(40, 1e-6));
        expect(_editorContentLeft(tester), closeTo(gutter.width, 1e-6));
        expect(
          _editorContentLeft(tester),
          closeTo((5 * _digitWidth()).roundToDouble() + 40, 1e-6),
        );
      },
    );

    testWidgets(
      'lineNumbers off text origin matches rendered row origin and caret '
      'hit-testing starts at contentLeft (not editor x=0)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          options: MonacoEditorOptions(
            fontSize: 14,
            fontFamily: 'monospace',
            lineNumbers: MonacoLineNumbers.off,
            glyphMargin: false,
            folding: false,
            minimap: false,
            lineDecorationsWidth: 24,
          ),
          text: 'abcdefgh\nsecond line',
        );
        final double editorLeft = tester
            .getTopLeft(find.byType(SemiCodeEditor))
            .dx;
        final double contentLeft = _editorContentLeft(tester);
        expect(contentLeft, closeTo(24, 1e-6));

        final Finder firstRow = find.byType(EditorLineWidget).first;
        final Rect rowRect = tester.getRect(firstRow);
        expect(rowRect.left, closeTo(editorLeft + contentLeft, 1e-6));

        final double charWidth = _editorCharWidth();
        // Tap 2.2 cells into the rendered text (inside glyph index 2) -> column 3.
        await tester.tapAt(
          Offset(rowRect.left + 2.2 * charWidth, rowRect.center.dy),
        );
        await tester.pump();
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 3)),
        );

        // A tap inside the reserved 24px decoration strip (x=12 from editor
        // left) must NOT be treated as text and must not move the caret to
        // column 3.
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 6)),
        ]);
        await tester.pump();
        await tester.tapAt(
          Offset(editorLeft + contentLeft * 0.5, rowRect.center.dy),
        );
        await tester.pump();
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 6)),
        );
      },
    );

    testWidgets(
      'lineNumbers off main text origin matches sticky line textLeft when '
      'stickyScroll is on',
      (WidgetTester tester) async {
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        await _pumpEditor(
          tester,
          options: MonacoEditorOptions(
            lineNumbers: MonacoLineNumbers.off,
            glyphMargin: false,
            folding: true,
            showFoldingControls: MonacoShowFoldingControls.always,
            stickyScroll: true,
            minimap: false,
            lineDecorationsWidth: 18,
          ),
          text: 'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend\nmore',
          scrollState: scroll,
        );
        scroll.setScrollPosition(top: 100);
        await tester.pump();
        expect(_editorContentLeft(tester), closeTo(18 + 16, 1e-6));
        // Sticky row text (`monaco-sticky-line-text-1`) starts after the same
        // `_lineDecorationsWidth` column (18 + 16 = 34), so main content and
        // sticky text share one left edge.
        final double editorLeft = tester
            .getTopLeft(find.byType(SemiCodeEditor))
            .dx;
        final Finder stickyText = find.byKey(
          const ValueKey<String>('monaco-sticky-line-text-1'),
        );
        expect(stickyText, findsOneWidget);
        expect(
          tester.getTopLeft(stickyText).dx - editorLeft,
          closeTo(34, 1e-6),
        );
      },
    );
  });

  group('SemiCodeView lineDecorationsWidth', () {
    testWidgets(
      'default trailing column is 26px (10 + 16 folding) matching legacy '
      'lineNumberPadding 12 * 2 + 2',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _host(const SemiCodeView(text: 'a\nb\nc', minGutterWidth: 1)),
        );
        await tester.pump();
        final EditorLineNumberGutter gutter = _viewGutter(tester);
        expect(gutter.padding, closeTo(26, 1e-6));
        expect(gutter.width, closeTo(5 * _digitWidth() + 26, 1e-6));
        expect(_viewLeftInSemiCodeView(tester), closeTo(gutter.width, 1e-6));
      },
    );

    testWidgets(
      'showLineNumbers false reserves lineDecorationsWidth (+16 folding) '
      'before MonacoEditorView per upstream contentLeft',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _host(
            const SemiCodeView(
              text: 'abc\ndef',
              showLineNumbers: false,
              lineDecorationsWidth: 20,
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(EditorLineNumberGutter), findsNothing);
        expect(_viewLeftInSemiCodeView(tester), closeTo(36, 1e-6));

        await tester.pumpWidget(
          _host(
            const SemiCodeView(
              text: 'abc\ndef',
              showLineNumbers: false,
              lineDecorationsWidth: 40,
            ),
          ),
        );
        await tester.pump();
        expect(_viewLeftInSemiCodeView(tester), closeTo(56, 1e-6));

        // Default `lineDecorationsWidth` = 10 (+16 folding) -> 26px strip.
        await tester.pumpWidget(
          _host(const SemiCodeView(text: 'abc\ndef', showLineNumbers: false)),
        );
        await tester.pump();
        expect(_viewLeftInSemiCodeView(tester), closeTo(26, 1e-6));
      },
    );

    testWidgets(
      'showLineNumbers true passes lineDecorationsWidth (+16 folding) as '
      'gutter trailing padding and widens gutter with it',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _host(
            const SemiCodeView(
              text: 'a\nb\nc',
              lineDecorationsWidth: 20,
              minGutterWidth: 1,
            ),
          ),
        );
        await tester.pump();
        EditorLineNumberGutter gutter = _viewGutter(tester);
        expect(gutter.padding, closeTo(36, 1e-6));
        expect(gutter.width, closeTo(5 * _digitWidth() + 36, 1e-6));
        expect(_viewLeftInSemiCodeView(tester), closeTo(gutter.width, 1e-6));

        await tester.pumpWidget(
          _host(
            const SemiCodeView(
              text: 'a\nb\nc',
              lineDecorationsWidth: '2ch',
              minGutterWidth: 1,
            ),
          ),
        );
        await tester.pump();
        gutter = _viewGutter(tester);
        final double charWidth = _editorCharWidth();
        final double expectedBase =
            MonacoEditorOptions.resolveLineDecorationsWidth(
              '2ch',
              typicalHalfwidthCharacterWidth: charWidth,
            ).toDouble();
        expect(gutter.padding, closeTo(expectedBase + 16, 1e-6));
      },
    );
  });
}

/// Same font description and `charWidth` measurement the editor resolves into
/// `EditorLineMetrics` (`measureCharWidth`, fontSize 14, `'monospace'`).
double _editorCharWidth() {
  final ({String family, List<String> fallback}) resolved =
      resolveMonacoFontFamily('monospace');
  return measureCharWidth(
    fontSize: 14,
    fontFamily: resolved.family,
    fontFamilyFallback: resolved.fallback.isEmpty ? null : resolved.fallback,
  );
}
