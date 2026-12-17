// Widget-level revert affordances, derived from upstream `bfbf12b35b9`:
//
//   * `diffEditorOptions.ts` `shouldRenderOldRevertArrows` =
//     `renderMarginRevertIcon && renderSideBySide && !readOnly && !renderGutterMenu`;
//   * `features/revertButtonsFeature.ts`: a glyph-margin `RevertButton` per hunk
//     (`Revert Change`, `Codicon.arrowRight`) plus one `Revert Selected Changes`
//     button at the last selection line while the selection intersects a hunk;
//   * `features/gutterFeature.ts` + `diffEditor.contribution.ts`: the 35 px
//     split gutter hosts a `Revert Block` toolbar for each hunk while
//     `renderGutterMenu` is on (the toolbar contributions are gated on
//     `diffEditorModifiedWritable && !inlineMode`);
//   * `diffEditor.contribution.ts` registerAction2(RevertHunkOrSelection):
//     `diffEditor.revert` runs `revertFocusedRangeMappings()` when invoked
//     without a toolbar context, or `revertRangeMappings(arg.mapping.innerChanges)`
//     with one;
//   * `components/diffEditorEditors.ts`: `glyphMargin = renderSideBySide`.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_api.dart'
    show revertCommandId;
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart'
    show clearFontMeasurementCache;

Widget _host(Widget child, {double width = 1200, double height = 420}) =>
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

/// A mounted diff editor whose modified pane is writable, plus the `Monaco`
/// pair feeding it.
class _Harness {
  _Harness({required this.originalText, required this.modifiedText}) {
    monaco = Monaco();
    original = monaco.createModel(id: 'original.txt', text: originalText);
    modified = monaco.createModel(id: 'modified.txt', text: modifiedText);
    diff = monaco.createDiffEditor(
      original: original,
      modified: modified,
      options: MonacoEditorOptions(readOnly: false),
    );
  }

  late final Monaco monaco;
  late final MonacoModel original;
  late final MonacoModel modified;
  late final MonacoDiffEditor diff;

  Widget widget({
    bool renderGutterMenu = true,
    bool renderMarginRevertIcon = true,
    bool renderSideBySide = true,
  }) => SemiDiffEditor(
    originalText: originalText,
    modifiedText: modifiedText,
    originalController: diff.originalController,
    modifiedController: diff.modifiedController,
    renderSideBySide: renderSideBySide,
    readOnly: false,
    renderGutterMenu: renderGutterMenu,
    renderMarginRevertIcon: renderMarginRevertIcon,
  );

  final String originalText;
  final String modifiedText;

  void dispose() {
    diff.dispose();
    monaco.dispose();
  }
}

void main() {
  setUp(() {
    clearFontMeasurementCache();
    // The wide host below needs a surface wider than the 900 px
    // `renderSideBySideInlineBreakpoint` (the default test surface is 800x600).
    final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.physicalSize = const Size(1400, 900);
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

  testWidgets('the default read-only widget renders no revert affordances', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const SemiDiffEditor(originalText: 'a\nb\nc', modifiedText: 'a\nB\nc'),
      ),
    );
    await tester.pump();
    // A read-only modified editor means `shouldRenderOldRevertArrows` is off
    // and the gutter toolbar has no writable editor to act on.
    expect(
      find.byKey(const ValueKey<String>('diff-revert-hunk-2')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('diff-gutter-revert-2')),
      findsNothing,
    );
  });

  testWidgets('renderGutterMenu: false + writable shows the glyph arrows', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(
      originalText: 'a\nb\nc',
      modifiedText: 'a\nB\nc',
    );
    addTearDown(harness.dispose);
    await tester.pumpWidget(_host(harness.widget(renderGutterMenu: false)));
    await tester.pump();
    // One arrow per hunk at `mapping.modified.startLineNumber` (2).
    expect(
      find.byKey(const ValueKey<String>('diff-revert-hunk-2')),
      findsOneWidget,
    );
    // The old arrows replace the gutter menu, so no split-gutter toolbar.
    expect(
      find.byKey(const ValueKey<String>('diff-gutter-revert-2')),
      findsNothing,
    );

    // Clicking the arrow reverts the hunk (upstream `revert(lineRangeMapping)`).
    harness.diff.modifiedController.setSelections(<Selection>[
      Selection.collapsed(Position(1, 1)),
    ]);
    await tester.tap(
      find.byKey(const ValueKey<String>('diff-revert-hunk-2')),
      warnIfMissed: false,
    );
    await tester.pump();
    await tester.pump();
    expect(harness.diff.modifiedController.value, 'a\nb\nc');
  });

  testWidgets('renderMarginRevertIcon: false hides the glyph arrows', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(
      originalText: 'a\nb\nc',
      modifiedText: 'a\nB\nc',
    );
    addTearDown(harness.dispose);
    await tester.pumpWidget(
      _host(
        harness.widget(renderGutterMenu: false, renderMarginRevertIcon: false),
      ),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('diff-revert-hunk-2')),
      findsNothing,
    );
  });

  testWidgets('the default gutter menu shows a Revert Block toolbar', (
    WidgetTester tester,
  ) async {
    // Hunk at modified line 1 so the cursor (default position 1:1) selects it;
    // upstream marks the cursor item `showAlways`.
    final _Harness harness = _Harness(
      originalText: 'a\nb',
      modifiedText: 'A\nb',
    );
    addTearDown(harness.dispose);
    await tester.pumpWidget(_host(harness.widget()));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('diff-gutter-revert-1')),
      findsOneWidget,
    );
    // `renderGutterMenu` on means the old glyph arrows stay off.
    expect(
      find.byKey(const ValueKey<String>('diff-revert-hunk-1')),
      findsNothing,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('diff-gutter-revert-1')),
      warnIfMissed: false,
    );
    await tester.pump();
    await tester.pump();
    expect(harness.diff.modifiedController.value, 'a\nb');
  });

  testWidgets('the inline layout renders no revert affordances', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(
      originalText: 'a\nb\nc',
      modifiedText: 'a\nB\nc',
    );
    addTearDown(harness.dispose);
    await tester.pumpWidget(
      _host(
        harness.widget(renderSideBySide: false, renderGutterMenu: false),
        width: 500,
      ),
    );
    await tester.pump();
    // The split gutter and glyph-margin arrows are side-by-side features
    // (`shouldRenderOldRevertArrows` / `result.glyphMargin = renderSideBySide`).
    expect(
      find.byKey(const ValueKey<String>('diff-revert-hunk-2')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('diff-gutter-revert-2')),
      findsNothing,
    );
  });

  testWidgets('the widget registers diffEditor.revert on the modified editor', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(
      originalText: 'a\nb\nc',
      modifiedText: 'a\nB\nc',
    );
    addTearDown(harness.dispose);
    await tester.pumpWidget(_host(harness.widget()));
    await tester.pump();
    expect(
      harness.diff.modifiedController.isCommandRegistered(revertCommandId),
      isTrue,
    );

    // Toolbar context argument (`runViaToolbarContext`):
    // `revertRangeMappings(arg.mapping.innerChanges)`.
    final mapping = harness.diff.getDiffComputationResult()!.changes2.single;
    expect(
      harness.diff.modifiedController.executeCommand(revertCommandId, mapping),
      isTrue,
    );
    await tester.pump();
    await tester.pump();
    expect(harness.diff.modifiedController.value, 'a\nb\nc');

    // Without an argument the command requires modified-editor text focus
    // (`revertFocusedRangeMappings`), which an unfocused harness does not have.
  });
}
