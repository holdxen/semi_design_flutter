// Sticky click-column hit-testing through the line's character mapping
// (MON-F-55 residual: the port's former `charWidth` approximation).
//
// Upstream `src/vs/editor/contrib/stickyScroll/browser/stickyScrollWidget.ts`:
//
//  * `:360-374` `getEditorPositionFromNode(spanDomNode)` -> a *leaf* token
//    `<span>` resolves to
//    `getColumnOfNodeOffset(renderedStickyLine.characterMapping, spanDomNode, 0)`;
//  * `:466-478` `RenderedStickyLine` builds that `CharacterMapping` by
//    rendering the **tab-expanded** line through `renderViewLine` with
//    `renderWhitespace: 'none'` (`:471`);
//  * `viewLine.ts:746-756` `getColumnOfNodeOffset` maps the DOM position
//    through `characterMapping.getColumn(...)`, i.e. the column of the *first*
//    character of the span the pointer landed in; non-leaf targets (the line
//    container, the empty row tail, the line-number strip) yield no position
//    and `stickyScrollController.ts:312-319` falls back to column 1.
//
// The port has no DOM spans, so `SemiCodeEditor._stickyColumnAtLine` shapes
// the very paragraph the row paints (`_stickySpanTree` / `_stickyDisplayOffset`)
// and floors the pointer into the cell under it, then maps that display offset
// back to the model line (`rawIndexForVisualColumn`) and takes the covering
// `SyntaxSpan`'s first column. These tests pin that contract:
//
//  * tab stops: the row paints the tab-expanded line and a click inside the
//    expanded tab belongs to the *tab's* span (a fixed cell grid resolves the
//    same x to the wrong character);
//  * zero-width combining marks and surrogate-pair emoji: one grapheme is one
//    shaped cell but two UTF-16 code units, so the two mappings disagree;
//  * fullwidth/CJK: the shaped cells must match the main editor's
//    `RenderEditorLine` hit-test for the same content;
//  * `lineNumbers: 'off'` and `scrollWithEditor` horizontal scroll keep the
//    same mapping (text-left and scroll compensation are unchanged).
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart'
    show Grammar, IThemeProvider;

Widget _host(Widget child, {double width = 500, double height = 240}) =>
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

const ValueKey<String> _stickyScrollKey = ValueKey<String>(
  'monaco-sticky-scroll',
);

ValueKey<String> _stickyRowKey(int line) =>
    ValueKey<String>('monaco-sticky-line-$line');
ValueKey<String> _stickyLineTextKey(int line) =>
    ValueKey<String>('monaco-sticky-line-text-$line');

/// `root` + a tab-indented `child` + a body indented *past* the tab stop
/// (8 columns vs the tab's 4) + the two closing lines: the indentation model
/// then keeps rows 1 and 2 sticky at `scrollTop: 100`, exactly like
/// `_nestedText` in the sibling suites. The body must be deeper than the tab,
/// or `child` would be a leaf and never a sticky header.
const String _tabText =
    'root\n\tchild\n        a\n        b\n        c\n        d\n        e\n  end\nend';

/// Line 1 shaped as two graphemes: `a` + U+0301 combining acute (one shaped
/// cell, two UTF-16 code units) and `b`.
const String _graphemeText =
    'a\u0301b\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

/// Line 1: one fullwidth BMP char, one surrogate-pair emoji, one ASCII char.
const String _emojiText =
    '界🙂x\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

class _Harness {
  _Harness(this.controller, this.scroll);

  final MonacoEditorController controller;
  final EditorScrollState scroll;
}

Future<_Harness> _mount(
  WidgetTester tester, {
  required String text,
  MonacoEditorOptions? options,
  SyntaxHighlighter? highlighter,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    // Pinned so the tab math below is deterministic: `detectIndentation`
    // would otherwise guess a tab size from the fixture's 2-space indent.
    options:
        options ??
        MonacoEditorOptions(
          stickyScroll: true,
          detectIndentation: false,
          tabSize: 4,
          // The span fake has no token theme provider; the minimap would
          // reach for it.
          minimap: false,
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
        highlighter: highlighter,
      ),
    ),
  );
  await tester.pump();
  scroll.setScrollPosition(top: 100);
  await tester.pump();
  return _Harness(controller, scroll);
}

/// The row text widget of [line] as painted (tab-expanded, possibly clipped).
Finder _rowText(int line) => find.descendant(
  of: find.byKey(_stickyLineTextKey(line)),
  matching: find.byType(Text),
);

/// The monospace advance of the row's glyphs, measured on the line-number
/// glyph (identical to the text's advance in the test font).
double _cellOf(WidgetTester tester, int line) => tester
    .getSize(
      find.descendant(
        of: find.byKey(_stickyRowKey(line)),
        matching: find.text('$line'),
      ),
    )
    .width;

/// Clicks the sticky row of [line] [contentCell] shaped cells into its text
/// (measured from the row text's own top-left, so `scrollWithEditor`'s
/// translation is already accounted for).
///
/// [advance] is the cell width; it must be passed when the line numbers are
/// off, because then there is no gutter glyph left to measure.
Future<void> _clickAt(
  WidgetTester tester,
  _Harness harness,
  int line,
  double contentCell, {
  double? advance,
  double dx = 0,
}) async {
  harness.scroll.setScrollPosition(top: 100);
  await tester.pump();
  final double cell = advance ?? _cellOf(tester, line);
  final Offset textTopLeft = tester.getTopLeft(_rowText(line));
  await tester.tapAt(textTopLeft + Offset(contentCell * cell + dx, 10));
  await tester.pump();
}

/// Minimal `SyntaxHighlighter` that hands the sticky rows token spans without
/// compiling a grammar (same fake as `sticky_scroll_a11y_contextmenu_test.dart`).
class _TokenSpanHighlighter implements SyntaxHighlighter {
  _TokenSpanHighlighter(this._spansForLine);

  final List<SyntaxSpan> Function(int lineNumber, String content) _spansForLine;

  @override
  Listenable? themeListenable;

  @override
  List<String?> get colorMap => const <String?>[];

  @override
  List<String?> get themeColorMap => const <String?>[];

  @override
  IThemeProvider get tokenThemeProvider => throw UnimplementedError();

  @override
  List<String?>? get colorMapOverride => null;

  @override
  bool setColorMapOverride(List<String?>? colorMap) => false;

  @override
  void followStandaloneColorMapOverride(
    List<String?>? Function()? provider,
  ) {}

  @override
  int get themeRevision => 0;

  @override
  int get textTokenizedLineCount => 0;

  @override
  List<List<SyntaxSpan>> spansForText(String text) => <List<SyntaxSpan>>[];

  @override
  void retheme({
    required Grammar grammar,
    required List<String?> colorMap,
    required int defaultForeground,
  }) {}

  @override
  List<SyntaxSpan> spansFor(
    int lineNumber,
    String Function(int line) lineText, {
    required int totalLines,
  }) {
    final String content = lineText(lineNumber);
    if (content.isEmpty) return const <SyntaxSpan>[];
    return _spansForLine(lineNumber, content);
  }

  @override
  bool hasLine(int lineNumber) => true;

  @override
  int get tokenizedLineCount => 1;

  @override
  int get retokenizedLineCount => 0;

  @override
  void invalidateFrom(int lineNumber) {}

  @override
  void invalidateAll() {}

  @override
  void truncateTo(int lineCount) {}

  @override
  int maxTokenizationLineLength = 20000;
}

/// `\tchild` split at the tab: [0, 1) is the tab (column 1), [1, 6) is
/// `child` (column 2).
List<SyntaxSpan> _tabSpans(int lineNumber, String content) {
  if (lineNumber == 2) {
    return <SyntaxSpan>[
      SyntaxSpan(start: 0, end: 1, foreground: 0xFF112233),
      SyntaxSpan(start: 1, end: content.length, foreground: 0xFF445566),
    ];
  }
  return <SyntaxSpan>[
    SyntaxSpan(start: 0, end: content.length, foreground: 0xFF112233),
  ];
}

/// `a` + U+0301 + `b` split at the grapheme: [0, 2) is the `á` grapheme
/// (column 1), [2, 3) is `b` (column 3).
List<SyntaxSpan> _graphemeSpans(int lineNumber, String content) {
  if (lineNumber == 1) {
    return <SyntaxSpan>[
      SyntaxSpan(start: 0, end: 2, foreground: 0xFF112233),
      SyntaxSpan(start: 2, end: content.length, foreground: 0xFF445566),
    ];
  }
  return <SyntaxSpan>[
    SyntaxSpan(start: 0, end: content.length, foreground: 0xFF112233),
  ];
}

/// `界🙂x` split per grapheme: [0, 1) -> column 1, [1, 3) -> column 2,
/// [3, 4) -> column 4 (span start + 1 in UTF-16 code units).
List<SyntaxSpan> _emojiSpans(int lineNumber, String content) {
  if (lineNumber == 1) {
    return <SyntaxSpan>[
      SyntaxSpan(start: 0, end: 1, foreground: 0xFF112233),
      SyntaxSpan(start: 1, end: 3, foreground: 0xFF445566),
      SyntaxSpan(start: 3, end: content.length, foreground: 0xFF778899),
    ];
  }
  return <SyntaxSpan>[
    SyntaxSpan(start: 0, end: content.length, foreground: 0xFF112233),
  ];
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets(
    'a sticky row paints the tab-expanded line (renderViewLine with '
    "renderWhitespace: 'none')",
    (WidgetTester tester) async {
      await _mount(
        tester,
        text: _tabText,
        highlighter: _TokenSpanHighlighter(_tabSpans),
      );
      // `RenderedStickyLine` builds the row through `renderViewLine`
      // (`stickyScrollWidget.ts:466-478`, `renderWhitespace: 'none'` at :471):
      // the painted row shows the four spaces of the tab stop, not the raw
      // tab. The hit-test below shapes this very paragraph, so the paint and
      // the mapping cannot drift apart.
      final RenderParagraph painted = tester.renderObject<RenderParagraph>(
        _rowText(2),
      );
      expect(painted.text.toPlainText(), '    child');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    "a click maps through the line's character mapping (tab stops)",
    (WidgetTester tester) async {
      final _Harness h = await _mount(
        tester,
        text: _tabText,
        highlighter: _TokenSpanHighlighter(_tabSpans),
      );
      final double cell = _cellOf(tester, 2);

      // Cells 0..3 are the expanded tab (its span starts at model column 1);
      // cells 4..8 are `child` (its span starts at model column 2).
      await _clickAt(tester, h, 2, 1.5, advance: cell);
      expect(
        h.controller.primarySelection,
        Selection.collapsed(const Position(2, 1)),
        reason: 'inside the expanded tab -> the tab owns the span',
      );
      await _clickAt(tester, h, 2, 3.5, advance: cell);
      expect(
        h.controller.primarySelection,
        Selection.collapsed(const Position(2, 1)),
        reason: 'still inside the tab, one cell before the tab stop',
      );
      await _clickAt(tester, h, 2, 4.5, advance: cell);
      expect(
        h.controller.primarySelection,
        Selection.collapsed(const Position(2, 2)),
        reason: 'the first cell after the tab stop belongs to `child`',
      );
      await _clickAt(tester, h, 2, 6.5, advance: cell);
      expect(
        h.controller.primarySelection,
        Selection.collapsed(const Position(2, 2)),
        reason: 'a tab expands to 4 cells, so cell 6 is still in the line',
      );

      // Past the line's text: the line container is not a leaf node upstream,
      // so the fallback is column 1 (`stickyScrollController.ts:312-319`).
      await _clickAt(tester, h, 2, 12.0, advance: cell);
      expect(
        h.controller.primarySelection,
        Selection.collapsed(const Position(2, 1)),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'one shaped cell per grapheme: a zero-width combining mark shifts the '
    'mapping relative to a fixed cell grid',
    (WidgetTester tester) async {
      final _Harness h = await _mount(
        tester,
        text: _graphemeText,
        highlighter: _TokenSpanHighlighter(_graphemeSpans),
      );
      final double cell = _cellOf(tester, 1);

      // `á` is one shaped cell although it is two code units: cell 1 is
      // already the `b` glyph (model offset 2 -> column 3), while a fixed
      // grid would read it as code unit 1 (inside the combining mark) and
      // resolve the *first* span.
      await _clickAt(tester, h, 1, 1.5, advance: cell);
      expect(
        h.controller.primarySelection,
        Selection.collapsed(const Position(1, 3)),
        reason: 'cell 1 is the `b` glyph -> its span starts at column 3',
      );
      await _clickAt(tester, h, 1, 0.5, advance: cell);
      expect(
        h.controller.primarySelection,
        Selection.collapsed(const Position(1, 1)),
        reason: 'cell 0 is `a` + U+0301 -> the first span',
      );
      // The line is two cells wide: past it the target is the line container
      // (non-leaf) -> column 1, not the last span.
      await _clickAt(tester, h, 1, 2.5, advance: cell);
      expect(
        h.controller.primarySelection,
        Selection.collapsed(const Position(1, 1)),
        reason: 'past the line -> the non-leaf fallback is column 1',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'emoji (surrogate pair) cells map to their own span, and the shaped '
    'cells match the main editor hit-test for the same content',
    (WidgetTester tester) async {
      // 1) The main editor: shaped caret boundaries of `界🙂x`
      //    (`RenderEditorLine.localOffsetOfColumn`, the port's shaped
      //    hit-test pair `columnAtLocalOffset` / `localOffsetOfColumn`).
      const String line = '界🙂x';
      final Document document = Document.create(line);
      addTearDown(document.dispose);
      const EditorLineMetrics metrics = EditorLineMetrics(
        fontSize: 24,
        lineHeight: 32,
        charWidth: 32,
        letterSpacing: 0,
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 120,
              child: MonacoEditorView(
                document: document,
                metrics: metrics,
                textStyle: const TextStyle(fontSize: 24),
                colors: EditorLayerPalettes.light,
                selection: Range(1, 1, 1, 1),
                onCaretMoved: (Position position) {},
              ),
            ),
          ),
        ),
      );
      final RenderEditorLine mainRow = tester.renderObject<RenderEditorLine>(
        find.byType(EditorLineWidget).first,
      );
      final List<double> mainCarets = <double>[
        for (int offset = 0; offset <= line.length; offset++)
          mainRow.localOffsetOfColumn(offset + 1),
      ];
      expect(mainCarets.last, greaterThan(mainCarets.first));

      // 2) The sticky row for the same content at the same font size.
      final _Harness h = await _mount(
        tester,
        text: _emojiText,
        options: MonacoEditorOptions(
          stickyScroll: true,
          detectIndentation: false,
          tabSize: 4,
          minimap: false,
          fontSize: 24,
        ),
        highlighter: _TokenSpanHighlighter(_emojiSpans),
      );
      final RenderParagraph painted = tester.renderObject<RenderParagraph>(
        _rowText(1),
      );
      final List<double> stickyCarets = <double>[
        for (int offset = 0; offset <= line.length; offset++)
          painted
              .getOffsetForCaret(TextPosition(offset: offset), Rect.zero)
              .dx,
      ];
      for (int offset = 0; offset <= line.length; offset++) {
        expect(
          stickyCarets[offset],
          closeTo(mainCarets[offset], 0.51),
          reason: 'shaped caret $offset must agree with the main editor',
        );
      }

      // 3) Click the middle of each shaped cell. The expected column is the
      //    covering span's *first* column, upstream
      //    `getColumnOfNodeOffset(..., 0)`; model columns are UTF-16
      //    code-unit based like `Position.column`, so 界 is column 1, the
      //    surrogate-pair emoji starts at column 2 and `x` at column 4.
      final List<(double, int)> cells = <(double, int)>[
        (stickyCarets[0], 1),
        (stickyCarets[1], 2),
        (stickyCarets[3], 4),
      ];
      for (int i = 0; i < cells.length; i++) {
        final double start = cells[i].$1;
        final double end =
            i + 1 < cells.length ? cells[i + 1].$1 : stickyCarets.last;
        final double middle = start + (end - start) * 0.4;
        h.scroll.setScrollPosition(top: 100);
        await tester.pump();
        final Offset textTopLeft = tester.getTopLeft(_rowText(1));
        await tester.tapAt(textTopLeft + Offset(middle, 10));
        await tester.pump();
        expect(
          h.controller.primarySelection,
          Selection.collapsed(Position(1, cells[i].$2)),
          reason: 'shaped cell starting at ${start}px',
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    "lineNumbers: 'off' keeps the shaped mapping after the folding-icon slot",
    (WidgetTester tester) async {
      final _Harness h = await _mount(
        tester,
        text: _tabText,
        highlighter: _TokenSpanHighlighter(_tabSpans),
      );
      // Measure the cell while the gutter glyph is still there, then turn the
      // line numbers off: the row keeps its 26px folding-icon slot, so the
      // hit-test's text-left must keep it too.
      final double cell = _cellOf(tester, 2);
      h.controller.options = h.controller.options.copyWith(
        lineNumbers: MonacoLineNumbers.off,
      );
      await tester.pump();
      expect(
        find.descendant(
          of: find.byKey(_stickyRowKey(2)),
          matching: find.text('2'),
        ),
        findsNothing,
      );

      await _clickAt(tester, h, 2, 3.5, advance: cell);
      expect(
        h.controller.primarySelection,
        Selection.collapsed(const Position(2, 1)),
        reason: 'inside the expanded tab with line numbers off',
      );
      await _clickAt(tester, h, 2, 5.5, advance: cell);
      expect(
        h.controller.primarySelection,
        Selection.collapsed(const Position(2, 2)),
        reason: 'after the tab stop with line numbers off',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'scrollWithEditor horizontal scroll is mapped back before the shaped '
    'hit-test',
    (WidgetTester tester) async {
      final _Harness h = await _mount(
        tester,
        text:
            'root\n\t${'x' * 200}\n        a\n        b\n        c\n        d\n        e\n  end\nend',
        highlighter: _TokenSpanHighlighter(_tabSpans),
      );
      final double cell = _cellOf(tester, 2);

      // Two cells of horizontal scroll: the row text is translated by
      // `-2 * cell` (`stickyScrollWidget._updateScrollLeftPosition`), and the
      // hit-test has to add it back before shaping.
      h.scroll.setScrollPosition(top: 100, left: cell * 2);
      await tester.pump();
      expect(find.byKey(_stickyScrollKey), findsOneWidget);
      final Transform shifted = tester.widget<Transform>(
        find.byKey(_stickyLineTextKey(2)),
      );
      expect(shifted.transform.getTranslation().x, -cell * 2);

      // Click content cell 2.5 (inside the expanded tab) through the shifted
      // text widget.
      final Offset textTopLeft = tester.getTopLeft(_rowText(2));
      await tester.tapAt(textTopLeft + Offset(2.5 * cell, 10));
      await tester.pump();
      expect(
        h.controller.primarySelection,
        Selection.collapsed(const Position(2, 1)),
        reason: 'the tab cell must survive the scroll compensation',
      );

      // Content cell 6.5 is `x` -> the second span, column 2.
      h.scroll.setScrollPosition(top: 100, left: cell * 2);
      await tester.pump();
      final Offset textTopLeft2 = tester.getTopLeft(_rowText(2));
      await tester.tapAt(textTopLeft2 + Offset(6.5 * cell, 10));
      await tester.pump();
      expect(
        h.controller.primarySelection,
        Selection.collapsed(const Position(2, 2)),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
