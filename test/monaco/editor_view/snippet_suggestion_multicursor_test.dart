// Upstream-derived tests for multi-cursor snippet suggestion accept
// (MON-F-54 residual, wave151).
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//
//   * `contrib/suggest/browser/suggestController.ts:337-377,436-451`:
//     `_insertSuggestion` runs the synchronous `additionalTextEdits` before
//     `snippetController.insert(insertText, {overwriteBefore, overwriteAfter,
//     adjustWhitespace: !KeepWhitespace, overtypingCapturer})`; both edits
//     belong to the one undo element opened by the leading `pushUndoStop`;
//   * `contrib/suggest/browser/suggestController.ts:573-587`
//     `getOverwriteInfo`: `overwriteBefore`/`overwriteAfter` are the primary
//     item's `editStart`..`position`..`editInsertEnd`/`editReplaceEnd` widths;
//   * `contrib/snippet/browser/snippetSession.ts:505-583`
//     `createEditsAndSnippetsFromSelections`: one parsed/whitespace-adjusted/
//     variable-resolved `OneSnippet` per editor selection. A secondary
//     selection is extended with `overwrite[Before|After]` only when the
//     extension text equals the primary's; `indexedSelections` keeps the
//     caller index for `$CURSOR_INDEX`/`$CURSOR_NUMBER`/clipboard spread and
//     `edits[idx]`/`snippets[idx]` keep the primary cursor first even when it
//     is not left-most. `adjustWhitespace || (idx > 0 && firstLineFirstNon
//     Whitespace !== getLineFirstNonWhitespaceColumn(selection.positionLine
//     Number))` overrules KeepWhitespace for a differently indented secondary;
//   * `contrib/snippet/browser/snippetController2.test.ts:73-84`
//     `insert('foo${1:bar}foo$0')` on two selections selects both first
//     placeholders (`Selection(1,4,1,7)`, `Selection(2,8,2,11)`).
//
// The widget's `asSnippet` accept branches now feed all selections to the
// wave149/150 session seams: `SnippetSession.applyEdits` with one main
// `SnippetEdit` per selection (and additions after them) for the
// `additionalTextEdits` branch, `SnippetSession.fromSource(resolverFactory:)`
// + multi-selection `start()` for the branch without additions.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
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

Finder get _suggestWidget =>
    find.byKey(const ValueKey<String>('monaco-suggest'));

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

typedef _Harness = ({MonacoEditorController controller, FocusNode focus});

Future<_Harness> _mount(
  WidgetTester tester, {
  required List<CompletionItem> items,
  required String text,
  required List<Selection> selections,
  MonacoEditorOptions? options,
  String? Function()? readClipboardText,
  String languageId = 'plaintext',
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    readClipboardText: readClipboardText,
    options:
        options ??
        MonacoEditorOptions(
          // Only the registered test provider contributes items.
          wordBasedSuggestions: MonacoWordBasedSuggestions.off,
          readOnly: false,
        ),
  );
  controller.setSelections(selections);
  final CompletionService service = CompletionService();
  service.registry.register(
    selector: LanguageSelector.language(languageId),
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

/// `TriggerSuggestAction` (Ctrl + Space): an explicit invocation.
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

Future<void> _tab(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
}

void main() {
  testWidgets(
    'multi-cursor snippet completion parses one snippet per selection and '
    'selects every cursor\'s first placeholder',
    (WidgetTester tester) async {
      // Upstream `snippetController2.test.ts:73-84`: `insert('foo${1:bar}
      // foo$0')` on two selections selects both first placeholders. Here the
      // same expectation comes through the suggestion accept path; `$0` gives
      // each cursor its own final tab stop. The primary is the later line so
      // the caller order (not document order) must define the primary cursor.
      final _Harness harness = await _mount(
        tester,
        text: 'foo one\nfoo two',
        selections: <Selection>[
          Selection.collapsed(const Position(2, 4)),
          Selection.collapsed(const Position(1, 4)),
        ],
        items: <CompletionItem>[
          CompletionItem(
            label: 'foo',
            insertText: r'foo(${1:bar})foo$0',
            kind: CompletionItemKind.function,
            // Primary item range: `foo` on the primary's line. The secondary
            // selection is extended by the same `overwriteBefore = 3` only
            // because the preceding text (`foo`) equals the primary's.
            range: Range(2, 1, 2, 4),
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
          ),
        ],
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);

      expect(harness.controller.value, 'foo(bar)foo one\nfoo(bar)foo two');
      // Caller order: the primary (line 2) placeholder first.
      expect(harness.controller.selections, <Selection>[
        Selection(2, 5, 2, 8),
        Selection(1, 5, 1, 8),
      ]);
      expect(harness.controller.primarySelection, Selection(2, 5, 2, 8));

      // Tab moves both cursors to their own `$0`: upstream `OneSnippet` per
      // selection keeps one final tab stop each.
      await _tab(tester);
      expect(harness.controller.selections, <Selection>[
        Selection.collapsed(const Position(2, 12)),
        Selection.collapsed(const Position(1, 12)),
      ]);
    },
  );

  testWidgets(
    'multi-cursor snippet completion resolves selection variables per cursor '
    'in caller index order',
    (WidgetTester tester) async {
      // `createEditsAndSnippetsFromSelections` builds one
      // `SelectionBasedVariableResolver` per selection with the caller index
      // (`snippetSession.ts:532-575`): primary (index 0, line 2) selects
      // `beta`, secondary (index 1, line 1) selects `alpha`. The item range
      // is the primary's word; the secondary's preceding text differs
      // (`alpha` != `beta`), so it is replaced as a whole selection.
      final _Harness harness = await _mount(
        tester,
        text: 'alpha\nbeta',
        selections: <Selection>[Selection(2, 1, 2, 5), Selection(1, 1, 1, 6)],
        items: <CompletionItem>[
          CompletionItem(
            label: 'beta',
            insertText:
                r'$CURSOR_INDEX/$CURSOR_NUMBER/$TM_LINE_NUMBER/'
                r'$TM_LINE_INDEX/$TM_CURRENT_LINE/$TM_CURRENT_WORD/'
                r'$TM_SELECTED_TEXT',
            kind: CompletionItemKind.function,
            range: Range(2, 1, 2, 5),
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
          ),
        ],
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);

      expect(
        harness.controller.value,
        '1/2/1/0/alpha/alpha/alpha\n'
        '0/1/2/1/beta/beta/beta',
      );
      // No placeholders: both inserted-text ends survive in caller order.
      expect(harness.controller.selections, <Selection>[
        Selection.collapsed(const Position(2, 23)),
        Selection.collapsed(const Position(1, 26)),
      ]);
      expect(
        harness.controller.primarySelection,
        Selection.collapsed(const Position(2, 23)),
      );
    },
  );

  testWidgets(
    'multi-cursor snippet completion with additionalTextEdits inserts at '
    'every selection, keeps caller order and undoes as one step',
    (WidgetTester tester) async {
      // Upstream `suggestController.ts:337-377,436-451`: the additional edit
      // is applied once before the snippet at every selection, and both edits
      // are one undo element. `$CURSOR_NUMBER` must follow the caller order
      // (primary on line 2 = 1, secondary on line 1 = 2) even though the
      // primary is not left-most; the active placeholders keep that order.
      final _Harness harness = await _mount(
        tester,
        text: 'foo one\nfoo two\nend',
        selections: <Selection>[
          Selection.collapsed(const Position(2, 4)),
          Selection.collapsed(const Position(1, 4)),
        ],
        items: <CompletionItem>[
          CompletionItem(
            label: 'foo',
            insertText: r'$CURSOR_NUMBER[${1:x}]$0',
            kind: CompletionItemKind.function,
            range: Range(2, 1, 2, 4),
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
            additionalTextEdits: <MonacoTextEdit>[
              MonacoTextEdit(range: Range(3, 1, 3, 1), newText: '!'),
            ],
          ),
        ],
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);

      expect(harness.controller.value, '2[x] one\n1[x] two\n!end');
      // Placeholder `x` after `2[` / `1[`: line 1 belongs to caller index 1,
      // line 2 to caller index 0; the primary stays line 2's placeholder.
      expect(harness.controller.selections, <Selection>[
        Selection(2, 3, 2, 4),
        Selection(1, 3, 1, 4),
      ]);
      expect(harness.controller.primarySelection, Selection(2, 3, 2, 4));

      // Moving to the per-cursor `$0` keeps the caller order too (the
      // primary on line 2 stays first).
      await _tab(tester);
      expect(harness.controller.selections, <Selection>[
        Selection.collapsed(const Position(2, 5)),
        Selection.collapsed(const Position(1, 5)),
      ]);

      // One undo removes the additions and both snippet insertions.
      harness.controller.undo();
      await tester.pump();
      expect(harness.controller.value, 'foo one\nfoo two\nend');
    },
  );

  testWidgets(
    'multi-cursor snippet completion with a differently indented secondary '
    'adjusts that cursor even with KeepWhitespace',
    (WidgetTester tester) async {
      // `snippetSession.ts:516-518,561-563`: `adjustWhitespace || (idx > 0 &&
      // firstLineFirstNonWhitespace !== model.getLineFirstNonWhitespaceColumn(
      // selection.positionLineNumber))`. The primary is on a two-space line,
      // the secondary on a four-space line; with the item's KeepWhitespace
      // bit set, the primary keeps the template's two spaces verbatim while
      // the secondary gets its line's four-space indent plus the template's
      // two (six spaces).
      final _Harness harness = await _mount(
        tester,
        text: '  foo\n    foo',
        selections: <Selection>[
          Selection.collapsed(const Position(1, 6)),
          Selection.collapsed(const Position(2, 8)),
        ],
        options: MonacoEditorOptions(
          wordBasedSuggestions: MonacoWordBasedSuggestions.off,
          readOnly: false,
          detectIndentation: false,
          tabSize: 4,
          insertSpaces: true,
        ),
        items: <CompletionItem>[
          CompletionItem(
            label: 'foo',
            insertText: 'foo\n  bar',
            kind: CompletionItemKind.function,
            range: Range(1, 3, 1, 6),
            insertTextRules:
                CompletionItemInsertTextRule.keepWhitespace |
                CompletionItemInsertTextRule.insertAsSnippet,
          ),
        ],
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);

      expect(harness.controller.value, '  foo\n  bar\n    foo\n      bar');
    },
  );

  testWidgets(
    'multi-cursor snippet completion without an item range uses the default '
    'word range around every cursor',
    (WidgetTester tester) async {
      // `provideSuggestionItems` fills a missing range with
      // `{insert: word..position, replace: word}` (`suggest.ts:226-249`), so
      // `getOverwriteInfo` yields `overwriteBefore = word.length`,
      // `overwriteAfter = 0` in insert mode. The secondary cursor is extended
      // by the same width only when its preceding word equals the primary's.
      // The primary replaces the word on line 2 with `fooX`; `$CURSOR_NUMBER`
      // is not used here, but the per-cursor final `$0` and placeholder `X`
      // are.
      final _Harness harness = await _mount(
        tester,
        text: 'foo\nfoo\nend',
        selections: <Selection>[
          Selection.collapsed(const Position(2, 4)),
          Selection.collapsed(const Position(1, 4)),
        ],
        items: <CompletionItem>[
          CompletionItem(
            label: 'foo',
            insertText: r'foo${1:X}$0',
            kind: CompletionItemKind.function,
            range: null,
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
            additionalTextEdits: <MonacoTextEdit>[
              MonacoTextEdit(range: Range(3, 1, 3, 1), newText: '!'),
            ],
          ),
        ],
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);

      expect(harness.controller.value, 'fooX\nfooX\n!end');
      expect(harness.controller.selections, <Selection>[
        Selection(2, 4, 2, 5),
        Selection(1, 4, 1, 5),
      ]);
      await _tab(tester);
      expect(harness.controller.selections, <Selection>[
        Selection.collapsed(const Position(2, 5)),
        Selection.collapsed(const Position(1, 5)),
      ]);
    },
  );

  testWidgets(
    'multi-cursor snippet completion spreads \$CLIPBOARD per cursor without '
    'additional edits',
    (WidgetTester tester) async {
      // `ClipboardBasedVariableResolver(readClipboardText, idx, count, spread)`
      // is built per selection with the caller index (`snippetSession.ts:567-
      // 575`); the default `multiCursorPaste` is `spread`. `readClipboardText`
      // is the controller seam used when no suggest clipboard snapshot exists.
      final _Harness harness = await _mount(
        tester,
        text: 'a\nb',
        selections: <Selection>[
          Selection.collapsed(const Position(1, 2)),
          Selection.collapsed(const Position(2, 2)),
        ],
        readClipboardText: () => 'one\ntwo',
        items: <CompletionItem>[
          CompletionItem(
            // The typed prefix at (1,2) is `a`.
            label: 'a',
            insertText: r'$CLIPBOARD',
            kind: CompletionItemKind.function,
            range: Range(1, 2, 1, 2),
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
          ),
        ],
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);

      expect(harness.controller.value, 'aone\nbtwo');
      expect(harness.controller.selections, <Selection>[
        Selection.collapsed(const Position(1, 5)),
        Selection.collapsed(const Position(2, 5)),
      ]);
    },
  );

  testWidgets(
    'multi-cursor snippet completion with additionalTextEdits spreads '
    '\$CLIPBOARD and gives each cursor its own placeholders',
    (WidgetTester tester) async {
      // The additions branch resolves the per-selection built-ins through the
      // `applyEdits` resolver factory: every main edit gets its own caller
      // context (`index`, `count`, original editor selection), while the
      // escaped additional edit has no variables. `$CLIPBOARD` spreads per
      // cursor and the `${1:x}` + `$0` placeholders survive both selections.
      final _Harness harness = await _mount(
        tester,
        text: 'a\nb\nc',
        selections: <Selection>[
          Selection.collapsed(const Position(1, 2)),
          Selection.collapsed(const Position(2, 2)),
        ],
        readClipboardText: () => 'one\ntwo',
        items: <CompletionItem>[
          CompletionItem(
            label: 'a',
            insertText: r'$CLIPBOARD[${1:x}]$0',
            kind: CompletionItemKind.function,
            range: Range(1, 2, 1, 2),
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
            additionalTextEdits: <MonacoTextEdit>[
              MonacoTextEdit(range: Range(3, 1, 3, 1), newText: '!'),
            ],
          ),
        ],
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);

      expect(harness.controller.value, 'aone[x]\nbtwo[x]\n!c');
      expect(harness.controller.selections, <Selection>[
        Selection(1, 6, 1, 7),
        Selection(2, 6, 2, 7),
      ]);

      await _tab(tester);
      expect(harness.controller.selections, <Selection>[
        Selection.collapsed(const Position(1, 8)),
        Selection.collapsed(const Position(2, 8)),
      ]);
    },
  );

  testWidgets(
    'multi-cursor snippet completion resolves comment variables per cursor',
    (WidgetTester tester) async {
      // `CommentBasedVariableResolver` reads the language configuration at
      // the selection's anchor position (`snippetVariables.ts:245-269`). Each
      // per-selection resolver context here is the original editor selection
      // and its caller index: both cursors get the dart `//` line comment and
      // their own `$CURSOR_NUMBER`.
      final _Harness harness = await _mount(
        tester,
        text: 'a\nb',
        languageId: 'dart',
        selections: <Selection>[
          Selection.collapsed(const Position(1, 2)),
          Selection.collapsed(const Position(2, 2)),
        ],
        items: <CompletionItem>[
          CompletionItem(
            label: 'a',
            insertText: r'$LINE_COMMENT$CURSOR_NUMBER',
            kind: CompletionItemKind.function,
            range: Range(1, 2, 1, 2),
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
          ),
        ],
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);

      expect(harness.controller.value, 'a//1\nb//2');
    },
  );

  testWidgets(
    'multi-cursor snippet completion resolves \$SELECTION from each cursor\'s '
    'overtyped snapshot',
    (WidgetTester tester) async {
      // `SelectionBasedVariableResolver(model, selection, idx,
      // overtypingCapturer)` (`snippetVariables.ts:95-106`) falls back to
      // `overtypingCapturer.getLastOvertypedInfo(idx)` for an empty selection.
      // A multi-cursor type over `foo` and `bar` captures both snapshots in
      // caller order; on accept the primary (idx 0) resolves `foo`, the
      // secondary (idx 1) resolves `bar`, both from the collated ranges.
      final _Harness harness = await _mount(
        tester,
        text: 'foo x bar',
        selections: <Selection>[Selection(1, 1, 1, 4), Selection(1, 7, 1, 10)],
        items: <CompletionItem>[
          CompletionItem(
            label: 'X',
            insertText: r'[$SELECTION]',
            kind: CompletionItemKind.function,
            range: Range(1, 2, 1, 2),
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
          ),
        ],
      );
      final MonacoEditorController controller = harness.controller;
      // The platform only mirrors the primary selection's edit (`foo` -> X);
      // the controller applies the same typed X at the secondary `bar` and
      // captures each overtyped range.
      expect(
        controller.applyTextInput(
          'X x bar',
          selectionAnchorOffset: 1,
          selectionExtentOffset: 1,
        ),
        isTrue,
      );
      expect(controller.value, 'X x X');
      expect(
        controller.snippetOvertypingCapturer.getLastOvertypedInfo(0)?.value,
        'foo',
      );
      expect(
        controller.snippetOvertypingCapturer.getLastOvertypedInfo(1)?.value,
        'bar',
      );
      await tester.pump();

      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);

      expect(controller.value, 'X[foo] x X[bar]');
    },
  );
}
