// Upstream-derived tests for the accessible diff viewer's inner-editor
// selection and focus side effects.
//
// Upstream: VS Code `bfbf12b35b9` (1.148.0)
//   * `browser/widget/diffEditor/components/accessibleDiffViewer.ts`
//       - `ViewModel` autorun (lines 173-181): while a non-header row is
//         current, `modifiedSetSelection(Range.fromPositions(new
//         Position(modifiedLineNumber ?? diff.modified.startLineNumber, 1)))`;
//         header rows leave the selection untouched.
//       - `ViewModel.revealCurrentElementInEditor` (lines 217-229): returns
//         early when `!canClose` (i.e. `onlyShowAccessibleDiffViewer`);
//         otherwise closes and calls `originalReveal` for removed rows and
//         `modifiedReveal` for every other row (header passes `undefined`).
//       - `ViewModel.close` (lines 230-238): closes and calls
//         `modifiedFocus()`.
//       - `View` keydown handler (lines 400-445): Up/Down accept the plain,
//         Ctrl/Cmd and Alt combinations; Escape accepts Ctrl/Cmd/Alt/Shift
//         combinations.
//   * `AccessibleDiffViewerModelFromEditors` (lines 704-732):
//       - `originalReveal(range)`: `revealRange(range)`, `setSelection(range)`,
//         `focus()`;
//       - `modifiedReveal(range?)`: `revealRange`/`setSelection` only when a
//         range is given, then `focus()`;
//       - `modifiedFocus()`: `modifiedEditor.focus()`.
//
// Dart target: `lib/src/monaco/diff/editor/semi_diff_editor.dart` (the viewer
// state machine + the inner editors' focus nodes) and
// `lib/src/monaco/diff/editor/diff_editor_pane.dart` (hands the focus node to
// its `MonacoEditorView`).
//
// Before this change the port only scrolled on reveal and handed focus back to
// the outer `SemiDiffEditor` `Focus` widget, so the inner editor's selection
// never followed the viewer row and keyboard input never landed in the editor.

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child, {double width = 800, double height = 400}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

List<String> _lines(int count, {String prefix = 'orig'}) => <String>[
  for (int i = 1; i <= count; i++) '$prefix $i',
];

/// 100 lines with single-line replacements at lines 10 and 90 on both sides.
List<String> _modified100() => <String>[
  for (int i = 1; i <= 100; i++)
    if (i == 10) 'changed 10' else if (i == 90) 'changed 90' else 'orig $i',
];

/// Original lines 90 and 91 are deleted in the modified document (98 lines).
List<String> _deleted90And91Modified() => <String>[
  for (int i = 1; i <= 100; i++)
    if (i != 90 && i != 91) 'orig $i',
];

MonacoEditorController _controller(String text) {
  final MonacoEditorController controller = MonacoEditorController();
  controller.setModel(Document.create(text));
  return controller;
}

/// Pumps a side-by-side diff (width 800 with space-limited inline off) with
/// caller-owned inner editor controllers so selections can be inspected.
Future<EditorScrollState> _pumpDiff(
  WidgetTester tester, {
  required String originalText,
  required String modifiedText,
  required MonacoEditorController original,
  required MonacoEditorController modified,
  bool useInlineViewWhenSpaceIsLimited = false,
  bool onlyShowAccessibleDiffViewer = false,
  double width = 800,
}) async {
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(scroll.dispose);
  await tester.pumpWidget(
    _host(
      SemiDiffEditor(
        originalText: originalText,
        modifiedText: modifiedText,
        originalController: original,
        modifiedController: modified,
        scrollState: scroll,
        useInlineViewWhenSpaceIsLimited: useInlineViewWhenSpaceIsLimited,
        onlyShowAccessibleDiffViewer: onlyShowAccessibleDiffViewer,
        showNavigationBar: false,
      ),
      width: width,
    ),
  );
  await tester.pump();
  return scroll;
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
  bool alt = false,
  bool control = false,
}) async {
  if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyDownEvent(key);
  await tester.sendKeyUpEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump();
}

Finder _row(int index) =>
    find.byKey(ValueKey<String>('diff-review-row-$index'));

Selection _selection(MonacoEditorController controller) =>
    controller.primarySelection;

String? _focusedDebugLabel() => FocusManager.instance.primaryFocus?.debugLabel;

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('ViewModel currentElement -> modifiedSetSelection', () {
    testWidgets(
      'Up/Down select each non-header row in the modified editor; header rows keep it',
      (WidgetTester tester) async {
        final MonacoEditorController original = _controller(
          _lines(100).join('\n'),
        );
        final MonacoEditorController modified = _controller(
          _modified100().join('\n'),
        );
        addTearDown(() {
          original.dispose();
          modified.dispose();
        });
        await _pumpDiff(
          tester,
          originalText: _lines(100).join('\n'),
          modifiedText: _modified100().join('\n'),
          original: original,
          modified: modified,
        );
        // Focus the modified pane as a user would before pressing F7.
        await tester.tap(find.byType(MonacoEditorView).last);
        await tester.pump();
        final int selectionBeforeOpen = _selection(modified).startLineNumber;

        await _press(tester, LogicalKeyboardKey.f7);
        expect(find.text('1/2: @@ -10,1 +10,1 @@'), findsOneWidget);
        // Header row 0 is current on open: `type !== LineType.Header` skips it,
        // so the selection stays where the user left it.
        expect(_selection(modified).startLineNumber, selectionBeforeOpen);

        // Group 1 rows: header(0), unchanged 7(1), 8(2), 9(3), deleted 10(4),
        // added 10(5), unchanged 11(6), 12(7), 13(8).
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_selection(modified).startLineNumber, 7);
        expect(_selection(modified).startColumn, 1);
        expect(_selection(modified).endLineNumber, 7);
        expect(_selection(modified).endColumn, 1);

        await _press(tester, LogicalKeyboardKey.arrowDown); // 8
        expect(_selection(modified).startLineNumber, 8);
        await _press(tester, LogicalKeyboardKey.arrowDown); // 9
        expect(_selection(modified).startLineNumber, 9);
        await _press(tester, LogicalKeyboardKey.arrowDown); // deleted 10
        // Removed row: `modifiedLineNumber ?? diff.modified.startLineNumber`
        // (the change's modified range starts at line 10).
        expect(_selection(modified).startLineNumber, 10);
        await _press(tester, LogicalKeyboardKey.arrowDown); // added 10
        expect(_selection(modified).startLineNumber, 10);
        await _press(tester, LogicalKeyboardKey.arrowDown); // unchanged 11
        expect(_selection(modified).startLineNumber, 11);
        expect(_selection(modified).startColumn, 1);
        expect(_selection(modified).endColumn, 1);

        // Back to the header: the autorun does not run for header rows, so the
        // last non-header row passed on the way up (unchanged 7) stays selected.
        for (int i = 0; i < 6; i++) {
          await _press(tester, LogicalKeyboardKey.arrowUp);
        }
        expect(find.text('1/2: @@ -10,1 +10,1 @@'), findsOneWidget);
        expect(_selection(modified).startLineNumber, 7);
      },
    );

    testWidgets(
      'a removed row selects the deleting change\'s modified start line',
      (WidgetTester tester) async {
        final List<String> originalText = _lines(100);
        final List<String> modifiedText = _deleted90And91Modified();
        final MonacoEditorController original = _controller(
          originalText.join('\n'),
        );
        final MonacoEditorController modified = _controller(
          modifiedText.join('\n'),
        );
        addTearDown(() {
          original.dispose();
          modified.dispose();
        });
        await _pumpDiff(
          tester,
          originalText: originalText.join('\n'),
          modifiedText: modifiedText.join('\n'),
          original: original,
          modified: modified,
        );
        await tester.tap(find.byType(MonacoEditorView).last);
        await tester.pump();
        await _press(tester, LogicalKeyboardKey.f7);
        // One deletion group: header(0), unchanged 87(1), 88(2), 89(3),
        // deleted 90(4), deleted 91(5), unchanged 92(6)...
        for (int i = 0; i < 4; i++) {
          await _press(tester, LogicalKeyboardKey.arrowDown);
        }
        expect(find.text('orig 90'), findsOneWidget);
        // Pure deletion: the change's modified range is empty and starts where
        // the deleted block was (modified line 90, now `orig 92`).
        expect(_selection(modified).startLineNumber, 90);
        expect(_selection(modified).startColumn, 1);
        expect(_selection(modified).endLineNumber, 90);
        expect(_selection(modified).endColumn, 1);
      },
    );

    testWidgets(
      'Up/Down also work with Ctrl/Cmd or Alt, like upstream keydown handling',
      (WidgetTester tester) async {
        final MonacoEditorController original = _controller(
          _lines(100).join('\n'),
        );
        final MonacoEditorController modified = _controller(
          _modified100().join('\n'),
        );
        addTearDown(() {
          original.dispose();
          modified.dispose();
        });
        await _pumpDiff(
          tester,
          originalText: _lines(100).join('\n'),
          modifiedText: _modified100().join('\n'),
          original: original,
          modified: modified,
        );
        await tester.tap(find.byType(MonacoEditorView).last);
        await tester.pump();
        await _press(tester, LogicalKeyboardKey.f7);
        await _press(tester, LogicalKeyboardKey.arrowDown, alt: true);
        expect(_selection(modified).startLineNumber, 7);
        await _press(tester, LogicalKeyboardKey.arrowDown, control: true);
        expect(_selection(modified).startLineNumber, 8);
        // Shift+Down is not one of the upstream viewer chords.
        await _press(tester, LogicalKeyboardKey.arrowDown, shift: true);
        expect(_selection(modified).startLineNumber, 8);
        // A plain Down still works afterwards.
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_selection(modified).startLineNumber, 9);
        // Escape with a modifier still closes the viewer (`KeyMod.CtrlCmd |
        // KeyCode.Escape`, `KeyMod.Alt | KeyCode.Escape`).
        await _press(tester, LogicalKeyboardKey.escape, control: true);
        expect(
          find.byKey(const ValueKey<String>('diff-review-prev')),
          findsNothing,
        );
      },
    );
  });

  group('revealCurrentElementInEditor / originalReveal / modifiedReveal', () {
    testWidgets(
      'Enter on a removed row selects and focuses the original editor',
      (WidgetTester tester) async {
        final List<String> originalText = _lines(100);
        final List<String> modifiedText = _deleted90And91Modified();
        final MonacoEditorController original = _controller(
          originalText.join('\n'),
        );
        final MonacoEditorController modified = _controller(
          modifiedText.join('\n'),
        );
        addTearDown(() {
          original.dispose();
          modified.dispose();
        });
        final EditorScrollState scroll = await _pumpDiff(
          tester,
          originalText: originalText.join('\n'),
          modifiedText: modifiedText.join('\n'),
          original: original,
          modified: modified,
        );
        // Focus the modified pane, then open the viewer: the header row is
        // current, so the original selection is still at line 1.
        await tester.tap(find.byType(MonacoEditorView).last);
        await tester.pump();
        await _press(tester, LogicalKeyboardKey.f7);
        expect(_selection(original).startLineNumber, 1);

        for (int i = 0; i < 4; i++) {
          await _press(tester, LogicalKeyboardKey.arrowDown);
        }
        expect(find.text('orig 90'), findsOneWidget);
        await _press(tester, LogicalKeyboardKey.enter);

        expect(
          find.byKey(const ValueKey<String>('diff-review-prev')),
          findsNothing,
        );
        // `originalReveal(Range.fromPositions(new Position(90, 1)))`:
        // setSelection on the original editor, which is then focused.
        final Selection selection = _selection(original);
        expect(selection.startLineNumber, 90);
        expect(selection.startColumn, 1);
        expect(selection.endLineNumber, 90);
        expect(selection.endColumn, 1);
        expect(_focusedDebugLabel(), 'SemiDiffEditor.original');
        // revealRangeInCenter on the original editor's viewport.
        expect(scroll.scrollTop, greaterThan(0));
      },
    );

    testWidgets(
      'tapping an added row selects and focuses the modified editor',
      (WidgetTester tester) async {
        final MonacoEditorController original = _controller(
          _lines(100).join('\n'),
        );
        final MonacoEditorController modified = _controller(
          _modified100().join('\n'),
        );
        addTearDown(() {
          original.dispose();
          modified.dispose();
        });
        await _pumpDiff(
          tester,
          originalText: _lines(100).join('\n'),
          modifiedText: _modified100().join('\n'),
          original: original,
          modified: modified,
        );
        // Focus the original pane first so the focus assertion proves the
        // reveal moved focus to the modified inner editor.
        await tester.tap(find.byType(MonacoEditorView).first);
        await tester.pump();
        await _press(tester, LogicalKeyboardKey.f7);
        expect(_selection(modified).startLineNumber, 1);

        // Row 5 is the `+ changed 10` row of group 1.
        await tester.tap(_row(5));
        await tester.pump();
        await tester.pump();

        expect(
          find.byKey(const ValueKey<String>('diff-review-prev')),
          findsNothing,
        );
        // `modifiedReveal(Range.fromPositions(new Position(10, 1)))`:
        final Selection selection = _selection(modified);
        expect(selection.startLineNumber, 10);
        expect(selection.startColumn, 1);
        expect(selection.endLineNumber, 10);
        expect(selection.endColumn, 1);
        expect(_focusedDebugLabel(), 'SemiDiffEditor.modified');
      },
    );

    testWidgets(
      'tapping the header closes without touching a selection and focuses modified',
      (WidgetTester tester) async {
        final MonacoEditorController original = _controller(
          _lines(100).join('\n'),
        );
        final MonacoEditorController modified = _controller(
          _modified100().join('\n'),
        );
        addTearDown(() {
          original.dispose();
          modified.dispose();
        });
        await _pumpDiff(
          tester,
          originalText: _lines(100).join('\n'),
          modifiedText: _modified100().join('\n'),
          original: original,
          modified: modified,
        );
        await tester.tap(find.byType(MonacoEditorView).first);
        await tester.pump();
        await _press(tester, LogicalKeyboardKey.f7);
        final int originalBeforeHeader = _selection(original).startLineNumber;

        // `modifiedReveal(undefined)`: no setSelection, only `modified.focus()`.
        await tester.tap(_row(0));
        await tester.pump();
        await tester.pump();

        expect(
          find.byKey(const ValueKey<String>('diff-review-prev')),
          findsNothing,
        );
        expect(_selection(modified).startLineNumber, 1);
        expect(_selection(original).startLineNumber, originalBeforeHeader);
        expect(_focusedDebugLabel(), 'SemiDiffEditor.modified');
      },
    );
  });

  group('close -> modifiedFocus', () {
    testWidgets(
      'Escape and the Close button focus the modified inner editor, not the outer widget',
      (WidgetTester tester) async {
        final MonacoEditorController original = _controller(
          _lines(100).join('\n'),
        );
        final MonacoEditorController modified = _controller(
          _modified100().join('\n'),
        );
        addTearDown(() {
          original.dispose();
          modified.dispose();
        });
        await _pumpDiff(
          tester,
          originalText: _lines(100).join('\n'),
          modifiedText: _modified100().join('\n'),
          original: original,
          modified: modified,
        );
        // Start with focus in the original pane so closing can be observed
        // moving it to the modified pane.
        await tester.tap(find.byType(MonacoEditorView).first);
        await tester.pump();
        expect(_focusedDebugLabel(), 'SemiDiffEditor.original');

        await _press(tester, LogicalKeyboardKey.f7);
        expect(find.text('1/2: @@ -10,1 +10,1 @@'), findsOneWidget);
        await _press(tester, LogicalKeyboardKey.escape);
        expect(
          find.byKey(const ValueKey<String>('diff-review-prev')),
          findsNothing,
        );
        // `ViewModel.close()` ends with `this._models.modifiedFocus()`.
        expect(_focusedDebugLabel(), 'SemiDiffEditor.modified');

        // F7 still opens the viewer from the modified inner editor (its
        // preview-key handler forwards to the diff widget).
        await _press(tester, LogicalKeyboardKey.f7);
        expect(find.text('1/2: @@ -10,1 +10,1 @@'), findsOneWidget);
        // The Close action also runs `ViewModel.close()`.
        await tester.tap(
          find.byKey(const ValueKey<String>('diff-review-close')),
        );
        await tester.pump();
        await tester.pump();
        expect(_focusedDebugLabel(), 'SemiDiffEditor.modified');
      },
    );
  });

  group('onlyShowAccessibleDiffViewer reveal guard', () {
    testWidgets(
      'Enter/Space do not reveal while the viewer is forced open (canClose false)',
      (WidgetTester tester) async {
        final MonacoEditorController original = _controller(
          _lines(100).join('\n'),
        );
        final MonacoEditorController modified = _controller(
          _modified100().join('\n'),
        );
        addTearDown(() {
          original.dispose();
          modified.dispose();
        });
        await _pumpDiff(
          tester,
          originalText: _lines(100).join('\n'),
          modifiedText: _modified100().join('\n'),
          original: original,
          modified: modified,
          onlyShowAccessibleDiffViewer: true,
        );
        expect(find.byType(DiffAccessibleViewer), findsOneWidget);
        // The current row selects lines even while the viewer cannot close.
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(_selection(modified).startLineNumber, 7);
        await _press(tester, LogicalKeyboardKey.enter);
        // `revealCurrentElementInEditor` returns early when `!canClose`: the
        // viewer stays open, the selection stays on the row, and focus is not
        // moved into the panes.
        expect(find.byType(DiffAccessibleViewer), findsOneWidget);
        expect(_selection(modified).startLineNumber, 7);
        expect(_focusedDebugLabel(), isNot('SemiDiffEditor.modified'));
        await _press(tester, LogicalKeyboardKey.space);
        expect(find.byType(DiffAccessibleViewer), findsOneWidget);
        expect(_selection(modified).startLineNumber, 7);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
