// Widget-level behavior for `contrib/inlineProgress`.
//
// SemiCodeEditor renders one clickable progress spinner per manager once the
// manager's 500 ms show delay elapsed, together with the positional
// `inline-progress` decoration. Clicking the spinner cancels the operation
// through the manager's cancel callback and removes both widget and
// decoration; completing/disposing clears them as well.
import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon_data.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon_widget.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/inline_progress.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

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

/// A paste provider that resolves only when the test completes [gate].
class _SlowPasteProvider implements DocumentPasteEditProvider {
  _SlowPasteProvider(this.gate);

  final Completer<DocumentPasteEditsSession?> gate;

  @override
  String get id => 'slow-paste';

  @override
  List<String> get copyMimeTypes => const <String>[];

  @override
  List<String> get pasteMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedPasteEditKinds => const <HierarchicalKind>[
    HierarchicalKind('custom.slow'),
  ];

  @override
  Future<DocumentPasteEditsSession?> provideDocumentPasteEdits(
    Document model,
    List<Range> ranges,
    EditorDataTransfer dataTransfer,
    DocumentPasteContext context,
    CancellationToken token,
  ) => gate.future;
}

/// A drop provider that resolves only when the test completes [gate].
class _SlowDropProvider implements DocumentDropEditProvider {
  _SlowDropProvider(this.gate);

  final Completer<DocumentDropEditsSession?> gate;

  @override
  String get id => 'slow-drop';

  @override
  List<String>? get dropMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedDropEditKinds => const <HierarchicalKind>[
    HierarchicalKind('custom.slow'),
  ];

  @override
  Future<DocumentDropEditsSession?> provideDocumentDropEdits(
    Document model,
    Position position,
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  ) => gate.future;
}

Future<MonacoEditorController> _pumpEditorWithDrop(
  WidgetTester tester, {
  required DropIntoEditorController drop,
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
          child: SemiCodeEditor(controller: controller, dropIntoEditor: drop),
        ),
      ),
    ),
  );
  await tester.pump();
  return controller;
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

  testWidgets(
    'renders the loading codicon sized like upstream InlineProgressWidget',
    (WidgetTester tester) async {
      final InlineProgressManager manager = InlineProgressManager(id: 'rename');
      addTearDown(manager.dispose);
      await _pumpEditor(tester, managers: <InlineProgressManager>[manager]);
      final ValueKey<String> key = const ValueKey<String>(
        'monaco-inline-progress-rename',
      );

      // `InlineProgressWidget.getId()` = base id + type id.
      expect(
        inlineProgressWidgetId('rename'),
        'editor.widget.inlineProgressWidget.rename',
      );
      expect(manager.contentWidgetId, inlineProgressWidgetId('rename'));

      final InlineProgressOperation operation = manager.show(
        position: const Position(1, 2),
        title: 'Renaming symbol...',
      );
      expect(operation.contentWidgetId, manager.contentWidgetId);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(key), findsOneWidget);

      // Upstream `updateSize`: height = lineHeight, width = ceil(0.8 *
      // lineHeight).
      final Size size = tester.getSize(find.byKey(key));
      expect(
        size.height,
        moreOrLessEquals(inlineProgressWidgetHeight(size.height)),
      );
      expect(
        size.width,
        moreOrLessEquals(inlineProgressWidgetWidth(size.height)),
      );

      // The icon is the codicon `loading` with `codicon-modifier-spin`, at the
      // upstream 80% size, not a CircularProgressIndicator.
      final Finder iconFinder = find.descendant(
        of: find.byKey(key),
        matching: find.byType(CodiconIcon),
      );
      expect(iconFinder, findsOneWidget);
      final CodiconIcon icon = tester.widget<CodiconIcon>(iconFinder);
      expect(icon.icon, Codicon.byName('loading'));
      expect(icon.size, moreOrLessEquals(size.height * 0.8));
      expect(icon.modifier.spin, isTrue);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    },
  );

  testWidgets('hovering swaps the spinner for the codicon x cancel button', (
    WidgetTester tester,
  ) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'rename');
    addTearDown(manager.dispose);
    await _pumpEditor(tester, managers: <InlineProgressManager>[manager]);
    final ValueKey<String> key = const ValueKey<String>(
      'monaco-inline-progress-rename',
    );
    manager.show(position: const Position(2, 3), title: 'Renaming symbol...');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(key), findsOneWidget);

    final Size size = tester.getSize(find.byKey(key));
    final Finder iconFinder = find.descendant(
      of: find.byKey(key),
      matching: find.byType(CodiconIcon),
    );
    expect(tester.widget<CodiconIcon>(iconFinder).icon, Codicon.byName('loading'));

    final TestGesture mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byKey(key)));
    await tester.pump();

    // `.inline-progress-widget:hover .icon`: the theme icon `x` (codicon
    // `close`) at 90% instead of 80%, with the spin animation stopped.
    final CodiconIcon hovered = tester.widget<CodiconIcon>(iconFinder);
    expect(hovered.icon, Codicon.byName('close'));
    expect(hovered.size, moreOrLessEquals(size.height * 0.9));
    expect(hovered.modifier.spin, isFalse);
    final Tooltip tooltip = tester.widget<Tooltip>(
      find.ancestor(of: find.byKey(key), matching: find.byType(Tooltip)),
    );
    expect(tooltip.message, 'Renaming symbol...');

    // Leaving the button restores the spinner.
    await mouse.moveTo(tester.getTopLeft(find.byType(SemiCodeEditor)));
    await tester.pump();
    expect(
      tester.widget<CodiconIcon>(iconFinder).icon,
      Codicon.byName('loading'),
    );
  });

  testWidgets(
    'the content-widget button cancels without moving the caret',
    (WidgetTester tester) async {
      int cancelled = 0;
      final InlineProgressManager manager = InlineProgressManager(id: 'rename');
      addTearDown(manager.dispose);
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        managers: <InlineProgressManager>[manager],
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      manager.show(
        position: const Position(3, 2),
        title: 'Renaming symbol...',
        onCancel: () => cancelled++,
      );
      await tester.pump(const Duration(milliseconds: 500));
      final ValueKey<String> key = const ValueKey<String>(
        'monaco-inline-progress-rename',
      );

      // Upstream `domNode.role = 'button'` + `title`.
      final Iterable<Semantics> semantics = tester.widgetList<Semantics>(
        find.descendant(of: find.byKey(key), matching: find.byType(Semantics)),
      );
      expect(
        semantics.any(
          (Semantics node) =>
              node.properties.button == true &&
              node.properties.label == 'Renaming symbol...',
        ),
        isTrue,
      );

      // `suppressMouseDown = true`: the press must not reach the editor, so it
      // neither moves the caret nor clears the selection.
      await tester.tap(find.byKey(key));
      await tester.pump();
      expect(cancelled, 1);
      expect(controller.primarySelection.getPosition(), const Position(1, 1));
      expect(
        controller.primarySelection.getStartPosition(),
        controller.primarySelection.getEndPosition(),
      );
      expect(find.byKey(key), findsNothing);
    },
  );

  testWidgets('showWhile honours the upstream delay override', (
    WidgetTester tester,
  ) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'format');
    addTearDown(manager.dispose);
    await _pumpEditor(tester, managers: <InlineProgressManager>[manager]);
    final ValueKey<String> key = const ValueKey<String>(
      'monaco-inline-progress-format',
    );

    final Completer<void> completer = Completer<void>();
    final Future<void> result = manager.showWhile<void>(
      position: const Position(1, 1),
      title: 'Formatting...',
      future: completer.future,
      delayOverride: const Duration(milliseconds: 250),
    );
    await tester.pump(const Duration(milliseconds: 249));
    expect(find.byKey(key), findsNothing);
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.byKey(key), findsOneWidget);

    completer.complete();
    await result;
    await tester.pump();
    expect(find.byKey(key), findsNothing);
  });

  testWidgets(
    'built-in pasteIntoEditor progress cancels the resolving paste',
    (WidgetTester tester) async {
      final Completer<DocumentPasteEditsSession?> gate =
          Completer<DocumentPasteEditsSession?>();
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerPasteProvider(_SlowPasteProvider(gate));
      final MonacoEditorController controller = await _pumpEditorWithDrop(
        tester,
        drop: drop,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);

      expect(
        controller.executeCommand(
          MonacoDropOrPasteCommands.pasteAs,
          EditorDataTransfer.text('clipboard'),
        ),
        isTrue,
      );
      final ValueKey<String> key = const ValueKey<String>(
        'monaco-inline-progress-pasteIntoEditor',
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(key), findsOneWidget);
      expect(
        find.ancestor(of: find.byKey(key), matching: find.byType(Tooltip)),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Tooltip>(
              find.ancestor(
                of: find.byKey(key),
                matching: find.byType(Tooltip),
              ),
            )
            .message,
        BuiltInInlineProgress.pasteIntoEditorTitle,
      );

      // Clicking the X cancels the paste operation: no edit is applied.
      await tester.tap(find.byKey(key));
      await tester.pump();
      expect(drop.isBusy, isFalse);
      expect(find.byKey(key), findsNothing);

      gate.complete(
        DocumentPasteEditsSession(<DocumentPasteEdit>[
          const DocumentPasteEdit(
            insertText: 'PASTED',
            title: 'Paste PASTED',
            kind: HierarchicalKind('custom.slow'),
          ),
        ]),
      );
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(controller.model.getValue(), _text);
    },
  );

  testWidgets(
    'built-in dropIntoEditor progress cancels the resolving drop',
    (WidgetTester tester) async {
      final Completer<DocumentDropEditsSession?> gate =
          Completer<DocumentDropEditsSession?>();
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(_SlowDropProvider(gate));
      final MonacoEditorController controller = await _pumpEditorWithDrop(
        tester,
        drop: drop,
      );

      // Drive the same path as a string drop (`onAcceptWithDetails` ->
      // `_handleStringDrop` -> `dropIntoEditorController` equivalent).
      final DragTarget<String> target = tester.widget<DragTarget<String>>(
        find.byType(DragTarget<String>),
      );
      target.onAcceptWithDetails!(
        DragTargetDetails<String>(data: 'hello', offset: Offset.zero),
      );
      await tester.pump(const Duration(milliseconds: 500));

      final ValueKey<String> key = const ValueKey<String>(
        'monaco-inline-progress-dropIntoEditor',
      );
      expect(find.byKey(key), findsOneWidget);
      expect(
        tester
            .widget<Tooltip>(
              find.ancestor(
                of: find.byKey(key),
                matching: find.byType(Tooltip),
              ),
            )
            .message,
        BuiltInInlineProgress.dropIntoEditorTitle,
      );

      await tester.tap(find.byKey(key));
      await tester.pump();
      expect(drop.isBusy, isFalse);
      expect(find.byKey(key), findsNothing);

      gate.complete(
        DocumentDropEditsSession(<DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: 'DROPPED',
            title: 'Drop DROPPED',
            kind: HierarchicalKind('custom.slow'),
          ),
        ]),
      );
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(controller.model.getValue(), _text);
    },
  );
}
