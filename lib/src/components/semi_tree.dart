// SemiTree — 树形控件（Semi Design 组件移植）。
//
// 上游：packages/semi-foundation/tree/{variables.scss, animation.scss,
// tree.scss, rtl.scss, constants.ts, foundation.ts, treeUtil.ts}、
// packages/semi-ui/tree/{index.tsx, treeNode.tsx, nodeList.tsx,
// nodeCollapsible.tsx, indent.tsx, autoSizer.tsx, treeContext.tsx} + zh_CN.ts
// locale。主题对账 33 = 29 FIELDS + 4 MOTION + 0 INTERNAL
// （tool/generate_tree.py）——★0 死变量（29+4 条声明全被 tree.scss 消费；
// 但 draggable 未移植 → 5 条拖拽专用字段本移植不消费，docs 标注，不属死变量）。
// 4 条 MOTION 是活字段（tree.scss:1 `@import "./animation.scss"` + :57-59 消费，
// 0ms/ease-in/0ms/scale(1,1) 恒等）。
//
// HARDCODES（另列）上游片段以注释逐字留档在 `_TreeMetrics` / 调用点，
// 生成器 HARDCODES 锚点断言这些片段出现在本文件。
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:flutter/widgets.dart';

import '../localization/semi_localizations.dart';

import '../theme/semi_checkbox_theme.dart';
import '../theme/semi_icon_theme.dart';
import '../theme/semi_spin_theme.dart';
import '../theme/semi_spin_theme_data.dart';
import '../theme/semi_theme.dart';
import '../theme/semi_theme_data.dart';
import '../theme/semi_tree_theme.dart';
import '../theme/semi_tree_theme_data.dart';
import 'icon/semi_icon.dart';
import 'icon/semi_icon_data.dart';
import 'icon/semi_icons.dart';
import 'semi_checkbox.dart';
import 'semi_gesture_detector.dart';
import 'semi_highlight.dart';
import 'semi_input.dart';
import 'semi_scroll_area.dart';
import 'semi_spin.dart';
import 'highlight_algorithm.dart';

/// 父子选择联动（上游 `checkRelation: 'related' | 'unRelated'`）。
enum SemiTreeCheckRelation { related, unRelated }

/// 展开动作（上游 `expandAction: false | 'click' | 'doubleClick'`；`false` 是
/// Dart 保留字，照 `none` 先例命名）。
enum SemiTreeExpandAction { none, click, doubleClick }

/// 虚拟化参数（上游 `virtualize?`（`{ itemSize, height, width }`））。
///
/// Flutter 里列表高度由父约束/`height` 决定（AutoSizer 未移植——note-only
/// `auto-wrapper`）：`height` 非空时用 `SizedBox` 定高，否则需要父级有界高度。
class SemiTreeVirtualize {
  const SemiTreeVirtualize({required this.itemSize, this.height, this.width});

  /// 行高（上游 react-window `itemSize`）。
  final double itemSize;

  /// 列表高度（上游 AutoSizer 的 `defaultHeight`）。
  final double? height;

  /// 列表宽度（上游 AutoSizer 的 `defaultWidth`；Flutter 横向铺满父宽）。
  final double? width;
}

/// 水平滚动配置（★本移植新增；上游 `tree.scss` option-list 为
/// `overflow-x: hidden`，默认不横向滚动）。
///
/// 开启后内容层正常横向滚动，状态背景（hover/pressed/selected）不再作为完整
/// 圆角矩形被视口裁切，而是按「背景矩形 ∩ 视口可见区间」重绘并重新圆角
/// （详见 `_TreeRowBackgroundPainter`）——避免圆角被 offset 裁成直角。
class SemiTreeHorizontalScroll {
  const SemiTreeHorizontalScroll({
    this.contentWidth,
    this.controller,
    this.backgroundBorderRadius,
  });

  /// 内容宽度（横向可滚动范围 = max(视口宽, contentWidth)）。
  /// null：非虚拟化按所有行的 intrinsic 自动；虚拟化回退
  /// `virtualize.width ?? 视口宽`（即无横向溢出）。
  final double? contentWidth;

  /// 水平滚动控制器（省略时内部自建，随 State 释放）。
  final ScrollController? controller;

  /// 整行 hover/选中背景的圆角半径（默认 null = 0，保持现有直角整行底色）。
  /// 标题背景固定使用主题 `radiusTreeCheckboxAddon`。
  final double? backgroundBorderRadius;
}

/// 树节点（上游 `TreeNodeData`；key 收敛 String——上游 `key?: string`）。
class SemiTreeNodeData<T extends SemiTreeNodeData<T>> {
  SemiTreeNodeData({
    required this.key,
    this.label,
    this.icon,
    this.value,
    this.isLeaf,
    this.children,
  });

  /// 唯一键（`keyMaps.key` 缺省域；本移植固定 `key`）。
  String key;

  /// 标题：String | Widget。
  Object? label;

  /// 节点图标（优先于 directory/tree icon）。
  Widget? icon;

  /// 值（`onChange` 回传 `value ?? key`；`value` 也可作为受控 `value` 输入）。
  Object? value;

  /// 叶子标记（false 强制非叶子；null 按 children 推断）。
  bool? isLeaf;

  /// 子节点。
  List<T>? children;
}

const Object _semiTreeNodeUnset = Object();

/// Built-in node type for callers that do not need custom node fields.
class SemiTreeDefaultNode extends SemiTreeNodeData<SemiTreeDefaultNode> {
  SemiTreeDefaultNode({
    required super.key,
    super.label,
    super.icon,
    super.value,
    super.isLeaf,
    super.children,
  });

  SemiTreeDefaultNode copyWith({
    String? key,
    Object? label = _semiTreeNodeUnset,
    Object? icon = _semiTreeNodeUnset,
    Object? value = _semiTreeNodeUnset,
    Object? isLeaf = _semiTreeNodeUnset,
    Object? children = _semiTreeNodeUnset,
  }) {
    return SemiTreeDefaultNode(
      key: key ?? this.key,
      label: identical(label, _semiTreeNodeUnset) ? this.label : label,
      icon: identical(icon, _semiTreeNodeUnset) ? this.icon : icon as Widget?,
      value: identical(value, _semiTreeNodeUnset) ? this.value : value,
      isLeaf: identical(isLeaf, _semiTreeNodeUnset)
          ? this.isLeaf
          : isLeaf as bool?,
      children: identical(children, _semiTreeNodeUnset)
          ? this.children
          : children as List<SemiTreeDefaultNode>?,
    );
  }
}

/// 搜索框渲染参数（上游 `SearchRenderProps`；`searchRender` 自定义时回传）。
class SemiTreeSearchProps {
  const SemiTreeSearchProps({
    required this.placeholder,
    required this.value,
    required this.onChange,
    required this.showClear,
  });

  final String placeholder;
  final String value;
  final ValueChanged<String> onChange;
  final bool showClear;
}

/// 过滤函数（上游 `filterTreeNode: (inputValue, treeNodeString, data) => bool`）。
typedef SemiTreeFilter = bool Function(
  String inputValue,
  String nodeString,
  SemiTreeNodeData<dynamic> data,
);

/// 展开图标构建器（上游 `expandIcon` 函数形态：`{ onClick, expanded }`）。
typedef SemiTreeExpandIconBuilder = Widget Function(
  bool expanded,
  VoidCallback onExpand,
);

/// 树级图标构建器（上游 `icon: (props: TreeNodeProps) => ReactNode`）。
typedef SemiTreeIconBuilder = Widget Function(SemiTreeNodeData<dynamic> data);

/// 标题渲染器（上游 `renderLabel(label, treeNode, searchWord)`）。
typedef SemiTreeLabelBuilder = Widget Function(
  Object? label,
  SemiTreeNodeData<dynamic> data,
  String searchWord,
);

/// 选择模式（本移植新增；上游 Semi 只有「单选」和「复选框多选」两种）。
enum SemiTreeSelectionMode {
  /// 单选：点击只保留一个选中项（[SemiTree.multiple] 为 false 时的行为）。
  single,

  /// 复选框多选：每行渲染 checkbox，勾选走级联规则（[SemiTree.multiple] 为 true）。
  checkbox,

  /// 行高亮多选：**不渲染 checkbox**，按行底色表示选中；
  /// Ctrl/⌘ 逐项切换、Shift 连选一段、普通点击只选一项。
  multiple,
}

/// How [SemiTree.visibleKeys] determines which nodes can be rendered.
enum SemiTreeVisibleKeysMode {
  /// Only keys in [SemiTree.visibleKeys] render; a missing ancestor hides the
  /// descendant as well.
  strict,

  /// Render the target keys and automatically include all of their ancestors.
  includeAncestors,
}

/// 传给 [SemiTreeStatefulLabelBuilder] 的行状态。
class SemiTreeRowState {
  const SemiTreeRowState({
    required this.key,
    required this.level,
    required this.selected,
    required this.expanded,
    required this.loading,
    required this.leaf,
    required this.disabled,
    required this.hasChildren,
  });

  /// 节点 key。
  final String key;

  /// 层级，根节点为 0。
  final int level;

  /// 是否被选中（[SemiTreeSelectionMode.multiple] 下即多选集合的一员）。
  final bool selected;

  /// 是否展开。
  final bool expanded;

  /// 是否正在异步加载子节点。
  final bool loading;

  /// 是否叶子（无子节点）。
  final bool leaf;

  /// 是否禁用（节点自身或整棵树）。
  final bool disabled;

  /// 是否为可包含子节点的非叶节点（含显式标记为非叶的空节点）。
  final bool hasChildren;
}

/// 带行状态的标题渲染器（本移植新增，`renderLabel` 的增强版）。
///
/// 与 [SemiTreeLabelBuilder] 的区别是能看到「选中/展开/加载中/层级」，适合把
/// 一整行做成自定义组件（图标 + 文本 + 徽标）。两者同时给时本构建器优先。
typedef SemiTreeStatefulLabelBuilder = Widget Function(
  SemiTreeRowState state,
  SemiTreeNodeData<dynamic> data,
);

/// Imperative handle for tree search / expand / selection.
///
/// After detaching, every call is ignored.
class SemiTreeController {
  _SemiTreeState? _state;

  /// Rebuilds the tree's internal entities after mutating node data in place.
  void refresh() => _state?._controllerRefresh();

  /// Sets the filter text without invoking [SemiTree.onSearch].
  void search(String value) {
    _state?._controllerSearch(value);
  }

  /// 展开当前 treeData 中的非叶节点，不发起加载。
  void expandAll() => _state?._controllerExpandAll();

  /// 折叠所有节点。
  void collapseAll() => _state?._controllerCollapseAll();

  /// 展开某个节点并通知 [SemiTree.onExpand]。
  void expand(String key) => _state?._controllerExpand(key);

  /// 折叠某个节点。
  void collapse(String key) => _state?._controllerCollapse(key);

  /// 受控地设置选中项（`selectionMode: multiple` 时就是多选集合）。
  void select(List<String> keys) => _state?._controllerSelect(keys);

  /// 滚动到某个节点（虚拟化与非虚拟化都可用）。
  void scrollTo(String key) => _state?._controllerScrollTo(key);

  void _attach(_SemiTreeState state) {
    _state = state;
  }

  void _detach(_SemiTreeState state) {
    if (identical(_state, state)) _state = null;
  }
}

/// 树形控件。
///
/// [T] 是每个树节点（包含后代）的具体数据类型。`treeData` 的节点类型会推断
/// [T]，节点类回调与渲染器因此可直接访问子类字段。
///
/// 数据归一（treeUtil.ts：`convertDataToEntities` + `flattenTreeData`）：
/// `treeData` 拍平成 `flattenNodes`（展开/过滤后可见行），`keyEntities` 记录
/// level/pos/parent 供级联勾选、祖先展开、缩进与 ARIA。展开（foundation.ts:696-752）：
/// `expandedKeys` 非 null 受控；`expandAll/defaultExpandAll/autoExpandParent`
/// 按上游首帧口径计算；搜索时展开集合切到 `filteredExpandedKeys`。勾选
/// （foundation.ts:609-694）：`related` 级联后代 + 祖先半选（`halfChecked`），
/// `unRelated` 各自独立；`leafOnly`/`autoMergeValue` 决定 onChange 载荷。
/// 过滤（foundation.ts:526-567）：命中节点 + 祖先展开（`filteredExpandedKeys`）
/// + 命中/祖先/后代可见集（`filteredShownKeys`，`showFilteredOnly` 才裁剪）；
/// String 标题走 [SemiHighlight]（`-highlight` 类：bold + primary + 背景继承）。
/// 异步加载由调用方管理：`loadingKeys` 中的节点显示 Spin，调用方通过 `onExpand`
/// 发起加载并更新 treeData。运动（tree.scss:1 `animation.scss`）：
/// 展开/收起插入块 200ms 高度+fade（`duration={200}`；虚拟化模式上游不播动画）。
/// ★未移植：draggable 拖拽、renderFullLabel、treeDataSimpleJson、keyMaps、
/// disableStrictly、scrollTo/preventScroll、searchRender 样式类、className/style
/// （见 docs/semi_tree.md 差异清单）。★本移植新增：可选 [horizontalScroll]
/// （默认 null 不横向滚动，保持上游 `overflow-x: hidden`；背景按可见区间重绘）。
class SemiTree<T extends SemiTreeNodeData<T>> extends StatefulWidget {
  const SemiTree({
    super.key,
    this.treeData = const [],
    this.value,
    this.defaultValue,
    this.expandedKeys,
    this.defaultExpandedKeys,
    this.expandAll = false,
    this.defaultExpandAll = false,
    this.autoExpandParent = false,
    this.multiple = false,
    this.checkRelation = SemiTreeCheckRelation.related,
    this.leafOnly = false,
    this.autoMergeValue = true,
    this.onChangeWithObject = false,
    this.disabled = false,
    this.disabledKeys = const <String>{},
    this.visibleKeysMode = SemiTreeVisibleKeysMode.includeAncestors,
    this.visibleKeys,
    this.hiddenKeys,
    this.directory = false,
    this.icon,
    this.blockNode = true,
    this.expandAction = SemiTreeExpandAction.none,
    this.expandIcon,
    this.expandIconSize,
    this.motion = true,
    this.showLine = false,
    this.labelEllipsis,
    this.filterTreeNode,
    this.treeNodeFilterProp = 'label',
    this.showFilteredOnly = false,
    this.searchPlaceholder,
    this.showClear = true,
    this.searchRender,
    this.renderLabel,
    this.renderLabelWithState,
    this.selectionMode,
    this.selectedKeys,
    this.onSelectionChange,
    this.loadingKeys = const <String>{},
    this.controller,
    this.showSearch = true,
    this.virtualize,
    this.horizontalScroll,
    this.rowBorderRadius,
    this.emptyContent,
    this.onChange,
    this.onSelect,
    this.onExpand,
    this.onSearch,
    this.onDoubleClick,
    this.onContextMenu,
    this.semanticsLabel,
    this.scrollWrap,
  });

  /// Wraps the internal scrollable, e.g. in a [SemiScrollArea] so the
  /// scrollbar takes up layout space instead of overlaying the content.
  ///
  /// Null keeps the default overlay scrollbar. See [SemiScrollWrap].
  final SemiScrollWrap? scrollWrap;

  /// Key of the option list (虚拟化/普通两种形态共用).
  static const Key listKey = Key('SemiTree.list');

  /// Key of the filter input.
  static const Key searchInputKey = Key('SemiTree.searchInput');

  /// Key of the empty row.
  static const Key emptyKey = Key('SemiTree.empty');

  /// Key of the horizontal scroll view (仅 `horizontalScroll` 开启时存在).
  static const Key horizontalScrollKey = Key('SemiTree.horizontalScroll');

  /// 整行底色（block 模式）的圆角半径（本移植新增）。
  ///
  /// 上游 block 模式的选中底色是方角；非 block 模式的标题区才是圆角
  /// （`radiusTreeCheckboxAddon`）。需要「圆角行高亮」时给这个值即可，
  /// 例如把树放进圆角卡片里。`null` 保持上游方角。
  final double? rowBorderRadius;

  /// 树数据（`List<T>`；引用变化触发实体重建，建议 const/稳定引用）。
  final List<T> treeData;

  /// 选中值（单选用 key/value；多选用 List；非 null 即受控——交互只回调）。
  final Object? value;

  /// 未受控初值。
  final Object? defaultValue;

  /// 展开键（非 null 即受控；变更时按 autoExpandParent 重算）。
  final Set<String>? expandedKeys;

  /// 未受控展开初值（首帧强制 autoExpandParent——上游 `!prevProps` 口径）。
  final Set<String>? defaultExpandedKeys;

  /// 数据变化时自动全展开（上游 `expandAll`）。
  final bool expandAll;

  /// 首帧全展开。
  final bool defaultExpandAll;

  /// 展开祖先（受控/初值计算时是否带上祖先）。
  final bool autoExpandParent;

  /// 多选（checkbox 模式；行点击与 checkbox 都切换勾选）。
  final bool multiple;

  /// 勾选联动口径。
  final SemiTreeCheckRelation checkRelation;

  /// onChange 载荷只保留叶子键（normalizeKeyList leafOnly）。
  final bool leafOnly;

  /// 关联模式合并父键（normalizeKeyList，去祖先）。
  final bool autoMergeValue;

  /// onChange 回传数据对象（否则回传 value ?? key）。
  final bool onChangeWithObject;

  /// 禁用整棵树的节点选择与勾选；展开箭头仍可用。
  final bool disabled;

  /// 禁用指定节点的选择与勾选；展开箭头仍可用。
  final Set<String> disabledKeys;

  /// Optional whitelist of nodes to render.
  final Set<String>? visibleKeys;

  /// Optional blacklist; hidden nodes and their descendants do not render.
  final Set<String>? hiddenKeys;

  /// Whitelist behavior. Defaults to including ancestors for structural paths.
  final SemiTreeVisibleKeysMode visibleKeysMode;

  /// 目录模式图标（folder/folder-open/file 兜底）。
  final bool directory;

  /// 树级图标：Widget 或 `Widget Function(T)`（节点自身 icon 优先）。
  final Object? icon;

  /// 块级行（整行 hover/选中底色；false 时只染标题文字区）。
  final bool blockNode;

  /// 展开动作。
  final SemiTreeExpandAction expandAction;

  /// 自定义展开图标：Widget 或 [SemiTreeExpandIconBuilder]（null 走默认三角）。
  final Object? expandIcon;

  /// 展开/收起动画（虚拟化模式不播——上游同）。
  final bool motion;

  /// 展示缩进引导线。
  final bool showLine;

  /// 标题省略（缺省跟随 virtualize——上游 `labelEllipsis ?? virtualize` quirk）。
  final bool? labelEllipsis;

  /// 过滤开关：bool 或 [SemiTreeFilter]（null/false 不渲染搜索框）。
  final Object? filterTreeNode;

  /// 过滤字段（缺省 `'label'`；支持 label/value/key/icon）。
  final String treeNodeFilterProp;

  /// 搜索时只展示命中节点及其祖先/后代。
  final bool showFilteredOnly;

  /// 搜索占位文案（缺省 locale「搜索」）。
  final String? searchPlaceholder;

  /// 搜索框清除按钮（缺省 true）。
  final bool showClear;

  /// 自定义搜索框渲染。
  final Widget Function(SemiTreeSearchProps props)? searchRender;

  /// 默认展开箭头的大小（本移植新增）；`null` 用上游的 `small`（12）。
  ///
  /// 传了之后箭头槽宽会跟着变宽（叶子行的占位槽也一起变），否则箭头会被
  /// 12px 的槽裁掉。自定义 [expandIcon] 时本项不生效。
  final double? expandIconSize;

  /// 标题渲染器。
  final Widget Function(Object? label, T data, String searchWord)? renderLabel;

  /// 带行状态的标题渲染器（本移植新增）。与 [renderLabel] 同时给时本项优先。
  final Widget Function(SemiTreeRowState state, T data)? renderLabelWithState;

  /// 选择模式（本移植新增）。缺省时按 [multiple] 推断：`true` → checkbox，
  /// `false` → single，保持与上游一致。
  final SemiTreeSelectionMode? selectionMode;

  /// 受控选中项（本移植新增）。
  ///
  /// 非 null 即受控：点击只通过 [onSelectionChange] 回调，不内部改态。
  /// `selectionMode: multiple` 时它就是多选集合；`single` 下只会有一个。
  final Set<String>? selectedKeys;

  /// 选中集合变化回调（本移植新增）。
  final ValueChanged<Set<String>>? onSelectionChange;

  /// 外部控制的加载中节点键。此集合只控制加载指示，不会发起请求。
  final Set<String> loadingKeys;

  /// Imperative search handle.
  final SemiTreeController? controller;

  /// Whether to render Tree's own search input.
  final bool showSearch;

  /// 虚拟化参数（非 null 走 `ListView.builder`；运动不播）。
  final SemiTreeVirtualize? virtualize;

  /// 水平滚动配置（null = 不横向滚动，保持上游 `overflow-x: hidden`）。
  final SemiTreeHorizontalScroll? horizontalScroll;

  /// 空状态内容（缺省 locale「暂无数据」）。
  final Object? emptyContent;

  /// 值变更（单选 value/key；多选 `List<value/key>`；onChangeWithObject 时数据对象）。
  final ValueChanged<Object?>? onChange;

  /// 选择回调（上游 `onSelect(selectedKey, selected, node)`；★单选恒 true quirk）。
  final void Function(String selectedKey, bool selected, T node)? onSelect;

  /// 展开回调（上游 `onExpand(expandedKeys, {expanded, node})`）。
  final void Function(Set<String> expandedKeys, bool expanded, T node)?
  onExpand;

  /// 搜索回调（上游 `onSearch(input, filteredExpandedKeys)`）。
  final void Function(String input, List<String> filteredExpandedKeys)?
  onSearch;

  /// 双击回调（上游 `onDoubleClick(e, node)`——去 DOM 事件）。
  final ValueChanged<T>? onDoubleClick;

  /// 右键回调（上游 `onContextMenu(e, node)`——去 DOM 事件）。
  final ValueChanged<T>? onContextMenu;

  /// 根语义标签（上游 `aria-label`）。
  final String? semanticsLabel;

  @override
  State<SemiTree<T>> createState() => _SemiTreeState<T>();
}

/// 实体（treeUtil.ts `convertDataToEntities`）。
class _TreeEntity {
  _TreeEntity({
    required this.key,
    required this.data,
    required this.level,
    required this.pos,
    required this.parent,
  });

  final String key;
  final SemiTreeNodeData data;
  final int level;
  final String pos;
  final _TreeEntity? parent;
  final List<_TreeEntity> children = <_TreeEntity>[];
}

/// 拍平行（treeUtil.ts `flattenTreeData`；`isEnd` 供缩进引导线/折线判断）。
class _FlatNode {
  const _FlatNode({required this.entity, required this.isEnd});

  final _TreeEntity entity;
  final List<bool> isEnd;
}

/// 行级派生状态（foundation.ts:392-444 `getTreeNodeProps`）。
class _NodeProps {
  const _NodeProps({
    required this.expanded,
    required this.selected,
    required this.checked,
    required this.halfChecked,
    required this.loading,
    required this.filtered,
  });

  final bool expanded;
  final bool selected;
  final bool checked;
  final bool halfChecked;
  final bool loading;
  final bool filtered;
}

class _SemiTreeState<T extends SemiTreeNodeData<T>> extends State<SemiTree<T>> {
  late List<_TreeEntity> _roots = <_TreeEntity>[];
  late Map<String, _TreeEntity> _entities = <String, _TreeEntity>{};
  late Map<String, String> _valueEntities = <String, String>{};

  late Set<String> _expanded = <String>{};

  /// 供 `SemiTreeController.scrollTo` 使用（虚拟化/普通列表共用）。
  final ScrollController _listScrollController = ScrollController();
  bool _refreshPending = false;
  late Set<String> _filteredExpanded = <String>{};
  late Set<String> _filteredKeys = <String>{};
  late Set<String> _filteredShownKeys = <String>{};
  late List<String> _selectedKeys = <String>[];

  /// Shift 连选的锚点（行高亮多选模式用）。
  String? _selectionAnchorKey;

  /// 实际生效的选择模式：显式 `selectionMode` 优先，否则按 `multiple` 推断。
  SemiTreeSelectionMode get _selectionMode =>
      widget.selectionMode ??
      (widget.multiple
          ? SemiTreeSelectionMode.checkbox
          : SemiTreeSelectionMode.single);

  /// `selectedKeys` 非 null 即受控。
  bool get _selectionControlled => widget.selectedKeys != null;
  late Set<String> _checked = <String>{};
  late Set<String> _halfChecked = <String>{};
  late Set<String> _realChecked = <String>{};
  String _inputValue = '';
  Set<String> _motionKeys = <String>{};
  String _motionType = '';
  List<_FlatNode>? _cachedFlatten;
  late List<_FlatNode> _flattenNodes = <_FlatNode>[];
  Object? _lastTreeData;
  ScrollController? _internalHorizontalController;

  ScrollController? get _horizontalController {
    final cfg = widget.horizontalScroll;
    if (cfg == null) return null;
    return cfg.controller ??
        (_internalHorizontalController ??= ScrollController());
  }

  bool get _searching => _inputValue.isNotEmpty;

  bool get _filterable =>
      widget.filterTreeNode != null && widget.filterTreeNode != false;

  bool get _showFilteredOnly => _searching && widget.showFilteredOnly;

  bool get _expandControlled => widget.expandedKeys != null;

  bool get _valueControlled => widget.value != null;

  bool get _labelEllipsis =>
      widget.labelEllipsis ?? (widget.virtualize != null);

  Set<String> get _visibleExpanded =>
      _searching ? _filteredExpanded : _expanded;

  Set<String>? get _renderableKeys {
    final visible = widget.visibleKeys;
    final hidden = widget.hiddenKeys;
    if (visible == null && hidden == null) return null;
    final allowed = visible == null
        ? _entities.keys.toSet()
        : widget.visibleKeysMode == SemiTreeVisibleKeysMode.includeAncestors
        ? _findAncestorKeys(visible, self: true)
        : visible.toSet();
    if (hidden == null || hidden.isEmpty) return allowed;
    final blocked = _findDescendantKeys(hidden, self: true).toSet();
    allowed.removeAll(blocked);
    return allowed;
  }

  bool _canRender(_TreeEntity entity) =>
      _renderableKeys?.contains(entity.key) ?? true;

  @override
  void initState() {
    super.initState();
    _lastTreeData = widget.treeData;
    _rebuildEntities();
    _initialExpanded();
    _syncSelectionFromValue(initial: true);
    // 受控 `selectedKeys` 优先于 `value`（两者都为空时保持默认空选中）。
    if (widget.selectedKeys != null) {
      _selectedKeys = widget.selectedKeys!.toList();
    }
    _refreshFlatten();
    widget.controller?._attach(this);
  }

  @override
  void didUpdateWidget(SemiTree<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._detach(this);
      widget.controller?._attach(this);
    }
    if (widget.selectedKeys != null &&
        !setEquals(oldWidget.selectedKeys, widget.selectedKeys)) {
      // build 紧跟着来，不需要 setState（在 didUpdateWidget 里调用也不合适）。
      _selectedKeys = widget.selectedKeys!.toList();
    }
    if (!identical(oldWidget.selectionMode, widget.selectionMode) ||
        oldWidget.multiple != widget.multiple) {
      // 模式切换时清掉锚点，避免 Shift 连选取到上一个模式的残留。
      _selectionAnchorKey = null;
    }
    final visibilityChanged =
        !setEquals(oldWidget.visibleKeys, widget.visibleKeys) ||
        !setEquals(oldWidget.hiddenKeys, widget.hiddenKeys) ||
        oldWidget.visibleKeysMode != widget.visibleKeysMode;
    var dataChanged = false;
    if (!identical(widget.treeData, _lastTreeData)) {
      _lastTreeData = widget.treeData;
      _rebuildEntities();
      dataChanged = true;
      if (widget.expandAll) {
        _expanded = _entities.keys.toSet();
      }
    }
    if (widget.expandedKeys != null &&
        (!setEquals(widget.expandedKeys, oldWidget.expandedKeys) ||
            widget.autoExpandParent != oldWidget.autoExpandParent)) {
      _expanded = _calcExpandedKeys(
        widget.expandedKeys!,
        autoExpandParent: widget.autoExpandParent,
      );
      _motionKeys = <String>{};
      _motionType = '';
      _cachedFlatten = null;
      // 受控 props 变化必须重算拍平列表（否则视觉停留在旧的展开状态）。
      _refreshFlatten();
    }
    if (widget.value != null && widget.value != oldWidget.value) {
      _syncSelectionFromValue();
    } else if (dataChanged && widget.value != null) {
      _syncSelectionFromValue();
    }
    if (dataChanged && _searching && _filterable) {
      _applyFilter();
    } else if (dataChanged || _searching || visibilityChanged) {
      _refreshFlatten();
    }
  }

  @override
  void dispose() {
    _listScrollController.dispose();
    widget.controller?._detach(this);
    _internalHorizontalController?.dispose();
    super.dispose();
  }

  // -- controller ------------------------------------------------------------

  /// 展开所有已知的非叶节点。
  void _controllerExpandAll() {
    final next = <String>{..._visibleExpanded};
    for (final entity in _entities.values) {
      if (!_isLeaf(entity)) {
        next.add(entity.key);
      }
    }
    _applyExpanded(next);
  }

  /// 折叠所有节点。
  void _controllerCollapseAll() => _applyExpanded(<String>{});

  /// Synchronizes the tree after the caller mutates node fields/children.
  void _controllerRefresh() {
    if (!mounted) return;
    // Defer reading widget.treeData until this State rebuilds. If the owner does
    // `setState(() { data = next; controller.refresh(); })`, parent build and
    // didUpdateWidget must run first or this would refresh the previous props.
    setState(() => _refreshPending = true);
  }

  void _refreshMutatedData() {
    _refreshPending = false;
    _lastTreeData = widget.treeData;
    _rebuildEntities();
    if (widget.expandedKeys != null) {
      _expanded = _calcExpandedKeys(
        widget.expandedKeys!,
        autoExpandParent: widget.autoExpandParent,
      );
    } else {
      _expanded = _expanded.where(_entities.containsKey).toSet();
    }
    _expanded = _findAncestorKeys(_expanded, self: true);
    _filteredExpanded = _filteredExpanded.where(_entities.containsKey).toSet();
    _cachedFlatten = null;
    _motionKeys = <String>{};
    _motionType = '';
    if (widget.value != null) {
      _syncSelectionFromValue();
    } else if (_selectionMode == SemiTreeSelectionMode.checkbox &&
        widget.checkRelation == SemiTreeCheckRelation.related) {
      final checkedKeys = _realChecked.isNotEmpty ? _realChecked : _checked;
      final result = _calcCheckedKeysFrom(checkedKeys);
      _checked = result.$1;
      _halfChecked = result.$2;
    }
    if (_searching && _filterable) {
      _applyFilter();
    } else {
      _refreshFlatten();
    }
  }

  /// 展开单个节点。
  void _controllerExpand(String key) {
    final entity = _entities[key];
    if (entity == null || _visibleExpanded.contains(key)) {
      return;
    }
    _toggleExpand(entity);
  }

  /// 折叠单个节点。
  void _controllerCollapse(String key) {
    final entity = _entities[key];
    if (entity == null || !_visibleExpanded.contains(key)) {
      return;
    }
    _toggleExpand(entity);
  }

  /// 受控/非受控地设置选中集合。
  void _controllerSelect(List<String> keys) {
    if (!_selectionControlled) {
      setState(() => _selectedKeys = List<String>.of(keys));
    }
    widget.onSelectionChange?.call(keys.toSet());
  }

  /// 滚动到某个节点（按 `_rows` 里的序号 × 行高）。
  void _controllerScrollTo(String key) {
    final index = _rows.indexWhere((row) => row.entity.key == key);
    final itemSize = widget.virtualize?.itemSize;
    if (index < 0 || itemSize == null) {
      return;
    }
    if (_listScrollController.hasClients) {
      _listScrollController.jumpTo(index * itemSize);
    }
  }

  /// 统一提交展开集合（受控时只回调）。
  void _applyExpanded(Set<String> keys) {
    if (!_expandControlled) {
      setState(() {
        if (_searching) {
          _filteredExpanded = keys;
        } else {
          _expanded = keys;
        }
        _motionKeys = <String>{};
        _motionType = '';
        _cachedFlatten = null;
        _refreshFlatten();
      });
    }
    final sample = keys.isEmpty
        ? (_entities.values.isEmpty ? null : _entities.values.first)
        : _entities[keys.first];
    if (sample != null) {
      widget.onExpand?.call(
        Set<String>.of(keys),
        keys.isNotEmpty,
        sample.data as T,
      );
    }
  }

  void _controllerSearch(String value) {
    if (!_filterable) {
      return;
    }
    setState(() {
      _inputValue = value;
      if (value.isEmpty) {
        if (!_expandControlled) {
          _expanded = {
            ..._expanded,
            ..._findAncestorKeys(_selectedKeys, self: true),
          };
        }
        _filteredKeys = <String>{};
        _filteredExpanded = <String>{};
        _filteredShownKeys = <String>{};
        // Clear any pending collapse motion so `_buildPlainList` renders the
        // live flattening instead of a frozen cached snapshot.
        _motionKeys = <String>{};
        _motionType = '';
        _cachedFlatten = null;
        _flattenNodes = _flatten(_expanded);
      } else {
        _applyFilter();
      }
    });
  }

  // -- data ------------------------------------------------------------------

  void _rebuildEntities() {
    final roots = <_TreeEntity>[];
    final entities = <String, _TreeEntity>{};
    final valueEntities = <String, String>{};

    void walk(
      List<SemiTreeNodeData> list,
      _TreeEntity? parent,
      String parentPos,
      int level,
    ) {
      for (var i = 0; i < list.length; i++) {
        final data = list[i];
        final entity = _TreeEntity(
          key: data.key,
          data: data,
          level: level,
          pos: '$parentPos-$i',
          parent: parent,
        );
        entities[entity.key] = entity;
        if (parent == null) {
          roots.add(entity);
        } else {
          parent.children.add(entity);
        }
        if (data.value != null) {
          valueEntities[data.value.toString()] = entity.key;
        }
        if (data.children != null && data.children!.isNotEmpty) {
          walk(
            data.children!.cast<SemiTreeNodeData>(),
            entity,
            entity.pos,
            level + 1,
          );
        }
      }
    }

    walk(widget.treeData.cast<SemiTreeNodeData>(), null, '0', 0);
    _roots = roots;
    _entities = entities;
    _valueEntities = valueEntities;
  }

  T _typedNode(SemiTreeNodeData<dynamic> data) {
    if (data is T) return data;
    throw FlutterError(
      'SemiTree<$T> expects every tree node (including descendants) to be '
      'an instance of $T, but encountered ${data.runtimeType} at key "${data.key}".',
    );
  }

  // -- value / selection -----------------------------------------------------

  /// treeUtil.ts:199-224 `findKeysForValues`（value 先查 valueEntities，缺失按
  /// key 处理；key 统一 String）。
  List<String> _findKeysForValues(Object? value, {required bool multiple}) {
    if (value == null) {
      return <String>[];
    }
    var list = value is List ? List<Object?>.of(value) : <Object?>[value];
    if (!multiple && list.isNotEmpty) {
      list = [list.first];
    }
    final result = <String>[];
    for (final item in list) {
      if (item == null) {
        continue;
      }
      if (item is SemiTreeDefaultNode) {
        result.add(item.key);
        continue;
      }
      final asString = item.toString();
      result.add(_valueEntities[asString] ?? asString);
    }
    return result;
  }

  void _initialExpanded() {
    if (widget.expandedKeys != null) {
      _expanded = _calcExpandedKeys(
        widget.expandedKeys!,
        // 首帧 `autoExpandParent || !prevProps` → 恒带祖先。
        autoExpandParent: true,
      );
      return;
    }
    if (widget.defaultExpandAll || widget.expandAll) {
      _expanded = _entities.values
          .where((entity) => entity.children.isNotEmpty)
          .map((entity) => entity.key)
          .toSet();
      return;
    }
    if (widget.defaultExpandedKeys != null) {
      _expanded = _calcExpandedKeys(
        widget.defaultExpandedKeys!,
        autoExpandParent: true,
      );
      return;
    }
    final initialValue = widget.defaultValue ?? widget.value;
    if (initialValue != null) {
      final keys = _findKeysForValues(initialValue, multiple: widget.multiple);
      _expanded = _findAncestorKeys(keys, self: false);
    }
  }

  /// treeUtil.ts:387-402 `calcExpandedKeys` / `calcExpandedKeysForValues`。
  Set<String> _calcExpandedKeys(
    Set<String> keys, {
    required bool autoExpandParent,
  }) => autoExpandParent ? _findAncestorKeys(keys, self: true) : keys.toSet();

  void _syncSelectionFromValue({bool initial = false}) {
    final value = initial
        ? (widget.value ?? widget.defaultValue)
        : widget.value;
    if (!widget.multiple) {
      _selectedKeys = _findKeysForValues(value, multiple: false);
      return;
    }
    final keys = _findKeysForValues(value, multiple: true);
    if (widget.checkRelation == SemiTreeCheckRelation.unRelated) {
      _realChecked = keys.toSet();
    } else {
      final result = _calcCheckedKeysFrom(keys);
      _checked = result.$1;
      _halfChecked = result.$2;
    }
  }

  Object? _getValueOrKey(SemiTreeNodeData<dynamic> data) =>
      data.value ?? data.key;

  List<SemiTreeNodeData<dynamic>> _dataForKeys(List<String> keys) => [
    for (final key in keys)
      _entities[key]?.data ??
          SemiTreeDefaultNode(key: key, label: key, value: key),
  ];

  Object? _payloadForKeys(List<String> keys) {
    if (widget.onChangeWithObject) {
      return _dataForKeys(keys);
    }
    return [for (final data in _dataForKeys(keys)) _getValueOrKey(data)];
  }

  /// foundation.ts:487-524 `notifyMultipleChange`（autoMergeValue → 去祖先、
  /// leafOnly → 只留叶子；载荷 value ?? key）。
  void _notifyMultipleValue(Iterable<String> keys) {
    var keyList = keys.toList();
    if (widget.checkRelation == SemiTreeCheckRelation.related &&
        widget.autoMergeValue) {
      keyList = _normalizeKeyList(
        keyList,
        leafOnly: widget.leafOnly,
        flag: true,
      );
    }
    widget.onChange?.call(_payloadForKeys(keyList));
  }

  // -- checked cascades (treeUtil.ts:226-586) --------------------------------

  List<String> _siblingKeys(_TreeEntity entity) => [
    for (final sibling in (entity.parent?.children ?? _roots)) sibling.key,
  ];

  List<String> _findDescendantKeys(
    Iterable<String> keys, {
    required bool self,
  }) {
    final result = <String>[];
    void walk(_TreeEntity entity) {
      for (final child in entity.children) {
        result.add(child.key);
        walk(child);
      }
    }

    for (final key in keys) {
      if (self) {
        result.add(key);
      }
      final entity = _entities[key];
      if (entity != null) {
        walk(entity);
      }
    }
    return result;
  }

  Set<String> _findAncestorKeys(Iterable<String> keys, {required bool self}) {
    final result = <String>{};
    void walk(_TreeEntity entity) {
      var parent = entity.parent;
      while (parent != null) {
        result.add(parent.key);
        parent = parent.parent;
      }
    }

    for (final key in keys) {
      final entity = _entities[key];
      if (entity != null) {
        walk(entity);
      }
      if (self) {
        result.add(key);
      }
    }
    return result;
  }

  /// treeUtil.ts:335-384 `calcCheckedKeys`（全选键 → 后代全选 + 祖先逐级判满）。
  (Set<String>, Set<String>) _calcCheckedKeysFrom(Iterable<String> keys) {
    final keyList = keys.toList();
    final checked = _findDescendantKeys(keyList, self: true).toSet();
    final half = <String>{};
    final visited = <String>{};
    final levelMap = <int, List<String>>{};
    for (final key in keyList) {
      final entity = _entities[key];
      if (entity == null) {
        continue;
      }
      levelMap.putIfAbsent(entity.level, () => <String>[]).add(key);
    }

    void calcCurrLevel(_TreeEntity node) {
      final parent = node.parent;
      if (parent == null || visited.contains(node.key)) {
        return;
      }
      final siblings = _siblingKeys(node);
      visited.addAll(siblings);
      final allChecked = siblings.every(checked.contains);
      if (!allChecked) {
        half.addAll(_findAncestorKeys([node.key], self: false));
      } else {
        checked.add(parent.key);
        levelMap.putIfAbsent(node.level - 1, () => <String>[]).add(parent.key);
      }
    }

    while (levelMap.isNotEmpty) {
      final maxLevel = levelMap.keys.reduce((a, b) => a > b ? a : b);
      final keysAtLevel = List<String>.of(levelMap[maxLevel]!);
      levelMap.remove(maxLevel);
      for (final key in keysAtLevel) {
        final entity = _entities[key];
        if (entity != null) {
          calcCurrLevel(entity);
        }
      }
    }
    return (checked, half);
  }

  /// treeUtil.ts:509-534 `calcCheckedKeysForChecked`。
  (Set<String>, Set<String>) _checkedForChecked(String key) {
    final descendantKeys = _findDescendantKeys([key], self: true).toSet();
    final checked = <String>{..._checked, key};
    final half = <String>{..._halfChecked};
    final entity = _entities[key];

    void calcCurrLevel(_TreeEntity node) {
      final parent = node.parent;
      if (parent == null) {
        return;
      }
      final siblings = _siblingKeys(node);
      final allChecked = siblings.every(checked.contains);
      if (!allChecked) {
        half.addAll(_findAncestorKeys([node.key], self: false));
      } else {
        checked.add(parent.key);
        calcCurrLevel(parent);
      }
    }

    if (entity != null) {
      calcCurrLevel(entity);
    }
    checked.addAll(descendantKeys);
    return (checked, half);
  }

  /// treeUtil.ts:536-586 `calcCheckedKeysForUnchecked`。
  (Set<String>, Set<String>) _checkedForUnchecked(String key) {
    final descendantKeys = _findDescendantKeys([key], self: true);
    final checked = <String>{..._checked};
    final half = <String>{..._halfChecked};
    for (final descendantKey in descendantKeys) {
      checked.remove(descendantKey);
      half.remove(descendantKey);
    }
    final entity = _entities[key];

    void calcCurrLevel(_TreeEntity node) {
      final parent = node.parent;
      if (parent == null) {
        return;
      }
      if (!checked.contains(parent.key) && !half.contains(parent.key)) {
        return;
      }
      final siblings = _siblingKeys(node);
      final anyChecked = siblings.any(
        (sibling) => checked.contains(sibling) || half.contains(sibling),
      );
      final ancestors = _findAncestorKeys([node.key], self: false);
      if (anyChecked) {
        for (final ancestorKey in ancestors) {
          if (checked.contains(ancestorKey)) {
            checked.remove(ancestorKey);
            half.add(ancestorKey);
          }
        }
      } else {
        checked.remove(parent.key);
        half.remove(parent.key);
        calcCurrLevel(parent);
      }
    }

    if (entity != null) {
      calcCurrLevel(entity);
    }
    return (checked, half);
  }

  /// treeUtil.ts:459-490 `normalizeKeyList`。
  List<String> _normalizeKeyList(
    List<String> keys, {
    required bool leafOnly,
    bool flag = false,
  }) {
    final result = <String>[];
    final keySet = keys.toSet();
    if (!leafOnly) {
      for (final key in keys) {
        final entity = _entities[key];
        if (entity == null) {
          if (flag) {
            result.add(key);
          }
          continue;
        }
        final parent = entity.parent;
        if (parent != null && keySet.contains(parent.key)) {
          continue;
        }
        result.add(key);
      }
    } else {
      for (final key in keys) {
        final entity = _entities[key];
        if (entity != null && entity.children.isEmpty) {
          result.add(key);
        }
        if (entity == null && flag) {
          result.add(key);
        }
      }
    }
    return result;
  }

  // -- filtering (foundation.ts:526-567) -------------------------------------

  bool _matches(String input, SemiTreeNodeData data) {
    final filter = widget.filterTreeNode;
    if (filter == null || filter == false) {
      return true;
    }
    final target = switch (widget.treeNodeFilterProp) {
      'label' =>
        data.label is String
            ? data.label! as String
            : (data.label?.toString() ?? ''),
      'value' => data.value?.toString() ?? '',
      'key' => data.key,
      'icon' => data.icon?.toString() ?? '',
      _ => '',
    };
    if (filter is bool Function(String, String, T)) {
      return filter(input, target, _typedNode(data));
    }
    if (filter is SemiTreeFilter) {
      return filter(input, target, data);
    }
    return target.toLowerCase().contains(input.toLowerCase());
  }

  void _applyFilter() {
    final renderable = _renderableKeys;
    final matched = [
      for (final entity in _entities.values)
        if ((renderable == null || renderable.contains(entity.key)) &&
            _matches(_inputValue, entity.data))
          entity.key,
    ];
    final expandedKeys = _findAncestorKeys(matched, self: false);
    final shown = <String>{
      ..._findDescendantKeys(matched, self: true),
      ...expandedKeys,
    };
    _filteredKeys = matched.toSet();
    _filteredExpanded = expandedKeys;
    _filteredShownKeys = shown;
    _motionKeys = <String>{};
    _motionType = '';
    _cachedFlatten = null;
    _flattenNodes = _flatten(
      expandedKeys,
      shown: widget.showFilteredOnly ? shown : null,
    );
  }

  void _handleSearch(String value) {
    setState(() {
      _inputValue = value;
      if (!_filterable) {
        return;
      }
      if (value.isEmpty) {
        // foundation.ts:537-542：清空搜索时把选中项祖先补进展开集（未受控）。
        if (!_expandControlled) {
          _expanded = {
            ..._expanded,
            ..._findAncestorKeys(_selectedKeys, self: true),
          };
        }
        _filteredKeys = <String>{};
        _filteredExpanded = <String>{};
        _filteredShownKeys = <String>{};
        _motionKeys = <String>{};
        _motionType = '';
        _cachedFlatten = null;
        _flattenNodes = _flatten(_expanded);
      } else {
        _applyFilter();
      }
    });
    widget.onSearch?.call(value, _filteredExpanded.toList());
  }

  // -- flatten (treeUtil.ts:51-99) -------------------------------------------

  List<_FlatNode> _flatten(Set<String> expandedKeys, {Set<String>? shown}) {
    final result = <_FlatNode>[];
    final renderable = _renderableKeys;
    void walk(List<_TreeEntity> list, List<bool> isEndPrefix) {
      for (var i = 0; i < list.length; i++) {
        final entity = list[i];
        final isEnd = [...isEndPrefix, i == list.length - 1];
        if (renderable != null && !renderable.contains(entity.key)) continue;
        final visible = shown == null || shown.contains(entity.key);
        if (visible) {
          result.add(_FlatNode(entity: entity, isEnd: isEnd));
        }
        if (expandedKeys.contains(entity.key) &&
            (shown == null || shown.contains(entity.key))) {
          walk(entity.children, isEnd);
        }
      }
    }

    walk(_roots, const <bool>[]);
    return result;
  }

  void _refreshFlatten() {
    _flattenNodes = _flatten(
      _visibleExpanded,
      shown: _showFilteredOnly ? _filteredShownKeys : null,
    );
  }

  // -- node props ------------------------------------------------------------

  _NodeProps _nodeProps(_TreeEntity entity) {
    final key = entity.key;
    final related = widget.checkRelation == SemiTreeCheckRelation.related;
    return _NodeProps(
      expanded: _visibleExpanded.contains(key),
      selected: _selectedKeys.contains(key),
      checked: related ? _checked.contains(key) : _realChecked.contains(key),
      halfChecked: related && _halfChecked.contains(key),
      loading: widget.loadingKeys.contains(key),
      filtered: _filteredKeys.contains(key),
    );
  }

  bool _isLeaf(_TreeEntity entity) {
    final data = entity.data;
    final hasChildren = data.children?.isNotEmpty == true;
    if (data.isLeaf == false) {
      return false;
    }
    return data.isLeaf == true || !hasChildren;
  }

  bool _isDisabled(_TreeEntity entity) =>
      widget.disabled || widget.disabledKeys.contains(entity.key);

  // -- interactions (foundation.ts:569-787) ---------------------------------

  void _handleTap(_TreeEntity entity) {
    if (_isDisabled(entity)) {
      return;
    }
    switch (_selectionMode) {
      case SemiTreeSelectionMode.single:
        _handleSingleSelect(entity);
      case SemiTreeSelectionMode.checkbox:
        _handleMultipleSelect(entity);
      case SemiTreeSelectionMode.multiple:
        _handleHighlightMultiSelect(entity);
    }
    if (widget.expandAction == SemiTreeExpandAction.click) {
      _toggleExpand(entity);
    }
  }

  /// 行高亮多选（本移植新增）：Ctrl/⌘ 切换、Shift 连选、普通点击单选。
  ///
  /// 区间顺序取**拍平后的可见行**（`_flattenNodes`），和虚拟列表渲染顺序一致。
  void _handleHighlightMultiSelect(_TreeEntity entity) {
    final key = entity.key;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isShiftPressed && _selectionAnchorKey != null) {
      final keys = <String>[for (final node in _flattenNodes) node.entity.key];
      final anchor = keys.indexOf(_selectionAnchorKey!);
      final index = keys.indexOf(key);
      if (anchor >= 0 && index >= 0) {
        final lo = anchor < index ? anchor : index;
        final hi = anchor < index ? index : anchor;
        _emitSelection(<String>{
          for (var i = lo; i <= hi; i++) keys[i],
        }, entity);
        return; // 锚点保持不变，再 Shift 点击继续以它为准
      }
    }
    if (keyboard.isControlPressed || keyboard.isMetaPressed) {
      final next = <String>{..._selectedKeys};
      if (!next.remove(key)) {
        next.add(key);
      }
      _selectionAnchorKey = key;
      _emitSelection(next, entity);
      return;
    }
    _selectionAnchorKey = key;
    _emitSelection(<String>{key}, entity);
  }

  /// 统一提交选中集合：受控时只回调，非受控时改内部状态。
  void _emitSelection(Set<String> keys, _TreeEntity entity) {
    final list = keys.toList();
    widget.onSelect?.call(
      entity.key,
      keys.contains(entity.key),
      _typedNode(entity.data),
    );
    if (!_selectionControlled) {
      setState(() => _selectedKeys = list);
    }
    widget.onSelectionChange?.call(keys);
  }

  void _handleSingleSelect(_TreeEntity entity) {
    final key = entity.key;
    final selected = _selectedKeys.contains(key);
    // foundation.ts:594 ★单选恒 notifySelect(key, true) quirk。
    widget.onSelect?.call(key, true, _typedNode(entity.data));
    if (selected) {
      return;
    }
    final next = <String>[key];
    widget.onChange?.call(
      widget.onChangeWithObject ? entity.data : _getValueOrKey(entity.data),
    );
    if (!_valueControlled && !_selectionControlled) {
      setState(() => _selectedKeys = next);
    }
    widget.onSelectionChange?.call(<String>{key});
  }

  void _handleMultipleSelect(_TreeEntity entity) {
    final key = entity.key;
    if (widget.checkRelation == SemiTreeCheckRelation.unRelated) {
      final next = <String>{..._realChecked};
      final String target;
      final bool targetStatus;
      if (next.contains(key)) {
        next.remove(key);
        targetStatus = false;
      } else {
        next.add(key);
        targetStatus = true;
      }
      target = key;
      widget.onSelect?.call(target, targetStatus, _typedNode(entity.data));
      _notifyMultipleValue(next);
      if (!_valueControlled && !_selectionControlled) {
        setState(() => _realChecked = next);
      }
      widget.onSelectionChange?.call(next);
      return;
    }
    final checked = _checked.contains(key);
    final targetStatus = !checked;
    final result = targetStatus
        ? _checkedForChecked(key)
        : _checkedForUnchecked(key);
    widget.onSelect?.call(key, targetStatus, _typedNode(entity.data));
    _notifyMultipleValue(result.$1);
    if (!_valueControlled && !_selectionControlled) {
      setState(() {
        _checked = result.$1;
        _halfChecked = result.$2;
      });
    }
    widget.onSelectionChange?.call(result.$1);
  }

  List<String> _motionKeysFor(String key, Set<String> expandedKeys) {
    final result = <String>[];
    void walk(_TreeEntity entity) {
      for (final child in entity.children) {
        result.add(child.key);
        if (expandedKeys.contains(child.key)) {
          walk(child);
        }
      }
    }

    final entity = _entities[key];
    if (entity != null) {
      walk(entity);
    }
    return result;
  }

  void _toggleExpand(_TreeEntity entity) {
    // 无子节点且未显式标记为非叶节点时，不响应展开。
    if (_isLeaf(entity)) {
      return;
    }
    final expandedKeys = <String>{..._visibleExpanded};
    final wasExpanded = expandedKeys.contains(entity.key);
    if (wasExpanded) {
      expandedKeys.remove(entity.key);
    } else {
      expandedKeys.add(entity.key);
    }
    final virtual = widget.virtualize != null;
    // foundation.ts:712-732：受控 expandedKeys 只回调不改态——运动状态也不动
    // （上游把 motionKeys/flatten 更新都放在 `!isExpandControlled` 分支里；
    // 否则受控点击会播「收起又弹回」的幽灵动画）。
    if (!_expandControlled) {
      if (widget.motion && !virtual) {
        _motionKeys = _motionKeysFor(entity.key, expandedKeys).toSet();
        _motionType = wasExpanded ? 'hide' : 'show';
        if (wasExpanded) {
          // 收起时缓存旧拍平列表——动画期继续渲染被移除的行（NodeList 口径）。
          _cachedFlatten = List<_FlatNode>.of(_flattenNodes);
        }
      } else {
        _motionKeys = <String>{};
        _motionType = '';
        _cachedFlatten = null;
      }
      setState(() {
        if (_searching) {
          _filteredExpanded = expandedKeys;
        } else {
          _expanded = expandedKeys;
        }
        _flattenNodes = _flatten(
          expandedKeys,
          shown: _showFilteredOnly ? _filteredShownKeys : null,
        );
      });
    }
    widget.onExpand?.call(
      Set<String>.of(expandedKeys),
      !wasExpanded,
      _typedNode(entity.data),
    );
  }

  void _handleCheck(_TreeEntity entity) {
    if (_isDisabled(entity)) {
      return;
    }
    _handleMultipleSelect(entity);
  }

  void _handleDoubleTap(_TreeEntity entity) {
    widget.onDoubleClick?.call(_typedNode(entity.data));
    if (widget.expandAction == SemiTreeExpandAction.doubleClick) {
      _toggleExpand(entity);
    }
  }

  // -- build -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_refreshPending) _refreshMutatedData();
    final t = SemiTreeTheme.resolve(context);
    final global = SemiTheme.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final searchNoRes = _searching && _filteredKeys.isEmpty;
    // index.tsx:855-856：无实体，或 showFilteredOnly 下搜索无结果 → 空态。
    final noData =
        _entities.isEmpty ||
        _flattenNodes.isEmpty ||
        (widget.showFilteredOnly && searchNoRes);

    final list = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: t.spacingTreeOptionListPaddingX,
      ),
      child: _withHorizontalScroll(
        context,
        (horizontal) => widget.virtualize != null
            ? _buildVirtualList(context, t, global, rtl, noData, horizontal)
            : _buildPlainList(context, t, global, rtl, noData, horizontal),
      ),
    );

    return Semantics(
      container: true,
      label: widget.semanticsLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_filterable && widget.showSearch) _buildSearch(t),
          Expanded(child: list),
        ],
      ),
    );
  }

  /// 按需给列表套一层原生横向滚动。`horizontalScroll == null` 时完全返回
  /// 现有列表（默认零改动）；否则用 [LayoutBuilder] 拿到视口宽后决定内容宽：
  /// 非虚拟化且未指定宽度 → `IntrinsicWidth` 自动撑开；其余 → 定宽
  /// `max(viewport, contentWidth ?? virtualize.width ?? viewport)`。
  Widget _withHorizontalScroll(
    BuildContext context,
    Widget Function(_TreeHorizontalLayout? horizontal) buildList,
  ) {
    final cfg = widget.horizontalScroll;
    if (cfg == null) return buildList(null);

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportWidth = constraints.maxWidth;
        final controller = _horizontalController!;
        final horizontal = _TreeHorizontalLayout(
          viewportWidth: viewportWidth,
          controller: controller,
          backgroundBorderRadius: cfg.backgroundBorderRadius,
        );
        final content = buildList(horizontal);

        final double? fixedWidth = cfg.contentWidth ?? widget.virtualize?.width;
        final Widget sized;
        if (fixedWidth != null) {
          sized = SizedBox(
            width: math.max(viewportWidth, fixedWidth),
            child: content,
          );
        } else if (widget.virtualize != null) {
          // 虚拟化必须有界宽；未给宽度时退化为视口宽（无横向溢出）。
          sized = SizedBox(width: viewportWidth, child: content);
        } else {
          sized = ConstrainedBox(
            constraints: BoxConstraints(minWidth: viewportWidth),
            child: IntrinsicWidth(child: content),
          );
        }

        return applySemiScrollWrap(
          widget.scrollWrap,
          SingleChildScrollView(
            key: SemiTree.horizontalScrollKey,
            scrollDirection: Axis.horizontal,
            controller: controller,
            child: sized,
          ),
          controller,
        );
      },
    );
  }

  Widget _buildSearch(SemiResolvedTreeThemeData t) {
    final strings = SemiLocalizations.of(context);
    final placeholder = widget.searchPlaceholder ?? strings.search;
    final Widget input =
        widget.searchRender?.call(
          SemiTreeSearchProps(
            placeholder: placeholder,
            value: _inputValue,
            onChange: _handleSearch,
            showClear: widget.showClear,
          ),
        ) ??
        SemiInput(
          key: SemiTree.searchInputKey,
          value: _inputValue,
          // index.tsx:633 `prefix: <IconSearch />`。
          prefix: const SemiIcon(SemiIcons.search, size: SemiIconSize.small),
          showClear: widget.showClear,
          placeholder: placeholder,
          semanticsLabel: strings.filterTree,
          onChanged: _handleSearch,
        );
    return Padding(
      // tree.scss:6-9 `&-search-wrapper` padding。
      padding: EdgeInsets.symmetric(
        horizontal: t.spacingTreeSearchWrapperPaddingX,
        vertical: t.spacingTreeSearchWrapperPaddingY,
      ),
      child: input,
    );
  }

  Widget _buildVirtualList(
    BuildContext context,
    SemiResolvedTreeThemeData t,
    SemiThemeData global,
    bool rtl,
    bool noData,
    _TreeHorizontalLayout? horizontal,
  ) {
    final virtualize = widget.virtualize!;
    final count = noData ? 1 : _rows.length;
    final list = applySemiScrollWrap(
      widget.scrollWrap,
      ListView.builder(
        key: SemiTree.listKey,
        controller: _listScrollController,
        padding: EdgeInsets.symmetric(
          vertical: t.spacingTreeOptionListPaddingY,
        ),
        // 空态不是普通行：`emptyContent` 可能是插图+文案（远高于行高），
        // 固定 itemExtent 会把它裁掉，所以空态时放开高度约束。
        itemExtent: noData ? null : virtualize.itemSize,
        itemCount: count,
        itemBuilder: (context, index) => noData
            ? _buildEmpty(t, global, rtl)
            : _buildRow(context, t, global, rtl, _rows[index], horizontal),
      ),
      _listScrollController,
    );
    if (virtualize.height != null) {
      return SizedBox(height: virtualize.height, child: list);
    }
    return list;
  }

  Widget _buildPlainList(
    BuildContext context,
    SemiResolvedTreeThemeData t,
    SemiThemeData global,
    bool rtl,
    bool noData,
    _TreeHorizontalLayout? horizontal,
  ) {
    // 收起动画期继续渲染缓存行（NodeList 口径）。
    final rows = _motionType == 'hide' && _cachedFlatten != null
        ? _cachedFlatten!
        : _rows;
    if (noData) {
      return Center(child: _buildEmpty(t, global, rtl));
    }
    final children = <Widget>[];
    var index = 0;
    while (index < rows.length) {
      final row = rows[index];
      if (_motionKeys.contains(row.entity.key)) {
        final group = <Widget>[];
        while (index < rows.length &&
            _motionKeys.contains(rows[index].entity.key)) {
          group.add(
            _buildRow(context, t, global, rtl, rows[index], horizontal),
          );
          index++;
        }
        children.add(
          _TreeMotionBlock(
            key: ValueKey('motion-${row.entity.key}'),
            expand: _motionType != 'hide',
            duration: _TreeMetrics.collapsibleDuration,
            onMotionEnd: () => setState(() {
              _motionKeys = <String>{};
              _motionType = '';
              _cachedFlatten = null;
            }),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: group,
            ),
          ),
        );
      } else {
        children.add(_buildRow(context, t, global, rtl, row, horizontal));
        index++;
      }
    }
    return applySemiScrollWrap(
      widget.scrollWrap,
      SingleChildScrollView(
        key: SemiTree.listKey,
        padding: EdgeInsets.symmetric(
          vertical: t.spacingTreeOptionListPaddingY,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
      null,
    );
  }

  List<_FlatNode> get _rows => _flattenNodes;

  Widget _buildEmpty(
    SemiResolvedTreeThemeData t,
    SemiThemeData global,
    bool rtl,
  ) {
    final emptyText = Text(
      SemiLocalizations.of(context).noData,
      style: TextStyle(
        fontSize: _TreeMetrics.fontSizeRegular,
        color: t.colorTreeOptionDisabledTextDefault,
      ),
    );
    final Widget content = switch (widget.emptyContent) {
      final Widget widget => widget,
      final Object value => Text(
        value.toString(),
        style: TextStyle(
          fontSize: _TreeMetrics.fontSizeRegular,
          color: t.colorTreeOptionDisabledTextDefault,
        ),
      ),
      null => emptyText,
    };
    return Padding(
      // 文字空态保持行内缩进；调用方给了自定义 `emptyContent`（比如整块的
      // 空态组件）时不再加横向内边距——否则它会比别的容器里的同一组件窄。
      padding: EdgeInsets.symmetric(
        vertical: t.spacingTreeOptionPaddingTop,
        horizontal: widget.emptyContent is Widget
            ? 0
            : t.spacingTreeOptionLevel1PaddingLeft,
      ),
      child: Center(key: SemiTree.emptyKey, child: content),
    );
  }

  Widget _buildRow(
    BuildContext context,
    SemiResolvedTreeThemeData t,
    SemiThemeData global,
    bool rtl,
    _FlatNode flat,
    _TreeHorizontalLayout? horizontal,
  ) {
    final entity = flat.entity;
    final props = _nodeProps(entity);
    final treeIconBuilder = widget.icon;
    final Widget Function(SemiTreeNodeData<dynamic>)? adaptedTreeIcon =
        treeIconBuilder is Function
        ? (data) =>
              Function.apply(treeIconBuilder, <Object?>[_typedNode(data)])
                  as Widget
        : null;
    return _TreeRow(
      key: ValueKey(entity.key),
      eventKey: entity.key,
      data: entity.data,
      t: t,
      global: global,
      level: entity.level,
      isEnd: flat.isEnd,
      props: props,
      isLeaf: _isLeaf(entity),
      disabled: _isDisabled(entity),
      rtl: rtl,
      showLine: widget.showLine,
      blockNode: widget.blockNode,
      multiple: widget.multiple,
      labelEllipsis: _labelEllipsis,
      directory: widget.directory,
      treeIcon: adaptedTreeIcon ?? widget.icon,
      expandIcon: widget.expandIcon,
      renderLabel: widget.renderLabel == null
          ? null
          : (label, data, word) =>
                widget.renderLabel!(label, _typedNode(data), word),
      renderLabelWithState: widget.renderLabelWithState == null
          ? null
          : (state, data) =>
                widget.renderLabelWithState!(state, _typedNode(data)),
      rowBorderRadius: widget.rowBorderRadius,
      expandIconSize: widget.expandIconSize,
      keyword: _inputValue,
      expandAction: widget.expandAction,
      hasDoubleClick: widget.onDoubleClick != null,
      horizontal: horizontal,
      onTap: () => _handleTap(entity),
      onDoubleTap: () => _handleDoubleTap(entity),
      onToggleExpand: () => _toggleExpand(entity),
      onCheck: () => _handleCheck(entity),
      onContextMenu: () => widget.onContextMenu?.call(_typedNode(entity.data)),
    );
  }
}

/// 展开/收起运动块（nodeList.tsx + nodeCollapsible.tsx：Collapsible 高度+
/// fade，`duration={200}` 硬编码）。
class _TreeMotionBlock extends StatefulWidget {
  const _TreeMotionBlock({
    super.key,
    required this.expand,
    required this.duration,
    required this.onMotionEnd,
    required this.child,
  });

  final bool expand;
  final Duration duration;
  final VoidCallback onMotionEnd;
  final Widget child;

  @override
  State<_TreeMotionBlock> createState() => _TreeMotionBlockState();
}

class _TreeMotionBlockState extends State<_TreeMotionBlock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: widget.expand ? 0 : 1,
  );

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed ||
          status == AnimationStatus.dismissed) {
        widget.onMotionEnd();
      }
    });
    if (widget.expand) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizeTransition(
      sizeFactor: _controller,
      alignment: Alignment.topCenter,
      child: FadeTransition(opacity: _controller, child: widget.child),
    );
  }
}

/// 水平滚动布局参数（视口宽 / 共享控制器 / 整行背景圆角）。
class _TreeHorizontalLayout {
  const _TreeHorizontalLayout({
    required this.viewportWidth,
    required this.controller,
    required this.backgroundBorderRadius,
  });

  final double viewportWidth;
  final ScrollController controller;
  final double? backgroundBorderRadius;
}

/// 行状态背景 painter（水平滚动专用）。
///
/// 不复用 `AnimatedContainer` 的整块圆角矩形，而是每帧按「背景矩形 ∩ 视口
/// 可见区间」重绘，并对交集端点重新圆角：
/// - 整行背景 `rect = [0, C]` → 交集恰为视口区间 → 等价于背景钉在视口上；
/// - 标题背景 `rect = label RenderBox` → 完全可见时保持原圆角，滚出视口时只
///   绘可见部分并重新圆角，避免被 offset 裁成直角。
///
/// `super(repaint: controller)` 让滚动只触发 repaint，不重建 widget。
/// 树行的状态背景（hover / 按下 / 选中）。
///
/// 公开是为了让外部（测试、以及把树行重绘到别处的调用方）能读到实际绘制的
/// 颜色；正常使用不需要实例化。
class SemiTreeRowBackgroundPainter extends CustomPainter {
  SemiTreeRowBackgroundPainter({
    required this.controller,
    required this.viewportWidth,
    required this.rowKey,
    required this.labelKey,
    required this.rowColor,
    required this.labelColor,
    required this.rowRadius,
    required this.labelRadius,
  }) : super(repaint: controller);

  /// 横向滚动控制器；`null` 表示不滚动（可见区 = 行宽）。
  final ScrollController? controller;

  /// 视口宽度；`null` 表示不滚动，取 `paint` 拿到的行宽。
  final double? viewportWidth;
  final GlobalKey rowKey;
  final GlobalKey labelKey;
  final Color rowColor;
  final Color labelColor;
  final double rowRadius;
  final double labelRadius;

  @override
  void paint(Canvas canvas, Size size) {
    // 内容宽 C = 行宽；可见区间按 axisDirection 换算到内容坐标。
    final scroll = controller;
    final vw = viewportWidth ?? size.width;
    double vStart = 0;
    if (scroll != null && scroll.hasClients) {
      final pos = scroll.position;
      vStart = pos.axisDirection == AxisDirection.left
          ? size.width - vw - pos.pixels
          : pos.pixels;
    }
    final vEnd = vStart + vw;

    _paintRect(
      canvas,
      Rect.fromLTWH(0, 0, size.width, size.height),
      rowColor,
      rowRadius,
      vStart,
      vEnd,
    );

    if (labelColor.a > 0) {
      final rowBox = rowKey.currentContext?.findRenderObject() as RenderBox?;
      final labelBox =
          labelKey.currentContext?.findRenderObject() as RenderBox?;
      if (rowBox != null &&
          labelBox != null &&
          rowBox.attached &&
          labelBox.attached) {
        final topLeft = labelBox.localToGlobal(Offset.zero, ancestor: rowBox);
        _paintRect(
          canvas,
          Rect.fromLTWH(
            topLeft.dx,
            topLeft.dy,
            labelBox.size.width,
            labelBox.size.height,
          ),
          labelColor,
          labelRadius,
          vStart,
          vEnd,
        );
      }
    }
  }

  void _paintRect(
    Canvas canvas,
    Rect rect,
    Color color,
    double radius,
    double vStart,
    double vEnd,
  ) {
    if (color.a == 0) return;
    final left = math.max(rect.left, vStart);
    final right = math.min(rect.right, vEnd);
    if (right <= left) return;
    final visible = Rect.fromLTRB(left, rect.top, right, rect.bottom);
    final r = math.min(radius, math.min(visible.width, visible.height) / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(visible, Radius.circular(r)),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(SemiTreeRowBackgroundPainter oldDelegate) {
    return oldDelegate.rowColor != rowColor ||
        oldDelegate.labelColor != labelColor ||
        oldDelegate.rowRadius != rowRadius ||
        oldDelegate.labelRadius != labelRadius ||
        oldDelegate.viewportWidth != viewportWidth ||
        oldDelegate.controller != controller;
  }
}

/// 单行（treeNode.tsx + indent.tsx）。
class _TreeRow extends StatefulWidget {
  const _TreeRow({
    super.key,
    required this.eventKey,
    required this.data,
    required this.t,
    required this.global,
    required this.level,
    required this.isEnd,
    required this.props,
    required this.isLeaf,
    required this.disabled,
    required this.rtl,
    required this.showLine,
    required this.blockNode,
    required this.multiple,
    required this.labelEllipsis,
    required this.directory,
    required this.treeIcon,
    required this.expandIcon,
    required this.renderLabel,
    required this.renderLabelWithState,
    required this.rowBorderRadius,
    required this.expandIconSize,
    required this.keyword,
    required this.expandAction,
    required this.hasDoubleClick,
    required this.horizontal,
    required this.onTap,
    required this.onDoubleTap,
    required this.onToggleExpand,
    required this.onCheck,
    required this.onContextMenu,
  });

  final String eventKey;
  final SemiTreeNodeData<dynamic> data;
  final SemiResolvedTreeThemeData t;
  final SemiThemeData global;
  final int level;
  final List<bool> isEnd;
  final _NodeProps props;
  final bool isLeaf;
  final bool disabled;
  final bool rtl;
  final bool showLine;
  final bool blockNode;
  final bool multiple;
  final bool labelEllipsis;
  final bool directory;
  final Object? treeIcon;
  final Object? expandIcon;
  final SemiTreeLabelBuilder? renderLabel;

  /// 带行状态的标题渲染器（本移植新增）。与 [renderLabel] 同时给时本项优先。
  final SemiTreeStatefulLabelBuilder? renderLabelWithState;
  final double? rowBorderRadius;
  final double? expandIconSize;
  final String keyword;
  final SemiTreeExpandAction expandAction;
  final bool hasDoubleClick;
  final _TreeHorizontalLayout? horizontal;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final VoidCallback onToggleExpand;
  final VoidCallback onCheck;
  final VoidCallback onContextMenu;

  @override
  State<_TreeRow> createState() => _TreeRowState();
}

class _TreeRowState extends State<_TreeRow> {
  bool _hover = false;
  bool _pressed = false;
  bool _arrowHover = false;
  bool _arrowPressed = false;

  /// 子槽（箭头/checkbox）抢占有指针 → 行点击不触发（上游 stopPropagation）。
  bool _childClaimed = false;
  bool _rowCandidate = false;
  Duration? _lastTapAt;
  Duration? _rowTapAt;
  Offset? _downPosition;

  /// 水平滚动背景 painter 需要行/标题的 RenderBox 矩形（标题可自定义 widget）。
  final GlobalKey _rowKey = GlobalKey();
  final GlobalKey _labelKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final props = widget.props;
    final rtl = widget.rtl;
    final disabled = widget.disabled;

    final Color rowBg;
    final Color labelBg;
    if (widget.blockNode) {
      // tree.scss:361-457 `-option-list-block`：整行 hover fill-0 / active fill-1 /
      // selected primary-light（selected 覆盖 hover/active）。
      labelBg = const Color(0x00000000);
      rowBg = props.selected
          ? t.colorTreeOptionBgActive
          : _pressed
          ? t.colorTreeOptionSelectedBgDefault
          : _hover
          ? t.colorTreeOptionBgHover
          : const Color(0x00000000);
    } else {
      // tree.scss:92-118：label-text / checkbox-addon 各自 hover fill-0 /
      // active fill-1 / selected primary-light（本移植只染标题文字区——见差异清单）。
      rowBg = const Color(0x00000000);
      labelBg = props.selected
          ? t.colorTreeOptionBgActive
          : _pressed
          ? t.colorTreeOptionSelectedBgDefault
          : _hover
          ? t.colorTreeOptionBgHover
          : const Color(0x00000000);
    }

    final textColor = disabled
        ? t.colorTreeOptionDisabledTextDefault
        : t.colorTreeOptionTextDefault;

    final labelParts = <Widget>[
      if (widget.multiple)
        Padding(
          padding: EdgeInsetsDirectional.only(
            end: t.spacingTreeLabelWithIconMarginRight,
          ),
          child: _buildCheckbox(t),
        ),
      if (_nodeIcon(t) != null)
        Padding(
          // tree.scss:70-76 `-label > .semi-icon` margin-right。
          padding: EdgeInsetsDirectional.only(
            end: t.spacingTreeLabelWithIconMarginRight,
          ),
          child: SemiIconTheme(
            data: SemiIconThemeData(color: t.colorTreeOptionIconDefault),
            child: _nodeIcon(t)!,
          ),
        ),
      Flexible(child: _buildLabelText(t, textColor, labelBg)),
    ];

    final rowContent = CustomPaint(
      // 缩进引导线 + switcher 折线画在整行盒上（tree.scss:238-314）：
      // 逐行 CustomPaint 避免 `Row(stretch)` 在无界高度（滚动视图）里失效。
      painter: _TreeRowLinePainter(
        level: widget.level,
        isEnd: widget.isEnd,
        unit: t.spacingTreeOptionLevelPaddingLeft,
        startInset: t.spacingTreeOptionLevel1PaddingLeft,
        lineWidth: t.widthTreeOptionLine,
        color: widget.global.colors.colorText3,
        rtl: rtl,
        showLine: widget.showLine,
        leaf: widget.isLeaf,
        lastLeaf: widget.isEnd.isNotEmpty && widget.isEnd.last,
      ),
      child: Padding(
        // tree.scss:31-36 li padding：上下 4 + level1 左 8（缩进由左侧空槽补位）。
        padding: EdgeInsets.only(
          top: t.spacingTreeOptionPaddingTop,
          bottom: t.spacingTreeOptionPaddingBottom,
          left: t.spacingTreeOptionLevel1PaddingLeft,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(width: t.spacingTreeOptionLevelPaddingLeft * widget.level),
            Padding(
              padding: EdgeInsetsDirectional.only(
                end: t.spacingTreeIconMarginRight,
              ),
              child: SizedBox(
                // tree.scss:43-51 / :270-279 expand/empty/switcher 槽 width 12；
                // 自定义了更大的箭头时槽宽跟着放，否则会被裁。
                width: math.max(
                  t.widthTreeEmptyIcon,
                  widget.expandIconSize ?? 0,
                ),
                child: Center(child: _buildArrow(t, rtl)),
              ),
            ),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Row(children: labelParts),
              ),
            ),
          ],
        ),
      ),
    );

    Widget body = MouseRegion(
      // tree.scss:56 `cursor: pointer`（★disabled 亦 pointer quirk 照抄）。
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          _rowTapAt = null;
          // 子槽 Listener 先于行 Listener 收到 down（命中链叶子先）——它把
          // `_childClaimed` 置 true 后，行不再把这次按下当作行点击。
          _rowCandidate = !_childClaimed;
          _childClaimed = false;
          _downPosition = _rowCandidate ? event.position : null;
          if (_rowCandidate && event.buttons & kSecondaryMouseButton != 0) {
            _rowCandidate = false;
            widget.onContextMenu();
            return;
          }
          if (_rowCandidate && event.buttons & kPrimaryButton != 0) {
            setState(() => _pressed = true);
          }
        },
        onPointerMove: (event) {
          // 拖动（横向/纵向滚动）超过阈值即取消这次行点击，避免松手误选。
          final down = _downPosition;
          if (_rowCandidate &&
              down != null &&
              (event.position - down).distance > kTouchSlop) {
            _rowCandidate = false;
            _downPosition = null;
            if (_pressed) {
              setState(() => _pressed = false);
            }
          }
        },
        onPointerUp: (event) {
          if (!_rowCandidate) {
            return;
          }
          _rowCandidate = false;
          _downPosition = null;
          setState(() => _pressed = false);
          if (event.buttons == 0) {
            _rowTapAt = event.timeStamp;
          }
        },
        onPointerCancel: (_) {
          _rowCandidate = false;
          _rowTapAt = null;
          _downPosition = null;
          setState(() => _pressed = false);
        },
        // 不管有没有横向滚动，背景都走同一条 CustomPaint 路径：
        // 不滚动时视口 = 行宽（等价于原来的整行圆角底色）。
        child: _buildRowBackground(
          t,
          widget.blockNode ? rowBg : const Color(0x00000000),
          labelBg,
          rowContent,
          horizontal: widget.horizontal,
        ),
      ),
    );
    body = SemiGestureDetector(
      // Listener 只记录指针状态；行赢得手势后才选中，避免外层也响应同一次点击。
      excludeFromSemantics: true,
      onTap: () {
        final timeStamp = _rowTapAt;
        _rowTapAt = null;
        if (timeStamp != null) {
          _handleRowTap(timeStamp);
        }
      },
      child: body,
    );
    body = Transform.scale(
      scaleX: t.transformScaleTreeOption.scaleX,
      scaleY: t.transformScaleTreeOption.scaleY,
      child: body,
    );
    return Semantics(selected: props.selected, enabled: !disabled, child: body);
  }

  /// 单击立即触发（上游 onClick 即时；仅双击动作存在时按 300ms 窗口识别双击）。
  void _handleRowTap(Duration timeStamp) {
    final doubleAction =
        widget.hasDoubleClick ||
        widget.expandAction == SemiTreeExpandAction.doubleClick;
    if (doubleAction && _lastTapAt != null) {
      final delta = timeStamp - _lastTapAt!;
      if (delta <= const Duration(milliseconds: 300)) {
        _lastTapAt = null;
        widget.onDoubleTap();
        return;
      }
    }
    _lastTapAt = timeStamp;
    widget.onTap();
  }

  void _claimChild() {
    _childClaimed = true;
  }

  /// 行状态背景：**统一**走 [SemiTreeRowBackgroundPainter]。
  ///
  /// 不滚动时视口 = 行宽（`viewportWidth: null`），画出来和以前的
  /// `AnimatedContainer` 一致；滚动时按「背景 ∩ 视口」重绘、重新圆角。
  /// 颜色过渡用 [TweenAnimationBuilder] 保留 transition 观感
  /// （`transform: scale(scale(1,1))` 是上游编译产物的无效 CSS bug，留档；
  /// `transitionDelayTreeOptionBg` 是 tree.scss:57 的 delay 槽，同样恒等 0ms）。
  Widget _buildRowBackground(
    SemiResolvedTreeThemeData t,
    Color rowBg,
    Color labelBg,
    Widget child, {
    required _TreeHorizontalLayout? horizontal,
  }) {
    return TweenAnimationBuilder<Color?>(
      duration: t.transitionDurationTreeOptionBg,
      curve: t.transitionFunctionTreeOptionBg,
      tween: ColorTween(end: rowBg),
      builder: (context, rowColor, _) => TweenAnimationBuilder<Color?>(
        duration: t.transitionDurationTreeOptionBg,
        curve: t.transitionFunctionTreeOptionBg,
        tween: ColorTween(end: labelBg),
        builder: (context, labelColor, _) => CustomPaint(
          key: _rowKey,
          painter: SemiTreeRowBackgroundPainter(
            controller: horizontal?.controller,
            viewportWidth: horizontal?.viewportWidth,
            rowKey: _rowKey,
            labelKey: _labelKey,
            rowColor: rowColor ?? rowBg,
            labelColor: labelColor ?? labelBg,
            rowRadius:
                horizontal?.backgroundBorderRadius ??
                widget.rowBorderRadius ??
                0,
            labelRadius: t.radiusTreeCheckboxAddon,
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _buildCheckbox(SemiResolvedTreeThemeData t) {
    final props = widget.props;
    Widget checkbox = SemiCheckbox(
      key: ValueKey('tree-checkbox-${widget.eventKey}'),
      checked: props.checked,
      indeterminate: props.halfChecked,
      disabled: widget.disabled,
      // treeNode.tsx:249-267：勾选走 onCheck（关联模式级联）。
      onChanged: (_) => widget.onCheck(),
    );
    if (widget.horizontal != null) {
      // SemiCheckbox 内部 LayoutBuilder 无法回答 intrinsics；用实际盒宽高
      // （checkbox theme width/heightCheckboxInner，默认 16×20）做 tight
      // 尺寸屏蔽，同时把勾选槽计入内容宽度。
      final checkboxTheme = SemiCheckboxTheme.resolve(context);
      checkbox = SizedBox(
        width: checkboxTheme.widthCheckboxInner,
        height: checkboxTheme.heightCheckboxInner,
        child: checkbox,
      );
    }
    return Listener(onPointerDown: (_) => _claimChild(), child: checkbox);
  }

  Widget _buildLabelText(
    SemiResolvedTreeThemeData t,
    Color textColor,
    Color labelBg,
  ) {
    final label = widget.data.label;
    final Widget content;
    if (widget.renderLabelWithState != null) {
      content = widget.renderLabelWithState!(
        SemiTreeRowState(
          key: widget.eventKey,
          level: widget.level,
          selected: widget.props.selected,
          expanded: widget.props.expanded,
          loading: widget.props.loading,
          leaf: widget.isLeaf,
          disabled: widget.disabled,
          hasChildren: !widget.isLeaf,
        ),
        widget.data,
      );
    } else if (widget.renderLabel != null) {
      content = widget.renderLabel!(label, widget.data, widget.keyword);
    } else if (label is Widget) {
      content = label;
    } else {
      final text = label?.toString() ?? '';
      if (widget.props.filtered &&
          widget.keyword.isNotEmpty &&
          widget.renderLabel == null) {
        // treeNode.tsx:318-335 + tree.scss:137-142 `-highlight`：bold +
        // primary 字色 + 背景继承（覆盖 Highlight 默认底色）。
        content = SemiHighlight(
          text,
          searchWords: [SemiHighlightWord<TextStyle>(widget.keyword)],
          highlightStyle: TextStyle(
            fontWeight: t.fontTreeOptionHightlightFontWeight,
            color: t.colorTreeOptionHightlightText,
            backgroundColor: const Color(0x00000000),
          ),
          maxLines: widget.labelEllipsis ? 1 : null,
          overflow: widget.labelEllipsis ? TextOverflow.ellipsis : null,
        );
      } else {
        content = Text(
          text,
          maxLines: widget.labelEllipsis ? 1 : null,
          overflow: widget.labelEllipsis ? TextOverflow.ellipsis : null,
        );
      }
    }
    return AnimatedContainer(
      key: _labelKey,
      // tree.scss:92-103 `-label-text` / `checkbox-addon`：圆角 checkbox addon
      // + hover fill-0 / active fill-1（block 模式被覆盖为透明）。
      // 底色**统一**由 `SemiTreeRowBackgroundPainter` 画（含 label 那块），
      // 这里保持透明，避免重复绘制。
      duration: t.transitionDurationTreeOptionBg,
      curve: t.transitionFunctionTreeOptionBg,
      decoration: BoxDecoration(
        color: const Color(0x00000000),
        borderRadius: BorderRadius.circular(t.radiusTreeCheckboxAddon),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(
          fontSize: _TreeMetrics.fontSizeRegular,
          color: textColor,
          // tree.scss:62 `word-break: break-word`（Text 默认换行）。
        ),
        child: content,
      ),
    );
  }

  Widget? _nodeIcon(SemiResolvedTreeThemeData t) {
    final data = widget.data;
    if (data.icon != null) {
      return data.icon;
    }
    final Object? treeIcon = widget.treeIcon;
    if (treeIcon is Widget) {
      return treeIcon;
    }
    if (treeIcon is SemiTreeIconBuilder) {
      return treeIcon(data);
    }
    if (widget.directory) {
      // treeNode.tsx:281-302 directory 兜底：file / folder / folder-open。
      if (widget.isLeaf) {
        return const SemiIcon(SemiIcons.file, size: SemiIconSize.normal);
      }
      return SemiIcon(
        widget.props.expanded ? SemiIcons.folderOpen : SemiIcons.folder,
        size: SemiIconSize.normal,
      );
    }
    return null;
  }

  Widget _buildArrow(SemiResolvedTreeThemeData t, bool rtl) {
    if (widget.props.loading) {
      // treeNode.tsx:205-208 `loading` → Spin（`-spin-icon` 12×12 + primary）。
      return SizedBox(
        width: t.widthTreeSpinIcon,
        height: t.widthTreeSpinIcon,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SemiSpinTheme(
            data: SemiSpinThemeData(color: t.colorTreeOptionLoadingIconDefault),
            child: const SemiSpin(size: SemiSpinSize.small),
          ),
        ),
      );
    }
    if (widget.isLeaf) {
      // treeNode.tsx:270-279 switcher 叶子折线由行级 painter 绘制
      // （`switcher-leaf-line`）；treeNode.tsx:244-246 非 showLine 时
      // `<span class="-empty-icon" />` 只占 12 宽。
      return SizedBox(width: t.widthTreeEmptyIcon);
    }
    final expandIcon = widget.expandIcon;
    if (expandIcon is Widget) {
      return Listener(
        onPointerDown: (_) => _claimChild(),
        child: SemiGestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onToggleExpand,
          child: expandIcon,
        ),
      );
    }
    if (expandIcon is SemiTreeExpandIconBuilder) {
      return Listener(
        onPointerDown: (_) => _claimChild(),
        child: expandIcon(widget.props.expanded, widget.onToggleExpand),
      );
    }
    // treeNode.tsx:231-238 默认 IconTreeTriangleDown size="small"，收起旋转
    //（tree.scss:131-135 `transform: rotate(270deg)`；rtl.scss:31-35 rotate(90deg)）。
    final rotate = widget.props.expanded ? 0.0 : (rtl ? 90.0 : 270.0);
    // tree.scss:388-398（block 列表）`.option-expand-icon:hover/:active` 图标色
    // icon-hover / icon-active（非 block 不消费两色——照 CSS 作用域）。
    final arrowColor = !widget.blockNode
        ? t.colorTreeOptionIconDefault
        : _arrowPressed
        ? t.colorTreeOptionIconActive
        : _arrowHover
        ? t.colorTreeOptionIconHover
        : t.colorTreeOptionIconDefault;
    return MouseRegion(
      onEnter: (_) => setState(() => _arrowHover = true),
      onExit: (_) => setState(() => _arrowHover = false),
      child: Listener(
        onPointerDown: (_) {
          // 箭头命中即抢行点击（上游 onClick stopPropagation）。
          _claimChild();
          setState(() => _arrowPressed = true);
        },
        onPointerUp: (_) => setState(() => _arrowPressed = false),
        onPointerCancel: (_) => setState(() => _arrowPressed = false),
        child: SemiGestureDetector(
          key: ValueKey('tree-expand-${widget.eventKey}'),
          behavior: HitTestBehavior.opaque,
          onTap: widget.onToggleExpand,
          child: SizedBox(
            // 同上：箭头放大时这里也要跟着放，否则会被 12px 卡住。
            width: math.max(t.widthTreeEmptyIcon, widget.expandIconSize ?? 0),
            child: Center(
              child: SemiIconTheme(
                data: SemiIconThemeData(color: arrowColor),
                child: SemiIcon(
                  SemiIcons.treeTriangleDown,
                  size: SemiIconSize.small,
                  customSize: widget.expandIconSize,
                  rotate: rotate,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 行级缩进引导线 + 叶子折线（indent.tsx + tree.scss:238-314）。
///
/// 每个祖先单元一条竖线（`isEnd` 单元不画），叶子在 switcher 槽画竖线 +
/// 横向枝线；枝线宽 `calc(($spacing-tree_option_level-paddingLeft / 2) * 0.8)`
/// （20/2*0.8 = 8）；竖线色 `var(--semi-color-text-3)`。
class _TreeRowLinePainter extends CustomPainter {
  _TreeRowLinePainter({
    required this.level,
    required this.isEnd,
    required this.unit,
    required this.startInset,
    required this.lineWidth,
    required this.color,
    required this.rtl,
    required this.showLine,
    required this.leaf,
    required this.lastLeaf,
  });

  final int level;
  final List<bool> isEnd;
  final double unit;
  final double startInset;
  final double lineWidth;
  final Color color;
  final bool rtl;
  final bool showLine;
  final bool leaf;
  final bool lastLeaf;

  static const double _iconWidth = 12; // $width-tree_emptyIcon
  static const double _branch = 8; // calc((20 / 2) * 0.8)

  @override
  void paint(Canvas canvas, Size size) {
    if (!showLine) {
      return;
    }
    final paint = Paint()
      ..color = color
      ..strokeWidth = lineWidth
      ..style = PaintingStyle.stroke;
    // 缩进单元线：单元 i 的 `inset-inline-start` = emptyIcon / 2。
    for (var i = 0; i < level; i++) {
      if (i < isEnd.length && isEnd[i]) {
        continue;
      }
      final offset = startInset + i * unit + _iconWidth / 2;
      final x = rtl ? size.width - offset : offset;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    if (!leaf) {
      return;
    }
    // switcher-leaf-line：switcher 槽中心竖线（末叶只到中线）+ 横向枝线。
    final offset = startInset + level * unit + _iconWidth / 2;
    final x = rtl ? size.width - offset : offset;
    final mid = size.height / 2;
    canvas.drawLine(
      Offset(x, 0),
      Offset(x, lastLeaf ? mid : size.height),
      paint,
    );
    canvas.drawLine(
      Offset(x, mid),
      Offset(rtl ? x - _branch : x + _branch, mid),
      paint,
    );
  }

  @override
  bool shouldRepaint(_TreeRowLinePainter oldDelegate) =>
      level != oldDelegate.level ||
      isEnd != oldDelegate.isEnd ||
      unit != oldDelegate.unit ||
      startInset != oldDelegate.startInset ||
      lineWidth != oldDelegate.lineWidth ||
      color != oldDelegate.color ||
      rtl != oldDelegate.rtl ||
      showLine != oldDelegate.showLine ||
      leaf != oldDelegate.leaf ||
      lastLeaf != oldDelegate.lastLeaf;
}

/// HARDCODES（另列）上游片段逐字留档（生成器 assertIn 锚点）。
abstract final class _TreeMetrics {
  /// tree.scss:61 `@include font-size-regular`（= 14——行字号）。
  static const double fontSizeRegular = 14;

  /// nodeList.tsx:50 `duration={200}`（NodeCollapsible 展开/收起时长）。
  static const Duration collapsibleDuration = Duration(milliseconds: 200);

  /// zh_CN.ts:125 `emptyText: '暂无数据'`。
  // ignore: unused_field
  static const String localeEmptyText = '暂无数据';

  /// zh_CN.ts:126 `searchPlaceholder: '搜索'`。
  // ignore: unused_field
  static const String localeSearchPlaceholder = '搜索';

  // HARDCODES anchors retained from upstream source:
  // aria-label='Filter Tree'; aria-multiselectable; role="treeitem".
  // constants.ts:6 `EXPAND_ACTION: [false, 'click', 'doubleClick']`。
  // constants.ts:7 `JSON_KEY_SPLIT: '_SEMI_TREE_SPLIT_'`（treeDataSimpleJson 未移植）。
  // index.tsx:861-862 `aria-multiselectable`；treeNode.tsx:456 `role="treeitem"`
  // （Flutter 以 Semantics 近似）。
  // treeNode.tsx:55 `debounce(this.onSelect, 500)`（双击模式选择防抖——本移植
  // 单击即选、双击补发 onDoubleClick/展开）。
  // foundation.ts:34 `DRAG_OFFSET = 0.45`（draggable 未移植）。
  // treeUtil.ts:62 `user-select: none`（Flutter 文本默认不可选）。
  // treeNode.tsx:86/:112 `isEnterPress`（li/checkbox 无 tabindex，Enter 实际不可达
  // ——note-only）。
  // index.tsx:34 `IconSearch` 前缀（SemiIcons.search）。
  // autoSizer.tsx:84 `auto-wrapper`（AutoSizer 未移植——virtualize.height 定高）。
  // tree.scss:258/:292 `var(--semi-color-text-3)` 引导线色（读 theme.colors.colorText3）。
}
