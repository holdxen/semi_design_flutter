// SemiTransfer — 穿梭框（Semi Design 组件移植）。
//
// 上游：packages/semi-foundation/transfer/{variables.scss, animation.scss,
// transfer.scss, rtl.scss, foundation.ts, transferUtils.ts, constants.ts}、
// packages/semi-ui/transfer/index.tsx、locale/source/zh_CN.ts:161-171。主题对账
// 50 = 47 FIELDS + 3 MOTION + 0 INTERNAL（tool/generate_transfer.py）——2 条死
// FIELDS（上游未消费）本文件不得出现其字段名（test_generate_transfer.py 断言）；
// 拖拽 FIELDS：`$spacing-transfer_right_item_drag_handler-marginRight` 已消费
//（handler 右外边距）、`$z-transfer_right_item_drag_item_move` 留档不消费（CSS
// z-order 无 Flutter 对应——克隆层为根 Stack 尾位子天然置顶）；3 条 MOTION 是
// 活字段（★与 timePicker 死 animation.scss 相反——transfer.scss:1
// `@import "./animation.scss"` + :81 消费，0ms/ease-in/0ms 视觉无动画）。
//
// HARDCODES（另列）上游片段以注释逐字留档在 `_TransferMetrics` / 调用点，
// 生成器 HARDCODES 锚点断言这些片段出现在本文件。
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/widgets.dart';

import '../localization/semi_localizations.dart';

import '../theme/semi_button_theme.dart';
import '../theme/semi_button_theme_data.dart';
import '../theme/semi_transfer_theme.dart';
import '../theme/semi_transfer_theme_data.dart';
import 'icon/semi_icon.dart';
import 'icon/semi_icons.dart';
import 'semi_button.dart';
import 'semi_checkbox.dart';
import 'semi_input.dart';
import 'semi_pagination.dart';
import 'semi_scroll_area.dart';
import 'semi_spin.dart';
import 'semi_tree.dart';

/// 穿梭框条目（上游 `DataItem`）。
///
/// ★key/value 双轨 quirk（transferUtils.ts:61-64 `_generateSelectedItems`）：
/// 内部选中集按 [key] 建 Map、按 `option.value === val` 匹配 [value]；对外
/// `onChanged` 的 values 走 [value] 轨（foundation.ts:246 `values.push(obj.value)`）。
/// ★缺 [value] 的条目匹配不到 `defaultValue`/`value`，且会以 `null` 条目出现在
/// `onChanged` 的 values 里（JS `undefined` → Dart `null`，照搬）。
class SemiTransferItem {
  const SemiTransferItem({
    required this.key,
    this.value,
    this.label,
    this.disabled = false,
    this.children,
    this.isLeaf,
    this.fullPath,
  });

  /// 唯一标识（String | int）。
  final Object key;

  /// 对外值轨（onChanged values / value/defaultValue 匹配）；★list 不回退 key
  ///（transferUtils.ts:61-64 只按 `option.value === val` 匹配，quirk 照搬）。
  final Object? value;

  /// String 或 Widget。
  final Object? label;

  final bool disabled;

  /// treeList 子节点。
  final List<SemiTransferItem>? children;

  /// treeList 叶子标记；未指定时按 children 推断。
  final bool? isLeaf;

  /// showPath 时传给 selected item render 的路径副本。
  final List<SemiTransferItem>? fullPath;
}

/// treeList 的树配置。
class SemiTransferTreeProps {
  const SemiTransferTreeProps({
    this.treeData,
    this.defaultExpandAll = true,
    this.expandedKeys,
    this.defaultExpandedKeys,
    this.autoExpandParent = false,
    this.checkRelation = SemiTreeCheckRelation.related,
    this.leafOnly = true,
    this.autoMergeValue = true,
    this.onChangeWithObject = false,
    this.filterTreeNode = true,
    this.showFilteredOnly = true,
    this.loadData,
    this.loadedKeys,
    this.onLoad,
    this.onExpand,
  });

  final List<SemiTransferItem>? treeData;
  final bool defaultExpandAll;
  final List<Object>? expandedKeys;
  final List<Object>? defaultExpandedKeys;
  final bool autoExpandParent;
  final SemiTreeCheckRelation checkRelation;
  final bool leafOnly;
  final bool autoMergeValue;
  final bool onChangeWithObject;
  final Object? filterTreeNode;
  final bool showFilteredOnly;
  final Future<void> Function(SemiTransferItem item)? loadData;
  final List<Object>? loadedKeys;
  final void Function(Set<Object> loadedKeys, SemiTransferItem item)? onLoad;
  final void Function(
    List<Object> expandedKeys,
    bool expanded,
    SemiTransferItem item,
  )?
  onExpand;
}

/// 左栏分页配置（上游 `PaginationProps`）。
///
/// 分页只作用于 [SemiTransferType.list] 和 [SemiTransferType.groupList] 的
/// 左栏；[SemiTransferType.treeList] 保持整棵树渲染。
class SemiTransferPaginationProps {
  const SemiTransferPaginationProps({
    this.currentPage,
    this.defaultCurrentPage,
    this.pageSize,
    this.onPageChange,
  });

  /// 当前页（受控）。
  final int? currentPage;

  /// 非受控初始页，缺省为 1。
  final int? defaultCurrentPage;

  /// 每页条数，缺省为 10。
  final int? pageSize;

  /// 页码变更回调。
  final ValueChanged<int>? onPageChange;
}

/// `groupList` 模式的分组（上游 `GroupItem`）。
class SemiTransferGroup {
  const SemiTransferGroup({this.title, this.children = const []});

  final String? title;
  final List<SemiTransferItem> children;
}

/// 面板形态：平铺列表 / 分组列表 / 树形列表。
enum SemiTransferType { list, groupList, treeList }

/// `onChanged(values, items)`：values 走 value 轨（缺 value 的条目出 `null`），
/// items 为选中条目（groupList 时无内部 `_parent` 字段——本移植模型天然不含）。
typedef SemiTransferChanged = void Function(
  List<Object?> values,
  List<SemiTransferItem> items,
);

/// 拖拽手柄包装（上游 `_sortable` 的 `sortableHandle`）：把 [child]（手柄图标）
/// 包上拖拽监听；拖拽克隆层里为恒等包装（DragOverlay 的
/// `sortableHandle: (WrapperComponent) => WrapperComponent`，_sortable/index.tsx:172）。
typedef SemiTransferSortableHandle = Widget Function(Widget child);

/// 拖拽排序回调（上游 `OnSortEnd = ({oldIndex, newIndex}) => void`，_sortable/
/// index.tsx:38-42）：两个索引都是**原序**下标。
typedef SemiTransferSortEnd = void Function(int oldIndex, int newIndex);

/// `renderSourceHeader` 入参（上游 `SourceHeaderProps` 的 list/groupList 子集；
/// `leafOnlyNum` 为 treeList 专用随 treeList 延期）。
class SemiTransferHeaderProps {
  const SemiTransferHeaderProps({
    required this.num,
    required this.showButton,
    required this.allChecked,
    required this.onAllClick,
    this.leafOnlyNum,
  });

  /// 「总个数：${total}」的 `showNumber`（搜索态 = 命中数，否则全量）。
  final int num;

  /// 全选按钮显隐（全部过滤项 disabled 时隐藏）。
  final bool showButton;

  /// 过滤结果中不存在未选非 disabled 项。
  final bool allChecked;

  /// treeList 叶节点计数。
  final int? leafOnlyNum;

  final VoidCallback onAllClick;
}

/// `renderSelectedHeader` 入参（上游 `SelectedHeaderProps`）。
class SemiTransferSelectedHeaderProps {
  const SemiTransferSelectedHeaderProps({
    required this.num,
    required this.showButton,
    required this.onClear,
  });

  final int num;

  /// 清空按钮显隐（有选中且含非 disabled 项）。
  final bool showButton;

  final VoidCallback onClear;
}

/// `renderSourcePanel` 入参（上游 `SourcePanelProps` 的 list/groupList 子集：
/// `propsDataSource`/`onSelect`（treeList）随 treeList 延期）。
class SemiTransferSourcePanelProps {
  const SemiTransferSourcePanelProps({
    required this.value,
    required this.loading,
    required this.noMatch,
    required this.filterData,
    required this.sourceData,
    required this.allChecked,
    required this.showNumber,
    required this.inputValue,
    required this.onSearch,
    required this.onAllClick,
    required this.onSelectOrRemove,
    required this.selectedItems,
    this.propsDataSource,
    this.onSelect,
  });

  /// 选中 values（value 轨）。
  final List<Object?> value;
  final bool loading;

  /// 搜索无命中（搜索态且 searchResult 为空）。
  final bool noMatch;

  /// 命中搜索的条目（非搜索态 = 全量）。
  final List<SemiTransferItem> filterData;

  /// 全量条目。
  final List<SemiTransferItem> sourceData;
  final bool allChecked;
  final int showNumber;
  final String inputValue;
  final ValueChanged<String> onSearch;
  final VoidCallback onAllClick;
  final ValueChanged<SemiTransferItem> onSelectOrRemove;

  /// 内部选中集（key → item，插入序 = 选中序）。
  final Map<Object, SemiTransferItem> selectedItems;

  /// treeList 的原始数据源。
  final List<Object>? propsDataSource;

  /// treeList 批量选择回调。
  final ValueChanged<List<Object>>? onSelect;
}

/// `renderSelectedPanel` 入参（上游 `SelectedPanelProps`）。
class SemiTransferSelectedPanelProps {
  const SemiTransferSelectedPanelProps({
    required this.length,
    required this.selectedData,
    required this.onClear,
    required this.onRemove,
    required this.onSortEnd,
  });

  final int length;
  final List<SemiTransferItem> selectedData;
  final VoidCallback onClear;
  final ValueChanged<SemiTransferItem> onRemove;

  /// 重排回调（上游 `onSortEnd`，index.tsx:828 `onSortEnd: props =>
  /// this.onSortEnd(props)`）：走 foundation.ts:256-266 `handleSortEnd` 的
  /// arrayMove + `_notifyChange` 恰一次。★此路径**无** `activeIndex !==
  /// overIndex` 门（门在 `_sortable.onDragEnd`）——自定义面板原位调用也照发；
  /// 越界 `oldIndex` no-op（上游 JS 会插 `undefined` 崩溃，加护栏）。
  final SemiTransferSortEnd onSortEnd;
}

/// Imperative handle（上游 ref 方法 `search`；semi_date_picker.dart:84-117
/// attach/detach 先例）——脱离后 no-op。
class SemiTransferController {
  _SemiTransferState? _state;

  /// 设置搜索词并重算过滤，★不触发 [SemiTransfer.onSearch]
  /// （index.tsx:375-379：手动调用第二个参数传 false 的 quirk 照搬）。
  void search(String value) {
    _state?._controllerSearch(value);
  }

  void _attach(_SemiTransferState state) {
    _state = state;
  }

  void _detach(_SemiTransferState state) {
    if (identical(_state, state)) _state = null;
  }
}

/// 穿梭框。
///
/// 值语义（foundation.ts / transferUtils.ts / index.tsx）：内部 `Map<key, item>`，
/// 对外 values = `[item.value...]`；★缺 value 的条目匹配不到 [defaultValue]、
/// `onChanged` 出 `null` 条目（照搬，docs 注明）；[defaultValue] 未匹配到的值静默
/// 忽略（transferUtils.ts:62 `if (index !== -1)` quirk）。★**勾选即穿梭**（无箭头
/// 钮）：左栏勾选进右栏、右栏 close/取消勾选出（foundation.ts:174-192）。★受控惯例
/// `value != null` 即受控（★上游 `'value' in props` 连 `undefined` 都算受控——差异
/// 注明）；点击只发事件不落状态，释放控制保留最后值。[defaultValue] 仅初值语义。
class SemiTransfer extends StatefulWidget {
  const SemiTransfer({
    super.key,
    this.dataSource = const [],
    this.type = SemiTransferType.list,
    this.value,
    this.defaultValue,
    this.filter = true,
    this.filterFn,
    this.onSearch,
    this.onSelect,
    this.onDeselect,
    this.onChanged,
    this.disabled = false,
    this.loading = false,
    this.draggable = false,
    this.emptyLeft,
    this.emptyRight,
    this.emptySearch,
    this.renderSourceItem,
    this.renderSelectedItem,
    this.renderSourceHeader,
    this.renderSelectedHeader,
    this.renderSourcePanel,
    this.renderSelectedPanel,
    this.controller,
    this.pagination,
    this.treeProps,
    this.showPath = false,
    this.scrollWrap,
  });

  /// Wraps the internal scrollable, e.g. in a [SemiScrollArea] so the
  /// scrollbar takes up layout space instead of overlaying the content.
  ///
  /// Null keeps the default overlay scrollbar. See [SemiScrollWrap].
  final SemiScrollWrap? scrollWrap;

  static const Key rootKey = Key('SemiTransfer.root');
  static const Key leftPanelKey = Key('SemiTransfer.leftPanel');
  static const Key rightPanelKey = Key('SemiTransfer.rightPanel');
  static const Key searchKey = Key('SemiTransfer.search');
  static const Key leftListKey = Key('SemiTransfer.leftList');
  static const Key leftPaginationKey = Key('SemiTransfer.leftPagination');
  static const Key rightListKey = Key('SemiTransfer.rightList');
  static const Key selectAllKey = Key('SemiTransfer.selectAll');
  static const Key clearKey = Key('SemiTransfer.clear');

  /// 条目行 key（左右栏同 key，不同 parent 不冲突）。
  static Key itemKey(Object key) => Key('SemiTransfer.item.$key');

  /// 右栏拖拽手柄 key（[draggable] 时每个选中条目一个，含自定义
  /// [renderSelectedItem] 里的 `sortableHandle` 包装）。
  static Key dragHandleKey(Object key) => Key('SemiTransfer.handle.$key');

  /// 拖拽克隆行 key（[draggable] 拖拽中跟随指针的行克隆，DragOverlay 语义）。
  static Key overlayItemKey(Object key) => Key('SemiTransfer.overlay.$key');

  /// [SemiTransferType.list] 时 `List<SemiTransferItem>`、
  /// [SemiTransferType.groupList] 时 `List<SemiTransferGroup>`。
  final List<Object> dataSource;
  final SemiTransferType type;

  /// 当前选中 values；非空即受控（★上游 `'value' in props` 连 undefined 都算
  /// 受控——差异注明）。
  final List<Object?>? value;

  /// 非受控初值（★仅初值语义——引用变化不重置已选值）。
  final List<Object?>? defaultValue;

  /// 显隐搜索框（★上游 `filter` union 拆分为 bool + [filterFn]，差异注明）。
  final bool filter;

  /// 自定义过滤谓词；缺省 `label 包含 input`（foundation.ts:100-102）。
  final bool Function(String input, SemiTransferItem item)? filterFn;

  /// 搜索输入回调（随输入触发；★`controller.search` 不触发——index.tsx:375-379）。
  final ValueChanged<String>? onSearch;

  /// 勾选/取消勾选单条目（含右栏 close）。
  final ValueChanged<SemiTransferItem>? onSelect;
  final ValueChanged<SemiTransferItem>? onDeselect;

  /// 变更回传（values 走 value 轨）。
  final SemiTransferChanged? onChanged;

  final bool disabled;
  final bool loading;

  /// 右栏拖拽排序（上游 `draggable`）：每行行首显示拖拽手柄（IconHandle），
  /// 手柄拖起重排选中序并在落点发一次 [onChanged]（foundation.ts:256-266
  /// `handleSortEnd`）。★上游 [disabled] **不**拦截拖拽（handleSortEnd 无
  /// disabled 门、手柄照显——差异清单 quirk 照搬）。
  final bool draggable;

  /// 空态文案（缺省 zh 硬编码）：左栏空 / 右栏空 / 搜索无结果。
  final Widget? emptyLeft;
  final Widget? emptyRight;
  final Widget? emptySearch;

  /// 左栏条目渲染槽（整行替换）。
  final Widget Function(
    BuildContext context,
    SemiTransferItem item,
    bool checked,
    VoidCallback onToggle,
  )?
  renderSourceItem;

  /// 右栏条目渲染槽（整行替换；上游 `renderSelectedItem(RenderSelectedItemProps)`）。
  /// 第 4 参 [SemiTransferSortableHandle] 对应上游 `sortableHandle`：[draggable]
  /// 时非空，把手柄 child 包上拖拽监听后放进自定义行（缺省行为 = 行首手柄）；
  /// 非 [draggable] 时为 null。
  final Widget Function(
    BuildContext context,
    SemiTransferItem item,
    VoidCallback onRemove,
    SemiTransferSortableHandle? sortableHandle,
  )?
  renderSelectedItem;

  final Widget Function(BuildContext context, SemiTransferHeaderProps)?
  renderSourceHeader;
  final Widget Function(BuildContext context, SemiTransferSelectedHeaderProps)?
  renderSelectedHeader;

  /// 整面板渲染槽（替换对应面板）。
  final Widget Function(BuildContext context, SemiTransferSourcePanelProps)?
  renderSourcePanel;
  final Widget Function(BuildContext context, SemiTransferSelectedPanelProps)?
  renderSelectedPanel;

  final SemiTransferController? controller;

  /// 左栏分页配置；treeList 不分页。
  final SemiTransferPaginationProps? pagination;

  /// treeList 配置。
  final SemiTransferTreeProps? treeProps;

  /// 是否在右侧显示树路径。
  final bool showPath;

  @override
  State<SemiTransfer> createState() => _SemiTransferState();
}

class _TransferTreeEntity {
  _TransferTreeEntity({
    required this.item,
    required this.parent,
    required this.path,
    required this.internalKey,
  });

  final SemiTransferItem item;
  final _TransferTreeEntity? parent;
  final List<SemiTransferItem> path;
  final String internalKey;
  final List<_TransferTreeEntity> children = <_TransferTreeEntity>[];
}

class _FlatEntry {
  const _FlatEntry(this.item, {this.groupTitle, this.grouped = false});

  final SemiTransferItem item;

  /// 分组标题（groupList；可为 null——上游空标题组也渲染标题行）。
  final String? groupTitle;
  final bool grouped;
}

class _SemiTransferState extends State<SemiTransfer> {
  late List<_FlatEntry> _entries;
  late Map<Object, SemiTransferItem> _selected;
  late List<SemiTransferItem> _treeItems;
  late Map<Object, _TransferTreeEntity> _treeEntities;
  late List<SemiTreeNodeData<SemiTreeNodeData>> _treeNodes;
  final SemiTreeController _treeController = SemiTreeController();
  Set<Object> _treeLoadedKeys = <Object>{};
  final Set<String> _treeLoadingKeys = <String>{};
  String _inputValue = '';
  Set<Object> _searchResult = <Object>{};
  int _leftCurrentPage = 1;
  late final TextEditingController _inputController = TextEditingController();

  // -- drag sort 状态（上游 _sortable Sortable 的 activeId / overId / overlay）--
  // 索引均为 `_selected` 原序下标（upstream items 数组序——拖拽过程不改 items）。
  final Map<Object, GlobalKey> _rowKeys = <Object, GlobalKey>{};
  final GlobalKey _stackKey = GlobalKey();
  int? _dragIndex;
  int _dropIndex = -1;
  Offset _grabDelta = Offset.zero;
  Offset? _overlayOffset;

  bool get _isControlled => widget.value != null;

  bool get _isTree => widget.type == SemiTransferType.treeList;

  bool get _hasPagination => !_isTree && widget.pagination != null;

  int get _pageSize {
    final value = widget.pagination?.pageSize;
    return value != null && value > 0
        ? value
        : _TransferMetrics.defaultPageSize;
  }

  int get _totalPages {
    if (!_hasPagination || _filterData.isEmpty) return 0;
    return (_filterData.length + _pageSize - 1) ~/ _pageSize;
  }

  int get _effectiveCurrentPage {
    if (!_hasPagination) return 1;
    final totalPages = _totalPages;
    if (totalPages == 0) return 1;
    return _leftCurrentPage < 1
        ? 1
        : _leftCurrentPage > totalPages
        ? totalPages
        : _leftCurrentPage;
  }

  List<SemiTransferItem> get _data =>
      _isTree ? _treeItems : [for (final entry in _entries) entry.item];

  bool get _inSearch => _inputValue.isNotEmpty;

  bool get _noMatch => _inSearch && _filterData.isEmpty;

  int get _showNumber => _inSearch ? _filterData.length : _entries.length;

  List<SemiTransferItem> get _filterData {
    if (!_inSearch) return _data;
    if (_isTree) {
      final visibleKeys = <Object>{
        for (final item in _treeItems)
          if (_matchesTransferFilter(item)) item.key,
      };
      return [
        for (final item in _treeItems)
          if (visibleKeys.contains(item.key)) item,
      ];
    }
    return [
      for (final e in _entries)
        if (_searchResult.contains(e.item.key)) e.item,
    ];
  }

  bool _matchesTransferFilter(SemiTransferItem item) {
    final filter = widget.filterFn;
    return filter != null
        ? filter(_inputValue, item)
        : item.label is String && (item.label! as String).contains(_inputValue);
  }

  @override
  void initState() {
    super.initState();
    _entries = _flatten();
    _treeLoadedKeys = widget.treeProps?.loadedKeys?.toSet() ?? <Object>{};
    _rebuildTree();
    _leftCurrentPage =
        widget.pagination?.currentPage ??
        widget.pagination?.defaultCurrentPage ??
        1;
    // 上游 constructor：`defaultValue` 建初始选中；gDSFP 在首帧前用 `value`
    // 覆盖（受控优先）。
    _selected = _generateSelectedItems(
      widget.value ?? widget.defaultValue ?? const [],
      _selectionData(),
    );
    widget.controller?._attach(this);
  }

  @override
  void didUpdateWidget(SemiTransfer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._detach(this);
      widget.controller?._attach(this);
    }
    final oldEntries = _entries;
    _entries = _flatten();
    final loadedKeys = widget.treeProps?.loadedKeys;
    if (loadedKeys != null) _treeLoadedKeys = loadedKeys.toSet();
    _rebuildTree();
    // 上游 getDerivedStateFromProps：受控（value 非空）时每次渲染重derive选中
    //（数据变化时未匹配项被静默丢弃）；非受控保留内部状态（defaultValue 引用
    // 变化不重置——SemiTransferItem 列表字面量 churn 回归）。
    if (widget.value != null) {
      _selected = _generateSelectedItems(widget.value!, _selectionData());
    }
    if (widget.pagination?.currentPage != null) {
      _leftCurrentPage = widget.pagination!.currentPage!;
    } else if (widget.pagination == null || oldWidget.pagination == null) {
      _leftCurrentPage = widget.pagination?.defaultCurrentPage ?? 1;
    }
    // ★数据变化且搜索词非空时重算搜索结果（gDSFP :310-319 quirk）。
    if (_inputValue.isNotEmpty && !_sameEntries(oldEntries, _entries)) {
      _searchResult = _filterKeys(_inputValue);
    }
  }

  @override
  void dispose() {
    widget.controller?._detach(this);
    _inputController.dispose();
    super.dispose();
  }

  List<_FlatEntry> _flatten() {
    if (_isTree) {
      return [
        for (final item in _flattenTreeItems(_treeSource())) _FlatEntry(item),
      ];
    }
    if (widget.type == SemiTransferType.groupList) {
      final entries = <_FlatEntry>[];
      for (final object in widget.dataSource) {
        final group = object as SemiTransferGroup;
        for (final item in group.children) {
          entries.add(_FlatEntry(item, groupTitle: group.title, grouped: true));
        }
      }
      return entries;
    }
    return [
      for (final object in widget.dataSource)
        _FlatEntry(object as SemiTransferItem),
    ];
  }

  List<SemiTransferItem> _treeSource() {
    final override = widget.treeProps?.treeData;
    if (override != null) return override;
    return [for (final object in widget.dataSource) object as SemiTransferItem];
  }

  List<SemiTransferItem> _flattenTreeItems(List<SemiTransferItem> roots) {
    final result = <SemiTransferItem>[];
    void walk(List<SemiTransferItem> nodes) {
      for (final node in nodes) {
        result.add(node);
        if (node.children != null) {
          walk(node.children!);
        }
      }
    }

    walk(roots);
    return result;
  }

  String _treeKey(Object key) => '${key.runtimeType}:$key';

  void _rebuildTree() {
    if (!_isTree) {
      _treeItems = const <SemiTransferItem>[];
      _treeEntities = <Object, _TransferTreeEntity>{};
      _treeNodes = const <SemiTreeNodeData<SemiTreeNodeData>>[];
      return;
    }
    final entities = <Object, _TransferTreeEntity>{};
    final nodes = <SemiTreeNodeData<SemiTreeNodeData>>[];
    void walk(
      List<SemiTransferItem> items,
      _TransferTreeEntity? parent,
      List<SemiTransferItem> parentPath,
      List<SemiTreeNodeData<SemiTreeNodeData>> output,
    ) {
      for (final item in items) {
        final path = [...parentPath, item];
        final entity = _TransferTreeEntity(
          item: item,
          parent: parent,
          path: path,
          internalKey: _treeKey(item.key),
        );
        entities[item.key] = entity;
        final children = <SemiTreeNodeData<SemiTreeNodeData>>[];
        if (item.children != null && item.children!.isNotEmpty) {
          walk(item.children!, entity, path, children);
        }
        entity.children.addAll([
          for (final child in item.children ?? const <SemiTransferItem>[])
            entities[child.key]!,
        ]);
        output.add(
          SemiTreeNodeData<SemiTreeNodeData>(
            key: entity.internalKey,
            label: item.label,
            value: item.value ?? entity.internalKey,
            isLeaf:
                item.isLeaf ??
                (widget.treeProps?.loadData != null &&
                        !_treeLoadedKeys.contains(item.key)
                    ? false
                    : null),
            children: children,
          ),
        );
      }
    }

    walk(_treeSource(), null, const <SemiTransferItem>[], nodes);
    _treeItems = _flattenTreeItems(_treeSource());
    _treeEntities = entities;
    _treeNodes = nodes;
  }

  void _handlePageChange(int page) {
    if (!_hasPagination) return;
    final totalPages = _totalPages;
    if (totalPages == 0) return;
    final nextPage = page.clamp(1, totalPages);
    if (widget.pagination?.currentPage == null) {
      setState(() => _leftCurrentPage = nextPage);
    }
    widget.pagination?.onPageChange?.call(nextPage);
  }

  List<_FlatEntry> _leftEntries() {
    final entries = <_FlatEntry>[
      for (final entry in _entries)
        if (!_inSearch || _searchResult.contains(entry.item.key)) entry,
    ];
    if (!_hasPagination || entries.isEmpty) return entries;
    final page = _effectiveCurrentPage;
    final start = (page - 1) * _pageSize;
    if (start >= entries.length) return const <_FlatEntry>[];
    final end = (start + _pageSize).clamp(start, entries.length);
    return entries.sublist(start, end);
  }

  SemiTransferItem? _treeItemFromNode(SemiTreeNodeData<SemiTreeNodeData> node) {
    final prefix = '${node.key.runtimeType}:';
    final raw = node.key.toString().startsWith(prefix)
        ? node.key.toString().substring(prefix.length)
        : node.key.toString();
    for (final item in _treeItems) {
      if (_treeKey(item.key) == node.key || item.key.toString() == raw) {
        return item;
      }
    }
    return null;
  }

  List<SemiTransferItem> _selectionData() {
    if (!_isTree || widget.treeProps?.treeData == null) return _data;
    final source = <Object, SemiTransferItem>{
      for (final item in _flattenTreeItems([
        for (final object in widget.dataSource) object as SemiTransferItem,
      ]))
        item.key: item,
    };
    for (final item in _treeItems) {
      source[item.key] = item;
    }
    return source.values.toList();
  }

  bool _sameEntries(List<_FlatEntry> a, List<_FlatEntry> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].item.key != b[i].item.key ||
          a[i].item.value != b[i].item.value ||
          a[i].item.label != b[i].item.label ||
          a[i].item.disabled != b[i].item.disabled ||
          a[i].groupTitle != b[i].groupTitle) {
        return false;
      }
    }
    return true;
  }

  /// transferUtils.ts:58-68 `_generateSelectedItems`：按 `option.value === val`
  /// 匹配、按 key 建 Map；★缺 value 的条目匹配不到（`o.value != null` 门），未匹配
  /// 的 val 静默忽略（`if (index !== -1)` quirk）。
  Map<Object, SemiTransferItem> _generateSelectedItems(
    List<Object?> values,
    List<SemiTransferItem> data,
  ) {
    final selected = <Object, SemiTransferItem>{};
    for (final val in values) {
      final index = data.indexWhere((o) => o.value != null && o.value == val);
      if (index != -1) {
        final option = data[index];
        selected[option.key] = option;
      }
    }
    return selected;
  }

  Set<Object> _filterKeys(String input) {
    final result = <Object>{};
    for (final entry in _entries) {
      final item = entry.item;
      final matched = widget.filterFn != null
          ? widget.filterFn!(input, item)
          : item.label is String && (item.label! as String).contains(input);
      if (matched) result.add(item.key);
    }
    return result;
  }

  // -- events ---------------------------------------------------------------

  void _handleInputChanged(String input) => _applySearch(input, notify: true);

  void _controllerSearch(String value) {
    _applySearch(value, notify: false);
    if (_isTree) {
      _treeController.search(value);
    }
  }

  void _applySearch(String input, {required bool notify}) {
    final result = _filterKeys(input);
    if (notify) widget.onSearch?.call(input);
    setState(() {
      _inputValue = input;
      _searchResult = result;
      // A controlled currentPage comes from the parent and must not be
      // overridden by a local search reset.
      if (_hasPagination && widget.pagination?.currentPage == null) {
        _leftCurrentPage = 1;
      }
      // 手动 search() 路径同步输入框文本；用户输入路径文本已一致。
      if (_inputController.text != input) {
        _inputController.text = input;
      }
    });
  }

  void _handleTreeChanged(Object? value) {
    if (widget.disabled || value is! List) return;
    final next = Map<Object, SemiTransferItem>.of(_selected);
    final visible = <Object, SemiTransferItem>{
      for (final item in _treeItems) item.key: item,
    };
    final keys = <Object>{};
    for (final raw in value) {
      if (raw is SemiTreeNodeData<SemiTreeNodeData>) {
        final item = _treeItemFromNode(raw);
        if (item != null) keys.add(item.key);
      } else {
        for (final item in _treeItems) {
          if (item.value == raw || item.key.toString() == raw.toString()) {
            keys.add(item.key);
            break;
          }
        }
      }
    }
    for (final item in visible.values) {
      if (keys.contains(item.key)) {
        if (!item.disabled) next[item.key] = item;
      } else if (!item.disabled) {
        next.remove(item.key);
      }
    }
    _commit(next);
  }

  void _handleTreeSelect(List<Object> keys) {
    _handleTreeChanged(keys);
  }

  Future<void> _loadTreeItem(SemiTransferItem item) async {
    final loadData = widget.treeProps?.loadData;
    if (loadData == null) return;
    final key = _treeKey(item.key);
    if (_treeLoadedKeys.contains(item.key) || _treeLoadingKeys.contains(key)) {
      return;
    }
    setState(() {
      _treeLoadingKeys.add(key);
    });
    try {
      await loadData(item);
      if (!mounted) return;
      final props = widget.treeProps;
      final loaded = <Object>{..._treeLoadedKeys, item.key};
      setState(() {
        if (props?.loadedKeys == null) _treeLoadedKeys = loaded;
        _rebuildTree();
      });
      props?.onLoad?.call(loaded, item);
    } finally {
      if (mounted) {
        setState(() {
          _treeLoadingKeys.remove(key);
        });
      }
    }
  }

  void _toggle(SemiTransferItem item) {
    if (widget.disabled || item.disabled) return;
    final next = Map<Object, SemiTransferItem>.of(_selected);
    if (next.containsKey(item.key)) {
      next.remove(item.key);
      widget.onDeselect?.call(item);
    } else {
      next[item.key] = item;
      widget.onSelect?.call(item);
    }
    _commit(next);
  }

  /// 全选/取消全选（foundation.ts:111-153 `handleAll`）：搜索态只作用过滤结果；
  /// disabled 项跳过保留；全部 disabled 时按钮不显示（filterDataAllDisabled）。
  void _handleAll(bool wantAllChecked) {
    if (widget.disabled) return;
    final operate = _filterData;
    final next = Map<Object, SemiTransferItem>.of(_selected);
    if (wantAllChecked) {
      for (final item in operate) {
        if (item.disabled) {
          // The disabled item, judge whether it is selected, if it is selected,
          // still need to add the selection（foundation.ts:136-141）。
          if (next.containsKey(item.key)) next[item.key] = item;
          continue;
        }
        next[item.key] = item;
      }
    } else {
      for (final item in operate) {
        // If the item is disabled, keep it（foundation.ts:127-130）。
        if (!item.disabled) next.remove(item.key);
      }
    }
    _commit(next);
  }

  /// 清空（foundation.ts:155-172 `handleClear`）：按当前 data 迭代，删所有
  /// **非 disabled** 且仍存在于 data 的选中项；data 中不存在的 stale 选中项
  /// 与 disabled 选中项保留。
  void _handleClear() {
    if (widget.disabled) return;
    final next = Map<Object, SemiTransferItem>.of(_selected);
    final removable = <Object>{
      for (final item in _data)
        if (!item.disabled) item.key,
    };
    next.removeWhere((key, _) => removable.contains(key));
    _commit(next);
  }

  void _commit(Map<Object, SemiTransferItem> next) {
    // ★受控（value != null）：点击只发事件不落状态（transfer.test.js:351-370）。
    if (!_isControlled) {
      setState(() => _selected = next);
    }
    _notifyChange(next);
  }

  void _notifyChange(Map<Object, SemiTransferItem> next) {
    // foundation.ts:237-249 `getValuesAndItemsFromMap`：values.push(obj.value)。
    widget.onChanged?.call([
      for (final item in next.values) item.value,
    ], next.values.toList());
  }

  // -- drag sort（upstream _sortable Sortable / foundation handleSortEnd）------

  /// 拖拽手柄包装（上游 `sortableHandle` 的 span+listeners，_sortable/index.tsx:204-221）：
  /// 只包指针监听——`cursor: move`/margin 在缺省手柄图标上（transfer.scss:181-183，
  /// 类在 IconHandle 上），自定义行自己决定手柄长相。
  SemiTransferSortableHandle _sortableHandle(SemiTransferItem item, int index) {
    return (child) => Listener(
      key: SemiTransfer.dragHandleKey(item.key),
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) => _startDrag(index, e.position),
      onPointerMove: (e) {
        if (e.down) _moveDrag(e.position);
      },
      onPointerUp: (_) => _endDrag(),
      onPointerCancel: (_) => _cancelDrag(),
      child: child,
    );
  }

  void _startDrag(int index, Offset globalPos) {
    // ★上游 handleSortEnd 无 disabled 门（foundation.ts:256）——disabled 仍可拖排。
    if (!widget.draggable) return;
    final keys = _selected.keys.toList();
    if (index < 0 || index >= keys.length) return;
    final box =
        _rowKeys[keys[index]]?.currentContext?.findRenderObject() as RenderBox?;
    _grabDelta = box != null && box.attached
        ? box.globalToLocal(globalPos)
        : Offset.zero;
    setState(() {
      _dragIndex = index;
      _dropIndex = index;
      _updateOverlay(globalPos);
    });
  }

  void _moveDrag(Offset globalPos) {
    if (_dragIndex == null) return;
    setState(() {
      _updateOverlay(globalPos);
      final keys = _selected.keys.toList();
      final dragKey = keys[_dragIndex!];
      final dragBox =
          _rowKeys[dragKey]?.currentContext?.findRenderObject() as RenderBox?;
      if (dragBox != null && dragBox.attached) {
        final dragRect = dragBox.localToGlobal(Offset.zero) & dragBox.size;
        // ★指针在拖拽源行（= 洞位）上：落点不变——原位拖拽不发 onChanged
        //（上游 over === active 语义），且实时重排下洞随指针不回跳振荡。
        if (dragRect.inflate(_TransferMetrics.dropSlop).contains(globalPos)) {
          return;
        }
      }
      // 落点按行矩形就近计算（tagInput 先例）；拖拽源行不参与候选。
      Object? bestKey;
      var bestDist = double.infinity;
      for (final entry in _rowKeys.entries) {
        if (entry.key == dragKey) continue;
        final box =
            entry.value.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || !box.attached) continue;
        final rect = box.localToGlobal(Offset.zero) & box.size;
        if (rect.inflate(_TransferMetrics.dropSlop).contains(globalPos)) {
          bestKey = entry.key;
          break;
        }
        final dist = (rect.center - globalPos).distance;
        if (dist < bestDist) {
          bestDist = dist;
          bestKey = entry.key;
        }
      }
      if (bestKey != null) {
        final to = keys.indexOf(bestKey);
        if (to >= 0) _dropIndex = to;
      }
    });
  }

  void _updateOverlay(Offset globalPos) {
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || !stackBox.attached) return;
    _overlayOffset = stackBox.globalToLocal(globalPos) - _grabDelta;
  }

  void _endDrag() {
    final from = _dragIndex;
    final to = _dropIndex;
    Map<Object, SemiTransferItem>? next;
    // ★上游 `_sortable.onDragEnd`（index.tsx:122-130）：仅 `activeIndex !==
    // overIndex` 时发 onSortEnd——落点恰一次 onChanged(reordered)，原位放下不发
    //（无 onSort、不涉 onSelect/onDeselect）。
    if (from != null && to >= 0 && to != from) {
      next = _reordered(from, to);
    }
    setState(() {
      _dragIndex = null;
      _dropIndex = -1;
      _overlayOffset = null;
    });
    if (next != null) _commit(next);
  }

  void _cancelDrag() {
    setState(() {
      _dragIndex = null;
      _dropIndex = -1;
      _overlayOffset = null;
    });
  }

  /// foundation.ts:256-266 `handleSortEnd`：arrayMove 重排选中 Map（保插入序）
  /// + `_notifyChange` 恰一次。供拖拽落点与 [SemiTransferSelectedPanelProps.
  /// onSortEnd] 共用（index.tsx:385-387 `onSortEnd → foundation.handleSortEnd`）。
  void _handleSortEnd(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _selected.length) return;
    _commit(_reordered(oldIndex, newIndex));
  }

  Map<Object, SemiTransferItem> _reordered(int from, int to) {
    final moved = _arrayMove(_selected.entries.toList(), from, to);
    return {for (final entry in moved) entry.key: entry.value};
  }

  /// 上游 utils/arrayMove（@dnd-kit/utilities）：从 `from` 摘出、插入到**缩短后**
  /// 数组的 `to` 位（tagInput 先例 semi_tag_input.dart:688-693 同款）。
  static List<T> _arrayMove<T>(List<T> array, int from, int to) {
    final copy = [...array];
    final insertAt = to < 0 ? copy.length + to : to;
    copy.insert(insertAt.clamp(0, copy.length), copy.removeAt(from));
    return copy;
  }

  // -- build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final t = SemiTransferTheme.resolve(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final customPanels =
        widget.renderSourcePanel != null && widget.renderSelectedPanel != null;
    Widget body = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // `$width-transfer_left: 50%` / `$width-transfer_right: 50%` →
        // `Expanded(flex: 1)` 语义（50/50 等比）。
        Expanded(flex: t.widthTransferLeft.round(), child: _buildLeft(t, rtl)),
        Expanded(flex: t.widthTransferRight.round(), child: _buildRight(t)),
      ],
    );
    body = DecoratedBox(
      // `&-custom-panel`（transfer.scss:41-45）双自定义面板时 `border: none`、
      // `min-width: inherit; height: inherit`——去掉 402/400 约束与描边。
      decoration: BoxDecoration(
        color: t.colorTransferBg,
        border: customPanels
            ? null
            : Border.all(
                width: t.widthTransferBorder,
                color: t.colorTransferBorder,
              ),
        borderRadius: BorderRadius.circular(t.radiusTransfer),
      ),
      child: body,
    );
    body = ConstrainedBox(
      constraints: customPanels
          ? const BoxConstraints()
          : BoxConstraints(
              minWidth: t.widthTransferMinWidth,
              minHeight: t.heightTransfer,
              maxHeight: t.heightTransfer,
            ),
      child: body,
    );
    final stackChildren = <Widget>[
      body,
      if (_dragIndex != null && _overlayOffset != null)
        // `-right-item-drag-item-move`（transfer.scss:186-188）——`z-index:
        // $z-transfer_right_item_drag_item_move` 的 CSS z-order 无 Flutter 对应：
        // 克隆层为根 Stack 尾位子（天然置顶），字段留档不消费（tagInput 先例）。
        // DragOverlay 语义 = 1:1 跟随指针的行克隆（_sortable/index.tsx:160-178）。
        Positioned(
          left: _overlayOffset!.dx,
          top: _overlayOffset!.dy,
          child: IgnorePointer(child: _buildDragOverlay(t)),
        ),
    ];
    return KeyedSubtree(
      key: SemiTransfer.rootKey,
      child: Semantics(
        container: true,
        enabled: !widget.disabled,
        child: Stack(key: _stackKey, children: stackChildren),
      ),
    );
  }

  // -- left panel -----------------------------------------------------------

  Widget _buildLeft(SemiResolvedTransferThemeData t, bool rtl) {
    final strings = SemiLocalizations.of(context);
    if (widget.renderSourcePanel != null) {
      return KeyedSubtree(
        key: SemiTransfer.leftPanelKey,
        child: widget.renderSourcePanel!(context, _sourcePanelProps()),
      );
    }
    final filterData = _filterData;
    // index.tsx:490-513：过滤结果是否全部 disabled + 是否存在未选非 disabled 项。
    var filterDataAllDisabled = true;
    var leftContainsNotInSelected = false;
    for (final item in filterData) {
      if (item.disabled) continue;
      filterDataAllDisabled = false;
      if (!_selected.containsKey(item.key)) {
        leftContainsNotInSelected = true;
        break;
      }
    }
    final children = <Widget>[if (widget.filter) _buildFilter(t)];
    if (widget.loading) {
      // `>.#{$prefix}-spin {` 覆写（transfer.scss:134-137 `width: 100%;
      // flex-grow: 1`）——loading 时 Spin 覆盖左栏内容（index.tsx:538-541）。
      children.add(const Expanded(child: SemiSpin()));
    } else if (_noMatch) {
      children.add(
        _buildEmpty(
          t,
          height: t.heightTransferLeftEmpty,
          child:
              widget.emptySearch ??
              _defaultEmptyText(t, strings.transferNoSearchResult),
        ),
      );
    } else if (_entries.isEmpty) {
      children.add(
        _buildEmpty(
          t,
          height: t.heightTransferLeftEmpty,
          child: widget.emptyLeft ?? _defaultEmptyText(t, strings.noData),
        ),
      );
    } else if (_isTree) {
      children
        ..add(
          _buildHeader(
            t,
            totalText: strings.transferTotal(_showNumber),
            buttonLabel: strings.transferClearSelectAll,
            showButton: false,
            onAllClick: () {},
            allChecked: false,
          ),
        )
        ..add(Expanded(child: _buildTreeList()));
    } else {
      children
        ..add(
          _buildHeader(
            t,
            totalText: strings.transferTotal(_showNumber),
            buttonLabel: leftContainsNotInSelected
                ? strings.transferSelectAll
                : strings.transferClearSelectAll,
            showButton: !filterDataAllDisabled,
            onAllClick: () => _handleAll(leftContainsNotInSelected),
            allChecked: !leftContainsNotInSelected,
          ),
        )
        ..add(Expanded(child: _buildLeftList(t)))
        ..add(_buildPagination());
    }
    final divider = BorderSide(
      width: t.widthTransferLeftBorder,
      color: t.colorTransferBorder,
    );
    final panel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    // 中缝：`$width-transfer_left-border` × `$color-transfer-border` 右边框
    //（RTL 翻到左边，rtl.scss:21-24；semi_time_picker.dart:903-915 翻边先例）。
    return KeyedSubtree(
      key: SemiTransfer.leftPanelKey,
      child: Container(
        decoration: BoxDecoration(
          border: rtl ? Border(left: divider) : Border(right: divider),
        ),
        child: panel,
      ),
    );
  }

  Widget _buildTreeList() {
    final props = widget.treeProps ?? const SemiTransferTreeProps();
    final selectedValues = <Object?>[
      for (final item in _selected.values) item.value ?? item.key,
    ];
    return KeyedSubtree(
      key: SemiTransfer.leftListKey,
      child: SemiTree<SemiTreeNodeData<SemiTreeNodeData>>(
        treeData: _treeNodes,
        value: selectedValues,
        multiple: true,
        checkRelation: props.checkRelation,
        leafOnly: props.leafOnly,
        autoMergeValue: props.autoMergeValue,
        onChangeWithObject: props.onChangeWithObject,
        disabled: widget.disabled,
        disabledKeys: {
          for (final entity in _treeEntities.values)
            if (entity.item.disabled) entity.internalKey,
        },
        defaultExpandAll: true,
        expandedKeys: props.expandedKeys?.map(_treeKey).toList(),
        defaultExpandedKeys: props.defaultExpandedKeys?.map(_treeKey).toList(),
        autoExpandParent: props.autoExpandParent,
        filterTreeNode: props.filterTreeNode,
        showFilteredOnly: props.showFilteredOnly,
        showSearch: false,
        controller: _treeController,
        loadingKeys: Set<String>.unmodifiable(_treeLoadingKeys),
        onChange: _handleTreeChanged,
        onExpand: props.onExpand == null && props.loadData == null
            ? null
            : (keys, expanded, node) {
                final item = _treeItemFromNode(node);
                if (item != null) {
                  props.onExpand?.call(
                    [
                      for (final key in keys)
                        for (final candidate in _treeItems)
                          if (_treeKey(candidate.key) == key) candidate.key,
                    ],
                    expanded,
                    item,
                  );
                  if (expanded &&
                      props.loadData != null &&
                      item.isLeaf != true) {
                    _loadTreeItem(item);
                  }
                }
              },
      ),
    );
  }

  Widget _buildFilter(SemiResolvedTransferThemeData t) {
    final strings = SemiLocalizations.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(
        top: t.spacingTransferFilterMarginTop,
        end: t.spacingTransferFilterMarginRight,
        bottom: t.spacingTransferFilterMarginBottom,
        start: t.spacingTransferFilterMarginLeft,
      ),
      child: KeyedSubtree(
        key: SemiTransfer.searchKey,
        child: SemiInput(
          controller: _inputController,
          size: SemiInputSize.small,
          disabled: widget.disabled,
          placeholder: strings.search,
          prefix: const SemiIcon(SemiIcons.search, excludeFromSemantics: true),
          showClear: true,
          onChanged: widget.disabled
              ? null
              : _isTree
              ? (value) {
                  if (value.isNotEmpty) {
                    _treeController.search(value);
                  } else {
                    _treeController.search('');
                  }
                  _handleInputChanged(value);
                }
              : _handleInputChanged,
          onEnterPress: widget.disabled
              ? null
              : () => _handleInputChanged(_inputController.text),
        ),
      ),
    );
  }

  Widget _buildHeader(
    SemiResolvedTransferThemeData t, {
    required String totalText,
    required String buttonLabel,
    required bool showButton,
    required VoidCallback onAllClick,
    required bool allChecked,
    bool right = false,
    VoidCallback? onClear,
  }) {
    if (!right && widget.renderSourceHeader != null) {
      return widget.renderSourceHeader!(
        context,
        SemiTransferHeaderProps(
          num: _showNumber,
          showButton: showButton,
          allChecked: allChecked,
          onAllClick: onAllClick,
          leafOnlyNum: _isTree ? _treeItems.where(_isLeafItem).length : null,
        ),
      );
    }
    if (right && widget.renderSelectedHeader != null) {
      return widget.renderSelectedHeader!(
        context,
        SemiTransferSelectedHeaderProps(
          num: _selected.length,
          showButton: showButton,
          onClear: onClear ?? onAllClick,
        ),
      );
    }
    // index.tsx:506/834 replace 模式：`totalToken.replace('${total}',
    // `${showNumber}`)` / `selectedToken.replace('${total}',
    // `${selectedData.length}`)`。
    final Widget? button = !showButton
        ? null
        : Padding(
            padding: EdgeInsetsDirectional.only(
              // `$spacing-transfer_header_all-marginLeft`（RTL 翻 margin-right，
              // rtl.scss:8-13）。
              start: t.spacingTransferHeaderAllMarginLeft,
            ),
            child: SemiButtonTheme(
              // `&-header-all { font-weight: $font-transfer_header_all-fontWeight }`
              //（transfer.scss:58-61）——经按钮主题槽覆盖按钮字重（值 600）。
              data: SemiButtonThemeData(
                fontButtonSmallFontWeight: _fontWeightOf(
                  t.fontTransferHeaderAllFontWeight,
                ),
              ),
              child: SemiButton(
                buttonLabel,
                key: right ? SemiTransfer.clearKey : SemiTransfer.selectAllKey,
                type: SemiButtonType.tertiary,
                variant: SemiButtonVariant.borderless,
                size: SemiButtonSize.small,
                onPressed: widget.disabled ? null : onAllClick,
              ),
            ),
          );
    return Container(
      height: right ? t.heightTransferRightHeader : t.heightTransferHeader,
      margin: EdgeInsetsDirectional.only(
        top: right
            ? t.spacingTransferRightHeaderMarginTop
            : t.spacingTransferHeaderMarginTop,
        end: t.spacingTransferHeaderMarginRight,
        bottom: right
            ? t.spacingTransferRightHeaderMarginBottom
            : t.spacingTransferHeaderMarginBottom,
        start: t.spacingTransferHeaderMarginLeft,
      ),
      // `@include ver-center`（transfer.scss:49）。
      child: Row(
        children: [
          Text(
            totalText,
            style: TextStyle(
              // `@include font-size-small` → `$font-size-small: 12px`。
              fontSize: _TransferMetrics.fontSizeSmall,
              color: widget.disabled
                  ? t.colorTransferDisabledText
                  : t.colorTransferHeaderText,
            ),
          ),
          ?button,
        ],
      ),
    );
  }

  Widget _buildLeftList(SemiResolvedTransferThemeData t) {
    // 分组标题行：组内首条可见条目前插入（index.tsx:647-667 renderLeftList）。
    final rows = <Widget>[];
    final seenGroups = <String?>{};
    for (final entry in _leftEntries()) {
      if (entry.grouped && seenGroups.add(entry.groupTitle)) {
        rows.add(_buildGroupTitle(t, entry.groupTitle));
      }
      rows.add(_buildSourceRow(t, entry.item));
    }
    return applySemiScrollWrap(
      widget.scrollWrap,
      ListView.builder(
        key: SemiTransfer.leftListKey,
        padding: EdgeInsets.zero,
        itemCount: rows.length,
        itemBuilder: (context, index) => rows[index],
      ),
      null,
    );
  }

  Widget _buildPagination() {
    if (!_hasPagination || _totalPages < 2) return const SizedBox.shrink();
    return KeyedSubtree(
      key: SemiTransfer.leftPaginationKey,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SemiPagination(
            total: _filterData.length,
            currentPage: _effectiveCurrentPage,
            pageSize: _pageSize,
            hideOnSinglePage: true,
            disabled: widget.disabled,
            onPageChange: _handlePageChange,
          ),
        ),
      ),
    );
  }

  Widget _buildGroupTitle(SemiResolvedTransferThemeData t, String? title) {
    return Container(
      height: t.heightTransferGroupTitle,
      padding: EdgeInsetsDirectional.only(
        // `$spacing-transfer_group_title-paddingLeft`（RTL 翻 padding-right，
        // rtl.scss:26-29）。
        start: t.spacingTransferGroupTitlePaddingLeft,
      ),
      // `@include ver-center`（transfer.scss:223）。
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        title ?? '',
        style: TextStyle(
          // `@include font-size-small` → `$font-size-small: 12px`。
          fontSize: _TransferMetrics.fontSizeSmall,
          color: t.colorTransferGroupTitleText,
        ),
      ),
    );
  }

  Widget _buildSourceRow(
    SemiResolvedTransferThemeData t,
    SemiTransferItem item,
  ) {
    final checked = _selected.containsKey(item.key);
    if (widget.renderSourceItem != null) {
      return KeyedSubtree(
        key: SemiTransfer.itemKey(item.key),
        child: widget.renderSourceItem!(
          context,
          item,
          checked,
          () => _toggle(item),
        ),
      );
    }
    return _TransferSourceRow(
      key: SemiTransfer.itemKey(item.key),
      item: item,
      checked: checked,
      disabled: widget.disabled || item.disabled,
      theme: t,
      onToggle: () => _toggle(item),
    );
  }

  // -- right panel ----------------------------------------------------------

  Widget _buildRight(SemiResolvedTransferThemeData t) {
    final strings = SemiLocalizations.of(context);
    if (widget.renderSelectedPanel != null) {
      return KeyedSubtree(
        key: SemiTransfer.rightPanelKey,
        child: widget.renderSelectedPanel!(context, _selectedPanelProps()),
      );
    }
    final selectedData = _selected.values.toList();
    final displayData = [
      for (final item in selectedData) _withPathLabel(_withFullPath(item)),
    ];
    final order = _displayOrder(selectedData.length);
    final hasValidSelected = selectedData.any((item) => !item.disabled);
    final header = _buildHeader(
      t,
      right: true,
      totalText: strings.transferSelected(selectedData.length),
      buttonLabel: strings.clear,
      showButton: selectedData.isNotEmpty && hasValidSelected,
      onAllClick: _handleClear,
      allChecked: false,
      onClear: _handleClear,
    );
    final children = <Widget>[header];
    if (selectedData.isNotEmpty) {
      children.add(Expanded(child: _buildRightList(t, displayData, order)));
    }
    return KeyedSubtree(
      key: SemiTransfer.rightPanelKey,
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
          if (selectedData.isEmpty)
            _buildRightEmpty(
              t,
              widget.emptyRight ??
                  _defaultEmptyText(t, strings.transferEmptyRight),
            ),
        ],
      ),
    );
  }

  bool _isLeafItem(SemiTransferItem item) =>
      item.isLeaf == true || (item.children?.isEmpty ?? true);

  String _pathLabel(SemiTransferItem item) {
    final path = _treeEntities[item.key]?.path ?? [item];
    return path.map((part) => part.label?.toString() ?? '').join(' > ');
  }

  SemiTransferItem _withFullPath(SemiTransferItem item) {
    if (!_isTree || !widget.showPath) return item;
    final path = _treeEntities[item.key]?.path ?? [item];
    return SemiTransferItem(
      key: item.key,
      value: item.value,
      label: item.label,
      disabled: item.disabled,
      children: item.children,
      isLeaf: item.isLeaf,
      fullPath: List<SemiTransferItem>.unmodifiable(path),
    );
  }

  SemiTransferItem _withPathLabel(SemiTransferItem item) {
    if (!_isTree || !widget.showPath) return item;
    return SemiTransferItem(
      key: item.key,
      value: item.value,
      label: _pathLabel(item),
      disabled: item.disabled,
      children: item.children,
      isLeaf: item.isLeaf,
      fullPath: item.fullPath,
    );
  }

  /// 拖拽中的显示序 = `arrayMove` 后的原序下标（拖拽源行落洞位、`opacity: 0`
  /// 占位）——上游 active 原位隐形 + dnd-kit transform 平移其余行的视觉等价
  ///（洞随指针，_sortable/index.tsx:231-240 `wrapperStyle`）。
  List<int> _displayOrder(int length) {
    final from = _dragIndex;
    final to = _dropIndex;
    if (from == null || to < 0 || from == to) {
      return [for (var i = 0; i < length; i++) i];
    }
    return _arrayMove([for (var i = 0; i < length; i++) i], from, to);
  }

  Widget _buildRightList(
    SemiResolvedTransferThemeData t,
    List<SemiTransferItem> selectedData,
    List<int> order,
  ) {
    return applySemiScrollWrap(
      widget.scrollWrap,
      ListView.builder(
        key: SemiTransfer.rightListKey,
        padding: EdgeInsets.zero,
        itemCount: order.length,
        // 拖拽实时重排寻位（scroll_delegate.dart `findChildIndexCallback` 契约）：
        // GlobalKey → 当前显示序下标，行元素跨槽移动不重建（否则指针路由断链）。
        findChildIndexCallback: (key) {
          for (final entry in _rowKeys.entries) {
            if (entry.value == key) {
              final origIndex = _selected.keys.toList().indexOf(entry.key);
              return origIndex == -1 ? null : order.indexOf(origIndex);
            }
          }
          return null;
        },
        itemBuilder: (context, index) {
          final origIndex = order[index];
          return _buildSelectedRow(t, selectedData[origIndex], origIndex);
        },
      ),
      null,
    );
  }

  /// 拖拽克隆层（DragOverlay 的 `renderItem({id, sortableHandle: identity})`，
  /// _sortable/index.tsx:169-174）：整行克隆跟随指针，手柄为无监听的恒等包装。
  /// 宽度取拖拽源行宽（行内 `Expanded` 需有界约束——Positioned 裸放无界）。
  Widget _buildDragOverlay(SemiResolvedTransferThemeData t) {
    final selectedData = _selected.values.toList();
    final index = _dragIndex!;
    if (index < 0 || index >= selectedData.length) {
      return const SizedBox.shrink();
    }
    final item = _withPathLabel(_withFullPath(selectedData[index]));
    final box =
        _rowKeys[item.key]?.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return const SizedBox.shrink();
    return SizedBox(
      width: box.size.width,
      child: _buildSelectedRow(t, item, index, overlay: true),
    );
  }

  Widget _buildSelectedRow(
    SemiResolvedTransferThemeData t,
    SemiTransferItem item,
    int index, {
    bool overlay = false,
  }) {
    // 上游 `sortableHandle` 只在 sortable 列表（draggable）里出现；克隆层为
    // 恒等包装（_sortable/index.tsx:172 `WrapperComponent => WrapperComponent`）。
    final SemiTransferSortableHandle? handle;
    if (!widget.draggable) {
      handle = null;
    } else if (overlay) {
      handle = (child) => child;
    } else {
      handle = _sortableHandle(item, index);
    }
    final key = overlay
        ? SemiTransfer.overlayItemKey(item.key)
        : SemiTransfer.itemKey(item.key);
    Widget row;
    if (widget.renderSelectedItem != null) {
      row = KeyedSubtree(
        key: key,
        child: widget.renderSelectedItem!(
          context,
          _withFullPath(item),
          () => _toggle(item),
          handle,
        ),
      );
    } else {
      row = _TransferSelectedRow(
        key: key,
        item: item,
        disabled: widget.disabled || item.disabled,
        theme: t,
        onRemove: () => _toggle(item),
        sortableHandle: handle,
        dragging: !overlay && _dragIndex == index,
      );
    }
    // `-sortable-item-active`（transfer.scss:193 `opacity: 0;`）——拖拽源行隐形
    // 占位，其槽即落点洞（克隆层承接视觉）。★恒包 Opacity（1/0 切换）保持子树
    // 结构稳定——拖拽起止不重建行 State（否则指针路由断链）。
    row = Opacity(opacity: !overlay && _dragIndex == index ? 0 : 1, child: row);
    if (overlay) return row;
    return KeyedSubtree(
      key: _rowKeys.putIfAbsent(item.key, () => GlobalKey()),
      child: row,
    );
  }

  // -- empty states ---------------------------------------------------------

  /// `&-empty`（transfer.scss:204-209）：`width: $width-transfer_empty`（100%）+
  /// `@include all-center` + `@include font-size-small` +
  /// `$color-transfer_empty-text`；`&-left-empty`（:131-133）高
  /// `$height-transfer_left_empty`。
  Widget _buildEmpty(
    SemiResolvedTransferThemeData t, {
    required double height,
    required Widget child,
  }) {
    return SizedBox(
      height: height,
      child: FractionallySizedBox(
        // `$width-transfer_empty: 100%` → 填充语义。
        widthFactor: t.widthTransferEmpty / 100,
        // `@include all-center`（transfer.scss:206）。
        child: Center(child: child),
      ),
    );
  }

  /// `&-right-empty`（transfer.scss:198-201）：`position: absolute` +
  /// `height: $height-transfer_right_empty`（100%）——绝对定位填充整面板
  /// （flex 静态位 = 面板起点），文本全中。
  Widget _buildRightEmpty(SemiResolvedTransferThemeData t, Widget child) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: FractionallySizedBox(
        // `$width-transfer_empty: 100%` → 填充语义。
        widthFactor: t.widthTransferEmpty / 100,
        child: SizedBox(
          // `$height-transfer_right_empty: 100%` → 填充语义（面板高 = 根高）。
          height: t.heightTransfer * t.heightTransferRightEmpty / 100,
          child: Center(child: child),
        ),
      ),
    );
  }

  /// 缺省空态文案（`&-empty`：`@include font-size-small` +
  /// `$color-transfer_empty-text`）。
  Widget _defaultEmptyText(SemiResolvedTransferThemeData t, String text) {
    return Text(
      text,
      style: TextStyle(
        // `@include font-size-small` → `$font-size-small: 12px`。
        fontSize: _TransferMetrics.fontSizeSmall,
        color: t.colorTransferEmptyText,
      ),
    );
  }

  // -- props bundles --------------------------------------------------------

  SemiTransferSourcePanelProps _sourcePanelProps() =>
      SemiTransferSourcePanelProps(
        value: [for (final item in _selected.values) item.value],
        loading: widget.loading,
        noMatch: _noMatch,
        filterData: _filterData,
        sourceData: _data,
        allChecked: !_filterData.any(
          (item) => !item.disabled && !_selected.containsKey(item.key),
        ),
        showNumber: _showNumber,
        inputValue: _inputValue,
        onSearch: _handleInputChanged,
        onAllClick: () => _handleAll(
          _filterData.any(
            (item) => !item.disabled && !_selected.containsKey(item.key),
          ),
        ),
        onSelectOrRemove: _toggle,
        selectedItems: Map<Object, SemiTransferItem>.of(_selected),
        propsDataSource: _isTree ? widget.dataSource : null,
        onSelect: _isTree ? _handleTreeSelect : null,
      );

  SemiTransferSelectedPanelProps _selectedPanelProps() =>
      SemiTransferSelectedPanelProps(
        length: _selected.length,
        selectedData: _selected.values.toList(),
        onClear: _handleClear,
        onRemove: _toggle,
        onSortEnd: _handleSortEnd,
      );
}

/// 左栏条目行（`&-item`，transfer.scss:67-107）：`min-height:
/// $height-transfer_item-minHeight`、四向 padding、`user-select: none`、
/// `@include font-size-regular`、`@include ver-center`、hover/active 底色 +
/// `transition: background-color` 三 MOTION 字段。
class _TransferSourceRow extends StatefulWidget {
  const _TransferSourceRow({
    super.key,
    required this.item,
    required this.checked,
    required this.disabled,
    required this.theme,
    required this.onToggle,
  });

  final SemiTransferItem item;
  final bool checked;
  final bool disabled;
  final SemiResolvedTransferThemeData theme;
  final VoidCallback onToggle;

  @override
  State<_TransferSourceRow> createState() => _TransferSourceRowState();
}

class _TransferSourceRowState extends State<_TransferSourceRow> {
  bool _hovering = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final Color bg;
    if (widget.disabled) {
      // `&-item-disabled:hover { background-color: inherit }`（:96-98）+ 整机
      // disabled 同（:28-29）——禁用行不吃 hover/active 底色。
      bg = const Color(0x00000000);
    } else if (_pressed) {
      // `&:active`：`$color-transfer_item-bg-active`。
      bg = t.colorTransferItemBgActive;
    } else if (_hovering) {
      // `&:hover`：`$color-transfer_item-bg-hover`。
      bg = t.colorTransferItemBgHover;
    } else {
      bg = const Color(0x00000000);
    }
    // label 文本走显式样式（checkbox labelStyle 会强色；上游
    // `color: $color-transfer_item-text` 继承口径）——String 转样式化 Text。
    final Object? rawLabel = widget.item.label;
    final Object? label = rawLabel is Widget
        ? rawLabel
        : rawLabel == null
        ? null
        : Text(
            '$rawLabel',
            style: TextStyle(
              // `@include font-size-regular`（transfer.scss:75）→ `$font-size-regular: 14px`。
              fontSize: _TransferMetrics.fontSizeRegular,
              color: widget.disabled
                  ? t.colorTransferDisabledText
                  : t.colorTransferItemText,
            ),
          );
    Widget row = SemiCheckbox(
      checked: widget.checked,
      disabled: widget.disabled,
      label: label,
      // 行级 GestureDetector 与 checkbox 各自的 tap 识别器竞争同一手势 arena——
      // 每次点击只有一个胜出，勾选即穿梭恰好一次（foundation.ts:174-192
      // `handleSelectOrRemove`）。
      onChanged: (_) => widget.onToggle(),
    );
    row = AnimatedContainer(
      // `transition: background-color ...`（transfer.scss:81）三条 MOTION 活
      // 字段：duration/curve 直接消费；delay 槽
      // `t.transitionDelayTransferItemBg` AnimatedContainer 无对应（0ms 视觉
      // 无动画——注释引用 + docs 注明）。
      duration: t.transitionDurationTransferItemBg,
      curve: t.transitionFunctionTransferItemBg,
      constraints: BoxConstraints(minHeight: t.heightTransferItemMinHeight),
      // `padding-top/right/bottom/left: $spacing-transfer_item-padding*`
      //（:70-73）；RTL 左右值互换（rtl.scss:16-19）→ EdgeInsetsDirectional。
      padding: EdgeInsetsDirectional.only(
        top: t.spacingTransferItemPaddingTop,
        end: t.spacingTransferItemPaddingRight,
        bottom: t.spacingTransferItemPaddingBottom,
        start: t.spacingTransferItemPaddingLeft,
      ),
      color: bg,
      child: row,
    );
    if (!widget.disabled) {
      row = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onToggle,
        child: row,
      );
    }
    row = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: widget.disabled
          ? null
          : (_) => setState(() => _pressed = true),
      onPointerUp: (_) => setState(() => _pressed = false),
      onPointerCancel: (_) => setState(() => _pressed = false),
      child: row,
    );
    row = MouseRegion(
      // `cursor: pointer`（:80）；禁用 `cursor: not-allowed`（:26）。
      cursor: widget.disabled
          ? SystemMouseCursors.forbidden
          : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: row,
    );
    return Semantics(
      container: true,
      enabled: !widget.disabled,
      checked: widget.checked,
      child: row,
    );
  }
}

/// 右栏条目行（`&-item &-right-item`，transfer.scss:160-196）：文字
/// `$color-transfer_selected_item-text` + `word-break: break-all`、`cursor: auto`、
/// hover 显 close 图标（`visibility: hidden` → `visibility: visible`，disabled
/// 永隐）；[sortableHandle] 非空时行首渲染拖拽手柄（index.tsx:697-704）。
class _TransferSelectedRow extends StatefulWidget {
  const _TransferSelectedRow({
    super.key,
    required this.item,
    required this.disabled,
    required this.theme,
    required this.onRemove,
    this.sortableHandle,
    this.dragging = false,
  });

  final SemiTransferItem item;
  final bool disabled;
  final SemiResolvedTransferThemeData theme;
  final VoidCallback onRemove;

  /// 上游 `sortableHandle`（draggable 时非空）；克隆层为恒等包装。
  final SemiTransferSortableHandle? sortableHandle;

  /// 拖拽源行（手柄 `cursor: grabbing` 近似——上游无对应）。
  final bool dragging;

  @override
  State<_TransferSelectedRow> createState() => _TransferSelectedRowState();
}

class _TransferSelectedRowState extends State<_TransferSelectedRow> {
  bool _hovering = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final disabled = widget.disabled;
    final Color bg;
    if (disabled) {
      bg = const Color(0x00000000);
    } else if (_pressed) {
      bg = t.colorTransferItemBgActive;
    } else if (_hovering) {
      bg = t.colorTransferItemBgHover;
    } else {
      bg = const Color(0x00000000);
    }
    Widget label;
    if (widget.item.label is Widget) {
      label = widget.item.label! as Widget;
    } else if (widget.item.label != null) {
      label = Text(
        '${widget.item.label}',
        style: TextStyle(
          // `@include font-size-regular`（transfer.scss:75）。
          fontSize: _TransferMetrics.fontSizeRegular,
          color: disabled
              ? t.colorTransferDisabledText
              : t.colorTransferSelectedItemText,
        ),
      );
    } else {
      label = const SizedBox.shrink();
    }
    // ★ CSS 文本行盒可溢出内容盒进 padding（word-break: break-all，:176）——
    // OverflowBox 放开纵向约束（semi_tag.dart:350-363 先例）。
    label = OverflowBox(
      fit: OverflowBoxFit.deferToChild,
      minHeight: 0,
      maxHeight: double.infinity,
      child: label,
    );
    // close 图标：`font-size: $width-transfer_item_close-icon`（★当字号用，
    // :102）+ `visibility: hidden`（:104）hover 显 `visibility: visible`（:167）、
    // disabled `visibility: hidden` 永隐（:170-171）+ 整机 disabled 同（:31）。
    final showClose = _hovering && !disabled;
    final close = Visibility(
      visible: showClose,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: disabled ? null : widget.onRemove,
          child: SemiIcon(
            SemiIcons.close,
            customSize: t.widthTransferItemCloseIcon,
            color: t.colorTransferCloseIconIcon,
            excludeFromSemantics: true,
          ),
        ),
      ),
    );
    Widget row = Row(
      // `justify-content: space-between; flex-wrap: nowrap`（:77-78）。
      children: [
        if (widget.sortableHandle != null) _buildHandle(t, disabled),
        // `&-right-item-text { flex: 1 }`（:174-177）。
        Expanded(child: label),
        close,
      ],
    );
    row = AnimatedContainer(
      // `transition: background-color ...`（transfer.scss:81；MOTION 活字段）。
      duration: t.transitionDurationTransferItemBg,
      curve: t.transitionFunctionTransferItemBg,
      constraints: BoxConstraints(minHeight: t.heightTransferItemMinHeight),
      padding: EdgeInsetsDirectional.only(
        top: t.spacingTransferItemPaddingTop,
        end: t.spacingTransferItemPaddingRight,
        bottom: t.spacingTransferItemPaddingBottom,
        start: t.spacingTransferItemPaddingLeft,
      ),
      color: bg,
      child: row,
    );
    row = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: disabled ? null : (_) => setState(() => _pressed = true),
      onPointerUp: (_) => setState(() => _pressed = false),
      onPointerCancel: (_) => setState(() => _pressed = false),
      child: row,
    );
    row = MouseRegion(
      // `cursor: auto`（:162）——右栏文字不给 click 光标；close 自己 click。
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: row,
    );
    return Semantics(container: true, enabled: !disabled, child: row);
  }

  /// 拖拽手柄（上游 index.tsx:697-704 `DragHandle` = `sortableHandle(() =>
  /// <IconHandle className="-right-item-drag-handler"/>)`）：`margin-right:
  /// $spacing-transfer_right_item_drag_handler-marginRight` + `flex-shrink: 0`
  /// （transfer.scss:181-182）+ `cursor: move`（:183，类在 IconHandle 上——
  /// 自定义行用 `sortableHandle` 时自带光标）。IconHandle `width: 1em`（:698）→
  /// 行字号 `@include font-size-regular` 14；span `lineHeight: 0`
  /// （_sortable/index.tsx:210）无 Flutter 对应（Row 子无行盒）。aria
  /// `role="button" aria-label="Drag and sort"` → `Semantics(button, reorder)`
  /// （tagInput 手柄先例）。
  Widget _buildHandle(SemiResolvedTransferThemeData t, bool disabled) {
    return Padding(
      // ★rtl.scss 无 handler 翻边规则——物理 margin-right 照搬（RTL 不翻转）。
      padding: EdgeInsets.only(
        right: t.spacingTransferRightItemDragHandlerMarginRight,
      ),
      child: MouseRegion(
        cursor: widget.dragging
            ? SystemMouseCursors.grabbing
            : SystemMouseCursors.move,
        child: widget.sortableHandle!(
          Semantics(
            button: true,
            label: SemiLocalizations.of(context).reorder,
            child: ExcludeSemantics(
              child: SemiIcon(
                SemiIcons.handle,
                customSize: _TransferMetrics.fontSizeRegular,
                color: disabled
                    ? t.colorTransferDisabledText
                    : t.colorTransferSelectedItemText,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 600 → `FontWeight.w600`（`$font-transfer_header_all-fontWeight: 600` 的
/// double → FontWeight 映射）。
FontWeight _fontWeightOf(double value) {
  final weight = (value / 100).round().clamp(1, 9);
  return FontWeight.values[weight - 1];
}

/// Widget-internal metrics and provenance anchors (upstream values kept out of
/// the theme). See tool/generate_transfer.py for the 50 = 47 FIELDS + 3 MOTION
/// + 0 INTERNAL accounting — the HARDCODES (另列) snippets below are checked to
/// appear in this file.
abstract final class _TransferMetrics {
  /// zh 文案硬编码（locale/source/zh_CN.ts:161-171，逐字留档）：
  /// ```dart
  ///     Transfer: {
  ///         emptyLeft: '暂无数据',
  ///         emptySearch: '无搜索结果',
  ///         emptyRight: '暂无内容，可从左侧勾选',
  ///         placeholder: '搜索',
  ///         clear: '清空',
  ///         selectAll: '全选',
  ///         clearSelectAll: '取消全选',
  ///         total: '总个数：${total}',
  ///         selected: '已选个数：${total}',
  ///     },
  /// ```
  /// `@include font-size-small` → `$font-size-small: 12px`
  /// （packages/semi-theme-default/scss/mixin.scss；transfer.scss:48/207/221）。
  static const double fontSizeSmall = 12;

  /// `@include font-size-regular`（transfer.scss:75 item 文字）→
  /// `$font-size-regular: 14px`（mixin.scss）。
  static const double fontSizeRegular = 14;

  /// `DEFAULT_PAGE_SIZE: 10`（transfer/constants.ts:14；作为 Transfer 左栏分页
  /// 的默认每页条数）。
  static const int defaultPageSize = 10;

  /// 落点命中判定的行矩形贴近余量（tagInput 先例；非上游 token）。
  static const double dropSlop = 2;

  // -- HARDCODES（另列）上游片段逐字留档（生成器 assertIn 锚点）--------------
  //
  // transfer.scss:22/26 `cursor: not-allowed`（整机/header/item disabled 光标）
  // → MouseRegion(SystemMouseCursors.forbidden)。
  //
  // transfer.scss:103-104 close-icon 默认
  //     cursor: pointer;
  //     visibility: hidden;
  // → Visibility(visible: hover && !disabled)（maintainSize 保持占位）；hover 显
  // （:166-168）
  //     flex-shrink: 0;
  //     visibility: visible;
  //     cursor: pointer;
  // （:170-171 disabled close `visibility: hidden` 永隐）。
  //
  // transfer.scss:74 `user-select: none`（item 文本不可选——GestureDetector 行
  // 手势即语义）。
  //
  // transfer.scss:176 `word-break: break-all`（右栏文字断词）。
  //
  // transfer.scss:162 `cursor: auto`（右栏行——MouseRegion 不设光标）。
  //
  // transfer.scss:81 `transition: background-color` 三字段消费见
  // `_TransferSourceRow`/`_TransferSelectedRow` 的 AnimatedContainer。
  //
  // 拖拽（draggable 已移植）：transfer.scss:182 `flex-shrink: 0;` / :183
  // `cursor: move`（拖拽 handler——margin 消费
  // `$spacing-transfer_right_item_drag_handler-marginRight`，见
  // `_TransferSelectedRow._buildHandle`）、:193 `opacity: 0;`
  // （sortable-item-active——拖拽源行隐形占位，见 `_buildSelectedRow`）。
  // note-only：:8 `// max-height: 412px`（根注释——未消费留档）。
  //
  // `>.#{$prefix}-spin {`（transfer.scss:134-137 `width: 100%; flex-grow: 1`
  // 覆写——loading Spin 覆盖左栏）。
}
