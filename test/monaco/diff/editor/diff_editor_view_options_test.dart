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
// The revert affordances are covered by `diff_revert_buttons_test.dart`:
// `renderMarginRevertIcon` renders the glyph-margin arrows while
// `shouldRenderOldRevertArrows` holds, and `renderGutterMenu` renders the 35 px
// split-gutter `Revert Block` toolbar (the port has no workbench menu service,
// so Revert is the built-in gutter action).

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart'
    show DiffEditorPane;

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
      expect(find.byType(DiffEditorPane), findsNWidgets(2));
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
      expect(find.byType(DiffEditorPane), findsNothing);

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
      expect(find.byType(DiffEditorPane), findsNWidgets(2));
    });
  });

  group('splitViewDefaultRatio / enableSplitViewResizing', () {
    Widget editor({double ratio = 0.5, bool resizing = true}) => Directionality(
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
      final Size original = tester.getSize(find.byType(DiffEditorPane).at(0));
      final Size modified = tester.getSize(find.byType(DiffEditorPane).at(1));
      // Content width 1200 - 30 px overview ruler
      // (`OverviewRulerFeature.ENTIRE_DIFF_OVERVIEW_WIDTH` = 2 * 15) = 1170;
      // half is 585, and the 6 px sash sits between the panes.
      expect(original.width, closeTo(585, 1));
      expect(modified.width, closeTo(579, 1));
    });

    testWidgets('splitViewDefaultRatio drives the initial split', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(editor(ratio: 0.3));
      await tester.pump();
      final Size original = tester.getSize(find.byType(DiffEditorPane).at(0));
      // `SashLayout._computeSashLeft`: 0.3 * 1170 = 351.
      expect(original.width, closeTo(351, 1));
      final Size modified = tester.getSize(find.byType(DiffEditorPane).at(1));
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
          .getSize(find.byType(DiffEditorPane).at(0))
          .width;
      await tester.drag(
        find.byKey(const ValueKey<String>('diff-sash')),
        const Offset(120, 0),
      );
      await tester.pump();
      final double after = tester
          .getSize(find.byType(DiffEditorPane).at(0))
          .width;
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
        tester.getSize(find.byType(DiffEditorPane).at(0)).width,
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
          .getSize(find.byType(DiffEditorPane).at(0))
          .width;
      await tester.drag(
        find.byKey(const ValueKey<String>('diff-sash')),
        const Offset(120, 0),
      );
      await tester.pump();
      expect(tester.getSize(find.byType(DiffEditorPane).at(0)).width, before);
    });
  });
}
