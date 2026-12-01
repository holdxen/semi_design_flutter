// 语法高亮 demo 页：渲染正常；TextMate grammar 产生 span；括号对着色生效；
// 关掉 Highlight 与 Brackets 后退化为纯文本。
import 'package:example/pages/syntax_highlighting.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

void main() {
  testWidgets('页面渲染、语法高亮与括号着色生效，关掉后变纯文本',
      (WidgetTester tester) async {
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

    // 默认开启括号着色：至少有一个 span 的前景色来自括号调色板。
    final Set<int> bracketPalette = kBracketPaletteDark.toSet();
    expect(
        rows.any((EditorLineWidget r) =>
            r.line.spans.any((SyntaxSpan s) => bracketPalette.contains(s.foreground))),
        isTrue,
        reason: '括号应对着色');

    // 关闭 Highlight 与 Brackets 后退化为纯文本（无任何 span）。
    await tester.tap(find.text('Highlight'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Brackets'));
    await tester.pump(const Duration(milliseconds: 100));

    final List<EditorLineWidget> plain = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .toList();
    expect(plain, isNotEmpty);
    expect(plain.every((EditorLineWidget r) => r.line.spans.isEmpty), isTrue);
  });
}