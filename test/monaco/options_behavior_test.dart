import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_cursor_style.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/find/find_controller.dart';

Widget _host(Widget child, {double width = 500, double height = 300}) =>
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

Future<MonacoEditorController> _pump(
  WidgetTester tester, {
  required String text,
  MonacoEditorOptions? options,
  List<FoldingRegion> foldingRegions = const <FoldingRegion>[],
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(controller: controller, foldingRegions: foldingRegions),
    ),
  );
  await tester.pump();
  return controller;
}

void main() {
  test('detectIndentation derives effective tabSize and insertSpaces', () {
    final MonacoEditorController spaces = MonacoEditorController(
      text: 'a\n    b\n',
    );
    addTearDown(spaces.dispose);
    expect(spaces.tabSize, 4);
    expect(spaces.insertSpaces, isTrue);

    final MonacoEditorController tabs = MonacoEditorController(
      text: 'a\n\tb\n',
    );
    addTearDown(tabs.dispose);
    expect(tabs.insertSpaces, isFalse);

    final MonacoEditorController disabled = MonacoEditorController(
      text: 'a\n  b\n',
      options: MonacoEditorOptions(
        detectIndentation: false,
        tabSize: 2,
        insertSpaces: false,
      ),
    );
    addTearDown(disabled.dispose);
    expect(disabled.tabSize, 2);
    expect(disabled.insertSpaces, isFalse);
  });

  testWidgets('cursor options reach the view', (WidgetTester tester) async {
    await _pump(
      tester,
      text: 'abc',
      options: MonacoEditorOptions(
        cursorStyle: MonacoCursorStyle.block,
        cursorBlinking: MonacoCursorBlinking.smooth,
        cursorWidth: 4,
      ),
    );
    final MonacoEditorView view = tester.widget<MonacoEditorView>(
      find.byType(MonacoEditorView),
    );
    expect(view.cursorStyle, EditorCursorStyle.block);
    expect(view.cursorBlinking, EditorCursorBlinking.smooth);
    expect(view.cursorWidth, 4);
  });

  testWidgets('renderLineHighlight controls line and gutter highlight', (
    WidgetTester tester,
  ) async {
    Future<void> check(
      MonacoRenderLineHighlight mode, {
      required bool line,
      required bool gutter,
    }) async {
      await _pump(
        tester,
        text: 'abc',
        options: MonacoEditorOptions(renderLineHighlight: mode),
      );
      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      final EditorLineNumberGutter gutterWidget = tester
          .widget<EditorLineNumberGutter>(find.byType(EditorLineNumberGutter));
      expect(view.showCurrentLine, line, reason: mode.name);
      // The active line-number colour is independent of
      // `renderLineHighlight` (`lineNumbers.ts:195-197` always appends
      // `active-line-number`; `currentLineHighlight.ts:184-189` gates only the
      // margin background).
      expect(gutterWidget.activeLineNumber, 1, reason: mode.name);
      expect(gutterWidget.showLineHighlight, gutter, reason: mode.name);
    }

    await check(MonacoRenderLineHighlight.none, line: false, gutter: false);
    await check(MonacoRenderLineHighlight.line, line: true, gutter: false);
    await check(MonacoRenderLineHighlight.gutter, line: false, gutter: true);
    await check(MonacoRenderLineHighlight.all, line: true, gutter: true);
  });

  testWidgets('folding options hide or limit gutter controls', (
    WidgetTester tester,
  ) async {
    const List<FoldingRegion> regions = <FoldingRegion>[
      FoldingRegion(startLine: 1, endLine: 2, isCollapsed: false),
      FoldingRegion(startLine: 3, endLine: 4, isCollapsed: false),
    ];
    await _pump(
      tester,
      text: 'a\nb\nc\nd\ne',
      options: MonacoEditorOptions(folding: false, foldingMaximumRegions: 1),
      foldingRegions: regions,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-fold-toggle-1')),
      findsNothing,
    );

    await _pump(
      tester,
      text: 'a\nb\nc\nd\ne',
      options: MonacoEditorOptions(
        showFoldingControls: MonacoShowFoldingControls.never,
      ),
      foldingRegions: regions,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-fold-toggle-1')),
      findsNothing,
    );

    await _pump(
      tester,
      text: 'a\nb\nc\nd\ne',
      options: MonacoEditorOptions(foldingMaximumRegions: 1),
      foldingRegions: regions,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-fold-toggle-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-fold-toggle-3')),
      findsNothing,
    );
  });

  testWidgets('matchBrackets: never disables the bracket-match decoration', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pump(
      tester,
      text: 'foo(bar)',
      options: MonacoEditorOptions(matchBrackets: MonacoMatchBrackets.never),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 4)),
    ]);
    await tester.pump();
    final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
      find.byKey(const ValueKey<String>('editor-underlays')),
    );
    final Iterable<EditorContentDecorationsLayer> layers = stack.layers
        .whereType<EditorContentDecorationsLayer>();
    expect(
      layers
          .expand((EditorContentDecorationsLayer layer) => layer.decorations)
          .where(
            (EditorDecoration d) => d.kind == EditorDecorationKind.bracketMatch,
          ),
      isEmpty,
    );
  });

  testWidgets('wordSeparators changes word-left movement', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController custom = await _pump(
      tester,
      text: 'a_b',
      options: MonacoEditorOptions(wordSeparators: '_'),
    );
    custom.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 4)),
    ]);
    custom.executeCommand('cursorWordLeft');
    expect(custom.primarySelection, Selection(1, 3, 1, 3));

    final MonacoEditorController normal = await _pump(tester, text: 'a_b');
    normal.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 4)),
    ]);
    normal.executeCommand('cursorWordLeft');
    expect(normal.primarySelection, Selection(1, 1, 1, 1));
  });

  testWidgets('multiCursorModifier ctrlCmd adds cursors with Ctrl+click', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pump(
      tester,
      text: 'abc\ndef',
      options: MonacoEditorOptions(
        multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
      ),
    );
    final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
    final MonacoEditorView view = tester.widget<MonacoEditorView>(
      find.byType(MonacoEditorView),
    );
    await tester.tapAt(origin + Offset(8, view.metrics.lineHeight * 0.5));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tapAt(origin + Offset(8, view.metrics.lineHeight * 1.5));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.selections, hasLength(2));
  });

  testWidgets('find seed modes and loop option', (WidgetTester tester) async {
    Future<String> seedFor(
      MonacoEditorOptions options,
      List<Selection> selections,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
        options: options,
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      controller.setSelections(selections);
      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, focusNode: focus)),
      );
      await tester.pump();
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      final TextField field = tester.widget<TextField>(
        find.byKey(const ValueKey<String>('monaco-find-search')),
      );
      return field.controller!.text;
    }

    expect(
      await seedFor(
        MonacoEditorOptions(
          find: const MonacoFindOptions(
            seedSearchStringFromSelection:
                MonacoSeedSearchStringFromSelection.never,
          ),
        ),
        <Selection>[Selection(1, 5, 1, 8)],
      ),
      '',
    );
    // `getSelectionSearchString` (`findController.ts:43-64`) reads
    // `editor.getSelection()` — the primary selection only — so the seed is
    // `'foo'` (the first selection) whatever the cursor count; the widget used
    // to gate the seed on `selections.length == 1` and returned `''` here.
    expect(
      await seedFor(
        MonacoEditorOptions(
          find: const MonacoFindOptions(
            seedSearchStringFromSelection:
                MonacoSeedSearchStringFromSelection.singleSelection,
          ),
        ),
        <Selection>[Selection(1, 1, 1, 4), Selection(1, 5, 1, 8)],
      ),
      'foo',
    );
    expect(
      await seedFor(MonacoEditorOptions(), <Selection>[
        Selection.collapsed(const Position(1, 6)),
      ]),
      'bar',
    );

    final MonacoEditorController loopController = MonacoEditorController(
      text: 'foo foo',
    );
    addTearDown(loopController.dispose);
    final FindController findController = FindController(
      loopController,
      loop: false,
    );
    addTearDown(findController.dispose);
    findController.updateOptions(const FindOptions(searchString: 'foo'));
    expect(findController.findNext(), isTrue);
    expect(findController.currentIndex, 0);
    expect(findController.findNext(), isTrue);
    expect(findController.currentIndex, 1);
    // loop: false stops at the last match.
    expect(findController.findNext(), isFalse);
    expect(findController.currentIndex, 1);
  });

  testWidgets('inlayHints.enabled=false suppresses injected hints', (
    WidgetTester tester,
  ) async {
    final InlayHintService service = InlayHintService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _InlayProvider(),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'var x',
      options: MonacoEditorOptions(
        inlayHints: const MonacoInlayHintsOptions(enabled: false),
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, inlayHintService: service)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final EditorLineWidget row = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .first;
    expect(row.line.text, 'var x');
  });

  testWidgets('ariaLabel and readOnlyMessage reach the root semantics', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      options: MonacoEditorOptions(
        readOnly: true,
        readOnlyMessage: 'Read only editor',
        ariaLabel: 'Custom editor',
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();
    expect(find.bySemanticsLabel('Custom editor'), findsOneWidget);
    final SemanticsNode node = tester.getSemantics(
      find.bySemanticsLabel('Custom editor'),
    );
    expect(node.hint, 'Read only editor');
    handle.dispose();
  });

  testWidgets('domReadOnly keeps text input disconnected', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      options: MonacoEditorOptions(domReadOnly: true),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, focusNode: focus)),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('SemiCodeView supports zoomLevel and Ctrl+wheel zoom', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        SemiCodeView(
          text: 'abc',
          fontSize: 12,
          zoomLevel: 2,
          mouseWheelZoom: true,
        ),
      ),
    );
    await tester.pump();
    MonacoEditorView view = tester.widget<MonacoEditorView>(
      find.byType(MonacoEditorView),
    );
    expect(view.metrics.fontSize, closeTo(14.4, 0.001));
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    pointer.hover(tester.getCenter(find.byType(MonacoEditorView)));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    view = tester.widget<MonacoEditorView>(find.byType(MonacoEditorView));
    expect(view.metrics.fontSize, closeTo(15.6, 0.001));
  });
}

class _InlayProvider implements InlayHintProvider {
  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => const <MonacoInlayHint>[
    MonacoInlayHint(position: Position(1, 4), label: ': int'),
  ];
}
