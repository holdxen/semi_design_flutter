import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

void main() {
  test('minimap window follows the editor scroll offset', () {
    expect(minimapScrollOffset(10000, 20), 1000);
    expect(minimapLineAt(100, 10000, 20, 1000), 551);
  });

  testWidgets('clicking the minimap centers the clicked line', (
    WidgetTester tester,
  ) async {
    final Document document = Document.create(
      List<String>.generate(1000, (int i) => 'line $i').join('\n'),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(document.dispose);
    addTearDown(scroll.dispose);
    scroll.applyMetrics(
      contentWidth: 500,
      contentHeight: 20000,
      viewportWidth: 500,
      viewportHeight: 200,
    );
    scroll.setScrollPosition(top: 10000);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 80,
          height: 200,
          child: EditorMinimap(
            document: document,
            scroll: scroll,
            colors: SemiCodeTheme.vs.colors,
            lineHeight: 20,
          ),
        ),
      ),
    );

    await tester.tapAt(
      tester.getTopLeft(find.byKey(const ValueKey<String>('monaco-minimap'))) +
          const Offset(40, 100),
    );
    await tester.pump();
    // Line 551 centered: (551 - 1) * 20 - (200 - 20) / 2 = 10910.
    expect(scroll.scrollTop, closeTo(10910, 0.01));
  });

  testWidgets('dragging the minimap scrolls the editor', (
    WidgetTester tester,
  ) async {
    final Document document = Document.create(
      List<String>.generate(1000, (int i) => 'line $i').join('\n'),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(document.dispose);
    addTearDown(scroll.dispose);
    scroll.applyMetrics(
      contentWidth: 500,
      contentHeight: 20000,
      viewportWidth: 500,
      viewportHeight: 200,
    );
    scroll.setScrollPosition(top: 1000);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 80,
          height: 200,
          child: EditorMinimap(
            document: document,
            scroll: scroll,
            colors: SemiCodeTheme.vs.colors,
            lineHeight: 20,
          ),
        ),
      ),
    );

    final Offset start =
        tester.getTopLeft(find.byKey(const ValueKey<String>('monaco-minimap'))) +
            const Offset(40, 100);
    await tester.dragFrom(start, const Offset(0, 50));
    await tester.pump();
    // Flutter's vertical-drag recognizer consumes the slop distance before
    // delivering updates; the delivered minimap delta must still move the
    // editor by the 10:1 lineHeight/minimapLineHeight scale.
    expect(scroll.scrollTop, greaterThan(1000));
    expect((scroll.scrollTop - 1000) % 10, closeTo(0, 1));
  });
}
