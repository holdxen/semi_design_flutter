// 1:1 port of vs/base/browser/ui/tree/compressedObjectTreeModel.ts @bfbf12b (554 lines).
// Pure compress/decompress functions are verbatim. The two model classes inject
// their ObjectTreeModel / event collaborators through
// [CompressedObjectTreeModelEnvironment] for headless replay.
// ignore_for_file: file_names

import '../../../common/iterator.dart' as ix;
import './tree.dart' show TreeError;

/// 1:1: `ICompressedTreeElement<T>`.
class CompressedTreeElement<T> {
  CompressedTreeElement(
    this.element, {
    this.children,
    this.collapsible,
    this.collapsed,
    this.incompressible,
  });
  final T element;
  final Iterable<CompressedTreeElement<T>>? children;
  final bool? collapsible;
  final bool? collapsed;
  final bool? incompressible;
}

/// 1:1: `ICompressedTreeNode<T>`.
class CompressedTreeNode<T> {
  CompressedTreeNode(this.elements, this.incompressible);
  final List<T> elements;
  final bool incompressible;
}

/// 1:1: `noCompress(element)`.
CompressedTreeElement<CompressedTreeNode<T>> noCompress<T>(
    CompressedTreeElement<T> element) {
  final List<T> elements = <T>[element.element];
  final bool incompressible = element.incompressible ?? false;
  return CompressedTreeElement<CompressedTreeNode<T>>(
    CompressedTreeNode<T>(elements, incompressible),
    children: ix.IterableX.map<CompressedTreeElement<T>,
        CompressedTreeElement<CompressedTreeNode<T>>>(
      ix.IterableX.from<CompressedTreeElement<T>>(element.children),
      (CompressedTreeElement<T> e, int index) => noCompress(e),
    ),
    collapsible: element.collapsible,
    collapsed: element.collapsed,
  );
}

/// 1:1: `compress(element)`.
CompressedTreeElement<CompressedTreeNode<T>> compress<T>(
    CompressedTreeElement<T> element) {
  final List<T> elements = <T>[element.element];
  final bool incompressible = element.incompressible ?? false;

  late List<CompressedTreeElement<T>> children;
  late Iterable<CompressedTreeElement<T>> childrenIterator;
  while (true) {
    final (List<CompressedTreeElement<T>>, Iterable<CompressedTreeElement<T>>) consumed =
        ix.IterableX.consume<CompressedTreeElement<T>>(
            ix.IterableX.from<CompressedTreeElement<T>>(element.children), 2);
    children = consumed.$1;
    childrenIterator = consumed.$2;
    if (children.length != 1) break;
    if (children[0].incompressible == true) break;
    element = children[0];
    elements.add(element.element);
  }

  return CompressedTreeElement<CompressedTreeNode<T>>(
    CompressedTreeNode<T>(elements, incompressible),
    children: ix.IterableX.map<CompressedTreeElement<T>,
        CompressedTreeElement<CompressedTreeNode<T>>>(
      ix.IterableX.concat<CompressedTreeElement<T>>(<Object>[
        children,
        childrenIterator,
      ]),
      (CompressedTreeElement<T> e, int index) => compress(e),
    ),
    collapsible: element.collapsible,
    collapsed: element.collapsed,
  );
}

/// 1:1: `_decompress(element, index)`.
CompressedTreeElement<T> _decompress<T>(
    CompressedTreeElement<CompressedTreeNode<T>> element,
    [int index = 0]) {
  late Iterable<CompressedTreeElement<T>> children;
  if (index < element.element.elements.length - 1) {
    children = <CompressedTreeElement<T>>[
      _decompress<T>(element, index + 1),
    ];
  } else {
    children = ix.IterableX.map<CompressedTreeElement<CompressedTreeNode<T>>,
        CompressedTreeElement<T>>(
      ix.IterableX.from<CompressedTreeElement<CompressedTreeNode<T>>>(
          element.children),
      (CompressedTreeElement<CompressedTreeNode<T>> e, int i) =>
          _decompress<T>(e, 0),
    );
  }
  if (index == 0 && element.element.incompressible) {
    return CompressedTreeElement<T>(
      element.element.elements[index],
      children: children,
      incompressible: true,
      collapsible: element.collapsible,
      collapsed: element.collapsed,
    );
  }
  return CompressedTreeElement<T>(
    element.element.elements[index],
    children: children,
    collapsible: element.collapsible,
    collapsed: element.collapsed,
  );
}

/// 1:1: `decompress(element)`.
CompressedTreeElement<T> decompress<T>(
        CompressedTreeElement<CompressedTreeNode<T>> element) =>
    _decompress<T>(element, 0);

/// 1:1: module-local `splice(treeElement, element, children)`.
CompressedTreeElement<T> spliceElement<T>(
  CompressedTreeElement<T> treeElement,
  T element,
  Iterable<CompressedTreeElement<T>> children,
) {
  if (treeElement.element == element) {
    return CompressedTreeElement<T>(
      treeElement.element,
      children: children,
      collapsible: treeElement.collapsible,
      collapsed: treeElement.collapsed,
      incompressible: treeElement.incompressible,
    );
  }
  return CompressedTreeElement<T>(
    treeElement.element,
    children: ix.IterableX.map<CompressedTreeElement<T>, CompressedTreeElement<T>>(
      ix.IterableX.from<CompressedTreeElement<T>>(treeElement.children),
      (CompressedTreeElement<T> e, int index) =>
          spliceElement<T>(e, element, children),
    ),
    collapsible: treeElement.collapsible,
    collapsed: treeElement.collapsed,
    incompressible: treeElement.incompressible,
  );
}

/// 1:1: `DefaultElementMapper`.
Object defaultElementMapper(List<Object?> elements) => elements.last as Object;

/// 1:1: environment seam for the injected ObjectTreeModel / event collaborators.
typedef CtmNewModel = Object Function(Object user, Object options);
typedef CtmNewIdentityProvider = Object Function(Object baseProvider);
typedef CtmEquals = bool Function(List<Object?> a, List<Object?> b, Object? comparator);
typedef CtmWrapEvent = Object Function(Object event, Object mapper);

class CompressedObjectTreeModelEnvironment {
  CompressedObjectTreeModelEnvironment({
    required this.newModel,
    required this.wrapIdentityProvider,
    required this.equalsElements,
  });

  final CtmNewModel newModel;
  final CtmNewIdentityProvider wrapIdentityProvider;
  final CtmEquals equalsElements;
}

CompressedObjectTreeModelEnvironment compressedObjectTreeModelEnvironment =
    _defaultEnvironment();

CompressedObjectTreeModelEnvironment _defaultEnvironment() {
  throw UnsupportedError('compressedObjectTreeModelEnvironment must be supplied');
}

/// 1:1: `CompressedObjectTreeModel<T, TFilterData>`.
class CompressedObjectTreeModel<T, TFilterData> {
  CompressedObjectTreeModel(this.user, [Map<String, Object?>? options])
      : _options = options ?? <String, Object?>{} {
    final CompressedObjectTreeModelEnvironment env =
        compressedObjectTreeModelEnvironment;
    model = env.newModel(user, _options);
    enabled = _options.containsKey('compressionEnabled')
        ? _options['compressionEnabled'] as bool
        : true;
    final Object? idp = _options['identityProvider'];
    identityProvider = idp == null ? null : env.wrapIdentityProvider(idp);
  }

  final String user;
  final Map<String, Object?> _options;
  late final Object model;
  final Map<T?, CompressedTreeNode<T>> nodes = <T?, CompressedTreeNode<T>>{};
  late bool enabled;
  Object? identityProvider;

  /// 1:1: `setChildren(element, children, options)`.
  void setChildren(
    T? element, [
    Iterable<CompressedTreeElement<T>>? children,
    Map<String, Object?>? options,
  ]) {
    final CompressedObjectTreeModelEnvironment env =
        compressedObjectTreeModelEnvironment;
    final Map<String, Object?> opts = options ?? <String, Object?>{};
    final Iterable<CompressedTreeElement<T>> input =
        children ?? ix.IterableX.empty<CompressedTreeElement<T>>();
    final Object? baseIdp = opts['diffIdentityProvider'];
    final Object? diffIdentityProvider =
        baseIdp == null ? null : env.wrapIdentityProvider(baseIdp);

    if (element == null) {
      final Iterable<CompressedTreeElement<CompressedTreeNode<T>>> compressed =
          ix.IterableX.map<CompressedTreeElement<T>,
              CompressedTreeElement<CompressedTreeNode<T>>>(
        input,
        (CompressedTreeElement<T> e, int index) =>
            enabled ? compress<T>(e) : noCompress<T>(e),
      );
      setChildrenInternal(null, compressed, <String, Object?>{
        'diffIdentityProvider': diffIdentityProvider,
        'diffDepth': _infinity,
      });
      return;
    }

    final CompressedTreeNode<T>? compressedNode = nodes[element];
    if (compressedNode == null) {
      throw TreeError(user, 'Unknown compressed tree node');
    }
    // The model is an opaque carrier; the host-supplied model API is invoked
    // through dynamic to keep the algorithm 1:1 without generic coupling.
    final dynamic m = model;
    final Object node = m.getNode(compressedNode) as Object;
    final Object? compressedParentNode = m.getParentNodeLocation(compressedNode);
    final Object parent = m.getNode(compressedParentNode) as Object;

    final CompressedTreeElement<T> decompressedElement =
        decompress<T>(node as CompressedTreeElement<CompressedTreeNode<T>>);
    final CompressedTreeElement<T> splicedElement =
        spliceElement<T>(decompressedElement, element, input);
    final CompressedTreeElement<CompressedTreeNode<T>> recompressedElement =
        enabled ? compress<T>(splicedElement) : noCompress<T>(splicedElement);

    final Object? elementComparator = baseIdp == null
        ? null
        : (Object a, Object b) =>
            // ignore: avoid_dynamic_calls
            (baseIdp as dynamic).getId(a).toString() ==
            // ignore: avoid_dynamic_calls
            (baseIdp as dynamic).getId(b).toString();

    final dynamic nodeElement = (node as dynamic).element;
    final List<Object?> recompressedElements =
        (recompressedElement.element.elements).cast<Object?>();
    final List<Object?> nodeElements =
        (nodeElement as CompressedTreeNode<T>).elements.cast<Object?>();
    if (env.equalsElements(recompressedElements, nodeElements, elementComparator)) {
      setChildrenInternal(compressedNode,
          recompressedElement.children ?? ix.IterableX.empty<CompressedTreeElement<CompressedTreeNode<T>>>(),
          <String, Object?>{
            'diffIdentityProvider': diffIdentityProvider,
            'diffDepth': 1,
          });
      return;
    }

    final List<dynamic> parentChildren = (parent as dynamic).children as List<dynamic>;
    final List<Object> mapped = parentChildren
        .map((dynamic child) => identical(child, node) ? recompressedElement : child as Object)
        .toList();
    final dynamic parentElement = (parent as dynamic).element;
    setChildrenInternal(parentElement, mapped.cast<CompressedTreeElement<CompressedTreeNode<T>>>(),
        <String, Object?>{
          'diffIdentityProvider': diffIdentityProvider,
          'diffDepth': (node as dynamic).depth - (parent as dynamic).depth,
        });
  }

  static const int _infinity = 0x3fffffffffffffff;

  /// 1:1: `setChildren` private helper (node bookkeeping).
  void setChildrenInternal(
    Object? node,
    Iterable<CompressedTreeElement<CompressedTreeNode<T>>> children,
    Map<String, Object?> options,
  ) {
    final Set<T?> insertedElements = <T?>{};
    void onDidCreateNode(Object n) {
      final CompressedTreeNode<T> ctn = (n as dynamic).element as CompressedTreeNode<T>;
      for (final T e in ctn.elements) {
        insertedElements.add(e);
        nodes[e] = ctn;
      }
    }
    void onDidDeleteNode(Object n) {
      final CompressedTreeNode<T> ctn = (n as dynamic).element as CompressedTreeNode<T>;
      for (final T e in ctn.elements) {
        if (!insertedElements.contains(e)) nodes.remove(e);
      }
    }
    final Map<String, Object?> opts = <String, Object?>{
      ...options,
      'onDidCreateNode': onDidCreateNode,
      'onDidDeleteNode': onDidDeleteNode,
    };
    (model as dynamic).setChildren(node, children, opts);
  }

  bool isCompressionEnabled() => enabled;

  void setCompressionEnabled(bool value) {
    if (value == enabled) return;
    enabled = value;
    final dynamic root = (model as dynamic).getNode();
    final List<dynamic> rootChildren = (root as dynamic).children as List<dynamic>;
    final Iterable<CompressedTreeElement<T>> decompressed =
        ix.IterableX.map<dynamic, CompressedTreeElement<T>>(
      rootChildren,
      (dynamic n, int i) => decompress<T>(n as CompressedTreeElement<CompressedTreeNode<T>>),
    );
    final Iterable<CompressedTreeElement<CompressedTreeNode<T>>> recompressed =
        ix.IterableX.map<CompressedTreeElement<T>,
            CompressedTreeElement<CompressedTreeNode<T>>>(
      decompressed,
      (CompressedTreeElement<T> e, int i) =>
          enabled ? compress<T>(e) : noCompress<T>(e),
    );
    setChildrenInternal(null, recompressed, <String, Object?>{
      'diffIdentityProvider': identityProvider,
      'diffDepth': _infinity,
    });
  }

  bool has(T? element) => nodes.containsKey(element);

  int getListIndex(T? location) =>
      (model as dynamic).getListIndex(getCompressedNode(location));

  int getListRenderCount(T? location) =>
      (model as dynamic).getListRenderCount(getCompressedNode(location));

  Object getNode([T? location]) {
    if (location == null && identical(location, null)) {
      // Ambiguous with explicit null; host passes null location for root.
    }
    return (model as dynamic).getNode(getCompressedNode(location));
  }

  Object? getCompressedNode(T? element) {
    if (element == null) return null;
    final CompressedTreeNode<T>? node = nodes[element];
    if (node == null) throw TreeError(user, 'Tree element not found: $element');
    return node;
  }
}
