// Widget-level tests for the **render-class** diff options pushed through
// `DiffEditorOptionsHandle` (`SemiDiffEditor.diffOptionsHandle`), derived from
// VS Code `bfbf12b35b9` (1.148.0):
//
//   * `browser/widget/diffEditor/diffEditorWidget.ts`
//     `updateOptions(changedOptions)` only forwards to
//     `this._options.updateOptions(changedOptions)`; the widget is never
//     rebuilt, the features re-read the options observables they need.
//   * `browser/widget/diffEditor/features/hideUnchangedRegionsFeature.ts`:
//     `viewZones` is a derived observable reading
//     `hideUnchangedRegions.enabled` (the feature is only created while it is
//     on); `showMoreAbove` / `showMoreBelow` read
//     `hideUnchangedRegionsRevealLineCount` **at interaction time** (the current
//     option value, not a value captured at mount).
//   * `browser/widget/diffEditor/diffEditorViewModel.ts` compute autorun reads
//     `hideUnchangedRegionsMinimumLineCount` /
//     `hideUnchangedRegionsContextLineCount` explicitly ("So that they get
//     recomputed when these settings change") and then calls
//     `updateUnchangedRegions(...)`, committing a new diff state — so those two
//     counts are **computation** class, unlike `enabled` / `revealLineCount`.
//   * `browser/widget/diffEditor/components/diffEditorDecorations.ts` reads
//     `renderIndicators` / `showEmptyDecorations` in the derived decoration
//     observable.
//   * `browser/widget/diffEditor/features/revertButtonsFeature.ts` /
//     `features/gutterFeature.ts`: `shouldRenderOldRevertArrows` /
//     `shouldRenderGutterMenu` are derived from `renderMarginRevertIcon`,
//     `renderGutterMenu`, `renderSideBySide` and the modified editor's
//     `readOnly`.
//   * `browser/widget/diffEditor/components/diffEditorEditors.ts`
//     `_updateAriaLabel` reads `accessibilityVerbose`; `_adjustOptionsFor*`
//     set `wordWrapOverride1 = diffWordWrap`.
//   * `browser/widget/diffEditor/diffEditorWidget.ts` derives
//     `_accessibleDiffViewerVisible = onlyShowAccessibleDiffViewer ? true :
//     shouldBeVisible` and `components/diffEditorSash.ts` `SashLayout` reads
//     `enableSplitViewResizing` / `splitViewDefaultRatio`.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart'
    show DiffEditorPane;
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart'
    show clearFontMeasurementCache;
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart'
    show MonacoEditorView;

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

/// 40 lines with changes at the first and the last line: the single unchanged
/// run `same1..same38` collapses to a band hiding 32 rows with the default
/// `contextLineCount: 3` / `minimumLineCount: 3` (see
/// `diff_band_interaction_test.dart`).
List<String> _original40() => <String>[
  'a',
  for (int i = 1; i <= 38; i++) 'same$i',
  'z',
];

List<String> _modified40() => <String>[
  'a2',
  for (int i = 1; i <= 38; i++) 'same$i',
  'z2',
];

String _text40Original() => _original40().join('\n');
String _text40Modified() => _modified40().join('\n');

/// `N hidden lines` from the first band label ("32 hidden lines").
int _hiddenCount(WidgetTester tester) {
  final String data = tester
      .widget<Text>(find.textContaining('hidden lines').first)
      .data!;
  final Match? match = RegExp(r'^(\d+) hidden lines$').firstMatch(data);
  expect(match, isNotNull, reason: 'band label should be "N hidden lines"');
  return int.parse(match!.group(1)!);
}

Finder _revealAboveOriginal() => find.byWidgetPredicate(
  (Widget widget) =>
      widget.key is ValueKey<String> &&
      (widget.key! as ValueKey<String>).value.startsWith(
        'diff-reveal-above-original-',
      ),
);

List<DiffEditorPane> _panes(WidgetTester tester) =>
    tester.widgetList<DiffEditorPane>(find.byType(DiffEditorPane)).toList();

Finder _semanticsWithLabelContaining(String text) => find.byWidgetPredicate(
  (Widget widget) =>
      widget is Semantics && (widget.properties.label ?? '').contains(text),
);

void main() {
  setUp(() {
    clearFontMeasurementCache();
    // A surface wide/tall enough for the 1000px-wide and 900px-tall hosts below
    // (the default test surface is 800x600).
    final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.physicalSize = const Size(1200, 1000);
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

  group('hideUnchangedRegions (HideUnchangedRegionsFeature)', () {
    testWidgets(
      'enabled pushed through the handle renders the bands in place',
      (WidgetTester tester) async {
        final DiffEditorOptionsHandle handle = DiffEditorOptionsHandle(
          options: DiffEditorOptions(),
        );
        addTearDown(handle.dispose);
        int updates = 0;
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _text40Original(),
              modifiedText: _text40Modified(),
              useInlineViewWhenSpaceIsLimited: false,
              diffOptionsHandle: handle,
              onDidUpdateDiff: () => updates++,
            ),
          ),
        );
        await tester.pump();
        expect(updates, 1);
        expect(find.textContaining('hidden lines'), findsNothing);
        final Element element = tester.element(find.byType(SemiDiffEditor));

        // `hideUnchangedRegionsFeature.ts` viewZones read the `enabled`
        // observable: the feature appears without recomputing the diff.
        handle.update(
          handle.value.copyWith(
            hideUnchangedRegions: handle.value.hideUnchangedRegions.copyWith(
              enabled: true,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(tester.element(find.byType(SemiDiffEditor)), same(element));
        expect(find.text('32 hidden lines'), findsNWidgets(2));
        expect(updates, 1, reason: 'enabled is render-only upstream');

        handle.update(
          handle.value.copyWith(
            hideUnchangedRegions: handle.value.hideUnchangedRegions.copyWith(
              enabled: false,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(find.textContaining('hidden lines'), findsNothing);
        expect(updates, 1);
      },
    );

    testWidgets(
      'contextLineCount / minimumLineCount recompute the regions and the diff',
      (WidgetTester tester) async {
        final DiffEditorOptionsHandle handle = DiffEditorOptionsHandle(
          options: DiffEditorOptions(
            hideUnchangedRegions: DiffHideUnchangedRegionsOptions(
              enabled: true,
            ),
          ),
        );
        addTearDown(handle.dispose);
        int updates = 0;
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _text40Original(),
              modifiedText: _text40Modified(),
              useInlineViewWhenSpaceIsLimited: false,
              diffOptionsHandle: handle,
              onDidUpdateDiff: () => updates++,
            ),
          ),
        );
        await tester.pump();
        expect(updates, 1);
        expect(_hiddenCount(tester), 32);

        // `diffEditorViewModel.ts` reads both counts in the compute autorun, so
        // this commits a new diff state (`onDidUpdateDiff`) and re-derives the
        // unchanged regions: 38 unchanged rows - 2 * 10 context rows.
        handle.update(
          handle.value.copyWith(
            hideUnchangedRegions: handle.value.hideUnchangedRegions.copyWith(
              contextLineCount: 10,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(updates, 2);
        expect(_hiddenCount(tester), 18);

        // A run shorter than `minimumLineCount` is not collapsed at all
        // (`UnchangedRegion.fromDiffs`).
        handle.update(
          handle.value.copyWith(
            hideUnchangedRegions: handle.value.hideUnchangedRegions.copyWith(
              minimumLineCount: 100,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(updates, 3);
        expect(find.textContaining('hidden lines'), findsNothing);

        handle.update(
          handle.value.copyWith(
            hideUnchangedRegions: handle.value.hideUnchangedRegions.copyWith(
              minimumLineCount: 3,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(updates, 4);
        expect(_hiddenCount(tester), 18);
      },
    );

    testWidgets('revealLineCount is read at interaction time', (
      WidgetTester tester,
    ) async {
      final DiffEditorOptionsHandle handle = DiffEditorOptionsHandle(
        options: DiffEditorOptions(
          hideUnchangedRegions: DiffHideUnchangedRegionsOptions(
            enabled: true,
            revealLineCount: 5,
          ),
        ),
      );
      addTearDown(handle.dispose);
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _text40Original(),
            modifiedText: _text40Modified(),
            useInlineViewWhenSpaceIsLimited: false,
            diffOptionsHandle: handle,
          ),
        ),
      );
      await tester.pump();
      expect(_hiddenCount(tester), 32);

      // `UnchangedRegion.showMoreAbove(revealLineCount)`: one top-strip click
      // reveals the pushed 5 rows instead of the default 20.
      await tester.tap(_revealAboveOriginal());
      await tester.pump();
      expect(_hiddenCount(tester), 27);
    });
  });

  group('experimental.showEmptyDecorations (diffEditorDecorations.ts)', () {
    // `foo` -> `foobar`: the original inner range is empty (1:4 -> 1:4), i.e.
    // the `diff-range-empty` decoration (`showEmptyDecorations`).
    const String original = 'foo';
    const String modified = 'foobar';

    List<EditorDecoration> emptyMarkers(List<EditorDecoration> all) => all
        .where((EditorDecoration d) => d.kind == EditorDecorationKind.anchor)
        .toList();

    testWidgets('is pushed through the handle without recomputing the diff', (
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
            originalText: original,
            modifiedText: modified,
            useInlineViewWhenSpaceIsLimited: false,
            diffOptionsHandle: handle,
            onDidUpdateDiff: () => updates++,
          ),
        ),
      );
      await tester.pump();
      expect(updates, 1);
      expect(
        emptyMarkers(
          tester
              .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
              .first
              .decorations,
        ),
        hasLength(1),
      );

      // `showEmptyDecorations` only changes the emitted decoration set.
      handle.update(
        handle.value.copyWith(
          experimental: handle.value.experimental.copyWith(
            showEmptyDecorations: false,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(updates, 1);
      expect(
        emptyMarkers(
          tester
              .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
              .first
              .decorations,
        ),
        isEmpty,
      );
    });
  });

  group(
    'renderIndicators (diffEditorDecorations.ts / diffEditorViewZones.ts)',
    () {
      testWidgets('is pushed through the handle', (WidgetTester tester) async {
        final DiffEditorOptionsHandle handle = DiffEditorOptionsHandle(
          options: DiffEditorOptions(),
        );
        addTearDown(handle.dispose);
        int updates = 0;
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _text40Original(),
              modifiedText: _text40Modified(),
              useInlineViewWhenSpaceIsLimited: false,
              diffOptionsHandle: handle,
              onDidUpdateDiff: () => updates++,
            ),
          ),
        );
        await tester.pump();
        expect(updates, 1);
        expect(
          _panes(tester).every((DiffEditorPane p) => p.renderIndicators),
          isTrue,
        );

        handle.update(handle.value.copyWith(renderIndicators: false));
        await tester.pump();
        await tester.pump();
        expect(
          updates,
          1,
          reason: 'the option only changes decorations/margins',
        );
        expect(
          _panes(tester).every((DiffEditorPane p) => !p.renderIndicators),
          isTrue,
        );
      });
    },
  );

  group('renderMarginRevertIcon / renderGutterMenu', () {
    testWidgets(
      'select the side-by-side revert affordance through the handle',
      (WidgetTester tester) async {
        final DiffEditorOptionsHandle handle = DiffEditorOptionsHandle(
          options: DiffEditorOptions(),
        );
        addTearDown(handle.dispose);
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _text40Original(),
              modifiedText: _text40Modified(),
              readOnly: false,
              useInlineViewWhenSpaceIsLimited: false,
              diffOptionsHandle: handle,
            ),
            height: 900,
          ),
        );
        await tester.pump();
        DiffEditorPane modifiedPane() =>
            _panes(tester)
                .firstWhere((DiffEditorPane pane) => !pane.isOriginal);
        // `shouldRenderGutterMenu = renderGutterMenu` while the modified editor is
        // writable; the old revert arrows need `!renderGutterMenu`.
        expect(modifiedPane().showRevertGutterMenu, isTrue);
        expect(modifiedPane().showRevertButtons, isFalse);

        handle.update(handle.value.copyWith(renderGutterMenu: false));
        await tester.pump();
        expect(modifiedPane().showRevertGutterMenu, isFalse);
        expect(modifiedPane().showRevertButtons, isTrue);

        // `shouldRenderOldRevertArrows = renderMarginRevertIcon &&
        // renderSideBySide && !readOnly && !renderGutterMenu`.
        handle.update(handle.value.copyWith(renderMarginRevertIcon: false));
        await tester.pump();
        expect(modifiedPane().showRevertButtons, isFalse);
      },
    );
  });

  group('accessibilityVerbose (diffEditorEditors.ts _updateAriaLabel)', () {
    testWidgets('is pushed through the handle', (WidgetTester tester) async {
      final DiffEditorOptionsHandle handle = DiffEditorOptionsHandle(
        options: DiffEditorOptions(),
      );
      addTearDown(handle.dispose);
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: 'a\nc',
            modifiedText: 'a\nb\nc',
            diffOptionsHandle: handle,
          ),
        ),
      );
      await tester.pump();
      expect(_semanticsWithLabelContaining('Alt+F1'), findsNothing);
      expect(_semanticsWithLabelContaining('Diff, plaintext'), findsWidgets);

      handle.update(handle.value.copyWith(accessibilityVerbose: true));
      await tester.pump();
      expect(
        _semanticsWithLabelContaining(diffAccessibilityNavigationTip.trim()),
        findsWidgets,
      );

      handle.update(handle.value.copyWith(accessibilityVerbose: false));
      await tester.pump();
      expect(_semanticsWithLabelContaining('Alt+F1'), findsNothing);
    });
  });

  group('onlyShowAccessibleDiffViewer (diffEditorWidget.ts)', () {
    testWidgets('forces the viewer open through the handle', (
      WidgetTester tester,
    ) async {
      final DiffEditorOptionsHandle handle = DiffEditorOptionsHandle(
        options: DiffEditorOptions(),
      );
      addTearDown(handle.dispose);
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: 'a\nc',
            modifiedText: 'a\nb\nc',
            diffOptionsHandle: handle,
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(DiffAccessibleViewer), findsNothing);

      handle.update(handle.value.copyWith(onlyShowAccessibleDiffViewer: true));
      await tester.pump();
      expect(find.byType(DiffAccessibleViewer), findsOneWidget);

      // Back to the ordinary panes.
      handle.update(handle.value.copyWith(onlyShowAccessibleDiffViewer: false));
      await tester.pump();
      expect(find.byType(DiffAccessibleViewer), findsNothing);
      expect(find.byType(DiffEditorPane), findsWidgets);
    });
  });

  group('diffWordWrap (wordWrapOverride1)', () {
    testWidgets('is applied to both inner editors through the handle', (
      WidgetTester tester,
    ) async {
      final DiffEditorOptionsHandle handle = DiffEditorOptionsHandle(
        options: DiffEditorOptions(),
      );
      addTearDown(handle.dispose);
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: 'a\nc',
            modifiedText: 'a\nb\nc',
            renderSideBySide: false,
            diffOptionsHandle: handle,
          ),
        ),
      );
      await tester.pump();
      expect(
        tester
            .widget<DiffEditorPane>(find.byType(DiffEditorPane))
            .controller
            .options
            .wordWrap,
        MonacoWordWrap.off,
      );

      handle.update(handle.value.copyWith(diffWordWrap: DiffWordWrap.on));
      await tester.pump();
      expect(
        tester
            .widget<DiffEditorPane>(find.byType(DiffEditorPane))
            .controller
            .options
            .wordWrap,
        MonacoWordWrap.on,
      );

      handle.update(handle.value.copyWith(diffWordWrap: DiffWordWrap.off));
      await tester.pump();
      expect(
        tester
            .widget<DiffEditorPane>(find.byType(DiffEditorPane))
            .controller
            .options
            .wordWrap,
        MonacoWordWrap.off,
      );
    });
  });

  group('sash (enableSplitViewResizing / splitViewDefaultRatio)', () {
    Finder sash() => find.byKey(const ValueKey<String>('diff-sash'));

    testWidgets('splitViewDefaultRatio and enableSplitViewResizing push', (
      WidgetTester tester,
    ) async {
      final DiffEditorOptionsHandle handle = DiffEditorOptionsHandle(
        options: DiffEditorOptions(),
      );
      addTearDown(handle.dispose);
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: 'a\nc',
            modifiedText: 'a\nb\nc',
            useInlineViewWhenSpaceIsLimited: false,
            diffOptionsHandle: handle,
          ),
          width: 1000,
        ),
      );
      await tester.pump();
      // `SashLayout._computeSashLeft`: ratio * contentWidth (1000 - 30 ruler).
      final double half = tester.getTopLeft(sash()).dx;
      expect(half, (0.5 * (1000 - 30)).floorToDouble());

      handle.update(handle.value.copyWith(splitViewDefaultRatio: 0.7));
      await tester.pump();
      expect(tester.getTopLeft(sash()).dx, (0.7 * (1000 - 30)).floorToDouble());

      // `enableSplitViewResizing: false` pins the split at the default ratio:
      // the sash is no longer a drag target (`_buildSash` returns a plain box).
      expect(tester.widget(sash()).runtimeType, GestureDetector);
      handle.update(handle.value.copyWith(enableSplitViewResizing: false));
      await tester.pump();
      expect(tester.widget(sash()).runtimeType, SizedBox);
      expect(tester.getTopLeft(sash()).dx, (0.7 * (1000 - 30)).floorToDouble());
    });
  });

  group('inline view options (hideOriginalLineNumbers / compactMode)', () {
    testWidgets(
      'hideOriginalLineNumbers pushed through the handle re-renders the '
      'deleted-code margin in place',
      (WidgetTester tester) async {
        // `diffEditorOptions.ts`: `inlineViewHideOriginalLineNumbers =
        // hideOriginalLineNumbers || compactMode` is a DiffEditorOptions
        // observable read by the inline view; `diffEditorWidget.ts`
        // `updateOptions` only forwards to the shared options object, so the
        // deleted-code margin drops its original line numbers without
        // recomputing the diff or rebuilding the widget.
        final DiffEditorOptionsHandle handle = DiffEditorOptionsHandle(
          options: DiffEditorOptions(),
        );
        addTearDown(handle.dispose);
        int updates = 0;
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: 'a\nold\nc',
              modifiedText: 'a\nc',
              diffOptionsHandle: handle,
              onDidUpdateDiff: () => updates++,
            ),
          ),
        );
        await tester.pump();
        expect(updates, 1);
        final Element element = tester.element(find.byType(SemiDiffEditor));
        // Default: the removed row shows its original line number.
        expect(
          find.byKey(
            const ValueKey<String>(
              'diff-deleted-code-number-diff-deleted-code-0-0',
            ),
          ),
          findsOneWidget,
        );

        handle.update(handle.value.copyWith(hideOriginalLineNumbers: true));
        await tester.pump();
        await tester.pump();
        expect(tester.element(find.byType(SemiDiffEditor)), same(element));
        expect(updates, 1, reason: 'hideOriginalLineNumbers is render-only');
        expect(
          tester
              .widget<DiffEditorPane>(find.byType(DiffEditorPane))
              .projection
              .deletedCodeZones
              .single
              .hideOriginalLineNumbers,
          isTrue,
        );
        expect(
          find.byKey(
            const ValueKey<String>(
              'diff-deleted-code-number-diff-deleted-code-0-0',
            ),
          ),
          findsNothing,
        );

        // Back off: the numbers return without a recompute.
        handle.update(handle.value.copyWith(hideOriginalLineNumbers: false));
        await tester.pump();
        await tester.pump();
        expect(updates, 1);
        expect(
          find.byKey(
            const ValueKey<String>(
              'diff-deleted-code-number-diff-deleted-code-0-0',
            ),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'compactMode pushed through the handle implies hiding the original '
      'line numbers and re-renders in place',
      (WidgetTester tester) async {
        // `inlineViewHideOriginalLineNumbers = hideOriginalLineNumbers ||
        // compactMode`: compactMode alone hides the inline deleted-code
        // numbers.
        final DiffEditorOptionsHandle handle = DiffEditorOptionsHandle(
          options: DiffEditorOptions(),
        );
        addTearDown(handle.dispose);
        int updates = 0;
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: 'a\nold\nc',
              modifiedText: 'a\nc',
              diffOptionsHandle: handle,
              onDidUpdateDiff: () => updates++,
            ),
          ),
        );
        await tester.pump();
        expect(updates, 1);
        expect(
          find.byKey(
            const ValueKey<String>(
              'diff-deleted-code-number-diff-deleted-code-0-0',
            ),
          ),
          findsOneWidget,
        );

        handle.update(handle.value.copyWith(compactMode: true));
        await tester.pump();
        await tester.pump();
        expect(updates, 1, reason: 'compactMode does not recompute the diff');
        expect(
          tester
              .widget<DiffEditorPane>(find.byType(DiffEditorPane))
              .projection
              .deletedCodeZones
              .single
              .hideOriginalLineNumbers,
          isTrue,
        );
        expect(
          find.byKey(
            const ValueKey<String>(
              'diff-deleted-code-number-diff-deleted-code-0-0',
            ),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
