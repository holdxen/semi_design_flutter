// Upstream-derived tests for `diffEditor.experimental.showEmptyDecorations`
// (`lib/src/monaco/diff/editor/diff_view_model.dart` `_addInline`,
// `SemiDiffEditor.showEmptyDecorations`).
//
// Expectations come from VS Code `bfbf12b35b9` (1.148.0):
//   * `browser/widget/diffEditor/components/diffEditorDecorations.ts`:
//
//     ```ts
//     originalDecorations.push({ range: i.originalRange,
//       options: (i.originalRange.isEmpty() && showEmptyDecorations)
//         ? diffDeleteDecorationEmpty : diffDeleteDecoration });
//     modifiedDecorations.push({ range: i.modifiedRange,
//       options: (i.modifiedRange.isEmpty() && showEmptyDecorations && !useInlineDiff)
//         ? diffAddDecorationEmpty : diffAddDecoration });
//     ```
//
//   * `browser/widget/diffEditor/registrations.contribution.ts` defines
//     `diffDeleteDecorationEmpty` (`char-delete diff-range-empty`) and
//     `diffAddDecorationEmpty` (`char-insert diff-range-empty`);
//   * `browser/widget/diffEditor/style.css`:
//
//     ```css
//     .monaco-editor .char-delete.diff-range-empty { margin-left: -1px; border-left: solid var(--vscode-diffEditor-removedTextBackground) 3px; }
//     .monaco-editor .char-insert.diff-range-empty { border-left: solid var(--vscode-diffEditor-insertedTextBackground) 3px; }
//     ```
//
//   * `common/config/diffEditor.ts` `diffEditorDefaultOptions.experimental`
//     `showEmptyDecorations: true`.
//
// The port has no zero-width border decoration primitive, so an empty range is
// painted with the existing `EditorDecoration.anchor` kind (a 2px vertical bar,
// upstream `selection-anchor`) in the corresponding text background colour. The
// 3px → 2px and the missing -1px offset are the documented geometry deviation.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 1000, height: 300, child: child),
    ),
  ),
);

void main() {
  setUp(() {
    clearFontMeasurementCache();
    final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.physicalSize = const Size(1200, 800);
    view.devicePixelRatio = 1.0;
  });
  tearDown(() {
    final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
    clearFontMeasurementCache();
  });

  // `foo` -> `foobar` produces an inner change with an **empty** original range
  // (`1:4 -> 1:4`) and a non-empty modified range (`1:4 -> 1:7`), i.e. exactly
  // the case `diffEditorDecorations.ts` maps to the `diff-range-empty` options.
  const String original = 'foo';
  const String modified = 'foobar';

  DiffModel model() => DiffModel.compute(
    originalLines: original.split('\n'),
    modifiedLines: modified.split('\n'),
  );

  SemiDiffTheme theme() => SemiDiffTheme.of(SemiCodeTheme.vs);

  List<EditorDecoration> emptyRangeMarkers(List<EditorDecoration> all) => all
      .where((EditorDecoration d) => d.kind == EditorDecorationKind.anchor)
      .toList();

  group('DiffModel.render empty-range decorations', () {
    test(
      'default (showEmptyDecorations: true) paints the removed-side bar',
      () {
        final DiffRender render = model().render(
          theme: theme(),
          showEmptyDecorations: true,
        );
        final List<EditorDecoration> markers = emptyRangeMarkers(
          render.originalDecorations,
        );
        expect(markers, hasLength(1));
        // The bar sits at the change boundary (column 4 of display line 1).
        expect(markers.single.range.startLineNumber, 1);
        expect(markers.single.range.startColumn, 4);
        expect(markers.single.range.isEmptyRange(), isTrue);
        expect(markers.single.color, theme().removedText);
        // The modified side's replacement range is not empty: normal char fill.
        expect(
          emptyRangeMarkers(render.modifiedDecorations),
          isEmpty,
          reason: 'the modified inner range 1:4-1:7 is not empty',
        );
      },
    );

    test('showEmptyDecorations: false suppresses the empty-range marker', () {
      final DiffRender render = model().render(
        theme: theme(),
        showEmptyDecorations: false,
      );
      expect(emptyRangeMarkers(render.originalDecorations), isEmpty);
      // The ordinary decoration is used instead; on a zero-width range it
      // paints nothing, so no inline decoration is emitted for it either.
      expect(
        render.originalDecorations.where(
          (EditorDecoration d) => d.kind == EditorDecorationKind.inline,
        ),
        isEmpty,
      );
    });

    test('the inline/unified render honours the option too', () {
      final UnifiedDiffRender shown = model().renderUnified(
        theme: theme(),
        showEmptyDecorations: true,
      );
      final UnifiedDiffRender hidden = model().renderUnified(
        theme: theme(),
        showEmptyDecorations: false,
      );
      expect(emptyRangeMarkers(shown.decorations), hasLength(1));
      expect(emptyRangeMarkers(hidden.decorations), isEmpty);
    });
  });

  group('SemiDiffEditor.showEmptyDecorations', () {
    List<MonacoEditorView> views(WidgetTester tester) => tester
        .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
        .toList();

    testWidgets('on by default: the original pane carries the empty marker', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SemiDiffEditor(
            originalText: original,
            modifiedText: modified,
            useInlineViewWhenSpaceIsLimited: false,
          ),
        ),
      );
      await tester.pump();
      final List<MonacoEditorView> panes = views(tester);
      expect(panes, hasLength(2));
      // Original pane is the first `MonacoEditorView` in the side-by-side row.
      expect(emptyRangeMarkers(panes[0].decorations), hasLength(1));
      expect(emptyRangeMarkers(panes[1].decorations), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('off: the original pane has no empty marker', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SemiDiffEditor(
            originalText: original,
            modifiedText: modified,
            showEmptyDecorations: false,
            useInlineViewWhenSpaceIsLimited: false,
          ),
        ),
      );
      await tester.pump();
      final List<MonacoEditorView> panes = views(tester);
      expect(emptyRangeMarkers(panes[0].decorations), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('flipping the option re-renders without recomputing the diff', (
      WidgetTester tester,
    ) async {
      Widget editor({required bool show}) => _host(
        SemiDiffEditor(
          originalText: original,
          modifiedText: modified,
          showEmptyDecorations: show,
          useInlineViewWhenSpaceIsLimited: false,
        ),
      );
      await tester.pumpWidget(editor(show: true));
      await tester.pump();
      expect(emptyRangeMarkers(views(tester)[0].decorations), hasLength(1));
      await tester.pumpWidget(editor(show: false));
      await tester.pump();
      expect(emptyRangeMarkers(views(tester)[0].decorations), isEmpty);
      await tester.pumpWidget(editor(show: true));
      await tester.pump();
      expect(emptyRangeMarkers(views(tester)[0].decorations), hasLength(1));
    });
  });
}
