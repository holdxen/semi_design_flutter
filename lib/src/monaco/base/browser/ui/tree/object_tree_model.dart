// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/tree/objectTreeModel.ts (318 lines).
// Translated 1:1. Do not refactor.
// Adaptations: pending IndexTreeModel is an injectable carrier.
// ---------------------------------------------------------------------------

import './tree.dart'
    show
        ITreeNode,
        ITreeSorter,
        ObjectTreeElementCollapseState,
        TreeError;

/// 1:1: `IIdentityProvider<T>` (erased).
abstract class ObjectTreeIdentityProvider<T> {
  Object getId(T element);
}

/// 1:1: `IObjectTreeElement<T>`.
abstract class ObjectTreeElement<T> {
  T get element;
  Iterable<ObjectTreeElement<T>>? get children;
  bool? get collapsible;
  Object? get collapsed;
}

/// 1:1: `IObjectTreeModelSetChildrenOptions`.
class ObjectTreeModelSetChildrenOptions<T, TFilterData> {
  ObjectTreeModelSetChildrenOptions({
    this.onDidCreateNode,
    this.onDidDeleteNode,
  });
  final void Function(ITreeNode<T, TFilterData>)? onDidCreateNode;
  final void Function(ITreeNode<T, TFilterData>)? onDidDeleteNode;
}

/// 1:1: `IObjectTreeModelOptions`.
class ObjectTreeModelOptions<T, TFilterData> {
  ObjectTreeModelOptions({
    this.sorter,
    this.identityProvider,
  });
  final ITreeSorter<T>? sorter;
  final ObjectTreeIdentityProvider<T>? identityProvider;
}

/// Injectable `IndexTreeModel` carrier.
abstract class IndexTreeModel {
  void splice(List<int> location, num deleteCount, List<Object?> children,
      Map<String, Object?> options);
  void rerender(List<int> location);
  Object getNode(List<int> location);
  Object? getFirstElementChild(List<int> location);
  Object? getLastElementAncestor(List<int> location);
  int getListIndex(List<int> location);
  int getListRenderCount(List<int> location);
  bool isCollapsible(List<int> location);
  bool setCollapsible(List<int> location, bool? collapsible);
  bool isCollapsed(List<int> location);
  bool setCollapsed(List<int> location, bool? collapsed, bool? recursive);
  void expandTo(List<int> location);
  void refilter();
  List<int> getNodeLocation(Object node);
  List<int> getParentNodeLocation(List<int> location);
}

typedef IndexTreeModelFactory = IndexTreeModel Function(
  String user,
  Object? rootRef,
  Map<String, Object?> options,
);

IndexTreeModelFactory createIndexTreeModel = (
  String user,
  Object? rootRef,
  Map<String, Object?> options,
) {
  throw UnimplementedError('IndexTreeModel implementation is not ported');
};

/// 1:1: `ObjectTreeModel`.
class ObjectTreeModel<T, TFilterData> {
  ObjectTreeModel(this.user, [ObjectTreeModelOptions<T, TFilterData>? options]) {
    final ObjectTreeModelOptions<T, TFilterData> opts =
        options ?? ObjectTreeModelOptions<T, TFilterData>();
    _model = createIndexTreeModel(user, null, <String, Object?>{
      'sorter': opts.sorter,
      'identityProvider': opts.identityProvider,
    });
    identityProvider = opts.identityProvider;
    if (opts.sorter != null) {
      sorter = _WrappedSorter<T>(opts.sorter!);
    }
  }

  final String user;
  late final IndexTreeModel _model;
  final Map<T, ITreeNode<T, TFilterData>> nodes =
      <T, ITreeNode<T, TFilterData>>{};
  final Map<String, ITreeNode<T, TFilterData>> nodesByIdentity =
      <String, ITreeNode<T, TFilterData>>{};
  ObjectTreeIdentityProvider<T>? identityProvider;
  _WrappedSorter<T>? sorter;
  final Object? rootRef = null;

  int get size => nodes.length;

  void setChildren(
    T? element, [
    Iterable<ObjectTreeElement<T>>? children,
    ObjectTreeModelSetChildrenOptions<T, TFilterData>? options,
  ]) {
    final List<int> location = getElementLocation(element);
    _setChildren(
      location,
      _preserveCollapseState(children ?? <ObjectTreeElement<T>>[]),
      options ?? ObjectTreeModelSetChildrenOptions<T, TFilterData>(),
    );
  }

  void _setChildren(
    List<int> location,
    Iterable<ObjectTreeElement<T>> children,
    ObjectTreeModelSetChildrenOptions<T, TFilterData> options,
  ) {
    final Set<T> insertedElements = <T>{};
    final Set<String> insertedElementIds = <String>{};
    void Function(ITreeNode<T, TFilterData>)? onDidCreateNode =
        (ITreeNode<T, TFilterData> node) {
      insertedElements.add(node.element);
      nodes[node.element] = node;
      if (identityProvider != null) {
        final String id = identityProvider!.getId(node.element).toString();
        insertedElementIds.add(id);
        nodesByIdentity[id] = node;
      }
      options.onDidCreateNode?.call(node);
    };
    void Function(ITreeNode<T, TFilterData>)? onDidDeleteNode =
        (ITreeNode<T, TFilterData> node) {
      if (!insertedElements.contains(node.element)) nodes.remove(node.element);
      if (identityProvider != null) {
        final String id = identityProvider!.getId(node.element).toString();
        if (!insertedElementIds.contains(id)) nodesByIdentity.remove(id);
      }
      options.onDidDeleteNode?.call(node);
    };
    _model.splice(
      <int>[...location, 0],
      double.maxFinite,
      children.toList(),
      <String, Object?>{
        'onDidCreateNode': onDidCreateNode,
        'onDidDeleteNode': onDidDeleteNode,
      },
    );
  }

  Iterable<ObjectTreeElement<T>> _preserveCollapseState(
      Iterable<ObjectTreeElement<T>> elements) {
    Iterable<ObjectTreeElement<T>> source = elements;
    if (sorter != null) {
      final List<ObjectTreeElement<T>> sorted = source.toList()
        ..sort((ObjectTreeElement<T> a, ObjectTreeElement<T> b) =>
            sorter!.inner.compare(a.element, b.element));
      source = sorted;
    }
    return source.map((ObjectTreeElement<T> treeElement) {
      ITreeNode<T, TFilterData>? node = nodes[treeElement.element];
      if (node == null && identityProvider != null) {
        final String id =
            identityProvider!.getId(treeElement.element).toString();
        node = nodesByIdentity[id];
      }
      if (node == null) {
        final Object? collapsed = treeElement.collapsed;
        Object? result;
        if (collapsed == null) {
          result = null;
        } else if (collapsed == ObjectTreeElementCollapseState.Collapsed ||
            collapsed == ObjectTreeElementCollapseState.PreserveOrCollapsed) {
          result = true;
        } else if (collapsed == ObjectTreeElementCollapseState.Expanded ||
            collapsed == ObjectTreeElementCollapseState.PreserveOrExpanded) {
          result = false;
        } else {
          result = collapsed == true;
        }
        return _MappedElement<T>(treeElement, treeElement.collapsible, result);
      }
      final bool? collapsible = treeElement.collapsible is bool
          ? treeElement.collapsible as bool
          : node.collapsible == 1;
      final Object? collapsed = treeElement.collapsed;
      Object? result;
      if (collapsed == null ||
          collapsed == ObjectTreeElementCollapseState.PreserveOrCollapsed ||
          collapsed == ObjectTreeElementCollapseState.PreserveOrExpanded) {
        result = node.collapsed;
      } else if (collapsed == ObjectTreeElementCollapseState.Collapsed) {
        result = true;
      } else if (collapsed == ObjectTreeElementCollapseState.Expanded) {
        result = false;
      } else {
        result = collapsed == true;
      }
      return _MappedElement<T>(treeElement, collapsible, result);
    });
  }

  void rerender(T? element) {
    _model.rerender(getElementLocation(element));
  }

  void resort([T? element, bool recursive = true]) {
    if (sorter == null) return;
    final List<int> location = getElementLocation(element);
    final Object node = _model.getNode(location);
    _setChildren(location, _resortChildren(node, recursive),
        ObjectTreeModelSetChildrenOptions<T, TFilterData>());
  }

  Iterable<ObjectTreeElement<T>> _resortChildren(
      Object node, bool recursive, [bool first = true]) {
    final dynamic n = node;
    List<Object> childrenNodes = List<Object>.from(n.children as List<Object>);
    if (recursive || first) {
      childrenNodes.sort((Object a, Object b) => sorter!.inner.compare(
          (a as dynamic).element as T, (b as dynamic).element as T));
    }
    return childrenNodes.map((Object child) {
      final dynamic c = child;
      return _MappedElement<T>.fromNode(
        c.element as T,
        c.collapsible == 1,
        c.collapsed as bool?,
        _resortChildren(child, recursive, false),
      );
    });
  }

  Object? getFirstElementChild([T? ref]) =>
      _model.getFirstElementChild(getElementLocation(ref));
  Object? getLastElementAncestor([T? ref]) =>
      _model.getLastElementAncestor(getElementLocation(ref));
  bool has(T? element) => element != null && nodes.containsKey(element);
  int getListIndex(T? element) => _model.getListIndex(getElementLocation(element));
  int getListRenderCount(T? element) =>
      _model.getListRenderCount(getElementLocation(element));
  bool isCollapsible(T? element) =>
      _model.isCollapsible(getElementLocation(element));
  bool setCollapsible(T? element, [bool? collapsible]) =>
      _model.setCollapsible(getElementLocation(element), collapsible);
  bool isCollapsed(T? element) =>
      _model.isCollapsed(getElementLocation(element));
  bool setCollapsed(T? element, [bool? collapsed, bool? recursive]) =>
      _model.setCollapsed(getElementLocation(element), collapsed, recursive);
  void expandTo(T? element) => _model.expandTo(getElementLocation(element));
  void refilter() => _model.refilter();

  ITreeNode<T, TFilterData> getNode([T? element]) {
    if (element == null) {
      return _model.getNode(const <int>[]) as ITreeNode<T, TFilterData>;
    }
    final ITreeNode<T, TFilterData>? node = nodes[element];
    if (node == null) {
      throw TreeError(user, 'Tree element not found: $element');
    }
    return node;
  }

  T? getNodeLocation(ITreeNode<T, TFilterData> node) => node.element;
  T? getParentNodeLocation(T? element) {
    if (element == null) {
      throw TreeError(user, 'Invalid getParentNodeLocation call');
    }
    final ITreeNode<T, TFilterData>? node = nodes[element];
    if (node == null) {
      throw TreeError(user, 'Tree element not found: $element');
    }
    final List<int> location = _model.getNodeLocation(node);
    final List<int> parentLocation = _model.getParentNodeLocation(location);
    return (_model.getNode(parentLocation) as dynamic).element as T?;
  }

  List<int> getElementLocation(T? element) {
    if (element == null) return const <int>[];
    final ITreeNode<T, TFilterData>? node = nodes[element];
    if (node == null) {
      throw TreeError(user, 'Tree element not found: $element');
    }
    return _model.getNodeLocation(node);
  }
}

class _WrappedSorter<T> implements ITreeSorter<ObjectTreeElement<T>> {
  _WrappedSorter(this.inner);
  final ITreeSorter<T> inner;
  @override
  int compare(ObjectTreeElement<T> a, ObjectTreeElement<T> b) =>
      inner.compare(a.element, b.element);
}

class _MappedElement<T> implements ObjectTreeElement<T> {
  final T element;
  _MappedElement(this.source, this.collapsible, this.collapsed)
      : element = source!.element;
  _MappedElement.fromNode(this.element, this.collapsible, this.collapsed,
      [Iterable<ObjectTreeElement<T>>? nestedChildren])
      : source = null,
        _nestedChildren = nestedChildren;
  final ObjectTreeElement<T>? source;
  Iterable<ObjectTreeElement<T>>? _nestedChildren;
  @override
  Iterable<ObjectTreeElement<T>>? get children =>
      _nestedChildren ?? source?.children;
  @override
  final bool? collapsible;
  @override
  final Object? collapsed;
}
