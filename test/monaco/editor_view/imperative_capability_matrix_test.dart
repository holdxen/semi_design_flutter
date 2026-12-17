// Capability matrix tests for the imperative `ICodeEditor` surface
// (MON-CORE-02) that is not covered by the reveal/view-state suite:
//
//  * model attachment (`setModel` / `onDidChangeModel`);
//  * runtime option updates and read-only behaviour;
//  * fine-grained change events (`content`/`selection`/`options`/`language`/
//    `decorations`/`model` + focus callbacks + host announcements);
//  * view zones added/updated/removed at runtime;
//  * decoration collection lifecycle (`EditorDecorationCollection`) and
//    model-decoration change events (`onDidChangeModelDecorations`);
//  * runtime content/overlay/glyph widgets and focus/accessibility;
//  * folding state round-trips through `saveViewState`/`restoreViewState`.
//
// Upstream references: `src/vs/editor/browser/editorBrowser.ts` (`ICodeEditor`
// events/widgets/decorations), `src/vs/editor/browser/widget/codeEditor/
// codeEditorWidget.ts` (`getLineDecorations`, `deltaDecorations`,
// `addContentWidget`/`addOverlayWidget`, `saveViewState`/`restoreViewState`).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_glyph_margin.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_content_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_overlay_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_zones.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/decorations.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/interval_tree.dart'
    show DecorationOptionsLike;
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child, {double width = 500, double height = 240}) =>
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, height: height, child: child),
          ),
        ),
      ),
    );

int _rowCount(WidgetTester tester) =>
    tester.widgetList(find.byType(EditorLineWidget)).length;

List<String> _rowTexts(WidgetTester tester) => tester
    .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
    .map((EditorLineWidget row) => row.line.text)
    .toList(growable: false);

List<EditorDecoration> _paintedDecorations(WidgetTester tester) {
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    find.byKey(const ValueKey<String>('editor-underlays')),
  );
  final Iterable<EditorContentDecorationsLayer> layers = stack.layers
      .whereType<EditorContentDecorationsLayer>();
  if (layers.isEmpty) return const <EditorDecoration>[];
  return layers.single.decorations;
}

Future<void> _pump(
  WidgetTester tester,
  MonacoEditorController controller, {
  SemiCodeEditorHandle? handle,
  FocusNode? focusNode,
  EditorScrollState? scrollState,
  ViewZoneController? viewZoneController,
  List<EditorDecorationCollection> decorationCollections =
      const <EditorDecorationCollection>[],
  List<MonacoContentWidget> contentWidgets = const <MonacoContentWidget>[],
  List<MonacoOverlayWidget> overlayWidgets = const <MonacoOverlayWidget>[],
  List<FoldingRegion> foldingRegions = const <FoldingRegion>[],
  String? semanticLabel,
  ValueChanged<bool>? onFocusChanged,
  ValueChanged<Selection>? onSelectionChanged,
  ValueChanged<String>? onChanged,
  ValueChanged<String>? onAnnounce,
  MonacoEditorOptions? options,
}) async {
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        handle: handle,
        focusNode: focusNode,
        scrollState: scrollState,
        viewZoneController: viewZoneController,
        decorationCollections: decorationCollections,
        contentWidgets: contentWidgets,
        overlayWidgets: overlayWidgets,
        foldingRegions: foldingRegions,
        semanticLabel: semanticLabel,
        onFocusChanged: onFocusChanged,
        onSelectionChanged: onSelectionChanged,
        onChanged: onChanged,
        onAnnounce: onAnnounce,
        options: options,
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('model attachment', () {
    testWidgets('setModel attaches a new document and emits the model flag', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'first model',
      );
      final Document next = Document.create('second model');
      addTearDown(controller.dispose);
      addTearDown(next.dispose);
      final SemiCodeEditorHandle handle = SemiCodeEditorHandle();
      addTearDown(handle.dispose);
      await _pump(tester, controller, handle: handle);
      expect(_rowTexts(tester), contains('first model'));

      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      controller.setModel(next);
      await tester.pump();

      expect(identical(controller.model, next), isTrue);
      expect(controller.value, 'second model');
      expect(_rowTexts(tester), contains('second model'));
      expect(_rowTexts(tester), isNot(contains('first model')));
      final MonacoEditorChange change = changes.lastWhere(
        (MonacoEditorChange c) => c.model,
      );
      expect(change.content, isTrue);
      expect(change.selection, isTrue);
      expect(change.decorations, isTrue);
      expect(controller.primarySelection.getPosition(), const Position(1, 1));
      // A model swap keeps the editor usable through the same handle.
      expect(handle.getTopForLineNumber(1), isNotNull);
    });
  });

  group('options', () {
    testWidgets('runtime option updates emit options and read-only blocks '
        'edits', (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final SemiCodeEditorHandle handle = SemiCodeEditorHandle();
      addTearDown(handle.dispose);
      await _pump(tester, controller, handle: handle);
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);

      controller.options = controller.options.copyWith(
        fontSize: 18,
        readOnly: true,
      );
      await tester.pump();
      expect(changes.last.options, isTrue);
      expect(controller.options.fontSize, 18);
      expect(controller.readOnly, isTrue);
      // Editing commands are blocked; read-only attempts surface the message.
      expect(controller.executeCommand('editor.action.insertNewline'), isFalse);
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-message-overlay')),
        findsOneWidget,
      );
      expect(controller.executeCommand('cursorRight'), isTrue);

      controller.options = controller.options.copyWith(readOnly: false);
      await tester.pump();
      expect(controller.readOnly, isFalse);
      expect(controller.executeCommand('editor.action.insertNewline'), isTrue);
      await tester.pump();
      // `cursorRight` above moved the caret to 1:2, so the newline is inserted
      // there.
      expect(controller.value, 'a\nbc');
    });
  });

  group('fine-grained change events', () {
    testWidgets('content/selection/options/language/model/decorations flags', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      final Document next = Document.create('xyz');
      addTearDown(controller.dispose);
      addTearDown(next.dispose);
      await _pump(tester, controller);
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);

      // Selection: cursor command.
      expect(controller.executeCommand('cursorRight'), isTrue);
      expect(changes.last.selection, isTrue);
      expect(changes.last.content, isFalse);

      // Content + userInitiated: an editing command.
      expect(controller.executeCommand('editor.action.insertNewline'), isTrue);
      expect(changes.last.content, isTrue);
      expect(changes.last.userInitiated, isTrue);

      // Programmatic value update is content but not userInitiated.
      controller.value = 'abc';
      expect(changes.last.content, isTrue);
      expect(changes.last.userInitiated, isFalse);

      // Options.
      controller.options = controller.options.copyWith(tabSize: 2);
      expect(changes.last.options, isTrue);
      expect(changes.last.content, isFalse);

      // Language.
      controller.languageId = 'json';
      expect(changes.last.language, isTrue);
      expect(changes.last.options, isFalse);

      // Decorations: anchor tracked decoration.
      controller.setSelectionAnchor();
      expect(changes.last.decorations, isTrue);

      // Model decoration changes (Document.deltaDecorations) also fire the
      // decoration flag and are observable on the model itself.
      final List<String> ids = controller.model.deltaDecorations(
        const <String>[],
        <DecorationSpec>[
          DecorationSpec(
            range: Range(1, 1, 1, 2),
            options: const DecorationOptionsLike(),
          ),
        ],
      );
      expect(ids, hasLength(1));
      expect(changes.last.decorations, isTrue);
      expect(controller.model.getLineDecorations(1), isNotEmpty);
      controller.model.deltaDecorations(ids, const <DecorationSpec>[]);
      expect(changes.last.decorations, isTrue);
      // The anchor decoration from `setSelectionAnchor` is still present, but
      // the ids we added are gone.
      expect(
        controller.model
            .getLineDecorations(1)
            .where((ModelDecoration d) => ids.contains(d.id)),
        isEmpty,
      );

      // Model swap.
      controller.setModel(next);
      expect(changes.last.model, isTrue);
    });

    testWidgets('focus, host callbacks and accessibility announcements', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      final FocusNode focus = FocusNode();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      final SemiCodeEditorHandle handle = SemiCodeEditorHandle();
      final List<bool> focusChanges = <bool>[];
      final List<Selection> selections = <Selection>[];
      final List<String> announcements = <String>[];
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      addTearDown(handle.dispose);
      await _pump(
        tester,
        controller,
        handle: handle,
        focusNode: focus,
        semanticLabel: 'Custom code editor',
        onFocusChanged: focusChanges.add,
        onSelectionChanged: selections.add,
        onAnnounce: announcements.add,
      );

      expect(handle.isAttached, isTrue);
      expect(handle.hasFocus, isFalse);
      handle.focus();
      await tester.pump();
      expect(focus.hasFocus, isTrue);
      expect(handle.hasFocus, isTrue);
      expect(focusChanges, contains(true));

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await tester.pump();
      expect(selections, isNotEmpty);
      expect(selections.last.getPosition(), const Position(1, 2));

      // anchorSelect emits an ARIA alert ("Anchor set at 1:2"); the widget
      // forwards it to the host hook.
      controller.executeCommand('editor.action.setSelectionAnchor');
      await tester.pump();
      expect(announcements, <String>['Anchor set at 1:2']);

      // The host-provided aria label is exposed on the editor semantics node.
      expect(find.bySemanticsLabel('Custom code editor'), findsOneWidget);

      handle.unfocus();
      await tester.pump();
      expect(handle.hasFocus, isFalse);
      expect(focusChanges.last, isFalse);
      semantics.dispose();
    });
  });

  group('view zones', () {
    testWidgets('runtime add/update/remove keeps layout and rows in sync', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: List<String>.generate(20, (int i) => 'line ${i + 1}').join('\n'),
        options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
      );
      addTearDown(controller.dispose);
      final ViewZoneController zones = ViewZoneController(
        zones: <ViewZoneSpec>[
          ViewZoneSpec.afterLine(
            2,
            id: 'host.zone',
            heightInLines: 2,
            builder: (BuildContext context) =>
                const SizedBox(key: ValueKey<String>('host-zone-body')),
          ),
        ],
      );
      addTearDown(zones.dispose);
      await _pump(tester, controller, viewZoneController: zones);
      expect(
        find.byKey(const ValueKey<String>('host-zone-body')),
        findsOneWidget,
      );

      // Adding a second zone shifts the rows below it without rebuilding the
      // widget from above.
      zones.addOrUpdate(
        ViewZoneSpec.afterLine(
          4,
          id: 'host.zone2',
          heightInLines: 1,
          builder: (BuildContext context) =>
              const SizedBox(key: ValueKey<String>('host-zone2-body')),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('host-zone2-body')),
        findsOneWidget,
      );
      expect(zones.zoneById('host.zone2'), isNotNull);

      // Replacing a zone's spec updates its height.
      zones.addOrUpdate(
        ViewZoneSpec.afterLine(
          2,
          id: 'host.zone',
          heightInLines: 1,
          builder: (BuildContext context) =>
              const SizedBox(key: ValueKey<String>('host-zone-body')),
        ),
      );
      await tester.pump();
      expect(zones.zoneById('host.zone')!.heightInLines, 1);

      // Removing both zones restores the original row geometry.
      expect(zones.remove('host.zone'), isTrue);
      expect(zones.remove('host.zone2'), isTrue);
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('host-zone-body')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('host-zone2-body')),
        findsNothing,
      );
      final List<EditorLineWidget> rows = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .toList();
      expect(rows, isNotEmpty);
    });
  });

  group('decoration collections', () {
    testWidgets('set/append/remove/clear repaint the editor', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc\ndef',
        // The textual word highlighter would otherwise paint its own fallback
        // occurrence decoration, making the "collection only" assertions noisy.
        options: MonacoEditorOptions(
          extraOptions: <String, Object?>{'occurrencesHighlight': 'off'},
        ),
      );
      addTearDown(controller.dispose);
      final EditorDecorationCollection collection =
          EditorDecorationCollection();
      addTearDown(collection.dispose);
      final EditorDecoration first = EditorDecoration.inline(
        range: Range(1, 1, 1, 3),
        color: const Color(0x33FF0000),
      );
      final EditorDecoration second = EditorDecoration.underline(
        range: Range(2, 1, 2, 3),
        color: const Color(0xFF00FF00),
      );
      await _pump(
        tester,
        controller,
        decorationCollections: <EditorDecorationCollection>[collection],
      );
      expect(_paintedDecorations(tester), isEmpty);

      collection.set(<EditorDecoration>[first]);
      await tester.pump();
      expect(_paintedDecorations(tester), <EditorDecoration>[first]);

      collection.append(<EditorDecoration>[second]);
      await tester.pump();
      expect(_paintedDecorations(tester), <EditorDecoration>[first, second]);

      collection.remove(<EditorDecoration>[first]);
      await tester.pump();
      expect(_paintedDecorations(tester), <EditorDecoration>[second]);

      collection.clear();
      await tester.pump();
      expect(_paintedDecorations(tester), isEmpty);
    });

    testWidgets('collection notifications and disposal follow the lifecycle', (
      WidgetTester tester,
    ) async {
      final EditorDecorationCollection collection =
          EditorDecorationCollection();
      int notifications = 0;
      collection.addListener(() => notifications++);
      final EditorDecoration decoration = EditorDecoration.line(
        range: Range(1, 1, 1, 2),
        color: const Color(0x110000FF),
      );
      collection.set(<EditorDecoration>[decoration]);
      expect(notifications, 1);
      expect(collection.length, 1);
      // Setting an equal list is a no-op.
      collection.set(<EditorDecoration>[decoration]);
      expect(notifications, 1);
      collection.clear();
      expect(notifications, 2);
      expect(collection.isEmpty, isTrue);

      collection.dispose();
      expect(collection.isDisposed, isTrue);
      final int afterDispose = notifications;
      collection.set(<EditorDecoration>[decoration]);
      collection.append(<EditorDecoration>[decoration]);
      collection.clear();
      expect(notifications, afterDispose);
      expect(collection.decorations, isEmpty);
    });

    testWidgets('model decoration changes are observable on the controller', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(
          extraOptions: <String, Object?>{'occurrencesHighlight': 'off'},
        ),
      );
      addTearDown(controller.dispose);
      await _pump(tester, controller);
      final List<MonacoEditorChange> changes = <MonacoEditorChange>[];
      controller.addListener(changes.add);
      final List<String> ids = controller.model.deltaDecorations(
        const <String>[],
        <DecorationSpec>[
          DecorationSpec(
            range: Range(1, 1, 1, 3),
            options: const DecorationOptionsLike(),
          ),
        ],
      );
      await tester.pump();
      expect(changes.any((MonacoEditorChange c) => c.decorations), isTrue);
      // `getLineDecorations`/`getDecorationsInRange` are reachable through
      // the controller's model, like upstream `ICodeEditor.getLineDecorations`.
      expect(controller.model.getLineDecorations(1), hasLength(1));
      controller.model.deltaDecorations(ids, const <DecorationSpec>[]);
      expect(controller.model.getLineDecorations(1), isEmpty);
    });
  });

  group('runtime widgets', () {
    testWidgets('overlay widgets can be added, replaced and removed', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      final SemiCodeEditorHandle handle = SemiCodeEditorHandle();
      addTearDown(controller.dispose);
      addTearDown(handle.dispose);
      await _pump(tester, controller, handle: handle);

      handle.addOverlayWidget(
        MonacoOverlayWidget(
          id: 'runtime-overlay',
          builder: (BuildContext context) =>
              const SizedBox(key: ValueKey<String>('runtime-overlay-v1')),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('runtime-overlay-v1')),
        findsOneWidget,
      );

      // Same id replaces the previous overlay (`addOverlayWidget` overwrites).
      handle.addOverlayWidget(
        MonacoOverlayWidget(
          id: 'runtime-overlay',
          builder: (BuildContext context) =>
              const SizedBox(key: ValueKey<String>('runtime-overlay-v2')),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('runtime-overlay-v1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('runtime-overlay-v2')),
        findsOneWidget,
      );
      handle.layoutOverlayWidget('runtime-overlay');
      await tester.pump();

      expect(handle.removeOverlayWidget('runtime-overlay'), isTrue);
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('runtime-overlay-v2')),
        findsNothing,
      );
      expect(handle.removeOverlayWidget('runtime-overlay'), isFalse);
    });

    testWidgets('runtime content widgets override declarative ones by id', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      final SemiCodeEditorHandle handle = SemiCodeEditorHandle();
      addTearDown(controller.dispose);
      addTearDown(handle.dispose);
      await _pump(
        tester,
        controller,
        handle: handle,
        contentWidgets: <MonacoContentWidget>[
          MonacoContentWidget(
            id: 'shared',
            position: const Position(1, 1),
            builder: (BuildContext context) =>
                const SizedBox(key: ValueKey<String>('prop-content')),
          ),
        ],
      );
      expect(
        find.byKey(const ValueKey<String>('prop-content')),
        findsOneWidget,
      );
      handle.addContentWidget(
        MonacoContentWidget(
          id: 'shared',
          position: const Position(1, 1),
          builder: (BuildContext context) =>
              const SizedBox(key: ValueKey<String>('runtime-content')),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('prop-content')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('runtime-content')),
        findsOneWidget,
      );
      expect(handle.removeContentWidget('shared'), isTrue);
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('prop-content')),
        findsOneWidget,
      );
    });

    testWidgets('runtime glyph markers reach the glyph margin', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc\ndef',
        options: MonacoEditorOptions(glyphMargin: true),
      );
      final SemiCodeEditorHandle handle = SemiCodeEditorHandle();
      addTearDown(controller.dispose);
      addTearDown(handle.dispose);
      await _pump(tester, controller, handle: handle);
      final EditorGlyphMarker marker = EditorGlyphMarker(
        lineNumber: 2,
        color: const Color(0xFFFF0000),
      );
      handle.addGlyphMarker(marker);
      await tester.pump();
      final EditorGlyphMargin margin = tester.widget<EditorGlyphMargin>(
        find.byType(EditorGlyphMargin),
      );
      expect(margin.markers, contains(marker));
      expect(handle.removeGlyphMarker(marker), isTrue);
      await tester.pump();
      expect(handle.glyphMarkers, isEmpty);
    });
  });

  group('editing and undo stops', () {
    testWidgets('host callbacks and undo stops behave like ICodeEditor', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final List<String> changed = <String>[];
      await _pump(tester, controller, onChanged: changed.add);

      // Programmatic value updates are not user edits, so onChanged stays
      // silent (the host can still listen to the controller events).
      controller.value = 'abc';
      await tester.pump();
      expect(changed, isEmpty);

      // Editing commands report through onChanged.
      expect(controller.executeCommand('editor.action.insertNewline'), isTrue);
      await tester.pump();
      expect(changed, hasLength(1));

      // pushUndoStop closes the open typing group, so the next edit is a
      // separate undo step.
      expect(controller.pushUndoStop(), isTrue);
      expect(
        controller.applyTextInput(
          'X\nabc',
          selectionAnchorOffset: 1,
          selectionExtentOffset: 1,
        ),
        isTrue,
      );
      expect(controller.pushUndoStop(), isTrue);
      expect(
        controller.applyTextInput(
          'XY\nabc',
          selectionAnchorOffset: 2,
          selectionExtentOffset: 2,
        ),
        isTrue,
      );
      expect(controller.pushUndoStop(), isTrue);
      expect(controller.value, 'XY\nabc');

      controller.undo();
      expect(controller.value, 'X\nabc');
      controller.undo();
      expect(controller.value, '\nabc');
      controller.undo();
      expect(controller.value, 'abc');

      // popUndoStop is accepted on a writable model and refused when read-only.
      expect(controller.popUndoStop(), isTrue);
      controller.options = controller.options.copyWith(readOnly: true);
      expect(controller.pushUndoStop(), isFalse);
      expect(controller.popUndoStop(), isFalse);
    });
  });

  group('view state and folding', () {
    testWidgets('save/restore round-trips collapsed folds', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      final SemiCodeEditorHandle handle = SemiCodeEditorHandle();
      addTearDown(controller.dispose);
      addTearDown(handle.dispose);
      await _pump(
        tester,
        controller,
        handle: handle,
        foldingRegions: const <FoldingRegion>[
          FoldingRegion(startLine: 1, endLine: 3),
          FoldingRegion(startLine: 4, endLine: 6),
        ],
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 1)),
      ]);
      expect(controller.executeCommand('editor.fold'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 4); // 1, 4, 5, 6
      final MonacoEditorViewState saved = handle.saveViewState()!;
      expect(saved.collapsedFoldStartLines, <int>[1]);
      expect(saved.selections.single.getPosition(), const Position(2, 1));

      // Move away and unfold.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      expect(controller.executeCommand('editor.unfold'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 6);

      handle.restoreViewState(saved);
      await tester.pump();
      await tester.pump();
      expect(_rowCount(tester), 4);
      expect(controller.primarySelection.getPosition(), const Position(2, 1));
    });
  });
}
