// 1:1 port of vs/base/browser/ui/tree/indexTreeModel.ts @bfbf12b (796 lines).
// Tree algorithms are translated verbatim. External collaborators (events,
// event buffering, delayed refilter, LCS diff) are injected through
// [IndexTreeModelEnvironment] so the model can be replayed headlessly.
// ignore_for_file: file_names, constant_identifier_names

import '../../../common/arrays.dart' as arrays;

/// 1:1: `TreeVisibility` constants (int carrier, matches tree.dart).
class TreeVisibility {
  static const int Hidden = 0;
  static const int Visible = 1;
  static const int Recurse = 2;
}

/// 1:1: `ITreeFilterDataResult` carrier (a filter may return this).
class FilterResult<TFilterData> {
  FilterResult(this.visibility, this.data);
  final int visibility;
  final TFilterData? data;
}

int getVisibleState(Object visibility) {
  if (visibility is bool) {
    return visibility ? TreeVisibility.Visible : TreeVisibility.Hidden;
  }
  return visibility as int;
}

bool isFilterResult(Object obj) => obj is FilterResult;

/// 1:1: `IIndexTreeNode<T, TFilterData>` — mutable node.
class IndexTreeNode<T, TFilterData> {
  IndexTreeNode({
    required this.parent,
    required this.element,
    required this.depth,
    required this.collapsible,
    required this.collapsed,
    required this.visibility,
    required this.visible,
    required this.filterData,
  });

  final IndexTreeNode<T, TFilterData>? parent;
  final T element;
  final int depth;
  final List<IndexTreeNode<T, TFilterData>> children =
      <IndexTreeNode<T, TFilterData>>[];
  int visibleChildrenCount = 0;
  int visibleChildIndex = -1;
  bool collapsible;
  bool collapsed;
  int renderNodeCount = 1;
  int visibility;
  bool visible;
  TFilterData? filterData;
  List<String>? lastDiffIds;
}

/// 1:1: `ITreeElement<T>` input carrier.
class TreeElement<T> {
  TreeElement(this.element, {this.children, this.collapsible, this.collapsed});
  final T element;
  final List<TreeElement<T>>? children;
  final bool? collapsible;
  final bool? collapsed;
}

/// 1:1: splice options.
class SpliceOptions<T, TFilterData> {
  SpliceOptions({
    this.diffDepth,
    this.getId,
    this.onDidCreateNode,
    this.onDidDeleteNode,
  });
  final int? diffDepth;
  final String Function(T element)? getId;
  final void Function(IndexTreeNode<T, TFilterData> node)? onDidCreateNode;
  final void Function(IndexTreeNode<T, TFilterData> node)? onDidDeleteNode;
}

/// 1:1: `ITreeFilter<T, TFilterData>` — filter returns bool, TreeVisibility
/// int, or FilterResult. Implementers provide the `filter` method.
abstract class TreeFilter<T, TFilterData> {
  Object filter(T element, int parentVisibility);
}

/// 1:1: model options.
class IndexTreeModelOptions<T, TFilterData> {
  IndexTreeModelOptions({
    this.collapseByDefault,
    this.allowNonCollapsibleParents,
    this.filter,
    this.autoExpandSingleChildren,
  });
  final bool? collapseByDefault;
  final bool? allowNonCollapsibleParents;
  final TreeFilter<T, TFilterData>? filter;
  final bool? autoExpandSingleChildren;
}

/// 1:1 injected collaborators.
typedef ItmNewEmitter = Object Function();
typedef ItmFire = void Function(Object emitter, Object event);
typedef ItmEmitterEvent = Object Function(Object emitter);
typedef ItmNewEventBufferer = Object Function();
typedef ItmWrapEvent = Object Function(Object bufferer, Object event);
typedef ItmBufferEvents = Object Function(Object bufferer, Object Function() fn);
typedef ItmNewDelayer = Object Function();
typedef ItmDelayerTrigger = void Function(Object delayer, void Function() task);
typedef ItmDelayerCancel = void Function(Object delayer);
/// 1:1: LCS diff change carrier.
class DiffChange {
  DiffChange(this.originalStart, this.originalLength, this.modifiedStart,
      this.modifiedLength);
  final int originalStart;
  final int originalLength;
  final int modifiedStart;
  final int modifiedLength;
}

typedef ItmComputeDiff = bool Function(
    List<String> original, List<String> modified, List<DiffChange> out);

/// 1:1: environment seam.
class IndexTreeModelEnvironment {
  IndexTreeModelEnvironment({
    required this.newEmitter,
    required this.fire,
    required this.emitterEvent,
    required this.newEventBufferer,
    required this.wrapEvent,
    required this.bufferEvents,
    required this.newDelayer,
    required this.delayerTrigger,
    required this.delayerCancel,
    required this.computeDiff,
  });

  final ItmNewEmitter newEmitter;
  final ItmFire fire;
  final ItmEmitterEvent emitterEvent;
  final ItmNewEventBufferer newEventBufferer;
  final ItmWrapEvent wrapEvent;
  final ItmBufferEvents bufferEvents;
  final ItmNewDelayer newDelayer;
  final ItmDelayerTrigger delayerTrigger;
  final ItmDelayerCancel delayerCancel;
  final ItmComputeDiff computeDiff;
}

IndexTreeModelEnvironment indexTreeModelEnvironment = _defaultEnvironment();

IndexTreeModelEnvironment _defaultEnvironment() {
  throw UnsupportedError('indexTreeModelEnvironment must be supplied');
}

class _CollapseUpdate {
  _CollapseUpdate.collapsible(this.collapsible)
      : collapsed = null,
        recursive = false;
  _CollapseUpdate.collapsed(this.collapsed, this.recursive)
      : collapsible = null;
  final bool? collapsible;
  final bool? collapsed;
  final bool recursive;
  bool get isCollapsible => collapsible != null;
}

/// 1:1: `IndexTreeModel<T, TFilterData>`.
class IndexTreeModel<T, TFilterData> {
  IndexTreeModel(String user, T rootElement,
      [IndexTreeModelOptions<T, TFilterData>? options])
      : _user = user,
        _options = options ?? IndexTreeModelOptions<T, TFilterData>() {
    final IndexTreeModelEnvironment env = indexTreeModelEnvironment;
    collapseByDefault = _options.collapseByDefault ?? false;
    allowNonCollapsibleParents = _options.allowNonCollapsibleParents ?? false;
    filter = _options.filter;
    autoExpandSingleChildren = _options.autoExpandSingleChildren ?? false;

    eventBufferer = env.newEventBufferer();
    _onDidSpliceModel = env.newEmitter();
    onDidSpliceModel = env.emitterEvent(_onDidSpliceModel);
    _onDidSpliceRenderedNodes = env.newEmitter();
    onDidSpliceRenderedNodes = env.emitterEvent(_onDidSpliceRenderedNodes);
    _onDidChangeCollapseState = env.newEmitter();
    onDidChangeCollapseState =
        env.wrapEvent(eventBufferer, env.emitterEvent(_onDidChangeCollapseState));
    _onDidChangeRenderNodeCount = env.newEmitter();
    onDidChangeRenderNodeCount =
        env.wrapEvent(eventBufferer, env.emitterEvent(_onDidChangeRenderNodeCount));
    refilterDelayer = env.newDelayer();

    root = IndexTreeNode<T, TFilterData>(
      parent: null,
      element: rootElement,
      depth: 0,
      collapsible: false,
      collapsed: false,
      visibility: TreeVisibility.Visible,
      visible: true,
      filterData: null,
    );
    root.renderNodeCount = 0;
  }

  // ignore: unused_field
  final String _user;
  final IndexTreeModelOptions<T, TFilterData> _options;
  final List<int> rootRef = <int>[];

  late final IndexTreeNode<T, TFilterData> root;
  late final Object eventBufferer;
  late final Object _onDidSpliceModel;
  late final Object onDidSpliceModel;
  late final Object _onDidSpliceRenderedNodes;
  late final Object onDidSpliceRenderedNodes;
  late final Object _onDidChangeCollapseState;
  late final Object onDidChangeCollapseState;
  late final Object _onDidChangeRenderNodeCount;
  late final Object onDidChangeRenderNodeCount;
  late final Object refilterDelayer;

  late final bool collapseByDefault;
  late final bool allowNonCollapsibleParents;
  TreeFilter<T, TFilterData>? filter;
  late final bool autoExpandSingleChildren;

  // ---- splice --------------------------------------------------------------

  void splice(List<int> location, int deleteCount,
      [List<TreeElement<T>>? toInsert, SpliceOptions<T, TFilterData>? options]) {
    final SpliceOptions<T, TFilterData> opts =
        options ?? SpliceOptions<T, TFilterData>();
    if (location.isEmpty) {
      throw StateError('Invalid tree location');
    }
    if (opts.getId != null) {
      spliceSmart(opts.getId!, location, deleteCount,
          toInsert ?? <TreeElement<T>>[], opts);
    } else {
      spliceSimple(location, deleteCount, toInsert ?? <TreeElement<T>>[], opts);
    }
  }

  void spliceSmart(
    String Function(T element) identity,
    List<int> location,
    int deleteCount,
    List<TreeElement<T>> toInsert,
    SpliceOptions<T, TFilterData> options, [
    int? recurseLevelsOverride,
  ]) {
    final IndexTreeModelEnvironment env = indexTreeModelEnvironment;
    final int recurseLevels = recurseLevelsOverride ?? options.diffDepth ?? 0;
    final Map<String, Object> parentInfo = getParentNodeWithListIndex(location);
    final IndexTreeNode<T, TFilterData> parentNode =
        parentInfo['parentNode'] as IndexTreeNode<T, TFilterData>;
    if (parentNode.lastDiffIds == null) {
      spliceSimple(location, deleteCount, toInsert, options);
      return;
    }
    final int index = location.last;
    final List<String> originalIds = parentNode.lastDiffIds!;
    final List<String> modifiedIds = <String>[
      ...parentNode.children
          .sublist(0, index)
          .map((IndexTreeNode<T, TFilterData> n) => identity(n.element)),
      ...toInsert.map((TreeElement<T> e) => identity(e.element)),
      ...parentNode.children
          .sublist(index + deleteCount)
          .map((IndexTreeNode<T, TFilterData> n) => identity(n.element)),
    ];
    final List<DiffChange> changes = <DiffChange>[];
    final bool quitEarly = env.computeDiff(originalIds, modifiedIds, changes);
    if (quitEarly) {
      parentNode.lastDiffIds = null;
      spliceSimple(location, deleteCount, toInsert, options);
      return;
    }
    final List<int> locationPrefix = location.sublist(0, location.length - 1);
    final List<DiffChange> sorted = List<DiffChange>.from(changes)
      ..sort((DiffChange a, DiffChange b) => b.originalStart - a.originalStart);

    void recurseSplice(int fromOriginal, int fromModified, int count) {
      if (recurseLevels > 0) {
        for (int i = 0; i < count; i++) {
          fromOriginal--;
          fromModified--;
          spliceSmart(
            identity,
            <int>[...locationPrefix, fromOriginal, 0],
            _maxSafeInt,
            toInsert[fromModified].children ?? <TreeElement<T>>[],
            options,
            recurseLevels - 1,
          );
        }
      }
    }

    int lastStartO = _min(parentNode.children.length, index + deleteCount);
    int lastStartM = toInsert.length;
    for (final DiffChange change in sorted) {
      recurseSplice(lastStartO, lastStartM,
          lastStartO - (change.originalStart + change.originalLength));
      lastStartO = change.originalStart;
      lastStartM = change.modifiedStart - index;
      final List<TreeElement<T>> slice = toInsert.sublist(
        _min(lastStartM, toInsert.length),
        _min(lastStartM + change.modifiedLength, toInsert.length),
      );
      spliceSimple(
          <int>[...locationPrefix, lastStartO], change.originalLength, slice, options);
    }
    recurseSplice(lastStartO, lastStartM, lastStartO);
  }

  static const int _maxSafeInt = 0x1fffffffffffff;
  int _min(int a, int b) => a < b ? a : b;

  void spliceSimple(
    List<int> location,
    int deleteCount,
    List<TreeElement<T>> toInsert,
    SpliceOptions<T, TFilterData> options,
  ) {
    final IndexTreeModelEnvironment env = indexTreeModelEnvironment;
    final Map<String, Object> parentInfo = getParentNodeWithListIndex(location);
    final IndexTreeNode<T, TFilterData> parentNode =
        parentInfo['parentNode'] as IndexTreeNode<T, TFilterData>;
    final int listIndex = parentInfo['listIndex'] as int;
    final bool revealed = parentInfo['revealed'] as bool;
    final bool visible = parentInfo['visible'] as bool;

    final List<IndexTreeNode<T, TFilterData>> treeListElementsToInsert =
        <IndexTreeNode<T, TFilterData>>[];
    final List<IndexTreeNode<T, TFilterData>> nodesToInsert =
        toInsert.map((TreeElement<T> el) => createTreeNode(
              el,
              parentNode,
              parentNode.visible ? TreeVisibility.Visible : TreeVisibility.Hidden,
              revealed,
              treeListElementsToInsert,
            )).toList();

    final int lastIndex = location.last;
    int visibleChildStartIndex = 0;
    for (int i = lastIndex; i >= 0 && i < parentNode.children.length; i--) {
      final IndexTreeNode<T, TFilterData> child = parentNode.children[i];
      if (child.visible) {
        visibleChildStartIndex = child.visibleChildIndex;
        break;
      }
    }

    int insertedVisibleChildrenCount = 0;
    int renderNodeCount = 0;
    for (final IndexTreeNode<T, TFilterData> child in nodesToInsert) {
      renderNodeCount += child.renderNodeCount;
      if (child.visible) {
        child.visibleChildIndex =
            visibleChildStartIndex + insertedVisibleChildrenCount++;
      }
    }

    final List<IndexTreeNode<T, TFilterData>> deletedNodes = arrays.splice<
        IndexTreeNode<T, TFilterData>>(
      parentNode.children, lastIndex, deleteCount, nodesToInsert);

    if (options.getId == null) {
      parentNode.lastDiffIds = null;
    } else if (parentNode.lastDiffIds != null) {
      arrays.splice<String>(parentNode.lastDiffIds!, lastIndex, deleteCount,
          nodesToInsert.map((IndexTreeNode<T, TFilterData> n) => options.getId!(n.element)).toList());
    } else {
      parentNode.lastDiffIds = parentNode.children
          .map((IndexTreeNode<T, TFilterData> n) => options.getId!(n.element))
          .toList();
    }

    int deletedVisibleChildrenCount = 0;
    for (final IndexTreeNode<T, TFilterData> child in deletedNodes) {
      if (child.visible) deletedVisibleChildrenCount++;
    }
    if (deletedVisibleChildrenCount != 0) {
      for (int i = lastIndex + nodesToInsert.length;
          i < parentNode.children.length;
          i++) {
        final IndexTreeNode<T, TFilterData> child = parentNode.children[i];
        if (child.visible) {
          child.visibleChildIndex -= deletedVisibleChildrenCount;
        }
      }
    }
    parentNode.visibleChildrenCount +=
        insertedVisibleChildrenCount - deletedVisibleChildrenCount;

    if (deletedNodes.isNotEmpty && options.onDidDeleteNode != null) {
      void visit(IndexTreeNode<T, TFilterData> node) {
        options.onDidDeleteNode!(node);
        node.children.forEach(visit);
      }
      deletedNodes.forEach(visit);
    }

    if (revealed && visible) {
      final int visibleDeleteCount = deletedNodes.fold<int>(
          0,
          (int r, IndexTreeNode<T, TFilterData> node) =>
              r + (node.visible ? node.renderNodeCount : 0));
      updateAncestorsRenderNodeCount(
          parentNode, renderNodeCount - visibleDeleteCount);
      env.fire(_onDidSpliceRenderedNodes, <String, Object>{
        'start': listIndex,
        'deleteCount': visibleDeleteCount,
        'elements': treeListElementsToInsert,
      });
    }
    env.fire(_onDidSpliceModel, <String, Object>{
      'insertedNodes': nodesToInsert,
      'deletedNodes': deletedNodes,
    });

    IndexTreeNode<T, TFilterData>? node = parentNode;
    while (node != null) {
      if (node.visibility == TreeVisibility.Recurse) {
        env.delayerTrigger(refilterDelayer, () => refilter());
        break;
      }
      node = node.parent;
    }
  }

  // ---- rerender / queries / collapse --------------------------------------

  void rerender(List<int> location) {
    if (location.isEmpty) throw StateError('Invalid tree location');
    final Map<String, Object> info = getTreeNodeWithListIndex(location);
    final IndexTreeNode<T, TFilterData> node =
        info['node'] as IndexTreeNode<T, TFilterData>;
    final int listIndex = info['listIndex'] as int;
    final bool revealed = info['revealed'] as bool;
    if (node.visible && revealed) {
      indexTreeModelEnvironment.fire(_onDidSpliceRenderedNodes, <String, Object>{
        'start': listIndex,
        'deleteCount': 1,
        'elements': <IndexTreeNode<T, TFilterData>>[node],
      });
    }
  }

  bool has(List<int> location) => hasTreeNode(location);

  int getListIndex(List<int> location) {
    final Map<String, Object> info = getTreeNodeWithListIndex(location);
    final bool visible = info['visible'] as bool;
    final bool revealed = info['revealed'] as bool;
    return visible && revealed ? info['listIndex'] as int : -1;
  }

  int getListRenderCount(List<int> location) =>
      getTreeNode(location).renderNodeCount;

  bool isCollapsible(List<int> location) => getTreeNode(location).collapsible;

  bool setCollapsible(List<int> location, [bool? collapsible]) {
    final IndexTreeNode<T, TFilterData> node = getTreeNode(location);
    final bool value = collapsible ?? !node.collapsible;
    final bool result = indexTreeModelEnvironment.bufferEvents(
        eventBufferer, () {
      return _setCollapseState(location, _CollapseUpdate.collapsible(value));
    }) as bool;
    return result;
  }

  bool isCollapsed(List<int> location) => getTreeNode(location).collapsed;

  bool setCollapsed(List<int> location, [bool? collapsed, bool? recursive]) {
    final IndexTreeNode<T, TFilterData> node = getTreeNode(location);
    final bool value = collapsed ?? !node.collapsed;
    final bool result = indexTreeModelEnvironment.bufferEvents(
        eventBufferer, () {
      return _setCollapseState(
          location, _CollapseUpdate.collapsed(value, recursive ?? false));
    }) as bool;
    return result;
  }

  bool _setCollapseState(List<int> location, _CollapseUpdate update) {
    final Map<String, Object> info = getTreeNodeWithListIndex(location);
    final IndexTreeNode<T, TFilterData> node =
        info['node'] as IndexTreeNode<T, TFilterData>;
    final int listIndex = info['listIndex'] as int;
    final bool revealed = info['revealed'] as bool;
    final bool result = _setListNodeCollapseState(node, listIndex, revealed, update);

    if (node != root &&
        autoExpandSingleChildren &&
        result &&
        !update.isCollapsible &&
        node.collapsible &&
        !node.collapsed &&
        !update.recursive) {
      int onlyVisibleChildIndex = -1;
      for (int i = 0; i < node.children.length; i++) {
        if (node.children[i].visible) {
          if (onlyVisibleChildIndex > -1) {
            onlyVisibleChildIndex = -1;
            break;
          } else {
            onlyVisibleChildIndex = i;
          }
        }
      }
      if (onlyVisibleChildIndex > -1) {
        _setCollapseState(<int>[...location, onlyVisibleChildIndex], update);
      }
    }
    return result;
  }

  bool _setListNodeCollapseState(
    IndexTreeNode<T, TFilterData> node,
    int listIndex,
    bool revealed,
    _CollapseUpdate update,
  ) {
    final bool result = _setNodeCollapseState(node, update, false);
    if (!revealed || !node.visible || !result) return result;
    final int previousRenderNodeCount = node.renderNodeCount;
    final List<IndexTreeNode<T, TFilterData>> toInsert =
        updateNodeAfterCollapseChange(node);
    final int deleteCount = previousRenderNodeCount - (listIndex == -1 ? 0 : 1);
    indexTreeModelEnvironment.fire(
        _onDidSpliceRenderedNodes, <String, Object>{
      'start': listIndex + 1,
      'deleteCount': deleteCount,
      'elements': toInsert.sublist(1),
    });
    return result;
  }

  bool _setNodeCollapseState(
    IndexTreeNode<T, TFilterData> node,
    _CollapseUpdate update,
    bool deep,
  ) {
    final IndexTreeModelEnvironment env = indexTreeModelEnvironment;
    bool result;
    if (node == root) {
      result = false;
    } else {
      if (update.isCollapsible) {
        result = node.collapsible != update.collapsible;
        node.collapsible = update.collapsible!;
      } else if (!node.collapsible) {
        result = false;
      } else {
        result = node.collapsed != update.collapsed;
        node.collapsed = update.collapsed!;
      }
      if (result) {
        env.fire(_onDidChangeCollapseState, <String, Object>{'node': node, 'deep': deep});
      }
    }
    if (!update.isCollapsible && update.recursive) {
      for (final IndexTreeNode<T, TFilterData> child in node.children) {
        result = _setNodeCollapseState(child, update, true) || result;
      }
    }
    return result;
  }

  void expandTo(List<int> location) {
    indexTreeModelEnvironment.bufferEvents(eventBufferer, () {
      IndexTreeNode<T, TFilterData> node = getTreeNode(location);
      while (node.parent != null) {
        node = node.parent!;
        location = location.sublist(0, location.length - 1);
        if (node.collapsed) {
          _setCollapseState(location, _CollapseUpdate.collapsed(false, false));
        }
      }
      return true;
    });
  }

  void refilter() {
    final IndexTreeModelEnvironment env = indexTreeModelEnvironment;
    final int previousRenderNodeCount = root.renderNodeCount;
    final List<IndexTreeNode<T, TFilterData>> toInsert =
        updateNodeAfterFilterChange(root);
    env.fire(_onDidSpliceRenderedNodes, <String, Object>{
      'start': 0,
      'deleteCount': previousRenderNodeCount,
      'elements': toInsert,
    });
    env.delayerCancel(refilterDelayer);
  }

  // ---- node creation / update ---------------------------------------------

  IndexTreeNode<T, TFilterData> createTreeNode(
    TreeElement<T> treeElement,
    IndexTreeNode<T, TFilterData> parent,
    int parentVisibility,
    bool revealed,
    List<IndexTreeNode<T, TFilterData>> treeListElements,
    [void Function(IndexTreeNode<T, TFilterData> node)? onDidCreateNode,
    Map<String, int>? counters,
  ]) {
    final IndexTreeNode<T, TFilterData> node = IndexTreeNode<T, TFilterData>(
      parent: parent,
      element: treeElement.element,
      depth: parent.depth + 1,
      collapsible: treeElement.collapsible ??
          (treeElement.collapsed != null),
      collapsed: treeElement.collapsed ?? collapseByDefault,
      visibility: TreeVisibility.Visible,
      visible: true,
      filterData: null,
    );

    final int visibility = filterNode(node, parentVisibility);
    node.visibility = visibility;
    if (revealed) treeListElements.add(node);

    final List<TreeElement<T>> childElements =
        treeElement.children ?? <TreeElement<T>>[];
    final bool childRevealed = revealed &&
        visibility != TreeVisibility.Hidden &&
        !node.collapsed;

    int visibleChildrenCount = 0;
    int renderNodeCount = 1;
    for (final TreeElement<T> childEl in childElements) {
      final IndexTreeNode<T, TFilterData> child = createTreeNode(
          childEl, node, visibility, childRevealed, treeListElements,
          onDidCreateNode);
      node.children.add(child);
      renderNodeCount += child.renderNodeCount;
      if (child.visible) {
        child.visibleChildIndex = visibleChildrenCount++;
      }
    }

    if (!allowNonCollapsibleParents) {
      node.collapsible = node.collapsible || node.children.isNotEmpty;
    }
    node.visibleChildrenCount = visibleChildrenCount;
    node.visible = visibility == TreeVisibility.Recurse
        ? visibleChildrenCount > 0
        : visibility == TreeVisibility.Visible;

    if (!node.visible) {
      node.renderNodeCount = 0;
      if (revealed) treeListElements.removeLast();
    } else if (!node.collapsed) {
      node.renderNodeCount = renderNodeCount;
    }
    if (onDidCreateNode != null) onDidCreateNode(node);
    return node;
  }

  List<IndexTreeNode<T, TFilterData>> updateNodeAfterCollapseChange(
      IndexTreeNode<T, TFilterData> node) {
    final int previousRenderNodeCount = node.renderNodeCount;
    final List<IndexTreeNode<T, TFilterData>> result =
        <IndexTreeNode<T, TFilterData>>[];
    updateNodeAfterCollapseChangeRec(node, result);
    updateAncestorsRenderNodeCount(node.parent, result.length - previousRenderNodeCount);
    return result;
  }

  int updateNodeAfterCollapseChangeRec(
    IndexTreeNode<T, TFilterData> node,
    List<IndexTreeNode<T, TFilterData>> result,
  ) {
    final IndexTreeModelEnvironment env = indexTreeModelEnvironment;
    if (node.visible == false) return 0;
    result.add(node);
    node.renderNodeCount = 1;
    if (!node.collapsed) {
      for (final IndexTreeNode<T, TFilterData> child in node.children) {
        node.renderNodeCount += updateNodeAfterCollapseChangeRec(child, result);
      }
    }
    env.fire(_onDidChangeRenderNodeCount, node);
    return node.renderNodeCount;
  }

  List<IndexTreeNode<T, TFilterData>> updateNodeAfterFilterChange(
      IndexTreeNode<T, TFilterData> node) {
    final int previousRenderNodeCount = node.renderNodeCount;
    final List<IndexTreeNode<T, TFilterData>> result =
        <IndexTreeNode<T, TFilterData>>[];
    updateNodeAfterFilterChangeRec(
        node, node.visible ? TreeVisibility.Visible : TreeVisibility.Hidden, result);
    updateAncestorsRenderNodeCount(node.parent, result.length - previousRenderNodeCount);
    return result;
  }

  bool updateNodeAfterFilterChangeRec(
    IndexTreeNode<T, TFilterData> node,
    int parentVisibility,
    List<IndexTreeNode<T, TFilterData>> result, [
    bool revealed = true,
  ]) {
    final IndexTreeModelEnvironment env = indexTreeModelEnvironment;
    late final int visibility;
    if (node != root) {
      visibility = filterNode(node, parentVisibility);
      if (visibility == TreeVisibility.Hidden) {
        node.visible = false;
        node.renderNodeCount = 0;
        return false;
      }
      if (revealed) result.add(node);
    } else {
      visibility = TreeVisibility.Visible;
    }
    final int resultStartLength = result.length;
    node.renderNodeCount = node == root ? 0 : 1;
    bool hasVisibleDescendants = false;
    if (!node.collapsed || visibility != TreeVisibility.Hidden) {
      int visibleChildIndex = 0;
      for (final IndexTreeNode<T, TFilterData> child in node.children) {
        hasVisibleDescendants = updateNodeAfterFilterChangeRec(
                child, visibility, result, revealed && !node.collapsed) ||
            hasVisibleDescendants;
        if (child.visible) child.visibleChildIndex = visibleChildIndex++;
      }
      node.visibleChildrenCount = visibleChildIndex;
    } else {
      node.visibleChildrenCount = 0;
    }
    if (node != root) {
      node.visible = visibility == TreeVisibility.Recurse
          ? hasVisibleDescendants
          : visibility == TreeVisibility.Visible;
      node.visibility = visibility;
    }
    if (!node.visible) {
      node.renderNodeCount = 0;
      if (revealed) result.removeLast();
    } else if (!node.collapsed) {
      node.renderNodeCount += result.length - resultStartLength;
    }
    env.fire(_onDidChangeRenderNodeCount, node);
    return node.visible;
  }

  void updateAncestorsRenderNodeCount(
      IndexTreeNode<T, TFilterData>? node, int diff) {
    final IndexTreeModelEnvironment env = indexTreeModelEnvironment;
    if (diff == 0) return;
    IndexTreeNode<T, TFilterData>? current = node;
    while (current != null) {
      current.renderNodeCount += diff;
      env.fire(_onDidChangeRenderNodeCount, current);
      current = current.parent;
    }
  }

  int filterNode(IndexTreeNode<T, TFilterData> node, int parentVisibility) {
    final Object result = filter == null
        ? TreeVisibility.Visible
        : filter!.filter(node.element, parentVisibility);
    if (result is bool) {
      node.filterData = null;
      return result ? TreeVisibility.Visible : TreeVisibility.Hidden;
    } else if (isFilterResult(result)) {
      final FilterResult fr = result as FilterResult;
      node.filterData = fr.data as TFilterData?;
      return getVisibleState(fr.visibility);
    } else {
      node.filterData = null;
      return getVisibleState(result);
    }
  }

  // ---- tree location helpers ----------------------------------------------

  bool hasTreeNode(List<int> location,
      [IndexTreeNode<T, TFilterData>? node]) {
    IndexTreeNode<T, TFilterData> current = node ?? root;
    if (location.isEmpty) return true;
    final int index = location[0];
    final List<int> rest = location.sublist(1);
    if (index < 0 || index >= current.children.length) return false;
    return hasTreeNode(rest, current.children[index]);
  }

  IndexTreeNode<T, TFilterData> getTreeNode(List<int> location,
      [IndexTreeNode<T, TFilterData>? node]) {
    IndexTreeNode<T, TFilterData> current = node ?? root;
    if (location.isEmpty) return current;
    final int index = location[0];
    final List<int> rest = location.sublist(1);
    if (index < 0 || index >= current.children.length) {
      throw StateError('Invalid tree location');
    }
    return getTreeNode(rest, current.children[index]);
  }

  Map<String, Object> getTreeNodeWithListIndex(List<int> location) {
    if (location.isEmpty) {
      return <String, Object>{
        'node': root,
        'listIndex': -1,
        'revealed': true,
        'visible': false,
      };
    }
    final Map<String, Object> parentInfo = getParentNodeWithListIndex(location);
    final IndexTreeNode<T, TFilterData> parentNode =
        parentInfo['parentNode'] as IndexTreeNode<T, TFilterData>;
    final int index = location.last;
    if (index < 0 || index >= parentNode.children.length) {
      throw StateError('Invalid tree location');
    }
    final IndexTreeNode<T, TFilterData> node = parentNode.children[index];
    return <String, Object>{
      'node': node,
      'listIndex': parentInfo['listIndex'] as int,
      'revealed': parentInfo['revealed'] as bool,
      'visible': (parentInfo['visible'] as bool) && node.visible,
    };
  }

  Map<String, Object> getParentNodeWithListIndex(
    List<int> location, [
    IndexTreeNode<T, TFilterData>? node,
    int? listIndex,
    bool? revealed,
    bool? visible,
  ]) {
    IndexTreeNode<T, TFilterData> current = node ?? root;
    int li = listIndex ?? 0;
    bool rev = revealed ?? true;
    bool vis = visible ?? true;
    final int index = location[0];
    final List<int> rest = location.sublist(1);
    if (index < 0 || index > current.children.length) {
      throw StateError('Invalid tree location');
    }
    for (int i = 0; i < index; i++) {
      li += current.children[i].renderNodeCount;
    }
    rev = rev && !current.collapsed;
    vis = vis && current.visible;
    if (rest.isEmpty) {
      return <String, Object>{
        'parentNode': current,
        'listIndex': li,
        'revealed': rev,
        'visible': vis,
      };
    }
    return getParentNodeWithListIndex(rest, current.children[index], li + 1, rev, vis);
  }

  IndexTreeNode<T, TFilterData> getNode([List<int> location = const <int>[]]) =>
      getTreeNode(location);

  List<int> getNodeLocation(IndexTreeNode<T, TFilterData> node) {
    final List<int> location = <int>[];
    IndexTreeNode<T, TFilterData>? current = node;
    while (current!.parent != null) {
      location.add(current.parent!.children.indexOf(current));
      current = current.parent;
    }
    return location.reversed.toList();
  }

  List<int>? getParentNodeLocation(List<int> location) {
    if (location.isEmpty) return null;
    if (location.length == 1) return <int>[];
    return arrays.tail<int>(location).rest;
  }

  T? getFirstElementChild(List<int> location) {
    final IndexTreeNode<T, TFilterData> node = getTreeNode(location);
    if (node.children.isEmpty) return null;
    return node.children.first.element;
  }

  T? getLastElementAncestor([List<int> location = const <int>[]]) {
    final IndexTreeNode<T, TFilterData> node = getTreeNode(location);
    if (node.children.isEmpty) return null;
    return getLastElementAncestorRec(node);
  }

  T getLastElementAncestorRec(IndexTreeNode<T, TFilterData> node) {
    if (node.children.isEmpty) return node.element;
    return getLastElementAncestorRec(node.children.last);
  }
}
