// Upstream-derived tests for MON-F-54's residual `OvertypingCapturer` gap:
// programmatic edit callers must not feed the capturer's `onWillType` seam.
//
// Upstream (`bfbf12b35b9`, VS Code 1.148.0):
//   * `contrib/suggest/browser/suggestOvertypingCapturer.ts:20-53` subscribes
//     to `editor.onWillType`: a type replacing a non-empty selection snapshots
//     `{value, multiline}` per selection, a type with no non-empty selection
//     clears `_lastOvertyped` (`:36-41`), and locked capturers ignore it.
//   * `browser/widget/codeEditor/codeEditorWidget.ts:1187-1198` (`_type`):
//     `_onWillType.fire(text)` only runs when `source === 'keyboard'`.
//     `_paste` (`:1200+`) and `_compositionType` (`:1199-1203`) do not fire it.
//   * Find replace: `contrib/find/browser/findModel.ts:481-498` builds
//     `ReplaceCommand` and `_executeEditorCommand` (`:610-614`) calls
//     `editor.executeCommand`; `replaceAll` (`:582-583`) runs `ReplaceAllCommand`
//     the same way. `codeEditorWidget.ts:1316-1319` routes `executeCommand` to
//     `viewModel.executeCommand` (`viewModelImpl.ts:1231-1233`), never `_type`.
//   * Diff revert: `browser/widget/diffEditor/diffEditorWidget.ts:668-678,682-691`
//     calls `modified.pushUndoStop(); modified.executeEdits('diffEditor', ...)`
//     (`:714` for focused ranges) — `executeEdits` (`codeEditorWidget.ts:1282-1314`)
//     never fires `onWillType`.
//   * Drag and drop: `contrib/dnd/browser/dnd.ts:158-192` `_onEditorMouseDrop`
//     executes `DragAndDropCommand` via `editor.executeCommand` (`:191`), whose
//     `getEditOperations` (`contrib/dnd/browser/dragAndDropCommand.ts:27-33`)
//     only builds delete + insert edits — no `onWillType`.

import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_revert.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/find/find_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

String? _snapshot(MonacoEditorController controller) =>
    controller.snippetOvertypingCapturer.getLastOvertypedInfo(0)?.value;

/// Seeds `snapshot` by overtyping `'foo'` with `replacement` through the
/// keyboard `applyTextInput` seam (default `captureOvertyping: true`).
void _seedSnapshotByTyping(
  MonacoEditorController controller,
  String newText,
  String snapshot, {
  int selectionEndColumn = 4,
  int caretOffset = 3,
}) {
  controller.setSelections(<Selection>[Selection(1, 1, 1, selectionEndColumn)]);
  expect(controller.value.startsWith(snapshot), isTrue);
  controller.applyTextInput(
    newText,
    selectionAnchorOffset: caretOffset,
    selectionExtentOffset: caretOffset,
  );
  expect(_snapshot(controller), snapshot);
}

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

Widget _singleViewHost(MonacoEditorController controller) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: _view(controller)),
    ),
  ),
);

Widget _twoViewHost(
  MonacoEditorController source,
  MonacoEditorController target,
) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 500,
        height: 240,
        child: Row(
          children: <Widget>[
            Expanded(child: _view(source)),
            Expanded(child: _view(target)),
          ],
        ),
      ),
    ),
  ),
);

MonacoEditorView _view(MonacoEditorController controller) => MonacoEditorView(
  document: controller.model,
  controller: controller,
  metrics: _metrics,
  textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
  colors: EditorLayerPalettes.light,
);

Finder _rowFinder(WidgetTester tester, int editorIndex) => find
    .descendant(
      of: find.byType(MonacoEditorView).at(editorIndex),
      matching: find.byType(EditorLineWidget),
    )
    .first;

Offset _columnGlobal(WidgetTester tester, int editorIndex, int column) {
  final Finder rowFinder = _rowFinder(tester, editorIndex);
  final RenderEditorLine row = tester.renderObject<RenderEditorLine>(rowFinder);
  return tester.getTopLeft(rowFinder) +
      Offset(row.localOffsetOfColumn(column), 10);
}

void main() {
  group('keyboard onWillType baseline (suggestOvertypingCapturer.ts:20-53)', () {
    test('keyboard applyTextInput snapshots replaced text and collapsed '
        'typing clears it', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
      );
      addTearDown(controller.dispose);

      // Non-empty selection `foo` replaced by `X` -> snapshot `{value: 'foo'}`.
      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      expect(
        controller.applyTextInput(
          'X bar',
          selectionAnchorOffset: 1,
          selectionExtentOffset: 1,
        ),
        isTrue,
      );
      final info = controller.snippetOvertypingCapturer.getLastOvertypedInfo(0);
      expect(info?.value, 'foo');
      expect(info?.multiline, isFalse);
      expect(
        controller.snippetOvertypingCapturer.getLastOvertypedInfo(1),
        isNull,
      );

      // A subsequent keyboard type with a collapsed caret clears the snapshot
      // (`:36-41`: `if (!willOvertype) { this._lastOvertyped.length = 0; }`).
      expect(
        controller.applyTextInput(
          'X! bar',
          selectionAnchorOffset: 2,
          selectionExtentOffset: 2,
        ),
        isTrue,
      );
      expect(controller.snippetOvertypingCapturer.hasCapturedInfo, isFalse);
      expect(_snapshot(controller), isNull);
    });
  });

  group('find replace (findModel.ts:481-498, 515-584)', () {
    test('FindController.replace() over a match preserves the prior snapshot '
        'instead of overwriting it with the matched text', () {
      final MonacoEditorController editor = MonacoEditorController(
        text: 'foo abc def abc',
      );
      addTearDown(editor.dispose);
      _seedSnapshotByTyping(editor, 'X abc def abc', 'foo', caretOffset: 1);

      final FindController find = FindController(
        editor,
        options: const FindOptions(searchString: 'abc', replaceString: 'ZZ'),
      );
      addTearDown(find.dispose);
      expect(find.matches, isNotEmpty);
      final Range firstMatch = find.matches.first.range;
      editor.setSelections(<Selection>[
        Selection(
          firstMatch.startLineNumber,
          firstMatch.startColumn,
          firstMatch.endLineNumber,
          firstMatch.endColumn,
        ),
      ]);

      expect(find.replace(), isTrue);
      expect(editor.value, 'X ZZ def abc');
      expect(_snapshot(editor), 'foo');
    });

    test('FindController.replaceAll() preserves the prior snapshot', () {
      final MonacoEditorController editor = MonacoEditorController(
        text: 'foo abc abc',
      );
      addTearDown(editor.dispose);
      _seedSnapshotByTyping(editor, 'bar abc abc', 'foo');

      final FindController find = FindController(
        editor,
        options: const FindOptions(searchString: 'abc', replaceString: 'Q'),
      );
      addTearDown(find.dispose);

      expect(find.replaceAll(), 2);
      expect(editor.value, 'bar Q Q');
      expect(_snapshot(editor), 'foo');
    });
  });

  group('diff revert (diffEditorWidget.ts:668-721)', () {
    final DiffRevertEdit lineTwoRevert = DiffRevertEdit(
      range: Range(2, 1, 3, 1),
      text: 'beta\n',
    );

    test('revert with a collapsed caret preserves the snapshot instead of '
        'clearing it', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'alpha\nBETA\ngamma',
      );
      addTearDown(controller.dispose);
      _seedSnapshotByTyping(
        controller,
        'ALPHA\nBETA\ngamma',
        'alpha',
        selectionEndColumn: 6,
        caretOffset: 5,
      );
      expect(controller.primarySelection.getRange().isEmptyRange(), isTrue);

      expect(
        applyDiffRevertEdits(controller, <DiffRevertEdit>[lineTwoRevert]),
        isTrue,
      );

      expect(controller.value, 'ALPHA\nbeta\ngamma');
      expect(_snapshot(controller), 'alpha');
    });

    test('revert with an unrelated non-empty selection preserves the '
        'snapshot instead of snapshotting that selection', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'alpha\nBETA\ngamma',
      );
      addTearDown(controller.dispose);
      _seedSnapshotByTyping(
        controller,
        'ALPHA\nBETA\ngamma',
        'alpha',
        selectionEndColumn: 6,
        caretOffset: 5,
      );
      // Select `gamma` (line 3) while reverting line 2.
      controller.setSelections(<Selection>[Selection(3, 1, 3, 6)]);

      expect(
        applyDiffRevertEdits(controller, <DiffRevertEdit>[lineTwoRevert]),
        isTrue,
      );
      expect(controller.value, 'ALPHA\nbeta\ngamma');
      expect(_snapshot(controller), 'alpha');
    });
  });

  group('MonacoEditorView drag/drop (dnd.ts:158-192)', () {
    testWidgets('same-editor drag move preserves the snapshot instead of '
        'snapshotting the dragged selection', (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo abcdefghijkl',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_singleViewHost(controller));
      await tester.pump();

      // Overtype `foo` with `bar`, then drag `bcd` (cols 6..9).
      _seedSnapshotByTyping(controller, 'bar abcdefghijkl', 'foo');
      controller.setSelections(<Selection>[Selection(1, 6, 1, 9)]);

      final TestGesture gesture = await tester.startGesture(
        _columnGlobal(tester, 0, 7),
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryButton,
      );
      await gesture.moveTo(_columnGlobal(tester, 0, 14));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(controller.value, isNot('bar abcdefghijkl'));
      expect(controller.value.contains('bcd'), isTrue);
      expect(_snapshot(controller), 'foo');
    });

    Future<void> dragAcrossEditors(
      WidgetTester tester,
      MonacoEditorController source,
      MonacoEditorController target,
    ) async {
      await tester.pumpWidget(_twoViewHost(source, target));
      await tester.pump();
      final TestGesture gesture = await tester.startGesture(
        _columnGlobal(tester, 0, 7),
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryButton,
      );
      await gesture.moveTo(_columnGlobal(tester, 0, 11));
      await tester.pump();
      await gesture.moveTo(_columnGlobal(tester, 1, 2));
      await tester.pump();
      await gesture.up();
      await tester.pump();
    }

    testWidgets('cross-editor drop insert into target preserves the target '
        'snapshot instead of clearing it', (WidgetTester tester) async {
      final MonacoEditorController source = MonacoEditorController(
        text: 'foo abcdefghijkl',
      );
      final MonacoEditorController target = MonacoEditorController(
        text: 'foo XYZ',
      );
      addTearDown(source.dispose);
      addTearDown(target.dispose);

      // Prior snapshot on target (`foo`), current target caret collapsed.
      target.snippetOvertypingCapturer.onWillType(target.model, <Selection>[
        Selection(1, 1, 1, 4),
      ]);
      target.setSelections(<Selection>[Selection(1, 1, 1, 1)]);
      expect(_snapshot(target), 'foo');
      source.setSelections(<Selection>[Selection(1, 6, 1, 9)]);

      await dragAcrossEditors(tester, source, target);

      expect(target.value.contains('bcd'), isTrue);
      expect(_snapshot(target), 'foo');
    });

    testWidgets('cross-editor move source deletion preserves the source '
        'snapshot instead of snapshotting the deleted selection', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController source = MonacoEditorController(
        text: 'foo abcdefghijkl',
      );
      final MonacoEditorController target = MonacoEditorController(text: 'XYZ');
      addTearDown(source.dispose);
      addTearDown(target.dispose);

      // Prior snapshot `foo` on source, current selection is `bcd` (cols 6..9).
      source.snippetOvertypingCapturer.onWillType(source.model, <Selection>[
        Selection(1, 1, 1, 4),
      ]);
      source.setSelections(<Selection>[Selection(1, 6, 1, 9)]);
      expect(_snapshot(source), 'foo');

      await dragAcrossEditors(tester, source, target);

      expect(target.value, 'XbcdYZ');
      expect(source.value, 'foo aefghijkl');
      expect(_snapshot(source), 'foo');
    });
  });

  group('other programmatic seams', () {
    test('applyInlineCompletionEdits and dropText leave the snapshot '
        'untouched', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar',
      );
      addTearDown(controller.dispose);
      controller.snippetOvertypingCapturer.onWillType(
        controller.model,
        <Selection>[Selection(1, 1, 1, 4)],
      );
      controller.setSelections(<Selection>[Selection(1, 1, 1, 1)]);
      expect(_snapshot(controller), 'foo');

      // Upstream `InlineCompletionsModel.accept` (`inlineCompletionsModel.ts:
      // 964-996`) applies `editor.edit(...)` (executeEdits), not keyboard type.
      expect(
        controller.applyInlineCompletionEdits(
          <MonacoTextEdit>[
            MonacoTextEdit(range: Range(1, 5, 1, 8), newText: 'qux'),
          ],
          resultingSelections: <Selection>[Selection(1, 8, 1, 8)],
        ),
        isTrue,
      );
      expect(controller.value, 'foo qux');
      expect(_snapshot(controller), 'foo');

      expect(
        controller.executeCommand('editor.action.dropText', ' drop'),
        isTrue,
      );
      expect(controller.value.contains('drop'), isTrue);
      expect(_snapshot(controller), 'foo');
    });
  });
}
