// Upstream-derived tests for `insertText: { snippet }` and the
// `insertAsSnippet` / `keepWhitespace` workspace-text-edit flags (MON-F-17).
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//
//   * `contrib/dropOrPasteInto/browser/edit.ts:17-34`
//     `createCombinedWorkspaceEdit(uri, ranges, edit)`:
//       - empty insert text (`''` or `{ snippet: '' }`) skips the per-range
//         inserts and applies only `additionalEdit.edits` (`:18-22`);
//       - every range gets `new ResourceTextEdit(uri, { range,
//         text: typeof insertText === 'string'
//           ? SnippetParser.escape(insertText) + '$0'
//           : insertText.snippet,
//         insertAsSnippet: true })` (`:24-30`), then
//         `edit.additionalEdit?.edits ?? []` verbatim (`:31`);
//   * `workbench/contrib/bulkEdit/browser/bulkTextEdits.ts`:
//       - `EditorEditTask.apply` (`:148-167`): when the editor has a snippet
//         controller and *some* edit has `insertAsSnippet`, all edits of the
//         editor resource become `ISnippetEdit { range, template:
//         insertAsSnippet ? text : SnippetParser.escape(text), keepWhitespace }`
//         and go through `snippetCtrl.apply(snippetEdits, { undoStopBefore:
//         false, undoStopAfter: false })`;
//       - `ModelEditTask.apply` (`:96-121`): the same edits on another model
//         replace snippet templates with `SnippetParser.asInsertText(text)`
//         and are applied sorted by range;
//       - `EditorEditTask.apply`'s non-snippet branch also falls back to
//         `_transformSnippetStringToInsertText` when no snippet controller
//         exists;
//   * `contrib/snippet/browser/snippetController2.ts:100-118` +
//     `snippetSession.ts:605-680, 700-748` (`createEditsAndSnippetsFromEdits`,
//     `SnippetSession.insert`): the snippets are parsed into one merged
//     snippet (gaps between ranges become text), placeholders of the same
//     index form one group across all ranges, `ensureFinalTabstop(snippet,
//     false, true)` appends `$0` when placeholders exist, and the first
//     placeholder group is selected (or the end of every edit when the snippet
//     has no placeholders);
//   * `snippetSession.ts:419-423, 636-639`: `ISnippetEdit.keepWhitespace`
//     overrides `adjustWhitespace`'s indentation flag per edit.
//
// The port applies the merged snippet edits through `SnippetSession.applyEdits`
// (snippet controller path), exposes the started session on
// `DropOrPasteEditResult.snippetSession` /
// `DropIntoEditorController.activeSnippetSession` for tab-stop traversal, and
// applies the `additionalEdit` through `WorkspaceEditApplier`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/language/workspace_edit.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const String _otherResource = 'file:///other.dart';

MonacoEditorController _controller(String text, {bool caretAfterFirst = true}) {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  addTearDown(controller.dispose);
  if (caretAfterFirst && text.isNotEmpty) {
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
  }
  return controller;
}

Document _document(String text) {
  final Document document = Document.create(text);
  addTearDown(document.dispose);
  return document;
}

WorkspaceTextEdit _textEdit(
  String resource,
  Range range,
  String newText, {
  bool? insertAsSnippet,
  bool? keepWhitespace,
}) => WorkspaceTextEdit(
  resource: resource,
  textEdit: MonacoTextEdit(range: range, newText: newText),
  insertAsSnippet: insertAsSnippet,
  keepWhitespace: keepWhitespace,
);

/// Types [text] like the platform text input client: the primary selection is
/// replaced and the controller mirrors the edit to the other cursors
/// (same helper as `test/monaco/language/snippet_session_test.dart`).
void _type(MonacoEditorController controller, String text) {
  final Selection primary = controller.primarySelection;
  final int start = controller.model.getOffsetAt(
    primary.startLineNumber,
    primary.startColumn,
  );
  final int end = controller.model.getOffsetAt(
    primary.endLineNumber,
    primary.endColumn,
  );
  final String value = controller.value;
  final String next = value.substring(0, start) + text + value.substring(end);
  final int caret = start + text.length;
  controller.applyTextInput(
    next,
    selectionAnchorOffset: caret,
    selectionExtentOffset: caret,
    closeUndoGroup: true,
  );
}

class _StaticDropProvider implements DocumentDropEditProvider {
  _StaticDropProvider(this.edits);

  final List<DocumentDropEdit> edits;

  @override
  String get id => 'snippet-drop';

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
  String get id => 'snippet-paste';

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

void main() {
  group('createCombinedWorkspaceEdit snippet insertText (edit.ts:17-34)', () {
    test(
      'plain string insertText is escaped as literal and ends in a real \$0',
      () async {
        // `SnippetParser.escape` escapes `$`, `}` and `\` (`snippetParser.ts:653`).
        // A plain insertText must never be read as a placeholder, variable or
        // transform; a real final tab stop is appended after the escaped text.
        const String literal = r'$1 ${2:x} \ } $0';
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        drop.registerDropProvider(
          _StaticDropProvider(<DocumentDropEdit>[
            const DocumentDropEdit(
              insertText: literal,
              title: 'Insert literal',
              kind: HierarchicalKind('custom.literal'),
            ),
          ]),
        );

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.applied, isTrue);
        expect(controller.value, 'a${literal}bc');
        // The literal `$0` is text; the appended `$0` is the final tab stop.
        final int caret = 1 + literal.length;
        expect(
          controller.primarySelection,
          Selection.collapsed(Position(1, caret + 1)),
        );
        final SnippetSession? session = result.snippetSession;
        expect(session, isNotNull);
        expect(session!.isActive, isTrue);
        expect(session.activeStopIndex, 0);
        expect(session.activePlaceholderCount, 1);
        expect(session.hasChoice, isFalse);
        expect(session.isAtFirstPlaceholder, isTrue);
        expect(session.isAtLastPlaceholder, isTrue);
        expect(session.next(), isFalse);
        expect(session.isActive, isFalse);
        expect(drop.activeSnippetSession, same(session));
      },
    );

    test('plain insertText escapes braces/backslash/dollar exactly like SnippetParser.escape', () async {
      const String literal = r'a$b${c}\d}e';
      final MonacoEditorController controller = _controller('');
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: literal,
            title: 'Escape',
            kind: HierarchicalKind('custom.escape'),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 1),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      expect(controller.value, literal);
      expect(
        controller.primarySelection,
        Selection.collapsed(Position(1, literal.length + 1)),
      );
      expect(result.snippetSession!.activePlaceholderCount, 1);
    });

    test('{snippet} expands placeholders, selects the first tab stop and walks to \$0', () async {
      // upstream `SnippetSession.insert`: `foo${1:bar}foo$0` -> `foobarfoo`,
      // selects `bar`, then the final tab stop after the text.
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: DocumentDropEditSnippet(r'foo${1:bar}foo$0'),
            title: 'Insert snippet',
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
      expect(controller.value, 'afoobarfoobc');
      // 'a' + 'foo' + selection `bar` + 'foo' + 'bc'.
      expect(controller.selections, <Selection>[Selection(1, 5, 1, 8)]);
      final SnippetSession session = result.snippetSession!;
      expect(session.isActive, isTrue);
      expect(session.activeStopIndex, 1);
      expect(session.activePlaceholderCount, 1);
      expect(session.isAtFirstPlaceholder, isTrue);

      _type(controller, 'X');
      expect(controller.value, 'afooXfoobc');

      // `next()` leaves the placeholder and applies its transform/selection
      // range: the final tab stop at the end of the inserted snippet.
      expect(session.next(), isTrue);
      expect(controller.value, 'afooXfoobc');
      // `X` shrank the placeholder from 3 to 1 character, so the final tab
      // stop (and its selection) moved left by two columns.
      expect(controller.selections, <Selection>[Selection(1, 9, 1, 9)]);
      expect(session.activeStopIndex, 0);
      expect(session.isAtLastPlaceholder, isTrue);

      expect(session.next(), isFalse);
      expect(session.isActive, isFalse);
    });

    test('{snippet} without a final tab stop gets one appended when it uses placeholders', () async {
      // `createEditsAndSnippetsFromEdits` ends with
      // `parser.ensureFinalTabstop(snippet, false, true)`: a snippet that uses
      // placeholders always ends in a final tab stop.
      final MonacoEditorController controller = _controller(
        '',
        caretAfterFirst: false,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: DocumentDropEditSnippet(r'${1:one} ${2:two}'),
            title: 'Insert snippet',
            kind: HierarchicalKind('custom.snippet'),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 1),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      expect(controller.value, 'one two');
      expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);
      final SnippetSession session = result.snippetSession!;
      expect(session.activeStopIndex, 1);

      expect(session.next(), isTrue);
      expect(controller.selections, <Selection>[Selection(1, 5, 1, 8)]);
      expect(session.activeStopIndex, 2);

      // Appended `$0` at the end of the inserted snippet.
      expect(session.next(), isTrue);
      expect(controller.selections, <Selection>[Selection(1, 8, 1, 8)]);
      expect(session.activeStopIndex, 0);
      expect(session.isAtLastPlaceholder, isTrue);
    });

    test('{snippet} without placeholders leaves the caret at the end of the inserted text', () async {
      // upstream `SnippetSession.insert`: without placeholders the selections
      // are `undoEdits.map(edit => Selection.fromPositions(edit.range.getEndPosition()))`.
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: DocumentDropEditSnippet('xyz'),
            title: 'Insert plain snippet',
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
      expect(controller.value, 'axyzbc');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 5)),
      );
      final SnippetSession session = result.snippetSession!;
      expect(session.isActive, isFalse);
      expect(session.activeStopIndex, -1);
      expect(drop.activeSnippetSession, same(session));

      // The whole combined edit is one undo step.
      expect(controller.executeCommand('undo'), isTrue);
      expect(controller.value, 'abc');
      expect(controller.executeCommand('redo'), isTrue);
      expect(controller.value, 'axyzbc');
    });

    test(
      '{snippet} with a choice exposes its options and accepts one',
      () async {
        final MonacoEditorController controller = _controller(
          '',
          caretAfterFirst: false,
        );
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
        ]);
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        drop.registerDropProvider(
          _StaticDropProvider(<DocumentDropEdit>[
            const DocumentDropEdit(
              insertText: DocumentDropEditSnippet(r'${1|alpha,beta|}$0'),
              title: 'Insert choice snippet',
              kind: HierarchicalKind('custom.snippet'),
            ),
          ]),
        );

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 1),
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.applied, isTrue);
        expect(controller.value, 'alpha');
        expect(controller.selections, <Selection>[Selection(1, 1, 1, 6)]);
        final SnippetSession session = result.snippetSession!;
        expect(session.hasChoice, isTrue);
        expect(session.activeChoices, <String>['alpha', 'beta']);
        expect(session.activeChoiceRange, Range(1, 1, 1, 6));

        expect(session.chooseOption('beta'), isTrue);
        expect(controller.value, 'beta');
        expect(controller.selections, <Selection>[Selection(1, 1, 1, 5)]);

        expect(session.next(), isTrue);
        expect(controller.selections, <Selection>[Selection(1, 5, 1, 5)]);
        expect(session.isAtLastPlaceholder, isTrue);
      },
    );

    test('{snippet: ""} skips the per-range inserts like an empty string (edit.ts:18-22)', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          DocumentDropEdit(
            insertText: const DocumentDropEditSnippet(''),
            title: 'Empty snippet with additional edit',
            kind: const HierarchicalKind('custom.snippet'),
            additionalEdit: WorkspaceEdit(
              edits: <WorkspaceEditOperation>[
                _textEdit('', Range(1, 1, 1, 2), 'Z'),
              ],
            ),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      expect(controller.value, 'Zbc');
      // No per-range insert edit, so no snippet session was started.
      expect(result.snippetSession, isNull);
      expect(drop.activeSnippetSession, isNull);
    });

    test(
      '{snippet: "\$0"} inserts no text but still selects its final tab stop',
      () async {
        // `createCombinedWorkspaceEdit` only treats `{snippet: ''}` as empty;
        // `$0` is a non-empty template whose edit text is '' but whose final
        // tab stop the snippet session tracks.
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        drop.registerDropProvider(
          _StaticDropProvider(<DocumentDropEdit>[
            const DocumentDropEdit(
              insertText: DocumentDropEditSnippet(r'$0'),
              title: 'Insert final tab stop',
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
        expect(controller.value, 'abc');
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 2)),
        );
        final SnippetSession session = result.snippetSession!;
        expect(session.isActive, isTrue);
        expect(session.activeStopIndex, 0);
        expect(session.activePlaceholderCount, 1);
        expect(session.next(), isFalse);
      },
    );
  });

  group('multi-range snippet insertion (createEditsAndSnippetsFromEdits)', () {
    test('multi-range plain insertText puts one \$0 per range in one group and selects them all', () async {
      final MonacoEditorController controller = _controller('abcd');
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
        Selection.collapsed(const Position(1, 3)),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: 'X',
            title: 'Insert plain',
            kind: HierarchicalKind('custom.plain'),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 1),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      expect(controller.value, 'XabXcd');
      // Both per-range `$0`s share index 0: one final-tabstop group with two
      // occurrences, selected together (upstream `groupBy(placeholders,
      // Placeholder.compareByIndex)`).
      expect(controller.selections, <Selection>[
        Selection.collapsed(const Position(1, 2)),
        Selection.collapsed(const Position(1, 5)),
      ]);
      final SnippetSession session = result.snippetSession!;
      expect(session.isActive, isTrue);
      expect(session.activeStopIndex, 0);
      expect(session.activePlaceholderCount, 2);
      expect(session.isAtFirstPlaceholder, isTrue);
      expect(session.isAtLastPlaceholder, isTrue);
      expect(session.next(), isFalse);
    });

    test('multi-range {snippet} shares placeholder groups across ranges and traverses them', () async {
      final MonacoEditorController controller = _controller('abcd');
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
        Selection.collapsed(const Position(1, 3)),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: DocumentDropEditSnippet(r'(${1:item})$0'),
            title: 'Insert snippet at each cursor',
            kind: HierarchicalKind('custom.snippet'),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 1),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      // Insert at old offsets 0 and 2; the untouched gap 'ab' stays between
      // the fragments and is part of the merged snippet.
      expect(result.applied, isTrue);
      expect(controller.value, '(item)ab(item)cd');
      expect(controller.selections, <Selection>[
        Selection(1, 2, 1, 6),
        Selection(1, 10, 1, 14),
      ]);
      final SnippetSession session = result.snippetSession!;
      expect(session.activeStopIndex, 1);
      expect(session.activePlaceholderCount, 2);

      // Typing into a mirror group updates both ranges.
      _type(controller, 'X');
      expect(controller.value, '(X)ab(X)cd');

      // `$0` in every fragment: one final-tabstop group with two occurrences.
      expect(session.next(), isTrue);
      expect(controller.selections, <Selection>[
        Selection.collapsed(const Position(1, 4)),
        Selection.collapsed(const Position(1, 9)),
      ]);
      expect(session.activeStopIndex, 0);
      expect(session.activePlaceholderCount, 2);
      expect(session.isAtLastPlaceholder, isTrue);

      // `previous()` selects the (typed) mirror group again.
      expect(session.previous(), isTrue);
      expect(controller.selections, <Selection>[
        Selection(1, 2, 1, 3),
        Selection(1, 7, 1, 8),
      ]);
      expect(session.next(), isTrue);
      expect(session.activeStopIndex, 0);
      expect(session.next(), isFalse);
    });

    test('multi-range {snippet} walks distinct indexed placeholders at every range', () async {
      final MonacoEditorController controller = _controller(
        'ab',
        caretAfterFirst: false,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
        Selection.collapsed(const Position(1, 2)),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: DocumentDropEditSnippet(r'${1:a}${2:b}$0'),
            title: 'Insert two placeholders at each cursor',
            kind: HierarchicalKind('custom.snippet'),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 1),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      // old 'ab' with inserts at offsets 0 and 1: 'ab' + gap 'a' + 'ab' + old
      // remainder 'b'.
      expect(result.applied, isTrue);
      expect(controller.value, 'abaabb');
      expect(controller.selections, <Selection>[
        Selection(1, 1, 1, 2),
        Selection(1, 4, 1, 5),
      ]);
      final SnippetSession session = result.snippetSession!;
      expect(session.activeStopIndex, 1);
      expect(session.activePlaceholderCount, 2);

      expect(session.next(), isTrue);
      expect(session.activeStopIndex, 2);
      expect(controller.selections, <Selection>[
        Selection(1, 2, 1, 3),
        Selection(1, 5, 1, 6),
      ]);

      expect(session.next(), isTrue);
      expect(session.activeStopIndex, 0);
      expect(controller.selections, <Selection>[
        Selection.collapsed(const Position(1, 3)),
        Selection.collapsed(const Position(1, 6)),
      ]);
      expect(session.isAtLastPlaceholder, isTrue);
    });

    test(
      'multi-range {snippet} replaces the selected ranges and keeps the gap',
      () async {
        final MonacoEditorController controller = _controller(
          'one two',
          caretAfterFirst: false,
        );
        controller.setSelections(<Selection>[
          Selection(1, 1, 1, 4),
          Selection(1, 5, 1, 8),
        ]);
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        drop.registerDropProvider(
          _StaticDropProvider(<DocumentDropEdit>[
            const DocumentDropEdit(
              insertText: DocumentDropEditSnippet(r'<${1:new}>$0'),
              title: 'Replace each selection with a snippet',
              kind: HierarchicalKind('custom.snippet'),
            ),
          ]),
        );

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 1),
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.applied, isTrue);
        expect(controller.value, '<new> <new>');
        expect(controller.selections, <Selection>[
          Selection(1, 2, 1, 5),
          Selection(1, 8, 1, 11),
        ]);
        final SnippetSession session = result.snippetSession!;
        expect(session.activePlaceholderCount, 2);

        _type(controller, 'X');
        expect(controller.value, '<X> <X>');
        expect(session.next(), isTrue);
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(1, 4)),
          Selection.collapsed(const Position(1, 8)),
        ]);
      },
    );

    test('multi-range {snippet} adjusts each fragment against its own line indentation', () async {
      // `SnippetSession.adjustWhitespace(model, range.getStartPosition(), ...)`
      // runs per `ISnippetEdit` (`snippetSession.ts:636-639`), so each fragment
      // is re-indented with the leading whitespace at its own range start.
      final MonacoEditorController controller = _controller(
        '  a\n    b',
        caretAfterFirst: false,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
        Selection.collapsed(const Position(2, 5)),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: DocumentDropEditSnippet('x\ny'),
            title: 'Insert multiline snippet at each cursor',
            kind: HierarchicalKind('custom.snippet'),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 3),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      // Fragment 1 (line 1, two leading spaces): `x\n  y`.
      // Fragment 2 (line 2, four leading spaces): `x\n    y`.
      // The untouched gap `a\n    ` stays between them.
      expect(controller.value, '  x\n  ya\n    x\n    yb');
      // No placeholders: selections at the end of each inserted fragment.
      expect(controller.selections, <Selection>[
        Selection.collapsed(const Position(2, 4)),
        Selection.collapsed(const Position(4, 6)),
      ]);
      expect(result.snippetSession!.isActive, isFalse);
    });
  });

  group('additionalEdit combination with snippet edits', () {
    test('{snippet} insert plus an additionalEdit on the editor document run as one snippet session', () async {
      final MonacoEditorController controller = _controller('abc def');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          DocumentDropEdit(
            insertText: const DocumentDropEditSnippet(r'${1:X}'),
            title: 'Insert snippet with editor additional edit',
            kind: const HierarchicalKind('custom.snippet'),
            additionalEdit: WorkspaceEdit(
              edits: <WorkspaceEditOperation>[
                // Replaces old `def` (offsets 4..7); the gap `c ` (old 2..4)
                // stays between the two snippet edits.
                _textEdit('', Range(1, 5, 1, 8), 'Z'),
              ],
            ),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      // The insert goes in before `b` (collapsed selection at offset 1); the
      // gap `bc ` stays between the insert and the additional edit.
      expect(controller.value, 'aXbc Z');
      // The non-snippet additional edit is escaped into the merged snippet
      // template (`bulkTextEdits.ts:156`); placeholders are still mapped
      // through it: `X` at offset 1, `$0` after the merged `Xbc Z` text.
      final SnippetSession session = result.snippetSession!;
      expect(session.activeStopIndex, 1);
      expect(controller.selections, <Selection>[Selection(1, 2, 1, 3)]);

      expect(session.next(), isTrue);
      expect(controller.selections, <Selection>[Selection(1, 7, 1, 7)]);
      expect(session.activeStopIndex, 0);

      // One combined edit, one undo step.
      expect(controller.executeCommand('undo'), isTrue);
      expect(controller.value, 'abc def');
      expect(controller.executeCommand('redo'), isTrue);
      expect(controller.value, 'aXbc Z');
    });

    test('a non-snippet additionalEdit text edit is escaped in snippet mode (no placeholder interpretation)', () async {
      const String literal = r'$1 ${2:x} \ }';
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          DocumentDropEdit(
            // The plain insert makes the editor group a snippet group
            // (`insertAsSnippet: true`), so the additional edit is applied as
            // an escaped `ISnippetEdit.template` (`bulkTextEdits.ts:156`).
            insertText: 'X',
            title: 'Literal additional edit',
            kind: const HierarchicalKind('custom.literal'),
            additionalEdit: WorkspaceEdit(
              edits: <WorkspaceEditOperation>[
                _textEdit('', Range(1, 3, 1, 3), literal),
              ],
            ),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      // Insert `X` at old offset 1 (before `b`) and the literal at old offset
      // 2: `aX` + old `b` + literal + `c`.
      expect(controller.value, 'aXb${literal}c');
      final SnippetSession session = result.snippetSession!;
      // The escaped literal contributed no placeholders/choices: only the
      // plain insert's appended `$0` exists.
      expect(session.isActive, isTrue);
      expect(session.activePlaceholderCount, 1);
      expect(session.hasChoice, isFalse);
      expect(session.isAtLastPlaceholder, isTrue);
      // `$0` sits right after the inserted `X`.
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 3)),
      );
    });

    test('additionalEdit insertAsSnippet:true applies its template as snippet syntax on the editor document', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          DocumentDropEdit(
            insertText: '',
            title: 'Snippet additional edit',
            kind: const HierarchicalKind('custom.snippet'),
            additionalEdit: WorkspaceEdit(
              edits: <WorkspaceEditOperation>[
                _textEdit(
                  '',
                  Range(1, 2, 1, 2),
                  r'${1:foo}$0',
                  insertAsSnippet: true,
                ),
              ],
            ),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      expect(controller.value, 'afoobc');
      expect(controller.selections, <Selection>[Selection(1, 2, 1, 5)]);
      final SnippetSession session = result.snippetSession!;
      expect(session.isActive, isTrue);
      expect(session.next(), isTrue);
      expect(controller.selections, <Selection>[Selection(1, 5, 1, 5)]);
    });

    test('a non-editor additionalEdit insertAsSnippet:true is expanded with asInsertText (ModelEditTask)', () async {
      final MonacoEditorController controller = _controller('abc');
      final Document other = _document('one two');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
        modelForResource: (String resource) =>
            resource == _otherResource ? other : null,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          DocumentDropEdit(
            insertText: const DocumentDropEditSnippet(r'(${1:here})'),
            title: 'Snippet insert plus model snippet edit',
            kind: const HierarchicalKind('custom.snippet'),
            additionalEdit: WorkspaceEdit(
              edits: <WorkspaceEditOperation>[
                _textEdit(
                  _otherResource,
                  Range(1, 1, 1, 4),
                  r'${1:other}$0',
                  insertAsSnippet: true,
                ),
              ],
            ),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      expect(controller.value, 'a(here)bc');
      // `ModelEditTask.apply` -> `_transformSnippetStringToInsertText`:
      // `SnippetParser.asInsertText('${1:other}$0')` == 'other'.
      expect(other.getValue(), 'other two');
      // The editor group ran through the snippet session.
      final SnippetSession session = result.snippetSession!;
      expect(session.isActive, isTrue);
      expect(controller.selections, <Selection>[Selection(1, 3, 1, 7)]);
    });

    test('additionalEdit keepWhitespace:true disables indentation adjustment in snippet mode', () async {
      // `SnippetSession.adjustWhitespace(model, range.getStartPosition(),
      // keepWhitespace !== undefined ? !keepWhitespace : adjustWhitespace,
      // snippet, newSet(newNodes))` (`snippetSession.ts:639`): with
      // `keepWhitespace: true` the indentation flag is false, only line endings
      // are normalized.
      final MonacoEditorController controller = _controller(
        '    xyz',
        caretAfterFirst: false,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 5)),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          DocumentDropEdit(
            insertText: '',
            title: 'Keep whitespace',
            kind: const HierarchicalKind('custom.whitespace'),
            additionalEdit: WorkspaceEdit(
              edits: <WorkspaceEditOperation>[
                _textEdit(
                  '',
                  Range(1, 5, 1, 5),
                  'a\nb',
                  insertAsSnippet: true,
                  keepWhitespace: true,
                ),
              ],
            ),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 5),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      // `b` is inserted without the line's leading whitespace.
      expect(controller.value, '    a\nbxyz');
      // No placeholders: caret at the end of the inserted text (line 2, col 2).
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(2, 2)),
      );
    });

    test('additionalEdit keepWhitespace:false (or null) adjusts indentation in snippet mode', () async {
      // Control for the previous test: `keepWhitespace: false` is
      // `!false == true`, the same as the default `adjustWhitespace: true`.
      final MonacoEditorController controller = _controller(
        '    xyz',
        caretAfterFirst: false,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 5)),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          DocumentDropEdit(
            insertText: '',
            title: 'Adjust whitespace',
            kind: const HierarchicalKind('custom.whitespace'),
            additionalEdit: WorkspaceEdit(
              edits: <WorkspaceEditOperation>[
                _textEdit(
                  '',
                  Range(1, 5, 1, 5),
                  'a\nb',
                  insertAsSnippet: true,
                  keepWhitespace: false,
                ),
              ],
            ),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 5),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      // `b` gets the insertion line's four leading spaces prepended.
      expect(controller.value, '    a\n    bxyz');
      // Line 2 starts at offset 6; the inserted text ends after `    b`
      // (offset 11) -> line 2, column 6.
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(2, 6)),
      );
    });

    test('plain multi-line insertText is whitespace-adjusted through the snippet session (edit.ts:29)', () async {
      // A plain string is escaped + `$0` and `insertAsSnippet: true`, so it
      // goes through the same snippet session and its `adjustWhitespace`
      // (default `adjustWhitespace: true`).
      final MonacoEditorController controller = _controller(
        '    xyz',
        caretAfterFirst: false,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 5)),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: 'a\nb',
            title: 'Plain multiline insert',
            kind: HierarchicalKind('custom.plain'),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 5),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      expect(controller.value, '    a\n    bxyz');
      // Caret at the appended `$0`: after `    b` on line 2 (offset 11).
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(2, 6)),
      );
      expect(result.snippetSession!.activeStopIndex, 0);
    });
  });

  group('selector paths carrying snippet edits', () {
    test(
      'automatic paste applies a {snippet} paste edit and exposes its session',
      () async {
        final MonacoEditorController controller = _controller('abcd');
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
          Selection.collapsed(const Position(1, 3)),
        ]);
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        drop.registerPasteProvider(
          _StaticPasteProvider(<DocumentPasteEdit>[
            const DocumentPasteEdit(
              insertText: DocumentDropEditSnippet(r'${1:item}$0'),
              title: 'Paste snippet',
              kind: HierarchicalKind('custom.snippet'),
            ),
          ]),
        );

        final DropOrPasteEditResult result = await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        // Each target range gets the snippet; old `ab` stays as the gap.
        expect(result.applied, isTrue);
        expect(controller.value, 'itemabitemcd');
        expect(controller.selections, <Selection>[
          Selection(1, 1, 1, 5),
          Selection(1, 7, 1, 11),
        ]);
        final SnippetSession session = result.snippetSession!;
        expect(session.isActive, isTrue);
        expect(drop.activeSnippetSession, same(session));
        expect(session.activeStopIndex, 1);
        expect(session.activePlaceholderCount, 2);

        expect(session.next(), isTrue);
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(1, 5)),
          Selection.collapsed(const Position(1, 11)),
        ]);
        expect(session.isAtLastPlaceholder, isTrue);
      },
    );

    test('post-edit selector re-pick undoes the applied snippet edit and starts the picked one', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: DocumentDropEditSnippet(r'${1:first}'),
            title: 'Insert snippet',
            kind: HierarchicalKind('custom.snippet'),
          ),
          const DocumentDropEdit(
            insertText: 'TWO',
            title: 'Insert plain',
            kind: HierarchicalKind('custom.plain'),
          ),
        ]),
      );

      final DropOrPasteEditResult result = await drop.dropAt(
        controller: controller,
        position: const Position(1, 2),
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isTrue);
      expect(result.selectorShown, isTrue);
      expect(result.edit?.title, 'Insert snippet');
      expect(controller.value, 'afirstbc');
      expect(controller.selections, <Selection>[Selection(1, 2, 1, 7)]);
      // The chooser preview shows a snippet's insertable text, not its raw
      // template (`_editPreview` -> `insertTextPreview`).
      expect(drop.selector?.items[0].preview, 'first');
      expect(drop.selector?.items[1].preview, 'TWO');
      final SnippetSession firstSession = result.snippetSession!;
      expect(firstSession.isActive, isTrue);
      expect(drop.activeSnippetSession, same(firstSession));

      // Pick the second edit: upstream `PostEditWidgetManager.onDidSelectEdit`
      // undoes the applied edit first, then applies the picked one.
      final bool picked = await drop.selectSelectorItem(1);
      expect(picked, isTrue);
      expect(controller.value, 'aTWObc');
      // The old snippet session does not survive the undo.
      expect(firstSession.isActive, isFalse);
      final SnippetSession? secondSession = drop.activeSnippetSession;
      expect(secondSession, isNotNull);
      expect(secondSession, isNot(same(firstSession)));
      expect(secondSession!.isActive, isTrue);
      expect(secondSession.activeStopIndex, 0);
      expect(secondSession.activePlaceholderCount, 1);
      // Plain `TWO` is escaped + `$0`: caret after the inserted text.
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 5)),
      );

      // Re-picking the snippet edit again replaces the plain edit.
      final bool pickedBack = await drop.selectSelectorItem(0);
      expect(pickedBack, isTrue);
      expect(controller.value, 'afirstbc');
      expect(drop.activeSnippetSession!.isActive, isTrue);
      expect(controller.selections, <Selection>[Selection(1, 2, 1, 7)]);

      // One undo after the re-pick restores the pre-drop document.
      expect(controller.executeCommand('undo'), isTrue);
      expect(controller.value, 'abc');
    });

    test('pasteAs pre-apply picker applies the picked snippet edit and exposes its session', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerPasteProvider(
        _StaticPasteProvider(<DocumentPasteEdit>[
          const DocumentPasteEdit(
            insertText: 'PLAIN',
            title: 'Paste plain',
            kind: HierarchicalKind('custom.plain'),
          ),
          const DocumentPasteEdit(
            insertText: DocumentDropEditSnippet(r'${1:pasted}$0'),
            title: 'Paste snippet',
            kind: HierarchicalKind('custom.snippet'),
          ),
        ]),
      );

      // `pasteAs` without a preference and with several edits shows the picker
      // before applying anything.
      final DropOrPasteEditResult picker = await drop.pasteAs(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );
      expect(picker.applied, isFalse);
      expect(picker.reason, 'selector');
      expect(picker.selectorShown, isTrue);
      expect(picker.snippetSession, isNull);
      expect(controller.value, 'abc');

      expect(await drop.selectSelectorItem(1), isTrue);
      expect(controller.value, 'apastedbc');
      expect(controller.selections, <Selection>[Selection(1, 2, 1, 8)]);
      final SnippetSession? session = drop.activeSnippetSession;
      expect(session, isNotNull);
      expect(session!.isActive, isTrue);
      expect(session.activeStopIndex, 1);

      expect(session.next(), isTrue);
      expect(controller.selections, <Selection>[Selection(1, 8, 1, 8)]);
      expect(session.isAtLastPlaceholder, isTrue);

      // The explicit paste-as picker closes after applying.
      expect(drop.selector, isNull);
    });
  });
}
