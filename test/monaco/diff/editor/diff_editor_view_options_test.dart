// Widget-level option behavior for the diff editor, derived from upstream:
//
//   * `onlyShowAccessibleDiffViewer` (`diffEditorWidget.ts`):
//     `_accessibleDiffViewerVisible = onlyShowAccessibleDiffViewer ? true :
//     shouldBeVisible` and the viewer gets `shouldClose: !onlyShow...`;
//   * `enableSplitViewResizing` / `splitViewDefaultRatio`
//     (`components/diffEditorSash.ts` `SashLayout._computeSashLeft`: default
//     ratio midpoint, minimum editor width 100, pinned ratio when resizing is
//     off; `resetSash` on double click);
//   * `renderMarginRevertIcon` (`features/revertButtonsFeature.ts`): per-hunk
//     revert affordances are only rendered while the option is on.
//
// The port maps `renderMarginRevertIcon` onto its inline `→` / `←` hunk
// controls (there is no glyph-margin widget lane in `SemiCodeEditor`); the
// `renderGutterMenu` variant is not ported (no workbench menu service in
// Flutter) and is recorded as a gap.

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_pane.dart'
    show DiffPane;

({MonacoEditorController original, MonacoEditorController modified})
_controllers() {
  final MonacoEditorController original = MonacoEditorController(
    text: 'a\nb',
  );
  final MonacoEditorController modified = MonacoEditorController(text: 'a\nc');
  return (original: original, modified: modified);
}

void main() {
  group('onlyShowAccessibleDiffViewer', () {
    testWidgets('off: panes render and the viewer stays hidden', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 1200,
            height: 400,
            child: SemiDiffEditor(originalText: 'a\nb', modifiedText: 'a\nc'),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(DiffAccessibleViewer), findsNothing);
      expect(find.byType(DiffPane), findsNWidgets(2));
    });

    testWidgets('on: the viewer replaces the panes and cannot be closed', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 1200,
            height: 400,
            child: SemiDiffEditor(
              originalText: 'a\nb',
              modifiedText: 'a\nc',
              onlyShowAccessibleDiffViewer: true,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(DiffAccessibleViewer), findsOneWidget);
      expect(find.byType(DiffPane), findsNothing);

      // Escape / the viewer's close action must not close a forced viewer
      // (upstream `shouldClose: !onlyShowAccessibleDiffViewer`).
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byType(DiffAccessibleViewer), findsOneWidget);
    });

    testWidgets('turning the option off brings the panes back', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Widget editor({required bool onlyShow}) => Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 1200,
          height: 400,
          child: SemiDiffEditor(
            originalText: 'a\nb',
            modifiedText: 'a\nc',
            onlyShowAccessibleDiffViewer: onlyShow,
          ),
        ),
      );
      await tester.pumpWidget(editor(onlyShow: true));
      await tester.pump();
      expect(find.byType(DiffAccessibleViewer), findsOneWidget);
      await tester.pumpWidget(editor(onlyShow: false));
      await tester.pump();
      expect(find.byType(DiffAccessibleViewer), findsNothing);
      expect(find.byType(DiffPane), findsNWidgets(2));
    });
  });

  group('splitViewDefaultRatio / enableSplitViewResizing', () {
    Widget editor({
      double ratio = 0.5,
      bool resizing = true,
    }) => Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        width: 1200,
        height: 400,
        child: SemiDiffEditor(
          originalText: 'a\nb',
          modifiedText: 'a\nc',
          splitViewDefaultRatio: ratio,
          enableSplitViewResizing: resizing,
        ),
      ),
    );

    testWidgets('default ratio 0.5 splits the panes evenly', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(editor());
      await tester.pump();
      final Size original = tester.getSize(find.byType(DiffPane).at(0));
      final Size modified = tester.getSize(find.byType(DiffPane).at(1));
      // Content width 1200 - 12 px overview ruler = 1188; half is 594, and the
      // 6 px sash sits between the panes.
      expect(original.width, closeTo(594, 1));
      expect(modified.width, closeTo(588, 1));
    });

    testWidgets('splitViewDefaultRatio drives the initial split', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(editor(ratio: 0.3));
      await tester.pump();
      final Size original = tester.getSize(find.byType(DiffPane).at(0));
      // `SashLayout._computeSashLeft`: 0.3 * 1188 = 356.4 -> 356.
      expect(original.width, closeTo(356, 1));
      final Size modified = tester.getSize(find.byType(DiffPane).at(1));
      expect(modified.width, greaterThan(original.width * 2));
    });

    testWidgets('dragging the sash resizes, double tap resets', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(editor());
      await tester.pump();
      final double before = tester
          .getSize(find.byType(DiffPane).at(0))
          .width;
      await tester.drag(
        find.byKey(const ValueKey<String>('diff-sash')),
        const Offset(120, 0),
      );
      await tester.pump();
      final double after = tester.getSize(find.byType(DiffPane).at(0)).width;
      // The drag recognizer consumes the touch slop before reporting deltas.
      expect(after, greaterThan(before + 50));
      expect(after, lessThan(before + 130));

      await tester.tap(
        find.byKey(const ValueKey<String>('diff-sash')),
        warnIfMissed: false,
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(
        find.byKey(const ValueKey<String>('diff-sash')),
        warnIfMissed: false,
      );
      // Let the double-tap timeout elapse so no gesture timer stays pending.
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        tester.getSize(find.byType(DiffPane).at(0)).width,
        closeTo(before, 1),
      );
    });

    testWidgets('enableSplitViewResizing false pins the sash', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(editor(resizing: false));
      await tester.pump();
      final double before = tester
          .getSize(find.byType(DiffPane).at(0))
          .width;
      await tester.drag(
        find.byKey(const ValueKey<String>('diff-sash')),
        const Offset(120, 0),
      );
      await tester.pump();
      expect(tester.getSize(find.byType(DiffPane).at(0)).width, before);
    });
  });

  group('renderMarginRevertIcon (revert affordances)', () {
    testWidgets('default true renders the inline hunk revert controls', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final ({MonacoEditorController original, MonacoEditorController modified})
      c = _controllers();
      addTearDown(c.original.dispose);
      addTearDown(c.modified.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 1200,
            height: 400,
            child: EditableDiffEditor(
              originalController: c.original,
              modifiedController: c.modified,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('editable-diff-inline-modified-0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('editable-diff-inline-original-0')),
        findsOneWidget,
      );
    });

    testWidgets('false hides every per-hunk revert control', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final ({MonacoEditorController original, MonacoEditorController modified})
      c = _controllers();
      addTearDown(c.original.dispose);
      addTearDown(c.modified.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 1200,
            height: 400,
            child: EditableDiffEditor(
              originalController: c.original,
              modifiedController: c.modified,
              renderMarginRevertIcon: false,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('editable-diff-inline-modified-0')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('editable-diff-inline-original-0')),
        findsNothing,
      );
      // The hunk navigation stays available (only the revert icons are gated).
      expect(find.text('差异 1/1'), findsOneWidget);
    });

    testWidgets('a read-only modified editor hides the revert controls '
        '(upstream !readOnly term)', (WidgetTester tester) async {
      final ({MonacoEditorController original, MonacoEditorController modified})
      c = _controllers();
      addTearDown(c.original.dispose);
      addTearDown(c.modified.dispose);
      c.modified.options = MonacoEditorOptions(readOnly: true);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 1200,
            height: 400,
            child: EditableDiffEditor(
              originalController: c.original,
              modifiedController: c.modified,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('editable-diff-inline-modified-0')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('editable-diff-inline-original-0')),
        findsNothing,
      );
    });
  });
}
