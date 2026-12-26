// 上游 `editor.scrollbar.handleMouseWheel` / `alwaysConsumeMouseWheel`
// （`ScrollableElement._onMouseWheel`）在 diff 子编辑器同样生效：
//  * handleMouseWheel: false → diff pane 不监听滚轮；
//  * alwaysConsumeMouseWheel: false → 滚轮没有改变滚动位置时不再 consume，
//    外层可滚动容器可以接手（默认 true 仍然 consume）。
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

Offset _panePoint(WidgetTester tester) {
  final Rect rect = tester.getRect(find.byType(SemiDiffEditor));
  // 中心点在 split 的 sash 上（不处理滚轮）；取 original pane 内部。
  return Offset(rect.left + rect.width * 0.25, rect.center.dy);
}

Future<void> _wheel(WidgetTester tester, Offset position, Offset delta) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(position);
  await tester.sendEventToBinding(pointer.scroll(delta));
  await tester.pump();
}

String _lines(int count) {
  final StringBuffer sb = StringBuffer();
  for (int i = 0; i < count; i++) {
    sb.write('line $i');
    if (i < count - 1) sb.write('\n');
  }
  return sb.toString();
}

void main() {
  testWidgets('handleMouseWheel: false 时 diff 滚轮不滚动', (
    WidgetTester tester,
  ) async {
    final String doc = _lines(200);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 1000,
            height: 400,
            child: SemiDiffEditor(
              scrollState: scroll,
              originalText: doc,
              modifiedText: doc,
              useInlineViewWhenSpaceIsLimited: false,
              handleMouseWheel: false,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await _wheel(tester, _panePoint(tester), const Offset(0, 120));
    expect(scroll.scrollTop, 0, reason: 'handleMouseWheel: false → 不监听滚轮');

    final EditorScrollState normal = EditorScrollState();
    addTearDown(normal.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 1000,
            height: 400,
            child: SemiDiffEditor(
              scrollState: normal,
              originalText: doc,
              modifiedText: doc,
              useInlineViewWhenSpaceIsLimited: false,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await _wheel(tester, _panePoint(tester), const Offset(0, 120));
    expect(
      normal.scrollTop,
      greaterThan(0),
      reason: '默认 handleMouseWheel: true',
    );
  });

  Future<double> outerOffset(
    WidgetTester tester, {
    required bool alwaysConsumeMouseWheel,
  }) async {
    final ScrollController controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(const SizedBox());
    final String doc = _lines(4);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ListView(
          controller: controller,
          children: <Widget>[
            SizedBox(
              width: 800,
              height: 200,
              child: SemiDiffEditor(
                scrollState: scroll,
                originalText: doc,
                modifiedText: doc,
                useInlineViewWhenSpaceIsLimited: false,
                alwaysConsumeMouseWheel: alwaysConsumeMouseWheel,
              ),
            ),
            const SizedBox(height: 3000),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    // 先滚到底：再往下滚不会改变 scrollTop。
    scroll.setScrollPosition(top: scroll.maxScrollTop);
    await tester.pump();
    expect(scroll.scrollTop, scroll.maxScrollTop);
    await _wheel(tester, _panePoint(tester), const Offset(0, 120));
    expect(scroll.scrollTop, scroll.maxScrollTop, reason: 'diff 自己已到最底部');
    return controller.offset;
  }

  testWidgets('alwaysConsumeMouseWheel: false 且滚不动时不 consume，外层 ListView 接手', (
    WidgetTester tester,
  ) async {
    final double unclaimed = await outerOffset(
      tester,
      alwaysConsumeMouseWheel: false,
    );
    expect(unclaimed, greaterThan(0));

    final double claimed = await outerOffset(
      tester,
      alwaysConsumeMouseWheel: true,
    );
    expect(claimed, 0, reason: '默认 true：即使没有滚动也 consume，外层不动');
  });
}
