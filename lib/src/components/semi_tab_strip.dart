// SemiTabStrip — 从 SemiTabs 复制、**只管理并显示 tab 条**，不管理也不显示
// content（页签内容区）。
//
// 与 SemiTabs 的唯一职责差异：本组件只渲染 tab bar（条 + 页签项 + 溢出/更多
// 下拉 + 附加/中间插槽），**不渲染任何 pane**。因此：
// - 无 content 相关字段（`keepDOM` / `lazyRender` / `tabPaneMotion` /
//   `fillContent`）与 `SemiTabData.content`；
// - 无 pane 切换动效（`_TabsPaneMotion`）与 pane 布局（`_buildContent`）；
// - 受控/非受控选中、`onChange` / `onTabClick` / `onTabClose`、键盘导航、
//   溢出折叠、形态/尺寸/方向、主题解析等条相关逻辑与 SemiTabs 完全一致。
//
// 上游对应：packages/semi-ui/tabs/TabBar.tsx（纯条）+ TabItem.tsx，去掉
// TabPane.tsx / index.tsx 的内容区。主题对账口径与 SemiTabs 一致（144 = 121
// FIELDS + 23 MOTION + 0 INTERNAL；本组件消费其中条相关的全部 token，pane
// 相关 token 由 SemiTabs 消费，此处不重复）。
//
// HARDCODES（另列，生成器锚点逐字留档，与 SemiTabs 同源）：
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
// card 形态补记（真实 semi.css 2.105 computed style 对账，与 SemiTabs 同源）：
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
import 'package:flutter/widgets.dart';

import '../localization/semi_localizations.dart';
import 'semi_scroll_area.dart';
import 'semi_tab_bar.dart';
import 'semi_tabs.dart'
    show SemiTabData, SemiTabsPosition, SemiTabsSize, SemiTabsType;

/// 页签形态（上游 `type: 'line' | 'card' | 'button' | 'slash'`，缺省 line）。
enum SemiTabStripType { line, card, button, slash }

/// 尺寸（上游 `size: 'small' | 'medium' | 'large'`，缺省 large）。
enum SemiTabStripSize { small, medium, large }

/// 方向（上游 `tabPosition: 'top' | 'left'`，缺省 top）。
enum SemiTabStripPosition { top, left }

/// 单个页签（index.tsx `PlainTab`，**不含 content**）。
class SemiTabStripData {
  const SemiTabStripData({
    required this.itemKey,
    this.tab,
    this.icon,
    this.disabled = false,
    this.closable = false,
  });

  /// 唯一键。
  final String itemKey;

  /// 标签内容：String | Widget。
  final Object? tab;

  /// 前置图标。
  final Widget? icon;

  /// 禁用（不响应点击，禁用色）。
  final bool disabled;

  /// 显示关闭按钮（点击回调 [SemiTabStrip.onTabClose]，不自动删项——上游同）。
  final bool closable;
}

/// 页签条（Semi Tab Strip）。
///
/// 从 [SemiTabs] 复制而来，**只管理并显示 tab 条**，不管理也不显示 content。
/// 四形态（line/card/button/slash）× 三尺寸 × 上/左两个方向；受控
/// [activeKey] / 非受控 [defaultActiveKey]（缺省首个非禁用项）。`collapsible`
/// 在 Flutter 端映射为横条滚动 + 两端箭头；`more` 是上游「保留前 N 项 +
/// 更多下拉」形态。键盘：左右/上下箭头移动焦点、Enter/Space 选中、
/// Delete/Backspace 关闭可关闭项。
///
/// 需要「条 + 内容区」的完整页签请用 [SemiTabs]；本组件用于只想要条、内容
/// 由调用方自己在别处渲染的场景。
class SemiTabStrip extends StatefulWidget {
  const SemiTabStrip({
    super.key,
    this.tabList = const <SemiTabStripData>[],
    this.activeKey,
    this.defaultActiveKey,
    this.type = SemiTabStripType.line,
    this.size = SemiTabStripSize.large,
    this.tabPosition = SemiTabStripPosition.top,
    this.collapsible = false,
    this.more,
    this.moreAuto = false,
    this.renderMoreTrigger,
    this.tabBarExtraContent,
    this.tabBarMiddleContent,
    this.onChange,
    this.onTabClick,
    this.onTabClose,
    this.scrollWrap,
  }) : assert(more == null || more >= 0, 'more must be >= 0');

  /// Wraps the internal scrollable, e.g. in a [SemiScrollArea] so the
  /// scrollbar takes up layout space instead of overlaying the content.
  ///
  /// Null keeps the default overlay scrollbar. See [SemiScrollWrap].
  final SemiScrollWrap? scrollWrap;

  /// 页签列表。
  final List<SemiTabStripData> tabList;

  /// 受控选中键；非 null 即受控（点击只回调，不内部切换）。
  final String? activeKey;

  /// 非受控初始选中键。
  final String? defaultActiveKey;

  final SemiTabStripType type;
  final SemiTabStripSize size;
  final SemiTabStripPosition tabPosition;

  /// 横条滚动 + 两端箭头（上游 `collapsible: true | 'auto'`；`'auto'` 未移植，
  /// 二者在此等价）。
  final bool collapsible;

  /// 上游 `more: number` —— 保留前 `list.length - more` 项，其余收进「更多」
  /// 下拉。
  final int? more;

  /// 按可用宽度自动折叠（移植端扩展）：放得下就全部平铺、**不渲染「更多」**；
  /// 放不下才把尾部收进「更多」，并保证当前选中项不被收进下拉。
  ///
  /// 每个页签宽度不同（文件名长短、有无 close 图标/前置图标、regular/bold
  /// 字重），因此用自定义 `RenderBox`（`SemiTabBarAutoOverflow`）实测真实
  /// 宽度后二分，不做估算。仅在 `tabPosition: top` 且 `type: line` 生效；
  /// 为真时忽略 [more]。默认 false（行为与原来一致）。
  final bool moreAuto;

  /// 上游 `more.render` —— 自定义「更多」触发器。
  final Widget Function()? renderMoreTrigger;

  /// 右侧附加内容（`tabBarExtraContent`）。
  ///
  /// 上游 `TabBar.renderExtra` 用 `float: right` 把它贴在栏的右端；这里等价于
  /// 「标签条 `Expanded` 撑满 + 末尾放 extra」。
  final Widget? tabBarExtraContent;

  /// 标签条与 [tabBarExtraContent] 之间的插槽。
  ///
  /// 语义同 [SemiTabs.tabBarMiddleContent]：**撑满剩余宽度、内容靠左**，于是
  /// 传进来的组件紧跟在最后一个标签后面，多余空白落在它右边。
  ///
  /// - 与 [tabBarExtraContent] 互不影响：三者顺序是 tabs → middle → extra，
  ///   extra 仍然贴右端（保持上游 `float: right` 的语义）。
  /// - 只在 `tabPosition: top` 且 `collapsible: false` 时生效。
  final Widget? tabBarMiddleContent;

  /// 选中变化（仅变化时回调）。
  final ValueChanged<String>? onChange;

  /// 点击页签（含已选中项；禁用项不触发）。
  final ValueChanged<String>? onTabClick;

  /// 关闭（`closable` 页签的关闭按钮/Delete 键；不自动删项）。
  final ValueChanged<String>? onTabClose;

  @override
  State<SemiTabStrip> createState() => _SemiTabStripState();
}

class _SemiTabStripState extends State<SemiTabStrip> {
  String? _activeKey;

  @override
  void initState() {
    super.initState();
    _activeKey = _initialKey();
  }

  @override
  void didUpdateWidget(SemiTabStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeKey != null && widget.activeKey != oldWidget.activeKey) {
      _activeKey = widget.activeKey;
    }
    if (widget.activeKey == null && !_hasKey(widget.tabList, _activeKey)) {
      _activeKey = _firstEnabledKey();
    }
  }

  bool _hasKey(List<SemiTabStripData> list, String? key) =>
      key != null && list.any((tab) => tab.itemKey == key);

  String? _firstEnabledKey() {
    for (final tab in widget.tabList) {
      if (!tab.disabled) return tab.itemKey;
    }
    return null;
  }

  String? _initialKey() {
    if (widget.activeKey != null) return widget.activeKey;
    if (widget.defaultActiveKey != null) return widget.defaultActiveKey;
    return _firstEnabledKey();
  }

  void _select(String key) {
    if (key == _activeKey) return;
    final controlled = widget.activeKey != null;
    if (!controlled) {
      setState(() => _activeKey = key);
    }
    widget.onChange?.call(key);
  }

  /// 条只认 [SemiTabData]（与 `SemiTabs` 同一套数据）；本组件对外用
  /// [SemiTabStripData]（无 content 字段），这里做一次映射。
  static List<SemiTabData> _mapTabs(List<SemiTabStripData> tabs) => [
    for (final tab in tabs)
      SemiTabData(
        itemKey: tab.itemKey,
        tab: tab.tab,
        icon: tab.icon,
        disabled: tab.disabled,
        closable: tab.closable,
      ),
  ];

  @override
  Widget build(BuildContext context) {
    // 只渲染条：无 content / pane——条的全部渲染在 `SemiTabBar`（与 SemiTabs 共用）。
    return SemiTabBar(
      items: SemiTabBarItems(
        tabList: _mapTabs(widget.tabList),
        type: switch (widget.type) {
          SemiTabStripType.line => SemiTabsType.line,
          SemiTabStripType.card => SemiTabsType.card,
          SemiTabStripType.button => SemiTabsType.button,
          SemiTabStripType.slash => SemiTabsType.slash,
        },
        size: switch (widget.size) {
          SemiTabStripSize.small => SemiTabsSize.small,
          SemiTabStripSize.medium => SemiTabsSize.medium,
          SemiTabStripSize.large => SemiTabsSize.large,
        },
        position: switch (widget.tabPosition) {
          SemiTabStripPosition.top => SemiTabsPosition.top,
          SemiTabStripPosition.left => SemiTabsPosition.left,
        },
        collapsible: widget.collapsible,
        more: widget.more,
        moreAuto: widget.moreAuto,
        activeKey: _activeKey,
      ),
      controller: SemiTabBarController(
        activeKey: _activeKey,
        tabsMore: SemiLocalizations.of(context).tabsMore,
        tabsClose: SemiLocalizations.of(context).close,
        onChange: _select,
        onTabClick: widget.onTabClick,
        onTabClose: widget.onTabClose,
        renderMoreTrigger: widget.renderMoreTrigger,
        tabBarExtraContent: widget.tabBarExtraContent,
        tabBarMiddleContent: widget.tabBarMiddleContent,
        scrollWrap: widget.scrollWrap,
      ),
      collapsible: widget.collapsible,
      diagTag: 'SemiTabStrip',
    );
  }
}
