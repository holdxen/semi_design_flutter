import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';

void main() {
  testWidgets('inline hunk controls apply a side', (WidgetTester tester) async {
    final MonacoEditorController original =
        MonacoEditorController(text: 'a\nb');
    final MonacoEditorController modified =
        MonacoEditorController(text: 'a\nc');
    addTearDown(original.dispose);
    addTearDown(modified.dispose);

    await tester.pumpWidget(MaterialApp(
      home: SizedBox(
        width: 700,
        height: 300,
        child: EditableDiffEditor(
          originalController: original,
          modifiedController: modified,
        ),
      ),
    ));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('editable-diff-inline-modified-0')),
      findsNothing,
    );
    final Finder modifiedButton = find.byKey(
      const ValueKey<String>('editable-diff-inline-modified-0'),
    );
    expect(modifiedButton, findsOneWidget);
    await tester.tap(modifiedButton);
    await tester.pump();
    expect(original.value, 'a\nc');
  });

  testWidgets('editable diff renders two editors and changed line tints', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original =
        MonacoEditorController(text: 'a\nb');
    final MonacoEditorController modified =
        MonacoEditorController(text: 'a\nc');
    addTearDown(original.dispose);
    addTearDown(modified.dispose);

    await tester.pumpWidget(MaterialApp(
      home: SizedBox(
        width: 700,
        height: 300,
        child: EditableDiffEditor(
          originalController: original,
          modifiedController: modified,
        ),
      ),
    ));
    await tester.pump();
    expect(find.byType(SemiCodeEditor), findsNWidgets(2));

    final Iterable<EditorLayerStackView> stacks =
        tester.widgetList<EditorLayerStackView>(find.byType(EditorLayerStackView));
    final bool hasLineTint = stacks.any((EditorLayerStackView stack) =>
        stack.layers
            .whereType<EditorContentDecorationsLayer>()
            .any((EditorContentDecorationsLayer layer) => layer.decorations
                .any((EditorDecoration d) =>
                    d.kind == EditorDecorationKind.line)));
    expect(hasLineTint, isTrue);

    expect(find.text('差异 1/1'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('editable-diff-accept-left')));
    await tester.pump();
    expect(modified.value, 'a\nb');
    expect(find.text('无差异'), findsOneWidget);

    modified.value = 'a\ncc';
    await tester.pump();
    expect(modified.value, 'a\ncc');
    await tester.tap(find.byKey(const ValueKey<String>('editable-diff-all-right')));
    await tester.pump();
    expect(original.value, 'a\ncc');
  });
}
