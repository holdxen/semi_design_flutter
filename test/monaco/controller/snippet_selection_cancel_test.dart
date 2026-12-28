// Upstream-derived tests for selection-driven snippet cancellation
// (`SnippetController2._updateState` from `onDidChangeCursorSelection`), the
// undo-back-to-the-before-state `_modelVersionId` check and the model guard
// (wave166).
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//
//   * `contrib/snippet/browser/snippetController2.ts:225-227` `_doInsert`
//     listeners: `onDidChangeModelContent(e => e.isFlush && this.cancel())`,
//     `onDidChangeModel(() => this.cancel())` and
//     `onDidChangeCursorSelection(() => this._updateState())`;
//   * `contrib/snippet/browser/snippetController2.ts:140-142`:
//     `this._snippetListener.clear()` — listeners are cleared while the
//     insertion is in flight so the insertion edits do not cancel the session;
//     `:223` re-runs `_updateState()` after the insertion;
//   * `contrib/snippet/browser/snippetController2.ts:230-261` `_updateState`:
//     `!this._session || !this._editor.hasModel()` returns (`:231-234`);
//     `this._modelVersionId === getAlternativeVersionId()` cancels — undo back
//     to the "before" state (`:236-240`); `!this._session.hasPlaceholder`
//     cancels plain-text snippets (`:242-246`);
//     `isAtLastPlaceholder || !isSelectionWithinPlaceholders()` calls
//     `pushStackElement()` then cancels (`:248-251`);
//   * `contrib/snippet/browser/snippetController2.ts:72,153-155`:
//     `_modelVersionId = getModel().getAlternativeVersionId()` when a fresh
//     session starts; `:306-308` `cancel()` resets `_modelVersionId = -1`;
//   * `contrib/snippet/browser/snippetController2.test.ts:121-155` upstream
//     cases "insert, insert -> cursor moves out (left/right)", "(up/down)",
//     "insert, insert -> cursors collapse" and `:157-163` "insert, insert plain
//     text -> no snippet mode"; `:770-782` undo restores the original selection;
//   * `contrib/snippet/browser/snippetSession.ts:812-884`
//     `isSelectionWithinPlaceholders`; `:215-217` `isAtLastPlaceholder`.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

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

void main() {
  group('selection-driven _updateState (onDidChangeCursorSelection)', () {
    test('moving the cursor out of a placeholder cancels the session at the '
        'selection change, with no key event in between', () {
      // Upstream `snippetController2.test.ts:121-131` "insert, insert ->
      // cursor moves out (left/right)": `editor.setSelections` outside the
      // placeholders turns `InSnippetMode` false through `_updateState`
      // (`snippetController2.ts:227,248-251`).
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);

      final SnippetSession session = controller.insertSnippet(
        r'foo${1:bar}foo$0',
      );
      expect(controller.value, 'foobarfoo');
      expect(controller.selections, <Selection>[Selection(1, 4, 1, 7)]);
      expect(session.modeState.inSnippetMode, isTrue);
      expect(controller.activeSnippetSession, same(session));

      // A programmatic selection outside the placeholder is the port's
      // `editor.setSelections([...])`; upstream's `_updateState` cancel runs
      // immediately from the cursor-selection event.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 10)),
      ]);
      expect(session.modeState.inSnippetMode, isFalse);
      expect(session.isActive, isFalse);
      expect(controller.activeSnippetSession, isNull);
    });

    test('moving the cursor with an arrow key command out of the placeholder '
        'cancels at the key command', () {
      // Upstream `snippetController2.test.ts:121-131`: the upstream test's
      // "cursor moves out (left/right)" is an editor command (`cursorRight`)
      // that changes the selection; `_updateState` cancels the session.
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);

      final SnippetSession session = controller.insertSnippet(
        r'foo${1:bar}foo$0',
      );
      expect(session.modeState.inSnippetMode, isTrue);

      // Caret at the end of the placeholder's selection `bar`.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 7)),
      ]);
      expect(session.modeState.inSnippetMode, isTrue);

      expect(controller.executeCommand('cursorRight'), isTrue);
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 8)),
      );
      expect(session.modeState.inSnippetMode, isFalse);
      expect(session.isActive, isFalse);
      expect(controller.activeSnippetSession, isNull);
    });

    test('collapsing a multi-cursor placeholder selection cancels the session '
        '(upstream "insert, insert -> cursors collapse")', () {
      // Upstream `snippetController2.test.ts:145-155`: after inserting
      // `foo${1:bar}foo$0` at two cursors, `editor.setSelections([one])`
      // leaves the two placeholder occurrences with one selection, so
      // `isSelectionWithinPlaceholders` is false and `_updateState` cancels.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'one\ntwo',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
        Selection.collapsed(const Position(2, 1)),
      ]);

      final SnippetSession session = controller.insertSnippet(
        r'foo${1:bar}foo$0',
      );
      expect(controller.selections, <Selection>[
        Selection(1, 4, 1, 7),
        Selection(2, 4, 2, 7),
      ]);
      expect(session.modeState.inSnippetMode, isTrue);

      controller.setSelections(<Selection>[Selection(1, 4, 1, 7)]);
      expect(session.modeState.inSnippetMode, isFalse);
      expect(session.isActive, isFalse);
      expect(controller.activeSnippetSession, isNull);
    });

    test('selection re-entering the placeholder after the cancel stays '
        'cancelled', () {
      // Upstream `snippetController2.ts:296-315` `cancel()` disposes the
      // session and clears `_session`: a later selection back inside the
      // placeholder cannot re-enter snippet mode.
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);

      final SnippetSession session = controller.insertSnippet(
        r'foo${1:bar}foo$0',
      );
      expect(session.modeState.inSnippetMode, isTrue);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 10)),
      ]);
      expect(session.modeState.inSnippetMode, isFalse);

      // Back inside the placeholder range (columns 4-7).
      controller.setSelections(<Selection>[Selection(1, 4, 1, 7)]);
      expect(session.modeState.inSnippetMode, isFalse);
      expect(session.isActive, isFalse);
      expect(controller.activeSnippetSession, isNull);
    });

    test(
      'a selection change that stays inside the active placeholder keeps the '
      'session in snippet mode',
      () {
        // Upstream `snippetController2.ts:253-258`: `_updateState` keeps the
        // context keys while the selection is within the placeholders and the
        // final tab stop is not active. A collapsed caret inside `bar` passes
        // `isSelectionWithinPlaceholders` (`snippetSession.ts:812-884`).
        final MonacoEditorController controller = MonacoEditorController(
          text: '',
        );
        addTearDown(controller.dispose);

        final SnippetSession session = controller.insertSnippet(
          r'foo${1:bar}foo$0',
        );
        expect(session.modeState.inSnippetMode, isTrue);

        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 5)),
        ]);
        expect(session.modeState.inSnippetMode, isTrue);
        expect(controller.activeSnippetSession, same(session));
        expect(session.isSelectionWithinPlaceholders(), isTrue);
      },
    );

    test('an external selection change during an in-flight insertSnippet does '
        'not cancel the new session', () {
      // Upstream `snippetController2.ts:140-142`: `_doInsert` clears
      // `_snippetListener` while inserting so the insertion's own
      // content/selection events do not run `_updateState` against a
      // half-built session; the state is evaluated at `:223` at the end.
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);

      // A merge call runs edits and selections inside `insertSnippet`; the
      // session survives its own in-flight selection updates.
      final SnippetSession first = controller.insertSnippet(r'(${1:x})');
      expect(first.modeState.inSnippetMode, isTrue);
      final SnippetSession merged = controller.insertSnippet(r'${1:y}-${1}');
      expect(merged, same(first));
      expect(controller.value, '(y-y)');
      expect(merged.modeState.inSnippetMode, isTrue);
      expect(merged.activeStopIndex, 1);
      expect(controller.activeSnippetSession, same(merged));
    });

    test(
      'moving to the next placeholder via the tab command keeps the session; '
      'reaching the final placeholder cancels it',
      () {
        // Upstream `snippetController2.test.ts:103-119` "insert, insert -> tab,
        // tab, done": `next()` moves the selection into the next placeholder
        // and the selection listener re-runs `_updateState`, which stays in
        // mode until the final tab stop cancels (`snippetController2.ts:248-251`).
        final MonacoEditorController controller = MonacoEditorController(
          text: '',
        );
        addTearDown(controller.dispose);

        final SnippetSession session = controller.insertSnippet(
          r'${1:one}${2:two}$0',
        );
        expect(controller.value, 'onetwo');
        expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);
        expect(session.modeState.inSnippetMode, isTrue);

        // Tab -> second placeholder: `next()` moves the selection, the
        // listener re-evaluates and the session stays in snippet mode.
        expect(controller.executeCommand('tab'), isTrue);
        expect(controller.selections, <Selection>[Selection(1, 4, 1, 7)]);
        expect(session.modeState.inSnippetMode, isTrue);
        expect(controller.activeSnippetSession, same(session));

        // Tab -> the final `$0`: `_updateState` calls `pushStackElement()` and
        // cancels; the controller disposes the session.
        expect(controller.executeCommand('tab'), isTrue);
        expect(
          controller.primarySelection,
          Selection.collapsed(const Position(1, 7)),
        );
        expect(session.modeState.inSnippetMode, isFalse);
        expect(session.isActive, isFalse);
        expect(controller.activeSnippetSession, isNull);
      },
    );

    test('Shift+Tab at the first placeholder falls through to indentation and '
        'keeps the session', () {
      // Upstream `jumpToPrevSnippetPlaceholder` requires
      // `InSnippetMode && HasPrevTabstop` (`snippetController2.ts:359-368`):
      // Shift+Tab at the first placeholder is outdent. The selection change
      // from the outdent stays inside the placeholder.
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);

      final SnippetSession session = controller.insertSnippet(
        r'${1:one}${2:two}$0',
      );
      expect(session.modeState.inSnippetMode, isTrue);
      expect(session.modeState.hasPrevTabstop, isFalse);

      expect(controller.executeCommand('outdent'), isTrue);
      expect(session.modeState.inSnippetMode, isTrue);
      expect(controller.activeSnippetSession, same(session));
    });
  });

  group('_modelVersionId undo-back-to-before check', () {
    test('undo back to the before-insertion state cancels snippet mode', () {
      // Upstream `snippetController2.ts:72,153-155,236-240`: a fresh session
      // records `_modelVersionId = getModel().getAlternativeVersionId()`;
      // `_updateState` cancels when the model's alternative version id
      // returns to it ("undo until the 'before' state happened").
      final MonacoEditorController controller = MonacoEditorController(
        text: 'hello',
      );
      addTearDown(controller.dispose);

      final SnippetSession session = controller.insertSnippet(
        r'foo${1:bar}foo$0',
      );
      expect(controller.value, 'foobarfoohello');
      expect(session.modeState.inSnippetMode, isTrue);

      expect(controller.executeCommand('undo'), isTrue);
      expect(controller.value, 'hello');
      expect(session.modeState.inSnippetMode, isFalse);
      expect(session.isActive, isFalse);
      expect(controller.activeSnippetSession, isNull);
    });

    test('typing inside the placeholder keeps the session; undo back to before '
        'the insertion cancels it', () {
      // Upstream `snippetController2.ts:236-240`: the before-state check is
      // on the *alternative* version id, so edits in between move it off the
      // recorded id, and an undo that returns to the insertion's before state
      // cancels. This mirrors upstream `undo restores original selection
      // after apply` (`snippetController2.test.ts:770-782`) for a session.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'hello',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 6)),
      ]);

      final SnippetSession session = controller.insertSnippet(r'${1:bar}$0');
      expect(controller.value, 'hellobar');
      expect(session.modeState.inSnippetMode, isTrue);

      // Typing inside the placeholder: the content/selection change keeps
      // the session in snippet mode (the selection is still within `bar`).
      expect(
        controller.applyTextInput(
          'helloxyzbar',
          selectionAnchorOffset: 9,
          selectionExtentOffset: 9,
        ),
        isTrue,
      );
      expect(controller.value, 'helloxyzbar');
      expect(session.modeState.inSnippetMode, isTrue);

      // Two undo steps: the typing edit, then the snippet insertion. The
      // second undo restores the insertion's before state (alternative
      // version id), so `_updateState` cancels the session.
      expect(controller.executeCommand('undo'), isTrue);
      expect(controller.value, 'hellobar');
      expect(session.modeState.inSnippetMode, isTrue);
      expect(controller.executeCommand('undo'), isTrue);
      expect(controller.value, 'hello');
      expect(session.modeState.inSnippetMode, isFalse);
      expect(session.isActive, isFalse);
      expect(controller.activeSnippetSession, isNull);
    });

    test('redo after the undo-back-to-before cancel does not re-enter snippet '
        'mode', () {
      // Upstream `cancel()` (`snippetController2.ts:296-315`) disposes the
      // session and resets `_modelVersionId = -1`; a later redo to the
      // populated state has no session to re-evaluate.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'hello',
      );
      addTearDown(controller.dispose);

      final SnippetSession session = controller.insertSnippet(
        r'foo${1:bar}foo$0',
      );
      expect(session.modeState.inSnippetMode, isTrue);
      expect(controller.executeCommand('undo'), isTrue);
      expect(session.modeState.inSnippetMode, isFalse);

      expect(controller.executeCommand('redo'), isTrue);
      expect(controller.value, 'foobarfoohello');
      expect(session.modeState.inSnippetMode, isFalse);
      expect(controller.activeSnippetSession, isNull);
    });
  });

  group('plain-text snippets and the model guard', () {
    test(
      'a plain-text insertSnippet never enters snippet mode and leaves no '
      'session (upstream "insert, insert plain text -> no snippet mode")',
      () {
        // Upstream `snippetController2.test.ts:157-163` and
        // `snippetController2.ts:242-246`: `_updateState` cancels a session
        // without placeholders.
        final MonacoEditorController controller = MonacoEditorController(
          text: '',
        );
        addTearDown(controller.dispose);

        final SnippetSession plain = controller.insertSnippet('foobar');
        expect(controller.value, 'foobar');
        expect(plain.modeState.inSnippetMode, isFalse);
        expect(plain.isActive, isFalse);
        expect(controller.activeSnippetSession, isNull);

        // A selection change afterwards has no session to update (the
        // `!this._session` early return of `_updateState`,
        // `snippetController2.ts:231-234`).
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
        ]);
        expect(plain.modeState.inSnippetMode, isFalse);
        expect(controller.activeSnippetSession, isNull);
      },
    );

    test(
      'the controller always has a model; a selection outside any placeholder '
      'after insertSnippet is cancelled through the pending-state update',
      () {
        // Upstream `snippetController2.ts:231-234` guards `_updateState` with
        // `!this._session || !this._editor.hasModel()`. The port controller is
        // created over a [Document] (`MonacoEditorController` always has a
        // `model`), so the guard is the null-session early return; this test
        // exercises a selection outside the single placeholder after the
        // insertion and then a second `insertSnippet` that starts a new
        // session instead of merging.
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abcdef',
        );
        addTearDown(controller.dispose);

        final SnippetSession first = controller.insertSnippet(r'(${1:x})$0');
        expect(controller.value, '(x)abcdef');
        expect(first.modeState.inSnippetMode, isTrue);

        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 10)),
        ]);
        expect(first.modeState.inSnippetMode, isFalse);
        expect(controller.activeSnippetSession, isNull);

        final SnippetSession second = controller.insertSnippet(r'${1:n}$0');
        expect(second, isNot(same(first)));
        expect(controller.value, '(x)abcdefn');
        expect(second.modeState.inSnippetMode, isTrue);
        expect(controller.activeSnippetSession, same(second));
      },
    );

    test('switching the model cancels the active snippet session '
        '(onDidChangeModel -> cancel)', () {
      // Upstream `snippetController2.ts:226`: `onDidChangeModel(() =>
      // this.cancel())`.
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);

      final SnippetSession session = controller.insertSnippet(r'${1:one}$0');
      expect(session.modeState.inSnippetMode, isTrue);

      final Document next = Document.create('other');
      addTearDown(next.dispose);
      controller.setModel(next);
      expect(session.modeState.inSnippetMode, isFalse);
      expect(session.isActive, isFalse);
      expect(controller.activeSnippetSession, isNull);
    });
  });

  group('drop/paste session (DropIntoEditorController)', () {
    test('a drop edit snippet session is cancelled by the drop controller on a '
        'selection change outside its placeholder', () async {
      // Upstream `SnippetController2.apply(ISnippetEdit[])` goes through the
      // same `_doInsert` (`snippetController2.ts:100-118,140-160`): the
      // session listens to `onDidChangeCursorSelection`, and records
      // `_modelVersionId` so an undo back to the before state cancels
      // (`:236-240`). The port's drop/paste controller owns this session and
      // `SemiCodeEditor._onControllerChanged` calls
      // `DropIntoEditorController.handleControllerChange` for it.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: DocumentDropEditSnippet(r'${1:xy}$0'),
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
      expect(controller.value, 'axybc');
      final SnippetSession session = drop.activeSnippetSession!;
      expect(session.modeState.inSnippetMode, isTrue);
      expect(session.isSelectionWithinPlaceholders(), isTrue);

      // A selection change outside the placeholder: the widget forwards it
      // to `handleControllerChange`, which re-runs `_updateState`'s cancel
      // condition (`snippetController2.ts:248-251`) and disposes the session.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 6)),
      ]);
      drop.handleControllerChange(
        const MonacoEditorChange(selection: true),
        controller.model,
      );
      expect(drop.activeSnippetSession, isNull);
      expect(session.modeState.inSnippetMode, isFalse);
      expect(session.isActive, isFalse);
    });

    test('a drop edit snippet session is cancelled when undo returns to its '
        'before state (drop controller _modelVersionId)', () async {
      // Upstream `snippetController2.ts:153-155,236-240`: the fresh session
      // records the model's alternative version id; undo back to that id
      // cancels. The drop/paste controller records the before-edit id and
      // `handleControllerChange` compares it.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);
      drop.registerDropProvider(
        _StaticDropProvider(<DocumentDropEdit>[
          const DocumentDropEdit(
            insertText: DocumentDropEditSnippet(r'${1:xy}$0'),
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
      expect(controller.value, 'axybc');
      final SnippetSession session = drop.activeSnippetSession!;
      expect(session.modeState.inSnippetMode, isTrue);

      expect(controller.executeCommand('undo'), isTrue);
      expect(controller.value, 'abc');
      drop.handleControllerChange(
        const MonacoEditorChange(content: true, selection: true),
        controller.model,
      );
      expect(drop.activeSnippetSession, isNull);
      expect(session.modeState.inSnippetMode, isFalse);
      expect(session.isActive, isFalse);
    });

    testWidgets(
      'a mounted editor forwards a selection change outside the placeholder '
      'to the drop/paste session (widget hook)',
      (WidgetTester tester) async {
        // Upstream `snippetController2.ts:227,230-261`: the editor's
        // `onDidChangeCursorSelection` runs `_updateState`, which cancels on
        // `!isSelectionWithinPlaceholders()`. The port's widget owns no
        // drop/paste session, so `SemiCodeEditor._onControllerChanged` calls
        // `DropIntoEditorController.handleControllerChange` for it.
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abc',
        );
        addTearDown(controller.dispose);
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        drop.registerDropProvider(
          _StaticDropProvider(<DocumentDropEdit>[
            const DocumentDropEdit(
              insertText: DocumentDropEditSnippet(r'${1:xy}$0'),
              title: 'Drop snippet',
              kind: HierarchicalKind('custom.snippet'),
            ),
          ]),
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 520,
                  height: 260,
                  child: SemiCodeEditor(
                    controller: controller,
                    dropIntoEditor: drop,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await tester.pump();

        final DropOrPasteEditResult result = await drop.dropAt(
          controller: controller,
          position: const Position(1, 2),
          dataTransfer: EditorDataTransfer.text('payload'),
        );
        await tester.pump();
        expect(result.applied, isTrue);
        final SnippetSession session = drop.activeSnippetSession!;
        expect(session.modeState.inSnippetMode, isTrue);

        // Move the caret outside the placeholder: the controller emits a
        // selection change, the widget listener runs `_updateState`'s cancel
        // condition and disposes the session.
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 6)),
        ]);
        await tester.pump();
        expect(drop.activeSnippetSession, isNull);
        expect(session.modeState.inSnippetMode, isFalse);
        expect(session.isActive, isFalse);
      },
    );
  });
}
