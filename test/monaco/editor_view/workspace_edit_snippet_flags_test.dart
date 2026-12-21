// Upstream-derived tests for the `insertAsSnippet` / `keepWhitespace` flags on
// workspace text edits (MON-F-17), i.e. the port's counterpart of
// `ISingleSnippetEditOperation` handling in
// `src/vs/workbench/contrib/bulkEdit/browser/bulkTextEdits.ts`:
//
//   * `ModelEditTask.addEdit` (`:70-86`) copies `textEdit.insertAsSnippet` and
//     `textEdit.keepWhitespace` onto the edit operation;
//   * `ModelEditTask.apply` (`:96-107`) sorts the operations by
//     `Range.compareRangesUsingStarts` and pushes them as one edit set;
//     `_transformSnippetStringToInsertText` (`:110-121`) replaces an
//     `insertAsSnippet` text with `SnippetParser.asInsertText(text)` (an empty
//     text is left as-is);
//   * `EditorEditTask.apply` (`:141-176`):
//       - when the editor has a snippet controller and `this._edits.some(edit
//         => edit.insertAsSnippet)` it builds `ISnippetEdit[]`
//         (`snippetSession.ts:419-423`) for *all* edits of the resource:
//         `template: edit.insertAsSnippet ? edit.text :
//         SnippetParser.escape(edit.text)`, `keepWhitespace: edit.keepWhitespace`;
//       - otherwise (no snippet edit, or no snippet controller) the operations
//         go through `_transformSnippetStringToInsertText` and are sorted;
//   * `ISnippetEdit` / `createEditsAndSnippetsFromEdits`
//     (`snippetSession.ts:419-423, 605-680`): `keepWhitespace` is
//     `adjustIndentation = keepWhitespace !== undefined ? !keepWhitespace :
//     adjustWhitespace` (`:639`); the edits are sorted by range
//     (`Range.compareRangesUsingStarts`) before fragments are parsed into one
//     `TextmateSnippet`, and placeholders of equal index form one group across
//     all edits (`groupBy(placeholders, Placeholder.compareByIndex)`).
//
// The port's `WorkspaceEditApplier` exposes the `SnippetController2.get(editor)`
// branch as `applySnippetEditsToEditor` and the `editor.executeEdits` branch as
// `applyToEditor`; `SnippetSession.applyEdits` is the edits-template insertion.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart'
    show MonacoEditorOptions;
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/snippet.dart'
    show SnippetParser;
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/language/workspace_edit.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const String _otherResource = 'file:///other.dart';

Document _document(String text) {
  final Document document = Document.create(text);
  addTearDown(document.dispose);
  return document;
}

MonacoEditorController _controller(String text) {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  addTearDown(controller.dispose);
  return controller;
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

void main() {
  group('WorkspaceEditApplier snippet flags (bulkTextEdits.ts)', () {
    test('an editor group with an insertAsSnippet edit becomes ISnippetEdits: raw templates, escaped plain edits, keepWhitespace (EditorEditTask.apply :148-164)', () async {
      final Document editor = _document('abcd');
      final List<SnippetEdit> received = <SnippetEdit>[];
      bool applyToEditorCalled = false;
      final WorkspaceEdit edit = WorkspaceEdit(
        edits: <WorkspaceEditOperation>[
          _textEdit(
            '',
            Range(1, 1, 1, 2),
            r'${1:one}',
            insertAsSnippet: true,
            keepWhitespace: true,
          ),
          // Not a snippet edit: it has neither flag, so its template is
          // `SnippetParser.escape(text)` (`$` stays literal).
          _textEdit('', Range(1, 3, 1, 4), r'$2'),
          _textEdit('', Range(1, 2, 1, 2), 'mid'),
        ],
      );
      final WorkspaceEditApplier applier = WorkspaceEditApplier();

      final BulkEditResult result = await applier.apply(
        edit,
        editorModel: editor,
        applyToEditor: (List<MonacoTextEdit> edits) {
          applyToEditorCalled = true;
        },
        applySnippetEditsToEditor: (List<SnippetEdit> edits) {
          received.addAll(edits);
        },
      );

      expect(result.isApplied, isTrue);
      expect(applyToEditorCalled, isFalse);
      // The callback owns applying the edits; the model is untouched here.
      expect(editor.getValue(), 'abcd');
      expect(received.length, 3);
      // `EditorEditTask.apply` iterates `this._edits` in group order
      // (`this._edits.some(...)` / `for (const edit of this._edits)`);
      // `createEditsAndSnippetsFromEdits` sorts by range later.
      expect(received[0].range, Range(1, 1, 1, 2));
      expect(received[0].template, r'${1:one}');
      expect(received[0].keepWhitespace, isTrue);
      expect(received[1].range, Range(1, 3, 1, 4));
      expect(received[1].template, r'\$2');
      expect(received[1].keepWhitespace, isNull);
      expect(received[2].range, Range(1, 2, 1, 2));
      expect(received[2].template, 'mid');
      expect(received[2].keepWhitespace, isNull);
      expect(SnippetParser.escape(r'$2'), r'\$2');
    });

    test('without a snippet callback the editor group expands snippet templates with asInsertText and sorts (EditorEditTask non-snippet branch :166-171)', () async {
      final Document editor = _document('abcd');
      final List<MonacoTextEdit> received = <MonacoTextEdit>[];
      final WorkspaceEdit edit = WorkspaceEdit(
        edits: <WorkspaceEditOperation>[
          _textEdit(
            '',
            Range(1, 1, 1, 2),
            r'${1:one}',
            insertAsSnippet: true,
            keepWhitespace: true,
          ),
          _textEdit('', Range(1, 3, 1, 4), r'$2'),
          _textEdit('', Range(1, 2, 1, 2), 'mid'),
        ],
      );
      final WorkspaceEditApplier applier = WorkspaceEditApplier();

      final BulkEditResult result = await applier.apply(
        edit,
        editorModel: editor,
        applyToEditor: (List<MonacoTextEdit> edits) {
          received.addAll(edits);
        },
      );

      expect(result.isApplied, isTrue);
      // Sorted by range start: (1,1) then (1,2) then (1,3).
      expect(received.length, 3);
      expect(received[0].range, Range(1, 1, 1, 2));
      // `_transformSnippetStringToInsertText`: SnippetParser.asInsertText.
      expect(received[0].newText, 'one');
      expect(SnippetParser.asInsertText(r'${1:one}'), 'one');
      expect(received[1].range, Range(1, 2, 1, 2));
      expect(received[1].newText, 'mid');
      expect(received[2].range, Range(1, 3, 1, 4));
      // A plain edit is not transformed: `$2` is ordinary text.
      expect(received[2].newText, r'$2');
    });

    test('a plain editor group does not use the snippet callback even when one is given', () async {
      final Document editor = _document('abcd');
      final List<MonacoTextEdit> received = <MonacoTextEdit>[];
      bool snippetCallbackCalled = false;
      final WorkspaceEdit edit = WorkspaceEdit(
        edits: <WorkspaceEditOperation>[_textEdit('', Range(1, 1, 1, 2), 'Z')],
      );
      final WorkspaceEditApplier applier = WorkspaceEditApplier();

      await applier.apply(
        edit,
        editorModel: editor,
        applyToEditor: (List<MonacoTextEdit> edits) {
          received.addAll(edits);
        },
        applySnippetEditsToEditor: (List<SnippetEdit> edits) {
          snippetCallbackCalled = true;
        },
      );

      // `if (snippetCtrl && this._edits.some(edit => edit.insertAsSnippet))`
      // is false without any insertAsSnippet edit.
      expect(snippetCallbackCalled, isFalse);
      expect(received.length, 1);
      expect(received.single.newText, 'Z');
    });

    test('model edits expand insertAsSnippet templates with asInsertText (ModelEditTask.apply :96-121)', () async {
      final Document other = _document('one two');
      final WorkspaceEdit edit = WorkspaceEdit(
        edits: <WorkspaceEditOperation>[
          _textEdit(
            _otherResource,
            Range(1, 1, 1, 4),
            r'${1:other}$0',
            insertAsSnippet: true,
            // `keepWhitespace` has no meaning for ModelEditTask: it never
            // enters snippet mode and never adjusts whitespace.
            keepWhitespace: true,
          ),
          _textEdit(_otherResource, Range(1, 5, 1, 8), 'TWO'),
        ],
      );
      final WorkspaceEditApplier applier = WorkspaceEditApplier(
        modelForResource: (String resource) =>
            resource == _otherResource ? other : null,
      );

      final BulkEditResult result = await applier.apply(edit);

      expect(result.isApplied, isTrue);
      expect(other.getValue(), 'other TWO');
      // `SnippetParser.asInsertText(r'${1:other}$0')` == 'other'.
      expect(SnippetParser.asInsertText(r'${1:other}$0'), 'other');
    });

    test('a model edit group still sorts plain edits by range and leaves insertAsSnippet empty text alone', () async {
      final Document other = _document('abcd');
      final WorkspaceEdit edit = WorkspaceEdit(
        edits: <WorkspaceEditOperation>[
          _textEdit(_otherResource, Range(1, 3, 1, 4), 'C'),
          _textEdit(
            _otherResource,
            Range(1, 2, 1, 2),
            '',
            insertAsSnippet: true,
          ),
          _textEdit(_otherResource, Range(1, 1, 1, 2), 'A'),
        ],
      );
      final WorkspaceEditApplier applier = WorkspaceEditApplier(
        modelForResource: (String resource) =>
            resource == _otherResource ? other : null,
      );

      await applier.apply(edit);

      // Sorted: `A` (old 0..1), the empty snippet edit at old offset 1
      // (dropped as a no-op: empty range + empty text), `C` (old 2..3).
      // `a` -> A, untouched `b`, `c` -> C, d stays: `AbCd`.
      expect(other.getValue(), 'AbCd');
    });
  });

  group(
    'SnippetSession.applyEdits (createEditsAndSnippetsFromEdits :605-680)',
    () {
      test('sorts the edits by range, merges placeholders across ranges and selects the first group', () {
        final MonacoEditorController controller = _controller('abcd');
        // Passed out of range order: upstream sorts by range start.
        final SnippetSession? session = SnippetSession.applyEdits(
          controller,
          <SnippetEdit>[
            SnippetEdit(range: Range(1, 4, 1, 4), template: r'${2:B}$0'),
            SnippetEdit(range: Range(1, 2, 1, 2), template: r'${1:A}$0'),
          ],
        );

        expect(session, isNotNull);
        // Insert `A` at old offset 1 and `B` at old offset 3; old `bc` stays
        // as the gap between the two fragments.
        expect(controller.value, 'aAbcBd');
        expect(controller.selections, <Selection>[Selection(1, 2, 1, 3)]);
        expect(session!.activeStopIndex, 1);
        expect(session.activePlaceholderCount, 1);

        expect(session.next(), isTrue);
        expect(session.activeStopIndex, 2);
        expect(controller.selections, <Selection>[Selection(1, 5, 1, 6)]);

        expect(session.next(), isTrue);
        expect(session.activeStopIndex, 0);
        expect(session.activePlaceholderCount, 2);
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(1, 3)),
          Selection.collapsed(const Position(1, 6)),
        ]);
        expect(session.isAtLastPlaceholder, isTrue);
      });

      test('a repeated placeholder index in another edit is backfilled from the first default (snippetParser.ts:676-730)', () {
        final MonacoEditorController controller = _controller('abcd');
        final SnippetSession? session = SnippetSession.applyEdits(
          controller,
          <SnippetEdit>[
            SnippetEdit(range: Range(1, 4, 1, 4), template: r'${1:B}$0'),
            SnippetEdit(range: Range(1, 2, 1, 2), template: r'${1:A}$0'),
          ],
        );

        // Upstream `parseFragment` fills incomplete placeholders of an index
        // from the first placeholder of that index that has children
        // (`placeholderDefaultValues`), so the second `${1:B}` becomes the
        // first value `A` (#206121).
        expect(controller.value, 'aAbcAd');
        expect(controller.selections, <Selection>[
          Selection(1, 2, 1, 3),
          Selection(1, 5, 1, 6),
        ]);
        expect(session!.activeStopIndex, 1);
        expect(session.activePlaceholderCount, 2);

        expect(session.next(), isTrue);
        expect(controller.selections, <Selection>[
          Selection.collapsed(const Position(1, 3)),
          Selection.collapsed(const Position(1, 6)),
        ]);
      });

      test('applyEdits with a single edit selects the first placeholder like a normal snippet (and is one undo step)', () {
        final MonacoEditorController controller = _controller('abc');
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        final SnippetSession? session = SnippetSession.applyEdits(
          controller,
          <SnippetEdit>[
            SnippetEdit(
              range: Range(1, 2, 1, 2),
              template: r'foo${1:bar}foo$0',
            ),
          ],
        );

        expect(session, isNotNull);
        expect(controller.value, 'afoobarfoobc');
        expect(controller.selections, <Selection>[Selection(1, 5, 1, 8)]);
        expect(session!.activeStopIndex, 1);

        expect(controller.executeCommand('undo'), isTrue);
        expect(controller.value, 'abc');
      });

      test('applyEdits returns null for no edits and throws when the editor is read-only', () {
        final MonacoEditorController controller = _controller('');
        expect(
          SnippetSession.applyEdits(controller, const <SnippetEdit>[]),
          isNull,
        );

        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
        ]);
        final MonacoEditorController readOnly = MonacoEditorController(
          text: 'abc',
          options: MonacoEditorOptions(readOnly: true),
        );
        addTearDown(readOnly.dispose);
        expect(
          () => SnippetSession.applyEdits(readOnly, <SnippetEdit>[
            SnippetEdit(range: Range(1, 1, 1, 2), template: 'X'),
          ]),
          throwsStateError,
        );
        expect(readOnly.value, 'abc');
      });
    },
  );
}
