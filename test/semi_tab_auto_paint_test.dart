import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/components/semi_tab_bar.dart';

void main() {
  testWidgets('auto overflow paints children and forwards taps after folding', (
    tester,
  ) async {
    final boundaryKey = GlobalKey();
    final tapped = <int>[];
    Widget tile(int id, Color color, double width) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => tapped.add(id),
      child: SizedBox(
        width: width,
        height: 30,
        child: ColoredBox(color: color),
      ),
    );
    Widget host(double width) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: boundaryKey,
          child: SizedBox(
            width: width,
            height: 30,
            child: ColoredBox(
              color: const Color(0xFFFFFFFF),
              child: SemiTabBarAutoOverflow(
                tabCount: 2,
                activeIndex: 0,
                onResolved: (_, _) {},
                hasTrigger: true,
                children: [
                  tile(0, const Color(0xFFFF0000), 60),
                  tile(1, const Color(0xFF0000FF), 100),
                  tile(2, const Color(0xFF00FF00), 40),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    Future<List<int>> pixel(int x) async => (await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final offset = (15 * image.width + x) * 4;
      final result = List<int>.generate(4, (i) => bytes.getUint8(offset + i));
      image.dispose();
      return result;
    }))!;

    await tester.pumpWidget(host(220));
    await tester.pumpAndSettle();
    expect(await pixel(20), [255, 0, 0, 255], reason: 'first tab must paint');
    expect(await pixel(80), [0, 0, 255, 255], reason: 'second tab must paint');
    await tester.tapAt(const Offset(80, 15));
    expect(tapped, [1]);

    // Same render object, smaller width: first tab + more; second tab folds.
    await tester.pumpWidget(host(120));
    await tester.pumpAndSettle();
    expect(await pixel(20), [255, 0, 0, 255]);
    expect(await pixel(80), [0, 255, 0, 255], reason: 'more must paint');
    await tester.tapAt(const Offset(80, 15));
    expect(tapped, [1, 2], reason: 'more must receive taps');

    await tester.pumpWidget(host(220));
    await tester.pumpAndSettle();
    expect(await pixel(80), [
      0,
      0,
      255,
      255,
    ], reason: 'unfolded tab paints again');
    await tester.tapAt(const Offset(80, 15));
    expect(tapped, [1, 2, 1]);
  });
}
