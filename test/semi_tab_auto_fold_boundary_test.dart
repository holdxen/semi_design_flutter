import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

/// 回归：自动折叠必须**刚好**在「放不下」时才折叠。
///
/// 两个曾经导致「明明能显示 3 个却只显示 2 个 + 更多」的原因：
/// 1. 「全部放得下」的判据里多加了触发器宽度——全部平铺时「更多」根本不显示、
///    不占宽，判据只应看页签总宽；
/// 2. 最后一个页签的右侧间距（24px）也计入了宽度——全部平铺时它不该占用。
void main() {
  Widget host(double width) => SemiTheme(
    data: const SemiThemeData.light(),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(1600, 900)),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            height: 200,
            child: SemiTabStrip(
              moreAuto: true,
              size: SemiTabStripSize.small,
              tabList: const [
                SemiTabStripData(itemKey: '1', tab: 'add.c', closable: true),
                SemiTabStripData(itemKey: '2', tab: 'update.c', closable: true),
                SemiTabStripData(
                  itemKey: '3',
                  tab: 'version.c',
                  closable: true,
                ),
              ],
              activeKey: '1',
            ),
          ),
        ),
      ),
    ),
  );

  /// 直接读内核布局后的子节点宽度（页签宽度含其右侧间距；被收起时为 0）。
  List<double> childWidths(WidgetTester tester) {
    final ro =
        tester.renderObject(find.byType(SemiTabBarAutoOverflow)) as RenderBox;
    final widths = <double>[];
    var child = (ro as dynamic).firstChild as RenderBox?;
    while (child != null) {
      widths.add(child.size.width);
      child = (ro as dynamic).childAfter(child) as RenderBox?;
    }
    return widths;
  }

  testWidgets('刚好放得下三个页签时全部平铺（不含尾部间距与触发器宽度）', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));

    // 先用足够宽的画布量出三个页签的真实自然宽度（含中间间距、不含尾部间距）。
    await tester.pumpWidget(host(1600));
    await tester.pumpAndSettle();
    final widths = childWidths(tester).sublist(0, 3);
    expect(widths.every((w) => w > 0), isTrue, reason: '宽画布下三个页签都应平铺');

    // 精确等于自然总宽：必须仍然全部平铺（不能因为算了触发器/尾部间距而折叠）。
    final total = widths.fold<double>(0, (a, b) => a + b);
    await tester.pumpWidget(host(total));
    await tester.pumpAndSettle();
    final exact = childWidths(tester).sublist(0, 3);
    debugPrint('total=$total widths=$widths exact=$exact');
    expect(exact.every((w) => w > 0), isTrue, reason: '总宽刚好等于可用宽时，三个页签必须全部显示');

    // 再少 1px：必须折叠（最后一个页签收起，出现「更多」）。
    await tester.pumpWidget(host(total - 1));
    await tester.pumpAndSettle();
    final tooNarrow = childWidths(tester).sublist(0, 3);
    expect(tooNarrow.last, lessThan(0.5), reason: '少 1px 时最后一个页签必须收起，而不是被压缩显示');
  });
}
