// SemiTabs — 上游 packages/semi-ui/tabs/{index.tsx,TabBar.tsx,TabItem.tsx,
// TabPane.tsx} 与 packages/semi-foundation/tabs/{tabs.scss,foundation.ts} 的移植。
//
// 主题对账 **144 = 121 FIELDS + 23 MOTION + 0 INTERNAL**（variables.scss 121
// 声明 + animation.scss 23 声明；`$module`/`$ignoreIcon` 胶水与 rtl.scss 不计；
// datePicker `223 = 220 + 3 + 0` … steps `104 = 94 + 10 + 0`、upload
// `85 = 85 + 0 + 0`、skeleton `17 = 15 + 2 + 0` 先例）。★9 死变量（theme 注释
// 「上游未消费」）：线条式页签三个背景、选中背景/选中图标色、箭头 hover/active
// 背景、tabPanel topShow/bottomShow 位移（keyframes 误用 leftShow/rightShow）。
//
// HARDCODES（另列，生成器锚点逐字留档）：
// - index.tsx:73 `showRestInDropdown = true`；:76 `arrowPosition = 'both'`
// - constants.ts `DEFAULT_ACTIVE_KEY: 1`；locale `more: '更多'` / `close: '关闭'`
// - TabBar.tsx `IconChevronDown` / `IconChevronLeft` / `IconChevronRight`；
//   TabItem.tsx `IconClose`
// - TabItem.tsx `data-tabkey` / `aria-selected` / `tabIndex={selected ? 0 : -1}`
// - TabPane.tsx `semi-tabs-pane-motion-overlay`
// - tabs.scss:80 `@include font-size-regular`（页签字号 14）
// - tabs.scss:348 `:nth-of-type(1)`（首项 padding 置 0）
// - tabs.scss:124 关闭图标 `margin-left: 10px`
// - rtl.scss:33 `transform: scaleX(-1)`（RTL 箭头翻转）
// - tabs.scss:690 `translateY($animation_transform_translateX-tabs_tabPanel-leftShow)`
//   （topShow/bottomShow keyframes 误用 left/right 变量 —— 上游 quirk）
// - tabs.scss:672 `animation-fill-mode: forwards`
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

import 'package:flutter/widgets.dart';

import '../localization/semi_localizations.dart';
import '../theme/semi_tabs_theme.dart';
import '../theme/semi_tabs_theme_data.dart';
import 'semi_scroll_area.dart';
import 'semi_tab_bar.dart';

/// 页签形态（上游 `type: 'line' | 'card' | 'button' | 'slash'`，缺省 line）。
enum SemiTabsType { line, card, button, slash }

/// 尺寸（上游 `size: 'small' | 'medium' | 'large'`，缺省 large）。
enum SemiTabsSize { small, medium, large }

/// 方向（上游 `tabPosition: 'top' | 'left'`，缺省 top）。
enum SemiTabsPosition { top, left }

/// 单个页签（index.tsx `PlainTab` + TabPane children）。
class SemiTabData {
  const SemiTabData({
    required this.itemKey,
    this.tab,
    this.icon,
    this.disabled = false,
    this.closable = false,
    this.content,
  });

  /// 唯一键。
  final String itemKey;

  /// 标签内容：String | Widget。
  final Object? tab;

  /// 前置图标。
  final Widget? icon;

  /// 禁用（不响应点击，禁用色）。
  final bool disabled;

  /// 显示关闭按钮（点击回调 [SemiTabs.onTabClose]，不自动删项——上游同）。
  final bool closable;

  /// 页签内容。
  final Widget? content;
}

/// 页签（Semi Tabs）。
///
/// 四形态（line/card/button/slash）× 三尺寸 × 上/左两个方向；受控
/// [activeKey] / 非受控 [defaultActiveKey]（缺省首个非禁用项）。`collapsible`
/// 在 Flutter 端映射为横条滚动 + 两端箭头（上游 OverflowList 是溢出折叠 +
/// 下拉，差异见 docs）；`more` 是上游「保留前 N 项 + 更多下拉」形态。
/// 键盘：左右/上下箭头移动焦点（基础 TabItem focus 语义）、Enter/Space 选中、
/// Delete/Backspace 关闭可关闭项（foundation.ts:76-132）。
class SemiTabs extends StatefulWidget {
  const SemiTabs({
    super.key,
    this.tabList = const <SemiTabData>[],
    this.activeKey,
    this.defaultActiveKey,
    this.type = SemiTabsType.line,
    this.size = SemiTabsSize.large,
    this.tabPosition = SemiTabsPosition.top,
    this.collapsible = false,
    this.more,
    this.moreAuto = false,
    this.renderMoreTrigger,
    this.tabBarExtraContent,
    this.tabBarMiddleContent,
    this.tabPaneMotion = true,
    this.keepDOM = true,
    this.lazyRender = false,
    this.fillContent = false,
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
  final List<SemiTabData> tabList;

  /// 受控选中键；非 null 即受控（点击只回调，不内部切换）。
  final String? activeKey;

  /// 非受控初始选中键。
  final String? defaultActiveKey;

  final SemiTabsType type;
  final SemiTabsSize size;
  final SemiTabsPosition tabPosition;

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
  /// 上游 Semi 没有这个位置（原文 app 是整套 `renderTabBar` 自己拼的：
  /// `<div>tabs</div><Divider/><div flex:1>{extra}</div>`，附加内容紧贴标签条）。
  /// 这里的语义就是那块 `flex: 1` 的区域：**撑满剩余宽度、内容靠左**，
  /// 于是传进来的组件紧跟在最后一个标签后面，多余空白落在它右边。
  ///
  /// - 与 [tabBarExtraContent] 互不影响：三者顺序是 tabs → middle → extra，
  ///   extra 仍然贴右端（保持上游 `float: right` 的语义）。
  /// - 只在 `tabPosition: top` 且 `collapsible: false` 时生效：折叠态的栏本身
  ///   要吃掉整行给横向滚动，再分一块给 middle 会把它压成 0 宽。
  /// - 高度处理与 [tabBarExtraContent] 一致（line 形态下按栏的行高包裹）。
  final Widget? tabBarMiddleContent;

  /// 页签切换动效（TabPane 200ms 位移 + 淡入，`tabPaneMotion`）。
  final bool tabPaneMotion;

  /// 保留所有 pane 的 DOM（`keepDOM`，上游缺省 true）。
  final bool keepDOM;

  /// 只渲染访问过的 pane（`lazyRender`，上游缺省 false）。
  final bool lazyRender;

  /// 让内容区填满 tab bar 之外的可用高度（默认关闭，保持原有 shrink-wrap 行为）。
  /// 开启后内容拿到有界高度，可安全放置 SingleChildScrollView 等滚动组件。
  final bool fillContent;

  /// 选中变化（仅变化时回调）。
  final ValueChanged<String>? onChange;

  /// 点击页签（含已选中项；禁用项不触发）。
  final ValueChanged<String>? onTabClick;

  /// 关闭（`closable` 页签的关闭按钮/Delete 键；不自动删项）。
  final ValueChanged<String>? onTabClose;

  @override
  State<SemiTabs> createState() => _SemiTabsState();
}

class _SemiTabsState extends State<SemiTabs> {
  String? _activeKey;
  String? _prevActiveKey;
  final Set<String> _visited = <String>{};

  @override
  void initState() {
    super.initState();
    _activeKey = _initialKey();
    if (_activeKey != null) _visited.add(_activeKey!);
  }

  @override
  void didUpdateWidget(SemiTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeKey != null && widget.activeKey != oldWidget.activeKey) {
      _activeKey = widget.activeKey;
    }
    if (!_sameKeys(oldWidget.tabList, widget.tabList)) {
      if (widget.activeKey == null && !_hasKey(widget.tabList, _activeKey)) {
        _activeKey = _firstEnabledKey();
      }
    }
    if (widget.activeKey == null && !_hasKey(widget.tabList, _activeKey)) {
      _activeKey = _firstEnabledKey();
    }
    if (_activeKey != null) _visited.add(_activeKey!);
  }

  bool _hasKey(List<SemiTabData> list, String? key) =>
      key != null && list.any((tab) => tab.itemKey == key);

  bool _sameKeys(List<SemiTabData> a, List<SemiTabData> b) =>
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

  int _indexOf(String key) =>
      widget.tabList.indexWhere((tab) => tab.itemKey == key);

  /// 条的选中切换回调（条是受控内核，选中状态由这里持有）。
  void _select(String key) {
    if (key == _activeKey) return;
    if (widget.activeKey == null) {
      setState(() {
        _prevActiveKey = _activeKey;
        _activeKey = key;
        _visited.add(key);
      });
    } else {
      _prevActiveKey = _activeKey;
    }
    widget.onChange?.call(key);
  }

  @override
  Widget build(BuildContext context) {
    final t = SemiTabsTheme.resolve(context);
    final strings = SemiLocalizations.of(context);
    // 条只画条（与 SemiTabStrip 共用 `SemiTabBar`）；pane 由本组件渲染。
    final bar = SemiTabBar(
      items: SemiTabBarItems(
        tabList: widget.tabList,
        type: widget.type,
        size: widget.size,
        position: widget.tabPosition,
        collapsible: widget.collapsible,
        more: widget.more,
        moreAuto: widget.moreAuto,
        activeKey: _activeKey,
      ),
      controller: SemiTabBarController(
        activeKey: _activeKey,
        tabsMore: strings.tabsMore,
        tabsClose: strings.close,
        onChange: _select,
        onTabClick: widget.onTabClick,
        onTabClose: widget.onTabClose,
        renderMoreTrigger: widget.renderMoreTrigger,
        tabBarExtraContent: widget.tabBarExtraContent,
        tabBarMiddleContent: widget.tabBarMiddleContent,
        scrollWrap: widget.scrollWrap,
      ),
      collapsible: widget.collapsible,
      diagTag: 'SemiTabs',
    );
    final content = _buildContent(t);
    if (widget.tabPosition == SemiTabsPosition.left) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bar,
          Expanded(child: content),
        ],
      );
    }
    return Column(
      mainAxisSize: widget.fillContent ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bar,
        if (widget.fillContent) Expanded(child: content) else content,
      ],
    );
  }

  // -- content ---------------------------------------------------------------

  Widget _buildContent(SemiResolvedTabsThemeData t) {
    final top = widget.tabPosition == SemiTabsPosition.top;
    final padding = top
        ? EdgeInsets.symmetric(
            vertical: t.spacingTabsContentPaddingY,
            horizontal: t.spacingTabsContentPaddingX,
          )
        : EdgeInsets.symmetric(
            vertical: t.spacingTabsContentLeftPaddingY,
            horizontal: t.spacingTabsContentLeftPaddingX,
          );
    final motionOffset = _paneMotionOffset(t);

    // fillContent 时父级给内容区的是有界高度，但 Column 的非 flex 子节点
    // （即非激活 pane）仍会拿到无界高度；若 pane 内部有 Expanded 就会断言。
    // 用 LayoutBuilder 把内容区最大高度（扣掉 padding）传给这些 offstage
    // pane，让它们的约束保持有界，Offstage 本身仍占 0 高度。
    Widget buildColumn(BoxConstraints constraints) {
      final availableHeight = constraints.maxHeight - padding.vertical;
      final maxPaneHeight = widget.fillContent && constraints.maxHeight.isFinite
          ? (availableHeight > 0 ? availableHeight : 0.0)
          : null;

      final children = <Widget>[];
      for (final tab in widget.tabList) {
        final active = tab.itemKey == _activeKey;
        if (!widget.keepDOM && !active) continue;
        // lazyRender 只影响内容渲染（上游 TabPane.shouldRender），外层节点仍在。
        final rendered =
            !widget.lazyRender || _visited.contains(tab.itemKey) || active;
        Widget pane = DefaultTextStyle.merge(
          style: TextStyle(color: t.colorTabsTabPaneTextDefault),
          child: rendered
              ? (tab.content ?? const SizedBox.shrink())
              : const SizedBox.shrink(),
        );
        if (active && motionOffset != null) {
          pane = _TabsPaneMotion(
            key: ValueKey('pane-motion-${tab.itemKey}-${_activeKey ?? ''}'),
            offset: motionOffset,
            startOpacity: t.animationOpacityTabsTabPanelShow,
            duration: t.animationDurationTabsTabPanelShow,
            curve: t.animationFunctionTabsTabPanelShow,
            delay: t.animationDelayTabsTabPanelShow,
            child: pane,
          );
        }
        if (!active && maxPaneHeight != null) {
          pane = ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxPaneHeight),
            child: pane,
          );
        }
        final offstagePane = Offstage(
          offstage: !active,
          child: TickerMode(enabled: active, child: pane),
        );
        children.add(
          widget.fillContent && active
              ? Expanded(child: offstagePane)
              : offstagePane,
        );
      }
      return Padding(
        padding: padding,
        child: Column(
          mainAxisSize: widget.fillContent
              ? MainAxisSize.max
              : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) => buildColumn(constraints),
    );
  }

  /// TabPane.tsx:54-73 `getDirection` + top/left keyframes：进入方向由前一个
  /// 选中项与当前项的相对位置决定；top 用左右位移（60/-60），left 用上下位移
  /// （★上游 topShow/bottomShow keyframes 实际引用 leftShow/rightShow 变量）。
  Offset? _paneMotionOffset(SemiResolvedTabsThemeData t) {
    if (!widget.tabPaneMotion) return null;
    final previous = _prevActiveKey;
    final active = _activeKey;
    if (previous == null || active == null || previous == active) return null;
    final prevIndex = _indexOf(previous);
    final activeIndex = _indexOf(active);
    if (prevIndex == -1 || activeIndex == -1) return null;
    final direction = prevIndex > activeIndex;
    final primary = direction
        ? t.animationTransformTranslateXTabsTabPanelRightShow
        : t.animationTransformTranslateXTabsTabPanelLeftShow;
    if (widget.tabPosition == SemiTabsPosition.top) {
      return Offset(primary, 0);
    }
    return Offset(0, primary);
  }
}

class _TabsPaneMotion extends StatefulWidget {
  const _TabsPaneMotion({
    super.key,
    required this.offset,
    required this.startOpacity,
    required this.duration,
    required this.curve,
    required this.delay,
    required this.child,
  });

  final Offset offset;
  final double startOpacity;
  final Duration duration;
  final Curve curve;
  final Duration delay;
  final Widget child;

  @override
  State<_TabsPaneMotion> createState() => _TabsPaneMotionState();
}

class _TabsPaneMotionState extends State<_TabsPaneMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration > Duration.zero
        ? widget.duration
        : const Duration(milliseconds: 1),
  );
  int _delayToken = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    if (widget.delay > Duration.zero) {
      final token = ++_delayToken;
      Future<void>.delayed(widget.delay, () {
        if (mounted && token == _delayToken) _controller.forward();
      });
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _delayToken++;
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animation = _controller.drive(CurveTween(curve: widget.curve));
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final value = animation.value;
        return Transform.translate(
          offset: Offset(
            widget.offset.dx * (1 - value),
            widget.offset.dy * (1 - value),
          ),
          child: Opacity(
            opacity: (widget.startOpacity + (1 - widget.startOpacity) * value)
                .clamp(0.0, 1.0),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}
