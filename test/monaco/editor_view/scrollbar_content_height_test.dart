// 上游 `ViewLayout._getContentHeight` / `_getHorizontalScrollbarHeight`：
// 横向滚动条可见时会把自身高度计入滚动内容高度（`scrollBeyondLastLine` 关闭时），
// 这样最后一行才能滚到横向滚动条上方；`scrollbar.ignoreHorizontalScrollbarInContentHeight`
// 可关闭这一增量。`scrollBeyondLastLine` 时补 `height - lineHeight - padding.bottom`。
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
  bool scrollBeyondLastLine = false,
  bool ignoreHorizontalScrollbarInContentHeight = false,
  bool showScrollbars = true,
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
        showScrollbars: showScrollbars,
        scrollBeyondLastLine: scrollBeyondLastLine,
        ignoreHorizontalScrollbarInContentHeight:
            ignoreHorizontalScrollbarInContentHeight,
        overscanRows: 0,
      ),
    ),
  ),
);

void main() {
  testWidgets('scrollBeyondLastLine 关闭时，横向滚动条高度计入内容高度', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc(100, longAt: 1);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll));
    await tester.pump();

    // 100 行 * 20 = 2000 内容高，200 视口；横条高 12 也计入：
    // maxScrollTop = 2000 + 12 - 200 = 1812。
    expect(
      scroll.maxScrollTop,
      1812,
      reason: 'horizontalScrollbarSize 应计入内容高度，末行可滚到横条上方',
    );
    expect(
      find.byKey(const ValueKey<String>('editor-horizontal-scrollbar')),
      findsOneWidget,
    );

    scroll.setScrollPosition(top: scroll.maxScrollTop);
    await tester.pump();
    expect(scroll.scrollTop, 1812, reason: '滚到底时末行底边应落在横条上方');
  });

  testWidgets('ignoreHorizontalScrollbarInContentHeight: true 不计入横条高度', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc(100, longAt: 1);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      _view(doc, scroll, ignoreHorizontalScrollbarInContentHeight: true),
    );
    await tester.pump();

    expect(scroll.maxScrollTop, 1800, reason: '关闭后回到 contentHeight - viewport');
  });

  testWidgets('scrollBeyondLastLine 开启时走补视口空白分支，不叠加横条高度', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc(100, longAt: 1);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll, scrollBeyondLastLine: true));
    await tester.pump();

    // 上游：contentHeight + max(0, height - lineHeight - padding.bottom) - viewport
    // = 2000 + (200 - 20) - 200 = 1980。
    expect(scroll.maxScrollTop, 1980);
  });

  testWidgets('没有横向溢出时不给内容高度加横条高度', (WidgetTester tester) async {
    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll));
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('editor-horizontal-scrollbar')),
      findsNothing,
    );
    expect(scroll.maxScrollTop, 1800);
  });

  testWidgets('scrollBeyondLastLine 分支扣除 padding.bottom', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    // 带 padding.bottom 的 metrics：内容高度 2000 + 30，补白扣掉 30。
    const EditorLineMetrics padded = EditorLineMetrics(
      fontSize: 14,
      lineHeight: 20,
      charWidth: 8,
      letterSpacing: 0,
      paddingBottom: 30,
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 200,
            child: MonacoEditorView(
              document: doc,
              metrics: padded,
              textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
              colors: EditorLayerPalettes.light,
              scrollState: scroll,
              showIndentGuides: false,
              scrollBeyondLastLine: true,
              overscanRows: 0,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // 内容高 = 2000 + 30；补白 = 200 - 20 - 30 = 150；
    // maxScrollTop = 2030 + 150 - 200 = 1980。
    expect(scroll.maxScrollTop, 1980);
  });

  testWidgets('SemiCodeEditor 从 extraOptions scrollbar 读取 '
      'ignoreHorizontalScrollbarInContentHeight', (WidgetTester tester) async {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);

    final StringBuffer sb = StringBuffer();
    for (int i = 0; i < 100; i++) {
      sb.writeln(i == 0 ? 'x' * 400 : 'line $i');
    }
    final String text = sb.toString();

    Future<EditorScrollState> pump(bool ignore) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = MonacoEditorController(
        text: text,
        options: MonacoEditorOptions(
          scrollBeyondLastLine: false,
          extraOptions: <String, Object?>{
            'scrollbar': <String, Object?>{
              'ignoreHorizontalScrollbarInContentHeight': ignore,
            },
          },
        ),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        featureHost(
          SemiCodeEditor(
            key: ValueKey<bool>(ignore),
            controller: controller,
            monaco: monaco,
            scrollState: scroll,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      return scroll;
    }

    final EditorScrollState reserved = await pump(false);
    expect(
      find.byKey(const ValueKey<String>('editor-horizontal-scrollbar')),
      findsOneWidget,
    );
    expect(reserved.maxScrollTop, greaterThan(0));

    final EditorScrollState ignored = await pump(true);
    expect(
      reserved.maxScrollTop - ignored.maxScrollTop,
      closeTo(12, 0.01),
      reason: '默认计入水平滚动条 12px 高度，显式忽略后少 12px',
    );
  });

  testWidgets('metrics / 字号变小后内容宽度可以回缩（配置变化重置最大行宽）', (
    WidgetTester tester,
  ) async {
    final Document doc = Document.create('x' * 200);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    Widget view(EditorLineMetrics metrics) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 200,
          child: MonacoEditorView(
            document: doc,
            metrics: metrics,
            textStyle: TextStyle(
              fontSize: metrics.fontSize,
              fontFamily: 'monospace',
            ),
            colors: EditorLayerPalettes.light,
            scrollState: scroll,
            showIndentGuides: false,
            scrollBeyondLastLine: false,
            overscanRows: 0,
            verticalScrollbarVisibility: ScrollbarVisibility.visible,
            horizontalScrollbarVisibility: ScrollbarVisibility.visible,
          ),
        ),
      ),
    );

    await tester.pumpWidget(
      view(
        const EditorLineMetrics(
          fontSize: 14,
          lineHeight: 20,
          charWidth: 8,
          letterSpacing: 0,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final double before = scroll.maxScrollLeft;
    expect(before, greaterThan(2000));

    await tester.pumpWidget(
      view(
        const EditorLineMetrics(
          fontSize: 7,
          lineHeight: 10,
          charWidth: 4,
          letterSpacing: 0,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
    // 若不重置：旧的 1600px 宽度留在最大值里 → contentWidth 1630 / maxScrollLeft 1230。
    // 重置后由新的字号/charWidth 重新量：约 1437 / 1037。
    expect(scroll.maxScrollLeft, lessThan(1100));
  });
}
