// Upstream-derived widget tests for the wave148 SemiCodeEditor sticky
// folding-source / hidden-range / EOF-bound wiring (MON-F-55).
//
// Upstream references (VS Code bfbf12b35b9 = 1.148.0):
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollModelProvider.ts`
//    (`StickyModelFromCandidateSyntaxFoldingProvider`): the sticky folding
//    candidate is built from the registered folding range providers only
//    (`_updateProvider`); `createModelFromProvider` returns
//    `provider.value?.compute(token) ?? null` and `isModelValid` is
//    `model !== null`. `SyntaxRangeProvider` there is constructed **without**
//    the indentation fallback, so all-null provider results are INVALID and
//    the chain tries indentation, while any array result — even `[]` — is a
//    VALID (possibly empty) folding model that stops the chain.
//  * `src/vs/editor/contrib/folding/browser/syntaxRangeProvider.ts`
//    (`collectSyntaxRanges`): `rangeData` stays `null` until one provider
//    resolves with an array; mixed `null` + `[]` takes the array result.
//  * `src/vs/editor/contrib/folding/browser/folding.ts:289`: the normal
//    folding model's `SyntaxRangeProvider` DOES get the `IndentRangeProvider`
//    fallback, so an all-null provider set still yields indentation folds.
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollProvider.ts:103,
//    228`: `onDidChangeHiddenAreas -> update()`; the candidate provider filters
//    candidates against `editor._getViewModel()?.getHiddenAreas()`, which is
//    the merged hidden ranges of `ViewModel.setHiddenAreas` (folds + arbitrary
//    hidden lines, `viewModelLines.ts:1035 normalizeLineRanges`).
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollWidget.ts:155-175`
//    (`_findRenderingData`): row validity compares the candidate line number
//    with `viewModel.getLineCount()` — the wrapping-aware **view** line count —
//    not the document's model line count.
//
// The port additionally lets a host supply an explicit folding model
// (`SemiCodeEditor.foldingRegions` / `collapsedRegions`); a non-null list is
// PRESENT even when empty (the explicit-empty model is the port counterpart of
// an empty provider array), while `null`/absent is INVALID.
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
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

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

Finder _rowText(int rowLine, String text) =>
    find.descendant(of: _stickyRow(rowLine), matching: find.text(text));

Finder _foldToggle(int startLine) =>
    find.byKey(ValueKey<String>('monaco-fold-toggle-$startLine'));

/// 9 lines: root (1..7 indentation scope) > child (2..6).
const String _nestedText =
    'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

/// 2 model lines; line 2 is long enough to wrap into 4 view lines at column 10
/// (total view line count 5 vs document line count 2).
const String _wrappedText =
    'root\n  alpha beta gamma delta epsilon zeta';

class _FixedSymbolProvider implements DocumentSymbolProvider {
  _FixedSymbolProvider(this.symbols);

  final List<DocumentSymbol> symbols;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => symbols;
}

class _NullFoldingProvider implements FoldingRangeProvider {
  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async => null;
}

class _FixedFoldingProvider implements FoldingRangeProvider {
  _FixedFoldingProvider(this.ranges);

  final List<MonacoFoldingRange> ranges;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async => ranges;
}

DocumentSymbol _symbol(String name, int startLine, int endLine) =>
    DocumentSymbol(
      name: name,
      kind: 'class',
      range: Range(startLine, 1, endLine, 1),
      selectionRange: Range(startLine, 1, startLine, 6),
    );

/// Past the zero-duration `_scheduleFoldingRanges` timer and its async
/// `provideFoldingRangesOrNull` result.
Future<void> _settleFolds(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

/// Past the 300 ms `StickyModelProvider` delayer.
Future<void> _settleChain(WidgetTester tester) async {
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

SemiCodeEditorStateOf _state(WidgetTester tester) =>
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('explicit empty foldingRegions is a valid empty sticky folding '
      'model and stops the indentation fallback', (WidgetTester tester) async {
    // The host supplied a folding model: `foldingRegions: []` is a PRESENT
    // source, the port counterpart of an empty provider array. Upstream
    // `sanitizeRanges([])` still builds (empty) `FoldingRegions`,
    // `isModelValid` only rejects `null`, so the (empty) folding model is
    // valid and the chain must not reach the indentation provider.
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
          foldingRegions: const <FoldingRegion>[],
        ),
      ),
    );
    await tester.pump();
    scroll.setScrollPosition(top: 100);
    await tester.pump();

    // The indentation tree of `_nestedText` would render `root` and `child`.
    expect(find.byKey(_stickyScrollKey), findsNothing);
    expect(_stickyRows(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('explicit empty collapsedRegions is a valid empty sticky folding '
      'model and stops the indentation fallback', (WidgetTester tester) async {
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
          collapsedRegions: const <FoldingRegion>[],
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

  testWidgets('an absent folding source lets the sticky indentation model '
      'provide the rows', (WidgetTester tester) async {
    // No host list, no provider: the folding candidate is INVALID and the
    // chain falls through to indentation.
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
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('updating the host folding source re-selects absent and explicit '
      'empty models', (WidgetTester tester) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _nestedText,
      options: MonacoEditorOptions(stickyScroll: true),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    Widget editor({List<FoldingRegion>? foldingRegions,
      List<FoldingRegion>? collapsedRegions}) => _host(
      SemiCodeEditor(
        controller: controller,
        scrollState: scroll,
        foldingRegions: foldingRegions,
        collapsedRegions: collapsedRegions,
      ),
    );
    Future<void> rebuild(Widget widget) async {
      await tester.pumpWidget(widget);
      await tester.pump();
    }

    await rebuild(editor());
    scroll.setScrollPosition(top: 100);
    await tester.pump();
    expect(_stickyRows(), findsNWidgets(2));
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);

    // Absent -> explicit empty `foldingRegions`: PRESENT, valid empty model.
    await rebuild(editor(foldingRegions: const <FoldingRegion>[]));
    expect(find.byKey(_stickyScrollKey), findsNothing);
    expect(_stickyRows(), findsNothing);

    // Explicit empty `foldingRegions` -> explicit empty `collapsedRegions`:
    // still a PRESENT empty source (the nullable field distinguishes it from
    // "not supplied").
    await rebuild(editor(collapsedRegions: const <FoldingRegion>[]));
    expect(find.byKey(_stickyScrollKey), findsNothing);
    expect(_stickyRows(), findsNothing);

    // Both omitted again: ABSENT, so indentation returns.
    await rebuild(editor());
    expect(_stickyRows(), findsNWidgets(2));
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('all-null folding providers are INVALID for sticky folding and '
      'fall back to indentation', (WidgetTester tester) async {
    // `SyntaxRangeProvider` for the sticky candidate has no indentation
    // fallback: every provider returning null leaves `rangeData == null`,
    // `compute` returns null and the sticky chain tries indentation.
    final FoldingRangeService service = FoldingRangeService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _NullFoldingProvider(),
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
    await _settleFolds(tester);
    scroll.setScrollPosition(top: 100);
    await tester.pump();

    expect(_stickyRows(), findsNWidgets(2));
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('all-null providers keep the normal folding model indentation '
      'fallback (folding.ts:289)', (WidgetTester tester) async {
    // Upstream builds the normal folding model's `SyntaxRangeProvider` with
    // `IndentRangeProvider` as fallback: an all-null provider result still
    // produces the indentation folds for the gutter/folding model, while the
    // sticky candidate source stays INVALID (previous test).
    final FoldingRangeService service = FoldingRangeService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _NullFoldingProvider(),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'def a():\n    b = 1\n    c = 2\nd = 3',
      languageId: 'dart',
      options: MonacoEditorOptions(stickyScroll: false),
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
    await _settleFolds(tester);

    expect(_foldToggle(1), findsOneWidget);
    expect(_foldToggle(2), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mixed null and empty-array providers are a valid empty sticky '
      'folding model', (WidgetTester tester) async {
    // `collectSyntaxRanges` initialises `rangeData = []` as soon as one
    // provider resolves with an array; mixed null + [] therefore takes the
    // array result: VALID, empty folding model, no indentation fallback.
    final FoldingRangeService service = FoldingRangeService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _NullFoldingProvider(),
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FixedFoldingProvider(const <MonacoFoldingRange>[]),
    );
    final DocumentSymbolService symbols = DocumentSymbolService();
    symbols.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FixedSymbolProvider(const <DocumentSymbol>[]),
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
          documentSymbolService: symbols,
        ),
      ),
    );
    await _settleFolds(tester);
    scroll.setScrollPosition(top: 100);
    await tester.pump();
    await _settleChain(tester);

    expect(find.byKey(_stickyScrollKey), findsNothing);
    expect(_stickyRows(), findsNothing);
    // The normal folding model also received the empty array (not the
    // indentation fallback): no fold toggle on the indented root.
    expect(_foldToggle(1), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an explicit empty folding source wins in the async provider '
      'chain and stops indentation', (WidgetTester tester) async {
    // Outline provider returns no symbols (INVALID); the folding candidate is
    // built from the explicit-present empty source through `fromSource` /
    // `resolveStickyFoldingSource`: VALID empty model, so the chain never
    // reaches its indentation provider.
    final DocumentSymbolService symbols = DocumentSymbolService();
    symbols.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FixedSymbolProvider(const <DocumentSymbol>[]),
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
          foldingRegions: const <FoldingRegion>[],
          documentSymbolService: symbols,
        ),
      ),
    );
    await tester.pump();
    scroll.setScrollPosition(top: 100);
    await tester.pump();
    await _settleChain(tester);

    expect(find.byKey(_stickyScrollKey), findsNothing);
    expect(_stickyRows(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a provider array is a valid sticky folding source that stops '
      'indentation and follows the provider ranges', (
    WidgetTester tester,
  ) async {
    // The provider range (1, 3) is the sticky folding model: row 1 only (the
    // indentation tree would also expose `child` on row 2). The normal folding
    // model follows the same provider ranges (no indentation toggle at 2).
    final FoldingRangeService service = FoldingRangeService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FixedFoldingProvider(<MonacoFoldingRange>[
        const MonacoFoldingRange(startLine: 1, endLine: 3),
      ]),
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
    await _settleFolds(tester);
    expect(_foldToggle(1), findsOneWidget);
    expect(_foldToggle(2), findsNothing);
    scroll.setScrollPosition(top: 40);
    await tester.pump();

    expect(_stickyRows(), findsNWidgets(1));
    expect(_stickyRow(1), findsOneWidget);
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_stickyRow(2), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('removing the folding provider resets the sticky syntax source '
      'and restores indentation', (WidgetTester tester) async {
    final FoldingRangeService service = FoldingRangeService();
    final registration = service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FixedFoldingProvider(<MonacoFoldingRange>[
        const MonacoFoldingRange(startLine: 1, endLine: 3),
      ]),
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
    await _settleFolds(tester);
    scroll.setScrollPosition(top: 40);
    await tester.pump();
    expect(_stickyRows(), findsNWidgets(1));
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_stickyRow(2), findsNothing);

    // `foldingRangeProvider.onDidChange` removes the only provider: no
    // matching provider is left, so the stored syntax source must be dropped
    // and the sticky chain (and normal folding model) use indentation again.
    registration();
    await _settleFolds(tester);
    scroll.setScrollPosition(top: 40);
    await tester.pump();
    expect(_stickyRows(), findsNWidgets(2));
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(2, '  child'), findsOneWidget);
    expect(_stickyRow(2), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hiddenAreas filter sticky candidates before the maxLineCount '
      'cap like upstream getHiddenAreas', (WidgetTester tester) async {
    // 20 lines; `ViewModel.setHiddenAreas` hides the whole model range
    // 13..17 (no visible head row; view line count 15). Outline: top-level
    // `A` (13..17) and top-level `B` (15..20); candidates A (13, 16) and
    // B (15, 19). A is fully inside the hidden area (`end <= hiddenEnd + 1`
    // holds), B spills past it (19 > 18) and is kept. At scrollTop 240 the
    // viewport top is model line 12; both candidates pass the viewport test
    // and both display lines (13 and 15) are valid under the view line count
    // bound (<= 15), so a maxLineCount of 1 distinguishes them: without the
    // hidden-area filter hidden A would take the slot and render row 13;
    // upstream filters A before the cap and keeps B (row 15).
    final DocumentSymbolService service = DocumentSymbolService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _FixedSymbolProvider(<DocumentSymbol>[
        _symbol('A', 13, 17),
        _symbol('B', 15, 20),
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
          documentSymbolService: service,
        ),
      ),
    );
    await tester.pump();
    _state(tester).setHiddenAreasForTest(<
      ({int startLineNumber, int endLineNumberExclusive})
    >[(startLineNumber: 13, endLineNumberExclusive: 18)]);
    await tester.pump();
    scroll.setScrollPosition(top: 240);
    await tester.pump();
    await _settleChain(tester);

    expect(_stickyRows(), findsNWidgets(1));
    expect(_stickyRow(15), findsOneWidget);
    expect(_rowText(15, 'line 15'), findsOneWidget);
    expect(_stickyRow(13), findsNothing);

    // Removing the hidden area restores the first outline candidate: with the
    // hidden lines visible again, view line 13 starts A (at scrollTop 260).
    _state(tester).setHiddenAreasForTest(<
      ({int startLineNumber, int endLineNumberExclusive})
    >[]);
    await tester.pump();
    scroll.setScrollPosition(top: 260);
    await tester.pump();
    await _settleChain(tester);
    expect(_stickyRow(13), findsOneWidget);
    expect(_rowText(13, 'line 13'), findsOneWidget);
    expect(_stickyRow(15), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('EOF preview row validity uses viewLineCount (wrapping-aware), '
      'not the document line count', (WidgetTester tester) async {
    // A 2-line document whose last line wraps into 4 view rows: view line
    // count is 5 while the document has 2 model lines. The indentation scope
    // (1, 2) has `endLineNumbers[0] = 3`; upstream `_findRenderingData`
    // compares 3 <= viewModel.getLineCount() (5) so the preview row is VALID
    // and rendered. The old document-line-count bound (2) treated it as
    // invalid and cleared the whole widget.
    final MonacoEditorController controller = MonacoEditorController(
      text: _wrappedText,
      options: MonacoEditorOptions(
        stickyScroll: true,
        wordWrap: MonacoWordWrap.wordWrapColumn,
        wordWrapColumn: 10,
        wrappingIndent: MonacoWrappingIndent.none,
      ),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
    );
    await tester.pump();
    // View row 2 is the first wrapped segment of model line 2: the scope (1, 2)
    // is sticky at the viewport top while the view model still counts 5 rows.
    scroll.setScrollPosition(top: 30);
    await tester.pump();

    expect(_stickyRows(), findsNWidgets(1));
    expect(_stickyRow(1), findsOneWidget);
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _hoverAt(tester, tester.getCenter(_stickyRow(1)));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    // Preview line 3 <= view line count 5: the row stays rendered (it now
    // shows the preview line's number/content instead of clearing).
    expect(find.byKey(_stickyScrollKey), findsOneWidget);
    expect(_stickyRows(), findsNWidgets(1));
    expect(_stickyRow(1), findsOneWidget);
    expect(_rowText(1, '3'), findsOneWidget);
    expect(_rowText(1, 'root'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_stickyRow(1), findsOneWidget);
    expect(_rowText(1, 'root'), findsOneWidget);
    expect(_rowText(1, '1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
