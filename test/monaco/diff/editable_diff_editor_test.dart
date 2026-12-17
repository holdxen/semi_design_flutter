import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_lines_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_layout.dart';

ViewLayout _layoutAt(WidgetTester tester, int viewport) {
  final dynamic state = tester.state(find.byType(EditorViewport).at(viewport));
  return state.debugLayout as ViewLayout;
}

List<EditorLineSlot> _lineSlotsAt(WidgetTester tester, int viewport) {
  final List<EditorLineSlot> slots =
      tester
          .widgetList<EditorLineSlot>(
            find.descendant(
              of: find.byType(EditorViewport).at(viewport),
              matching: find.byType(EditorLineSlot),
            ),
          )
          .toList()
        ..sort(
          (EditorLineSlot a, EditorLineSlot b) =>
              a.offsetY.compareTo(b.offsetY),
        );
  return slots;
}

List<String> _rowTextsAt(WidgetTester tester, int viewport) => <String>[
  for (final EditorLineWidget row in tester.widgetList<EditorLineWidget>(
    find.descendant(
      of: find.byType(EditorViewport).at(viewport),
      matching: find.byType(EditorLineWidget),
    ),
  ))
    row.line.text,
];

void main() {
  testWidgets('inline hunk controls apply a side', (WidgetTester tester) async {
    final MonacoEditorController original = MonacoEditorController(
      text: 'a\nb',
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: 'a\nc',
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 700,
          height: 300,
          child: EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
          ),
        ),
      ),
    );
    await tester.pump();
    final Finder modifiedButton = find.byKey(
      const ValueKey<String>('editable-diff-inline-modified-0'),
    );
    expect(modifiedButton, findsOneWidget);
    await tester.tap(modifiedButton);
    await tester.pump();
    expect(original.value, 'a\nc');
  });

  testWidgets('accepting an inserted hunk left removes the added line', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original = MonacoEditorController(text: 'a');
    final MonacoEditorController modified = MonacoEditorController(
      text: 'a\nb',
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 700,
          height: 300,
          child: EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('editable-diff-accept-left')),
    );
    await tester.pump();
    expect(modified.value, 'a');
  });

  testWidgets('swapping controllers keeps external controllers owned by host', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController a = MonacoEditorController(text: 'a');
    final MonacoEditorController b = MonacoEditorController(text: 'b');
    final MonacoEditorController c = MonacoEditorController(text: 'c');
    final MonacoEditorController d = MonacoEditorController(text: 'd');
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    addTearDown(c.dispose);
    addTearDown(d.dispose);

    Widget host(
      MonacoEditorController original,
      MonacoEditorController modified,
    ) {
      return MaterialApp(
        home: SizedBox(
          width: 700,
          height: 300,
          child: EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
          ),
        ),
      );
    }

    await tester.pumpWidget(host(a, b));
    await tester.pump();
    await tester.pumpWidget(host(c, d));
    await tester.pump();
    a.value = 'still usable';
    b.value = 'still usable';
    expect(a.value, 'still usable');
    expect(b.value, 'still usable');
  });

  testWidgets('hideUnchangedRegions folds unchanged line runs', (
    WidgetTester tester,
  ) async {
    // 22 lines with a change at each end: the 20-line unchanged run keeps
    // `contextLineCount` (3) lines on both sides, so rows 4..17 (`same4`..
    // `same17`, model lines 5..18) collapse per upstream
    // `UnchangedRegion.fromDiffs`. Both panes fold the same window: fold
    // `4-18` hides lines 5..18 and the band sits after line 4.
    final List<String> unchanged = <String>[
      for (int i = 1; i <= 20; i++) 'same$i',
    ];
    final MonacoEditorController original = MonacoEditorController(
      text: <String>['a', ...unchanged, 'z'].join('\n'),
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: <String>['a2', ...unchanged, 'z2'].join('\n'),
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 700,
          height: 300,
          child: EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
            hideUnchangedRegions: true,
          ),
        ),
      ),
    );
    await tester.pump();
    final List<String> visibleRows = <String>[
      for (final EditorLineWidget row in tester.widgetList<EditorLineWidget>(
        find.byType(EditorLineWidget),
      ))
        row.line.text,
    ];
    // Context lines at both ends stay visible; the middle is hidden.
    expect(visibleRows, contains('same1'));
    expect(visibleRows, contains('same3'));
    expect(visibleRows, isNot(contains('same4')));
    expect(visibleRows, isNot(contains('same17')));
    expect(visibleRows, contains('same18'));
    expect(find.text('14 hidden lines'), findsNWidgets(2));
  });

  testWidgets('toolbar toggle shows and hides unchanged regions', (
    WidgetTester tester,
  ) async {
    // Same 22-line fixture as above: the 20-line unchanged run collapses to a
    // 14-line hidden window (lines 5..18) when the toggle turns folding on.
    final List<String> unchanged = <String>[
      for (int i = 1; i <= 20; i++) 'same$i',
    ];
    final MonacoEditorController original = MonacoEditorController(
      text: <String>['a', ...unchanged, 'z'].join('\n'),
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: <String>['a2', ...unchanged, 'z2'].join('\n'),
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 700,
          height: 300,
          child: EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
          ),
        ),
      ),
    );
    await tester.pump();
    List<String> visibleRows() => <String>[
      for (final EditorLineWidget row in tester.widgetList<EditorLineWidget>(
        find.byType(EditorLineWidget),
      ))
        row.line.text,
    ];
    expect(visibleRows(), contains('same4'));
    expect(find.textContaining('hidden lines'), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey<String>('editable-diff-toggle-unchanged')),
    );
    await tester.pump();
    expect(visibleRows(), isNot(contains('same4')));
    expect(visibleRows(), isNot(contains('same5')));
    expect(find.text('14 hidden lines'), findsNWidgets(2));

    await tester.tap(
      find.byKey(const ValueKey<String>('editable-diff-toggle-unchanged')),
    );
    await tester.pump();
    expect(visibleRows(), contains('same4'));
    expect(visibleRows(), contains('same5'));
    expect(find.textContaining('hidden lines'), findsNothing);
  });

  testWidgets('aligned preview shows SemiDiffEditor and can return to edit', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original = MonacoEditorController(
      text: 'a\nb',
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: 'a\nc',
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 700,
          height: 300,
          child: EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('editable-diff-toggle-aligned')),
    );
    await tester.pump();
    expect(find.byType(SemiDiffEditor), findsOneWidget);
    expect(find.byType(SemiCodeEditor), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey<String>('editable-diff-toggle-aligned')),
    );
    await tester.pump();
    expect(find.byType(SemiDiffEditor), findsNothing);
    expect(find.byType(SemiCodeEditor), findsNWidgets(2));
  });

  testWidgets('editable diff renders two editors and changed line tints', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original = MonacoEditorController(
      text: 'a\nb',
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: 'a\nc',
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 700,
          height: 300,
          child: EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(SemiCodeEditor), findsNWidgets(2));

    final Iterable<EditorLayerStackView> stacks = tester
        .widgetList<EditorLayerStackView>(find.byType(EditorLayerStackView));
    final bool hasLineTint = stacks.any(
      (EditorLayerStackView stack) =>
          stack.layers.whereType<EditorContentDecorationsLayer>().any(
            (EditorContentDecorationsLayer layer) => layer.decorations.any(
              (EditorDecoration d) => d.kind == EditorDecorationKind.line,
            ),
          ),
    );
    expect(hasLineTint, isTrue);

    expect(find.text('差异 1/1'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('editable-diff-accept-left')),
    );
    await tester.pump();
    expect(modified.value, 'a\nb');
    expect(find.text('无差异'), findsOneWidget);

    modified.value = 'a\ncc';
    await tester.pump();
    expect(modified.value, 'a\ncc');
    await tester.tap(
      find.byKey(const ValueKey<String>('editable-diff-all-right')),
    );
    await tester.pump();
    expect(original.value, 'a\ncc');
  });

  testWidgets('hunk navigation scrolls into view and controls avoid the text', (
    WidgetTester tester,
  ) async {
    final List<String> originalLines = <String>[
      for (int i = 1; i <= 80; i++) 'line $i',
    ];
    final List<String> modifiedLines = List<String>.of(originalLines)
      ..[4] = 'line five changed'
      ..[59] = 'line sixty changed';
    final MonacoEditorController original = MonacoEditorController(
      text: originalLines.join('\n'),
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: modifiedLines.join('\n'),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(original.dispose);
    addTearDown(modified.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 700,
          height: 300,
          child: EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
            scrollState: scroll,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('差异 1/2'), findsOneWidget);

    final Finder inlineButton = find.byKey(
      const ValueKey<String>('editable-diff-inline-modified-0'),
    );
    expect(inlineButton, findsOneWidget);
    final Finder editorView = find.byType(MonacoEditorView).last;
    final Rect editorRect = tester.getRect(editorView);
    final MonacoEditorView view = tester.widget<MonacoEditorView>(editorView);
    expect(
      tester.getRect(inlineButton).left,
      greaterThanOrEqualTo(editorRect.left + view.metrics.charWidth - 0.5),
      reason: 'inline hunk controls sit past the line text',
    );

    await tester.tap(find.byKey(const ValueKey<String>('editable-diff-next')));
    await tester.pump();
    await tester.pump();
    expect(find.text('差异 2/2'), findsOneWidget);
    expect(scroll.scrollTop, greaterThan(0));
  });

  testWidgets(
    'inserted lines become diffSpacer view zones on the shorter pane',
    (WidgetTester tester) async {
      final MonacoEditorController original = MonacoEditorController(
        text: 'a\nc',
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: 'a\nb\nc',
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 700,
            height: 300,
            child: EditableDiffEditor(
              originalController: original,
              modifiedController: modified,
            ),
          ),
        ),
      );
      await tester.pump();

      final ViewLayout originalLayout = _layoutAt(tester, 0);
      final ViewLayout modifiedLayout = _layoutAt(tester, 1);
      final double lh = originalLayout.defaultLineHeight;
      expect(modifiedLayout.defaultLineHeight, lh);

      // The original pane has a spacer after model line 1 for the modified-only
      // line 2; the modified pane needs none.
      final ResolvedViewZone spacer = originalLayout.resolvedZones.single;
      expect(spacer.id, 'diffSpacer:original:1');
      expect(spacer.spec.kind, ViewZoneKind.diffSpacer);
      expect(spacer.spec.hitPolicy, ViewZoneHitPolicy.capture);
      expect(spacer.spec.showInHiddenAreas, isTrue);
      expect(spacer.afterViewLine, 1);
      expect(spacer.height, lh);
      expect(modifiedLayout.resolvedZones, isEmpty);

      // 'c' (original line 2) and 'c' (modified line 3) sit at the same y.
      expect(originalLayout.lineTop(2), 2 * lh);
      expect(modifiedLayout.lineTop(3), 2 * lh);
      expect(originalLayout.lineTop(2), modifiedLayout.lineTop(3));

      // Rows: the original pane has no empty spacer row, it simply skips a row.
      expect(
        _lineSlotsAt(tester, 0).map((EditorLineSlot s) => s.offsetY).toList(),
        <double>[0, 2 * lh],
      );
      expect(
        _lineSlotsAt(tester, 1).map((EditorLineSlot s) => s.offsetY).toList(),
        <double>[0, lh, 2 * lh],
      );
      expect(_rowTextsAt(tester, 0), <String>['a', 'c']);
      expect(_rowTextsAt(tester, 1), <String>['a', 'b', 'c']);
    },
  );

  testWidgets(
    'deleted lines become diffSpacer view zones on the modified pane',
    (WidgetTester tester) async {
      final MonacoEditorController original = MonacoEditorController(
        text: 'a\nb\nc',
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: 'a\nc',
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 700,
            height: 300,
            child: EditableDiffEditor(
              originalController: original,
              modifiedController: modified,
            ),
          ),
        ),
      );
      await tester.pump();

      final ViewLayout originalLayout = _layoutAt(tester, 0);
      final ViewLayout modifiedLayout = _layoutAt(tester, 1);
      final double lh = originalLayout.defaultLineHeight;
      expect(originalLayout.resolvedZones, isEmpty);
      final ResolvedViewZone spacer = modifiedLayout.resolvedZones.single;
      expect(spacer.id, 'diffSpacer:modified:1');
      expect(spacer.afterViewLine, 1);
      expect(spacer.height, lh);
      expect(originalLayout.lineTop(3), 2 * lh);
      expect(modifiedLayout.lineTop(2), 2 * lh);
      expect(
        _lineSlotsAt(tester, 1).map((EditorLineSlot s) => s.offsetY).toList(),
        <double>[0, 2 * lh],
      );
      expect(_rowTextsAt(tester, 1), <String>['a', 'c']);
    },
  );

  testWidgets('clicking a diff spacer does not move the caret', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController original = MonacoEditorController(
      text: 'a\nc',
    );
    final MonacoEditorController modified = MonacoEditorController(
      text: 'a\nb\nc',
    );
    addTearDown(original.dispose);
    addTearDown(modified.dispose);
    original.setSelections(<Selection>[
      Selection.collapsed(const Position(2, 1)),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 700,
          height: 300,
          child: EditableDiffEditor(
            originalController: original,
            modifiedController: modified,
          ),
        ),
      ),
    );
    await tester.pump();

    final ViewLayout layout = _layoutAt(tester, 0);
    final ResolvedViewZone spacer = layout.resolvedZones.single;
    final Rect viewport = tester.getRect(find.byType(EditorViewport).at(0));
    // Click the middle of the spacer band on the original pane.
    await tester.tapAt(
      Offset(viewport.left + 10, viewport.top + spacer.top + spacer.height / 2),
    );
    await tester.pump();
    expect(original.primarySelection.getPosition(), const Position(2, 1));
    expect(modified.primarySelection.getPosition(), const Position(1, 1));
  });

  testWidgets('HC themes outline changed lines in EditableDiff', (
    WidgetTester tester,
  ) async {
    Future<void> pump(SemiCodeTheme theme) async {
      final MonacoEditorController original = MonacoEditorController(
        text: 'foo bar',
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: 'foo baz',
      );
      addTearDown(original.dispose);
      addTearDown(modified.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 600,
            height: 300,
            child: EditableDiffEditor(
              originalController: original,
              modifiedController: modified,
              theme: theme,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    List<SemiCodeEditor> editors() =>
        tester.widgetList<SemiCodeEditor>(find.byType(SemiCodeEditor)).toList();

    List<EditorDecoration> borders(SemiCodeEditor editor) => editor.decorations
        .where(
          (EditorDecoration d) => d.kind == EditorDecorationKind.bracketMatch,
        )
        .toList();

    // vs: no text-border colours, only the line tints.
    await pump(SemiCodeTheme.vs);
    expect(borders(editors()[0]), isEmpty);
    expect(borders(editors()[1]), isEmpty);

    // hc-black: removed/inserted text borders around changed lines.
    await pump(SemiCodeTheme.hcBlack);
    final List<EditorDecoration> originalBorders = borders(editors()[0]);
    final List<EditorDecoration> modifiedBorders = borders(editors()[1]);
    expect(originalBorders, isNotEmpty);
    expect(modifiedBorders, isNotEmpty);
    expect(
      originalBorders.every(
        (EditorDecoration d) => d.borderColor == const Color(0xFFFF008F),
      ),
      isTrue,
    );
    expect(
      modifiedBorders.every(
        (EditorDecoration d) => d.borderColor == const Color(0xFF33FF2E),
      ),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
}
