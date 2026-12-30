// Upstream-derived tests for the wave141 sticky-scroll residuals (MON-F-55):
//
//  * indentation model refresh: upstream recomputes the indentation provider
//    on content changes (the model chain is re-run after an edit and
//    `IndentRangeProvider.compute` reads the current text model), so the
//    sticky rows follow a new scope tree immediately; the model-level
//    provider tests live in `test/monaco/language/sticky_scroll_model_test.dart`.
//  * hidden-range caller-side filtering: upstream
//    `StickyLineCandidateProvider.getCandidateStickyLinesIntersecting` reads
//    `editor._getViewModel()?.getHiddenAreas()` and filters candidates
//    *before* the controller's viewport test and `maxLineCount` cap
//    (`stickyScrollProvider.ts:145-180`), so hidden candidates must not
//    consume a cap slot.
//  * `endLineNumbers` stays unclamped: upstream
//    `findScrollWidgetState` pushes `end + 1` (`stickyScrollController.ts:635`),
//    which is `lineCount + 1` for a scope ending on the last line; the widget
//    treats it as invalid (`_findRenderingData` counts no height ->
//    `totalHeight === 0` clears the widget; `_renderRootNode` skips the row).
//  * sticky line numbers follow `editor.lineNumbers.renderType`
//    (`stickyScrollWidget.ts` `RenderedStickyLine`): `'on'` absolute,
//    `'interval'` absolute on multiples of ten only, `'relative'`
//    `|line - editor.getPosition()!.lineNumber|` (0 on the cursor line),
//    `'off'` no text (the old negative-width gutter SizedBox is gone).
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child, {double width = 500, double height = 240}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

const ValueKey<String> _stickyScrollKey = ValueKey<String>(
  'monaco-sticky-scroll',
);

Finder _stickyRow(int line) =>
    find.byKey(ValueKey<String>('monaco-sticky-line-$line'));

/// Every `monaco-sticky-line-N` row key, ignoring the row background, text and
/// fold-icon keys that share the prefix.
Finder _stickyRows() => find.byWidgetPredicate((Widget widget) {
  final Key? key = widget.key;
  if (key is! ValueKey<String>) return false;
  final String value = key.value;
  return value.startsWith('monaco-sticky-line-') &&
      !value.startsWith('monaco-sticky-line-bg-') &&
      !value.startsWith('monaco-sticky-line-text-') &&
      !value.startsWith('monaco-sticky-fold-');
});

/// Text inside the row whose identity key is the scope start line [rowLine].
Finder _rowText(int rowLine, String text) =>
    find.descendant(of: _stickyRow(rowLine), matching: find.text(text));

Finder _inSticky(Finder matching) =>
    find.descendant(of: find.byKey(_stickyScrollKey), matching: matching);

/// The sticky row's hand-built `Semantics` node, keyed by the row's start
/// line (`monaco-sticky-semantics-<line>` in `_buildStickyLine`).
Semantics _rowSemantics(WidgetTester tester, int line) =>
    tester.widget<Semantics>(
      find.byKey(ValueKey<String>('monaco-sticky-semantics-$line')),
    );

/// 9 lines: root (1..7 indentation scope) > child (2..6).
const String _nestedText =
    'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

class _FixedSymbolProvider implements DocumentSymbolProvider {
  _FixedSymbolProvider(this.symbols);

  final List<DocumentSymbol> symbols;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => symbols;
}

/// Folding range provider that answers with the empty range list: a provider
/// exists (the sticky folding candidate is valid) but yields zero ranges.
class _EmptyFoldingRangeProvider implements FoldingRangeProvider {
  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async => const <MonacoFoldingRange>[];
}

DocumentSymbol _symbol(String name, int startLine, int endLine) =>
    DocumentSymbol(
      name: name,
      kind: 'class',
      range: Range(startLine, 1, endLine, 1),
      selectionRange: Range(startLine, 1, startLine, 6),
    );

Future<void> _settle(WidgetTester tester) async {
  // Past the 300 ms `StickyModelProvider` delayer.
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Future<TestGesture> _hoverAt(WidgetTester tester, Offset position) async {
  final TestGesture mouse = await tester.createGesture(
    kind: PointerDeviceKind.mouse,
  );
  addTearDown(mouse.removePointer);
  await mouse.addPointer();
  await mouse.moveTo(position);
  await tester.pump();
  return mouse;
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('a content edit refreshes the indentation sticky rows', (
    WidgetTester tester,
  ) async {
    // Upstream `onDidChangeModelContent` schedules a new sticky-model update
    // and `IndentRangeProvider.compute` reads the current text: the new scope
    // tree must be visible without a stale cache.
    final MonacoEditorController controller = MonacoEditorController(
      text: _nestedText,
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    controller.options = MonacoEditorOptions(
      stickyScroll: true,
      extraOptions: <String, Object?>{
        'stickyScroll': <String, Object?>{'defaultModel': 'indentationModel'},
      },
    );
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
        ),
      ),
    );
    await tester.pump();
    scroll.setScrollPosition(top: 100);
    await tester.pump();

    expect(_stickyRows(), findsNWidgets(2));
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);
    expect(_rowText(1, '1'), findsOneWidget);

    // Wrap the document in a new outer indented scope: every old line moves
    // one level deeper and a new scope header appears on line 1.
    final String wrapped =
        'top\n${_nestedText.split('\n').map((String l) => '  $l').join('\n')}';
    controller.applyTextInput(
      wrapped,
      selectionAnchorOffset: 0,
      selectionExtentOffset: 0,
    );
    await tester.pump();

    // No 300 ms wait: the synchronous indentation model reads the latest
    // scope tree on the rebuild triggered by the content change.
    expect(_stickyRows(), findsNWidgets(3));
    expect(_rowText(1, 'top'), findsOneWidget);
    expect(_rowText(2, '  root'), findsOneWidget);
    expect(_rowText(3, '    child'), findsOneWidget);
    // The old scope headers are no longer the rows.
    expect(_rowText(1, 'root'), findsNothing);
    expect(_stickyRow(3), findsOneWidget);

    // Editing the scope tree back restores the old rows.
    controller.applyTextInput(
      _nestedText,
      selectionAnchorOffset: 0,
      selectionExtentOffset: 0,
    );
    await tester.pump();
    expect(_stickyRows(), findsNWidgets(2));
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);
    expect(_stickyRow(3), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the indentation sticky model refreshes through the async chain '
      'after an edit', (WidgetTester tester) async {
    // A symbol service makes `_syncStickyModelProvider` build the candidate
    // chain. The provider returns no symbols (outline INVALID), the host
    // supplied no folds (folding INVALID), so the chain resolves the
    // indentation provider; an edit must re-run it with the new text.
    final DocumentSymbolService service = DocumentSymbolService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FixedSymbolProvider(const <DocumentSymbol>[]),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: _nestedText,
      languageId: 'dart',
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    controller.options = MonacoEditorOptions(stickyScroll: true);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
          documentSymbolService: service,
        ),
      ),
    );
    await tester.pump();
    await _settle(tester);
    scroll.setScrollPosition(top: 100);
    await tester.pump();
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);

    final String wrapped =
        'top\n${_nestedText.split('\n').map((String l) => '  $l').join('\n')}';
    controller.applyTextInput(
      wrapped,
      selectionAnchorOffset: 0,
      selectionExtentOffset: 0,
    );
    await tester.pump();
    // Before the delayer fires the synchronous fallback already shows the new
    // tree; after it fires the chain result must be the same new tree (the
    // indentation provider reads `_stickyIndentationScopes` fresh).
    expect(_rowText(1, 'top'), findsOneWidget);
    await _settle(tester);
    expect(_rowText(1, 'top'), findsOneWidget);
    expect(_rowText(2, '  root'), findsOneWidget);
    expect(_rowText(3, '    child'), findsOneWidget);
    expect(_rowText(1, 'root'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a folding source with only invalid ranges is a valid empty '
      'model and suppresses the indentation fallback', (
    WidgetTester tester,
  ) async {
    // Upstream `collectSyntaxRanges` drops impossible ranges (`end > start`),
    // `sanitizeRanges([])` still produces an (empty) `FoldingRegions`, and
    // `StickyModelFromCandidateFoldingProvider.isModelValid` only rejects
    // `null`: the empty folding model is VALID, so the chain never reaches
    // indentation. The indentation tree of `_nestedText` would otherwise
    // render `root` and `child` rows.
    final MonacoEditorController controller = MonacoEditorController(
      text: _nestedText,
      options: MonacoEditorOptions(stickyScroll: true),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
          // A one-line "fold" hides nothing: `_sortedFoldRegions` drops it,
          // leaving a folding source with zero foldable ranges.
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 1),
          ],
        ),
      ),
    );
    await tester.pump();
    scroll.setScrollPosition(top: 100);
    await tester.pump();

    expect(find.byKey(_stickyScrollKey), findsNothing);
    expect(_stickyRows(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a folding range provider returning zero ranges keeps the '
      'folding model valid (no indentation rows)', (
    WidgetTester tester,
  ) async {
    final FoldingRangeService service = FoldingRangeService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _EmptyFoldingRangeProvider(),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: _nestedText,
      languageId: 'dart',
      options: MonacoEditorOptions(stickyScroll: true),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
          foldingRangeService: service,
        ),
      ),
    );
    // Let the scheduled folding-range computation run (the provider result now
    // decides the sticky syntax source's validity, not just the registry).
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    scroll.setScrollPosition(top: 100);
    await tester.pump();

    expect(find.byKey(_stickyScrollKey), findsNothing);
    expect(_stickyRows(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden candidates are filtered before the maxLineCount cap', (
    WidgetTester tester,
  ) async {
    // View model hidden areas come from the collapsed fold 2..6 (hidden model
    // lines 3..6; view line count 16). Outline: top-level `A` (3..5) and
    // top-level `B` (5..9). `A`'s candidate (3, 4) is fully inside the hidden
    // area, while `B`'s candidate (5, 8) spills past it and is kept
    // (`end <= hiddenEnd + 1` fails for 8). At scrollTop 28 the viewport top
    // is the fold header view row (view line 2): both candidates pass the
    // `top`/`getTopForLineNumber` viewport test and are valid rows under the
    // wrapping-aware `viewLineCount` bound (3 and 5 <= 16), so a cap of 1
    // distinguishes the two orders: old order lets hidden `A` take the slot
    // and keeps row 3; upstream filters `A` in the candidate provider before
    // the cap and keeps `B` (row 5).
    final DocumentSymbolService service = DocumentSymbolService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FixedSymbolProvider(<DocumentSymbol>[
        _symbol('A', 3, 5),
        _symbol('B', 5, 9),
      ]),
    );
    final List<String> lines = <String>[
      for (int i = 1; i <= 20; i++) 'line $i',
    ];
    final MonacoEditorController controller = MonacoEditorController(
      text: lines.join('\n'),
      languageId: 'dart',
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    controller.options = MonacoEditorOptions(
      stickyScroll: true,
      extraOptions: <String, Object?>{
        'stickyScroll': <String, Object?>{'maxLineCount': 1},
      },
    );
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 2, endLine: 6, isCollapsed: true),
          ],
          documentSymbolService: service,
        ),
      ),
    );
    await tester.pump();
    scroll.setScrollPosition(top: 28);
    await tester.pump();
    await _settle(tester);

    expect(_stickyRows(), findsNWidgets(1));
    expect(_stickyRow(5), findsOneWidget);
    expect(_rowText(5, 'line 5'), findsOneWidget);
    expect(_stickyRow(3), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('relative line numbers render the distance to the primary cursor', (
    WidgetTester tester,
  ) async {
    // `RenderedStickyLine`: `Math.abs(lineNumber - editor.getPosition()!.lineNumber)`,
    // with no absolute-number exception for the cursor line (so that row
    // renders `0`, unlike the gutter).
    final MonacoEditorController controller = MonacoEditorController(
      text: _nestedText,
      options: MonacoEditorOptions(
        stickyScroll: true,
        lineNumbers: MonacoLineNumbers.relative,
      ),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
        ),
      ),
    );
    await tester.pump();
    // Cursor on line 2 while the document is still at the top.
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(2, 2)),
    ]);
    await tester.pump();
    // Scroll past both scope heads without moving the cursor.
    scroll.setScrollPosition(top: 100);
    await tester.pump();

    expect(_stickyRows(), findsNWidgets(2));
    // row 1: |1 - 2| = 1; row 2 is the cursor's line: |2 - 2| = 0.
    expect(_rowText(1, '1'), findsOneWidget);
    expect(_rowText(2, '0'), findsOneWidget);
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);

    // Move the cursor onto a visible line inside the scope: both labels
    // follow the primary cursor.
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(6, 1)),
    ]);
    await tester.pump();
    expect(scroll.scrollTop, 100);
    expect(_rowText(1, '5'), findsOneWidget); // |1 - 6|
    expect(_rowText(2, '4'), findsOneWidget); // |2 - 6|
    expect(_rowText(1, '1'), findsNothing);
    expect(_rowText(2, '0'), findsNothing);

    // Back to absolute rendering under `lineNumbers: 'on'`.
    controller.options = MonacoEditorOptions(
      stickyScroll: true,
      lineNumbers: MonacoLineNumbers.on,
    );
    await tester.pump();
    expect(_rowText(1, '1'), findsOneWidget);
    expect(_rowText(2, '2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('interval line numbers show absolute numbers only every ten lines', (
    WidgetTester tester,
  ) async {
    // 25 single-letter lines so row content can never collide with a number.
    final String text = List<String>.generate(
      25,
      (int i) => String.fromCharCode(0x61 + i),
    ).join('\n');
    final MonacoEditorController controller = MonacoEditorController(
      text: text,
      options: MonacoEditorOptions(
        stickyScroll: true,
        lineNumbers: MonacoLineNumbers.interval,
      ),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
          // Nested folds: outer row 11 (not a multiple of ten) containing
          // inner row 20, so both rows stick while scrolled into the inner
          // scope.
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 11, endLine: 24),
            FoldingRegion(startLine: 20, endLine: 24),
          ],
        ),
      ),
    );
    await tester.pump();
    // Line 21 at the viewport top: both scopes are sticky.
    scroll.setScrollPosition(top: 4 + 20 * 19.0 + 5);
    await tester.pump();

    expect(_stickyRow(11), findsOneWidget);
    expect(_stickyRow(20), findsOneWidget);
    // 11 is not a multiple of ten: `RenderedStickyLine` leaves the inner line
    // number text empty, while 20 renders its absolute line number.
    expect(_rowText(11, '11'), findsNothing);
    expect(_rowText(20, '20'), findsOneWidget);
    // Contents still render (line 11 = 'k', line 20 = 't').
    expect(_rowText(11, 'k'), findsOneWidget);
    expect(_rowText(20, 't'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lineNumbers: off renders sticky rows without a number gutter', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _nestedText,
      options: MonacoEditorOptions(
        stickyScroll: true,
        lineNumbers: MonacoLineNumbers.off,
      ),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
        ),
      ),
    );
    await tester.pump();
    scroll.setScrollPosition(top: 100);
    await tester.pump();

    // The line-number slot is omitted instead of a `width: 0 - 26` SizedBox
    // (BoxConstraints negative width assert), and no number text renders.
    expect(tester.takeException(), isNull);
    expect(_stickyRows(), findsNWidgets(2));
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);
    expect(_rowText(1, '1'), findsNothing);
    expect(_rowText(2, '2'), findsNothing);
    expect(_inSticky(find.text('1')), findsNothing);
  });

  testWidgets(
    'the sticky row semantics label carries the rendered absolute number',
    (WidgetTester tester) async {
      // `lineNumbers: 'on'` (the default): the rendered line-number text is
      // the absolute number (`stickyScrollWidget.ts:506-507`), so the row's
      // accessible name keeps `<line>: <content>`. This is the baseline the
      // relative/interval tests below deviate from.
      final MonacoEditorController controller = MonacoEditorController(
        text: _nestedText,
        options: MonacoEditorOptions(stickyScroll: true),
      );
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
      );
      await tester.pump();
      scroll.setScrollPosition(top: 100);
      await tester.pump();

      expect(_stickyRows(), findsNWidgets(2));
      expect(_rowText(1, '1'), findsOneWidget);
      expect(_rowText(2, '2'), findsOneWidget);
      expect(_rowSemantics(tester, 1).properties.label, '1: root');
      expect(_rowSemantics(tester, 2).properties.label, '2:   child');
    },
  );

  testWidgets('the sticky row semantics label follows relative line numbers', (
    WidgetTester tester,
  ) async {
    // Upstream has no aria-label on the rows (`grep aria-label` over
    // `contrib/stickyScroll/browser/*` finds nothing): the accessible name
    // comes from the DOM text, whose line-number span carries the *rendered*
    // number — `stickyScrollWidget.ts:508-509` writes
    // `Math.abs(lineNumber - editor.getPosition()!.lineNumber)` into
    // `innerLineNumberHTML.innerText`. So in `relative` mode the row must
    // announce the relative distance, not the absolute line.
    final MonacoEditorController controller = MonacoEditorController(
      text: _nestedText,
      options: MonacoEditorOptions(
        stickyScroll: true,
        lineNumbers: MonacoLineNumbers.relative,
      ),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
    );
    await tester.pump();
    // Cursor on line 2, document scrolled past both scope heads.
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(2, 2)),
    ]);
    await tester.pump();
    scroll.setScrollPosition(top: 100);
    await tester.pump();

    expect(_stickyRows(), findsNWidgets(2));
    // The painted numbers are |1 - 2| = 1 and |2 - 2| = 0...
    expect(_rowText(1, '1'), findsOneWidget);
    expect(_rowText(2, '0'), findsOneWidget);
    // ...and the accessible names announce exactly those.
    expect(_rowSemantics(tester, 1).properties.label, '1: root');
    expect(_rowSemantics(tester, 2).properties.label, '0:   child');

    // The labels track the primary cursor like the rendered numbers do.
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(6, 1)),
    ]);
    await tester.pump();
    expect(_rowText(1, '5'), findsOneWidget); // |1 - 6|
    expect(_rowText(2, '4'), findsOneWidget); // |2 - 6|
    expect(_rowSemantics(tester, 1).properties.label, '5: root');
    expect(_rowSemantics(tester, 2).properties.label, '4:   child');
  });

  testWidgets('the sticky row semantics label follows interval line numbers', (
    WidgetTester tester,
  ) async {
    // 25 single-letter lines so row content can never collide with a number.
    final String text = List<String>.generate(
      25,
      (int i) => String.fromCharCode(0x61 + i),
    ).join('\n');
    final MonacoEditorController controller = MonacoEditorController(
      text: text,
      options: MonacoEditorOptions(
        stickyScroll: true,
        lineNumbers: MonacoLineNumbers.interval,
      ),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 11, endLine: 24),
            FoldingRegion(startLine: 20, endLine: 24),
          ],
        ),
      ),
    );
    await tester.pump();
    // Line 21 at the viewport top: both scopes are sticky.
    scroll.setScrollPosition(top: 4 + 20 * 19.0 + 5);
    await tester.pump();

    expect(_stickyRow(11), findsOneWidget);
    expect(_stickyRow(20), findsOneWidget);
    // `stickyScrollWidget.ts:506-507`: the inner line-number text exists only
    // on multiples of ten, so row 11 paints no number at all and its
    // accessible name is the content alone; row 20 announces `20`.
    expect(_rowText(11, '11'), findsNothing);
    expect(_rowText(11, 'k'), findsOneWidget);
    expect(_rowSemantics(tester, 11).properties.label, 'k');
    expect(_rowText(20, '20'), findsOneWidget);
    expect(_rowSemantics(tester, 20).properties.label, '20: t');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a scope ending on the last line previews the unclamped end + 1 '
      'and clears the widget until Shift is released', (
    WidgetTester tester,
  ) async {
    // root at line 1 with indented body through the 15-line EOF: indentation
    // scope (1, 15) -> sticky range (1, 16) -> `findScrollWidgetState` pushes
    // `endLineNumbers = [16]` (unclamped `end + 1`).
    final String text =
        'root\n${List<String>.generate(14, (int i) => '  body $i').join('\n')}';
    final MonacoEditorController controller = MonacoEditorController(
      text: text,
      options: MonacoEditorOptions(stickyScroll: true),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
        ),
      ),
    );
    await tester.pump();
    scroll.setScrollPosition(top: 100);
    await tester.pump();

    expect(_stickyRows(), findsNWidgets(1));
    expect(_rowText(1, '1'), findsOneWidget);
    expect(_rowText(1, 'root'), findsOneWidget);

    await _hoverAt(tester, tester.getCenter(_stickyRow(1)));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    // The previewed line is 16 > lineCount 15: upstream `_findRenderingData`
    // counts no valid candidate line (`totalHeight === 0`) and returns an
    // empty line list, so the widget clears (`_renderRootNode` -> `display:
    // none`).
    expect(find.byKey(_stickyScrollKey), findsNothing);
    expect(_stickyRows(), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    // KEY_UP clears `_showEndForLine`; the valid start line renders again.
    expect(_stickyRow(1), findsOneWidget);
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(1, '1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('previewing the last candidate at EOF skips only that invalid row',
      (WidgetTester tester) async {
    // Two scopes both ending on the last line: rows 1 and 2, with
    // `endLineNumbers = [16, 16]` for a 15-line document. Previewing row 2
    // (Shift hover) leaves candidate lines [1, 16]; upstream skips the invalid
    // 16 in `_renderRootNode` and lays out the remaining row (height =
    // rendered rows * lineHeight + lastLineRelativePosition).
    final String text = <String>[
      'root',
      '  child',
      // 2 header lines + 13 body lines = the 15-line document the folds end
      // on.
      for (int i = 0; i < 13; i++) '    body $i',
    ].join('\n');
    final MonacoEditorController controller = MonacoEditorController(
      text: text,
      options: MonacoEditorOptions(stickyScroll: true),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 15),
            FoldingRegion(startLine: 2, endLine: 15),
          ],
        ),
      ),
    );
    await tester.pump();
    scroll.setScrollPosition(top: 100);
    await tester.pump();

    expect(_stickyRows(), findsNWidgets(2));
    final double lineHeight = tester.getSize(_stickyRow(2)).height;
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);

    await _hoverAt(tester, tester.getCenter(_stickyRow(2)));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    // Row 2 previews line 16 (invalid) and disappears; row 1 stays at top 0.
    expect(_stickyRows(), findsNWidgets(1));
    expect(_stickyRow(1), findsOneWidget);
    expect(_stickyRow(2), findsNothing);
    expect(
      tester.getSize(find.byKey(_stickyScrollKey)).height,
      closeTo(lineHeight, 0.01),
    );

    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_stickyRows(), findsNWidgets(2));
    expect(_rowText(2, '  child'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
