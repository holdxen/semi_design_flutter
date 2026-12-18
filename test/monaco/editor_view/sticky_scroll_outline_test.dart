// Upstream-derived tests for the sticky-scroll outline model
// (`contrib/stickyScroll/browser/stickyScrollModelProvider.ts`,
// `stickyScrollProvider.ts`, `stickyScrollWidget.ts`).
//
// Covered here:
//  * the outline model really replaces the folding fallback when a
//    document-symbol provider exists, and `defaultModel:
//    'foldingProviderModel'` skips the outline provider;
//  * the async chain is queried once per document version, and a result that
//    arrives after a newer request is dropped;
//  * Shift+Click on a sticky row reveals the scope's end line
//    (`_revealLineInCenterIfOutsideViewport(new Position(endLineNumbers[i],
//    1))`) without moving the selection;
//  * the sticky widget exposes the upstream list/listitem roles and the row
//    text as its accessible name.
import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

Widget _host(Widget child, {double width = 400, double height = 160}) =>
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

/// 30 lines: `class A {` (1) / `  void f() {` (2) / 25 statements / `  }` (28)
/// / `}` (29).
String _nestedText() {
  final List<String> lines = <String>['class A {', '  void f() {'];
  for (int i = 0; i < 25; i++) {
    lines.add('    s$i();');
  }
  lines.addAll(<String>['  }', '}', '']);
  return lines.join('\n');
}

/// Outline model: class (1..29) containing method (2..28).
List<DocumentSymbol> _outlineSymbols() => <DocumentSymbol>[
  DocumentSymbol(
    name: 'A',
    kind: 'class',
    range: Range(1, 1, 29, 1),
    selectionRange: Range(1, 1, 1, 9),
    children: <DocumentSymbol>[
      DocumentSymbol(
        name: 'f',
        kind: 'method',
        range: Range(2, 3, 28, 3),
        selectionRange: Range(2, 3, 2, 10),
      ),
    ],
  ),
];

/// One fold region covering the whole class, so the folding model can only
/// produce the class header (one row) while the outline model has two scopes.
const List<FoldingRegion> _singleOuterFold = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 29),
];

Finder _stickyRow(int line) =>
    find.byKey(ValueKey<String>('monaco-sticky-line-$line'));

Finder _stickyRows() => find.byWidgetPredicate(
  (Widget widget) =>
      widget.key is ValueKey<String> &&
      RegExp(r'^monaco-sticky-line-\d+$')
          .hasMatch((widget.key! as ValueKey<String>).value),
);

Semantics _semanticsOf(WidgetTester tester, String key) =>
    tester.widget<Semantics>(find.byKey(ValueKey<String>(key)));

class _CountingSymbolProvider implements DocumentSymbolProvider {
  _CountingSymbolProvider(this.symbols);

  final List<DocumentSymbol> symbols;
  int calls = 0;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return symbols;
  }
}

/// Provider whose results the test completes, to exercise the async guards.
class _ControlledSymbolProvider implements DocumentSymbolProvider {
  final List<Completer<List<DocumentSymbol>?>> pending =
      <Completer<List<DocumentSymbol>?>>[];

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) {
    final Completer<List<DocumentSymbol>?> completer =
        Completer<List<DocumentSymbol>?>();
    pending.add(completer);
    return completer.future;
  }
}

class _EditorHarness {
  _EditorHarness(this.controller, this.scroll);

  final MonacoEditorController controller;
  final EditorScrollState scroll;
}

Future<_EditorHarness> _mount(
  WidgetTester tester, {
  DocumentSymbolService? symbols,
  List<FoldingRegion> folds = _singleOuterFold,
  MonacoEditorOptions? options,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: _nestedText(),
    languageId: 'dart',
  );
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(controller.dispose);
  addTearDown(scroll.dispose);
  controller.options = options ?? MonacoEditorOptions(stickyScroll: true);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        scrollState: scroll,
        foldingRegions: folds,
        documentSymbolService: symbols,
      ),
    ),
  );
  await tester.pump();
  return _EditorHarness(controller, scroll);
}

/// Advances past the 300 ms `StickyModelProvider` delayer and renders the
/// resolved model.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

void main() {
  testWidgets('the outline model replaces the folding fallback', (
    WidgetTester tester,
  ) async {
    final DocumentSymbolService service = DocumentSymbolService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _CountingSymbolProvider(_outlineSymbols()),
    );
    final _EditorHarness harness = await _mount(tester, symbols: service);
    harness.scroll.setScrollPosition(top: 361);
    await tester.pump();
    await _settle(tester);

    // The folding model would only render line 1: class 1..29 is one region.
    expect(_stickyRows().evaluate().length, 2);
    expect(_stickyRow(1), findsOneWidget);
    expect(_stickyRow(2), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('defaultModel foldingProviderModel skips the outline provider', (
    WidgetTester tester,
  ) async {
    final _CountingSymbolProvider counting = _CountingSymbolProvider(
      _outlineSymbols(),
    );
    final DocumentSymbolService service = DocumentSymbolService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: counting,
    );
    final _EditorHarness harness = await _mount(
      tester,
      symbols: service,
      options: MonacoEditorOptions(
        stickyScroll: true,
        extraOptions: <String, Object?>{
          'stickyScroll': <String, Object?>{
            'defaultModel': 'foldingProviderModel',
          },
        },
      ),
    );
    harness.scroll.setScrollPosition(top: 361);
    await tester.pump();
    await _settle(tester);

    expect(_stickyRows().evaluate().length, 1);
    expect(_stickyRow(1), findsOneWidget);
    // `StickyModelProvider` never asks the outline provider in this mode.
    expect(counting.calls, 0);
  });

  testWidgets('the provider chain is queried once per document version', (
    WidgetTester tester,
  ) async {
    final _CountingSymbolProvider counting = _CountingSymbolProvider(
      _outlineSymbols(),
    );
    final DocumentSymbolService service = DocumentSymbolService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: counting,
    );
    final _EditorHarness harness = await _mount(tester, symbols: service);
    await _settle(tester);
    expect(counting.calls, 1);

    // Idle rebuilds reuse the cached model instead of re-querying.
    harness.scroll.setScrollPosition(top: 361);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(counting.calls, 1);

    // `onDidChangeModelContent` schedules a new query for the new version.
    harness.controller.value = '${harness.controller.value}\n';
    await tester.pump();
    await _settle(tester);
    expect(counting.calls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a stale outline result is dropped when the document changed', (
    WidgetTester tester,
  ) async {
    final _ControlledSymbolProvider controlled = _ControlledSymbolProvider();
    final DocumentSymbolService service = DocumentSymbolService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: controlled,
    );
    final _EditorHarness harness = await _mount(tester, symbols: service);
    expect(controlled.pending, hasLength(1));

    // A content change supersedes the in-flight request (new generation and a
    // cancelled token).
    harness.controller.value = '${harness.controller.value}\n';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(controlled.pending, hasLength(2));

    controlled.pending[0].complete(<DocumentSymbol>[
      DocumentSymbol(
        name: 'stale',
        kind: 'class',
        range: Range(1, 1, 5, 1),
        selectionRange: Range(1, 1, 1, 6),
      ),
    ]);
    controlled.pending[1].complete(_outlineSymbols());
    await tester.pump();
    await tester.pump();

    harness.scroll.setScrollPosition(top: 361);
    await tester.pump();
    // The stale payload would render a single "stale" row; the accepted model
    // renders the class and method headers.
    expect(_stickyRow(1), findsOneWidget);
    expect(_stickyRow(2), findsOneWidget);
    expect(_stickyRows().evaluate().length, 2);
  });

  testWidgets('Shift+Click reveals the scope end line without selecting it', (
    WidgetTester tester,
  ) async {
    final DocumentSymbolService service = DocumentSymbolService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _CountingSymbolProvider(_outlineSymbols()),
    );
    final _EditorHarness harness = await _mount(tester, symbols: service);
    harness.scroll.setScrollPosition(top: 361);
    await tester.pump();
    await _settle(tester);
    final int selectionBefore = harness.controller.primarySelection
        .getPosition()
        .lineNumber;
    expect(harness.scroll.scrollTop, 361);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(_stickyRow(2));
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    // Method scope ends on line 28; Shift+Click reveals that line and leaves
    // the selection alone (`_revealLineInCenterIfOutsideViewport`).
    expect(
      harness.controller.primarySelection.getPosition().lineNumber,
      selectionBefore,
    );
    expect(harness.scroll.scrollTop, isNot(361));
    expect(
      harness.scroll.scrollTop,
      lessThanOrEqualTo(harness.scroll.maxScrollTop),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('sticky rows expose list/listitem roles and their text', (
    WidgetTester tester,
  ) async {
    final DocumentSymbolService service = DocumentSymbolService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _CountingSymbolProvider(_outlineSymbols()),
    );
    final _EditorHarness harness = await _mount(tester, symbols: service);
    harness.scroll.setScrollPosition(top: 361);
    await tester.pump();
    await _settle(tester);

    final Semantics list = _semanticsOf(
      tester,
      'monaco-sticky-scroll-semantics',
    );
    expect(list.properties.role, SemanticsRole.list);
    expect(list.properties.label, 'Sticky scroll');
    expect(list.container, isTrue);

    final Semantics row = _semanticsOf(tester, 'monaco-sticky-semantics-2');
    expect(row.properties.role, SemanticsRole.listItem);
    expect(row.properties.label, contains('void f() {'));
    expect(row.properties.label, startsWith('2: '));
  });
}
