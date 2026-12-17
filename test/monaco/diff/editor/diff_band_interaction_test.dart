// Collapsed unchanged-region band interactions:
//
//   * double-click on the label unfolds the run (upstream
//     `CollapsedCodeOverlayWidget`: `diff.hiddenLines.expandAll`,
//     "Double click to unfold"); single tap still unfolds after Flutter's
//     double-tap timeout;
//   * dragging the top/bottom strips reveals/hides lines continuously
//     (`visibleLineCountTop` / `visibleLineCountBottom` in upstream's
//     `mousemove` handlers);
//   * `persistentCollapseControl` keeps a "Collapse unchanged lines" control
//     after full reveal (upstream `variant: 'compact'` disclosure toggle) and
//     tapping it folds the run again.
//
// The read-only `SemiDiffEditor` and `EditableDiffEditor` bands share the same
// semantics; both are covered here.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

import 'editable_diff_test_helpers.dart';

Widget _diffHost(Widget child, {double width = 800, double height = 400}) =>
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

Widget _editableHost(Widget child, {double height = 900}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 900, height: height, child: child),
  ),
);

Finder _keyPrefix(String prefix) => find.byWidgetPredicate(
  (Widget widget) =>
      widget.key is ValueKey<String> &&
      (widget.key! as ValueKey<String>).value.startsWith(prefix),
);

/// Reads `N hidden lines` from the first band label.
int _hiddenCount(WidgetTester tester) {
  final String data = tester
      .widget<Text>(find.textContaining('hidden lines').first)
      .data!;
  final Match? match = RegExp(r'^(\d+) hidden lines$').firstMatch(data);
  expect(
    match,
    isNotNull,
    reason: 'band label should be "N hidden lines": $data',
  );
  return int.parse(match!.group(1)!);
}

int _rowCount(WidgetTester tester, int pane) => tester
    .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
    .elementAt(pane)
    .document
    .getLineCount();

/// 40 lines: line 1 and line 40 changed; the run hides `same4`..`same35`
/// (32 hidden rows, fold `4-36`, key line 2).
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

/// 120 lines with changes at 1 and 120. With context 3 the single hidden
/// window is lines 5..116 (112 rows): enough content to scroll and to test the
/// lower scroll anchor while dragging the bottom strip.
List<String> _longOriginal() => <String>[
  for (int i = 1; i <= 120; i++)
    if (i == 1)
      'changed original 1'
    else if (i == 120)
      'changed original 120'
    else
      'orig $i',
];

List<String> _longModified() => <String>[
  for (int i = 1; i <= 120; i++)
    if (i == 1)
      'changed modified 1'
    else if (i == 120)
      'changed modified 120'
    else
      'orig $i',
];

void main() {
  setUp(() {
    clearFontMeasurementCache();
    // A surface tall/wide enough for the 900px-tall hosts and 1000px-wide diff
    // layout below (the default test surface is 800x600).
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

  testWidgets(
    'SemiDiffEditor: double-clicking the band label unfolds the run',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        _diffHost(
          SemiDiffEditor(
            originalText: _original40().join('\n'),
            modifiedText: _modified40().join('\n'),
            hideUnchangedRegions: true,
            useInlineViewWhenSpaceIsLimited: false,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('32 hidden lines'), findsNWidgets(2));
      expect(_rowCount(tester, 0), 9);

      final Finder label = find.text('32 hidden lines').first;
      await tester.tap(label);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(label);
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('hidden lines'), findsNothing);
      expect(_rowCount(tester, 0), 40);
      expect(_rowCount(tester, 1), 40);
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SemiDiffEditor: dragging the top strip reveals lines continuously and keeps panes aligned',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        _diffHost(
          SemiDiffEditor(
            originalText: _original40().join('\n'),
            modifiedText: _modified40().join('\n'),
            hideUnchangedRegions: true,
            useInlineViewWhenSpaceIsLimited: false,
          ),
        ),
      );
      await tester.pump();
      expect(_hiddenCount(tester), 32);
      expect(_rowCount(tester, 0), 9);

      await tester.drag(
        _keyPrefix('diff-reveal-above-original-'),
        const Offset(0, 80),
      );
      await tester.pump();
      await tester.pump();

      // The strip maps pixels to lines (lineHeight ~20): 80px reveals 3-4 rows
      // in one continuous drag without unfolding the whole run.
      final int hidden = _hiddenCount(tester);
      final int revealed = 32 - hidden;
      expect(revealed, inInclusiveRange(2, 5));
      expect(_rowCount(tester, 0), 9 + revealed);
      expect(_rowCount(tester, 1), 9 + revealed);
      // Top context (`same1`..`same3`) and the revealed rows sit above the
      // unchanged band; the band still aligns on both panes.
      final List<MonacoEditorView> views = tester
          .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
          .toList();
      expect(views[0].document.getLineContent(2), 'same1');
      expect(
        views[0].document.getLineContent(1 + 3 + revealed),
        'same${3 + revealed}',
      );
      expect(
        views[1].document.getLineContent(1 + 3 + revealed),
        'same${3 + revealed}',
      );
      final Rect originalBand = tester.getRect(
        find.byKey(const ValueKey<String>('diff-unchanged-band-original')),
      );
      final Rect modifiedBand = tester.getRect(
        find.byKey(const ValueKey<String>('diff-unchanged-band-modified')),
      );
      expect(originalBand.top, modifiedBand.top);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SemiDiffEditor: dragging the bottom strip reveals from the bottom and anchors the scroll',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _diffHost(
          SemiDiffEditor(
            originalText: _longOriginal().join('\n'),
            modifiedText: _longModified().join('\n'),
            hideUnchangedRegions: true,
            useInlineViewWhenSpaceIsLimited: false,
            scrollState: scroll,
          ),
          height: 170,
        ),
      );
      await tester.pump();
      expect(_hiddenCount(tester), 112);
      expect(scroll.scrollTop, 0);

      await tester.drag(
        find.byKey(const ValueKey<String>('diff-reveal-below-original-1')),
        const Offset(0, -80),
      );
      await tester.pump();
      await tester.pump();

      final int hidden = _hiddenCount(tester);
      final int revealed = 112 - hidden;
      expect(revealed, inInclusiveRange(2, 5));
      // Revealing below inserts rows under the band: the shared scroll offset
      // moves down with them (`_runWithLowerScrollAnchor`).
      expect(scroll.scrollTop, greaterThan(0));
      expect(_rowCount(tester, 0), _rowCount(tester, 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SemiDiffEditor: persistentCollapseControl keeps a Collapse control after reveal',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        _diffHost(
          SemiDiffEditor(
            originalText: _original40().join('\n'),
            modifiedText: _modified40().join('\n'),
            hideUnchangedRegions: true,
            persistentCollapseControl: true,
            useInlineViewWhenSpaceIsLimited: false,
          ),
          height: 900,
        ),
      );
      await tester.pump();
      expect(find.text('32 hidden lines'), findsNWidgets(2));
      expect(find.text('Collapse unchanged lines'), findsNothing);

      // The first top-strip click reveals the default `revealLineCount` (20)
      // and leaves 12; the second one fully reveals the run (top reveals do
      // not move the scroll), and the persistent control takes the band's
      // place.
      await tester.tap(_keyPrefix('diff-reveal-above-original-'));
      await tester.pump();
      expect(find.text('12 hidden lines'), findsNWidgets(2));
      expect(find.text('Collapse unchanged lines'), findsNothing);
      await tester.tap(_keyPrefix('diff-reveal-above-original-'));
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('hidden lines'), findsNothing);
      expect(find.text('Collapse unchanged lines'), findsNWidgets(2));
      expect(_rowCount(tester, 0), 40);
      expect(
        find.byKey(const ValueKey<String>('diff-unchanged-band-original')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('diff-unchanged-band-modified')),
        findsOneWidget,
      );
      // A persistent control has no top/bottom reveal strips.
      expect(_keyPrefix('diff-reveal-above-'), findsNothing);

      // Tapping the control folds the run again (single tap resolves after the
      // label's double-tap timeout).
      await tester.tap(
        find.byKey(const ValueKey<String>('diff-unchanged-band-original')),
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(find.text('32 hidden lines'), findsNWidgets(2));
      expect(find.text('Collapse unchanged lines'), findsNothing);
      expect(_rowCount(tester, 0), 9);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('EditableDiff: double-clicking the band label unfolds the run', (
    WidgetTester tester,
  ) async {
    await useTallDiffSurface(tester);
    final MonacoEditorController original = MonacoEditorController(
      text: _original40().join('\n'),
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: _modified40().join('\n'),
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);

    await tester.pumpWidget(
      _editableHost(
        EditableDiffEditor(
          originalController: original,
          modifiedController: modified,
          hideUnchangedRegions: true,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('32 hidden lines'), findsNWidgets(2));
    expect(editableDiffFoldRanges(tester, 0), <String>['4-36']);

    await doubleTapInDiffBand(
      tester,
      viewport: 0,
      finder: find.text('32 hidden lines').first,
    );

    expect(find.textContaining('hidden lines'), findsNothing);
    expect(editableDiffFoldRanges(tester, 0), isEmpty);
    expect(editableDiffFoldRanges(tester, 1), isEmpty);
    expect(editableDiffVisibleRowTexts(tester), contains('same4'));
    expect(editableDiffVisibleRowTexts(tester), contains('same35'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'EditableDiff: dragging the top strip reveals lines continuously on both panes',
    (WidgetTester tester) async {
      await useTallDiffSurface(tester);
      final MonacoEditorController original = MonacoEditorController(
        text: _original40().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modified40().join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);

      await tester.pumpWidget(
        _editableHost(
          EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
            hideUnchangedRegions: true,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('32 hidden lines'), findsNWidgets(2));
      expect(editableDiffFoldRanges(tester, 0), <String>['4-36']);

      await dragInDiffBand(
        tester,
        viewport: 0,
        finder: _keyPrefix('editable-diff-reveal-above-original-'),
        offset: const Offset(0, 80),
      );
      await tester.pump();

      final int hidden = _hiddenCount(tester);
      final int revealed = 32 - hidden;
      expect(revealed, inInclusiveRange(2, 5));
      // Both panes stay folded on the same rows: fold start moves down by the
      // revealed rows (`4 + revealed`), the end stays at line 36.
      expect(editableDiffFoldRanges(tester, 0), <String>['${4 + revealed}-36']);
      expect(editableDiffFoldRanges(tester, 1), <String>['${4 + revealed}-36']);
      expect(editableDiffVisibleRowTexts(tester), contains('same$revealed'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'EditableDiff: persistentCollapseControl keeps a Collapse control and folds back',
    (WidgetTester tester) async {
      await useTallDiffSurface(tester);
      final MonacoEditorController original = MonacoEditorController(
        text: _original40().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _modified40().join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);

      await tester.pumpWidget(
        _editableHost(
          EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
            hideUnchangedRegions: true,
            persistentCollapseControl: true,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('32 hidden lines'), findsNWidgets(2));
      expect(find.text('Collapse unchanged lines'), findsNothing);

      // `diffEditor.showAllUnchangedRegions` unfolds every run; the persistent
      // disclosure control stays in place of the band.
      expect(
        original.executeCommand('diffEditor.showAllUnchangedRegions'),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('hidden lines'), findsNothing);
      expect(find.text('Collapse unchanged lines'), findsNWidgets(2));
      expect(editableDiffFoldRanges(tester, 0), isEmpty);
      expect(editableDiffVisibleRowTexts(tester), contains('same4'));
      expect(editableDiffVisibleRowTexts(tester), contains('same35'));

      // Tapping the control folds the run again.
      await tapInDiffBand(
        tester,
        viewport: 0,
        finder: find.text('Collapse unchanged lines').first,
      );
      expect(find.text('32 hidden lines'), findsNWidgets(2));
      expect(find.text('Collapse unchanged lines'), findsNothing);
      expect(editableDiffFoldRanges(tester, 0), <String>['4-36']);
      expect(editableDiffFoldRanges(tester, 1), <String>['4-36']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'EditableDiff: dragging the bottom strip reveals from the bottom and anchors the scroll',
    (WidgetTester tester) async {
      await useTallDiffSurface(tester);
      final MonacoEditorController original = MonacoEditorController(
        text: _longOriginal().join('\n'),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: _longModified().join('\n'),
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);

      await tester.pumpWidget(
        _editableHost(
          EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
            hideUnchangedRegions: true,
            scrollState: scroll,
          ),
          height: 200,
        ),
      );
      await tester.pump();
      expect(_hiddenCount(tester), 112);

      final List<ViewLayout> before = <ViewLayout>[
        editableDiffLayoutAt(tester, 0),
        editableDiffLayoutAt(tester, 1),
      ];
      expect(before[0].scrollTop, 0);

      await dragInDiffBand(
        tester,
        viewport: 0,
        finder: find.byKey(
          const ValueKey<String>('editable-diff-reveal-below-original-2'),
        ),
        offset: const Offset(0, -80),
      );
      await tester.pump();

      final int hidden = _hiddenCount(tester);
      final int revealed = 112 - hidden;
      expect(revealed, inInclusiveRange(2, 5));
      // The lower scroll anchor moved the shared offset down with the inserted
      // rows, so the content below the region stays steady.
      expect(scroll.scrollTop, greaterThan(0));
      expect(editableDiffFoldRanges(tester, 0), hasLength(1));
      expect(editableDiffFoldRanges(tester, 1), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );
}
