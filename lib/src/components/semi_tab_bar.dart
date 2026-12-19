// SemiTabsHost / 条内核 — `SemiTabs` 与 `SemiTabStrip` **共用的 tab 条实现**。
//
// 两个组件此前各自抄了一份 TabBar.tsx + TabItem.tsx 的移植（`_TabItem`、
// `_MoreTrigger`、`_TabsArrow`、焦点环/斜线绘制器、bar 布局方法），两边逐行
// 相同、改一处漏一处（例：「更多」触发器的 size/垂直锚定修了两次）。现在
// 条只有这一份实现：
// - [SemiTabBar]（受控，无选中状态）：只管画条——页签项、溢出/更多下拉、
//   附加/中间插槽、键盘导航的内部焦点。
// - `SemiTabs` / `SemiTabStrip` 只持有选中状态并把各自的数据类映射成
//   [SemiTabData] 传进来；面板（pane）仍由 `SemiTabs` 自己渲染。
//
// 类型：跨组件共享的形态/尺寸/方向与页签数据用 `SemiTabs*`（`SemiTabsType`
// 等，语义与 `SemiTabStrip*` 一一对应，后者保留以不改公开 API）。
// 主题：全部来自 `SemiTabsTheme`，两个组件同源。
//
// HARDCODES（上游锚点逐字留档，原先分别记在两个组件文件头，现统一放此处）：
// - index.tsx:73 `showRestInDropdown = true`；:76 `arrowPosition = 'both'`
// - constants.ts `DEFAULT_ACTIVE_KEY: 1`；locale `more: '更多'` / `close: '关闭'`
// - TabBar.tsx `IconChevronDown` / `IconChevronLeft` / `IconChevronRight`；
//   TabItem.tsx `IconClose`
// - TabItem.tsx `data-tabkey` / `aria-selected` / `tabIndex={selected ? 0 : -1}`
// - tabs.scss:80 `@include font-size-regular`（页签字号 14）
// - tabs.scss:348 `:nth-of-type(1)`（首项 padding 置 0）
// - tabs.scss:124 关闭图标 `margin-left: 10px`
// - rtl.scss:33 `transform: scaleX(-1)`（RTL 箭头翻转）
// - tabs.scss:615 斜线分割 `linear-gradient(to bottom right, ...)`
// - tabs.scss:235 `overflow-y: auto`（折叠下拉最大高 300）
// - tabs.scss:612 slash `content: ""` 伪元素
// - tabs.scss:452 卡片左侧选中 `width: 1px`（::after 遮住轨道线）
//
// card 形态补记（真实 semi.css 2.105 computed style 对账）：
// - 卡片页签 `border: … solid` + `border-radius: 3 3 0 0`：描边贴圆角弧走
//   （`SemiTabsCardPainter` 逐边填充）；BoxDecoration 非均匀颜色 + 圆角
//   直接断言失败，ClipRRect 裁直角边框会把圆角描边切平。
// - 状态色：`:active`（fill-1）与 `.semi-tabs-tab-active`（transparent）同
//   权重、源序靠后 → 选中项按下也上 fill-1；选中项 hover 仍 transparent
//   （`&:hover` 列表 (0-4-0) 压过 `.tab:hover`）。
// - 竖向选中遮线条是 `::after` 盒外覆盖（`right: -1px`，RTL `left: -1px`），
//   页签自身 `border-right: none`（RTL `border-left: none`）。
// - 遮线（top `border-bottom: bg-1` / left `::after`）：上游用 bg-1 盖住
//   轨道线，只在条坐 bg-1 时成立（灰面板上露白线）；移植端以遮线色为源色
//   dstOut 擦除轨道线（条画进独立 saveLayer 隔离擦除），背景无关、bg-1 上
//   像素级等价。
// - ★RTL quirk：`.semi-rtl` 的 `.tab` 规则 (0-4-0) 压过 `.tab-active` →
//   竖向选中页签边框整体变透明；`border-radius` 不随 RTL 翻转。
// - `outline: 2px` + `outline-offset: -2px`（line 为 -1px）：环带 = 盒边内
//   侧 [-w-o, -o]（outline 盖在 border 之上）。

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../localization/semi_localizations.dart';
import '../overlay/tooltip_positioning.dart';
import '../theme/semi_tabs_theme.dart';
import '../theme/semi_tabs_theme_data.dart';
import '../theme/semi_theme.dart';
import '../theme/semi_theme_data.dart';
import '../tokens/token_types.dart';
import 'icon/semi_icon.dart';
import 'icon/semi_icon_data.dart';
import 'icon/semi_icons.dart';
import 'semi_dropdown.dart';
import 'semi_scroll_area.dart';
import 'semi_tabs.dart'
    show SemiTabData, SemiTabsPosition, SemiTabsSize, SemiTabsType;
import 'semi_tooltip.dart';

/// 条内核的内部接口：`SemiTabs` / `SemiTabStrip` 数据映射成条渲染所需参数。
///
/// 纯逻辑部分（[SemiTabBarItems]）与渲染部分（[SemiTabBar]）都只依赖它，
/// 选中状态由外壳持有。
class SemiTabBarController {
  const SemiTabBarController({
    required this.activeKey,
    required this.tabsMore,
    required this.tabsClose,
    this.onChange,
    this.onTabClick,
    this.onTabClose,
    this.renderMoreTrigger,
    this.tabBarExtraContent,
    this.tabBarMiddleContent,
    this.scrollWrap,
  });

  /// 当前选中键（受控；内核从不自己改选中）。null = 无选中。
  final String? activeKey;

  /// 「更多」触发器的本地化文案。
  final String tabsMore;

  /// 关闭按钮的无障碍文案。
  final String tabsClose;

  /// 选中变化（仅点击/键盘触发；内核只回调）。
  final ValueChanged<String>? onChange;

  /// 点击页签（含已选中项；禁用项不触发）。
  final ValueChanged<String>? onTabClick;

  /// 关闭（`closable` 页签的关闭按钮 / Delete 键；不删项）。
  final ValueChanged<String>? onTabClose;

  /// 自定义「更多」触发器。
  final Widget Function()? renderMoreTrigger;

  /// 右侧附加内容（`tabBarExtraContent`）。
  final Widget? tabBarExtraContent;

  /// 标签条与 extra 之间的插槽（`tabBarMiddleContent`）。
  final Widget? tabBarMiddleContent;

  /// 下拉的滚动包裹。
  final SemiScrollWrap? scrollWrap;
}

/// 条里各区域的纯计算：哪些页签可见、哪些进「更多」、每项的样式输入。
///
/// 与渲染无关，可单独测试；[SemiTabBar] 与两个外壳都用它，保证「按
/// `more` 折叠」的口径只有一处。
class SemiTabBarItems {
  const SemiTabBarItems({
    required this.tabList,
    required this.type,
    required this.size,
    required this.position,
    required this.collapsible,
    required this.more,
    required this.activeKey,
    this.moreAuto = false,
    this.visibleCountOverride,
  });

  final List<SemiTabData> tabList;
  final SemiTabsType type;
  final SemiTabsSize size;
  final SemiTabsPosition position;
  final bool collapsible;

  /// 收起项数（`more: n` → 保留前 `length - n` 项）。
  final int? more;

  final String? activeKey;

  /// 按可用宽度自动折叠：放得下就全部平铺、不渲染「更多」；放不下才把尾部
  /// 收进「更多」。仅在 `top` + line 形态生效（见 `SemiTabBar._buildTopBar`）。
  ///
  /// 与 [more] 互斥：`moreAuto` 为真时忽略 [more]（宽度决定折叠数）。
  final bool moreAuto;

  /// 自动折叠时由 [SemiTabBarAutoOverflow] 实测后回填的可见页签数；null 表示
  /// 尚未测量（此时按全部平铺渲染，测量帧结束后再收敛）。
  final int? visibleCountOverride;

  /// 实际生效的 `more`：collapsible 优先，`more: 0` 按上游真值语义不折叠；
  /// `moreAuto` 时不再按固定数量折叠。
  int? get effectiveMore => collapsible || moreAuto || more == 0 ? null : more;

  /// 平铺渲染的页签数。
  int get visibleCount {
    final override = visibleCountOverride;
    if (override != null) {
      return override.clamp(0, tabList.length);
    }
    final m = effectiveMore;
    if (m == null) return tabList.length;
    return tabList.length - (m < tabList.length ? m : tabList.length);
  }

  /// 是否渲染「更多」触发器（自动折叠时由实测的可见数决定）。
  bool get showsMore => effectiveMore != null || visibleCount < tabList.length;

  /// 复制并回填实测的可见页签数（自动折叠用）。
  SemiTabBarItems withVisibleCount(int count) => SemiTabBarItems(
    tabList: tabList,
    type: type,
    size: size,
    position: position,
    collapsible: collapsible,
    more: more,
    activeKey: activeKey,
    moreAuto: moreAuto,
    visibleCountOverride: count,
  );

  /// 平铺的页签（顺序保持）。
  List<SemiTabData> get visible => tabList.sublist(0, visibleCount);

  /// 进「更多」下拉的页签。
  List<SemiTabData> get rest => tabList.sublist(visibleCount);

  /// 第 [index] 个可见页签是否是「最后一个」（末项不留下右边距）。
  bool isLast(int index) => index == visibleCount - 1 && effectiveMore == null;

  bool isSelected(SemiTabData tab) => tab.itemKey == activeKey;

  /// 自动折叠（`moreAuto`）时，给定各页签实测宽与触发器宽，算出可见页签数。
  ///
  /// 纯函数（无渲染依赖），[SemiTabBarAutoOverflow] 与测试共用同一份口径：
  /// 1. 全部放得下（含触发器不占位）→ 全部可见；
  /// 2. 否则二分出最大的 `k` 使「前 k 个 + 触发器」≤ 可用宽；
  /// 3. 至少平铺第一个（宁可溢出也不显示空条）。
  ///
  /// **条绝不溢出**：可见数只由宽度决定，不因选中项而增加。选中项若落在被
  /// 收起的区间，它就在「更多」下拉里（下拉行带选中态），条本身不越界。
  /// 因此 [activeIndex] 不再参与计算（保留参数仅为兼容既有调用）。
  static int resolveAutoVisibleCount({
    required List<double> tabWidths,
    required double triggerWidth,
    required double available,
    int activeIndex = -1,
  }) {
    final n = tabWidths.length;
    if (n == 0) return 0;
    final totalAll = tabWidths.fold<double>(0, (a, b) => a + b);
    if (!available.isFinite || totalAll <= available) return n;
    int lo = 0, hi = n;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      final w = tabWidths.take(mid).fold<double>(0, (a, b) => a + b);
      if (w + triggerWidth <= available) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    // `lo` 已经是「最大的可行 k」：0 表示连「第一个页签 + 更多」都放不下。
    // 此时**只显示「更多」**（k=0），不要硬塞第一个页签——硬塞会把「更多」
    // 挤出条外（extra 底下），表现为「条里什么都没有 / 更多 跑到别处」。
    // 注意：放「更多」本身放得下时（triggerWidth ≤ available）k 不会为 0。
    return lo.clamp(0, n);
  }
}

/// 受控的 tab 条：**不持有选中状态**，供 [SemiTabs] / [SemiTabStrip] 共用。
///
/// 只画条（页签项 + 溢出/更多下拉 + 附加/中间插槽），并持有键盘导航所需的
/// 内部 [FocusNode]；选中切换只回调 [SemiTabBarController.onChange]。
/// pane（内容区）由 `SemiTabs` 自己渲染。
///
/// 与上游的对应关系：TabBar.tsx（纯条）+ TabItem.tsx，去掉 TabPane 与
/// index.tsx 的内容区。
class SemiTabBar extends StatefulWidget {
  const SemiTabBar({
    super.key,
    required this.items,
    required this.controller,
    this.collapsible = false,
    this.diagTag,
  });

  /// 条的计算输入（可见项、折叠项、选中键）。
  final SemiTabBarItems items;

  /// 回调与插槽。
  final SemiTabBarController controller;

  /// 横条滚动 + 两端箭头（上游 `collapsible: true | 'auto'`；`'auto'` 未移植，
  /// 二者在此等价）。
  final bool collapsible;

  /// TEMP-DIAG: 诊断标签（`SemiTabStrip` / `SemiTabs` 传入），定位后删除。
  final String? diagTag;

  @override
  State<SemiTabBar> createState() => _SemiTabBarState();
}

class _SemiTabBarState extends State<SemiTabBar> {
  final Map<String, FocusNode> _focusNodes = <String, FocusNode>{};
  final ScrollController _scroll = ScrollController();
  bool _canScrollStart = false;
  bool _canScrollEnd = false;

  /// 自动折叠（`moreAuto`）时由 [SemiTabBarAutoOverflow] 实测回填的可见页签数。
  int? _autoVisibleCount;

  /// 自动折叠时是否显示「更多」触发器（由布局实测回填；false 时**不放进树**，
  /// 这样 `find.text('更多')`、无障碍语义里都不会出现幽灵触发器）。
  bool _autoShowMore = true;

  SemiTabBarItems get items => widget.items;
  SemiTabBarController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_syncScrollArrows);
    _syncFocusNodes();
  }

  @override
  void didUpdateWidget(SemiTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameKeys(oldWidget.items.tabList, items.tabList)) {
      _syncFocusNodes();
    }
    // 页签集合或自动折叠开关变化时，旧的实测可见数作废（下一帧重测）。
    if (!_sameKeys(oldWidget.items.tabList, items.tabList) ||
        oldWidget.items.moreAuto != items.moreAuto) {
      _autoVisibleCount = null;
    }
  }

  /// 自动折叠布局算出可见页签数后的回填（仅变化时 setState）。
  void _onAutoResolved(int count, bool showMore) {
    if (!mounted) return;
    if (_autoVisibleCount == count && _autoShowMore == showMore) return;
    setState(() {
      _autoVisibleCount = count;
      _autoShowMore = showMore;
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  bool _sameKeys(List<SemiTabData> a, List<SemiTabData> b) =>
      a.length == b.length &&
      Iterable<int>.generate(a.length).every(
        (i) =>
            a[i].itemKey == b[i].itemKey &&
            a[i].disabled == b[i].disabled &&
            a[i].closable == b[i].closable,
      );

  void _syncFocusNodes() {
    final keys = items.tabList.map((tab) => tab.itemKey).toSet();
    _focusNodes.removeWhere((key, node) {
      if (keys.contains(key)) return false;
      node.dispose();
      return true;
    });
    for (final tab in items.tabList) {
      _focusNodes.putIfAbsent(tab.itemKey, FocusNode.new);
    }
  }

  SemiTabData _tabAt(int index) => items.tabList[index];

  void _select(String key) {
    if (key == items.activeKey) return;
    controller.onChange?.call(key);
  }

  void _handleTap(SemiTabData tab) {
    if (tab.disabled) return;
    _select(tab.itemKey);
    controller.onTabClick?.call(tab.itemKey);
  }

  /// 「更多」下拉行的点击。上游 `renderMoreDropdown` 组 menu 时**不传**
  /// `disabled`（TabBar.tsx:398-404），`Dropdown.Item` 只在 `disabled` 为真时
  /// 才屏蔽 `onClick`（dropdownItem.tsx:100-105）——因此下拉里的禁用页签
  /// 行照常可点、照常选中（上游 quirk）。这里同样不按 `disabled` 拦截。
  void _handleMoreRowTap(SemiTabData tab) {
    _select(tab.itemKey);
    controller.onTabClick?.call(tab.itemKey);
  }

  void _handleClose(SemiTabData tab) {
    if (tab.disabled) return;
    controller.onTabClose?.call(tab.itemKey);
  }

  KeyEventResult _handleKey(int index, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final visibleCount = items.visibleCount;
    final enabled = <int>[
      for (var i = 0; i < visibleCount; i++)
        if (!items.tabList[i].disabled) i,
    ];
    if (enabled.isEmpty) return KeyEventResult.ignored;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final position = enabled.indexOf(index);
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowDown) {
      final delta = key == LogicalKeyboardKey.arrowRight && rtl ? -1 : 1;
      final next =
          enabled[(position + delta + enabled.length) % enabled.length];
      _focusNodes[_tabAt(next).itemKey]?.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowUp) {
      final delta = key == LogicalKeyboardKey.arrowLeft && rtl ? -1 : 1;
      final next =
          enabled[(position - delta + enabled.length) % enabled.length];
      _focusNodes[_tabAt(next).itemKey]?.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space) {
      _handleTap(_tabAt(index));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      final tab = _tabAt(index);
      if (tab.closable && !tab.disabled) _handleClose(tab);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      _focusNodes[_tabAt(enabled.first).itemKey]?.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      _focusNodes[_tabAt(enabled.last).itemKey]?.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _syncScrollArrows() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final canStart = position.pixels > position.minScrollExtent + 0.5;
    final canEnd = position.pixels < position.maxScrollExtent - 0.5;
    if (canStart != _canScrollStart || canEnd != _canScrollEnd) {
      setState(() {
        _canScrollStart = canStart;
        _canScrollEnd = canEnd;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = SemiTabsTheme.resolve(context);
    final global = SemiTheme.of(context);
    // TEMP-DIAG: 帧后打印条自身的全局矩形与可见性，用于区分「没画」「画在别处」
    // 「被裁掉/被盖住」。定位后连同其它 TEMP-DIAG 一起删除。
    final tag = widget.diagTag;
    if (tag != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final box = context.findRenderObject();
        if (box is! RenderBox || !box.hasSize) {
          // ignore: avoid_print
          print('[moreAuto/$tag] GEOM no-size');
          return;
        }
        final topLeft = box.localToGlobal(Offset.zero);
        final rect = topLeft & box.size;
        // ignore: avoid_print
        print(
          '[moreAuto/$tag] GEOM rect=$rect '
          'attached=${box.attached} '
          'size=${box.size.width.toStringAsFixed(1)}x'
          '${box.size.height.toStringAsFixed(1)}',
        );
      });
    }
    return _buildBar(t, global);
  }

  // -- bar -------------------------------------------------------------------

  Widget _buildBar(SemiResolvedTabsThemeData t, SemiThemeData global) {
    if (widget.collapsible && items.position == SemiTabsPosition.top) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncScrollArrows());
    }
    final extra = _buildExtra(t);
    Widget bar;
    if (items.position == SemiTabsPosition.left) {
      bar = _buildLeftBar(t, global, extra);
    } else {
      final middle = _buildMiddle(t);
      final topBar = _buildTopBar(t, global);
      if (middle != null) {
        // tabs（内容宽）→ middle（撑满剩余）→ extra（贴右端）。
        //
        // 标签条**不能**用 `Flexible`：Flex 会按 flex 因子把剩余空间分给
        // 每个 flex 子节点，两个 flex:1 会各拿一半，标签条被压得比内容还窄。
        // 这里让它按内容取宽（非 flex 子节点），余量全给 `Expanded(middle)`。
        // 代价：标签总宽超过整行时会溢出——那种场景应该用 `collapsible`，
        // 而折叠态本来就会忽略 middle（见 `_buildMiddle`）。
        final middleBar = <Widget>[topBar, Expanded(child: middle)];
        if (extra != null) middleBar.add(extra);
        bar = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: middleBar,
        );
      } else {
        bar = topBar;
        if (extra != null) {
          bar = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: bar),
              extra,
            ],
          );
        }
      }
    }
    final decoration = _barDecoration(t);
    final result = decoration == null
        ? bar
        : DecoratedBox(decoration: decoration, child: bar);
    // card 的遮线带以 dstOut 擦除轨道线——条画进独立 saveLayer 隔离擦除
    // 范围（RepaintBoundary 的 OffsetLayer 不开离屏缓冲，混合模式会把组件
    // 背后的面板一起擦穿）。
    return items.type == SemiTabsType.card
        ? _SaveLayerScope(child: result)
        : result;
  }

  BoxDecoration? _barDecoration(SemiResolvedTabsThemeData t) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final top = items.position == SemiTabsPosition.top;
    if (items.type == SemiTabsType.line) {
      final side = BorderSide(
        color: t.colorTabsTabLineDefaultBorderDefault,
        width: t.widthTabsBarLineBorder,
      );
      return BoxDecoration(
        border: top
            ? Border(bottom: side)
            : Border(
                right: rtl ? BorderSide.none : side,
                left: rtl ? side : BorderSide.none,
              ),
      );
    }
    if (items.type == SemiTabsType.card) {
      final cardSide = BorderSide(
        color: t.colorTabsTabCardDefaultBorderDefault,
        width: t.widthTabsBarCardBorder,
      );
      return BoxDecoration(
        border: top
            ? Border(bottom: cardSide)
            : Border(
                right: rtl ? BorderSide.none : cardSide,
                left: rtl ? cardSide : BorderSide.none,
              ),
      );
    }
    return null;
  }

  Widget _buildTopBar(
    SemiResolvedTabsThemeData t,
    SemiThemeData global, {
    Widget? extra,
  }) {
    // 按宽度自动折叠：仅 top + line 形态（其余形态保持固定 `more` 语义）。
    // 注意：自动折叠分支**不在这里**处理 extra——`_buildBar` 会把 extra 作为
    // 兄弟节点放到条右侧，条按内容取宽（`Flexible`），因此这里返回的条只需
    // 按自身可用宽折叠。extra 的占位由 `_buildBar` 的 `Flexible` 布局保证。
    if (this.items.moreAuto &&
        !widget.collapsible &&
        this.items.type == SemiTabsType.line &&
        this.items.position == SemiTabsPosition.top) {
      // 条按内容取宽（`Flexible(fit: loose)`）、extra 作为兄弟节点贴右端：
      // 这样 extra 位置与原布局一致，而条在宽松约束下由内核按内容定宽，
      // 内核再用 `LayoutBuilder` 给出的整行宽与 extra 的占位算可见页签数。
      // 在 `LayoutBuilder` 给出的**确定整行宽**下布局：条按内容取宽
      // （`ConstrainedBox(maxWidth: 行宽)` + 左对齐），extra 贴右侧。
      //
      // 不能用 `Row` + `Flexible`：`Row` 布局时 `Flexible` 子节点在无界宽度
      // 阶段会拿到 `maxWidth = infinity`，内核据此判定「父级没给可用宽」→ 全部
      // 平铺，条宽变成所有页签之和并溢出到 extra 底下（真机上表现为条跑到面板
      // 外面、看起来「一个 tab 都没有」）。
      final extraWidget = extra;
      return LayoutBuilder(
        builder: (context, constraints) => Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Flexible(
                  fit: FlexFit.loose,
                  child: _buildAutoTopBar(
                    t,
                    global,
                    maxRowWidth: constraints.maxWidth,
                  ),
                ),
                ?extraWidget,
              ],
            ),
          ),
        ),
      );
    }
    final items = _buildBarItems(t, global);
    if (widget.collapsible) {
      return Row(
        // 上游 `.semi-tabs-bar-collapse { align-items: center }`。
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _buildArrow(t, start: true, onTap: () => _scrollBy(-80)),
          Flexible(
            // 上游折叠条只用箭头滚动、无滚动条——关掉桌面端 ScrollBehavior
            // 自动包上的 RawScrollbar（`copyWith(scrollbars: false)`）。
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(scrollbars: false),
              child: SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                child: Row(mainAxisSize: MainAxisSize.min, children: items),
              ),
            ),
          ),
          _buildArrow(t, start: false, onTap: () => _scrollBy(80)),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: items,
    );
  }

  /// 自动折叠的顶栏：用 [SemiTabBarAutoOverflow]（自定义 RenderBox）在一次
  /// 布局里实测每个页签宽度并二分出可见数；`_autoVisibleCount` 是上一帧的
  /// 实测结果，用于决定「更多」下拉里放哪些页签。
  ///
  /// 首次布局前 `_autoVisibleCount == null`：先按全部平铺渲染（触发器不出现），
  /// 布局回调回填后立即收敛——不会出现「先闪一下更多」。
  Widget _buildAutoTopBar(
    SemiResolvedTabsThemeData t,
    SemiThemeData global, {
    required double maxRowWidth,
  }) {
    // ★子节点**永远是全部页签 + 触发器**，不按 `_autoVisibleCount` 增删。
    // 布局必须量到每个页签的真实宽度才能正确二分；若先把「上一帧判定为收起」
    // 的页签换成占位，布局就再也量不到它们的宽度，只能沿用旧结论——一旦
    // 误判就永远收敛不回来（表现为「明明放得下却只剩一两个页签」）。
    //
    // 「更多」下拉内容按上一帧实测的可见数切分；`_onAutoResolved` 回填后更新。
    final count = (_autoVisibleCount ?? items.tabList.length).clamp(
      0,
      items.tabList.length,
    );
    final tabs = <Widget>[
      for (var i = 0; i < items.tabList.length; i++)
        _wrapItem(
          _buildBarItem(items.tabList[i], i, false, t, global),
          last: false,
          t: t,
        ),
    ];
    final activeIndex = items.activeKey == null
        ? -1
        : items.tabList.indexWhere((tab) => tab.itemKey == items.activeKey);
    return SemiTabBarAutoOverflow(
      tabCount: items.tabList.length,
      activeIndex: activeIndex,
      onResolved: _onAutoResolved,
      hasTrigger: _autoShowMore,
      availableWidth: maxRowWidth,
      diagTag: widget.diagTag,
      children: <Widget>[
        ...tabs,
        if (_autoShowMore)
          _buildMoreTrigger(items.tabList.sublist(count), t, global),
      ],
    );
  }



  Widget _buildLeftBar(
    SemiResolvedTabsThemeData t,
    SemiThemeData global,
    Widget? extra,
  ) {
    final items = _buildBarItems(t, global);
    // card 左向等宽铺满（上游 `.semi-tabs-bar-left` flex column + stretch），
    // 选中项遮线条才能盖住条侧轨道线；bar 在 Row 里是 intrinsic 宽，
    // `IntrinsicWidth` 先定宽为最宽项（上游 flex 行为）。
    final card = this.items.type == SemiTabsType.card;
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: card
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.start,
      children: [
        ...items,
        if (extra != null)
          Align(alignment: AlignmentDirectional.centerEnd, child: extra),
      ],
    );
    if (!card) return column;
    // 上游 `.semi-tabs-bar-left { border-right: 1px }` 是 CSS 边框盒：页签
    // 铺满内容盒（轨道线在盒内 1px 边带），`::after { right: -1px }` 遮线
    // 正好落在边带上——Flutter DecoratedBox 不内缩子项，手动让出 1px。
    return IntrinsicWidth(
      child: Padding(
        padding: EdgeInsetsDirectional.only(end: t.widthTabsBarCardBorder),
        child: column,
      ),
    );
  }

  void _scrollBy(double delta) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
    );
  }

  Widget _buildArrow(
    SemiResolvedTabsThemeData t, {
    required bool start,
    required VoidCallback onTap,
  }) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final enabled = start ? _canScrollStart : _canScrollEnd;
    final icon = start
        ? (rtl ? SemiIcons.chevronRight : SemiIcons.chevronLeft)
        : (rtl ? SemiIcons.chevronLeft : SemiIcons.chevronRight);
    return Padding(
      padding: EdgeInsetsDirectional.only(
        end: start ? t.spacingTabsOverflowIconMarginRight : 0,
        start: start ? 0 : t.spacingTabsOverflowIconMarginLeft,
      ),
      child: _TabsArrow(
        icon: icon,
        enabled: enabled,
        t: t,
        onTap: enabled ? onTap : null,
      ),
    );
  }

  List<Widget> _buildBarItems(
    SemiResolvedTabsThemeData t,
    SemiThemeData global, {
    int? visibleCount,
    bool? showMore,
  }) {
    final items = <Widget>[];
    final count = (visibleCount ?? this.items.visibleCount).clamp(
      0,
      this.items.tabList.length,
    );
    final showMoreTrigger = showMore ?? this.items.showsMore;
    for (var i = 0; i < count; i++) {
      // `more` 时触发器是同级元素：最后一个可见页签仍保留右侧间距（上游
      // `:not(:last-of-type)` 只算 `.semi-tabs-tab` 兄弟节点）。
      final last = i == count - 1 && !showMoreTrigger;
      items.add(
        _wrapItem(
          _buildBarItem(this.items.tabList[i], i, last, t, global),
          last: last,
          t: t,
        ),
      );
    }
    if (showMoreTrigger) {
      return <Widget>[
        _buildMoreAnchor(
          _buildMoreTrigger(this.items.tabList.sublist(count), t, global),
          t,
          items,
        ),
      ];
    }
    return items;
  }

  /// 「更多」触发器的垂直锚定（底边钉到条底）。
  ///
  /// 顶栏行是 `crossAxisAlignment: start`：非折叠分支里条高取内容最大高度
  /// （页签 + 底部 1px 轨道线），而 `extra` / `_buildMiddle` 被显式包成条高
  /// 再 `center`。触发器没有这层包裹时按自身高度从顶部排放，于是与页签
  /// 各自由上方 padding 决定文字位置——页签 small（padding 8/6）与触发器
  /// large（16/14）并排就会错位约 9px。
  ///
  /// 这里把触发器底边钉到条底，文字自然贴着轨道线，与页签文字同一水平线：
  /// - 条高由可见页签决定（`IntrinsicHeight` 收束到最高子项），只补底部
  ///   1px 轨道线，因此不会把条撑得比页签高；
  /// - `left` 方向（条是竖向 Row）不参与，保持原样。
  Widget _buildMoreAnchor(
    Widget child,
    SemiResolvedTabsThemeData t,
    List<Widget> tabs,
  ) {
    if (items.type != SemiTabsType.line ||
        items.position != SemiTabsPosition.top) {
      return child;
    }
    // 条高 = 可见页签内容高 + `border-bottom`（`Decoration` 里画的轨道线）。
    return IntrinsicHeight(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final tab in tabs) Flexible(child: tab),
          Align(alignment: Alignment.bottomLeft, child: child),
        ],
      ),
    );
  }

  Widget _wrapItem(
    Widget child, {
    required bool last,
    required SemiResolvedTabsThemeData t,
  }) {
    final top = items.position == SemiTabsPosition.top;
    EdgeInsetsGeometry? margin;
    if (top) {
      final gap = switch (items.type) {
        SemiTabsType.line => t.spacingTabsBarLineTabMarginRight,
        SemiTabsType.card => t.spacingTabsBarCardTabMarginRight,
        SemiTabsType.button => t.spacingTabsBarButtonTabMarginRight,
        SemiTabsType.slash => t.spacingTabsBarSlashMarginRight,
      };
      if (!last && gap > 0) {
        margin = EdgeInsetsDirectional.only(end: gap);
      }
    } else if (items.type == SemiTabsType.card) {
      // 上游 `&:not(:last-of-type) { margin-bottom }`——末项不留下间距。
      if (!last) {
        margin = EdgeInsetsDirectional.only(
          bottom: t.spacingTabsBarCardTabLeftMarginBottom,
        );
      }
    } else if (items.type == SemiTabsType.button) {
      if (!last) {
        margin = EdgeInsetsDirectional.only(
          bottom: t.spacingTabsBarButtonTabLeftMarginBottom,
        );
      }
    }
    return margin == null ? child : Padding(padding: margin, child: child);
  }

  Widget _buildBarItem(
    SemiTabData tab,
    int index,
    bool last,
    SemiResolvedTabsThemeData t,
    SemiThemeData global,
  ) {
    return _TabItem(
      key: ValueKey('tab-${tab.itemKey}'),
      data: tab,
      selected: items.isSelected(tab),
      type: items.type,
      size: items.size,
      position: items.position,
      first: index == 0,
      last: last,
      t: t,
      global: global,
      focusNode: _focusNodes[tab.itemKey],
      onTap: () => _handleTap(tab),
      onClose: () => _handleClose(tab),
      onKeyEvent: (event) => _handleKey(index, event),
    );
  }

  Widget _buildMoreTrigger(
    List<SemiTabData> rest,
    SemiResolvedTabsThemeData t,
    SemiThemeData global,
  ) {
    final custom = controller.renderMoreTrigger;
    final trigger = custom != null
        ? custom()
        : _MoreTrigger(
            t: t,
            global: global,
            type: items.type,
            size: items.size,
            text: controller.tabsMore,
          );
    // 上游 `renderMoreDropdown`（TabBar.tsx:393-409）用 `menu` 而非自绘 `render`：
    // 行 = `Dropdown.Item`（`.semi-dropdown-item`），面板 = `SemiMenuSurface`
    // （`ul.semi-dropdown-menu`，上下 padding 4、内容自适应宽、行 max-width 280）。
    // 由此拿到上游行/面板样式：左右 padding 12/16、圆角 0、选中只加粗 600
    // （文字仍 text-0）、行首 12px tick 且非选中行用透明 tick 占位、无 300
    // 封顶/滚动；并顺带获得方向键/首字母导航。（行高：上游 padding 8+8 + CSS
    // 行高 20 = 36；移植端 SemiText 不设 TextStyle.height，行盒按字体自然
    // 度量约 24——与其余 SemiDropdown 一致，非本处特有。）上游组 menu 时
    // **不传** `disabled`（TabBar.tsx:398-404），行看起来正常、点击照常选中
    // ——这里同样不传，保持等价。
    return SemiDropdown(
      trigger: SemiTooltipTrigger.hover,
      position: SemiTooltipPosition.bottomLeft,
      showTick: true,
      clickToHide: true,
      scrollWrap: controller.scrollWrap,
      menu: <SemiDropdownNode>[
        for (final tab in rest)
          SemiDropdownItemData(
            name: tab.tab is Widget ? tab.tab! as Widget : tab.tab?.toString(),
            icon: tab.icon,
            active: items.isSelected(tab),
            onTap: () => _handleMoreRowTap(tab),
          ),
      ],
      child: trigger,
    );
  }

  /// `tabBarMiddleContent` 的高度包裹（与 [_buildExtra] 同规则）。
  ///
  /// 只有在生效条件下才返回非 null：`top` 位置 + 非折叠。
  Widget? _buildMiddle(SemiResolvedTabsThemeData t) {
    final middle = controller.tabBarMiddleContent;
    if (middle == null) return null;
    if (items.position != SemiTabsPosition.top || widget.collapsible) {
      return null;
    }
    if (items.type != SemiTabsType.line) return middle;
    final lineHeight = items.size == SemiTabsSize.small
        ? t.fontTabsBarExtraSmallLineHeight
        : t.fontTabsBarExtraLargeLineHeight;
    final height = items.size == SemiTabsSize.small
        ? t.heightTabsBarExtraSmall
        : t.heightTabsBarExtraLarge;
    return SizedBox(
      height: height,
      child: SizedBox(height: lineHeight, child: middle),
    );
  }

  Widget? _buildExtra(SemiResolvedTabsThemeData t) {
    final extra = controller.tabBarExtraContent;
    if (extra == null) return null;
    Widget child = Container(
      padding: EdgeInsets.symmetric(
        vertical: t.spacingTabsBarExtraPaddingY,
        horizontal: t.spacingTabsBarExtraPaddingX,
      ),
      child: extra,
    );
    if (items.type == SemiTabsType.line) {
      final lineHeight = items.size == SemiTabsSize.small
          ? t.fontTabsBarExtraSmallLineHeight
          : t.fontTabsBarExtraLargeLineHeight;
      final height = items.size == SemiTabsSize.small
          ? t.heightTabsBarExtraSmall
          : t.heightTabsBarExtraLarge;
      child = SizedBox(
        height: height,
        child: SizedBox(
          height: lineHeight,
          // `widthFactor: 1`：按内容取宽（否则无界宽约束下 `Align` 会撑满，
          // 自动折叠量 extra 宽度时会被算成整行宽）。
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 1,
            child: child,
          ),
        ),
      );
    }
    return child;
  }
}

// -- bar item ---------------------------------------------------------------

class _TabItem extends StatefulWidget {
  const _TabItem({
    super.key,
    required this.data,
    required this.selected,
    required this.type,
    required this.size,
    required this.position,
    required this.first,
    required this.last,
    required this.t,
    required this.global,
    required this.focusNode,
    required this.onTap,
    required this.onClose,
    required this.onKeyEvent,
  });

  final SemiTabData data;
  final bool selected;
  final SemiTabsType type;
  final SemiTabsSize size;
  final SemiTabsPosition position;
  final bool first;
  final bool last;
  final SemiResolvedTabsThemeData t;
  final SemiThemeData global;
  final FocusNode? focusNode;
  final VoidCallback onTap;
  final VoidCallback onClose;
  final KeyEventResult Function(KeyEvent event) onKeyEvent;

  @override
  State<_TabItem> createState() => _TabItemState();
}

class _TabItemState extends State<_TabItem> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  /// Mirrors the browser `:focus-visible` heuristic (the button
  /// `_keyboardUsed` gate): the outline only paints after keyboard input,
  /// never after mouse interaction.
  bool _keyboardUsed = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    super.dispose();
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (event is KeyDownEvent && !_keyboardUsed && mounted) {
      setState(() => _keyboardUsed = true);
    }
    return false;
  }

  bool get _disabled => widget.data.disabled;

  Color get _textColor {
    final t = widget.t;
    if (_disabled) {
      return _hovered
          ? t.colorTabsTabLineDisabledTextHover
          : t.colorTabsTabLineDisabledTextDefault;
    }
    if (widget.selected) {
      return widget.type == SemiTabsType.button
          ? t.colorTabsTabButtonSelectedTextDefault
          : t.colorTabsTabLineSelectedTextDefault;
    }
    if (widget.type == SemiTabsType.button) {
      // 按钮式非选中项只换底色，文字保持 `$color-tabs_tab_button-text-default`。
      return t.colorTabsTabButtonTextDefault;
    }
    if (_pressed) return t.colorTabsTabLineDefaultTextActive;
    if (_hovered) return t.colorTabsTabLineDefaultTextHover;
    return t.colorTabsTabLineDefaultTextDefault;
  }

  Color get _iconColor {
    final t = widget.t;
    if (widget.selected) return t.colorTabsTabSelectedIconDefault;
    if (_pressed) return t.colorTabsTabIconActive;
    if (_hovered) return t.colorTabsTabIconHover;
    return t.colorTabsTabIconDefault;
  }

  Color get _background {
    final t = widget.t;
    if (_disabled) return const Color(0x00000000);
    switch (widget.type) {
      case SemiTabsType.line:
        if (widget.position == SemiTabsPosition.left) {
          if (widget.selected) {
            return t.colorTabsTabLineVerticalSelectedBgDefault;
          }
          if (_pressed) return t.colorTabsTabLineVerticalBgActive;
          if (_hovered) return t.colorTabsTabLineVerticalBgHover;
        }
        return const Color(0x00000000);
      case SemiTabsType.card:
        // 上游 `:active`（源序靠后）压过 `.tab-active` 的 transparent——
        // 选中项按下也上 fill-1；选中项 hover 仍 transparent。
        if (_pressed) return t.colorTabsTabCardBgActive;
        if (widget.selected) return const Color(0x00000000);
        if (_hovered) return t.colorTabsTabCardBgHover;
        return const Color(0x00000000);
      case SemiTabsType.button:
        if (widget.selected) return t.colorTabsTabButtonSelectedBgDefault;
        if (_pressed) return t.colorTabsTabButtonBgActive;
        if (_hovered) return t.colorTabsTabButtonBgHover;
        return const Color(0x00000000);
      case SemiTabsType.slash:
        return const Color(0x00000000);
    }
  }

  Border? get _border {
    final t = widget.t;
    final top = widget.position == SemiTabsPosition.top;
    final transparent = const Color(0x00000000);
    switch (widget.type) {
      case SemiTabsType.line:
        final color = widget.selected
            ? t.colorTabsTabLineIndicatorSelectedIconDefault
            : _pressed
            ? t.colorTabsTabLineDefaultBorderActive
            : _hovered
            ? t.colorTabsTabLineDefaultBorderHover
            : transparent;
        final side = BorderSide(
          color: _disabled ? transparent : color,
          width: t.widthTabsBarLineTabBorder,
        );
        return top
            ? Border(bottom: side)
            : Border(
                right: Directionality.of(context) == TextDirection.rtl
                    ? side
                    : BorderSide.none,
                left: Directionality.of(context) == TextDirection.rtl
                    ? BorderSide.none
                    : side,
              );
      case SemiTabsType.card:
        // card 四边走 `SemiTabsCardPainter`（非均匀颜色 + 圆角），盒装饰
        // 只留底色。
        return null;
      case SemiTabsType.button:
      case SemiTabsType.slash:
        return null;
    }
  }

  /// card 盒边（上游 `border: … solid` / `border-…: none`，真实 semi.css
  /// computed style 对账）。
  ///
  /// top：未选中 `border-bottom: none`、选中 `border-bottom: bg-1`——两态
  /// 等高（8+0 = 7+1）；底边即遮线带，只作布局占位（盖线改由遮线带擦除，
  /// 见 [SemiTabsCardPainter]）。
  /// left：`border-right: none`（RTL `border-left: none`），选中遮线条是
  /// 盒外 `::after`；★RTL 选中项边框被 `.tab` 规则刷成透明（上游 quirk）。
  ({BorderSide top, BorderSide right, BorderSide bottom, BorderSide left})
  _cardSides(SemiResolvedTabsThemeData t) {
    final width = t.widthTabsBarCardBorder;
    if (widget.position == SemiTabsPosition.top) {
      final edge = BorderSide(
        color: widget.selected
            ? t.colorTabsTabCardIndicatorSelectedIconDefault
            : const Color(0x00000000),
        width: width,
      );
      return (
        top: edge,
        left: edge,
        right: edge,
        bottom: widget.selected
            ? BorderSide(
                color: t.colorTabsTabCardSelectedBgDefault,
                width: width,
              )
            : BorderSide.none,
      );
    }
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final edge = BorderSide(
      color: widget.selected && !rtl
          ? t.colorTabsTabCardIndicatorSelectedIconDefault
          : const Color(0x00000000),
      width: width,
    );
    return (
      top: edge,
      bottom: edge,
      left: rtl ? BorderSide.none : edge,
      right: rtl ? edge : BorderSide.none,
    );
  }

  /// 选中项的遮线带（上游 top 的 `border-bottom: bg-1` / left 的 `::after`）：
  /// 以遮线色为源色擦除轨道线（背景无关），见 [SemiTabsCardPainter]。
  ({SemiTabsCardMaskSide side, Color color})? _cardMask(
    SemiResolvedTabsThemeData t,
  ) {
    if (widget.type != SemiTabsType.card || !widget.selected) {
      return null;
    }
    if (widget.position == SemiTabsPosition.top) {
      return (
        side: SemiTabsCardMaskSide.bottom,
        color: t.colorTabsTabCardSelectedBgDefault,
      );
    }
    return (
      side: Directionality.of(context) == TextDirection.rtl
          ? SemiTabsCardMaskSide.left
          : SemiTabsCardMaskSide.right,
      color: t.colorTabsTabCardSelectedBgDefault,
    );
  }

  BorderRadius? get _radius {
    final t = widget.t;
    switch (widget.type) {
      case SemiTabsType.card:
        return widget.position == SemiTabsPosition.top
            ? t.radiusTabsTabCard
            : t.radiusTabsTabCardLeft;
      case SemiTabsType.button:
        return BorderRadius.circular(t.radiusTabsTabButton);
      case SemiTabsType.line:
      case SemiTabsType.slash:
        return null;
    }
  }

  EdgeInsetsGeometry get _padding {
    final t = widget.t;
    if (widget.position == SemiTabsPosition.top) {
      switch (widget.type) {
        case SemiTabsType.line:
          final (top, right, bottom, left) = switch (widget.size) {
            SemiTabsSize.small => (
              t.spacingTabsBarLineTabSmallPaddingTop,
              t.spacingTabsBarLineTabSmallPaddingRight,
              t.spacingTabsBarLineTabSmallPaddingBottom,
              t.spacingTabsBarLineTabSmallPaddingLeft,
            ),
            SemiTabsSize.medium => (
              t.spacingTabsBarLineTabMediumPaddingTop,
              t.spacingTabsBarLineTabMediumPaddingRight,
              t.spacingTabsBarLineTabMediumPaddingBottom,
              t.spacingTabsBarLineTabMediumPaddingLeft,
            ),
            SemiTabsSize.large => (
              t.spacingTabsBarLineTabPaddingTop,
              t.spacingTabsBarLineTabPaddingRight,
              t.spacingTabsBarLineTabPaddingBottom,
              t.spacingTabsBarLineTabPaddingLeft,
            ),
          };
          return EdgeInsetsDirectional.fromSTEB(
            widget.first ? 0 : left,
            top,
            right,
            bottom,
          );
        case SemiTabsType.card:
          final sides = _cardSides(t);
          final (top, right, bottom, left) = widget.selected
              ? (
                  t.spacingTabsBarCardTabActivePaddingTop,
                  t.spacingTabsBarCardTabActivePaddingRight,
                  t.spacingTabsBarCardTabActivePaddingBottom,
                  t.spacingTabsBarCardTabActivePaddingLeft,
                )
              : (
                  t.spacingTabsBarCardTabPaddingY,
                  t.spacingTabsBarCardTabPaddingX,
                  t.spacingTabsBarCardTabPaddingY,
                  t.spacingTabsBarCardTabPaddingX,
                );
          // 边框占位（CSS border-box）：padding + border 宽。
          return EdgeInsets.only(
            top: top + sides.top.width,
            right: right + sides.right.width,
            bottom: bottom + sides.bottom.width,
            left: left + sides.left.width,
          );
        case SemiTabsType.button:
          return EdgeInsetsDirectional.symmetric(
            vertical: t.spacingTabsBarButtonTabPaddingY,
            horizontal: t.spacingTabsBarButtonTabPaddingX,
          );
        case SemiTabsType.slash:
          return EdgeInsetsDirectional.fromSTEB(
            widget.first ? 0 : t.spacingTabsBarSlashTabPaddingX,
            t.spacingTabsBarSlashTabPaddingY,
            t.spacingTabsBarSlashTabPaddingX,
            t.spacingTabsBarSlashTabPaddingY,
          );
      }
    }
    switch (widget.type) {
      case SemiTabsType.line:
        final padding = switch (widget.size) {
          SemiTabsSize.small => t.spacingTabsBarLineTabLeftSmallPadding,
          SemiTabsSize.medium => t.spacingTabsBarLineTabLeftMediumPadding,
          SemiTabsSize.large => t.spacingTabsBarLineTabLeftPadding,
        };
        return EdgeInsets.all(padding);
      case SemiTabsType.card:
        final sides = _cardSides(t);
        final (top, right, bottom, left) = widget.selected
            ? (
                t.spacingTabsBarCardTabLeftActivePaddingY,
                t.spacingTabsBarCardTabLeftActivePaddingX,
                t.spacingTabsBarCardTabLeftActivePaddingY,
                t.spacingTabsBarCardTabLeftActivePaddingX,
              )
            : (
                t.spacingTabsBarCardTabPaddingY,
                t.spacingTabsBarCardTabPaddingX,
                t.spacingTabsBarCardTabPaddingY,
                t.spacingTabsBarCardTabPaddingX,
              );
        return EdgeInsets.only(
          top: top + sides.top.width,
          right: right + sides.right.width,
          bottom: bottom + sides.bottom.width,
          left: left + sides.left.width,
        );
      case SemiTabsType.button:
        return EdgeInsetsDirectional.symmetric(
          vertical: t.spacingTabsBarButtonTabPaddingY,
          horizontal: t.spacingTabsBarButtonTabPaddingX,
        );
      case SemiTabsType.slash:
        return EdgeInsetsDirectional.symmetric(
          vertical: t.spacingTabsBarSlashTabPaddingY,
          horizontal: t.spacingTabsBarSlashTabPaddingX,
        );
    }
  }

  Duration get _transitionDuration {
    final t = widget.t;
    return switch (widget.type) {
      SemiTabsType.line => t.transitionDurationTabsTabLineBorder,
      SemiTabsType.card => t.transitionDurationTabsTabCardBg,
      SemiTabsType.button => t.transitionDurationTabsTabButtonBg,
      SemiTabsType.slash => t.transitionDurationTabsTabLineText,
    };
  }

  // `transition_delay-*`（默认 0ms）无 AnimatedContainer 对应，留档不消费：
  // transitionDelayTabsTabLineBorder / transitionDelayTabsTabLineText /
  // transitionDelayTabsTabButtonBg / transitionDelayTabsTabCardBg。
  Curve get _transitionCurve {
    final t = widget.t;
    return switch (widget.type) {
      SemiTabsType.line => t.transitionFunctionTabsTabLineBorder,
      SemiTabsType.card => t.transitionFunctionTabsTabCardBg,
      SemiTabsType.button => t.transitionFunctionTabsTabButtonBg,
      SemiTabsType.slash => t.transitionFunctionTabsTabLineText,
    };
  }

  SemiTransform get transform {
    final t = widget.t;
    return switch (widget.type) {
      SemiTabsType.line => t.transformScaleTabsTabLineItem,
      SemiTabsType.card => t.transformScaleTabsTabCardItem,
      SemiTabsType.button => t.transformScaleTabsTabButtonItem,
      SemiTabsType.slash => t.transformScaleTabsTabLineItem,
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final fontSize = switch (widget.size) {
      SemiTabsSize.small => t.fontTabsBarSmallFontSize,
      SemiTabsSize.medium => t.fontTabsBarMediumFontSize,
      SemiTabsSize.large => t.fontTabsBarLargeFontSize,
    };
    final weight = widget.selected
        ? t.fontTabsTabActiveFontWeight
        : t.fontTabsTabFontWeight;
    final label = _label(widget.data.tab);
    final strings = SemiLocalizations.of(context);

    Widget core = AnimatedContainer(
      duration: _transitionDuration,
      curve: _transitionCurve,
      padding: _padding,
      decoration: BoxDecoration(
        color: _background,
        border: _border,
        // card 四边（非均匀颜色 + 圆角）走 `SemiTabsCardPainter`，盒装饰
        // 只留底色 + 同形圆角。
        borderRadius: _radius,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.data.icon != null)
            Padding(
              padding: EdgeInsetsDirectional.only(
                end: t.spacingTabsTabIconMarginRight,
              ),
              child: Padding(
                padding: EdgeInsets.only(top: t.spacingTabsTabIconTop),
                child: IconTheme.merge(
                  data: IconThemeData(
                    size: 14,
                    color: _disabled ? null : _iconColor,
                  ),
                  child: widget.data.icon!,
                ),
              ),
            ),
          Flexible(
            child: DefaultTextStyle.merge(
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: weight,
                color: _textColor,
              ),
              child: label,
            ),
          ),
          if (widget.data.closable)
            // 关闭图标 `margin-left: 10px`（tabs.scss:124）。
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 10),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _disabled ? null : widget.onClose,
                child: Semantics(
                  button: true,
                  label: strings.close,
                  child: SemiIcon(
                    SemiIcons.close,
                    customSize: 14,
                    color: widget.global.colors.colorText2,
                  ),
                ),
              ),
            ),
          if (widget.type == SemiTabsType.slash && !widget.last)
            Padding(
              padding: EdgeInsetsDirectional.only(
                start: t.spacingTabsBarSlashLineMarginLeft,
                top: t.spacingTabsBarSlashLineMarginTop,
                bottom: t.spacingTabsBarSlashLineMarginBottom,
              ),
              child: SizedBox(
                width: t.widthTabsTabSlashLine,
                height: t.heightTabsTabSlashLine,
                child: CustomPaint(
                  painter: _SlashPainter(t.colorTabsTabSlashLine),
                ),
              ),
            ),
        ],
      ),
    );

    core = Transform.scale(
      // tabs.scss `transform: scale($transform_scale-tabs_tab_*-item)`（token =
      // scale(1,1) 恒等）。
      scaleX: transform.scaleX,
      scaleY: transform.scaleY,
      child: core,
    );

    if (widget.type == SemiTabsType.card) {
      // 盒边描边贴圆角弧走（ClipRRect 裁直角边框会把角切平）；选中项的
      // 遮线带画在 Transform 之外（同一条 RepaintBoundary 画布上，dstOut
      // 擦除才够得着条底/条侧的轨道线）。
      final sides = _cardSides(t);
      final mask = _cardMask(t);
      core = CustomPaint(
        foregroundPainter: SemiTabsCardPainter(
          top: sides.top,
          right: sides.right,
          bottom: sides.bottom,
          left: sides.left,
          borderRadius: _radius!,
          maskSide: mask?.side,
          maskColor: mask?.color,
        ),
        child: core,
      );
    }

    if (_focused && _keyboardUsed) {
      // `&:focus-visible { outline: $width-tabs-outline solid
      // $color-tabs_tab-outline-focus; outline-offset: $width-tabs-outline-offset
      // }`（line 用 `$width-tabs_bar_line-outline-offset`，负值 = 内移）。
      // 环带 = 盒边内侧 [-w-o, -o]（outline 盖在 border 之上）→ 中心线内缩
      // |o| - w/2；圆角跟随 border-radius（card 为顶部/左侧两角）。
      // 环走 `:focus-visible` 门控（`_keyboardUsed`，button 先例）：点击聚焦
      // 不画、键盘聚焦才画。
      final offset = widget.type == SemiTabsType.line
          ? t.widthTabsBarLineOutlineOffset
          : t.widthTabsOutlineOffset;
      core = Stack(
        children: [
          core,
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _FocusRingPainter(
                  color: t.colorTabsTabOutlineFocus,
                  width: t.widthTabsOutline,
                  inset: -offset - t.widthTabsOutline / 2,
                  radius: _radius ?? BorderRadius.zero,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Semantics(
      selected: widget.selected,
      enabled: !_disabled,
      child: MouseRegion(
        cursor: _disabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: Listener(
          onPointerDown: _disabled
              ? null
              : (_) => setState(() {
                  // 按下清键盘模态（rating/checkbox tap-down 先例）——
                  // 鼠标点击聚焦不画焦点环（`:focus-visible`）。
                  _pressed = true;
                  _keyboardUsed = false;
                }),
          onPointerUp: (_) {
            if (_pressed) setState(() => _pressed = false);
          },
          onPointerCancel: (_) {
            if (_pressed) setState(() => _pressed = false);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _disabled
                ? null
                : () {
                    // 浏览器里 tabindex 元素点击即聚焦；键盘导航从点击处开始。
                    widget.focusNode?.requestFocus();
                    widget.onTap();
                  },
            child: Focus(
              focusNode: widget.focusNode,
              onFocusChange: (focused) => setState(() => _focused = focused),
              onKeyEvent: (node, event) => widget.onKeyEvent(event),
              child: core,
            ),
          ),
        ),
      ),
    );
  }

  Widget _label(Object? tab) {
    if (tab == null) return const SizedBox.shrink();
    if (tab is Widget) return tab;
    return Text(tab.toString());
  }
}

/// 子树画进独立 saveLayer：混合模式（card 遮线带的 `dstOut` 擦除）只作用
/// 于层内（轨道线），不穿透到组件背后的面板。`RepaintBoundary` 的
/// `OffsetLayer` 不开离屏缓冲，隔离不了混合模式。

/// 按可用宽度自动折叠的条布局：**自定义 [RenderBox]**，在一次
/// `performLayout` 里试排 + 二分，量的是每个页签的**真实宽度**（各页签宽度
/// 可以不同：文件名长短、有无 close 图标/前置图标、regular/bold 字重都会
/// 改变宽度），不做任何估算。
///
/// 子节点约定（由 `SemiTabBar._buildAutoTopBar` 构造）：
/// - `[0, tabCount)`：页签项（`_TabItem`）；
/// - `[tabCount]`：「更多」触发器（`_MoreTrigger` / 自定义 `renderMoreTrigger`）。
///
/// 布局规则：
/// 1. 全部页签 + 触发器总宽 ≤ 可用宽 → 全部平铺、触发器**不占位**（宽度 0）；
/// 2. 否则二分出最大的 `k`，使「前 k 个页签 + 触发器」≤ 可用宽；
/// 3. `k` 至少覆盖当前选中项（选中项被收进下拉会让高亮消失）；
/// 4. 连第一个页签都放不下时，至少平铺第一个（宁可溢出也不显示空条）。
///
/// 高度取所有子项最大高（页签 + 底部 1px 轨道线由外层 `DecoratedBox` 画），
/// 触发器底边与页签底边对齐（对应 `_buildMoreAnchor` 的语义）。
/// 按可用宽度自动折叠的条布局：**`CustomMultiChildLayout` + 委托**。
///
/// 子节点约定（由 `SemiTabBar._buildAutoTopBar` 构造，用 `LayoutId` 标记）：
/// - `tab-0 .. tab-(n-1)`：页签项（`_TabItem`）；
/// - `more`：「更多」触发器（`_MoreTrigger` / 自定义 `renderMoreTrigger`）；
/// - `extra`（可选）：`tabBarExtraContent`，尾部固定、不参与折叠。
///
/// 委托在一次 `performLayout` 里：用宽松约束实测每个页签**真实宽度**（各页签
/// 宽度可以不同：文件名长短、有无 close/前置图标、regular/bold 字重），
/// `available = 约束宽 - extra 实测宽`，二分出可见页签数，再逐个 `positionChild`
/// 摆放；被收起的页签与不显示的触发器排成 0 尺寸（不绘制、不命中）。
///
/// 布局规则（口径与 `SemiTabBarItems.resolveAutoVisibleCount` 一致）：
/// 1. 全部放得下 → 全部平铺、触发器不占位；
/// 2. 否则二分出最大的 `k` 使「前 k 个 + 触发器」≤ 可用宽；
/// 3. 至少平铺第一个（宁可溢出也不显示空条）；
/// 4. **条绝不溢出**：可见数只由宽度决定，选中项若被收起就在「更多」下拉里。
/// 按可用宽度自动折叠的条布局。
///
/// 子节点约定（由 `SemiTabBar._buildAutoTopBar` 构造，用 `LayoutId` 标记）：
/// - `tab-0 .. tab-(n-1)`：页签项（`_TabItem`）；
/// - `more`：「更多」触发器（`_MoreTrigger` / 自定义 `renderMoreTrigger`）；
/// - `extra`（可选）：`tabBarExtraContent`，尾部固定、不参与折叠。
///
/// **为什么不用 `MultiChildLayoutDelegate`**：它的 `getSize` 在布局前调用，
/// 拿不到子节点尺寸，无法「按内容决定条宽」（条要窄于父约束），只能先给
/// 父约束的尺寸、再靠下一帧纠正——会闪。这里用 [RenderBox] 在
/// `performLayout` 里「先测量、再定尺寸」，一次布局到位。
///
/// 算法：用宽松约束实测每个页签的**真实宽度**（各页签可以不同：文件名长短、
/// 有无 close/前置图标、regular/bold 字重），`available = 约束宽 - extra 宽`，
/// 二分出可见页签数（口径见 [SemiTabBarItems.resolveAutoVisibleCount]）：
/// 1. 全部放得下 → 全部平铺、触发器不占位；
/// 2. 否则最大的 `k` 使「前 k 个 + 触发器」≤ 可用宽；
/// 3. 至少平铺第一个（宁可溢出也不显示空条）；
/// 4. **条绝不溢出**：可见数只由宽度决定，选中项若被收起就在「更多」下拉里。
///
/// 被收起的页签与不显示的触发器被布局成 0 尺寸（不绘制、不命中）。
class SemiTabBarAutoOverflow extends MultiChildRenderObjectWidget {
  const SemiTabBarAutoOverflow({
    super.key,
    required this.tabCount,
    required this.activeIndex,
    required this.onResolved,
    required this.hasTrigger,
    required this.availableWidth,
    this.diagTag,
    required super.children,
  }) : assert(tabCount >= 0),
       assert(
         children.length == tabCount + (hasTrigger ? 1 : 0),
         '需要 tabCount 个页签 +（可选）1 个触发器',
       );

  /// 页签子节点个数（其后的 1 个是「更多」触发器，再往后可选 1 个 extra）。
  final int tabCount;

  /// 当前选中页签下标（-1 表示无选中）。
  final int activeIndex;

  /// 布局算出可见页签数后回调（仅变化时）；外壳据此更新「更多」下拉内容。
  final void Function(int visibleCount, bool showMore) onResolved;

  /// 是否有「更多」触发器子节点（全部放得下时不放入树）。
  final bool hasTrigger;

  /// 整行可用宽度（已由外壳用 `LayoutBuilder` 取得）；条本身按内容取宽。
  final double availableWidth;

  /// TEMP-DIAG: 诊断标签，定位「moreAuto 下条为空」后删除。
  final String? diagTag;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderAutoOverflow(
    tabCount: tabCount,
    activeIndex: activeIndex,
    onResolved: onResolved,
    hasTrigger: hasTrigger,
    availableWidth: availableWidth,
    diagTag: diagTag,
  );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    final ro = renderObject as _RenderAutoOverflow;
    ro
      ..tabCount = tabCount
      ..activeIndex = activeIndex
      ..onResolved = onResolved
      ..hasTrigger = hasTrigger
      ..availableWidth = availableWidth
      ..diagTag = diagTag;
  }
}

class _RenderAutoOverflow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, MultiChildLayoutParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, MultiChildLayoutParentData> {
  // 三个字段都有同名 setter（布局失效用），故用普通参数 + 私有字段。
  // ignore_for_file: prefer_initializing_formals
  _RenderAutoOverflow({
    required int tabCount,
    required int activeIndex,
    required void Function(int visibleCount, bool showMore) onResolved,
    required bool hasTrigger,
    required double availableWidth,
    required String? diagTag,
  }) : _tabCount = tabCount,
       _diagTag = diagTag,
       _activeIndex = activeIndex,
       _onResolved = onResolved,
       _hasTrigger = hasTrigger,
       _availableWidth = availableWidth;

  int _tabCount;
  set tabCount(int value) {
    if (_tabCount == value) return;
    _tabCount = value;
    markNeedsLayout();
  }

  int _activeIndex;
  set activeIndex(int value) {
    if (_activeIndex == value) return;
    _activeIndex = value;
    markNeedsLayout();
  }

  void Function(int visibleCount, bool showMore) _onResolved;
  set onResolved(void Function(int visibleCount, bool showMore) value) =>
      _onResolved = value;

  double _availableWidth;
  set availableWidth(double value) {
    if (_availableWidth == value) return;
    _availableWidth = value;
    markNeedsLayout();
  }

  bool _hasTrigger;
  set hasTrigger(bool value) {
    if (_hasTrigger == value) return;
    _hasTrigger = value;
    markNeedsLayout();
  }

  /// TEMP-DIAG: 诊断标签（来自外壳传入的调试名），定位后删除。
  String? _diagTag;
  set diagTag(String? value) {
    if (_diagTag == value) return;
    _diagTag = value;
    markNeedsLayout();
  }

  /// 上一帧算出的可见页签数与是否显示「更多」（用于「仅变化时回调」）。
  int? _lastResolved;
  bool _lastShowMore = true;

  List<RenderBox> _childrenInOrder() {
    final list = <RenderBox>[];
    RenderBox? child = firstChild;
    while (child != null) {
      list.add(child);
      child = childAfter(child);
    }
    return list;
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! MultiChildLayoutParentData) {
      child.parentData = MultiChildLayoutParentData();
    }
  }

  /// 尺寸由内容决定（宽度 = 可见页签 + 触发器 + extra），**不能**由父约束
  /// 直接决定——否则会铺满整行、子节点被撑开。
  @override
  bool get sizedByParent => false;

  @override
  void performLayout() {
    final constraints = this.constraints;
    // TEMP-DIAG: 进入布局即打印（用于区分「没布局」与「布局了但算不出」）。
    assert(() {
      final tag = _diagTag;
      if (tag != null) {
        // ignore: avoid_print
        print(
          '[moreAuto/$tag] LAYOUT-IN '
          'min=${constraints.minWidth.toStringAsFixed(1)} '
          'max=${constraints.maxWidth.toStringAsFixed(1)} '
          'avail=$_availableWidth tabs=$_tabCount '
          'hasTrigger=$_hasTrigger children=$childCount',
        );
      }
      return true;
    }());
    final children = _childrenInOrder();
    if (children.isEmpty || _tabCount == 0) {
      size = constraints.constrain(Size.zero);
      return;
    }

    // 宽松约束：让每个子节点按自身内容取自然宽（不能用父约束的 loosen()，
    // 父约束可能是紧宽，loosen 后子节点仍会被撑满）。
    final childConstraints = BoxConstraints(
      maxWidth: constraints.maxWidth.isFinite
          ? constraints.maxWidth
          : double.infinity,
    );

    final tabs = children.take(_tabCount).toList();
    final trigger = _hasTrigger && children.length > _tabCount
        ? children[_tabCount]
        : null;


    // 1) 实测每个页签与触发器、extra 的自然尺寸。
    final tabWidths = <double>[];
    var tabHeight = 0.0;
    for (final tab in tabs) {
      tab.layout(childConstraints, parentUsesSize: true);
      tabWidths.add(tab.size.width);
      tabHeight = math.max(tabHeight, tab.size.height);
    }
    var triggerWidth = 0.0;
    var triggerHeight = 0.0;
    if (trigger != null) {
      trigger.layout(childConstraints, parentUsesSize: true);
      triggerWidth = trigger.size.width;
      triggerHeight = trigger.size.height;
    }
    // 2) 可用宽 = 约束宽 - extra 占位；父级尚未给出可用宽时不做折叠判断。
    // 可用宽由外壳给出（整行宽 - extra 占位）；无界/为 0 时不做折叠判断。
    final available = _availableWidth;
    final indeterminate = !available.isFinite || available <= 0;
    final visible = indeterminate
        ? tabs.length
        : SemiTabBarItems.resolveAutoVisibleCount(
            tabWidths: tabWidths,
            triggerWidth: triggerWidth,
            available: available,
          );

    // 没有触发器子节点 = 放得下（外壳按上一帧结论省略了它）：全部平铺。
    final showTrigger = trigger != null && visible < tabs.length;
    final height = math.max(tabHeight, triggerHeight);

    // 3) 摆放：可见页签左起顺序、底边对齐；收起项排成 0 尺寸。
    var x = 0.0;
    for (var i = 0; i < tabs.length; i++) {
      final pd = tabs[i].parentData! as MultiChildLayoutParentData;
      if (i < visible) {
        pd.offset = Offset(x, height - tabs[i].size.height);
        x += tabWidths[i];
      } else {
        tabs[i].layout(BoxConstraints.tight(Size.zero), parentUsesSize: true);
        pd.offset = Offset.zero;
      }
    }
    if (trigger != null) {
      final pd = trigger.parentData! as MultiChildLayoutParentData;
      if (showTrigger) {
        pd.offset = Offset(x, height - triggerHeight);
        x += triggerWidth;
      } else {
        trigger.layout(
          BoxConstraints.tight(Size.zero),
          parentUsesSize: true,
        );
        pd.offset = Offset.zero;
      }
    }
    // 4) 条宽 = 可见页签 + 触发器（不显示时不占宽）+ extra。
    size = constraints.constrain(Size(x, height));
    // TEMP-DIAG: 计算结果（extra 占位 = rowW - avail）。
    assert(() {
      final tag = _diagTag;
      if (tag != null) {
        final extraW = (constraints.maxWidth - available).clamp(
          0.0,
          double.infinity,
        );
        // ignore: avoid_print
        print(
          '[moreAuto/$tag] LAYOUT-OUT '
          'rowW=${constraints.maxWidth.toStringAsFixed(1)} '
          'extraW=${extraW.toStringAsFixed(1)} '
          'avail=${available.toStringAsFixed(1)} '
          'tabs=${tabWidths.map((w) => w.toStringAsFixed(1)).toList()} '
          'trigger=${triggerWidth.toStringAsFixed(1)} '
          'visible=$visible showTrigger=$showTrigger '
          'size=${size.width.toStringAsFixed(1)}x${size.height.toStringAsFixed(1)}',
        );
      }
      return true;
    }());
    _maybeReport(visible, showTrigger);
    _diagDumpChildren();
  }

  /// TEMP-DIAG: 打印每个子节点在屏幕上的全局矩形（排查「摆了但看不见」）。
  void _diagDumpChildren() {
    final tag = _diagTag;
    if (tag == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!attached) return;
      RenderBox? child = firstChild;
      var i = 0;
      final parts = <String>[];
      while (child != null) {
        final pd = child.parentData;
        final off = pd is BoxParentData ? pd.offset : Offset.zero;
        final global = child.localToGlobal(Offset.zero);
        parts.add(
          '[$i ${child.size.width.toStringAsFixed(1)}'
          'x${child.size.height.toStringAsFixed(1)} '
          'off=${off.dx.toStringAsFixed(1)},${off.dy.toStringAsFixed(1)} '
          'g=${global.dx.toStringAsFixed(1)},${global.dy.toStringAsFixed(1)}]',
        );
        i++;
        child = childAfter(child);
      }
      // ignore: avoid_print
      print('[moreAuto/$tag] CHILDREN ${parts.join(' ')}');
    });
  }

  void _maybeReport(int visible, bool showMore) {
    if (_lastResolved == visible && _lastShowMore == showMore) return;
    _lastResolved = visible;
    _lastShowMore = showMore;
    // 布局阶段不能直接 setState：推到帧后回调，由外壳回填。
    final callback = _onResolved;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => callback(visible, showMore),
    );
  }

  // 绘制/命中用默认实现：被收起的子项被布局成 0 尺寸，因此不绘制、不命中。

}


class _SaveLayerScope extends SingleChildRenderObjectWidget {
  const _SaveLayerScope({super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _SaveLayerScopeBox();
}

class _SaveLayerScopeBox extends RenderProxyBox {
  @override
  void paint(PaintingContext context, Offset offset) {
    context.canvas.saveLayer(offset & size, Paint());
    super.paint(context, offset);
    context.canvas.restore();
  }
}

class _FocusRingPainter extends CustomPainter {
  const _FocusRingPainter({
    required this.color,
    required this.width,
    required this.inset,
    required this.radius,
  });

  final Color color;
  final double width;

  /// 环带中心线到盒边的距离（`outline-offset` + `outline-width/2` 折算；
  /// 负值 = 环在盒外）。
  final double inset;
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect =
        Offset(inset, inset) &
        Size(
          (size.width - inset * 2).clamp(0.0, double.infinity),
          (size.height - inset * 2).clamp(0.0, double.infinity),
        );
    Radius shrink(Radius r) =>
        Radius.circular((r.x - inset).clamp(0.0, double.infinity));
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        rect,
        topLeft: shrink(radius.topLeft),
        topRight: shrink(radius.topRight),
        bottomLeft: shrink(radius.bottomLeft),
        bottomRight: shrink(radius.bottomRight),
      ),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width,
    );
  }

  @override
  bool shouldRepaint(_FocusRingPainter oldDelegate) =>
      color != oldDelegate.color ||
      width != oldDelegate.width ||
      inset != oldDelegate.inset ||
      radius != oldDelegate.radius;
}

class _SlashPainter extends CustomPainter {
  const _SlashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // tabs.scss:615 `linear-gradient(to bottom right, ...)` 1px 斜线（从左下到右上）。
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, size.height), Offset(size.width, 0), paint);
  }

  @override
  bool shouldRepaint(_SlashPainter oldDelegate) => color != oldDelegate.color;
}

class _TabsArrow extends StatefulWidget {
  const _TabsArrow({
    required this.icon,
    required this.enabled,
    required this.t,
    required this.onTap,
  });

  final SemiIconData icon;
  final bool enabled;
  final SemiResolvedTabsThemeData t;
  final VoidCallback? onTap;

  @override
  State<_TabsArrow> createState() => _TabsArrowState();
}

class _TabsArrowState extends State<_TabsArrow> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final enabled = widget.enabled;
    final Color color;
    final Color background;
    final Color border;
    if (!enabled) {
      color = _hovered
          ? t.colorTabsTabPaneArrowDisabledTextHover
          : t.colorTabsTabPaneArrowDisabledTextDefault;
      background = _hovered
          ? t.colorTabsTabPaneArrowDisabledBgHover
          : t.colorTabsTabPaneArrowDisabledBgDefault;
      border = t.colorTabsTabPaneArrowBorderDefault;
    } else if (_pressed) {
      // tabs.scss:254 用字面量 `var(--semi-color-fill-1)`（声明色未消费）。
      color = t.colorTabsTabPaneArrowTextActive;
      background = SemiTheme.of(context).colors.colorFill1;
      border = t.colorTabsTabPaneArrowBorderActive;
    } else if (_hovered) {
      // tabs.scss:246 用字面量 `var(--semi-color-fill-0)`。
      color = t.colorTabsTabPaneArrowTextHover;
      background = SemiTheme.of(context).colors.colorFill0;
      border = t.colorTabsTabPaneArrowBorderHover;
    } else {
      color = t.colorTabsTabPaneArrowTextDefault;
      background = t.colorTabsTabPaneArrowBgDefault;
      border = t.colorTabsTabPaneArrowBorderDefault;
    }
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: Listener(
        onPointerDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onPointerUp: (_) {
          if (_pressed) setState(() => _pressed = false);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            padding: EdgeInsets.all(t.spacingTabsTabPaneArrow),
            decoration: BoxDecoration(
              color: background,
              // 箭头是 `<Button theme="borderless">`（TabBar.tsx:258）——
              // `.semi-button` 基座圆角 `$radius-button:
              // var(--semi-border-radius-small)`（button.scss:17）。
              borderRadius: BorderRadius.circular(
                SemiTheme.of(context).radius.borderRadiusSmall.value,
              ),
              border: Border.all(
                color: border,
                width: t.widthTabsTabPaneArrowBorder,
              ),
            ),
            child: SemiIcon(widget.icon, customSize: 14, color: color),
          ),
        ),
      ),
    );
  }
}

class _MoreTrigger extends StatelessWidget {
  const _MoreTrigger({
    required this.t,
    required this.global,
    required this.type,
    required this.size,
    required this.text,
  });

  final SemiResolvedTabsThemeData t;
  final SemiThemeData global;
  final SemiTabsType type;
  final SemiTabsSize size;
  final String text;

  @override
  Widget build(BuildContext context) {
    // 上游 `-more-trigger` 只有 `-line` / `-card` / `-button` 三个修饰类
    // （tabs.scss:54-64），**没有 `-slash`**——slash 形态触发器无内边距；
    // 同理也没有 small/medium 变体，内边距固定取 large。
    //
    // ★与页签保持一致（移植端修正）：上游触发器用大号内边距、字号恒为 14，
    // 与 `size: small`（页签 padding 8/6、字号 12）并排时，文字会比页签低
    // 约 9px、右邻的关闭按钮也垂直对不齐。这里按 [size] 取与页签同一套
    // 尺寸，并把触发器底边锚定到条底（见 `_buildMoreAnchor`）。
    final (top, right, bottom, left) = switch (type) {
      SemiTabsType.line => switch (size) {
        SemiTabsSize.small => (
          t.spacingTabsBarLineTabSmallPaddingTop,
          t.spacingTabsBarLineTabSmallPaddingRight,
          t.spacingTabsBarLineTabSmallPaddingBottom,
          t.spacingTabsBarLineTabSmallPaddingLeft,
        ),
        SemiTabsSize.medium => (
          t.spacingTabsBarLineTabMediumPaddingTop,
          t.spacingTabsBarLineTabMediumPaddingRight,
          t.spacingTabsBarLineTabMediumPaddingBottom,
          t.spacingTabsBarLineTabMediumPaddingLeft,
        ),
        SemiTabsSize.large => (
          t.spacingTabsBarLineTabPaddingTop,
          t.spacingTabsBarLineTabPaddingRight,
          t.spacingTabsBarLineTabPaddingBottom,
          t.spacingTabsBarLineTabPaddingLeft,
        ),
      },
      // card/button 只有一套内边距（与页签本体的 card/button padding 同源）。
      SemiTabsType.card => (
        t.spacingTabsBarCardTabPaddingY,
        t.spacingTabsBarCardTabPaddingX,
        t.spacingTabsBarCardTabPaddingY,
        t.spacingTabsBarCardTabPaddingX,
      ),
      SemiTabsType.button => (
        t.spacingTabsBarButtonTabPaddingY,
        t.spacingTabsBarButtonTabPaddingX,
        t.spacingTabsBarButtonTabPaddingY,
        t.spacingTabsBarButtonTabPaddingX,
      ),
      SemiTabsType.slash => (0.0, 0.0, 0.0, 0.0),
    };
    final fontSize = switch (size) {
      SemiTabsSize.small => t.fontTabsBarSmallFontSize,
      SemiTabsSize.medium => t.fontTabsBarMediumFontSize,
      SemiTabsSize.large => t.fontTabsBarLargeFontSize,
    };
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(left, top, right, bottom),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            style: TextStyle(
              fontSize: fontSize,
              color: global.colors.colorText2,
            ),
          ),
          Padding(
            padding: EdgeInsetsDirectional.only(
              start: t.spacingTabsTabMoreTriggerIconMarginLeft,
              end: t.spacingTabsTabMoreTriggerIconMarginRight,
              top: t.spacingTabsTabMoreTriggerIconMarginTop,
              bottom: t.spacingTabsTabMoreTriggerIconMarginBottom,
            ),
            // 上游 `IconChevronDown` 无 size → `.semi-icon-default` = 16px；
            // 颜色继承外层 `-more-trigger` 的 `color: text-2`（currentColor）。
            child: SemiIcon(
              SemiIcons.chevronDown,
              customSize: 16,
              color: global.colors.colorText2,
            ),
          ),
        ],
      ),
    );
  }
}

/// 选中项遮线带的位置（上游 top 的 `border-bottom` / left 的 `::after`）。
enum SemiTabsCardMaskSide {
  /// 盒底带（top 选中，与 bottom 边同位）。
  bottom,

  /// 盒外内侧竖条（left 选中 `::after { right: -1px }`）。
  right,

  /// 盒外内侧竖条（RTL `::after { left: -1px }`）。
  left,
}

/// card 形态页签的四边描边 + 选中项遮线带（tabs.scss card 页签的
/// `border: … solid` / `border-…: none` / `border-radius` / `::after`）。
///
/// Flutter `BoxDecoration` 不允许非均匀颜色 + 圆角（`BoxBorder.paint` 只在
/// 全同色时走圆角路径），这里按 CSS 盒模型逐边填充：圆角邻边 45° 分角、
/// 直角邻边 miter 对角，描边贴着圆角弧走。
///
/// 遮线带：上游用 bg-1 盖住轨道线（`border-bottom: bg-1` / `::after`），
/// 只有条坐在 bg-1 上时才成立——灰色面板上会露一条白线；这里以遮线色为
/// 源色 `dstOut` **擦除**轨道线，露出组件背后的任意背景（bg-1 上像素级
/// 等价；遮线色透明 → 不擦除，与上游「盖一层透明」同语义）。
class SemiTabsCardPainter extends CustomPainter {
  const SemiTabsCardPainter({
    required this.top,
    required this.right,
    required this.bottom,
    required this.left,
    required this.borderRadius,
    this.maskSide,
    this.maskColor,
  });

  /// 四边（`BorderSide.none` 即上游 `border-…: none`；宽度计入盒内边距由
  /// 调用方算，这里只负责画）。bottom 边只作布局占位——遮线带按擦除绘制。
  final BorderSide top;
  final BorderSide right;
  final BorderSide bottom;
  final BorderSide left;

  /// `border-radius`（顶部两角 / 左侧两角；★RTL 不翻转——上游同）。
  final BorderRadius borderRadius;

  /// 选中项的遮线带（位置见 [SemiTabsCardMaskSide]）。
  final SemiTabsCardMaskSide? maskSide;

  /// 遮线源色（`$color-tabs_tab_card_selected-bg-default`，上游的盖线色）。
  final Color? maskColor;

  /// 遮线带宽 1px（top 即 `border-bottom` 宽、left 即 tabs.scss:452
  /// `width: 1px` 硬编码）。
  static const double maskWidth = 1;

  @override
  void paint(Canvas canvas, Size size) {
    _paintEdge(canvas, size, _CardEdge.top);
    _paintEdge(canvas, size, _CardEdge.right);
    _paintEdge(canvas, size, _CardEdge.bottom);
    _paintEdge(canvas, size, _CardEdge.left);
    if (maskSide == null || maskColor == null || maskColor!.a == 0) {
      return;
    }
    final rect = switch (maskSide!) {
      SemiTabsCardMaskSide.bottom =>
        Offset(0, size.height - maskWidth) & Size(size.width, maskWidth),
      SemiTabsCardMaskSide.right =>
        Offset(size.width, 0) & Size(maskWidth, size.height),
      SemiTabsCardMaskSide.left =>
        Offset(-maskWidth, 0) & Size(maskWidth, size.height),
    };
    canvas.drawRect(
      rect,
      Paint()
        ..color = maskColor!
        ..blendMode = BlendMode.dstOut,
    );
  }

  void _paintEdge(Canvas canvas, Size size, _CardEdge edge) {
    // 遮线带（top 的盒底带）由 [paint] 擦除绘制，不走普通描边。
    if (edge == _CardEdge.bottom && maskSide == SemiTabsCardMaskSide.bottom) {
      return;
    }
    // 画到局部坐标「上边」：局部 x 沿该边走，局部左/右即邻边。
    final (side, length, radiusA, radiusB, adjA, adjB) = switch (edge) {
      _CardEdge.top => (
        top,
        size.width,
        borderRadius.topLeft.x,
        borderRadius.topRight.x,
        left.width,
        right.width,
      ),
      _CardEdge.right => (
        right,
        size.height,
        borderRadius.topRight.x,
        borderRadius.bottomRight.x,
        top.width,
        bottom.width,
      ),
      _CardEdge.bottom => (
        bottom,
        size.width,
        borderRadius.bottomRight.x,
        borderRadius.bottomLeft.x,
        right.width,
        left.width,
      ),
      _CardEdge.left => (
        left,
        size.height,
        borderRadius.bottomLeft.x,
        borderRadius.topLeft.x,
        bottom.width,
        top.width,
      ),
    };
    final width = side.width;
    if (side.style == BorderStyle.none || width <= 0 || side.color.a == 0) {
      return;
    }
    canvas.save();
    switch (edge) {
      case _CardEdge.top:
        break;
      case _CardEdge.right:
        canvas.translate(size.width, 0);
        canvas.rotate(math.pi / 2);
      case _CardEdge.bottom:
        canvas.translate(size.width, size.height);
        canvas.rotate(math.pi);
      case _CardEdge.left:
        canvas.translate(0, size.height);
        canvas.rotate(-math.pi / 2);
    }
    canvas.drawPath(
      _bandPath(length, width, radiusA, radiusB, adjA, adjB),
      Paint()..color = side.color,
    );
    canvas.restore();
  }

  /// 局部坐标「上边」的描边带：外缘走圆角弧（45° 分角给邻边）、内缘
  /// 反向，端头直角邻边 miter 对角 / 圆角径向分界。
  Path _bandPath(
    double length,
    double width,
    double radiusA,
    double radiusB,
    double adjA,
    double adjB,
  ) {
    const k = 0.7071067811865476; // cos45°
    final path = Path();
    if (radiusA > 0) {
      // 外缘 45° 分角点 → 顶边起点（12 点方向）。
      path.moveTo(radiusA - k * radiusA, radiusA - k * radiusA);
      path.arcTo(
        Rect.fromCircle(center: Offset(radiusA, radiusA), radius: radiusA),
        math.pi * 5 / 4,
        math.pi / 4,
        false,
      );
    } else {
      path.moveTo(0, 0);
    }
    if (radiusB > 0) {
      path.lineTo(length - radiusB, 0);
      path.arcTo(
        Rect.fromCircle(
          center: Offset(length - radiusB, radiusB),
          radius: radiusB,
        ),
        math.pi * 3 / 2,
        math.pi / 4,
        false,
      );
    } else {
      path.lineTo(length, 0);
    }
    // 内缘反向：B 端分角点 / miter 对角，回到 A 端。
    if (radiusB > 0) {
      final inner = math.max(0.0, radiusB - width);
      path.lineTo(length - radiusB + k * inner, radiusB - k * inner);
      path.arcTo(
        Rect.fromCircle(
          center: Offset(length - radiusB, radiusB),
          radius: inner,
        ),
        math.pi * 7 / 4,
        -math.pi / 4,
        false,
      );
    } else {
      path.lineTo(length - adjB, width);
    }
    if (radiusA > 0) {
      final inner = math.max(0.0, radiusA - width);
      path.lineTo(radiusA, width);
      path.arcTo(
        Rect.fromCircle(center: Offset(radiusA, radiusA), radius: inner),
        math.pi * 3 / 2,
        -math.pi / 4,
        false,
      );
    } else {
      path.lineTo(adjA, width);
    }
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(SemiTabsCardPainter oldDelegate) =>
      top != oldDelegate.top ||
      right != oldDelegate.right ||
      bottom != oldDelegate.bottom ||
      left != oldDelegate.left ||
      borderRadius != oldDelegate.borderRadius ||
      maskSide != oldDelegate.maskSide ||
      maskColor != oldDelegate.maskColor;
}

enum _CardEdge { top, right, bottom, left }
