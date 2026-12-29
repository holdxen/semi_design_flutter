// The inline-progress spinner (`contrib/inlineProgress`) must be served by the
// editor's `ContentWidgetRegistry` — the port of upstream
// `CodeEditorWidget._contentWidgets` — like every other `IContentWidget`
// (upstream `class InlineProgressWidget extends Disposable implements
// IContentWidget`, `contrib/inlineProgress/browser/inlineProgress.ts:35`),
// instead of being drawn by a hand-rolled overlay stack.
//
// Pins the migration:
//   * mount only after the 500 ms show delay; unregister on operation
//     replacement / completion / cancel / clear / dispose
//     (`InlineProgressManager.show` / `showWhile` / `cancel` / `clear`);
//   * upstream identity/flags: `getId()` =
//     `editor.widget.inlineProgressWidget.<typeId>`, `getPosition()` = anchor +
//     `[ContentWidgetPositionPreference.exact]` with no position affinity,
//     `allowEditorOverflow = false`, `suppressMouseDown = true`
//     (`inlineProgress.ts:37-38,75-80`);
//   * rendering through `MonacoEditorView`'s `_ContentWidgetSlot`
//     (the `content-widget-<id>` key), so placement and overflow come from
//     `ContentWidgetViewportGeometry` like the other content widgets;
//   * the registered widget repositions when a document edit above it changes
//     the view layout of the anchor row;
//   * clicking the spinner still cancels through
//     `InlineProgressManager.cancel()`;
//   * the `inline-progress` placeholder decoration keeps its
//     content-decoration path (upstream keeps the decoration on the model and
//     the widget on the content-widget registry — two independent channels).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/inline_progress.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/content_widgets.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const String _text = 'abc\ndef\nghi\n';

const String _renameId = 'editor.widget.inlineProgressWidget.rename';

ValueKey<String> _slotKey(String contentWidgetId) =>
    ValueKey<String>('content-widget-$contentWidgetId');

ValueKey<String> _buttonKey(String managerId) =>
    ValueKey<String>('monaco-inline-progress-$managerId');

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required List<InlineProgressManager> managers,
  MonacoEditorOptions? options,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: _text,
    options: options,
  );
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

/// The `ContentWidgetRegistry` the editor view is wired to.
ContentWidgetRegistry _registry(WidgetTester tester) {
  final MonacoEditorView view = tester.widget<MonacoEditorView>(
    find.byType(MonacoEditorView),
  );
  final ContentWidgetRegistry? registry = view.contentWidgetRegistry;
  expect(
    registry,
    isNotNull,
    reason: 'the view must be wired to a content-widget registry',
  );
  return registry!;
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
  testWidgets(
    'registers the spinner in the editor ContentWidgetRegistry only after '
    'the 500 ms show delay',
    (WidgetTester tester) async {
      final InlineProgressManager manager = InlineProgressManager(id: 'rename');
      addTearDown(manager.dispose);
      await _pumpEditor(tester, managers: <InlineProgressManager>[manager]);
      final ContentWidgetRegistry registry = _registry(tester);
      expect(manager.contentWidgetId, _renameId);

      // Nothing registered before any operation.
      expect(registry.contains(_renameId), isFalse);
      expect(find.byKey(_buttonKey('rename')), findsNothing);

      manager.show(position: const Position(2, 3), title: 'Renaming symbol...');
      await tester.pump();
      // The upstream `_showDelay = 500` gate: a pending operation has no
      // widget yet (`InlineProgressWidget` is created inside the timeout).
      expect(registry.contains(_renameId), isFalse);
      await tester.pump(const Duration(milliseconds: 499));
      expect(registry.contains(_renameId), isFalse);
      expect(find.byKey(_buttonKey('rename')), findsNothing);

      await tester.pump(const Duration(milliseconds: 2));
      expect(
        registry.contains(_renameId),
        isTrue,
        reason: 'the visible spinner must be a registered content widget',
      );
      expect(find.byKey(_buttonKey('rename')), findsOneWidget);
    },
  );

  testWidgets('the registered widget mirrors upstream InlineProgressWidget '
      'getId/getPosition/flags', (WidgetTester tester) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'rename');
    addTearDown(manager.dispose);
    await _pumpEditor(tester, managers: <InlineProgressManager>[manager]);
    final ContentWidgetRegistry registry = _registry(tester);

    manager.show(
      position: const Position(2, 3),
      title: 'Renaming symbol...',
      onCancel: () {},
    );
    await tester.pump(const Duration(milliseconds: 500));

    final EditorContentWidget? widget = registry.widgetById(_renameId);
    expect(widget, isNotNull);
    // `InlineProgressWidget.getId()` = `baseId + '.' + typeId`.
    expect(widget!.id, _renameId);
    // `inlineProgress.ts:37` `allowEditorOverflow = false` and `:38`
    // `suppressMouseDown = true`.
    expect(
      widget.allowEditorOverflow,
      isFalse,
      reason: 'upstream InlineProgressWidget.allowEditorOverflow is false',
    );
    expect(
      widget.suppressMouseDown,
      isTrue,
      reason: 'upstream InlineProgressWidget.suppressMouseDown is true',
    );
    expect(widget.useDisplayNone, isFalse);

    // `getPosition()` (`inlineProgress.ts:75-80`): the decoration's start
    // position with `[ContentWidgetPositionPreference.exact]` and no
    // position affinity / secondary anchor.
    final EditorContentWidgetPosition? position = registry.positionFor(
      _renameId,
    );
    expect(position, isNotNull);
    expect(position!.position, const Position(2, 3));
    expect(position.preference, const <ContentWidgetPositionPreference>[
      ContentWidgetPositionPreference.exact,
    ]);
    expect(position.positionAffinity, isNull);
    expect(position.secondaryPosition, isNull);
  });

  testWidgets('the spinner renders through the registry content-widget slot', (
    WidgetTester tester,
  ) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'rename');
    addTearDown(manager.dispose);
    await _pumpEditor(tester, managers: <InlineProgressManager>[manager]);

    manager.show(position: const Position(2, 3), title: 'Renaming symbol...');
    await tester.pump(const Duration(milliseconds: 500));

    final Finder slot = find.byKey(_slotKey(_renameId));
    expect(
      slot,
      findsOneWidget,
      reason:
          'MonacoEditorView mounts one _ContentWidgetSlot per registry '
          'entry (key `content-widget-<id>`)',
    );
    expect(
      find.ancestor(of: slot, matching: find.byType(MonacoEditorView)),
      findsOneWidget,
    );
    // The button is the slot's child, i.e. placed by
    // `ContentWidgetViewportGeometry` instead of a hand-rolled overlay.
    expect(
      find.descendant(of: slot, matching: find.byKey(_buttonKey('rename'))),
      findsOneWidget,
    );
    expect(
      find.ancestor(of: find.byKey(_buttonKey('rename')), matching: slot),
      findsOneWidget,
    );
  });

  testWidgets(
    'the registry entry follows the operation lifecycle: replace, complete, '
    'cancel, clear, dispose',
    (WidgetTester tester) async {
      final InlineProgressManager manager = InlineProgressManager(id: 'rename');
      addTearDown(manager.dispose);
      await _pumpEditor(tester, managers: <InlineProgressManager>[manager]);
      final ContentWidgetRegistry registry = _registry(tester);

      // Mount at the first anchor.
      manager.show(position: const Position(1, 1), title: 'Renaming 1');
      await tester.pump(const Duration(milliseconds: 500));
      expect(registry.contains(_renameId), isTrue);
      expect(registry.positionFor(_renameId)!.position, const Position(1, 1));

      // A newer operation replaces the widget: upstream `showWhile` runs
      // `clear()` first (widget + decoration gone immediately), then the new
      // widget appears after its own delay at the new anchor.
      manager.show(position: const Position(3, 2), title: 'Renaming 2');
      await tester.pump();
      expect(registry.contains(_renameId), isFalse);
      expect(find.byKey(_buttonKey('rename')), findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      expect(registry.contains(_renameId), isTrue);
      expect(registry.positionFor(_renameId)!.position, const Position(3, 2));
      final Tooltip tooltip = tester.widget<Tooltip>(
        find.ancestor(
          of: find.byKey(_buttonKey('rename')),
          matching: find.byType(Tooltip),
        ),
      );
      expect(tooltip.message, 'Renaming 2');

      // Completion of the current operation unregisters it.
      manager.clear();
      await tester.pump();
      expect(registry.contains(_renameId), isFalse);

      // Cancel unregisters it (widget click path).
      manager.show(position: const Position(2, 1), title: 'Renaming 3');
      await tester.pump(const Duration(milliseconds: 500));
      expect(registry.contains(_renameId), isTrue);
      expect(manager.cancel(), isTrue);
      await tester.pump();
      expect(registry.contains(_renameId), isFalse);

      // Disposing the manager drops a visible widget (the view unsubscribes).
      manager.show(position: const Position(2, 1), title: 'Renaming 4');
      await tester.pump(const Duration(milliseconds: 500));
      expect(registry.contains(_renameId), isTrue);
      manager.dispose();
      await tester.pump();
      expect(registry.contains(_renameId), isFalse);
      expect(find.byKey(_buttonKey('rename')), findsNothing);
    },
  );

  testWidgets(
    'a showWhile operation unregisters its widget when the future settles',
    (WidgetTester tester) async {
      final InlineProgressManager manager = InlineProgressManager(id: 'format');
      addTearDown(manager.dispose);
      await _pumpEditor(tester, managers: <InlineProgressManager>[manager]);
      final ContentWidgetRegistry registry = _registry(tester);
      const String id = 'editor.widget.inlineProgressWidget.format';
      final Completer<String> completer = Completer<String>();

      final Future<String> result = manager.showWhile<String>(
        position: const Position(2, 2),
        title: 'Formatting...',
        future: completer.future,
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(registry.contains(id), isTrue);

      completer.complete('done');
      expect(await result, 'done');
      await tester.pump();
      expect(registry.contains(id), isFalse);
      expect(find.byKey(_buttonKey('format')), findsNothing);
      expect(_progressDecorations(tester), isEmpty);
    },
  );

  testWidgets(
    'clicking the registered spinner cancels the operation and unregisters it',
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
      final ContentWidgetRegistry registry = _registry(tester);
      manager.show(
        position: const Position(3, 2),
        title: 'Renaming symbol...',
        onCancel: () => cancelled++,
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(registry.contains(_renameId), isTrue);

      await tester.tap(find.byKey(_buttonKey('rename')));
      await tester.pump();
      expect(cancelled, 1);
      expect(manager.current, isNull);
      expect(registry.contains(_renameId), isFalse);
      expect(find.byKey(_buttonKey('rename')), findsNothing);
      expect(_progressDecorations(tester), isEmpty);
      // `suppressMouseDown = true`: the press never reaches the caret.
      expect(controller.primarySelection.getPosition(), const Position(1, 1));
    },
  );

  testWidgets('repositions the registered widget when a document edit above it '
      're-wraps the anchor row', (WidgetTester tester) async {
    final InlineProgressManager manager = InlineProgressManager(id: 'rename');
    addTearDown(manager.dispose);
    final MonacoEditorController controller = await _pumpEditor(
      tester,
      managers: <InlineProgressManager>[manager],
      options: MonacoEditorOptions(wordWrap: MonacoWordWrap.on),
    );
    final ContentWidgetRegistry registry = _registry(tester);
    final Finder button = find.byKey(_buttonKey('rename'));

    manager.show(position: const Position(3, 1), title: 'Renaming symbol...');
    await tester.pump(const Duration(milliseconds: 500));
    expect(registry.contains(_renameId), isTrue);
    final Offset before = tester.getTopLeft(button);
    final double lineHeight = tester.getSize(button).height;

    // A long line 1 wraps into several view rows: the anchor's view line
    // moves down, and the content widget follows it on the next layout.
    final String longLine = List<String>.filled(200, 'x').join();
    controller.model.setValue('$longLine\ndef\nghi\n');
    await tester.pump();
    await tester.pump();

    expect(find.byKey(_buttonKey('rename')), findsOneWidget);
    final Offset after = tester.getTopLeft(button);
    expect(after.dy, greaterThan(before.dy));
    expect(
      (after.dy - before.dy) % lineHeight,
      moreOrLessEquals(0.0, epsilon: 0.01),
      reason: 'the widget moves down by whole view rows',
    );
    // Upstream `getPosition()` reads the operation's original range, so the
    // registry snapshot keeps the model anchor (the tracked decoration is
    // the channel that follows the text).
    expect(registry.positionFor(_renameId)!.position, const Position(3, 1));
    expect(_progressDecorations(tester), hasLength(1));
  });

  testWidgets(
    'the placeholder decoration stays on the content-decoration layer',
    (WidgetTester tester) async {
      final InlineProgressManager manager = InlineProgressManager(id: 'rename');
      addTearDown(manager.dispose);
      await _pumpEditor(tester, managers: <InlineProgressManager>[manager]);
      final ContentWidgetRegistry registry = _registry(tester);

      manager.show(position: const Position(2, 3), title: 'Renaming symbol...');
      await tester.pump(const Duration(milliseconds: 500));

      // Both channels are live while the spinner shows: the model-side
      // decoration (content-decoration layer) and the content widget.
      final List<EditorDecoration> decorations = _progressDecorations(tester);
      expect(decorations, hasLength(1));
      expect(decorations.single.range, Range(2, 3, 2, 3));
      expect(registry.contains(_renameId), isTrue);

      manager.clear();
      await tester.pump();
      expect(_progressDecorations(tester), isEmpty);
      expect(registry.contains(_renameId), isFalse);
    },
  );
}
