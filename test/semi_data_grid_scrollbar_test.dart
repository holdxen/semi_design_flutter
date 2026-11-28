import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/semi_data_grid/internal/scrolling_data_grid/semi_data_grid_scrollbar.dart';

/// Builds the editor at a fixed 300x300 viewport. Six 100px columns overflow
/// by 300px, so the horizontal scrollbar has a 50% thumb and 150px of travel.
Widget _buildEditor({
  int columns = 6,
  int rows = 5,
  double width = 300,
  double height = 300,
  void Function(SemiVisibleRegion region)? onVisibleRegionChanged,
}) {
  return MaterialApp(
    home: SemiTheme(
      data: const SemiThemeData.light(),
      child: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            height: height,
            child: SemiDataEditor(
              key: const ValueKey('editor'),
              props: SemiDataEditorProps(
                columns: [
                  for (var i = 0; i < columns; i++)
                    SemiGridColumn(title: 'C$i', width: 100),
                ],
                rows: rows,
                getCellContent: (item, [_]) => SemiTextCell(
                  data: '${item.col}-${item.row}',
                  displayData: '${item.col}-${item.row}',
                ),
                onVisibleRegionChanged: (region, extras) =>
                    onVisibleRegionChanged?.call(region),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

final Finder _horizontalScrollbarFinder = find.byKey(
  const ValueKey('semi-data-grid-horizontal-scrollbar'),
);
final Finder _verticalScrollbarFinder = find.byKey(
  const ValueKey('semi-data-grid-vertical-scrollbar'),
);

Future<TestGesture> _hoverGrid(WidgetTester tester) async {
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.addPointer(location: Offset.zero);
  addTearDown(gesture.removePointer);
  await gesture.moveTo(tester.getCenter(find.byKey(const ValueKey('editor'))));
  await tester.pumpAndSettle();
  return gesture;
}

void main() {
  testWidgets('horizontal scrollbar is only present when content overflows', (
    tester,
  ) async {
    await tester.pumpWidget(_buildEditor(columns: 2));
    expect(_horizontalScrollbarFinder, findsNothing);

    await tester.pumpWidget(_buildEditor(columns: 6));
    expect(_horizontalScrollbarFinder, findsOneWidget);
  });

  testWidgets('scrollbar reveals on grid hover and hides after leaving', (
    tester,
  ) async {
    await tester.pumpWidget(_buildEditor());
    expect(
      tester.widget<SemiDataGridScrollbar>(_horizontalScrollbarFinder).visible,
      isFalse,
    );

    final gesture = await _hoverGrid(tester);
    expect(
      tester.widget<SemiDataGridScrollbar>(_horizontalScrollbarFinder).visible,
      isTrue,
    );

    await gesture.moveTo(const Offset(350, 350));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SemiDataGridScrollbar>(_horizontalScrollbarFinder).visible,
      isFalse,
    );
  });

  testWidgets('dragging the thumb scrolls the grid horizontally', (
    tester,
  ) async {
    final regions = <SemiVisibleRegion>[];
    await tester.pumpWidget(_buildEditor(onVisibleRegionChanged: regions.add));
    await _hoverGrid(tester);

    final rect = tester.getRect(_horizontalScrollbarFinder);
    // Thumb starts at x=0 and is 150px long; grab its centre and drag right
    // by 75px, i.e. half of the 150px travel → scroll offset 150.
    final start = Offset(rect.left + 75, rect.center.dy);
    await tester.dragFrom(start, const Offset(75, 0));
    await tester.pumpAndSettle();

    expect(regions, isNotEmpty);
    // 150px scroll puts the visible region at column 2 (columns are 100px);
    // a doubled touch scroll from the editor underneath would land on 3.
    expect(regions.last.x, 2);
  });

  testWidgets('clicking the track jumps the thumb towards the pointer', (
    tester,
  ) async {
    final regions = <SemiVisibleRegion>[];
    await tester.pumpWidget(_buildEditor(onVisibleRegionChanged: regions.add));
    await _hoverGrid(tester);

    final rect = tester.getRect(_horizontalScrollbarFinder);
    // Click near the right edge; the thumb should centre there, jumping the
    // grid to the far end (scroll offset 300 → first visible column 3).
    await tester.tapAt(Offset(rect.right - 10, rect.center.dy));
    await tester.pumpAndSettle();

    expect(regions, isNotEmpty);
    expect(regions.last.x, 3);
  });

  testWidgets('vertical scrollbar drags and scrolls rows', (tester) async {
    final regions = <SemiVisibleRegion>[];
    await tester.pumpWidget(
      _buildEditor(
        columns: 2,
        rows: 20,
        height: 120,
        onVisibleRegionChanged: regions.add,
      ),
    );
    await _hoverGrid(tester);

    expect(_verticalScrollbarFinder, findsOneWidget);
    expect(
      tester.widget<SemiDataGridScrollbar>(_verticalScrollbarFinder).visible,
      isTrue,
    );

    final rect = tester.getRect(_verticalScrollbarFinder);
    // The 20 rows overflow the 120px viewport, so the thumb is the theme's
    // 18px minimum. Grab its centre and drag half of the remaining travel.
    final start = Offset(rect.center.dx, rect.top + 9);
    await tester.dragFrom(start, const Offset(0, 51));
    await tester.pumpAndSettle();

    expect(regions, isNotEmpty);
    expect(regions.last.y, greaterThan(0));
  });
}
