import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

void main() {
  testWidgets('probe selection leak', (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            child: SizedBox(
              width: 800,
              height: 400,
              child: SemiDiffEditor(
                scrollState: scroll,
                originalText:
                    'abcdefghijklmnopqrstuvwxyz 1234567890 ABCDEFGHIJKLMNOPQRSTUVWXYZ',
                modifiedText:
                    'abcdefghijklmnopqrstuvwxyz 1234567890 ABCDEFGHIJKLMNOPQRSTUVWXYZ!',
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    final Rect view = tester.getRect(find.byType(MonacoEditorView).first);
    final TestGesture gesture = await tester.startGesture(
        Offset(view.left + 5, view.top + 5));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    await gesture.moveTo(Offset(view.left + 200, view.top + 5));
    await tester.pump();
    scroll.scrollBy(dx: 120);
    await tester.pump();
    await gesture.up();
    await tester.pump();

    final RenderRepaintBoundary boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
    // `toImage` awaits a real engine frame, which never resolves inside the
    // fake-async zone a `testWidgets` body runs in (semi_data_grid_test.dart
    // :7217 uses the same escape hatch).
    final (int height, List<List<int>> samples) = await tester.runAsync(() async {
      final ui.Image image = await boundary.toImage(pixelRatio: 1);
      final ByteData? data =
          await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final int width = image.width;
      final Uint8List bytes = data!.buffer.asUint8List();
      int at(int x, int y) => (y * width + x) * 4;
      final rows = <List<int>>[];
      for (final int y in <int>[5, 15, 25]) {
        final int g = at(20, y);
        final int c = at(view.left.toInt() + 10, y);
        rows.add(<int>[
          bytes[g], bytes[g + 1], bytes[g + 2], bytes[g + 3],
          bytes[c], bytes[c + 1], bytes[c + 2], bytes[c + 3],
        ]);
      }
      return (image.height, rows);
    }) ?? (0, <List<int>>[]);
    // ignore: avoid_print
    print('scrollLeft=${scroll.scrollLeft}');
    for (final row in samples) {
      // ignore: avoid_print
      print('gutter=${row.sublist(0, 4)} content=${row.sublist(4)}');
    }
    expect(height, greaterThan(0));
  });
}
