// Upstream-derived tests for MON-F-54's overtyping capturer residual (wave138).
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//
//   * `contrib/suggest/browser/suggestOvertypingCapturer.ts:10-74`
//     `OvertypingCapturer`: on `editor.onWillType` a type that will replace any
//     non-empty selection snapshots the selected text per selection
//     (`{value, multiline}`), clears `_lastOvertyped` when no selection is
//     non-empty, aborts the capture when a selection is longer than 51200
//     (`model.getValueLengthInRange(selection) > _maxSelectionLength`), skips
//     capture while locked (`suggestModel.onDidTrigger` → lock,
//     `onDidCancel` → unlock), and `getLastOvertypedInfo(idx)` returns null
//     for an out-of-range index.
//   * `contrib/snippet/browser/snippetVariables.ts:79-159`
//     `SelectionBasedVariableResolver`: `$SELECTION`/`$TM_SELECTED_TEXT` use
//     the selection value, or when the selection is empty the overtyped info
//     at the caller-supplied `selectionIdx` (`:96-106`).
//   * `contrib/snippet/browser/snippetSession.ts:554-575,636-650` composes the
//     per-selection / per-edit resolver with the batch's capturer and index.
//   * `browser/widget/codeEditor/codeEditorWidget.ts:1188-1198`: `_type` fires
//     `onWillType(text)` for keyboard input before `viewModel.type` applies
//     it — independent of `editor.inputMode == 'overtype'`.
//
// Port seams: the controller owns the capturer
// (`MonacoEditorController.snippetOvertypingCapturer`) and snapshots it at the
// start of a changed `applyTextInput` (the platform text-input seam). The
// SnippetContextVariableResolver reads it for an empty selection's
// `$SELECTION`/`$TM_SELECTED_TEXT`; tests can inject a capturer through
// `snippetVariableResolverForContext` / `snippetVariableResolverFactory`
// (`overtypingCapturer`), and a suggestion host calls
// `lock()`/`unlock()` around its session.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

SnippetVariableContext _context(
  MonacoEditorController controller,
  Selection selection, {
  int index = 0,
  int count = 1,
}) {
  return SnippetVariableContext(
    controller: controller,
    index: index,
    count: count,
    template: '',
    selection: selection,
  );
}

void main() {
  group('SnippetOvertypingCapturer (suggestOvertypingCapturer.ts)', () {
    test('onWillType snapshots a non-empty selection as value + multiline', () {
      final Document model = Document.create('foo bar\nbaz qux');
      final SnippetOvertypingCapturer capturer = SnippetOvertypingCapturer();

      // Single-line selection `foo` (anchor 1,1 active end 1,4).
      capturer.onWillType(model, <Selection>[Selection(1, 1, 1, 4)]);
      final SnippetOvertypedInfo? single = capturer.getLastOvertypedInfo(0);
      expect(single?.value, 'foo');
      expect(single?.multiline, isFalse);
      // `:80-85`: out-of-range indexes are undefined.
      expect(capturer.getLastOvertypedInfo(-1), isNull);
      expect(capturer.getLastOvertypedInfo(1), isNull);

      // A selection across lines is `multiline: true` and keeps the line break.
      capturer.onWillType(model, <Selection>[Selection(1, 5, 2, 4)]);
      final SnippetOvertypedInfo? multi = capturer.getLastOvertypedInfo(0);
      expect(multi?.value, 'bar\nbaz');
      expect(multi?.multiline, isTrue);

      // Reversed selection: `startLineNumber`/`endLineNumber` are normalized
      // like upstream `Selection.startLineNumber !== endLineNumber`.
      capturer.onWillType(model, <Selection>[Selection(2, 4, 1, 5)]);
      expect(capturer.getLastOvertypedInfo(0)?.value, 'bar\nbaz');
      expect(capturer.getLastOvertypedInfo(0)?.multiline, isTrue);
    });

    test('a type with no non-empty selection clears the last snapshot', () {
      final Document model = Document.create('foo bar');
      final SnippetOvertypingCapturer capturer = SnippetOvertypingCapturer();
      capturer.onWillType(model, <Selection>[Selection(1, 1, 1, 4)]);
      expect(capturer.hasCapturedInfo, isTrue);

      // Collapsed caret: no selection will be overtyped (`:30-37`).
      capturer.onWillType(model, <Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      expect(capturer.hasCapturedInfo, isFalse);
      expect(capturer.getLastOvertypedInfo(0), isNull);
    });

    test('locked capturer ignores will-type; unlock resumes capturing', () {
      final Document model = Document.create('foo bar');
      final SnippetOvertypingCapturer capturer = SnippetOvertypingCapturer();

      capturer.onWillType(model, <Selection>[Selection(1, 1, 1, 4)]);
      // `suggestModel.onDidTrigger` (`:70-72`).
      capturer.lock();
      expect(capturer.isLocked, isTrue);

      // While locked neither a no-selection type nor a new selection changes
      // the snapshot (`if (this._locked ...) return;`, `:21-22`).
      capturer.onWillType(model, <Selection>[
        Selection.collapsed(const Position(1, 5)),
      ]);
      expect(capturer.getLastOvertypedInfo(0)?.value, 'foo');
      capturer.onWillType(model, <Selection>[Selection(1, 5, 1, 8)]);
      expect(capturer.getLastOvertypedInfo(0)?.value, 'foo');

      // `suggestModel.onDidCancel` (`:74-76`).
      capturer.unlock();
      expect(capturer.isLocked, isFalse);
      capturer.onWillType(model, <Selection>[Selection(1, 5, 1, 8)]);
      expect(capturer.getLastOvertypedInfo(0)?.value, 'bar');
    });

    test('a selection longer than 51200 aborts the capture, leaving earlier '
        'entries', () {
      // `:15` `_maxSelectionLength = 51200`; `:45-49` is a `return` inside the
      // selection loop, so entries already recorded stay (upstream leaves the
      // partially-filled array).
      final String atLimit = 'x' * SnippetOvertypingCapturer.maxSelectionLength;
      final String overLimit =
          'x' * (SnippetOvertypingCapturer.maxSelectionLength + 1);

      final Document exact = Document.create(atLimit);
      final SnippetOvertypingCapturer capturer = SnippetOvertypingCapturer();
      capturer.onWillType(exact, <Selection>[
        Selection(1, 1, 1, atLimit.length + 1),
      ]);
      expect(capturer.getLastOvertypedInfo(0)?.value, atLimit);

      final Document tooLong = Document.create('aa $overLimit');
      capturer.onWillType(tooLong, <Selection>[
        Selection(1, 1, 1, 3),
        Selection(1, 4, 1, 4 + overLimit.length),
      ]);
      // First selection was recorded before the oversized one aborted.
      expect(capturer.getLastOvertypedInfo(0)?.value, 'aa');
      expect(capturer.getLastOvertypedInfo(1), isNull);
    });

    test(
      'captures every selection of a multi-selection will-type in order',
      () {
        final Document model = Document.create('foo x bar');
        final SnippetOvertypingCapturer capturer = SnippetOvertypingCapturer();
        capturer.onWillType(model, <Selection>[
          Selection(1, 1, 1, 4),
          Selection(1, 7, 1, 10),
        ]);
        expect(capturer.getLastOvertypedInfo(0)?.value, 'foo');
        expect(capturer.getLastOvertypedInfo(1)?.value, 'bar');
        expect(capturer.getLastOvertypedInfo(2), isNull);
      },
    );
  });

  group('controller / resolver wiring', () {
    test('a keyboard type over a selection captures it; an explicit '
        'overtypingCapturer resolves it and manual insertSnippet does not', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);

      // Platform text input replaces `foo` with `X`; the caret is at offset 1
      // (`X| bar`). Upstream: onWillType captured `foo`, then the selection is
      // empty when the snippet is inserted.
      expect(
        controller.applyTextInput(
          'X bar',
          selectionAnchorOffset: 1,
          selectionExtentOffset: 1,
        ),
        isTrue,
      );
      expect(
        controller.snippetOvertypingCapturer.getLastOvertypedInfo(0)?.value,
        'foo',
      );

      // Manual `editor.action.insertSnippet` passes no capturer upstream
      // (`snippetController2.insert` leaves `overtypingCapturer: undefined`;
      // only `suggestController.ts:451` supplies it), so the empty selection
      // stays unresolved here.
      controller.insertSnippet(r'[$TM_SELECTED_TEXT|$SELECTION]');
      expect(controller.value, 'X[|] bar');
      // Programmatic snippet insertion is not a keyboard `_type`: upstream
      // never fires `onWillType` for it, so the snapshot is neither cleared
      // nor overwritten by the inserted range.
      expect(
        controller.snippetOvertypingCapturer.getLastOvertypedInfo(0)?.value,
        'foo',
      );

      // The suggestion accept path passes the controller-owned capturer
      // explicitly (`semi_code_editor.dart` `_acceptSuggestion`) and resolves
      // the retained overtyped text.
      final SnippetVariableResolver resolver = snippetVariableResolverForContext(
        _context(controller, controller.primarySelection),
        overtypingCapturer: controller.snippetOvertypingCapturer,
      );
      expect(resolver.resolve('TM_SELECTED_TEXT'), 'foo');
      expect(resolver.resolve('SELECTION'), 'foo');
    });

    test('typing again after the selection was replaced clears the snapshot; '
        'the variable default applies', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      controller.applyTextInput(
        'X bar',
        selectionAnchorOffset: 1,
        selectionExtentOffset: 1,
      );
      expect(controller.snippetOvertypingCapturer.hasCapturedInfo, isTrue);

      // Second keyboard type with a collapsed caret: `X| bar` -> `XY| bar`.
      controller.applyTextInput(
        'XY bar',
        selectionAnchorOffset: 2,
        selectionExtentOffset: 2,
      );
      expect(controller.snippetOvertypingCapturer.hasCapturedInfo, isFalse);
      controller.insertSnippet(r'[${TM_SELECTED_TEXT:fallback}]');
      expect(controller.value, 'XY[fallback] bar');
    });

    test('multi-cursor type captures each selection and per-context indexes '
        'pick their own overtyped text', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo x bar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection(1, 1, 1, 4),
        Selection(1, 7, 1, 10),
      ]);
      // The platform only mirrors the primary selection edit (`foo` -> `X`);
      // the controller applies the same typed `X` at the secondary `bar`.
      expect(
        controller.applyTextInput(
          'X x bar',
          selectionAnchorOffset: 1,
          selectionExtentOffset: 1,
        ),
        isTrue,
      );
      expect(controller.value, 'X x X');
      expect(controller.snippetOvertypingCapturer.hasCapturedInfo, isTrue);

      final SnippetVariableResolver first = snippetVariableResolverForContext(
        _context(controller, controller.selections[0], index: 0, count: 2),
        overtypingCapturer: controller.snippetOvertypingCapturer,
      );
      final SnippetVariableResolver second = snippetVariableResolverForContext(
        _context(controller, controller.selections[1], index: 1, count: 2),
        overtypingCapturer: controller.snippetOvertypingCapturer,
      );
      expect(first.resolve('SELECTION'), 'foo');
      expect(first.resolve('TM_SELECTED_TEXT'), 'foo');
      expect(second.resolve('SELECTION'), 'bar');
      expect(second.resolve('TM_SELECTED_TEXT'), 'bar');
      // Out-of-range selection index: undefined (default kept).
      final SnippetVariableResolver third = snippetVariableResolverForContext(
        _context(controller, controller.selections[1], index: 2, count: 2),
        overtypingCapturer: controller.snippetOvertypingCapturer,
      );
      expect(third.resolve('SELECTION'), isNull);
    });

    test('locked controller capturer survives further typing and unlocks '
        'again', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      controller.applyTextInput(
        'X bar',
        selectionAnchorOffset: 1,
        selectionExtentOffset: 1,
      );
      // The suggestion session opens: lock (the widget calls these in its
      // suggest show/cancel hooks; driven directly here).
      controller.snippetOvertypingCapturer.lock();
      controller.applyTextInput(
        'XY bar',
        selectionAnchorOffset: 2,
        selectionExtentOffset: 2,
      );
      expect(
        controller.snippetOvertypingCapturer.getLastOvertypedInfo(0)?.value,
        'foo',
      );
      final SnippetVariableResolver locked = snippetVariableResolverForContext(
        _context(controller, controller.selections.first),
        overtypingCapturer: controller.snippetOvertypingCapturer,
      );
      expect(locked.resolve('SELECTION'), 'foo');

      controller.snippetOvertypingCapturer.unlock();
      controller.applyTextInput(
        'XYZ bar',
        selectionAnchorOffset: 3,
        selectionExtentOffset: 3,
      );
      expect(controller.snippetOvertypingCapturer.hasCapturedInfo, isFalse);
      final SnippetVariableResolver unlocked =
          snippetVariableResolverForContext(
            _context(controller, controller.selections.first),
            overtypingCapturer: controller.snippetOvertypingCapturer,
          );
      expect(unlocked.resolve('SELECTION'), isNull);
    });

    test('overtypingCapturer injection on resolver/factory overrides the '
        'controller capturer', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
      );
      addTearDown(controller.dispose);
      final SnippetOvertypingCapturer hostCapturer =
          SnippetOvertypingCapturer();
      hostCapturer.onWillType(controller.model, <Selection>[
        Selection(1, 1, 1, 4),
      ]);
      final Selection caret = Selection.collapsed(const Position(1, 5));
      final SnippetVariableContext context = _context(controller, caret);

      // Without the override the controller-owned capturer has nothing.
      expect(
        snippetVariableResolverForContext(context).resolve('SELECTION'),
        isNull,
      );
      // `snippetVariableResolverForContext(context, overtypingCapturer: ...)`.
      expect(
        snippetVariableResolverForContext(
          context,
          overtypingCapturer: hostCapturer,
        ).resolve('SELECTION'),
        'foo',
      );
      // The factory passes one capturer to every per-context resolver.
      final SnippetVariableResolverFactory factory =
          snippetVariableResolverFactory(overtypingCapturer: hostCapturer);
      expect(factory(context).resolve('TM_SELECTED_TEXT'), 'foo');
      // Explicit `variables` still win over the built-in resolver.
      expect(
        SnippetParser.parse(
          r'$SELECTION',
          variables: const <String, String>{'SELECTION': 'explicit'},
          resolver: factory(context),
        ).text,
        'explicit',
      );
    });

    test('a non-empty selection still wins over the capturer', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 5, 1, 8)]);
      controller.applyTextInput(
        'foo X',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
      );
      // `bar` was overtyped (snapshot holds `bar`). Selecting `foo` again
      // yields a non-empty selection, so the selection value wins downstream.
      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      final SnippetVariableResolver resolver =
          snippetVariableResolverForContext(
            _context(controller, controller.selections.first),
          );
      expect(resolver.resolve('SELECTION'), 'foo');
      expect(resolver.resolve('TM_SELECTED_TEXT'), 'foo');
    });

    test(
      'applyTextInput captureOvertyping: false lets a programmatic edit opt '
      'out without snapshotting or clearing the capturer',
      () {
        // Port seam: upstream only keyboard `_type` fires `onWillType`
        // (`codeEditorWidget.ts:1188-1198`); `applyTextInput` is the platform
        // text-input seam and defaults to capturing like a keyboard type.
        // Programmatic callers that opt out — `SnippetSession.start` /
        // `chooseOption` / `_applyTransforms` and the controller's
        // `insertSnippet` / `_insertDroppedText` — pass
        // `captureOvertyping: false` so they neither snapshot nor clear the
        // overtyped selection.
        final MonacoEditorController fresh = MonacoEditorController(
          text: 'foo bar',
        );
        addTearDown(fresh.dispose);
        fresh.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
        expect(
          fresh.applyTextInput(
            'X bar',
            selectionAnchorOffset: 1,
            selectionExtentOffset: 1,
            captureOvertyping: false,
          ),
          isTrue,
        );
        expect(fresh.value, 'X bar');
        expect(fresh.snippetOvertypingCapturer.hasCapturedInfo, isFalse);

        final MonacoEditorController controller = MonacoEditorController(
          text: 'foo bar',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
        controller.applyTextInput(
          'X bar',
          selectionAnchorOffset: 1,
          selectionExtentOffset: 1,
        );
        expect(
          controller.snippetOvertypingCapturer.getLastOvertypedInfo(0)?.value,
          'foo',
        );
        // A later programmatic edit over `bar` with the opt-out neither
        // snapshots `bar` nor clears the existing `foo` snapshot.
        controller.setSelections(<Selection>[Selection(1, 5, 1, 8)]);
        expect(
          controller.applyTextInput(
            'X qux',
            selectionAnchorOffset: 5,
            selectionExtentOffset: 5,
            captureOvertyping: false,
          ),
          isTrue,
        );
        expect(controller.value, 'X qux');
        expect(
          controller.snippetOvertypingCapturer.getLastOvertypedInfo(0)?.value,
          'foo',
        );
      },
    );
  });
}
