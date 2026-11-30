// Port of vscode/src/vs/base/browser/ui/tree/objectTree.ts @bfbf12b (326 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `AbstractTree`, `ObjectTreeModel`, `CompressibleObjectTreeModel`, the
//     list/renderer contracts and DOM nodes are opaque dynamic carriers which
//     the host supplies through the injectable [ObjectTreeEnvironment].
//   - Erased TS interfaces (`ITreeNode`, `ICompressedTreeNode`,
//     `ITreeRenderer`, `StickyScrollNode`, label providers) become local
//     abstract declarations; `tree.dart` is reused for `ITreeNode` and
//     `ITreeSorter`.
//   - `@memoize` on `compressedTreeNodeProvider` is a cached getter (1:1
//     semantics); `new Proxy(node, {})` is the same node carrier.
// ---------------------------------------------------------------------------

import 'dart:collection' show HashMap;

import './tree.dart' show ITreeNode, ITreeSorter;

/// 1:1: `IIdentityProvider<T>` (`diffIdentityProvider` carrier).
abstract class ObjectTreeDiffIdentityProvider<T> {
  Object getId(T element);
}

/// 1:1: `IKeyboardNavigationLabelProvider<T>`.
abstract class KeyboardNavigationLabelProvider<T> {
  Object getKeyboardNavigationLabel(T element);
}

/// 1:1: `ICompressibleKeyboardNavigationLabelProvider<T>`.
abstract class CompressibleKeyboardNavigationLabelProvider<T>
    extends KeyboardNavigationLabelProvider<T> {
  Object getCompressedNodeKeyboardNavigationLabel(List<T> elements);
}

/// 1:1: `ICompressedTreeNode<T>`.
class ICompressedTreeNode<T> {
  const ICompressedTreeNode(this.elements, this.incompressible);

  final List<T> elements;
  final bool incompressible;
}

/// 1:1: `ITreeRenderer<T, TFilterData, TTemplateData>` (erased carrier).
abstract class TreeRenderer<T, TFilterData, TTemplateData> {
  String get templateId;
  dynamic get onDidChangeTwistieState => null;

  TTemplateData renderTemplate(Object container);

  void renderElement(
    ITreeNode<T, TFilterData> node,
    int index,
    TTemplateData templateData, [
    Object? details,
  ]);

  void disposeElement(
    ITreeNode<T, TFilterData> node,
    int index,
    TTemplateData templateData, [
    Object? details,
  ]) {}

  void disposeTemplate(TTemplateData templateData) {}

  bool renderTwistie(T element, Object twistieElement) => false;
}

/// 1:1: `ICompressibleTreeRenderer<T, TFilterData, TTemplateData>`.
abstract class CompressibleTreeRenderer<T, TFilterData, TTemplateData>
    extends TreeRenderer<T, TFilterData, TTemplateData> {
  void renderCompressedElements(
    ITreeNode<ICompressedTreeNode<T>, TFilterData> node,
    int index,
    TTemplateData templateData, [
    Object? details,
  ]);

  void disposeCompressedElements(
    ITreeNode<ICompressedTreeNode<T>, TFilterData> node,
    int index,
    TTemplateData templateData, [
    Object? details,
  ]) {}
}

/// 1:1: `IObjectTreeOptions<T, TFilterData>`.
class ObjectTreeOptions<T, TFilterData> {
  ObjectTreeOptions({this.sorter});

  final ITreeSorter<T>? sorter;

  Map<String, Object?> toMap() {
    final Map<String, Object?> out = <String, Object?>{};
    if (sorter != null) out['sorter'] = sorter;
    return out;
  }
}

/// 1:1: `IObjectTreeSetChildrenOptions<T>`.
class ObjectTreeSetChildrenOptions<T> {
  ObjectTreeSetChildrenOptions({this.diffDepth, this.diffIdentityProvider});

  final num? diffDepth;
  final ObjectTreeDiffIdentityProvider<T>? diffIdentityProvider;

  Map<String, Object?> toMap() {
    final Map<String, Object?> out = <String, Object?>{};
    if (diffDepth != null) out['diffDepth'] = diffDepth;
    if (diffIdentityProvider != null) {
      out['diffIdentityProvider'] = diffIdentityProvider;
    }
    return out;
  }
}

/// 1:1: `ICompressibleObjectTreeOptions<T, TFilterData>`.
class CompressibleObjectTreeOptions<T, TFilterData>
    extends ObjectTreeOptions<T, TFilterData> {
  CompressibleObjectTreeOptions({
    this.compressionEnabled,
    this.elementMapper,
    this.keyboardNavigationLabelProvider,
    this.stickyScrollDelegate,
    ITreeSorter<T>? sorter,
  }) : super(sorter: sorter);

  final bool? compressionEnabled;
  final Object? elementMapper;
  final CompressibleKeyboardNavigationLabelProvider<T>?
      keyboardNavigationLabelProvider;
  final StickyScrollDelegate<T, TFilterData>? stickyScrollDelegate;

  @override
  Map<String, Object?> toMap() {
    final Map<String, Object?> out = super.toMap();
    if (compressionEnabled != null) out['compressionEnabled'] = compressionEnabled;
    if (elementMapper != null) out['elementMapper'] = elementMapper;
    // `asObjectTreeOptions` always creates this key (possibly with undefined).
    out['keyboardNavigationLabelProvider'] = keyboardNavigationLabelProvider;
    if (stickyScrollDelegate != null) {
      out['stickyScrollDelegate'] = stickyScrollDelegate;
    }
    return out;
  }
}

/// 1:1: `ICompressibleObjectTreeOptionsUpdate<T>`.
class CompressibleObjectTreeOptionsUpdate<T> {
  CompressibleObjectTreeOptionsUpdate({this.compressionEnabled});

  final bool? compressionEnabled;

  Map<String, Object?> toMap() {
    final Map<String, Object?> out = <String, Object?>{};
    if (compressionEnabled != null) out['compressionEnabled'] = compressionEnabled;
    return out;
  }
}

/// 1:1: `ICompressedTreeNodeProvider<T, TFilterData>`.
abstract class CompressedTreeNodeProvider<T, TFilterData> {
  ITreeNode<ICompressedTreeNode<T>, TFilterData> getCompressedTreeNode(
      Object? location);
}

/// 1:1: `StickyScrollNode<T, TFilterData>` (erased carrier).
class StickyScrollNode<T, TFilterData> {
  StickyScrollNode({
    required this.node,
    required this.startIndex,
    required this.endIndex,
    required this.position,
    required this.height,
    required this.sourceNodeEnd,
    required this.sourceNodePartiallyVisible,
    required this.hasExplicitHeight,
  });

  final ITreeNode<T, TFilterData> node;
  final int startIndex;
  final int endIndex;
  final num position;
  final num height;
  final bool sourceNodeEnd;
  final bool sourceNodePartiallyVisible;
  final bool hasExplicitHeight;
}

/// 1:1: `IStickyScrollDelegate<T, TFilterData>`.
abstract class StickyScrollDelegate<T, TFilterData> {
  List<StickyScrollNode<T, TFilterData>> constrainStickyScrollNodes(
    List<StickyScrollNode<T, TFilterData>> stickyNodes,
    int stickyScrollMaxItemCount,
    num maxWidgetHeight,
  );
}

/// 1:1: `AbstractTree.view` surface used by `ObjectTree`.
abstract class ObjectTreeViewLike {
  void rerender();
  void updateElementHeight(int index, num? height);
}

/// 1:1: `IObjectTreeModel<T, TFilterData>` (injected carrier).
abstract class ObjectTreeModelLike {
  dynamic get onDidChangeCollapseState;

  void setChildren(
    Object? element,
    Iterable<Object?> children, [
    Map<String, Object?>? options,
  ]);

  void rerender(Object? element);
  int getListIndex(Object? element);
  int getListRenderCount(Object? element);
  void resort(Object? element, [bool recursive = true]);
  bool has(Object? element);
}

/// 1:1: `CompressibleObjectTreeModel<T, TFilterData>` (injected carrier).
abstract class CompressibleObjectTreeModelLike extends ObjectTreeModelLike {
  void setCompressionEnabled(bool value);
  bool isCompressionEnabled();

  /// 1:1: `getCompressedTreeNode(element)`; may be `null`.
  dynamic getCompressedTreeNode([Object? element]);
}

/// 1:1: `AbstractTree<T, TFilterData>` (injected carrier).
abstract class ObjectTreeBaseLike {
  ObjectTreeBaseLike(
    this.user,
    this.container,
    this.delegate,
    this.renderers,
    this.options,
  );

  final String user;
  final Object container;
  final Object delegate;
  final List<Object> renderers;
  final Map<String, Object?> options;
  dynamic model;
  ObjectTreeViewLike get view;

  void updateOptions(Map<String, Object?> optionsUpdate);
}

/// 1:1: `new ObjectTreeModel(user, options)` seam.
typedef ObjectTreeModelCreate = ObjectTreeModelLike Function(
  String user,
  Map<String, Object?> options,
);

/// 1:1: `new CompressibleObjectTreeModel(user, options)` seam.
typedef CompressibleObjectTreeModelCreate = CompressibleObjectTreeModelLike
    Function(String user, Map<String, Object?> options);

/// 1:1: `new AbstractTree(user, container, ...)` seam. The factory receives a
/// `createModel` callback because the real `AbstractTree` constructor calls
/// `this.createModel(user, options)` on the subclass instance.
typedef ObjectTreeBaseCreate = ObjectTreeBaseLike Function(
  String user,
  Object container,
  Object delegate,
  List<Object> renderers,
  Map<String, Object?> options,
  ObjectTreeModelCreate createModel,
);

/// Module environment (host may inject headless fakes).
class ObjectTreeEnvironment {
  ObjectTreeEnvironment({
    required this.createBase,
    required this.createObjectTreeModel,
    required this.createCompressibleObjectTreeModel,
  });

  factory ObjectTreeEnvironment.defaultEnvironment() =>
      ObjectTreeEnvironment(
        createBase: (
          String user,
          Object container,
          Object delegate,
          List<Object> renderers,
          Map<String, Object?> options,
          ObjectTreeModelCreate createModel,
        ) =>
            throw UnimplementedError('AbstractTree implementation is not ported'),
        createObjectTreeModel: (String user, Map<String, Object?> options) =>
            throw UnimplementedError('ObjectTreeModel implementation is not ported'),
        createCompressibleObjectTreeModel:
            (String user, Map<String, Object?> options) =>
                throw UnimplementedError(
                    'CompressibleObjectTreeModel implementation is not ported'),
      );

  final ObjectTreeBaseCreate createBase;
  final ObjectTreeModelCreate createObjectTreeModel;
  final CompressibleObjectTreeModelCreate createCompressibleObjectTreeModel;
}

/// Mutable seam used by truth replay. Dart top-level initializers are lazy.
ObjectTreeEnvironment objectTreeEnvironment =
    ObjectTreeEnvironment.defaultEnvironment();

/// 1:1: `ObjectTree<T, TFilterData>`.
class ObjectTree<T, TFilterData> {
  ObjectTree(
    this.user,
    Object container,
    Object delegate,
    List<Object> renderers, [
    ObjectTreeOptions<T, TFilterData>? options,
  ]) {
    final ObjectTreeOptions<T, TFilterData> opts =
        options ?? ObjectTreeOptions<T, TFilterData>();
    _base = objectTreeEnvironment.createBase(
      user,
      container,
      delegate,
      renderers,
      opts.toMap(),
      createModel,
    );
    model = _base.model as ObjectTreeModelLike;
  }

  /// Internal ctor used by [CompressibleObjectTree]: installs the base carrier
  /// with already-mapped options/wrapped renderers and an explicit `createModel`
  /// seam (the TS subclass computes these before calling `super`).
  ObjectTree._withCarriers(
    this.user,
    Object container,
    Object delegate,
    List<Object> renderers,
    Map<String, Object?> options,
    ObjectTreeModelCreate createModel,
  ) {
    _base = objectTreeEnvironment.createBase(
      user,
      container,
      delegate,
      renderers,
      options,
      createModel,
    );
    model = _base.model as ObjectTreeModelLike;
  }

  final String user;
  late final ObjectTreeBaseLike _base;
  late final ObjectTreeModelLike model;

  ObjectTreeModelLike createModel(String user, Map<String, Object?> options) =>
      objectTreeEnvironment.createObjectTreeModel(user, options);

  /// 1:1: `get onDidChangeCollapseState()`.
  dynamic get onDidChangeCollapseState => model.onDidChangeCollapseState;

  /// 1:1: `setChildren(element, children, options)`.
  void setChildren(
    T? element, [
    Iterable<Object?>? children,
    ObjectTreeSetChildrenOptions<T>? options,
  ]) {
    model.setChildren(
      element,
      children ?? const <Object?>[],
      options?.toMap(),
    );
  }

  /// 1:1: `rerender(element?)`.
  void rerender([T? element]) {
    if (element == null) {
      _base.view.rerender();
      return;
    }
    model.rerender(element);
  }

  /// 1:1: `updateElementHeight(element, height)`.
  void updateElementHeight(T element, num? height) {
    final int elementIndex = model.getListIndex(element);
    if (elementIndex == -1) return;
    _base.view.updateElementHeight(elementIndex, height);
  }

  /// 1:1: `getListRenderCount(element)`.
  int getListRenderCount(T? element) => model.getListRenderCount(element);

  /// 1:1: `resort(element, recursive)`.
  void resort(T? element, [bool recursive = true]) {
    model.resort(element, recursive);
  }

  /// 1:1: `hasElement(element)`.
  bool hasElement(T element) => model.has(element);

  /// 1:1: `updateOptions(optionsUpdate)` (inherited from `AbstractTree`).
  void updateOptions([Map<String, Object?> optionsUpdate = const <String, Object?>{}]) {
    _base.updateOptions(optionsUpdate);
  }
}

/// 1:1: `CompressibleTemplateData<T, TFilterData, TTemplateData>`.
class CompressibleTemplateData<T, TFilterData, TTemplateData> {
  CompressibleTemplateData(this.compressedTreeNode, this.data);

  ITreeNode<ICompressedTreeNode<T>, TFilterData>? compressedTreeNode;
  final TTemplateData data;
}

/// 1:1: `CompressibleRenderer<T, TFilterData, TTemplateData>`.
class CompressibleRenderer<T, TFilterData, TTemplateData>
    implements
        TreeRenderer<T, TFilterData,
            CompressibleTemplateData<T, TFilterData, TTemplateData>> {
  CompressibleRenderer(
    this._compressedTreeNodeProvider,
    this.stickyScrollDelegate,
    this.renderer,
  ) {
    templateId = renderer.templateId;
    final dynamic event = renderer.onDidChangeTwistieState;
    if (event != null) onDidChangeTwistieState = event;
  }

  final CompressedTreeNodeProvider<T, TFilterData> Function()
      _compressedTreeNodeProvider;
  final CompressibleStickyScrollDelegate<T, TFilterData> stickyScrollDelegate;
  final CompressibleTreeRenderer<T, TFilterData, TTemplateData> renderer;

  @override
  late final String templateId;

  @override
  dynamic onDidChangeTwistieState;

  CompressedTreeNodeProvider<T, TFilterData>? _cachedProvider;

  /// 1:1: `@memoize private get compressedTreeNodeProvider()`.
  CompressedTreeNodeProvider<T, TFilterData> get compressedTreeNodeProvider {
    final CompressedTreeNodeProvider<T, TFilterData>? cached = _cachedProvider;
    if (cached != null) return cached;
    final CompressedTreeNodeProvider<T, TFilterData> created =
        _compressedTreeNodeProvider();
    _cachedProvider = created;
    return created;
  }

  @override
  CompressibleTemplateData<T, TFilterData, TTemplateData> renderTemplate(
      Object container) {
    final TTemplateData data = renderer.renderTemplate(container);
    return CompressibleTemplateData<T, TFilterData, TTemplateData>(null, data);
  }

  @override
  void renderElement(
    ITreeNode<T, TFilterData> node,
    int index,
    CompressibleTemplateData<T, TFilterData, TTemplateData> templateData, [
    Object? details,
  ]) {
    ITreeNode<ICompressedTreeNode<T>, TFilterData>? compressedTreeNode =
        stickyScrollDelegate.getCompressedNode(node);
    if (compressedTreeNode == null) {
      compressedTreeNode =
          compressedTreeNodeProvider.getCompressedTreeNode(node.element);
    }

    if (compressedTreeNode.element.elements.length == 1) {
      templateData.compressedTreeNode = null;
      renderer.renderElement(node, index, templateData.data, details);
    } else {
      templateData.compressedTreeNode = compressedTreeNode;
      renderer.renderCompressedElements(
          compressedTreeNode, index, templateData.data, details);
    }
  }

  @override
  void disposeElement(
    ITreeNode<T, TFilterData> node,
    int index,
    CompressibleTemplateData<T, TFilterData, TTemplateData> templateData, [
    Object? details,
  ]) {
    final ITreeNode<ICompressedTreeNode<T>, TFilterData>? compressedTreeNode =
        templateData.compressedTreeNode;
    if (compressedTreeNode != null) {
      renderer.disposeCompressedElements(
          compressedTreeNode, index, templateData.data, details);
    } else {
      renderer.disposeElement(node, index, templateData.data, details);
    }
  }

  @override
  void disposeTemplate(
      CompressibleTemplateData<T, TFilterData, TTemplateData> templateData) {
    renderer.disposeTemplate(templateData.data);
  }

  @override
  bool renderTwistie(T element, Object twistieElement) =>
      renderer.renderTwistie(element, twistieElement);
}

/// 1:1 carrier for `{ ...lastStickyNode.node, children: [], element }`.
class CompressedNodeCopy<T, TFilterData>
    implements ITreeNode<ICompressedTreeNode<T>, TFilterData> {
  CompressedNodeCopy(this.source, this.compressedElement);

  final ITreeNode<T, TFilterData> source;
  final ICompressedTreeNode<T> compressedElement;

  /// Carries the spread source's identity/description fields for replay.
  dynamic get id => (source as dynamic).id;

  @override
  ICompressedTreeNode<T> get element => compressedElement;

  @override
  List<ITreeNode<ICompressedTreeNode<T>, TFilterData>> get children =>
      <ITreeNode<ICompressedTreeNode<T>, TFilterData>>[];

  @override
  int get depth => source.depth;

  @override
  int get visibleChildrenCount => source.visibleChildrenCount;

  @override
  int get visibleChildIndex => source.visibleChildIndex;

  @override
  int get collapsible => source.collapsible;

  @override
  bool get collapsed => source.collapsed;
}

/// 1:1: `CompressibleStickyScrollDelegate<T, TFilterData>`.
class CompressibleStickyScrollDelegate<T, TFilterData>
    implements StickyScrollDelegate<T, TFilterData> {
  CompressibleStickyScrollDelegate(this.modelProvider);

  final CompressibleObjectTreeModelLike Function() modelProvider;

  final Map<Object, ITreeNode<ICompressedTreeNode<T>, TFilterData>>
      compressedStickyNodes =
      HashMap<Object, ITreeNode<ICompressedTreeNode<T>, TFilterData>>.identity();

  /// 1:1: `getCompressedNode(node)`.
  ITreeNode<ICompressedTreeNode<T>, TFilterData>? getCompressedNode(
      ITreeNode<T, TFilterData> node) {
    return compressedStickyNodes[node];
  }

  @override
  List<StickyScrollNode<T, TFilterData>> constrainStickyScrollNodes(
    List<StickyScrollNode<T, TFilterData>> stickyNodes,
    int stickyScrollMaxItemCount,
    num maxWidgetHeight,
  ) {
    compressedStickyNodes.clear();
    if (stickyNodes.isEmpty) return <StickyScrollNode<T, TFilterData>>[];

    for (int i = 0; i < stickyNodes.length; i++) {
      final StickyScrollNode<T, TFilterData> stickyNode = stickyNodes[i];
      final num stickyNodeBottom = stickyNode.position + stickyNode.height;
      final bool followingReachesMaxHeight = i + 1 < stickyNodes.length &&
          stickyNodeBottom + stickyNodes[i + 1].height > maxWidgetHeight;

      if (followingReachesMaxHeight ||
          (i >= stickyScrollMaxItemCount - 1 &&
              stickyScrollMaxItemCount < stickyNodes.length)) {
        final List<StickyScrollNode<T, TFilterData>> uncompressedStickyNodes =
            stickyNodes.sublist(0, i);
        final List<StickyScrollNode<T, TFilterData>> overflowingStickyNodes =
            stickyNodes.sublist(i);
        final StickyScrollNode<T, TFilterData> compressedStickyNode =
            compressStickyNodes(overflowingStickyNodes);
        return <StickyScrollNode<T, TFilterData>>[
          ...uncompressedStickyNodes,
          compressedStickyNode,
        ];
      }
    }

    return stickyNodes;
  }

  /// 1:1: `compressStickyNodes(stickyNodes)`.
  StickyScrollNode<T, TFilterData> compressStickyNodes(
      List<StickyScrollNode<T, TFilterData>> stickyNodes) {
    if (stickyNodes.isEmpty) {
      throw StateError("Can't compress empty sticky nodes");
    }
    final CompressibleObjectTreeModelLike compressionModel = modelProvider();
    if (!compressionModel.isCompressionEnabled()) {
      return stickyNodes[0];
    }

    // Collect all elements to be compressed.
    final List<T> elements = <T>[];
    for (int i = 0; i < stickyNodes.length; i++) {
      final StickyScrollNode<T, TFilterData> stickyNode = stickyNodes[i];
      final dynamic compressedNode =
          compressionModel.getCompressedTreeNode(stickyNode.node.element);

      if (compressedNode != null && compressedNode.element != null) {
        // if an element is incompressible, it can't be compressed with its
        // parent element
        if (i != 0 && compressedNode.element.incompressible == true) break;
        elements.addAll((compressedNode.element.elements as List<Object?>)
            .map((Object? e) => e as T));
      }
    }

    if (elements.length < 2) return stickyNodes[0];

    // Compress the elements.
    final StickyScrollNode<T, TFilterData> lastStickyNode =
        stickyNodes[stickyNodes.length - 1];
    final ICompressedTreeNode<T> compressedElement =
        ICompressedTreeNode<T>(elements, false);
    final ITreeNode<ICompressedTreeNode<T>, TFilterData> compressedNode =
        CompressedNodeCopy<T, TFilterData>(
            lastStickyNode.node, compressedElement);

    // `new Proxy(stickyNodes[0].node, {})` is an opaque identity carrier.
    final ITreeNode<T, TFilterData> stickyTreeNode = stickyNodes[0].node;

    final StickyScrollNode<T, TFilterData> compressedStickyNode =
        StickyScrollNode<T, TFilterData>(
      node: stickyTreeNode,
      startIndex: stickyNodes[0].startIndex,
      endIndex: lastStickyNode.endIndex,
      position: stickyNodes[0].position,
      height: stickyNodes[0].height,
      sourceNodeEnd: stickyNodes[0].sourceNodeEnd,
      sourceNodePartiallyVisible: stickyNodes
          .any((StickyScrollNode<T, TFilterData> node) =>
              node.sourceNodePartiallyVisible),
      hasExplicitHeight: stickyNodes[0].hasExplicitHeight,
    );

    compressedStickyNodes[stickyTreeNode] = compressedNode;

    return compressedStickyNode;
  }
}

/// 1:1 wrapper produced by `asObjectTreeOptions`.
class _CompressibleKeyboardNavigationLabelProvider<T, TFilterData>
    implements CompressibleKeyboardNavigationLabelProvider<T> {
  _CompressibleKeyboardNavigationLabelProvider(this._provider, this._inner);

  final CompressedTreeNodeProvider<T, TFilterData> Function() _provider;
  final CompressibleKeyboardNavigationLabelProvider<T> _inner;

  @override
  Object getKeyboardNavigationLabel(T e) {
    late final ITreeNode<ICompressedTreeNode<T>, TFilterData>
        compressedTreeNode;
    try {
      compressedTreeNode = _provider().getCompressedTreeNode(e);
    } catch (_) {
      return _inner.getKeyboardNavigationLabel(e);
    }

    if (compressedTreeNode.element.elements.length == 1) {
      return _inner.getKeyboardNavigationLabel(e);
    }
    return _inner.getCompressedNodeKeyboardNavigationLabel(
        compressedTreeNode.element.elements);
  }

  @override
  Object getCompressedNodeKeyboardNavigationLabel(List<T> elements) =>
      _inner.getCompressedNodeKeyboardNavigationLabel(elements);
}

/// 1:1: `asObjectTreeOptions(compressedTreeNodeProvider, options)`.
CompressibleObjectTreeOptions<T, TFilterData>? asObjectTreeOptions<T, TFilterData>(
  CompressedTreeNodeProvider<T, TFilterData> Function()
      compressedTreeNodeProvider, [
  CompressibleObjectTreeOptions<T, TFilterData>? options,
]) {
  if (options == null) return null;
  final CompressibleKeyboardNavigationLabelProvider<T>? provider =
      options.keyboardNavigationLabelProvider;
  return CompressibleObjectTreeOptions<T, TFilterData>(
    sorter: options.sorter,
    compressionEnabled: options.compressionEnabled,
    elementMapper: options.elementMapper,
    keyboardNavigationLabelProvider: provider == null
        ? null
        : _CompressibleKeyboardNavigationLabelProvider<T, TFilterData>(
            compressedTreeNodeProvider, provider),
    stickyScrollDelegate: options.stickyScrollDelegate,
  );
}

/// 1:1: `new CompressibleObjectTreeModel(user, options)` seam for the base.
ObjectTreeModelLike _createCompressibleModel<T, TFilterData>(
  String user,
  Map<String, Object?> options,
) =>
    objectTreeEnvironment.createCompressibleObjectTreeModel(user, options);

/// 1:1: `CompressibleObjectTree<T, TFilterData>`.
///
/// The TS constructor maps options, builds the sticky delegate and wraps the
/// renderers *before* calling `super`. Dart cannot run code before `super`, so
/// the inherited surface is delegated to an internal [ObjectTree] installed by
/// [ObjectTree._withCarriers]; all control flow stays identical.
class CompressibleObjectTree<T, TFilterData>
    implements CompressedTreeNodeProvider<T, TFilterData> {
  CompressibleObjectTree(
    String user,
    Object container,
    Object delegate,
    List<Object> renderers, [
    CompressibleObjectTreeOptions<T, TFilterData>? options,
  ]) {
    final CompressibleObjectTreeOptions<T, TFilterData> opts =
        options ?? CompressibleObjectTreeOptions<T, TFilterData>();

    // const compressedTreeNodeProvider = () => this
    final CompressedTreeNodeProvider<T, TFilterData> Function()
        compressedTreeNodeProvider = () => this;

    late final CompressibleStickyScrollDelegate<T, TFilterData>
        stickyScrollDelegate;
    stickyScrollDelegate = CompressibleStickyScrollDelegate<T, TFilterData>(
        () => _compressedModel);

    final CompressibleObjectTreeOptions<T, TFilterData> mapped =
        asObjectTreeOptions<T, TFilterData>(compressedTreeNodeProvider, opts)!;
    final Map<String, Object?> baseOptions = mapped.toMap()
      ..['stickyScrollDelegate'] = stickyScrollDelegate;

    final List<Object> compressibleRenderers = renderers
        .map((Object r) => CompressibleRenderer<T, TFilterData, Object?>(
              compressedTreeNodeProvider,
              stickyScrollDelegate,
              r as CompressibleTreeRenderer<T, TFilterData, Object?>,
            ))
        .toList();

    _tree = ObjectTree<T, TFilterData>._withCarriers(
      user,
      container,
      delegate,
      compressibleRenderers,
      baseOptions,
      _createCompressibleModel<T, TFilterData>,
    );
  }

  late final ObjectTree<T, TFilterData> _tree;

  CompressibleObjectTreeModelLike get _compressedModel =>
      _tree.model as CompressibleObjectTreeModelLike;

  /// 1:1: inherited `model` (declared `CompressibleObjectTreeModel` in TS).
  dynamic get model => _tree.model;

  /// 1:1: inherited `user`.
  String get user => _tree.user;

  /// 1:1: inherited `onDidChangeCollapseState`.
  dynamic get onDidChangeCollapseState => _tree.onDidChangeCollapseState;

  /// 1:1: `createModel(user, options)` override.
  CompressibleObjectTreeModelLike createModel(
          String user, Map<String, Object?> options) =>
      objectTreeEnvironment.createCompressibleObjectTreeModel(user, options);

  /// 1:1: `setChildren(element, children, options)` override.
  void setChildren(
    T? element, [
    Iterable<Object?>? children,
    ObjectTreeSetChildrenOptions<T>? options,
  ]) {
    _compressedModel.setChildren(
      element,
      children ?? const <Object?>[],
      options?.toMap(),
    );
  }

  /// 1:1: inherited `rerender(element?)`.
  void rerender([T? element]) => _tree.rerender(element);

  /// 1:1: inherited `updateElementHeight(element, height)`.
  void updateElementHeight(T element, num? height) =>
      _tree.updateElementHeight(element, height);

  /// 1:1: inherited `getListRenderCount(element)`.
  int getListRenderCount(T? element) => _tree.getListRenderCount(element);

  /// 1:1: inherited `resort(element, recursive)`.
  void resort(T? element, [bool recursive = true]) =>
      _tree.resort(element, recursive);

  /// 1:1: inherited `hasElement(element)`.
  bool hasElement(T element) => _tree.hasElement(element);

  /// 1:1: `updateOptions(optionsUpdate)` override.
  void updateOptions([
    CompressibleObjectTreeOptionsUpdate<T?>? optionsUpdate,
  ]) {
    final CompressibleObjectTreeOptionsUpdate<T?> update =
        optionsUpdate ?? CompressibleObjectTreeOptionsUpdate<T?>();
    _tree.updateOptions(update.toMap());
    final bool? compressionEnabled = update.compressionEnabled;
    if (compressionEnabled != null) {
      _compressedModel.setCompressionEnabled(compressionEnabled);
    }
  }

  /// 1:1: `isCompressionEnabled()`.
  bool isCompressionEnabled() => _compressedModel.isCompressionEnabled();

  @override
  ITreeNode<ICompressedTreeNode<T>, TFilterData> getCompressedTreeNode([
    Object? location,
  ]) {
    return _compressedModel.getCompressedTreeNode(location)
        as ITreeNode<ICompressedTreeNode<T>, TFilterData>;
  }
}
