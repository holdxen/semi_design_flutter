// Upstream-derived tests for snippet variable resolution through the real
// widget insertion paths (wave126, MON-F-54).
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//
//   * `contrib/snippet/browser/snippetVariables.ts:79-159`
//     `SelectionBasedVariableResolver`: `$CURSOR_INDEX`/`$CURSOR_NUMBER`,
//     `$TM_SELECTED_TEXT`/`$SELECTION`, `$TM_CURRENT_LINE`,
//     `$TM_CURRENT_WORD`, `$TM_LINE_INDEX`, `$TM_LINE_NUMBER` from the
//     selection's active end and the caller-supplied selection/edit index;
//   * `snippetVariables.test.ts:67-159` ("editor variables, basics",
//     "editor variables, selection", "TextmateSnippet, resolve variable");
//   * `contrib/suggest/browser/suggestController.ts:436-450` +
//     `snippetController2.ts:132-160` ->
//     `SnippetSession.createEditsAndSnippetsFromSelections`
//     (`snippetSession.ts:505-583,728-765`): one resolver per selection;
//   * `contrib/dropOrPasteInto/browser/edit.ts:17-34` +
//     `snippetController2.ts:100-118` ->
//     `SnippetSession.createEditsAndSnippetsFromEdits`
//     (`snippetSession.ts:589-680`): one resolver per snippet edit with the
//     caller-supplied edit index (`$CURSOR_INDEX`/`$CURSOR_NUMBER`) and the
//     edit's LTR range (`$TM_SELECTED_TEXT`, `$TM_LINE_NUMBER`).
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken, LanguageSelector;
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
      child: SizedBox(width: 760, height: 320, child: child),
    ),
  ),
);

class _ItemsProvider implements CompletionProvider {
  _ItemsProvider(this.items);

  final List<CompletionItem> items;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(items: items);
}

class _StaticDropProvider implements DocumentDropEditProvider {
  _StaticDropProvider(this.edits);

  final List<DocumentDropEdit> edits;

  @override
  String get id => 'var-snippet-drop';

  @override
  List<String>? get dropMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedDropEditKinds => <HierarchicalKind>[
    for (final DocumentDropEdit edit in edits)
      if (edit.kind != null) edit.kind!,
  ];

  @override
  Future<DocumentDropEditsSession?> provideDocumentDropEdits(
    Document model,
    Position position,
    EditorDataTransfer dataTransfer,
    CancellationToken token,
  ) async => DocumentDropEditsSession(edits);
}

class _StaticPasteProvider implements DocumentPasteEditProvider {
  _StaticPasteProvider(this.edits);

  final List<DocumentPasteEdit> edits;

  @override
  String get id => 'var-snippet-paste';

  @override
  List<String> get copyMimeTypes => const <String>[];

  @override
  List<String> get pasteMimeTypes => const <String>[EditorMimeTypes.text];

  @override
  List<HierarchicalKind> get providedPasteEditKinds => <HierarchicalKind>[
    for (final DocumentPasteEdit edit in edits)
      if (edit.kind != null) edit.kind!,
  ];

  @override
  Future<DocumentPasteEditsSession?> provideDocumentPasteEdits(
    Document model,
    List<Range> ranges,
    EditorDataTransfer dataTransfer,
    DocumentPasteContext context,
    CancellationToken token,
  ) async => DocumentPasteEditsSession(edits);
}

typedef _Harness = ({MonacoEditorController controller, FocusNode focus});

Future<_Harness> _mountCompletion(
  WidgetTester tester, {
  required List<CompletionItem> items,
  required String text,
  required Selection selection,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(
      wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      readOnly: false,
    ),
  );
  controller.setSelections(<Selection>[selection]);
  final CompletionService service = CompletionService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _ItemsProvider(items),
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
  return (controller: controller, focus: focus);
}

Future<void> _triggerSuggest(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.space);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Future<void> _accept(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pump();
}

void main() {
  testWidgets(
    'accepting a snippet completion resolves \$CURSOR_INDEX/\$TM_LINE_NUMBER '
    'and selection variables from the current selection',
    (WidgetTester tester) async {
      // Upstream `suggestController.ts:444-450` inserts the snippet at the
      // current selection, so `SelectionBasedVariableResolver` sees the
      // collapsed caret at the end of `foo` on line 2 (column 4) and
      // `$TM_CURRENT_WORD` = `foo`.
      final _Harness harness = await _mountCompletion(
        tester,
        text: 'x\nfoo',
        selection: Selection.collapsed(const Position(2, 4)),
        items: <CompletionItem>[
          CompletionItem(
            label: 'foo',
            insertText:
                r'$CURSOR_INDEX/$CURSOR_NUMBER/$TM_LINE_NUMBER/'
                r'$TM_LINE_INDEX/$TM_CURRENT_WORD/$TM_SELECTED_TEXT',
            kind: CompletionItemKind.function,
            range: Range(2, 1, 2, 4),
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
          ),
        ],
      );
      await _triggerSuggest(tester);
      expect(find.text('foo'), findsOneWidget);

      await _accept(tester);

      // No variable resolver wiring would leave the variables unresolved:
      // `// // /` instead of `0/1/2/1/foo/`.
      expect(harness.controller.value, 'x\n0/1/2/1/foo/');
    },
  );

  testWidgets(
    'a snippet completion with additionalTextEdits resolves the main edit '
    'variables through the applyEdits factory',
    (WidgetTester tester) async {
      // `asSnippet && additions.isNotEmpty` applies `[additional, main]` as
      // one `SnippetSession.applyEdits` batch; the main edit is the second
      // edit but sits on line 2, so `$TM_LINE_NUMBER` comes from its edit
      // context (range end = selection position line 2) rather than the
      // primary selection's line 1 (`suggestionAdditions` insert `!` there).
      final _Harness harness = await _mountCompletion(
        tester,
        text: 'a\nb',
        selection: Selection.collapsed(const Position(2, 2)),
        items: <CompletionItem>[
          CompletionItem(
            label: 'b',
            insertText: r'$TM_LINE_NUMBER[${1:x}]',
            kind: CompletionItemKind.function,
            range: Range(2, 1, 2, 2),
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
            additionalTextEdits: <MonacoTextEdit>[
              MonacoTextEdit(range: Range(1, 2, 1, 2), newText: '!'),
            ],
          ),
        ],
      );
      await _triggerSuggest(tester);
      expect(find.text('b'), findsOneWidget);

      await _accept(tester);

      expect(harness.controller.value, 'a!\n2[x]');
    },
  );

  test(
    'drop applies a {snippet} edit with per-edit \$CURSOR_INDEX and '
    '\$TM_LINE_NUMBER for every target range',
    () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'aaa\nbbb',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
        Selection.collapsed(const Position(2, 2)),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: DocumentDropEditSnippet(
              r'$CURSOR_INDEX:$CURSOR_NUMBER:$TM_LINE_NUMBER',
            ),
            title: 'Insert per-cursor snippet',
            kind: HierarchicalKind('custom.snippet'),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      // Edit at (1,2) is caller order 0/line 1; edit at (2,2) is caller order
      // 1/line 2 (`createEditsAndSnippetsFromEdits` context per edit).
      expect(controller.value, 'a0:1:1aa\nb1:2:2bb');
    },
  );

  test(
    'a dropped {snippet} edit does not use the overtyping capturer: the '
    'overtypingCapturer option is undefined on the drop/paste path',
    () async {
      // Upstream `EditorEditTask.apply` -> `SnippetController2.apply(edits)` ->
      // `SnippetSession.createEditsAndSnippetsFromEdits` builds the selection
      // resolver with `overtypingCapturer: undefined` (only
      // `suggestController.ts:451` supplies one), so an empty edit range's
      // `$SELECTION` stays unresolved even after a keyboard type captured a
      // selection into the controller-owned capturer.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      controller.applyTextInput(
        'X',
        selectionAnchorOffset: 1,
        selectionExtentOffset: 1,
      );
      expect(controller.value, 'X');
      expect(
        controller.snippetOvertypingCapturer.getLastOvertypedInfo(0)?.value,
        'foo',
      );

      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: DocumentDropEditSnippet(r'[$SELECTION]'),
            title: 'Wrap with dropped snippet',
            kind: HierarchicalKind('custom.snippet'),
          ),
        ]),
      );
      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      expect(result.applied, isTrue);
      // With the controller fallback this would be `X[foo]`.
      expect(controller.value, 'X[]');
    },
  );

  test(
    'paste applies a {snippet} edit with per-range \$CURSOR_INDEX, '
    '\$TM_LINE_NUMBER and \$TM_SELECTED_TEXT',
    () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'aaa\nbbb',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection(1, 1, 1, 4),
        Selection(2, 1, 2, 4),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerPasteProvider(
        _StaticPasteProvider(<DocumentPasteEdit>[
          const DocumentPasteEdit(
            insertText: DocumentDropEditSnippet(
              r'$CURSOR_INDEX:$TM_LINE_NUMBER:$TM_SELECTED_TEXT',
            ),
            title: 'Paste per-selection snippet',
            kind: HierarchicalKind('custom.snippet'),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      // Each edit range is the LTR form of its selection range: the edit on
      // line 1 sees `aaa`, the one on line 2 sees `bbb`.
      expect(controller.value, '0:1:aaa\n1:2:bbb');
    },
  );
}
