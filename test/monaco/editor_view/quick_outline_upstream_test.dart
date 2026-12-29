// Upstream-derived widget tests for quick outline / Go to Symbol (MON-F-47).
//
// Reference: `contrib/quickAccess/browser/gotoSymbolQuickAccess.ts` +
// `editorNavigationQuickAccess.ts`:
//  * fuzzy subsequence filtering over the symbol label (`scoreFuzzy2`), with
//    `symbolQuery` matched on the name and remaining query parts on the
//    container; `:query` filters by symbol kind;
//  * results are ordered by score (ties keep document order);
//  * the picker starts on the innermost symbol containing the cursor
//    (`findLast` containing the position);
//  * the active item is previewed by revealing it and highlighting its whole
//    range; accepting collapses the selection range to its start;
//  * deprecated symbols are struck through;
//  * Escape closes without navigating.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/quick_access.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon_widget.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

import 'upstream_feature_support.dart';

const ValueKey<String> _pickerKey = ValueKey<String>('monaco-symbol-picker');
const ValueKey<String> _filterKey = ValueKey<String>('monaco-symbol-filter');
const ValueKey<String> _emptyKey = ValueKey<String>('monaco-symbol-empty');

class _SymbolProvider implements DocumentSymbolProvider {
  _SymbolProvider(this.symbols);

  final List<DocumentSymbol>? symbols;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => symbols;
}

DocumentSymbol _symbol(
  String name, {
  required int line,
  String kind = 'function',
  int startColumn = 1,
  int endLine = 0,
  int endColumn = 0,
  Set<String> tags = const <String>{},
  List<DocumentSymbol> children = const <DocumentSymbol>[],
}) => DocumentSymbol(
  name: name,
  kind: kind,
  range: Range(
    line,
    1,
    endLine == 0 ? line : endLine,
    endColumn == 0 ? 20 : endColumn,
  ),
  selectionRange: Range(line, startColumn, line, startColumn + name.length),
  tags: tags,
  children: children,
);

List<EditorDecoration> _lineDecorations(WidgetTester tester) {
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    find.byKey(const ValueKey<String>('editor-underlays')),
  );
  return stack.layers
      .whereType<EditorContentDecorationsLayer>()
      .single
      .decorations
      .where((EditorDecoration d) => d.kind == EditorDecorationKind.line)
      .toList();
}

Future<
  ({
    MonacoEditorController controller,
    FocusNode focus,
    EditorScrollState scroll,
  })
>
_pump(
  WidgetTester tester, {
  required String text,
  required List<DocumentSymbol>? symbols,
  Position? caret,
  String? openSymbolToSideDirection,
  ValueChanged<DocumentSymbol>? onOpenSymbolToSide,
}) async {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  final DocumentSymbolService service = DocumentSymbolService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _SymbolProvider(symbols),
  );
  final FocusNode focus = FocusNode();
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  addTearDown(scroll.dispose);
  if (caret != null) {
    controller.setSelections(<Selection>[Selection.collapsed(caret)]);
  }
  await tester.pumpWidget(
    featureHost(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        documentSymbolService: service,
        scrollState: scroll,
        openSymbolToSideDirection: openSymbolToSideDirection,
        onOpenSymbolToSide: onOpenSymbolToSide,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus, scroll: scroll);
}

Future<void> _openOutline(WidgetTester tester) async {
  await pressShortcut(tester, <LogicalKeyboardKey>[
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.shiftLeft,
  ], command: LogicalKeyboardKey.keyO);
  await tester.pump();
}

Future<void> _filter(WidgetTester tester, String query) async {
  await tester.enterText(find.byKey(_filterKey), query);
  await tester.pump();
}

List<String> _visibleLabels(WidgetTester tester) {
  final List<String> labels = <String>[];
  for (final Element element
      in find
          .descendant(of: find.byKey(_pickerKey), matching: find.byType(Text))
          .evaluate()) {
    final String? data = (element.widget as Text).data;
    if (data != null) labels.add(data);
  }
  return labels;
}

const String _nestedText =
    'class Foo {\n  void bar() {}\n  void baz() {}\n}\n\n\n\n}\nfunction topLevel() {}';

List<DocumentSymbol> _nestedSymbols() => <DocumentSymbol>[
  _symbol(
    'Foo',
    line: 1,
    kind: 'class',
    endLine: 4,
    endColumn: 2,
    children: <DocumentSymbol>[
      _symbol('bar', line: 2, kind: 'method', startColumn: 8, endColumn: 12),
      _symbol('baz', line: 3, kind: 'method', startColumn: 8, endColumn: 12),
    ],
  ),
  _symbol('topLevel', line: 9, kind: 'function', endColumn: 30),
];

Future<Position?> _currentSelection(WidgetTester tester) async {
  final MonacoEditorController controller = tester
      .widget<SemiCodeEditor>(find.byType(SemiCodeEditor))
      .controller!;
  return controller.primarySelection.getPosition();
}

void main() {
  // Shared accepted-input memory starts empty for each test.
  setUp(QuickAccessMemory.shared.clear);

  testWidgets(
    'fuzzy subsequence filtering matches anywhere in the symbol name',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(
        tester,
        text: 'aaa\nbbb\nccc\n',
        symbols: <DocumentSymbol>[
          _symbol('barFoo', line: 1),
          _symbol('fooBar', line: 2),
          _symbol('unrelated', line: 3),
        ],
      );
      await _openOutline(tester);
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(
        _visibleLabels(tester),
        containsAll(<String>['barFoo', 'fooBar', 'unrelated']),
      );

      // `oo` is not a prefix of `fooBar` and is not at a word start: upstream
      // `scoreFuzzy2` matches it as a subsequence.
      await _filter(tester, 'oo');
      expect(_visibleLabels(tester), containsAll(<String>['barFoo', 'fooBar']));
      expect(_visibleLabels(tester), isNot(contains('unrelated')));

      // Results are sorted by score, not document order: `fooBar` beats
      // `barFoo` for `foo`, so Enter navigates to line 2.
      await _filter(tester, 'foo');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(
        env.controller.primarySelection,
        Selection.collapsed(const Position(2, 1)),
      );

      // No match -> empty state (upstream "No matching editor symbols").
      await _openOutline(tester);
      await _filter(tester, 'zzz');
      expect(find.byKey(_emptyKey), findsOneWidget);
    },
  );

  testWidgets(
    'wave172: exact scoreFuzzy2 ordering flips the old approximation '
    '(te: TextEditor > TEdit, old engine had TEdit first)',
    (WidgetTester tester) async {
      // Wave172 oracle (Node execution of upstream `fuzzyScorer.ts`):
      // `scoreFuzzy2` with `prepareQuery('te')`: `TextEditor` = 8 (prefix
      // [0,2)), `TEdit` = 5 (prefix [0,2)). The old `quickOutlineMatchScore`
      // approximation scored `TextEditor` = 23 and `TEdit` = 24, i.e. TEdit
      // sorted first (RED-before: Enter navigated to line 1).
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(
        tester,
        text: 'aaa\nbbb\n',
        symbols: <DocumentSymbol>[
          _symbol('TEdit', line: 1),
          _symbol('TextEditor', line: 2),
        ],
      );
      await _openOutline(tester);
      await _filter(tester, 'te');
      final List<String> labels = _visibleLabels(tester);
      expect(labels.indexOf('TextEditor'), lessThan(labels.indexOf('TEdit')));
      // Enter accepts the first row: TextEditor (line 2), not TEdit (line 1).
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(
        env.controller.primarySelection,
        Selection.collapsed(const Position(2, 1)),
      );
    },
  );

  testWidgets('container query matches symbols by their container', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      EditorScrollState scroll,
    })
    env = await _pump(tester, text: _nestedText, symbols: _nestedSymbols());
    await _openOutline(tester);
    // First query part matches the symbol name, remaining parts the container
    // (`symbolQuery` / `containerQuery` in upstream `doGetSymbolPicks`).
    await _filter(tester, 'bar foo');
    expect(_visibleLabels(tester), contains('Foo › bar'));
    expect(_visibleLabels(tester), isNot(contains('Foo › baz')));
    expect(_visibleLabels(tester), isNot(contains('topLevel')));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    // Symbol selection range starts at column 8 and is collapsed to the start.
    expect(
      env.controller.primarySelection,
      Selection.collapsed(const Position(2, 8)),
    );
  });

  testWidgets(':query filters by symbol kind', (WidgetTester tester) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      EditorScrollState scroll,
    })
    env = await _pump(tester, text: _nestedText, symbols: _nestedSymbols());
    await _openOutline(tester);
    await _filter(tester, ':function');
    expect(_visibleLabels(tester), contains('topLevel'));
    expect(_visibleLabels(tester), isNot(contains('Foo')));
    expect(_visibleLabels(tester), isNot(contains('Foo › bar')));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(
      env.controller.primarySelection,
      Selection.collapsed(const Position(9, 1)),
    );
  });

  testWidgets(
    'the picker starts on the innermost symbol containing the cursor',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(
        tester,
        text: _nestedText,
        symbols: _nestedSymbols(),
        caret: const Position(3, 10), // inside Foo › baz
      );
      await _openOutline(tester);
      // Enter accepts the initial active item without any arrow key.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(
        env.controller.primarySelection,
        Selection.collapsed(const Position(3, 8)),
      );
    },
  );

  testWidgets(
    'the active symbol is previewed with a range highlight and revealed',
    (WidgetTester tester) async {
      final String text = List<String>.generate(
        40,
        (int i) => 'line $i',
      ).join('\n');
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(
        tester,
        text: text,
        symbols: <DocumentSymbol>[
          _symbol('first', line: 30, endColumn: 10),
          _symbol('second', line: 35, endColumn: 10),
        ],
      );
      await _openOutline(tester);
      // Opening previews the first symbol (line 30): the viewport scrolls and
      // the whole range is highlighted.
      expect(env.scroll.scrollTop, greaterThan(0));
      expect(
        _lineDecorations(tester)
            .any((EditorDecoration d) => d.range == Range(30, 1, 30, 10)),
        isTrue,
      );

      final double firstScroll = env.scroll.scrollTop;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(
        _lineDecorations(tester)
            .any((EditorDecoration d) => d.range == Range(35, 1, 35, 10)),
        isTrue,
      );
      expect(env.scroll.scrollTop, greaterThanOrEqualTo(firstScroll));

      // Escape closes and removes the preview decoration without navigating.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_pickerKey), findsNothing);
      expect(
        _lineDecorations(tester).any(
          (EditorDecoration d) =>
              d.range == Range(30, 1, 30, 10) ||
              d.range == Range(35, 1, 35, 10),
        ),
        isFalse,
      );
      expect(
        env.controller.primarySelection,
        Selection.collapsed(const Position(1, 1)),
      );
    },
  );

  testWidgets('deprecated symbols are shown with strikethrough', (
    WidgetTester tester,
  ) async {
    await _pump(
      tester,
      text: 'oldFn\nnewFn\n',
      symbols: <DocumentSymbol>[
        _symbol(
          'oldFn',
          line: 1,
          tags: const <String>{documentSymbolTagDeprecated},
        ),
        _symbol('newFn', line: 2),
      ],
    );
    await _openOutline(tester);
    final Text oldText = tester.widget<Text>(
      find.descendant(of: find.byKey(_pickerKey), matching: find.text('oldFn')),
    );
    final Text newText = tester.widget<Text>(
      find.descendant(of: find.byKey(_pickerKey), matching: find.text('newFn')),
    );
    expect(oldText.style?.decoration, TextDecoration.lineThrough);
    expect(newText.style?.decoration, isNot(TextDecoration.lineThrough));
  });

  testWidgets(
    'empty symbol list shows the empty state and Enter does nothing',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(
        tester,
        text: 'abc\n',
        symbols: const <DocumentSymbol>[],
      );
      await _openOutline(tester);
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(find.byKey(_emptyKey), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      // No symbol => the picker stays open and the caret does not move.
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(
        env.controller.primarySelection,
        Selection.collapsed(const Position(1, 1)),
      );
    },
  );

  testWidgets(
    'shows a symbols (N) header, kind icons and grouped headers for :kind queries',
    (WidgetTester tester) async {
      await _pump(tester, text: _nestedText, symbols: _nestedSymbols());
      await _openOutline(tester);
      final Finder picker = find.byKey(_pickerKey);
      // Flattened symbols: Foo, Foo › bar, Foo › baz, topLevel = 4.
      expect(
        find.descendant(of: picker, matching: find.text('symbols (4)')),
        findsOneWidget,
      );
      // One `$(symbol-kind)` codicon per row (class/function/method/...).
      expect(
        find.descendant(of: picker, matching: find.byType(CodiconIcon)),
        findsNWidgets(4),
      );
      // Rows are keyed by their flattened index.
      expect(find.byKey(const ValueKey<String>('monaco-symbol-item-0')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('monaco-symbol-item-3')), findsOneWidget);

      // `:method` groups the two methods under `methods (2)` and hides the
      // `symbols (N)` header (upstream `filterBySymbolKind` branch).
      await _filter(tester, ':method');
      expect(
        find.descendant(of: picker, matching: find.text('methods (2)')),
        findsOneWidget,
      );
      expect(find.text('symbols (4)'), findsNothing);
      expect(_visibleLabels(tester), containsAll(<String>['Foo › bar', 'Foo › baz']));
      expect(_visibleLabels(tester), isNot(contains('topLevel')));

      // `:function` groups the single function.
      await _filter(tester, ':function');
      expect(
        find.descendant(of: picker, matching: find.text('functions (1)')),
        findsOneWidget,
      );
      expect(_visibleLabels(tester), contains('topLevel'));
    },
  );

  testWidgets(
    ':kind groups sort by the localized kind label (upstream compareByKindAndScore)',
    (WidgetTester tester) async {
      final List<DocumentSymbol> symbols = <DocumentSymbol>[
        // Document order deliberately puts `enum` before `enumMember`; the
        // localized group labels sort "enumeration members" before
        // "enumerations" (space < 's'), reversing them.
        _symbol('Zeta', line: 1, kind: 'enum'),
        _symbol('Alpha', line: 2, kind: 'enumMember'),
        _symbol('Beta', line: 3, kind: 'enum'),
        _symbol('Gamma', line: 4, kind: 'enumMember'),
      ];
      final String text = 'Zeta\nAlpha\nBeta\nGamma';
      await _pump(tester, text: text, symbols: symbols);
      await _openOutline(tester);
      await _filter(tester, ':enum');
      final List<String> labels = _visibleLabels(tester);
      // Group headers, then entries in score/document order within each group.
      expect(labels, <String>[
        'enumeration members (2)',
        'Alpha',
        'enumMember',
        'Gamma',
        'enumMember',
        'enumerations (2)',
        'Zeta',
        'enum',
        'Beta',
        'enum',
      ]);
      // Enter accepts the first row (`Alpha`, line 2).
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      final Position? selection = await _currentSelection(tester);
      expect(selection, const Position(2, 1));
    },
  );

  testWidgets(
    'side-by-side button opens the symbol via the host hook instead of navigating',
    (WidgetTester tester) async {
      final List<DocumentSymbol> opened = <DocumentSymbol>[];
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(
        tester,
        text: _nestedText,
        symbols: _nestedSymbols(),
        openSymbolToSideDirection: 'right',
        onOpenSymbolToSide: opened.add,
      );
      await _openOutline(tester);
      // One button per symbol row (4 symbols).
      for (int i = 0; i < 4; i++) {
        expect(
          find.byKey(ValueKey<String>('monaco-symbol-side-by-side-$i')),
          findsOneWidget,
        );
      }
      await tester.tap(
        find.byKey(const ValueKey<String>('monaco-symbol-side-by-side-1')),
      );
      await tester.pump();
      expect(opened.map((DocumentSymbol s) => s.name), <String>['bar']);
      expect(
        find.byKey(_pickerKey),
        findsNothing,
        reason: 'triggering the side-by-side button closes the picker',
      );
      // The current editor selection did not move.
      expect(
        env.controller.primarySelection,
        Selection.collapsed(const Position(1, 1)),
      );
    },
  );

  testWidgets(
    'Ctrl/Cmd+Enter accepts in the background and keeps the picker open',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        EditorScrollState scroll,
      })
      env = await _pump(tester, text: _nestedText, symbols: _nestedSymbols());
      await _openOutline(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      // Navigated to the first symbol (Foo, line 1) ...
      expect(
        env.controller.primarySelection,
        Selection.collapsed(const Position(1, 1)),
      );
      // ... while the picker and filter focus remain (upstream
      // `canAcceptInBackground` + `preserveFocus`).
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(
        tester.widget<EditableText>(find.byKey(_filterKey)).focusNode.hasFocus,
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_pickerKey), findsNothing);
    },
  );
}
