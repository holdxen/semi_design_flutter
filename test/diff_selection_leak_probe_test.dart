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
    final ui.Image image = await boundary.toImage(pixelRatio: 1);
    final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final int width = image.width;
    final Uint8List bytes = data!.buffer.asUint8List();
    int at(int x, int y) => (y * width + x) * 4;
    for (final int y in <int>[5, 15, 25]) {
      final int g = at(20, y);
      final int c = at(view.left.toInt() + 10, y);
      // ignore: avoid_print
      print('y=$y gutter=(${bytes[g]},${bytes[g + 1]},${bytes[g + 2]},${bytes[g + 3]}) content=(${bytes[c]},${bytes[c + 1]},${bytes[c + 2]},${bytes[c + 3]})');
    }
    // ignore: avoid_print
    print('scrollLeft=${scroll.scrollLeft}');
    expect(image.height, greaterThan(0));
  });
}
