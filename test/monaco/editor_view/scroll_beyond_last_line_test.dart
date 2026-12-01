// scrollBeyondLastLine：内容超过视口时多给一页滚动范围，让文本可以滚出视口。
//
// 回归：之前 maxScrollTop = contentHeight - viewportHeight，滚到底时最后一行被钉在底部，
// 文本无法继续上移。Monaco 的 `scrollBeyondLastLine` 会补一页空间，使最后一行可以到达
// 顶部（下方留白，之前的文本完全滚出视口）。
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

Document _doc(int lines) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lines; i++) {
    sb.write('line $i');
    if (i < lines) sb.write('\n');
  }
  return Document.create(sb.toString());
}

/// 400x200 视口，`overscanRows: 0` 便于精确断言可见行。
Widget _view(
  Document doc,
  EditorScrollState scroll, {
  bool scrollBeyondLastLine = true,
}) =>
    Directionality(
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
            scrollBeyondLastLine: scrollBeyondLastLine,
            overscanRows: 0,
          ),
        ),
      ),
    );

/// 当前物化的行号，按垂直 offset 升序。
List<int> _visibleLines(WidgetTester tester) {
  final List<(double, int)> rows = <(double, int)>[];
  for (final EditorLineWidget row
      in tester.widgetList<EditorLineWidget>(find.byType(EditorLineWidget))) {
    final EditorLineSlot slot = tester.widget<EditorLineSlot>(find.ancestor(
        of: find.byWidget(row), matching: find.byType(EditorLineSlot)));
    rows.add((slot.offsetY, row.line.lineNumber));
  }
  rows.sort(((double, int) a, (double, int) b) => a.$1.compareTo(b.$1));
  return rows.map(((double, int) e) => e.$2).toList();
}

void main() {
  testWidgets('开启后滚动范围多出一页，文本可完全滚出视口', (WidgetTester tester) async {
    final Document doc = _doc(100); // 100 * 20 = 2000px 内容，200px 视口
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll));
    await tester.pump();

    // contentHeight - lineHeight = 2000 - 20 = 1980（比 contentHeight - viewportHeight = 1800
    // 多出一页减去一行）。
    expect(scroll.maxScrollTop, 1980,
        reason: 'scrollBeyondLastLine 应补一页滚动空间');

    scroll.setScrollPosition(top: scroll.maxScrollTop);
    await tester.pump();

    expect(_visibleLines(tester), <int>[100],
        reason: '滚到最大时只剩末行在顶部，之前的文本全部滚出视口');
  });

  testWidgets('关闭后 scroll extent 只到末行贴底', (WidgetTester tester) async {
    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll, scrollBeyondLastLine: false));
    await tester.pump();

    expect(scroll.maxScrollTop, 1800,
        reason: '关掉后 max = contentHeight - viewportHeight');
  });

  testWidgets('内容不超过视口时不会因此变得可滚动', (WidgetTester tester) async {
    final Document doc = _doc(10); // 200px == 视口 200px
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll)); // scrollBeyond 默认 true
    await tester.pump();

    expect(scroll.maxScrollTop, 0, reason: '内容刚好放下时不应产生额外滚动');
  });
}
