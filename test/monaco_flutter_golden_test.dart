import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

/// Golden pixel baselines for the editor. Regenerate with:
///   flutter test --update-goldens test/monaco_flutter_golden_test.dart
void main() {
  Future<void> pumpEditor(
    WidgetTester tester,
    MonacoEditorController controller,
    GlobalKey boundary,
  ) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: RepaintBoundary(
            key: boundary,
            child: SizedBox(
              width: 320,
              height: 120,
              child: MonacoEditor(controller: controller),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('light theme golden', (WidgetTester tester) async {
    final GlobalKey boundary = GlobalKey();
    final MonacoEditorController c = MonacoEditorController(
      text: 'hello world\n  indented\nconst x = 42;',
      options: const MonacoEditorOptions(fontSize: 14, padding: 6),
    );
    await pumpEditor(tester, c, boundary);

    await expectLater(
      find.byKey(boundary),
      matchesGoldenFile('goldens/monaco_editor_light.png'),
    );
    c.dispose();
  });

  testWidgets('dark theme golden', (WidgetTester tester) async {
    final GlobalKey boundary = GlobalKey();
    final MonacoEditorController c = MonacoEditorController(
      text: 'hello world\n  indented\nconst x = 42;',
      theme: MonacoTheme.dark,
      options: const MonacoEditorOptions(fontSize: 14, padding: 6),
    );
    await pumpEditor(tester, c, boundary);

    await expectLater(
      find.byKey(boundary),
      matchesGoldenFile('goldens/monaco_editor_dark.png'),
    );
    c.dispose();
  });

  testWidgets('selection + decoration golden', (WidgetTester tester) async {
    final GlobalKey boundary = GlobalKey();
    final MonacoEditorController c = MonacoEditorController(
      text: 'alpha beta\ngamma delta',
      options: const MonacoEditorOptions(fontSize: 14, padding: 6),
    );
    c.setSelection(const MonacoSelection(
      MonacoPosition(1, 1),
      MonacoPosition(1, 6),
    ));
    c.setDecorations(const <MonacoDecoration>[
      MonacoDecoration(
        startLine: 2,
        endLine: 2,
        wholeLineBackground: Color(0x2200AA00),
      ),
    ]);
    await pumpEditor(tester, c, boundary);

    await expectLater(
      find.byKey(boundary),
      matchesGoldenFile('goldens/monaco_editor_selection.png'),
    );
    c.dispose();
  });
}
