// Widget-level behavior for `contrib/inlineProgress`.
//
// SemiCodeEditor renders one clickable progress spinner per manager once the
// manager's 500 ms show delay elapsed, together with the positional
// `inline-progress` decoration. Clicking the spinner cancels the operation
// through the manager's cancel callback and removes both widget and
// decoration; completing/disposing clears them as well.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/inline_progress.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _text = 'abc\ndef\nghi\n';

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required List<InlineProgressManager> managers,
}) async {
  final MonacoEditorController controller = MonacoEditorController(text: _text);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 640,
          height: 300,
          child: SemiCodeEditor(
            controller: controller,
            inlineProgressManagers: managers,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return controller;
}

List<EditorDecoration> _progressDecorations(WidgetTester tester) {
  final Finder finder = find.byKey(const ValueKey<String>('editor-underlays'));
  if (finder.evaluate().isEmpty) return const <EditorDecoration>[];
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    finder,
  );
  final Iterable<EditorContentDecorationsLayer> layers = stack.layers
      .whereType<EditorContentDecorationsLayer>();
  if (layers.isEmpty) return const <EditorDecoration>[];
  return layers
      .expand((EditorContentDecorationsLayer layer) => layer.decorations)
      .where(
        (EditorDecoration decoration) =>
            decoration.kind == EditorDecorationKind.inlineProgress,
      )
      .toList();
}

void main() {
  testWidgets('shows a clickable spinner and decoration after the delay', (
    WidgetTester tester,
  ) async {
    int cancelled = 0;
    final InlineProgressManager manager = InlineProgressManager(id: 'rename');
    addTearDown(manager.dispose);
    await _pumpEditor(tester, managers: <InlineProgressManager>[manager]);

    final ValueKey<String> key = const ValueKey<String>(
      'monaco-inline-progress-rename',
    );
    expect(find.byKey(key), findsNothing);
    expect(_progressDecorations(tester), isEmpty);

    manager.show(
      position: const Position(2, 3),
      title: 'Renaming symbol...',
      onCancel: () => cancelled++,
    );
    await tester.pump(const Duration(milliseconds: 499));
    expect(find.byKey(key), findsNothing);
    expect(_progressDecorations(tester), isEmpty);

    await tester.pump(const Duration(milliseconds: 2));
    expect(find.byKey(key), findsOneWidget);
    final List<EditorDecoration> decorations = _progressDecorations(tester);
    expect(decorations, hasLength(1));
    expect(decorations.single.range, Range(2, 3, 2, 3));
    expect(decorations.single.kind, EditorDecorationKind.inlineProgress);

    // The title is the widget tooltip.
    final Tooltip tooltip = tester.widget<Tooltip>(
      find.ancestor(of: find.byKey(key), matching: find.byType(Tooltip)),
    );
    expect(tooltip.message, 'Renaming symbol...');

    // Clicking the spinner cancels the operation.
    await tester.tap(find.byKey(key));
    await tester.pump();
    expect(cancelled, 1);
    expect(manager.current, isNull);
    expect(find.byKey(key), findsNothing);
    expect(_progressDecorations(tester), isEmpty);
  });

  testWidgets('a fast showWhile never renders the spinner or decoration', (
    WidgetTester tester,
  ) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'format');
    addTearDown(manager.dispose);
    await _pumpEditor(tester, managers: <InlineProgressManager>[manager]);

    await manager.showWhile<void>(
      position: const Position(1, 2),
      title: 'Formatting...',
      future: Future<void>.value(),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-inline-progress-format')),
      findsNothing,
    );
    expect(_progressDecorations(tester), isEmpty);
  });

  testWidgets('showWhile clears the spinner and decoration when it completes', (
    WidgetTester tester,
  ) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'format');
    addTearDown(manager.dispose);
    await _pumpEditor(tester, managers: <InlineProgressManager>[manager]);
    final ValueKey<String> key = const ValueKey<String>(
      'monaco-inline-progress-format',
    );

    final Completer<String> completer = Completer<String>();
    final Future<String> result = manager.showWhile<String>(
      position: const Position(2, 1),
      title: 'Formatting...',
      future: completer.future,
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(key), findsOneWidget);
    expect(_progressDecorations(tester), hasLength(1));

    completer.complete('ok');
    expect(await result, 'ok');
    await tester.pump();
    expect(find.byKey(key), findsNothing);
    expect(_progressDecorations(tester), isEmpty);
  });

  testWidgets(
    'disposing the manager removes a visible spinner and decoration',
    (WidgetTester tester) async {
      final InlineProgressManager manager = InlineProgressManager(id: 'rename');
      addTearDown(manager.dispose);
      await _pumpEditor(tester, managers: <InlineProgressManager>[manager]);
      final ValueKey<String> key = const ValueKey<String>(
        'monaco-inline-progress-rename',
      );

      manager.show(position: const Position(3, 2), title: 'Renaming...');
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(key), findsOneWidget);
      expect(_progressDecorations(tester), hasLength(1));

      manager.dispose();
      await tester.pump();
      expect(find.byKey(key), findsNothing);
      expect(_progressDecorations(tester), isEmpty);
    },
  );

  testWidgets(
    'each manager renders its own spinner and cancels independently',
    (WidgetTester tester) async {
      int firstCancelled = 0;
      int secondCancelled = 0;
      final InlineProgressManager first = InlineProgressManager(id: 'rename');
      final InlineProgressManager second = InlineProgressManager(
        id: 'format',
        showDelay: const Duration(milliseconds: 50),
      );
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await _pumpEditor(
        tester,
        managers: <InlineProgressManager>[first, second],
      );
      const ValueKey<String> firstKey = ValueKey<String>(
        'monaco-inline-progress-rename',
      );
      const ValueKey<String> secondKey = ValueKey<String>(
        'monaco-inline-progress-format',
      );

      first.show(
        position: const Position(1, 1),
        title: 'Renaming...',
        onCancel: () => firstCancelled++,
      );
      second.show(
        position: const Position(3, 1),
        title: 'Formatting...',
        onCancel: () => secondCancelled++,
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(firstKey), findsNothing);
      expect(find.byKey(secondKey), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(firstKey), findsOneWidget);
      expect(find.byKey(secondKey), findsOneWidget);
      expect(_progressDecorations(tester), hasLength(2));

      // Cancel only the second manager's operation.
      await tester.tap(find.byKey(secondKey));
      await tester.pump();
      expect(secondCancelled, 1);
      expect(firstCancelled, 0);
      expect(find.byKey(firstKey), findsOneWidget);
      expect(find.byKey(secondKey), findsNothing);
      expect(_progressDecorations(tester), hasLength(1));

      // The first manager is still cancellable.
      await tester.tap(find.byKey(firstKey));
      await tester.pump();
      expect(firstCancelled, 1);
      expect(find.byKey(firstKey), findsNothing);
      expect(_progressDecorations(tester), isEmpty);
    },
  );

  testWidgets('removing a manager from the widget unsubscribes it', (
    WidgetTester tester,
  ) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'rename');
    addTearDown(manager.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      managers: <InlineProgressManager>[manager],
    );
    manager.show(position: const Position(1, 1), title: 'Renaming...');
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.byKey(const ValueKey<String>('monaco-inline-progress-rename')),
      findsOneWidget,
    );

    // Rebuild without the manager: the spinner disappears and the manager no
    // longer drives this editor.
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 640,
            height: 300,
            child: SemiCodeEditor(controller: controller),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-inline-progress-rename')),
      findsNothing,
    );
    expect(_progressDecorations(tester), isEmpty);

    // The manager still works for its next host; cancelling it does not throw
    // when the removed editor no longer listens.
    expect(manager.cancel(), isTrue);
    await tester.pump();
  });
}
