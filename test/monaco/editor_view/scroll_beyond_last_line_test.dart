// scrollBeyondLastLine：允许滚动越过最后一行，但**保留最后一行可见**。
//
// Monaco 的行为：补 `viewportHeight - lineHeight` 的空白，使 `maxScrollTop ==
// contentHeight - lineHeight`。滚到底时最后一行停在视口顶部（仍可见），其下方留白——
// 而不是把文本全部滚没。并且该增量无条件补，所以原本不超过视口的短文本也能滚起来。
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
  testWidgets('长文本：滚到底保留最后一行可见', (WidgetTester tester) async {
    final Document doc = _doc(100); // 100 * 20 = 2000px 内容，200px 视口
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll));
    await tester.pump();

    expect(scroll.maxScrollTop, 1980,
        reason: 'maxScrollTop = contentHeight - lineHeight = 2000 - 20');

    scroll.setScrollPosition(top: scroll.maxScrollTop);
    await tester.pump();

    // 最后一行停在视口顶部、仍然可见（不是把文本全部滚没）。
    expect(_visibleLines(tester), <int>[100],
        reason: '最后一行应保留在视口顶部');
  });

  testWidgets('短文本（未超过视口）也能滚动，且最后一行可见', (WidgetTester tester) async {
    // 10 行 = 200px，正好等于视口高度：原本没有垂直滚动条。
    final Document doc = _doc(10);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll));
    await tester.pump();

    expect(scroll.maxScrollTop, 180,
        reason: '短文本也应可 scroll beyond：maxScrollTop = contentHeight - lineHeight');

    scroll.setScrollPosition(top: scroll.maxScrollTop);
    await tester.pump();
    expect(_visibleLines(tester), <int>[10],
        reason: '滚到底时第 10 行（最后一行）仍停在顶部可见');
  });

  testWidgets('单行文本已位于顶部，无法再向上滚（最后一行必须保留）',
      (WidgetTester tester) async {
    final Document doc = _doc(1); // 20px 内容，200px 视口
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll));
    await tester.pump();

    expect(scroll.maxScrollTop, 0,
        reason: '单行已占据顶部，保留最后一行可见 => 不能再滚');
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

    // 关闭时短文本不可滚动。
    final Document short = _doc(10);
    addTearDown(short.dispose);
    final EditorScrollState shortScroll = EditorScrollState();
    addTearDown(shortScroll.dispose);
    await tester
        .pumpWidget(_view(short, shortScroll, scrollBeyondLastLine: false));
    await tester.pump();
    expect(shortScroll.maxScrollTop, 0);
  });
}
