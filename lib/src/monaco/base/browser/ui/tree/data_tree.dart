// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/tree/dataTree.ts (173 lines).
// Translated 1:1. Do not refactor.
// Adaptations: pending AbstractTree/ObjectTreeModel are injectable carriers.
// ---------------------------------------------------------------------------

/// 1:1: `TreeError`.
class TreeError implements Exception {
  TreeError(this.user, this.message);
  final String user;
  final String message;
  @override
  String toString() => message;
}

/// 1:1: `AbstractTreeViewState` (erased carrier).
class DataTreeViewState {
  DataTreeViewState({
    required this.expanded,
    required this.focus,
    required this.selection,
    this.scrollTop,
  });

  final Map<String, Object?> expanded;
  final Set<String> focus;
  final Set<String> selection;
  final num? scrollTop;
}

/// 1:1: `IIdentityProvider<T>`.
abstract class IdentityProvider<T> {
  Object getId(T element);
}

/// 1:1: `IDataSource<TInput, T>` (erased carrier).
abstract class DataSource<TInput, T> {
  Iterable<T> getChildren(Object element);
  bool? hasChildren(T element);
}

/// 1:1: `ITreeElement<T>`.
class TreeElement<T> {
  TreeElement(this.element, this.children, this.collapsible, this.collapsed);
  final T element;
  final Iterable<TreeElement<T>> children;
  final bool? collapsible;
  final bool? collapsed;
}

/// 1:1: `ITreeNode<T, TFilterData>` (erased carrier).
class TreeNode<T, TFilterData> {
  TreeNode(this.element, this.collapsed);
  final T element;
  final bool collapsed;
}

/// 1:1: `IDataTreeOptions`.
class DataTreeOptions<T> {
  DataTreeOptions({this.identityProvider, this.sorter});
  final IdentityProvider<T>? identityProvider;
  final Object? sorter;
}

/// 1:1: `AbstractTree` surface used by `DataTree`.
abstract class DataTreeBase {
  DataTreeBase(this.user, this.container, this.delegate, this.renderers,
      this.options);
  final String user;
  final Object container;
  final Object delegate;
  final List<Object> renderers;
  final Map<String, Object?> options;
  dynamic model;
  dynamic get view;
  void setFocus(List<Object> focus);
  void setSelection(List<Object> selection);
  set scrollTop(num value);
}

typedef DataTreeBaseFactory = DataTreeBase Function(
  String user,
  Object container,
  Object delegate,
  List<Object> renderers,
  Map<String, Object?> options,
);

DataTreeBaseFactory createDataTreeBase = (
  String user,
  Object container,
  Object delegate,
  List<Object> renderers,
  Map<String, Object?> options,
) {
  throw UnimplementedError('AbstractTree implementation is not ported');
};

/// 1:1: `DataTree<TInput, T, TFilterData>`.
class DataTree<TInput, T, TFilterData> {
  DataTree(
    this.user,
    Object container,
    Object delegate,
    List<Object> renderers,
    this.dataSource, [
    DataTreeOptions<T>? options,
  ]) {
    final DataTreeOptions<T> opts = options ?? DataTreeOptions<T>();
    _base = createDataTreeBase(
      user,
      container,
      delegate,
      renderers,
      <String, Object?>{
        'identityProvider': opts.identityProvider,
        'sorter': opts.sorter,
      },
    );
    model = _base.model;
    identityProvider = opts.identityProvider;
  }

  final String user;
  final DataSource<TInput, T> dataSource;
  late final DataTreeBase _base;
  late final dynamic model;
  IdentityProvider<T>? identityProvider;
  final Map<String, TreeNode<T, TFilterData>> nodesByIdentity =
      <String, TreeNode<T, TFilterData>>{};
  TInput? input;

  /// 1:1: `getInput()`.
  TInput? getInput() => input;

  /// 1:1: `setInput(input, viewState?)`.
  void setInput(TInput? newInput, [DataTreeViewState? viewState]) {
    if (viewState != null && identityProvider == null) {
      throw TreeError(
          user, "Can't restore tree view state without an identity provider");
    }
    input = newInput;
    if (newInput == null) {
      nodesByIdentity.clear();
      model.setChildren(null, <Object?>[]);
      return;
    }
    if (viewState == null) {
      _refresh(newInput as Object);
      return;
    }
    final List<Object> focus = <Object>[];
    final List<Object> selection = <Object>[];
    bool isCollapsed(T element) {
      final String id = identityProvider!.getId(element).toString();
      return viewState.expanded[id] != true;
    }
    void onDidCreateNode(TreeNode<T, TFilterData> node) {
      final String id = identityProvider!.getId(node.element).toString();
      if (viewState.focus.contains(id)) focus.add(node.element as Object);
      if (viewState.selection.contains(id)) {
        selection.add(node.element as Object);
      }
    }
    _refresh(newInput as Object, isCollapsed, onDidCreateNode);
    _base.setFocus(focus);
    _base.setSelection(selection);
    if (viewState.scrollTop is num) _base.scrollTop = viewState.scrollTop!;
  }

  /// 1:1: `updateChildren(element?)`.
  void updateChildren([Object? element]) {
    if (input == null) throw TreeError(user, 'Tree input not set');
    final Object target = element ?? input as Object;
    bool? Function(T)? isCollapsed;
    final IdentityProvider<T>? provider = identityProvider;
    if (provider != null) {
      isCollapsed = (T el) {
        final String id = provider.getId(el).toString();
        final TreeNode<T, TFilterData>? node = nodesByIdentity[id];
        if (node == null) return null;
        return node.collapsed;
      };
    }
    _refresh(target, isCollapsed);
  }

  /// 1:1: `resort(element?, recursive)`.
  void resort([Object? element, bool recursive = true]) {
    final Object target = element ?? input as Object;
    model.resort(identical(target, input) ? null : target, recursive);
  }

  /// 1:1: `refresh(element?)`.
  void refresh([T? element]) {
    if (element == null) {
      _base.view.rerender();
      return;
    }
    model.rerender(element);
  }

  void _refresh(
    Object targetElement, [
    bool? Function(T)? isCollapsed,
    void Function(TreeNode<T, TFilterData>)? onDidCreateNode,
  ]) {
    void Function(TreeNode<T, TFilterData>)? onDidDeleteNode;
    final IdentityProvider<T>? provider = identityProvider;
    if (provider != null) {
      final Set<String> insertedElements = <String>{};
      final void Function(TreeNode<T, TFilterData>)? outer = onDidCreateNode;
      onDidCreateNode = (TreeNode<T, TFilterData> node) {
        final String id = provider.getId(node.element).toString();
        insertedElements.add(id);
        nodesByIdentity[id] = node;
        outer?.call(node);
      };
      onDidDeleteNode = (TreeNode<T, TFilterData> node) {
        final String id = provider.getId(node.element).toString();
        if (!insertedElements.contains(id)) nodesByIdentity.remove(id);
      };
    }
    model.setChildren(
      identical(targetElement, input) ? null : targetElement,
      _iterate(targetElement, isCollapsed).elements,
      <String, Object?>{
        'onDidCreateNode': onDidCreateNode,
        'onDidDeleteNode': onDidDeleteNode,
      },
    );
  }

  _IterateResult<T> _iterate(Object element, [bool? Function(T)? isCollapsed]) {
    final List<T> children = dataSource.getChildren(element).toList();
    final List<TreeElement<T>> elements = children.map((T child) {
      final _IterateResult<T> nested = _iterate(child as Object, isCollapsed);
      final bool? collapsible = dataSource.hasChildren(child);
      final bool? collapsed = nested.size == 0
          ? null
          : (isCollapsed != null ? isCollapsed(child) : null);
      return TreeElement<T>(child, nested.elements, collapsible, collapsed);
    }).toList();
    return _IterateResult<T>(elements, children.length);
  }
}

class _IterateResult<T> {
  _IterateResult(this.elements, this.size);
  final List<TreeElement<T>> elements;
  final int size;
}
