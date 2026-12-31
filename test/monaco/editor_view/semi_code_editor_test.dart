// M1 skeleton behaviour of SemiCodeEditor: controller-driven selection,
// programmatic text updates, callbacks, ownership and internal/external
// controller modes. Text input/IME behavior is covered by the input-bridge tests.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsHandle, SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_lines_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_glyph_margin.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scrollbar.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_content_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/editor_view/textmate_code_theme.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/document_link.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/rename.dart';
import 'package:semi_design_flutter/src/monaco/language/workspace_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/signature_help.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart'
    show Monaco;
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_overlay_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

/// Host with a `MaterialApp` ancestor for the overlays that need an `Overlay`
/// (the references peek's head renders an `IconButton` with a tooltip, and
/// `Tooltip` requires an `Overlay` ancestor).
Widget _materialHost(Widget child) => MaterialApp(
  home: Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 500, height: 240, child: child),
      ),
    ),
  ),
);

int _rowCount(WidgetTester tester) =>
    tester.widgetList(find.byType(EditorLineWidget)).length;

class _TestCompletionProvider implements CompletionProvider {
  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const CompletionList(
    items: <CompletionItem>[
      CompletionItem(
        label: 'alpha',
        detail: 'word',
        documentation: 'alpha doc',
      ),
      CompletionItem(label: 'beta'),
    ],
  );
}

class _TestLargeCompletionProvider implements CompletionProvider {
  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(
    items: <CompletionItem>[
      for (int i = 0; i < 12; i++)
        CompletionItem(
          label: 'item${i.toString().padLeft(2, '0')}',
          insertText: 'item${i.toString().padLeft(2, '0')}',
          detail: 'detail $i',
        ),
    ],
  );
}

class _TestFuzzyCompletionProvider implements CompletionProvider {
  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const CompletionList(
    items: <CompletionItem>[
      CompletionItem(label: 'fooBar'),
      CompletionItem(label: 'farBelow'),
      CompletionItem(label: 'unrelated'),
    ],
  );
}

class _TestRangeCompletionProvider implements CompletionProvider {
  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    final int maxColumn = model.getLineMaxColumn(position.lineNumber);
    return CompletionList(
      items: <CompletionItem>[
        CompletionItem(
          label: 'aXY',
          insertText: 'XY',
          filterText: 'aa',
          range: Range(
            position.lineNumber,
            position.column,
            position.lineNumber,
            maxColumn,
          ),
        ),
      ],
    );
  }
}

class _TestCommitCompletionProvider implements CompletionProvider {
  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const CompletionList(
    items: <CompletionItem>[
      CompletionItem(
        label: 'alpha',
        insertText: 'alpha',
        commitCharacters: <String>['.'],
      ),
    ],
  );
}

class _TestTriggerCompletionProvider
    implements CompletionProvider, CompletionTriggerCharacterProvider {
  @override
  Set<String> get triggerCharacters => const <String>{'.'};

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const CompletionList(
    items: <CompletionItem>[CompletionItem(label: 'member')],
  );
}

class _TestSignatureProvider implements SignatureHelpProvider {
  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const SignatureHelp(
    signatures: <SignatureInformation>[
      SignatureInformation(
        label: 'foo(int a, String b)',
        parameters: <ParameterInformation>[
          ParameterInformation(label: 'int a'),
          ParameterInformation(label: 'String b'),
        ],
      ),
    ],
  );
}

class _TestRichSignatureProvider implements SignatureHelpProvider {
  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const SignatureHelp(
    signatures: <SignatureInformation>[
      SignatureInformation(
        label: 'foo(int a)',
        documentation: 'First overload',
        parameters: <ParameterInformation>[
          ParameterInformation(
            label: 'int a',
            documentation: 'The first argument',
          ),
        ],
      ),
      SignatureInformation(
        label: 'foo(String b)',
        documentation: 'Second overload',
        parameters: <ParameterInformation>[
          ParameterInformation(
            label: 'String b',
            documentation: 'The second argument',
          ),
        ],
      ),
    ],
  );
}

class _TestSnippetCompletionProvider implements CompletionProvider {
  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const CompletionList(
    items: <CompletionItem>[
      CompletionItem(
        label: 'snip',
        insertText: r'${1:name} = ${2:value}$0',
        kind: CompletionItemKind.snippet,
      ),
    ],
  );
}

class _TestSymbolProvider implements DocumentSymbolProvider {
  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => <DocumentSymbol>[
    DocumentSymbol(
      name: 'main',
      kind: 'function',
      range: Range(2, 1, 2, 5),
      selectionRange: Range(2, 1, 2, 5),
    ),
  ];
}

class _TestNestedSymbolProvider implements DocumentSymbolProvider {
  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => <DocumentSymbol>[
    DocumentSymbol(
      name: 'Foo',
      kind: 'class',
      range: Range(1, 1, 4, 1),
      selectionRange: Range(1, 1, 1, 4),
      children: <DocumentSymbol>[
        DocumentSymbol(
          name: 'bar',
          kind: 'method',
          range: Range(2, 1, 2, 5),
          selectionRange: Range(2, 1, 2, 4),
        ),
      ],
    ),
  ];
}

class _TestEmptyReferenceProvider implements ReferenceProvider {
  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async => const <MonacoLocation>[];
}

class _TestDefinitionProvider implements DefinitionProvider {
  @override
  Future<List<MonacoLocation>?> provideDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) async => <MonacoLocation>[MonacoLocation(range: Range(2, 1, 2, 4))];
}

class _TestReferenceProvider implements ReferenceProvider {
  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async => <MonacoLocation>[
    MonacoLocation(range: Range(1, 1, 1, 4)),
    MonacoLocation(range: Range(2, 1, 2, 4)),
  ];
}

class _TestCodeActionProvider implements CodeActionProvider {
  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async => <CodeAction>[
    CodeAction(
      title: 'Fix it',
      kind: 'quickfix',
      edit: <MonacoTextEdit>[
        MonacoTextEdit(range: Range(1, 1, 1, 4), newText: 'bar'),
      ],
    ),
  ];
}

class _TestAdvancedCodeActionProvider implements CodeActionProvider {
  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async => <CodeAction>[
    const CodeAction(
      title: 'Disabled action',
      kind: 'quickfix',
      disabled: '不可用',
    ),
    CodeAction(
      title: 'Edit action',
      kind: 'quickfix',
      edit: <MonacoTextEdit>[
        MonacoTextEdit(range: Range(1, 1, 1, 4), newText: 'bar'),
      ],
    ),
    const CodeAction(
      title: 'Preferred action',
      kind: 'refactor',
      isPreferred: true,
      command: 'custom.codeAction',
    ),
  ];
}

class _TestEmptyCodeActionProvider implements CodeActionProvider {
  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async => const <CodeAction>[];
}

class _TestRejectingRenameProvider
    implements RenameProvider, RenamePrepareProvider {
  @override
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async => const <MonacoTextEdit>[];

  @override
  Future<RenamePrepareResult?> prepareRename(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const RenamePrepareResult(rejectReason: '不可重命名');
}

class _TestRenameProvider implements RenameProvider {
  @override
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async => <MonacoTextEdit>[
    MonacoTextEdit(range: Range(1, 1, 1, 4), newText: newName),
  ];
}

class _TestCrossModelDefinitionProvider implements DefinitionProvider {
  @override
  Future<List<MonacoLocation>?> provideDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) async => <MonacoLocation>[
    MonacoLocation(uri: 'file:///other.dart', range: Range(3, 1, 3, 4)),
  ];
}

class _TestWorkspaceSymbolProvider implements WorkspaceSymbolProvider {
  @override
  Future<List<WorkspaceSymbol>?> provideWorkspaceSymbols(
    String query,
    CancellationToken token,
  ) async => <WorkspaceSymbol>[
    WorkspaceSymbol(
      name: 'main',
      kind: 'function',
      location: MonacoLocation(range: Range(1, 1, 1, 4)),
    ),
  ];
}

class _TestInlineCompletionProvider implements InlineCompletionProvider {
  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const InlineCompletionList(
    items: <MonacoInlineCompletion>[
      MonacoInlineCompletion(insertText: ' world'),
    ],
  );
}

class _TestRangeInlineProvider implements InlineCompletionProvider {
  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    final int maxColumn = model.getLineMaxColumn(position.lineNumber);
    return InlineCompletionList(
      items: <MonacoInlineCompletion>[
        MonacoInlineCompletion(
          insertText: 'XY',
          range: Range(
            position.lineNumber,
            position.column,
            position.lineNumber,
            maxColumn,
          ),
        ),
      ],
    );
  }
}

class _TestFilterInlineProvider implements InlineCompletionProvider {
  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const InlineCompletionList(
    items: <MonacoInlineCompletion>[
      MonacoInlineCompletion(insertText: 'hello', filterText: 'world'),
    ],
  );
}

class _TestWideDocumentLinkProvider implements DocumentLinkProvider {
  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) async => <MonacoDocumentLink>[
    MonacoDocumentLink(
      range: Range(1, 1, 1, 10),
      target: 'https://example.com',
    ),
  ];
}

class _TestDocumentLinkProvider implements DocumentLinkProvider {
  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) async => <MonacoDocumentLink>[
    MonacoDocumentLink(range: Range(1, 1, 1, 3), target: 'https://example.com'),
  ];
}

class _TestTooltipLinkProvider implements DocumentLinkProvider {
  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) async => <MonacoDocumentLink>[
    MonacoDocumentLink(
      range: Range(1, 1, 1, 4),
      target: 'https://example.com',
      tooltip: 'Open example',
    ),
  ];
}

class _TestInlayHintProvider implements InlayHintProvider {
  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => const <MonacoInlayHint>[
    MonacoInlayHint(
      position: Position(1, 4),
      label: ': int',
      kind: InlayHintKind.type,
    ),
  ];
}

class _TestColorProvider implements DocumentColorProvider {
  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => <MonacoColorInformation>[
    MonacoColorInformation(
      range: Range(1, 1, 1, 7),
      color: const MonacoColor(0xFFFF0000),
    ),
  ];
}

class _TestCodeLensProvider implements CodeLensProvider {
  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async => <MonacoCodeLens>[
    MonacoCodeLens(
      range: Range(1, 1, 1, 5),
      command: const MonacoCommand(id: 'refs', title: '1 reference'),
    ),
  ];
}

class _TestResolveCodeLensProvider
    implements CodeLensProvider, CodeLensResolveProvider {
  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async => <MonacoCodeLens>[MonacoCodeLens(range: Range(1, 1, 1, 1))];

  @override
  Future<MonacoCodeLens?> resolveCodeLens(
    Document model,
    MonacoCodeLens lens,
    CancellationToken token,
  ) async => MonacoCodeLens(
    range: lens.range,
    command: const MonacoCommand(id: 'refs', title: '1 reference'),
  );
}

class _TestSemanticTokensProvider implements SemanticTokensProvider {
  @override
  SemanticTokensLegend get legend =>
      const SemanticTokensLegend(tokenTypes: <String>['stringLiteral']);

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async => const SemanticTokens(
    data: <SemanticToken>[
      SemanticToken(
        line: 0,
        character: 0,
        length: 3,
        tokenType: 'stringLiteral',
      ),
    ],
  );
}

class _TestMultiWordInlineProvider implements InlineCompletionProvider {
  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const InlineCompletionList(
    items: <MonacoInlineCompletion>[
      MonacoInlineCompletion(insertText: ' foo bar'),
    ],
  );
}

class _TestHoverProvider implements HoverProvider {
  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    return const MonacoHover(contents: 'Tip');
  }
}

void main() {
  testWidgets('renders rows and a gutter from the internal controller', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_host(const SemiCodeEditor(text: 'one\ntwo')));
    await tester.pump();
    expect(_rowCount(tester), 2);
    expect(
      find.byKey(const ValueKey<String>('editor-line-number-gutter')),
      findsOneWidget,
    );
  });

  testWidgets('internal text prop updates edit the same document', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_host(const SemiCodeEditor(text: 'one')));
    await tester.pump();
    expect(_rowCount(tester), 1);

    await tester.pumpWidget(
      _host(const SemiCodeEditor(text: 'one\ntwo\nthree')),
    );
    await tester.pump();
    expect(_rowCount(tester), 3);
  });

  testWidgets('options control the gutter', (WidgetTester tester) async {
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          text: 'one',
          options: MonacoEditorOptions(lineNumbers: false),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('editor-line-number-gutter')),
      findsNothing,
    );

    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          text: 'one',
          options: MonacoEditorOptions(lineNumbers: true),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('editor-line-number-gutter')),
      findsOneWidget,
    );
  });

  testWidgets('external controller drives selection callbacks and keys', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    final List<Selection> primaryChanges = <Selection>[];
    final List<List<Selection>> allChanges = <List<Selection>>[];
    final List<bool> focusChanges = <bool>[];

    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          onSelectionChanged: primaryChanges.add,
          onSelectionsChanged: allChanges.add,
          onFocusChanged: focusChanges.add,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(
      controller.primarySelection,
      Selection.collapsed(const Position(1, 2)),
    );
    expect(primaryChanges.last, Selection.collapsed(const Position(1, 2)));
    expect(allChanges.last, <Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    expect(focusChanges, isNotEmpty);
    expect(focusChanges.last, isTrue);
  });

  testWidgets(
    'programmatic value changes do not call onChanged, user undo does',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      final List<String> changed = <String>[];

      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            onChanged: changed.add,
          ),
        ),
      );
      await tester.pump();

      controller.value = 'abcd';
      await tester.pump();
      expect(changed, isEmpty);
      expect(_rowCount(tester), 1);

      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(controller.value, 'abc');
      expect(changed, <String>['abc']);
    },
  );

  group('input bridge', inputTests);

  testWidgets('Ctrl+F opens the find bar, searches and highlights', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar foo',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(controller: controller, focusNode: focus),
          ),
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    final Finder searchField = find.byKey(
      const ValueKey<String>('monaco-find-search'),
    );
    expect(searchField, findsOneWidget);

    await tester.enterText(searchField, 'foo');
    await tester.pump();
    expect(controller.primarySelection, Selection(1, 1, 1, 4));
    expect(find.text('1/2'), findsOneWidget);

    await tester.tap(find.text('↓'));
    await tester.pump();
    expect(controller.primarySelection, Selection(1, 9, 1, 12));
    expect(find.text('2/2'), findsOneWidget);
  });

  testWidgets('high-contrast find matches use the theme border', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar foo',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: _host(
          SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            theme: SemiCodeTheme.hcBlack,
          ),
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey<String>('monaco-find-search')),
      'foo',
    );
    await tester.pump();

    final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
      find.byKey(const ValueKey<String>('editor-underlays')),
    );
    final EditorContentDecorationsLayer layer = stack.layers
        .whereType<EditorContentDecorationsLayer>()
        .single;
    expect(
      layer.decorations
          .where(
            (EditorDecoration d) => d.kind == EditorDecorationKind.bracketMatch,
          )
          .map((EditorDecoration d) => d.borderColor)
          .toSet(),
      <Color?>{SemiCodeTheme.hcBlack.colorOrNull('editor.findMatchBorder')},
    );
  });

  testWidgets('find replace all replaces matches and is undoable', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar foo',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(controller: controller, focusNode: focus),
          ),
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    await tester.enterText(
      find.byKey(const ValueKey<String>('monaco-find-search')),
      'foo',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('monaco-find-replace')),
      'baz',
    );
    await tester.pump();
    await tester.tap(find.text('全部'));
    await tester.pump();
    expect(controller.value, 'baz bar baz');

    controller.undo();
    expect(controller.value, 'foo bar foo');
  });

  testWidgets(
    'find replace row is collapsed until expanded and Alt+Enter selects all',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo x foo y foo',
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 500,
              height: 240,
              child: SemiCodeEditor(controller: controller, focusNode: focus),
            ),
          ),
        ),
      );
      await tester.pump();
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-find-replace')),
        findsNothing,
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('monaco-find-search')),
        'foo',
      );
      await tester.pump();
      expect(find.text('1/3'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      expect(controller.selections, hasLength(3));

      await tester.tap(
        find.byKey(const ValueKey<String>('monaco-find-toggle-replace')),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-find-replace')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'replace Enter replaces current and Ctrl+Alt+Enter replaces all',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo foo',
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 500,
              height: 240,
              child: SemiCodeEditor(controller: controller, focusNode: focus),
            ),
          ),
        ),
      );
      await tester.pump();
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey<String>('monaco-find-search')),
        'foo',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('monaco-find-replace')),
        'bar',
      );
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(controller.value, 'bar foo');

      await tester.enterText(
        find.byKey(const ValueKey<String>('monaco-find-search')),
        'foo',
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey<String>('monaco-find-replace')),
        'bar',
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(controller.value, 'bar bar');
    },
  );

  testWidgets('no-result count is red and replace history is independent', (
    WidgetTester tester,
  ) async {
    SemiCodeEditor.resetFindHistoryForTesting();
    addTearDown(SemiCodeEditor.resetFindHistoryForTesting);
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(controller: controller, focusNode: focus),
          ),
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey<String>('monaco-find-search')),
      'foo',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('monaco-find-replace')),
      'baz',
    );
    await tester.pump();
    await tester.tap(find.text('替换').last);
    await tester.pump();
    expect(controller.value, 'baz bar');

    await tester.enterText(
      find.byKey(const ValueKey<String>('monaco-find-search')),
      'zzz',
    );
    await tester.pump();
    final Text count = tester.widget<Text>(
      find.byKey(const ValueKey<String>('monaco-find-count')),
    );
    expect(count.data, '无结果');
    expect(count.style!.color, isNot(const Color(0x00000000)));

    // The replace row's history button opens the newest-first history
    // dropdown (`HistoryInputBox`); selecting an entry fills the replace
    // input and updates the find state's replaceString.
    await tester.tap(
      find.byKey(const ValueKey<String>('monaco-find-replace-history')),
    );
    await tester.pump();
    expect(
      find.byKey(
        const ValueKey<String>('monaco-find-replace-history-dropdown'),
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(
        const ValueKey<String>('monaco-find-replace-history-entry-0'),
      ),
    );
    await tester.pump();
    final TextField replace = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('monaco-find-replace')),
    );
    expect(replace.controller!.text, 'baz');
    expect(
      find.byKey(
        const ValueKey<String>('monaco-find-replace-history-dropdown'),
      ),
      findsNothing,
    );
  });

  testWidgets(
    'find-in-selection toggle limits matches to the original selection',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo foo foo',
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 8)]);

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 500,
              height: 240,
              child: SemiCodeEditor(controller: controller, focusNode: focus),
            ),
          ),
        ),
      );
      await tester.pump();
      focus.requestFocus();
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey<String>('monaco-find-search')),
        'foo',
      );
      await tester.pump();
      // Upstream `findModel.ts` researches on find-on-type with
      // `_moveToNextMatch(_decorations.getStartPosition())`, where the start
      // position is the editor position at find start (here the selection's
      // active column 8), so the third match is selected.
      expect(find.text('3/3'), findsOneWidget);

      await tester.tap(find.text('选区'));
      await tester.pump();
      // The scope shrinks to the original selection (two matches).
      expect(find.text('1/2'), findsOneWidget);
    },
  );

  testWidgets('find-in-selection follows all selections as they change', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo x foo y foo',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection(1, 1, 1, 4),
      Selection(1, 7, 1, 10),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(controller: controller, focusNode: focus),
          ),
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey<String>('monaco-find-search')),
      'foo',
    );
    await tester.pump();
    // See the previous test: find-on-type moves to the next match after the
    // find start position (the primary selection's active column, 4 here).
    expect(find.text('2/3'), findsOneWidget);
    await tester.tap(find.text('选区'));
    await tester.pump();
    expect(find.text('2/2'), findsOneWidget);

    controller.setSelections(<Selection>[Selection(1, 13, 1, 16)]);
    await tester.pump();
    expect(find.text('1/1'), findsOneWidget);
  });

  testWidgets('Escape closes the find bar and Ctrl+F seeds from selection', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[Selection(1, 5, 1, 8)]);

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(controller: controller, focusNode: focus),
          ),
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    final TextField search = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('monaco-find-search')),
    );
    expect(search.controller!.text, 'bar');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-find-search')),
      findsNothing,
    );
  });

  testWidgets('placeholder is shown only while the document is empty', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '',
      options: MonacoEditorOptions(placeholder: '开始输入'),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();
    expect(find.text('开始输入'), findsOneWidget);

    controller.value = 'x';
    await tester.pump();
    expect(find.text('开始输入'), findsNothing);
  });

  testWidgets('rulers are painted only when configured', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      options: MonacoEditorOptions(rulers: <int>[10, 20]),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('monaco-rulers')), findsOneWidget);

    controller.options = controller.options.copyWith(rulers: const <int>[]);
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('monaco-rulers')), findsNothing);
  });

  testWidgets('autoClosingBrackets: never leaves typed brackets alone', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '',
      languageId: 'dart',
      options: MonacoEditorOptions(
        autoClosingBrackets: MonacoAutoClosingBehavior.never,
      ),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await _pumpEditor(tester, controller, focus);
    _input(tester, '{', caret: 1);
    await tester.pump();
    expect(controller.value, '{');
  });

  testWidgets('renderWhitespace replaces spaces and tabs with visible glyphs', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a b\tc',
      options: MonacoEditorOptions(
        renderWhitespace: MonacoRenderWhitespace.all,
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();

    final List<EditorLineWidget> rows = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .toList();
    expect(
      rows.any((EditorLineWidget row) => row.line.text == 'a·b→c'),
      isTrue,
    );
  });

  testWidgets('tabs expand to tab stops even without whitespace rendering', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '\tX',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();
    final EditorLineWidget row = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .first;
    expect(row.line.text, '    X');
  });

  testWidgets(
    'renderWhitespace selection only marks whitespace in selections',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a b c',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 2, 1, 4)]);
      await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
      await tester.pump();
      final EditorLineWidget row = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .first;
      expect(row.line.text, 'a·b c');
    },
  );

  testWidgets('minimap is shown only when the option is enabled', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'one\ntwo\nthree',
      options: MonacoEditorOptions(minimap: true),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-minimap')),
      findsOneWidget,
    );
    final EditorMinimap minimap = tester.widget<EditorMinimap>(
      find.byType(EditorMinimap),
    );
    // Upstream has no 40px floor (`editorOptions.ts:2992`): the strip is the
    // equation result — `floor((500 - 96 - 14 - 2) / (14 + 1)) + 8 = 33` in
    // this harness (wave181 removed the port's floor; it was 40 before).
    expect(minimap.width, 33);
    expect(minimap.width, lessThanOrEqualTo(120));

    controller.options = controller.options.copyWith(minimap: false);
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('monaco-minimap')), findsNothing);
  });

  testWidgets('right click opens the context menu and runs commands', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(controller: controller, focusNode: focus),
          ),
        ),
      ),
    );
    await tester.pump();

    final Offset topLeft = tester.getTopLeft(find.byType(MonacoEditorView));
    await tester.tapAt(
      topLeft + const Offset(10, 20),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(find.text('全选'), findsOneWidget);
    await tester.tap(find.text('全选'));
    await tester.pump();
    expect(find.text('全选'), findsNothing);
    expect(controller.primarySelection, Selection(1, 1, 1, 4));
  });

  testWidgets('right click outside the selection moves the caret and clamps', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 300,
            height: 400,
            child: SemiCodeEditor(controller: controller, focusNode: focus),
          ),
        ),
      ),
    );
    await tester.pump();
    final Offset topLeft = tester.getTopLeft(find.byType(MonacoEditorView));
    final Rect editorRect = tester.getRect(find.byType(MonacoEditorView));
    // Aim inside the text viewport: the view's box reaches the editor's
    // right edge (`editorScrollbar.ts:104-117`) and the strip overlays its
    // right end (`minimap.ts:1537`), so 30 px left of the strip is the old
    // "far right of the content" point.
    final Rect strip = tester.getRect(
      find.byKey(const ValueKey<String>('monaco-minimap')),
    );
    await tester.tapAt(
      Offset(strip.left - 30, topLeft.dy + editorRect.height - 10),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(controller.primarySelection.startLineNumber, 2);
    final Finder menu = find.byKey(
      const ValueKey<String>('monaco-context-menu'),
    );
    expect(menu, findsOneWidget);
    final Rect menuRect = tester.getRect(menu);
    expect(menuRect.right, lessThanOrEqualTo(editorRect.right + 0.5));
    expect(menuRect.bottom, lessThanOrEqualTo(editorRect.bottom + 0.5));
  });

  testWidgets('Shift+F10 opens the context menu and Enter runs the item', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(text: 'a');
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await _pumpEditor(tester, controller, focus);
    controller.applyTextInput(
      'ab',
      selectionAnchorOffset: 2,
      selectionExtentOffset: 2,
      closeUndoGroup: true,
    );
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(find.text('撤销'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.value, 'a');
    expect(find.text('撤销'), findsNothing);
  });

  testWidgets('find history dropdown recalls a previous search', (
    WidgetTester tester,
  ) async {
    SemiCodeEditor.resetFindHistoryForTesting();
    addTearDown(SemiCodeEditor.resetFindHistoryForTesting);
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar baz',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(controller: controller, focusNode: focus),
          ),
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    final Finder searchField = find.byKey(
      const ValueKey<String>('monaco-find-search'),
    );
    await tester.enterText(searchField, 'foo');
    await tester.pump();
    await tester.tap(find.text('↓'));
    await tester.pump();
    await tester.enterText(searchField, 'bar');
    await tester.pump();
    await tester.tap(find.text('↓'));
    await tester.pump();

    // The history button opens the newest-first list ['bar', 'foo']; picking
    // the older term fills the input and re-runs the search.
    await tester.tap(
      find.byKey(const ValueKey<String>('monaco-find-history')),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-find-history-dropdown')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('monaco-find-history-entry-1')),
    );
    await tester.pump();
    final TextField search = tester.widget<TextField>(searchField);
    expect(search.controller!.text, 'foo');
    expect(
      find.byKey(const ValueKey<String>('monaco-find-history-dropdown')),
      findsNothing,
    );
    // The recalled term is searched again: `foo` has one match in the text.
    expect(find.text('1/1'), findsOneWidget);
  });

  testWidgets('glyph margin is shown when enabled and renders markers', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'one\ntwo',
      options: MonacoEditorOptions(glyphMargin: true),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          glyphMarkers: const <EditorGlyphMarker>[
            EditorGlyphMarker(lineNumber: 2, color: Color(0xFFE53935)),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-glyph-margin')),
      findsOneWidget,
    );
    final EditorGlyphMargin margin = tester.widget<EditorGlyphMargin>(
      find.byType(EditorGlyphMargin),
    );
    expect(margin.width, greaterThan(16));

    controller.options = controller.options.copyWith(glyphMargin: false);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-glyph-margin')),
      findsNothing,
    );
  });

  testWidgets(
    'find matches appear as overview ruler markers on the scrollbar',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: List<String>.generate(40, (int i) => 'foo line $i').join('\n'),
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 500,
              height: 240,
              child: SemiCodeEditor(controller: controller, focusNode: focus),
            ),
          ),
        ),
      );
      await tester.pump();
      focus.requestFocus();
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey<String>('monaco-find-search')),
        'foo',
      );
      await tester.pump();

      final EditorScrollbar scrollbar = tester.widget<EditorScrollbar>(
        find.byKey(const ValueKey<String>('editor-vertical-scrollbar')),
      );
      expect(scrollbar.markers, isNotEmpty);
    },
  );

  testWidgets('Ctrl+wheel zooms the font when mouseWheelZoom is enabled', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      options: MonacoEditorOptions(mouseWheelZoom: true),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();

    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    pointer.hover(tester.getCenter(find.byType(SemiCodeEditor)));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.options.zoomLevel, greaterThan(0));
  });

  testWidgets('sticky scroll pins enclosing lines while scrolling', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'class A {\n  void f() {\n    int x = 0;\n    int y = 1;\n    int z = 2;\n  }\n}',
      options: MonacoEditorOptions(stickyScroll: true),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
    );
    await tester.pump();

    scroll.setScrollPosition(top: 60);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-sticky-scroll')),
      findsOneWidget,
    );
    expect(find.text('class A {'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('monaco-sticky-scroll')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    final Container sticky = tester.widget<Container>(
      find.byKey(const ValueKey<String>('monaco-sticky-scroll')),
    );
    final BoxDecoration decoration = sticky.decoration! as BoxDecoration;
    expect(decoration.color, const Color(0xFFFFFFFE));
    expect(decoration.border, isNull);
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey<String>('monaco-sticky-scroll')),
        matching: find.text('class A {'),
      ),
    );
    await tester.pump();
    expect(scroll.scrollTop, lessThan(60));
  });

  testWidgets('content widgets are anchored to model positions', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'line1\nline2',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          contentWidgets: <MonacoContentWidget>[
            MonacoContentWidget(
              id: 'cw',
              position: const Position(2, 3),
              builder: (BuildContext context) => const Text('CW'),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(find.text('CW'), findsOneWidget);
    final Positioned positioned = tester.widget<Positioned>(
      find
          .ancestor(of: find.text('CW'), matching: find.byType(Positioned))
          .first,
    );
    expect(positioned.top, isNotNull);
    expect(positioned.left, isNotNull);
  });

  testWidgets('overlay widgets stay fixed in the viewport', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          overlayWidgets: <MonacoOverlayWidget>[
            MonacoOverlayWidget(
              id: 'ow',
              alignment: Alignment.topLeft,
              offset: const Offset(6, 6),
              builder: (BuildContext context) => const Text('OW'),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(find.text('OW'), findsOneWidget);
  });

  testWidgets('editor exposes text/node semantics', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    try {
      await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
      await tester.pump();

      final SemanticsNode node = tester.getSemantics(
        find.byKey(const ValueKey<String>('monaco-editor-semantics')),
      );
      expect(node.value, 'abc');
      expect(node.flagsCollection.isTextField, isTrue);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('Ctrl+G opens goto line and jumps to the requested line', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'one\ntwo\nthree',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(controller: controller, focusNode: focus),
          ),
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    final Finder gotoField = find.byKey(
      const ValueKey<String>('monaco-goto-line'),
    );
    expect(gotoField, findsOneWidget);

    await tester.enterText(gotoField, '3');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(
      controller.primarySelection,
      Selection.collapsed(const Position(3, 1)),
    );
    expect(gotoField, findsNothing);
  });

  testWidgets('dropping text onto the editor inserts it at the caret', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'ab',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: <Widget>[
              Draggable<String>(
                data: 'XY',
                feedback: const SizedBox(
                  width: 40,
                  height: 20,
                  child: Text('XY'),
                ),
                child: const Text('drag'),
              ),
              Expanded(child: SemiCodeEditor(controller: controller)),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(find.text('drag')),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.moveTo(tester.getCenter(find.byType(SemiCodeEditor)));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.value, 'aXYb');
  });

  testWidgets('marker service markers render as underline decorations', (
    WidgetTester tester,
  ) async {
    final MarkerService markers = MarkerService();
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef',
    );
    addTearDown(markers.dispose);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, markers: markers)),
    );
    await tester.pump();

    markers.setMarkers(controller.model, 'lint', <MarkerData>[
      MarkerData(
        range: Range(1, 1, 1, 3),
        severity: MarkerSeverity.error,
        message: 'bad',
      ),
    ]);
    await tester.pump();
    final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
      find.byKey(const ValueKey<String>('editor-underlays')),
    );
    final EditorContentDecorationsLayer layer = stack.layers
        .whereType<EditorContentDecorationsLayer>()
        .single;
    expect(
      layer.decorations.any(
        (EditorDecoration d) => d.kind == EditorDecorationKind.underline,
      ),
      isTrue,
    );
  });

  testWidgets(
    'completion suggestions appear after typing and accept with Enter',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _TestCompletionProvider(),
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            completionService: service,
          ),
        ),
      );
      await tester.pump();
      focus.requestFocus();
      await tester.pump();
      _input(tester, 'a', caret: 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-suggest')),
        findsOneWidget,
      );
      expect(find.text('alpha'), findsOneWidget);
      // `SuggestWidget._isDetailsVisible()` (`expandSuggestionDocs`, default
      // false): the details pane is closed until `toggleSuggestionDetails`
      // opens it, so the row's inline `detail` ("word") shows instead of the
      // side panel's `documentation` ("alpha doc").
      expect(find.text('word'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('monaco-suggest-details')),
        findsNothing,
      );
      expect(find.text('alpha doc'), findsNothing);
      expect(find.text('beta'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(controller.value, 'alpha');
      expect(
        find.byKey(const ValueKey<String>('monaco-suggest')),
        findsNothing,
      );
    },
  );

  testWidgets('suggest list scrolls beyond eight items and accepts the ninth', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestLargeCompletionProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          completionService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    _input(tester, 'i', caret: 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.byType(ListView), findsWidgets);
    for (int i = 0; i < 9; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    expect(
      find.byKey(const ValueKey<String>('monaco-suggest-item-9')),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.value, 'item09');
  });

  testWidgets('suggest uses fuzzy subsequence matching', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestFuzzyCompletionProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          completionService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    _input(tester, 'fb', caret: 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    expect(find.text('fooBar'), findsOneWidget);
    expect(find.text('farBelow'), findsOneWidget);
    expect(find.text('unrelated'), findsNothing);
  });

  testWidgets('suggest uses component theme keys for selected row', (
    WidgetTester tester,
  ) async {
    const Color selectedBackground = Color(0xFF123456);
    const Color selectedForeground = Color(0xFFFF00FF);
    const Color widgetBackground = Color(0xFF223344);
    const Color widgetBorder = Color(0xFFABCDEF);
    final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(<String, int>{
      'editor.background': 0xFF202020,
      'editor.foreground': 0xFFFFFFFF,
      'editor.selectionBackground': 0xFF264F78,
      'editorWidget.background': widgetBackground.toARGB32(),
      'editorWidget.border': widgetBorder.toARGB32(),
      'editorSuggestWidget.background': widgetBackground.toARGB32(),
      'editorSuggestWidget.border': widgetBorder.toARGB32(),
      'editorSuggestWidget.selectedBackground': selectedBackground.toARGB32(),
      'editorSuggestWidget.selectedForeground': selectedForeground.toARGB32(),
    });
    final MonacoEditorController controller = MonacoEditorController(text: '');
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestCompletionProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          completionService: service,
          theme: theme,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    _input(tester, 'a', caret: 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    final Material material = tester.widget<Material>(
      find
          .ancestor(
            of: find.byKey(const ValueKey<String>('monaco-suggest')),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(material.color, widgetBackground);
    final Container root = tester.widget<Container>(
      find.byKey(const ValueKey<String>('monaco-suggest')),
    );
    expect((root.decoration! as BoxDecoration).border!.top.color, widgetBorder);
    final Text label = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('monaco-suggest-item-0')),
        matching: find.text('alpha'),
      ),
    );
    expect(label.style!.color, selectedForeground);
    final Container selectedRow = tester.widget<Container>(
      find
          .descendant(
            of: find.byKey(const ValueKey<String>('monaco-suggest-item-0')),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(selectedRow.color, selectedBackground);
  });

  testWidgets('suggest accepts the provider range and commit characters', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'ab',
    );
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestRangeCompletionProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          completionService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    _input(tester, 'aab', caret: 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-suggest')),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.value, 'aaXY');
  });

  testWidgets('typing a commit character accepts the selected suggestion', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestCommitCompletionProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          completionService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    _input(tester, 'a', caret: 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-suggest')),
      findsOneWidget,
    );
    _input(tester, 'a.', caret: 2);
    await tester.pump();
    expect(controller.value, 'alpha.');
    expect(find.byKey(const ValueKey<String>('monaco-suggest')), findsNothing);
  });

  testWidgets('trigger characters and Enter policy control quick suggestions', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestTriggerCompletionProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          completionService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    _input(tester, '.', caret: 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('member'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('member'), findsNothing);

    controller.options = controller.options.copyWith(
      acceptSuggestionOnEnter: MonacoAcceptSuggestionOnEnter.off,
    );
    await tester.pump();
    _input(tester, '.x', caret: 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.value, '.x');
    expect(find.byKey(const ValueKey<String>('monaco-suggest')), findsNothing);
  });

  testWidgets('signature help overlay appears after typing and closes on Esc', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    final SignatureHelpService service = SignatureHelpService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestSignatureProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          signatureHelpService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    _input(tester, '(', caret: 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-signature-help')),
      findsOneWidget,
    );
    expect(find.text('foo(int a, String b)'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-signature-help')),
      findsNothing,
    );
  });

  testWidgets(
    'Ctrl+Shift+Space triggers signature help and Up/Down switches overloads',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo(',
      );
      final SignatureHelpService signatureService = SignatureHelpService();
      signatureService.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _TestRichSignatureProvider(),
      );
      final CompletionService completionService = CompletionService();
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            signatureHelpService: signatureService,
            completionService: completionService,
          ),
        ),
      );
      await tester.pump();
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(
        find.byKey(const ValueKey<String>('monaco-signature-help')),
        findsOneWidget,
      );
      expect(find.text('1/2'), findsOneWidget);
      expect(find.textContaining('The first argument'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(find.text('2/2'), findsOneWidget);
      expect(find.textContaining('The second argument'), findsOneWidget);
    },
  );

  testWidgets(
    'accepting a snippet completion starts a navigable snippet session',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _TestSnippetCompletionProvider(),
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            completionService: service,
          ),
        ),
      );
      await tester.pump();
      focus.requestFocus();
      await tester.pump();
      _input(tester, 's', caret: 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(find.text('snip'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(controller.value, 'name = value');
      expect(controller.primarySelection, Selection(1, 1, 1, 5));

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(controller.primarySelection, Selection(1, 8, 1, 13));
    },
  );

  testWidgets('Ctrl+Shift+O opens the symbol picker and jumps to the symbol', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo\nmain()',
    );
    final DocumentSymbolService service = DocumentSymbolService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestSymbolProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          documentSymbolService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-symbol-picker')),
      findsOneWidget,
    );
    expect(find.text('main'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    // Upstream `gotoLocation` collapses the symbol selection range to its start.
    expect(controller.primarySelection, Selection.collapsed(const Position(2, 1)));
    expect(
      find.byKey(const ValueKey<String>('monaco-symbol-picker')),
      findsNothing,
    );
  });

  testWidgets('symbol picker filters nested symbols and shows an empty state', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'class Foo {\n  void bar() {}\n}\n',
    );
    final DocumentSymbolService service = DocumentSymbolService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestNestedSymbolProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          documentSymbolService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.text('Foo'), findsOneWidget);
    expect(find.text('Foo › bar'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('monaco-symbol-filter')),
      'bar',
    );
    await tester.pump();
    expect(find.text('Foo › bar'), findsOneWidget);
    expect(find.text('Foo'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.primarySelection, Selection.collapsed(const Position(2, 1)));

    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey<String>('monaco-symbol-filter')),
      'zzz',
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-symbol-empty')),
      findsOneWidget,
    );
  });

  testWidgets('F12 jumps directly when there is a single definition', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo\nbar',
    );
    final DefinitionService service = DefinitionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestDefinitionProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          definitionService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.f12);
    await tester.pump();
    expect(controller.primarySelection, Selection(2, 1, 2, 4));
    expect(
      find.byKey(const ValueKey<String>('monaco-location-picker')),
      findsNothing,
    );
  });

  testWidgets('Shift+F12 opens the references peek', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo\nfoo',
    );
    final ReferenceService service = ReferenceService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestReferenceProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _materialHost(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          referenceService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f12);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    // `goToCommands.ts` `GoToReferencesAction` resolves its model through
    // `getReferencesAtPosition` and `SymbolNavigationAction._onResult` opens
    // `_openInPeek` when `gotoLocation.multipleReferences` is `'peek'` (the
    // upstream default), so Shift+F12 shows the references peek.
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
    // Enter reveals the focused reference (`revealReference`).
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.primarySelection, Selection(1, 1, 1, 4));
  });

  testWidgets('empty reference results show the no-result message', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo',
    );
    final ReferenceService service = ReferenceService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestEmptyReferenceProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _materialHost(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          referenceService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f12);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    // `SymbolNavigationAction.run`: a zero-result model never opens the widget;
    // it shows `ReferencesAction._getNoResultFoundMessage` through the message
    // controller instead.
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsNothing,
    );
    expect(controller.messageController.isVisible, isTrue);
    expect(
      controller.messageController.message,
      contains('No references found'),
    );
  });

  testWidgets('Ctrl+. opens the code action picker and applies its edit', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo',
    );
    final CodeActionService service = CodeActionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestCodeActionProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          codeActionService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.period);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-code-action-picker')),
      findsOneWidget,
    );
    expect(find.text('Fix it'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.value, 'bar');
    expect(
      find.byKey(const ValueKey<String>('monaco-code-action-picker')),
      findsNothing,
    );
  });

  testWidgets(
    'code action picker groups actions, shows disabled and runs commands',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo',
      );
      int commandCalls = 0;
      controller.registerCommand('custom.codeAction', (Object? argument) {
        commandCalls++;
      });
      final CodeActionService service = CodeActionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _TestAdvancedCodeActionProvider(),
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            codeActionService: service,
          ),
        ),
      );
      await tester.pump();
      focus.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.period);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(find.text('Disabled action'), findsOneWidget);
      expect(find.text('Edit action'), findsOneWidget);
      expect(find.text('Preferred action'), findsOneWidget);
      expect(find.text('quickfix'), findsOneWidget);
      expect(find.text('refactor'), findsOneWidget);
      expect(find.text('不可用'), findsOneWidget);
      expect(find.text('★'), findsOneWidget);

      await tester.tap(find.text('Disabled action'));
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-code-action-picker')),
        findsOneWidget,
      );
      await tester.tap(find.text('Preferred action'));
      await tester.pump();
      expect(commandCalls, 1);
      expect(
        find.byKey(const ValueKey<String>('monaco-code-action-picker')),
        findsNothing,
      );
    },
  );

  testWidgets('code action picker shows an empty state', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo',
    );
    final CodeActionService service = CodeActionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestEmptyCodeActionProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          codeActionService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.period);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-code-action-empty')),
      findsOneWidget,
    );
    expect(find.text('No code actions available'), findsOneWidget);
  });

  testWidgets('F2 opens rename input and applies provider edits', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo',
    );
    final RenameService service = RenameService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestRenameProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(
              controller: controller,
              focusNode: focus,
              renameService: service,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    await tester.pump();
    final Finder renameField = find.byKey(
      const ValueKey<String>('monaco-rename-input'),
    );
    expect(renameField, findsOneWidget);
    await tester.enterText(renameField, 'bar');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(controller.value, 'bar');
    expect(renameField, findsNothing);
  });

  testWidgets('rename validates empty/same names and previews edits', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo',
    );
    final RenameService service = RenameService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestRenameProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(
              controller: controller,
              focusNode: focus,
              renameService: service,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    await tester.pump();
    final Finder renameField = find.byKey(
      const ValueKey<String>('monaco-rename-input'),
    );
    final TextField input = tester.widget<TextField>(renameField);
    expect(input.controller!.text, 'foo');

    await tester.enterText(renameField, 'foo');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('新名称与原名称相同'), findsOneWidget);
    expect(renameField, findsOneWidget);

    await tester.enterText(renameField, '');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('名称不能为空'), findsOneWidget);

    await tester.enterText(renameField, 'bar');
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      find.byKey(const ValueKey<String>('monaco-rename-preview')),
      findsOneWidget,
    );
    expect(find.text('将修改 1 处'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(controller.value, 'bar');
    expect(renameField, findsNothing);
  });

  testWidgets('rename shows provider rejectReason and fails without edits', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo',
    );
    final RenameService service = RenameService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestRejectingRenameProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(
              controller: controller,
              focusNode: focus,
              renameService: service,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    await tester.pump();
    expect(find.text('不可重命名'), findsOneWidget);
    final Finder renameField = find.byKey(
      const ValueKey<String>('monaco-rename-input'),
    );
    expect(renameField, findsOneWidget);
    await tester.enterText(renameField, 'bar');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('无法重命名'), findsOneWidget);
    expect(renameField, findsOneWidget);
    expect(controller.value, 'foo');
  });

  testWidgets('cross-model definition locations invoke onOpenLocation', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo',
    );
    final DefinitionService service = DefinitionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestCrossModelDefinitionProvider(),
    );
    final List<MonacoLocation> opened = <MonacoLocation>[];
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          definitionService: service,
          onOpenLocation: opened.add,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.f12);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(opened.single.uri, 'file:///other.dart');
  });

  testWidgets('Ctrl+T opens the workspace symbol picker', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo',
    );
    final WorkspaceSymbolService service = WorkspaceSymbolService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestWorkspaceSymbolProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(
              controller: controller,
              focusNode: focus,
              workspaceSymbolService: service,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    final Finder queryField = find.byKey(
      const ValueKey<String>('monaco-workspace-query'),
    );
    expect(queryField, findsOneWidget);
    // The picker is the `#` quick access provider (`symbolsQuickAccess.ts`):
    // the query runs after `TYPING_SEARCH_DELAY` (200 ms).
    await tester.enterText(queryField, 'main');
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.byKey(const ValueKey<String>('monaco-workspace-symbol-picker')),
      findsOneWidget,
    );
    expect(find.text('main'), findsWidgets);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    // `selection: Range.collapseToStart(symbolToOpen.location.range)`.
    expect(controller.primarySelection, Selection(1, 1, 1, 1));
    expect(queryField, findsNothing);
  });

  testWidgets('inline completion ghost text is accepted with Tab', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'hell',
    );
    final InlineCompletionService service = InlineCompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestInlineCompletionProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          inlineCompletionService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    _input(tester, 'hello', caret: 5);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-inline-completion')),
      findsOneWidget,
    );
    expect(find.text(' world'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(controller.value, 'hello world');
    expect(
      find.byKey(const ValueKey<String>('monaco-inline-completion')),
      findsNothing,
    );
  });

  testWidgets('document links render as underline decorations', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    final DocumentLinkService service = DocumentLinkService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestDocumentLinkProvider(),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, documentLinkService: service),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
      find.byKey(const ValueKey<String>('editor-underlays')),
    );
    final EditorContentDecorationsLayer layer = stack.layers
        .whereType<EditorContentDecorationsLayer>()
        .single;
    expect(
      layer.decorations.any(
        (EditorDecoration d) =>
            d.kind == EditorDecorationKind.underline &&
            d.color.toARGB32() == 0xFF0000FF,
      ),
      isTrue,
    );
  });

  testWidgets('Ctrl+click on a document link invokes onOpenLink', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdefghij',
    );
    final DocumentLinkService service = DocumentLinkService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestWideDocumentLinkProvider(),
    );
    final List<String> opened = <String>[];
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          documentLinkService: service,
          onOpenLink: opened.add,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();

    final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tapAt(origin + const Offset(10, 20));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(opened, <String>['https://example.com']);
  });

  testWidgets('inlay hints are drawn inline', (WidgetTester tester) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'var x',
    );
    final InlayHintService service = InlayHintService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestInlayHintProvider(),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, inlayHintService: service)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    final EditorLineWidget row = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .firstWhere((EditorLineWidget row) => row.line.lineNumber == 1);
    // Injected text now: the label's own space is a no-break space
    // (`fixInlayHintSpace`, upstream `inlayHintsController.ts`) and the
    // `paddingLeft` / `paddingRight` whitespace runs reserve one character
    // cell each — the character-grid materialisation of `widthInEm`.
    expect(row.line.text, 'var :\u00a0int  x');
    final RenderEditorLine renderedRow = tester.renderObject<RenderEditorLine>(
      find.byWidget(row),
    );
    final MonacoEditorView view = tester.widget<MonacoEditorView>(
      find.byType(MonacoEditorView),
    );
    final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
    await tester.tapAt(
      origin +
          Offset(
            renderedRow.localOffsetOfColumn(12),
            view.metrics.lineHeight / 2,
          ),
    );
    await tester.pump();
    expect(
      controller.primarySelection,
      Selection.collapsed(const Position(1, 5)),
    );
  });

  testWidgets('document colors render as colored underline decorations', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '#ff0000',
      languageId: 'css',
    );
    final DocumentColorService service = DocumentColorService();
    service.registry.register(
      selector: const LanguageSelector.language('css'),
      provider: _TestColorProvider(),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, documentColorService: service),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
      find.byKey(const ValueKey<String>('editor-underlays')),
    );
    final EditorContentDecorationsLayer layer = stack.layers
        .whereType<EditorContentDecorationsLayer>()
        .single;
    expect(
      layer.decorations.any(
        (EditorDecoration d) =>
            d.kind == EditorDecorationKind.underline &&
            d.color.toARGB32() == 0xFFFF0000,
      ),
      isTrue,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-color-swatch-0')),
      findsOneWidget,
    );
  });

  testWidgets('document link tooltips follow the hovered link', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef',
    );
    final DocumentLinkService service = DocumentLinkService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestTooltipLinkProvider(),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, documentLinkService: service),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    final MonacoEditorView view = tester.widget<MonacoEditorView>(
      find.byType(MonacoEditorView),
    );
    final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(
        origin +
            Offset(view.metrics.charWidth * 1.5, view.metrics.lineHeight / 2),
      ),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-link-tooltip')),
      findsOneWidget,
    );
    expect(find.text('Open example'), findsOneWidget);
    await tester.sendEventToBinding(pointer.hover(const Offset(1, 1)));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-link-tooltip')),
      findsNothing,
    );
  });

  testWidgets('gutter fold controls collapse and expand a region', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 3, isCollapsed: false),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(_rowCount(tester), 4);
    await tester.tap(
      find.byKey(const ValueKey<String>('monaco-fold-toggle-1')),
    );
    await tester.pump();
    expect(_rowCount(tester), 2);
    await tester.tap(
      find.byKey(const ValueKey<String>('monaco-fold-toggle-1')),
    );
    await tester.pump();
    expect(_rowCount(tester), 4);
  });

  testWidgets('code lenses are rendered and clickable', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'main()',
      options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
    );
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestCodeLensProvider(),
    );
    final List<MonacoCommand> commands = <MonacoCommand>[];
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          codeLensService: service,
          onCodeLensCommand: commands.add,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-code-lens-0')),
      findsOneWidget,
    );
    expect(find.text('1 reference'), findsOneWidget);

    await tester.tap(find.text('1 reference'));
    await tester.pump();
    expect(commands.single.id, 'refs');
  });

  testWidgets('code lenses resolve commands and do not cover the first row', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'main()',
      options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
    );
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestResolveCodeLensProvider(),
    );
    final List<MonacoCommand> commands = <MonacoCommand>[];
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          codeLensService: service,
          onCodeLensCommand: commands.add,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    final Finder lens = find.byKey(
      const ValueKey<String>('monaco-code-lens-0'),
    );
    expect(lens, findsOneWidget);
    expect(find.text('1 reference'), findsOneWidget);
    // The lens is a per-line view zone anchored before model line 1, so it
    // reserves a band above the source row (the old fixed top band was
    // removed). With fontSize 14 / lineHeight 20 the upstream `_getLayoutInfo`
    // height is 17px. Row/zone paint offsets are reported by the slots because
    // `EditorLinesViewport` paints children at their own offsets.
    final EditorViewZoneSlot zone = tester.widget<EditorViewZoneSlot>(
      find.byKey(const ValueKey<String>('viewZone:codeLens:1')),
    );
    final List<EditorLineSlot> rows =
        tester.widgetList<EditorLineSlot>(find.byType(EditorLineSlot)).toList()
          ..sort(
            (EditorLineSlot a, EditorLineSlot b) =>
                a.offsetY.compareTo(b.offsetY),
          );
    expect(zone.offsetY, 0);
    expect(zone.height, 17);
    expect(
      zone.offsetY + zone.height,
      lessThanOrEqualTo(rows.first.offsetY + 0.5),
      reason: 'code lens zone must sit above and push down the source row',
    );
    expect(rows.first.offsetY, 17);
    // Click at the lens's painted position inside the zone band.
    final Rect viewport = tester.getRect(
      find.byType(EditorLinesViewport).first,
    );
    await tester.tapAt(
      Offset(viewport.left + 20, viewport.top + zone.offsetY + zone.height / 2),
    );
    await tester.pump();
    expect(commands.single.id, 'refs');
  });

  testWidgets('semantic tokens color the text without underline decorations', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'var x',
      languageId: 'dart',
    );
    final SemanticTokensService service = SemanticTokensService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _TestSemanticTokensProvider(),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, semanticTokensService: service),
      ),
    );
    await tester.pump();
    // Upstream `ModelSemanticColoring.REQUEST_MIN_DELAY` is 300ms
    // (`documentSemanticTokens.ts:131`): the port's driver uses the upstream
    // debounce instead of the old 150ms timer, so give it one full delay.
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
      find.byKey(const ValueKey<String>('editor-underlays')),
    );
    final Iterable<EditorContentDecorationsLayer> layers = stack.layers
        .whereType<EditorContentDecorationsLayer>();
    expect(
      layers.any(
        (EditorContentDecorationsLayer layer) => layer.decorations.any(
          (EditorDecoration d) =>
              d.kind == EditorDecorationKind.underline &&
              d.color.toARGB32() == 0xFFA31515,
        ),
      ),
      isFalse,
    );
    final bool hasSemanticForeground = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .any(
          (EditorLineWidget row) => row.line.spans.any(
            (SyntaxSpan span) => span.foreground == 0xFFA31515,
          ),
        );
    expect(hasSemanticForeground, isTrue);
  });

  testWidgets('Ctrl+Right partially accepts inline completion by word', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'hell',
    );
    final InlineCompletionService service = InlineCompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestMultiWordInlineProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          inlineCompletionService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    _input(tester, 'hello', caret: 5);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    // `InlineCompletionsModel.acceptNextWord`
    // (`model/inlineCompletionsModel.ts:1021-1046`): the first word of
    // `" foo bar"` starts at index 1, so the first step takes only the
    // whitespace in front of it (`acceptUntilIndexExclusive = m1.index`); the
    // word itself is the second step.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.value, 'hello ');
    expect(find.text('foo bar'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.value, 'hello foo');
    expect(find.text(' bar'), findsOneWidget);
  });

  testWidgets('typing a matching character consumes inline completion text', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'hell',
    );
    final InlineCompletionService service = InlineCompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestInlineCompletionProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          inlineCompletionService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    _input(tester, 'hello', caret: 5);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text(' world'), findsOneWidget);

    _input(tester, 'hello ', caret: 6);
    await tester.pump();
    expect(controller.value, 'hello ');
    expect(find.text('world'), findsOneWidget);
    expect(find.text(' world'), findsNothing);
  });

  testWidgets('extra keybinding rules are resolved before defaults', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    int calls = 0;
    controller.registerCommand('custom.command', (Object? argument) {
      calls++;
    });
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          extraKeybindings: const <KeybindingRule>[
            KeybindingRule(
              EditorKeyChord(EditorKey.keyK, ctrl: true),
              'custom.command',
              weight: 100,
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(calls, 1);
  });

  testWidgets('when context keys reflect writable and selection state', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    int calls = 0;
    controller.registerCommand('custom.context', (Object? argument) {
      calls++;
    });
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          extraKeybindings: const <KeybindingRule>[
            KeybindingRule(
              EditorKeyChord(EditorKey.keyJ, ctrl: true),
              'custom.context',
              when: 'writable && editorHasSelection',
              weight: 100,
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    Future<void> pressCtrlJ() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    await pressCtrlJ();
    expect(calls, 0);
    controller.setSelections(<Selection>[Selection(1, 1, 1, 2)]);
    await pressCtrlJ();
    expect(calls, 1);
    controller.options = controller.options.copyWith(readOnly: true);
    await pressCtrlJ();
    expect(calls, 1);
  });

  testWidgets('Escape removes secondary cursors then collapses selection', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection(1, 2, 1, 5),
      Selection.collapsed(const Position(1, 6)),
    ]);
    await _pumpEditor(tester, controller, focus);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(controller.selections, <Selection>[Selection(1, 2, 1, 5)]);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(controller.selections, <Selection>[
      Selection.collapsed(const Position(1, 5)),
    ]);
  });

  testWidgets('Monaco facade commands, keybindings, and markers reach widgets', (
    WidgetTester tester,
  ) async {
    final Monaco monaco = Monaco();
    final MonacoEditorController controller = MonacoEditorController(
      text: 'alpha',
    );
    final FocusNode focus = FocusNode();
    int calls = 0;
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    addTearDown(monaco.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          monaco: monaco,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    monaco.registerCommand('global.testCommand', (Object? _) => calls++);
    expect(controller.executeCommand('global.testCommand'), isTrue);
    expect(calls, 1);

    final keybinding = monaco.addKeybindingRule(
      const KeybindingRule(
        EditorKeyChord(EditorKey.keyJ, ctrl: true),
        'global.testCommand',
      ),
    );
    await tester.pump();
    final MonacoEditorView editorView = tester.widget<MonacoEditorView>(
      find.byType(MonacoEditorView),
    );
    expect(
      editorView.extraKeybindings.any(
        (KeybindingRule rule) => rule.commandId == 'global.testCommand',
      ),
      isTrue,
    );
    expect(focus.hasFocus, isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(calls, 2);
    keybinding.dispose();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(calls, 2);

    final model = monaco.createModel(id: 'global-marker', text: 'alpha');
    // Attach the widget controller to the model/document whose diagnostics are
    // published via the facade's global marker service.
    final MonacoEditorController modelController = MonacoEditorController(
      model: model.document,
    );
    addTearDown(modelController.dispose);
    expect(modelController.languageId, 'plaintext');
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: modelController,
          focusNode: focus,
          monaco: monaco,
        ),
      ),
    );
    await tester.pump();
    monaco.setModelLanguage(model, 'dart');
    expect(modelController.languageId, 'dart');
    monaco.setModelMarkers(model, 'test', <MarkerData>[
      MarkerData(
        range: Range(1, 1, 1, 2),
        severity: MarkerSeverity.error,
        message: 'problem',
      ),
    ]);
    await tester.pump();
    final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
      find.byKey(const ValueKey<String>('editor-underlays')),
    );
    final EditorContentDecorationsLayer layer = stack.layers
        .whereType<EditorContentDecorationsLayer>()
        .single;
    expect(
      layer.decorations.any(
        (EditorDecoration decoration) =>
            decoration.kind == EditorDecorationKind.underline &&
            decoration.color ==
                SemiCodeTheme.vs.colorOrNull('editorError.foreground'),
      ),
      isTrue,
    );
  });

  testWidgets('Ctrl+K Ctrl+C adds a line comment', (WidgetTester tester) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      languageId: 'dart',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await _pumpEditor(tester, controller, focus);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.value, '// abc');
  });

  testWidgets('hover service shows an overlay after a mouse hover', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    final HoverService hover = HoverService();
    hover.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestHoverProvider(),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(controller: controller, hoverService: hover),
          ),
        ),
      ),
    );
    await tester.pump();

    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(tester.getCenter(find.byType(MonacoEditorView))),
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(find.text('Tip'), findsOneWidget);
  });

  testWidgets('hover flips above near the bottom and stays interactive', (
    WidgetTester tester,
  ) async {
    final StringBuffer buffer = StringBuffer();
    for (int i = 1; i <= 30; i++) {
      buffer.writeln('line $i');
    }
    final MonacoEditorController controller = MonacoEditorController(
      text: buffer.toString(),
    );
    final HoverService hover = HoverService();
    hover.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestHoverProvider(),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, hoverService: hover)),
    );
    await tester.pump();
    final Rect editor = tester.getRect(find.byType(MonacoEditorView));
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    final Offset pointerPosition = Offset(editor.left + 30, editor.bottom - 20);
    await tester.sendEventToBinding(pointer.hover(pointerPosition));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    final Finder hoverFinder = find.byKey(
      const ValueKey<String>('monaco-hover'),
    );
    expect(hoverFinder, findsOneWidget);
    expect(
      tester.getTopLeft(hoverFinder).dy,
      lessThan(pointerPosition.dy),
      reason: 'hover should flip above when there is no room below',
    );

    await tester.sendEventToBinding(
      pointer.hover(tester.getCenter(hoverFinder)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      hoverFinder,
      findsOneWidget,
      reason: 'hover must stay open while the pointer is over it',
    );
    await tester.sendEventToBinding(pointer.hover(const Offset(1, 1)));
    // `editor.hover.hidingDelay` defaults to 300 ms (upstream `EditorHover`),
    // so the hover stays visible during the grace period and hides after it.
    await tester.pump(const Duration(milliseconds: 350));
    expect(hoverFinder, findsNothing);
  });

  testWidgets('an external controller is not disposed with the widget', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();
    await tester.pumpWidget(_host(const SizedBox()));
    // The controller still works after the widget is gone.
    controller.value = 'xyz';
    expect(controller.value, 'xyz');
  });
}

// --- M2 input bridge -------------------------------------------------------

Future<void> _pumpEditor(
  WidgetTester tester,
  MonacoEditorController controller,
  FocusNode focus, {
  ValueChanged<String>? onChanged,
}) async {
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        onChanged: onChanged,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
}

void _input(
  WidgetTester tester,
  String text, {
  int? caret,
  TextRange? composing,
}) {
  final TextSelection selection = TextSelection.collapsed(
    offset: caret ?? text.length,
  );
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: selection,
      composing: composing ?? TextRange.empty,
    ),
  );
}

void inputTests() {
  testWidgets('platform text input edits the controller and fires onChanged', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    final List<String> changed = <String>[];

    await _pumpEditor(tester, controller, focus, onChanged: changed.add);
    _input(tester, 'abcX', caret: 4);
    await tester.pump();

    expect(controller.value, 'abcX');
    expect(controller.primarySelection.getPosition().lineNumber, 1);
    expect(controller.primarySelection.getPosition().column, 5);
    expect(changed, <String>['abcX']);
  });

  testWidgets('composition applies preedit text and commits as one undo step', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);

    await _pumpEditor(tester, controller, focus);
    _input(
      tester,
      'abcni',
      caret: 5,
      composing: const TextRange(start: 3, end: 5),
    );
    await tester.pump();
    // The preedit is staged in the input layer, not written into the model.
    expect(controller.value, 'abc');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('monaco-preedit')),
        matching: find.text('ni'),
      ),
      findsOneWidget,
    );

    _input(tester, 'abc你', caret: 4);
    await tester.pump();
    expect(controller.value, 'abc你');

    // The preedit and the commit belong to the same undo element.
    controller.undo();
    expect(controller.value, 'abc');
  });

  testWidgets('a cancelled composition restores the pre-composition text', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);

    await _pumpEditor(tester, controller, focus);
    _input(
      tester,
      'abcni',
      caret: 5,
      composing: const TextRange(start: 3, end: 5),
    );
    await tester.pump();
    expect(controller.value, 'abc');

    // The platform cancels: the original text comes back without a commit.
    _input(tester, 'abc', caret: 3);
    await tester.pump();
    expect(controller.value, 'abc');
    expect(controller.primarySelection.getPosition().lineNumber, 1);
    expect(controller.primarySelection.getPosition().column, 4);
  });

  testWidgets(
    'consecutive typing undoes as one group and a caret move splits it',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);

      await _pumpEditor(tester, controller, focus);
      _input(tester, 'abcd', caret: 4);
      await tester.pump();
      _input(tester, 'abcde', caret: 5);
      await tester.pump();
      expect(controller.value, 'abcde');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      // The caret move closed the typing group; one undo removes both letters.
      controller.undo();
      expect(controller.value, 'abc');
    },
  );

  testWidgets('newline action uses the language auto-indent', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'if (x) {',
      languageId: 'dart',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 9)),
    ]);

    await _pumpEditor(tester, controller, focus);
    await tester.testTextInput.receiveAction(TextInputAction.newline);
    await tester.pump();
    expect(controller.value, 'if (x) {\n    ');
    expect(controller.primarySelection.getPosition(), const Position(2, 5));
  });

  testWidgets(
    'auto-closing pairs insert the closing token and keep the caret inside',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'if (x) ',
        languageId: 'dart',
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 8)),
      ]);

      await _pumpEditor(tester, controller, focus);
      _input(tester, 'if (x) {', caret: 8);
      await tester.pump();
      expect(controller.value, 'if (x) {}');
      expect(controller.primarySelection.getPosition(), const Position(1, 9));
    },
  );

  testWidgets('a quote after a word character is not auto-closed', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'don',
      languageId: 'dart',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 4)),
    ]);

    await _pumpEditor(tester, controller, focus);
    _input(tester, "don'", caret: 4);
    await tester.pump();
    expect(controller.value, "don'");
    expect(controller.primarySelection.getPosition(), const Position(1, 5));
  });

  testWidgets('an opener before an unmatched closer does not auto-close', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a)',
      languageId: 'dart',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);

    await _pumpEditor(tester, controller, focus);
    _input(tester, 'a()', caret: 2);
    await tester.pump();
    expect(controller.value, 'a()');
    expect(controller.primarySelection.getPosition(), const Position(1, 3));
  });

  testWidgets('an opener before a word character does not auto-close', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'ab',
      languageId: 'dart',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);

    await _pumpEditor(tester, controller, focus);
    _input(tester, 'a(b', caret: 2);
    await tester.pump();
    expect(controller.value, 'a(b');
    expect(controller.primarySelection.getPosition(), const Position(1, 3));
  });

  testWidgets(
    'typing an existing closing token inserts it unless the pair was auto-inserted',
    (WidgetTester tester) async {
      // `autoClosingOvertype: auto` only skips a close character that the
      // editor itself inserted, so the user-typed `}` is duplicated here.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'if (x) {}',
        languageId: 'dart',
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 9)),
      ]);

      await _pumpEditor(tester, controller, focus);
      _input(tester, 'if (x) {}}', caret: 9);
      await tester.pump();
      expect(controller.value, 'if (x) {}}');
      expect(controller.primarySelection.getPosition(), const Position(1, 10));
    },
  );

  testWidgets(
    'backspace between a pair deletes both only when the pair was auto-inserted',
    (WidgetTester tester) async {
      // A user-typed '()' is not tracked: `autoClosingDelete: auto` removes
      // only the opening character.
      final MonacoEditorController controller = MonacoEditorController(
        text: '()',
        languageId: 'dart',
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);

      await _pumpEditor(tester, controller, focus);
      _input(tester, ')', caret: 0);
      await tester.pump();
      expect(controller.value, ')');
      expect(controller.primarySelection.getPosition(), const Position(1, 1));

      // The pair produced by auto-closing is tracked and both characters are
      // removed.
      final MonacoEditorController auto = MonacoEditorController(
        text: '',
        languageId: 'dart',
      );
      final FocusNode autoFocus = FocusNode();
      addTearDown(auto.dispose);
      addTearDown(autoFocus.dispose);
      await _pumpEditor(tester, auto, autoFocus);
      _input(tester, '(', caret: 1);
      await tester.pump();
      expect(auto.value, '()');
      _input(tester, ')', caret: 0);
      await tester.pump();
      expect(auto.value, '');
      expect(auto.primarySelection.getPosition(), const Position(1, 1));
    },
  );

  testWidgets('typing an opening token over a selection wraps it', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      languageId: 'dart',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);

    await _pumpEditor(tester, controller, focus);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '(',
        selection: TextSelection.collapsed(offset: 1),
      ),
    );
    await tester.pump();
    expect(controller.value, '(abc)');
    expect(controller.primarySelection.getPosition(), const Position(1, 5));
  });

  testWidgets('overtype replaces characters to the right of the caret', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      options: MonacoEditorOptions(overtype: true),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);

    await _pumpEditor(tester, controller, focus);
    _input(tester, 'aXbc', caret: 2);
    await tester.pump();
    expect(controller.value, 'aXc');
    expect(controller.primarySelection.getPosition(), const Position(1, 3));
  });

  testWidgets('overtype at line end does not delete the line break', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb',
      options: MonacoEditorOptions(overtype: true),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);

    await _pumpEditor(tester, controller, focus);
    _input(tester, 'aX\nb', caret: 2);
    await tester.pump();
    expect(controller.value, 'aX\nb');
    expect(controller.primarySelection.getPosition(), const Position(1, 3));
  });

  testWidgets('read-only controllers do not open a text input connection', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      options: MonacoEditorOptions(readOnly: true),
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

    controller.options = controller.options.copyWith(readOnly: false);
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('newline TextInputAction inserts a line break', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'ab',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 3)),
    ]);

    await _pumpEditor(tester, controller, focus);
    await tester.testTextInput.receiveAction(TextInputAction.newline);
    await tester.pump();
    expect(controller.value, 'ab\n');
    expect(controller.primarySelection.getPosition().lineNumber, 2);
  });

  testWidgets('bracket match highlights the pair adjacent to the caret', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo(bar)',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 4)),
    ]);
    await _pumpEditor(tester, controller, focus);
    await tester.pump();

    final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
      find.byKey(const ValueKey<String>('editor-underlays')),
    );
    final EditorContentDecorationsLayer layer = stack.layers
        .whereType<EditorContentDecorationsLayer>()
        .single;
    final List<EditorDecoration> matches = layer.decorations
        .where(
          (EditorDecoration d) => d.kind == EditorDecorationKind.bracketMatch,
        )
        .toList();
    expect(matches, hasLength(2));
    expect(matches.first.color.toARGB32(), 0x1A006400);
    expect(matches.first.borderColor?.toARGB32(), 0xFFB9B9B9);
  });

  testWidgets('row text style uses CSS line-height half-leading', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();
    final EditorLineWidget row = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .first;
    expect(row.style.fontSize, isNotNull);
    expect(
      row.style.height! * row.style.fontSize!,
      closeTo(row.lineHeight, 0.01),
    );
  });

  testWidgets('editor padding offsets rows and grows the scroll extent', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb',
      options: MonacoEditorOptions(paddingTop: 10, paddingBottom: 20),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
    );
    await tester.pump();
    final EditorLineSlot firstSlot = tester
        .widgetList<EditorLineSlot>(find.byType(EditorLineSlot))
        .first;
    expect(firstSlot.offsetY, 10);
    final EditorLineWidget firstRow = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .first;
    expect(scroll.contentHeight, greaterThan(firstRow.lineHeight * 2 + 20));
  });

  testWidgets('global setTheme updates chrome and token colors together', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo',
    );
    addTearDown(controller.dispose);
    addTearDown(() => MonacoThemes.setTheme('vs'));

    final Map<String, Object?> rawGrammar = <String, Object?>{
      'scopeName': 'source.global-theme-test',
      'patterns': <Object?>[
        <String, Object?>{'match': 'foo', 'name': 'keyword.control'},
      ],
    };
    final TextMateCodeTheme tm = TextMateCodeTheme.fromGrammar(
      rawGrammar: rawGrammar,
      rawTheme: MonacoThemes.vs.tokenTheme,
      followGlobalTheme: true,
    );
    addTearDown(tm.dispose);

    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, highlighter: tm.highlighter),
      ),
    );
    await tester.pump();

    MonacoEditorView view = tester.widget<MonacoEditorView>(
      find.byType(MonacoEditorView),
    );
    expect(view.colors.background, const Color(0xFFFFFFFE));
    bool hasKeywordColor(int color) => tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .any(
          (EditorLineWidget row) =>
              row.line.spans.any((SyntaxSpan span) => span.foreground == color),
        );
    expect(hasKeywordColor(0xFF0000FF), isTrue);

    MonacoThemes.setTheme('vs-dark');
    await tester.pump();
    view = tester.widget<MonacoEditorView>(find.byType(MonacoEditorView));
    expect(view.colors.background, const Color(0xFF1E1E1E));
    expect(hasKeywordColor(0xFF569CD6), isTrue);
  });

  testWidgets('wrappingIndent indents wrapped continuation rows', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '    alpha beta gamma delta',
      options: MonacoEditorOptions(
        wordWrap: MonacoWordWrap.wordWrapColumn,
        wordWrapColumn: 12,
        wrappingIndent: MonacoWrappingIndent.same,
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();
    final List<EditorLineWidget> rows = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .toList();
    expect(rows.length, greaterThan(1));
    expect(rows.first.line.text, '    alpha ');
    expect(rows[1].line.text.startsWith('    '), isTrue);
    expect(rows[1].line.lineNumber, 1);
  });

  testWidgets('Alt+click toggles cursors and clicking gutter selects a line', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef\nghi',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    await _pumpEditor(tester, controller, focus);
    final MonacoEditorView view = tester.widget<MonacoEditorView>(
      find.byType(MonacoEditorView),
    );
    final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
    final double lineHeight = view.metrics.lineHeight;
    final double charWidth = view.metrics.charWidth;

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    final Offset line2Target =
        origin + Offset(charWidth * 1.2, lineHeight * 1.5);
    await tester.tapAt(line2Target);
    await tester.pump();
    expect(controller.selections, hasLength(2));
    // A second Alt+click inside an existing selection removes that cursor.
    await tester.tapAt(origin + Offset(1, lineHeight * 0.5));
    await tester.pump();
    expect(controller.selections, hasLength(1));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);

    final Offset gutterTopLeft = tester.getTopLeft(
      find.byKey(const ValueKey<String>('editor-line-number-gutter')),
    );
    await tester.tapAt(gutterTopLeft + Offset(10, lineHeight * 1.5));
    await tester.pump();
    expect(controller.primarySelection, Selection(2, 1, 3, 1));
  });

  testWidgets('columnSelection mode turns Shift+Down into column select', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcd\nefgh',
      options: MonacoEditorOptions(columnSelection: true),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 3)),
    ]);
    await _pumpEditor(tester, controller, focus);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(controller.selections, <Selection>[
      Selection(1, 3, 1, 3),
      Selection(2, 3, 2, 3),
    ]);
  });

  testWidgets('pointer down positions the caret immediately', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    await _pumpEditor(tester, controller, focus);
    final MonacoEditorView view = tester.widget<MonacoEditorView>(
      find.byType(MonacoEditorView),
    );
    final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
    final TestGesture gesture = await tester.startGesture(
      origin + Offset(20, view.metrics.lineHeight * 1.5),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(controller.primarySelection.startLineNumber, 2);
    await gesture.up();
    await tester.pump();
  });

  testWidgets('touch drag scrolls instead of selecting', (
    WidgetTester tester,
  ) async {
    final StringBuffer buffer = StringBuffer();
    for (int i = 1; i <= 200; i++) {
      buffer.writeln('line $i');
    }
    final MonacoEditorController controller = MonacoEditorController(
      text: buffer.toString(),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
    );
    await tester.pump();
    final Rect editor = tester.getRect(find.byType(MonacoEditorView));
    final TestGesture gesture = await tester.startGesture(
      editor.center,
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    await gesture.moveTo(editor.center - const Offset(0, 60));
    await tester.pump();
    await gesture.moveTo(editor.center - const Offset(0, 120));
    await tester.pump();
    expect(scroll.scrollTop, greaterThan(0));
    expect(
      controller.primarySelection,
      Selection.collapsed(const Position(1, 1)),
    );
    await gesture.up();
    await tester.pump();
  });

  testWidgets('minimap repaints after scrolling', (WidgetTester tester) async {
    final StringBuffer buffer = StringBuffer();
    for (int i = 1; i <= 100; i++) {
      buffer.writeln('line $i');
    }
    final MonacoEditorController controller = MonacoEditorController(
      text: buffer.toString(),
      options: MonacoEditorOptions(minimap: true),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
    );
    await tester.pump();
    CustomPainter painter() => tester
        .widget<CustomPaint>(
          find.byKey(const ValueKey<String>('monaco-minimap')),
        )
        .painter!;
    final CustomPainter before = painter();
    scroll.setScrollPosition(top: 120);
    await tester.pump();
    expect(painter().shouldRepaint(before), isTrue);
  });

  testWidgets('dragging selected text moves it', (WidgetTester tester) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar baz',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[Selection(1, 5, 1, 8)]);
    await _pumpEditor(tester, controller, focus);
    final MonacoEditorView view = tester.widget<MonacoEditorView>(
      find.byType(MonacoEditorView),
    );
    final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
    final double cw = view.metrics.charWidth;
    final double lh = view.metrics.lineHeight;
    final TestGesture gesture = await tester.startGesture(
      origin + Offset(cw * 4.5, lh / 2),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(origin + Offset(cw * 8, lh / 2));
    await tester.pump();
    await gesture.moveTo(origin + Offset(cw * 11.5, lh / 2));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(controller.value, 'foo  bazbar');
  });

  testWidgets('Ctrl+click jumps directly to a single definition', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo\nbar',
    );
    final DefinitionService service = DefinitionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestDefinitionProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          definitionService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    final MonacoEditorView view = tester.widget<MonacoEditorView>(
      find.byType(MonacoEditorView),
    );
    final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tapAt(origin + Offset(8, view.metrics.lineHeight / 2));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(controller.primarySelection, Selection(2, 1, 2, 4));
    expect(
      find.byKey(const ValueKey<String>('monaco-location-picker')),
      findsNothing,
    );
  });

  testWidgets('content width shrinks when the longest line is removed', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a very long line that definitely overflows the viewport width',
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
    );
    await tester.pump();
    await tester.pump();
    expect(scroll.maxScrollLeft, greaterThan(0));
    controller.value = 'a';
    await tester.pump();
    await tester.pump();
    expect(scroll.maxScrollLeft, 0);
  });

  testWidgets('trackpad zoom deltas accumulate before zooming', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      options: MonacoEditorOptions(mouseWheelZoom: true),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    pointer.hover(tester.getCenter(find.byType(SemiCodeEditor)));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    for (int i = 0; i < 3; i++) {
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -10)));
    }
    await tester.pump();
    expect(controller.options.zoomLevel, 0);
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -10)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.options.zoomLevel, 1);
  });

  testWidgets('overlay controls expose button semantics and labels', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    final CompletionService completionService = CompletionService();
    completionService.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestCompletionProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 500,
            height: 240,
            child: SemiCodeEditor(
              controller: controller,
              focusNode: focus,
              completionService: completionService,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-find-search')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('关闭查找'), findsOneWidget);
    expect(find.bySemanticsLabel('下一个匹配'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('关闭查找'));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-find-search')),
      findsNothing,
    );

    final Offset topLeft = tester.getTopLeft(find.byType(MonacoEditorView));
    await tester.tapAt(
      topLeft + const Offset(10, 10),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(find.bySemanticsLabel('全选'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('全选'));
    await tester.pump();
    expect(controller.primarySelection, Selection(1, 1, 1, 4));

    focus.requestFocus();
    await tester.pump();
    _input(tester, 'a', caret: 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.bySemanticsLabel('alpha word'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('inline completion replaces the provider range on accept', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'aX',
    );
    final InlineCompletionService service = InlineCompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestRangeInlineProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          inlineCompletionService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    // Type a character at the caret; the provider's range [1,3)-[1,4) covers
    // the suffix "X". The suffix is a subsequence of "XY", so the candidate
    // stays visible under `inlineCompletionVisibleItems`
    // (`inlineCompletionIsVisible.ts`: the text after the cursor must be
    // matched as a subsequence by the replacement); accepting replaces the
    // "X" with "XY" (no common suffix, so the cursor lands after the edit).
    _input(tester, 'aaX', caret: 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-inline-completion')),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(controller.value, 'aaXY');
    expect(
      controller.primarySelection,
      Selection.collapsed(const Position(1, 5)),
    );
  });

  testWidgets('inline completion filterText rejects non-matching input', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    final InlineCompletionService service = InlineCompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TestFilterInlineProvider(),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          inlineCompletionService: service,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    _input(tester, 'h', caret: 1);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('hello'), findsOneWidget);
    // Typing "e" matches insertText but not filterText ("world"): hide ghost.
    _input(tester, 'he', caret: 2);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-inline-completion')),
      findsNothing,
    );
    expect(controller.value, 'he');
  });
}
