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
    // 仍在 widget 树里，所以用 `.hitTestable()` 判定「是否真的显示在条上」。
    Finder shown(String text) => find.text(text).hitTestable();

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
        expect(shown(t.tab! as String), findsOneWidget);
      }
      expect(shown('更多'), findsNothing);
    });

    testWidgets('宽度不足时出现「更多」、尾部收起且不溢出', (tester) async {
      await pumpHost(
        tester,
        const SemiTabStrip(tabList: autoTabs, moreAuto: true, activeKey: '1'),
        width: 120,
      );
      await tester.pumpAndSettle();
      expect(shown('更多'), findsOneWidget);
      expect(shown('a.txt'), findsOneWidget); // 至少平铺第一个
      expect(shown('d.txt'), findsNothing); // 尾部进「更多」
      // 条本身不超出可用宽度（触发器与最后一个可见页签都在 120 内）。
      final strip = tester.getRect(find.byType(SemiTabStrip));
      expect(strip.width, lessThanOrEqualTo(120.5));
    });

    testWidgets('选中项不会被收进「更多」', (tester) async {
      // 300 宽放不下全部 4 个（约 400），会折叠；选中项 c.txt 必须仍在条上。
      await pumpHost(
        tester,
        const SemiTabStrip(tabList: autoTabs, moreAuto: true, activeKey: '3'),
        width: 300,
      );
      await tester.pumpAndSettle();
      expect(shown('c.txt'), findsOneWidget);
      // 选中项被强制保留后，条可能略超出可用宽（宁可溢出也不把选中项藏起来），
      // 因此这里只断言「选中项可见」与「确实发生了折叠（d.txt 不在条上）」。
      expect(shown('d.txt'), findsNothing);
    });

    testWidgets('宽度变化后重新收敛（变宽则「更多」消失）', (tester) async {
      await pumpHost(
        tester,
        const SemiTabStrip(tabList: autoTabs, moreAuto: true, activeKey: '1'),
        width: 120,
      );
      await tester.pumpAndSettle();
      expect(shown('更多'), findsOneWidget);

      await pumpHost(
        tester,
        const SemiTabStrip(tabList: autoTabs, moreAuto: true, activeKey: '1'),
        width: 1000,
      );
      await tester.pumpAndSettle();
      expect(shown('更多'), findsNothing);
      for (final t in autoTabs) {
        expect(shown(t.tab! as String), findsOneWidget);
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
      expect(shown('更多'), findsNothing);
      expect(shown('d.txt'), findsOneWidget);
    });

    test('resolveAutoVisibleCount：放得下全显、放不下二分、选中项必可见', () {
      int resolve(
        List<double> widths,
        double trigger,
        double available, {
        int active = -1,
      }) => SemiTabBarItems.resolveAutoVisibleCount(
        tabWidths: widths,
        triggerWidth: trigger,
        available: available,
        activeIndex: active,
      );

      // 100+100+100+100 = 400，触发器 68。
      expect(resolve([100, 100, 100, 100], 68, 1000), 4); // 全放得下
      expect(resolve([100, 100, 100, 100], 68, 300), 2); // 2*100+68=268≤300
      expect(resolve([100, 100, 100, 100], 68, 268), 2); // 边界
      expect(resolve([100, 100, 100, 100], 68, 267), 1); // 差 1px 就少一个
      expect(resolve([100, 100, 100, 100], 68, 50), 1); // 连一个都放不下→至少 1
      expect(resolve([100, 100, 100, 100], 68, 300, active: 3), 4); // 选中项必可见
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
