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
// 复用 SemiTabs 的 card 描边/遮线绘制器与遮线侧枚举（与 SemiTabs 共享同一
// 份 CSS 盒模型实现，避免两份 painter 漂移）。
import 'semi_tabs.dart'
    show SemiTabsCardMaskSide, SemiTabsCardPainter;
import 'semi_tooltip.dart';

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
  final Map<String, FocusNode> _focusNodes = <String, FocusNode>{};
  final ScrollController _scroll = ScrollController();
  bool _canScrollStart = false;
  bool _canScrollEnd = false;

  @override
  void initState() {
    super.initState();
    _activeKey = _initialKey();
    _scroll.addListener(_syncScrollArrows);
    _syncFocusNodes();
  }

  @override
  void didUpdateWidget(SemiTabStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeKey != null && widget.activeKey != oldWidget.activeKey) {
      _activeKey = widget.activeKey;
    }
    if (!_sameKeys(oldWidget.tabList, widget.tabList)) {
      _syncFocusNodes();
      if (widget.activeKey == null && !_hasKey(widget.tabList, _activeKey)) {
        _activeKey = _firstEnabledKey();
      }
    }
    if (widget.activeKey == null && !_hasKey(widget.tabList, _activeKey)) {
      _activeKey = _firstEnabledKey();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  bool _hasKey(List<SemiTabStripData> list, String? key) =>
      key != null && list.any((tab) => tab.itemKey == key);

  bool _sameKeys(List<SemiTabStripData> a, List<SemiTabStripData> b) =>
      a.length == b.length &&
      Iterable<int>.generate(a.length).every(
        (i) =>
            a[i].itemKey == b[i].itemKey &&
            a[i].disabled == b[i].disabled &&
            a[i].closable == b[i].closable,
      );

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

  void _syncFocusNodes() {
    final keys = widget.tabList.map((tab) => tab.itemKey).toSet();
    _focusNodes.removeWhere((key, node) {
      if (keys.contains(key)) return false;
      node.dispose();
      return true;
    });
    for (final tab in widget.tabList) {
      _focusNodes.putIfAbsent(tab.itemKey, FocusNode.new);
    }
  }

  SemiTabStripData _tabAt(int index) => widget.tabList[index];

  void _select(String key) {
    if (key == _activeKey) return;
    final controlled = widget.activeKey != null;
    if (!controlled) {
      setState(() => _activeKey = key);
    }
    widget.onChange?.call(key);
  }

  void _handleTap(SemiTabStripData tab) {
    if (tab.disabled) return;
    _select(tab.itemKey);
    widget.onTabClick?.call(tab.itemKey);
  }

  /// 「更多」下拉行的点击。上游 `renderMoreDropdown` 组 menu 时**不传**
  /// `disabled`（TabBar.tsx:398-404），`Dropdown.Item` 只在 `disabled` 为真时
  /// 才屏蔽 `onClick`（dropdownItem.tsx:100-105）——因此下拉里的禁用页签
  /// 行照常可点、照常选中（上游 quirk）。这里同样不按 `disabled` 拦截。
  void _handleMoreRowTap(SemiTabStripData tab) {
    _select(tab.itemKey);
    widget.onTabClick?.call(tab.itemKey);
  }

  void _handleClose(SemiTabStripData tab) {
    if (tab.disabled) return;
    widget.onTabClose?.call(tab.itemKey);
  }

  /// Number of tabs rendered in the bar; tabs past this index live behind
  /// the `more` trigger and have no attached focus node.
  int get _visibleTabCount {
    final list = widget.tabList;
    // 与 `_buildBarItems` 同口径：`more: 0` 为假值，上游不折叠（全可见）。
    final more = widget.collapsible || widget.more == 0 ? null : widget.more;
    if (more == null) return list.length;
    return list.length - (more < list.length ? more : list.length);
  }

  KeyEventResult _handleKey(int index, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final visibleCount = _visibleTabCount;
    final enabled = <int>[
      for (var i = 0; i < visibleCount; i++)
        if (!widget.tabList[i].disabled) i,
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
      final delta = key == LogicalKeyboardKey.arrowLeft && rtl ? 1 : -1;
      final next =
          enabled[(position + delta + enabled.length) % enabled.length];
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
    // 只渲染条：无 content / pane。
    return _buildBar(t, global);
  }

  // -- bar -------------------------------------------------------------------

  Widget _buildBar(SemiResolvedTabsThemeData t, SemiThemeData global) {
    if (widget.collapsible && widget.tabPosition == SemiTabStripPosition.top) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncScrollArrows());
    }
    final extra = _buildExtra(t);
    Widget bar;
    if (widget.tabPosition == SemiTabStripPosition.left) {
      bar = _buildLeftBar(t, global, extra);
    } else {
      final topBar = _buildTopBar(t, global);
      final middle = _buildMiddle(t);
      if (middle != null) {
        // tabs（内容宽）→ middle（撑满剩余）→ extra（贴右端）。
        //
        // 标签条**不能**用 `Flexible`：Flex 会按 flex 因子把剩余空间分给
        // 每个 flex 子节点，两个 flex:1 会各拿一半，标签条被压得比内容还窄。
        // 这里让它按内容取宽（非 flex 子节点），余量全给 `Expanded(middle)`。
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
    return widget.type == SemiTabStripType.card
        ? _SaveLayerScope(child: result)
        : result;
  }

  BoxDecoration? _barDecoration(SemiResolvedTabsThemeData t) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final top = widget.tabPosition == SemiTabStripPosition.top;
    if (widget.type == SemiTabStripType.line) {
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
    if (widget.type == SemiTabStripType.card) {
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

  Widget _buildTopBar(SemiResolvedTabsThemeData t, SemiThemeData global) {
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

  Widget _buildLeftBar(
    SemiResolvedTabsThemeData t,
    SemiThemeData global,
    Widget? extra,
  ) {
    final items = _buildBarItems(t, global);
    // card 左向等宽铺满（上游 `.semi-tabs-bar-left` flex column + stretch），
    // 选中项遮线条才能盖住条侧轨道线；bar 在 Row 里是 intrinsic 宽，
    // `IntrinsicWidth` 先定宽为最宽项（上游 flex 行为）。
    final card = widget.type == SemiTabStripType.card;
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
    SemiThemeData global,
  ) {
    final list = widget.tabList;
    // 上游 `effectiveCollapsible ? renderCollapsedTab() : (more ? ...)`：
    // collapsible 优先，`more` 不再生效。★`more` 用 JS 真值判断——`more: 0`
    // 为假值，上游**不渲染**「更多」触发器、全部页签平铺（TabBar.tsx:425）。
    final more = widget.collapsible || widget.more == 0 ? null : widget.more;
    final keep = more == null
        ? list.length
        : list.length - (more < list.length ? more : list.length);
    final visible = more == null ? list : list.sublist(0, keep);
    final rest = more == null ? const <SemiTabStripData>[] : list.sublist(keep);
    final items = <Widget>[];
    for (var i = 0; i < visible.length; i++) {
      // `more` 时触发器是同级元素：最后一个可见页签仍保留右侧间距（上游
      // `:not(:last-of-type)` 只算 `.semi-tabs-tab` 兄弟节点）。
      final last = i == visible.length - 1 && more == null;
      items.add(
        _wrapItem(
          _buildBarItem(visible[i], i, last, t, global),
          last: last,
          t: t,
        ),
      );
    }
    if (more != null) {
      return <Widget>[
        _buildMoreAnchor(_buildMoreTrigger(rest, t, global), t, items),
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
    if (widget.type != SemiTabStripType.line ||
        widget.tabPosition != SemiTabStripPosition.top) {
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
    final top = widget.tabPosition == SemiTabStripPosition.top;
    EdgeInsetsGeometry? margin;
    if (top) {
      final gap = switch (widget.type) {
        SemiTabStripType.line => t.spacingTabsBarLineTabMarginRight,
        SemiTabStripType.card => t.spacingTabsBarCardTabMarginRight,
        SemiTabStripType.button => t.spacingTabsBarButtonTabMarginRight,
        SemiTabStripType.slash => t.spacingTabsBarSlashMarginRight,
      };
      if (!last && gap > 0) {
        margin = EdgeInsetsDirectional.only(end: gap);
      }
    } else if (widget.type == SemiTabStripType.card) {
      // 上游 `&:not(:last-of-type) { margin-bottom }`——末项不留下间距。
      if (!last) {
        margin = EdgeInsetsDirectional.only(
          bottom: t.spacingTabsBarCardTabLeftMarginBottom,
        );
      }
    } else if (widget.type == SemiTabStripType.button) {
      if (!last) {
        margin = EdgeInsetsDirectional.only(
          bottom: t.spacingTabsBarButtonTabLeftMarginBottom,
        );
      }
    }
    return margin == null ? child : Padding(padding: margin, child: child);
  }

  Widget _buildBarItem(
    SemiTabStripData tab,
    int index,
    bool last,
    SemiResolvedTabsThemeData t,
    SemiThemeData global,
  ) {
    return _TabItem(
      key: ValueKey('tab-${tab.itemKey}'),
      data: tab,
      selected: tab.itemKey == _activeKey,
      type: widget.type,
      size: widget.size,
      position: widget.tabPosition,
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
    List<SemiTabStripData> rest,
    SemiResolvedTabsThemeData t,
    SemiThemeData global,
  ) {
    final strings = SemiLocalizations.of(context);
    final custom = widget.renderMoreTrigger;
    final trigger = custom != null
        ? custom()
        : _MoreTrigger(
            t: t,
            global: global,
            type: widget.type,
            size: widget.size,
            text: strings.tabsMore,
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
      scrollWrap: widget.scrollWrap,
      menu: <SemiDropdownNode>[
        for (final tab in rest)
          SemiDropdownItemData(
            name: tab.tab is Widget ? tab.tab! as Widget : tab.tab?.toString(),
            icon: tab.icon,
            active: tab.itemKey == _activeKey,
            onTap: () => _handleMoreRowTap(tab),
          ),
      ],
      child: trigger,
    );
  }

  /// [SemiTabStrip.tabBarMiddleContent] 的高度包裹（与 [_buildExtra] 同规则）。
  ///
  /// 只有在生效条件下才返回非 null：`top` 位置 + 非折叠。
  Widget? _buildMiddle(SemiResolvedTabsThemeData t) {
    final middle = widget.tabBarMiddleContent;
    if (middle == null) return null;
    if (widget.tabPosition != SemiTabStripPosition.top || widget.collapsible) {
      return null;
    }
    if (widget.type != SemiTabStripType.line) return middle;
    final lineHeight = widget.size == SemiTabStripSize.small
        ? t.fontTabsBarExtraSmallLineHeight
        : t.fontTabsBarExtraLargeLineHeight;
    final height = widget.size == SemiTabStripSize.small
        ? t.heightTabsBarExtraSmall
        : t.heightTabsBarExtraLarge;
    return SizedBox(
      height: height,
      child: SizedBox(height: lineHeight, child: middle),
    );
  }

  Widget? _buildExtra(SemiResolvedTabsThemeData t) {
    final extra = widget.tabBarExtraContent;
    if (extra == null) return null;
    Widget child = Container(
      padding: EdgeInsets.symmetric(
        vertical: t.spacingTabsBarExtraPaddingY,
        horizontal: t.spacingTabsBarExtraPaddingX,
      ),
      child: extra,
    );
    if (widget.type == SemiTabStripType.line) {
      final lineHeight = widget.size == SemiTabStripSize.small
          ? t.fontTabsBarExtraSmallLineHeight
          : t.fontTabsBarExtraLargeLineHeight;
      final height = widget.size == SemiTabStripSize.small
          ? t.heightTabsBarExtraSmall
          : t.heightTabsBarExtraLarge;
      child = SizedBox(
        height: height,
        child: SizedBox(
          height: lineHeight,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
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

  final SemiTabStripData data;
  final bool selected;
  final SemiTabStripType type;
  final SemiTabStripSize size;
  final SemiTabStripPosition position;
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
      return widget.type == SemiTabStripType.button
          ? t.colorTabsTabButtonSelectedTextDefault
          : t.colorTabsTabLineSelectedTextDefault;
    }
    if (widget.type == SemiTabStripType.button) {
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
      case SemiTabStripType.line:
        if (widget.position == SemiTabStripPosition.left) {
          if (widget.selected) {
            return t.colorTabsTabLineVerticalSelectedBgDefault;
          }
          if (_pressed) return t.colorTabsTabLineVerticalBgActive;
          if (_hovered) return t.colorTabsTabLineVerticalBgHover;
        }
        return const Color(0x00000000);
      case SemiTabStripType.card:
        // 上游 `:active`（源序靠后）压过 `.tab-active` 的 transparent——
        // 选中项按下也上 fill-1；选中项 hover 仍 transparent。
        if (_pressed) return t.colorTabsTabCardBgActive;
        if (widget.selected) return const Color(0x00000000);
        if (_hovered) return t.colorTabsTabCardBgHover;
        return const Color(0x00000000);
      case SemiTabStripType.button:
        if (widget.selected) return t.colorTabsTabButtonSelectedBgDefault;
        if (_pressed) return t.colorTabsTabButtonBgActive;
        if (_hovered) return t.colorTabsTabButtonBgHover;
        return const Color(0x00000000);
      case SemiTabStripType.slash:
        return const Color(0x00000000);
    }
  }

  Border? get _border {
    final t = widget.t;
    final top = widget.position == SemiTabStripPosition.top;
    final transparent = const Color(0x00000000);
    switch (widget.type) {
      case SemiTabStripType.line:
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
      case SemiTabStripType.card:
        // card 四边走 `SemiTabsCardPainter`（非均匀颜色 + 圆角），盒装饰
        // 只留底色。
        return null;
      case SemiTabStripType.button:
      case SemiTabStripType.slash:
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
    if (widget.position == SemiTabStripPosition.top) {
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
    if (widget.type != SemiTabStripType.card || !widget.selected) {
      return null;
    }
    if (widget.position == SemiTabStripPosition.top) {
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
      case SemiTabStripType.card:
        return widget.position == SemiTabStripPosition.top
            ? t.radiusTabsTabCard
            : t.radiusTabsTabCardLeft;
      case SemiTabStripType.button:
        return BorderRadius.circular(t.radiusTabsTabButton);
      case SemiTabStripType.line:
      case SemiTabStripType.slash:
        return null;
    }
  }

  EdgeInsetsGeometry get _padding {
    final t = widget.t;
    if (widget.position == SemiTabStripPosition.top) {
      switch (widget.type) {
        case SemiTabStripType.line:
          final (top, right, bottom, left) = switch (widget.size) {
            SemiTabStripSize.small => (
              t.spacingTabsBarLineTabSmallPaddingTop,
              t.spacingTabsBarLineTabSmallPaddingRight,
              t.spacingTabsBarLineTabSmallPaddingBottom,
              t.spacingTabsBarLineTabSmallPaddingLeft,
            ),
            SemiTabStripSize.medium => (
              t.spacingTabsBarLineTabMediumPaddingTop,
              t.spacingTabsBarLineTabMediumPaddingRight,
              t.spacingTabsBarLineTabMediumPaddingBottom,
              t.spacingTabsBarLineTabMediumPaddingLeft,
            ),
            SemiTabStripSize.large => (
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
        case SemiTabStripType.card:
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
        case SemiTabStripType.button:
          return EdgeInsetsDirectional.symmetric(
            vertical: t.spacingTabsBarButtonTabPaddingY,
            horizontal: t.spacingTabsBarButtonTabPaddingX,
          );
        case SemiTabStripType.slash:
          return EdgeInsetsDirectional.fromSTEB(
            widget.first ? 0 : t.spacingTabsBarSlashTabPaddingX,
            t.spacingTabsBarSlashTabPaddingY,
            t.spacingTabsBarSlashTabPaddingX,
            t.spacingTabsBarSlashTabPaddingY,
          );
      }
    }
    switch (widget.type) {
      case SemiTabStripType.line:
        final padding = switch (widget.size) {
          SemiTabStripSize.small => t.spacingTabsBarLineTabLeftSmallPadding,
          SemiTabStripSize.medium => t.spacingTabsBarLineTabLeftMediumPadding,
          SemiTabStripSize.large => t.spacingTabsBarLineTabLeftPadding,
        };
        return EdgeInsets.all(padding);
      case SemiTabStripType.card:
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
      case SemiTabStripType.button:
        return EdgeInsetsDirectional.symmetric(
          vertical: t.spacingTabsBarButtonTabPaddingY,
          horizontal: t.spacingTabsBarButtonTabPaddingX,
        );
      case SemiTabStripType.slash:
        return EdgeInsetsDirectional.symmetric(
          vertical: t.spacingTabsBarSlashTabPaddingY,
          horizontal: t.spacingTabsBarSlashTabPaddingX,
        );
    }
  }

  Duration get _transitionDuration {
    final t = widget.t;
    return switch (widget.type) {
      SemiTabStripType.line => t.transitionDurationTabsTabLineBorder,
      SemiTabStripType.card => t.transitionDurationTabsTabCardBg,
      SemiTabStripType.button => t.transitionDurationTabsTabButtonBg,
      SemiTabStripType.slash => t.transitionDurationTabsTabLineText,
    };
  }

  // `transition_delay-*`（默认 0ms）无 AnimatedContainer 对应，留档不消费：
  // transitionDelayTabsTabLineBorder / transitionDelayTabsTabLineText /
  // transitionDelayTabsTabButtonBg / transitionDelayTabsTabCardBg。
  Curve get _transitionCurve {
    final t = widget.t;
    return switch (widget.type) {
      SemiTabStripType.line => t.transitionFunctionTabsTabLineBorder,
      SemiTabStripType.card => t.transitionFunctionTabsTabCardBg,
      SemiTabStripType.button => t.transitionFunctionTabsTabButtonBg,
      SemiTabStripType.slash => t.transitionFunctionTabsTabLineText,
    };
  }

  SemiTransform get transform {
    final t = widget.t;
    return switch (widget.type) {
      SemiTabStripType.line => t.transformScaleTabsTabLineItem,
      SemiTabStripType.card => t.transformScaleTabsTabCardItem,
      SemiTabStripType.button => t.transformScaleTabsTabButtonItem,
      SemiTabStripType.slash => t.transformScaleTabsTabLineItem,
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final fontSize = switch (widget.size) {
      SemiTabStripSize.small => t.fontTabsBarSmallFontSize,
      SemiTabStripSize.medium => t.fontTabsBarMediumFontSize,
      SemiTabStripSize.large => t.fontTabsBarLargeFontSize,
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
          if (widget.type == SemiTabStripType.slash && !widget.last)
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

    if (widget.type == SemiTabStripType.card) {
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
      final offset = widget.type == SemiTabStripType.line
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
  final SemiTabStripType type;
  final SemiTabStripSize size;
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
      SemiTabStripType.line => switch (size) {
        SemiTabStripSize.small => (
          t.spacingTabsBarLineTabSmallPaddingTop,
          t.spacingTabsBarLineTabSmallPaddingRight,
          t.spacingTabsBarLineTabSmallPaddingBottom,
          t.spacingTabsBarLineTabSmallPaddingLeft,
        ),
        SemiTabStripSize.medium => (
          t.spacingTabsBarLineTabMediumPaddingTop,
          t.spacingTabsBarLineTabMediumPaddingRight,
          t.spacingTabsBarLineTabMediumPaddingBottom,
          t.spacingTabsBarLineTabMediumPaddingLeft,
        ),
        SemiTabStripSize.large => (
          t.spacingTabsBarLineTabPaddingTop,
          t.spacingTabsBarLineTabPaddingRight,
          t.spacingTabsBarLineTabPaddingBottom,
          t.spacingTabsBarLineTabPaddingLeft,
        ),
      },
      // card/button 只有一套内边距（与页签本体的 card/button padding 同源）。
      SemiTabStripType.card => (
        t.spacingTabsBarCardTabPaddingY,
        t.spacingTabsBarCardTabPaddingX,
        t.spacingTabsBarCardTabPaddingY,
        t.spacingTabsBarCardTabPaddingX,
      ),
      SemiTabStripType.button => (
        t.spacingTabsBarButtonTabPaddingY,
        t.spacingTabsBarButtonTabPaddingX,
        t.spacingTabsBarButtonTabPaddingY,
        t.spacingTabsBarButtonTabPaddingX,
      ),
      SemiTabStripType.slash => (0.0, 0.0, 0.0, 0.0),
    };
    final fontSize = switch (size) {
      SemiTabStripSize.small => t.fontTabsBarSmallFontSize,
      SemiTabStripSize.medium => t.fontTabsBarMediumFontSize,
      SemiTabStripSize.large => t.fontTabsBarLargeFontSize,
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
