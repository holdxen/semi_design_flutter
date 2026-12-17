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
import 'package:semi_design_flutter/semi_design_flutter.dart';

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
///
/// The band label binds double tap (upstream "Double click to unfold"), so a
/// single tap on it only resolves when Flutter's double-tap timeout expires;
/// the helper waits that out. Strips and breadcrumbs win the arena immediately
/// and are unaffected by the extra pump.
Future<void> tapInDiffBand(
  WidgetTester tester, {
  required int viewport,
  required Finder finder,
}) async {
  await _tapAtBandTarget(tester, viewport: viewport, finder: finder);
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

/// Double taps a widget inside a `diffCollapsed` band at its painted position
/// (two taps 50 ms apart, above `kDoubleTapMinTime`, so `onDoubleTap` fires).
Future<void> doubleTapInDiffBand(
  WidgetTester tester, {
  required int viewport,
  required Finder finder,
}) async {
  final Offset target = _diffBandTarget(
    tester,
    viewport: viewport,
    finder: finder,
  );
  await tester.tapAt(target);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tapAt(target);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Future<void> _tapAtBandTarget(
  WidgetTester tester, {
  required int viewport,
  required Finder finder,
}) async {
  final Offset target = _diffBandTarget(
    tester,
    viewport: viewport,
    finder: finder,
  );
  await tester.tapAt(target);
}

Offset _diffBandTarget(
  WidgetTester tester, {
  required int viewport,
  required Finder finder,
}) {
  final Finder slotFinder = find.ancestor(
    of: finder,
    matching: find.byType(EditorViewZoneSlot),
  );
  expect(
    slotFinder,
    findsOneWidget,
    reason: 'the target must live inside a view zone slot',
  );
  final EditorViewZoneSlot slot = tester.widget<EditorViewZoneSlot>(slotFinder);
  final ViewLayout layout = editableDiffLayoutAt(tester, viewport);
  final Rect viewportRect = tester.getRect(
    find.byType(EditorViewport).at(viewport),
  );
  final Rect targetRect = tester.getRect(finder);
  final double localY = targetRect.center.dy - viewportRect.top;
  return Offset(
    targetRect.center.dx,
    viewportRect.top + slot.offsetY - layout.scrollTop + localY,
  );
}

/// Drags a widget inside a `diffCollapsed` band at its painted position.
///
/// The gesture is split into [steps] move events so continuous reveal
/// (`mousemove` in upstream's strip handlers) is exercised more than once.
Future<void> dragInDiffBand(
  WidgetTester tester, {
  required int viewport,
  required Finder finder,
  required Offset offset,
  int steps = 4,
}) async {
  final Offset start = _diffBandTarget(
    tester,
    viewport: viewport,
    finder: finder,
  );
  final TestGesture gesture = await tester.startGesture(start);
  await tester.pump();
  for (int i = 0; i < steps; i++) {
    await gesture.moveBy(Offset(offset.dx / steps, offset.dy / steps));
    await tester.pump();
  }
  await gesture.up();
  await tester.pump();
  await tester.pump();
}
