// 上游 `ScrollbarArrow` / `ScrollbarState._computeValues` 的箭头：
//  * `verticalHasArrows` / `horizontalHasArrows` 在轨道两端各留 `arrowSize`
//    （默认 11）并绘制 codicon 箭头；
//  * 可滑动轨道 = 总长 - 2 * arrowSize，滑块位置偏移 `arrowSize`；
//  * 点箭头 = 一次滚轮档位（上游 host.onMouseWheel → 50 * sensitivity px），
//    按住 200ms 后每 1000/24 ms 重复。
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';

import 'upstream_feature_support.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

const ValueKey<String> _verticalBarKey = ValueKey<String>(
  'editor-vertical-scrollbar',
);
const ValueKey<String> _horizontalBarKey = ValueKey<String>(
  'editor-horizontal-scrollbar',
);

Document _doc(int lines, {int longAt = 0, int longChars = 60}) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lines; i++) {
    if (i < lines) {
      sb.write(i == longAt ? 'x' * longChars : 'line $i');
      sb.write('\n');
    } else {
      sb.write('line $i');
    }
  }
  return Document.create(sb.toString());
}

Widget _view(
  Document doc,
  EditorScrollState scroll, {
  bool verticalHasArrows = false,
  bool horizontalHasArrows = false,
  double arrowSize = 11,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 400,
      height: 200,
      child: MonacoEditorView(
        document: doc,
        metrics: _metrics,
        textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
        colors: EditorLayerPalettes.light,
        scrollState: scroll,
        showIndentGuides: false,
        scrollBeyondLastLine: false,
        overscanRows: 0,
        verticalScrollbarVisibility: ScrollbarVisibility.visible,
        horizontalScrollbarVisibility: ScrollbarVisibility.visible,
        verticalHasArrows: verticalHasArrows,
        horizontalHasArrows: horizontalHasArrows,
        arrowSize: arrowSize,
      ),
    ),
  ),
);

EditorScrollbar _bar(WidgetTester tester, ValueKey<String> key) =>
    tester.widget<EditorScrollbar>(find.byKey(key));

Rect _paintedThumbRect(WidgetTester tester, Key barKey) {
  final Finder bar = find.byKey(barKey);
  final CustomPaint customPaint = tester.widget<CustomPaint>(
    find.descendant(of: bar, matching: find.byType(CustomPaint)).first,
  );
  final TestRecordingCanvas canvas = TestRecordingCanvas();
  customPaint.painter!.paint(canvas, tester.getSize(bar));
  final RecordedInvocation draw = canvas.invocations.firstWhere(
    (RecordedInvocation invocation) =>
        invocation.invocation.memberName == #drawRRect,
  );
  return (draw.invocation.positionalArguments[0] as RRect).outerRect;
}

void main() {
  testWidgets('箭头画出 codicon，且可滑动轨道扣掉两端 arrowSize', (WidgetTester tester) async {
    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll, verticalHasArrows: true));
    await tester.pump();
    await tester.pump();

    expect(_bar(tester, _verticalBarKey).hasArrows, isTrue);
    expect(_bar(tester, _verticalBarKey).arrowSize, 11);
    // 两个箭头 codicon（scrollbar-button-up / -down）。
    expect(
      find.byWidgetPredicate((Widget w) => w is CodiconIcon && w.size == 11),
      findsNWidgets(2),
    );

    final Rect thumb = _paintedThumbRect(tester, _verticalBarKey);
    // 200 高轨道 - 2*11 = 178 可滑动；fraction = 200/2000 = 0.1 →
    // thumbLength = max(20, 17.8) = 20；scrollTop=0 → start = arrowSize = 11。
    expect(thumb.top, closeTo(11, 0.01));
    expect(thumb.height, closeTo(20, 0.01));

    // 没有箭头的同一情形：滑块从 0 开始，长度 = max(20, 200*0.1) = 20。
    final EditorScrollState plainScroll = EditorScrollState();
    addTearDown(plainScroll.dispose);
    await tester.pumpWidget(_view(doc, plainScroll));
    await tester.pump();
    await tester.pump();
    final Rect plainThumb = _paintedThumbRect(tester, _verticalBarKey);
    expect(plainThumb.top, closeTo(0, 0.01));
    expect(
      find.byWidgetPredicate((Widget w) => w is CodiconIcon && w.size == 11),
      findsNothing,
    );
  });

  testWidgets('点前/后箭头各滚动一个滚轮档位（50 * sensitivity）', (WidgetTester tester) async {
    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll, verticalHasArrows: true));
    await tester.pump();
    await tester.pump();

    scroll.setScrollPosition(top: 300);
    await tester.pump();

    final Rect bar = tester.getRect(find.byKey(_verticalBarKey));
    await tester.tapAt(Offset(bar.center.dx, bar.top + 5));
    await tester.pump();
    expect(scroll.scrollTop, 250, reason: '上箭头 → scrollTop - 50');

    await tester.tapAt(Offset(bar.center.dx, bar.bottom - 5));
    await tester.pump();
    expect(scroll.scrollTop, 300, reason: '下箭头 → scrollTop + 50');

    // 横向：左箭头向左滚 50。
    final Document wide = _doc(3, longAt: 1);
    addTearDown(wide.dispose);
    final EditorScrollState hScroll = EditorScrollState();
    addTearDown(hScroll.dispose);
    await tester.pumpWidget(_view(wide, hScroll, horizontalHasArrows: true));
    await tester.pump();
    await tester.pump();
    hScroll.setScrollPosition(left: 300);
    await tester.pump();
    final Rect hBar = tester.getRect(find.byKey(_horizontalBarKey));
    await tester.tapAt(Offset(hBar.left + 5, hBar.center.dy));
    await tester.pump();
    expect(hScroll.scrollLeft, 250, reason: '左箭头 → scrollLeft - 50');
  });

  testWidgets('按住箭头 200ms 后每 1000/24ms 重复，抬起即停', (WidgetTester tester) async {
    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll, verticalHasArrows: true));
    await tester.pump();
    await tester.pump();

    final Rect bar = tester.getRect(find.byKey(_verticalBarKey));
    final TestGesture gesture = await tester.startGesture(
      Offset(bar.center.dx, bar.bottom - 5),
    );
    await tester.pump();
    expect(scroll.scrollTop, 50, reason: '按下立即激活一次');

    await tester.pump(const Duration(milliseconds: 199));
    expect(scroll.scrollTop, 50);
    await tester.pump(const Duration(milliseconds: 1));
    expect(scroll.scrollTop, 50, reason: '200ms 到点只是开始 repeat 计时');

    await tester.pump(const Duration(milliseconds: 42));
    expect(scroll.scrollTop, 100, reason: '1000/24ms ≈ 41.7ms 第一次重复');
    await tester.pump(const Duration(milliseconds: 42));
    expect(scroll.scrollTop, 150);

    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(scroll.scrollTop, 150, reason: '抬起后停止重复');

    await tester.pump(const Duration(seconds: 1));
    expect(scroll.scrollTop, 150);
  });

  testWidgets('SemiCodeEditor 从 extraOptions scrollbar 接线箭头选项', (
    WidgetTester tester,
  ) async {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);
    final StringBuffer sb = StringBuffer();
    for (int i = 0; i < 100; i++) {
      sb.writeln(i == 0 ? 'x' * 400 : 'line $i');
    }
    final MonacoEditorController controller = MonacoEditorController(
      text: sb.toString(),
      options: MonacoEditorOptions(
        scrollBeyondLastLine: false,
        extraOptions: <String, Object?>{
          'scrollbar': <String, Object?>{
            'verticalHasArrows': true,
            'horizontalHasArrows': true,
            'arrowSize': 15,
          },
        },
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      featureHost(SemiCodeEditor(controller: controller, monaco: monaco)),
    );
    await tester.pump();
    await tester.pump();

    final EditorScrollbar vertical = _bar(tester, _verticalBarKey);
    expect(vertical.hasArrows, isTrue);
    expect(vertical.arrowSize, 15);
    expect(vertical.arrowScrollStep, 50);
    final EditorScrollbar horizontal = _bar(tester, _horizontalBarKey);
    expect(horizontal.hasArrows, isTrue);
    expect(horizontal.arrowSize, 15);
  });

  testWidgets('有箭头时按住拇指不跳转：命中区与拖动锚点按扣掉箭头后的轨道坐标系算', (WidgetTester tester) async {
    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll, verticalHasArrows: true));
    await tester.pump();
    await tester.pump();

    scroll.setScrollPosition(top: 900);
    await tester.pump();
    await tester.pump();

    final Rect bar = tester.getRect(find.byKey(_verticalBarKey));
    // usableTrack 178, thumb 20, travel 158, progress 0.5 →
    // start = 11 + round(79) = 90（拇指占轨道坐标 90..110）。
    final Rect thumb = _paintedThumbRect(tester, _verticalBarKey);
    expect(thumb.top, closeTo(90, 0.01));
    expect(thumb.height, closeTo(20, 0.01));

    final TestGesture gesture = await tester.startGesture(
      Offset(bar.center.dx, bar.top + thumb.top + 1),
    );
    await tester.pump();
    // 以前 thumbStart 用含 arrowSize 的绝对坐标、position 却是相对坐标，
    // 按在拇指上会被当成轨道点击而跳转。
    expect(scroll.scrollTop, 900, reason: '按在拇指上不应跳转');

    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    expect(scroll.scrollTop, greaterThan(900));

    await gesture.up();
    await tester.pump();
  });
}
