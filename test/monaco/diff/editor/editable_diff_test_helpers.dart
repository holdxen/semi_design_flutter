// Shared helpers for the EditableDiff widget tests.
//
// Collapsed unchanged runs are rendered as `diffCollapsed` view zones. The
// viewport paints a zone child at `ResolvedViewZone.top - scrollTop` without a
// layout transform, so `tester.getRect` / `tester.tap` report the child's paint
// origin rather than its on-screen position. `tapInDiffBand` translates a
// child's local centre through the zone's resolved `offsetY` so taps land on
// the painted widget (which is also what real pointer hit-testing sees).

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_lines_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_layout.dart';

ViewLayout editableDiffLayoutAt(WidgetTester tester, int viewport) {
  final dynamic state = tester.state(find.byType(EditorViewport).at(viewport));
  return state.debugLayout as ViewLayout;
}

List<String> editableDiffVisibleRowTexts(WidgetTester tester) => <String>[
  for (final EditorLineWidget row in tester.widgetList<EditorLineWidget>(
    find.byType(EditorLineWidget),
  ))
    row.line.text,
];

List<SemiCodeEditor> editableDiffEditors(WidgetTester tester) =>
    tester.widgetList<SemiCodeEditor>(find.byType(SemiCodeEditor)).toList();

List<String> editableDiffFoldRanges(WidgetTester tester, int pane) =>
    editableDiffEditors(tester)[pane].collapsedRegions
        .map((FoldingRegion region) => '${region.startLine}-${region.endLine}')
        .toList();

/// Enlarges the test surface so tall documents materialise every row and band.
Future<void> useTallDiffSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1100, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

/// Taps a widget inside a `diffCollapsed` band at its painted position.
Future<void> tapInDiffBand(
  WidgetTester tester, {
  required int viewport,
  required Finder finder,
}) async {
  final Finder slotFinder = find.ancestor(
    of: finder,
    matching: find.byType(EditorViewZoneSlot),
  );
  expect(
    slotFinder,
    findsOneWidget,
    reason: 'the target must live inside a view zone slot',
  );
  final EditorViewZoneSlot slot = tester.widget<EditorViewZoneSlot>(
    slotFinder,
  );
  final ViewLayout layout = editableDiffLayoutAt(tester, viewport);
  final Rect viewportRect = tester.getRect(
    find.byType(EditorViewport).at(viewport),
  );
  final Rect targetRect = tester.getRect(finder);
  final double localY = targetRect.center.dy - viewportRect.top;
  await tester.tapAt(
    Offset(
      targetRect.center.dx,
      viewportRect.top + slot.offsetY - layout.scrollTop + localY,
    ),
  );
  await tester.pump();
}
