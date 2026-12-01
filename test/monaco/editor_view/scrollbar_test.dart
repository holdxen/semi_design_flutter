// 编辑器垂直 / 水平滚动条。
//
// 编辑器用的是自定义 `EditorScrollState`（没有 Flutter `Scrollable`），滚动条是自绘的
// overlay。这里验证：有溢出时出现对应方向的滚动条、没有溢出时不出现、拖动拇指能改变 offset。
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

final Finder _verticalBar = find.byKey(
  const ValueKey<String>('editor-vertical-scrollbar'),
);
final Finder _horizontalBar = find.byKey(
  const ValueKey<String>('editor-horizontal-scrollbar'),
);

void main() {
  testWidgets('内容超高时出现垂直滚动条，拖动可滚动', (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      _host(SemiCodeView(text: _document(500), scrollState: scroll)),
    );
    await tester.pump();

    expect(_verticalBar, findsOneWidget, reason: '500 行必须有垂直滚动条');
    expect(_horizontalBar, findsNothing, reason: '没有长行时不应出现水平滚动条');
    expect(scroll.scrollTop, 0);

    await tester.drag(_verticalBar, const Offset(0, 90));
    await tester.pump();

    expect(scroll.scrollTop, greaterThan(0), reason: '拖动垂直滚动条应改变 scrollTop');
  });

  testWidgets('关闭 scrollBeyondLastLine 且内容不溢出时不显示滚动条', (
    WidgetTester tester,
  ) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      _host(
        SemiCodeView(
          text: _document(3),
          scrollState: scroll,
          scrollBeyondLastLine: false,
        ),
      ),
    );
    await tester.pump();

    expect(_verticalBar, findsNothing);
    expect(_horizontalBar, findsNothing);
  });

  testWidgets('短文本默认即可滚动并出现垂直滚动条', (WidgetTester tester) async {
    // scrollBeyondLastLine 默认开启：即使 3 行没有超过视口，也能向下滚动把文本滚出，
    // 因此会出现垂直滚动条。
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      _host(SemiCodeView(text: _document(3), scrollState: scroll)),
    );
    await tester.pump();

    expect(_verticalBar, findsOneWidget);
    expect(
      scroll.maxScrollTop,
      greaterThan(0),
      reason: '短文本在 scrollBeyond 下也应可滚动',
    );
  });

  testWidgets('长行溢出时出现水平滚动条，拖动可滚动', (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      _host(
        SemiCodeView(text: '${'x' * 400}\nsecond line', scrollState: scroll),
      ),
    );
    // 第一帧后再一帧，等内容宽度测量的 post-frame 回调把 maxScrollLeft 更新出来。
    await tester.pump();
    await tester.pump();

    expect(_horizontalBar, findsOneWidget, reason: '长行必须有水平滚动条');
    expect(scroll.maxScrollLeft, greaterThan(0));
    expect(scroll.scrollLeft, 0);

    await tester.drag(_horizontalBar, const Offset(90, 0));
    await tester.pump();

    expect(scroll.scrollLeft, greaterThan(0), reason: '拖动水平滚动条应改变 scrollLeft');
  });

  testWidgets('showScrollbars: false 时不绘制滚动条', (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      _host(
        SemiCodeView(
          text: _document(500),
          scrollState: scroll,
          showScrollbars: false,
        ),
      ),
    );
    await tester.pump();

    expect(_verticalBar, findsNothing);
    expect(_horizontalBar, findsNothing);
  });

  testWidgets('只有垂直滚动条时，占满整个高度', (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      _host(SemiCodeView(text: _document(500), scrollState: scroll)),
    );
    await tester.pump();

    expect(_horizontalBar, findsNothing);
    final Rect editor = tester.getRect(find.byType(MonacoEditorView));
    final Rect bar = tester.getRect(_verticalBar);
    expect(bar.top, closeTo(editor.top, 0.5));
    expect(bar.bottom, closeTo(editor.bottom, 0.5), reason: '单个垂直滚动条应占满整个高度');
  });

  testWidgets('只有水平滚动条时，占满整个宽度', (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      _host(
        SemiCodeView(
          text: 'x' * 400,
          scrollState: scroll,
          scrollBeyondLastLine: false,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(_verticalBar, findsNothing);
    final Rect editor = tester.getRect(find.byType(MonacoEditorView));
    final Rect bar = tester.getRect(_horizontalBar);
    expect(bar.left, closeTo(editor.left, 0.5));
    expect(bar.right, closeTo(editor.right, 0.5), reason: '单个水平滚动条应占满整个宽度');
  });

  testWidgets('两个滚动条同时出现时，垂直占满高度、水平右侧让位', (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < 200; i++) {
      buffer.writeln('x' * 400);
    }

    await tester.pumpWidget(
      _host(SemiCodeView(text: buffer.toString(), scrollState: scroll)),
    );
    await tester.pump();
    await tester.pump();

    expect(_verticalBar, findsOneWidget);
    expect(_horizontalBar, findsOneWidget);

    final Rect editor = tester.getRect(find.byType(MonacoEditorView));
    final Rect vertical = tester.getRect(_verticalBar);
    final Rect horizontal = tester.getRect(_horizontalBar);

    // 垂直滚动条占满整个高度：底部直达编辑器底部，而不是停在水平滚动条上方。
    expect(vertical.top, closeTo(editor.top, 0.5));
    expect(vertical.bottom, closeTo(editor.bottom, 0.5));
    expect(vertical.bottom, closeTo(horizontal.bottom, 0.5));
    // 水平滚动条右侧让位给垂直滚动条：两者相接，右下角归垂直滚动条。
    expect(horizontal.right, closeTo(vertical.left, 0.5));
    expect(vertical.right, closeTo(editor.right, 0.5));
  });
}
