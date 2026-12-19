import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

/// 回归：`moreAuto` 折叠到「只剩更多」或「只够一个页签」时，条高必须仍然等于
/// 单行行高（`heightTabsBarExtraSmall` = 36），不能出现「页签换行到上方、
/// 下面多一行空白」。
///
/// 成因：自动折叠分支曾经用 `Align(bottomLeft)` 包裹内核，`Align` 把父级给的
/// **紧高度**松成 `0..h`，内核于是按内容高（全部收起时只有触发器那点高）摆放，
/// 页签被顶到条底、上方留出一整行空白。
void main() {
  Widget host(double width) => SemiTheme(
    data: const SemiThemeData.light(),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(1200, 800)),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            height: 300,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: SemiTabStrip(
                    moreAuto: true,
                    size: SemiTabStripSize.small,
                    tabList: const [
                      SemiTabStripData(itemKey: 'a', tab: 'add.c', closable: true),
                      SemiTabStripData(
                        itemKey: 'b',
                        tab: 'update.c',
                        closable: true,
                      ),
                      SemiTabStripData(
                        itemKey: 'c',
                        tab: 'version.c',
                        closable: true,
                      ),
                    ],
                    activeKey: 'a',
                    tabBarExtraContent: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SemiRadio(
                          const Text('文本'),
                          checked: true,
                          onChanged: (_) {},
                        ),
                        const SizedBox(width: 16),
                        SemiCheckbox(
                          checked: false,
                          onChanged: (_) {},
                          label: '展开关键字',
                        ),
                      ],
                    ),
                  ),
                ),
                const Text('NEXT'),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  for (final width in <double>[1200, 400, 300, 240, 200]) {
    testWidgets('width=$width keeps a single bar row and no empty row above', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      await tester.pumpWidget(host(width));
      await tester.pumpAndSettle();

      final theme = SemiTabsTheme.resolve(
        tester.element(find.byType(SemiTabStrip)),
      );
      final bar = tester.getRect(find.byType(SemiTabStrip));
      expect(
        bar.height,
        theme.heightTabsBarExtraSmall,
        reason: '条高必须恒等于单行行高，$width 宽下不应被折叠状态改变',
      );

      // `NEXT` 紧贴条底（间距 0），说明条与兄弟节点之间没有多出来的空白行。
      final next = tester.getRect(find.text('NEXT'));
      expect(next.top, closeTo(bar.bottom, 0.5));

      // 「更多」若显示，必须与 extra 的文字同一基线（都在条内），不能被顶到
      // 条底之外。
      final more = find.text('更多');
      if (more.evaluate().isNotEmpty) {
        final moreRect = tester.getRect(more);
        if (moreRect.height > 0.5) {
          expect(moreRect.top, greaterThanOrEqualTo(bar.top));
          expect(moreRect.bottom, lessThanOrEqualTo(bar.bottom));
          // 「更多」必须落在条内（不能掉到条外）；与 extra 文字的基线差异
          // 来自两者字号/内边距不同（触发器 14px + 16/14 padding，extra 14px），
          // 这里只约束它不离谱地偏移。
          final extraText = tester.getRect(find.text('文本'));
          expect(
            (moreRect.center.dy - extraText.center.dy).abs(),
            lessThan(10),
            reason: '「更多」应与 extra 大致同一水平线',
          );
        }
      }
    });
  }
}
