// Upstream-derived tests for the interactive snippet session wiring of
// `SemiCodeEditor` (wave122, MON-F-17 host wiring).
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//
//   * `contrib/snippet/browser/snippetController2.ts:230-261` `_updateState`:
//     snippet mode ends at the final tab stop (`isAtLastPlaceholder`) or when
//     the selections leave the placeholders (`isSelectionWithinPlaceholders`);
//     `:296-315` `cancel(resetSelection)` (Escape resets the selection to the
//     primary cursor); `:317-325` `prev()`/`next()`;
//   * `:348-390` keybindings: Tab = `jumpToNextSnippetPlaceholder`
//     (`InSnippetMode && HasNextTabstop`), Shift+Tab =
//     `jumpToPrevSnippetPlaceholder` (`InSnippetMode && HasPrevTabstop`,
//     so Shift+Tab at the first placeholder falls through to outdent), Escape =
//     `leaveSnippet` -> `cancel(true)`;
//   * `:230-261` + `snippetSession.ts:215-217`: at the last placeholder
//     `isActive` is still true but snippet mode is off, so the following Tab
//     reaches the normal indentation command;
//   * `:100-118,148-160` `apply(ISnippetEdit[])` / `_doInsert`: a drop/paste
//     combined edit runs through the one `SnippetController2` session, and a
//     new insertion replaces the previous session;
//   * `snippetSession.ts:812-884` `isSelectionWithinPlaceholders`.
//
// The port keeps three session holders: the widget's own completion session,
// `MonacoEditorController.activeSnippetSession` (`editor.action.insertSnippet`)
// and `DropIntoEditorController.activeSnippetSession` (drop/paste combined
// edits, wave117). These tests mount `SemiCodeEditor` over each holder and
// exercise the real key path.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 520, height: 260, child: child),
    ),
  ),
);

class _SnippetPasteProvider implements DocumentPasteEditProvider {
  _SnippetPasteProvider(this.insertText);

  final Object insertText;

  @override
  String get id => 'snippet-paste';

  @override
  List<String> get copyMimeTypes => const <String>[];

  @override
  List<String> get pasteMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedPasteEditKinds => const <HierarchicalKind>[
    HierarchicalKind('custom.snippet'),
  ];

  @override
  Future<DocumentPasteEditsSession?> provideDocumentPasteEdits(
    Document model,
    List<Range> ranges,
    EditorDataTransfer dataTransfer,
    DocumentPasteContext context,
    CancellationToken token,
  ) async => DocumentPasteEditsSession(<DocumentPasteEdit>[
    DocumentPasteEdit(
      insertText: insertText,
      title: 'Paste snippet',
      kind: const HierarchicalKind('custom.snippet'),
    ),
  ]);
}

class _SnippetDropProvider implements DocumentDropEditProvider {
  _SnippetDropProvider(this.insertText);

  final Object insertText;

  @override
  String get id => 'snippet-drop';

  @override
  List<String>? get dropMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedDropEditKinds => const <HierarchicalKind>[
    HierarchicalKind('custom.snippet'),
  ];

  @override
  Future<DocumentDropEditsSession?> provideDocumentDropEdits(
    Document model,
    Position position,
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  ) async => DocumentDropEditsSession(<DocumentDropEdit>[
    DocumentDropEdit(
      insertText: insertText,
      title: 'Drop snippet',
      kind: const HierarchicalKind('custom.snippet'),
    ),
  ]);
}

class _SnippetCompletionProvider implements CompletionProvider {
  _SnippetCompletionProvider([this.template = r'${1:one}-${1}$0']);

  final String template;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(
    items: <CompletionItem>[
      CompletionItem(
        label: 'snip',
        insertText: template,
        kind: CompletionItemKind.snippet,
      ),
    ],
  );
}

Future<void> _flush(WidgetTester tester) async {
  // Provider + progress results resolve through microtasks; a few zero-duration
  // pumps flush them (the editor's caret ticker rules out pumpAndSettle).
  for (int i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

Future<void> _pressTab(WidgetTester tester, {bool shift = false}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

void _input(WidgetTester tester, String text, {int? caret}) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
    ),
  );
}

Future<({MonacoEditorController controller, FocusNode focus})> _pumpPasteEditor(
  WidgetTester tester,
  Object insertText, {
  String text = '',
}) async {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  final DropIntoEditorController drop = DropIntoEditorController(
    includeDefaultProviders: false,
  );
  addTearDown(drop.dispose);
  drop.registerPasteProvider(_SnippetPasteProvider(insertText));
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        dropIntoEditor: drop,
        focusNode: focus,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus);
}

Future<void> _pasteSnippet(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  expect(
    controller.executeCommand('editor.action.pasteAs', <String, Object?>{
      'kind': 'custom.snippet',
      'dataTransfer': EditorDataTransfer.text('clipboard'),
    }),
    isTrue,
  );
  await _flush(tester);
}

void main() {
  testWidgets(
    'a pasted snippet: Tab next, Shift+Tab previous, last placeholder ends '
    'snippet mode and the following Tab indents',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pumpPasteEditor(
            tester,
            const DocumentDropEditSnippet(r'${1:one}-${2:two}$0'),
          );
      final MonacoEditorController controller = env.controller;
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();

      await _pasteSnippet(tester, controller);
      expect(controller.value, 'one-two');
      expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);
      final DropIntoEditorController drop = _dropOf(tester);
      final SnippetSession session = drop.activeSnippetSession!;
      expect(session.modeState.inSnippetMode, isTrue);
      expect(session.modeState.hasPrevTabstop, isFalse);
      expect(session.modeState.hasNextTabstop, isTrue);
      expect(controller.activeSnippetSession, isNull);

      // Tab -> second placeholder.
      await _pressTab(tester);
      expect(controller.selections, <Selection>[Selection(1, 5, 1, 8)]);
      expect(session.modeState.hasPrevTabstop, isTrue);
      expect(drop.activeSnippetSession, same(session));

      // Shift+Tab -> back to the first placeholder.
      await _pressTab(tester, shift: true);
      expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);

      await _pressTab(tester);
      expect(controller.selections, <Selection>[Selection(1, 5, 1, 8)]);

      // Tab -> the appended final $0. Upstream `_updateState` ends snippet
      // mode here; the session is disposed and cleared even though the port
      // session keeps the final group active.
      await _pressTab(tester);
      expect(controller.selections, <Selection>[
        Selection.collapsed(const Position(1, 8)),
      ]);
      expect(session.modeState.inSnippetMode, isFalse);
      expect(session.isActive, isFalse);
      expect(drop.activeSnippetSession, isNull);
      expect(controller.activeSnippetSession, isNull);

      // The next Tab is no longer a snippet command: it inserts indentation
      // (4-space tab stop at column 7 -> one space at the end of `one-two`).
      await _pressTab(tester);
      expect(controller.value, 'one-two ');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 9)),
      );
    },
  );

  testWidgets(
    'Escape cancels a pasted snippet session and resets to the primary '
    'selection (cancel(true))',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pumpPasteEditor(
            tester,
            const DocumentDropEditSnippet(r'${1:one}-${1}$0'),
          );
      final MonacoEditorController controller = env.controller;
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();

      await _pasteSnippet(tester, controller);
      // Incomplete repeated `$1` gets the first placeholder's default `one`.
      expect(controller.value, 'one-one');
      expect(controller.selections, <Selection>[
        Selection(1, 1, 1, 4),
        Selection(1, 5, 1, 8),
      ]);
      final DropIntoEditorController drop = _dropOf(tester);
      final SnippetSession session = drop.activeSnippetSession!;
      expect(session.modeState.inSnippetMode, isTrue);
      expect(session.activePlaceholderCount, 2);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(session.isActive, isFalse);
      expect(session.modeState.inSnippetMode, isFalse);
      expect(drop.activeSnippetSession, isNull);
      // `SnippetController2.cancel(true)` -> `setSelections([getSelection()])`:
      // the extra mirror cursor is discarded and the primary selection stays.
      expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);
      expect(controller.value, 'one-one');
    },
  );

  testWidgets('Shift+Tab at the first placeholder falls through to outdent '
      '(HasPrevTabstop precondition)', (WidgetTester tester) async {
    final ({MonacoEditorController controller, FocusNode focus}) env =
        await _pumpPasteEditor(
          tester,
          const DocumentDropEditSnippet(r'${1:one}'),
          text: '    abc',
        );
    final MonacoEditorController controller = env.controller;
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 5)),
    ]);
    await tester.pump();

    await _pasteSnippet(tester, controller);
    expect(controller.value, '    oneabc');
    final DropIntoEditorController drop = _dropOf(tester);
    final SnippetSession session = drop.activeSnippetSession!;
    expect(session.modeState.inSnippetMode, isTrue);
    expect(session.modeState.hasPrevTabstop, isFalse);

    // At the first placeholder upstream `jumpToPrevSnippetPlaceholder` has
    // the `HasPrevTabstop` precondition, so Shift+Tab outdents the line and
    // snippet mode stays active with the placeholder range shifted.
    await _pressTab(tester, shift: true);
    expect(controller.value, 'oneabc');
    expect(session.modeState.inSnippetMode, isTrue);
    expect(drop.activeSnippetSession, same(session));
  });

  testWidgets(
    'a snippet that starts at its final tab stop is not in snippet mode: '
    'Tab indents and prunes the stale session',
    (WidgetTester tester) async {
      // Plain `X` becomes `SnippetParser.escape('X') + '$0'` (edit.ts:24-30):
      // one final tab-stop group. Upstream `_updateState` cancels snippet mode
      // right after insertion because `isAtLastPlaceholder` is true.
      final ({MonacoEditorController controller, FocusNode focus}) env =
          await _pumpPasteEditor(tester, 'X');
      final MonacoEditorController controller = env.controller;
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();

      await _pasteSnippet(tester, controller);
      expect(controller.value, 'X');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 2)),
      );
      final DropIntoEditorController drop = _dropOf(tester);
      final SnippetSession session = drop.activeSnippetSession!;
      expect(session.isActive, isTrue);
      expect(session.modeState.inSnippetMode, isFalse);

      await _pressTab(tester);
      expect(controller.value, 'X   ');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 5)),
      );
      expect(drop.activeSnippetSession, isNull);
      expect(session.isActive, isFalse);
    },
  );

  testWidgets(
    'a dropped snippet session: Tab walks its placeholders and reaching the '
    'final placeholder ends snippet mode',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      final FocusNode focus = FocusNode();
      addTearDown(focus.dispose);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _SnippetDropProvider(const DocumentDropEditSnippet(r'(${1:item})$0')),
      );
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            dropIntoEditor: drop,
            focusNode: focus,
          ),
        ),
      );
      await tester.pump();
      focus.requestFocus();
      await tester.pump();
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 1),
        dataTransfer: EditorDataTransfer.text('dragged'),
      );
      await _flush(tester);

      expect(result.applied, isTrue);
      expect(controller.value, '(item)');
      expect(controller.selections, <Selection>[Selection(1, 2, 1, 6)]);
      final SnippetSession? session = result.snippetSession;
      expect(session, isNotNull);
      expect(drop.activeSnippetSession, same(session));
      expect(session!.modeState.inSnippetMode, isTrue);

      await _pressTab(tester);
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 7)),
      );
      expect(session.isActive, isFalse);
      expect(session.modeState.inSnippetMode, isFalse);
      expect(drop.activeSnippetSession, isNull);
    },
  );

  testWidgets(
    'controller insertSnippet session: Tab/Shift+Tab/Escape are handled by '
    'the widget for the controller-owned session',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      final FocusNode focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, focusNode: focus)),
      );
      await tester.pump();
      focus.requestFocus();
      await tester.pump();
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();

      expect(
        controller.executeCommand(
          'editor.action.insertSnippet',
          <String, Object?>{'snippet': r'${1:one}-${2:two}$0'},
        ),
        isTrue,
      );
      await tester.pump();
      expect(controller.value, 'one-two');
      expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);
      final SnippetSession? session = controller.activeSnippetSession;
      expect(session, isNotNull);
      expect(session!.modeState.inSnippetMode, isTrue);

      await _pressTab(tester);
      expect(controller.selections, <Selection>[Selection(1, 5, 1, 8)]);
      await _pressTab(tester, shift: true);
      expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);

      // Escape reaches the controller-owned session through the widget's
      // `leaveSnippet` handling and clears it.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(session.isActive, isFalse);
      expect(session.modeState.inSnippetMode, isFalse);
      expect(controller.activeSnippetSession, isNull);
      expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);
    },
  );

  testWidgets(
    'a snippet completion session: Escape cancels it and Tab no longer walks '
    'its placeholders',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _SnippetCompletionProvider(),
      );
      addTearDown(controller.dispose);
      final FocusNode focus = FocusNode();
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
      expect(controller.value, 'one-one');
      expect(controller.selections, <Selection>[
        Selection(1, 1, 1, 4),
        Selection(1, 5, 1, 8),
      ]);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      // The mirror cursor is discarded (upstream `cancel(true)`).
      expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);
      expect(controller.value, 'one-one');

      // No snippet navigation any more: Tab applies the normal `tab` command
      // to the selected text instead of moving to the final `$0` at column 8.
      await _pressTab(tester);
      expect(controller.value, '    -one');
      expect(
        controller.primarySelection,
        isNot(Selection.collapsed(const Position(1, 8))),
      );
    },
  );

  testWidgets('a drop/paste snippet session replaces an active snippet completion '
      'session (one snippet session per editor)', (WidgetTester tester) async {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _SnippetCompletionProvider(r'${1:target}-${2:tail}$0'),
    );
    final DropIntoEditorController drop = DropIntoEditorController(
      includeDefaultProviders: false,
    );
    addTearDown(controller.dispose);
    addTearDown(drop.dispose);
    drop.registerPasteProvider(
      _SnippetPasteProvider(const DocumentDropEditSnippet(r'${1:item}$0')),
    );
    final FocusNode focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          completionService: service,
          dropIntoEditor: drop,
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
    expect(controller.value, 'target-tail');
    expect(controller.selections, <Selection>[Selection(1, 1, 1, 7)]);

    // The paste snippet replaces the selected first placeholder (`target`) and
    // starts its own session; upstream `SnippetController2.apply(edits)`
    // cancels the previous session (it only merges string inserts).
    await _pasteSnippet(tester, controller);
    expect(controller.value, 'item-tail');
    expect(controller.selections, <Selection>[Selection(1, 1, 1, 5)]);
    final SnippetSession dropSession = drop.activeSnippetSession!;
    expect(dropSession.modeState.inSnippetMode, isTrue);

    // Tab walks the drop session to its final $0 at column 5. The old
    // completion session's `${2:tail}` group at columns 6-10 no longer
    // drives the keys.
    await _pressTab(tester);
    expect(
      controller.primarySelection,
      Selection.collapsed(const Position(1, 5)),
    );
    expect(dropSession.isActive, isFalse);
    expect(drop.activeSnippetSession, isNull);
  });
}

/// The host-supplied drop controller mounted by [_pumpPasteEditor].
DropIntoEditorController _dropOf(WidgetTester tester) {
  final SemiCodeEditor editor = tester.widget<SemiCodeEditor>(
    find.byType(SemiCodeEditor),
  );
  return editor.dropIntoEditor!;
}
