// 行号 gutter 必须跟随 scroll offset 重绘。
//
// 回归的 bug：gutter 是 `MonacoEditorView` 的兄弟节点，滚动的 `setState` 只在 view 内部，
// 不会重建 gutter，于是行号一直停在首屏、代码却已经滚走。这里直接读取 `_GutterPainter`
// 拿到的 `scrollTop`，验证 scroll 变化后 gutter 重新用新 offset 构建。
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';

String _document(int lines) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lines; i++) {
    sb.writeln('line $i');
  }
  return sb.toString();
}

Widget _host(Widget child, {double width = 600, double height = 300}) =>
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

/// 读取行号 painter 当前使用的 scrollTop。
double _gutterScrollTop(WidgetTester tester) {
  final CustomPaint paint = tester.widget<CustomPaint>(
    find.byKey(const ValueKey<String>('editor-line-number-gutter')),
  );
  return (paint.painter! as dynamic).scrollTop as double;
}

void main() {
  testWidgets('行号跟随滚动 offset 更新', (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_host(SemiCodeView(
      text: _document(500),
      scrollState: scroll,
    )));
    await tester.pump();

    expect(_gutterScrollTop(tester), 0,
        reason: '初始 offset 为 0，行号从第 1 行开始');

    scroll.setScrollPosition(top: 200);
    await tester.pump();

    expect(_gutterScrollTop(tester), 200,
        reason: '滚动后 gutter 必须用新的 offset 重绘，行号才会跟着变');
  });
}
