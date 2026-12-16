import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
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
    final Finder modifiedButton = find.byKey(
      const ValueKey<String>('editable-diff-inline-modified-0'),
    );
    expect(modifiedButton, findsOneWidget);
    await tester.tap(modifiedButton);
    await tester.pump();
    expect(original.value, 'a\nc');
  });

  testWidgets('accepting an inserted hunk left removes the added line', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original =
        MonacoEditorController(text: 'a');
    final MonacoEditorController modified =
        MonacoEditorController(text: 'a\nb');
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
    await tester.tap(
      find.byKey(const ValueKey<String>('editable-diff-accept-left')),
    );
    await tester.pump();
    expect(modified.value, 'a');
  });

  testWidgets('swapping controllers keeps external controllers owned by host', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController a = MonacoEditorController(text: 'a');
    final MonacoEditorController b = MonacoEditorController(text: 'b');
    final MonacoEditorController c = MonacoEditorController(text: 'c');
    final MonacoEditorController d = MonacoEditorController(text: 'd');
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    addTearDown(c.dispose);
    addTearDown(d.dispose);

    Widget host(MonacoEditorController original, MonacoEditorController modified) {
      return MaterialApp(
        home: SizedBox(
          width: 700,
          height: 300,
          child: EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
          ),
        ),
      );
    }

    await tester.pumpWidget(host(a, b));
    await tester.pump();
    await tester.pumpWidget(host(c, d));
    await tester.pump();
    a.value = 'still usable';
    b.value = 'still usable';
    expect(a.value, 'still usable');
    expect(b.value, 'still usable');
  });

  testWidgets('hideUnchangedRegions folds unchanged line runs', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original =
        MonacoEditorController(text: 'a\nb\nc\nd\ne');
    final MonacoEditorController modified =
        MonacoEditorController(text: 'a\nb\nX\nd\ne');
    addTearDown(original.dispose);
    addTearDown(modified.dispose);

    await tester.pumpWidget(MaterialApp(
      home: SizedBox(
        width: 700,
        height: 300,
        child: EditableDiffEditor(
          originalController: original,
          modifiedController: modified,
          hideUnchangedRegions: true,
        ),
      ),
    ));
    await tester.pump();
    final List<String> visibleRows = <String>[
      for (final EditorLineWidget row
          in tester.widgetList<EditorLineWidget>(find.byType(EditorLineWidget)))
        row.line.text,
    ];
    expect(visibleRows, contains('c'));
    expect(visibleRows, contains('X'));
    expect(visibleRows, isNot(contains('b')));
    expect(visibleRows, isNot(contains('e')));
  });

  testWidgets('toolbar toggle shows and hides unchanged regions', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original =
        MonacoEditorController(text: 'a\nb\nc');
    final MonacoEditorController modified =
        MonacoEditorController(text: 'a\nb\nX');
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
    List<String> visibleRows() => <String>[
          for (final EditorLineWidget row in tester
              .widgetList<EditorLineWidget>(find.byType(EditorLineWidget)))
            row.line.text,
        ];
    expect(visibleRows(), contains('b'));

    await tester.tap(find.byKey(
      const ValueKey<String>('editable-diff-toggle-unchanged'),
    ));
    await tester.pump();
    expect(visibleRows(), isNot(contains('b')));

    await tester.tap(find.byKey(
      const ValueKey<String>('editable-diff-toggle-unchanged'),
    ));
    await tester.pump();
    expect(visibleRows(), contains('b'));
  });

  testWidgets('aligned preview shows SemiDiffEditor and can return to edit', (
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
    await tester.tap(find.byKey(
      const ValueKey<String>('editable-diff-toggle-aligned'),
    ));
    await tester.pump();
    expect(find.byType(SemiDiffEditor), findsOneWidget);
    expect(find.byType(SemiCodeEditor), findsNothing);

    await tester.tap(find.byKey(
      const ValueKey<String>('editable-diff-toggle-aligned'),
    ));
    await tester.pump();
    expect(find.byType(SemiDiffEditor), findsNothing);
    expect(find.byType(SemiCodeEditor), findsNWidgets(2));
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
