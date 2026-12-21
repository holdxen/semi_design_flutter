// Upstream-derived tests for `CompletionItem.additionalTextEdits` and
// `CompletionItem.insertTextRules` (MON-F-56, wave 119).
//
// Reference: VS Code `bfbf12b35b9` (1.148.0).
//  * `editor/common/languages.ts:534-547` `CompletionItemInsertTextRule`:
//    `KeepWhitespace = 0b001`, `InsertAsSnippet = 0b100`.
//  * `editor/common/languages.ts:611` `insertTextRules`; `:630`
//    `additionalTextEdits?: ISingleEditOperation[]` ("Edits must not overlap
//    with the main edit nor with themselves").
//  * `contrib/suggest/browser/suggestController.ts:337-344`: `pushUndoStop()`
//    before additional edits (`getOverwriteInfo` and `memorize` follow);
//  * `:354-377`: synchronous `additionalTextEdits` are applied with
//    `editor.executeEdits('suggestController.additionalTextEdits.sync', …)`
//    BEFORE the main insert. An edit on `item.position.lineNumber` whose
//    `startColumn > item.position.column` is shifted by
//    `columnDelta = editor.getPosition().column - item.position.column`
//    (start always, end only when the range is single-line); the edit is
//    `EditOperation.replaceMove(range, edit.text)`;
//  * `:436-439`: `insertText` is escaped with `SnippetParser.escape` unless
//    `(insertTextRules & InsertAsSnippet)`;
//  * `:444-450`: `snippetController.insert(insertText, {overwriteBefore,
//    overwriteAfter, undoStopBefore: false, undoStopAfter: false,
//    adjustWhitespace: !(insertTextRules & KeepWhitespace)})`;
//  * `:445-447`: `pushUndoStop()` after the insert closes the same undo element
//    that the additional edits opened, so one undo removes additions + insert;
//  * `contrib/snippet/browser/snippetSession.ts` `adjustWhitespace`: multiline
//    insert text is re-indented to the insertion line (and normalized with
//    `tabSize`/`insertSpaces`) unless `KeepWhitespace`.
//
// The port applies additional edits through
// `MonacoEditorController.applyInlineCompletionEdits` (a mapped-cursor batch)
// and reopens the undo element with `popUndoStop` so the main insert joins it;
// `_acceptSuggestion` then runs the same snippet/plain insertion paths.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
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

typedef _Harness = ({
  MonacoEditorController controller,
  FocusNode focus,
  SemiCodeEditorStateOf state,
});

Future<_Harness> _mount(
  WidgetTester tester, {
  required List<CompletionItem> items,
  required String text,
  required Selection selection,
  MonacoEditorOptions? options,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options:
        options ??
        MonacoEditorOptions(
          // Only the registered test provider contributes items.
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
  return (
    controller: controller,
    focus: focus,
    state: tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor)),
  );
}

/// `TriggerSuggestAction` (Ctrl + Space): an explicit invocation
/// (`State.Manual`), so `selectionMode` never suppresses the focused row.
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
    'additionalTextEdits are applied before the insert and undo as one step',
    (WidgetTester tester) async {
      // Text "a b", caret after `a` (request column 2); the completion
      // replaces `a` (columns 1..2) with `LONG`, and the additional edit
      // inserts `!` at column 3 (before `b`). Upstream applies the additional
      // edit first at its pre-insert range, then inserts at the mapped range:
      // `a b` -> `a !b` -> `LONG !b`. If the insert ran first, the edit at
      // column 3 would land inside `LONG` (`LO!NG b`).
      final _Harness harness = await _mount(
        tester,
        text: 'a b',
        selection: Selection.collapsed(const Position(1, 2)),
        items: <CompletionItem>[
          CompletionItem(
            label: 'alpha',
            insertText: 'LONG',
            kind: CompletionItemKind.function,
            range: Range(1, 1, 1, 2),
            additionalTextEdits: <MonacoTextEdit>[
              MonacoTextEdit(
                range: Range(1, 3, 1, 3),
                newText: '!',
              ),
            ],
          ),
        ],
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);

      await _accept(tester);
      expect(harness.controller.value, 'LONG !b');
      expect(
        harness.controller.primarySelection,
        Selection.collapsed(const Position(1, 5)),
      );

      // `pushUndoStop` before the additional edits and after the insert make
      // the accept (additions + main edit) a single undo element.
      expect(harness.controller.canUndo, isTrue);
      harness.controller.undo();
      await tester.pump();
      expect(harness.controller.value, 'a b');
    },
  );

  testWidgets(
    'additionalTextEdits on other lines apply while the main edit stays put',
    (WidgetTester tester) async {
      // Upstream docs (`languages.ts:626-630`): additional edits "must not
      // overlap with the main edit"; an edit on another line is mapped
      // independently and the insert replaces only the requested range.
      final _Harness harness = await _mount(
        tester,
        text: 'a\nb\nc',
        selection: Selection.collapsed(const Position(1, 2)),
        items: <CompletionItem>[
          CompletionItem(
            label: 'alpha',
            insertText: 'A',
            range: Range(1, 1, 1, 2),
            additionalTextEdits: <MonacoTextEdit>[
              MonacoTextEdit(
                range: Range(3, 1, 3, 1),
                newText: '// add\n',
              ),
            ],
          ),
        ],
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);
      expect(harness.controller.value, 'A\nb\n// add\nc');
      expect(
        harness.controller.primarySelection,
        Selection.collapsed(const Position(1, 2)),
      );

      harness.controller.undo();
      await tester.pump();
      expect(harness.controller.value, 'a\nb\nc');
    },
  );

  testWidgets(
    'multi-cursor: additional edits apply once and cursors are mapped',
    (WidgetTester tester) async {
      // Upstream `suggestController.ts:354-377` applies the additional edits
      // once through `executeEdits` (which maps every cursor marker), then
      // `snippetController.insert` inserts at every selection. Text
      // `a\nb\na\nc`: primary after the first `a` (1,2), secondary after the
      // second `a` (3,2). The additional edit at (4,1) inserts a comment line
      // after both cursors; `LONG` is inserted at both words.
      final _Harness harness = await _mount(
        tester,
        text: 'a\nb\na\nc',
        selection: Selection.collapsed(const Position(1, 2)),
        items: <CompletionItem>[
          CompletionItem(
            label: 'a',
            insertText: 'A',
            range: Range(1, 1, 1, 2),
            additionalTextEdits: <MonacoTextEdit>[
              MonacoTextEdit(
                range: Range(4, 1, 4, 1),
                newText: '// add\n',
              ),
            ],
          ),
        ],
      );
      harness.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
        Selection.collapsed(const Position(3, 2)),
      ]);
      await tester.pump();
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);
      expect(harness.controller.value, 'A\nb\nA\n// add\nc');
      // Both cursors stay after their inserted word; the additional edit is
      // not applied a second time at the secondary cursor.
      expect(harness.controller.selections, <Selection>[
        Selection.collapsed(const Position(1, 2)),
        Selection.collapsed(const Position(3, 2)),
      ]);

      harness.controller.undo();
      await tester.pump();
      expect(harness.controller.value, 'a\nb\na\nc');
      expect(harness.controller.selections, <Selection>[
        Selection.collapsed(const Position(1, 2)),
        Selection.collapsed(const Position(3, 2)),
      ]);
    },
  );

  testWidgets(
    'InsertAsSnippet expands a snippet template on a non-snippet kind',
    (WidgetTester tester) async {
      // `suggestController.ts:437-450`: any item with the `InsertAsSnippet`
      // rule is passed to `snippetController.insert` unescaped, regardless of
      // `item.kind`. `CompletionItemKind.function` here, not `snippet`.
      final _Harness harness = await _mount(
        tester,
        text: 'f',
        selection: Selection.collapsed(const Position(1, 2)),
        items: <CompletionItem>[
          CompletionItem(
            label: 'func',
            insertText: r'foo(${1:arg})$0',
            kind: CompletionItemKind.function,
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
          ),
        ],
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);
      expect(harness.controller.value, 'foo(arg)');
      // The first placeholder is selected (`${1:arg}`).
      expect(
        harness.controller.primarySelection,
        Selection(1, 5, 1, 8),
      );
      // Tab moves to the final tab stop after the closing paren.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        harness.controller.primarySelection,
        Selection.collapsed(const Position(1, 9)),
      );
    },
  );

  testWidgets(
    'InsertAsSnippet + additionalTextEdits share one undo element',
    (WidgetTester tester) async {
      // Upstream `suggestController.ts:354-377,436-450`: the additional edit
      // is executed before the snippet insert (at pre-insert coordinates) and
      // both belong to the undo element opened by the leading `pushUndoStop`.
      // `a b` -> `a !b` -> `foo(arg) !b`; the first placeholder is selected.
      final _Harness harness = await _mount(
        tester,
        text: 'a b',
        selection: Selection.collapsed(const Position(1, 2)),
        items: <CompletionItem>[
          CompletionItem(
            label: 'alpha',
            insertText: r'foo(${1:arg})$0',
            kind: CompletionItemKind.function,
            range: Range(1, 1, 1, 2),
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
            additionalTextEdits: [
              MonacoTextEdit(
                range: Range(1, 3, 1, 3),
                newText: '!',
              ),
            ],
          ),
        ],
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);
      expect(harness.controller.value, 'foo(arg) !b');
      expect(harness.controller.primarySelection, Selection(1, 5, 1, 8));

      harness.controller.undo();
      await tester.pump();
      expect(harness.controller.value, 'a b');
    },
  );

  testWidgets(
    'without InsertAsSnippet snippet syntax is inserted literally',
    (WidgetTester tester) async {
      // `suggestController.ts:436-439`: without the rule the insert text is
      // escaped with `SnippetParser.escape`, so `$`, `}` and `\` stay literal
      // and no placeholder session starts.
      final _Harness harness = await _mount(
        tester,
        text: 'f',
        selection: Selection.collapsed(const Position(1, 2)),
        items: <CompletionItem>[
          CompletionItem(
            label: 'func',
            insertText: r'foo(${1:arg})',
            kind: CompletionItemKind.function,
          ),
        ],
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);
      expect(harness.controller.value, r'foo(${1:arg})');
      expect(
        harness.controller.primarySelection,
        Selection.collapsed(const Position(1, 14)),
      );
    },
  );

  testWidgets(
    'multiline snippet text is indentation-adjusted unless KeepWhitespace',
    (WidgetTester tester) async {
      // `suggestController.ts:444-450` passes
      // `adjustWhitespace: !(insertTextRules & KeepWhitespace)`. The model
      // line is `    a` and the item replaces `a` (columns 5..6) with
      // `foo\n\tbar`; the insertion line's leading whitespace is four spaces,
      // so the default normalization turns `\t` into eight spaces (four
      // line whitespace + four tab-size spaces), while KeepWhitespace leaves
      // the template verbatim.
      List<CompletionItem> makeItems(bool keepWhitespace) =>
          <CompletionItem>[
            CompletionItem(
              label: 'alpha',
              insertText: 'foo\n\tbar',
              kind: CompletionItemKind.snippet,
              range: Range(1, 5, 1, 6),
              insertTextRules: keepWhitespace
                  ? CompletionItemInsertTextRule.keepWhitespace
                  : CompletionItemInsertTextRule.none,
            ),
          ];

      final _Harness adjusted = await _mount(
        tester,
        text: '    a',
        selection: Selection.collapsed(const Position(1, 6)),
        items: makeItems(false),
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);
      expect(adjusted.controller.value, '    foo\n        bar');
      adjusted.controller.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      final _Harness kept = await _mount(
        tester,
        text: '    a',
        selection: Selection.collapsed(const Position(1, 6)),
        items: makeItems(true),
      );
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);
      expect(kept.controller.value, '    foo\n\tbar');
    },
  );

  testWidgets(
    'multiline plain insert text follows the same KeepWhitespace rule',
    (WidgetTester tester) async {
      // Upstream escapes plain insert text but still routes it through
      // `snippetController.insert` with `adjustWhitespace`
      // (`suggestController.ts:436-450`), so a non-snippet item's multiline
      // text is also re-indented unless the KeepWhitespace bit is set.
      Future<_Harness> mount(bool keepWhitespace) async {
        return _mount(
          tester,
          text: '    a',
          selection: Selection.collapsed(const Position(1, 6)),
          items: <CompletionItem>[
            CompletionItem(
              label: 'alpha',
              insertText: 'foo\n\tbar',
              kind: CompletionItemKind.function,
              range: Range(1, 5, 1, 6),
              insertTextRules: keepWhitespace
                  ? CompletionItemInsertTextRule.keepWhitespace
                  : CompletionItemInsertTextRule.none,
            ),
          ],
        );
      }

      final _Harness adjusted = await mount(false);
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);
      expect(adjusted.controller.value, '    foo\n        bar');
      adjusted.controller.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      final _Harness kept = await mount(true);
      await _triggerSuggest(tester);
      expect(_suggestWidget, findsOneWidget);
      await _accept(tester);
      expect(kept.controller.value, '    foo\n\tbar');
    },
  );
}
