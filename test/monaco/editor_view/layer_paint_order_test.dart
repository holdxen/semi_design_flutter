// Paint order, which is the one thing a `Stack` cannot enforce for you.
//
// Monaco's `view.ts` order is
//     background -> selections -> indentGuides -> ViewLines -> ViewCursors
// i.e. some overlays sit under the glyphs and the rest above. The first version of this
// editor put the whole overlay stack above the rows, so the current-line highlight — an
// opaque colour — covered the caret's line and that line's text vanished. Every demo showed
// it, always, on the caret's line.
//
// These tests pin the order by walking the `Stack`'s children, because the bug was
// invisible to every test that only checked *which* layers exist.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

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

/// One entry per `Stack` child, in paint order.
///
/// Each entry says whether the child paints an opaque surface, whether it contains the text
/// rows and, if it holds a layer stack, which layers that stack paints.
List<({bool hasSurface, bool hasRows, List<String> layerNames})> _paintOrder(
    WidgetTester tester) {
  final Stack stack = tester.widget<Stack>(find
      .descendant(of: find.byType(MonacoEditorView), matching: find.byType(Stack))
      .first);

  final List<({bool hasSurface, bool hasRows, List<String> layerNames})> order =
      <({bool hasSurface, bool hasRows, List<String> layerNames})>[];
  for (final Widget child in stack.children) {
    final bool hasRows = find
        .descendant(of: find.byWidget(child), matching: find.byType(EditorViewport))
        .evaluate()
        .isNotEmpty;
    // An opaque `ColoredBox` in a stack child hides everything painted before it.
    final bool hasSurface = find
        .descendant(of: find.byWidget(child), matching: find.byType(ColoredBox))
        .evaluate()
        .isNotEmpty;

    final Finder stackView = find.descendant(
        of: find.byWidget(child), matching: find.byType(EditorLayerStackView));
    final List<String> names = stackView.evaluate().isEmpty
        ? const <String>[]
        : tester
            .widget<EditorLayerStackView>(stackView.first)
            .layers
            .map((EditorLayer l) => l.debugName)
            .toList();

    order.add((hasSurface: hasSurface, hasRows: hasRows, layerNames: names));
  }
  return order;
}

void main() {
  group('paint order', () {
    testWidgets('underlays paint before the rows and overlays after',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(
        text: 'aaa\nbbb\nccc',
        initialCaret: Position(2, 2),
      )));
      await tester.pump();

      final List<({bool hasSurface, bool hasRows, List<String> layerNames})> order =
          _paintOrder(tester);

      final int rowsIndex = order.indexWhere(
          (({bool hasSurface, bool hasRows, List<String> layerNames}) e) =>
              e.hasRows);
      expect(rowsIndex, greaterThan(0),
          reason: 'the rows must not be the first child: underlays go below them');

      expect(
        <String>[...order[rowsIndex - 1].layerNames]..sort(),
        <String>['currentLine', 'indentGuides', 'selections']..sort(),
        reason: 'the three underlays must paint below the glyphs',
      );

      final List<({bool hasSurface, bool hasRows, List<String> layerNames})> after =
          order.sublist(rowsIndex + 1);
      expect(after, hasLength(1));
      expect(after.single.layerNames, <String>['caret'],
          reason: 'the caret is the only layer above the glyphs');
    });

    testWidgets('the current-line highlight is below the text',
        (WidgetTester tester) async {
      // The specific regression: `currentLine` uses an opaque colour, so if it paints after
      // the rows it hides a whole line. Asserting its position relative to the rows is the
      // only way to catch that without rasterizing.
      await tester.pumpWidget(_host(const SemiCodeView(text: 'aaa\nbbb')));
      await tester.pump();

      final List<({bool hasSurface, bool hasRows, List<String> layerNames})> order =
          _paintOrder(tester);
      final int rowsIndex = order.indexWhere((({bool hasSurface, bool hasRows, List<String> layerNames}) e) => e.hasRows);
      final int currentLineIndex = order.indexWhere((({bool hasSurface, bool hasRows, List<String> layerNames}) e) =>
          e.layerNames.contains('currentLine'));

      expect(currentLineIndex, isNot(-1),
          reason: 'the current-line layer must exist');
      expect(currentLineIndex, lessThan(rowsIndex),
          reason: 'painting it after the rows hides the caret line');
    });

    testWidgets('hiding the current line removes it from the underlays',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(
        text: 'aaa',
        showCurrentLine: false,
      )));
      await tester.pump();

      final List<({bool hasSurface, bool hasRows, List<String> layerNames})> order =
          _paintOrder(tester);
      final List<String> allLayers = <String>[
        for (final ({bool hasSurface, bool hasRows, List<String> layerNames}) e in order)
          ...e.layerNames,
      ];
      expect(allLayers, isNot(contains('currentLine')));
    });

    testWidgets('the only opaque surface paints before the underlays',
        (WidgetTester tester) async {
      // The regression that made selection invisible: the rows were wrapped in their own
      // opaque `ColoredBox`, which sat *between* the selection layer and the screen and
      // erased it. Selection was computed correctly the whole time.
      //
      // So: exactly one opaque surface, and it comes first.
      await tester.pumpWidget(_host(const SemiCodeView(text: 'abcdef')));
      await tester.pump();

      final List<({bool hasSurface, bool hasRows, List<String> layerNames})>
          order = _paintOrder(tester);

      final List<int> surfaces = <int>[
        for (int i = 0; i < order.length; i++)
          if (order[i].hasSurface) i,
      ];
      expect(surfaces, hasLength(1),
          reason: 'one surface only; a second one would hide whatever is between them');
      expect(surfaces.single, 0,
          reason: 'the surface must be the bottom-most child');

      final int selectionsIndex = order.indexWhere(
          (({bool hasSurface, bool hasRows, List<String> layerNames}) e) =>
              e.layerNames.contains('selections'));
      expect(selectionsIndex, greaterThan(0),
          reason: 'the selection layer must paint above the surface, or it is invisible');
    });
  });
}
