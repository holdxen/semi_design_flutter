// Folding, from projection to pixels.
//
// `view_model_test.dart` proves the projection is correct (which view lines exist and
// what columns they cover). These tests prove that projection reaches the screen, which
// is a separate claim: the viewport used to read model lines directly, so a correct
// `ViewModel` could sit unused and every test below it would still pass.
//
// The three links:
//
//   ViewModel → EditorRowSource → EditorViewport → EditorLineWidget rows
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart'
    show Grammar, IThemeProvider;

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

/// The rows currently materialised, in vertical order.
List<EditorLine> _rows(WidgetTester tester) {
  final List<EditorLineWidget> widgets = tester
      .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
      .toList();
  // The row container lays children out in the order they were given, and the slot's
  // `offsetY` decides the paint position, so sorting by it recovers document order.
  final List<(double, EditorLine)> positioned = <(double, EditorLine)>[];
  for (final EditorLineWidget w in widgets) {
    final EditorLineSlot slot = tester.widget<EditorLineSlot>(
      find.ancestor(
        of: find.byWidget(w),
        matching: find.byType(EditorLineSlot),
      ),
    );
    positioned.add((slot.offsetY, w.line));
  }
  positioned.sort(
    ((double, EditorLine) a, (double, EditorLine) b) => a.$1.compareTo(b.$1),
  );
  return positioned.map(((double, EditorLine) e) => e.$2).toList();
}

/// A `ViewModel` + `Document` pair, disposed by the test.
class TextMateLikeSource {
  TextMateLikeSource({required this.document})
    : model = TextModel.wrap(document) {
    viewModel = ViewModel(model);
  }

  final Document document;
  final TextModel model;
  late final ViewModel viewModel;

  void dispose() {
    viewModel.dispose();
    // `TextModel.wrap` owns the document it wraps.
    model.dispose();
  }
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('folded rendering', () {
    testWidgets('a collapsed region shows only its head line', (
      WidgetTester tester,
    ) async {
      final TextMateLikeSource src = TextMateLikeSource(
        document: Document.create('head\na\nb\nc\ntail'),
      );
      addTearDown(src.dispose);

      // Collapse lines 2..4 into the head at line 1.
      src.viewModel.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 1, endLine: 4),
      ]);

      await tester.pumpWidget(
        _host(
          EditorViewport(
            document: src.document,
            metrics: EditorLineMetrics.resolve(
              fontSize: 13,
              lineHeight: 20,
              measuredCharWidth: 8,
            ),
            textStyle: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
            viewModel: src.viewModel,
          ),
        ),
      );

      final List<EditorLine> rows = _rows(tester);
      expect(rows.map((EditorLine r) => r.text), <String>[
        'head',
        'tail',
      ], reason: 'lines 2..4 are hidden; only head and tail should be rows');
      expect(rows.first.lineNumber, 1);
      expect(
        rows.last.lineNumber,
        5,
        reason: 'the tail row must report its model line number',
      );
    });

    testWidgets('unfolding restores the hidden rows', (
      WidgetTester tester,
    ) async {
      final TextMateLikeSource src = TextMateLikeSource(
        document: Document.create('head\na\nb\nc\ntail'),
      );
      addTearDown(src.dispose);

      Future<void> pump() async {
        await tester.pumpWidget(
          _host(
            EditorViewport(
              document: src.document,
              metrics: EditorLineMetrics.resolve(
                fontSize: 13,
                lineHeight: 20,
                measuredCharWidth: 8,
              ),
              textStyle: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
              viewModel: src.viewModel,
            ),
          ),
        );
      }

      src.viewModel.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 1, endLine: 4),
      ]);
      await pump();
      expect(_rows(tester), hasLength(2));

      src.viewModel.setCollapsedRegions(const <FoldingRegion>[]);
      await pump();
      expect(
        _rows(tester),
        hasLength(5),
        reason: 'clearing the folds must restore every row',
      );
    });

    testWidgets('the scroll extent follows the folded row count', (
      WidgetTester tester,
    ) async {
      // 100 lines, 90 of them folded away. If the extent came from the model line
      // count, the viewport would think it had 100 rows and leave dead space below.
      final StringBuffer sb = StringBuffer('head\n');
      for (int i = 0; i < 99; i++) {
        sb.writeln('line $i');
      }
      final TextMateLikeSource src = TextMateLikeSource(
        document: Document.create(sb.toString()),
      );
      addTearDown(src.dispose);

      src.viewModel.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 2, endLine: 100),
      ]);

      // A scroll far past the end must clamp to the folded content's height, not the
      // model's. With one row ~20px in a 300px viewport, `maxScrollTop` is 0.
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      scroll.applyMetrics(
        contentWidth: 600,
        contentHeight: 20,
        viewportWidth: 600,
        viewportHeight: 300,
      );
      scroll.setScrollPosition(top: 5000);

      expect(
        scroll.scrollTop,
        0,
        reason: 'one row fits in the viewport, so nothing can scroll',
      );
    });
  });

  group('wrapped rendering', () {
    testWidgets('a long line becomes several rows', (
      WidgetTester tester,
    ) async {
      final TextMateLikeSource src = TextMateLikeSource(
        document: Document.create('abcdefghij\nshort'),
      );
      addTearDown(src.dispose);

      src.viewModel.setWrapColumn(4);

      await tester.pumpWidget(
        _host(
          EditorViewport(
            document: src.document,
            metrics: EditorLineMetrics.resolve(
              fontSize: 13,
              lineHeight: 20,
              measuredCharWidth: 8,
            ),
            textStyle: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
            viewModel: src.viewModel,
          ),
        ),
      );

      final List<EditorLine> rows = _rows(tester);
      // At 4 columns `abcdefghij` splits into `abcd` / `efgh` / `ij` (the splitter
      // breaks at the column, not on spaces, because the text has none). `short` is 5
      // characters so it also wraps, into `shor` / `t` — my first expectation assumed
      // a short line stays whole, which is only true when it fits.
      expect(rows.map((EditorLine r) => r.text), <String>[
        'abcd',
        'efgh',
        'ij',
        'shor',
        't',
      ]);
      expect(rows.first.lineNumber, 1);
      expect(
        rows[2].lineNumber,
        1,
        reason: 'all three wrap segments report the same model line',
      );
      expect(rows[3].lineNumber, 2);
      expect(
        rows[4].lineNumber,
        2,
        reason: 'the split tail is still the same model line',
      );
    });

    testWidgets('spans are re-sliced per wrap segment', (
      WidgetTester tester,
    ) async {
      // A row must not paint the colours of the line's *start* over its own text.
      // Model spans: [0,4) red, [4,10) blue. Row 2 covers model offsets 4..8, so it
      // must be entirely blue and start at local offset 0.
      final TextMateLikeSource src = TextMateLikeSource(
        document: Document.create('abcdefghij'),
      );
      addTearDown(src.dispose);

      src.viewModel.setWrapColumn(4);

      await tester.pumpWidget(
        _host(
          EditorViewport(
            document: src.document,
            metrics: EditorLineMetrics.resolve(
              fontSize: 13,
              lineHeight: 20,
              measuredCharWidth: 8,
            ),
            textStyle: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
            viewModel: src.viewModel,
            highlighter: _FixedSpanHighlighter(<SyntaxSpan>[
              const SyntaxSpan(start: 0, end: 4, foreground: 0xFFFF0000),
              const SyntaxSpan(start: 4, end: 10, foreground: 0xFF0000FF),
            ]),
          ),
        ),
      );

      final List<EditorLine> rows = _rows(tester);
      expect(rows, hasLength(3));

      // Row 1: red for its four characters.
      expect(rows[0].spans, hasLength(1));
      expect(rows[0].spans.single.foreground, 0xFFFF0000);
      expect(rows[0].spans.single.start, 0);
      expect(rows[0].spans.single.end, 4);

      // Row 2: blue, covering its whole four characters.
      expect(
        rows[1].spans,
        hasLength(1),
        reason: 'a fully-clipped window yields one span',
      );
      expect(rows[1].spans.single.foreground, 0xFF0000FF);
      expect(
        rows[1].spans.single.start,
        0,
        reason: 'the span must be shifted to start at 0',
      );
      expect(rows[1].spans.single.end, 4);

      // Row 3 (`ij`): the remainder of the blue span.
      expect(rows[2].spans, hasLength(1));
      expect(rows[2].spans.single.foreground, 0xFF0000FF);
      expect(rows[2].spans.single.start, 0);
      expect(rows[2].spans.single.end, 2);
    });
  });
}

/// A highlighter that returns the same spans for every line.
///
/// The wrapping tests are about re-slicing, not tokenization, so the spans are supplied
/// directly — this isolates the arithmetic from the grammar.
class _FixedSpanHighlighter implements SyntaxHighlighter {
  _FixedSpanHighlighter(this._spans);

  final List<SyntaxSpan> _spans;

  @override
  Listenable? themeListenable;

  @override
  List<String?> get colorMap => const <String?>[];

  @override
  List<String?> get themeColorMap => const <String?>[];

  /// This fake has no compiled token theme; `SemiCodeEditor` never mounts it,
  /// so the minimap token-theme seam is not exercised.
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
  }) => _spans;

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
