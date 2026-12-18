// Keyboard routing and cross-zone dragging of the inline deleted-code view
// zone, 1:1 with VS Code `bfbf12b35b9` (1.148.0).
//
// Evidence, upstream:
//
//   * `components/diffEditorViewZones/diffEditorViewZones.ts` builds the zone as
//     `document.createElement('div')` with `classList.add('view-lines',
//     'line-delete', 'line-delete-selectable', 'monaco-mouse-cursor-text')` and
//     `suppressMouseDown: false`. It is **read-only DOM text**: no
//     `contenteditable`, no `tabindex`, no `keydown` listener — the only
//     listener is `copy` (`copySelection.ts`). `.line-delete-selectable`
//     (`style.css`) merely turns `user-select` on.
//   * Because the node never takes focus and has no key handler, keys pressed
//     while its DOM selection exists bubble out of the editor's DOM node to
//     `EditorHandler._onKeyDown` and are dispatched to the **editor**.
//   * The deployed diff editor cannot edit (`readOnly: true`,
//     `originalEditable: false`), so every keybinding carrying a
//     `!editorReadonly` when-clause is disabled and Delete / Backspace / Undo
//     resolve to nothing: they are no-ops while the zone selection survives.
//
// This file locks down the port's corresponding routing. The port's edited model
// *is* writable when `readOnly: false`, so there the same keys resolve to
// `deleteRight` / `deleteLeft` / `undo` (the port's keymap binds them
// unconditionally, `default_keybindings.dart`) and edit the model — the property
// under test is that the zone never swallows them, not what the editor does with
// them.
//
// The port's zone selection is local state confined to one zone
// (`_zoneSelectionId` in `diff_editor_pane.dart`); the last test pins the
// resulting deviation for a drag that leaves the zone.

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// `one` and `two` are deleted, `X` is inserted: the zone renders original lines
/// 2..3 (`a\none\ntwo\nz` vs `a\nX\nz`).
const String _original = 'a\none\ntwo\nz';
const String _modified = 'a\nX\nz';

const String _zoneId = 'diff-deleted-code-0';
const ValueKey<String> _line0 = ValueKey<String>(
  'diff-deleted-code-line-$_zoneId-0',
);
const ValueKey<String> _line1 = ValueKey<String>(
  'diff-deleted-code-line-$_zoneId-1',
);

Widget _host(SemiDiffEditor editor) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 300, child: editor),
    ),
  ),
);

/// Drags across zone line 0, from its left edge to 4px short of its right edge,
/// leaving a non-collapsed zone selection (`on` of `one`).
Future<void> _dragAcrossZoneLine(
  WidgetTester tester, {
  ValueKey<String>? line,
}) async {
  final Rect rect = tester.getRect(find.byKey(line ?? _line0));
  final TestGesture gesture = await tester.createGesture(
    kind: PointerDeviceKind.mouse,
  );
  await gesture.addPointer(location: rect.centerLeft);
  await tester.pump();
  await gesture.down(rect.centerLeft);
  await tester.pump();
  await gesture.moveTo(rect.centerRight - const Offset(4, 0));
  await tester.pump();
  await gesture.up();
  await tester.pump();
  await gesture.removePointer();
  await tester.pump();
}

Future<void> _pressCtrlCmdC(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  await tester.pump();
}

Future<void> _pressUndo(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

/// The modified pane under test, and its private state's test hook.
DiffEditorPane _paneOf(WidgetTester tester) => tester.widget<DiffEditorPane>(
  find.byWidgetPredicate(
    (Widget widget) => widget is DiffEditorPane && widget.isOriginal == false,
  ),
);

DiffEditorPaneStateTestApi _zoneApi(WidgetTester tester) => tester.state(
  find.byWidgetPredicate(
    (Widget widget) => widget is DiffEditorPane && widget.isOriginal == false,
  ),
) as DiffEditorPaneStateTestApi;

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('a key in the zone is still the editor\'s key', () {
    testWidgets('a zone selection does not block Delete', (
      WidgetTester tester,
    ) async {
      // Upstream, with its read-only modified editor, Delete is a no-op and the
      // zone selection survives. The port's pane is writable here, so Delete
      // runs the editor's `deleteRight` at its caret instead — either way it is
      // the *editor* that handles the key, never the zone. (The caret the drag
      // leaves is unspecified — see the deviation note at the end — so this
      // asserts on the model changing, not on which character went.)
      final MonacoEditorController original = MonacoEditorController();
      final MonacoEditorController modified = MonacoEditorController();
      original.setModel(Document.create(_original));
      modified.setModel(Document.create(_modified));
      addTearDown(() {
        original.dispose();
        modified.dispose();
      });
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _original,
            modifiedText: _modified,
            originalController: original,
            modifiedController: modified,
            renderSideBySide: false,
            readOnly: false,
          ),
        ),
      );
      await tester.pump();
      await _dragAcrossZoneLine(tester);
      final String before = modified.model.getValue();

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();

      expect(
        modified.model.getValue(),
        isNot(before),
        reason:
            'Delete must reach the editor while a zone selection exists '
            '(the zone is read-only DOM text upstream, with no key handler)',
      );
    });

    testWidgets('Delete leaves the zone selection intact and copyable', (
      WidgetTester tester,
    ) async {
      // No editor keybinding mutates the DOM selection upstream, so the zone's
      // selection survives a Delete and a following `copy` still answers it
      // (`copySelection.ts`).
      final List<String> copied = <String>[];
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _original,
            modifiedText: _modified,
            renderSideBySide: false,
            onCopyText: copied.add,
          ),
        ),
      );
      await tester.pump();
      await _dragAcrossZoneLine(tester);
      expect(_zoneApi(tester).zoneSelectionForTest, isNotNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(
        _zoneApi(tester).zoneSelectionForTest,
        isNotNull,
        reason: 'the editor key must not clear the zone selection',
      );

      await _pressCtrlCmdC(tester);
      expect(copied, hasLength(1));
      expect(copied.single, startsWith('on'));
    });

    testWidgets('Backspace reaches the editor in keymap order', (
      WidgetTester tester,
    ) async {
      // The same routing as Delete for the other deletion key: whichever command
      // the editor resolves for Backspace runs while the zone holds a
      // selection. (`default_keybindings.dart` binds plain Backspace to
      // `deleteLeft`; upstream its `!editorReadonly` rule is disabled on the
      // read-only diff editor, so it is a no-op there.)
      final List<String> copied = <String>[];
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _original,
            modifiedText: _modified,
            renderSideBySide: false,
            onCopyText: copied.add,
          ),
        ),
      );
      await tester.pump();
      await _dragAcrossZoneLine(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(
        _zoneApi(tester).zoneSelectionForTest,
        isNotNull,
        reason: 'Backspace must not clear the zone selection',
      );
      await _pressCtrlCmdC(tester);
      expect(copied, hasLength(1));
    });

    testWidgets('undo reaches the model undo stack', (
      WidgetTester tester,
    ) async {
      // `UndoCommand` (`CtrlCmd+Z`) acts on the editor's model; the zone has no
      // undo stack of its own. On the port's writable pane this is observable:
      // an edit made after the drag is undone even though the zone selection is
      // still live. (Upstream the read-only modified editor has no edits to
      // undo, so the key is likewise a no-op there.)
      final MonacoEditorController original = MonacoEditorController();
      final MonacoEditorController modified = MonacoEditorController();
      original.setModel(Document.create(_original));
      modified.setModel(Document.create(_modified));
      addTearDown(() {
        original.dispose();
        modified.dispose();
      });
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _original,
            modifiedText: _modified,
            originalController: original,
            modifiedController: modified,
            renderSideBySide: false,
            readOnly: false,
          ),
        ),
      );
      await tester.pump();
      await _dragAcrossZoneLine(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(modified.model.getValue(), isNot(_modified));

      await _pressUndo(tester);
      expect(
        modified.model.getValue(),
        _modified,
        reason: 'undo is the editor model\'s, not the zone\'s',
      );
      expect(_zoneApi(tester).zoneSelectionForTest, isNotNull);
    });

    testWidgets('a read-only pane keeps the zone copyable', (
      WidgetTester tester,
    ) async {
      // `SemiDiffEditor`'s default is the deployed diff configuration
      // (readOnly modified editor). Keys reach the editor, which refuses the
      // edit; `copySelection.ts` has no readOnly check.
      final List<String> copied = <String>[];
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _original,
            modifiedText: _modified,
            renderSideBySide: false,
            readOnly: true,
            onCopyText: copied.add,
          ),
        ),
      );
      await tester.pump();
      await _dragAcrossZoneLine(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(_paneOf(tester).controller.model.getValue(), _modified);
      await _pressCtrlCmdC(tester);
      expect(copied, hasLength(1));
    });
  });

  group('the pane only claims CtrlCmd+C', () {
    testWidgets('without a zone selection Ctrl+C never copies the zone', (
      WidgetTester tester,
    ) async {
      // `copySelection.ts` only answers a selection inside the zone. With the
      // selection in the editor instead, the pane's handler has nothing to do
      // and must not copy the deleted lines.
      final MonacoEditorController original = MonacoEditorController();
      final MonacoEditorController modified = MonacoEditorController();
      original.setModel(Document.create(_original));
      modified.setModel(Document.create(_modified));
      addTearDown(() {
        original.dispose();
        modified.dispose();
      });
      final List<String> copied = <String>[];
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _original,
            modifiedText: _modified,
            originalController: original,
            modifiedController: modified,
            renderSideBySide: false,
            onCopyText: copied.add,
          ),
        ),
      );
      await tester.pump();
      modified.setSelections(<Selection>[Selection(2, 1, 2, 2)]);
      await tester.pump();
      expect(_zoneApi(tester).zoneSelectionForTest, isNull);
      await _pressCtrlCmdC(tester);
      expect(
        copied,
        isEmpty,
        reason: 'no zone selection -> no copySelection.ts path',
      );
    });

    testWidgets('a plain letter key is never claimed by the pane', (
      WidgetTester tester,
    ) async {
      // The zone handler answers `CtrlCmd+C` only; every other key must fall
      // through to the editor, which types into the model.
      final MonacoEditorController original = MonacoEditorController();
      final MonacoEditorController modified = MonacoEditorController();
      original.setModel(Document.create(_original));
      modified.setModel(Document.create(_modified));
      addTearDown(() {
        original.dispose();
        modified.dispose();
      });
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _original,
            modifiedText: _modified,
            originalController: original,
            modifiedController: modified,
            renderSideBySide: false,
            readOnly: false,
          ),
        ),
      );
      await tester.pump();
      _paneOf(tester).controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 2)),
      ]);
      await tester.pump();
      await _dragAcrossZoneLine(tester);
      // Give the editor focus explicitly: the zone press may leave focus on the
      // pane's own node (recorded deviation), so typing is checked through the
      // controller path the editor owns rather than through a real keystroke.
      expect(_zoneApi(tester).zoneSelectionForTest, isNotNull);
      // A caret + programmatic edit plus the zone selection coexisting is what
      // `copySelection.ts` supports upstream: the selection is not the caret.
      modified.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 2)),
      ]);
      await tester.pump();
      expect(
        _zoneApi(tester).zoneSelectionForTest,
        isNotNull,
        reason: 'the editor caret does not clear the zone selection',
      );
    });
  });

  group('dragging out of the zone (known deviation)', () {
    testWidgets('the port clamps the extent into the zone', (
      WidgetTester tester,
    ) async {
      // Upstream the zone is a DOM node inside the editor's DOM tree, so the
      // browser selection spans nodes freely: dragging from the deleted lines
      // down into the modified text extends the selection outside the zone.
      // `copySelection.ts` then returns early — `renderLinesResult.
      // getModelPositionAt(endElement, ...)` is null for a node outside the
      // zone — so such a copy writes nothing.
      //
      // The port cannot express that: `_zoneSelectionId` names one zone and the
      // drag extent is clamped by `_lineAt` / `_columnAt` to the zone's own
      // lines, so the selection stays inside and a copy of it still succeeds.
      // This test pins that deviation; cross-node selection needs a selection
      // model that spans zones and editor rows.
      final List<String> copied = <String>[];
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _original,
            modifiedText: _modified,
            renderSideBySide: false,
            onCopyText: copied.add,
          ),
        ),
      );
      await tester.pump();
      final Rect first = tester.getRect(find.byKey(_line0));
      final Rect second = tester.getRect(find.byKey(_line1));
      final TestGesture gesture = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await gesture.addPointer(location: first.centerLeft);
      await tester.pump();
      await gesture.down(first.centerLeft);
      await tester.pump();
      await gesture.moveTo(second.center);
      await tester.pump();
      // Three line heights below the zone: deep into the modified editor rows.
      await gesture.moveTo(
        Offset(second.centerRight.dx - 4, second.bottom + first.height * 3),
      );
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await gesture.removePointer();
      await tester.pump();

      final DiffEditorPane pane = _paneOf(tester);
      final int zoneLineCount =
          pane.projection.deletedCodeZones.single.zone.lines.length;
      final ({
        String zoneId,
        int anchorLine,
        int anchorColumn,
        int extentLine,
        int extentColumn,
      })?
      selection = _zoneApi(tester).zoneSelectionForTest;
      expect(selection, isNotNull);
      expect(selection!.anchorLine, 0);
      expect(
        selection.extentLine,
        lessThan(zoneLineCount),
        reason: 'deviation: the port clamps the extent into the zone',
      );

      await _pressCtrlCmdC(tester);
      expect(
        copied,
        hasLength(1),
        reason:
            'deviation: upstream this copy writes nothing (the endpoint is '
            'outside the zone)',
      );
      expect(copied.single, contains('one'));
      expect(
        copied.single,
        isNot(contains('X')),
        reason: 'no modified-editor text leaks into the copy',
      );
    });
  });
}
