// Read-only `SemiDiffEditor` navigation and accessible diff viewer.
//
// Mirrors upstream `diffEditorWidget.ts` (`accessibleDiffViewerNext/Prev`,
// `goToDiff`) and `components/accessibleDiffViewer.ts`:
//
//   * F7 opens the viewer (and steps to the next group when already open);
//     Shift+F7 opens it and steps back;
//   * Alt+F5 / Alt+Shift+F5 (`workbench.action.compareEditor.nextChange` /
//     `previousChange`) jump directly between changes in the panes and centre
//     the target;
//   * the viewer shows `i/N: @@ -a,len +b,len @@`, removed rows before added
//     rows, 3 lines of context and Previous / Next / Close buttons;
//   * Up/Down select rows, Enter/Space or a tap reveals the row and closes the
//     viewer, Escape closes it.

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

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

/// 100 lines with single-line changes at lines 10 and 90 on both sides.
List<String> _modified100() => <String>[
  for (int i = 1; i <= 100; i++)
    if (i == 10) 'changed 10' else if (i == 90) 'changed 90' else 'orig $i',
];

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
  bool alt = false,
}) async {
  if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyDownEvent(key);
  await tester.sendKeyUpEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await tester.pump();
  await tester.pump();
}

/// Focuses a pane (so key events reach the diff editor's `Focus`) and returns
/// the shared scroll state.
Future<EditorScrollState> _pumpDiff(
  WidgetTester tester, {
  required String originalText,
  required String modifiedText,
  bool useInlineViewWhenSpaceIsLimited = false,
  bool showNavigationBar = true,
  double width = 800,
}) async {
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(scroll.dispose);
  await tester.pumpWidget(
    _host(
      SemiDiffEditor(
        originalText: originalText,
        modifiedText: modifiedText,
        scrollState: scroll,
        useInlineViewWhenSpaceIsLimited: useInlineViewWhenSpaceIsLimited,
        showNavigationBar: showNavigationBar,
      ),
      width: width,
    ),
  );
  await tester.pump();
  await tester.tap(find.byType(MonacoEditorView).first);
  await tester.pump();
  return scroll;
}

Finder _row(int index) =>
    find.byKey(ValueKey<String>('diff-review-row-$index'));

/// Texts of the editor rows currently built by the virtualised viewer.
List<String> _visibleEditorTexts(WidgetTester tester) => <String>[
  for (final EditorLineWidget row in tester.widgetList<EditorLineWidget>(
    find.byType(EditorLineWidget),
  ))
    row.line.text,
];

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets(
    'F7 opens the viewer, repeats step groups and Shift+F7 goes back',
    (WidgetTester tester) async {
      final String original = _lines(100).join('\n');
      await _pumpDiff(
        tester,
        originalText: original,
        modifiedText: _modified100().join('\n'),
      );

      await _press(tester, LogicalKeyboardKey.f7);
      await tester.pump();
      expect(find.byType(MonacoEditorView), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('diff-review-prev')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('diff-review-next')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('diff-review-close')),
        findsOneWidget,
      );
      // 100 lines with changes at 10 and 90 form two groups; the first opens at
      // the current change (index 0 -> line 10) with 3 context lines.
      expect(find.text('1/2: @@ -10,1 +10,1 @@'), findsOneWidget);
      expect(find.text('orig 7'), findsOneWidget);
      expect(find.text('orig 13'), findsOneWidget);
      expect(find.text('orig 6'), findsNothing);
      expect(find.text('orig 14'), findsNothing);

      // A second F7 while visible advances to the next group.
      await _press(tester, LogicalKeyboardKey.f7);
      expect(find.text('2/2: @@ -90,1 +90,1 @@'), findsOneWidget);
      expect(find.text('orig 90'), findsOneWidget);
      expect(find.text('changed 90'), findsOneWidget);
      expect(find.text('orig 87'), findsOneWidget);

      // Shift+F7 steps back one group.
      await _press(tester, LogicalKeyboardKey.f7, shift: true);
      expect(find.text('1/2: @@ -10,1 +10,1 @@'), findsOneWidget);

      // Escape closes the viewer and restores the panes.
      await _press(tester, LogicalKeyboardKey.escape);
      expect(
        find.byKey(const ValueKey<String>('diff-review-prev')),
        findsNothing,
      );
      expect(find.byType(MonacoEditorView), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('viewer Previous / Next / Close buttons drive the viewer', (
    WidgetTester tester,
  ) async {
    await _pumpDiff(
      tester,
      originalText: _lines(100).join('\n'),
      modifiedText: _modified100().join('\n'),
    );

    await _press(tester, LogicalKeyboardKey.f7);
    expect(find.text('1/2: @@ -10,1 +10,1 @@'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('diff-review-next')));
    await tester.pump();
    expect(find.text('2/2: @@ -90,1 +90,1 @@'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('diff-review-prev')));
    await tester.pump();
    expect(find.text('1/2: @@ -10,1 +10,1 @@'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('diff-review-close')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('diff-review-prev')),
      findsNothing,
    );
    expect(find.byType(MonacoEditorView), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('focus returns to the diff after the viewer closes', (
    WidgetTester tester,
  ) async {
    await _pumpDiff(
      tester,
      originalText: _lines(100).join('\n'),
      modifiedText: _modified100().join('\n'),
    );
    await _press(tester, LogicalKeyboardKey.f7);
    expect(find.text('1/2: @@ -10,1 +10,1 @@'), findsOneWidget);

    // Escape closes the viewer and hands focus back to the editor, so F7 works
    // again without tapping a pane first.
    await _press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(MonacoEditorView), findsNWidgets(2));
    await _press(tester, LogicalKeyboardKey.f7);
    expect(find.text('1/2: @@ -10,1 +10,1 @@'), findsOneWidget);

    // The Close button does the same.
    await tester.tap(find.byKey(const ValueKey<String>('diff-review-close')));
    await tester.pump();
    await tester.pump();
    await _press(tester, LogicalKeyboardKey.f7);
    expect(find.text('1/2: @@ -10,1 +10,1 @@'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'F7 opens at the current change and Enter reveals it in the editor',
    (WidgetTester tester) async {
      final EditorScrollState scroll = await _pumpDiff(
        tester,
        originalText: _lines(100).join('\n'),
        modifiedText: _modified100().join('\n'),
      );
      // Alt+F5 steps to the first change (line 10, clamped to the top) and then
      // to the second one (line 90) without opening the viewer.
      await _press(tester, LogicalKeyboardKey.f5, alt: true);
      expect(
        find.byKey(const ValueKey<String>('diff-review-prev')),
        findsNothing,
      );
      // Change 0 is at line 10, which already sits inside the 400px viewport:
      // centring only scrolls a couple of pixels, not down to the second one.
      expect(scroll.scrollTop, lessThan(40));
      await _press(tester, LogicalKeyboardKey.f5, alt: true);
      expect(scroll.scrollTop, greaterThan(0));

      // F7 opens at the current change (group 2).
      await _press(tester, LogicalKeyboardKey.f7);
      expect(find.text('2/2: @@ -90,1 +90,1 @@'), findsOneWidget);

      // Group 2 rows: header(0), unchanged 87(1), 88(2), 89(3), deleted 90(4),
      // added 90(5), unchanged 91(6), 92(7), 93(8). Down x5 selects the added row.
      for (int i = 0; i < 5; i++) {
        await _press(tester, LogicalKeyboardKey.arrowDown);
      }
      await _press(tester, LogicalKeyboardKey.enter);

      expect(
        find.byKey(const ValueKey<String>('diff-review-prev')),
        findsNothing,
      );
      expect(find.byType(MonacoEditorView), findsNWidgets(2));
      // Revealed in the centre of the viewport (upstream revealRangeInCenter).
      expect(scroll.scrollTop, greaterThan(0));
      expect(_visibleEditorTexts(tester), contains('changed 90'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('tapping a viewer row reveals the deleted original line', (
    WidgetTester tester,
  ) async {
    // Original lines 90 and 91 are deleted; the modified side has 98 lines.
    final List<String> original = _lines(100);
    final List<String> modified = <String>[
      for (int i = 1; i <= 100; i++)
        if (i != 90 && i != 91) 'orig $i',
    ];
    final EditorScrollState scroll = await _pumpDiff(
      tester,
      originalText: original.join('\n'),
      modifiedText: modified.join('\n'),
    );

    await _press(tester, LogicalKeyboardKey.f7);
    // One group: header(0), unchanged 87(1), 88(2), 89(3), deleted 90(4),
    // deleted 91(5), unchanged 92(6)... Tapping the deleted row reveals the
    // original line.
    expect(find.text('orig 90'), findsOneWidget);
    await tester.tap(_row(4));
    await tester.pump();
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('diff-review-prev')),
      findsNothing,
    );
    expect(scroll.scrollTop, greaterThan(0));
    expect(_visibleEditorTexts(tester), contains('orig 90'));
    expect(_visibleEditorTexts(tester), contains('orig 91'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping the header closes the viewer without scrolling', (
    WidgetTester tester,
  ) async {
    final EditorScrollState scroll = await _pumpDiff(
      tester,
      originalText: _lines(100).join('\n'),
      modifiedText: _modified100().join('\n'),
    );
    await _press(tester, LogicalKeyboardKey.f7);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await tester.tap(_row(0));
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('diff-review-prev')),
      findsNothing,
    );
    expect(scroll.scrollTop, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Alt+F5 / Alt+Shift+F5 step and centre changes with wrap-around',
    (WidgetTester tester) async {
      final EditorScrollState scroll = await _pumpDiff(
        tester,
        originalText: _lines(100).join('\n'),
        modifiedText: _modified100().join('\n'),
      );

      // Change 0 is at line 10, already inside the viewport: centring leaves
      // the offset near the top.
      await _press(tester, LogicalKeyboardKey.f5, alt: true);
      expect(scroll.scrollTop, lessThan(40));
      // Next change is at line 90 -> centred.
      await _press(tester, LogicalKeyboardKey.f5, alt: true);
      expect(scroll.scrollTop, greaterThan(0));
      // Wrapping forward returns to change 0 (line 10, near the top).
      await _press(tester, LogicalKeyboardKey.f5, alt: true);
      expect(scroll.scrollTop, lessThan(40));
      // Previous wraps back to the last change (line 90).
      await _press(tester, LogicalKeyboardKey.f5, alt: true, shift: true);
      expect(scroll.scrollTop, greaterThan(0));
      // Previous again returns to change 0.
      await _press(tester, LogicalKeyboardKey.f5, alt: true, shift: true);
      expect(scroll.scrollTop, lessThan(40));
      expect(find.byType(MonacoEditorView), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('viewer rows expose upstream ARIA labels', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _pumpDiff(
      tester,
      originalText: _lines(100).join('\n'),
      modifiedText: _modified100().join('\n'),
    );
    await _press(tester, LogicalKeyboardKey.f7);
    await tester.pump();

    expect(
      tester.getSemantics(_row(0)).label,
      'Difference 1 of 2: original line 10, 1 line changed, '
      'modified line 10, 1 line changed',
    );
    // Row 4 is the removed original line 10, row 5 the added modified line 10.
    expect(tester.getSemantics(_row(4)).label, '- orig 10 original line 10');
    expect(tester.getSemantics(_row(5)).label, '+ changed 10 modified line 10');
    expect(tester.getSemantics(_row(1)).label, 'orig 7 unchanged line 7');
    semantics.dispose();
  });

  testWidgets('the viewer works in the inline layout too', (
    WidgetTester tester,
  ) async {
    // Default width 800 <= 900 breakpoint -> inline layout.
    final EditorScrollState scroll = await _pumpDiff(
      tester,
      originalText: _lines(100).join('\n'),
      modifiedText: _modified100().join('\n'),
      useInlineViewWhenSpaceIsLimited: true,
    );
    expect(
      find.byKey(const ValueKey<String>('diff-gutter-unified')),
      findsOneWidget,
    );

    await _press(tester, LogicalKeyboardKey.f7);
    await _press(tester, LogicalKeyboardKey.f7);
    expect(find.text('2/2: @@ -90,1 +90,1 @@'), findsOneWidget);
    // Inline group 2: header(0), unchanged 87(1), 88(2), 89(3), deleted 90(4),
    // added 90(5)... Enter on the added row reveals it.
    for (int i = 0; i < 5; i++) {
      await _press(tester, LogicalKeyboardKey.arrowDown);
    }
    await _press(tester, LogicalKeyboardKey.enter);
    expect(
      find.byKey(const ValueKey<String>('diff-review-prev')),
      findsNothing,
    );
    expect(scroll.scrollTop, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('F7 is a no-op when the documents are identical', (
    WidgetTester tester,
  ) async {
    await _pumpDiff(
      tester,
      originalText: _lines(10).join('\n'),
      modifiedText: _lines(10).join('\n'),
    );
    await _press(tester, LogicalKeyboardKey.f7);
    expect(
      find.byKey(const ValueKey<String>('diff-review-prev')),
      findsNothing,
    );
    expect(find.byType(MonacoEditorView), findsNWidgets(2));
    // No changes: the navigation bar shows the empty state and no buttons.
    expect(find.text('无差异'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('diff-nav-next')), findsNothing);
    expect(find.byKey(const ValueKey<String>('diff-nav-viewer')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the navigation bar steps changes and opens the accessible viewer',
    (WidgetTester tester) async {
      final EditorScrollState scroll = await _pumpDiff(
        tester,
        originalText: _lines(100).join('\n'),
        modifiedText: _modified100().join('\n'),
      );
      expect(
        find.byKey(const ValueKey<String>('diff-navigation-bar')),
        findsOneWidget,
      );
      // Before any navigation no change is selected yet.
      expect(find.text('差异 0/2'), findsOneWidget);

      // Next selects change 0 (line 10, already near the top of the viewport).
      await tester.tap(find.byKey(const ValueKey<String>('diff-nav-next')));
      await tester.pump();
      await tester.pump();
      expect(find.text('差异 1/2'), findsOneWidget);
      expect(scroll.scrollTop, lessThan(40));

      // Next again selects change 1 (line 90) and centres it.
      await tester.tap(find.byKey(const ValueKey<String>('diff-nav-next')));
      await tester.pump();
      await tester.pump();
      expect(find.text('差异 2/2'), findsOneWidget);
      expect(scroll.scrollTop, greaterThan(0));

      // Previous steps back to change 0.
      await tester.tap(find.byKey(const ValueKey<String>('diff-nav-prev')));
      await tester.pump();
      await tester.pump();
      expect(find.text('差异 1/2'), findsOneWidget);

      // The viewer button opens the accessible diff viewer at the current change.
      await tester.tap(find.byKey(const ValueKey<String>('diff-nav-viewer')));
      await tester.pump();
      await tester.pump();
      expect(find.text('1/2: @@ -10,1 +10,1 @@'), findsOneWidget);
      // The bar gives way to the viewer while it is open.
      expect(
        find.byKey(const ValueKey<String>('diff-navigation-bar')),
        findsNothing,
      );

      // Closing the viewer restores the bar and keeps the current change.
      await tester.tap(find.byKey(const ValueKey<String>('diff-review-close')));
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('diff-navigation-bar')),
        findsOneWidget,
      );
      expect(find.text('差异 1/2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'showNavigationBar: false hides the bar but keeps keyboard navigation',
    (WidgetTester tester) async {
      await _pumpDiff(
        tester,
        originalText: _lines(100).join('\n'),
        modifiedText: _modified100().join('\n'),
        showNavigationBar: false,
      );
      expect(
        find.byKey(const ValueKey<String>('diff-navigation-bar')),
        findsNothing,
      );
      await _press(tester, LogicalKeyboardKey.f7);
      expect(find.text('1/2: @@ -10,1 +10,1 @@'), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(MonacoEditorView), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );
}
