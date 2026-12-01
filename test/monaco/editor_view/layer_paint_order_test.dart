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
/// Each entry says whether the child contains the text rows and, if it holds a layer stack,
/// which layers that stack paints.
List<({bool hasRows, List<String> layerNames})> _paintOrder(
    WidgetTester tester) {
  final Stack stack = tester.widget<Stack>(find
      .descendant(of: find.byType(MonacoEditorView), matching: find.byType(Stack))
      .first);

  final List<({bool hasRows, List<String> layerNames})> order =
      <({bool hasRows, List<String> layerNames})>[];
  for (final Widget child in stack.children) {
    final bool hasRows = find
        .descendant(of: find.byWidget(child), matching: find.byType(EditorViewport))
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

    order.add((hasRows: hasRows, layerNames: names));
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

      final List<({bool hasRows, List<String> layerNames})> order =
          _paintOrder(tester);

      final int rowsIndex = order.indexWhere((({bool hasRows, List<String> layerNames}) e) => e.hasRows);
      expect(rowsIndex, greaterThan(0),
          reason: 'the rows must not be the first child: underlays go below them');

      expect(
        <String>[...order[rowsIndex - 1].layerNames]..sort(),
        <String>['currentLine', 'indentGuides', 'selections']..sort(),
        reason: 'the three underlays must paint below the glyphs',
      );

      final List<({bool hasRows, List<String> layerNames})> after =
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

      final List<({bool hasRows, List<String> layerNames})> order =
          _paintOrder(tester);
      final int rowsIndex = order.indexWhere((({bool hasRows, List<String> layerNames}) e) => e.hasRows);
      final int currentLineIndex = order.indexWhere((({bool hasRows, List<String> layerNames}) e) =>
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

      final List<({bool hasRows, List<String> layerNames})> order =
          _paintOrder(tester);
      final List<String> allLayers = <String>[
        for (final ({bool hasRows, List<String> layerNames}) e in order)
          ...e.layerNames,
      ];
      expect(allLayers, isNot(contains('currentLine')));
    });
  });
}
