// 语法高亮 demo 页：渲染正常，且 TextMate grammar 真的产生了 span。
import 'package:example/pages/syntax_highlighting.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

void main() {
  testWidgets('页面渲染并应用语法高亮，关掉后变纯文本', (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() async => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const SemiApp(home: SyntaxHighlightingPage()));
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    expect(find.byType(SemiCodeView), findsOneWidget);

    final List<EditorLineWidget> rows = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .toList();
    expect(rows, isNotEmpty);
    expect(rows.where((EditorLineWidget r) => r.line.spans.isNotEmpty),
        isNotEmpty,
        reason: 'grammar 应把行切成带颜色的 span');

    // 关闭 Highlight 后应退化为单段纯文本（没有 span）。
    await tester.tap(find.text('Highlight'));
    await tester.pump(const Duration(milliseconds: 100));

    final List<EditorLineWidget> plain = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .toList();
    expect(plain, isNotEmpty);
    expect(plain.every((EditorLineWidget r) => r.line.spans.isEmpty), isTrue);
  });
}