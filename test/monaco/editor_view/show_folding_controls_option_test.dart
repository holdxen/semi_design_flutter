// `editor.showFoldingControls` widget tests (`always` / `never` / `mouseover`).
//
// Upstream references (VS Code bfbf12b35b9 = 1.148.0):
//  * `src/vs/editor/contrib/folding/browser/foldingDecorations.ts:34-85,114-162`
//    (`getDecorationOption`, `NO_CONTROLS_*` vs `COLLAPSED_*` / `EXPANDED_*`);
//  * `src/vs/editor/contrib/folding/browser/folding.css:5-31,33-46`
//    (`.margin-view-overlays:hover .codicon`, collapsed opacity 1,
//    `alwaysShowFoldIcons`, `.inline-folded:after` `\22EF`, `.folded-background`);
//  * `src/vs/editor/browser/viewParts/margin/margin.ts` and
//    `src/vs/editor/common/config/editorOptions.ts:3047-3069` (`.margin` strip =
//    `contentLeft`: glyph margin + line numbers + line decorations);
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollWidget.ts:189-208,`
//    `282-300,537-568` (`_lineNumbersDomNode` width `contentLeft`, hover
//    listeners only for `mouseover`, `_renderFoldingIconForLine` never branch).
//
// NOTE: The widget tests in this file require `/tmp/wave170-aj-semi.diff`
// (`lib/src/monaco/editor_view/semi_code_editor.dart` hunks) to be applied.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_glyph_margin.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';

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

const List<FoldingRegion> _regions = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 3),
  FoldingRegion(startLine: 5, endLine: 6, isCollapsed: true),
];

Finder _foldToggle(int startLine) =>
    find.byKey(ValueKey<String>('monaco-fold-toggle-$startLine'));

Finder _foldToggleOpacity(int startLine) =>
    find.byKey(ValueKey<String>('monaco-fold-toggle-visible-$startLine'));

double _foldIconOpacity(WidgetTester tester, int startLine) {
  return tester.widget<Opacity>(_foldToggleOpacity(startLine)).opacity;
}

double _stickyFoldIconOpacity(WidgetTester tester, int line) {
  return tester
      .widget<Opacity>(
        find.byKey(ValueKey<String>('monaco-sticky-fold-visible-$line')),
      )
      .opacity;
}

List<EditorDecoration> _lineDecorations(WidgetTester tester) {
  final MonacoEditorView view = tester.widget<MonacoEditorView>(
    find.byType(MonacoEditorView),
  );
  return view.decorations
      .where((EditorDecoration d) => d.kind == EditorDecorationKind.line)
      .toList();
}

/// Hovers the mouse pointer at [position] (no buttons pressed) and pumps a
/// frame so `MouseRegion` enter/exit callbacks rebuild the editor.
Future<void> _hover(WidgetTester tester, Offset position) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(pointer.hover(position));
  await tester.pump();
}

Finder _stickyMarginHoverFinder() =>
    find.byKey(const ValueKey<String>('monaco-sticky-fold-controls-hover'));

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('main gutter folding controls', () {
    Future<MonacoEditorController> pumpEditor(
      WidgetTester tester, {
      required MonacoEditorOptions options,
      List<FoldingRegion> regions = _regions,
      String text = 'a\nb\nc\nd\ne\nf\ng\nh',
      EditorScrollState? scroll,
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
            foldingRegions: regions,
            scrollState: scroll,
          ),
        ),
      );
      await tester.pump();
      return controller;
    }

    testWidgets(
      'always keeps expanded and collapsed icons opaque without hover',
      (WidgetTester tester) async {
        await pumpEditor(
          tester,
          options: MonacoEditorOptions(
            showFoldingControls: MonacoShowFoldingControls.always,
            glyphMargin: true,
          ),
        );
        expect(_foldIconOpacity(tester, 1), 1);
        expect(_foldIconOpacity(tester, 5), 1);
        expect(_foldToggle(1), findsOneWidget);
        expect(_foldToggle(5), findsOneWidget);

        // Icons are interactive like upstream codicons (`cursor: pointer`).
        await tester.tap(_foldToggle(1));
        await tester.pump();
        final Set<int> lines = tester
            .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
            .map((EditorLineWidget w) => w.line.lineNumber)
            .toSet();
        expect(
          lines,
          isNot(contains(2)),
          reason: 'tapping chevron collapses 1..3',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'never renders no fold icon or hover region but keeps inline ⋯ and folded background',
      (WidgetTester tester) async {
        await pumpEditor(
          tester,
          options: MonacoEditorOptions(
            showFoldingControls: MonacoShowFoldingControls.never,
            glyphMargin: true,
          ),
        );

        expect(_foldToggle(1), findsNothing);
        expect(_foldToggle(5), findsNothing);
        expect(_foldToggleOpacity(1), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('monaco-fold-controls-hover')),
          findsNothing,
        );

        // Upstream NO_CONTROLS_COLLAPSED_HIGHLIGHTED_RANGE_DECORATION keeps:
        // 1) hidden lines (5..6 collapsed hides line 6 → 7 visible rows);
        // 2) `afterContentClassName: 'inline-folded'` (`⋯`);
        // 3) `className: 'folded-background'`.
        final Set<int> visibleLines = tester
            .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
            .map((EditorLineWidget w) => w.line.lineNumber)
            .toSet();
        expect(visibleLines, <int>{1, 2, 3, 4, 5, 7, 8});

        final Finder placeholder = find.byKey(
          const ValueKey<String>('monaco-inline-fold-placeholder-5'),
        );
        expect(placeholder, findsOneWidget);
        expect(
          tester
              .widget<Text>(
                find.descendant(of: placeholder, matching: find.byType(Text)),
              )
              .data,
          '\u22EF',
          reason: 'folding.css `.inline-folded:after { content: "\\22EF" }`',
        );

        final List<EditorDecoration> highlights = _lineDecorations(tester);
        expect(highlights, hasLength(1));
        expect(highlights.single.range.startLineNumber, 5);
        expect(
          highlights.single.color,
          MonacoThemes.vs.semiTheme.colorOrNull('editor.foldBackground'),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'never with foldingHighlight false keeps inline ⋯ but drops fold background',
      (WidgetTester tester) async {
        await pumpEditor(
          tester,
          options: MonacoEditorOptions(
            showFoldingControls: MonacoShowFoldingControls.never,
            foldingHighlight: false,
          ),
        );
        expect(_foldToggle(5), findsNothing);
        expect(
          find.byKey(
            const ValueKey<String>('monaco-inline-fold-placeholder-5'),
          ),
          findsOneWidget,
          reason:
              'NO_CONTROLS_COLLAPSED_RANGE_DECORATION still has inline-folded',
        );
        expect(_lineDecorations(tester), isEmpty);
      },
    );

    testWidgets(
      'mouseover reveals expanded icons when hovering the glyph margin and hides on leave',
      (WidgetTester tester) async {
        await pumpEditor(
          tester,
          options: MonacoEditorOptions(
            showFoldingControls: MonacoShowFoldingControls.mouseover,
            glyphMargin: true,
          ),
        );

        final Rect glyphRect = tester.getRect(find.byType(EditorGlyphMargin));
        final Rect gutterRect = tester.getRect(
          find.byType(EditorLineNumberGutter),
        );
        expect(_foldIconOpacity(tester, 1), 0);
        expect(_foldIconOpacity(tester, 5), 1);

        // Hover region must span the entire `.margin-view-overlays` strip:
        // glyph margin + line numbers + line decorations, flush with content.
        final Rect hoverRect = tester.getRect(
          find.byKey(const ValueKey<String>('monaco-fold-controls-hover')),
        );
        expect(hoverRect.left, closeTo(glyphRect.left, 0.01));
        expect(
          hoverRect.width,
          closeTo(glyphRect.width + gutterRect.width, 0.01),
        );
        expect(hoverRect.right, closeTo(gutterRect.right, 0.01));
        expect(
          hoverRect.right,
          closeTo(tester.getTopLeft(find.byType(MonacoEditorView)).dx, 0.01),
        );

        // Point strictly inside glyphMargin (left of line-number gutter) —
        // excluded by the old `left: leftInset + glyphWidth` hover region.
        final Offset glyphMarginPoint = Offset(
          (glyphRect.left + glyphRect.right) / 2,
          glyphRect.top + 8,
        );
        expect(glyphMarginPoint.dx, lessThan(gutterRect.left));
        expect(glyphMarginPoint.dx, greaterThanOrEqualTo(glyphRect.left));

        await _hover(tester, glyphMarginPoint);
        expect(
          _foldIconOpacity(tester, 1),
          1,
          reason:
              'hovering glyph margin triggers `.margin-view-overlays:hover`',
        );
        expect(_foldIconOpacity(tester, 5), 1);

        // Move into main text area (past `contentLeft`) → icons auto-hide.
        final Offset textPoint =
            tester.getTopLeft(find.byType(MonacoEditorView)) +
            const Offset(80, 40);
        await _hover(tester, textPoint);
        expect(_foldIconOpacity(tester, 1), 0);
        expect(_foldIconOpacity(tester, 5), 1);
      },
    );

    testWidgets(
      'glyphMargin and lineNumbers on/off combinations align hover and icon to margin strip',
      (WidgetTester tester) async {
        for (final bool glyphMargin in <bool>[true, false]) {
          for (final MonacoLineNumbers lineNumbers in <MonacoLineNumbers>[
            MonacoLineNumbers.on,
            MonacoLineNumbers.off,
          ]) {
            await pumpEditor(
              tester,
              options: MonacoEditorOptions(
                glyphMargin: glyphMargin,
                lineNumbers: lineNumbers,
                showFoldingControls: MonacoShowFoldingControls.mouseover,
                minimap: false,
              ),
            );
            expect(
              tester.takeException(),
              isNull,
              reason:
                  'no overflow/negative offsets for glyphMargin=$glyphMargin lineNumbers=$lineNumbers',
            );

            final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
            final double contentLeft = tester
                .getTopLeft(find.byType(MonacoEditorView))
                .dx;
            final double expectedStripWidth =
                (glyphMargin ? _expectedGlyphWidth(tester) : 0) +
                (lineNumbers == MonacoLineNumbers.off
                    ? tester
                          .getSize(
                            find.byKey(
                              const ValueKey<String>(
                                'monaco-line-decorations-margin',
                              ),
                            ),
                          )
                          .width
                    : tester
                          .getSize(find.byType(EditorLineNumberGutter))
                          .width);

            final Rect hoverRect = tester.getRect(
              find.byKey(const ValueKey<String>('monaco-fold-controls-hover')),
            );
            expect(hoverRect.left, closeTo(editorRect.left, 0.01));
            expect(hoverRect.width, closeTo(expectedStripWidth, 0.01));
            expect(hoverRect.right, closeTo(contentLeft, 0.01));

            final Rect iconRect = tester.getRect(_foldToggleOpacity(1));
            expect(iconRect.width, 16);
            expect(iconRect.right, closeTo(contentLeft, 0.01));

            // Hovering inside the reserved line-decorations strip reveals
            // expanded icons; moving past contentLeft hides them.
            await _hover(tester, Offset(contentLeft - 6, editorRect.top + 8));
            expect(_foldIconOpacity(tester, 1), 1);
            await _hover(tester, Offset(contentLeft + 40, editorRect.top + 8));
            expect(_foldIconOpacity(tester, 1), 0);
          }
        }
      },
    );

    testWidgets(
      'minimap on left places hover strip after minimap at glyph margin start',
      (WidgetTester tester) async {
        await pumpEditor(
          tester,
          options: MonacoEditorOptions(
            minimap: true,
            glyphMargin: true,
            showFoldingControls: MonacoShowFoldingControls.mouseover,
            extraOptions: const <String, Object?>{
              'minimap': <String, Object?>{'side': 'left'},
            },
          ),
        );

        final Rect minimapRect = tester.getRect(find.byType(EditorMinimap));
        final Rect glyphRect = tester.getRect(find.byType(EditorGlyphMargin));
        final double contentLeft = tester
            .getTopLeft(find.byType(MonacoEditorView))
            .dx;
        final Rect hoverRect = tester.getRect(
          find.byKey(const ValueKey<String>('monaco-fold-controls-hover')),
        );
        expect(glyphRect.left, closeTo(minimapRect.right, 0.01));
        expect(hoverRect.left, closeTo(minimapRect.right, 0.01));
        expect(hoverRect.right, closeTo(contentLeft, 0.01));

        final Rect iconRect = tester.getRect(_foldToggleOpacity(1));
        final double lineNumberGutterWidth = tester
            .getSize(find.byType(EditorLineNumberGutter))
            .width;
        expect(
          iconRect.left,
          closeTo(
            minimapRect.right + glyphRect.width + lineNumberGutterWidth - 16,
            0.01,
          ),
        );

        // Hovering over the left minimap itself does not hover the margin strip.
        await _hover(
          tester,
          Offset(minimapRect.center.dx, minimapRect.top + 8),
        );
        expect(_foldIconOpacity(tester, 1), 0);

        // Hovering the glyph margin after the minimap does reveal them.
        await _hover(tester, Offset(glyphRect.center.dx, glyphRect.top + 8));
        expect(_foldIconOpacity(tester, 1), 1);
      },
    );
  });

  group('sticky scroll folding controls', () {
    const String nestedText =
        'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';
    const List<FoldingRegion> stickyFolds = <FoldingRegion>[
      FoldingRegion(startLine: 1, endLine: 8),
      FoldingRegion(startLine: 2, endLine: 7),
    ];

    Future<void> pumpSticky(
      WidgetTester tester,
      MonacoShowFoldingControls mode, {
      bool glyphMargin = false,
    }) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: nestedText,
        options: MonacoEditorOptions(
          stickyScroll: true,
          glyphMargin: glyphMargin,
          showFoldingControls: mode,
        ),
      );
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            scrollState: scroll,
            foldingRegions: stickyFolds,
          ),
        ),
      );
      await tester.pump();
      scroll.setScrollPosition(top: 100);
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-sticky-scroll')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('monaco-sticky-line-2')),
        findsOneWidget,
        reason: 'row 2 must be sticky for the multi-row reveal assertions',
      );
    }

    testWidgets(
      'sticky always shows expanded fold icons opaque without hover',
      (WidgetTester tester) async {
        await pumpSticky(tester, MonacoShowFoldingControls.always);
        expect(
          find.byKey(const ValueKey<String>('monaco-sticky-fold-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('monaco-sticky-fold-2')),
          findsOneWidget,
        );
        expect(_stickyFoldIconOpacity(tester, 1), 1);
        expect(_stickyFoldIconOpacity(tester, 2), 1);
      },
    );

    testWidgets('sticky never creates no sticky fold icon widgets', (
      WidgetTester tester,
    ) async {
      await pumpSticky(tester, MonacoShowFoldingControls.never);
      // Upstream `_renderFoldingIconForLine` returns undefined for 'never',
      // so no invisible `StickyFoldingIcon` DOM node is appended.
      expect(
        find.byKey(const ValueKey<String>('monaco-sticky-fold-1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('monaco-sticky-fold-2')),
        findsNothing,
      );
    });

    testWidgets(
      'sticky mouseover reveals all icons on margin strip hover, not on row text hover',
      (WidgetTester tester) async {
        await pumpSticky(
          tester,
          MonacoShowFoldingControls.mouseover,
          glyphMargin: true,
        );

        expect(
          find.byKey(const ValueKey<String>('monaco-sticky-fold-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('monaco-sticky-fold-2')),
          findsOneWidget,
        );
        expect(_stickyFoldIconOpacity(tester, 1), 0);
        expect(_stickyFoldIconOpacity(tester, 2), 0);

        final Rect stripRect = tester.getRect(_stickyMarginHoverFinder());
        final Rect glyphRect = tester.getRect(find.byType(EditorGlyphMargin));
        // Sticky host starts after any left minimap (minimap off here → 0),
        // so its margin strip aligns with the editor's glyph margin.
        expect(stripRect.left, closeTo(glyphRect.left, 0.01));
        expect(
          stripRect.width,
          closeTo(
            glyphRect.width +
                tester.getSize(find.byType(EditorLineNumberGutter)).width,
            0.01,
          ),
        );

        // Hover row 2's TEXT area (past the sticky margin strip):
        // upstream `.sticky-line-content:hover` only changes background;
        // `_lineNumbersDomNode` listeners do not fire → icons stay hidden.
        final double rowHeight = tester
            .getSize(find.byKey(const ValueKey<String>('monaco-sticky-line-2')))
            .height;
        final Offset row2TextPoint = Offset(
          stripRect.right + 60,
          stripRect.top + rowHeight * 1.5,
        );
        await _hover(tester, row2TextPoint);
        expect(
          _stickyFoldIconOpacity(tester, 2),
          0,
          reason: 'hovering sticky text must not reveal fold icons (only margin hover does)',
        );

        // Hover inside the sticky glyph margin (top of the strip):
        // upstream `_lineNumbersDomNode` MOUSE_ENTER → `_setFoldingIconsVisibility(true)`
        // reveals ALL sticky fold icons across rows simultaneously.
        await _hover(tester, Offset(stripRect.left + 4, stripRect.top + 6));
        expect(_stickyFoldIconOpacity(tester, 1), 1);
        expect(_stickyFoldIconOpacity(tester, 2), 1);

        // Leave the sticky margin strip → MOUSE_LEAVE hides expanded icons again.
        await _hover(tester, const Offset(900, 900));
        expect(_stickyFoldIconOpacity(tester, 1), 0);
        expect(_stickyFoldIconOpacity(tester, 2), 0);
      },
    );
  });
}

double _expectedGlyphWidth(WidgetTester tester) =>
    tester.getSize(find.byType(EditorGlyphMargin)).width;
