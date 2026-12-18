// Widget-level shared-options behavior, derived from upstream `bfbf12b35b9`:
//
//   * `diffEditorWidget.ts` `updateOptions(changedOptions)` only forwards to
//     `this._options.updateOptions(changedOptions)` — the shared observable
//     `DiffEditorOptions`. The widget itself is not rebuilt; the features (and
//     `diffEditorViewModel.ts`'s compute autorun) re-read the options they need.
//     The port exposes the same shared object as `DiffEditorOptionsHandle`,
//     which `SemiDiffEditor.diffOptionsHandle` attaches.
//   * `DiffEditorViewModel`'s compute autorun reads `ignoreTrimWhitespace`,
//     `maxComputationTimeMs` and `showMoves` (`diffEditorViewModel.ts`), so those
//     change the computed diff; render-only options do not recompute it.
//   * `onDidUpdateDiff = Event.fromObservableLight(this._diffValue)` fires once
//     per committed diff state (initial computation, content edit, model swap,
//     computation option change) — not on every render.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart'
    show DiffEditorPane;
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_pane.dart'
    show DiffPane;

// A whitespace-only change: `ignoreTrimWhitespace` decides whether the diff has
// a change at all, so a recompute is observable through the inline layout's
// deleted-code view zones (`diffEditorViewZones.ts`).
const String _originalText = 'a\nb\nc\nd\n  e\nf\ng\nh\ni\nj\nk\nl';
const String _modifiedText = 'a\nb\nc\nd\ne\nf\ng\nh\ni\nj\nk\nl';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 1000, height: 500, child: child),
    ),
  ),
);

/// The inline layout's deleted-code view zones
/// (`DiffEditorProjection.deletedCodeZones`): one per replaced original line.
int _deletedCodeZones(WidgetTester tester) => tester
    .widget<DiffEditorPane>(find.byType(DiffEditorPane))
    .projection
    .deletedCodeZones
    .length;

void main() {
  group('DiffEditorOptionsHandle (DiffEditorWidget._options)', () {
    testWidgets('a pushed computation option recomputes the widget in place', (
      WidgetTester tester,
    ) async {
      final DiffEditorOptionsHandle handle = DiffEditorOptionsHandle(
        options: DiffEditorOptions(ignoreTrimWhitespace: true),
      );
      addTearDown(handle.dispose);
      int updates = 0;

      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _originalText,
            modifiedText: _modifiedText,
            renderSideBySide: false,
            diffOptionsHandle: handle,
            onDidUpdateDiff: () => updates++,
          ),
        ),
      );
      await tester.pump();
      expect(updates, 1, reason: 'the initial computation commits once');
      expect(_deletedCodeZones(tester), 0);
      final Element element = tester.element(find.byType(SemiDiffEditor));

      // `diffEditorWidget.ts` `updateOptions` → `_options.updateOptions`: the
      // identical whitespace-only change now counts as a change.
      handle.update(handle.value.copyWith(ignoreTrimWhitespace: false));
      await tester.pump();
      await tester.pump();

      // The widget recomputed the diff in place, without a host rebuild.
      expect(tester.element(find.byType(SemiDiffEditor)), same(element));
      expect(_deletedCodeZones(tester), 1);
      expect(updates, 2);
    });

    testWidgets('a render-only option push does not recompute the diff', (
      WidgetTester tester,
    ) async {
      final DiffEditorOptionsHandle handle = DiffEditorOptionsHandle(
        options: DiffEditorOptions(),
      );
      addTearDown(handle.dispose);
      int updates = 0;

      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _originalText,
            modifiedText: _modifiedText,
            renderSideBySide: false,
            diffOptionsHandle: handle,
            onDidUpdateDiff: () => updates++,
          ),
        ),
      );
      await tester.pump();
      expect(updates, 1);
      expect(_deletedCodeZones(tester), 0);

      // `hideUnchangedRegions.enabled` is layout-only for the computation
      // (`diffEditorViewModel.ts` only re-reads it with the view zones); the
      // committed diff must not be recomputed.
      handle.update(
        handle.value.copyWith(
          hideUnchangedRegions: handle.value.hideUnchangedRegions.copyWith(
            enabled: true,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(updates, 1);
      expect(_deletedCodeZones(tester), 0);
    });
  });

  group('onDidUpdateDiff (DiffEditorWidget.onDidUpdateDiff)', () {
    testWidgets('fires for the initial computation and a content edit', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController original = MonacoEditorController(
        text: _originalText,
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modifiedText,
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      int updates = 0;

      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _originalText,
            modifiedText: _modifiedText,
            renderSideBySide: false,
            originalController: original,
            modifiedController: modified,
            onDidUpdateDiff: () => updates++,
          ),
        ),
      );
      await tester.pump();
      expect(updates, 1);
      expect(_deletedCodeZones(tester), 0);

      // `onDidChangeModelContent` upstream: the content edit invalidates the
      // diff, which is recomputed once.
      modified.value = _modifiedText.replaceFirst('e', '  eX');
      await tester.pump();
      await tester.pump();
      expect(updates, 2);
      expect(_deletedCodeZones(tester), 1);
    });

    testWidgets('is not fired for a render-only rebuild', (
      WidgetTester tester,
    ) async {
      int updates = 0;
      Widget build({bool useTrueInlineView = false}) => _host(
        SemiDiffEditor(
          originalText: _originalText,
          modifiedText: _modifiedText,
          renderSideBySide: false,
          ignoreTrimWhitespace: false,
          useTrueInlineView: useTrueInlineView,
          onDidUpdateDiff: () => updates++,
        ),
      );

      await tester.pumpWidget(build());
      await tester.pump();
      expect(updates, 1);
      expect(_deletedCodeZones(tester), 1);

      // `diffEditor.experimental.useTrueInlineView` only changes the emitted
      // rendering (`diffEditorOptions.ts` `useTrueInlineDiffRendering`), so the
      // widget re-renders without committing a new diff state.
      await tester.pumpWidget(build(useTrueInlineView: true));
      await tester.pump();
      expect(updates, 1);
      // The true-inline renderer is the display-document `DiffPane`, so the
      // inner `DiffEditorPane` is gone — the point is that no new diff was
      // committed.
      expect(find.byType(DiffPane), findsOneWidget);
    });

    testWidgets('props still drive the computation without a handle', (
      WidgetTester tester,
    ) async {
      int updates = 0;
      Widget build(bool ignoreTrimWhitespace) => _host(
        SemiDiffEditor(
          originalText: _originalText,
          modifiedText: _modifiedText,
          renderSideBySide: false,
          ignoreTrimWhitespace: ignoreTrimWhitespace,
          onDidUpdateDiff: () => updates++,
        ),
      );

      await tester.pumpWidget(build(true));
      await tester.pump();
      expect(updates, 1);
      expect(_deletedCodeZones(tester), 0);

      await tester.pumpWidget(build(false));
      await tester.pump();
      expect(updates, 2);
      expect(_deletedCodeZones(tester), 1);
    });
  });
}
