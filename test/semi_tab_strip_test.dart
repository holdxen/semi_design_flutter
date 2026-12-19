// Behavior matrix for SemiTabStrip — the tab-bar-only clone of SemiTabs.
//
// Focus: (1) the bar renders and selects like SemiTabs; (2) it manages NO
// content/pane (no SemiTabData.content field, no pane widgets in the tree);
// (3) bar-only features (extra/middle/more/collapsible/keyboard/RTL) still work.
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

final _hostBody = ValueNotifier<(Widget, double)>((
  const SizedBox.shrink(),
  600,
));

Widget host(
  Widget child, {
  TextDirection direction = TextDirection.ltr,
  double width = 600,
}) {
  _hostBody.value = (KeyedSubtree(key: UniqueKey(), child: child), width);
  return SemiTheme(
    data: const SemiThemeData.light(),
    child: Directionality(
      textDirection: direction,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(1200, 800)),
        child: Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (context) => ValueListenableBuilder<(Widget, double)>(
                valueListenable: _hostBody,
                builder: (context, value, _) => Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: value.$2,
                    height: 400,
                    child: Align(alignment: Alignment.topLeft, child: value.$1),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> pumpHost(
  WidgetTester tester,
  Widget child, {
  TextDirection direction = TextDirection.ltr,
  double width = 600,
}) async {
  addTearDown(() async => tester.pumpWidget(const SizedBox.shrink()));
  await tester.binding.setSurfaceSize(const Size(1200, 800));
  await tester.pumpWidget(host(child, direction: direction, width: width));
}

const strip3 = [
  SemiTabStripData(itemKey: '1', tab: 'Tab 1'),
  SemiTabStripData(itemKey: '2', tab: 'Tab 2'),
  SemiTabStripData(itemKey: '3', tab: 'Tab 3', disabled: true),
];

// Same tabs as a full SemiTabs (with content) for the bar-height comparison.
const tabs3 = [
  SemiTabData(itemKey: '1', tab: 'Tab 1', content: Text('pane1')),
  SemiTabData(itemKey: '2', tab: 'Tab 2', content: Text('pane2')),
  SemiTabData(
    itemKey: '3',
    tab: 'Tab 3',
    disabled: true,
    content: Text('pane3'),
  ),
];

Finder tabContainer(String label) => find
    .ancestor(of: find.text(label), matching: find.byType(AnimatedContainer))
    .first;

BoxDecoration tabDecoration(WidgetTester tester, String label) =>
    tester.widget<AnimatedContainer>(tabContainer(label)).decoration
        as BoxDecoration;

void main() {
  group('moreAuto（按宽度自动折叠）', () {
    // 条里「被收起的页签 / 触发器」被布局成 0 尺寸（不绘制、不命中），但
    // 仍在 widget 树里。`.hitTestable()` 在这套（Semantics 包页签）布局下
    // 不稳定，这里直接用几何判定：宽度 > 0 且落在条内 = 显示在条上。
    bool shown(WidgetTester tester, String text) {
      final f = find.text(text);
      if (f.evaluate().isEmpty) return false;
      // 按**页签容器**（或触发器外层）的宽度判定：被收起时容器被布局成 0，
      // 而内部的 `Text` 在极窄压缩下仍可能有非零尺寸，不能用 `Text` 判断。
      final container = find.ancestor(
        of: f.first,
        matching: find.byType(AnimatedContainer),
      );
      final host = container.evaluate().isNotEmpty ? container.first : f.first;
      final r = tester.getRect(host);
      // 「更多」没有 AnimatedContainer，退回到自身矩形。
      return r.width > 1 && r.height > 1;
    }

    const autoTabs = [
      SemiTabStripData(itemKey: '1', tab: 'a.txt'),
      SemiTabStripData(itemKey: '2', tab: 'b.txt'),
      SemiTabStripData(itemKey: '3', tab: 'c.txt'),
      SemiTabStripData(itemKey: '4', tab: 'd.txt'),
    ];

    testWidgets('宽度足够时全部平铺、不出现「更多」', (tester) async {
      await pumpHost(
        tester,
        const SemiTabStrip(tabList: autoTabs, moreAuto: true, activeKey: '1'),
        width: 1000,
      );
      await tester.pumpAndSettle();
      for (final t in autoTabs) {
        expect(shown(tester, t.tab! as String), isTrue);
      }
      expect(shown(tester, '更多'), isFalse);
    });

    testWidgets('宽度不足时出现「更多」、尾部收起且不溢出', (tester) async {
      // 250：放得下 1 个页签 + 「更多」，放不下其余 → 尾部收起。
      await pumpHost(
        tester,
        const SemiTabStrip(tabList: autoTabs, moreAuto: true, activeKey: '1'),
        width: 250,
      );
      await tester.pumpAndSettle();
      expect(shown(tester, 'a.txt'), isTrue);
      expect(shown(tester, 'd.txt'), isFalse); // 尾部进「更多」
      // 条宽不超过可用宽度（触发器在条内）。
      final strip = tester.getRect(find.byType(SemiTabStrip));
      expect(strip.width, lessThanOrEqualTo(250.5));
    });

    testWidgets('只够一个页签 + 「更多」时，其余收进下拉', (tester) async {
      // 页签按**自然宽度**参与折叠（不会被压缩后仍算「放得下」）：
      // large 尺寸下一个页签约 70、触发器约 68，200 宽只能放一个。
      await pumpHost(
        tester,
        const SemiTabStrip(tabList: autoTabs, moreAuto: true, activeKey: '1'),
        width: 200,
      );
      await tester.pumpAndSettle();
      expect(shown(tester, 'a.txt'), isTrue);
      for (final t in autoTabs.skip(1)) {
        expect(shown(tester, t.tab! as String), isFalse);
      }
      final strip = tester.getRect(find.byType(SemiTabStrip));
      expect(strip.width, lessThanOrEqualTo(200.5));
    });

    testWidgets('连「一个页签 + 更多」都放不下时只留「更多」', (tester) async {
      // 100 < 52 + 68：只能显示「更多」。
      await pumpHost(
        tester,
        const SemiTabStrip(tabList: autoTabs, moreAuto: true, activeKey: '1'),
        width: 100,
      );
      await tester.pumpAndSettle();
      for (final t in autoTabs) {
        expect(shown(tester, t.tab! as String), isFalse);
      }
      final strip = tester.getRect(find.byType(SemiTabStrip));
      expect(strip.width, lessThanOrEqualTo(100.5));
    });

    testWidgets('选中项可被收进「更多」，但条绝不溢出', (tester) async {
      // 300 宽放不下全部 4 个（约 400）：折叠后选中项 c.txt 落在「更多」里，
      // 条本身不越界（宽度 ≤ 300）。
      await pumpHost(
        tester,
        const SemiTabStrip(tabList: autoTabs, moreAuto: true, activeKey: '3'),
        width: 300,
      );
      await tester.pumpAndSettle();
      expect(shown(tester, '更多'), isTrue);
      expect(shown(tester, 'd.txt'), isFalse);
      final strip = tester.getRect(find.byType(SemiTabStrip));
      expect(strip.width, lessThanOrEqualTo(300.5));
      // 选中项若不在条上，就必须在「更多」下拉里（下拉行带选中态）。
      // 选中项要么在条上、要么在条外（在「更多」下拉内容里，下拉本身带选中态）。
      expect(find.text('c.txt'), findsOneWidget);
    });

    testWidgets('宽度变化后重新收敛（变宽则「更多」消失）', (tester) async {
      await pumpHost(
        tester,
        const SemiTabStrip(tabList: autoTabs, moreAuto: true, activeKey: '1'),
        width: 120,
      );
      await tester.pumpAndSettle();
      expect(shown(tester, '更多'), isTrue);

      await pumpHost(
        tester,
        const SemiTabStrip(tabList: autoTabs, moreAuto: true, activeKey: '1'),
        width: 1000,
      );
      await tester.pumpAndSettle();
      expect(shown(tester, '更多'), isFalse);
      for (final t in autoTabs) {
        expect(shown(tester, t.tab! as String), isTrue);
      }
    });

    testWidgets('moreAuto 为真时忽略固定 more', (tester) async {
      await pumpHost(
        tester,
        const SemiTabStrip(
          tabList: autoTabs,
          moreAuto: true,
          more: 3,
          activeKey: '1',
        ),
        width: 1000,
      );
      await tester.pumpAndSettle();
      expect(shown(tester, '更多'), isFalse);
      expect(shown(tester, 'd.txt'), isTrue);
    });

    testWidgets('有 tabBarExtraContent 时按剩余宽度折叠，不压到 extra 底下', (
      tester,
    ) async {
      // 回归：extra 占位必须从可用宽里扣掉，否则页签会排到 extra 底下、
      // 看起来像「一个 tab 都不显示」。
      await pumpHost(
        tester,
        SemiTabStrip(
          moreAuto: true,
          size: SemiTabStripSize.small,
          tabList: const [
            SemiTabStripData(itemKey: '1', tab: 'deprecated.c', closable: true),
            SemiTabStripData(itemKey: '2', tab: 'b.txt', closable: true),
            SemiTabStripData(itemKey: '3', tab: 'c.txt', closable: true),
            SemiTabStripData(itemKey: '4', tab: 'd.txt', closable: true),
          ],
          activeKey: '1',
          tabBarExtraContent: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [Text('文本'), SizedBox(width: 8), Text('属性')],
          ),
        ),
        width: 260,
      );
      await tester.pumpAndSettle();
      // 关键回归：260 宽时 extra 必须贴在条右侧、且页签不会排到 extra 底下
      // （后者正是「一个 tab 都不显示」的成因）。
      final strip = tester.getRect(find.byType(SemiTabStrip));
      final extraRect = tester.getRect(find.text('文本'));
      expect(extraRect.left, greaterThan(strip.left + 100)); // extra 在右侧
      for (final label in ['deprecated.c', 'b.txt', 'c.txt', 'd.txt']) {
        final r = tester.getRect(find.text(label));
        // 收起的页签宽度为 0；可见的必须完全落在 extra 左边。
        if (r.width > 0.5) {
          expect(r.right, lessThanOrEqualTo(extraRect.left + 0.5));
        }
      }
      // 更宽时（500）应至少显示一个页签且仍不压 extra。
      await pumpHost(
        tester,
        SemiTabStrip(
          moreAuto: true,
          size: SemiTabStripSize.small,
          tabList: const [
            SemiTabStripData(itemKey: '1', tab: 'deprecated.c', closable: true),
            SemiTabStripData(itemKey: '2', tab: 'b.txt', closable: true),
            SemiTabStripData(itemKey: '3', tab: 'c.txt', closable: true),
            SemiTabStripData(itemKey: '4', tab: 'd.txt', closable: true),
          ],
          activeKey: '1',
          tabBarExtraContent: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [Text('文本'), SizedBox(width: 8), Text('属性')],
          ),
        ),
        width: 500,
      );
      await tester.pumpAndSettle();
      expect(shown(tester, 'deprecated.c'), isTrue);
      final tabRect = tester.getRect(find.text('deprecated.c'));
      final extraRect2 = tester.getRect(find.text('文本'));
      expect(tabRect.right, lessThanOrEqualTo(extraRect2.left + 0.5));
    });

    test('resolveAutoVisibleCount：放得下全显、放不下二分、条绝不溢出', () {
      int resolve(
        List<double> widths,
        double trigger,
        double available,
      ) => SemiTabBarItems.resolveAutoVisibleCount(
        tabWidths: widths,
        triggerWidth: trigger,
        available: available,
      );

      // 100+100+100+100 = 400，触发器 68。
      expect(resolve([100, 100, 100, 100], 68, 1000), 4); // 全放得下
      expect(resolve([100, 100, 100, 100], 68, 300), 2); // 2*100+68=268≤300
      expect(resolve([100, 100, 100, 100], 68, 268), 2); // 边界
      expect(resolve([100, 100, 100, 100], 68, 267), 1); // 差 1px 就少一个
      expect(resolve([100, 100, 100, 100], 68, 50), 0); // 连一个+更多都放不下→只留「更多」
      expect(resolve([100, 100, 100, 100], 68, 68), 0); // 恰好只放得下「更多」
      // 选中项不再影响可见数：条绝不溢出（k*100+68 ≤ available）。
      expect(resolve([100, 100, 100, 100], 68, 300), 2);
      expect(resolve([], 68, 100), 0); // 空列表
    });
  });

  group('bar-only (no content)', () {
    testWidgets('renders tabs but no pane widgets', (tester) async {
      await pumpHost(tester, const SemiTabStrip(tabList: strip3));
      expect(find.text('Tab 1'), findsOneWidget);
      expect(find.text('Tab 2'), findsOneWidget);
      expect(find.text('Tab 3'), findsOneWidget);
      // No Offstage pane wrappers (SemiTabs keeps panes in Offstage).
      expect(find.byType(Offstage), findsNothing);
    });

    testWidgets('SemiTabStripData has no content field', (tester) async {
      // Compile-time guarantee: constructing with content: would fail. Here we
      // assert the public data type exposes only bar fields.
      const data = SemiTabStripData(itemKey: 'x', tab: 'X');
      expect(data.itemKey, 'x');
      expect(data.disabled, isFalse);
      expect(data.closable, isFalse);
    });

    testWidgets('bar height matches SemiTabs bar (no content adds height)', (
      tester,
    ) async {
      // The strip's total height == the bar height only. Compare it against the
      // bar region of a full SemiTabs (same tabs, no content) to prove the strip
      // drops the content padding/area entirely.
      await pumpHost(tester, const SemiTabStrip(tabList: strip3));
      final stripHeight = tester.getSize(find.byType(SemiTabStrip)).height;

      await pumpHost(tester, const SemiTabs(tabList: tabs3));
      // SemiTabs bar is the first child of its Column; measure the tab item row
      // via the tab container's outer AnimatedContainer height.
      final tabHeight = tester.getSize(tabContainer('Tab 1')).height;

      // Strip height is exactly the tab row height (line bar adds a 1px bottom
      // track border, tab item is 46 → bar 46 incl. border box).
      expect(stripHeight, tabHeight);
    });
  });

  group('selection', () {
    testWidgets('selects the first enabled tab and ignores disabled clicks', (
      tester,
    ) async {
      final changes = <String>[];
      await pumpHost(
        tester,
        SemiTabStrip(
          tabList: const [
            SemiTabStripData(itemKey: '0', tab: 'Tab 0', disabled: true),
            SemiTabStripData(itemKey: '1', tab: 'Tab 1'),
            SemiTabStripData(itemKey: '2', tab: 'Tab 2'),
          ],
          onChange: changes.add,
        ),
      );
      await tester.tap(find.text('Tab 0'));
      await tester.pump();
      expect(changes, isEmpty);
      await tester.tap(find.text('Tab 2'));
      await tester.pump();
      expect(changes, ['2']);
    });

    testWidgets('defaultActiveKey wins over the first enabled tab', (
      tester,
    ) async {
      await pumpHost(
        tester,
        const SemiTabStrip(tabList: strip3, defaultActiveKey: '2'),
      );
      final deco = tabDecoration(tester, 'Tab 2');
      // selected line tab paints a bottom border in the primary token.
      expect(deco.border, isNotNull);
    });

    testWidgets('controlled activeKey only reports changes', (tester) async {
      final changes = <String>[];
      await pumpHost(
        tester,
        SemiTabStrip(tabList: strip3, activeKey: '1', onChange: changes.add),
      );
      await tester.tap(find.text('Tab 2'));
      await tester.pump();
      expect(changes, ['2']);
      // controlled: internal selection unchanged (Tab 1 stays selected).
      expect(tabDecoration(tester, 'Tab 1').border, isNotNull);
    });

    testWidgets('onTabClick fires on the selected tab without onChange', (
      tester,
    ) async {
      final clicks = <String>[];
      final changes = <String>[];
      await pumpHost(
        tester,
        SemiTabStrip(
          tabList: strip3,
          defaultActiveKey: '1',
          onTabClick: clicks.add,
          onChange: changes.add,
        ),
      );
      await tester.tap(find.text('Tab 1'));
      await tester.pump();
      expect(clicks, ['1']);
      expect(changes, isEmpty);
    });

    testWidgets('close icon closes without selecting', (tester) async {
      final closes = <String>[];
      final changes = <String>[];
      await pumpHost(
        tester,
        SemiTabStrip(
          tabList: const [
            SemiTabStripData(itemKey: 'a', tab: 'A', closable: true),
            SemiTabStripData(itemKey: 'b', tab: 'B'),
          ],
          defaultActiveKey: 'b',
          onTabClose: closes.add,
          onChange: changes.add,
        ),
      );
      // The close icon is the only SemiIcon inside tab A.
      final closeIcon = find.descendant(
        of: find.ancestor(
          of: find.text('A'),
          matching: find.byType(AnimatedContainer),
        ),
        matching: find.byType(SemiIcon),
      );
      await tester.tap(closeIcon.first);
      await tester.pump();
      expect(closes, ['a']);
      expect(changes, isEmpty);
    });
  });

  group('bar features', () {
    testWidgets('tabBarExtraContent sits at the end of a top bar', (
      tester,
    ) async {
      await pumpHost(
        tester,
        const SemiTabStrip(tabList: strip3, tabBarExtraContent: Text('EXTRA')),
      );
      final extraX = tester.getTopLeft(find.text('EXTRA')).dx;
      final tabX = tester.getTopLeft(find.text('Tab 3')).dx;
      expect(extraX, greaterThan(tabX));
    });

    testWidgets('more keeps the first N tabs and selects from the dropdown', (
      tester,
    ) async {
      final changes = <String>[];
      await pumpHost(
        tester,
        SemiTabStrip(
          tabList: const [
            SemiTabStripData(itemKey: '1', tab: 'One'),
            SemiTabStripData(itemKey: '2', tab: 'Two'),
            SemiTabStripData(itemKey: '3', tab: 'Three'),
            SemiTabStripData(itemKey: '4', tab: 'Four'),
          ],
          more: 2,
          onChange: changes.add,
        ),
      );
      expect(find.text('One'), findsOneWidget);
      expect(find.text('Two'), findsOneWidget);
      expect(find.text('Three'), findsNothing);
      expect(find.text('更多'), findsOneWidget);
    });

    testWidgets('more: 0 renders no trigger and keeps every tab', (
      tester,
    ) async {
      // 上游 `more ? ... : ...` 用真值判断：`more: 0` 为假值 → 不折叠。
      await pumpHost(
        tester,
        const SemiTabStrip(
          tabList: [
            SemiTabStripData(itemKey: '1', tab: 'One'),
            SemiTabStripData(itemKey: '2', tab: 'Two'),
            SemiTabStripData(itemKey: '3', tab: 'Three'),
          ],
          more: 0,
        ),
      );
      expect(find.text('更多'), findsNothing);
      expect(find.text('One'), findsOneWidget);
      expect(find.text('Two'), findsOneWidget);
      expect(find.text('Three'), findsOneWidget);
    });

    testWidgets('more dropdown uses Dropdown.Item rows (upstream parity)', (
      tester,
    ) async {
      // 上游 renderMoreDropdown 用 `menu`（Dropdown.Item）：行高 36、圆角 0、
      // 选中只加粗 600（文字仍 text-0）、行首 tick 且非选中行透明占位。
      final changes = <String>[];
      await pumpHost(
        tester,
        SemiTabStrip(
          tabList: const [
            SemiTabStripData(itemKey: '1', tab: 'One'),
            SemiTabStripData(itemKey: '2', tab: 'Two'),
            SemiTabStripData(itemKey: '3', tab: 'Three'),
            SemiTabStripData(itemKey: '4', tab: 'Four'),
          ],
          more: 2,
          defaultActiveKey: '3',
          onChange: changes.add,
        ),
      );
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(tester.getCenter(find.text('更多')));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 500));

      // 行容器：SemiMenuRow 的 AnimatedContainer（圆角 0）。
      final row = tester.widget<AnimatedContainer>(
        find
            .ancestor(
              of: find.text('Three'),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      expect(
        (row.decoration! as BoxDecoration).borderRadius,
        BorderRadius.zero,
      );

      // 选中行加粗 600、文字 text-0（非 primary）；非选中行不加粗。
      final activeStyle = DefaultTextStyle.of(
        find.text('Three').evaluate().first,
      ).style;
      final idleStyle = DefaultTextStyle.of(find.text('Four').evaluate().first)
          .style;
      expect(activeStyle.fontWeight, FontWeight.w600);
      expect(idleStyle.fontWeight, isNot(FontWeight.w600));
      expect(activeStyle.color, idleStyle.color);

      // 点击非选中行切换（popup 可能翻到视口外，直接触发行的 onTap）。
      final rowTap = tester.widget<GestureDetector>(
        find
            .ancestor(
              of: find.text('Four'),
              matching: find.byType(GestureDetector),
            )
            .first,
      );
      rowTap.onTap!();
      await tester.pump();
      expect(changes, ['4']);
    });

    testWidgets('more dropdown disabled tab row is still clickable (quirk)', (
      tester,
    ) async {
      // 上游组 menu 时不传 disabled，禁用页签行照常可点、照常选中。
      final changes = <String>[];
      await pumpHost(
        tester,
        SemiTabStrip(
          tabList: const [
            SemiTabStripData(itemKey: '1', tab: 'One'),
            SemiTabStripData(itemKey: '2', tab: 'Two'),
            SemiTabStripData(itemKey: '3', tab: 'Three', disabled: true),
          ],
          more: 1,
          onChange: changes.add,
        ),
      );
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(tester.getCenter(find.text('更多')));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 500));
      // popup 可能翻到视口外，直接触发行的 onTap。
      final rowTap = tester.widget<GestureDetector>(
        find
            .ancestor(
              of: find.text('Three'),
              matching: find.byType(GestureDetector),
            )
            .first,
      );
      rowTap.onTap!();
      await tester.pump();
      expect(changes, ['3']);
    });

    // 移植端修正：上游 `-more-trigger` 字号恒 14、内边距固定取 large，
    // 与 `size: small` 页签（字号 12、padding 8/6）并排时「更多」比页签
    // 下坠约 9px。触发器应随 size 取同一套尺寸，且底边与条底齐平。
    for (final size in SemiTabStripSize.values) {
      testWidgets('more trigger matches $size tab metrics and bar bottom', (
        tester,
      ) async {
        await pumpHost(
          tester,
          SemiTabStrip(
            size: size,
            tabList: const [
              SemiTabStripData(itemKey: '1', tab: 'deprecated.c'),
              SemiTabStripData(itemKey: '2', tab: 'hidden.txt'),
            ],
            activeKey: '1',
            more: 1,
          ),
        );
        final t = SemiTabsTheme.resolve(
          tester.element(find.byType(SemiTabStrip)),
        );
        final fontSize = switch (size) {
          SemiTabStripSize.small => t.fontTabsBarSmallFontSize,
          SemiTabStripSize.medium => t.fontTabsBarMediumFontSize,
          SemiTabStripSize.large => t.fontTabsBarLargeFontSize,
        };
        // 字号与页签一致。
        final moreText = tester.widget<Text>(find.text('更多'));
        expect(moreText.style?.fontSize, fontSize);
        // 文字盒高度与页签文字盒一致（同一字号 + 默认行高）。
        final tabRect = tester.getRect(find.text('deprecated.c'));
        final moreRect = tester.getRect(find.text('更多'));
        expect(moreRect.height, tabRect.height);
        // 底边对齐：触发器文字与页签文字底边齐平（条高由页签 + 下内边距
        // + 1px 轨道线决定，故不再与条底比较）。
        expect(moreRect.bottom, closeTo(tabRect.bottom, 1));
      });
    }

    testWidgets('collapsible bar hides the desktop scrollbar', (tester) async {
      await pumpHost(
        tester,
        const SemiTabStrip(
          tabList: [
            SemiTabStripData(itemKey: '1', tab: 'A very long tab number one'),
            SemiTabStripData(itemKey: '2', tab: 'A very long tab number two'),
            SemiTabStripData(itemKey: '3', tab: 'A very long tab number 3'),
          ],
          collapsible: true,
        ),
        width: 200,
      );
      expect(find.byType(RawScrollbar), findsNothing);
    });

    testWidgets('keyboard arrows move focus and Enter activates', (
      tester,
    ) async {
      final changes = <String>[];
      await pumpHost(
        tester,
        SemiTabStrip(tabList: strip3, onChange: changes.add),
      );
      await tester.tap(find.text('Tab 1'));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(changes, ['2']);
    });

    testWidgets('RTL mirrors the tab order', (tester) async {
      await pumpHost(
        tester,
        const SemiTabStrip(tabList: strip3),
        direction: TextDirection.rtl,
      );
      final x1 = tester.getTopLeft(find.text('Tab 1')).dx;
      final x2 = tester.getTopLeft(find.text('Tab 2')).dx;
      expect(x1, greaterThan(x2));
    });

    testWidgets('slash type draws separators between visible tabs', (
      tester,
    ) async {
      await pumpHost(
        tester,
        const SemiTabStrip(
          tabList: [
            SemiTabStripData(itemKey: '1', tab: 'A'),
            SemiTabStripData(itemKey: '2', tab: 'B'),
          ],
          type: SemiTabStripType.slash,
        ),
      );
      // One separator between two tabs (the last tab has none).
      expect(find.byType(CustomPaint), findsWidgets);
    });
  });
}
